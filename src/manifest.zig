const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const crypto = @import("crypto.zig");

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

/// Strip `# ...` comments only outside double-quoted string literals.
fn stripLineComment(line: []const u8) []const u8 {
    var in_quote = false;
    var escaped = false;
    for (line, 0..) |c, i| {
        if (in_quote) {
            if (escaped) {
                escaped = false;
            } else if (c == '\\') {
                escaped = true;
            } else if (c == '"') {
                in_quote = false;
            }
        } else {
            if (c == '"') {
                in_quote = true;
            } else if (c == '#') {
                return line[0..i];
            }
        }
    }
    return line;
}

/// Decode a single double-quoted string literal (supporting `\"` and `\\`).
fn extractQuotedAlloc(gpa: Allocator, s: []const u8) !?[]u8 {
    const start = std.mem.indexOfScalar(u8, s, '"') orelse return null;
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var i: usize = start + 1;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '\\' and i + 1 < s.len) {
            i += 1;
            const esc = s[i];
            switch (esc) {
                'n' => try out.append(gpa, '\n'),
                'r' => try out.append(gpa, '\r'),
                't' => try out.append(gpa, '\t'),
                '"', '\\' => try out.append(gpa, esc),
                else => {
                    try out.append(gpa, '\\');
                    try out.append(gpa, esc);
                },
            }
        } else if (c == '"') {
            return try out.toOwnedSlice(gpa);
        } else {
            try out.append(gpa, c);
        }
    }
    return error.UnterminatedStringLiteral;
}

fn extractStringList(gpa: Allocator, s: []const u8) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    errdefer {
        for (list.items) |it| gpa.free(it);
        list.deinit(gpa);
    }
    const open = std.mem.indexOfScalar(u8, s, '[') orelse return error.InvalidStringList;
    const close = std.mem.lastIndexOfScalar(u8, s, ']') orelse return error.InvalidStringList;
    if (close <= open + 1) return list.toOwnedSlice(gpa);
    const body = s[open + 1 .. close];
    var i: usize = 0;
    while (i < body.len) {
        if (body[i] != '"') {
            i += 1;
            continue;
        }
        i += 1;
        var item: std.ArrayList(u8) = .empty;
        errdefer item.deinit(gpa);
        var closed = false;
        while (i < body.len) : (i += 1) {
            const c = body[i];
            if (c == '\\' and i + 1 < body.len) {
                i += 1;
                const esc = body[i];
                switch (esc) {
                    'n' => try item.append(gpa, '\n'),
                    'r' => try item.append(gpa, '\r'),
                    't' => try item.append(gpa, '\t'),
                    '"', '\\' => try item.append(gpa, esc),
                    else => {
                        try item.append(gpa, '\\');
                        try item.append(gpa, esc);
                    },
                }
            } else if (c == '"') {
                closed = true;
                i += 1;
                break;
            } else {
                try item.append(gpa, c);
            }
        }
        if (!closed) return error.UnterminatedStringLiteral;
        try list.append(gpa, try item.toOwnedSlice(gpa));
    }
    return list.toOwnedSlice(gpa);
}

fn freeStringList(gpa: Allocator, items: []const []const u8) void {
    for (items) |a| gpa.free(a);
    gpa.free(items);
}

const CBlock = enum { none, idiomatic, tuned };

pub fn parse(gpa: Allocator, text: []const u8) !Manifest {
    var name: ?[]u8 = null;
    errdefer if (name) |v| gpa.free(v);
    var suite: ?[]u8 = null;
    errdefer if (suite) |v| gpa.free(v);
    var mode: ?[]u8 = null;
    errdefer if (mode) |v| gpa.free(v);
    var archetype: ?[]u8 = null;
    errdefer if (archetype) |v| gpa.free(v);
    var roc_entry: ?[]u8 = null;
    errdefer if (roc_entry) |v| gpa.free(v);
    var run_args: []const []const u8 = try gpa.alloc([]const u8, 0);
    errdefer freeStringList(gpa, run_args);
    var perturbed_args: []const []const u8 = try gpa.alloc([]const u8, 0);
    errdefer freeStringList(gpa, perturbed_args);
    var expected_hash: ?[]u8 = null;
    errdefer if (expected_hash) |v| gpa.free(v);
    var float_rel_tol: f64 = 0.0;
    var warmup_runs: u64 = 2;
    var source_git: ?[]u8 = null;
    errdefer if (source_git) |v| gpa.free(v);
    var source_rev: ?[]u8 = null;
    errdefer if (source_rev) |v| gpa.free(v);
    var source_patch: ?[]u8 = null;
    errdefer if (source_patch) |v| gpa.free(v);

    var block: CBlock = .none;

    var has_c_baseline = false;
    var c_build_cmd: []const []const u8 = try gpa.alloc([]const u8, 0);
    errdefer freeStringList(gpa, c_build_cmd);
    var c_bin_path: ?[]u8 = null;
    errdefer if (c_bin_path) |v| gpa.free(v);
    var c_run_args: []const []const u8 = try gpa.alloc([]const u8, 0);
    errdefer freeStringList(gpa, c_run_args);

    var has_c_tuned = false;
    var ct_build_cmd: []const []const u8 = try gpa.alloc([]const u8, 0);
    errdefer freeStringList(gpa, ct_build_cmd);
    var ct_bin_path: ?[]u8 = null;
    errdefer if (ct_bin_path) |v| gpa.free(v);
    var ct_run_args: []const []const u8 = try gpa.alloc([]const u8, 0);
    errdefer freeStringList(gpa, ct_run_args);

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        const no_comment = stripLineComment(raw_line);
        const line = trimSpaces(no_comment);
        if (line.len == 0) continue;

        if (std.mem.startsWith(u8, line, "c_baseline")) {
            if (std.mem.indexOf(u8, line, "IdiomaticC") != null) {
                block = .idiomatic;
                has_c_baseline = true;
                if (std.mem.indexOf(u8, line, "})") != null) {
                    block = .none;
                }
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
                if (std.mem.indexOf(u8, line, "})") != null) {
                    block = .none;
                }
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
        var val_buf: std.ArrayList(u8) = .empty;
        defer val_buf.deinit(gpa);
        try val_buf.appendSlice(gpa, trimSpaces(line[colon + 1 ..]));

        // Join multi-line `[ ... ]` string lists cleanly
        if (std.mem.indexOfScalar(u8, val_buf.items, '[') != null and std.mem.indexOfScalar(u8, val_buf.items, ']') == null) {
            while (lines.next()) |cont_raw| {
                const cont = trimSpaces(stripLineComment(cont_raw));
                if (cont.len == 0) continue;
                try val_buf.append(gpa, ' ');
                try val_buf.appendSlice(gpa, cont);
                if (std.mem.indexOfScalar(u8, cont, ']') != null) break;
            }
        }
        const val = val_buf.items;

        switch (block) {
            .none => {
                if (std.mem.eql(u8, key, "name")) {
                    if (try extractQuotedAlloc(gpa, val)) |q| {
                        if (name) |old| gpa.free(old);
                        name = q;
                    }
                } else if (std.mem.eql(u8, key, "suite")) {
                    if (try extractQuotedAlloc(gpa, val)) |q| {
                        if (suite) |old| gpa.free(old);
                        suite = q;
                    }
                } else if (std.mem.eql(u8, key, "mode")) {
                    if (try extractQuotedAlloc(gpa, val)) |q| {
                        if (mode) |old| gpa.free(old);
                        mode = q;
                    }
                } else if (std.mem.eql(u8, key, "archetype")) {
                    if (try extractQuotedAlloc(gpa, val)) |q| {
                        if (archetype) |old| gpa.free(old);
                        archetype = q;
                    }
                } else if (std.mem.eql(u8, key, "roc_entry")) {
                    if (try extractQuotedAlloc(gpa, val)) |q| {
                        if (roc_entry) |old| gpa.free(old);
                        roc_entry = q;
                    }
                } else if (std.mem.eql(u8, key, "expected_stdout_blake3")) {
                    if (try extractQuotedAlloc(gpa, val)) |q| {
                        if (expected_hash) |old| gpa.free(old);
                        expected_hash = q;
                    }
                } else if (std.mem.eql(u8, key, "float_rel_tol")) {
                    const parsed = std.fmt.parseFloat(f64, val) catch return error.InvalidManifestNumber;
                    if (!std.math.isFinite(parsed) or parsed < 0.0) return error.InvalidManifestNumber;
                    float_rel_tol = parsed;
                } else if (std.mem.eql(u8, key, "warmup_runs")) {
                    warmup_runs = std.fmt.parseInt(u64, val, 10) catch return error.InvalidManifestNumber;
                } else if (std.mem.eql(u8, key, "run_args")) {
                    const next_list = try extractStringList(gpa, val);
                    freeStringList(gpa, run_args);
                    run_args = next_list;
                } else if (std.mem.eql(u8, key, "perturbed_args")) {
                    const next_list = try extractStringList(gpa, val);
                    freeStringList(gpa, perturbed_args);
                    perturbed_args = next_list;
                } else if (std.mem.eql(u8, key, "source_git")) {
                    if (try extractQuotedAlloc(gpa, val)) |q| {
                        if (source_git) |old| gpa.free(old);
                        source_git = q;
                    }
                } else if (std.mem.eql(u8, key, "source_rev")) {
                    if (try extractQuotedAlloc(gpa, val)) |q| {
                        if (source_rev) |old| gpa.free(old);
                        source_rev = q;
                    }
                } else if (std.mem.eql(u8, key, "source_patch")) {
                    if (try extractQuotedAlloc(gpa, val)) |q| {
                        if (source_patch) |old| gpa.free(old);
                        source_patch = q;
                    }
                }
            },
            .idiomatic => {
                if (std.mem.eql(u8, key, "build_cmd")) {
                    const next_list = try extractStringList(gpa, val);
                    freeStringList(gpa, c_build_cmd);
                    c_build_cmd = next_list;
                } else if (std.mem.eql(u8, key, "bin_path")) {
                    if (try extractQuotedAlloc(gpa, val)) |q| {
                        if (c_bin_path) |old| gpa.free(old);
                        c_bin_path = q;
                    }
                } else if (std.mem.eql(u8, key, "run_args")) {
                    const next_list = try extractStringList(gpa, val);
                    freeStringList(gpa, c_run_args);
                    c_run_args = next_list;
                }
            },
            .tuned => {
                if (std.mem.eql(u8, key, "build_cmd")) {
                    const next_list = try extractStringList(gpa, val);
                    freeStringList(gpa, ct_build_cmd);
                    ct_build_cmd = next_list;
                } else if (std.mem.eql(u8, key, "bin_path")) {
                    if (try extractQuotedAlloc(gpa, val)) |q| {
                        if (ct_bin_path) |old| gpa.free(old);
                        ct_bin_path = q;
                    }
                } else if (std.mem.eql(u8, key, "run_args")) {
                    const next_list = try extractStringList(gpa, val);
                    freeStringList(gpa, ct_run_args);
                    ct_run_args = next_list;
                }
            },
        }
    }

    const final_name = name orelse return error.MissingManifestName;
    if (!crypto.isSafePathComponent(final_name) or !crypto.isSafeWireField(final_name)) {
        return error.InvalidManifestName;
    }
    const final_mode = mode orelse try gpa.dupe(u8, "app");
    if (!std.mem.eql(u8, final_mode, "app") and !std.mem.eql(u8, final_mode, "test") and !std.mem.eql(u8, final_mode, "check")) {
        if (mode == null) gpa.free(final_mode);
        return error.InvalidManifestMode;
    }

    const final_suite = suite orelse try gpa.dupe(u8, "default");
    const final_archetype = archetype orelse try gpa.dupe(u8, "general");
    const final_entry = roc_entry orelse try gpa.dupe(u8, "main.roc");
    const final_expected = expected_hash orelse try gpa.dupe(u8, "");
    const final_git = source_git orelse try gpa.dupe(u8, "");
    const final_rev = source_rev orelse try gpa.dupe(u8, "");
    const final_patch = source_patch orelse try gpa.dupe(u8, "");

    const cb: ?CBaseline = if (has_c_baseline) .{
        .build_cmd = c_build_cmd,
        .bin_path = c_bin_path orelse try gpa.dupe(u8, "bench_c/bench_c"),
        .run_args = c_run_args,
    } else blk: {
        freeStringList(gpa, c_build_cmd);
        c_build_cmd = &.{};
        if (c_bin_path) |p| gpa.free(p);
        c_bin_path = null;
        freeStringList(gpa, c_run_args);
        c_run_args = &.{};
        break :blk null;
    };

    const ct: ?CBaseline = if (has_c_tuned) .{
        .build_cmd = ct_build_cmd,
        .bin_path = ct_bin_path orelse try gpa.dupe(u8, "c_tuned_bin"),
        .run_args = ct_run_args,
    } else blk: {
        freeStringList(gpa, ct_build_cmd);
        ct_build_cmd = &.{};
        if (ct_bin_path) |p| gpa.free(p);
        ct_bin_path = null;
        freeStringList(gpa, ct_run_args);
        ct_run_args = &.{};
        break :blk null;
    };

    return .{
        .name = final_name,
        .suite = final_suite,
        .mode = final_mode,
        .archetype = final_archetype,
        .roc_entry = final_entry,
        .run_args = run_args,
        .perturbed_args = perturbed_args,
        .expected_stdout_blake3 = final_expected,
        .float_rel_tol = float_rel_tol,
        .warmup_runs = warmup_runs,
        .source_git = final_git,
        .source_rev = final_rev,
        .source_patch = final_patch,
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

test "parse preserves # inside quotes and rejects NaN or missing name" {
    const testing = std.testing;
    const with_hash =
        \\manifest = {
        \\    name: "hash_test", # trailing comment
        \\    run_args: ["--tag", "a#b", "say \"hi\""],
        \\}
    ;
    var m = try parse(testing.allocator, with_hash);
    defer m.deinit(testing.allocator);
    try testing.expectEqualStrings("hash_test", m.name);
    try testing.expectEqual(@as(usize, 3), m.run_args.len);
    try testing.expectEqualStrings("a#b", m.run_args[1]);
    try testing.expectEqualStrings("say \"hi\"", m.run_args[2]);

    try testing.expectError(error.MissingManifestName, parse(testing.allocator, "manifest = {}\n"));
    try testing.expectError(error.InvalidManifestNumber, parse(testing.allocator, "manifest = {\n name: \"bad\",\n float_rel_tol: NaN,\n}\n"));
}
