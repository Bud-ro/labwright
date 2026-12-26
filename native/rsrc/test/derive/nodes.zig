const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const cat = internal.catalog.classes;
const DiagramClass = cat.DiagramClass;
const none = lw.schema.none;
const Point = lw.Point;
const Rect = lw.Rect;
const diagram = @import("../fixtures/diagram.zig");
const H = diagram.H;
const obj_flags = diagram.obj_flags;
const add_id = diagram.add_id;
const image = diagram.image;
const twoPrimitives = diagram.twoPrimitives;
const terminalByOid = diagram.terminalByOid;
const short_text_id = diagram.short_text_id;

test "nodes hold their terminals in holder order, with direction, attach point and wire" {
    var h: H = .{};
    defer h.deinit();
    try twoPrimitives(&h);
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.deinit();
    const ns = d.derived.nodes;
    const ts = d.derived.terminals;
    const objects = d.derived.objects;
    try testing.expectEqual(2, ns.len);
    try testing.expectEqual(lw.Derived.Node.Kind.primitive, ns[0].kind);
    try testing.expectEqual(add_id, ns[0].what.unwrap());
    const fs = d.derived.frames;
    try testing.expectEqual(1, fs.len);
    try testing.expect(fs[0].structure == .none);
    try testing.expectEqual(2, fs[0].object.at(objects).oid);
    try testing.expect(ns[0].frame.is(0));
    try testing.expect(ns[0].inside == .none);
    try testing.expect(ts[0].frame.is(0));
    try testing.expectEqual(2, ns[0].terminals.count);
    try testing.expect(ns[1].what == .none);
    try testing.expectEqual(3, ts.len);
    try testing.expectEqual(11, ts[0].object.at(objects).oid);
    try testing.expectEqual(lw.Derived.Terminal.Direction.sink, ts[0].direction);
    try testing.expectEqual(lw.Derived.Terminal.Direction.source, ts[1].direction);
    try testing.expectEqual(1, ts[1].index);
    try testing.expectEqual(14, ts[1].stands_for.unwrap().?.at(objects).oid);
    try testing.expect(ts[1].flags.has_attach);
    try testing.expectEqual(Point{ .x = 28, .y = 6 }, ts[1].attach);
    try testing.expectEqual(Rect{ .left = 24, .top = 2, .right = 32, .bottom = 10 }, ts[1].rect);
    try testing.expectEqual(Point{ .x = 104, .y = 6 }, ts[2].attach);
    try testing.expect(ts[1].wire.unwrap().?.is(0));
    try testing.expect(ts[0].wire == .none);
}

fn bare(h: *H, code: anytype, oid: u16) !void {
    try h.open(code, oid);
    try h.end();
}

test "a shift register pairs its sides, and a loop condition without the stop bit is inverted" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.wire, 3);
    try bare(&h, DiagramClass.terminal_holder, 72);
    try bare(&h, DiagramClass.terminal_holder, 75);
    try h.end();
    try h.open(DiagramClass.for_loop, 70);
    try h.rect(null, 0, 0, 100, 100);
    try h.open(DiagramClass.frame, 71);
    try bare(&h, DiagramClass.terminal_holder, 73);
    try bare(&h, DiagramClass.terminal_holder, 74);
    try bare(&h, DiagramClass.terminal_holder, 79);
    try h.end();
    try h.open(DiagramClass.left_shift_register, 76);
    try h.ref(cat.ReferenceId.childRef, 72);
    try h.ref(cat.ReferenceId.childRef, 73);
    try h.open(DiagramClass.right_shift_register, 77);
    try h.ref(cat.ReferenceId.childRef, 74);
    try h.ref(cat.ReferenceId.childRef, 75);
    try h.end();
    try h.end();
    try h.open(DiagramClass.conditional_terminal, 78);
    try h.ref(cat.ReferenceId.childRef, 79);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.deinit();
    const ts = d.derived.terminals;
    const objects = d.derived.objects;
    var by_oid: [128]u32 = @splat(none);
    for (ts, 0..) |t, i| by_oid[t.object.at(objects).oid] = @intCast(i);
    try testing.expectEqual(lw.Derived.Terminal.Role.shift_left, ts[by_oid[72]].role);
    try testing.expectEqual(lw.Derived.Terminal.Role.shift_right, ts[by_oid[75]].role);
    try testing.expect(ts[by_oid[72]].pair.unwrap().?.is(by_oid[75]));
    try testing.expect(ts[by_oid[73]].pair.unwrap().?.is(by_oid[74]));
    try testing.expectEqual(lw.Derived.Terminal.Role.loop_condition, ts[by_oid[79]].role);
    try testing.expect(ts[by_oid[79]].flags.inverted);
}

const right_to_left_ref = 0xf7;
const xnode = 0x105;
const in_place_array = 0x14f;
const in_place_node_terminal = 0x163;
const in_place_left = 0x10000;
const in_place_array_bits = 0x800000;

fn objectByOid(objects: []const lw.Derived.Object, oid: u32) u32 {
    for (objects, 0..) |o, i| if (o.oid == oid) return @intCast(i);
    return none;
}

test "a shift register finds the left side its right side names, and each side names its record as its border" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.wire, 3);
    try bare(&h, DiagramClass.terminal_holder, 72);
    try bare(&h, DiagramClass.terminal_holder, 75);
    try h.end();
    try h.open(DiagramClass.for_loop, 70);
    try h.rect(null, 0, 0, 100, 100);
    try h.open(DiagramClass.frame, 71);
    try bare(&h, DiagramClass.terminal_holder, 73);
    try bare(&h, DiagramClass.terminal_holder, 74);
    try h.end();
    try h.open(DiagramClass.right_shift_register, 77);
    try h.ref(cat.ReferenceId.childRef, 74);
    try h.ref(cat.ReferenceId.childRef, 75);
    try h.ref(cat.ReferenceId.childRef, 76);
    try h.open(DiagramClass.left_shift_register, 76);
    try h.ref(cat.ReferenceId.childRef, 72);
    try h.ref(cat.ReferenceId.childRef, 73);
    try h.ref(right_to_left_ref, 77);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.deinit();
    const ts = d.derived.terminals;
    const objects = d.derived.objects;
    const left_outer = terminalByOid(ts, objects, 72);
    const left_inner = terminalByOid(ts, objects, 73);
    try testing.expectEqual(lw.Derived.Terminal.Role.shift_left, ts[left_outer].role);
    try testing.expect(ts[left_outer].pair.unwrap().?.is(terminalByOid(ts, objects, 75)));
    try testing.expect(ts[left_inner].pair.unwrap().?.is(terminalByOid(ts, objects, 74)));
    try testing.expectEqual(76, ts[left_outer].border.unwrap().?.at(objects).oid);
    try testing.expectEqual(77, ts[terminalByOid(ts, objects, 74)].border.unwrap().?.at(objects).oid);
    const fs = d.derived.frames;
    try testing.expectEqual(71, ts[left_inner].frame.at(fs).object.at(objects).oid);
    try testing.expectEqual(2, ts[left_outer].frame.at(fs).object.at(objects).oid);
}

test "a node inside a node's own frame lies in the frame around that node; labels, short texts and range order are kept" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.case_structure, 50);
    try h.rect(null, 0, 0, 100, 100);
    try h.group(cat.ListId.selector_range_list);
    try h.group(0x19);
    try h.number(0x01f, 1, 7);
    try h.number(0x023, 1, 1);
    try h.close(0x19);
    try h.group(0x19);
    try h.number(0x01f, 1, 3);
    try h.number(0x023, 1, 0);
    try h.close(0x19);
    try h.close(cat.ListId.selector_range_list);
    try h.open(DiagramClass.frame, 51);
    try h.open(xnode, 60);
    try h.rect(null, 10, 10, 42, 42);
    try h.open(DiagramClass.frame, 61);
    try h.open(DiagramClass.primitive, 62);
    try h.rect(null, 10, 10, 42, 42);
    try h.end();
    try h.end();
    try h.end();
    try h.open(DiagramClass.signal, 63);
    try h.end();
    try h.end();
    try h.open(DiagramClass.frame, 52);
    try h.open(DiagramClass.primitive, 54);
    try h.rect(null, 10, 10, 42, 42);
    try h.open(DiagramClass.text_label, 56);
    try h.number(short_text_id, 2, 0x6162);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.deinit();
    const ns = d.derived.nodes;
    const ws = d.derived.wires;
    const rs = d.derived.case_ranges;
    const fs = d.derived.frames;
    const objects = d.derived.objects;
    var xnode_row: u32 = none;
    for (ns, 0..) |n, i| {
        if (n.object.at(objects).oid == 60) xnode_row = @intCast(i);
    }
    for (ns) |n| {
        if (n.object.at(objects).oid == 62) {
            try testing.expect(n.frame.is(0));
            try testing.expect(n.inside.unwrap().?.is(xnode_row));
        }
        if (n.object.at(objects).oid == 60) try testing.expect(n.inside == .none);
    }
    try testing.expect(ws[0].frame.is(0));
    try testing.expect(ws[0].inside == .none);
    try testing.expect(fs[fs.len - 1].structure == .none);
    try testing.expectEqual(1, fs[0].ranges.count);
    try testing.expectEqual(3, fs[0].ranges.first.at(rs).low);
    try testing.expectEqual(1, fs[0].ranges.first.at(rs).order);
    try testing.expectEqual(0, fs[1].ranges.first.at(rs).order);
    try testing.expectEqualStrings("ab", d.bytes(objects[objectByOid(objects, 54)].label));
}

fn border(h: *H, oid: u16, flags: u32, anchor: u16) !void {
    try h.open(in_place_array, oid);
    try h.number(obj_flags, 4, flags);
    try h.open(DiagramClass.terminal_holder, oid + 1);
    try h.open(in_place_node_terminal, oid + 2);
    try h.number(obj_flags, 4, in_place_array_bits);
    try h.ref(cat.ReferenceId.childRef, anchor);
    try h.end();
    try h.end();
    try h.open(DiagramClass.terminal_holder, oid + 3);
    try h.open(in_place_node_terminal, oid + 4);
    try h.end();
    try h.end();
    try h.end();
}

test "an in-place element border node stands for the array terminal it works on" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.in_place_element_structure, 80);
    try h.rect(null, 0, 0, 100, 100);
    try bare(&h, DiagramClass.terminal_holder, 81);
    try bare(&h, DiagramClass.terminal_holder, 82);
    try h.open(DiagramClass.frame, 83);
    try border(&h, 90, in_place_left, 81);
    try border(&h, 100, 0, 82);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.deinit();
    const ns = d.derived.nodes;
    const ts = d.derived.terminals;
    const objects = d.derived.objects;
    var borders: u32 = 0;
    for (ns) |n| {
        if (n.kind != .border) continue;
        borders += 1;
        try testing.expectEqual(lw.Derived.Node.BorderKind.array_element, n.border);
        const anchor: u32 = if (n.object.at(objects).oid == 90) 81 else 82;
        try testing.expectEqual(terminalByOid(ts, objects, anchor), n.what.unwrap());
    }
    try testing.expectEqual(2, borders);
    const left = terminalByOid(ts, objects, 81);
    try testing.expectEqual(lw.Derived.Terminal.Role.in_place_array, ts[left].role);
    try testing.expectEqual(92, ts[left].border.unwrap().?.at(objects).oid);
    try testing.expectEqual(92, ts[terminalByOid(ts, objects, 91)].border.unwrap().?.at(objects).oid);
    try testing.expect(ts[left].pair.unwrap().?.is(terminalByOid(ts, objects, 82)));
    const element = terminalByOid(ts, objects, 93);
    try testing.expectEqual(lw.Derived.Terminal.Role.in_place_element, ts[element].role);
    try testing.expectEqual(94, ts[element].border.unwrap().?.at(objects).oid);
    try testing.expect(ts[element].pair.unwrap().?.is(terminalByOid(ts, objects, 103)));
}
