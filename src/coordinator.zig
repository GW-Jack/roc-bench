const std = @import("std");
const Io = std.Io;
const http = std.http;
const Allocator = std.mem.Allocator;
const store_mod = @import("store.zig");
const engine_bridge = @import("engine_bridge.zig");
const runner = @import("runner.zig");
const crypto = @import("crypto.zig");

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

pub const CoordinatorConfig = struct {
    host: []const u8 = "127.0.0.1",
    port: u16 = 8787,
    data_dir: []const u8,
    engine_bin: []const u8,
    web_dir: []const u8,
    default_roc_bin: []const u8,
    default_opt: []const u8 = runner.default_opt,
};

/// What `/api/health` answers. `opt` says this coordinator records each
/// variant's opt level and hands it to workers; a client that registers a
/// variant at another level than speed checks for it first, because a
/// coordinator without it would have every worker build at speed.
pub const health_line = "OK|roc-bench-coordinator-v1|opt\n";
pub const opt_capability = "|opt";

fn readBody(gpa: Allocator, req: *http.Server.Request) ![]u8 {
    var body_buf: [4096]u8 = undefined;
    const reader = req.readerExpectContinue(&body_buf) catch return gpa.alloc(u8, 0);
    var out: Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    _ = reader.streamRemaining(&out.writer) catch {};
    return out.toOwnedSlice();
}

fn respondText(req: *http.Server.Request, status: http.Status, body: []const u8, content_type: []const u8, exit_code: ?u8) !void {
    var code_buf: [8]u8 = undefined;
    if (exit_code) |ec| {
        const ec_str = std.fmt.bufPrint(&code_buf, "{d}", .{ec}) catch "0";
        try req.respond(body, .{
            .status = status,
            .keep_alive = false,
            .extra_headers = &.{
                .{ .name = "content-type", .value = content_type },
                .{ .name = "x-exit-code", .value = ec_str },
                .{ .name = "cache-control", .value = "no-cache" },
            },
        });
    } else {
        try req.respond(body, .{
            .status = status,
            .keep_alive = false,
            .extra_headers = &.{
                .{ .name = "content-type", .value = content_type },
                .{ .name = "cache-control", .value = "no-cache" },
            },
        });
    }
}

pub fn serve(gpa: Allocator, io: Io, cfg: CoordinatorConfig) !void {
    var store = try store_mod.Store.init(gpa, io, cfg.data_dir, cfg.default_roc_bin, cfg.default_opt);
    defer store.deinit();

    const addr = try Io.net.IpAddress.parseIp4(cfg.host, cfg.port);
    var listener = try addr.listen(io, .{ .reuse_address = true });
    defer listener.deinit(io);

    std.debug.print("roc-bench coordinator listening on http://{s}:{d}\n", .{ cfg.host, cfg.port });
    std.debug.print("  website:  http://{s}:{d}/\n", .{ cfg.host, cfg.port });
    std.debug.print("  snapshot: http://{s}:{d}/snapshot.txt\n", .{ cfg.host, cfg.port });
    std.debug.print("  data dir: {s}\n", .{cfg.data_dir});

    while (true) {
        const stream = listener.accept(io) catch continue;
        defer stream.close(io);

        var rbuf: [8192]u8 = undefined;
        var wbuf: [8192]u8 = undefined;
        var net_r = stream.reader(io, &rbuf);
        var net_w = stream.writer(io, &wbuf);
        var srv = http.Server.init(&net_r.interface, &net_w.interface);

        var req = srv.receiveHead() catch continue;
        handleRequest(gpa, io, &store, cfg, &req) catch |err| {
            const msg = std.fmt.allocPrint(gpa, "ERR|{s}\n", .{@errorName(err)}) catch "ERR|internal\n";
            defer if (!std.mem.eql(u8, msg, "ERR|internal\n")) gpa.free(msg);
            respondText(&req, .internal_server_error, msg, "text/plain; charset=utf-8", 1) catch {};
        };
    }
}

fn handleRequest(
    gpa: Allocator,
    io: Io,
    store: *store_mod.Store,
    cfg: CoordinatorConfig,
    req: *http.Server.Request,
) !void {
    const target = req.head.target;
    const method = req.head.method;

    // 1. Read-only Website & Health
    if (method == .GET and (std.mem.eql(u8, target, "/") or std.mem.eql(u8, target, "/index.html"))) {
        const index_path = try std.fs.path.join(gpa, &.{ cfg.web_dir, "index.html" });
        defer gpa.free(index_path);
        const html = Io.Dir.cwd().readFileAlloc(io, index_path, gpa, .limited(4 * 1024 * 1024)) catch {
            try respondText(req, .not_found, "web/index.html not found\n", "text/plain; charset=utf-8", null);
            return;
        };
        defer gpa.free(html);
        try respondText(req, .ok, html, "text/html; charset=utf-8", null);
        return;
    }
    if (method == .GET and std.mem.eql(u8, target, "/snapshot_data.js")) {
        var er = try engine_bridge.runEngine(gpa, io, cfg.engine_bin, store, "export-snapshot", "", "");
        defer er.deinit(gpa);
        const escaped = try escapeJsTemplateLiteral(gpa, er.output);
        defer gpa.free(escaped);
        const js = try std.fmt.allocPrint(gpa, "window.ROC_BENCH_SNAPSHOT = `\n{s}`;\n", .{escaped});
        defer gpa.free(js);
        try respondText(req, .ok, js, "application/javascript; charset=utf-8", null);
        return;
    }
    if (method == .GET and std.mem.eql(u8, target, "/snapshot.txt")) {
        var er = try engine_bridge.runEngine(gpa, io, cfg.engine_bin, store, "export-snapshot", "", "");
        defer er.deinit(gpa);
        try respondText(req, .ok, er.output, "text/plain; charset=utf-8", null);
        return;
    }
    if (method == .GET and std.mem.eql(u8, target, "/api/health")) {
        try respondText(req, .ok, health_line, "text/plain; charset=utf-8", 0);
        return;
    }

    // 2. Bespoke Wire POST APIs (zero JSON!)
    if (method == .POST) {
        const body = try readBody(gpa, req);
        defer gpa.free(body);
        const line = std.mem.trim(u8, body, " \r\n");

        if (std.mem.eql(u8, target, "/api/query")) {
            var it = std.mem.splitScalar(u8, line, '|');
            _ = it.next(); // CMD
            const cmd = it.next() orelse "gaps";
            const a1 = it.next() orelse "";
            const a2 = it.next() orelse "";
            var er = try engine_bridge.runEngine(gpa, io, cfg.engine_bin, store, cmd, a1, a2);
            defer er.deinit(gpa);
            try respondText(req, .ok, er.output, "text/plain; charset=utf-8", er.exit_code);
            return;
        }

        if (std.mem.eql(u8, target, "/api/variants/register")) {
            var it = std.mem.splitScalar(u8, line, '|');
            _ = it.next(); // VARIANT
            const name = it.next() orelse "unnamed";
            const kind = it.next() orelse "try";
            _ = it.next(); // caller-supplied trust is ignored; all newly registered variants start as tier1
            const trust: []const u8 = "tier1";
            const parents = it.next() orelse "-";
            const author = it.next() orelse "unknown";
            const compiler_path = it.next() orelse cfg.default_roc_bin;
            const blake3 = it.next() orelse "-";
            _ = it.next(); // maintainer_sig only set via /api/variants/approve
            const sig: []const u8 = "-";
            const scope = it.next() orelse "auto";
            const opt = it.next() orelse runner.default_opt;
            if (!runner.isOptLevel(opt)) {
                try respondText(req, .bad_request, "ERR|unknown_opt_level\n", "text/plain; charset=utf-8", 1);
                return;
            }
            if (!crypto.isSafeWireField(name) or !crypto.isSafeWireField(kind) or !crypto.isSafeWireField(parents) or
                !crypto.isSafeWireField(author) or !crypto.isSafeWireField(compiler_path) or !crypto.isSafeWireField(blake3) or !crypto.isSafeWireField(scope))
            {
                try respondText(req, .bad_request, "ERR|invalid_field\n", "text/plain; charset=utf-8", 1);
                return;
            }
            const vid = try store.addVariant(io, name, kind, trust, parents, author, compiler_path, blake3, sig, scope, opt);
            const ev_msg = try std.fmt.allocPrint(gpa, "Registered {s} ({s}, {s}, scope={s}, opt={s}) by {s}", .{ name, kind, trust, scope, opt, author });
            defer gpa.free(ev_msg);
            try store.addEvent(io, "VARIANT", ev_msg);
            const resp = try std.fmt.allocPrint(gpa, "OK|{d}\n", .{vid});
            defer gpa.free(resp);
            try respondText(req, .ok, resp, "text/plain; charset=utf-8", 0);
            return;
        }

        if (std.mem.eql(u8, target, "/api/variants/approve")) {
            var it = std.mem.splitScalar(u8, line, '|');
            _ = it.next(); // APPROVE
            const vid = std.fmt.parseInt(u64, it.next() orelse "", 10) catch {
                try respondText(req, .bad_request, "ERR|invalid_variant_id\n", "text/plain; charset=utf-8", 1);
                return;
            };
            const sig = it.next() orelse "-";
            if (try store.approveVariant(io, vid, sig)) {
                const ev_msg = try std.fmt.allocPrint(gpa, "Maintainer approved variant #{d} for Tier-2 volunteer fleet", .{vid});
                defer gpa.free(ev_msg);
                try store.addEvent(io, "APPROVE", ev_msg);
                try respondText(req, .ok, "OK|approved\n", "text/plain; charset=utf-8", 0);
            } else {
                try respondText(req, .not_found, "ERR|variant_not_found\n", "text/plain; charset=utf-8", 1);
            }
            return;
        }

        if (std.mem.eql(u8, target, "/api/repos/register")) {
            var it = std.mem.splitScalar(u8, line, '|');
            _ = it.next(); // REPO
            const name = it.next() orelse "repo";
            const arch_type = it.next() orelse "general";
            const vis = it.next() orelse "public";
            const cost = std.fmt.parseFloat(f64, it.next() orelse "1.0") catch 1.0;
            const has_c = std.mem.eql(u8, it.next() orelse "0", "1");
            const owner_wk = it.next() orelse "";
            const src_path = it.next() orelse "";
            const rid = try store.addRepo(io, name, arch_type, vis, cost, has_c, owner_wk, src_path);
            const ev_msg = try std.fmt.allocPrint(gpa, "Onboarded repo {s} ({s}, {s})", .{ name, arch_type, vis });
            defer gpa.free(ev_msg);
            try store.addEvent(io, "REPO", ev_msg);

            var rid_buf: [32]u8 = undefined;
            const rid_s = std.fmt.bufPrint(&rid_buf, "{d}", .{rid}) catch "0";
            var er = try engine_bridge.runEngine(gpa, io, cfg.engine_bin, store, "cold-start", rid_s, "");
            defer er.deinit(gpa);
            const probes_line = std.mem.trim(u8, er.output, " \r\n");
            const probes_csv = if (std.mem.startsWith(u8, probes_line, "PROBES|")) probes_line["PROBES|".len..] else "";
            const resp = try std.fmt.allocPrint(gpa, "OK|{d}|{s}\n", .{ rid, probes_csv });
            defer gpa.free(resp);
            try respondText(req, .ok, resp, "text/plain; charset=utf-8", 0);
            return;
        }

        if (std.mem.eql(u8, target, "/api/workers/register")) {
            var it = std.mem.splitScalar(u8, line, '|');
            _ = it.next(); // WORKER
            const name = it.next() orelse "worker";
            const arch = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            const trust = it.next() orelse "public-signed";
            const owner = it.next() orelse "";
            const pubkey = it.next() orelse "-";
            const wid = try store.addWorker(io, name, arch, trust, owner, pubkey);
            const ev_msg = try std.fmt.allocPrint(gpa, "Worker joined: {s} (arch={d}, {s})", .{ name, arch, trust });
            defer gpa.free(ev_msg);
            try store.addEvent(io, "WORKER", ev_msg);
            const resp = try std.fmt.allocPrint(gpa, "OK|{d}\n", .{wid});
            defer gpa.free(resp);
            try respondText(req, .ok, resp, "text/plain; charset=utf-8", 0);
            return;
        }

        if (std.mem.eql(u8, target, "/api/jobs/poll")) {
            var it = std.mem.splitScalar(u8, line, '|');
            _ = it.next(); // POLL
            const wid_str = it.next() orelse "";
            const wid = std.fmt.parseInt(u64, wid_str, 10) catch {
                try respondText(req, .bad_request, "ERR|invalid_worker_id\n", "text/plain; charset=utf-8", 1);
                return;
            };
            if (wid >= store.workers.items.len or store.repos.items.len == 0) {
                try respondText(req, .ok, "IDLE|no_repos_or_unknown_worker\n", "text/plain; charset=utf-8", 0);
                return;
            }
            var er = try engine_bridge.runEngine(gpa, io, cfg.engine_bin, store, "next-job", wid_str, "");
            defer er.deinit(gpa);
            const resp_line = std.mem.trim(u8, er.output, " \r\n");
            if (!std.mem.startsWith(u8, resp_line, "JOB|")) {
                const idle = try std.fmt.allocPrint(gpa, "{s}\n", .{resp_line});
                defer gpa.free(idle);
                try respondText(req, .ok, idle, "text/plain; charset=utf-8", 0);
                return;
            }
            var jit = std.mem.splitScalar(u8, resp_line, '|');
            _ = jit.next(); // JOB
            const x = std.fmt.parseInt(u64, jit.next() orelse "", 10) catch {
                try respondText(req, .internal_server_error, "ERR|malformed_engine_job\n", "text/plain; charset=utf-8", 1);
                return;
            };
            const x_ref = std.fmt.parseInt(u64, jit.next() orelse "", 10) catch {
                try respondText(req, .internal_server_error, "ERR|malformed_engine_job\n", "text/plain; charset=utf-8", 1);
                return;
            };
            const p = std.fmt.parseInt(u64, jit.next() orelse "", 10) catch {
                try respondText(req, .internal_server_error, "ERR|malformed_engine_job\n", "text/plain; charset=utf-8", 1);
                return;
            };
            if (x >= store.variants.items.len or x_ref >= store.variants.items.len or p >= store.repos.items.len) {
                try respondText(req, .internal_server_error, "ERR|engine_job_out_of_bounds\n", "text/plain; charset=utf-8", 1);
                return;
            }
            const is_aa = std.mem.eql(u8, jit.next() orelse "0", "1");
            const is_c_ref = std.mem.eql(u8, jit.next() orelse "0", "1");
            const reason = jit.next() orelse "active";

            const lid = try store.addLease(io, x, x_ref, p, wid, is_aa, is_c_ref, 1800);
            const vx = store.variants.items[x];
            const vref = store.variants.items[x_ref];
            const rp = store.repos.items[p];

            const job_resp = try std.fmt.allocPrint(
                gpa,
                "JOB|{d}|{d}|{d}|{d}|{d}|{d}|{s}|{s}|{s}|{s}|{s}|{s}|{s}|{s}|{s}\n",
                .{
                    lid, x, x_ref, p,
                    @as(u8, if (is_aa) 1 else 0),
                    @as(u8, if (is_c_ref) 1 else 0),
                    reason, vx.compiler_path, vref.compiler_path, rp.source_path, rp.name, vx.maintainer_sig, vx.binary_blake3,
                    vx.opt, vref.opt,
                },
            );
            defer gpa.free(job_resp);
            try respondText(req, .ok, job_resp, "text/plain; charset=utf-8", 0);
            return;
        }

        if (std.mem.eql(u8, target, "/api/jobs/submit")) {
            var it = std.mem.splitScalar(u8, line, '|');
            _ = it.next(); // RESULT
            const lid = std.fmt.parseInt(u64, it.next() orelse "", 10) catch {
                try respondText(req, .bad_request, "ERR|invalid_lease_id\n", "text/plain; charset=utf-8", 1);
                return;
            };
            const x = std.fmt.parseInt(u64, it.next() orelse "", 10) catch {
                try respondText(req, .bad_request, "ERR|invalid_variant_id\n", "text/plain; charset=utf-8", 1);
                return;
            };
            const x_ref = std.fmt.parseInt(u64, it.next() orelse "", 10) catch {
                try respondText(req, .bad_request, "ERR|invalid_ref_id\n", "text/plain; charset=utf-8", 1);
                return;
            };
            const p = std.fmt.parseInt(u64, it.next() orelse "", 10) catch {
                try respondText(req, .bad_request, "ERR|invalid_repo_id\n", "text/plain; charset=utf-8", 1);
                return;
            };
            const m = std.fmt.parseInt(u64, it.next() orelse "", 10) catch {
                try respondText(req, .bad_request, "ERR|invalid_worker_id\n", "text/plain; charset=utf-8", 1);
                return;
            };
            if (x >= store.variants.items.len or x_ref >= store.variants.items.len or p >= store.repos.items.len or m >= store.workers.items.len) {
                try respondText(req, .bad_request, "ERR|id_out_of_bounds\n", "text/plain; charset=utf-8", 1);
                return;
            }
            const y_fe = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const y_cg = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const y_rt = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const y_rss = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const is_c = std.mem.eql(u8, it.next() orelse "0", "1");
            const hash = it.next() orelse "-";
            const y_text = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const same_code = std.mem.eql(u8, it.next() orelse "0", "1");
            _ = it.next(); // optional worker_sig
            const y_bin_size = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const y_compile_rss = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const y_allocs = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const y_alloc_bytes = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const y_insns = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const y_cycles = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const y_branch_misses = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const base_ct_ms = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const base_compile_rss_kb = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            const base_rt_ms = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const base_rss_kb = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            const base_text_bytes = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            const base_bin_bytes = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            const base_allocs = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            const base_alloc_bytes = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            const base_insns = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            const base_cycles = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            const base_branch_misses = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            // A worker from before these fields sends none, which reads as "not said".
            const se_fe = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const se_cg = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const se_rt = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const se_rss = std.fmt.parseFloat(f64, it.next() orelse "0.0") catch 0.0;
            const ts: i64 = @intCast(@divTrunc(Io.Clock.real.now(io).nanoseconds, std.time.ns_per_s));

            if (lid > 0) store.completeLease(lid);
            try store.addObservation(io, .{
                .ts = ts,
                .x = x,
                .x_ref = x_ref,
                .p = p,
                .m = m,
                .y_fe = y_fe,
                .y_cg = y_cg,
                .y_rt = y_rt,
                .y_rss = y_rss,
                .is_c_ref = is_c,
                .stdout_blake3 = hash,
                .y_text = y_text,
                .same_code = same_code,
                .y_bin_size = y_bin_size,
                .y_compile_rss = y_compile_rss,
                .y_allocs = y_allocs,
                .y_alloc_bytes = y_alloc_bytes,
                .y_insns = y_insns,
                .y_cycles = y_cycles,
                .y_branch_misses = y_branch_misses,
                .base_ct_ms = base_ct_ms,
                .base_compile_rss_kb = base_compile_rss_kb,
                .base_rt_ms = base_rt_ms,
                .base_rss_kb = base_rss_kb,
                .base_text_bytes = base_text_bytes,
                .base_bin_bytes = base_bin_bytes,
                .base_allocs = base_allocs,
                .base_alloc_bytes = base_alloc_bytes,
                .base_insns = base_insns,
                .base_cycles = base_cycles,
                .base_branch_misses = base_branch_misses,
                .se_fe = se_fe,
                .se_cg = se_cg,
                .se_rt = se_rt,
                .se_rss = se_rss,
            });
            try respondText(req, .ok, "OK|recorded\n", "text/plain; charset=utf-8", 0);
            return;
        }

        if (std.mem.eql(u8, target, "/api/jobs/miscompile")) {
            var it = std.mem.splitScalar(u8, line, '|');
            _ = it.next(); // MISCOMPILE
            const lid = std.fmt.parseInt(u64, it.next() orelse "", 10) catch {
                try respondText(req, .bad_request, "ERR|invalid_lease_id\n", "text/plain; charset=utf-8", 1);
                return;
            };
            const x = std.fmt.parseInt(u64, it.next() orelse "", 10) catch {
                try respondText(req, .bad_request, "ERR|invalid_variant_id\n", "text/plain; charset=utf-8", 1);
                return;
            };
            const p = std.fmt.parseInt(u64, it.next() orelse "", 10) catch {
                try respondText(req, .bad_request, "ERR|invalid_repo_id\n", "text/plain; charset=utf-8", 1);
                return;
            };
            const m = std.fmt.parseInt(u64, it.next() orelse "", 10) catch {
                try respondText(req, .bad_request, "ERR|invalid_worker_id\n", "text/plain; charset=utf-8", 1);
                return;
            };
            const detail = it.next() orelse "stdout blake3 mismatch";
            if (!crypto.isSafeWireField(detail)) {
                try respondText(req, .bad_request, "ERR|invalid_field\n", "text/plain; charset=utf-8", 1);
                return;
            }
            if (lid > 0) store.completeLease(lid);
            const ev_msg = try std.fmt.allocPrint(gpa, "MISCOMPILE on variant #{d}, repo #{d}, worker #{d}: {s}", .{ x, p, m, detail });
            defer gpa.free(ev_msg);
            try store.addEvent(io, "MISCOMPILE", ev_msg);
            try respondText(req, .ok, "OK|alerted\n", "text/plain; charset=utf-8", 0);
            return;
        }

        if (std.mem.eql(u8, target, "/api/milestone/set")) {
            var it = std.mem.splitScalar(u8, line, '|');
            _ = it.next(); // MILESTONE
            const id = it.next() orelse "beat-idiomatic-c";
            const title = it.next() orelse "Beat Idiomatic C Across the Board";
            const ratio = std.fmt.parseFloat(f64, it.next() orelse "1.0") catch 1.0;
            try store.setMilestone(io, id, title, ratio);
            const ev_msg = try std.fmt.allocPrint(gpa, "Active milestone changed to '{s}' (target <= {d:.2}x C)", .{ title, ratio });
            defer gpa.free(ev_msg);
            try store.addEvent(io, "MILESTONE", ev_msg);
            try respondText(req, .ok, "OK|updated\n", "text/plain; charset=utf-8", 0);
            return;
        }
    }

    try respondText(req, .not_found, "ERR|not_found\n", "text/plain; charset=utf-8", 1);
}
