const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const store_mod = @import("store.zig");

pub const EngineResult = struct {
    output: []u8,
    exit_code: u8,

    pub fn deinit(self: *EngineResult, gpa: Allocator) void {
        gpa.free(self.output);
    }
};

fn waitForAck(io: Io, stdout_file: Io.File) !void {
    var buf: [64]u8 = undefined;
    var filled: usize = 0;
    while (filled < buf.len) {
        const n = try stdout_file.readStreaming(io, &.{buf[filled .. filled + 1]});
        if (n == 0) return error.UnexpectedEof;
        filled += n;
        if (buf[filled - 1] == '\n') break;
    }
    const line = std.mem.trimEnd(u8, buf[0..filled], "\r\n");
    if (!std.mem.eql(u8, line, "__ACK__")) return error.UnexpectedEngineAck;
}

/// Invoke the compiled pure-Roc `engine.roc` binary, streaming serialized records in
/// lockstep <=3400-byte chunks (compatible with any line-oriented stdin host regardless
/// of log size), then returning clean stdout and deterministic exit code.
pub fn runEngine(
    gpa: Allocator,
    io: Io,
    engine_bin: []const u8,
    store: *store_mod.Store,
    cmd: []const u8,
    arg1: []const u8,
    arg2: []const u8,
) !EngineResult {
    const payload = try store.serializeForEngine(io, cmd, arg1, arg2);
    defer gpa.free(payload);

    var child = try std.process.spawn(io, .{
        .argv = &.{engine_bin},
        .stdin = .pipe,
        .stdout = .pipe,
        .stderr = .pipe,
    });
    defer child.kill(io);

    const stdin_file = child.stdin.?;
    const stdout_file = child.stdout.?;

    // Pack newline-delimited records into `;;`-delimited chunks <= 3400 bytes each
    var chunk: std.ArrayList(u8) = .empty;
    defer chunk.deinit(gpa);

    var it = std.mem.splitScalar(u8, payload, '\n');
    while (it.next()) |raw| {
        const rec = std.mem.trim(u8, raw, " \r\n");
        if (rec.len == 0 or std.mem.eql(u8, rec, "END")) continue;
        if (chunk.items.len > 0 and chunk.items.len + 2 + rec.len > 3400) {
            try chunk.append(gpa, '\n');
            try stdin_file.writeStreamingAll(io, chunk.items);
            try waitForAck(io, stdout_file);
            chunk.clearRetainingCapacity();
        }
        if (chunk.items.len > 0) try chunk.appendSlice(gpa, ";;");
        try chunk.appendSlice(gpa, rec);
    }
    if (chunk.items.len > 0) {
        try chunk.append(gpa, '\n');
        try stdin_file.writeStreamingAll(io, chunk.items);
        try waitForAck(io, stdout_file);
    }
    try stdin_file.writeStreamingAll(io, "END\n");
    stdin_file.close(io);
    child.stdin = null;

    var multi_buf: Io.File.MultiReader.Buffer(2) = undefined;
    var multi: Io.File.MultiReader = undefined;
    multi.init(gpa, io, multi_buf.toStreams(), &.{ stdout_file, child.stderr.? });
    defer multi.deinit();

    while (multi.fill(1024, .none)) |_| {} else |err| switch (err) {
        error.EndOfStream => {},
        else => return err,
    }
    try multi.checkAnyError();
    const term = try child.wait(io);

    const raw_stdout = try multi.toOwnedSlice(0);
    defer gpa.free(raw_stdout);
    const raw_stderr = try multi.toOwnedSlice(1);
    defer gpa.free(raw_stderr);

    switch (term) {
        .exited => |code| if (code != 0) {
            std.debug.print("engine exited with code {d}:\n{s}\n", .{ code, raw_stderr });
            return error.EngineProcessFailed;
        },
        else => {
            std.debug.print("engine terminated abnormally:\n{s}\n", .{raw_stderr});
            return error.EngineProcessFailed;
        },
    }

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var exit_code: u8 = 0;

    var lines = std.mem.splitScalar(u8, raw_stdout, '\n');
    while (lines.next()) |line| {
        const trimmed = std.mem.trimEnd(u8, line, "\r");
        if (std.mem.eql(u8, trimmed, "__ACK__")) continue;
        if (std.mem.startsWith(u8, trimmed, "__EXIT__:")) {
            exit_code = std.fmt.parseInt(u8, trimmed["__EXIT__:".len..], 10) catch 0;
        } else {
            if (trimmed.len == 0 and lines.peek() == null) continue;
            try out.appendSlice(gpa, trimmed);
            try out.append(gpa, '\n');
        }
    }

    return .{
        .output = try out.toOwnedSlice(gpa),
        .exit_code = exit_code,
    };
}
