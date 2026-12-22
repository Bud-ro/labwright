const lw = @import("labwright_rsrc");
const std = @import("std");
const testing = std.testing;
const api = lw.api;
const graph = lw.internal.derive.graph;
const cat = lw.internal.catalog.classes;
const draw = lw.internal.derive.draw;
const DiagramClass = cat.DiagramClass;
const Rect = api.table.Rect(i32);
const diagram = @import("../fixtures/diagram.zig");
const rsrc = @import("../fixtures/rsrc.zig");
const H = diagram.H;
const image = diagram.image;
const twoPrimitives = diagram.twoPrimitives;
const caseStructure = diagram.caseStructure;
const caption_opcode = diagram.caption_opcode;

test "frames overlap when their common area exceeds a fifth of the smaller, by exact integers at any coordinates" {
    const ten: draw.Box = .{ .count = 1, .l = 0, .t = 0, .r = 10, .b = 10 };
    try testing.expect(!draw.overlaps(ten, .{ .count = 1, .l = 8, .t = 0, .r = 18, .b = 10 }));
    try testing.expect(draw.overlaps(ten, .{ .count = 1, .l = 7, .t = 3, .r = 17, .b = 10 }));
    const huge: draw.Box = .{ .count = 1, .l = -(1 << 30), .t = -(1 << 30), .r = 1 << 30, .b = 1 << 30 };
    try testing.expect(draw.overlaps(huge, huge));
    const west: draw.Box = .{ .count = 1, .l = -(1 << 30), .t = -(1 << 30), .r = 0, .b = 1 << 30 };
    try testing.expect(!draw.overlaps(west, .{ .count = 1, .l = -1, .t = -(1 << 30), .r = 1 << 30, .b = 1 << 30 }));
}

test "what a viewer shows leaves out the frames a structure hides, shallowest first" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try caseStructure(&h);
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ds = try d.rows(.draw);
    const objects = try d.rows(.object);
    var oids: [8]u32 = undefined;
    for (ds, 0..) |x, i| oids[i] = x.object.at(objects).oid;
    try testing.expectEqualSlices(u32, &.{ 50, 54 }, oids[0..ds.len]);
    try testing.expect(!ds[0].flags.disabled);
}

test "a diagram is painted with its wires before its nodes, and every class has a key unique within its heap" {
    var h: H = .{};
    defer h.deinit();
    try twoPrimitives(&h);
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const objects = try d.rows(.object);
    const ds = try d.rows(.draw);
    var wire_at: ?usize = null;
    var first_node: ?usize = null;
    for (ds, 0..) |row, i| {
        const code = cat.diagramClass(@backingInt(row.object.at(objects).class_code));
        if (code == DiagramClass.signal and wire_at == null) wire_at = i;
        if (row.object.at(objects).role == .node and first_node == null) first_node = i;
    }
    try testing.expect(wire_at.? < first_node.?);
    const classes = lw.internal.catalog.classes.classes;
    for (classes, 0..) |a, i| {
        try testing.expect(a.key.len != 0);
        for (classes[i + 1 ..]) |b| {
            if (a.heap == b.heap) try testing.expect(!std.mem.eql(u8, rsrc.catalogText(a.key), rsrc.catalogText(b.key)));
        }
        if (a.heap == .diagram and cat.diagramClass(@backingInt(a.code)) == .case_structure) try testing.expectEqualStrings("case_structure", rsrc.catalogText(a.key));
    }
}

const attachment_arrow = 0x0177;

test "an arrow names the object it points at and the element frame of an array it points at" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.array, 10);
    try h.rect(null, 0, 0, 40, 60);
    try h.open(DiagramClass.chrome, 11);
    try h.rect(null, 0, 0, 40, 60);
    try h.end();
    try h.open(DiagramClass.chrome, 12);
    try h.rect(null, 4, 10, 40, 60);
    try h.end();
    try h.end();
    try h.open(attachment_arrow, 20);
    try h.ref(cat.ReferenceId.attachedObjectRef, 10);
    try h.end();
    try h.open(DiagramClass.text_label, 30);
    try h.rect(null, 100, 0, 116, 40);
    try h.opcode(caption_opcode, "note");
    try h.ref(cat.ReferenceId.attachmentRef, 20);
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const objects = try d.rows(.object);
    const ds = try d.rows(.draw);
    var arrows: u32 = 0;
    for (ds) |row| {
        if (row.part != .arrow) {
            try testing.expect(row.target == .none);
            continue;
        }
        arrows += 1;
        try testing.expectEqual(10, row.target.get(objects).?.oid);
        try testing.expectEqual(Rect{ .left = 10, .top = 4, .right = 60, .bottom = 40 }, row.target_rect);
    }
    try testing.expectEqual(1, arrows);
}
