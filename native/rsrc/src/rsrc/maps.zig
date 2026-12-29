//! DRAFT: The data spaces of a document, each a type map resource (TM80): packed words, each a big-endian half-word when it is below 0x8000, else a
//! big-endian word with its high bit set: the count of entries, the place in the top types of the first,
//! counted from 1, then the flags of each entry. Its values are a data space resource (DFDS): what each entry
//! holds, in LabVIEW's flattened form, end to end.

const std = @import("std");

const assert = @import("../assert.zig").assert;
const codec = @import("codec.zig");
const CodePage = @import("text.zig").CodePage;
const flat = @import("flat.zig");
const model = @import("../model/types.zig");
const Slice = @import("../model/slice.zig").Slice;
const types = @import("types.zig");
const Version = @import("../model/versions.zig").Version;
const Data = model.Data;
const DataSpace = model.DataSpace;
const Type = model.Type;

const long_bit = 0x8000;
const long_word_bit = 0x80000000;
const own_head_len = 4;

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

/// DRAFT: The type map of `id` a TM80 body of a file before LabVIEW 8.6 holds with types of its own: a half-word
/// 0, a half-word count of the types, the types, then the count of entries and, for each, the place of its type
/// among them, counted from 0, and its flags, in packed words. Allocated with `arena`, its texts still in the
/// document's code page, their places appended to `texts` with `gpa`; null when the body does not take the form.
pub fn decodeOwn(gpa: std.mem.Allocator, arena: std.mem.Allocator, id: i32, body: []const u8, version: ?Version, texts: *std.ArrayList(*Slice(u8))) error{OutOfMemory}!?DataSpace {
    if (body.len < own_head_len or std.mem.readInt(u16, body[0..2], .big) != 0) return null;
    const own, var at = try types.decodeOwn(gpa, arena, body, own_head_len, std.mem.readInt(u16, body[2..4], .big), version, texts, .own) orelse return null;
    const n = take(body, &at) orelse return null;
    if (n > body.len) return null;
    const entries = try arena.alloc(*const Type, n);
    const flags = try arena.alloc(DataSpace.Flags, n);
    for (entries, flags) |*e, *f| {
        const index = take(body, &at) orelse return null;
        if (index >= own.len) return null;
        e.* = &own[index];
        f.* = @bitCast(take(body, &at) orelse return null);
    }
    if (at != body.len) return null;
    return .{ .id = id, .types = .of(entries), .flags = .of(flags), .own_types = .of(own) };
}

/// DRAFT: The TM80 body of `map`, whose types are a run of `top` or its own, its texts in `page`, allocated with
/// `gpa`.
pub fn encode(gpa: std.mem.Allocator, page: CodePage, version: ?Version, top: []const *const Type, map: *const DataSpace) types.Writer.Error![]u8 {
    assert(map.types.len == map.flags.len);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    if (map.own_types.len != 0) {
        const own = map.own_types.items();
        var head: [own_head_len]u8 = @splat(0);
        std.mem.writeInt(u16, head[2..4], std.math.cast(u16, own.len) orelse return error.TooLarge, .big);
        try out.appendSlice(gpa, &head);
        try types.encodeOwn(gpa, &out, page, version, own, .own);
        try put(&out, gpa, @intCast(map.types.len));
        for (map.types.items(), map.flags.items()) |t, f| {
            try put(&out, gpa, @intCast((@intFromPtr(t) - @intFromPtr(own.ptr)) / @sizeOf(Type)));
            try put(&out, gpa, @bitCast(f));
        }
        return out.toOwnedSlice(gpa);
    }
    const first = (@intFromPtr(map.types.ptr) - @intFromPtr(top.ptr)) / @sizeOf(*const Type);
    assert(first + map.types.len <= top.len);
    try put(&out, gpa, @intCast(map.types.len));
    try put(&out, gpa, @intCast(first + 1));
    for (map.flags.items()) |f| try put(&out, gpa, @bitCast(f));
    return out.toOwnedSlice(gpa);
}

/// DRAFT: Reads or writes the values of `space` that its DFDS resource holds.
pub fn values(c: anytype, space: *DataSpace) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (C.reads) {
        const all = try c.arena.alloc(Data, space.types.len);
        @memset(all, .empty);
        space.values = .of(all);
    } else if (space.values.len != space.types.len) return C.refused;
    for (space.types.items(), space.flags.items(), @constCast(space.values.items())) |t, f, *v| try entry(c, t, f, v);
}

fn entry(c: anytype, t: *const Type, f: DataSpace.Flags, v: *Data) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (f.bit_3 or f.bit_10 or f.bit_11) return nothing(c, v);
    if (f.whole_value or f.has_save_data) return flat.value(c, t, v);
    const cluster = model.resolved(t);
    const held = heldMembers(f, c.atLeast(10, 0, 0));
    if (held.len == 0 or cluster.code != .cluster) return nothing(c, v);
    const members = cluster.as.cluster.members.items();
    if (C.reads) {
        const all = try c.arena.alloc(Data, members.len);
        @memset(all, .empty);
        v.* = .{ .kind = .cluster, .as = .{ .cluster = .of(all) } };
    } else if (v.kind != .cluster or v.as.cluster.len != members.len) return C.refused;
    const all = @constCast(v.as.cluster.items());
    var skip = f.bit_9;
    for (held) |k| {
        if (k >= members.len) continue;
        if (skip) {
            skip = false;
            continue;
        }
        try flat.value(c, members[k], &all[k]);
    }
}

fn nothing(c: anytype, v: *const Data) @TypeOf(c.*).Error!void {
    if (!@TypeOf(c.*).reads and !(v.kind == .typed and v.as.typed.len == 0)) return @TypeOf(c.*).refused;
}

/// DRAFT: The members of a cluster whose value an entry of `flags` holds, where it holds no whole value.
fn heldMembers(f: DataSpace.Flags, from_10: bool) []const u8 {
    if (f.panel_operation) return if (from_10) &.{1} else &.{2};
    if (f.chart_history) return &.{ 1, 2, 3 };
    // TODO: bit_5 read as holding member 3 and bit_6 as holding member 2, and bit_9 as leaving out the first
    // member held; not established.
    if (f.bit_5) return &.{3};
    if (f.bit_6) return &.{2};
    return &.{};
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
    try std.testing.expectEqualSlices(u8, body, try encode(arena.allocator(), .windows_1252, null, &top, &map));
}

test decodeOwn {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    const body = "\x00\x00\x00\x02" ++ "\x00\x04\x00\x03" ++ "\x00\x04\x00\x21" ++ "\x00\x02\x00\x01\x20\x00\x00\x00\x00\x01";

    const map = (try decodeOwn(a, a, 0, body, null, &texts)).?;

    try std.testing.expectEqual(.boolean, map.types.items()[0].code);
    try std.testing.expectEqual(&map.own_types.items()[0], map.types.items()[1]);
    try std.testing.expect(map.flags.items()[1].whole_value);
    try std.testing.expectEqualSlices(u8, body, try encode(a, .windows_1252, null, &.{}, &map));
}

test values {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const number: Type = .{ .code = .i16, .flags = .{}, .label = .empty, .unknown = .empty, .resolved = undefined, .as = undefined };
    const members = [_]*const Type{ &number, &number, &number };
    const cluster: Type = .{ .code = .cluster, .flags = .{}, .label = .empty, .unknown = .empty, .resolved = undefined, .as = .{ .cluster = .{ .members = .of(&members) } } };
    const top = [_]*const Type{ &number, &cluster, &number };
    const flags = [_]DataSpace.Flags{ .{ .has_save_data = true }, .{ .panel_operation = true }, .{ .bit_11 = true } };
    var space: DataSpace = .{ .id = 0, .types = .of(&top), .flags = .of(&flags) };
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    const body = "\x00\x07\xff\xfe";
    var r: codec.Reader = .{ .gpa = a, .arena = a, .body = body, .version = .{ .major = 9, .minor = 0, .patch = 0, .stage = .release, .build = 0 }, .texts = &texts, .fixups = &fixups };

    try values(&r, &space);

    try std.testing.expect(r.done());
    try std.testing.expectEqual(7, space.values.items()[0].as.integer);
    try std.testing.expectEqual(-2, space.values.items()[1].as.cluster.items()[2].as.integer);
    try std.testing.expectEqual(Data.Kind.typed, space.values.items()[1].as.cluster.items()[1].kind);
    try std.testing.expectEqual(Data.Kind.typed, space.values.items()[2].kind);
    try std.testing.expectEqualSlices(u8, body, try codec.encode(values, a, .windows_1252, r.version, &space));
}
