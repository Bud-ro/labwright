const std = @import("std");
const Allocator = std.mem.Allocator;
const flate = std.compress.flate;
const bytes = @import("bytes.zig");
const builder = @import("builder.zig");
const fast_inflate = @import("fast_inflate.zig");
const t = @import("tables.zig");

pub const max_inflated = 64 * 1024 * 1024;
pub const max_expansion = 1032;
pub const checksum_len = 4;
pub const checksum_window = 4096;
pub const min_stream_len = 6;
pub const max_match_len = 258;
pub const output_slack = checksum_len * max_match_len + 1;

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

pub const Inflated = union(enum) {
    complete: usize,
    truncated: usize,
    damaged,
    overflow,
};

pub fn inflateStream(stream: []const u8, out: []u8) Inflated {
    var in: std.Io.Reader = .fixed(stream);
    var decompress: flate.Decompress = .init(&in, .zlib, &.{});
    var writer: std.Io.Writer = .fixed(out);
    const len = decompress.reader.streamRemaining(&writer) catch |err| switch (err) {
        error.WriteFailed => return .overflow,
        error.ReadFailed => {
            const cause = decompress.err orelse return .damaged;
            return if (cause == error.EndOfStream) .{ .truncated = writer.end } else .damaged;
        },
    };
    return .{ .complete = len };
}

fn checksumInTail(stream: []const u8, checksum: u32) bool {
    const tail = stream[stream.len - checksum_len -| checksum_window..];
    var at = tail.len - checksum_len;
    while (true) : (at -= 1) {
        if (bytes.be32(tail, at) == checksum) return true;
        if (at == 0) return false;
    }
}

pub fn inflateInto(payload: []const u8, out: []u8) ?usize {
    if (!hasStreamHeader(payload)) return null;
    const stream = payload[envelope.stream_at..];
    const len = fast_inflate.inflate(stream[envelope.header_len..], out) orelse switch (inflateStream(stream, out)) {
        .complete, .truncated => |len| len,
        .overflow => return null,
        .damaged => switch (inflateStream(stream[0 .. stream.len - checksum_len], out)) {
            .truncated => |len| len,
            else => return null,
        },
    };
    return if (checksumInTail(stream, std.hash.Adler32.hash(out[0..len]))) len else null;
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
    if (total != 0) try arena.ensureTotalCapacityPrecise(gpa, @min(total, max_inflated) + output_slack);
    var envelope_budget: usize = file.len;
    for (stored_at, stored_len, body_at, body_len, compressed) |at, len, *to_at, *to_len, *flag| {
        const payload = file[at..][0..len];
        to_at.* = at;
        to_len.* = len;
        flag.* = 0;
        const declared = declaredLen(payload) orelse continue;
        if (len > envelope_budget or declared > std.math.maxInt(u32) - arena.items.len) continue;
        envelope_budget -= len;
        try arena.ensureUnusedCapacity(gpa, declared + output_slack);
        const inflated = inflateInto(payload, arena.unusedCapacitySlice()[0 .. declared + output_slack]) orelse continue;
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
    var back: [body.len + output_slack]u8 = undefined;
    try std.testing.expectEqual(body.len, inflateInto(payload, &back));
    try std.testing.expectEqualSlices(u8, &body, back[0..body.len]);

    const damaged = try gpa.dupe(u8, payload);
    defer gpa.free(damaged);
    damaged[damaged.len - 1] ^= 1;
    try std.testing.expectEqual(null, inflateInto(damaged, &back));
    damaged[damaged.len - 1] ^= 1;
    damaged[damaged.len / 2] ^= 1;
    try std.testing.expectEqual(null, inflateInto(damaged, &back));
    try std.testing.expectEqual(null, inflateInto(payload[0 .. payload.len - 5], &back));
    var short: [100]u8 = undefined;
    try std.testing.expectEqual(null, inflateInto(payload, &short));

    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0, 0, 1, 0x78 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0, 0, 1, 0x78, 0x9c, 1, 2, 3 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0, 0, 1, 0x79, 0x9c, 0, 0, 0, 0 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0, 0, 1, 0x78, 0x9d, 0, 0, 0, 0 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0, 0, 1, 0x78, 0xbb, 0, 0, 0, 0 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0xff, 0, 0, 0, 0x78, 0x9c, 0, 0, 0, 0 }));
    try std.testing.expectEqual(null, declaredLen(&.{ 0, 0x10, 0, 0, 0x78, 0x9c, 0, 0, 0, 0 }));
    try std.testing.expectEqual(1, declaredLen(&.{ 0, 0, 0, 1, 0x78, 0x9c, 0, 0, 0, 0 }));
}

test "bytes after the stream are tolerated up to a window" {
    const gpa = std.testing.allocator;
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try deflate(gpa, &out, "abcabcabc");
    var back: [9 + output_slack]u8 = undefined;
    const near = try gpa.alloc(u8, out.written().len + checksum_window);
    defer gpa.free(near);
    @memset(near, 0);
    @memcpy(near[0..out.written().len], out.written());
    try std.testing.expectEqual(9, inflateInto(near, &back));
    const far = try gpa.alloc(u8, near.len + 1);
    defer gpa.free(far);
    @memset(far, 0);
    @memcpy(far[0..out.written().len], out.written());
    try std.testing.expectEqual(null, inflateInto(far, &back));
}

test "a stream whose end is damaged after its output is whole still opens" {
    const stream = [_]u8{
        0x00, 0x00, 0x00, 0x18, 0x78, 0x9c, 0x62, 0x60, 0x63, 0x60, 0x6a, 0x60, 0xb8, 0xc0, 0x00, 0xc4,
        0x8c, 0x0e, 0x4c, 0x0d, 0x4c, 0x19, 0x40, 0xd6, 0x07, 0x86, 0x00, 0x06, 0x00, 0x3f, 0xa1, 0x05,
        0x96,
    };
    var back: [24 + output_slack]u8 = undefined;
    try std.testing.expectEqual(24, declaredLen(&stream));
    try std.testing.expectEqual(24, inflateInto(&stream, &back));
}
