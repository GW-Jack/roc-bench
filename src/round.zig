//! `roc-bench round`: one local optimization round, start to finish.
//!
//! A round measures a candidate compiler against a base compiler on a chosen
//! set of benchmarks, on this machine, and reports the engine's verdict. It
//! needs no coordinator and no worker: the measurements go straight into a
//! local store, in the same form a worker would submit them, so every other
//! command (`pr status`, `repo list`, `repro`, `gaps`) reads that store
//! through `--data-dir`.
//!
//! Each benchmark is measured exactly once per round. The coordinator's
//! scheduler chooses jobs by expected information for a fleet; a person or
//! an agent evaluating one change wants every benchmark covered first.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const crypto = @import("crypto.zig");
const manifest_mod = @import("manifest.zig");
const store_mod = @import("store.zig");
const runner = @import("runner.zig");
const engine_bridge = @import("engine_bridge.zig");

pub const Options = struct {
    name: []const u8,
    cand: runner.Compiler,
    base: runner.Compiler,
    author: []const u8,
    scope: []const u8,
    /// The store this round reads and writes.
    store_dir: []const u8,
    engine_bin: []const u8,
    /// The benchmark directories to measure, each holding a `roc-bench.roc`.
    bench_dirs: []const []const u8,
    pairs: u64,
    /// Measure the base against itself on each benchmark the store has no
    /// such measurement for; the engine calibrates this machine's noise on it.
    with_aa: bool,
    /// Measure the base against each benchmark's C baseline, likewise once.
    with_c: bool,
    keep_scratch: bool,
};

fn out(io: Io, text: []const u8) void {
    Io.File.stdout().writeStreamingAll(io, text) catch {};
}

fn outFmt(gpa: Allocator, io: Io, comptime fmt: []const u8, args: anytype) !void {
    const text = try std.fmt.allocPrint(gpa, fmt, args);
    defer gpa.free(text);
    out(io, text);
}

/// The file that pins a round store to the base it was created for. A store's
/// calibration and C anchors were measured with that base, so they mean
/// nothing next to another one.
const base_pin_file = "round-base.txt";

fn pinLine(gpa: Allocator, base_hash: []const u8, base_opt: []const u8) ![]u8 {
    return std.fmt.allocPrint(gpa, "{s} {s}\n", .{ base_hash, base_opt });
}

/// Whether `store_dir` may hold this base's rounds: it is new, or was pinned
/// to the same binary and opt level.
fn claimStoreForBase(gpa: Allocator, io: Io, store_dir: []const u8, base_hash: []const u8, base_opt: []const u8) !bool {
    try Io.Dir.cwd().createDirPath(io, store_dir);
    const pin_path = try std.fs.path.join(gpa, &.{ store_dir, base_pin_file });
    defer gpa.free(pin_path);
    const want = try pinLine(gpa, base_hash, base_opt);
    defer gpa.free(want);

    if (Io.Dir.cwd().readFileAlloc(io, pin_path, gpa, .limited(1024))) |existing| {
        defer gpa.free(existing);
        return std.mem.eql(u8, existing, want);
    } else |err| switch (err) {
        error.FileNotFound => {},
        else => return err,
    }

    // An unpinned directory that already holds variants is some other store.
    const variants_path = try std.fs.path.join(gpa, &.{ store_dir, "variants.log" });
    defer gpa.free(variants_path);
    if (Io.Dir.cwd().access(io, variants_path, .{})) |_| return false else |_| {}

    try Io.Dir.cwd().writeFile(io, .{ .sub_path = pin_path, .data = want });
    return true;
}

fn hasObservation(store: *const store_mod.Store, x: u64, x_ref: u64, p: u64, m: u64, is_c_ref: bool) bool {
    for (store.observations.items) |o| {
        if (o.x == x and o.x_ref == x_ref and o.p == p and o.m == m and o.is_c_ref == is_c_ref) return true;
    }
    return false;
}

/// Store one paired measurement, as the coordinator stores a worker's result.
fn record(store: *store_mod.Store, io: Io, pr: runner.PairResult, x: u64, x_ref: u64, p: u64, m: u64, is_c_ref: bool) !void {
    const ts: i64 = @intCast(@divTrunc(Io.Clock.real.now(io).nanoseconds, std.time.ns_per_s));
    try store.addObservation(io, .{
        .ts = ts,
        .x = x,
        .x_ref = x_ref,
        .p = p,
        .m = m,
        .y_fe = pr.y_fe,
        .y_cg = pr.y_cg,
        .y_rt = pr.y_rt,
        .y_rss = pr.y_rss,
        .is_c_ref = is_c_ref,
        .stdout_blake3 = &pr.stdout_blake3,
        .y_text = pr.y_text,
        .same_code = pr.same_code,
        .y_bin_size = pr.y_bin_size,
        .y_compile_rss = pr.y_compile_rss,
        .y_allocs = pr.y_allocs,
        .y_alloc_bytes = pr.y_alloc_bytes,
        .y_insns = pr.y_insns,
        .y_cycles = pr.y_cycles,
        .y_branch_misses = pr.y_branch_misses,
        .base_ct_ms = pr.base_ct_ms,
        .base_compile_rss_kb = pr.base_compile_rss_kb,
        .base_rt_ms = pr.base_runtime_ms,
        .base_rss_kb = pr.base_rss_kb,
        .base_text_bytes = pr.base_text_bytes,
        .base_bin_bytes = pr.base_bin_bytes,
        .base_allocs = pr.base_allocs,
        .base_alloc_bytes = pr.base_alloc_bytes,
        .base_insns = pr.base_insns,
        .base_cycles = pr.base_cycles,
        .base_branch_misses = pr.base_branch_misses,
        .se_fe = pr.se_fe,
        .se_cg = pr.se_cg,
        .se_rt = pr.se_rt,
        .se_rss = pr.se_rss,
    });
}

/// A log ratio as a signed percentage, e.g. `+1.2%`.
fn pct(buf: []u8, y: f64) []const u8 {
    const v = (@exp(y) - 1.0) * 100.0;
    // Keep "-0.0%" from appearing for a ratio that rounds to no change.
    const shown = if (@abs(v) < 0.05) 0.0 else v;
    const sign: []const u8 = if (shown > 0.0) "+" else "";
    return std.fmt.bufPrint(buf, "{s}{d:.1}%", .{ sign, shown }) catch "?";
}

/// A log ratio with the half-width of its 95% interval on the linear percentage scale,
/// using exact `exp(y ± h)` half-width (`0.5 * (exp(y+h) - exp(y-h)) * 100`) instead of
/// small-angle `h * 100`. A standard error of zero means one pair was measured.
fn pctErr(buf: []u8, y: f64, se: f64) []const u8 {
    var inner: [16]u8 = undefined;
    const value = pct(&inner, y);
    if (se <= 0.0) return std.fmt.bufPrint(buf, "{s}", .{value}) catch "?";
    const h = runner.normal_975 * se;
    const half_pct = 0.5 * (@exp(y + h) - @exp(y - h)) * 100.0;
    return std.fmt.bufPrint(buf, "{s} ±{d:.1}%", .{ value, half_pct }) catch "?";
}

const Totals = struct {
    measured: u64 = 0,
    failed: u64 = 0,
    miscompiled: u64 = 0,
    same_code: u64 = 0,
    checked: u64 = 0,
    sum_check: f64 = 0.0,
    var_check: f64 = 0.0,
    /// Sums over the benchmarks that are built to an executable: log ratios,
    /// and the squared (widened) standard errors that go with them.
    built: u64 = 0,
    sum_fe: f64 = 0.0,
    sum_cg: f64 = 0.0,
    sum_wall: f64 = 0.0,
    sum_insns: f64 = 0.0,
    var_fe: f64 = 0.0,
    var_cg: f64 = 0.0,
    var_wall: f64 = 0.0,
    /// Sums over the benchmarks whose generated code differs.
    ran: u64 = 0,
    sum_rt: f64 = 0.0,
    var_rt: f64 = 0.0,
    best_rt: f64 = 0.0,
    worst_rt: f64 = 0.0,
    best_name: [64]u8 = undefined,
    best_len: usize = 0,
    worst_name: [64]u8 = undefined,
    worst_len: usize = 0,

    fn noteRuntime(self: *Totals, name: []const u8, y_rt: f64, se_rt: f64) void {
        if (self.ran == 0 or y_rt < self.best_rt) {
            self.best_rt = y_rt;
            self.best_len = @min(name.len, self.best_name.len);
            @memcpy(self.best_name[0..self.best_len], name[0..self.best_len]);
        }
        if (self.ran == 0 or y_rt > self.worst_rt) {
            self.worst_rt = y_rt;
            self.worst_len = @min(name.len, self.worst_name.len);
            @memcpy(self.worst_name[0..self.worst_len], name[0..self.worst_len]);
        }
        self.ran += 1;
        self.sum_rt += y_rt;
        self.var_rt += se_rt * se_rt;
    }
};

/// Print one benchmark's candidate-against-base row and add it to the totals.
fn reportRow(gpa: Allocator, io: Io, m: manifest_mod.Manifest, pr: runner.PairResult, totals: *Totals) !void {
    var b1: [32]u8 = undefined;
    var b2: [32]u8 = undefined;
    var b3: [32]u8 = undefined;
    var b4: [32]u8 = undefined;
    totals.measured += 1;

    const is_app = std.mem.eql(u8, m.mode, "app");
    if (!is_app) {
        // `roc test` and `roc check` benchmarks time the whole command.
        const is_test = std.mem.eql(u8, m.mode, "test");
        const y_cmd = if (is_test) pr.y_rt else pr.y_fe;
        const se_cmd = if (is_test) pr.se_rt else pr.se_fe;
        totals.checked += 1;
        totals.sum_check += y_cmd;
        totals.var_check += se_cmd * se_cmd;
        try outFmt(gpa, io, "{s:<22} {s:<5} command {d:>8.1} -> {d:>8.1} ms  {s}\n", .{
            m.name, m.mode, pr.base_runtime_ms, pr.cand_runtime_ms,
            pctErr(&b1, y_cmd, se_cmd),
        });
        return;
    }

    totals.built += 1;
    totals.sum_fe += pr.y_fe;
    totals.sum_cg += pr.y_cg;
    totals.sum_wall += pr.y_ct_wall;
    totals.sum_insns += pr.y_ct_insns;
    totals.var_fe += pr.se_fe * pr.se_fe;
    totals.var_cg += pr.se_cg * pr.se_cg;
    totals.var_wall += pr.se_ct_wall * pr.se_ct_wall;

    try outFmt(gpa, io, "{s:<22} {s:<5} compile {d:>8.1} -> {d:>8.1} ms  {s}  (fe {s}, cg {s}, insns {s})", .{
        m.name,                                   m.mode,
        pr.base_ct_wall_ms,                       pr.cand_ct_wall_ms,
        pctErr(&b1, pr.y_ct_wall, pr.se_ct_wall), pctErr(&b2, pr.y_fe, pr.se_fe),
        pctErr(&b3, pr.y_cg, pr.se_cg),           pct(&b4, pr.y_ct_insns),
    });

    if (pr.same_code) {
        totals.same_code += 1;
        out(io, "  code identical, not run\n");
        return;
    }

    totals.noteRuntime(m.name, pr.y_rt, pr.se_rt);
    try outFmt(gpa, io, "  run {d:>8.1} -> {d:>8.1} ms  {d:.2}x {s}  (insns {s}, .text {s})\n", .{
        pr.base_runtime_ms, pr.cand_runtime_ms, @exp(pr.y_rt), pctErr(&b1, pr.y_rt, pr.se_rt), pct(&b2, pr.y_insns), pct(&b3, pr.y_text),
    });
}

fn shortHash(hash: []const u8) []const u8 {
    return hash[0..@min(hash.len, 12)];
}

/// Run the round. Returns the process exit code: the engine's verdict code,
/// 1 if a benchmark could not be measured, 3 if the candidate miscompiled one.
pub fn run(gpa: Allocator, io: Io, o: Options) !u8 {
    const cand_hash = try crypto.blake3FileHex(gpa, io, o.cand.bin);
    const base_hash = try crypto.blake3FileHex(gpa, io, o.base.bin);

    if (!try claimStoreForBase(gpa, io, o.store_dir, &base_hash, o.base.opt)) {
        try outFmt(gpa, io, "error: {s} holds measurements against a different base compiler.\nA round store belongs to one base binary at one opt level. Pass another --data-dir, or omit it to use the store for this base.\n", .{o.store_dir});
        return 1;
    }

    var store = try store_mod.Store.init(gpa, io, o.store_dir, o.base.bin, o.base.opt);
    defer store.deinit();

    const wid = try store.addWorker(io, "local", runner.detectArchId(), "all-cloud-sandbox", o.author, "-");

    // A candidate measured before in this store keeps its variant, so its
    // measurements accumulate.
    var vid: ?u64 = null;
    for (store.variants.items[1..]) |v| {
        if (std.mem.eql(u8, v.name, o.name) and std.mem.eql(u8, v.binary_blake3, &cand_hash) and std.mem.eql(u8, v.opt, o.cand.opt)) vid = v.id;
    }
    const x = vid orelse try store.addVariant(io, o.name, "try", "tier1", "-", o.author, o.cand.bin, &cand_hash, "-", o.scope, o.cand.opt);

    const is_control = std.mem.eql(u8, &cand_hash, &base_hash) and std.mem.eql(u8, o.cand.opt, o.base.opt);
    try outFmt(gpa, io,
        \\ROUND:   {s} (variant {d}{s})
        \\CAND:    {s} --opt={s}  blake3 {s}
        \\BASE:    {s} --opt={s}  blake3 {s}  (the reports below call it "main")
        \\STORE:   {s}
        \\PLAN:    {d} benchmark(s), {d} pair(s) each
        \\
        \\
    , .{
        o.name,      x,                if (is_control) ", control: candidate and base are the same compiler" else "",
        o.cand.bin,  o.cand.opt,       shortHash(&cand_hash),
        o.base.bin,  o.base.opt,       shortHash(&base_hash),
        o.store_dir, o.bench_dirs.len, o.pairs,
    });

    const stamp: u64 = @intCast(@max(@as(i96, 0), Io.Clock.real.now(io).nanoseconds));
    const scratch_root = try std.fmt.allocPrint(gpa, "/tmp/roc-bench-round-{d}", .{stamp});
    defer gpa.free(scratch_root);
    defer if (!o.keep_scratch) Io.Dir.cwd().deleteTree(io, scratch_root) catch {};

    var totals: Totals = .{};
    for (o.bench_dirs) |dir| {
        var m = manifest_mod.loadFromDir(gpa, io, dir) catch |err| {
            try outFmt(gpa, io, "{s:<22} FAIL: cannot read its roc-bench.roc ({s})\n", .{ dir, @errorName(err) });
            totals.failed += 1;
            continue;
        };
        defer m.deinit(gpa);

        if (!crypto.isSafePathComponent(m.name)) {
            try outFmt(gpa, io, "{s:<22} FAIL: unsafe benchmark name in roc-bench.roc\n", .{dir});
            totals.failed += 1;
            continue;
        }
        const p = try store.addRepo(io, m.name, m.archetype, "public", 1.0, m.c_baseline != null, "", dir);
        const scratch = try std.fs.path.join(gpa, &.{ scratch_root, m.name });
        defer gpa.free(scratch);
        defer if (!o.keep_scratch) Io.Dir.cwd().deleteTree(io, scratch) catch {};

        if (o.with_aa and !hasObservation(&store, 0, 0, p, wid, false)) {
            if (runner.runInterleavedRocPair(gpa, io, o.base, o.base, dir, m, o.pairs, scratch, false)) |aa| {
                try record(&store, io, aa, 0, 0, p, wid, false);
            } else |err| {
                try outFmt(gpa, io, "{s:<22} FAIL: base against itself ({s})\n", .{ m.name, @errorName(err) });
                totals.failed += 1;
                continue;
            }
        }
        if (o.with_c and m.c_baseline != null and !hasObservation(&store, 0, 0, p, wid, true)) {
            if (runner.runInterleavedVsC(gpa, io, o.base, dir, m, o.pairs, scratch)) |vsc| {
                try record(&store, io, vsc, 0, 0, p, wid, true);
            } else |err| {
                try outFmt(gpa, io, "{s:<22} FAIL: base against C ({s})\n", .{ m.name, @errorName(err) });
                totals.failed += 1;
                continue;
            }
        }

        if (runner.runInterleavedRocPair(gpa, io, o.cand, o.base, dir, m, o.pairs, scratch, true)) |pr| {
            try record(&store, io, pr, x, 0, p, wid, false);
            try reportRow(gpa, io, m, pr, &totals);
        } else |err| {
            if (err == error.Miscompile) {
                totals.miscompiled += 1;
                const ev = try std.fmt.allocPrint(gpa, "MISCOMPILE on variant #{d}, repo #{d}, worker #{d}: output differs from the base's", .{ x, p, wid });
                defer gpa.free(ev);
                try store.addEvent(io, "MISCOMPILE", ev);
                try outFmt(gpa, io, "{s:<22} MISCOMPILE: the candidate's program printed something else than the base's\n", .{m.name});
            } else {
                totals.failed += 1;
                try outFmt(gpa, io, "{s:<22} FAIL: candidate against base ({s})\n", .{ m.name, @errorName(err) });
            }
        }
    }

    var vid_buf: [24]u8 = undefined;
    const vid_s = std.fmt.bufPrint(&vid_buf, "{d}", .{x}) catch unreachable;
    var er = try engine_bridge.runEngine(gpa, io, o.engine_bin, &store, "pr-status", vid_s, "0");
    defer er.deinit(gpa);
    // The engine ends with its own `next:` footer, which names commands
    // without this round's store.
    const verdict_end = std.mem.indexOf(u8, er.output, "\nnext:") orelse er.output.len;

    var b1: [32]u8 = undefined;
    var b2: [32]u8 = undefined;
    var b3: [32]u8 = undefined;
    var b4: [32]u8 = undefined;
    try outFmt(gpa, io, "\nMEASURED: {d} of {d} benchmark(s)", .{ totals.measured, o.bench_dirs.len });
    if (totals.failed > 0) try outFmt(gpa, io, ", {d} failed", .{totals.failed});
    if (totals.miscompiled > 0) try outFmt(gpa, io, ", {d} MISCOMPILED", .{totals.miscompiled});
    out(io, "\n");
    if (totals.built > 0) {
        // A mean of independent means: its standard error is the root of the summed squares over their number.
        const n: f64 = @floatFromInt(totals.built);
        try outFmt(gpa, io, "COMPILE:  geomean {s} wall over {d} built (frontend {s}, codegen {s}, instructions {s})\n", .{
            pctErr(&b1, totals.sum_wall / n, @sqrt(totals.var_wall) / n), totals.built,
            pctErr(&b2, totals.sum_fe / n, @sqrt(totals.var_fe) / n),     pctErr(&b3, totals.sum_cg / n, @sqrt(totals.var_cg) / n),
            pct(&b4, totals.sum_insns / n),
        });
        if (totals.ran > 0) {
            const r: f64 = @floatFromInt(totals.ran);
            try outFmt(gpa, io, "RUNTIME:  geomean {d:.3}x {s} over {d} with changed code (best {s} {d:.2}x, worst {s} {d:.2}x); {d} identical\n", .{
                @exp(totals.sum_rt / r), pctErr(&b1, totals.sum_rt / r, @sqrt(totals.var_rt) / r),
                totals.ran,              totals.best_name[0..totals.best_len],
                @exp(totals.best_rt),    totals.worst_name[0..totals.worst_len],
                @exp(totals.worst_rt),   totals.same_code,
            });
        } else {
            try outFmt(gpa, io, "RUNTIME:  not measured: all {d} built benchmark(s) have identical code\n", .{totals.same_code});
        }
        // The geomeans count every benchmark. The engine's typical change does not: it sets
        // aside the ones that stand apart, so the two differ by exactly these.
        var lines = std.mem.splitScalar(u8, er.output[0..verdict_end], '\n');
        var apart: usize = 0;
        while (nextStandout(&lines)) |standout| : (apart += 1) {
            try outFmt(gpa, io, "{s}{s} {s} {s}", .{ if (apart == 0) "APART:    " else "; ", standout.repo, standout.metric, standout.delta });
        }
        if (apart > 0) out(io, "\n          These are in the geomeans above and set aside in the engine's typical change below.\n");
        out(io, "          ± is the 95% interval over the pairs. Instruction counts repeat almost exactly; a time that moves while they do not is noise.\n");
    }
    if (totals.checked > 0) {
        const cn: f64 = @floatFromInt(totals.checked);
        try outFmt(gpa, io, "CHECK/TEST: geomean {s} wall over {d} command benchmark(s)\n", .{
            pctErr(&b1, totals.sum_check / cn, @sqrt(totals.var_check) / cn), totals.checked,
        });
    }
    out(io, "\n");

    out(io, "ENGINE VERDICT (from every measurement in this store, each weighted by its ± above):\n");
    out(io, er.output[0..verdict_end]);
    try outFmt(gpa, io,
        \\
        \\
        \\next:
        \\  roc-bench --data-dir {s} repo list
        \\
    , .{o.store_dir});
    // The engine names the benchmark to reproduce when one stands apart.
    if (engineReproArgs(er.output[verdict_end..])) |args| {
        try outFmt(gpa, io, "  roc-bench --data-dir {s} repro {s}\n", .{ o.store_dir, args });
    } else {
        try outFmt(gpa, io, "  roc-bench --data-dir {s} repro {d} --repo <name>\n", .{ o.store_dir, x });
    }

    if (totals.miscompiled > 0) return 3;
    if (totals.failed > 0) return 1;
    return er.exit_code;
}

/// A benchmark the engine set apart from the typical change: one line of its
/// CANARY ALERTS or TARGETED WINS block.
const Standout = struct { repo: []const u8, metric: []const u8, delta: []const u8 };

/// The next standout in the engine's report, which writes one as
/// `  ! repo=NAME  metric=METRIC  DELTA  (z=Z)`, with `+` in place of `!` for a win.
fn nextStandout(lines: *std.mem.SplitIterator(u8, .scalar)) ?Standout {
    while (lines.next()) |line| {
        const rest = if (std.mem.startsWith(u8, line, "  ! repo="))
            line["  ! repo=".len..]
        else if (std.mem.startsWith(u8, line, "  + repo="))
            line["  + repo=".len..]
        else
            continue;
        var fields = std.mem.tokenizeScalar(u8, rest, ' ');
        const repo = fields.next() orelse continue;
        const metric = fields.next() orelse continue;
        const delta = fields.next() orelse continue;
        if (!std.mem.startsWith(u8, metric, "metric=")) continue;
        return .{ .repo = repo, .metric = metric["metric=".len..], .delta = delta };
    }
    return null;
}

/// The arguments of the `repro` command in the engine's `next:` footer, if it names one.
fn engineReproArgs(footer: []const u8) ?[]const u8 {
    const prefix = "  roc-bench repro ";
    var lines = std.mem.splitScalar(u8, footer, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, prefix)) return line[prefix.len..];
    }
    return null;
}

test "standouts and the repro command are read from the engine's report" {
    const testing = std.testing;
    const report =
        \\CANARY ALERTS (change vs main; each stands apart from the typical change):
        \\  ! repo=nbody_f64  metric=runtime  +154.1%  (z=65.504)
        \\
        \\TARGETED WINS (change vs main; each stands apart from the typical change):
        \\  + repo=match_arms_4k  metric=codegen_ct  -46.4%  (z=-36.752)
        \\
        \\next:
        \\  roc-bench repro 1 --repo nbody_f64
        \\  roc-bench gaps
    ;
    var lines = std.mem.splitScalar(u8, report, '\n');
    const canary = nextStandout(&lines).?;
    try testing.expectEqualStrings("nbody_f64", canary.repo);
    try testing.expectEqualStrings("runtime", canary.metric);
    try testing.expectEqualStrings("+154.1%", canary.delta);
    const win = nextStandout(&lines).?;
    try testing.expectEqualStrings("match_arms_4k", win.repo);
    try testing.expectEqualStrings("codegen_ct", win.metric);
    try testing.expectEqualStrings("-46.4%", win.delta);
    try testing.expect(nextStandout(&lines) == null);
    try testing.expectEqualStrings("1 --repo nbody_f64", engineReproArgs(report).?);
    try testing.expect(engineReproArgs("next:\n  roc-bench gaps\n") == null);
}

test "pct shows a signed percentage and no negative zero" {
    const testing = std.testing;
    var buf: [32]u8 = undefined;
    try testing.expectEqualStrings("+10.0%", pct(&buf, @log(1.1)));
    try testing.expectEqualStrings("-50.0%", pct(&buf, @log(0.5)));
    try testing.expectEqualStrings("0.0%", pct(&buf, -0.0001));
    try testing.expectEqualStrings("+10.0% ±5.4%", pctErr(&buf, @log(1.1), 0.025));
    try testing.expectEqualStrings("+10.0%", pctErr(&buf, @log(1.1), 0.0));
}
