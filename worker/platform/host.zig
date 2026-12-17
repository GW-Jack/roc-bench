//! Minimal freestanding wasm32 host for roc-bench's pure-Roc manifold engine.
//! Compiled to `targets/wasm32/host.wasm` and linked with `engine_wasm.roc`
//! via `roc build --target=wasm32 --opt=speed` for execution inside a Cloudflare Worker.

const std = @import("std");

const wasm_allocator = std.heap.wasm_allocator;

const env = struct {
    extern "env" fn host_panic(ptr: [*]const u8, len: usize) noreturn;
    extern "env" fn host_dbg(ptr: [*]const u8, len: usize) void;
};

pub const panic = std.debug.FullPanic(panicImpl);

fn panicImpl(msg: []const u8, _: ?usize) noreturn {
    env.host_panic(msg.ptr, msg.len);
}

/// 32-bit wasm32 layout of RocStr (12 bytes total: 3 x usize).
const RocStr = extern struct {
    bytes: ?[*]u8,
    capacity_or_alloc_ptr: usize,
    length: usize,

    fn isSmall(self: *const RocStr) bool {
        const raw: *const [12]u8 = @ptrCast(self);
        return (raw[11] & 0x80) != 0;
    }

    fn strLen(self: *const RocStr) usize {
        if (self.isSmall()) {
            const raw: *const [12]u8 = @ptrCast(self);
            return @as(usize, raw[11] & 0x7f);
        }
        return self.length;
    }

    fn strPtr(self: *const RocStr) [*]const u8 {
        if (self.isSmall()) {
            return @ptrCast(self);
        }
        return self.bytes orelse @ptrCast(self);
    }
};

fn rawAllocWithHeader(length: usize, alignment: usize) *anyopaque {
    const safe_align: usize = if (alignment < @alignOf(usize))
        @alignOf(usize)
    else if (std.math.isPowerOfTwo(alignment))
        alignment
    else
        std.math.ceilPowerOfTwo(usize, alignment) catch @trap();
    const hdr_size: usize = @max(safe_align, 2 * @sizeOf(usize));
    const user_len: usize = @max(length, 1);
    const total: usize = std.math.add(usize, hdr_size, user_len) catch @trap();
    const align_enum = std.mem.Alignment.fromByteUnits(hdr_size);
    const raw = wasm_allocator.rawAlloc(total, align_enum, @returnAddress()) orelse @trap();
    const user_ptr = raw + hdr_size;
    const meta: [*]usize = @ptrCast(@alignCast(user_ptr - 2 * @sizeOf(usize)));
    meta[0] = total;
    meta[1] = hdr_size;
    return @ptrCast(user_ptr);
}

fn rawDeallocWithHeader(ptr: *anyopaque) void {
    const user_ptr: [*]u8 = @ptrCast(ptr);
    const meta: [*]const usize = @ptrCast(@alignCast(user_ptr - 2 * @sizeOf(usize)));
    const total = meta[0];
    const hdr_size = meta[1];
    const raw = user_ptr - hdr_size;
    const align_enum = std.mem.Alignment.fromByteUnits(hdr_size);
    wasm_allocator.rawFree(raw[0..total], align_enum, @returnAddress());
}

export fn roc_alloc(length: usize, alignment: usize) callconv(.c) *anyopaque {
    return rawAllocWithHeader(length, alignment);
}

export fn roc_dealloc(ptr: *anyopaque, _: usize) callconv(.c) void {
    rawDeallocWithHeader(ptr);
}

export fn roc_realloc(ptr: *anyopaque, new_length: usize, alignment: usize) callconv(.c) *anyopaque {
    const old_user: [*]u8 = @ptrCast(ptr);
    const meta: [*]const usize = @ptrCast(@alignCast(old_user - 2 * @sizeOf(usize)));
    const old_len = meta[0] - meta[1];
    const new_ptr = rawAllocWithHeader(new_length, alignment);
    const new_user: [*]u8 = @ptrCast(new_ptr);
    const copy_len = @min(old_len, new_length);
    @memcpy(new_user[0..copy_len], old_user[0..copy_len]);
    rawDeallocWithHeader(ptr);
    return new_ptr;
}

export fn roc_dbg(bytes: [*]const u8, len: usize) callconv(.c) void {
    env.host_dbg(bytes, len);
}

export fn roc_expect_failed(bytes: [*]const u8, len: usize) callconv(.c) void {
    env.host_panic(bytes, len);
}

export fn roc_crashed(bytes: [*]const u8, len: usize) callconv(.c) void {
    env.host_panic(bytes, len);
}

extern fn roc_run(input: RocStr) callconv(.c) RocStr;

var last_result: RocStr = .{ .bytes = null, .capacity_or_alloc_ptr = 0, .length = 0 };

/// Allocate an input buffer with a 4-byte rcNone (0) prefix immediately before
/// the returned byte pointer so Roc treats big input strings as static/immutable.
export fn wasm_alloc_input(len: usize) [*]u8 {
    const total_len = std.math.add(usize, len, @sizeOf(usize)) catch @trap();
    const raw: [*]u8 = @ptrCast(rawAllocWithHeader(total_len, @alignOf(usize)));
    const rc_ptr: *usize = @ptrCast(@alignCast(raw));
    rc_ptr.* = 0; // rcNone: immutable static refcount
    return raw + @sizeOf(usize);
}

/// Invoke `EngineCore.run_text` on the UTF-8 payload written at `[ptr .. ptr + len]`.
export fn wasm_run(ptr: usize, len: usize) [*]const u8 {
    var input: RocStr = .{ .bytes = null, .capacity_or_alloc_ptr = 0, .length = 0 };
    if (len <= 11) {
        const dst: *[12]u8 = @ptrCast(&input);
        if (len > 0) {
            const src: [*]const u8 = @ptrFromInt(ptr);
            @memcpy(dst[0..len], src[0..len]);
        }
        dst[11] = 0x80 | @as(u8, @intCast(len));
    } else {
        input = .{
            .bytes = @ptrFromInt(ptr),
            .capacity_or_alloc_ptr = len << 1,
            .length = len,
        };
    }
    last_result = roc_run(input);
    return last_result.strPtr();
}

/// Byte length of the UTF-8 output string from the most recent `wasm_run`.
export fn wasm_result_len() usize {
    return last_result.strLen();
}
