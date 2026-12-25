const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const gpa = testing.allocator;
const cat = internal.catalog.classes;
const typeKey = internal.section.types.keyOf;
const DiagramClass = cat.DiagramClass;
const diagram = @import("../../fixtures/diagram.zig");
const rsrc = @import("../../fixtures/rsrc.zig");
const H = diagram.H;
const obj_flags = diagram.obj_flags;
const primitive_terminal = diagram.primitive_terminal;
const sink = diagram.sink;
const add_id = diagram.add_id;
const image = diagram.image;
const type_desc_index = diagram.type_desc_index;
const terminalByOid = diagram.terminalByOid;

const part_flags = 0x10001;
const signal_cluster = 0x350;

test "a terminal names the member its part carries, and a cluster wire carries the cluster of its source" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.primitive, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.open(DiagramClass.terminal_holder, 11);
    try h.number(type_desc_index, 1, 2);
    try h.open(primitive_terminal, 12);
    try h.number(obj_flags, 4, part_flags);
    try h.number(type_desc_index, 1, 1);
    try h.end();
    try h.end();
    try h.end();
    try h.open(DiagramClass.primitive, 30);
    try h.rect(null, 0, 100, 32, 132);
    try h.open(DiagramClass.terminal_holder, 31);
    try h.number(obj_flags, 4, sink);
    try h.end();
    try h.end();
    try h.open(DiagramClass.signal, 20);
    try h.ref(cat.ReferenceId.childRef, 31);
    try h.ref(cat.ReferenceId.childRef, 11);
    try h.number(cat.AttributeId.lastSignalKind, 2, signal_cluster);
    try h.end();
    try h.end();
    try h.end();
    const vctp = [_]u8{ 0, 0, 0, 2 } ++
        [_]u8{ 0, 7, 0x40, 0x0a, 0x00, 1, 'x' } ++
        [_]u8{ 0, 12, 0x40, 0x50, 0, 1, 0, 0, 2, 'p', 't', 0 } ++
        [_]u8{ 0, 2, 0, 0, 0, 1 };
    const dthp = [_]u8{ 0, 2, 0, 1 };
    const body = try rsrc.heapBody(h.b.items);
    defer gpa.free(body);
    const bytes = try (rsrc.Image{ .sections = &.{
        .{ .tag = "VCTP", .payload = &vctp },
        .{ .tag = "DTHP", .payload = &dthp },
        .{ .tag = "BDHb", .payload = body },
    } }).build();
    defer gpa.free(bytes);
    const d = try rsrc.parseBytes(bytes);
    defer d.deinit();
    const ts = d.derived.terminals;
    const ws = d.derived.wires;
    const objects = d.derived.objects;
    const types = d.stored.types;
    const t = terminalByOid(ts, objects, 11);
    try testing.expectEqual(lw.Derived.Object.Flags{ .indicator = true, .concatenate = true }, ts[t].part_flags);
    try testing.expectEqualStrings("x", d.bytes(ts[t].name));
    try testing.expectEqual(1, ws.len);
    try testing.expectEqual(3, ws[0].type_depth);
    try testing.expectEqual(0, ws[0].dimensions);
    try testing.expectEqual(ws[0].ends.nth(1), ws[0].source.unwrap());
    try testing.expectEqual(0x50, @backingInt(ws[0].type.unwrap().?.at(types).code));
    try testing.expectEqualStrings("pt", d.bytes(ws[0].type.unwrap().?.at(types).label));
}

test "a cluster wire whose ends carry different clusters says its ends disagree and gives each end its own cluster" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.primitive, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.open(DiagramClass.terminal_holder, 11);
    try h.number(type_desc_index, 1, 2);
    try h.end();
    try h.end();
    try h.open(DiagramClass.primitive, 30);
    try h.rect(null, 0, 100, 32, 132);
    try h.open(DiagramClass.terminal_holder, 31);
    try h.number(obj_flags, 4, sink);
    try h.number(type_desc_index, 1, 3);
    try h.end();
    try h.end();
    try h.open(DiagramClass.signal, 20);
    try h.ref(cat.ReferenceId.childRef, 11);
    try h.ref(cat.ReferenceId.childRef, 31);
    try h.number(cat.AttributeId.lastSignalKind, 2, signal_cluster);
    try h.end();
    try h.end();
    try h.end();
    const vctp = [_]u8{ 0, 0, 0, 3 } ++
        [_]u8{ 0, 7, 0x40, 0x0a, 0x00, 1, 'x' } ++
        [_]u8{ 0, 12, 0x40, 0x50, 0, 1, 0, 0, 2, 'p', 't', 0 } ++
        [_]u8{ 0, 14, 0x40, 0x50, 0, 2, 0, 0, 0, 0, 2, 'q', 't', 0 } ++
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
    const d = try rsrc.parseBytes(bytes);
    defer d.deinit();
    const ws = d.derived.wires;
    const types = d.stored.types;
    const es = d.derived.wire_ends;
    try testing.expect(ws[0].flags.ends_disagree);
    try testing.expectEqualStrings("pt", d.bytes(ws[0].type.unwrap().?.at(types).label));
    try testing.expectEqualStrings("pt", d.bytes(es[0].type.unwrap().?.at(types).label));
    try testing.expectEqualStrings("qt", d.bytes(es[1].type.unwrap().?.at(types).label));
}

const path_evidence = 0xa4;

test "a net no type row speaks for carries the kind of data of the terminal that drives it" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.primitive, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.number(cat.AttributeId.primResID, 2, add_id);
    try h.open(DiagramClass.terminal_holder, 13);
    try h.number(obj_flags, 4, 0);
    try h.ref(cat.ReferenceId.dcoRef, 14);
    try h.opcode(path_evidence, "p");
    try h.open(primitive_terminal, 14);
    try h.rect(cat.AttributeId.termBounds, 2, 24, 10, 32);
    try h.ref(cat.ReferenceId.childRef, 13);
    try h.end();
    try h.end();
    try h.end();
    try h.open(DiagramClass.primitive, 30);
    try h.rect(null, 0, 100, 32, 132);
    try h.holder(31, 32, sink, 2, 0);
    try h.end();
    try h.open(DiagramClass.signal, 20);
    try h.ref(cat.ReferenceId.childRef, 13);
    try h.ref(cat.ReferenceId.childRef, 31);
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.deinit();
    const ws = d.derived.wires;
    try testing.expect(ws[0].net_type == .none);
    try testing.expectEqual(typeKey(.path), ws[0].net_carries);
}

const string_to_byte_array = 1608;

test "the output of a built-in function the catalog knows carries what the catalog says when nothing in the file does" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.primitive, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.number(cat.AttributeId.primResID, 2, string_to_byte_array);
    try h.holder(13, 14, 0, 2, 24);
    try h.end();
    try h.open(DiagramClass.primitive, 30);
    try h.rect(null, 0, 100, 32, 132);
    try h.holder(31, 32, sink, 2, 0);
    try h.end();
    try h.open(DiagramClass.signal, 20);
    try h.ref(cat.ReferenceId.childRef, 13);
    try h.ref(cat.ReferenceId.childRef, 31);
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.deinit();
    const os = d.derived.objects;
    for (os) |o| {
        if (o.oid != 13) continue;
        try testing.expectEqual(typeKey(.u8), o.carries);
        try testing.expectEqual(lw.Derived.Object.CarriesBasis.catalog, o.carries_basis);
    }
    const ws = d.derived.wires;
    try testing.expect(ws[0].net_type == .none);
    try testing.expectEqual(typeKey(.u8), ws[0].net_carries);
}
