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

pub fn postText(gpa: Allocator, io: Io, base_url: []const u8, path: []const u8, payload: []const u8) !HttpResponse {
    var client: http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    const full_url = try std.fmt.allocPrint(gpa, "{s}{s}", .{ std.mem.trimEnd(u8, base_url, "/"), path });
    defer gpa.free(full_url);

    const uri = try std.Uri.parse(full_url);
    var req = try client.request(.POST, uri, .{
        .redirect_behavior = .unhandled,
        .keep_alive = false,
        .headers = .{
            .accept_encoding = .{ .override = "identity" },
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
    _ = reader.streamRemaining(&out.writer) catch {};

    return .{
        .status = resp.head.status,
        .body = try out.toOwnedSlice(),
        .exit_code = exit_code,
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
