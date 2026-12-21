const std = @import("std");

pub const length_word = 4;
pub const stream_at = length_word;
pub const flags_at = stream_at + 1;
pub const zlib_header_len = 2;
pub const adler_len = 4;
pub const min_len = stream_at + zlib_header_len + adler_len;
pub const method_and_window = 0x78;
pub const check_modulus = 31;
pub const preset_dictionary = 0x20;
pub const max_declared = 64 << 20;
pub const max_expansion = 1032;
pub const level = 6;

pub const Decompressor = opaque {};
const Compressor = opaque {};
pub const Result = enum(c_int) { success, bad_data, short_output, insufficient_space, _ };

pub extern fn libdeflate_alloc_decompressor() ?*Decompressor;
pub extern fn libdeflate_free_decompressor(d: ?*Decompressor) void;
extern fn libdeflate_zlib_decompress_ex(d: *Decompressor, in: [*]const u8, in_len: usize, out: [*]u8, out_len: usize, in_read: *usize, out_written: *usize) Result;
extern fn libdeflate_alloc_compressor(level: c_int) ?*Compressor;
extern fn libdeflate_free_compressor(c: ?*Compressor) void;
extern fn libdeflate_zlib_compress(c: *Compressor, in: [*]const u8, in_len: usize, out: [*]u8, out_len: usize) usize;
extern fn libdeflate_zlib_compress_bound(c: *Compressor, in_len: usize) usize;

pub fn declared(payload: []const u8) ?u32 {
    if (payload.len < min_len) return null;
    if (payload[stream_at] != method_and_window) return null;
    const flags = payload[flags_at];
    if ((@as(u16, method_and_window) << 8 | flags) % check_modulus != 0 or flags & preset_dictionary != 0) return null;
    const d = std.mem.readInt(u32, payload[0..length_word], .big);
    if (d > max_declared) return null;
    if (@as(u64, d) > @as(u64, max_expansion) * (payload.len - stream_at)) return null;
    return d;
}

pub const Inflater = struct {
    state: ?*Decompressor = null,

    pub fn deinit(i: *Inflater) void {
        libdeflate_free_decompressor(i.state);
        i.state = null;
    }

    pub fn inflate(i: *Inflater, payload: []const u8, out: []u8) error{OutOfMemory}!bool {
        const state = i.state orelse libdeflate_alloc_decompressor() orelse return error.OutOfMemory;
        i.state = state;
        const stream = payload[stream_at..];
        var read: usize = 0;
        var written: usize = 0;
        const result = libdeflate_zlib_decompress_ex(state, stream.ptr, stream.len, out.ptr, out.len, &read, &written);
        return result == .success and written == out.len and read == stream.len;
    }
};

pub const Deflater = struct {
    state: ?*Compressor = null,

    pub fn deinit(d: *Deflater) void {
        libdeflate_free_compressor(d.state);
        d.state = null;
    }

    pub fn envelope(d: *Deflater, gpa: std.mem.Allocator, body: []const u8) error{ OutOfMemory, TooLarge }![]u8 {
        const state = d.state orelse libdeflate_alloc_compressor(level) orelse return error.OutOfMemory;
        d.state = state;
        if (body.len > std.math.maxInt(u32)) return error.TooLarge;
        const bound = libdeflate_zlib_compress_bound(state, body.len);
        const out = try gpa.alloc(u8, stream_at + bound);
        std.mem.writeInt(u32, out[0..length_word], @intCast(body.len), .big);
        const n = libdeflate_zlib_compress(state, body.ptr, body.len, out.ptr + stream_at, bound);
        if (n == 0) {
            gpa.free(out);
            return error.OutOfMemory;
        }
        return gpa.realloc(out, stream_at + n);
    }
};
