const std = @import("std");
const lw = @import("labwright_rsrc");
const emit = @import("emit.zig");
const Error = emit.Error;

pub const level = 6;
pub const declared_len = 4;
pub const max_inflated = lw.inflate.max_inflated;
pub const max_expansion = lw.inflate.max_expansion;
pub const zlib_method_and_window = 0x78;

const libdeflate = struct {
    const Compressor = opaque {};
    extern fn libdeflate_alloc_compressor(compression_level: c_int) ?*Compressor;
    extern fn libdeflate_free_compressor(compressor: ?*Compressor) void;
    extern fn libdeflate_zlib_compress(compressor: *Compressor, in: [*]const u8, in_len: usize, out: [*]u8, out_len: usize) usize;
    extern fn libdeflate_zlib_compress_bound(compressor: ?*Compressor, in_len: usize) usize;
    extern fn libdeflate_crc32(crc: u32, buffer: [*]const u8, len: usize) u32;
};

const crc_initial = 0;

pub fn crc32(bytes: []const u8) u32 {
    return libdeflate.libdeflate_crc32(crc_initial, bytes.ptr, bytes.len);
}

const MallocFunc = *const fn (usize) callconv(.c) ?*anyopaque;
const FreeFunc = *const fn (?*anyopaque) callconv(.c) void;

fn alignedMalloc(malloc_func: MallocFunc, alignment: usize, size: usize) callconv(.c) ?*anyopaque {
    const raw = malloc_func(@sizeOf(usize) + alignment - 1 + size) orelse return null;
    const aligned = std.mem.alignForward(usize, @intFromPtr(raw) + @sizeOf(usize), alignment);
    const origin: *usize = @ptrFromInt(aligned - @sizeOf(usize));
    origin.* = @intFromPtr(raw);
    return @ptrFromInt(aligned);
}

fn alignedFree(free_func: FreeFunc, ptr: ?*anyopaque) callconv(.c) void {
    const origin: *const usize = @ptrFromInt(@intFromPtr(ptr orelse return) - @sizeOf(usize));
    free_func(@ptrFromInt(origin.*));
}

comptime {
    @export(&alignedMalloc, .{ .name = "libdeflate_aligned_malloc", .visibility = .hidden });
    @export(&alignedFree, .{ .name = "libdeflate_aligned_free", .visibility = .hidden });
}

pub const Codec = struct {
    compressor: ?*libdeflate.Compressor = null,
    inflater: lw.inflate.Inflater = .init,

    pub fn deinit(c: *Codec) void {
        libdeflate.libdeflate_free_compressor(c.compressor);
        c.inflater.deinit();
        c.* = undefined;
    }

    pub fn bound(_: *Codec, n: usize) usize {
        return libdeflate.libdeflate_zlib_compress_bound(null, n);
    }

    pub fn compress(c: *Codec, in: []const u8, out: []u8) Error!usize {
        const compressor = c.compressor orelse libdeflate.libdeflate_alloc_compressor(level) orelse return error.OutOfMemory;
        c.compressor = compressor;
        const written = libdeflate.libdeflate_zlib_compress(compressor, in.ptr, in.len, out.ptr, out.len);
        if (written == 0) return error.NoSpace;
        return written;
    }

    pub fn declared(payload: []const u8) ?usize {
        if (payload.len <= declared_len or payload[declared_len] != zlib_method_and_window) return null;
        const n: usize = std.mem.readInt(u32, payload[0..declared_len], .big);
        if (n > max_inflated or n / max_expansion > payload.len - declared_len) return null;
        return n;
    }

    pub fn inflate(c: *Codec, payload: []const u8, out: []u8) Error!bool {
        const stream = payload[declared_len..];
        const inflated = try c.inflater.inflate(stream, out) orelse return false;
        return inflated.len == out.len and inflated.read == stream.len;
    }
};
