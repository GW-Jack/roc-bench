const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const client = @import("client.zig");
const crypto = @import("crypto.zig");

/// 32 MiB multipart chunk size: safely under Cloudflare Workers' 100 MB request cap
/// while above R2's 5 MiB minimum part size for multi-part uploads.
const multipart_chunk_bytes: usize = 32 * 1024 * 1024;
const single_put_threshold: usize = 8 * 1024 * 1024;

pub const ResolvedArtifact = struct {
    variant_id: u64,
    variant_name: []u8,
    target: []u8,
    blake3: []u8,
    git_sha: []u8,
    encoding: []u8,
    compressed_bytes: u64,
    maintainer_sig: []u8,
    local_path: []u8,
    cache_hit: bool,

    pub fn deinit(self: *ResolvedArtifact, gpa: Allocator) void {
        gpa.free(self.variant_name);
        gpa.free(self.target);
        gpa.free(self.blake3);
        gpa.free(self.git_sha);
        gpa.free(self.encoding);
        gpa.free(self.maintainer_sig);
        gpa.free(self.local_path);
    }
};

pub const UploadResult = struct {
    target: []u8,
    blake3: []u8,
    encoding: []u8,
    compressed_bytes: u64,
    deduped: bool,

    pub fn deinit(self: *UploadResult, gpa: Allocator) void {
        gpa.free(self.target);
        gpa.free(self.blake3);
        gpa.free(self.encoding);
    }
};

pub fn hostTarget() []const u8 {
    return switch (builtin.os.tag) {
        .macos => switch (builtin.cpu.arch) {
            .aarch64 => "arm64-macos",
            .x86_64 => "x86_64-macos",
            else => "arm64-macos",
        },
        .linux => switch (builtin.cpu.arch) {
            .x86_64 => "x86_64-linux",
            .aarch64 => "arm64-linux",
            else => "x86_64-linux",
        },
        else => "unknown",
    };
}

pub fn cacheBinDir(gpa: Allocator, io: Io, env_map: *const std.process.Environ.Map) ![]u8 {
    const dir = if (env_map.get("ROC_BENCH_CACHE_DIR")) |custom|
        try std.fs.path.join(gpa, &.{ custom, "bin" })
    else if (env_map.get("HOME")) |home|
        try std.fs.path.join(gpa, &.{ home, ".cache", "roc-bench", "bin" })
    else
        try gpa.dupe(u8, ".cache/roc-bench-bin");
    errdefer gpa.free(dir);
    try Io.Dir.cwd().createDirPath(io, dir);
    return dir;
}

pub fn configDir(gpa: Allocator, io: Io, env_map: *const std.process.Environ.Map) ![]u8 {
    const dir = if (env_map.get("HOME")) |home|
        try std.fs.path.join(gpa, &.{ home, ".config", "roc-bench" })
    else
        try gpa.dupe(u8, ".cache/roc-bench-config");
    errdefer gpa.free(dir);
    try Io.Dir.cwd().createDirPath(io, dir);
    return dir;
}

pub fn credentialsPath(gpa: Allocator, io: Io, env_map: *const std.process.Environ.Map) ![]u8 {
    const dir = try configDir(gpa, io, env_map);
    defer gpa.free(dir);
    return std.fs.path.join(gpa, &.{ dir, "credentials" });
}

/// Write a sensitive file atomically with owner-only permissions (0600) so there is
/// never a world-readable window on disk.
fn writeSecretFileAtomic(gpa: Allocator, io: Io, path: []const u8, data: []const u8) !void {
    const ts: u64 = @intCast(@max(@as(i96, 0), Io.Clock.real.now(io).nanoseconds));
    const tmp = try std.fmt.allocPrint(gpa, "{s}.tmp.{d}", .{ path, ts });
    defer gpa.free(tmp);
    errdefer Io.Dir.cwd().deleteFile(io, tmp) catch {};
    var f = try Io.Dir.cwd().createFile(io, tmp, .{ .truncate = true, .permissions = .fromMode(0o600) });
    defer f.close(io);
    try f.writeStreamingAll(io, data);
    try Io.Dir.cwd().rename(tmp, Io.Dir.cwd(), path, io);
}

/// Load a persistent Ed25519 keypair from `~/.config/roc-bench/<filename>`, or generate
/// and save one atomically with mode 0600 on first use.
pub fn loadOrCreateKeyPair(
    gpa: Allocator,
    io: Io,
    env_map: *const std.process.Environ.Map,
    filename: []const u8,
) !crypto.KeyPairHex {
    const dir = try configDir(gpa, io, env_map);
    defer gpa.free(dir);
    const path = try std.fs.path.join(gpa, &.{ dir, filename });
    defer gpa.free(path);

    if (Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(4096))) |bytes| {
        defer gpa.free(bytes);
        var pub_opt: ?[]const u8 = null;
        var sec_opt: ?[]const u8 = null;
        var lines = std.mem.splitScalar(u8, bytes, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \r\n");
            if (std.mem.startsWith(u8, line, "PUBKEY=")) pub_opt = line["PUBKEY=".len..];
            if (std.mem.startsWith(u8, line, "SECRET=")) sec_opt = line["SECRET=".len..];
        }
        if (pub_opt) |pk| if (sec_opt) |sk| {
            if (pk.len == 64 and sk.len == 128) {
                var kp: crypto.KeyPairHex = undefined;
                @memcpy(&kp.public_hex, pk);
                @memcpy(&kp.secret_hex, sk);
                return kp;
            }
        };
    } else |_| {}

    const kp = crypto.generateKeyPair(io);
    const data = try std.fmt.allocPrint(gpa, "PUBKEY={s}\nSECRET={s}\n", .{ &kp.public_hex, &kp.secret_hex });
    defer gpa.free(data);
    try writeSecretFileAtomic(gpa, io, path, data);
    return kp;
}

/// Load an existing Ed25519 keypair if present (returns null if not yet created).
pub fn loadKeyPairOptional(
    gpa: Allocator,
    io: Io,
    env_map: *const std.process.Environ.Map,
    filename: []const u8,
) ?crypto.KeyPairHex {
    const dir = configDir(gpa, io, env_map) catch return null;
    defer gpa.free(dir);
    const path = std.fs.path.join(gpa, &.{ dir, filename }) catch return null;
    defer gpa.free(path);
    const bytes = Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(4096)) catch return null;
    defer gpa.free(bytes);
    var pub_opt: ?[]const u8 = null;
    var sec_opt: ?[]const u8 = null;
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \r\n");
        if (std.mem.startsWith(u8, line, "PUBKEY=")) pub_opt = line["PUBKEY=".len..];
        if (std.mem.startsWith(u8, line, "SECRET=")) sec_opt = line["SECRET=".len..];
    }
    if (pub_opt) |pk| if (sec_opt) |sk| {
        if (pk.len == 64 and sk.len == 128) {
            var kp: crypto.KeyPairHex = undefined;
            @memcpy(&kp.public_hex, pk);
            @memcpy(&kp.secret_hex, sk);
            return kp;
        }
    };
    return null;
}

pub fn saveKeyPair(
    gpa: Allocator,
    io: Io,
    env_map: *const std.process.Environ.Map,
    filename: []const u8,
    kp: crypto.KeyPairHex,
) !void {
    const dir = try configDir(gpa, io, env_map);
    defer gpa.free(dir);
    const path = try std.fs.path.join(gpa, &.{ dir, filename });
    defer gpa.free(path);
    const data = try std.fmt.allocPrint(gpa, "PUBKEY={s}\nSECRET={s}\n", .{ &kp.public_hex, &kp.secret_hex });
    defer gpa.free(data);
    try writeSecretFileAtomic(gpa, io, path, data);
}

pub fn saveCredentials(
    gpa: Allocator,
    io: Io,
    env_map: *const std.process.Environ.Map,
    admin_tok: ?[]const u8,
    upload_tok: ?[]const u8,
) ![]u8 {
    const path = try credentialsPath(gpa, io, env_map);
    errdefer gpa.free(path);

    var cur_admin: ?[]u8 = null;
    defer if (cur_admin) |a| gpa.free(a);
    var cur_upload: ?[]u8 = null;
    defer if (cur_upload) |u| gpa.free(u);

    if (Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(64 * 1024))) |bytes| {
        defer gpa.free(bytes);
        var lines = std.mem.splitScalar(u8, bytes, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \r\n");
            if (std.mem.startsWith(u8, line, "admin=")) {
                if (cur_admin) |old| gpa.free(old);
                cur_admin = try gpa.dupe(u8, line["admin=".len..]);
            } else if (std.mem.startsWith(u8, line, "upload=")) {
                if (cur_upload) |old| gpa.free(old);
                cur_upload = try gpa.dupe(u8, line["upload=".len..]);
            }
        }
    } else |_| {}

    const final_admin = admin_tok orelse (cur_admin orelse "");
    const final_upload = upload_tok orelse (cur_upload orelse "");

    var buf: Io.Writer.Allocating = .init(gpa);
    defer buf.deinit();
    if (final_admin.len > 0) try buf.writer.print("admin={s}\n", .{final_admin});
    if (final_upload.len > 0) try buf.writer.print("upload={s}\n", .{final_upload});

    try writeSecretFileAtomic(gpa, io, path, buf.writer.buffered());
    return path;
}

/// Resolve auth token: explicit flag -> env var -> ~/.config/roc-bench/credentials.
pub fn resolveToken(
    gpa: Allocator,
    io: Io,
    env_map: *const std.process.Environ.Map,
    explicit: ?[]const u8,
    prefer_admin: bool,
) !?[]u8 {
    if (explicit) |t| {
        if (t.len > 0) return try gpa.dupe(u8, t);
    }
    if (prefer_admin) {
        if (env_map.get("ROC_BENCH_ADMIN_TOKEN")) |t| if (t.len > 0) return try gpa.dupe(u8, t);
        if (env_map.get("ROC_BENCH_TOKEN")) |t| if (t.len > 0) return try gpa.dupe(u8, t);
    } else {
        if (env_map.get("ROC_BENCH_UPLOAD_TOKEN")) |t| if (t.len > 0) return try gpa.dupe(u8, t);
        if (env_map.get("ROC_BENCH_ADMIN_TOKEN")) |t| if (t.len > 0) return try gpa.dupe(u8, t);
        if (env_map.get("ROC_BENCH_TOKEN")) |t| if (t.len > 0) return try gpa.dupe(u8, t);
    }

    const path = credentialsPath(gpa, io, env_map) catch return null;
    defer gpa.free(path);
    const bytes = Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(64 * 1024)) catch return null;
    defer gpa.free(bytes);

    var admin_v: ?[]const u8 = null;
    var upload_v: ?[]const u8 = null;
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \r\n");
        if (std.mem.startsWith(u8, line, "admin=")) {
            admin_v = line["admin=".len..];
        } else if (std.mem.startsWith(u8, line, "upload=")) {
            upload_v = line["upload=".len..];
        }
    }
    if (prefer_admin) {
        if (admin_v) |a| if (a.len > 0) return try gpa.dupe(u8, a);
    } else {
        if (upload_v) |u| if (u.len > 0) return try gpa.dupe(u8, u);
        if (admin_v) |a| if (a.len > 0) return try gpa.dupe(u8, a);
    }
    return null;
}

/// Detect short git SHA from a compiler's `--version` output (e.g. `release-fast-0e3bb199` -> `0e3bb199`).
pub fn detectGitSha(gpa: Allocator, io: Io, compiler_path: []const u8) ![]u8 {
    const res = std.process.run(gpa, io, .{
        .argv = &.{ compiler_path, "--version" },
    }) catch return gpa.dupe(u8, "-");
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);

    const out = std.mem.trim(u8, res.stdout, " \r\n");
    if (std.mem.lastIndexOfScalar(u8, out, '-')) |dash| {
        const tail = std.mem.trim(u8, out[dash + 1 ..], " \r\n");
        if (tail.len >= 6 and tail.len <= 40) {
            var all_hex = true;
            for (tail) |c| {
                if (!std.ascii.isHex(c)) {
                    all_hex = false;
                    break;
                }
            }
            if (all_hex) return gpa.dupe(u8, tail);
        }
    }
    return gpa.dupe(u8, "-");
}

fn compressToFile(gpa: Allocator, io: Io, src_path: []const u8, dest_path: []const u8) ![]const u8 {
    // Prefer zstd -3 -T0 (~72 MB in ~0.08s on 274 MB roc binary); fall back to gzip -3 if zstd is absent.
    const zres = std.process.run(gpa, io, .{
        .argv = &.{ "zstd", "-3", "-T0", "-f", "-q", "-o", dest_path, src_path },
    });
    if (zres) |r| {
        defer gpa.free(r.stdout);
        defer gpa.free(r.stderr);
        if (r.term == .exited and r.term.exited == 0) {
            return "zstd";
        }
    } else |_| {}

    const gres = try std.process.run(gpa, io, .{
        .argv = &.{ "gzip", "-3", "-c", src_path },
        .stdout_limit = .limited(256 * 1024 * 1024),
    });
    defer gpa.free(gres.stdout);
    defer gpa.free(gres.stderr);
    if (gres.term != .exited or gres.term.exited != 0) {
        return error.CompressionFailed;
    }
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = dest_path, .data = gres.stdout });
    return "gzip";
}

fn decompressFile(gpa: Allocator, io: Io, encoding: []const u8, src_path: []const u8, dest_path: []const u8) !void {
    if (std.mem.eql(u8, encoding, "zstd")) {
        const res = try std.process.run(gpa, io, .{
            .argv = &.{ "zstd", "-d", "-f", "-q", "-o", dest_path, src_path },
        });
        defer gpa.free(res.stdout);
        defer gpa.free(res.stderr);
        if (res.term != .exited or res.term.exited != 0) {
            return error.DecompressionFailed;
        }
        return;
    }
    // gzip decompression
    const res = try std.process.run(gpa, io, .{
        .argv = &.{ "gzip", "-d", "-c", src_path },
        .stdout_limit = .limited(512 * 1024 * 1024),
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    if (res.term != .exited or res.term.exited != 0) {
        return error.DecompressionFailed;
    }
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = dest_path, .data = res.stdout });
}

/// Upload a ReleaseFast compiler binary to R2 (deduped by uncompressed BLAKE3,
/// zstd-compressed, chunked 32 MiB multipart) and register it on `variant_id`.
pub fn uploadAndRegister(
    gpa: Allocator,
    io: Io,
    env_map: *const std.process.Environ.Map,
    base_url: []const u8,
    variant_id: u64,
    tier: []const u8, // "keep" | "try"
    target: []const u8,
    compiler_path: []const u8,
    git_sha_opt: ?[]const u8,
    maintainer_sig: []const u8,
    /// The opt level the variant builds benchmarks with. It matters for `main`,
    /// whose opt level is stated by publishing its compiler.
    opt: []const u8,
    auth_token: ?[]const u8,
) !UploadResult {
    if (!crypto.isValidTarget(target)) return error.InvalidArtifactTarget;
    const hash_arr = try crypto.blake3FileHex(gpa, io, compiler_path);
    const blake3: []const u8 = &hash_arr;

    // Tier-aware HEAD: when publishing to `keep`, require an existing object in `keep/`
    // so an expiring 14-day `try/` object never satisfies a permanent `main` publish.
    const head_path = try std.fmt.allocPrint(gpa, "/api/artifacts/{s}/{s}?tier={s}", .{ target, blake3, tier });
    defer gpa.free(head_path);
    var head = try client.headInfo(gpa, io, base_url, head_path);
    defer head.deinit(gpa);

    var deduped = false;
    var enc_used: []const u8 = "zstd";
    var compressed_bytes: u64 = 0;

    if (head.status == .ok) {
        deduped = true;
        enc_used = head.encoding;
        compressed_bytes = head.content_length;
    } else {
        const cache_dir = try cacheBinDir(gpa, io, env_map);
        defer gpa.free(cache_dir);
        const nonce: u64 = @intCast(@max(@as(i96, 0), Io.Clock.real.now(io).nanoseconds));
        const tmp_name = try std.fmt.allocPrint(gpa, ".upload_{s}_{d}.tmp", .{ blake3[0..16], nonce });
        defer gpa.free(tmp_name);
        const tmp_path = try std.fs.path.join(gpa, &.{ cache_dir, tmp_name });
        defer gpa.free(tmp_path);
        defer Io.Dir.cwd().deleteFile(io, tmp_path) catch {};

        enc_used = try compressToFile(gpa, io, compiler_path, tmp_path);

        var comp_file = try Io.Dir.cwd().openFile(io, tmp_path, .{});
        defer comp_file.close(io);
        const stat = try comp_file.stat(io);
        compressed_bytes = stat.size;

        if (compressed_bytes <= single_put_threshold) {
            const bytes = try Io.Dir.cwd().readFileAlloc(io, tmp_path, gpa, .limited(single_put_threshold + 1024));
            defer gpa.free(bytes);
            const put_path = try std.fmt.allocPrint(
                gpa,
                "/api/artifacts/{s}/{s}?tier={s}&encoding={s}",
                .{ target, blake3, tier, enc_used },
            );
            defer gpa.free(put_path);
            var resp = try client.putBytesAuth(gpa, io, base_url, put_path, bytes, auth_token);
            defer resp.deinit(gpa);
            if (resp.status != .ok) {
                std.debug.print("artifact upload failed ({d}): {s}\n", .{ @intFromEnum(resp.status), resp.body });
                return error.ArtifactUploadFailed;
            }
        } else {
            // R2 multipart upload in 32 MiB chunks
            const start_payload = try std.fmt.allocPrint(
                gpa,
                "START|{s}|{s}|{s}|{s}\n",
                .{ tier, target, blake3, enc_used },
            );
            defer gpa.free(start_payload);
            var sresp = try client.postTextAuth(gpa, io, base_url, "/api/artifacts/upload/start", start_payload, auth_token);
            defer sresp.deinit(gpa);
            const sline = std.mem.trim(u8, sresp.body, " \r\n");
            if (sresp.status != .ok or !std.mem.startsWith(u8, sline, "OK|")) {
                std.debug.print("multipart start failed ({d}): {s}\n", .{ @intFromEnum(sresp.status), sresp.body });
                return error.ArtifactUploadFailed;
            }
            var sit = std.mem.splitScalar(u8, sline, '|');
            _ = sit.next(); // OK
            const upload_id = sit.next() orelse return error.ArtifactUploadFailed;
            const r2_key = sit.next() orelse return error.ArtifactUploadFailed;

            var upload_completed = false;
            defer if (!upload_completed) {
                if (std.fmt.allocPrint(gpa, "ABORT|{s}|{s}\n", .{ r2_key, upload_id })) |ap| {
                    defer gpa.free(ap);
                    if (client.postTextAuth(gpa, io, base_url, "/api/artifacts/upload/abort", ap, auth_token)) |ar| {
                        var ar_mut = ar;
                        ar_mut.deinit(gpa);
                    } else |_| {}
                } else |_| {}
            };

            const enc_key = try client.urlEncode(gpa, r2_key);
            defer gpa.free(enc_key);
            const enc_uid = try client.urlEncode(gpa, upload_id);
            defer gpa.free(enc_uid);

            const chunk_buf = try gpa.alloc(u8, multipart_chunk_bytes);
            defer gpa.free(chunk_buf);

            var etags: Io.Writer.Allocating = .init(gpa);
            defer etags.deinit();

            var part_num: u32 = 1;
            var offset: u64 = 0;
            while (offset < compressed_bytes) {
                const want: usize = @intCast(@min(@as(u64, multipart_chunk_bytes), compressed_bytes - offset));
                var filled: usize = 0;
                while (filled < want) {
                    const n = comp_file.readStreaming(io, &.{chunk_buf[filled..want]}) catch |err| switch (err) {
                        error.EndOfStream => break,
                        else => return err,
                    };
                    if (n == 0) break;
                    filled += n;
                }
                if (filled == 0) break;

                const part_path = try std.fmt.allocPrint(
                    gpa,
                    "/api/artifacts/upload/part?key={s}&uploadId={s}&partNumber={d}",
                    .{ enc_key, enc_uid, part_num },
                );
                defer gpa.free(part_path);
                var presp = try client.putBytesAuth(gpa, io, base_url, part_path, chunk_buf[0..filled], auth_token);
                defer presp.deinit(gpa);
                const pline = std.mem.trim(u8, presp.body, " \r\n");
                if (presp.status != .ok or !std.mem.startsWith(u8, pline, "OK|")) {
                    std.debug.print("multipart part {d} failed ({d}): {s}\n", .{ part_num, @intFromEnum(presp.status), presp.body });
                    return error.ArtifactUploadFailed;
                }
                var pit = std.mem.splitScalar(u8, pline, '|');
                _ = pit.next(); // OK
                _ = pit.next(); // partNumber
                const etag = pit.next() orelse return error.ArtifactUploadFailed;
                if (part_num > 1) try etags.writer.writeByte(',');
                try etags.writer.print("{d}:{s}", .{ part_num, etag });

                offset += filled;
                part_num += 1;
            }

            const comp_payload = try std.fmt.allocPrint(
                gpa,
                "COMPLETE|{s}|{s}|{s}\n",
                .{ r2_key, upload_id, etags.writer.buffered() },
            );
            defer gpa.free(comp_payload);
            var cresp = try client.postTextAuth(gpa, io, base_url, "/api/artifacts/upload/complete", comp_payload, auth_token);
            defer cresp.deinit(gpa);
            if (cresp.status != .ok) {
                std.debug.print("multipart complete failed ({d}): {s}\n", .{ @intFromEnum(cresp.status), cresp.body });
                return error.ArtifactUploadFailed;
            }
            upload_completed = true;
        }
    }

    const detected_sha = if (git_sha_opt) |s| try gpa.dupe(u8, s) else try detectGitSha(gpa, io, compiler_path);
    defer gpa.free(detected_sha);

    const reg_payload = try std.fmt.allocPrint(
        gpa,
        "ARTIFACT|{d}|{s}|{s}|{s}|{s}|{d}|{s}|{s}\n",
        .{ variant_id, target, blake3, detected_sha, enc_used, compressed_bytes, maintainer_sig, opt },
    );
    defer gpa.free(reg_payload);
    var rresp = try client.postTextAuth(gpa, io, base_url, "/api/artifacts/register", reg_payload, auth_token);
    defer rresp.deinit(gpa);
    if (rresp.status != .ok) {
        std.debug.print("artifact register failed ({d}): {s}\n", .{ @intFromEnum(rresp.status), rresp.body });
        return error.ArtifactRegisterFailed;
    }

    return .{
        .target = try gpa.dupe(u8, target),
        .blake3 = try gpa.dupe(u8, blake3),
        .encoding = try gpa.dupe(u8, enc_used),
        .compressed_bytes = compressed_bytes,
        .deduped = deduped,
    };
}

/// Ensure a content-addressed binary `<blake3>` for `<target>` is cached locally in
/// `~/.cache/roc-bench/bin/<blake3>`, downloading, decompressing, and verifying BLAKE3 on cache miss.
pub fn ensureArtifactByHash(
    gpa: Allocator,
    io: Io,
    env_map: *const std.process.Environ.Map,
    base_url: []const u8,
    target: []const u8,
    expected_blake3: []const u8,
    encoding_hint: []const u8,
) !struct { path: []u8, cache_hit: bool } {
    // Strictly validate hash & target BEFORE constructing any filesystem paths!
    if (!crypto.isValidHexHash64(expected_blake3)) return error.InvalidArtifactHash;
    if (!crypto.isValidTarget(target)) return error.InvalidArtifactTarget;

    const cache_dir = try cacheBinDir(gpa, io, env_map);
    defer gpa.free(cache_dir);

    const final_path = try std.fs.path.join(gpa, &.{ cache_dir, expected_blake3 });
    errdefer gpa.free(final_path);

    // Fast path: already cached and verified
    if (crypto.blake3FileHex(gpa, io, final_path)) |cur_hash| {
        if (std.mem.eql(u8, &cur_hash, expected_blake3)) {
            return .{ .path = final_path, .cache_hit = true };
        }
        // Corrupt cache entry; remove and re-fetch
        Io.Dir.cwd().deleteFile(io, final_path) catch {};
    } else |_| {}

    const nonce: u64 = @intCast(@max(@as(i96, 0), Io.Clock.real.now(io).nanoseconds));
    const dl_name = try std.fmt.allocPrint(gpa, ".{s}_{d}.dl.tmp", .{ expected_blake3[0..16], nonce });
    defer gpa.free(dl_name);
    const dl_path = try std.fs.path.join(gpa, &.{ cache_dir, dl_name });
    defer gpa.free(dl_path);
    defer Io.Dir.cwd().deleteFile(io, dl_path) catch {};

    const bin_name = try std.fmt.allocPrint(gpa, ".{s}_{d}.bin.tmp", .{ expected_blake3[0..16], nonce });
    defer gpa.free(bin_name);
    const bin_tmp_path = try std.fs.path.join(gpa, &.{ cache_dir, bin_name });
    defer gpa.free(bin_tmp_path);
    errdefer Io.Dir.cwd().deleteFile(io, bin_tmp_path) catch {};

    const url_path = try std.fmt.allocPrint(gpa, "/api/artifacts/{s}/{s}", .{ target, expected_blake3 });
    defer gpa.free(url_path);

    var dl = try client.downloadToFile(gpa, io, base_url, url_path, dl_path);
    defer dl.deinit(gpa);
    if (dl.status != .ok) {
        return error.ArtifactDownloadFailed;
    }

    const enc = if (dl.encoding.len > 0) dl.encoding else encoding_hint;
    try decompressFile(gpa, io, enc, dl_path, bin_tmp_path);

    const got_hash = try crypto.blake3FileHex(gpa, io, bin_tmp_path);
    if (!std.mem.eql(u8, &got_hash, expected_blake3)) {
        Io.Dir.cwd().deleteFile(io, bin_tmp_path) catch {};
        return error.ArtifactHashMismatch;
    }

    _ = std.process.run(gpa, io, .{ .argv = &.{ "chmod", "755", bin_tmp_path } }) catch {};
    try Io.Dir.cwd().rename(bin_tmp_path, Io.Dir.cwd(), final_path, io);

    return .{ .path = final_path, .cache_hit = false };
}

/// Resolve `main | <variant_id> | <variant_name> | <git_sha>` via coordinator and
/// ensure the verified binary is cached locally.
pub fn resolveAndFetch(
    gpa: Allocator,
    io: Io,
    env_map: *const std.process.Environ.Map,
    base_url: []const u8,
    ref: []const u8,
    target_opt: ?[]const u8,
) !ResolvedArtifact {
    const target = target_opt orelse hostTarget();
    const enc_ref = try client.urlEncode(gpa, ref);
    defer gpa.free(enc_ref);
    const enc_target = try client.urlEncode(gpa, target);
    defer gpa.free(enc_target);
    const resolve_path = try std.fmt.allocPrint(gpa, "/api/artifacts/resolve?ref={s}&target={s}", .{ enc_ref, enc_target });
    defer gpa.free(resolve_path);

    var resp = try client.getText(gpa, io, base_url, resolve_path);
    defer resp.deinit(gpa);
    const line = std.mem.trim(u8, resp.body, " \r\n");
    if (resp.status != .ok or !std.mem.startsWith(u8, line, "ARTIFACT|")) {
        return error.ArtifactNotFound;
    }

    var it = std.mem.splitScalar(u8, line, '|');
    _ = it.next(); // ARTIFACT
    const vid = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
    const vname = it.next() orelse ref;
    const rtarget = it.next() orelse target;
    const blake3 = it.next() orelse return error.ArtifactNotFound;
    const git_sha = it.next() orelse "-";
    const encoding = it.next() orelse "zstd";
    const comp_bytes = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
    const sig = it.next() orelse "-";

    const fetched = try ensureArtifactByHash(gpa, io, env_map, base_url, rtarget, blake3, encoding);

    return .{
        .variant_id = vid,
        .variant_name = try gpa.dupe(u8, vname),
        .target = try gpa.dupe(u8, rtarget),
        .blake3 = try gpa.dupe(u8, blake3),
        .git_sha = try gpa.dupe(u8, git_sha),
        .encoding = try gpa.dupe(u8, encoding),
        .compressed_bytes = comp_bytes,
        .maintainer_sig = try gpa.dupe(u8, sig),
        .local_path = fetched.path,
        .cache_hit = fetched.cache_hit,
    };
}

/// Resolve either an R2 spec (`artifact:<target>:<blake3>:<encoding>`) or a plain local compiler path.
pub fn resolveCompilerSpec(
    gpa: Allocator,
    io: Io,
    env_map: *const std.process.Environ.Map,
    base_url_opt: ?[]const u8,
    spec: []const u8,
) ![]u8 {
    if (std.mem.startsWith(u8, spec, "artifact:")) {
        const base_url = base_url_opt orelse return error.CoordinatorUrlRequired;
        var it = std.mem.splitScalar(u8, spec["artifact:".len..], ':');
        const target = it.next() orelse hostTarget();
        const blake3 = it.next() orelse return error.InvalidArtifactSpec;
        const encoding = it.next() orelse "zstd";
        const fetched = try ensureArtifactByHash(gpa, io, env_map, base_url, target, blake3, encoding);
        return fetched.path;
    }
    return gpa.dupe(u8, spec);
}

const CacheEntry = struct {
    name: []u8,
    size: u64,
    mtime_ns: i128,
};

/// Prune least-recently-modified binaries from `~/.cache/roc-bench/bin` down to `keep_gb`.
pub fn gcCache(gpa: Allocator, io: Io, env_map: *const std.process.Environ.Map, keep_gb: f64) !struct { removed: usize, freed_bytes: u64, remaining_bytes: u64 } {
    const cache_dir = try cacheBinDir(gpa, io, env_map);
    defer gpa.free(cache_dir);

    var dir = try Io.Dir.cwd().openDir(io, cache_dir, .{ .iterate = true });
    defer dir.close(io);

    var entries: std.ArrayList(CacheEntry) = .empty;
    defer {
        for (entries.items) |e| gpa.free(e.name);
        entries.deinit(gpa);
    }

    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (std.mem.startsWith(u8, entry.name, ".")) continue;
        const st = dir.statFile(io, entry.name, .{}) catch continue;
        try entries.append(gpa, .{
            .name = try gpa.dupe(u8, entry.name),
            .size = st.size,
            .mtime_ns = st.mtime.nanoseconds,
        });
    }

    // Newest first
    std.mem.sort(CacheEntry, entries.items, {}, struct {
        fn lessThan(_: void, a: CacheEntry, b: CacheEntry) bool {
            return a.mtime_ns > b.mtime_ns;
        }
    }.lessThan);

    const safe_gb = if (std.math.isFinite(keep_gb) and keep_gb >= 0.0) @min(keep_gb, 1024.0) else return error.InvalidCacheBudget;
    const budget: u64 = @intFromFloat(safe_gb * 1024.0 * 1024.0 * 1024.0);
    var running: u64 = 0;
    var removed: usize = 0;
    var freed: u64 = 0;
    for (entries.items) |e| {
        if (running + e.size <= budget) {
            running += e.size;
        } else {
            dir.deleteFile(io, e.name) catch {};
            removed += 1;
            freed += e.size;
        }
    }
    return .{ .removed = removed, .freed_bytes = freed, .remaining_bytes = running };
}
