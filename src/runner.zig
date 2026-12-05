const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const crypto = @import("crypto.zig");
const manifest_mod = @import("manifest.zig");

pub const CompileTimings = struct {
    frontend_ms: f64,
    codegen_ms: f64,
    total_ms: f64,
};

pub const ExecMeasurement = struct {
    runtime_ns: u64,
    peak_rss_bytes: u64,
    stdout_blake3: [64]u8,
    stdout_text: []u8,

    pub fn deinit(self: ExecMeasurement, gpa: Allocator) void {
        gpa.free(self.stdout_text);
    }
};

pub const PairResult = struct {
    y_fe: f64,
    y_cg: f64,
    y_rt: f64,
    y_rss: f64,
    stdout_blake3: [64]u8,
    base_runtime_ms: f64,
    cand_runtime_ms: f64,
    base_rss_kb: u64,
    cand_rss_kb: u64,
    agreed_via_tol: bool = false,
    perturbed_ok: bool = false,
};

pub fn detectArchId() u64 {
    return switch (builtin.os.tag) {
        .macos => if (builtin.cpu.arch == .aarch64) 0 else 1,
        .linux => if (builtin.cpu.arch == .aarch64) 2 else 1,
        else => if (builtin.cpu.arch == .aarch64) 0 else 1,
    };
}

pub fn detectRocTargetName() []const u8 {
    return switch (builtin.os.tag) {
        .macos => if (builtin.cpu.arch == .aarch64) "arm64mac" else "x64mac",
        .linux => if (builtin.cpu.arch == .aarch64) "arm64glibc" else "x64glibc",
        else => if (builtin.cpu.arch == .aarch64) "arm64glibc" else "x64glibc",
    };
}

/// Build the minimal scrubbed environment for all timed/verified benchmark children.
/// Strips `MallocNanoZone`, `Malloc*`, `DYLD_*`, `LD_*`, `GLIBC_TUNABLES` so allocator
/// environment switches cannot skew Roc vs C measurements.
pub fn buildTimedEnv(gpa: Allocator) !std.process.Environ.Map {
    var env = std.process.Environ.Map.init(gpa);
    errdefer env.deinit();
    try env.put("LC_ALL", "C");
    try env.put("PATH", "/usr/bin:/bin");
    return env;
}

/// Ensure shared minimal C host archives (`benchmarks/platform` and `benchmarks/platform_alloc`)
/// are compiled for the current host target (`targets/<target>/libhost.a`).
pub fn ensurePlatformHosts(gpa: Allocator, io: Io) !void {
    const target_name = detectRocTargetName();
    const plat_dirs = [_][]const u8{ "benchmarks/platform", "benchmarks/platform_alloc" };

    for (plat_dirs) |pdir| {
        const host_c = try std.fs.path.join(gpa, &.{ pdir, "host.c" });
        defer gpa.free(host_c);
        // Skip if this platform directory does not exist in current working tree
        Io.Dir.cwd().access(io, host_c, .{}) catch continue;

        const target_dir = try std.fs.path.join(gpa, &.{ pdir, "targets", target_name });
        defer gpa.free(target_dir);
        const lib_path = try std.fs.path.join(gpa, &.{ target_dir, "libhost.a" });
        defer gpa.free(lib_path);

        if (Io.Dir.cwd().access(io, lib_path, .{})) |_| {
            continue; // Already compiled for this host target
        } else |_| {}

        try Io.Dir.cwd().createDirPath(io, target_dir);
        const obj_path = try std.fs.path.join(gpa, &.{ target_dir, "host.o" });
        defer gpa.free(obj_path);

        const cc_res = try std.process.run(gpa, io, .{
            .argv = &.{ "clang", "-O3", "-std=c11", "-Wall", "-Wextra", "-c", host_c, "-o", obj_path },
        });
        defer gpa.free(cc_res.stdout);
        defer gpa.free(cc_res.stderr);
        switch (cc_res.term) {
            .exited => |code| if (code != 0) {
                std.debug.print("failed to compile {s}: {s}\n", .{ host_c, cc_res.stderr });
                return error.HostBuildFailed;
            },
            else => return error.HostBuildFailed,
        }

        const ar_res = try std.process.run(gpa, io, .{
            .argv = &.{ "ar", "rcs", lib_path, obj_path },
        });
        defer gpa.free(ar_res.stdout);
        defer gpa.free(ar_res.stderr);
        Io.Dir.cwd().deleteFile(io, obj_path) catch {};
        switch (ar_res.term) {
            .exited => |code| if (code != 0) {
                std.debug.print("failed to archive {s}: {s}\n", .{ lib_path, ar_res.stderr });
                return error.HostBuildFailed;
            },
            else => return error.HostBuildFailed,
        }
    }
}

/// If a benchmark declares `source_git` + `source_rev`, materialize that upstream repo
/// at `<repo_dir>/.upstream` pinned to `source_rev` and apply `source_patch` if present.
pub fn prepareExternalSource(gpa: Allocator, io: Io, repo_dir: []const u8, m: manifest_mod.Manifest) !void {
    if (m.source_git.len == 0) return;
    const up_dir = try std.fs.path.join(gpa, &.{ repo_dir, ".upstream" });
    defer gpa.free(up_dir);
    const pin_file = try std.fs.path.join(gpa, &.{ up_dir, ".rev_pinned" });
    defer gpa.free(pin_file);

    if (Io.Dir.cwd().readFileAlloc(io, pin_file, gpa, .limited(256))) |existing| {
        defer gpa.free(existing);
        if (std.mem.eql(u8, std.mem.trim(u8, existing, " \r\n"), m.source_rev)) {
            return; // Already materialized at pinned revision
        }
    } else |_| {}

    // Clean stale .upstream if any, then clone
    Io.Dir.cwd().deleteTree(io, up_dir) catch {};
    const clone_res = try std.process.run(gpa, io, .{
        .argv = &.{ "git", "clone", "--depth", "1", m.source_git, up_dir },
    });
    defer gpa.free(clone_res.stdout);
    defer gpa.free(clone_res.stderr);
    switch (clone_res.term) {
        .exited => |code| if (code != 0) {
            std.debug.print("git clone {s} failed:\n{s}\n", .{ m.source_git, clone_res.stderr });
            return error.ExternalSourceFetchFailed;
        },
        else => return error.ExternalSourceFetchFailed,
    }

    if (m.source_rev.len > 0) {
        // Ensure exact pinned commit (fetch if shallow clone missed it)
        const co_res = try std.process.run(gpa, io, .{
            .argv = &.{ "git", "-C", up_dir, "checkout", "--detach", m.source_rev },
        });
        defer gpa.free(co_res.stdout);
        defer gpa.free(co_res.stderr);
        const co_ok = switch (co_res.term) {
            .exited => |c| c == 0,
            else => false,
        };
        if (!co_ok) {
            const fetch_res = try std.process.run(gpa, io, .{
                .argv = &.{ "git", "-C", up_dir, "fetch", "--depth", "1", "origin", m.source_rev },
            });
            defer gpa.free(fetch_res.stdout);
            defer gpa.free(fetch_res.stderr);
            const co2 = try std.process.run(gpa, io, .{
                .argv = &.{ "git", "-C", up_dir, "checkout", "--detach", m.source_rev },
            });
            defer gpa.free(co2.stdout);
            defer gpa.free(co2.stderr);
            switch (co2.term) {
                .exited => |c| if (c != 0) return error.ExternalSourceFetchFailed,
                else => return error.ExternalSourceFetchFailed,
            }
        }
    }

    if (m.source_patch.len > 0) {
        const patch_path = try std.fs.path.join(gpa, &.{ repo_dir, m.source_patch });
        defer gpa.free(patch_path);
        const patch_bytes = try Io.Dir.cwd().readFileAlloc(io, patch_path, gpa, .limited(2 * 1024 * 1024));
        defer gpa.free(patch_bytes);
        const tmp_patch = try std.fs.path.join(gpa, &.{ up_dir, ".roc_bench_patch.diff" });
        defer gpa.free(tmp_patch);
        try Io.Dir.cwd().writeFile(io, .{ .sub_path = tmp_patch, .data = patch_bytes });
        defer Io.Dir.cwd().deleteFile(io, tmp_patch) catch {};

        const apply_res = try std.process.run(gpa, io, .{
            .argv = &.{ "git", "-C", up_dir, "apply", ".roc_bench_patch.diff" },
        });
        defer gpa.free(apply_res.stdout);
        defer gpa.free(apply_res.stderr);
        switch (apply_res.term) {
            .exited => |c| if (c != 0) {
                std.debug.print("git apply {s} failed:\n{s}\n", .{ patch_path, apply_res.stderr });
                return error.ExternalSourcePatchFailed;
            },
            else => return error.ExternalSourcePatchFailed,
        }
    }

    try Io.Dir.cwd().writeFile(io, .{ .sub_path = pin_file, .data = m.source_rev });
}

pub const OutputMatch = enum { exact, tol, diff };

/// Compare two benchmark outputs: exact match first, then optional declared relative float
/// tolerance on `key=value` lines (matching Beat-C's explicit `float_rel_tol`).
pub fn compareOutputs(a: []const u8, b: []const u8, float_rel_tol: f64) OutputMatch {
    const sa = std.mem.trim(u8, a, " \t\r\n");
    const sb = std.mem.trim(u8, b, " \t\r\n");
    if (std.mem.eql(u8, sa, sb)) return .exact;
    if (float_rel_tol > 0.0) {
        const eq_a = std.mem.indexOfScalar(u8, sa, '=') orelse return .diff;
        const eq_b = std.mem.indexOfScalar(u8, sb, '=') orelse return .diff;
        if (!std.mem.eql(u8, sa[0..eq_a], sb[0..eq_b])) return .diff;
        const fa = std.fmt.parseFloat(f64, sa[eq_a + 1 ..]) catch return .diff;
        const fb = std.fmt.parseFloat(f64, sb[eq_b + 1 ..]) catch return .diff;
        const denom = @max(@max(@abs(fa), @abs(fb)), 1.0);
        const rel = @abs(fa - fb) / denom;
        if (rel < float_rel_tol) return .tol;
    }
    return .diff;
}

pub fn checkCompilerBuildMode(gpa: Allocator, io: Io, roc_bin: []const u8, allow_debug: bool) !void {
    const res = try std.process.run(gpa, io, .{
        .argv = &.{ roc_bin, "--version" },
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);

    const combined = if (res.stdout.len > 0) res.stdout else res.stderr;
    if (std.mem.indexOf(u8, combined, "debug-") != null and !allow_debug) {
        return error.DebugCompilerRejected;
    }
}

/// Extract integer milliseconds from a `roc build --timings` phase line like:
///   `  ✓ Type Checking                                40ms, RSS 12MB - 46MB`
pub fn parseMsFromLine(line: []const u8) ?f64 {
    const ms_idx = std.mem.indexOf(u8, line, "ms") orelse return null;
    if (ms_idx == 0) return null;
    var start = ms_idx;
    while (start > 0 and (std.ascii.isDigit(line[start - 1]) or line[start - 1] == '.')) {
        start -= 1;
    }
    if (start == ms_idx) return null;
    return std.fmt.parseFloat(f64, line[start..ms_idx]) catch null;
}

/// Parse `roc build --timings` phase breakdown into frontend_ms and codegen_ms.
pub fn parseRocTimings(output: []const u8, wall_ms: f64) CompileTimings {
    var fe: f64 = 0.0;
    var cg: f64 = 0.0;
    var saw_phase = false;

    var lines = std.mem.splitScalar(u8, output, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \r\n");
        if (std.mem.indexOf(u8, line, "Resolving Dependencies") != null or
            std.mem.indexOf(u8, line, "Type Checking") != null or
            std.mem.indexOf(u8, line, "Shared Lowering + Compile-Time Eval") != null)
        {
            if (parseMsFromLine(line)) |ms| {
                fe += ms;
                saw_phase = true;
            }
        } else if (std.mem.indexOf(u8, line, "Specializing") != null or
            std.mem.indexOf(u8, line, "Static Data") != null or
            std.mem.indexOf(u8, line, "LLVM IR Generation") != null or
            std.mem.indexOf(u8, line, "LLVM Optimize + Emit") != null or
            std.mem.indexOf(u8, line, "Linking") != null)
        {
            if (parseMsFromLine(line)) |ms| {
                cg += ms;
                saw_phase = true;
            }
        }
    }

    if (!saw_phase) {
        return .{ .frontend_ms = @max(1.0, wall_ms * 0.5), .codegen_ms = @max(1.0, wall_ms * 0.5), .total_ms = @max(1.0, wall_ms) };
    }
    return .{
        .frontend_ms = @max(1.0, fe),
        .codegen_ms = @max(1.0, cg),
        .total_ms = @max(1.0, fe + cg),
    };
}

pub fn parseRssBytesFromTimeStderr(stderr: []const u8) u64 {
    var lines = std.mem.splitScalar(u8, stderr, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r\n");
        // macOS `/usr/bin/time -l`: "     12345678  maximum resident set size"
        if (std.mem.indexOf(u8, line, "maximum resident set size") != null) {
            var it = std.mem.tokenizeAny(u8, line, " \t");
            if (it.next()) |tok| {
                if (std.fmt.parseInt(u64, tok, 10)) |v| return v else |_| {}
            }
        }
        // Linux `/usr/bin/time -v`: "Maximum resident set size (kbytes): 12345"
        if (std.mem.indexOf(u8, line, "Maximum resident set size") != null) {
            if (std.mem.lastIndexOfScalar(u8, line, ':')) |ci| {
                const rest = std.mem.trim(u8, line[ci + 1 ..], " \t");
                if (std.fmt.parseInt(u64, rest, 10)) |kb| return kb * 1024 else |_| {}
            }
        }
    }
    return 1024 * 1024;
}

pub fn buildRocBinary(
    gpa: Allocator,
    io: Io,
    roc_bin: []const u8,
    repo_dir: []const u8,
    entry_rel: []const u8,
    out_bin: []const u8,
) !CompileTimings {
    try ensurePlatformHosts(gpa, io);
    const entry_abs = try std.fs.path.join(gpa, &.{ repo_dir, entry_rel });
    defer gpa.free(entry_abs);
    const out_flag = try std.fmt.allocPrint(gpa, "--output={s}", .{out_bin});
    defer gpa.free(out_flag);

    const t0 = Io.Clock.awake.now(io);
    const res = try std.process.run(gpa, io, .{
        .argv = &.{ roc_bin, "build", "--no-cache", "--opt=speed", "--timings", out_flag, entry_abs },
        .stdout_limit = .limited(4 * 1024 * 1024),
        .stderr_limit = .limited(4 * 1024 * 1024),
    });
    const t1 = Io.Clock.awake.now(io);
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);

    switch (res.term) {
        .exited => |code| if (code != 0 and code != 2) {
            std.debug.print("roc build failed (exit {d}):\n{s}\n{s}\n", .{ code, res.stdout, res.stderr });
            return error.RocBuildFailed;
        },
        else => return error.RocBuildFailed,
    }

    const wall_ms: f64 = @as(f64, @floatFromInt(@max(@as(i96, 1), t1.nanoseconds - t0.nanoseconds))) / 1_000_000.0;
    const timing_src = if (std.mem.indexOf(u8, res.stderr, "Type Checking") != null) res.stderr else res.stdout;
    return parseRocTimings(timing_src, wall_ms);
}

pub fn buildCBaseline(gpa: Allocator, io: Io, repo_dir: []const u8, cb: manifest_mod.CBaseline) ![]u8 {
    if (cb.build_cmd.len == 0) return error.InvalidCBuildCmd;
    const res = try std.process.run(gpa, io, .{
        .argv = cb.build_cmd,
        .cwd = .{ .path = repo_dir },
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    switch (res.term) {
        .exited => |code| if (code != 0) {
            std.debug.print("C baseline build failed (exit {d}):\n{s}\n", .{ code, res.stderr });
            return error.CBuildFailed;
        },
        else => return error.CBuildFailed,
    }
    if (std.fs.path.isAbsolute(cb.bin_path)) {
        return gpa.dupe(u8, cb.bin_path);
    }
    return std.fmt.allocPrint(gpa, "./{s}", .{cb.bin_path});
}

pub fn runSandboxedOnce(
    gpa: Allocator,
    io: Io,
    bin_path: []const u8,
    args: []const []const u8,
    cwd_dir: []const u8,
    use_network_sandbox: bool,
) !ExecMeasurement {
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(gpa);

    if (builtin.os.tag == .macos) {
        try argv.append(gpa, "/usr/bin/time");
        try argv.append(gpa, "-l");
        if (use_network_sandbox) {
            try argv.append(gpa, "/usr/bin/sandbox-exec");
            try argv.append(gpa, "-p");
            try argv.append(gpa, "(version 1)(allow default)(deny network*)");
        }
    } else if (builtin.os.tag == .linux) {
        try argv.append(gpa, "/usr/bin/time");
        try argv.append(gpa, "-v");
    }

    try argv.append(gpa, bin_path);
    for (args) |a| try argv.append(gpa, a);

    var timed_env = try buildTimedEnv(gpa);
    defer timed_env.deinit();

    const t0 = Io.Clock.awake.now(io);
    const res = try std.process.run(gpa, io, .{
        .argv = argv.items,
        .cwd = .{ .path = cwd_dir },
        .environ_map = &timed_env,
        .stdout_limit = .limited(16 * 1024 * 1024),
        .stderr_limit = .limited(2 * 1024 * 1024),
    });
    const t1 = Io.Clock.awake.now(io);
    defer gpa.free(res.stderr);

    switch (res.term) {
        .exited => |code| if (code != 0) {
            gpa.free(res.stdout);
            if (use_network_sandbox and builtin.os.tag == .macos and std.mem.indexOf(u8, res.stderr, "sandbox-exec") != null) {
                return runSandboxedOnce(gpa, io, bin_path, args, cwd_dir, false);
            }
            return error.BenchmarkExecFailed;
        },
        else => {
            gpa.free(res.stdout);
            return error.BenchmarkExecFailed;
        },
    }

    const ns: u64 = @intCast(@max(@as(i96, 1), t1.nanoseconds - t0.nanoseconds));
    return .{
        .runtime_ns = ns,
        .peak_rss_bytes = parseRssBytesFromTimeStderr(res.stderr),
        .stdout_blake3 = crypto.blake3Hex(res.stdout),
        .stdout_text = res.stdout,
    };
}

fn runRocCommandTimed(
    gpa: Allocator,
    io: Io,
    roc_bin: []const u8,
    subcmd: []const u8,
    extra_flag: ?[]const u8,
    entry_path: []const u8,
) !struct { ms: f64, blake3: [64]u8, summary: []u8 } {
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(gpa);
    try argv.append(gpa, roc_bin);
    try argv.append(gpa, subcmd);
    try argv.append(gpa, "--no-cache");
    if (extra_flag) |ef| try argv.append(gpa, ef);
    try argv.append(gpa, entry_path);

    const t0 = Io.Clock.awake.now(io);
    const res = try std.process.run(gpa, io, .{
        .argv = argv.items,
        .stdout_limit = .limited(4 * 1024 * 1024),
        .stderr_limit = .limited(4 * 1024 * 1024),
    });
    const t1 = Io.Clock.awake.now(io);
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);

    switch (res.term) {
        .exited => |code| if (code != 0 and code != 2) {
            std.debug.print("roc {s} failed (exit {d}):\n{s}\n{s}\n", .{ subcmd, code, res.stdout, res.stderr });
            return error.RocBuildFailed;
        },
        else => return error.RocBuildFailed,
    }

    const ms: f64 = @as(f64, @floatFromInt(@max(@as(i96, 1), t1.nanoseconds - t0.nanoseconds))) / 1_000_000.0;
    // Extract canonical summary line (e.g., "All (N) tests passed" or "No errors found")
    var summary: []const u8 = "ok";
    const combined = if (res.stdout.len > 0) res.stdout else res.stderr;
    var it = std.mem.splitScalar(u8, combined, '\n');
    while (it.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r\n");
        if (std.mem.indexOf(u8, line, "tests passed") != null) {
            if (std.mem.indexOf(u8, line, " in ")) |in_idx| {
                summary = line[0..in_idx];
            } else {
                summary = line;
            }
            break;
        }
        if (std.mem.startsWith(u8, line, "No errors found")) {
            summary = "No errors found";
            break;
        }
    }
    return .{
        .ms = ms,
        .blake3 = crypto.blake3Hex(summary),
        .summary = try gpa.dupe(u8, summary),
    };
}

/// Run an interleaved paired A/B benchmark of two Roc compilers (cand vs ref) on a repo.
/// Dispatches cleanly by `m.mode` ("app" | "test" | "check").
pub fn runInterleavedRocPair(
    gpa: Allocator,
    io: Io,
    cand_roc_bin: []const u8,
    ref_roc_bin: []const u8,
    repo_dir: []const u8,
    m: manifest_mod.Manifest,
    num_pairs: u64,
    scratch_dir: []const u8,
) !PairResult {
    try prepareExternalSource(gpa, io, repo_dir, m);

    if (std.mem.eql(u8, m.mode, "check") or std.mem.eql(u8, m.mode, "test")) {
        const is_test = std.mem.eql(u8, m.mode, "test");
        const entry_abs = try std.fs.path.join(gpa, &.{ repo_dir, m.roc_entry });
        defer gpa.free(entry_abs);
        const subcmd: []const u8 = if (is_test) "test" else "check";
        const extra_flag: ?[]const u8 = if (is_test) "--opt=speed" else null;

        var sum_log: f64 = 0.0;
        var sum_ref: f64 = 0.0;
        var sum_cand: f64 = 0.0;
        var expected_hash: [64]u8 = undefined;
        const pairs = @max(@as(u64, 1), num_pairs);

        for (0..pairs) |i| {
            const first_cand = (i % 2) == 1;
            const r1 = if (!first_cand) try runRocCommandTimed(gpa, io, ref_roc_bin, subcmd, extra_flag, entry_abs) else undefined;
            const rc = try runRocCommandTimed(gpa, io, cand_roc_bin, subcmd, extra_flag, entry_abs);
            defer gpa.free(rc.summary);
            const rr = if (first_cand) try runRocCommandTimed(gpa, io, ref_roc_bin, subcmd, extra_flag, entry_abs) else r1;
            defer gpa.free(rr.summary);

            if (!std.mem.eql(u8, &rr.blake3, &rc.blake3)) return error.Miscompile;
            if (i == 0) {
                expected_hash = rc.blake3;
            } else if (!std.mem.eql(u8, &rc.blake3, &expected_hash)) {
                return error.NonDeterministicOutput;
            }
            sum_log += @log(rc.ms / rr.ms);
            sum_ref += rr.ms;
            sum_cand += rc.ms;
        }
        const pf: f64 = @floatFromInt(pairs);
        const mean_log = sum_log / pf;
        return .{
            .y_fe = if (is_test) mean_log * 0.5 else mean_log,
            .y_cg = if (is_test) mean_log * 0.5 else 0.0,
            .y_rt = if (is_test) mean_log else 0.0,
            .y_rss = 0.0,
            .stdout_blake3 = expected_hash,
            .base_runtime_ms = sum_ref / pf,
            .cand_runtime_ms = sum_cand / pf,
            .base_rss_kb = 0,
            .cand_rss_kb = 0,
        };
    }

    try Io.Dir.cwd().createDirPath(io, scratch_dir);
    const ref_out = try std.fs.path.join(gpa, &.{ scratch_dir, "bench_ref" });
    defer gpa.free(ref_out);
    const cand_out = try std.fs.path.join(gpa, &.{ scratch_dir, "bench_cand" });
    defer gpa.free(cand_out);

    const ct_ref = try buildRocBinary(gpa, io, ref_roc_bin, repo_dir, m.roc_entry, ref_out);
    const ct_cand = try buildRocBinary(gpa, io, cand_roc_bin, repo_dir, m.roc_entry, cand_out);

    // Warmup + determinism & miscompile verification
    var expected_hash: [64]u8 = undefined;
    var default_stdout: ?[]u8 = null;
    defer if (default_stdout) |s| gpa.free(s);

    for (0..@max(@as(u64, 1), m.warmup_runs)) |_| {
        const wr = try runSandboxedOnce(gpa, io, ref_out, m.run_args, repo_dir, true);
        defer wr.deinit(gpa);
        const wc = try runSandboxedOnce(gpa, io, cand_out, m.run_args, repo_dir, true);
        defer wc.deinit(gpa);
        if (m.expected_stdout_blake3.len > 0) {
            if (!std.mem.eql(u8, &wr.stdout_blake3, m.expected_stdout_blake3)) return error.ReferenceOutputMismatch;
            if (!std.mem.eql(u8, &wc.stdout_blake3, m.expected_stdout_blake3)) return error.Miscompile;
        }
        if (compareOutputs(wr.stdout_text, wc.stdout_text, m.float_rel_tol) == .diff) return error.Miscompile;
        expected_hash = wc.stdout_blake3;
        if (default_stdout == null) default_stdout = try gpa.dupe(u8, wc.stdout_text);
    }

    // Perturbed input verification (anti-CTFE check)
    var perturbed_ok = false;
    if (m.perturbed_args.len > 0) {
        const pr = try runSandboxedOnce(gpa, io, ref_out, m.perturbed_args, repo_dir, true);
        defer pr.deinit(gpa);
        const pc = try runSandboxedOnce(gpa, io, cand_out, m.perturbed_args, repo_dir, true);
        defer pc.deinit(gpa);
        if (compareOutputs(pr.stdout_text, pc.stdout_text, m.float_rel_tol) == .diff) return error.Miscompile;
        if (default_stdout) |ds| {
            perturbed_ok = compareOutputs(ds, pc.stdout_text, 0.0) != .exact;
        }
    }

    var sum_log_rt: f64 = 0.0;
    var sum_log_rss: f64 = 0.0;
    var sum_ref_ms: f64 = 0.0;
    var sum_cand_ms: f64 = 0.0;
    var sum_ref_rss: u64 = 0;
    var sum_cand_rss: u64 = 0;

    const pairs = @max(@as(u64, 1), num_pairs);
    for (0..pairs) |i| {
        const first_cand = (i % 2) == 1;
        const m_ref = if (!first_cand) try runSandboxedOnce(gpa, io, ref_out, m.run_args, repo_dir, true) else undefined;
        const m_cand = try runSandboxedOnce(gpa, io, cand_out, m.run_args, repo_dir, true);
        defer m_cand.deinit(gpa);
        const m_ref_final = if (first_cand) try runSandboxedOnce(gpa, io, ref_out, m.run_args, repo_dir, true) else m_ref;
        defer m_ref_final.deinit(gpa);

        if (!std.mem.eql(u8, &m_cand.stdout_blake3, &expected_hash)) return error.Miscompile;
        if (!std.mem.eql(u8, &m_ref_final.stdout_blake3, &expected_hash)) return error.NonDeterministicOutput;

        const rt_ref: f64 = @floatFromInt(m_ref_final.runtime_ns);
        const rt_cand: f64 = @floatFromInt(m_cand.runtime_ns);
        const rss_ref: f64 = @floatFromInt(@max(@as(u64, 1), m_ref_final.peak_rss_bytes));
        const rss_cand: f64 = @floatFromInt(@max(@as(u64, 1), m_cand.peak_rss_bytes));

        sum_log_rt += @log(rt_cand / rt_ref);
        sum_log_rss += @log(rss_cand / rss_ref);
        sum_ref_ms += rt_ref / 1_000_000.0;
        sum_cand_ms += rt_cand / 1_000_000.0;
        sum_ref_rss += m_ref_final.peak_rss_bytes / 1024;
        sum_cand_rss += m_cand.peak_rss_bytes / 1024;
    }

    const pf: f64 = @floatFromInt(pairs);
    return .{
        .y_fe = @log(ct_cand.frontend_ms / ct_ref.frontend_ms),
        .y_cg = @log(ct_cand.codegen_ms / ct_ref.codegen_ms),
        .y_rt = sum_log_rt / pf,
        .y_rss = sum_log_rss / pf,
        .stdout_blake3 = expected_hash,
        .base_runtime_ms = sum_ref_ms / pf,
        .cand_runtime_ms = sum_cand_ms / pf,
        .base_rss_kb = sum_ref_rss / pairs,
        .cand_rss_kb = sum_cand_rss / pairs,
        .perturbed_ok = perturbed_ok,
    };
}

/// Run an interleaved paired benchmark comparing Roc (`--opt=speed`) directly against
/// a C baseline (`IdiomaticC` or `TunedC`). Returns log(Roc / C).
pub fn runInterleavedVsCBaseline(
    gpa: Allocator,
    io: Io,
    roc_bin: []const u8,
    repo_dir: []const u8,
    m: manifest_mod.Manifest,
    cb: manifest_mod.CBaseline,
    num_pairs: u64,
    scratch_dir: []const u8,
) !PairResult {
    try prepareExternalSource(gpa, io, repo_dir, m);
    try Io.Dir.cwd().createDirPath(io, scratch_dir);
    const roc_out = try std.fs.path.join(gpa, &.{ scratch_dir, "bench_roc_vsc" });
    defer gpa.free(roc_out);

    _ = try buildRocBinary(gpa, io, roc_bin, repo_dir, m.roc_entry, roc_out);
    const c_bin = try buildCBaseline(gpa, io, repo_dir, cb);
    defer gpa.free(c_bin);

    var expected_hash: [64]u8 = undefined;
    var expected_c_hash: [64]u8 = undefined;
    var agreed_via_tol = false;

    for (0..@max(@as(u64, 1), m.warmup_runs)) |_| {
        const mc = try runSandboxedOnce(gpa, io, c_bin, cb.run_args, repo_dir, true);
        defer mc.deinit(gpa);
        const mr = try runSandboxedOnce(gpa, io, roc_out, m.run_args, repo_dir, true);
        defer mr.deinit(gpa);
        if (m.expected_stdout_blake3.len > 0) {
            if (!std.mem.eql(u8, &mr.stdout_blake3, m.expected_stdout_blake3)) return error.Miscompile;
        }
        const match_kind = compareOutputs(mc.stdout_text, mr.stdout_text, m.float_rel_tol);
        if (match_kind == .diff) {
            std.debug.print("C vs Roc output diff on {s}:\n  C  : {s}\n  Roc: {s}\n", .{ m.name, mc.stdout_text, mr.stdout_text });
            return error.Miscompile;
        }
        if (match_kind == .tol) agreed_via_tol = true;
        expected_hash = mr.stdout_blake3;
        expected_c_hash = mc.stdout_blake3;
    }

    var perturbed_ok = false;
    if (m.perturbed_args.len > 0) {
        const pc = try runSandboxedOnce(gpa, io, c_bin, m.perturbed_args, repo_dir, true);
        defer pc.deinit(gpa);
        const pr = try runSandboxedOnce(gpa, io, roc_out, m.perturbed_args, repo_dir, true);
        defer pr.deinit(gpa);
        const pmatch = compareOutputs(pc.stdout_text, pr.stdout_text, m.float_rel_tol);
        if (pmatch == .diff) {
            std.debug.print("C vs Roc PERTURBED output diff on {s}:\n  C  : {s}\n  Roc: {s}\n", .{ m.name, pc.stdout_text, pr.stdout_text });
            return error.Miscompile;
        }
        if (pmatch == .tol) agreed_via_tol = true;
        perturbed_ok = !std.mem.eql(u8, &pc.stdout_blake3, &expected_c_hash);
    }

    var sum_log_rt: f64 = 0.0;
    var sum_log_rss: f64 = 0.0;
    var sum_c_ms: f64 = 0.0;
    var sum_roc_ms: f64 = 0.0;
    var sum_c_rss: u64 = 0;
    var sum_roc_rss: u64 = 0;

    const pairs = @max(@as(u64, 1), num_pairs);
    for (0..pairs) |i| {
        const first_roc = (i % 2) == 1;
        const mc1 = if (!first_roc) try runSandboxedOnce(gpa, io, c_bin, cb.run_args, repo_dir, true) else undefined;
        const mr = try runSandboxedOnce(gpa, io, roc_out, m.run_args, repo_dir, true);
        defer mr.deinit(gpa);
        const mc = if (first_roc) try runSandboxedOnce(gpa, io, c_bin, cb.run_args, repo_dir, true) else mc1;
        defer mc.deinit(gpa);

        if (!std.mem.eql(u8, &mr.stdout_blake3, &expected_hash)) return error.Miscompile;
        if (!std.mem.eql(u8, &mc.stdout_blake3, &expected_c_hash)) return error.CBaselineOutputMismatch;

        const rt_c: f64 = @floatFromInt(mc.runtime_ns);
        const rt_r: f64 = @floatFromInt(mr.runtime_ns);
        const rss_c: f64 = @floatFromInt(@max(@as(u64, 1), mc.peak_rss_bytes));
        const rss_r: f64 = @floatFromInt(@max(@as(u64, 1), mr.peak_rss_bytes));

        sum_log_rt += @log(rt_r / rt_c);
        sum_log_rss += @log(rss_r / rss_c);
        sum_c_ms += rt_c / 1_000_000.0;
        sum_roc_ms += rt_r / 1_000_000.0;
        sum_c_rss += mc.peak_rss_bytes / 1024;
        sum_roc_rss += mr.peak_rss_bytes / 1024;
    }

    const pf: f64 = @floatFromInt(pairs);
    return .{
        .y_fe = 0.0,
        .y_cg = 0.0,
        .y_rt = sum_log_rt / pf,
        .y_rss = sum_log_rss / pf,
        .stdout_blake3 = expected_hash,
        .base_runtime_ms = sum_c_ms / pf,
        .cand_runtime_ms = sum_roc_ms / pf,
        .base_rss_kb = sum_c_rss / pairs,
        .cand_rss_kb = sum_roc_rss / pairs,
        .agreed_via_tol = agreed_via_tol,
        .perturbed_ok = perturbed_ok,
    };
}

pub fn runInterleavedVsC(
    gpa: Allocator,
    io: Io,
    roc_bin: []const u8,
    repo_dir: []const u8,
    m: manifest_mod.Manifest,
    num_pairs: u64,
    scratch_dir: []const u8,
) !PairResult {
    const cb = m.c_baseline orelse return error.NoCBaseline;
    return runInterleavedVsCBaseline(gpa, io, roc_bin, repo_dir, m, cb, num_pairs, scratch_dir);
}

test "parseRocTimings extracts frontend and codegen phases cleanly" {
    const testing = std.testing;
    const sample =
        \\  ✓ Resolving Dependencies                        2ms, RSS 11MB - 12MB
        \\  ✓ Type Checking                                40ms, RSS 12MB - 46MB
        \\  ✓ Shared Lowering + Compile-Time Eval          76ms, RSS 37MB - 44MB
        \\  ✓ Specializing                                  4ms, RSS 44MB - 45MB
        \\  ✓ Static Data                                   1ms, RSS 44MB
        \\  ✓ LLVM IR Generation                            3ms, RSS 44MB
        \\  ✓ LLVM Optimize + Emit                         84ms, RSS 44MB - 57MB
        \\  ✓ Linking                                      10ms, RSS 57MB - 69MB
    ;
    const t = parseRocTimings(sample, 220.0);
    try testing.expectApproxEqAbs(@as(f64, 118.0), t.frontend_ms, 0.01);
    try testing.expectApproxEqAbs(@as(f64, 102.0), t.codegen_ms, 0.01);
}

test "compareOutputs handles exact and explicit float tolerance" {
    const testing = std.testing;
    try testing.expectEqual(OutputMatch.exact, compareOutputs("collatz=123\n", "collatz=123", 0.0));
    try testing.expectEqual(OutputMatch.diff, compareOutputs("nbody=-169075.1638", "nbody=-169075.1639", 0.0));
    try testing.expectEqual(OutputMatch.tol, compareOutputs("nbody=-169075.1638", "nbody=-169075.1639", 1e-6));
    try testing.expectEqual(OutputMatch.diff, compareOutputs("nbody=-169075.1638", "nbody=-170000.0", 1e-6));
}
