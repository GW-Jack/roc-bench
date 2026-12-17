const std = @import("std");
const Io = std.Io;
const http = std.http;
const Allocator = std.mem.Allocator;

pub const HttpResponse = struct {
    status: http.Status,
    body: []u8,
    exit_code: u8,

    pub fn deinit(self: *HttpResponse, gpa: Allocator) void {
        gpa.free(self.body);
    }
};

pub const HeadInfo = struct {
    status: http.Status,
    encoding: []u8,
    content_length: u64,

    pub fn deinit(self: *HeadInfo, gpa: Allocator) void {
        gpa.free(self.encoding);
    }
};

pub const DownloadInfo = struct {
    status: http.Status,
    encoding: []u8,
    bytes_written: u64,

    pub fn deinit(self: *DownloadInfo, gpa: Allocator) void {
        gpa.free(self.encoding);
    }
};

fn isLocalHttp(base_url: []const u8) bool {
    return std.mem.startsWith(u8, base_url, "https://") or
        std.mem.startsWith(u8, base_url, "http://127.0.0.1") or
        std.mem.startsWith(u8, base_url, "http://localhost") or
        std.mem.startsWith(u8, base_url, "http://[::1]");
}

fn buildAuthHeader(gpa: Allocator, base_url: []const u8, token: ?[]const u8) !?[]u8 {
    if (token) |tok| {
        if (tok.len > 0) {
            if (!isLocalHttp(base_url)) return error.InsecureTokenTransport;
            return try std.fmt.allocPrint(gpa, "Bearer {s}", .{tok});
        }
    }
    return null;
}

/// RFC 3986 percent-encoding for URL query parameter values.
pub fn urlEncode(gpa: Allocator, s: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    const hex = "0123456789ABCDEF";
    for (s) |c| {
        if (std.ascii.isAlphanumeric(c) or c == '-' or c == '_' or c == '.' or c == '~') {
            try out.append(gpa, c);
        } else {
            try out.append(gpa, '%');
            try out.append(gpa, hex[c >> 4]);
            try out.append(gpa, hex[c & 0x0f]);
        }
    }
    return out.toOwnedSlice(gpa);
}

pub fn postText(gpa: Allocator, io: Io, base_url: []const u8, path: []const u8, payload: []const u8) !HttpResponse {
    return postTextAuth(gpa, io, base_url, path, payload, null);
}

pub fn postTextAuth(
    gpa: Allocator,
    io: Io,
    base_url: []const u8,
    path: []const u8,
    payload: []const u8,
    auth_token: ?[]const u8,
) !HttpResponse {
    var client: http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    const full_url = try std.fmt.allocPrint(gpa, "{s}{s}", .{ std.mem.trimEnd(u8, base_url, "/"), path });
    defer gpa.free(full_url);

    const auth_hdr = try buildAuthHeader(gpa, base_url, auth_token);
    defer if (auth_hdr) |h| gpa.free(h);

    const uri = try std.Uri.parse(full_url);
    var req = try client.request(.POST, uri, .{
        .redirect_behavior = .unhandled,
        .keep_alive = false,
        .headers = .{
            .accept_encoding = .{ .override = "identity" },
            .authorization = if (auth_hdr) |h| .{ .override = h } else .omit,
        },
        .extra_headers = &.{
            .{ .name = "content-type", .value = "text/plain; charset=utf-8" },
        },
    });
    defer req.deinit();

    req.transfer_encoding = .{ .content_length = payload.len };
    var body_writer = try req.sendBodyUnflushed(&.{});
    try body_writer.writer.writeAll(payload);
    try body_writer.end();
    try req.connection.?.flush();

    var resp = try req.receiveHead(&.{});
    var exit_code: u8 = if (resp.head.status == .ok) 0 else 1;
    var hit = resp.head.iterateHeaders();
    while (hit.next()) |hdr| {
        if (std.ascii.eqlIgnoreCase(hdr.name, "x-exit-code")) {
            exit_code = std.fmt.parseInt(u8, std.mem.trim(u8, hdr.value, " \t"), 10) catch exit_code;
        }
    }

    var out: Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    var tbuf: [4096]u8 = undefined;
    var dbuf: [std.compress.flate.max_window_len]u8 = undefined;
    var decomp: http.Decompress = undefined;
    const reader = resp.readerDecompressing(&tbuf, &decomp, &dbuf);
    _ = try reader.streamRemaining(&out.writer);

    return .{
        .status = resp.head.status,
        .body = try out.toOwnedSlice(),
        .exit_code = exit_code,
    };
}

pub fn putBytesAuth(
    gpa: Allocator,
    io: Io,
    base_url: []const u8,
    path: []const u8,
    data: []const u8,
    auth_token: ?[]const u8,
) !HttpResponse {
    var client: http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    const full_url = try std.fmt.allocPrint(gpa, "{s}{s}", .{ std.mem.trimEnd(u8, base_url, "/"), path });
    defer gpa.free(full_url);

    const auth_hdr = try buildAuthHeader(gpa, base_url, auth_token);
    defer if (auth_hdr) |h| gpa.free(h);

    const uri = try std.Uri.parse(full_url);
    var req = try client.request(.PUT, uri, .{
        .redirect_behavior = .unhandled,
        .keep_alive = false,
        .headers = .{
            .accept_encoding = .{ .override = "identity" },
            .authorization = if (auth_hdr) |h| .{ .override = h } else .omit,
        },
        .extra_headers = &.{
            .{ .name = "content-type", .value = "application/octet-stream" },
        },
    });
    defer req.deinit();

    req.transfer_encoding = .{ .content_length = data.len };
    var body_writer = try req.sendBodyUnflushed(&.{});
    try body_writer.writer.writeAll(data);
    try body_writer.end();
    try req.connection.?.flush();

    var resp = try req.receiveHead(&.{});
    const exit_code: u8 = if (resp.head.status == .ok) 0 else 1;
    var out: Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    var tbuf: [4096]u8 = undefined;
    var dbuf: [std.compress.flate.max_window_len]u8 = undefined;
    var decomp: http.Decompress = undefined;
    const reader = resp.readerDecompressing(&tbuf, &decomp, &dbuf);
    _ = try reader.streamRemaining(&out.writer);

    return .{
        .status = resp.head.status,
        .body = try out.toOwnedSlice(),
        .exit_code = exit_code,
    };
}

pub fn headInfo(gpa: Allocator, io: Io, base_url: []const u8, path: []const u8) !HeadInfo {
    var client: http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    const full_url = try std.fmt.allocPrint(gpa, "{s}{s}", .{ std.mem.trimEnd(u8, base_url, "/"), path });
    defer gpa.free(full_url);

    const uri = try std.Uri.parse(full_url);
    var req = try client.request(.HEAD, uri, .{
        .redirect_behavior = .unhandled,
        .keep_alive = false,
        .headers = .{
            .accept_encoding = .{ .override = "identity" },
        },
    });
    defer req.deinit();
    try req.sendBodiless();

    const resp = try req.receiveHead(&.{});
    var enc: []const u8 = "zstd";
    var clen: u64 = 0;
    var hit = resp.head.iterateHeaders();
    while (hit.next()) |hdr| {
        if (std.ascii.eqlIgnoreCase(hdr.name, "x-encoding")) {
            enc = std.mem.trim(u8, hdr.value, " \t");
        } else if (std.ascii.eqlIgnoreCase(hdr.name, "content-length")) {
            clen = std.fmt.parseInt(u64, std.mem.trim(u8, hdr.value, " \t"), 10) catch 0;
        }
    }
    return .{
        .status = resp.head.status,
        .encoding = try gpa.dupe(u8, enc),
        .content_length = clen,
    };
}

pub fn downloadToFile(gpa: Allocator, io: Io, base_url: []const u8, path: []const u8, dest_path: []const u8) !DownloadInfo {
    var client: http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    const full_url = try std.fmt.allocPrint(gpa, "{s}{s}", .{ std.mem.trimEnd(u8, base_url, "/"), path });
    defer gpa.free(full_url);

    const uri = try std.Uri.parse(full_url);
    var req = try client.request(.GET, uri, .{
        .redirect_behavior = .unhandled,
        .keep_alive = false,
        .headers = .{
            .accept_encoding = .{ .override = "identity" },
        },
    });
    defer req.deinit();
    try req.sendBodiless();

    var resp = try req.receiveHead(&.{});
    var enc: []const u8 = "";
    var hit = resp.head.iterateHeaders();
    while (hit.next()) |hdr| {
        if (std.ascii.eqlIgnoreCase(hdr.name, "x-encoding")) {
            enc = std.mem.trim(u8, hdr.value, " \t");
        }
    }
    const enc_copy = try gpa.dupe(u8, enc);
    errdefer gpa.free(enc_copy);

    if (resp.head.status != .ok) {
        return .{
            .status = resp.head.status,
            .encoding = enc_copy,
            .bytes_written = 0,
        };
    }

    var out_file = try Io.Dir.cwd().createFile(io, dest_path, .{ .truncate = true });
    defer out_file.close(io);

    var tbuf: [16384]u8 = undefined;
    var dbuf: [std.compress.flate.max_window_len]u8 = undefined;
    var decomp: http.Decompress = undefined;
    const reader = resp.readerDecompressing(&tbuf, &decomp, &dbuf);

    var written: u64 = 0;
    var copy_buf: [65536]u8 = undefined;
    while (true) {
        const n = reader.readSliceShort(&copy_buf) catch |err| switch (err) {
            error.ReadFailed => return err,
        };
        if (n == 0) break;
        try out_file.writeStreamingAll(io, copy_buf[0..n]);
        written += n;
    }

    return .{
        .status = resp.head.status,
        .encoding = enc_copy,
        .bytes_written = written,
    };
}

pub fn getText(gpa: Allocator, io: Io, base_url: []const u8, path: []const u8) !HttpResponse {
    var client: http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    const full_url = try std.fmt.allocPrint(gpa, "{s}{s}", .{ std.mem.trimEnd(u8, base_url, "/"), path });
    defer gpa.free(full_url);

    var out: Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    const res = try client.fetch(.{
        .location = .{ .url = full_url },
        .method = .GET,
        .keep_alive = false,
        .headers = .{
            .accept_encoding = .{ .override = "identity" },
        },
        .response_writer = &out.writer,
    });
    return .{
        .status = res.status,
        .body = try out.toOwnedSlice(),
        .exit_code = if (res.status == .ok) 0 else 1,
    };
}
