const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const crypto = @import("crypto.zig");

/// Append-only bespoke line-record state store for the roc-bench Coordinator.
/// Zero JSON: every file is a deterministic pipe-delimited record log.
pub const Variant = struct {
    id: u64,
    name: []const u8,
    kind: []const u8, // main | atomic | comp | pr | try
    trust: []const u8, // tier1 | tier2
    parents: []const u8, // comma-separated parent ids or "-"
    author: []const u8,
    compiler_path: []const u8, // path or URL to ReleaseFast roc binary
    binary_blake3: []const u8,
    maintainer_sig: []const u8, // Ed25519 signature hex or "-"
    scope: []const u8, // auto | monotone | boundary
    /// The `roc build --opt` level this variant builds benchmarks with. A
    /// variant is a compiler binary at one opt level.
    opt: []const u8,
};

pub const Repo = struct {
    id: u64,
    name: []const u8,
    archetype: []const u8,
    vis: []const u8, // public | private
    cost: f64,
    has_c: bool,
    owner_worker: []const u8,
    source_path: []const u8, // local path or git URL ("private" for private-local)
};

pub const Worker = struct {
    id: u64,
    name: []const u8,
    arch: u64, // 0=arm64-macos, 1=x86_64-linux, 2=arm64-linux
    trust: []const u8, // public-signed | self-only | all-cloud-sandbox
    owner: []const u8,
    pubkey_hex: []const u8,
};

pub const Observation = struct {
    ts: i64,
    x: u64,
    x_ref: u64,
    p: u64,
    m: u64,
    y_fe: f64,
    y_cg: f64,
    y_rt: f64,
    y_rss: f64,
    is_c_ref: bool,
    stdout_blake3: []const u8,
    y_text: f64 = 0.0,
    same_code: bool = false,
    y_bin_size: f64 = 0.0,
    y_compile_rss: f64 = 0.0,
    y_allocs: f64 = 0.0,
    y_alloc_bytes: f64 = 0.0,
    y_insns: f64 = 0.0,
    y_cycles: f64 = 0.0,
    y_branch_misses: f64 = 0.0,
    /// The standard error of each `y` over the job's pairs. Zero means the
    /// job did not say: it ran one pair, or predates these fields.
    se_fe: f64 = 0.0,
    se_cg: f64 = 0.0,
    se_rt: f64 = 0.0,
    se_rss: f64 = 0.0,
    base_ct_ms: f64 = 0.0,
    base_compile_rss_kb: u64 = 0,
    base_rt_ms: f64 = 0.0,
    base_rss_kb: u64 = 0,
    base_text_bytes: u64 = 0,
    base_bin_bytes: u64 = 0,
    base_allocs: u64 = 0,
    base_alloc_bytes: u64 = 0,
    base_insns: u64 = 0,
    base_cycles: u64 = 0,
    base_branch_misses: u64 = 0,
};

pub const Event = struct {
    ts: i64,
    kind: []const u8,
    msg: []const u8,
};

pub const Lease = struct {
    lease_id: u64,
    x: u64,
    x_ref: u64,
    p: u64,
    m: u64,
    is_aa: bool,
    is_c_ref: bool,
    expires_at: i64,
};

pub const MilestoneConfig = struct {
    id: []const u8,
    title: []const u8,
    target_ratio: f64,
};

pub const Store = struct {
    gpa: Allocator,
    data_dir: []const u8,
    milestone: MilestoneConfig,
    variants: std.ArrayList(Variant) = .empty,
    repos: std.ArrayList(Repo) = .empty,
    workers: std.ArrayList(Worker) = .empty,
    observations: std.ArrayList(Observation) = .empty,
    events: std.ArrayList(Event) = .empty,
    leases: std.ArrayList(Lease) = .empty,
    next_lease_id: u64 = 1,

    /// Open the store in `data_dir`. A new store gets `main`, the reference
    /// every other variant is measured against: `default_roc_bin` building at
    /// `default_opt`. An existing store keeps the reference it was made with.
    pub fn init(gpa: Allocator, io: Io, data_dir: []const u8, default_roc_bin: []const u8, default_opt: []const u8) !Store {
        try Io.Dir.cwd().createDirPath(io, data_dir);
        var s: Store = .{
            .gpa = gpa,
            .data_dir = try gpa.dupe(u8, data_dir),
            .milestone = .{
                .id = try gpa.dupe(u8, "beat-idiomatic-c"),
                .title = try gpa.dupe(u8, "Beat Idiomatic C Across the Board"),
                .target_ratio = 1.00,
            },
        };
        try s.loadAll(io);
        if (s.variants.items.len == 0) {
            _ = try s.addVariant(io, "main", "main", "tier2", "-", "roc", default_roc_bin, "-", "-", "auto", default_opt);
        }
        return s;
    }

    pub fn deinit(self: *Store) void {
        const gpa = self.gpa;
        gpa.free(self.data_dir);
        gpa.free(self.milestone.id);
        gpa.free(self.milestone.title);
        for (self.variants.items) |v| {
            gpa.free(v.name);
            gpa.free(v.kind);
            gpa.free(v.trust);
            gpa.free(v.parents);
            gpa.free(v.author);
            gpa.free(v.compiler_path);
            gpa.free(v.binary_blake3);
            gpa.free(v.maintainer_sig);
            gpa.free(v.scope);
            gpa.free(v.opt);
        }
        self.variants.deinit(gpa);
        for (self.repos.items) |r| {
            gpa.free(r.name);
            gpa.free(r.archetype);
            gpa.free(r.vis);
            gpa.free(r.owner_worker);
            gpa.free(r.source_path);
        }
        self.repos.deinit(gpa);
        for (self.workers.items) |w| {
            gpa.free(w.name);
            gpa.free(w.trust);
            gpa.free(w.owner);
            gpa.free(w.pubkey_hex);
        }
        self.workers.deinit(gpa);
        for (self.observations.items) |o| gpa.free(o.stdout_blake3);
        self.observations.deinit(gpa);
        for (self.events.items) |e| {
            gpa.free(e.kind);
            gpa.free(e.msg);
        }
        self.events.deinit(gpa);
        self.leases.deinit(gpa);
    }

    fn pathFor(self: *const Store, name: []const u8) ![]u8 {
        return std.fs.path.join(self.gpa, &.{ self.data_dir, name });
    }

    fn readOptionalFile(self: *const Store, io: Io, name: []const u8) !?[]u8 {
        const p = try self.pathFor(name);
        defer self.gpa.free(p);
        return Io.Dir.cwd().readFileAlloc(io, p, self.gpa, .limited(64 * 1024 * 1024)) catch |err| switch (err) {
            error.FileNotFound => null,
            else => err,
        };
    }

    fn writeAtomic(self: *const Store, io: Io, name: []const u8, data: []const u8) !void {
        const p = try self.pathFor(name);
        defer self.gpa.free(p);
        const ts: u64 = @intCast(@max(@as(i96, 0), Io.Clock.real.now(io).nanoseconds));
        const tmp = try std.fmt.allocPrint(self.gpa, "{s}.tmp.{d}", .{ p, ts });
        defer self.gpa.free(tmp);
        errdefer Io.Dir.cwd().deleteFile(io, tmp) catch {};
        try Io.Dir.cwd().writeFile(io, .{ .sub_path = tmp, .data = data });
        try Io.Dir.cwd().rename(tmp, Io.Dir.cwd(), p, io);
    }

    fn appendLine(self: *const Store, io: Io, name: []const u8, line: []const u8) !void {
        const p = try self.pathFor(name);
        defer self.gpa.free(p);
        var file = try Io.Dir.cwd().createFile(io, p, .{ .truncate = false });
        defer file.close(io);
        const st = try file.stat(io);
        const with_nl = try std.fmt.allocPrint(self.gpa, "{s}\n", .{line});
        defer self.gpa.free(with_nl);
        try file.writePositionalAll(io, with_nl, st.size);
    }

    fn requireSafeField(s: []const u8) !void {
        if (!crypto.isSafeWireField(s)) return error.InvalidWireField;
    }

    fn loadAll(self: *Store, io: Io) !void {
        if (try self.readOptionalFile(io, "milestone.txt")) |bytes| {
            defer self.gpa.free(bytes);
            var it = std.mem.splitScalar(u8, std.mem.trim(u8, bytes, " \r\n"), '|');
            if (it.next()) |tag| {
                if (std.mem.eql(u8, tag, "MILESTONE")) {
                    const id = it.next() orelse "beat-idiomatic-c";
                    const title = it.next() orelse "Beat Idiomatic C Across the Board";
                    const ratio_s = it.next() orelse "1.0";
                    const ratio = std.fmt.parseFloat(f64, ratio_s) catch return error.CorruptStoreLog;
                    self.gpa.free(self.milestone.id);
                    self.gpa.free(self.milestone.title);
                    self.milestone = .{
                        .id = try self.gpa.dupe(u8, id),
                        .title = try self.gpa.dupe(u8, title),
                        .target_ratio = ratio,
                    };
                }
            }
        }
        if (try self.readOptionalFile(io, "variants.log")) |bytes| {
            defer self.gpa.free(bytes);
            var lines = std.mem.splitScalar(u8, bytes, '\n');
            while (lines.next()) |raw| {
                const line = std.mem.trim(u8, raw, " \r\n");
                if (line.len == 0) continue;
                var p = std.mem.splitScalar(u8, line, '|');
                const tag = p.next() orelse return error.CorruptStoreLog;
                if (!std.mem.eql(u8, tag, "VARIANT")) return error.CorruptStoreLog;
                const id = std.fmt.parseInt(u64, p.next() orelse return error.CorruptStoreLog, 10) catch return error.CorruptStoreLog;
                if (id != self.variants.items.len) return error.CorruptStoreLog;
                try self.variants.append(self.gpa, .{
                    .id = id,
                    .name = try self.gpa.dupe(u8, p.next() orelse return error.CorruptStoreLog),
                    .kind = try self.gpa.dupe(u8, p.next() orelse return error.CorruptStoreLog),
                    .trust = try self.gpa.dupe(u8, p.next() orelse return error.CorruptStoreLog),
                    .parents = try self.gpa.dupe(u8, p.next() orelse return error.CorruptStoreLog),
                    .author = try self.gpa.dupe(u8, p.next() orelse return error.CorruptStoreLog),
                    .compiler_path = try self.gpa.dupe(u8, p.next() orelse return error.CorruptStoreLog),
                    .binary_blake3 = try self.gpa.dupe(u8, p.next() orelse "-"),
                    .maintainer_sig = try self.gpa.dupe(u8, p.next() orelse "-"),
                    .scope = try self.gpa.dupe(u8, p.next() orelse "auto"),
                    // Logs written before variants carried an opt level were all measured at speed.
                    .opt = try self.gpa.dupe(u8, p.next() orelse "speed"),
                });
            }
        }
        if (try self.readOptionalFile(io, "repos.log")) |bytes| {
            defer self.gpa.free(bytes);
            var lines = std.mem.splitScalar(u8, bytes, '\n');
            while (lines.next()) |raw| {
                const line = std.mem.trim(u8, raw, " \r\n");
                if (line.len == 0) continue;
                var p = std.mem.splitScalar(u8, line, '|');
                const tag = p.next() orelse return error.CorruptStoreLog;
                if (!std.mem.eql(u8, tag, "REPO")) return error.CorruptStoreLog;
                const id = std.fmt.parseInt(u64, p.next() orelse return error.CorruptStoreLog, 10) catch return error.CorruptStoreLog;
                if (id != self.repos.items.len) return error.CorruptStoreLog;
                try self.repos.append(self.gpa, .{
                    .id = id,
                    .name = try self.gpa.dupe(u8, p.next() orelse return error.CorruptStoreLog),
                    .archetype = try self.gpa.dupe(u8, p.next() orelse return error.CorruptStoreLog),
                    .vis = try self.gpa.dupe(u8, p.next() orelse return error.CorruptStoreLog),
                    .cost = std.fmt.parseFloat(f64, p.next() orelse return error.CorruptStoreLog) catch return error.CorruptStoreLog,
                    .has_c = std.mem.eql(u8, p.next() orelse "0", "1"),
                    .owner_worker = try self.gpa.dupe(u8, p.next() orelse ""),
                    .source_path = try self.gpa.dupe(u8, p.next() orelse ""),
                });
            }
        }
        if (try self.readOptionalFile(io, "workers.log")) |bytes| {
            defer self.gpa.free(bytes);
            var lines = std.mem.splitScalar(u8, bytes, '\n');
            while (lines.next()) |raw| {
                const line = std.mem.trim(u8, raw, " \r\n");
                if (line.len == 0) continue;
                var p = std.mem.splitScalar(u8, line, '|');
                const tag = p.next() orelse return error.CorruptStoreLog;
                if (!std.mem.eql(u8, tag, "WORKER")) return error.CorruptStoreLog;
                const id = std.fmt.parseInt(u64, p.next() orelse return error.CorruptStoreLog, 10) catch return error.CorruptStoreLog;
                if (id != self.workers.items.len) return error.CorruptStoreLog;
                try self.workers.append(self.gpa, .{
                    .id = id,
                    .name = try self.gpa.dupe(u8, p.next() orelse return error.CorruptStoreLog),
                    .arch = std.fmt.parseInt(u64, p.next() orelse return error.CorruptStoreLog, 10) catch return error.CorruptStoreLog,
                    .trust = try self.gpa.dupe(u8, p.next() orelse return error.CorruptStoreLog),
                    .owner = try self.gpa.dupe(u8, p.next() orelse ""),
                    .pubkey_hex = try self.gpa.dupe(u8, p.next() orelse "-"),
                });
            }
        }
        if (try self.readOptionalFile(io, "observations.log")) |bytes| {
            defer self.gpa.free(bytes);
            var lines = std.mem.splitScalar(u8, bytes, '\n');
            while (lines.next()) |raw| {
                const line = std.mem.trim(u8, raw, " \r\n");
                if (line.len == 0) continue;
                var p = std.mem.splitScalar(u8, line, '|');
                const tag = p.next() orelse return error.CorruptStoreLog;
                if (!std.mem.eql(u8, tag, "OBS")) return error.CorruptStoreLog;
                try self.observations.append(self.gpa, .{
                    .ts = std.fmt.parseInt(i64, p.next() orelse return error.CorruptStoreLog, 10) catch return error.CorruptStoreLog,
                    .x = std.fmt.parseInt(u64, p.next() orelse return error.CorruptStoreLog, 10) catch return error.CorruptStoreLog,
                    .x_ref = std.fmt.parseInt(u64, p.next() orelse return error.CorruptStoreLog, 10) catch return error.CorruptStoreLog,
                    .p = std.fmt.parseInt(u64, p.next() orelse return error.CorruptStoreLog, 10) catch return error.CorruptStoreLog,
                    .m = std.fmt.parseInt(u64, p.next() orelse return error.CorruptStoreLog, 10) catch return error.CorruptStoreLog,
                    .y_fe = std.fmt.parseFloat(f64, p.next() orelse return error.CorruptStoreLog) catch return error.CorruptStoreLog,
                    .y_cg = std.fmt.parseFloat(f64, p.next() orelse return error.CorruptStoreLog) catch return error.CorruptStoreLog,
                    .y_rt = std.fmt.parseFloat(f64, p.next() orelse return error.CorruptStoreLog) catch return error.CorruptStoreLog,
                    .y_rss = std.fmt.parseFloat(f64, p.next() orelse return error.CorruptStoreLog) catch return error.CorruptStoreLog,
                    .is_c_ref = std.mem.eql(u8, p.next() orelse "0", "1"),
                    .stdout_blake3 = try self.gpa.dupe(u8, p.next() orelse "-"),
                    .y_text = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .same_code = std.mem.eql(u8, p.next() orelse "0", "1"),
                    .y_bin_size = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .y_compile_rss = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .y_allocs = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .y_alloc_bytes = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .y_insns = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .y_cycles = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .y_branch_misses = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .base_ct_ms = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .base_compile_rss_kb = std.fmt.parseInt(u64, p.next() orelse "0", 10) catch 0,
                    .base_rt_ms = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .base_rss_kb = std.fmt.parseInt(u64, p.next() orelse "0", 10) catch 0,
                    .base_text_bytes = std.fmt.parseInt(u64, p.next() orelse "0", 10) catch 0,
                    .base_bin_bytes = std.fmt.parseInt(u64, p.next() orelse "0", 10) catch 0,
                    .base_allocs = std.fmt.parseInt(u64, p.next() orelse "0", 10) catch 0,
                    .base_alloc_bytes = std.fmt.parseInt(u64, p.next() orelse "0", 10) catch 0,
                    .base_insns = std.fmt.parseInt(u64, p.next() orelse "0", 10) catch 0,
                    .base_cycles = std.fmt.parseInt(u64, p.next() orelse "0", 10) catch 0,
                    .base_branch_misses = std.fmt.parseInt(u64, p.next() orelse "0", 10) catch 0,
                    .se_fe = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .se_cg = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .se_rt = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                    .se_rss = std.fmt.parseFloat(f64, p.next() orelse "0.0") catch 0.0,
                });
            }
        }
        if (try self.readOptionalFile(io, "events.log")) |bytes| {
            defer self.gpa.free(bytes);
            var lines = std.mem.splitScalar(u8, bytes, '\n');
            while (lines.next()) |raw| {
                const line = std.mem.trim(u8, raw, " \r\n");
                if (line.len == 0) continue;
                var p = std.mem.splitScalar(u8, line, '|');
                const tag = p.next() orelse return error.CorruptStoreLog;
                if (!std.mem.eql(u8, tag, "EVENT")) return error.CorruptStoreLog;
                try self.events.append(self.gpa, .{
                    .ts = std.fmt.parseInt(i64, p.next() orelse "0", 10) catch 0,
                    .kind = try self.gpa.dupe(u8, p.next() orelse "INFO"),
                    .msg = try self.gpa.dupe(u8, p.next() orelse ""),
                });
            }
        }
    }

    pub fn setMilestone(self: *Store, io: Io, id: []const u8, title: []const u8, target_ratio: f64) !void {
        try requireSafeField(id);
        try requireSafeField(title);
        if (!std.math.isFinite(target_ratio) or target_ratio <= 0.0) return error.InvalidMilestoneRatio;
        const line = try std.fmt.allocPrint(self.gpa, "MILESTONE|{s}|{s}|{d:.3}\n", .{ id, title, target_ratio });
        defer self.gpa.free(line);
        try self.writeAtomic(io, "milestone.txt", line);
        const new_id = try self.gpa.dupe(u8, id);
        errdefer self.gpa.free(new_id);
        const new_title = try self.gpa.dupe(u8, title);
        self.gpa.free(self.milestone.id);
        self.gpa.free(self.milestone.title);
        self.milestone = .{
            .id = new_id,
            .title = new_title,
            .target_ratio = target_ratio,
        };
    }

    pub fn addVariant(
        self: *Store,
        io: Io,
        name: []const u8,
        kind: []const u8,
        trust: []const u8,
        parents: []const u8,
        author: []const u8,
        compiler_path: []const u8,
        binary_blake3: []const u8,
        maintainer_sig: []const u8,
        scope: []const u8,
        opt: []const u8,
    ) !u64 {
        try requireSafeField(name);
        try requireSafeField(kind);
        try requireSafeField(trust);
        try requireSafeField(parents);
        try requireSafeField(author);
        try requireSafeField(compiler_path);
        try requireSafeField(binary_blake3);
        try requireSafeField(maintainer_sig);
        try requireSafeField(scope);
        try requireSafeField(opt);

        const id: u64 = self.variants.items.len;
        const line = try std.fmt.allocPrint(
            self.gpa,
            "VARIANT|{d}|{s}|{s}|{s}|{s}|{s}|{s}|{s}|{s}|{s}|{s}",
            .{ id, name, kind, trust, parents, author, compiler_path, binary_blake3, maintainer_sig, scope, opt },
        );
        defer self.gpa.free(line);
        try self.appendLine(io, "variants.log", line);

        try self.variants.append(self.gpa, .{
            .id = id,
            .name = try self.gpa.dupe(u8, name),
            .kind = try self.gpa.dupe(u8, kind),
            .trust = try self.gpa.dupe(u8, trust),
            .parents = try self.gpa.dupe(u8, parents),
            .author = try self.gpa.dupe(u8, author),
            .compiler_path = try self.gpa.dupe(u8, compiler_path),
            .binary_blake3 = try self.gpa.dupe(u8, binary_blake3),
            .maintainer_sig = try self.gpa.dupe(u8, maintainer_sig),
            .scope = try self.gpa.dupe(u8, scope),
            .opt = try self.gpa.dupe(u8, opt),
        });
        return id;
    }

    pub fn approveVariant(self: *Store, io: Io, id: u64, sig: []const u8) !bool {
        try requireSafeField(sig);
        if (id >= self.variants.items.len) return false;
        const new_trust = try self.gpa.dupe(u8, "tier2");
        errdefer self.gpa.free(new_trust);
        const new_sig = try self.gpa.dupe(u8, sig);
        errdefer self.gpa.free(new_sig);

        var buf: std.ArrayList(u8) = .empty;
        defer buf.deinit(self.gpa);
        for (self.variants.items, 0..) |v, idx| {
            const t_str = if (idx == id) new_trust else v.trust;
            const s_str = if (idx == id) new_sig else v.maintainer_sig;
            const line = try std.fmt.allocPrint(
                self.gpa,
                "VARIANT|{d}|{s}|{s}|{s}|{s}|{s}|{s}|{s}|{s}|{s}|{s}\n",
                .{ v.id, v.name, v.kind, t_str, v.parents, v.author, v.compiler_path, v.binary_blake3, s_str, v.scope, v.opt },
            );
            defer self.gpa.free(line);
            try buf.appendSlice(self.gpa, line);
        }
        try self.writeAtomic(io, "variants.log", buf.items);

        self.gpa.free(self.variants.items[id].trust);
        self.variants.items[id].trust = new_trust;
        self.gpa.free(self.variants.items[id].maintainer_sig);
        self.variants.items[id].maintainer_sig = new_sig;
        return true;
    }

    pub fn addRepo(
        self: *Store,
        io: Io,
        name: []const u8,
        archetype: []const u8,
        vis: []const u8,
        cost: f64,
        has_c: bool,
        owner_worker: []const u8,
        source_path: []const u8,
    ) !u64 {
        try requireSafeField(name);
        try requireSafeField(archetype);
        try requireSafeField(vis);
        try requireSafeField(owner_worker);
        try requireSafeField(source_path);
        for (self.repos.items) |r| {
            if (std.mem.eql(u8, r.name, name)) return r.id;
        }
        const id: u64 = self.repos.items.len;
        const line = try std.fmt.allocPrint(
            self.gpa,
            "REPO|{d}|{s}|{s}|{s}|{d:.3}|{d}|{s}|{s}",
            .{ id, name, archetype, vis, cost, @as(u8, if (has_c) 1 else 0), owner_worker, source_path },
        );
        defer self.gpa.free(line);
        try self.appendLine(io, "repos.log", line);

        try self.repos.append(self.gpa, .{
            .id = id,
            .name = try self.gpa.dupe(u8, name),
            .archetype = try self.gpa.dupe(u8, archetype),
            .vis = try self.gpa.dupe(u8, vis),
            .cost = cost,
            .has_c = has_c,
            .owner_worker = try self.gpa.dupe(u8, owner_worker),
            .source_path = try self.gpa.dupe(u8, source_path),
        });
        return id;
    }

    pub fn addWorker(
        self: *Store,
        io: Io,
        name: []const u8,
        arch: u64,
        trust: []const u8,
        owner: []const u8,
        pubkey_hex: []const u8,
    ) !u64 {
        try requireSafeField(name);
        try requireSafeField(trust);
        try requireSafeField(owner);
        try requireSafeField(pubkey_hex);
        for (self.workers.items) |w| {
            if (std.mem.eql(u8, w.name, name)) return w.id;
        }
        const id: u64 = self.workers.items.len;
        const line = try std.fmt.allocPrint(
            self.gpa,
            "WORKER|{d}|{s}|{d}|{s}|{s}|{s}",
            .{ id, name, arch, trust, owner, pubkey_hex },
        );
        defer self.gpa.free(line);
        try self.appendLine(io, "workers.log", line);

        try self.workers.append(self.gpa, .{
            .id = id,
            .name = try self.gpa.dupe(u8, name),
            .arch = arch,
            .trust = try self.gpa.dupe(u8, trust),
            .owner = try self.gpa.dupe(u8, owner),
            .pubkey_hex = try self.gpa.dupe(u8, pubkey_hex),
        });
        return id;
    }

    pub fn addObservation(self: *Store, io: Io, obs: Observation) !void {
        try requireSafeField(obs.stdout_blake3);
        const line = try std.fmt.allocPrint(
            self.gpa,
            "OBS|{d}|{d}|{d}|{d}|{d}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d}|{s}|{d:.6}|{d}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.3}|{d}|{d:.3}|{d}|{d}|{d}|{d}|{d}|{d}|{d}|{d}",
            .{
                obs.ts, obs.x, obs.x_ref, obs.p, obs.m,
                obs.y_fe, obs.y_cg, obs.y_rt, obs.y_rss,
                @as(u8, if (obs.is_c_ref) 1 else 0),
                obs.stdout_blake3,
                obs.y_text,
                @as(u8, if (obs.same_code) 1 else 0),
                obs.y_bin_size, obs.y_compile_rss, obs.y_allocs, obs.y_alloc_bytes,
                obs.y_insns, obs.y_cycles, obs.y_branch_misses,
                obs.base_ct_ms, obs.base_compile_rss_kb, obs.base_rt_ms, obs.base_rss_kb,
                obs.base_text_bytes, obs.base_bin_bytes, obs.base_allocs, obs.base_alloc_bytes,
                obs.base_insns, obs.base_cycles, obs.base_branch_misses,
            },
        );
        defer self.gpa.free(line);
        // A format call takes at most 32 arguments, so the standard errors are a second one.
        const full = try std.fmt.allocPrint(self.gpa, "{s}|{d:.6}|{d:.6}|{d:.6}|{d:.6}", .{ line, obs.se_fe, obs.se_cg, obs.se_rt, obs.se_rss });
        defer self.gpa.free(full);
        try self.appendLine(io, "observations.log", full);

        var copy = obs;
        copy.stdout_blake3 = try self.gpa.dupe(u8, obs.stdout_blake3);
        try self.observations.append(self.gpa, copy);
    }

    pub fn addEvent(self: *Store, io: Io, kind: []const u8, msg: []const u8) !void {
        try requireSafeField(kind);
        try requireSafeField(msg);
        const ts: i64 = @intCast(@divTrunc(Io.Clock.real.now(io).nanoseconds, std.time.ns_per_s));
        const line = try std.fmt.allocPrint(self.gpa, "EVENT|{d}|{s}|{s}", .{ ts, kind, msg });
        defer self.gpa.free(line);
        try self.appendLine(io, "events.log", line);

        try self.events.append(self.gpa, .{
            .ts = ts,
            .kind = try self.gpa.dupe(u8, kind),
            .msg = try self.gpa.dupe(u8, msg),
        });
    }

    pub fn pruneExpiredLeases(self: *Store, io: Io) void {
        const now: i64 = @intCast(@divTrunc(Io.Clock.real.now(io).nanoseconds, std.time.ns_per_s));
        var i: usize = 0;
        while (i < self.leases.items.len) {
            if (self.leases.items[i].expires_at <= now) {
                _ = self.leases.swapRemove(i);
            } else {
                i += 1;
            }
        }
    }

    pub fn addLease(self: *Store, io: Io, x: u64, x_ref: u64, p: u64, m: u64, is_aa: bool, is_c_ref: bool, ttl_sec: i64) !u64 {
        self.pruneExpiredLeases(io);
        const now: i64 = @intCast(@divTrunc(Io.Clock.real.now(io).nanoseconds, std.time.ns_per_s));
        const lid = self.next_lease_id;
        self.next_lease_id += 1;
        try self.leases.append(self.gpa, .{
            .lease_id = lid,
            .x = x,
            .x_ref = x_ref,
            .p = p,
            .m = m,
            .is_aa = is_aa,
            .is_c_ref = is_c_ref,
            .expires_at = now + ttl_sec,
        });
        return lid;
    }

    pub fn completeLease(self: *Store, lease_id: u64) void {
        for (self.leases.items, 0..) |l, i| {
            if (l.lease_id == lease_id) {
                _ = self.leases.swapRemove(i);
                return;
            }
        }
    }

    /// Serialize full store state into the bespoke line-record stream expected by `engine.roc`.
    pub fn serializeForEngine(self: *Store, io: Io, cmd: []const u8, arg1: []const u8, arg2: []const u8) ![]u8 {
        self.pruneExpiredLeases(io);
        var buf: Io.Writer.Allocating = .init(self.gpa);
        errdefer buf.deinit();
        const w = &buf.writer;

        try w.print("CMD|{s}|{s}|{s}\n", .{ cmd, arg1, arg2 });
        try w.print("MILESTONE|{s}|{s}|{d:.3}\n", .{ self.milestone.id, self.milestone.title, self.milestone.target_ratio });
        for (self.variants.items) |v| {
            try w.print("VARIANT|{d}|{s}|{s}|{s}|{s}|{s}|{s}\n", .{ v.id, v.name, v.kind, v.trust, v.parents, v.author, v.scope });
        }
        for (self.repos.items) |r| {
            try w.print("REPO|{d}|{s}|{s}|{s}|{d:.3}|{d}|{s}\n", .{
                r.id, r.name, r.archetype, r.vis, r.cost, @as(u8, if (r.has_c) 1 else 0), r.owner_worker,
            });
        }
        for (self.workers.items) |wk| {
            try w.print("WORKER|{d}|{s}|{d}|{s}|{s}\n", .{ wk.id, wk.name, wk.arch, wk.trust, wk.owner });
        }
        for (self.leases.items) |l| {
            try w.print("LEASE|{d}|{d}|{d}\n", .{ l.x, l.p, l.m });
        }
        for (self.observations.items) |o| {
            try w.print("OBS|{d}|{d}|{d}|{d}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d}|{d:.6}|{d}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}|{d:.6}\n", .{
                o.x, o.x_ref, o.p, o.m, o.y_fe, o.y_cg, o.y_rt, o.y_rss,
                @as(u8, if (o.is_c_ref) 1 else 0),
                o.y_text,
                @as(u8, if (o.same_code) 1 else 0),
                o.y_bin_size,
                o.y_compile_rss,
                o.y_allocs,
                o.y_alloc_bytes,
                o.y_insns,
                o.y_cycles,
                o.se_fe,
                o.se_cg,
                o.se_rt,
                o.se_rss,
            });
        }
        const ev_start = if (self.events.items.len > 12) self.events.items.len - 12 else 0;
        for (self.events.items[ev_start..]) |e| {
            try w.print("EVENT|{d}|{s}|{s}\n", .{ e.ts, e.kind, e.msg });
        }
        try w.writeAll("END\n");
        return buf.toOwnedSlice();
    }
};
