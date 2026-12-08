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

const GlobalOpts = struct {
    url: ?[]const u8 = null,
    data_dir: []const u8 = "data",
    roc_bin: []const u8 = "../roc/zig-out/bin/roc",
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
        \\  --engine-bin <path>        Path to compiled pure-Roc engine [default: .cache/roc-bench-engine]
        \\  --allow-debug-compiler     Permit Debug roc compiler (correctness testing only)
        \\
        \\COMMANDS:
        \\  coordinator start [--port 8787] [--host 127.0.0.1]
        \\  gaps                                     Active milestone progress & highest-payoff gaps
        \\  try [name] [--compiler PATH] [--author U] [--scope monotone|boundary|auto] [--cross-arch] [--local-only] [--wait]
        \\  pr list | pr eval <name> [--compiler PATH] [--scope monotone|boundary|auto] | pr approve <id> | pr status <id>
        \\  compose <idA> <idB> [--compiler PATH]    Register or project PR composition
        \\  repro <ref> --repo <name|dir> [--pairs 3]  Auto-download verified binaries & run paired A/B (never rebuild main!)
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
        \\  suite list [--root benchmarks] [--suite S] [--filter Q]
        \\  suite verify [--root benchmarks] [--suite S] [--filter Q] [--pairs 2]
        \\  suite submit [--root benchmarks] [--suite S] [--filter Q]
        \\  worker init [--name N] [--trust public-signed|self-only|all-cloud-sandbox] [--owner U]
        \\  worker start [--worker-id ID] [--once | --max-jobs N] [--pairs 3] [--private-repo-dir DIR]
        \\  worker status                            Show fleet workers, noise grades & Information Gain
        \\  milestone set <id> <title> <target_x_c>  Swap active community milestone
        \\  export-snapshot | update-site            Emit bespoke snapshot for read-only website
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

fn manifestMatchesFilter(m: manifest_mod.Manifest, suite_filter: ?[]const u8, substr_filter: ?[]const u8) bool {
    if (suite_filter) |sf| {
        if (!std.mem.eql(u8, m.suite, sf)) return false;
    }
    if (substr_filter) |qf| {
        if (std.mem.indexOf(u8, m.name, qf) == null and
            std.mem.indexOf(u8, m.archetype, qf) == null and
            std.mem.indexOf(u8, m.suite, qf) == null)
            return false;
    }
    return true;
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
        var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin);
        defer store.deinit();
        return engine_bridge.runEngine(gpa, io, opts.engine_bin, &store, cmd, arg1, arg2);
    }
}

pub fn main(init: std.process.Init) !u8 {
    const gpa = init.gpa;
    const io = init.io;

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
            i += 1;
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
        } else {
            try cmd_args.append(gpa, a);
        }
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
        const js = try std.fmt.allocPrint(gpa, "window.ROC_BENCH_SNAPSHOT = `\n{s}`;\n", .{er.output});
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
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin);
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
                try q.writer.print("git_sha={s}", .{s});
                first = false;
            }
            if (repo_f) |r| {
                if (!first) try q.writer.writeByte('&');
                try q.writer.print("repo={s}", .{r});
                first = false;
            }
            if (pass_f) |p| {
                if (!first) try q.writer.writeByte('&');
                try q.writer.print("pass={s}", .{p});
            }
            var resp = try client.getText(gpa, io, url, q.writer.buffered());
            defer resp.deinit(gpa);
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

        const report = if (repo_f) |rn|
            try pass_audit.renderRepoBreakdown(gpa, recs.items, rn)
        else
            try pass_audit.renderSummaryReport(gpa, recs.items);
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

        for (target_dirs.items, 0..) |dir, idx| {
            var m = try manifest_mod.loadFromDir(gpa, io, dir);
            defer m.deinit(gpa);

            const hdr = try std.fmt.allocPrint(gpa, "[{d}/{d}] auditing passes on {s} ({s})...\n", .{ idx + 1, target_dirs.items.len, m.name, dir });
            defer gpa.free(hdr);
            writeStderr(io, hdr);

            const scratch = try std.fmt.allocPrint(gpa, "/tmp/roc-bench-pass-audit-{s}", .{m.name});
            defer gpa.free(scratch);

            var recs = pass_audit.auditBenchmark(gpa, io, compiler, dir, m, pass_filter, pairs, scratch, git_sha, target) catch |err| {
                if (err == error.PassStatsNotSupported) {
                    writeStderr(io, "error: compiler did not emit PASS| lines for ROC_PASS_STATS=1.\nBuild a diagnostic ReleaseFast compiler with:\n  zig build roc -Doptimize=ReleaseFast -Ddev-diagnostics\n");
                    return 1;
                }
                return err;
            };
            defer recs.deinit(gpa);

            for (recs.items) |rec| {
                const wline = try rec.formatWireLine(gpa);
                defer gpa.free(wline);
                try wire_batch.writer.writeAll(wline);
                try all_records.append(gpa, rec);
            }
        }

        // Persist locally in <data-dir>/pass_audits.log
        try Io.Dir.cwd().createDirPath(io, opts.data_dir);
        const local_path = try std.fs.path.join(gpa, &.{ opts.data_dir, "pass_audits.log" });
        defer gpa.free(local_path);
        try Io.Dir.cwd().writeFile(io, .{ .sub_path = local_path, .data = wire_batch.writer.buffered() });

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

        const report = if (target_dirs.items.len == 1)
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
            const path = if (ref.len > 0)
                try std.fmt.allocPrint(gpa, "/api/artifacts/list?ref={s}", .{ref})
            else
                try gpa.dupe(u8, "/api/artifacts/list");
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
    // TRY (Unmerged Local Commit -> Tier-1 Cloud / Self-Only)
    // -------------------------------------------------------------------------
    if (std.mem.eql(u8, cmd, "try")) {
        const name = if (rest.len > 0 and !std.mem.startsWith(u8, rest[0], "-")) rest[0] else "try-local";
        const compiler = findFlagValue(rest, "--compiler") orelse opts.roc_bin;
        const author = findFlagValue(rest, "--author") orelse (init.environ_map.get("USER") orelse "dev");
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

        const bin_hash = crypto.blake3FileHex(gpa, io, compiler) catch @as([64]u8, @splat('0'));
        const payload = try std.fmt.allocPrint(
            gpa,
            "VARIANT|{s}|try|tier1|-|{s}|{s}|{s}|-|{s}\n",
            .{ name, author, compiler, &bin_hash, scope },
        );
        defer gpa.free(payload);

        var vid_str: []u8 = undefined;
        var uploaded_note: []u8 = try gpa.dupe(u8, "local-only");
        defer gpa.free(uploaded_note);

        if (opts.url) |url| {
            var resp = try client.postText(gpa, io, url, "/api/variants/register", payload);
            defer resp.deinit(gpa);
            const trimmed = std.mem.trim(u8, resp.body, " \r\n");
            if (!std.mem.startsWith(u8, trimmed, "OK|")) {
                writeStderr(io, resp.body);
                return 1;
            }
            vid_str = try gpa.dupe(u8, trimmed["OK|".len..]);

            if (!hasFlag(rest, "--local-only")) {
                const vid_num = std.fmt.parseInt(u64, vid_str, 10) catch 0;
                const target = findFlagValue(rest, "--target") orelse artifacts.hostTarget();
                const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), false);
                defer if (tok) |t| gpa.free(t);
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
            var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin);
            defer store.deinit();
            const vid = try store.addVariant(io, name, "try", "tier1", "-", author, compiler, &bin_hash, "-", scope);
            vid_str = try std.fmt.allocPrint(gpa, "{d}", .{vid});
        }
        defer gpa.free(vid_str);

        const out = try std.fmt.allocPrint(
            gpa,
            "SUBMITTED TRY: id={s}  name={s}  scope={s}  trust=tier1 (cloud-sandbox + self-only workers)\nBINARY BLAKE3: {s}\nARTIFACT:      {s}\n\nnext:\n  roc-bench worker start --once\n  roc-bench pr status {s}\n",
            .{ vid_str, name, scope, &bin_hash, uploaded_note, vid_str },
        );
        defer gpa.free(out);
        writeStdout(io, out);

        if (hasFlag(rest, "--wait")) {
            var er = try queryEngine(gpa, io, opts, "pr-status", vid_str, "1");
            defer er.deinit(gpa);
            writeStdout(io, er.output);
            return er.exit_code;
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
            const name = if (rest.len > 1) rest[1] else "pr-unnamed";
            const compiler = findFlagValue(rest, "--compiler") orelse opts.roc_bin;
            const author = findFlagValue(rest, "--author") orelse (init.environ_map.get("USER") orelse "dev");
            const trust = if (hasFlag(rest, "--approve")) "tier2" else "tier1";
            const scope = if (hasFlag(rest, "--cross-arch"))
                "boundary"
            else if (findFlagValue(rest, "--scope")) |s|
                s
            else
                runner.detectCompilerScope(gpa, io, compiler);
            const bin_hash = crypto.blake3FileHex(gpa, io, compiler) catch @as([64]u8, @splat('0'));

            // Sign binary digest if approved
            var sig_str: []u8 = try gpa.dupe(u8, "-");
            defer gpa.free(sig_str);
            if (hasFlag(rest, "--approve")) {
                const kp = crypto.generateKeyPair(io);
                const sig = try crypto.signHex(&kp.secret_hex, &bin_hash);
                gpa.free(sig_str);
                sig_str = try gpa.dupe(u8, &sig);
            }

            const payload = try std.fmt.allocPrint(
                gpa,
                "VARIANT|{s}|pr|{s}|-|{s}|{s}|{s}|{s}|{s}\n",
                .{ name, trust, author, compiler, &bin_hash, sig_str, scope },
            );
            defer gpa.free(payload);

            if (opts.url) |url| {
                var resp = try client.postText(gpa, io, url, "/api/variants/register", payload);
                defer resp.deinit(gpa);
                const trimmed = std.mem.trim(u8, resp.body, " \r\n");
                if (resp.status == .ok and std.mem.startsWith(u8, trimmed, "OK|") and !hasFlag(rest, "--local-only")) {
                    const vid_num = std.fmt.parseInt(u64, trimmed["OK|".len..], 10) catch 0;
                    const tier = if (hasFlag(rest, "--approve")) "keep" else "try";
                    const target = findFlagValue(rest, "--target") orelse artifacts.hostTarget();
                    const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), hasFlag(rest, "--approve"));
                    defer if (tok) |t| gpa.free(t);
                    if (artifacts.uploadAndRegister(gpa, io, init.environ_map, url, vid_num, tier, target, compiler, findFlagValue(rest, "--git-sha"), sig_str, tok)) |up_val| {
                        var up = up_val;
                        up.deinit(gpa);
                    } else |_| {}
                }
                writeStdout(io, resp.body);
                return resp.exit_code;
            } else {
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin);
                defer store.deinit();
                const vid = try store.addVariant(io, name, "pr", trust, "-", author, compiler, &bin_hash, sig_str, scope);
                const m = try std.fmt.allocPrint(gpa, "OK|{d}\n", .{vid});
                defer gpa.free(m);
                writeStdout(io, m);
                return 0;
            }
        } else if (std.mem.eql(u8, sub, "approve")) {
            const vid_s = if (rest.len > 1) rest[1] else "1";
            const kp = crypto.generateKeyPair(io);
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
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin);
                defer store.deinit();
                const vid = std.fmt.parseInt(u64, vid_s, 10) catch 0;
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
            const cname = findFlagValue(rest, "--name") orelse try std.fmt.allocPrint(gpa, "comp({s}+{s})", .{ a_id, b_id });
            const parents = try std.fmt.allocPrint(gpa, "{s},{s}", .{ a_id, b_id });
            defer gpa.free(parents);
            const bin_hash = crypto.blake3FileHex(gpa, io, comp_bin) catch @as([64]u8, @splat('0'));
            const payload = try std.fmt.allocPrint(gpa, "VARIANT|{s}|comp|tier2|{s}|roc|{s}|{s}|-|boundary\n", .{ cname, parents, comp_bin, &bin_hash });
            defer gpa.free(payload);
            if (opts.url) |url| {
                var resp = try client.postText(gpa, io, url, "/api/variants/register", payload);
                defer resp.deinit(gpa);
                const trimmed = std.mem.trim(u8, resp.body, " \r\n");
                if (resp.status == .ok and std.mem.startsWith(u8, trimmed, "OK|") and !hasFlag(rest, "--local-only")) {
                    const vid_num = std.fmt.parseInt(u64, trimmed["OK|".len..], 10) catch 0;
                    const target = findFlagValue(rest, "--target") orelse artifacts.hostTarget();
                    const tok = try artifacts.resolveToken(gpa, io, init.environ_map, findFlagValue(rest, "--token"), true);
                    defer if (tok) |t| gpa.free(t);
                    if (artifacts.uploadAndRegister(gpa, io, init.environ_map, url, vid_num, "keep", target, comp_bin, findFlagValue(rest, "--git-sha"), "-", tok)) |up_val| {
                        var up = up_val;
                        up.deinit(gpa);
                    } else |_| {}
                }
                writeStdout(io, resp.body);
                return resp.exit_code;
            } else {
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin);
                defer store.deinit();
                const vid = try store.addVariant(io, cname, "comp", "tier2", parents, "roc", comp_bin, &bin_hash, "-", "boundary");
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

        var cand_bin: []const u8 = opts.roc_bin;
        var ref_bin: []const u8 = opts.roc_bin;
        var vlabel: []const u8 = "custom";

        const explicit_ref = findFlagValue(rest, "--ref-compiler");
        const explicit_cand = findFlagValue(rest, "--compiler");
        const ref_arg = if (rest.len > 0 and !std.mem.startsWith(u8, rest[0], "-")) rest[0] else null;

        if (explicit_ref) |r| {
            ref_bin = r;
        } else if (opts.url) |url| {
            // Auto-fetch cached `main` binary from R2 — never force agents to rebuild `main`!
            if (artifacts.resolveAndFetch(gpa, io, init.environ_map, url, "main", null)) |res_val| {
                var res = res_val;
                defer res.deinit(gpa);
                owned_ref = try gpa.dupe(u8, res.local_path);
                ref_bin = owned_ref.?;
            } else |_| {}
        }

        if (explicit_cand) |ec| {
            cand_bin = ec;
        } else if (ref_arg) |arg| {
            if (opts.url) |url| {
                var res = artifacts.resolveAndFetch(gpa, io, init.environ_map, url, arg, null) catch |err| {
                    const em = try std.fmt.allocPrint(gpa, "error: could not fetch prebuilt binary for '{s}': {s}\n", .{ arg, @errorName(err) });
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
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin);
                defer store.deinit();
                if (vid < store.variants.items.len) {
                    owned_cand = try gpa.dupe(u8, store.variants.items[vid].compiler_path);
                    cand_bin = owned_cand.?;
                    owned_vname = try gpa.dupe(u8, store.variants.items[vid].name);
                    vlabel = owned_vname.?;
                    if (owned_ref == null and store.variants.items.len > 0 and store.variants.items[0].compiler_path.len > 0) {
                        owned_ref = try gpa.dupe(u8, store.variants.items[0].compiler_path);
                        ref_bin = owned_ref.?;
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

        const res = try runner.runInterleavedRocPair(gpa, io, cand_bin, ref_bin, repo_dir, m, pairs, "/tmp/roc-bench-repro", false);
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
            \\BASE_ROC:     {s}
            \\CAND_ROC:     {s}
            \\STDOUT_B3:    {s}
            \\COMPILE:      {d:.1}ms -> {d:.1}ms ({d:.2}x, fe={d:.2}x cg={d:.2}x) | peak_rss: {d:.1}MB -> {d:.1}MB ({d:.2}x)
            \\RUNTIME:      {d:.2}ms -> {d:.2}ms ({d:.2}x) | peak_rss: {d:.2}MB -> {d:.2}MB ({d:.2}x)
            \\
        ,
            .{
                vlabel, m.name, pairs, ref_bin, cand_bin, &res.stdout_blake3,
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

            const aa = try runner.runInterleavedRocPair(gpa, io, opts.roc_bin, opts.roc_bin, dir, m, pairs, "/tmp/roc-bench-verify", false);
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
                const vsc = try runner.runInterleavedVsC(gpa, io, opts.roc_bin, dir, m, pairs, "/tmp/roc-bench-verify-c");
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
                const vst = try runner.runInterleavedVsCBaseline(gpa, io, opts.roc_bin, dir, m, ct, pairs, "/tmp/roc-bench-verify-ct");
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
                var resp = try client.postText(gpa, io, url, "/api/repos/register", payload);
                defer resp.deinit(gpa);
                writeStdout(io, "REPO SUBMITTED: ");
                writeStdout(io, m.name);
                writeStdout(io, " (");
                writeStdout(io, vis);
                writeStdout(io, ")\nRESPONSE:       ");
                writeStdout(io, resp.body);
                return resp.exit_code;
            } else {
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin);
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

        if (std.mem.eql(u8, sub, "list")) {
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

            var passed: usize = 0;
            var failed: usize = 0;
            writeStdout(io, "NAME                  SUITE         MODE   STATUS   AGREE   PERTURB  BLAKE3_PREFIX\n");
            for (dirs) |d| {
                var m = manifest_mod.loadFromDir(gpa, io, d) catch continue;
                defer m.deinit(gpa);
                if (!manifestMatchesFilter(m, suite_filter, substr_filter)) continue;

                const scratch = try std.fmt.allocPrint(gpa, "/tmp/roc-bench-sv-{s}", .{m.name});
                defer gpa.free(scratch);
                const aa = runner.runInterleavedRocPair(gpa, io, opts.roc_bin, opts.roc_bin, d, m, pairs, scratch, false) catch |err| {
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
                    if (runner.runInterleavedVsC(gpa, io, opts.roc_bin, d, m, pairs, cscratch)) |vsc| {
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
                    if (runner.runInterleavedVsCBaseline(gpa, io, opts.roc_bin, d, m, m.c_tuned.?, 1, tscratch)) |vst| {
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
                    var resp = try client.postText(gpa, io, url, "/api/repos/register", payload);
                    defer resp.deinit(gpa);
                    const msg = try std.fmt.allocPrint(gpa, "SUBMITTED: {s:<21} ({s}) -> {s}", .{ m.name, m.suite, resp.body });
                    defer gpa.free(msg);
                    writeStdout(io, msg);
                } else {
                    var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin);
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
                var resp = try client.postText(gpa, io, url, "/api/workers/register", payload);
                defer resp.deinit(gpa);
                const trimmed = std.mem.trim(u8, resp.body, " \r\n");
                if (!std.mem.startsWith(u8, trimmed, "OK|")) {
                    writeStderr(io, resp.body);
                    return 1;
                }
                wid_str = try gpa.dupe(u8, trimmed["OK|".len..]);
            } else {
                var store = try store_mod.Store.init(gpa, io, opts.data_dir, opts.roc_bin);
                defer store.deinit();
                const wid = try store.addWorker(io, name, arch, trust, owner, &kp.public_hex);
                wid_str = try std.fmt.allocPrint(gpa, "{d}", .{wid});
            }
            defer gpa.free(wid_str);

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
            const max_jobs: u64 = if (hasFlag(rest, "--once"))
                1
            else
                std.fmt.parseInt(u64, findFlagValue(rest, "--max-jobs") orelse "1", 10) catch 1;
            const pairs = std.fmt.parseInt(u64, findFlagValue(rest, "--pairs") orelse "2", 10) catch 2;
            const priv_dir = findFlagValue(rest, "--private-repo-dir");

            var completed: u64 = 0;
            while (completed < max_jobs) : (completed += 1) {
                const poll_payload = try std.fmt.allocPrint(gpa, "POLL|{s}\n", .{wid_str});
                defer gpa.free(poll_payload);
                var poll_resp = try client.postText(gpa, io, url, "/api/jobs/poll", poll_payload);
                defer poll_resp.deinit(gpa);
                const line = std.mem.trim(u8, poll_resp.body, " \r\n");

                if (!std.mem.startsWith(u8, line, "JOB|")) {
                    const m = try std.fmt.allocPrint(gpa, "worker[{s}]: {s}\n", .{ wid_str, line });
                    defer gpa.free(m);
                    writeStdout(io, m);
                    break;
                }

                // JOB|lease_id|x|x_ref|p|is_aa|is_c_ref|reason|x_bin|ref_bin|repo_path|repo_name|x_sig|x_hash
                var it = std.mem.splitScalar(u8, line, '|');
                _ = it.next(); // JOB
                const lid = it.next() orelse "0";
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
                _ = it.next(); // x_sig
                const expected_bin_hash = it.next() orelse "-";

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
                    "worker[{s}]: lease={s} ({s}) x={s} ref={s} repo={s} (aa={}, c_ref={})\n",
                    .{ wid_str, lid, reason, x_s, xref_s, repo_name, is_aa, is_c_ref },
                );
                defer gpa.free(status_msg);
                writeStdout(io, status_msg);

                // Verify compiler binary integrity if digest pinned
                if (expected_bin_hash.len == 64) {
                    const actual_hash = try crypto.blake3FileHex(gpa, io, x_bin);
                    if (!std.mem.eql(u8, &actual_hash, expected_bin_hash)) {
                        writeStderr(io, "error: compiler binary BLAKE3 mismatch — refusing to execute!\n");
                        return 1;
                    }
                }

                try runner.checkCompilerBuildMode(gpa, io, x_bin, opts.allow_debug_compiler);

                var m = try manifest_mod.loadFromDir(gpa, io, repo_path);
                defer m.deinit(gpa);

                const scratch = try std.fmt.allocPrint(gpa, "/tmp/roc-bench-w{s}-l{s}", .{ wid_str, lid });
                defer gpa.free(scratch);

                const pair_res = if (is_c_ref)
                    runner.runInterleavedVsC(gpa, io, x_bin, repo_path, m, pairs, scratch)
                else
                    runner.runInterleavedRocPair(gpa, io, x_bin, ref_bin, repo_path, m, pairs, scratch, !is_aa);

                if (pair_res) |pr| {
                    const sub_payload = try std.fmt.allocPrint(
                        gpa,
                        "RESULT|{s}|{s}|{s}|{s}|{s}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d}|{s}|{d:.6}|{d}|-|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.3}|{d}|{d:.3}|{d}|{d}|{d}|{d}|{d}|{d}|{d}|{d}\n",
                        .{
                            lid, x_s, xref_s, p_s, wid_str,
                            pr.y_fe, pr.y_cg, pr.y_rt, pr.y_rss,
                            @as(u8, if (is_c_ref) 1 else 0),
                            &pr.stdout_blake3,
                            pr.y_text,
                            @as(u8, if (pr.same_code) 1 else 0),
                            pr.y_bin_size, pr.y_compile_rss, pr.y_allocs, pr.y_alloc_bytes,
                            pr.y_insns, pr.y_cycles, pr.y_branch_misses,
                            pr.base_ct_ms, pr.base_compile_rss_kb, pr.base_runtime_ms, pr.base_rss_kb,
                            pr.base_text_bytes, pr.base_bin_bytes, pr.base_allocs, pr.base_alloc_bytes,
                            pr.base_insns, pr.base_cycles, pr.base_branch_misses,
                        },
                    );
                    defer gpa.free(sub_payload);
                    var sub_resp = try client.postText(gpa, io, url, "/api/jobs/submit", sub_payload);
                    defer sub_resp.deinit(gpa);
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
                        var mc_resp = try client.postText(gpa, io, url, "/api/jobs/miscompile", mc_payload);
                        defer mc_resp.deinit(gpa);
                        writeStderr(io, "worker: MISCOMPILE detected and reported to coordinator!\n");
                        return 3;
                    }
                    return err;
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
}
