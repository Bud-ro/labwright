//! DRAFT: The envelope of a compressed resource body: a big-endian word holding the inflated length, then a
//! zlib stream. `Inflater` opens one and `Deflater` makes one, both through libdeflate.

const std = @import("std");

const length_len = 4;
const stream_header_len = 2;
const adler_len = 4;
const min_len = length_len + stream_header_len + adler_len;
const deflate_with_32k_window = 0x78;
const header_check_modulus = 31;
const preset_dictionary = 0x20;
const max_expansion = 1032;
const level = 6;

const Decompressor = opaque {};
const Compressor = opaque {};
const Result = enum(c_int) { success, bad_data, short_output, insufficient_space, _ };

extern fn libdeflate_alloc_decompressor() ?*Decompressor;
extern fn libdeflate_free_decompressor(d: ?*Decompressor) void;
extern fn libdeflate_zlib_decompress_ex(d: *Decompressor, in: [*]const u8, in_len: usize, out: [*]u8, out_len: usize, in_read: *usize, out_written: *usize) Result;
extern fn libdeflate_alloc_compressor(compression_level: c_int) ?*Compressor;
extern fn libdeflate_free_compressor(c: ?*Compressor) void;
extern fn libdeflate_zlib_compress(c: *Compressor, in: [*]const u8, in_len: usize, out: [*]u8, out_len: usize) usize;
extern fn libdeflate_zlib_compress_bound(c: *Compressor, in_len: usize) usize;

fn declared(body: []const u8) ?u32 {
    if (body.len < min_len or body[length_len] != deflate_with_32k_window) return null;
    const flags = body[length_len + 1];
    if ((@as(u16, deflate_with_32k_window) << 8 | flags) % header_check_modulus != 0 or flags & preset_dictionary != 0) return null;
    const len = std.mem.readInt(u32, body[0..length_len], .big);
    if (@as(u64, len) > @as(u64, max_expansion) * (body.len - length_len)) return null;
    return len;
}

/// DRAFT: Opens envelopes. It holds one libdeflate decompressor, made on first use and freed by `deinit`.
pub const Inflater = struct {
    state: ?*Decompressor = null,

    pub fn deinit(i: *Inflater) void {
        libdeflate_free_decompressor(i.state);
        i.state = null;
    }

    /// DRAFT: The body that `body` holds compressed, allocated with `gpa`, or null when `body` is not an
    /// envelope whose stream inflates to exactly the length it declares.
    pub fn inflate(i: *Inflater, gpa: std.mem.Allocator, body: []const u8) error{OutOfMemory}!?[]u8 {
        const len = declared(body) orelse return null;
        const out = try gpa.alloc(u8, len);
        if (try i.stream(out, body[length_len..])) return out;
        gpa.free(out);
        return null;
    }

    /// DRAFT: Whether the zlib stream `in`, read to its end, inflates to exactly `out.len` bytes, which it
    /// writes to `out`.
    pub fn stream(i: *Inflater, out: []u8, in: []const u8) error{OutOfMemory}!bool {
        const state = i.state orelse libdeflate_alloc_decompressor() orelse return error.OutOfMemory;
        i.state = state;
        var read: usize = 0;
        var written: usize = 0;
        return libdeflate_zlib_decompress_ex(state, in.ptr, in.len, out.ptr, out.len, &read, &written) == .success and written == out.len and read == in.len;
    }
};

/// DRAFT: Makes envelopes. It holds one libdeflate compressor, made on first use and freed by `deinit`.
pub const Deflater = struct {
    state: ?*Compressor = null,

    pub fn deinit(d: *Deflater) void {
        libdeflate_free_compressor(d.state);
        d.state = null;
    }

    pub fn deflate(d: *Deflater, gpa: std.mem.Allocator, body: []const u8) error{ OutOfMemory, TooLarge }![]u8 {
        if (body.len > std.math.maxInt(u32)) return error.TooLarge;
        const state = d.state orelse libdeflate_alloc_compressor(level) orelse return error.OutOfMemory;
        d.state = state;
        const bound = libdeflate_zlib_compress_bound(state, body.len);
        const out = try gpa.alloc(u8, length_len + bound);
        std.mem.writeInt(u32, out[0..length_len], @intCast(body.len), .big);
        const n = libdeflate_zlib_compress(state, body.ptr, body.len, out.ptr + length_len, bound);
        if (n == 0) {
            gpa.free(out);
            return error.OutOfMemory;
        }
        return gpa.realloc(out, length_len + n);
    }
};

test Inflater {
    const gpa = std.testing.allocator;
    var deflater: Deflater = .{};
    defer deflater.deinit();
    var inflater: Inflater = .{};
    defer inflater.deinit();
    const envelope = try deflater.deflate(gpa, "a body, a body, a body");
    defer gpa.free(envelope);

    const body = (try inflater.inflate(gpa, envelope)).?;
    defer gpa.free(body);

    try std.testing.expectEqualStrings("a body, a body, a body", body);
    try std.testing.expectEqual(null, try inflater.inflate(gpa, "not an envelope"));
}
