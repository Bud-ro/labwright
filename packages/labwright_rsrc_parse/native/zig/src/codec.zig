const std = @import("std");
const Allocator = std.mem.Allocator;
const build_options = @import("build_options");
const raw_inflate = @import("raw_inflate.zig");

pub const Codec = @TypeOf(build_options.codec);
pub const selected: Codec = build_options.codec;
pub const header_len = 2;
pub const checksum_len = 4;
pub const Inflated = raw_inflate.Inflated;
pub const Framing = enum { zlib, raw };

pub const Inflater = switch (selected) {
    .zig => Zig,
    .zlib => Zlib,
    .libdeflate => Libdeflate,
};

fn framingLen(framing: Framing) usize {
    return switch (framing) {
        .zlib => header_len + checksum_len,
        .raw => 0,
    };
}

pub const Zig = struct {
    pub const verifies_checksum = false;
    pub const init: Zig = .{};

    pub fn deinit(_: *Zig) void {}

    pub fn inflate(_: *Zig, framing: Framing, stream: []const u8, out: []u8) Allocator.Error!?Inflated {
        switch (framing) {
            .raw => return raw_inflate.inflate(stream, out),
            .zlib => return if (stream.len < header_len) null else raw_inflate.inflate(stream[header_len..], out),
        }
    }
};

const Zlib = struct {
    const c = @import("codec_c");

    stream: c.z_stream = std.mem.zeroes(c.z_stream),
    open: bool = false,

    pub const verifies_checksum = true;
    pub const init: Zlib = .{};

    pub fn deinit(z: *Zlib) void {
        if (z.open) _ = c.inflateEnd(&z.stream);
        z.* = undefined;
    }

    pub fn inflate(z: *Zlib, framing: Framing, stream: []const u8, out: []u8) Allocator.Error!?Inflated {
        const in_len = std.math.cast(c.uInt, stream.len) orelse return null;
        const out_len = std.math.cast(c.uInt, out.len) orelse return null;
        const window_bits: c_int = switch (framing) {
            .zlib => c.MAX_WBITS,
            .raw => -c.MAX_WBITS,
        };
        if (z.open) {
            if (c.inflateReset2(&z.stream, window_bits) != c.Z_OK) return error.OutOfMemory;
        } else {
            if (c.inflateInit2_(&z.stream, window_bits, c.ZLIB_VERSION, @sizeOf(c.z_stream)) != c.Z_OK) return error.OutOfMemory;
            z.open = true;
        }
        var unused: [1]u8 = undefined;
        z.stream.next_in = @constCast(stream.ptr);
        z.stream.avail_in = in_len;
        z.stream.next_out = if (out.len != 0) out.ptr else &unused;
        z.stream.avail_out = out_len;
        return switch (c.inflate(&z.stream, c.Z_FINISH)) {
            c.Z_STREAM_END => .{ .len = z.stream.total_out, .consumed = z.stream.total_in - framingLen(framing) },
            c.Z_MEM_ERROR => error.OutOfMemory,
            else => null,
        };
    }
};

const Libdeflate = struct {
    const c = @import("codec_c");

    state: ?*c.struct_libdeflate_decompressor = null,

    pub const verifies_checksum = true;
    pub const init: Libdeflate = .{};

    pub fn deinit(d: *Libdeflate) void {
        c.libdeflate_free_decompressor(d.state);
        d.* = undefined;
    }

    pub fn inflate(d: *Libdeflate, framing: Framing, stream: []const u8, out: []u8) Allocator.Error!?Inflated {
        if (d.state == null) d.state = c.libdeflate_alloc_decompressor() orelse return error.OutOfMemory;
        var read: usize = 0;
        var written: usize = 0;
        const result = switch (framing) {
            .zlib => c.libdeflate_zlib_decompress_ex(d.state, stream.ptr, stream.len, out.ptr, out.len, &read, &written),
            .raw => c.libdeflate_deflate_decompress_ex(d.state, stream.ptr, stream.len, out.ptr, out.len, &read, &written),
        };
        return if (result == c.LIBDEFLATE_SUCCESS) .{ .len = written, .consumed = read - framingLen(framing) } else null;
    }
};
