const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const manifest_mod = @import("manifest.zig");
const runner = @import("runner.zig");
const crypto = @import("crypto.zig");

pub const PassStat = struct {
    name: []u8,
    enabled: bool,
    visited: u64,
    changed: u64,
    wall_ns: u64,

    pub fn deinit(self: *PassStat, gpa: Allocator) void {
        gpa.free(self.name);
    }
};

pub const AuditRecord = struct {
    git_sha: []u8,
    target: []u8,
    repo: []u8,
    pass_name: []u8,
    status: []u8, // NO_FIRE | SUBSUMED_BY_LLVM | MEASURED | MISCOMPILE | CRASH | DISABLED
    visited: u64,
    changed: u64,
    wall_ns: u64,
    delta_rt: f64, // ln(full_rt / disabled_rt): negative means the pass SPED UP runtime
    delta_rss: f64, // ln(full_rss / disabled_rss): negative means the pass REDUCED RSS
    delta_text: f64, // ln(full_text / disabled_text): negative means the pass SHRUNK .text
    delta_ct: f64, // ln(full_ct / disabled_ct): positive means the pass ADDED compile time
    enables: []u8, // comma-separated downstream passes whose `changed` dropped, or "-"

    pub fn deinit(self: *AuditRecord, gpa: Allocator) void {
        gpa.free(self.git_sha);
        gpa.free(self.target);
        gpa.free(self.repo);
        gpa.free(self.pass_name);
        gpa.free(self.status);
        gpa.free(self.enables);
    }

    pub fn formatWireLine(self: *const AuditRecord, gpa: Allocator) ![]u8 {
        return std.fmt.allocPrint(
            gpa,
            "PASS_AUDIT|{s}|{s}|{s}|{s}|{s}|{d}|{d}|{d}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{s}\n",
            .{
                self.git_sha,
                self.target,
                self.repo,
                self.pass_name,
                self.status,
                self.visited,
                self.changed,
                self.wall_ns,
                self.delta_rt,
                self.delta_rss,
                self.delta_text,
                self.delta_ct,
                self.enables,
            },
        );
    }
};

const BuildAuditResult = struct {
    stats: std.ArrayList(PassStat),
    code: runner.CodeSectionInfo,
    wall_ms: f64,

    fn deinit(self: *BuildAuditResult, gpa: Allocator) void {
        for (self.stats.items) |*s| s.deinit(gpa);
        self.stats.deinit(gpa);
    }
};

fn parsePassLines(gpa: Allocator, text: []const u8) !std.ArrayList(PassStat) {
    var list: std.ArrayList(PassStat) = .empty;
    errdefer {
        for (list.items) |*s| s.deinit(gpa);
        list.deinit(gpa);
    }

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \r\n");
        if (!std.mem.startsWith(u8, line, "PASS|")) continue;
        var it = std.mem.splitScalar(u8, line, '|');
        _ = it.next(); // PASS
        const name = it.next() orelse continue;
        const enabled = std.mem.eql(u8, it.next() orelse "0", "1");
        const visited = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
        const changed = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
        const wall_ns = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;

        // Aggregate if multiple compilation units emit the same pass name
        var found = false;
        for (list.items) |*existing| {
            if (std.mem.eql(u8, existing.name, name)) {
                existing.enabled = existing.enabled or enabled;
                existing.visited += visited;
                existing.changed += changed;
                existing.wall_ns += wall_ns;
                found = true;
                break;
            }
        }
        if (!found) {
            try list.append(gpa, .{
                .name = try gpa.dupe(u8, name),
                .enabled = enabled,
                .visited = visited,
                .changed = changed,
                .wall_ns = wall_ns,
            });
        }
    }
    return list;
}

fn buildWithPassEnv(
    gpa: Allocator,
    io: Io,
    roc_bin: []const u8,
    opt: []const u8,
    repo_dir: []const u8,
    m: manifest_mod.Manifest,
    out_bin: []const u8,
    disable_pass: ?[]const u8,
) !BuildAuditResult {
    const entry_path = try std.fs.path.join(gpa, &.{ repo_dir, m.roc_entry });
    defer gpa.free(entry_path);
    const out_flag = try std.fmt.allocPrint(gpa, "--output={s}", .{out_bin});
    defer gpa.free(out_flag);
    const opt_flag = try std.fmt.allocPrint(gpa, "--opt={s}", .{opt});
    defer gpa.free(opt_flag);

    var env = try runner.buildTimedEnv(gpa);
    defer env.deinit();
    try env.put("HOME", "/tmp");
    try env.put("ROC_PASS_STATS", "1");
    if (disable_pass) |dp| {
        try env.put("ROC_DISABLE_PASS", dp);
    }

    const t0 = Io.Clock.awake.now(io).nanoseconds;
    const res = try std.process.run(gpa, io, .{
        .argv = &.{ roc_bin, "build", "--no-cache", opt_flag, runner.roc_target_flag, out_flag, entry_path },
        .environ_map = &env,
        .stdout_limit = .limited(2 * 1024 * 1024),
        .stderr_limit = .limited(4 * 1024 * 1024),
        .timeout = .{ .duration = .{ .raw = Io.Duration.fromSeconds(90), .clock = .awake } },
    });
    const t1 = Io.Clock.awake.now(io).nanoseconds;
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);

    // Exit code 2 means roc build succeeded with warnings (no errors).
    if (res.term != .exited or (res.term.exited != 0 and res.term.exited != 2)) {
        std.debug.print("roc build failed during pass-audit (disable={s}):\n{s}\n{s}\n", .{
            disable_pass orelse "none",
            res.stdout,
            res.stderr,
        });
        return error.RocBuildFailed;
    }

    var stats = try parsePassLines(gpa, res.stderr);
    if (stats.items.len == 0) {
        stats.deinit(gpa);
        return error.PassStatsNotSupported;
    }
    errdefer {
        for (stats.items) |*s| s.deinit(gpa);
        stats.deinit(gpa);
    }

    const code = try runner.inspectCodeSection(gpa, io, out_bin);
    const wall_ms = @as(f64, @floatFromInt(@max(1, t1 - t0))) / 1_000_000.0;
    return .{
        .stats = stats,
        .code = code,
        .wall_ms = wall_ms,
    };
}

fn findChangedCount(stats: []const PassStat, name: []const u8) u64 {
    for (stats) |s| {
        if (std.mem.eql(u8, s.name, name)) return s.changed;
    }
    return 0;
}

fn computeEnables(gpa: Allocator, self_name: []const u8, base_stats: []const PassStat, dis_stats: []const PassStat) ![]u8 {
    var out: Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var count: usize = 0;
    for (base_stats) |bs| {
        if (std.mem.eql(u8, bs.name, self_name)) continue;
        const dc = findChangedCount(dis_stats, bs.name);
        if (dc < bs.changed) {
            if (count > 0) try out.writer.writeByte(',');
            try out.writer.print("{s}(-{d})", .{ bs.name, bs.changed - dc });
            count += 1;
        }
    }
    if (count == 0) return gpa.dupe(u8, "-");
    return out.toOwnedSlice();
}

fn medianF64(vals: []f64) f64 {
    if (vals.len == 0) return 0.0;
    std.mem.sort(f64, vals, {}, std.sort.asc(f64));
    const mid = vals.len / 2;
    if (vals.len % 2 == 1) return vals[mid];
    return 0.5 * (vals[mid - 1] + vals[mid]);
}

/// Run fast 3-tier leave-one-out pass attribution on a single app benchmark:
/// - Tier A (`changed == 0`): NO_FIRE (0 extra builds, 0 runtime runs)
/// - Tier B (`changed > 0`, identical `.text` BLAKE3): SUBSUMED_BY_LLVM (0 runtime runs)
/// - Tier C (`.text` differs): MEASURED via interleaved paired A/B runs
pub fn auditBenchmark(
    gpa: Allocator,
    io: Io,
    roc_bin: []const u8,
    opt: []const u8,
    repo_dir: []const u8,
    m: manifest_mod.Manifest,
    pass_filter: ?[]const u8,
    pairs: u64,
    scratch_dir: []const u8,
    git_sha: []const u8,
    target: []const u8,
) !std.ArrayList(AuditRecord) {
    try runner.ensurePlatformHosts(gpa, io);
    try runner.prepareExternalSource(gpa, io, repo_dir, m);
    try Io.Dir.cwd().createDirPath(io, scratch_dir);

    const base_bin = try std.fs.path.join(gpa, &.{ scratch_dir, "base_full" });
    defer gpa.free(base_bin);
    const dis_bin = try std.fs.path.join(gpa, &.{ scratch_dir, "ablate_dis" });
    defer gpa.free(dis_bin);

    // 1 untimed warmup build to avoid cold APFS cache skew
    {
        var warm = try buildWithPassEnv(gpa, io, roc_bin, opt, repo_dir, m, base_bin, null);
        warm.deinit(gpa);
    }

    var base = try buildWithPassEnv(gpa, io, roc_bin, opt, repo_dir, m, base_bin, null);
    defer base.deinit(gpa);

    // Warmup execution & capture reference stdout (run in repo_dir so relative fixtures work)
    const base_exec0 = try runner.runSandboxedOnce(gpa, io, base_bin, m.run_args, repo_dir, false, false);
    defer base_exec0.deinit(gpa);
    if (m.expected_stdout_blake3.len > 0 and !std.mem.eql(u8, &base_exec0.stdout_blake3, m.expected_stdout_blake3)) {
        return error.ReferenceOutputMismatch;
    }
    var base_pert_stdout: ?[]u8 = null;
    defer if (base_pert_stdout) |s| gpa.free(s);
    if (m.perturbed_args.len > 0) {
        const bp = try runner.runSandboxedOnce(gpa, io, base_bin, m.perturbed_args, repo_dir, false, false);
        defer bp.deinit(gpa);
        base_pert_stdout = try gpa.dupe(u8, bp.stdout_text);
    }

    var results: std.ArrayList(AuditRecord) = .empty;
    errdefer {
        for (results.items) |*r| r.deinit(gpa);
        results.deinit(gpa);
    }

    const n_pairs: usize = @intCast(@max(1, pairs));
    const rt_ratios = try gpa.alloc(f64, n_pairs);
    defer gpa.free(rt_ratios);
    const rss_ratios = try gpa.alloc(f64, n_pairs);
    defer gpa.free(rss_ratios);

    for (base.stats.items) |ps| {
        if (pass_filter) |pf| {
            if (!std.mem.eql(u8, ps.name, pf)) continue;
        }

        if (!ps.enabled) {
            try results.append(gpa, .{
                .git_sha = try gpa.dupe(u8, git_sha),
                .target = try gpa.dupe(u8, target),
                .repo = try gpa.dupe(u8, m.name),
                .pass_name = try gpa.dupe(u8, ps.name),
                .status = try gpa.dupe(u8, "DISABLED"),
                .visited = ps.visited,
                .changed = ps.changed,
                .wall_ns = ps.wall_ns,
                .delta_rt = 0.0,
                .delta_rss = 0.0,
                .delta_text = 0.0,
                .delta_ct = 0.0,
                .enables = try gpa.dupe(u8, "-"),
            });
            continue;
        }

        if (ps.changed == 0) {
            try results.append(gpa, .{
                .git_sha = try gpa.dupe(u8, git_sha),
                .target = try gpa.dupe(u8, target),
                .repo = try gpa.dupe(u8, m.name),
                .pass_name = try gpa.dupe(u8, ps.name),
                .status = try gpa.dupe(u8, "NO_FIRE"),
                .visited = ps.visited,
                .changed = 0,
                .wall_ns = ps.wall_ns,
                .delta_rt = 0.0,
                .delta_rss = 0.0,
                .delta_text = 0.0,
                .delta_ct = 0.0,
                .enables = try gpa.dupe(u8, "-"),
            });
            continue;
        }

        // Pass fired -> compile with ROC_DISABLE_PASS=<ps.name>
        var dis = try buildWithPassEnv(gpa, io, roc_bin, opt, repo_dir, m, dis_bin, ps.name);
        defer dis.deinit(gpa);

        const enables = try computeEnables(gpa, ps.name, base.stats.items, dis.stats.items);
        errdefer gpa.free(enables);

        const delta_ct = @log(@max(0.01, base.wall_ms) / @max(0.01, dis.wall_ms));
        const delta_text = if (base.code.text_bytes > 0 and dis.code.text_bytes > 0)
            @log(@as(f64, @floatFromInt(base.code.text_bytes)) / @as(f64, @floatFromInt(dis.code.text_bytes)))
        else
            0.0;

        // Tier B: Stage 0 exact .text BLAKE3 check
        if (base.code.text_bytes > 0 and std.mem.eql(u8, &base.code.code_blake3, &dis.code.code_blake3)) {
            try results.append(gpa, .{
                .git_sha = try gpa.dupe(u8, git_sha),
                .target = try gpa.dupe(u8, target),
                .repo = try gpa.dupe(u8, m.name),
                .pass_name = try gpa.dupe(u8, ps.name),
                .status = try gpa.dupe(u8, "SUBSUMED_BY_LLVM"),
                .visited = ps.visited,
                .changed = ps.changed,
                .wall_ns = ps.wall_ns,
                .delta_rt = 0.0,
                .delta_rss = 0.0,
                .delta_text = 0.0,
                .delta_ct = delta_ct,
                .enables = enables,
            });
            continue;
        }

        // Tier C: loadable code/data differs -> interleaved paired A/B measurement (full vs disabled)
        // Warmup disabled binary once; record CRASH instead of aborting the suite if
        // disabling a pass causes the compiled binary to crash or fail execution.
        const dis_warm = runner.runSandboxedOnce(gpa, io, dis_bin, m.run_args, repo_dir, false, false) catch {
            try results.append(gpa, .{
                .git_sha = try gpa.dupe(u8, git_sha),
                .target = try gpa.dupe(u8, target),
                .repo = try gpa.dupe(u8, m.name),
                .pass_name = try gpa.dupe(u8, ps.name),
                .status = try gpa.dupe(u8, "CRASH"),
                .visited = ps.visited,
                .changed = ps.changed,
                .wall_ns = ps.wall_ns,
                .delta_rt = 0.0,
                .delta_rss = 0.0,
                .delta_text = delta_text,
                .delta_ct = delta_ct,
                .enables = enables,
            });
            continue;
        };
        defer dis_warm.deinit(gpa);

        var miscompiled = runner.compareOutputs(base_exec0.stdout_text, dis_warm.stdout_text, m.float_rel_tol) == .diff;
        if (!miscompiled and base_pert_stdout != null) {
            if (runner.runSandboxedOnce(gpa, io, dis_bin, m.perturbed_args, repo_dir, false, false)) |dp| {
                defer dp.deinit(gpa);
                if (runner.compareOutputs(base_pert_stdout.?, dp.stdout_text, m.float_rel_tol) == .diff) {
                    miscompiled = true;
                }
            } else |_| {
                miscompiled = true;
            }
        }
        if (miscompiled) {
            try results.append(gpa, .{
                .git_sha = try gpa.dupe(u8, git_sha),
                .target = try gpa.dupe(u8, target),
                .repo = try gpa.dupe(u8, m.name),
                .pass_name = try gpa.dupe(u8, ps.name),
                .status = try gpa.dupe(u8, "MISCOMPILE"),
                .visited = ps.visited,
                .changed = ps.changed,
                .wall_ns = ps.wall_ns,
                .delta_rt = 0.0,
                .delta_rss = 0.0,
                .delta_text = delta_text,
                .delta_ct = delta_ct,
                .enables = enables,
            });
            continue;
        }

        for (0..n_pairs) |b| {
            const full_first = (b % 2 == 0);
            const r_full = if (full_first)
                try runner.runSandboxedOnce(gpa, io, base_bin, m.run_args, repo_dir, false, false)
            else blk: {
                const rd = try runner.runSandboxedOnce(gpa, io, dis_bin, m.run_args, repo_dir, false, false);
                defer rd.deinit(gpa);
                const rf = try runner.runSandboxedOnce(gpa, io, base_bin, m.run_args, repo_dir, false, false);
                rt_ratios[b] = @log(@as(f64, @floatFromInt(@max(1, rf.runtime_ns))) / @as(f64, @floatFromInt(@max(1, rd.runtime_ns))));
                rss_ratios[b] = @log(@as(f64, @floatFromInt(@max(1, rf.peak_rss_bytes))) / @as(f64, @floatFromInt(@max(1, rd.peak_rss_bytes))));
                break :blk rf;
            };
            defer r_full.deinit(gpa);
            if (full_first) {
                const r_dis = try runner.runSandboxedOnce(gpa, io, dis_bin, m.run_args, repo_dir, false, false);
                defer r_dis.deinit(gpa);
                rt_ratios[b] = @log(@as(f64, @floatFromInt(@max(1, r_full.runtime_ns))) / @as(f64, @floatFromInt(@max(1, r_dis.runtime_ns))));
                rss_ratios[b] = @log(@as(f64, @floatFromInt(@max(1, r_full.peak_rss_bytes))) / @as(f64, @floatFromInt(@max(1, r_dis.peak_rss_bytes))));
            }
        }

        try results.append(gpa, .{
            .git_sha = try gpa.dupe(u8, git_sha),
            .target = try gpa.dupe(u8, target),
            .repo = try gpa.dupe(u8, m.name),
            .pass_name = try gpa.dupe(u8, ps.name),
            .status = try gpa.dupe(u8, "MEASURED"),
            .visited = ps.visited,
            .changed = ps.changed,
            .wall_ns = ps.wall_ns,
            .delta_rt = medianF64(rt_ratios),
            .delta_rss = medianF64(rss_ratios),
            .delta_text = delta_text,
            .delta_ct = delta_ct,
            .enables = enables,
        });
    }

    return results;
}

pub fn parseWireRecords(gpa: Allocator, text: []const u8) !std.ArrayList(AuditRecord) {
    var list: std.ArrayList(AuditRecord) = .empty;
    errdefer {
        for (list.items) |*r| r.deinit(gpa);
        list.deinit(gpa);
    }

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \r\n");
        if (!std.mem.startsWith(u8, line, "PASS_AUDIT|")) continue;
        var it = std.mem.splitScalar(u8, line, '|');
        _ = it.next(); // PASS_AUDIT
        try list.append(gpa, .{
            .git_sha = try gpa.dupe(u8, it.next() orelse "-"),
            .target = try gpa.dupe(u8, it.next() orelse "-"),
            .repo = try gpa.dupe(u8, it.next() orelse "-"),
            .pass_name = try gpa.dupe(u8, it.next() orelse "-"),
            .status = try gpa.dupe(u8, it.next() orelse "NO_FIRE"),
            .visited = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0,
            .changed = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0,
            .wall_ns = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0,
            .delta_rt = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0,
            .delta_rss = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0,
            .delta_text = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0,
            .delta_ct = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0,
            .enables = try gpa.dupe(u8, it.next() orelse "-"),
        });
    }
    return list;
}

fn fmtPct(buf: []u8, log_ratio: f64) []const u8 {
    const pct = (@exp(log_ratio) - 1.0) * 100.0;
    if (@abs(pct) < 0.05) return " 0.0%";
    return std.fmt.bufPrint(buf, "{s}{d:.1}%", .{ if (pct > 0.0) "+" else "", pct }) catch " 0.0%";
}

pub fn renderRepoBreakdown(gpa: Allocator, records: []const AuditRecord, repo_name: []const u8) ![]u8 {
    var out: Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    const w = &out.writer;

    try w.print("COMPILER PASS ATTRIBUTION FOR REPO: {s} (negative RT/RSS = pass sped up / reduced memory)\n", .{repo_name});
    try w.writeAll("  PASS                   | STATUS           | CHANGED | CT(ms) | RT DELTA | RSS DELTA | .TEXT    | ENABLES\n");
    try w.writeAll("  -----------------------+------------------+---------+--------+----------+-----------+----------+------------------------\n");

    var b_rt: [24]u8 = undefined;
    var b_rss: [24]u8 = undefined;
    var b_txt: [24]u8 = undefined;
    var matched: usize = 0;

    for (records) |r| {
        if (!std.mem.eql(u8, r.repo, repo_name)) continue;
        matched += 1;
        const ct_ms = @as(f64, @floatFromInt(r.wall_ns)) / 1_000_000.0;
        const rt_s = fmtPct(&b_rt, r.delta_rt);
        const rss_s = fmtPct(&b_rss, r.delta_rss);
        const txt_s = fmtPct(&b_txt, r.delta_text);
        try w.print(
            "  {s: <22} | {s: <16} | {d: >7} | {d: >6.2} | {s: >8} | {s: >9} | {s: >8} | {s}\n",
            .{ r.pass_name, r.status, r.changed, ct_ms, rt_s, rss_s, txt_s, r.enables },
        );
    }
    if (matched == 0) {
        try w.writeAll("  (no pass-audit records for this repo — run `roc-bench pass-audit --repo ...`)\n");
    }
    return out.toOwnedSlice();
}

const PassSummary = struct {
    name: []const u8,
    total_repos: usize = 0,
    valid_repos: usize = 0,
    fired_repos: usize = 0,
    measured_repos: usize = 0,
    subsumed_repos: usize = 0,
    miscompiled_repos: usize = 0,
    crashed_repos: usize = 0,
    sum_delta_rt: f64 = 0.0,
    sum_delta_rss: f64 = 0.0,
    sum_wall_ns: u64 = 0,
    best_delta_rt: f64 = 0.0,
    best_repo: []const u8 = "-",
    sample_enables: []const u8 = "-",
};

pub fn renderSummaryReport(gpa: Allocator, records: []const AuditRecord) ![]u8 {
    var out: Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    const w = &out.writer;

    if (records.len == 0) {
        try w.writeAll("PASS ROI MATRIX: (no pass-audit data yet — run `roc-bench pass-audit --compiler <ReleaseFast+dev-diagnostics roc> --suite beat-c`)\n");
        return out.toOwnedSlice();
    }

    var summaries: std.ArrayList(PassSummary) = .empty;
    defer summaries.deinit(gpa);

    var mixed_meta = false;
    for (records) |r| {
        if (!std.mem.eql(u8, r.git_sha, records[0].git_sha) or !std.mem.eql(u8, r.target, records[0].target)) {
            mixed_meta = true;
        }
        var idx: ?usize = null;
        for (summaries.items, 0..) |s, i| {
            if (std.mem.eql(u8, s.name, r.pass_name)) {
                idx = i;
                break;
            }
        }
        const i = idx orelse blk: {
            try summaries.append(gpa, .{ .name = r.pass_name });
            break :blk summaries.items.len - 1;
        };
        var s = &summaries.items[i];
        s.total_repos += 1;
        s.sum_wall_ns += r.wall_ns;
        if (r.changed > 0) s.fired_repos += 1;
        if (std.mem.eql(u8, r.status, "MISCOMPILE")) {
            s.miscompiled_repos += 1;
        } else if (std.mem.eql(u8, r.status, "CRASH")) {
            s.crashed_repos += 1;
        } else {
            s.valid_repos += 1;
            if (std.mem.eql(u8, r.status, "SUBSUMED_BY_LLVM")) s.subsumed_repos += 1;
            if (std.mem.eql(u8, r.status, "MEASURED")) {
                s.measured_repos += 1;
                s.sum_delta_rt += r.delta_rt;
                s.sum_delta_rss += r.delta_rss;
                if (r.delta_rt < s.best_delta_rt) {
                    s.best_delta_rt = r.delta_rt;
                    s.best_repo = r.repo;
                }
            }
        }
        if (std.mem.eql(u8, s.sample_enables, "-") and !std.mem.eql(u8, r.enables, "-")) {
            s.sample_enables = r.enables;
        }
    }

    // Sort by geomean runtime improvement (most negative = biggest win first)
    std.mem.sort(PassSummary, summaries.items, {}, struct {
        fn lessThan(_: void, a: PassSummary, b: PassSummary) bool {
            const ga = if (a.valid_repos > 0) a.sum_delta_rt / @as(f64, @floatFromInt(a.valid_repos)) else 0.0;
            const gb = if (b.valid_repos > 0) b.sum_delta_rt / @as(f64, @floatFromInt(b.valid_repos)) else 0.0;
            if (ga != gb) return ga < gb;
            return a.fired_repos > b.fired_repos;
        }
    }.lessThan);

    try w.print(
        "COMPILER PASS ROI MATRIX (git_sha={s}, target={s}{s}, {d} records; negative RT = pass sped up runtime):\n",
        .{ records[0].git_sha, records[0].target, if (mixed_meta) " [WARNING: mixed git_sha/target — filter with --git-sha]" else "", records.len },
    );
    try w.writeAll("  PASS                   | FIRED  | SUBSUMED | BAD  | GEOMEAN RT | BEST RT WIN               | AVG CT  | ENABLES\n");
    try w.writeAll("  -----------------------+--------+----------+------+------------+---------------------------+---------+----------------------\n");

    var b_geo: [24]u8 = undefined;
    var b_best: [24]u8 = undefined;
    var b_fired: [16]u8 = undefined;
    var b_bad: [16]u8 = undefined;
    var b_best_col: [48]u8 = undefined;

    for (summaries.items) |s| {
        const denom = @as(f64, @floatFromInt(@max(1, s.valid_repos)));
        const ct_denom = @as(f64, @floatFromInt(@max(1, s.total_repos)));
        const geo_rt = s.sum_delta_rt / denom;
        const avg_ct_ms = (@as(f64, @floatFromInt(s.sum_wall_ns)) / ct_denom) / 1_000_000.0;
        const fired_s = std.fmt.bufPrint(&b_fired, "{d}/{d}", .{ s.fired_repos, s.total_repos }) catch "0/0";
        const bad_count = s.miscompiled_repos + s.crashed_repos;
        const bad_s = if (bad_count > 0)
            std.fmt.bufPrint(&b_bad, "{d}!", .{bad_count}) catch "!"
        else
            "0";
        const geo_s = fmtPct(&b_geo, geo_rt);
        const best_col = if (s.best_delta_rt < -0.005)
            std.fmt.bufPrint(&b_best_col, "{s} ({s})", .{ fmtPct(&b_best, s.best_delta_rt), s.best_repo }) catch "-"
        else
            "-";

        try w.print(
            "  {s: <22} | {s: >6} | {d: >8} | {s: >4} | {s: >10} | {s: <25} | {d: >5.2}ms | {s}\n",
            .{ s.name, fired_s, s.subsumed_repos, bad_s, geo_s, best_col, avg_ct_ms, s.sample_enables },
        );
    }
    try w.writeAll("\nnext:\n  roc-bench passes --repo <repo_name>\n  roc-bench pass-audit --compiler <ReleaseFast+dev-diagnostics roc> --suite beat-c\n");
    return out.toOwnedSlice();
}

test "parsePassLines aggregates PASS lines cleanly" {
    const gpa = std.testing.allocator;
    const sample =
        \\some compiler warning
        \\PASS|box_reuse|1|42|3|1840000
        \\PASS|range|1|42|0|410000
        \\PASS|box_reuse|1|10|2|160000
    ;
    var list = try parsePassLines(gpa, sample);
    defer {
        for (list.items) |*s| s.deinit(gpa);
        list.deinit(gpa);
    }
    try std.testing.expectEqual(@as(usize, 2), list.items.len);
    try std.testing.expectEqualStrings("box_reuse", list.items[0].name);
    try std.testing.expectEqual(@as(u64, 52), list.items[0].visited);
    try std.testing.expectEqual(@as(u64, 5), list.items[0].changed);
    try std.testing.expectEqual(@as(u64, 2_000_000), list.items[0].wall_ns);
}
