const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const cat = internal.catalog.classes;
const DiagramClass = cat.DiagramClass;
const diagram = @import("../fixtures/diagram.zig");
const H = diagram.H;
const obj_flags = diagram.obj_flags;
const image = diagram.image;
const string_opcode = diagram.string_opcode;

test "a control has its display, range and indicator bit, and the diagram node that stands for it" {
    var bd: H = .{};
    defer bd.deinit();
    try bd.open(DiagramClass.root, 1);
    try bd.open(DiagramClass.frame, 2);
    try bd.open(DiagramClass.panel_terminal, 60);
    try bd.rect(null, 0, 0, 16, 32);
    try bd.ref(cat.ReferenceId.dcoRef, 100);
    try bd.end();
    try bd.end();
    try bd.end();
    var fp: H = .{};
    defer fp.deinit();
    try fp.open(cat.PanelClass.dco, 100);
    try fp.number(obj_flags, 1, @as(u32, @bitCast(lw.Derived.Object.Flags{ .indicator = true })));
    try fp.open(cat.PanelClass.numeric, 101);
    var buf: [8]u8 = undefined;
    std.mem.writeInt(u64, &buf, @bitCast(@as(f64, -2.5)), .big);
    try fp.counted(cat.AttributeId.stdNumMin, &buf);
    std.mem.writeInt(u64, &buf, @bitCast(@as(f64, 10)), .big);
    try fp.counted(cat.AttributeId.stdNumMax, &buf);
    try fp.end();
    try fp.end();
    const d = try image(bd.b.items, fp.b.items);
    defer d.deinit();
    const cs = d.derived.controls;
    const ns = d.derived.nodes;
    const objects = d.derived.objects;
    try testing.expectEqual(1, cs.len);
    try testing.expectEqual(101, cs[0].display.unwrap().?.at(objects).oid);
    try testing.expect(cs[0].indicator);
    try testing.expectEqual(lw.Derived.Control.Flags{ .has_minimum = true, .has_maximum = true }, cs[0].flags);
    try testing.expectEqual(-2.5, cs[0].minimum);
    try testing.expectEqual(10, cs[0].maximum);
    try testing.expect(cs[0].pane_index == .none);
    try testing.expect(cs[0].terminal_node.unwrap().?.is(0));
    try testing.expectEqual(lw.Derived.Node.Kind.panel_terminal, ns[0].kind);
    try testing.expectEqual(0, ns[0].what.unwrap());
}

test "an enum or ring lists its items among its object's texts, one row per item in order, an empty item kept" {
    var bd: H = .{};
    defer bd.deinit();
    try bd.open(DiagramClass.root, 1);
    try bd.end();
    var fp: H = .{};
    defer fp.deinit();
    try fp.open(cat.PanelClass.dco, 100);
    try fp.open(cat.PanelClass.enum_ring, 101);
    try fp.opcode(string_opcode, "\x03one\x00\x03two");
    try fp.end();
    try fp.end();
    const d = try image(bd.b.items, fp.b.items);
    defer d.deinit();
    const objects = d.derived.objects;
    const texts = d.derived.object_texts;
    const expected = [_][]const u8{ "one", "", "two" };
    try testing.expectEqual(expected.len, texts.len);
    for (texts, expected) |t, e| {
        try testing.expectEqual(101, t.object.at(objects).oid);
        try testing.expectEqual(lw.Derived.ObjectText.Kind.item, t.kind);
        try testing.expectEqualStrings(e, d.bytes(t.text));
    }
}
