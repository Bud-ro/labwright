//! DRAFT: The data spaces of a document, each a type map resource (TM80): packed words, each a big-endian half-word when it is below 0x8000, else a
//! big-endian word with its high bit set: the count of entries, the place in the top types of the first,
//! counted from 1, then the flags of each entry.

const std = @import("std");

const assert = @import("../assert.zig").assert;
const model = @import("../model/types.zig");
const Type = model.Type;
const DataSpace = model.DataSpace;

const long_bit = 0x8000;
const long_word_bit = 0x80000000;

fn take(b: []const u8, at: *usize) ?u32 {
    if (b.len - at.* < 2) return null;
    const half = std.mem.readInt(u16, b[at.*..][0..2], .big);
    if (half & long_bit == 0) {
        at.* += 2;
        return half;
    }
    if (b.len - at.* < 4) return null;
    defer at.* += 4;
    const v = std.mem.readInt(u32, b[at.*..][0..4], .big) & ~@as(u32, long_word_bit);
    return if (v < long_bit) null else v;
}

fn put(out: *std.ArrayList(u8), gpa: std.mem.Allocator, v: u32) error{OutOfMemory}!void {
    var b: [4]u8 = undefined;
    if (v < long_bit) {
        std.mem.writeInt(u16, b[0..2], @intCast(v), .big);
        return out.appendSlice(gpa, b[0..2]);
    }
    std.mem.writeInt(u32, &b, v | long_word_bit, .big);
    try out.appendSlice(gpa, &b);
}

/// DRAFT: The type map of `id` a TM80 body holds over `top`, allocated with `arena`; null when the body does
/// not take the form.
pub fn decode(arena: std.mem.Allocator, id: i32, top: []const *const Type, body: []const u8) error{OutOfMemory}!?DataSpace {
    var at: usize = 0;
    const n = take(body, &at) orelse return null;
    const first = take(body, &at) orelse return null;
    if (first == 0 or n > body.len or first - 1 + @as(usize, n) > top.len) return null;
    const flags = try arena.alloc(DataSpace.Flags, n);
    for (flags) |*f| f.* = @bitCast(take(body, &at) orelse return null);
    if (at != body.len) return null;
    return .{ .id = id, .types = .of(top[first - 1 ..][0..n]), .flags = .of(flags) };
}

/// DRAFT: The TM80 body of `map`, whose types are a run of `top`, allocated with `gpa`.
pub fn encode(gpa: std.mem.Allocator, top: []const *const Type, map: *const DataSpace) error{OutOfMemory}![]u8 {
    assert(map.types.len == map.flags.len);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    const first = (@intFromPtr(map.types.ptr) - @intFromPtr(top.ptr)) / @sizeOf(*const Type);
    assert(first + map.types.len <= top.len);
    try put(&out, gpa, @intCast(map.types.len));
    try put(&out, gpa, @intCast(first + 1));
    for (map.flags.items()) |f| try put(&out, gpa, @bitCast(f));
    return out.toOwnedSlice(gpa);
}

test decode {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const t: Type = undefined;
    const top = [_]*const Type{ &t, &t, &t };
    const body = "\x00\x02\x00\x02\x00\x01\x20\x00";

    const map = (try decode(arena.allocator(), 0, &top, body)).?;

    try std.testing.expect(map.flags.items()[0].whole_value);
    try std.testing.expect(map.flags.items()[1].has_save_data);
    try std.testing.expectEqualSlices(u8, body, try encode(arena.allocator(), &top, &map));
}
