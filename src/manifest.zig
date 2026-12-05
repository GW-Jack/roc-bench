const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

/// Declarative `roc-bench.roc` benchmark manifest (Roc syntax, zero JSON).
pub const CBaseline = struct {
    build_cmd: []const []const u8,
    bin_path: []const u8,
    run_args: []const []const u8,

    pub fn deinit(self: CBaseline, gpa: Allocator) void {
        for (self.build_cmd) |a| gpa.free(a);
        gpa.free(self.build_cmd);
        gpa.free(self.bin_path);
        for (self.run_args) |a| gpa.free(a);
        gpa.free(self.run_args);
    }
};

pub const Manifest = struct {
    name: []const u8,
    suite: []const u8,
    mode: []const u8, // "app" | "test" | "check"
    archetype: []const u8,
    roc_entry: []const u8,
    run_args: []const []const u8,
    perturbed_args: []const []const u8,
    expected_stdout_blake3: []const u8,
    float_rel_tol: f64,
    warmup_runs: u64,
    source_git: []const u8,
    source_rev: []const u8,
    source_patch: []const u8,
    c_baseline: ?CBaseline,
    c_tuned: ?CBaseline,

    pub fn deinit(self: *Manifest, gpa: Allocator) void {
        gpa.free(self.name);
        gpa.free(self.suite);
        gpa.free(self.mode);
        gpa.free(self.archetype);
        gpa.free(self.roc_entry);
        for (self.run_args) |a| gpa.free(a);
        gpa.free(self.run_args);
        for (self.perturbed_args) |a| gpa.free(a);
        gpa.free(self.perturbed_args);
        gpa.free(self.expected_stdout_blake3);
        gpa.free(self.source_git);
        gpa.free(self.source_rev);
        gpa.free(self.source_patch);
        if (self.c_baseline) |cb| cb.deinit(gpa);
        if (self.c_tuned) |ct| ct.deinit(gpa);
    }
};

fn trimSpaces(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n,");
}

fn extractQuoted(s: []const u8) ?[]const u8 {
    const start = std.mem.indexOfScalar(u8, s, '"') orelse return null;
    const rest = s[start + 1 ..];
    const end = std.mem.indexOfScalar(u8, rest, '"') orelse return null;
    return rest[0..end];
}

fn extractStringList(gpa: Allocator, s: []const u8) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    errdefer {
        for (list.items) |it| gpa.free(it);
        list.deinit(gpa);
    }
    const open = std.mem.indexOfScalar(u8, s, '[') orelse return list.toOwnedSlice(gpa);
    const close = std.mem.lastIndexOfScalar(u8, s, ']') orelse return list.toOwnedSlice(gpa);
    if (close <= open + 1) return list.toOwnedSlice(gpa);
    var cur = s[open + 1 .. close];
    while (std.mem.indexOfScalar(u8, cur, '"')) |q1| {
        const after1 = cur[q1 + 1 ..];
        const q2 = std.mem.indexOfScalar(u8, after1, '"') orelse break;
        try list.append(gpa, try gpa.dupe(u8, after1[0..q2]));
        cur = after1[q2 + 1 ..];
    }
    return list.toOwnedSlice(gpa);
}

const CBlock = enum { none, idiomatic, tuned };

pub fn parse(gpa: Allocator, text: []const u8) !Manifest {
    var name: ?[]const u8 = null;
    var suite: ?[]const u8 = null;
    var mode: ?[]const u8 = null;
    var archetype: ?[]const u8 = null;
    var roc_entry: ?[]const u8 = null;
    var run_args: []const []const u8 = try gpa.alloc([]const u8, 0);
    var perturbed_args: []const []const u8 = try gpa.alloc([]const u8, 0);
    var expected_hash: ?[]const u8 = null;
    var float_rel_tol: f64 = 0.0;
    var warmup_runs: u64 = 2;
    var source_git: ?[]const u8 = null;
    var source_rev: ?[]const u8 = null;
    var source_patch: ?[]const u8 = null;

    var block: CBlock = .none;

    var has_c_baseline = false;
    var c_build_cmd: []const []const u8 = try gpa.alloc([]const u8, 0);
    var c_bin_path: ?[]const u8 = null;
    var c_run_args: []const []const u8 = try gpa.alloc([]const u8, 0);

    var has_c_tuned = false;
    var ct_build_cmd: []const []const u8 = try gpa.alloc([]const u8, 0);
    var ct_bin_path: ?[]const u8 = null;
    var ct_run_args: []const []const u8 = try gpa.alloc([]const u8, 0);

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        const no_comment = if (std.mem.indexOfScalar(u8, raw_line, '#')) |ci| raw_line[0..ci] else raw_line;
        const line = trimSpaces(no_comment);
        if (line.len == 0) continue;

        if (std.mem.startsWith(u8, line, "c_baseline")) {
            if (std.mem.indexOf(u8, line, "IdiomaticC") != null) {
                block = .idiomatic;
                has_c_baseline = true;
            } else if (std.mem.indexOf(u8, line, "None") != null) {
                block = .none;
                has_c_baseline = false;
            }
            continue;
        }
        if (std.mem.startsWith(u8, line, "c_tuned")) {
            if (std.mem.indexOf(u8, line, "TunedC") != null) {
                block = .tuned;
                has_c_tuned = true;
            } else if (std.mem.indexOf(u8, line, "None") != null) {
                block = .none;
                has_c_tuned = false;
            }
            continue;
        }
        if (block != .none and std.mem.indexOf(u8, line, "})") != null) {
            block = .none;
            continue;
        }

        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        const key = trimSpaces(line[0..colon]);
        const val = trimSpaces(line[colon + 1 ..]);

        switch (block) {
            .none => {
                if (std.mem.eql(u8, key, "name")) {
                    if (extractQuoted(val)) |q| {
                        if (name) |old| gpa.free(old);
                        name = try gpa.dupe(u8, q);
                    }
                } else if (std.mem.eql(u8, key, "suite")) {
                    if (extractQuoted(val)) |q| {
                        if (suite) |old| gpa.free(old);
                        suite = try gpa.dupe(u8, q);
                    }
                } else if (std.mem.eql(u8, key, "mode")) {
                    if (extractQuoted(val)) |q| {
                        if (mode) |old| gpa.free(old);
                        mode = try gpa.dupe(u8, q);
                    }
                } else if (std.mem.eql(u8, key, "archetype")) {
                    if (extractQuoted(val)) |q| {
                        if (archetype) |old| gpa.free(old);
                        archetype = try gpa.dupe(u8, q);
                    }
                } else if (std.mem.eql(u8, key, "roc_entry")) {
                    if (extractQuoted(val)) |q| {
                        if (roc_entry) |old| gpa.free(old);
                        roc_entry = try gpa.dupe(u8, q);
                    }
                } else if (std.mem.eql(u8, key, "expected_stdout_blake3")) {
                    if (extractQuoted(val)) |q| {
                        if (expected_hash) |old| gpa.free(old);
                        expected_hash = try gpa.dupe(u8, q);
                    }
                } else if (std.mem.eql(u8, key, "float_rel_tol")) {
                    float_rel_tol = std.fmt.parseFloat(f64, val) catch float_rel_tol;
                } else if (std.mem.eql(u8, key, "warmup_runs")) {
                    warmup_runs = std.fmt.parseInt(u64, val, 10) catch warmup_runs;
                } else if (std.mem.eql(u8, key, "run_args")) {
                    for (run_args) |a| gpa.free(a);
                    gpa.free(run_args);
                    run_args = try extractStringList(gpa, val);
                } else if (std.mem.eql(u8, key, "perturbed_args")) {
                    for (perturbed_args) |a| gpa.free(a);
                    gpa.free(perturbed_args);
                    perturbed_args = try extractStringList(gpa, val);
                } else if (std.mem.eql(u8, key, "source_git")) {
                    if (extractQuoted(val)) |q| {
                        if (source_git) |old| gpa.free(old);
                        source_git = try gpa.dupe(u8, q);
                    }
                } else if (std.mem.eql(u8, key, "source_rev")) {
                    if (extractQuoted(val)) |q| {
                        if (source_rev) |old| gpa.free(old);
                        source_rev = try gpa.dupe(u8, q);
                    }
                } else if (std.mem.eql(u8, key, "source_patch")) {
                    if (extractQuoted(val)) |q| {
                        if (source_patch) |old| gpa.free(old);
                        source_patch = try gpa.dupe(u8, q);
                    }
                }
            },
            .idiomatic => {
                if (std.mem.eql(u8, key, "build_cmd")) {
                    for (c_build_cmd) |a| gpa.free(a);
                    gpa.free(c_build_cmd);
                    c_build_cmd = try extractStringList(gpa, val);
                } else if (std.mem.eql(u8, key, "bin_path")) {
                    if (extractQuoted(val)) |q| {
                        if (c_bin_path) |old| gpa.free(old);
                        c_bin_path = try gpa.dupe(u8, q);
                    }
                } else if (std.mem.eql(u8, key, "run_args")) {
                    for (c_run_args) |a| gpa.free(a);
                    gpa.free(c_run_args);
                    c_run_args = try extractStringList(gpa, val);
                }
            },
            .tuned => {
                if (std.mem.eql(u8, key, "build_cmd")) {
                    for (ct_build_cmd) |a| gpa.free(a);
                    gpa.free(ct_build_cmd);
                    ct_build_cmd = try extractStringList(gpa, val);
                } else if (std.mem.eql(u8, key, "bin_path")) {
                    if (extractQuoted(val)) |q| {
                        if (ct_bin_path) |old| gpa.free(old);
                        ct_bin_path = try gpa.dupe(u8, q);
                    }
                } else if (std.mem.eql(u8, key, "run_args")) {
                    for (ct_run_args) |a| gpa.free(a);
                    gpa.free(ct_run_args);
                    ct_run_args = try extractStringList(gpa, val);
                }
            },
        }
    }

    const cb: ?CBaseline = if (has_c_baseline) .{
        .build_cmd = c_build_cmd,
        .bin_path = c_bin_path orelse try gpa.dupe(u8, "bench_c/bench_c"),
        .run_args = c_run_args,
    } else blk: {
        for (c_build_cmd) |a| gpa.free(a);
        gpa.free(c_build_cmd);
        if (c_bin_path) |p| gpa.free(p);
        for (c_run_args) |a| gpa.free(a);
        gpa.free(c_run_args);
        break :blk null;
    };

    const ct: ?CBaseline = if (has_c_tuned) .{
        .build_cmd = ct_build_cmd,
        .bin_path = ct_bin_path orelse try gpa.dupe(u8, "c_tuned_bin"),
        .run_args = ct_run_args,
    } else blk: {
        for (ct_build_cmd) |a| gpa.free(a);
        gpa.free(ct_build_cmd);
        if (ct_bin_path) |p| gpa.free(p);
        for (ct_run_args) |a| gpa.free(a);
        gpa.free(ct_run_args);
        break :blk null;
    };

    return .{
        .name = name orelse try gpa.dupe(u8, "unnamed-bench"),
        .suite = suite orelse try gpa.dupe(u8, "default"),
        .mode = mode orelse try gpa.dupe(u8, "app"),
        .archetype = archetype orelse try gpa.dupe(u8, "general"),
        .roc_entry = roc_entry orelse try gpa.dupe(u8, "main.roc"),
        .run_args = run_args,
        .perturbed_args = perturbed_args,
        .expected_stdout_blake3 = expected_hash orelse try gpa.dupe(u8, ""),
        .float_rel_tol = float_rel_tol,
        .warmup_runs = warmup_runs,
        .source_git = source_git orelse try gpa.dupe(u8, ""),
        .source_rev = source_rev orelse try gpa.dupe(u8, ""),
        .source_patch = source_patch orelse try gpa.dupe(u8, ""),
        .c_baseline = cb,
        .c_tuned = ct,
    };
}

pub fn loadFromDir(gpa: Allocator, io: Io, dir_path: []const u8) !Manifest {
    const full = try std.fs.path.join(gpa, &.{ dir_path, "roc-bench.roc" });
    defer gpa.free(full);
    const bytes = try Io.Dir.cwd().readFileAlloc(io, full, gpa, .limited(1024 * 1024));
    defer gpa.free(bytes);
    return parse(gpa, bytes);
}

pub fn scaffold(gpa: Allocator, io: Io, dir_path: []const u8, name: []const u8, with_c: bool) !void {
    try Io.Dir.cwd().createDirPath(io, dir_path);
    const manifest_path = try std.fs.path.join(gpa, &.{ dir_path, "roc-bench.roc" });
    defer gpa.free(manifest_path);

    const content = if (with_c)
        try std.fmt.allocPrint(gpa,
            \\# roc-bench manifest (declarative Roc record, zero JSON)
            \\manifest = {{
            \\    name: "{s}",
            \\    suite: "custom",
            \\    mode: "app",
            \\    archetype: "numeric-loop",
            \\    roc_entry: "main.roc",
            \\    run_args: [],
            \\    perturbed_args: [],
            \\    expected_stdout_blake3: "",
            \\    float_rel_tol: 0.0,
            \\    warmup_runs: 2,
            \\    c_baseline: IdiomaticC({{
            \\        build_cmd: ["clang", "-std=c11", "-O3", "bench_c/main.c", "-o", "bench_c/bench_c", "-lm"],
            \\        bin_path: "bench_c/bench_c",
            \\        run_args: [],
            \\    }}),
            \\    c_tuned: None,
            \\}}
            \\
        , .{name})
    else
        try std.fmt.allocPrint(gpa,
            \\# roc-bench manifest (declarative Roc record, zero JSON)
            \\manifest = {{
            \\    name: "{s}",
            \\    suite: "custom",
            \\    mode: "app",
            \\    archetype: "general",
            \\    roc_entry: "main.roc",
            \\    run_args: [],
            \\    perturbed_args: [],
            \\    expected_stdout_blake3: "",
            \\    float_rel_tol: 0.0,
            \\    warmup_runs: 2,
            \\    c_baseline: None,
            \\    c_tuned: None,
            \\}}
            \\
        , .{name});
    defer gpa.free(content);
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = manifest_path, .data = content });

    if (with_c) {
        const c_dir = try std.fs.path.join(gpa, &.{ dir_path, "bench_c" });
        defer gpa.free(c_dir);
        try Io.Dir.cwd().createDirPath(io, c_dir);
        const c_src = try std.fs.path.join(gpa, &.{ c_dir, "main.c" });
        defer gpa.free(c_src);
        try Io.Dir.cwd().writeFile(io, .{
            .sub_path = c_src,
            .data =
            \\#include <stdio.h>
            \\#include <stdint.h>
            \\
            \\int main(void) {
            \\    uint64_t sum = 0;
            \\    for (uint64_t i = 0; i < 10000000; i++) sum += i * 3 + 1;
            \\    printf("%llu\n", (unsigned long long)sum);
            \\    return 0;
            \\}
            \\
        });
    }
}

test "parse roc-bench.roc manifest with suite, perturbed_args, float_rel_tol, IdiomaticC, TunedC" {
    const testing = std.testing;
    const sample =
        \\manifest = {
        \\    name: "nbody_f64",
        \\    suite: "beat-c",
        \\    mode: "app",
        \\    archetype: "fp/physics",
        \\    roc_entry: "main.roc",
        \\    run_args: [],
        \\    perturbed_args: ["x", "x", "x"],
        \\    expected_stdout_blake3: "",
        \\    float_rel_tol: 1e-6,
        \\    warmup_runs: 2,
        \\    c_baseline: IdiomaticC({
        \\        build_cmd: ["clang", "-std=c11", "-O3", "c_idiomatic.c", "-o", "c_idiomatic_bin", "-lm"],
        \\        bin_path: "c_idiomatic_bin",
        \\        run_args: [],
        \\    }),
        \\    c_tuned: TunedC({
        \\        build_cmd: ["clang", "-std=c11", "-O3", "-march=native", "-flto", "c_tuned.c", "-o", "c_tuned_bin", "-lm"],
        \\        bin_path: "c_tuned_bin",
        \\        run_args: [],
        \\    }),
        \\}
    ;
    var m = try parse(testing.allocator, sample);
    defer m.deinit(testing.allocator);
    try testing.expectEqualStrings("nbody_f64", m.name);
    try testing.expectEqualStrings("beat-c", m.suite);
    try testing.expectEqualStrings("app", m.mode);
    try testing.expectEqualStrings("fp/physics", m.archetype);
    try testing.expectEqual(@as(usize, 3), m.perturbed_args.len);
    try testing.expectApproxEqAbs(@as(f64, 1e-6), m.float_rel_tol, 1e-12);
    try testing.expect(m.c_baseline != null);
    try testing.expect(m.c_tuned != null);
    try testing.expectEqualStrings("c_tuned_bin", m.c_tuned.?.bin_path);
}
