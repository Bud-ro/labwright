const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const Doc = lw.Doc;
const gpa = testing.allocator;
const cat = internal.catalog.classes;
const DiagramClass = cat.DiagramClass;
const diagram = @import("../fixtures/diagram.zig");
const rsrc = @import("../fixtures/rsrc.zig");
const H = diagram.H;
const image = diagram.image;
const type_desc_index = diagram.type_desc_index;

test "a constant without a type is undecoded" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.wire, 40);
    try h.open(DiagramClass.terminal_holder, 41);
    try h.open(DiagramClass.constant, 42);
    try h.number(cat.AttributeId.constValue, 2, 5);
    try h.open(DiagramClass.numeric, 43);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ks = try d.rows(.constant);
    const ns = try d.rows(.node);
    const ts = try d.rows(.terminal);
    try testing.expectEqual(1, ks.len);
    try testing.expectEqual(lw.diagram.Constant.Kind.undecoded, ks[0].kind);
    try testing.expectEqual(0, ks[0].integer);
    try testing.expectEqual(lw.diagram.Node.Kind.constant, ns[0].kind);
    try testing.expect(ns[0].what.is(0));
    try testing.expectEqual(1, ts.len);
}

test "an array constant's display starts at the element value of its array's index group" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.wire, 40);
    try h.open(DiagramClass.terminal_holder, 41);
    try h.open(DiagramClass.constant, 42);
    try h.number(cat.AttributeId.constValue, 2, 5);
    try h.open(DiagramClass.array, 43);
    try h.number(cat.AttributeId.arrayElementValue, 1, 4);
    try h.group(cat.ListId.array_index);
    try h.number(cat.AttributeId.arrayElementValue, 2, shown_index);
    try h.close(cat.ListId.array_index);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ks = try d.rows(.constant);
    try testing.expectEqual(1, ks.len);
    try testing.expectEqual(shown_index, ks[0].first_shown);
}

const shown_index = 7;

fn constantImage(values: []const []const u8) !*Doc {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    for (values, 0..) |v, i| {
        const oid: u16 = @intCast(40 + 4 * i);
        try h.open(DiagramClass.wire, oid);
        try h.open(DiagramClass.terminal_holder, oid + 1);
        try h.open(DiagramClass.constant, oid + 2);
        try h.number(type_desc_index, 1, 3);
        try h.counted(cat.AttributeId.constValue, v);
        try h.end();
        try h.end();
        try h.end();
    }
    try h.end();
    try h.end();
    const vctp = [_]u8{ 0, 0, 0, 3 } ++
        [_]u8{ 0, 5, 0x00, 0x03, 0x00 } ++
        [_]u8{ 0, 6, 0x00, 0x54, 0, 6 } ++
        [_]u8{ 0, 10, 0x00, 0x50, 0, 2, 0, 0, 0, 1 } ++
        [_]u8{ 0, 3, 0, 0, 0, 1, 0, 2 };
    const dthp = [_]u8{ 0, 3, 0, 1 };
    const body = try rsrc.heapBody(h.b.items);
    defer gpa.free(body);
    const bytes = try (rsrc.Image{ .sections = &.{
        .{ .tag = "VCTP", .payload = &vctp },
        .{ .tag = "DTHP", .payload = &dthp },
        .{ .tag = "BDHb", .payload = body },
    } }).build();
    defer gpa.free(bytes);
    return rsrc.parseBytes(bytes);
}

test "a cluster constant has one element per member, read by its type, and a timestamp its seconds and fraction" {
    const value = [_]u8{ 0, 0, 0, 7 } ++ [_]u8{ 0, 0, 0, 0, 0xd6, 0x93, 0xa4, 0x00 } ++ [_]u8{ 0x80, 0, 0, 0, 0, 0, 0, 0 };
    const d = try constantImage(&.{&value});
    defer d.release();
    const ks = try d.rows(.constant);
    try testing.expectEqual(3, ks.len);
    try testing.expectEqual(lw.diagram.Constant.Kind.cluster, ks[0].kind);
    try testing.expectEqual(2, ks[0].elements.count);
    const members = ks[0].elements.of(ks);
    try testing.expectEqual(lw.diagram.Constant.Kind.integer, members[0].kind);
    try testing.expectEqual(7, members[0].integer);
    try testing.expect(members[0].object == .none);
    try testing.expectEqual(lw.diagram.Constant.Kind.timestamp, members[1].kind);
    try testing.expectEqual(3_600_000_000, members[1].integer);
    try testing.expectEqual(1 << 63, members[1].fraction);
    try testing.expectEqual(16, members[1].raw.len);
}

fn constantImageOf(vctp: []const u8, dthp: []const u8, type_index: u32, values: []const []const u8) !*Doc {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    for (values, 0..) |v, i| {
        const oid: u16 = @intCast(40 + 4 * i);
        try h.open(DiagramClass.wire, oid);
        try h.open(DiagramClass.terminal_holder, oid + 1);
        try h.open(DiagramClass.constant, oid + 2);
        try h.number(type_desc_index, 1, type_index);
        try h.counted(cat.AttributeId.constValue, v);
        try h.end();
        try h.end();
        try h.end();
    }
    try h.end();
    try h.end();
    const body = try rsrc.heapBody(h.b.items);
    defer gpa.free(body);
    const bytes = try (rsrc.Image{ .sections = &.{
        .{ .tag = "VCTP", .payload = vctp },
        .{ .tag = "DTHP", .payload = dthp },
        .{ .tag = "BDHb", .payload = body },
    } }).build();
    defer gpa.free(bytes);
    return rsrc.parseBytes(bytes);
}

test "an array of more fixed-size elements than LW_CONSTANT_ELEMENT_ROWS_MAX has no element rows and holds them in raw" {
    const vctp = [_]u8{ 0, 0, 0, 2 } ++
        [_]u8{ 0, 5, 0x00, 0x05, 0x00 } ++
        [_]u8{ 0, 12, 0x00, 0x40, 0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0 } ++
        [_]u8{ 0, 2, 0, 0, 0, 1 };
    const dthp = [_]u8{ 0, 2, 0, 1 };
    const many = lw.diagram.Constant.element_rows_max + 1;
    var big: [4 + many]u8 = @splat(7);
    std.mem.writeInt(u32, big[0..4], many, .big);
    const small = [_]u8{ 0, 0, 0, 2, 1, 2 };
    const d = try constantImageOf(&vctp, &dthp, 2, &.{ &big, &small });
    defer d.release();
    const ks = try d.rows(.constant);
    try testing.expectEqual(4, ks.len);
    try testing.expectEqual(lw.diagram.Constant.Kind.array, ks[0].kind);
    try testing.expectEqual(many, ks[0].integer);
    try testing.expectEqual(0, ks[0].elements.count);
    try testing.expectEqual(big.len, ks[0].raw.len);
    try testing.expectEqual(lw.diagram.Constant.Kind.array, ks[1].kind);
    try testing.expectEqual(2, ks[1].integer);
    try testing.expectEqual(2, ks[1].elements.count);
    try testing.expectEqual(2, ks[1].elements.nth(1).at(ks).integer);
}

test "a constant whose bytes are all zero is held with one byte more than its value, which raw leaves out" {
    const padded: [21]u8 = @splat(0);
    var odd: [21]u8 = @splat(0);
    odd[odd.len - 1] = 1;
    const d = try constantImage(&.{ &padded, &odd });
    defer d.release();
    const ks = try d.rows(.constant);
    try testing.expectEqual(lw.diagram.Constant.Kind.cluster, ks[0].kind);
    try testing.expectEqual(0, ks[0].elements.nth(1).at(ks).integer);
    try testing.expectEqual(padded.len - 1, ks[0].raw.len);
    try testing.expectEqual(lw.diagram.Constant.Kind.undecoded, ks[1].kind);
    try testing.expectEqual(odd.len, ks[1].raw.len);
}
