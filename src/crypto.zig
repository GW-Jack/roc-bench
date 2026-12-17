const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Blake3 = std.crypto.hash.Blake3;
const Ed25519 = std.crypto.sign.Ed25519;

pub fn blake3Hex(data: []const u8) [64]u8 {
    var digest: [32]u8 = undefined;
    Blake3.hash(data, &digest, .{});
    return std.fmt.bytesToHex(digest, .lower);
}

pub fn blake3FileHex(gpa: Allocator, io: Io, path: []const u8) ![64]u8 {
    var file = try Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    const buf = try gpa.alloc(u8, 1024 * 1024);
    defer gpa.free(buf);
    var hasher = Blake3.init(.{});
    while (true) {
        const n = file.readStreaming(io, &.{buf}) catch |err| switch (err) {
            error.EndOfStream => break,
            else => return err,
        };
        if (n == 0) break;
        hasher.update(buf[0..n]);
    }
    var digest: [32]u8 = undefined;
    hasher.final(&digest);
    return std.fmt.bytesToHex(digest, .lower);
}

pub fn isValidHexHash64(s: []const u8) bool {
    if (s.len != 64) return false;
    for (s) |c| {
        if (!((c >= '0' and c <= '9') or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F'))) return false;
    }
    return true;
}

pub fn isValidTarget(s: []const u8) bool {
    const allowed = [_][]const u8{ "arm64-macos", "x86_64-macos", "x86_64-linux", "arm64-linux" };
    for (allowed) |t| {
        if (std.mem.eql(u8, s, t)) return true;
    }
    return false;
}

pub fn isSafeWireField(s: []const u8) bool {
    if (std.mem.indexOfAny(u8, s, "|\n\r\x00") != null) return false;
    if (std.mem.indexOf(u8, s, ";;") != null) return false;
    return true;
}

pub fn isSafePathComponent(s: []const u8) bool {
    if (s.len == 0 or std.mem.eql(u8, s, ".") or std.mem.eql(u8, s, "..")) return false;
    for (s) |c| {
        if (c == '/' or c == '\\' or c == 0) return false;
    }
    return true;
}

pub const KeyPairHex = struct {
    public_hex: [64]u8,
    secret_hex: [128]u8,
};

pub fn generateKeyPair(io: Io) KeyPairHex {
    const kp = Ed25519.KeyPair.generate(io);
    return .{
        .public_hex = std.fmt.bytesToHex(kp.public_key.toBytes(), .lower),
        .secret_hex = std.fmt.bytesToHex(kp.secret_key.toBytes(), .lower),
    };
}

pub fn signHex(secret_hex: []const u8, msg: []const u8) ![128]u8 {
    if (secret_hex.len != 128) return error.InvalidSecretKey;
    var sec_bytes: [64]u8 = undefined;
    _ = try std.fmt.hexToBytes(&sec_bytes, secret_hex);
    const secret = try Ed25519.SecretKey.fromBytes(sec_bytes);
    const kp = try Ed25519.KeyPair.fromSecretKey(secret);
    const sig = try kp.sign(msg, null);
    return std.fmt.bytesToHex(sig.toBytes(), .lower);
}

pub fn verifyHex(public_hex: []const u8, msg: []const u8, sig_hex: []const u8) bool {
    if (public_hex.len != 64 or sig_hex.len != 128) return false;
    var pub_bytes: [32]u8 = undefined;
    var sig_bytes: [64]u8 = undefined;
    _ = std.fmt.hexToBytes(&pub_bytes, public_hex) catch return false;
    _ = std.fmt.hexToBytes(&sig_bytes, sig_hex) catch return false;
    const pk = Ed25519.PublicKey.fromBytes(pub_bytes) catch return false;
    const sig = Ed25519.Signature.fromBytes(sig_bytes);
    sig.verify(msg, pk) catch return false;
    return true;
}

test "blake3 and ed25519 sign/verify roundtrip" {
    const testing = std.testing;
    const h1 = blake3Hex("hello roc-bench");
    const h2 = blake3Hex("hello roc-bench");
    try testing.expectEqualStrings(&h1, &h2);

    var threaded: Io.Threaded = .init_single_threaded;
    const io = threaded.io();
    const kp = generateKeyPair(io);
    const sig = try signHex(&kp.secret_hex, "pr#42:deadbeef");
    try testing.expect(verifyHex(&kp.public_hex, "pr#42:deadbeef", &sig));
    try testing.expect(!verifyHex(&kp.public_hex, "pr#42:tampered", &sig));

    // Verify streaming blake3FileHex matches blake3Hex on a real file.
    const tmp_path = "/tmp/roc-bench-crypto-test.bin";
    {
        var f = try Io.Dir.cwd().createFile(io, tmp_path, .{});
        defer f.close(io);
        try f.writeStreamingAll(io, "hello roc-bench");
    }
    defer Io.Dir.cwd().deleteFile(io, tmp_path) catch {};
    const fh = try blake3FileHex(testing.allocator, io, tmp_path);
    try testing.expectEqualStrings(&h1, &fh);
}
