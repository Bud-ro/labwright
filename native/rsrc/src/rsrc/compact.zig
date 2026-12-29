//! DRAFT: The grammar of a heap in the compact form (FPHc, BDHc): a word that counts the bytes after it, the nodes
//! of the heap as `heap.zig` reads them but that no attribute 0xfd holds a value and 0xf8 stands for a uid of none,
//! then the half-words of the table and a word that counts their bytes.

const std = @import("std");

const Bytes = @import("../model/slice.zig").Bytes;
const Header = @import("heap.zig").Header;
const Slice = @import("../model/slice.zig").Slice;
const tree = @import("../model/tree.zig");
const Heap = tree.CompactHeap;
const Node = tree.CompactNode;

const Attribute = enum(u8) { no_uid = 0xf8, elements = 0xfb, uid_apart = 0xfd, class = 0xfe, _ };

const half_len = 2;
const length_len = 4;
const wide_escape: i16 = std.math.minInt(i16);
const counted_u16 = 0xff;
const counted_u32 = 0xfe;

pub fn heap(c: anytype, v: *Heap) @TypeOf(c.*).Error!void {
    try c.sized(Heap, v, contents);
}

fn contents(c: anytype, v: *Heap) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    try node(c, &v.root);
    if (C.reads and (c.body.len - c.at < length_len or (c.body.len - c.at - length_len) % half_len != 0)) return C.refused;
    const n = if (C.reads) (c.body.len - c.at - length_len) / half_len else v.unknown_values.len;
    try c.many(n, u16, &v.unknown_values, half);
    var table_len: u32 = @intCast(n * half_len);
    const want = table_len;
    try c.int(u32, &table_len);
    if (table_len != want) return C.refused;
}

fn half(c: anytype, v: *u16) @TypeOf(c.*).Error!void {
    try c.int(u16, v);
}

fn attribute(c: anytype, a: Attribute) @TypeOf(c.*).Error!void {
    var b: u8 = @backingInt(a);
    try c.int(u8, &b);
    if (b != @backingInt(a)) return @TypeOf(c.*).refused;
}

/// DRAFT: An attribute's number: a half-word below 0x8000, else the half-word 0x8000 and a word.
fn number(c: anytype, v: *u32) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var narrow: i16 = if (v.* <= std.math.maxInt(i16)) @intCast(v.*) else wide_escape;
    try c.int(i16, &narrow);
    if (narrow == wide_escape) {
        try c.int(u32, v);
        if (C.reads and v.* <= std.math.maxInt(i16)) return C.refused;
    } else if (C.reads) {
        if (narrow < 0) return C.refused;
        v.* = @intCast(narrow);
    }
}

fn uid(c: anytype, v: *Node) @TypeOf(c.*).Error!void {
    var b: u8 = @backingInt(if (v.keeps_uid) Attribute.uid_apart else Attribute.no_uid);
    try c.int(u8, &b);
    switch (@as(Attribute, @fromBackingInt(b))) {
        .uid_apart, .no_uid => |a| v.keeps_uid = a == .uid_apart,
        else => return @TypeOf(c.*).refused,
    }
}

fn formOf(h: Header, attributes: u8) ?Node.Form {
    return switch (h.scope) {
        .open => if (!h.attributes or h.content != .none) null else switch (attributes) {
            2 => .object,
            1 => .record,
            else => null,
        },
        .leaf => if (h.attributes) (if (attributes == 1 and h.content == .none) .reference else null) else switch (h.content) {
            .none, .one, .two, .three, .four => .number,
            .counted => .bytes,
            .set => .set,
            _ => null,
        },
        .close, _ => null,
    };
}

fn headerOf(v: *const Node) Header {
    const id: u10 = @intCast(@backingInt(v.id));
    return switch (v.form) {
        .object, .record, .list => .{ .id = id, .scope = .open, .attributes = true, .content = .none },
        .reference => .{ .id = id, .scope = .leaf, .attributes = true, .content = .none },
        .number => .{ .id = id, .scope = .leaf, .attributes = false, .content = @fromBackingInt(@as(u3, @intCast(v.bytes.len))) },
        .bytes => .{ .id = id, .scope = .leaf, .attributes = false, .content = .counted },
        .set => .{ .id = id, .scope = .leaf, .attributes = false, .content = .set },
    };
}

fn node(c: anytype, v: *Node) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var h: Header = if (C.reads) undefined else headerOf(v);
    try c.int(Header, &h);
    var attributes: u8 = if (C.reads) 0 else switch (v.form) {
        .object => 2,
        .record, .list, .reference => 1,
        .number, .bytes, .set => 0,
    };
    if (h.attributes) try c.int(u8, &attributes);
    if (C.reads) {
        v.* = .{ .form = formOf(h, attributes) orelse return C.refused, .id = @fromBackingInt(h.id) };
        if (v.form == .record and c.body.len != c.at and c.body[c.at] == @backingInt(Attribute.elements)) v.form = .list;
    }
    switch (v.form) {
        .object, .record => {
            try attribute(c, .class);
            var class: u32 = @backingInt(v.class);
            try number(c, &class);
            v.class = @fromBackingInt(std.math.cast(u16, class) orelse return C.refused);
            if (v.form == .object) try uid(c, v);
        },
        .list => {
            try attribute(c, .elements);
            try number(c, &v.len);
        },
        .reference => try uid(c, v),
        .number => try c.run(@backingInt(h.content), &v.bytes),
        .bytes => try counted(c, &v.bytes),
        .set => {},
    }
    if (h.scope == .open) try nodes(c, v, h.id);
}

fn counted(c: anytype, v: *Bytes) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var n: u32 = @intCast(v.len);
    var lead: u8 = if (n < counted_u32) @intCast(n) else if (n <= std.math.maxInt(u16)) counted_u16 else counted_u32;
    try c.int(u8, &lead);
    switch (lead) {
        counted_u16 => {
            var n16: u16 = if (C.reads) 0 else @intCast(n);
            try c.int(u16, &n16);
            n = n16;
            if (C.reads and n < counted_u32) return C.refused;
        },
        counted_u32 => {
            try c.int(u32, &n);
            if (C.reads and n <= std.math.maxInt(u16)) return C.refused;
        },
        else => n = lead,
    }
    try c.run(n, v);
}

fn nodes(c: anytype, v: *Node, id: u10) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    const close: Header = .{ .id = id, .scope = .close, .attributes = false, .content = .none };
    if (C.reads) {
        var held: std.ArrayList(Node) = .empty;
        while (true) {
            if (c.body.len - c.at < half_len) return C.refused;
            if (std.mem.readInt(u16, c.body[c.at..][0..half_len], .big) == @as(u16, @bitCast(close))) break;
            try node(c, try held.addOne(c.arena));
        }
        v.nodes = .of(held.items);
    } else {
        for (@constCast(v.nodes.items())) |*n| try node(c, n);
    }
    var h = close;
    try c.int(Header, &h);
}

test heap {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const codec = @import("codec.zig");
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    const body = "\x00\x00\x00\x20" ++ "\x10\x18\x02\xfe\x00\x7e\xf8" ++ "\x14\x19\x01\xfd" ++ "\x04\x2d" ++ "\x24\xdf\x10" ++ "\x08\x18" ++
        "\x00\x07\x00\x00\x00\x00\x00\x00\x00\x00" ++ "\x00\x00\x00\x0a";

    const v = (try codec.decode(Heap, heap, a, a, body, null, &texts, &fixups)).?;

    try std.testing.expectEqual(Node.Form.object, v.root.form);
    try std.testing.expect(!v.root.keeps_uid);
    try std.testing.expect(v.root.nodes.items()[0].keeps_uid);
    try std.testing.expectEqual(Node.Form.number, v.root.nodes.items()[1].form);
    try std.testing.expectEqual(5, v.unknown_values.len);
    try std.testing.expectEqualSlices(u8, body, try codec.encode(heap, a, .windows_1252, null, v));

    const unclosed = "\x00\x00\x00\x0b" ++ "\x10\x18\x02\xfe\x00\x7e\xf8" ++ "\x00\x00\x00\x00";

    try std.testing.expectEqual(null, try codec.decode(Heap, heap, a, a, unclosed, null, &texts, &fixups));
}
