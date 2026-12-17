const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const crypto = @import("crypto.zig");
const manifest_mod = @import("manifest.zig");
const store_mod = @import("store.zig");
const runner = @import("runner.zig");
const engine_bridge = @import("engine_bridge.zig");
const coordinator = @import("coordinator.zig");
const client = @import("client.zig");
const artifacts = @import("artifacts.zig");
const pass_audit = @import("pass_audit.zig");
const round = @import("round.zig");

const GlobalOpts = struct {
    url: ?[]const u8 = null,
    data_dir: []const u8 = "data",
    /// Whether `--data-dir` was given, as opposed to left at its default.
    data_dir_explicit: bool = false,
    roc_bin: []const u8 = "../roc/zig-out/bin/roc",
    /// The opt level the compiler this command names builds benchmarks with.
    opt: []const u8 = runner.default_opt,
    engine_bin: []const u8 = ".cache/roc-bench-engine",
    web_dir: []const u8 = "web",
    allow_debug_compiler: bool = false,
};

fn writeStdout(io: Io, text: []const u8) void {
    Io.File.stdout().writeStreamingAll(io, text) catch {};
}

fn writeStderr(io: Io, text: []const u8) void {
    Io.File.stderr().writeStreamingAll(io, text) catch {};
}

fn printHelp(io: Io) void {
    writeStdout(io,
        \\roc-bench — Distributed multidimensional Pareto manifold benchmarking for Roc
        \\
        \\USAGE:
        \\  roc-bench [GLOBAL OPTIONS] <command> [args]
        \\
        \\GLOBAL OPTIONS:
        \\  --url <http://host:port>   Coordinator URL (or set ROC_BENCH_URL)
        \\  --data-dir <dir>           Local state directory [default: data]
        \\  --roc-bin <path>           Path to ReleaseFast roc binary [default: ../roc/zig-out/bin/roc]
        \\  --opt <level>              Opt level the named compiler builds benchmarks with:
        \\                             speed | size | native | dev [default: speed]
        \\  --engine-bin <path>        Path to compiled pure-Roc engine [default: .cache/roc-bench-engine]
        \\  --allow-debug-compiler     Permit Debug roc compiler (correctness testing only)
        \\
        \\COMMANDS:
        \\  coordinator start [--port 8787] [--host 127.0.0.1]
        \\  coordinator reset [--main] [--yes]       Clear a hosted coordinator's measurements, variants, workers and benchmarks (admin)
        \\  gaps                                     Active milestone progress & highest-payoff gaps
        \\  round [name] [--compiler PATH] [--base PATH] [--base-opt LEVEL] [--suite S | --repo R] [--filter Q] [--pairs 5]
        \\        [--no-aa] [--no-c] [--keep-scratch]  Measure a compiler against a base on this machine, start to finish
        \\  try [name] [--compiler PATH] [--author U] [--scope monotone|boundary|auto] [--cross-arch] [--local-only] [--wait [--wait-secs 3600] [--poll-secs 10]]
        \\                                           Register a compiler for the fleet's workers to measure
        \\  pr list | pr eval <name> [--compiler PATH] [--scope monotone|boundary|auto] | pr approve <id> | pr status <id>
        \\  compose <idA> <idB> [--compiler PATH]    Register or project PR composition
        \\  repro <ref> --repo <name|dir> [--pairs 3]  Auto-download verified binaries & run paired A/B (never rebuild main!)
        \\  repro --repo <name|dir> --compiler PATH --ref-compiler PATH [--ref-opt LEVEL]  The same for two local compilers
        \\  bin path <main|id|name|sha> [--target T] Fetch cached ReleaseFast binary into ~/.cache/roc-bench/bin & print path
        \\  bin publish <main|id> --compiler PATH    Upload compressed ReleaseFast binary to R2 & attach to variant
        \\  bin ls [ref] | bin gc [--keep-gb 5]      List published prebuilt binaries / prune local cache
        \\  pass-audit --compiler PATH [--suite S | --repo R] [--pass P] [--pairs 2]  Leave-one-out compiler pass ROI audit
        \\  passes [--repo NAME] [--pass NAME]       Show compiler pass ROI matrix or per-repo pass attribution
        \\  auth set [--admin TOK] [--upload TOK]    Save coordinator auth tokens in ~/.config/roc-bench/credentials
        \\  ask [--for PRESET | --repo NAME]         Query M̂ (dev, arm64-prod, x86-server, mem-tight)
        \\  profiles [--count 3]                     Synthesize minimum-regret default profiles
        \\  repo init [--dir .] [--name N] [--with-c-baseline]
        \\  repo verify [--dir .] [--pairs 3]        Verify determinism, BLAKE3, phase timings & A/A jitter
        \\  repo submit [--dir .] [--public | --private-local] [--worker NAME]
        \\  repo list                                List submitted repos with C-ratios & novelty
        \\  suite summary [--root benchmarks]
        \\  suite list [--root benchmarks] [--suite S] [--filter Q]
        \\  suite verify [--root benchmarks] [--suite S] [--filter Q] [--pairs 2]
        \\  suite submit [--root benchmarks] [--suite S] [--filter Q]
        \\  worker init [--name N] [--trust public-signed|self-only|all-cloud-sandbox] [--owner U]
        \\  worker start [--worker-id ID] [--once | --max-jobs N] [--pairs 3] [--private-repo-dir DIR] [--keep-scratch]
        \\  worker status                            Show fleet workers, noise grades & Information Gain
        \\  milestone set <id> <title> <target_x_c>  Swap active community milestone
        \\  export-snapshot | update-site            Emit bespoke snapshot for read-only website
        \\
        \\TIP (AGENTS): To evaluate a compiler you built, run one command:
        \\  roc-bench round my-change --compiler <cand roc> --base <base roc> [--opt native]
        \\  It needs no coordinator or worker, covers every benchmark once, and prints the verdict.
        \\
        \\TIP (AGENTS): Prebuilt ReleaseFast binaries for `main` and PRs are cached in R2.
        \\  `repro`, `worker start`, and `bin path <ref>` download & verify them automatically (~3s).
        \\  Never compile `main` from scratch — use `$(roc-bench bin path main)`.
        \\
        \\EXIT CODES:  0=confident/ok   2=collecting   3=canary alert or dominated   1=error
        \\
    );
}

fn findFlagValue(args: []const []const u8, name: []const u8) ?[]const u8 {
    for (args, 0..) |a, i| {
        if (std.mem.eql(u8, a, name) and i + 1 < args.len) return args[i + 1];
    }
    return null;
}

/// Every value given for `name`, which may be repeated and may hold a
/// comma-separated list each time.
fn collectFlagValues(gpa: Allocator, args: []const []const u8, name: []const u8) !std.ArrayList([]const u8) {
    var values: std.ArrayList([]const u8) = .empty;
    errdefer values.deinit(gpa);
    for (args, 0..) |a, i| {
        if (!std.mem.eql(u8, a, name) or i + 1 >= args.len) continue;
        var it = std.mem.splitScalar(u8, args[i + 1], ',');
        while (it.next()) |v| {
            if (v.len > 0) try values.append(gpa, v);
        }
    }
    return values;
}

/// The first argument that is neither a flag nor the value of one of
/// `value_flags`, wherever it stands among the flags.
fn firstPositional(args: []const []const u8, value_flags: []const []const u8) ?[]const u8 {
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (!std.mem.startsWith(u8, a, "-")) return a;
        for (value_flags) |vf| {
            if (std.mem.eql(u8, a, vf)) {
                i += 1;
                break;
            }
        }
    }
    return null;
}

/// Whether the coordinator at `url` records each variant's opt level and
/// hands it to its workers.
fn coordinatorRecordsOpt(gpa: Allocator, io: Io, url: []const u8) bool {
    var resp = client.getText(gpa, io, url, "/api/health") catch return false;
    defer resp.deinit(gpa);
    return std.mem.indexOf(u8, resp.body, coordinator.opt_capability) != null;
}

/// Registering a variant at another opt level than speed with a coordinator
/// that does not record opt levels would have every worker measure it at
/// speed and report that as the answer. Says so and returns true if this
/// command must stop.
fn optUnsupportedByCoordinator(gpa: Allocator, io: Io, opts: GlobalOpts) bool {
    const url = opts.url orelse return false;
    if (std.mem.eql(u8, opts.opt, runner.default_opt)) return false;
    if (coordinatorRecordsOpt(gpa, io, url)) return false;
    writeStderr(io, "error: this coordinator does not record opt levels, so its workers would build this variant at --opt=speed.\nMeasure another opt level locally with `roc-bench round`.\n");
    return true;
}

fn rejectDebugCompiler(gpa: Allocator, io: Io, compiler: []const u8, allow_debug: bool) !bool {
    runner.checkCompilerBuildMode(gpa, io, compiler, allow_debug) catch |err| {
        if (err != error.DebugCompilerRejected) return err;
        const msg = try std.fmt.allocPrint(gpa, "error: {s} is a Debug roc compiler; its timings say nothing about a release compiler.\nBuild with ReleaseFast, or pass --allow-debug-compiler for correctness testing.\n", .{compiler});
        defer gpa.free(msg);
        writeStderr(io, msg);
        return true;
    };
    return false;
}

fn hasFlag(args: []const []const u8, name: []const u8) bool {
    for (args) |a| {
        if (std.mem.eql(u8, a, name)) return true;
    }
    return false;
}

fn discoverBenchDirs(gpa: Allocator, io: Io, root: []const u8) ![]const []const u8 {
    var dirs: std.ArrayList([]const u8) = .empty;
    errdefer {
        for (dirs.items) |d| gpa.free(d);
        dirs.deinit(gpa);
    }
    var root_dir = try Io.Dir.cwd().openDir(io, root, .{ .iterate = true });
    defer root_dir.close(io);
    var walker = try root_dir.walk(gpa);
    defer walker.deinit();

    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (!std.mem.eql(u8, entry.basename, "roc-bench.roc")) continue;
        if (std.mem.indexOf(u8, entry.path, ".upstream") != null) continue;
        if (std.mem.indexOf(u8, entry.path, ".git") != null) continue;
        const rel_dir = std.fs.path.dirname(entry.path) orelse "";
        const full_dir = if (rel_dir.len == 0)
            try gpa.dupe(u8, root)
        else
            try std.fs.path.join(gpa, &.{ root, rel_dir });
        try dirs.append(gpa, full_dir);
    }

    const slice = try dirs.toOwnedSlice(gpa);
    std.mem.sort([]const u8, slice, {}, struct {
        fn lessThan(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.lessThan);
    return slice;
}

const VirtualSuiteDesc = struct {
    name: []const u8,
    desc: []const u8,
};

const virtual_suites = [_]VirtualSuiteDesc{
    .{ .name = "core", .desc = "All suites except exercism-full (default coordinator set)" },
    .{ .name = "c-baseline", .desc = "All native apps paired with IdiomaticC + TunedC baselines" },
    .{ .name = "ct-mark", .desc = "Curated CTMark-style real multi-module apps + key CT stress" },
    .{ .name = "fe-ct", .desc = "Frontend/checker compile-time stress (compile-time check mode)" },
    .{ .name = "backend-ct", .desc = "Backend/codegen compile-time stress (compile-time app mode)" },
    .{ .name = "gameboy", .desc = "Headless Game Boy DMG emulators (rocboy_dmg, roc_ngb_emu_dmg)" },
    .{ .name = "concave", .desc = "Real-world Concave packages (analytics, auth, monitor)" },
    .{ .name = "all", .desc = "Every benchmark manifest on disk" },
};

fn suiteMatches(
    suite: []const u8,
    name: []const u8,
    mode: []const u8,
    has_c_baseline: bool,
    suite_filter: []const u8,
) bool {
    if (std.mem.eql(u8, suite, suite_filter)) return true;
    if (std.mem.eql(u8, suite_filter, "all")) return true;
    if (std.mem.eql(u8, suite_filter, "core")) {
        return !std.mem.eql(u8, suite, "exercism-full");
    }
    if (std.mem.eql(u8, suite_filter, "c-baseline")) {
        return has_c_baseline;
    }
    if (std.mem.eql(u8, suite_filter, "ct-mark")) {
        return std.mem.eql(u8, suite, "apps") or
            std.mem.eql(u8, name, "json_roundtrip") or
            std.mem.eql(u8, name, "derived_codecs_ct") or
            std.mem.eql(u8, name, "dag_modules_50");
    }
    if (std.mem.eql(u8, suite_filter, "fe-ct")) {
        return std.mem.eql(u8, suite, "compile-time") and std.mem.eql(u8, mode, "check");
    }
    if (std.mem.eql(u8, suite_filter, "backend-ct")) {
        return std.mem.eql(u8, suite, "compile-time") and std.mem.eql(u8, mode, "app");
    }
    if (std.mem.eql(u8, suite_filter, "gameboy")) {
        return std.mem.eql(u8, name, "rocboy_dmg") or std.mem.eql(u8, name, "roc_ngb_emu_dmg");
    }
    if (std.mem.eql(u8, suite_filter, "concave")) {
        return std.mem.startsWith(u8, name, "concave_");
    }
    return false;
}

fn manifestMatchesFilter(m: manifest_mod.Manifest, suite_filter: ?[]const u8, substr_filter: ?[]const u8) bool {
    if (suite_filter) |sf| {
        if (!suiteMatches(m.suite, m.name, m.mode, m.c_baseline != null, sf)) return false;
    }
    if (substr_filter) |qf| {
        if (std.mem.indexOf(u8, m.name, qf) == null and
            std.mem.indexOf(u8, m.archetype, qf) == null and
            std.mem.indexOf(u8, m.suite, qf) == null)
            return false;
    }
    return true;
}

/// What follows `label` on its line of an engine report, e.g. the verdict after `VERDICT:`.
fn reportField(report: []const u8, label: []const u8) []const u8 {
    var lines = std.mem.splitScalar(u8, report, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, label)) return std.mem.trim(u8, line[label.len..], " \r");
    }
    return "";
}

fn queryEngine(
    gpa: Allocator,
    io: Io,
    opts: GlobalOpts,
    cmd: []const u8,
    arg1: []const u8,
    arg2: []const u8,
) !engine_bridge.EngineResult {
    if (opts.url) |url| {
        const payload = try std.fmt.allocPrint(gpa, "CMD|{s}|{s}|{s}\n", .{ cmd, arg1, arg2 });
        defer gpa.free(payload);
        const resp = try client.postText(gpa, io, url, "/api/query", payload);
        return .{ .output = resp.body, .exit_code = resp.exit_code };
    } else {
        var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin, opts.opt);
        defer store.deinit();
        return engine_bridge.runEngine(gpa, io, opts.engine_bin, &store, cmd, arg1, arg2);
    }
}

fn escapeJsTemplateLiteral(gpa: Allocator, input: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    for (input) |c| {
        switch (c) {
            '\\' => try out.appendSlice(gpa, "\\\\"),
            '`' => try out.appendSlice(gpa, "\\`"),
            '$' => try out.appendSlice(gpa, "\\$"),
            else => try out.append(gpa, c),
        }
    }
    return out.toOwnedSlice(gpa);
}

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;

    runner.host_home = init.environ_map.get("HOME");
    runner.host_path = init.environ_map.get("PATH");

    // Collect CLI arguments into a clean slice
    var raw_args: std.ArrayList([]const u8) = .empty;
    defer raw_args.deinit(gpa);
    var arg_it = try init.minimal.args.iterateAllocator(gpa);
    defer arg_it.deinit();
    _ = arg_it.next(); // program name
    while (arg_it.next()) |a| try raw_args.append(gpa, a);

    var opts: GlobalOpts = .{};
    if (init.environ_map.get("ROC_BENCH_URL")) |u| opts.url = u;
    if (init.environ_map.get("ROC_BIN")) |r| opts.roc_bin = r;
    if (init.environ_map.get("ROC_BENCH_ENGINE")) |e| opts.engine_bin = e;

    // Strip global flags and collect positional + command-specific args
    var cmd_args: std.ArrayList([]const u8) = .empty;
    defer cmd_args.deinit(gpa);
    var i: usize = 0;
    while (i < raw_args.items.len) : (i += 1) {
        const a = raw_args.items[i];
        if (std.mem.eql(u8, a, "--url") and i + 1 < raw_args.items.len) {
            opts.url = raw_args.items[i + 1];
            i += 1;
        } else if (std.mem.eql(u8, a, "--data-dir") and i + 1 < raw_args.items.len) {
            opts.data_dir = raw_args.items[i + 1];
            opts.data_dir_explicit = true;
            i += 1;
        } else if (std.mem.eql(u8, a, "--opt") and i + 1 < raw_args.items.len) {
            opts.opt = raw_args.items[i + 1];
            i += 1;
        } else if (std.mem.startsWith(u8, a, "--opt=")) {
            opts.opt = a["--opt=".len..];
        } else if (std.mem.eql(u8, a, "--roc-bin") and i + 1 < raw_args.items.len) {
            opts.roc_bin = raw_args.items[i + 1];
            i += 1;
        } else if (std.mem.eql(u8, a, "--engine-bin") and i + 1 < raw_args.items.len) {
            opts.engine_bin = raw_args.items[i + 1];
            i += 1;
        } else if (std.mem.eql(u8, a, "--web-dir") and i + 1 < raw_args.items.len) {
            opts.web_dir = raw_args.items[i + 1];
            i += 1;
        } else if (std.mem.eql(u8, a, "--allow-debug-compiler")) {
            opts.allow_debug_compiler = true;
        } else if (std.mem.eql(u8, a, "--no-sandbox")) {
            runner.disable_sandbox = true;
        } else {
            try cmd_args.append(gpa, a);
        }
    }

    if (!runner.isOptLevel(opts.opt)) {
        const msg = try std.fmt.allocPrint(gpa, "error: unknown --opt level '{s}'. A benchmark is built with one of: speed, size, native, dev.\n", .{opts.opt});
        defer gpa.free(msg);
        writeStderr(io, msg);
        return 1;
    }

    if (cmd_args.items.len == 0) {
        printHelp(io);
        return 0;
    }

    const cmd = cmd_args.items[0];
    const rest = cmd_args.items[1..];

    if (std.mem.eql(u8, cmd, "help") or std.mem.eql(u8, cmd, "--help") or std.mem.eql(u8, cmd, "-h")) {
        printHelp(io);
        return 0;
    }

    // -------------------------------------------------------------------------
    // COORDINATOR START
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "coordinator") and rest.len > 0 and std.mem.eql(u8, rest[0], "reset")) {
        const url = opts.url orelse {
            writeStderr(io, "error: coordinator reset needs --url (or ROC_BENCH_URL). A local coordinator is reset by deleting its data directory.\n");
            return 1;
        };
        const confirmed = hasFlag(rest, "--yes");
        const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), true);
        defer if (tok) |t| gpa.free(t);
        const payload = try std.fmt.allocPrint(gpa, "RESET|{s}|{s}\n", .{
            if (confirmed) "confirm" else "dry-run",
            if (hasFlag(rest, "--main")) "main" else "",
        });
        defer gpa.free(payload);
        var resp = try client.postTextAuth(gpa, io, url, "/api/admin/reset", payload, tok);
        defer resp.deinit(gpa);
        if (resp.status == .not_found) {
            writeStderr(io, "error: this coordinator has no reset. A local one is reset by deleting its data directory.\n");
            return 1;
        }
        if (resp.status != .ok) {
            writeStderr(io, resp.body);
            return 1;
        }
        // `WOULD_RESET|variants=2|...` or `OK|reset|variants=2|...`
        const line = std.mem.trim(u8, resp.body, " \r\n");
        const counts_at = (std.mem.indexOf(u8, line, "variants=") orelse line.len);
        const counts = try gpa.dupe(u8, line[counts_at..]);
        defer gpa.free(counts);
        std.mem.replaceScalar(u8, counts, '|', ' ');
        const msg = if (confirmed)
            try std.fmt.allocPrint(gpa, "RESET: removed {s}\n", .{counts})
        else
            try std.fmt.allocPrint(gpa, "WOULD REMOVE: {s}\nNothing was changed. Pass --yes to do it; it cannot be undone.\n", .{counts});
        defer gpa.free(msg);
        writeStdout(io, msg);
        return 0;
    }

    if (std.mem.eql(u8, cmd, "coordinator")) {
        const host = findFlagValue(rest, "--host") orelse "127.0.0.1";
        const port_s = findFlagValue(rest, "--port") orelse "8787";
        const port = std.fmt.parseInt(u16, port_s, 10) catch 8787;
        try coordinator.serve(gpa, io, .{
            .host = host,
            .port = port,
            .data_dir = opts.data_dir,
            .engine_bin = opts.engine_bin,
            .web_dir = opts.web_dir,
            .default_roc_bin = opts.roc_bin,
            .default_opt = opts.opt,
        });
        return 0;
    }

    // -------------------------------------------------------------------------
    // GAPS / ASK / PROFILES / EXPORT-SNAPSHOT / UPDATE-SITE
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "gaps")) {
        var er = try queryEngine(gpa, io, opts, "gaps", "", "");
        defer er.deinit(gpa);
        writeStdout(io, er.output);
        return er.exit_code;
    }

    if (std.mem.eql(u8, cmd, "ask")) {
        const target = findFlagValue(rest, "--for") orelse findFlagValue(rest, "--repo") orelse "arm64-prod";
        var er = try queryEngine(gpa, io, opts, "ask", target, "");
        defer er.deinit(gpa);
        writeStdout(io, er.output);
        return er.exit_code;
    }

    if (std.mem.eql(u8, cmd, "profiles")) {
        const cnt = findFlagValue(rest, "--count") orelse "3";
        var er = try queryEngine(gpa, io, opts, "profiles", cnt, "");
        defer er.deinit(gpa);
        writeStdout(io, er.output);
        return er.exit_code;
    }

    if (std.mem.eql(u8, cmd, "export-snapshot")) {
        var er = try queryEngine(gpa, io, opts, "export-snapshot", "", "");
        defer er.deinit(gpa);
        writeStdout(io, er.output);
        return er.exit_code;
    }

    if (std.mem.eql(u8, cmd, "update-site")) {
        var er = try queryEngine(gpa, io, opts, "export-snapshot", "", "");
        defer er.deinit(gpa);
        try Io.Dir.cwd().createDirPath(io, opts.web_dir);
        const snap_path = try std.fs.path.join(gpa, &.{ opts.web_dir, "snapshot.txt" });
        defer gpa.free(snap_path);
        const js_path = try std.fs.path.join(gpa, &.{ opts.web_dir, "snapshot_data.js" });
        defer gpa.free(js_path);
        try Io.Dir.cwd().writeFile(io, .{ .sub_path = snap_path, .data = er.output });
        const escaped = try escapeJsTemplateLiteral(gpa, er.output);
        defer gpa.free(escaped);
        const js = try std.fmt.allocPrint(gpa, "window.ROC_BENCH_SNAPSHOT = `\n{s}`;\n", .{escaped});
        defer gpa.free(js);
        try Io.Dir.cwd().writeFile(io, .{ .sub_path = js_path, .data = js });
        const msg = try std.fmt.allocPrint(gpa, "Updated {s} and {s}\n", .{ snap_path, js_path });
        defer gpa.free(msg);
        writeStdout(io, msg);
        return 0;
    }

    // -------------------------------------------------------------------------
    // MILESTONE
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "milestone")) {
        const sub = if (rest.len > 0) rest[0] else "status";
        if (std.mem.eql(u8, sub, "set") and rest.len >= 4) {
            const id = rest[1];
            const title = rest[2];
            const ratio_s = rest[3];
            const ratio = std.fmt.parseFloat(f64, ratio_s) catch 1.0;
            if (opts.url) |url| {
                const payload = try std.fmt.allocPrint(gpa, "MILESTONE|{s}|{s}|{d:.3}\n", .{ id, title, ratio });
                defer gpa.free(payload);
                const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), true);
                defer if (tok) |t| gpa.free(t);
                var resp = try client.postTextAuth(gpa, io, url, "/api/milestone/set", payload, tok);
                defer resp.deinit(gpa);
                writeStdout(io, resp.body);
                return resp.exit_code;
            } else {
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin, opts.opt);
                defer store.deinit();
                try store.setMilestone(io, id, title, ratio);
                writeStdout(io, "OK|milestone updated\n");
                return 0;
            }
        } else {
            var er = try queryEngine(gpa, io, opts, "gaps", "", "");
            defer er.deinit(gpa);
            writeStdout(io, er.output);
            return er.exit_code;
        }
    }

    // -------------------------------------------------------------------------
    // PASSES — Query Compiler Pass ROI Matrix or Per-Repo Attribution
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "passes")) {
        const repo_f = findFlagValue(rest, "--repo");
        const pass_f = findFlagValue(rest, "--pass");
        const sha_f = findFlagValue(rest, "--git-sha");

        var raw_text: []u8 = undefined;
        if (opts.url) |url| {
            var q: Io.Writer.Allocating = .init(gpa);
            defer q.deinit();
            try q.writer.writeAll("/api/pass-audit/list?");
            var first = true;
            if (sha_f) |s| {
                const enc = try client.urlEncode(gpa, s);
                defer gpa.free(enc);
                try q.writer.print("git_sha={s}", .{enc});
                first = false;
            }
            if (repo_f) |r| {
                const enc = try client.urlEncode(gpa, r);
                defer gpa.free(enc);
                if (!first) try q.writer.writeByte('&');
                try q.writer.print("repo={s}", .{enc});
                first = false;
            }
            if (pass_f) |p| {
                const enc = try client.urlEncode(gpa, p);
                defer gpa.free(enc);
                if (!first) try q.writer.writeByte('&');
                try q.writer.print("pass={s}", .{enc});
            }
            var resp = try client.getText(gpa, io, url, q.writer.buffered());
            defer resp.deinit(gpa);
            if (resp.status == .not_found) {
                writeStderr(io, "error: this coordinator keeps no pass audits; only the hosted one does.\nRead the audits `roc-bench pass-audit` wrote locally by leaving out --url.\n");
                return 1;
            }
            if (resp.status != .ok) {
                writeStderr(io, resp.body);
                return 1;
            }
            raw_text = try gpa.dupe(u8, resp.body);
        } else {
            const local_path = try std.fs.path.join(gpa, &.{ opts.data_dir, "pass_audits.log" });
            defer gpa.free(local_path);
            raw_text = Io.Dir.cwd().readFileAlloc(io, local_path, gpa, .limited(64 * 1024 * 1024)) catch try gpa.dupe(u8, "");
        }
        defer gpa.free(raw_text);

        var recs = try pass_audit.parseWireRecords(gpa, raw_text);
        defer {
            for (recs.items) |*r| r.deinit(gpa);
            recs.deinit(gpa);
        }

        // Apply --git-sha and --pass filters consistently in local mode as well
        var filtered: std.ArrayList(pass_audit.AuditRecord) = .empty;
        defer filtered.deinit(gpa);
        for (recs.items) |r| {
            if (sha_f) |s| if (!std.mem.eql(u8, s, "all") and !std.mem.eql(u8, r.git_sha, s)) continue;
            if (pass_f) |p| if (!std.mem.eql(u8, r.pass_name, p)) continue;
            try filtered.append(gpa, r);
        }

        const report = if (repo_f) |rn|
            try pass_audit.renderRepoBreakdown(gpa, filtered.items, rn)
        else
            try pass_audit.renderSummaryReport(gpa, filtered.items);
        defer gpa.free(report);
        writeStdout(io, report);
        return 0;
    }

    // -------------------------------------------------------------------------
    // PASS-AUDIT — Fast 3-Tier Leave-One-Out Compiler Pass Attribution
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "pass-audit")) {
        const compiler = findFlagValue(rest, "--compiler") orelse opts.roc_bin;
        const root = findFlagValue(rest, "--root") orelse "benchmarks";
        const suite_filter = findFlagValue(rest, "--suite");
        const repo_arg = findFlagValue(rest, "--repo");
        const pass_filter = findFlagValue(rest, "--pass");
        const substr_filter = findFlagValue(rest, "--filter");
        const pairs = std.fmt.parseInt(u64, findFlagValue(rest, "--pairs") orelse "2", 10) catch 2;

        // Coordinator pass-audit records do not carry an opt level, so only
        // default (--opt=speed) audits are uploaded to a remote coordinator.
        if (opts.url != null and !hasFlag(rest, "--local-only") and !std.mem.eql(u8, opts.opt, runner.default_opt)) {
            writeStderr(io, "error: coordinator pass-audit upload supports --opt=speed only; pass --local-only (or omit --url) for other --opt levels.\n");
            return 1;
        }

        runner.checkCompilerBuildMode(gpa, io, compiler, opts.allow_debug_compiler) catch |err| {
            if (err == error.DebugCompilerRejected) {
                writeStderr(io, "error: refusing to run pass-audit with a Debug roc compiler.\nBuild with: zig build roc -Doptimize=ReleaseFast -Ddev-diagnostics\n");
                return 1;
            }
            return err;
        };

        const git_sha = if (findFlagValue(rest, "--git-sha")) |s| try gpa.dupe(u8, s) else try artifacts.detectGitSha(gpa, io, compiler);
        defer gpa.free(git_sha);
        const target = findFlagValue(rest, "--target") orelse artifacts.hostTarget();

        var target_dirs: std.ArrayList([]u8) = .empty;
        defer {
            for (target_dirs.items) |d| gpa.free(d);
            target_dirs.deinit(gpa);
        }

        if (repo_arg) |ra| {
            const probe = try std.fs.path.join(gpa, &.{ ra, "roc-bench.roc" });
            defer gpa.free(probe);
            const is_direct = blk: {
                const f = Io.Dir.cwd().openFile(io, probe, .{}) catch break :blk false;
                f.close(io);
                break :blk true;
            };
            if (is_direct) {
                try target_dirs.append(gpa, try gpa.dupe(u8, ra));
            } else {
                const all_dirs = try discoverBenchDirs(gpa, io, root);
                defer {
                    for (all_dirs) |d| gpa.free(d);
                    gpa.free(all_dirs);
                }
                for (all_dirs) |d| {
                    var bm = manifest_mod.loadFromDir(gpa, io, d) catch continue;
                    const matched = std.mem.eql(u8, bm.name, ra);
                    bm.deinit(gpa);
                    if (matched) {
                        try target_dirs.append(gpa, try gpa.dupe(u8, d));
                        break;
                    }
                }
            }
        } else {
            const all_dirs = try discoverBenchDirs(gpa, io, root);
            defer {
                for (all_dirs) |d| gpa.free(d);
                gpa.free(all_dirs);
            }
            const eff_suite = suite_filter orelse "beat-c";
            for (all_dirs) |d| {
                var bm = manifest_mod.loadFromDir(gpa, io, d) catch continue;
                const keep = std.mem.eql(u8, bm.mode, "app") and manifestMatchesFilter(bm, eff_suite, substr_filter);
                bm.deinit(gpa);
                if (keep) try target_dirs.append(gpa, try gpa.dupe(u8, d));
            }
        }

        if (target_dirs.items.len == 0) {
            writeStderr(io, "error: no matching app benchmarks found for pass-audit\n");
            return 1;
        }

        var all_records: std.ArrayList(pass_audit.AuditRecord) = .empty;
        defer {
            for (all_records.items) |*r| r.deinit(gpa);
            all_records.deinit(gpa);
        }

        var wire_batch: Io.Writer.Allocating = .init(gpa);
        defer wire_batch.deinit();

        try Io.Dir.cwd().createDirPath(io, opts.data_dir);
        const local_path = try std.fs.path.join(gpa, &.{ opts.data_dir, "pass_audits.log" });
        defer gpa.free(local_path);

        for (target_dirs.items, 0..) |dir, idx| {
            var m = try manifest_mod.loadFromDir(gpa, io, dir);
            defer m.deinit(gpa);

            const hdr = try std.fmt.allocPrint(gpa, "[{d}/{d}] auditing passes on {s} ({s})...\n", .{ idx + 1, target_dirs.items.len, m.name, dir });
            defer gpa.free(hdr);
            writeStderr(io, hdr);

            const scratch = try std.fmt.allocPrint(gpa, "/tmp/roc-bench-pass-audit-{s}", .{m.name});
            defer gpa.free(scratch);
            defer Io.Dir.cwd().deleteTree(io, scratch) catch {};

            var recs = pass_audit.auditBenchmark(gpa, io, compiler, opts.opt, dir, m, pass_filter, pairs, scratch, git_sha, target) catch |err| {
                if (err == error.PassStatsNotSupported) {
                    writeStderr(io, "error: compiler did not emit PASS| lines for ROC_PASS_STATS=1.\nBuild a diagnostic ReleaseFast compiler with:\n  zig build roc -Doptimize=ReleaseFast -Ddev-diagnostics\n");
                    return 1;
                }
                return err;
            };
            defer recs.deinit(gpa);

            var repo_wire: Io.Writer.Allocating = .init(gpa);
            defer repo_wire.deinit();
            for (recs.items) |rec| {
                const wline = try rec.formatWireLine(gpa);
                defer gpa.free(wline);
                try wire_batch.writer.writeAll(wline);
                try repo_wire.writer.writeAll(wline);
                try all_records.append(gpa, rec);
            }

            // Append incrementally after each repo so previous pass-audit runs are preserved.
            if (repo_wire.writer.buffered().len > 0) {
                var lf = try Io.Dir.cwd().createFile(io, local_path, .{ .truncate = false });
                defer lf.close(io);
                const lst = try lf.stat(io);
                try lf.writePositionalAll(io, repo_wire.writer.buffered(), lst.size);
            }
        }

        // Upload to coordinator if URL configured (unless --local-only)
        if (opts.url) |url| {
            if (!hasFlag(rest, "--local-only")) {
                const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), false);
                defer if (tok) |t| gpa.free(t);
                var resp = try client.postTextAuth(gpa, io, url, "/api/pass-audit/submit", wire_batch.writer.buffered(), tok);
                defer resp.deinit(gpa);
                const note = try std.fmt.allocPrint(gpa, "UPLOADED PASS AUDIT: {s}\n", .{std.mem.trim(u8, resp.body, " \r\n")});
                defer gpa.free(note);
                writeStderr(io, note);
            }
        }

        const report = if (target_dirs.items.len == 1 and all_records.items.len > 0)
            try pass_audit.renderRepoBreakdown(gpa, all_records.items, all_records.items[0].repo)
        else
            try pass_audit.renderSummaryReport(gpa, all_records.items);
        defer gpa.free(report);
        writeStdout(io, report);
        return 0;
    }

    // -------------------------------------------------------------------------
    // AUTH (set) — Save Coordinator Auth Tokens (~/.config/roc-bench/credentials)
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "auth")) {
        const sub = if (rest.len > 0) rest[0] else "status";
        if (std.mem.eql(u8, sub, "set")) {
            const admin_tok = findFlagValue(rest, "--admin");
            const upload_tok = findFlagValue(rest, "--upload");
            if (admin_tok == null and upload_tok == null) {
                writeStderr(io, "usage: roc-bench auth set [--admin TOKEN] [--upload TOKEN]\n");
                return 1;
            }
            const p = try artifacts.saveCredentials(gpa, io, init.environ_map, admin_tok, upload_tok);
            defer gpa.free(p);
            const msg = try std.fmt.allocPrint(gpa, "AUTH SAVED: {s} (mode 0600)\n", .{p});
            defer gpa.free(msg);
            writeStdout(io, msg);
            return 0;
        } else {
            const admin_tok = try artifacts.resolveToken(gpa, io, init.environ_map, null, true);
            defer if (admin_tok) |t| gpa.free(t);
            const upload_tok = try artifacts.resolveToken(gpa, io, init.environ_map, null, false);
            defer if (upload_tok) |t| gpa.free(t);
            const msg = try std.fmt.allocPrint(
                gpa,
                "AUTH STATUS:  admin={s}  upload={s}\n",
                .{ if (admin_tok != null) "configured" else "unset", if (upload_tok != null) "configured" else "unset" },
            );
            defer gpa.free(msg);
            writeStdout(io, msg);
            return 0;
        }
    }

    // -------------------------------------------------------------------------
    // BIN (path | publish | ls | gc) — Prebuilt ReleaseFast Binary Cache & R2 Sync
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "bin")) {
        const sub = if (rest.len > 0) rest[0] else "ls";
        if (std.mem.eql(u8, sub, "gc")) {
            const keep_s = findFlagValue(rest, "--keep-gb") orelse "5";
            const keep_gb = std.fmt.parseFloat(f64, keep_s) catch 5.0;
            const res = try artifacts.gcCache(gpa, io, init.environ_map, keep_gb);
            const msg = try std.fmt.allocPrint(
                gpa,
                "CACHE GC: removed={d}  freed={d:.1} MB  remaining={d:.1} MB (budget={d:.1} GB)\n",
                .{
                    res.removed,
                    @as(f64, @floatFromInt(res.freed_bytes)) / (1024.0 * 1024.0),
                    @as(f64, @floatFromInt(res.remaining_bytes)) / (1024.0 * 1024.0),
                    keep_gb,
                },
            );
            defer gpa.free(msg);
            writeStdout(io, msg);
            return 0;
        }

        const url = opts.url orelse {
            writeStderr(io, "error: `roc-bench bin` requires --url <coordinator_url> (or ROC_BENCH_URL)\n");
            return 1;
        };

        if (std.mem.eql(u8, sub, "path")) {
            const ref = if (rest.len > 1 and !std.mem.startsWith(u8, rest[1], "-")) rest[1] else "main";
            const target = findFlagValue(rest, "--target");
            var res = artifacts.resolveAndFetch(gpa, io, init.environ_map, url, ref, target) catch |err| {
                const em = try std.fmt.allocPrint(
                    gpa,
                    "error: could not fetch prebuilt binary for '{s}' ({s}): {s}\n  Check available binaries with: roc-bench bin ls\n",
                    .{ ref, target orelse artifacts.hostTarget(), @errorName(err) },
                );
                defer gpa.free(em);
                writeStderr(io, em);
                return 1;
            };
            defer res.deinit(gpa);
            if (!res.cache_hit) {
                const note = try std.fmt.allocPrint(
                    gpa,
                    "downloaded {s} ({s}, {d:.1} MB {s}, blake3={s}) -> {s}\n",
                    .{
                        res.variant_name,
                        res.target,
                        @as(f64, @floatFromInt(res.compressed_bytes)) / (1024.0 * 1024.0),
                        res.encoding,
                        res.blake3[0..@min(res.blake3.len, 12)],
                        res.local_path,
                    },
                );
                defer gpa.free(note);
                writeStderr(io, note);
            }
            const out = try std.fmt.allocPrint(gpa, "{s}\n", .{res.local_path});
            defer gpa.free(out);
            writeStdout(io, out);
            return 0;
        } else if (std.mem.eql(u8, sub, "publish")) {
            const ref = if (rest.len > 1 and !std.mem.startsWith(u8, rest[1], "-")) rest[1] else "main";
            const compiler = findFlagValue(rest, "--compiler") orelse opts.roc_bin;
            const target = findFlagValue(rest, "--target") orelse artifacts.hostTarget();
            const git_sha = findFlagValue(rest, "--git-sha");

            runner.checkCompilerBuildMode(gpa, io, compiler, opts.allow_debug_compiler) catch |err| {
                if (err == error.DebugCompilerRejected) {
                    writeStderr(io, "error: refusing to publish Debug roc compiler.\nBuild with ReleaseFast, or pass --allow-debug-compiler for testing.\n");
                    return 1;
                }
                return err;
            };

            const vid: u64 = if (std.mem.eql(u8, ref, "main"))
                0
            else
                std.fmt.parseInt(u64, ref, 10) catch {
                    writeStderr(io, "error: publish target must be 'main' or a numeric variant id\n");
                    return 1;
                };

            const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), true);
            defer if (tok) |t| gpa.free(t);

            var up = try artifacts.uploadAndRegister(
                gpa,
                io,
                init.environ_map,
                url,
                vid,
                "keep",
                target,
                compiler,
                git_sha,
                "-",
                opts.opt,
                tok,
            );
            defer up.deinit(gpa);

            const msg = try std.fmt.allocPrint(
                gpa,
                "PUBLISHED BINARY: variant={s} (id={d})  target={s}  size={d:.1} MB ({s})  deduped={}\nBINARY BLAKE3:    {s}\n\nnext:\n  roc-bench bin path {s}\n",
                .{
                    ref,
                    vid,
                    up.target,
                    @as(f64, @floatFromInt(up.compressed_bytes)) / (1024.0 * 1024.0),
                    up.encoding,
                    up.deduped,
                    up.blake3,
                    ref,
                },
            );
            defer gpa.free(msg);
            writeStdout(io, msg);
            return 0;
        } else if (std.mem.eql(u8, sub, "ls")) {
            const ref = if (rest.len > 1 and !std.mem.startsWith(u8, rest[1], "-")) rest[1] else "";
            const path = if (ref.len > 0) blk: {
                const enc = try client.urlEncode(gpa, ref);
                defer gpa.free(enc);
                break :blk try std.fmt.allocPrint(gpa, "/api/artifacts/list?ref={s}", .{enc});
            } else try gpa.dupe(u8, "/api/artifacts/list");
            defer gpa.free(path);
            var resp = try client.getText(gpa, io, url, path);
            defer resp.deinit(gpa);
            if (resp.status != .ok) {
                writeStderr(io, resp.body);
                return 1;
            }
            writeStdout(io, "PREBUILT COMPILER BINARIES (R2, $0 egress):\n");
            writeStdout(io, "  VID | NAME                   | TARGET       | GIT_SHA  | SIZE     | ENC  | BLAKE3\n");
            writeStdout(io, "  ----+------------------------+--------------+----------+----------+------+-------------\n");
            var lines = std.mem.splitScalar(u8, resp.body, '\n');
            var count: usize = 0;
            while (lines.next()) |raw| {
                const line = std.mem.trim(u8, raw, " \r\n");
                if (!std.mem.startsWith(u8, line, "ARTIFACT|")) continue;
                var it = std.mem.splitScalar(u8, line, '|');
                _ = it.next(); // ARTIFACT
                const vid_s = it.next() orelse "0";
                const vname = it.next() orelse "-";
                const tgt = it.next() orelse "-";
                const b3 = it.next() orelse "-";
                const sha = it.next() orelse "-";
                const enc = it.next() orelse "-";
                const sz = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
                const row = try std.fmt.allocPrint(
                    gpa,
                    "  {s: <3} | {s: <22} | {s: <12} | {s: <8} | {d: >5.1} MB | {s: <4} | {s}\n",
                    .{
                        vid_s,
                        vname[0..@min(vname.len, 22)],
                        tgt,
                        sha[0..@min(sha.len, 8)],
                        @as(f64, @floatFromInt(sz)) / (1024.0 * 1024.0),
                        enc,
                        b3[0..@min(b3.len, 12)],
                    },
                );
                defer gpa.free(row);
                writeStdout(io, row);
                count += 1;
            }
            if (count == 0) {
                writeStdout(io, "  (none yet — publish main with: roc-bench bin publish main --compiler <ReleaseFast roc>)\n");
            }
            return 0;
        }
    }

    // -------------------------------------------------------------------------
    // ROUND (One Local Optimization Round: Candidate vs Base, Every Benchmark Once)
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "round")) {
        const round_value_flags = [_][]const u8{ "--compiler", "--base", "--base-opt", "--suite", "--repo", "--filter", "--root", "--pairs", "--author", "--scope" };
        const name = firstPositional(rest, &round_value_flags) orelse "round";
        const cand: runner.Compiler = .{ .bin = findFlagValue(rest, "--compiler") orelse opts.roc_bin, .opt = opts.opt };
        const base: runner.Compiler = .{
            .bin = findFlagValue(rest, "--base") orelse cand.bin,
            .opt = findFlagValue(rest, "--base-opt") orelse opts.opt,
        };
        if (!runner.isOptLevel(base.opt)) {
            writeStderr(io, "error: unknown --base-opt level. A benchmark is built with one of: speed, size, native, dev.\n");
            return 1;
        }
        if (try rejectDebugCompiler(gpa, io, cand.bin, opts.allow_debug_compiler)) return 1;
        if (try rejectDebugCompiler(gpa, io, base.bin, opts.allow_debug_compiler)) return 1;

        const root = findFlagValue(rest, "--root") orelse "benchmarks";
        const substr_filter = findFlagValue(rest, "--filter");
        var repo_args = try collectFlagValues(gpa, rest, "--repo");
        defer repo_args.deinit(gpa);
        var suite_args = try collectFlagValues(gpa, rest, "--suite");
        defer suite_args.deinit(gpa);
        if (repo_args.items.len == 0 and suite_args.items.len == 0) try suite_args.append(gpa, "beat-c");

        var bench_dirs: std.ArrayList([]u8) = .empty;
        defer {
            for (bench_dirs.items) |d| gpa.free(d);
            bench_dirs.deinit(gpa);
        }
        {
            const all_dirs = try discoverBenchDirs(gpa, io, root);
            defer {
                for (all_dirs) |d| gpa.free(d);
                gpa.free(all_dirs);
            }
            for (all_dirs) |d| {
                var bm = manifest_mod.loadFromDir(gpa, io, d) catch continue;
                defer bm.deinit(gpa);
                const named = for (repo_args.items) |ra| {
                    if (std.mem.eql(u8, bm.name, ra)) break true;
                } else false;
                const in_suite = for (suite_args.items) |sa| {
                    if (manifestMatchesFilter(bm, sa, substr_filter)) break true;
                } else false;
                if (named or in_suite) try bench_dirs.append(gpa, try gpa.dupe(u8, d));
            }
            // A --repo that names a directory holding a manifest, wherever it is.
            for (repo_args.items) |ra| {
                const probe = try std.fs.path.join(gpa, &.{ ra, "roc-bench.roc" });
                defer gpa.free(probe);
                Io.Dir.cwd().access(io, probe, .{}) catch continue;
                const already = for (bench_dirs.items) |d| {
                    if (std.mem.eql(u8, d, ra)) break true;
                } else false;
                if (!already) try bench_dirs.append(gpa, try gpa.dupe(u8, ra));
            }
        }
        if (bench_dirs.items.len == 0) {
            writeStderr(io, "error: no benchmark matches. List them with `roc-bench suite list`.\n");
            return 1;
        }

        // Without --data-dir, a round's store is the one for its base: the
        // base's noise calibration and C anchors are measured once and every
        // later candidate against that base reuses them.
        const store_dir = if (opts.data_dir_explicit)
            try gpa.dupe(u8, opts.data_dir)
        else blk: {
            const base_hash = crypto.blake3FileHex(gpa, io, base.bin) catch {
                const msg = try std.fmt.allocPrint(gpa, "error: cannot read the base compiler {s}\n", .{base.bin});
                defer gpa.free(msg);
                writeStderr(io, msg);
                return 1;
            };
            const leaf = try std.fmt.allocPrint(gpa, "{s}-{s}", .{ base_hash[0..12], base.opt });
            defer gpa.free(leaf);
            break :blk try std.fs.path.join(gpa, &.{ opts.data_dir, "rounds", leaf });
        };
        defer gpa.free(store_dir);

        return round.run(gpa, io, .{
            .name = name,
            .cand = cand,
            .base = base,
            .author = findFlagValue(rest, "--author") orelse (init.environ_map.get("USER") orelse "dev"),
            .scope = findFlagValue(rest, "--scope") orelse runner.detectCompilerScope(gpa, io, cand.bin),
            .store_dir = store_dir,
            .engine_bin = opts.engine_bin,
            .bench_dirs = bench_dirs.items,
            // Five pairs, where a fleet job runs three: a round is one deliberate evaluation, and
            // the interval a mean of n pairs earns narrows fast over the first few (t quantile
            // 4.3 at three pairs, 2.8 at five).
            .pairs = std.fmt.parseInt(u64, findFlagValue(rest, "--pairs") orelse "5", 10) catch 5,
            .with_aa = !hasFlag(rest, "--no-aa"),
            .with_c = !hasFlag(rest, "--no-c"),
            .keep_scratch = hasFlag(rest, "--keep-scratch"),
        });
    }

    // -------------------------------------------------------------------------
    // TRY (Unmerged Local Commit -> Tier-1 Cloud / Self-Only)
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "try")) {
        const try_value_flags = [_][]const u8{ "--compiler", "--author", "--scope", "--target", "--token", "--git-sha", "--poll-secs", "--wait-secs" };
        const name = firstPositional(rest, &try_value_flags) orelse "try-local";
        const compiler = findFlagValue(rest, "--compiler") orelse opts.roc_bin;
        const author = findFlagValue(rest, "--author") orelse (init.environ_map.get("USER") orelse "dev");
        if (optUnsupportedByCoordinator(gpa, io, opts)) return 1;
        const scope = if (hasFlag(rest, "--cross-arch"))
            "boundary"
        else if (findFlagValue(rest, "--scope")) |s|
            s
        else
            runner.detectCompilerScope(gpa, io, compiler);

        runner.checkCompilerBuildMode(gpa, io, compiler, opts.allow_debug_compiler) catch |err| {
            if (err == error.DebugCompilerRejected) {
                writeStderr(io, "error: refusing to submit Debug roc compiler for performance benchmarking.\nBuild with ReleaseFast, or pass --allow-debug-compiler for correctness testing.\n");
                return 1;
            }
            return err;
        };

        const bin_hash = try crypto.blake3FileHex(gpa, io, compiler);
        const payload = try std.fmt.allocPrint(
            gpa,
            "VARIANT|{s}|try|tier1|-|{s}|{s}|{s}|-|{s}|{s}\n",
            .{ name, author, compiler, &bin_hash, scope, opts.opt },
        );
        defer gpa.free(payload);

        var vid_str: []u8 = undefined;
        var uploaded_note: []u8 = try gpa.dupe(u8, "local-only");
        defer gpa.free(uploaded_note);

        if (opts.url) |url| {
            const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), false);
            defer if (tok) |t| gpa.free(t);
            var resp = try client.postTextAuth(gpa, io, url, "/api/variants/register", payload, tok);
            defer resp.deinit(gpa);
            const trimmed = std.mem.trim(u8, resp.body, " \r\n");
            if (resp.status != .ok or !std.mem.startsWith(u8, trimmed, "OK|")) {
                writeStderr(io, resp.body);
                return 1;
            }
            vid_str = try gpa.dupe(u8, trimmed["OK|".len..]);

            if (!hasFlag(rest, "--local-only")) {
                const vid_num = std.fmt.parseInt(u64, vid_str, 10) catch 0;
                const target = findFlagValue(rest, "--target") orelse artifacts.hostTarget();
                if (artifacts.uploadAndRegister(
                    gpa,
                    io,
                    init.environ_map,
                    url,
                    vid_num,
                    "try",
                    target,
                    compiler,
                    findFlagValue(rest, "--git-sha"),
                    "-",
                    opts.opt,
                    tok,
                )) |up_val| {
                    var up = up_val;
                    defer up.deinit(gpa);
                    gpa.free(uploaded_note);
                    uploaded_note = try std.fmt.allocPrint(
                        gpa,
                        "uploaded ({s}, {d:.1} MB {s}, deduped={})",
                        .{ up.target, @as(f64, @floatFromInt(up.compressed_bytes)) / (1024.0 * 1024.0), up.encoding, up.deduped },
                    );
                } else |err| {
                    const warn = try std.fmt.allocPrint(gpa, "warning: artifact upload skipped ({s}); pass --local-only to suppress\n", .{@errorName(err)});
                    defer gpa.free(warn);
                    writeStderr(io, warn);
                }
            }
        } else {
            var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin, opts.opt);
            defer store.deinit();
            const vid = try store.addVariant(io, name, "try", "tier1", "-", author, compiler, &bin_hash, "-", scope, opts.opt);
            vid_str = try std.fmt.allocPrint(gpa, "{d}", .{vid});
        }
        defer gpa.free(vid_str);

        const out = try std.fmt.allocPrint(
            gpa,
            "SUBMITTED TRY: id={s}  name={s}  opt={s}  scope={s}  trust=tier1 (cloud-sandbox + self-only workers)\nBINARY BLAKE3: {s}\nARTIFACT:      {s}\n\nnext:\n  roc-bench worker start --once\n  roc-bench pr status {s}\n",
            .{ vid_str, name, opts.opt, scope, &bin_hash, uploaded_note, vid_str },
        );
        defer gpa.free(out);
        writeStdout(io, out);

        if (hasFlag(rest, "--wait")) {
            if (opts.url == null) {
                // `try` registers the variant and measures nothing itself, and a local store has no workers.
                var er = try queryEngine(gpa, io, opts, "pr-status", vid_str, "1");
                defer er.deinit(gpa);
                writeStdout(io, er.output);
                if (er.exit_code == 2) {
                    writeStdout(io, "\nNothing measures this variant until a worker takes its jobs (`roc-bench worker start`).\nTo measure a compiler on this machine in one command, run `roc-bench round`.\n");
                }
                return er.exit_code;
            }
            // The fleet measures it. Ask the coordinator until it has a verdict or the wait runs out.
            const raw_poll = std.fmt.parseInt(i64, findFlagValue(rest, "--poll-secs") orelse "10", 10) catch 10;
            const poll_secs: i64 = @max(@as(i64, 1), raw_poll);
            const raw_wait = std.fmt.parseInt(i64, findFlagValue(rest, "--wait-secs") orelse "3600", 10) catch 3600;
            const wait_secs: i64 = @max(@as(i64, 0), raw_wait);
            var waited: i64 = 0;
            var last_progress: []u8 = try gpa.dupe(u8, "");
            defer gpa.free(last_progress);
            while (true) {
                var er = try queryEngine(gpa, io, opts, "pr-status", vid_str, "1");
                defer er.deinit(gpa);
                if (er.exit_code != 2 or waited >= wait_secs) {
                    writeStdout(io, "\n");
                    writeStdout(io, er.output);
                    if (er.exit_code == 2) {
                        const gave_up = try std.fmt.allocPrint(gpa, "\nStill collecting after {d}s. `roc-bench pr status {s}` asks again; `roc-bench worker status` shows who is measuring.\n", .{ waited, vid_str });
                        defer gpa.free(gave_up);
                        writeStdout(io, gave_up);
                    }
                    return er.exit_code;
                }
                const progress = try std.fmt.allocPrint(gpa, "{s}; {s}", .{ reportField(er.output, "RUNS:"), reportField(er.output, "VERDICT:") });
                if (std.mem.eql(u8, progress, last_progress)) {
                    gpa.free(progress);
                } else {
                    gpa.free(last_progress);
                    last_progress = progress;
                    const line = try std.fmt.allocPrint(gpa, "waiting [{d}s]: {s}\n", .{ waited, progress });
                    defer gpa.free(line);
                    writeStdout(io, line);
                }
                try io.sleep(Io.Duration.fromSeconds(poll_secs), .awake);
                waited += poll_secs;
            }
        }
        return 0;
    }

    // -------------------------------------------------------------------------
    // PR (list | eval | approve | status)
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "pr")) {
        const sub = if (rest.len > 0) rest[0] else "list";
        if (std.mem.eql(u8, sub, "list")) {
            var er = try queryEngine(gpa, io, opts, "pr-list", "", "");
            defer er.deinit(gpa);
            writeStdout(io, er.output);
            return er.exit_code;
        } else if (std.mem.eql(u8, sub, "status")) {
            const vid = if (rest.len > 1) rest[1] else "1";
            var er = try queryEngine(gpa, io, opts, "pr-status", vid, "0");
            defer er.deinit(gpa);
            writeStdout(io, er.output);
            return er.exit_code;
        } else if (std.mem.eql(u8, sub, "eval")) {
            const eval_value_flags = [_][]const u8{ "--compiler", "--author", "--scope", "--target", "--token", "--git-sha" };
            const name = firstPositional(rest[1..], &eval_value_flags) orelse "pr-unnamed";
            const compiler = findFlagValue(rest, "--compiler") orelse opts.roc_bin;
            if (try rejectDebugCompiler(gpa, io, compiler, opts.allow_debug_compiler)) return 1;
            const author = findFlagValue(rest, "--author") orelse (init.environ_map.get("USER") orelse "dev");
            const trust = if (hasFlag(rest, "--approve")) "tier2" else "tier1";
            const scope = if (hasFlag(rest, "--cross-arch"))
                "boundary"
            else if (findFlagValue(rest, "--scope")) |s|
                s
            else
                runner.detectCompilerScope(gpa, io, compiler);
            const bin_hash = try crypto.blake3FileHex(gpa, io, compiler);
            if (optUnsupportedByCoordinator(gpa, io, opts)) return 1;

            // Sign binary digest using persistent maintainer key if approved
            var sig_str: []u8 = try gpa.dupe(u8, "-");
            defer gpa.free(sig_str);
            if (hasFlag(rest, "--approve")) {
                const kp = try artifacts.loadOrCreateKeyPair(gpa, io, init.environ_map, "maintainer.key");
                const sig = try crypto.signHex(&kp.secret_hex, &bin_hash);
                gpa.free(sig_str);
                sig_str = try gpa.dupe(u8, &sig);
            }

            const payload = try std.fmt.allocPrint(
                gpa,
                "VARIANT|{s}|pr|tier1|-|{s}|{s}|{s}|-|{s}|{s}\n",
                .{ name, author, compiler, &bin_hash, scope, opts.opt },
            );
            defer gpa.free(payload);

            if (opts.url) |url| {
                const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), hasFlag(rest, "--approve"));
                defer if (tok) |t| gpa.free(t);
                var resp = try client.postTextAuth(gpa, io, url, "/api/variants/register", payload, tok);
                defer resp.deinit(gpa);
                const trimmed = std.mem.trim(u8, resp.body, " \r\n");
                if (resp.status == .ok and std.mem.startsWith(u8, trimmed, "OK|")) {
                    const vid_s = trimmed["OK|".len..];
                    const vid_num = std.fmt.parseInt(u64, vid_s, 10) catch 0;
                    if (!hasFlag(rest, "--local-only")) {
                        const tier = if (hasFlag(rest, "--approve")) "keep" else "try";
                        const target = findFlagValue(rest, "--target") orelse artifacts.hostTarget();
                        if (artifacts.uploadAndRegister(gpa, io, init.environ_map, url, vid_num, tier, target, compiler, findFlagValue(rest, "--git-sha"), sig_str, opts.opt, tok)) |up_val| {
                            var up = up_val;
                            up.deinit(gpa);
                        } else |_| {}
                    }
                    if (hasFlag(rest, "--approve")) {
                        const ap_payload = try std.fmt.allocPrint(gpa, "APPROVE|{s}|{s}\n", .{ vid_s, sig_str });
                        defer gpa.free(ap_payload);
                        var ap_resp = try client.postTextAuth(gpa, io, url, "/api/variants/approve", ap_payload, tok);
                        defer ap_resp.deinit(gpa);
                        if (ap_resp.status != .ok) {
                            writeStderr(io, ap_resp.body);
                            return 1;
                        }
                    }
                }
                writeStdout(io, resp.body);
                return resp.exit_code;
            } else {
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin, opts.opt);
                defer store.deinit();
                const vid = try store.addVariant(io, name, "pr", trust, "-", author, compiler, &bin_hash, sig_str, scope, opts.opt);
                const m = try std.fmt.allocPrint(gpa, "OK|{d}\n", .{vid});
                defer gpa.free(m);
                writeStdout(io, m);
                return 0;
            }
        } else if (std.mem.eql(u8, sub, "approve")) {
            const vid_s = if (rest.len > 1) rest[1] else "1";
            const kp = try artifacts.loadOrCreateKeyPair(gpa, io, init.environ_map, "maintainer.key");
            const sig = try crypto.signHex(&kp.secret_hex, vid_s);
            if (opts.url) |url| {
                const payload = try std.fmt.allocPrint(gpa, "APPROVE|{s}|{s}\n", .{ vid_s, &sig });
                defer gpa.free(payload);
                const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), true);
                defer if (tok) |t| gpa.free(t);
                var resp = try client.postTextAuth(gpa, io, url, "/api/variants/approve", payload, tok);
                defer resp.deinit(gpa);
                writeStdout(io, resp.body);
                return resp.exit_code;
            } else {
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin, opts.opt);
                defer store.deinit();
                const vid = std.fmt.parseInt(u64, vid_s, 10) catch {
                    writeStderr(io, "error: invalid variant id\n");
                    return 1;
                };
                const ok = try store.approveVariant(io, vid, &sig);
                writeStdout(io, if (ok) "OK|approved\n" else "ERR|variant_not_found\n");
                return if (ok) 0 else 1;
            }
        }
    }

    // -------------------------------------------------------------------------
    // COMPOSE
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "compose")) {
        if (rest.len < 2) {
            writeStderr(io, "usage: roc-bench compose <idA> <idB> [--compiler PATH]\n");
            return 1;
        }
        const a_id = rest[0];
        const b_id = rest[1];
        if (findFlagValue(rest, "--compiler")) |comp_bin| {
            if (try rejectDebugCompiler(gpa, io, comp_bin, opts.allow_debug_compiler)) return 1;
            const cname = findFlagValue(rest, "--name") orelse try std.fmt.allocPrint(gpa, "comp({s}+{s})", .{ a_id, b_id });
            const parents = try std.fmt.allocPrint(gpa, "{s},{s}", .{ a_id, b_id });
            defer gpa.free(parents);
            const bin_hash = try crypto.blake3FileHex(gpa, io, comp_bin);
            if (optUnsupportedByCoordinator(gpa, io, opts)) return 1;
            const payload = try std.fmt.allocPrint(gpa, "VARIANT|{s}|comp|tier1|{s}|roc|{s}|{s}|-|boundary|{s}\n", .{ cname, parents, comp_bin, &bin_hash, opts.opt });
            defer gpa.free(payload);
            if (opts.url) |url| {
                const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), true);
                defer if (tok) |t| gpa.free(t);
                var resp = try client.postTextAuth(gpa, io, url, "/api/variants/register", payload, tok);
                defer resp.deinit(gpa);
                const trimmed = std.mem.trim(u8, resp.body, " \r\n");
                if (resp.status == .ok and std.mem.startsWith(u8, trimmed, "OK|") and !hasFlag(rest, "--local-only")) {
                    const vid_num = std.fmt.parseInt(u64, trimmed["OK|".len..], 10) catch 0;
                    const target = findFlagValue(rest, "--target") orelse artifacts.hostTarget();
                    if (artifacts.uploadAndRegister(gpa, io, init.environ_map, url, vid_num, "keep", target, comp_bin, findFlagValue(rest, "--git-sha"), "-", opts.opt, tok)) |up_val| {
                        var up = up_val;
                        up.deinit(gpa);
                    } else |_| {}
                }
                writeStdout(io, resp.body);
                return resp.exit_code;
            } else {
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin, opts.opt);
                defer store.deinit();
                const vid = try store.addVariant(io, cname, "comp", "tier2", parents, "roc", comp_bin, &bin_hash, "-", "boundary", opts.opt);
                const m = try std.fmt.allocPrint(gpa, "OK|{d}\n", .{vid});
                defer gpa.free(m);
                writeStdout(io, m);
                return 0;
            }
        }
        var er = try queryEngine(gpa, io, opts, "compose", a_id, b_id);
        defer er.deinit(gpa);
        writeStdout(io, er.output);
        return er.exit_code;
    }

    // -------------------------------------------------------------------------
    // REPRO (Local Interleaved Paired A/B Reproduction — auto-downloads from R2!)
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "repro")) {
        const raw_repo = findFlagValue(rest, "--repo") orelse ".";
        const pairs_s = findFlagValue(rest, "--pairs") orelse "3";
        const pairs = std.fmt.parseInt(u64, pairs_s, 10) catch 3;

        // Resolve `--repo collatz_400k` by name under benchmarks/ if not already a directory with roc-bench.roc
        var owned_repo_dir: ?[]u8 = null;
        defer if (owned_repo_dir) |d| gpa.free(d);
        var repo_dir: []const u8 = raw_repo;
        const probe_manifest = try std.fs.path.join(gpa, &.{ raw_repo, "roc-bench.roc" });
        defer gpa.free(probe_manifest);
        const has_direct = blk: {
            const f = Io.Dir.cwd().openFile(io, probe_manifest, .{}) catch break :blk false;
            f.close(io);
            break :blk true;
        };
        if (!has_direct) {
            if (discoverBenchDirs(gpa, io, "benchmarks")) |bdirs| {
                defer {
                    for (bdirs) |d| gpa.free(d);
                    gpa.free(bdirs);
                }
                for (bdirs) |d| {
                    var bm = manifest_mod.loadFromDir(gpa, io, d) catch continue;
                    const matched = std.mem.eql(u8, bm.name, raw_repo);
                    bm.deinit(gpa);
                    if (matched) {
                        owned_repo_dir = try gpa.dupe(u8, d);
                        repo_dir = owned_repo_dir.?;
                        break;
                    }
                }
            } else |_| {}
        }

        var owned_cand: ?[]u8 = null;
        defer if (owned_cand) |p| gpa.free(p);
        var owned_ref: ?[]u8 = null;
        defer if (owned_ref) |p| gpa.free(p);
        var owned_vname: ?[]u8 = null;
        defer if (owned_vname) |p| gpa.free(p);

        var owned_cand_opt: ?[]u8 = null;
        defer if (owned_cand_opt) |p| gpa.free(p);
        var owned_ref_opt: ?[]u8 = null;
        defer if (owned_ref_opt) |p| gpa.free(p);

        var cand_bin: []const u8 = opts.roc_bin;
        var ref_bin: []const u8 = opts.roc_bin;
        var cand_opt: []const u8 = opts.opt;
        var ref_opt: []const u8 = findFlagValue(rest, "--ref-opt") orelse opts.opt;
        if (!runner.isOptLevel(ref_opt)) {
            writeStderr(io, "error: unknown --ref-opt level. A benchmark is built with one of: speed, size, native, dev.\n");
            return 1;
        }
        var vlabel: []const u8 = "custom";

        const explicit_ref = findFlagValue(rest, "--ref-compiler");
        const explicit_cand = findFlagValue(rest, "--compiler");
        const repro_value_flags = [_][]const u8{ "--repo", "--pairs", "--ref-compiler", "--compiler", "--ref-opt" };
        const ref_arg = firstPositional(rest, &repro_value_flags);

        if (explicit_ref) |r| {
            ref_bin = r;
        } else if (opts.url) |url| {
            // Auto-fetch cached `main` binary from R2 — fail loudly instead of silently falling back!
            var res = artifacts.resolveAndFetch(gpa, io, init.environ_map, url, "main", null) catch |err| {
                const em = try std.fmt.allocPrint(gpa, "error: could not fetch prebuilt 'main' binary from {s}: {s}\nPass --ref-compiler <path> explicitly to compare against a local base binary.\n", .{ url, @errorName(err) });
                defer gpa.free(em);
                writeStderr(io, em);
                return 1;
            };
            defer res.deinit(gpa);
            owned_ref = try gpa.dupe(u8, res.local_path);
            ref_bin = owned_ref.?;
        }

        if (explicit_cand) |ec| {
            cand_bin = ec;
        } else if (ref_arg) |arg| {
            if (opts.url) |url| {
                var res = artifacts.resolveAndFetch(gpa, io, init.environ_map, url, arg, null) catch |err| {
                    const em = try std.fmt.allocPrint(gpa, "error: could not fetch prebuilt binary for '{s}': {s}\nA variant registered with --local-only has no uploaded binary. Name the two compilers yourself:\n  roc-bench repro --repo <name> --compiler <candidate roc> --ref-compiler <base roc>\n", .{ arg, @errorName(err) });
                    defer gpa.free(em);
                    writeStderr(io, em);
                    return 1;
                };
                defer res.deinit(gpa);
                owned_cand = try gpa.dupe(u8, res.local_path);
                cand_bin = owned_cand.?;
                owned_vname = try gpa.dupe(u8, res.variant_name);
                vlabel = owned_vname.?;
            } else if (std.fmt.parseInt(u64, arg, 10)) |vid| {
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin, opts.opt);
                defer store.deinit();
                if (vid < store.variants.items.len) {
                    owned_cand = try gpa.dupe(u8, store.variants.items[vid].compiler_path);
                    cand_bin = owned_cand.?;
                    owned_vname = try gpa.dupe(u8, store.variants.items[vid].name);
                    vlabel = owned_vname.?;
                    owned_cand_opt = try gpa.dupe(u8, store.variants.items[vid].opt);
                    cand_opt = owned_cand_opt.?;
                    if (owned_ref == null and store.variants.items.len > 0 and store.variants.items[0].compiler_path.len > 0) {
                        owned_ref = try gpa.dupe(u8, store.variants.items[0].compiler_path);
                        ref_bin = owned_ref.?;
                        owned_ref_opt = try gpa.dupe(u8, store.variants.items[0].opt);
                        ref_opt = owned_ref_opt.?;
                    }
                } else {
                    const em = try std.fmt.allocPrint(gpa, "error: variant id {d} not found in {s}\n", .{ vid, opts.data_dir });
                    defer gpa.free(em);
                    writeStderr(io, em);
                    return 1;
                }
            } else |_| {}
        }

        try runner.checkCompilerBuildMode(gpa, io, cand_bin, opts.allow_debug_compiler);
        try runner.checkCompilerBuildMode(gpa, io, ref_bin, opts.allow_debug_compiler);
        var m = try manifest_mod.loadFromDir(gpa, io, repo_dir);
        defer m.deinit(gpa);

        const res = try runner.runInterleavedRocPair(gpa, io, .{ .bin = cand_bin, .opt = cand_opt }, .{ .bin = ref_bin, .opt = ref_opt }, repo_dir, m, pairs, "/tmp/roc-bench-repro", false);
        const ct_ratio = if (res.base_ct_ms > 0.0) res.cand_ct_ms / res.base_ct_ms else @exp(0.5 * (res.y_fe + res.y_cg));
        const crss_ratio = @exp(res.y_compile_rss);
        const rt_ratio = @exp(res.y_rt);
        const rss_ratio = @exp(res.y_rss);
        const txt_ratio = @exp(res.y_text);
        const bin_ratio = @exp(res.y_bin_size);
        const alc_ratio = @exp(res.y_allocs);
        const aby_ratio = @exp(res.y_alloc_bytes);
        const ins_ratio = @exp(res.y_insns);
        const cyc_ratio = @exp(res.y_cycles);
        const base_ipc = if (res.base_cycles > 0) @as(f64, @floatFromInt(res.base_insns)) / @as(f64, @floatFromInt(res.base_cycles)) else 0.0;
        const cand_ipc = if (res.cand_cycles > 0) @as(f64, @floatFromInt(res.cand_insns)) / @as(f64, @floatFromInt(res.cand_cycles)) else 0.0;
        var out_buf: Io.Writer.Allocating = .init(gpa);
        defer out_buf.deinit();
        const ow = &out_buf.writer;
        try ow.print(
            \\REPRO:        variant={s}  repo={s}  pairs={d}
            \\BASE_ROC:     {s} --opt={s}
            \\CAND_ROC:     {s} --opt={s}
            \\STDOUT_B3:    {s}
            \\COMPILE:      {d:.1}ms -> {d:.1}ms ({d:.2}x, fe={d:.2}x cg={d:.2}x) | peak_rss: {d:.1}MB -> {d:.1}MB ({d:.2}x)
            \\RUNTIME:      {d:.2}ms -> {d:.2}ms ({d:.2}x) | peak_rss: {d:.2}MB -> {d:.2}MB ({d:.2}x)
            \\
        ,
            .{
                vlabel, m.name, pairs, ref_bin, ref_opt, cand_bin, cand_opt, &res.stdout_blake3,
                res.base_ct_ms, res.cand_ct_ms, ct_ratio, @exp(res.y_fe), @exp(res.y_cg),
                @as(f64, @floatFromInt(res.base_compile_rss_kb)) / 1024.0,
                @as(f64, @floatFromInt(res.cand_compile_rss_kb)) / 1024.0,
                crss_ratio,
                res.base_runtime_ms, res.cand_runtime_ms, rt_ratio,
                @as(f64, @floatFromInt(res.base_rss_kb)) / 1024.0,
                @as(f64, @floatFromInt(res.cand_rss_kb)) / 1024.0,
                rss_ratio,
            },
        );
        try ow.print(
            \\BINARY SIZE:  .text {d}B -> {d}B ({d:.2}x, same_code={}) | total {d:.1}KB -> {d:.1}KB ({d:.2}x)
            \\HEAP ALLOCS:  count {d} -> {d} ({d:.2}x) | bytes {d:.2}MB -> {d:.2}MB ({d:.2}x)
            \\HW COUNTERS:  insns {d:.2}M -> {d:.2}M ({d:.2}x) | cycles {d:.2}M -> {d:.2}M ({d:.2}x, IPC {d:.2} -> {d:.2})
            \\LOG_DELTAS:   fe={d:.4}  cg={d:.4}  rt={d:.4}  rss={d:.4}  text={d:.4}  bin={d:.4}  ct_rss={d:.4}  allocs={d:.4}  insns={d:.4}
            \\
        ,
            .{
                res.base_text_bytes, res.cand_text_bytes, txt_ratio, res.same_code,
                @as(f64, @floatFromInt(res.base_bin_bytes)) / 1024.0,
                @as(f64, @floatFromInt(res.cand_bin_bytes)) / 1024.0,
                bin_ratio,
                res.base_allocs, res.cand_allocs, alc_ratio,
                @as(f64, @floatFromInt(res.base_alloc_bytes)) / (1024.0 * 1024.0),
                @as(f64, @floatFromInt(res.cand_alloc_bytes)) / (1024.0 * 1024.0),
                aby_ratio,
                @as(f64, @floatFromInt(res.base_insns)) / 1_000_000.0,
                @as(f64, @floatFromInt(res.cand_insns)) / 1_000_000.0,
                ins_ratio,
                @as(f64, @floatFromInt(res.base_cycles)) / 1_000_000.0,
                @as(f64, @floatFromInt(res.cand_cycles)) / 1_000_000.0,
                cyc_ratio,
                base_ipc, cand_ipc,
                res.y_fe, res.y_cg, res.y_rt, res.y_rss, res.y_text, res.y_bin_size, res.y_compile_rss, res.y_allocs, res.y_insns,
            },
        );
        writeStdout(io, out_buf.writer.buffered());
        return 0;
    }

    // -------------------------------------------------------------------------
    // REPO (init | verify | submit | list)
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "repo")) {
        const sub = if (rest.len > 0) rest[0] else "list";
        if (std.mem.eql(u8, sub, "list")) {
            var er = try queryEngine(gpa, io, opts, "repo-list", "", "");
            defer er.deinit(gpa);
            writeStdout(io, er.output);
            return er.exit_code;
        } else if (std.mem.eql(u8, sub, "init")) {
            const dir = findFlagValue(rest, "--dir") orelse ".";
            const name = findFlagValue(rest, "--name") orelse "my-roc-bench";
            const with_c = hasFlag(rest, "--with-c-baseline");
            try manifest_mod.scaffold(gpa, io, dir, name, with_c);
            const msg = try std.fmt.allocPrint(gpa, "Scaffolded {s}/roc-bench.roc (c_baseline={})\n\nnext:\n  roc-bench repo verify --dir {s}\n", .{ dir, with_c, dir });
            defer gpa.free(msg);
            writeStdout(io, msg);
            return 0;
        } else if (std.mem.eql(u8, sub, "verify")) {
            const dir = findFlagValue(rest, "--dir") orelse ".";
            const pairs_s = findFlagValue(rest, "--pairs") orelse "3";
            const pairs = std.fmt.parseInt(u64, pairs_s, 10) catch 3;

            runner.checkCompilerBuildMode(gpa, io, opts.roc_bin, opts.allow_debug_compiler) catch |err| {
                if (err == error.DebugCompilerRejected) {
                    writeStderr(io, "error: refusing to verify performance with a Debug roc compiler. Pass --allow-debug-compiler for correctness verification.\n");
                    return 1;
                }
                return err;
            };

            var m = try manifest_mod.loadFromDir(gpa, io, dir);
            defer m.deinit(gpa);

            const subject: runner.Compiler = .{ .bin = opts.roc_bin, .opt = opts.opt };
            const aa = try runner.runInterleavedRocPair(gpa, io, subject, subject, dir, m, pairs, "/tmp/roc-bench-verify", false);
            const perturb_s: []const u8 = if (aa.perturbed_ok) "OK (input-sensitive)" else "n/a";
            const msg = try std.fmt.allocPrint(
                gpa,
                "REPO VERIFY:  {s}  [suite={s} mode={s} archetype={s}]\nBUILD + RUN:  OK ({d} A/A pairs, ct={d:.1}ms, compile_rss={d:.1}MB, .text={d}B, bin={d:.1}KB)\nMETRICS:      rt={d:.2}ms  rss={d:.2}MB  allocs={d} ({d:.2}MB)  insns={d:.2}M  cycles={d:.2}M\nDETERMINISM:  OK (stdout blake3={s})\nPERTURBED:    {s}\nA/A DRIFT:    |y_fe|={d:.4}  |y_rt|={d:.4}  |y_rss|={d:.4}  |y_insns|={d:.4}\n",
                .{
                    m.name, m.suite, m.mode, m.archetype, pairs,
                    aa.cand_ct_ms, @as(f64, @floatFromInt(aa.cand_compile_rss_kb)) / 1024.0,
                    aa.cand_text_bytes, @as(f64, @floatFromInt(aa.cand_bin_bytes)) / 1024.0,
                    aa.cand_runtime_ms, @as(f64, @floatFromInt(aa.cand_rss_kb)) / 1024.0,
                    aa.cand_allocs, @as(f64, @floatFromInt(aa.cand_alloc_bytes)) / (1024.0 * 1024.0),
                    @as(f64, @floatFromInt(aa.cand_insns)) / 1_000_000.0,
                    @as(f64, @floatFromInt(aa.cand_cycles)) / 1_000_000.0,
                    &aa.stdout_blake3, perturb_s, @abs(aa.y_fe), @abs(aa.y_rt), @abs(aa.y_rss), @abs(aa.y_insns),
                },
            );
            defer gpa.free(msg);
            writeStdout(io, msg);

            if (m.c_baseline != null) {
                const vsc = try runner.runInterleavedVsC(gpa, io, subject, dir, m, pairs, "/tmp/roc-bench-verify-c");
                const agree_s: []const u8 = if (vsc.agreed_via_tol) "tol" else "exact";
                const cmsg = try std.fmt.allocPrint(
                    gpa,
                    "C IDIOMATIC:  OK (agree={s}, perturbed={}, Roc/C: rt={d:.2}x rss={d:.2}x insns={d:.2}x bin={d:.2}x | log: rt={d:.4} rss={d:.4})\n",
                    .{ agree_s, vsc.perturbed_ok, @exp(vsc.y_rt), @exp(vsc.y_rss), @exp(vsc.y_insns), @exp(vsc.y_bin_size), vsc.y_rt, vsc.y_rss },
                );
                defer gpa.free(cmsg);
                writeStdout(io, cmsg);
            }
            if (m.c_tuned) |ct| {
                const vst = try runner.runInterleavedVsCBaseline(gpa, io, subject, dir, m, ct, pairs, "/tmp/roc-bench-verify-ct");
                const agree_s: []const u8 = if (vst.agreed_via_tol) "tol" else "exact";
                const ctmsg = try std.fmt.allocPrint(
                    gpa,
                    "C TUNED:      OK (agree={s}, perturbed={}, Roc/C-tuned: rt={d:.2}x rss={d:.2}x insns={d:.2}x bin={d:.2}x | log: rt={d:.4} rss={d:.4})\n",
                    .{ agree_s, vst.perturbed_ok, @exp(vst.y_rt), @exp(vst.y_rss), @exp(vst.y_insns), @exp(vst.y_bin_size), vst.y_rt, vst.y_rss },
                );
                defer gpa.free(ctmsg);
                writeStdout(io, ctmsg);
            }
            writeStdout(io, "\nnext:\n  roc-bench repo submit --dir ");
            writeStdout(io, dir);
            writeStdout(io, "\n");
            return 0;
        } else if (std.mem.eql(u8, sub, "submit")) {
            const dir = findFlagValue(rest, "--dir") orelse ".";
            const is_private = hasFlag(rest, "--private-local");
            const owner_wk = findFlagValue(rest, "--worker") orelse "";
            var m = try manifest_mod.loadFromDir(gpa, io, dir);
            defer m.deinit(gpa);

            const vis = if (is_private) "private" else "public";
            const src_field = if (is_private) "private-local" else dir;
            const has_c: u8 = if (m.c_baseline != null) 1 else 0;
            const payload = try std.fmt.allocPrint(
                gpa,
                "REPO|{s}|{s}|{s}|1.000|{d}|{s}|{s}\n",
                .{ m.name, m.archetype, vis, has_c, owner_wk, src_field },
            );
            defer gpa.free(payload);

            if (opts.url) |url| {
                const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), false);
                defer if (tok) |t| gpa.free(t);
                var resp = try client.postTextAuth(gpa, io, url, "/api/repos/register", payload, tok);
                defer resp.deinit(gpa);
                writeStdout(io, "REPO SUBMITTED: ");
                writeStdout(io, m.name);
                writeStdout(io, " (");
                writeStdout(io, vis);
                writeStdout(io, ")\nRESPONSE:       ");
                writeStdout(io, resp.body);
                return resp.exit_code;
            } else {
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin, opts.opt);
                defer store.deinit();
                const rid = try store.addRepo(io, m.name, m.archetype, vis, 1.0, m.c_baseline != null, owner_wk, src_field);
                const msg = try std.fmt.allocPrint(gpa, "REPO SUBMITTED: {s} (id={d}, {s})\n", .{ m.name, rid, vis });
                defer gpa.free(msg);
                writeStdout(io, msg);
                return 0;
            }
        }
    }

    // -------------------------------------------------------------------------
    // SUITE (list | verify | submit)
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "suite")) {
        const sub = if (rest.len > 0) rest[0] else "list";
        const root = findFlagValue(rest, "--root") orelse "benchmarks";
        const suite_filter = findFlagValue(rest, "--suite");
        const substr_filter = findFlagValue(rest, "--filter");

        const dirs = try discoverBenchDirs(gpa, io, root);
        defer {
            for (dirs) |d| gpa.free(d);
            gpa.free(dirs);
        }

        if (std.mem.eql(u8, sub, "summary")) {
            const SuiteStats = struct {
                name: []const u8,
                total: usize = 0,
                app: usize = 0,
                test_cnt: usize = 0,
                check: usize = 0,
                c_base: usize = 0,
            };
            var primary: std.ArrayList(SuiteStats) = .empty;
            defer {
                for (primary.items) |s| gpa.free(s.name);
                primary.deinit(gpa);
            }
            var v_counts: [virtual_suites.len]usize = @splat(0);
            var v_c: [virtual_suites.len]usize = @splat(0);
            var grand_total: usize = 0;
            var grand_c: usize = 0;

            for (dirs) |d| {
                var m = manifest_mod.loadFromDir(gpa, io, d) catch continue;
                defer m.deinit(gpa);
                grand_total += 1;
                const has_c = m.c_baseline != null;
                if (has_c) grand_c += 1;

                var idx: ?usize = null;
                for (primary.items, 0..) |s, pi| {
                    if (std.mem.eql(u8, s.name, m.suite)) {
                        idx = pi;
                        break;
                    }
                }
                if (idx == null) {
                    try primary.append(gpa, .{ .name = try gpa.dupe(u8, m.suite) });
                    idx = primary.items.len - 1;
                }
                var st = &primary.items[idx.?];
                st.total += 1;
                if (std.mem.eql(u8, m.mode, "app")) st.app += 1 else if (std.mem.eql(u8, m.mode, "test")) st.test_cnt += 1 else if (std.mem.eql(u8, m.mode, "check")) st.check += 1;
                if (has_c) st.c_base += 1;

                for (virtual_suites, 0..) |vs, vi| {
                    if (suiteMatches(m.suite, m.name, m.mode, has_c, vs.name)) {
                        v_counts[vi] += 1;
                        if (has_c) v_c[vi] += 1;
                    }
                }
            }

            std.mem.sort(SuiteStats, primary.items, {}, struct {
                fn lessThan(_: void, a: SuiteStats, b: SuiteStats) bool {
                    return std.mem.order(u8, a.name, b.name) == .lt;
                }
            }.lessThan);

            writeStdout(io, "PRIMARY SUITES:\n");
            writeStdout(io, "SUITE           TOTAL  APP  TEST  CHECK  C_BASE\n");
            for (primary.items) |s| {
                const line = try std.fmt.allocPrint(
                    gpa,
                    "{s:<15} {d:>5}  {d:>3}  {d:>4}  {d:>5}  {d:>6}\n",
                    .{ s.name, s.total, s.app, s.test_cnt, s.check, s.c_base },
                );
                defer gpa.free(line);
                writeStdout(io, line);
            }
            const pfoot = try std.fmt.allocPrint(gpa, "TOTAL           {d:>5}  (C-baselined: {d})\n\n", .{ grand_total, grand_c });
            defer gpa.free(pfoot);
            writeStdout(io, pfoot);

            writeStdout(io, "VIRTUAL SLICES (--suite <name>):\n");
            writeStdout(io, "SLICE           TOTAL  C_BASE  DESCRIPTION\n");
            for (virtual_suites, 0..) |vs, vi| {
                const line = try std.fmt.allocPrint(
                    gpa,
                    "{s:<15} {d:>5}  {d:>6}  {s}\n",
                    .{ vs.name, v_counts[vi], v_c[vi], vs.desc },
                );
                defer gpa.free(line);
                writeStdout(io, line);
            }
            return 0;
        } else if (std.mem.eql(u8, sub, "list")) {
            writeStdout(io, "NAME                  SUITE         MODE   ARCHETYPE      C_BASE     DIR\n");
            var count: usize = 0;
            for (dirs) |d| {
                var m = manifest_mod.loadFromDir(gpa, io, d) catch continue;
                defer m.deinit(gpa);
                if (!manifestMatchesFilter(m, suite_filter, substr_filter)) continue;
                const c_label: []const u8 = if (m.c_baseline != null and m.c_tuned != null)
                    "idio+tuned"
                else if (m.c_baseline != null)
                    "idio"
                else
                    "none";
                const line = try std.fmt.allocPrint(
                    gpa,
                    "{s:<21} {s:<13} {s:<6} {s:<14} {s:<10} {s}\n",
                    .{ m.name, m.suite, m.mode, m.archetype, c_label, d },
                );
                defer gpa.free(line);
                writeStdout(io, line);
                count += 1;
            }
            const foot = try std.fmt.allocPrint(gpa, "\nTOTAL: {d} benchmark(s)\n", .{count});
            defer gpa.free(foot);
            writeStdout(io, foot);
            return 0;
        } else if (std.mem.eql(u8, sub, "verify")) {
            const pairs_s = findFlagValue(rest, "--pairs") orelse "1";
            const pairs = std.fmt.parseInt(u64, pairs_s, 10) catch 1;

            runner.checkCompilerBuildMode(gpa, io, opts.roc_bin, opts.allow_debug_compiler) catch |err| {
                if (err == error.DebugCompilerRejected) {
                    writeStderr(io, "error: refusing to verify with a Debug roc compiler. Pass --allow-debug-compiler for correctness verification.\n");
                    return 1;
                }
                return err;
            };

            const subject: runner.Compiler = .{ .bin = opts.roc_bin, .opt = opts.opt };
            var passed: usize = 0;
            var failed: usize = 0;
            writeStdout(io, "NAME                  SUITE         MODE   STATUS   AGREE   PERTURB  BLAKE3_PREFIX\n");
            for (dirs) |d| {
                var m = manifest_mod.loadFromDir(gpa, io, d) catch continue;
                defer m.deinit(gpa);
                if (!manifestMatchesFilter(m, suite_filter, substr_filter)) continue;

                const scratch = try std.fmt.allocPrint(gpa, "/tmp/roc-bench-sv-{s}", .{m.name});
                defer gpa.free(scratch);
                defer Io.Dir.cwd().deleteTree(io, scratch) catch {};
                const aa = runner.runInterleavedRocPair(gpa, io, subject, subject, d, m, pairs, scratch, false) catch |err| {
                    const fline = try std.fmt.allocPrint(gpa, "{s:<21} {s:<13} {s:<6} FAIL({s})\n", .{ m.name, m.suite, m.mode, @errorName(err) });
                    defer gpa.free(fline);
                    writeStdout(io, fline);
                    failed += 1;
                    continue;
                };

                var agree_s: []const u8 = "exact";
                var pert_ok = aa.perturbed_ok;
                var c_ok = true;
                if (m.c_baseline != null) {
                    const cscratch = try std.fmt.allocPrint(gpa, "/tmp/roc-bench-svc-{s}", .{m.name});
                    defer gpa.free(cscratch);
                    defer Io.Dir.cwd().deleteTree(io, cscratch) catch {};
                    if (runner.runInterleavedVsC(gpa, io, subject, d, m, pairs, cscratch)) |vsc| {
                        if (vsc.agreed_via_tol) agree_s = "tol";
                        pert_ok = pert_ok or vsc.perturbed_ok;
                    } else |err| {
                        const fline = try std.fmt.allocPrint(gpa, "{s:<21} {s:<13} {s:<6} FAIL_C({s})\n", .{ m.name, m.suite, m.mode, @errorName(err) });
                        defer gpa.free(fline);
                        writeStdout(io, fline);
                        failed += 1;
                        c_ok = false;
                    }
                }
                if (c_ok and m.c_tuned != null) {
                    const tscratch = try std.fmt.allocPrint(gpa, "/tmp/roc-bench-svt-{s}", .{m.name});
                    defer gpa.free(tscratch);
                    defer Io.Dir.cwd().deleteTree(io, tscratch) catch {};
                    if (runner.runInterleavedVsCBaseline(gpa, io, subject, d, m, m.c_tuned.?, 1, tscratch)) |vst| {
                        if (vst.agreed_via_tol) agree_s = "tol";
                    } else |err| {
                        const fline = try std.fmt.allocPrint(gpa, "{s:<21} {s:<13} {s:<6} FAIL_CT({s})\n", .{ m.name, m.suite, m.mode, @errorName(err) });
                        defer gpa.free(fline);
                        writeStdout(io, fline);
                        failed += 1;
                        c_ok = false;
                    }
                }
                if (!c_ok) continue;

                const p_s: []const u8 = if (pert_ok) "yes" else "n/a";
                const oline = try std.fmt.allocPrint(
                    gpa,
                    "{s:<21} {s:<13} {s:<6} OK       {s:<7} {s:<8} {s}\n",
                    .{ m.name, m.suite, m.mode, agree_s, p_s, aa.stdout_blake3[0..16] },
                );
                defer gpa.free(oline);
                writeStdout(io, oline);
                passed += 1;
            }
            const summary = try std.fmt.allocPrint(gpa, "\nSUITE VERIFY: {d} passed, {d} failed\n", .{ passed, failed });
            defer gpa.free(summary);
            writeStdout(io, summary);
            return if (failed == 0) 0 else 1;
        } else if (std.mem.eql(u8, sub, "submit")) {
            var submitted: usize = 0;
            for (dirs) |d| {
                var m = manifest_mod.loadFromDir(gpa, io, d) catch continue;
                defer m.deinit(gpa);
                if (!manifestMatchesFilter(m, suite_filter, substr_filter)) continue;
                const has_c: u8 = if (m.c_baseline != null) 1 else 0;
                const payload = try std.fmt.allocPrint(
                    gpa,
                    "REPO|{s}|{s}|public|1.000|{d}||{s}\n",
                    .{ m.name, m.archetype, has_c, d },
                );
                defer gpa.free(payload);

                if (opts.url) |url| {
                    const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), false);
                    defer if (tok) |t| gpa.free(t);
                    var resp = try client.postTextAuth(gpa, io, url, "/api/repos/register", payload, tok);
                    defer resp.deinit(gpa);
                    const msg = try std.fmt.allocPrint(gpa, "SUBMITTED: {s:<21} ({s}) -> {s}", .{ m.name, m.suite, resp.body });
                    defer gpa.free(msg);
                    writeStdout(io, msg);
                } else {
                    var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin, opts.opt);
                    defer store.deinit();
                    const rid = try store.addRepo(io, m.name, m.archetype, "public", 1.0, m.c_baseline != null, "", d);
                    const msg = try std.fmt.allocPrint(gpa, "SUBMITTED: {s:<21} ({s}) -> id={d}\n", .{ m.name, m.suite, rid });
                    defer gpa.free(msg);
                    writeStdout(io, msg);
                }
                submitted += 1;
            }
            const foot = try std.fmt.allocPrint(gpa, "\nSUITE SUBMIT: {d} repo(s) registered\n", .{submitted});
            defer gpa.free(foot);
            writeStdout(io, foot);
            return 0;
        }
    }

    // -------------------------------------------------------------------------
    // WORKER (init | start | status)
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "worker")) {
        const sub = if (rest.len > 0) rest[0] else "status";
        if (std.mem.eql(u8, sub, "status")) {
            var er = try queryEngine(gpa, io, opts, "worker-status", "", "");
            defer er.deinit(gpa);
            writeStdout(io, er.output);
            return er.exit_code;
        } else if (std.mem.eql(u8, sub, "init")) {
            const name = findFlagValue(rest, "--name") orelse "local-worker";
            const trust = findFlagValue(rest, "--trust") orelse "public-signed";
            const owner = findFlagValue(rest, "--owner") orelse (init.environ_map.get("USER") orelse "dev");
            const arch = runner.detectArchId();
            const kp = crypto.generateKeyPair(io);

            const payload = try std.fmt.allocPrint(
                gpa,
                "WORKER|{s}|{d}|{s}|{s}|{s}\n",
                .{ name, arch, trust, owner, &kp.public_hex },
            );
            defer gpa.free(payload);

            var wid_str: []u8 = undefined;
            if (opts.url) |url| {
                const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), false);
                defer if (tok) |t| gpa.free(t);
                var resp = try client.postTextAuth(gpa, io, url, "/api/workers/register", payload, tok);
                defer resp.deinit(gpa);
                const trimmed = std.mem.trim(u8, resp.body, " \r\n");
                if (resp.status != .ok or !std.mem.startsWith(u8, trimmed, "OK|")) {
                    writeStderr(io, resp.body);
                    return 1;
                }
                wid_str = try gpa.dupe(u8, trimmed["OK|".len..]);
            } else {
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin, opts.opt);
                defer store.deinit();
                const wid = try store.addWorker(io, name, arch, trust, owner, &kp.public_hex);
                wid_str = try std.fmt.allocPrint(gpa, "{d}", .{wid});
            }
            defer gpa.free(wid_str);

            // Persist worker Ed25519 keypair in ~/.config/roc-bench/worker_<wid>.key (0600)
            const key_file = try std.fmt.allocPrint(gpa, "worker_{s}.key", .{wid_str});
            defer gpa.free(key_file);
            artifacts.saveKeyPair(gpa, io, init.environ_map, key_file, kp) catch {};

            // Save worker identity file if --config requested
            if (findFlagValue(rest, "--config")) |cfg_path| {
                const cfg_txt = try std.fmt.allocPrint(
                    gpa,
                    "WORKER_ID={s}\nNAME={s}\nARCH={d}\nTRUST={s}\nOWNER={s}\nPUBKEY={s}\nSECRET={s}\n",
                    .{ wid_str, name, arch, trust, owner, &kp.public_hex, &kp.secret_hex },
                );
                defer gpa.free(cfg_txt);
                try Io.Dir.cwd().writeFile(io, .{ .sub_path = cfg_path, .data = cfg_txt });
            }

            const msg = try std.fmt.allocPrint(
                gpa,
                "WORKER REGISTERED: id={s}  name={s}  arch={d}  trust={s}\nED25519 PUBKEY:    {s}\n\nnext:\n  roc-bench worker start --worker-id {s} --once\n",
                .{ wid_str, name, arch, trust, &kp.public_hex, wid_str },
            );
            defer gpa.free(msg);
            writeStdout(io, msg);
            return 0;
        } else if (std.mem.eql(u8, sub, "start")) {
            const url = opts.url orelse {
                writeStderr(io, "error: worker start requires --url http://host:port (or ROC_BENCH_URL)\n");
                return 1;
            };
            const wid_str = findFlagValue(rest, "--worker-id") orelse "0";
            if (!crypto.isSafePathComponent(wid_str)) {
                writeStderr(io, "error: invalid --worker-id\n");
                return 1;
            }
            const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), false);
            defer if (tok) |t| gpa.free(t);
            const wk_key_file = try std.fmt.allocPrint(gpa, "worker_{s}.key", .{wid_str});
            defer gpa.free(wk_key_file);
            const wk_kp = artifacts.loadKeyPairOptional(gpa, io, init.environ_map, wk_key_file);
            const maint_pubkey = init.environ_map.get("ROC_BENCH_MAINTAINER_PUBKEY");

            const max_jobs: u64 = if (hasFlag(rest, "--once"))
                1
            else
                std.fmt.parseInt(u64, findFlagValue(rest, "--max-jobs") orelse "1", 10) catch 1;
            const pairs = std.fmt.parseInt(u64, findFlagValue(rest, "--pairs") orelse "2", 10) catch 2;
            const priv_dir = findFlagValue(rest, "--private-repo-dir");
            const keep_scratch = hasFlag(rest, "--keep-scratch");

            const max_consecutive_failures = 3;
            var consecutive_failures: u32 = 0;

            var completed: u64 = 0;
            while (completed < max_jobs) {
                const poll_payload = try std.fmt.allocPrint(gpa, "POLL|{s}\n", .{wid_str});
                defer gpa.free(poll_payload);
                var poll_resp = try client.postTextAuth(gpa, io, url, "/api/jobs/poll", poll_payload, tok);
                defer poll_resp.deinit(gpa);
                if (poll_resp.status != .ok) {
                    writeStderr(io, poll_resp.body);
                    return 1;
                }
                const line = std.mem.trim(u8, poll_resp.body, " \r\n");

                if (!std.mem.startsWith(u8, line, "JOB|")) {
                    const m = try std.fmt.allocPrint(gpa, "worker[{s}]: {s}\n", .{ wid_str, line });
                    defer gpa.free(m);
                    writeStdout(io, m);
                    break;
                }

                // JOB|lease_id|x|x_ref|p|is_aa|is_c_ref|reason|x_bin|ref_bin|repo_path|repo_name|x_sig|x_hash|x_opt|ref_opt
                var it = std.mem.splitScalar(u8, line, '|');
                _ = it.next(); // JOB
                const lid = it.next() orelse "0";
                if (!crypto.isSafePathComponent(lid)) {
                    writeStderr(io, "error: invalid lease id from coordinator\n");
                    return 1;
                }
                const x_s = it.next() orelse "0";
                const xref_s = it.next() orelse "0";
                const p_s = it.next() orelse "0";
                const is_aa = std.mem.eql(u8, it.next() orelse "0", "1");
                const is_c_ref = std.mem.eql(u8, it.next() orelse "0", "1");
                const reason = it.next() orelse "active";
                const raw_x_bin = it.next() orelse opts.roc_bin;
                const raw_ref_bin = it.next() orelse opts.roc_bin;
                const raw_repo_path = it.next() orelse ".";
                const repo_name = it.next() orelse "repo";
                const x_sig = it.next() orelse "-";
                const expected_bin_hash = it.next() orelse "-";
                const x_opt = it.next() orelse runner.default_opt;
                const ref_opt = it.next() orelse runner.default_opt;

                const x_bin = try artifacts.resolveCompilerSpec(gpa, io, init.environ_map, opts.url, raw_x_bin);
                defer gpa.free(x_bin);
                const ref_bin = try artifacts.resolveCompilerSpec(gpa, io, init.environ_map, opts.url, raw_ref_bin);
                defer gpa.free(ref_bin);

                const repo_path = if (std.mem.eql(u8, raw_repo_path, "private-local"))
                    (priv_dir orelse {
                        writeStderr(io, "error: private-local job assigned but --private-repo-dir not set\n");
                        return 1;
                    })
                else
                    raw_repo_path;

                const status_msg = try std.fmt.allocPrint(
                    gpa,
                    "worker[{s}]: lease={s} ({s}) x={s} ref={s} repo={s} (aa={}, c_ref={}, opt={s} vs {s})\n",
                    .{ wid_str, lid, reason, x_s, xref_s, repo_name, is_aa, is_c_ref, x_opt, ref_opt },
                );
                defer gpa.free(status_msg);
                writeStdout(io, status_msg);

                // Verify compiler binary integrity if digest pinned
                if (crypto.isValidHexHash64(expected_bin_hash)) {
                    const actual_hash = try crypto.blake3FileHex(gpa, io, x_bin);
                    if (!std.mem.eql(u8, &actual_hash, expected_bin_hash)) {
                        writeStderr(io, "error: compiler binary BLAKE3 mismatch — refusing to execute!\n");
                        return 1;
                    }
                    // If a maintainer public key is configured and the binary carries a signature, verify it
                    if (maint_pubkey) |mpk| {
                        if (!std.mem.eql(u8, x_sig, "-") and !crypto.verifyHex(mpk, expected_bin_hash, x_sig) and !crypto.verifyHex(mpk, x_s, x_sig)) {
                            writeStderr(io, "error: maintainer Ed25519 signature verification failed — refusing to execute!\n");
                            return 1;
                        }
                    }
                }

                try runner.checkCompilerBuildMode(gpa, io, x_bin, opts.allow_debug_compiler);
                if (!is_c_ref) {
                    try runner.checkCompilerBuildMode(gpa, io, ref_bin, opts.allow_debug_compiler);
                }

                var m = try manifest_mod.loadFromDir(gpa, io, repo_path);
                defer m.deinit(gpa);

                const scratch = try std.fmt.allocPrint(gpa, "/tmp/roc-bench-w{s}-l{s}", .{ wid_str, lid });
                defer gpa.free(scratch);
                defer if (!keep_scratch) Io.Dir.cwd().deleteTree(io, scratch) catch {};

                const x_compiler: runner.Compiler = .{ .bin = x_bin, .opt = x_opt };
                const pair_res = if (is_c_ref)
                    runner.runInterleavedVsC(gpa, io, x_compiler, repo_path, m, pairs, scratch)
                else
                    runner.runInterleavedRocPair(gpa, io, x_compiler, .{ .bin = ref_bin, .opt = ref_opt }, repo_path, m, pairs, scratch, !is_aa);

                if (pair_res) |pr| {
                    consecutive_failures = 0;
                    // Sign result payload with worker's Ed25519 secret key when available
                    var sig_buf: [128]u8 = undefined;
                    const worker_sig: []const u8 = if (wk_kp) |kp| blk: {
                        const sign_msg = try std.fmt.allocPrint(gpa, "{s}|{s}|{s}|{s}|{s}|{s}", .{ lid, x_s, xref_s, p_s, wid_str, &pr.stdout_blake3 });
                        defer gpa.free(sign_msg);
                        sig_buf = try crypto.signHex(&kp.secret_hex, sign_msg);
                        break :blk &sig_buf;
                    } else "-";

                    const result_head = try std.fmt.allocPrint(
                        gpa,
                        "RESULT|{s}|{s}|{s}|{s}|{s}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d}|{s}|{d:.6}|{d}|{s}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.3}|{d}|{d:.3}|{d}|{d}|{d}|{d}|{d}|{d}|{d}|{d}",
                        .{
                            lid, x_s, xref_s, p_s, wid_str,
                            pr.y_fe, pr.y_cg, pr.y_rt, pr.y_rss,
                            @as(u8, if (is_c_ref) 1 else 0),
                            &pr.stdout_blake3,
                            pr.y_text,
                            @as(u8, if (pr.same_code) 1 else 0),
                            worker_sig,
                            pr.y_bin_size, pr.y_compile_rss, pr.y_allocs, pr.y_alloc_bytes,
                            pr.y_insns, pr.y_cycles, pr.y_branch_misses,
                            pr.base_ct_ms, pr.base_compile_rss_kb, pr.base_runtime_ms, pr.base_rss_kb,
                            pr.base_text_bytes, pr.base_bin_bytes, pr.base_allocs, pr.base_alloc_bytes,
                            pr.base_insns, pr.base_cycles, pr.base_branch_misses,
                        },
                    );
                    defer gpa.free(result_head);
                    const sub_payload = try std.fmt.allocPrint(gpa, "{s}|{d:.6}|{d:.6}|{d:.6}|{d:.6}\n", .{ result_head, pr.se_fe, pr.se_cg, pr.se_rt, pr.se_rss });
                    defer gpa.free(sub_payload);
                    var sub_resp = try client.postTextAuth(gpa, io, url, "/api/jobs/submit", sub_payload, tok);
                    defer sub_resp.deinit(gpa);
                    if (sub_resp.status != .ok) {
                        const em = try std.fmt.allocPrint(gpa, "worker[{s}]: submit failed ({d}): {s}\n", .{ wid_str, @intFromEnum(sub_resp.status), std.mem.trim(u8, sub_resp.body, " \r\n") });
                        defer gpa.free(em);
                        writeStderr(io, em);
                        consecutive_failures += 1;
                        if (consecutive_failures >= max_consecutive_failures) return error.JobSubmitFailed;
                        continue;
                    }
                    completed += 1;
                    const done_msg = try std.fmt.allocPrint(
                        gpa,
                        "worker[{s}]: uploaded lease={s} rt={d:.2}x insns={d:.2}x rss={d:.2}x allocs={d:.2}x bin={d:.2}x ct_rss={d:.2}x same_code={} ({s})\n",
                        .{ wid_str, lid, @exp(pr.y_rt), @exp(pr.y_insns), @exp(pr.y_rss), @exp(pr.y_allocs), @exp(pr.y_bin_size), @exp(pr.y_compile_rss), pr.same_code, std.mem.trim(u8, sub_resp.body, " \r\n") },
                    );
                    defer gpa.free(done_msg);
                    writeStdout(io, done_msg);
                } else |err| {
                    if (err == error.Miscompile) {
                        const mc_payload = try std.fmt.allocPrint(
                            gpa,
                            "MISCOMPILE|{s}|{s}|{s}|{s}|stdout blake3 verification failed\n",
                            .{ lid, x_s, p_s, wid_str },
                        );
                        defer gpa.free(mc_payload);
                        var mc_resp = try client.postTextAuth(gpa, io, url, "/api/jobs/miscompile", mc_payload, tok);
                        defer mc_resp.deinit(gpa);
                        writeStderr(io, "worker: MISCOMPILE detected and reported to coordinator!\n");
                        return 3;
                    }
                    consecutive_failures += 1;
                    const failed_msg = try std.fmt.allocPrint(
                        gpa,
                        "worker[{s}]: lease={s} repo={s} failed on this machine ({s}); its lease is left to expire\n",
                        .{ wid_str, lid, repo_name, @errorName(err) },
                    );
                    defer gpa.free(failed_msg);
                    writeStderr(io, failed_msg);
                    if (consecutive_failures >= max_consecutive_failures) {
                        writeStderr(io, "worker: stopping after several failed jobs in a row\n");
                        return err;
                    }
                }
            }
            return 0;
        }
    }

    const err_msg = try std.fmt.allocPrint(gpa, "error: unknown command '{s}'. Run `roc-bench help`.\n", .{cmd});
    defer gpa.free(err_msg);
    writeStderr(io, err_msg);
    return 1;
}

test {
    _ = crypto;
    _ = manifest_mod;
    _ = runner;
    _ = artifacts;
    _ = pass_audit;
    _ = round;
}

test "firstPositional skips flags and their values" {
    const testing = std.testing;
    const value_flags = [_][]const u8{ "--compiler", "--author" };
    try testing.expectEqualStrings("name", firstPositional(&.{ "--wait", "--compiler", "/bin/roc", "--local-only", "name" }, &value_flags).?);
    try testing.expectEqualStrings("name", firstPositional(&.{ "name", "--compiler", "/bin/roc" }, &value_flags).?);
    try testing.expect(firstPositional(&.{ "--compiler", "/bin/roc", "--wait" }, &value_flags) == null);
}

test "collectFlagValues gathers repeated and comma-separated values" {
    const testing = std.testing;
    var values = try collectFlagValues(testing.allocator, &.{ "--suite", "beat-c,gameboy", "--pairs", "2", "--suite", "exercism" }, "--suite");
    defer values.deinit(testing.allocator);
    try testing.expectEqual(@as(usize, 3), values.items.len);
    try testing.expectEqualStrings("gameboy", values.items[1]);
    try testing.expectEqualStrings("exercism", values.items[2]);
}

test "suiteMatches resolves primary suites and virtual slices" {
    const testing = std.testing;
    try testing.expect(suiteMatches("apps", "mini_lisp_vm", "app", true, "apps"));
    try testing.expect(suiteMatches("apps", "mini_lisp_vm", "app", true, "ct-mark"));
    try testing.expect(suiteMatches("apps", "rocboy_dmg", "app", false, "ct-mark"));
    try testing.expect(suiteMatches("apps", "rocboy_dmg", "app", false, "gameboy"));
    try testing.expect(suiteMatches("apps", "concave_analytics", "test", false, "concave"));
    try testing.expect(suiteMatches("compile-time", "dag_modules_50", "check", false, "ct-mark"));
    try testing.expect(suiteMatches("compile-time", "dag_modules_50", "check", false, "fe-ct"));
    try testing.expect(!suiteMatches("compile-time", "dag_modules_50", "check", false, "backend-ct"));
    try testing.expect(suiteMatches("compile-time", "mono_fanout", "app", false, "backend-ct"));
    try testing.expect(suiteMatches("kernels", "tsvc_vec_loops", "app", true, "c-baseline"));
    try testing.expect(!suiteMatches("apps", "rocboy_dmg", "app", false, "c-baseline"));
    try testing.expect(suiteMatches("exercism", "ex_grep", "test", false, "core"));
    try testing.expect(!suiteMatches("exercism-full", "ex_acronym", "test", false, "core"));
    try testing.expect(suiteMatches("exercism-full", "ex_acronym", "test", false, "all"));
    try testing.expect(!suiteMatches("beat-c", "nbody_f64", "app", true, "ct-mark"));
}
