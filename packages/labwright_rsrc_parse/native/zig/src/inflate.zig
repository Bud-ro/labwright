const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const flate = std.compress.flate;
const bytes = @import("bytes.zig");
const builder = @import("builder.zig");
const t = @import("tables.zig");

pub const max_inflated = t.max_inflated_bytes;
pub const max_expansion = 1032;
pub const checksum_len = 4;
pub const min_stream_len = envelope.header_len + checksum_len;

pub const envelope = struct {
    pub const stream_at = 4;
    pub const flags_at = 5;
    pub const min_len = 6;
    pub const header_len = 2;
    pub const method_and_window = 0x78;
    pub const check_modulus = 31;
    pub const preset_dictionary = 0x20;
};

pub fn isEnvelope(payload: []const u8) bool {
    return payload.len >= envelope.min_len and payload[envelope.stream_at] == envelope.method_and_window;
}

fn hasStreamHeader(payload: []const u8) bool {
    if (!isEnvelope(payload) or payload.len - envelope.stream_at < min_stream_len) return false;
    const flags = payload[envelope.flags_at];
    const check = @as(u16, envelope.method_and_window) << 8 | flags;
    return check % envelope.check_modulus == 0 and flags & envelope.preset_dictionary == 0;
}

pub fn declaredLen(payload: []const u8) ?usize {
    if (!hasStreamHeader(payload)) return null;
    const declared: usize = bytes.be32(payload, 0);
    if (declared > max_inflated) return null;
    if (declared / max_expansion > payload.len - envelope.stream_at) return null;
    return declared;
}

const memory = struct {
    const backing: Allocator = if (builtin.cpu.arch.isWasm())
        std.heap.wasm_allocator
    else if (builtin.link_libc)
        std.heap.c_allocator
    else
        std.heap.smp_allocator;
    const alignment: std.mem.Alignment = .@"16";
    const header_len = alignment.toByteUnits();

    fn allocate(len: usize) callconv(.c) ?*anyopaque {
        const total = std.math.add(usize, len, header_len) catch return null;
        const block = backing.alignedAlloc(u8, alignment, total) catch return null;
        std.mem.writeInt(usize, block[0..@sizeOf(usize)], total, builtin.cpu.arch.endian());
        return block.ptr + header_len;
    }

    fn release(allocated: ?*anyopaque) callconv(.c) void {
        const after_header: [*]align(header_len) u8 = @ptrCast(@alignCast(allocated orelse return));
        const start = after_header - header_len;
        backing.free(start[0..std.mem.readInt(usize, start[0..@sizeOf(usize)], builtin.cpu.arch.endian())]);
    }

    const malloc_func: *const fn (usize) callconv(.c) ?*anyopaque = &allocate;
    const free_func: *const fn (?*anyopaque) callconv(.c) void = &release;
};

comptime {
    @export(&memory.malloc_func, .{ .name = "libdeflate_default_malloc_func", .visibility = .hidden });
    @export(&memory.free_func, .{ .name = "libdeflate_default_free_func", .visibility = .hidden });
}

const libdeflate = struct {
    const Decompressor = opaque {};
    const Result = enum(c_int) { success, bad_data, short_output, insufficient_space };
    extern fn libdeflate_alloc_decompressor() ?*Decompressor;
    extern fn libdeflate_free_decompressor(decompressor: ?*Decompressor) void;
    extern fn libdeflate_zlib_decompress_ex(decompressor: *Decompressor, in: [*]const u8, in_len: usize, out: [*]u8, out_len: usize, read: *usize, written: *usize) Result;
};

pub const Inflated = struct { len: usize, read: usize };

pub const Inflater = struct {
    state: ?*libdeflate.Decompressor = null,

    pub const init: Inflater = .{};

    pub fn deinit(inflater: *Inflater) void {
        libdeflate.libdeflate_free_decompressor(inflater.state);
        inflater.* = undefined;
    }

    pub fn inflate(inflater: *Inflater, stream: []const u8, out: []u8) Allocator.Error!?Inflated {
        const state = inflater.state orelse libdeflate.libdeflate_alloc_decompressor() orelse return error.OutOfMemory;
        inflater.state = state;
        var inflated: Inflated = undefined;
        return switch (libdeflate.libdeflate_zlib_decompress_ex(state, stream.ptr, stream.len, out.ptr, out.len, &inflated.read, &inflated.len)) {
            .success => inflated,
            .bad_data, .short_output, .insufficient_space => null,
        };
    }
};

pub fn inflateInto(payload: []const u8, out: []u8) Allocator.Error!?usize {
    var inflater: Inflater = .init;
    defer inflater.deinit();
    return inflateWith(&inflater, payload, out);
}

pub noinline fn inflateWith(inflater: *Inflater, payload: []const u8, out: []u8) Allocator.Error!?usize {
    if (!hasStreamHeader(payload)) return null;
    const inflated = try inflater.inflate(payload[envelope.stream_at..], out) orelse return null;
    return inflated.len;
}

pub const zlib = struct {
    pub const header_len = envelope.header_len;
    pub const method_mask = 0x0f;
    pub const deflate_method = 8;
    pub const window_shift = 4;
    pub const max_window = 7;
    pub const first_capacity = 256;
    pub const first_expansion = 4;
};

pub fn zlibBound(stream: []const u8) ?usize {
    if (stream.len < min_stream_len) return null;
    const method = stream[0];
    const flags = stream[1];
    if (method & zlib.method_mask != zlib.deflate_method or method >> zlib.window_shift > zlib.max_window) return null;
    if ((@as(u16, method) << 8 | flags) % envelope.check_modulus != 0 or flags & envelope.preset_dictionary != 0) return null;
    return @min(max_inflated, (stream.len - zlib.header_len) *| max_expansion);
}

pub fn zlibAlloc(gpa: Allocator, stream: []const u8, most: usize) Allocator.Error!?[]u8 {
    const limit: usize = @min(most, zlibBound(stream) orelse return null);
    const deflated_len = stream.len - zlib.header_len;
    var capacity: usize = @min(limit, @max(zlib.first_capacity, deflated_len *| zlib.first_expansion));
    var inflater: Inflater = .init;
    defer inflater.deinit();
    while (true) {
        const out = try gpa.alloc(u8, capacity);
        errdefer gpa.free(out);
        if (try inflater.inflate(stream, out)) |inflated| {
            if (inflated.read == stream.len) return try gpa.realloc(out, inflated.len);
            gpa.free(out);
            return null;
        }
        gpa.free(out);
        if (capacity == limit) return null;
        capacity = @min(limit, capacity * 2);
    }
}

pub fn inflateSections(b: *builder.Builder, file: []const u8) Allocator.Error!void {
    const gpa = b.gpa;
    const sections = b.lists.section.slice();
    const stored_at = sections.items(.stored_at);
    const stored_len = sections.items(.stored_len);
    const body_at = sections.items(.body_at);
    const body_len = sections.items(.body_len);
    const compressed = sections.items(.compressed);
    var total: usize = 0;
    for (stored_at, stored_len) |at, len| total +|= declaredLen(file[at..][0..len]) orelse 0;
    var arena: std.ArrayList(u8) = .empty;
    errdefer arena.deinit(gpa);
    if (total != 0) try arena.ensureTotalCapacityPrecise(gpa, @min(total, max_inflated));
    var inflater: Inflater = .init;
    defer inflater.deinit();
    for (stored_at, stored_len, body_at, body_len, compressed) |at, len, *to_at, *to_len, *flag| {
        const payload = file[at..][0..len];
        to_at.* = at;
        to_len.* = len;
        flag.* = 0;
        const declared = declaredLen(payload) orelse continue;
        if (declared > max_inflated - arena.items.len or !b.take(file, .envelopes, len)) continue;
        try arena.ensureUnusedCapacity(gpa, declared);
        const inflated = try inflateWith(&inflater, payload, arena.unusedCapacitySlice()[0..declared]) orelse continue;
        if (inflated != declared) continue;
        to_at.* = @intCast(arena.items.len);
        to_len.* = @intCast(declared);
        flag.* = 1;
        arena.items.len += declared;
    }
    b.inflated = try arena.toOwnedSlice(gpa);
}

pub fn deflate(gpa: Allocator, out: *std.Io.Writer.Allocating, body: []const u8) Allocator.Error!void {
    const window = try gpa.alloc(u8, flate.max_window_len);
    defer gpa.free(window);
    const compress = try gpa.create(flate.Compress);
    defer gpa.destroy(compress);
    try out.ensureUnusedCapacity(flate.history_len);
    out.writer.writeInt(u32, @intCast(body.len), .big) catch return error.OutOfMemory;
    compress.* = flate.Compress.init(&out.writer, window, .zlib, .default) catch return error.OutOfMemory;
    compress.writer.writeAll(body) catch return error.OutOfMemory;
    compress.finish() catch return error.OutOfMemory;
}

test "an envelope round trips and a damaged one is refused" {
    const gpa = std.testing.allocator;
    var body: [3000]u8 = undefined;
    for (&body, 0..) |*byte, i| byte.* = @truncate(i * 7 % 251);
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try deflate(gpa, &out, &body);
    const payload = out.written();
    try std.testing.expectEqual(body.len, declaredLen(payload));
    var back: [body.len]u8 = undefined;
    try std.testing.expectEqual(body.len, try inflateInto(payload, &back));
    try std.testing.expectEqualSlices(u8, &body, &back);

    const damaged = try gpa.dupe(u8, payload);
    defer gpa.free(damaged);
    for (1..checksum_len + 1) |from_end| {
        damaged[damaged.len - from_end] ^= 1;
        try std.testing.expectEqual(null, try inflateInto(damaged, &back));
        damaged[damaged.len - from_end] ^= 1;
    }
    damaged[damaged.len / 2] ^= 1;
    try std.testing.expectEqual(null, try inflateInto(damaged, &back));
    for (1..checksum_len + 2) |cut| try std.testing.expectEqual(null, try inflateInto(payload[0 .. payload.len - cut], &back));
    try std.testing.expectEqual(null, try inflateInto(payload, back[0 .. body.len - 1]));

    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0, 0, 1, 0x78 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0, 0, 1, 0x78, 0x9c, 1, 2, 3 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0, 0, 1, 0x79, 0x9c, 0, 0, 0, 0 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0, 0, 1, 0x78, 0x9d, 0, 0, 0, 0 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0, 0, 1, 0x78, 0xbb, 0, 0, 0, 0 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0xff, 0, 0, 0, 0x78, 0x9c, 0, 0, 0, 0 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0x10, 0, 0, 0x78, 0x9c, 0, 0, 0, 0 }));
    try std.testing.expectEqual(1, declaredLen(&.{ 0, 0, 0, 1, 0x78, 0x9c, 0, 0, 0, 0 }));
}

test "the checksum follows the stream and the bytes after it are ignored" {
    const gpa = std.testing.allocator;
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try deflate(gpa, &out, "abcabcabc");
    const payload = out.written();
    var back: [9]u8 = undefined;
    const trailed = try gpa.alloc(u8, payload.len + 5000);
    defer gpa.free(trailed);
    @memset(trailed, 0xa5);
    @memcpy(trailed[0..payload.len], payload);
    try std.testing.expectEqual(9, try inflateInto(trailed, &back));
    try std.testing.expectEqualStrings("abcabcabc", &back);

    const displaced = try gpa.alloc(u8, payload.len + 1);
    defer gpa.free(displaced);
    const stream_len = payload.len - checksum_len;
    @memcpy(displaced[0..stream_len], payload[0..stream_len]);
    displaced[stream_len] = 0;
    @memcpy(displaced[stream_len + 1 ..], payload[stream_len..]);
    try std.testing.expectEqual(null, try inflateInto(displaced, &back));
}

test "a stream that stops before its final block is refused" {
    const stream = [_]u8{
        0x00, 0x00, 0x00, 0x18, 0x78, 0x9c, 0x62, 0x60, 0x63, 0x60, 0x6a, 0x60, 0xb8, 0xc0, 0x00, 0xc4,
        0x8c, 0x0e, 0x4c, 0x0d, 0x4c, 0x19, 0x40, 0xd6, 0x07, 0x86, 0x00, 0x06, 0x00, 0x3f, 0xa1, 0x05,
        0x96,
    };
    var back: [24]u8 = undefined;
    try std.testing.expectEqual(24, declaredLen(&stream));
    try std.testing.expectEqual(null, try inflateInto(&stream, &back));
}
