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
};

pub fn detectArchId() u64 {
    return switch (builtin.os.tag) {
        .macos => if (builtin.cpu.arch == .aarch64) 0 else 1,
        .linux => if (builtin.cpu.arch == .aarch64) 2 else 1,
        else => if (builtin.cpu.arch == .aarch64) 0 else 1,
    };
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
        .exited => |code| if (code != 0) {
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
    return std.fs.path.join(gpa, &.{ repo_dir, cb.bin_path });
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

    const t0 = Io.Clock.awake.now(io);
    const res = try std.process.run(gpa, io, .{
        .argv = argv.items,
        .cwd = .{ .path = cwd_dir },
        .stdout_limit = .limited(16 * 1024 * 1024),
        .stderr_limit = .limited(2 * 1024 * 1024),
    });
    const t1 = Io.Clock.awake.now(io);
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);

    switch (res.term) {
        .exited => |code| if (code != 0) {
            // If sandbox-exec itself isn't permitted (e.g. nested sandbox), retry once without sandbox-exec
            if (use_network_sandbox and builtin.os.tag == .macos and std.mem.indexOf(u8, res.stderr, "sandbox-exec") != null) {
                return runSandboxedOnce(gpa, io, bin_path, args, cwd_dir, false);
            }
            return error.BenchmarkExecFailed;
        },
        else => return error.BenchmarkExecFailed,
    }

    const ns: u64 = @intCast(@max(@as(i96, 1), t1.nanoseconds - t0.nanoseconds));
    return .{
        .runtime_ns = ns,
        .peak_rss_bytes = parseRssBytesFromTimeStderr(res.stderr),
        .stdout_blake3 = crypto.blake3Hex(res.stdout),
    };
}

/// Run an interleaved paired A/B benchmark of two Roc compilers (cand vs ref) on a repo.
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
    try Io.Dir.cwd().createDirPath(io, scratch_dir);
    const ref_out = try std.fs.path.join(gpa, &.{ scratch_dir, "bench_ref" });
    defer gpa.free(ref_out);
    const cand_out = try std.fs.path.join(gpa, &.{ scratch_dir, "bench_cand" });
    defer gpa.free(cand_out);

    const ct_ref = try buildRocBinary(gpa, io, ref_roc_bin, repo_dir, m.roc_entry, ref_out);
    const ct_cand = try buildRocBinary(gpa, io, cand_roc_bin, repo_dir, m.roc_entry, cand_out);

    // Warmup + determinism & miscompile verification
    var expected_hash: [64]u8 = undefined;
    for (0..@max(@as(u64, 1), m.warmup_runs)) |_| {
        const wr = try runSandboxedOnce(gpa, io, ref_out, m.run_args, repo_dir, true);
        const wc = try runSandboxedOnce(gpa, io, cand_out, m.run_args, repo_dir, true);
        if (m.expected_stdout_blake3.len > 0) {
            if (!std.mem.eql(u8, &wr.stdout_blake3, m.expected_stdout_blake3)) return error.ReferenceOutputMismatch;
            if (!std.mem.eql(u8, &wc.stdout_blake3, m.expected_stdout_blake3)) return error.Miscompile;
        }
        if (!std.mem.eql(u8, &wr.stdout_blake3, &wc.stdout_blake3)) return error.Miscompile;
        expected_hash = wc.stdout_blake3;
    }

    var sum_log_rt: f64 = 0.0;
    var sum_log_rss: f64 = 0.0;
    var sum_ref_ms: f64 = 0.0;
    var sum_cand_ms: f64 = 0.0;
    var sum_ref_rss: u64 = 0;
    var sum_cand_rss: u64 = 0;

    const pairs = @max(@as(u64, 1), num_pairs);
    for (0..pairs) |i| {
        // Interleave AB / BA to cancel linear thermal drift
        const first_cand = (i % 2) == 1;
        const m_ref = if (!first_cand) try runSandboxedOnce(gpa, io, ref_out, m.run_args, repo_dir, true) else undefined;
        const m_cand = try runSandboxedOnce(gpa, io, cand_out, m.run_args, repo_dir, true);
        const m_ref_final = if (first_cand) try runSandboxedOnce(gpa, io, ref_out, m.run_args, repo_dir, true) else m_ref;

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
    };
}

/// Run an interleaved paired benchmark comparing Roc (`--opt=speed`) directly against
/// the repo's Idiomatic C (`clang -O3`) baseline. Returns log(Roc / IdiomaticC).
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
    try Io.Dir.cwd().createDirPath(io, scratch_dir);
    const roc_out = try std.fs.path.join(gpa, &.{ scratch_dir, "bench_roc_vsc" });
    defer gpa.free(roc_out);

    _ = try buildRocBinary(gpa, io, roc_bin, repo_dir, m.roc_entry, roc_out);
    const c_bin = try buildCBaseline(gpa, io, repo_dir, cb);
    defer gpa.free(c_bin);

    var expected_hash: [64]u8 = undefined;
    for (0..@max(@as(u64, 1), m.warmup_runs)) |_| {
        const mc = try runSandboxedOnce(gpa, io, c_bin, cb.run_args, repo_dir, true);
        const mr = try runSandboxedOnce(gpa, io, roc_out, m.run_args, repo_dir, true);
        if (m.expected_stdout_blake3.len > 0) {
            if (!std.mem.eql(u8, &mc.stdout_blake3, m.expected_stdout_blake3)) return error.CBaselineOutputMismatch;
            if (!std.mem.eql(u8, &mr.stdout_blake3, m.expected_stdout_blake3)) return error.Miscompile;
        }
        if (!std.mem.eql(u8, &mc.stdout_blake3, &mr.stdout_blake3)) return error.Miscompile;
        expected_hash = mr.stdout_blake3;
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
        const mc = if (first_roc) try runSandboxedOnce(gpa, io, c_bin, cb.run_args, repo_dir, true) else mc1;

        if (!std.mem.eql(u8, &mr.stdout_blake3, &expected_hash)) return error.Miscompile;
        if (!std.mem.eql(u8, &mc.stdout_blake3, &expected_hash)) return error.CBaselineOutputMismatch;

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
    };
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
