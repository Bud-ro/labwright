const std = @import("std");
const testing = std.testing;
const rows = @import("rows.zig");
const abi = @import("abi.zig");
const tests = @import("tests.zig");
const graph = @import("graph.zig");
const nodes = @import("nodes.zig");
const wires = @import("wires.zig");
const structures = @import("structures.zig");
const constants = @import("constants.zig");
const heap = @import("heap.zig");
const draw = @import("draw.zig");
const route = @import("route.zig");
const type_codes = @import("types.zig").Code;
const texts_file = @import("texts.zig");
const Doc = @import("doc.zig").Doc;
const Table = rows.Table;
const gpa = testing.allocator;
const class = graph.class;
const none = rows.none;

const object_id = 0x01;
const close_lead = 0x08;
const open_lead = 0x10;
const reference_lead = 0x14;
const counted_lead = 0xc4;
const number_tag = 0xfe;
const oid_tag = 0xfd;
const bounds_opcode = 0x2d;
const page_shift = 8;
const nibble_shift = 4;
const attribute_low = 4;
const group_item = [_]u8{ 0x01, number_tag, 0x00, 0x00 };

const H = struct {
    b: std.ArrayList(u8) = .empty,

    fn deinit(h: *H) void {
        h.b.deinit(gpa);
    }

    fn put(h: *H, bytes: []const u8) !void {
        try h.b.appendSlice(gpa, bytes);
    }

    fn open(h: *H, code: u16, oid: u16) !void {
        try h.put(&.{ open_lead, object_id, 0x02, number_tag, @truncate(code >> 8), @truncate(code), oid_tag, @truncate(oid >> 8), @truncate(oid) });
    }

    fn close(h: *H, id_byte: u8) !void {
        try h.put(&.{ close_lead, id_byte });
    }

    fn end(h: *H) !void {
        try h.close(object_id);
    }

    fn group(h: *H, id_byte: u8) !void {
        try h.put(&.{ open_lead, id_byte });
        try h.put(&group_item);
    }

    fn number(h: *H, id: u16, width: u8, value: u32) !void {
        const nibble: u8 = width * 2;
        try h.put(&.{ nibble << nibble_shift | (attribute_low + @as(u8, @truncate(id >> page_shift))), @truncate(id) });
        var k = width;
        while (k > 0) {
            k -= 1;
            try h.b.append(gpa, @truncate(value >> @intCast(8 * k)));
        }
    }

    fn counted(h: *H, id: u16, payload: []const u8) !void {
        try h.put(&.{ counted_lead + @as(u8, @truncate(id >> page_shift)), @truncate(id) });
        if (payload.len <= heap.LengthWidth.max_byte) {
            try h.put(&.{@intCast(payload.len)});
        } else {
            var len: [2]u8 = undefined;
            std.mem.writeInt(u16, &len, @intCast(payload.len), .big);
            try h.put(&.{heap.LengthWidth.half_marker});
            try h.put(&len);
        }
        try h.put(payload);
    }

    fn opcode(h: *H, op: u8, payload: []const u8) !void {
        try h.put(&.{ counted_lead, op, @intCast(payload.len) });
        try h.put(payload);
    }

    fn rect(h: *H, id: ?u16, top: i16, left: i16, bottom: i16, right: i16) !void {
        var p: [8]u8 = undefined;
        std.mem.writeInt(i16, p[0..2], top, .big);
        std.mem.writeInt(i16, p[2..4], left, .big);
        std.mem.writeInt(i16, p[4..6], bottom, .big);
        std.mem.writeInt(i16, p[6..8], right, .big);
        if (id) |x| try h.counted(x, &p) else try h.opcode(bounds_opcode, &p);
    }

    fn ref(h: *H, id: u16, oid: u16) !void {
        try h.put(&.{ reference_lead + @as(u8, @truncate(id >> page_shift)), @truncate(id), 0x01, oid_tag, @truncate(oid >> 8), @truncate(oid) });
    }

    fn holder(h: *H, oid: u16, terminal: u16, flags: u32, top: i16, left: i16) !void {
        try h.open(class.terminal_holder, oid);
        try h.number(obj_flags, 4, flags);
        try h.ref(graph.ref_kind.dco, terminal);
        try h.open(primitive_terminal, terminal);
        try h.rect(graph.attr.term_bounds, top, left, top + 8, left + 8);
        try h.ref(graph.ref_kind.child, oid);
        try h.end();
        try h.end();
    }
};

const obj_flags = 0x0cb;
const primitive_terminal = 0x30;
const sink = 0x8000;
const add_id = 1050;
const signal_dbl = 0x10a;
const route_right = 0x08;

fn rowsOf(comptime T: type, d: *const Doc, t: Table) []const T {
    var n: u32 = 0;
    const p = abi.lw_rows(d, t.id(), &n) orelse return &.{};
    const base: [*]const T = @ptrCast(@alignCast(p));
    return base[0..n];
}

fn image(bd: []const u8, fp: ?[]const u8) !*Doc {
    const body = try tests.heapBody(bd);
    defer gpa.free(body);
    var sections: [2]tests.Section = undefined;
    sections[0] = .{ .tag = "BDHb", .payload = body };
    var n: usize = 1;
    var panel: ?[]u8 = null;
    defer if (panel) |p| gpa.free(p);
    if (fp) |f| {
        panel = try tests.heapBody(f);
        sections[1] = .{ .tag = "FPHb", .payload = panel.? };
        n = 2;
    }
    const bytes = try (tests.Image{ .sections = sections[0..n] }).build();
    defer gpa.free(bytes);
    return tests.parseBytes(bytes);
}

fn twoPrimitives(h: *H) !void {
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.primitive, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.number(graph.attr.prim_res_id, 2, add_id);
    try h.holder(11, 12, sink, 2, 0);
    try h.holder(13, 14, 0, 2, 24);
    try h.end();
    try h.open(class.primitive, 30);
    try h.rect(null, 0, 100, 32, 132);
    try h.holder(31, 32, sink, 2, 0);
    try h.end();
    try h.open(class.signal, 20);
    try h.ref(graph.ref_kind.child, 13);
    try h.ref(graph.ref_kind.child, 31);
    try h.number(graph.attr.last_signal_kind, 2, signal_dbl);
    try h.counted(graph.attr.wire_table, &.{ 2, route_right });
    try h.end();
}

test "nodes hold their terminals in holder order, with direction, attach point and wire" {
    var h: H = .{};
    defer h.deinit();
    try twoPrimitives(&h);
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ns = rowsOf(rows.Node, d, .node);
    const ts = rowsOf(rows.Terminal, d, .terminal);
    const objects = rowsOf(rows.Object, d, .object);
    try testing.expectEqual(2, ns.len);
    try testing.expectEqual(@backingInt(nodes.Kind.primitive), ns[0].kind);
    try testing.expectEqual(add_id, ns[0].what);
    const fs = rowsOf(rows.Frame, d, .frame);
    try testing.expectEqual(1, fs.len);
    try testing.expectEqual(none, fs[0].structure);
    try testing.expectEqual(2, objects[fs[0].object].oid);
    try testing.expectEqual(0, ns[0].frame);
    try testing.expectEqual(none, ns[0].inside);
    try testing.expectEqual(0, ts[0].frame);
    try testing.expectEqual(2, ns[0].terminals_count);
    try testing.expectEqual(none, ns[1].what);
    try testing.expectEqual(3, ts.len);
    try testing.expectEqual(11, objects[ts[0].object].oid);
    try testing.expectEqual(@backingInt(nodes.Direction.sink), ts[0].direction);
    try testing.expectEqual(@backingInt(nodes.Direction.source), ts[1].direction);
    try testing.expectEqual(1, ts[1].index);
    try testing.expectEqual(14, objects[ts[1].stands_for].oid);
    try testing.expect(ts[1].flags & nodes.Flags.has_attach != 0);
    try testing.expectEqual([2]i32{ 28, 6 }, ts[1].attach);
    try testing.expectEqual([4]i32{ 24, 2, 32, 10 }, ts[1].rect);
    try testing.expectEqual([2]i32{ 104, 6 }, ts[2].attach);
    try testing.expectEqual(0, ts[1].wire);
    try testing.expectEqual(none, ts[0].wire);
}

test "a wire has its ends in record order, its source by the sink rule and its route placed as segments" {
    var h: H = .{};
    defer h.deinit();
    try twoPrimitives(&h);
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ws = rowsOf(rows.Wire, d, .wire);
    const es = rowsOf(rows.WireEnd, d, .wire_end);
    const ss = rowsOf(rows.WireSegment, d, .wire_segment);
    try testing.expectEqual(1, ws.len);
    try testing.expectEqual(0x0a, ws[0].type_code);
    try testing.expectEqual(0, ws[0].dimensions);
    try testing.expectEqual(@backingInt(wires.Fidelity.closed), ws[0].fidelity);
    try testing.expectEqual(2, ws[0].ends_count);
    try testing.expectEqual(13, es[0].oid);
    try testing.expectEqual(31, es[1].oid);
    try testing.expectEqual(1, es[0].terminal);
    try testing.expectEqual(ws[0].ends_first, ws[0].source);
    try testing.expectEqual(ws[0].type, es[0].type);
    try testing.expectEqual(ws[0].type, es[1].type);
    try testing.expectEqual(wires.EndHas.anchor | wires.EndHas.meets, es[0].has);
    try testing.expectEqual([4]i32{ 0, 0, 32, 32 }, es[0].anchor);
    try testing.expectEqual([4]i32{ 24, 2, 32, 10 }, es[0].meets);
    try testing.expectEqual([4]i32{ 100, 0, 132, 32 }, es[1].anchor);
    try testing.expectEqual(1, ss.len);
    try testing.expectEqual([2]i32{ 16, 6 }, ss[0].from);
    try testing.expectEqual([2]i32{ 104, 6 }, ss[0].to);
}

test "a branching route forks at its junctions" {
    var t: route.Branch = .{ .point_count = 0, .modes = &.{} };
    const table = [_]u8{ 4, 0, 0x08, 0x05, 0x03, 10, 5, 7 };
    try testing.expect(route.decodeBranch(&table, &t));
    var tree: route.Tree = .{};
    route.walkBranch(&t, .{ .x = 0, .y = 0 }, &tree);
    try testing.expectEqual(2, tree.runs);
    try testing.expectEqual(1, tree.n_junctions);
    try testing.expectEqual(route.Point{ .x = 10, .y = 0 }, tree.junctions[0]);
    try testing.expectEqual(route.Point{ .x = 10, .y = 5 }, tree.leaf(0));
    try testing.expectEqual(route.Point{ .x = 17, .y = 0 }, tree.leaf(1));
    try testing.expect(!route.decodeBranch(&.{ 3, 0, 0x08, 0x04, 1, 1 }, &t));
}

test "a route solved backwards from its tail tries every candidate origin of every run, up to the bound a byte point count sets" {
    const pairs = (route.max_point_count - 2) / 2;
    var modes: [1 + 2 * pairs]u8 = undefined;
    modes[0] = route_right;
    for (0..pairs) |k| {
        modes[1 + 2 * k] = @backingInt(route.Junction.down_right);
        modes[2 + 2 * k] = route.pop_code;
    }
    var r: route.Branch = .{ .point_count = modes.len + 1, .modes = &modes, .n_lengths = modes.len };
    for (0..modes.len) |k| r.lengths[k] = @intCast(k + 1);
    var tree: route.Tree = .{};
    route.walkBranch(&r, .{ .x = 0, .y = 0 }, &tree);
    try testing.expectEqual(1 + pairs, tree.runs);
    try testing.expect(tree.runs * wires.end_candidates > 256);
    var ends: wires.Ends = .{ .n = tree.runs + 1 };
    for (0..ends.n) |i| {
        ends.point[i] = null;
        ends.alt[i] = null;
        ends.strip[i] = null;
        ends.anchor[i] = null;
    }
    ends.strip[1] = .{ .x = 0, .y = 0 };
    ends.point[1] = .{ .x = 1 << 16, .y = 0 };
    ends.alt[1] = .{ .x = 2 << 16, .y = 0 };
    const last = tree.leaf(tree.runs - 1);
    const origin: route.Point = .{ .x = ends.alt[1].?.x - last.x, .y = ends.alt[1].?.y - last.y };
    ends.anchor[0] = .{ .left = origin.x, .top = origin.y, .right = origin.x + 1, .bottom = origin.y + 1 };
    try testing.expectEqual(wires.Fidelity.walked, wires.reverseSolved(&r, &ends, &tree));
    try testing.expectEqual(origin, tree.points[0]);
    var tried: wires.Tried = .{};
    for (0..wires.max_tried) |k| try testing.expect(tried.add(.{ .x = @intCast(k), .y = 0 }));
    try testing.expect(!tried.add(.{ .x = -1, .y = 0 }));
    try testing.expect(tried.has(.{ .x = 0, .y = 0 }));
}

test "frames overlap when their common area exceeds a fifth of the smaller, by exact integers at any coordinates" {
    const ten: draw.Box = .{ .count = 1, .l = 0, .t = 0, .r = 10, .b = 10 };
    try testing.expect(!draw.overlaps(ten, .{ .count = 1, .l = 8, .t = 0, .r = 18, .b = 10 }));
    try testing.expect(draw.overlaps(ten, .{ .count = 1, .l = 7, .t = 3, .r = 17, .b = 10 }));
    const huge: draw.Box = .{ .count = 1, .l = -(1 << 30), .t = -(1 << 30), .r = 1 << 30, .b = 1 << 30 };
    try testing.expect(draw.overlaps(huge, huge));
    const west: draw.Box = .{ .count = 1, .l = -(1 << 30), .t = -(1 << 30), .r = 0, .b = 1 << 30 };
    try testing.expect(!draw.overlaps(west, .{ .count = 1, .l = -1, .t = -(1 << 30), .r = 1 << 30, .b = 1 << 30 }));
}

test "a two-endpoint route walks its bends and closes on the far end" {
    var t: route.Two = .{ .point_count = 0, .direction = null };
    try testing.expect(route.decodeTwo(&.{ 4, route_right, 0, 1, 20, 0xff, 0x00, 0x05 }, &t));
    try testing.expectEqual(2, t.n_lengths);
    var b: route.Bends = .{ .direction = .right, .closing_horizontal = false, .closing_sign = 0 };
    try testing.expect(route.closed(&t, .{ .x = 0, .y = 0 }, .{ .x = 10, .y = 5 }, &b));
    try testing.expectEqualSlices(route.Point, &.{ .{ .x = 0, .y = 0 }, .{ .x = 20, .y = 0 }, .{ .x = 20, .y = 5 }, .{ .x = 10, .y = 5 } }, b.slice());
    try testing.expect(!route.closed(&t, .{ .x = 0, .y = 0 }, .{ .x = 30, .y = 5 }, &b));
    try testing.expectEqual(null, wires.arrayDims(0x237));
    try testing.expectEqual(2, wires.arrayDims(0x30a));
}

test "a route walked back from its tail slides its head onto the terminal a sub-VI call's pane gives it" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.sub_vi_call, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.open(class.terminal_holder, 11);
    try h.open(sub_vi_pane_part, 12);
    try h.rect(graph.attr.term_bounds, 8, 24, 16, 32);
    try h.end();
    try h.end();
    try h.end();
    try h.open(class.panel_terminal, 30);
    try h.rect(null, 60, 100, 76, 132);
    try h.end();
    try h.open(class.signal, 20);
    try h.ref(graph.ref_kind.child, 11);
    try h.ref(graph.ref_kind.child, 30);
    try h.number(graph.attr.last_signal_kind, 2, signal_dbl);
    try h.counted(graph.attr.wire_table, &.{ 4, route_right, 0, 0, 10, 56 });
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ws = rowsOf(rows.Wire, d, .wire);
    const ss = rowsOf(rows.WireSegment, d, .wire_segment);
    try testing.expectEqual(@backingInt(wires.Fidelity.walked), ws[0].fidelity);
    try testing.expectEqual(3, ws[0].segments_count);
    try testing.expectEqual([2]i32{ 28, 12 }, ss[ws[0].segments_first].from);
    try testing.expectEqual([2]i32{ 38, 12 }, ss[ws[0].segments_first].to);
    try testing.expectEqual([2]i32{ 116, 68 }, ss[ws[0].segments_first + 2].to);
}

const sub_vi_pane_part = 0x33;

test "a route from a constant closes on a primitive's terminal whose closing coordinate alone is measured, at the face of its icon" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.terminal_holder, 60);
    try h.open(class.constant, 61);
    try h.open(class.numeric, 62);
    try h.rect(null, 2, 0, 18, 32);
    try h.end();
    try h.end();
    try h.end();
    try h.open(class.primitive, 10);
    try h.rect(null, 0, 100, 32, 132);
    try h.number(graph.attr.prim_res_id, 2, partly_measured_id);
    for ([_]u16{ 11, 13, 15 }, [_]i16{ 0, 8, 24 }) |oid, left| {
        try h.open(class.terminal_holder, oid);
        try h.open(primitive_terminal, oid + 1);
        try h.rect(graph.attr.term_bounds, 2, left, 10, left + 8);
        try h.end();
        try h.end();
    }
    try h.end();
    try h.open(class.signal, 20);
    try h.ref(graph.ref_kind.child, 60);
    try h.ref(graph.ref_kind.child, 13);
    try h.number(graph.attr.last_signal_kind, 2, signal_dbl);
    try h.counted(graph.attr.wire_table, &.{ 2, route_right });
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ws = rowsOf(rows.Wire, d, .wire);
    try testing.expectEqual(@backingInt(wires.Fidelity.closed), ws[0].fidelity);
    try testing.expectEqual(1, ws[0].segments_count);
    const ss = rowsOf(rows.WireSegment, d, .wire_segment);
    try testing.expectEqual([2]i32{ 16, 10 }, ss[ws[0].segments_first].from);
    try testing.expectEqual([2]i32{ 100, 10 }, ss[ws[0].segments_first].to);
}

const partly_measured_id = 1044;

fn caseStructure(h: *H) !void {
    try h.open(class.case_structure, 50);
    try h.rect(null, 0, 0, 100, 100);
    try h.number(graph.attr.d_idx, 1, 1);
    try h.number(graph.attr.select_default_case, 1, structures.no_default_frame);
    try h.group(graph.group.selector_ranges);
    try h.group(0x19);
    try h.number(0x023, 1, 0);
    try h.close(0x19);
    try h.group(0x19);
    try h.number(0x01f, 1, 0xff);
    try h.number(0x020, 1, 5);
    try h.number(0x021, 1, 1);
    try h.number(0x022, 1, 1);
    try h.number(0x023, 1, 1);
    try h.close(0x19);
    try h.close(graph.group.selector_ranges);
    try h.open(class.frame, 51);
    try h.open(class.primitive, 53);
    try h.rect(null, 10, 10, 42, 42);
    try h.end();
    try h.end();
    try h.open(class.frame, 52);
    try h.open(class.primitive, 54);
    try h.rect(null, 10, 10, 42, 42);
    try h.end();
    try h.end();
    try h.end();
}

test "a case structure has its frames, the frame shown, no default and its selector ranges" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try caseStructure(&h);
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ss = rowsOf(rows.Structure, d, .structure);
    const fs = rowsOf(rows.Frame, d, .frame);
    const rs = rowsOf(rows.CaseRange, d, .case_range);
    const ns = rowsOf(rows.Node, d, .node);
    try testing.expectEqual(1, ss.len);
    try testing.expectEqual(@backingInt(structures.Kind.case), ss[0].kind);
    try testing.expectEqual(2, ss[0].frames_count);
    try testing.expectEqual(1, ss[0].shown);
    try testing.expectEqual(none, ss[0].default_frame);
    try testing.expectEqual(2, rs.len);
    try testing.expectEqual(1, fs[0].ranges_count);
    try testing.expectEqual(@backingInt(structures.Bound.single), rs[0].low_bound);
    try testing.expectEqual(-1, rs[1].low);
    try testing.expectEqual(5, rs[1].high);
    try testing.expectEqual(@backingInt(structures.Bound.inclusive), rs[1].high_bound);
    try testing.expectEqual(1, fs[1].index);
    try testing.expectEqual(@backingInt(nodes.Kind.structure), ns[0].kind);
    try testing.expectEqual(0, ns[0].what);
    try testing.expectEqual(1, ns[2].frame);
}

test "what a viewer shows leaves out the frames a structure hides, shallowest first" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try caseStructure(&h);
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ds = rowsOf(rows.Draw, d, .draw);
    const objects = rowsOf(rows.Object, d, .object);
    var oids: [8]u32 = undefined;
    for (ds, 0..) |x, i| oids[i] = objects[x.object].oid;
    try testing.expectEqualSlices(u32, &.{ 50, 54 }, oids[0..ds.len]);
    try testing.expectEqual(0, ds[0].flags & draw.Flags.disabled);
}

test "a constant without a type is undecoded" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.wire, 40);
    try h.open(class.terminal_holder, 41);
    try h.open(class.constant, 42);
    try h.number(graph.attr.const_value, 2, 5);
    try h.open(class.numeric, 43);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ks = rowsOf(rows.Constant, d, .constant);
    const ns = rowsOf(rows.Node, d, .node);
    const ts = rowsOf(rows.Terminal, d, .terminal);
    try testing.expectEqual(1, ks.len);
    try testing.expectEqual(@backingInt(constants.Kind.undecoded), ks[0].kind);
    try testing.expectEqual(0, ks[0].by_type);
    try testing.expectEqual(0, ks[0].integer);
    try testing.expectEqual(@backingInt(nodes.Kind.constant), ns[0].kind);
    try testing.expectEqual(0, ns[0].what);
    try testing.expectEqual(1, ts.len);
}

test "an array constant's display starts at the element value of its array's index group" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.wire, 40);
    try h.open(class.terminal_holder, 41);
    try h.open(class.constant, 42);
    try h.number(graph.attr.const_value, 2, 5);
    try h.open(class.array, 43);
    try h.number(graph.attr.array_element_value, 1, 4);
    try h.group(graph.group.array_index);
    try h.number(graph.attr.array_element_value, 2, shown_index);
    try h.close(graph.group.array_index);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ks = rowsOf(rows.Constant, d, .constant);
    try testing.expectEqual(1, ks.len);
    try testing.expectEqual(shown_index, ks[0].first_shown);
}

const shown_index = 7;

test "a control has its display, range and indicator bit, and the diagram node that stands for it" {
    var bd: H = .{};
    defer bd.deinit();
    try bd.open(class.root, 1);
    try bd.open(class.frame, 2);
    try bd.open(class.panel_terminal, 60);
    try bd.rect(null, 0, 0, 16, 32);
    try bd.ref(graph.ref_kind.dco, 100);
    try bd.end();
    try bd.end();
    try bd.end();
    var fp: H = .{};
    defer fp.deinit();
    try fp.open(graph.panel_class.dco, 100);
    try fp.number(obj_flags, 1, graph.flag.indicator);
    try fp.open(graph.panel_class.numeric, 101);
    var buf: [8]u8 = undefined;
    std.mem.writeInt(u64, &buf, @bitCast(@as(f64, -2.5)), .big);
    try fp.counted(graph.attr.std_num_min, &buf);
    std.mem.writeInt(u64, &buf, @bitCast(@as(f64, 10)), .big);
    try fp.counted(graph.attr.std_num_max, &buf);
    try fp.end();
    try fp.end();
    const d = try image(bd.b.items, fp.b.items);
    defer d.release();
    const cs = rowsOf(rows.Control, d, .control);
    const ns = rowsOf(rows.Node, d, .node);
    const objects = rowsOf(rows.Object, d, .object);
    try testing.expectEqual(1, cs.len);
    try testing.expectEqual(101, objects[cs[0].display].oid);
    try testing.expectEqual(1, cs[0].indicator);
    try testing.expectEqual(3, cs[0].range);
    try testing.expectEqual(-2.5, cs[0].minimum);
    try testing.expectEqual(10, cs[0].maximum);
    try testing.expectEqual(none, cs[0].pane_terminal);
    try testing.expectEqual(0, cs[0].diagram_terminal);
    try testing.expectEqual(@backingInt(nodes.Kind.panel_terminal), ns[0].kind);
    try testing.expectEqual(0, ns[0].what);
}

test "the primitive catalogues are read with no document" {
    var n: u32 = 0;
    const ps: [*]const rows.Primitive = @ptrCast(@alignCast(abi.lw_rows(null, Table.primitive.id(), &n).?));
    var found = false;
    for (ps[0..n]) |p| {
        if (p.id == add_id) found = std.mem.eql(u8, abi.catalogueText(p.name), "Add");
    }
    try testing.expect(found);
    try testing.expectEqual(add_id, ps[abi.lw_find(null, Table.primitive.id(), add_id)].id);
    const ts: [*]const rows.PrimitiveTerminal = @ptrCast(@alignCast(abi.lw_rows(null, Table.primitive_terminal.id(), &n).?));
    try testing.expect(n > 0);
    var classes: u32 = 0;
    for (ts[0..n]) |t| {
        if (t.by_class == 1) classes += 1 else try testing.expect(abi.lw_find(null, Table.primitive.id(), t.id) != none);
    }
    try testing.expect(classes > 0);
}

fn bare(h: *H, code: u16, oid: u16) !void {
    try h.open(code, oid);
    try h.end();
}

test "a shift register pairs its sides, and a loop condition without the stop bit is inverted" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.wire, 3);
    try bare(&h, class.terminal_holder, 72);
    try bare(&h, class.terminal_holder, 75);
    try h.end();
    try h.open(class.for_loop, 70);
    try h.rect(null, 0, 0, 100, 100);
    try h.open(class.frame, 71);
    try bare(&h, class.terminal_holder, 73);
    try bare(&h, class.terminal_holder, 74);
    try bare(&h, class.terminal_holder, 79);
    try h.end();
    try h.open(class.left_shift_register, 76);
    try h.ref(graph.ref_kind.child, 72);
    try h.ref(graph.ref_kind.child, 73);
    try h.open(class.right_shift_register, 77);
    try h.ref(graph.ref_kind.child, 74);
    try h.ref(graph.ref_kind.child, 75);
    try h.end();
    try h.end();
    try h.open(class.conditional, 78);
    try h.ref(graph.ref_kind.child, 79);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ts = rowsOf(rows.Terminal, d, .terminal);
    const objects = rowsOf(rows.Object, d, .object);
    var by_oid: [128]u32 = @splat(none);
    for (ts, 0..) |t, i| by_oid[objects[t.object].oid] = @intCast(i);
    try testing.expectEqual(@backingInt(nodes.Role.shift_left), ts[by_oid[72]].role);
    try testing.expectEqual(@backingInt(nodes.Role.shift_right), ts[by_oid[75]].role);
    try testing.expectEqual(by_oid[75], ts[by_oid[72]].pair);
    try testing.expectEqual(by_oid[74], ts[by_oid[73]].pair);
    try testing.expectEqual(@backingInt(nodes.Role.loop_condition), ts[by_oid[79]].role);
    try testing.expect(ts[by_oid[79]].flags & nodes.Flags.inverted != 0);
}

const right_to_left_ref = 0xf7;
const xnode = 0x105;
const in_place_array_node = 0x14f;
const in_place_node_terminal = 0x163;
const in_place_left = 0x10000;
const in_place_array_bits = 0x800000;
const type_desc_index = 0x13a;
const part_flags = 0x10001;
const signal_cluster = 0x350;

fn terminalByOid(ts: []const rows.Terminal, objects: []const rows.Object, oid: u32) u32 {
    for (ts, 0..) |t, i| if (objects[t.object].oid == oid) return @intCast(i);
    return none;
}

fn objectByOid(objects: []const rows.Object, oid: u32) u32 {
    for (objects, 0..) |o, i| if (o.oid == oid) return @intCast(i);
    return none;
}

test "a shift register finds the left side its right side names, and each side names its record as its border" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.wire, 3);
    try bare(&h, class.terminal_holder, 72);
    try bare(&h, class.terminal_holder, 75);
    try h.end();
    try h.open(class.for_loop, 70);
    try h.rect(null, 0, 0, 100, 100);
    try h.open(class.frame, 71);
    try bare(&h, class.terminal_holder, 73);
    try bare(&h, class.terminal_holder, 74);
    try h.end();
    try h.open(class.right_shift_register, 77);
    try h.ref(graph.ref_kind.child, 74);
    try h.ref(graph.ref_kind.child, 75);
    try h.ref(graph.ref_kind.child, 76);
    try h.open(class.left_shift_register, 76);
    try h.ref(graph.ref_kind.child, 72);
    try h.ref(graph.ref_kind.child, 73);
    try h.ref(right_to_left_ref, 77);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ts = rowsOf(rows.Terminal, d, .terminal);
    const objects = rowsOf(rows.Object, d, .object);
    const left_outer = terminalByOid(ts, objects, 72);
    const left_inner = terminalByOid(ts, objects, 73);
    try testing.expectEqual(@backingInt(nodes.Role.shift_left), ts[left_outer].role);
    try testing.expectEqual(terminalByOid(ts, objects, 75), ts[left_outer].pair);
    try testing.expectEqual(terminalByOid(ts, objects, 74), ts[left_inner].pair);
    try testing.expectEqual(76, objects[ts[left_outer].border].oid);
    try testing.expectEqual(77, objects[ts[terminalByOid(ts, objects, 74)].border].oid);
    const fs = rowsOf(rows.Frame, d, .frame);
    try testing.expectEqual(71, objects[fs[ts[left_inner].frame].object].oid);
    try testing.expectEqual(2, objects[fs[ts[left_outer].frame].object].oid);
}

test "a node inside a node's own frame lies in the frame around that node; labels, short texts and range order are kept" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.case_structure, 50);
    try h.rect(null, 0, 0, 100, 100);
    try h.group(graph.group.selector_ranges);
    try h.group(0x19);
    try h.number(0x01f, 1, 7);
    try h.number(0x023, 1, 1);
    try h.close(0x19);
    try h.group(0x19);
    try h.number(0x01f, 1, 3);
    try h.number(0x023, 1, 0);
    try h.close(0x19);
    try h.close(graph.group.selector_ranges);
    try h.open(class.frame, 51);
    try h.open(xnode, 60);
    try h.rect(null, 10, 10, 42, 42);
    try h.open(class.frame, 61);
    try h.open(class.primitive, 62);
    try h.rect(null, 10, 10, 42, 42);
    try h.end();
    try h.end();
    try h.end();
    try h.open(class.signal, 63);
    try h.end();
    try h.end();
    try h.open(class.frame, 52);
    try h.open(class.primitive, 54);
    try h.rect(null, 10, 10, 42, 42);
    try h.open(class.text_label, 56);
    try h.number(short_text_id, 2, 0x6162);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ns = rowsOf(rows.Node, d, .node);
    const ws = rowsOf(rows.Wire, d, .wire);
    const rs = rowsOf(rows.CaseRange, d, .case_range);
    const fs = rowsOf(rows.Frame, d, .frame);
    const objects = rowsOf(rows.Object, d, .object);
    var xnode_row: u32 = none;
    for (ns, 0..) |n, i| {
        if (objects[n.object].oid == 60) xnode_row = @intCast(i);
    }
    for (ns) |n| {
        if (objects[n.object].oid == 62) {
            try testing.expectEqual(0, n.frame);
            try testing.expectEqual(xnode_row, n.inside);
        }
        if (objects[n.object].oid == 60) try testing.expectEqual(none, n.inside);
    }
    try testing.expectEqual(0, ws[0].frame);
    try testing.expectEqual(none, ws[0].inside);
    try testing.expectEqual(none, fs[fs.len - 1].structure);
    try testing.expectEqual(1, fs[0].ranges_count);
    try testing.expectEqual(3, rs[fs[0].ranges_first].low);
    try testing.expectEqual(1, rs[fs[0].ranges_first].order);
    try testing.expectEqual(0, rs[fs[1].ranges_first].order);
    try testing.expectEqualStrings("ab", d.bytesOf(objects[objectByOid(objects, 54)].label));
}

const short_text_id = 0x022;

test "a case structure shows the text of its selector label" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.case_structure, 50);
    try h.rect(null, 0, 0, 100, 100);
    try h.open(class.case_selector_label, 55);
    try h.opcode(caption_opcode, " True ");
    try h.end();
    try h.open(class.frame, 51);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ss = rowsOf(rows.Structure, d, .structure);
    try testing.expectEqualStrings("True", d.bytesOf(ss[0].label));
}

const caption_opcode = 0x22;

fn borderNode(h: *H, oid: u16, flags: u32, anchor: u16) !void {
    try h.open(in_place_array_node, oid);
    try h.number(obj_flags, 4, flags);
    try h.open(class.terminal_holder, oid + 1);
    try h.open(in_place_node_terminal, oid + 2);
    try h.number(obj_flags, 4, in_place_array_bits);
    try h.ref(graph.ref_kind.child, anchor);
    try h.end();
    try h.end();
    try h.open(class.terminal_holder, oid + 3);
    try h.open(in_place_node_terminal, oid + 4);
    try h.end();
    try h.end();
    try h.end();
}

test "an in-place element border node stands for the array terminal it works on" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.in_place, 80);
    try h.rect(null, 0, 0, 100, 100);
    try bare(&h, class.terminal_holder, 81);
    try bare(&h, class.terminal_holder, 82);
    try h.open(class.frame, 83);
    try borderNode(&h, 90, in_place_left, 81);
    try borderNode(&h, 100, 0, 82);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ns = rowsOf(rows.Node, d, .node);
    const ts = rowsOf(rows.Terminal, d, .terminal);
    const objects = rowsOf(rows.Object, d, .object);
    var borders: u32 = 0;
    for (ns) |n| {
        if (n.kind != @backingInt(nodes.Kind.border)) continue;
        borders += 1;
        try testing.expectEqual(@backingInt(nodes.BorderKind.array_element), n.variant);
        const anchor: u32 = if (objects[n.object].oid == 90) 81 else 82;
        try testing.expectEqual(terminalByOid(ts, objects, anchor), n.what);
    }
    try testing.expectEqual(2, borders);
    const left = terminalByOid(ts, objects, 81);
    try testing.expectEqual(@backingInt(nodes.Role.in_place_array), ts[left].role);
    try testing.expectEqual(92, objects[ts[left].border].oid);
    try testing.expectEqual(92, objects[ts[terminalByOid(ts, objects, 91)].border].oid);
    try testing.expectEqual(terminalByOid(ts, objects, 82), ts[left].pair);
    const element = terminalByOid(ts, objects, 93);
    try testing.expectEqual(@backingInt(nodes.Role.in_place_element), ts[element].role);
    try testing.expectEqual(94, objects[ts[element].border].oid);
    try testing.expectEqual(terminalByOid(ts, objects, 103), ts[element].pair);
}

test "a terminal names the member its part carries, and a cluster wire carries the cluster of its source" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.primitive, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.open(class.terminal_holder, 11);
    try h.number(type_desc_index, 1, 2);
    try h.open(primitive_terminal, 12);
    try h.number(obj_flags, 4, part_flags);
    try h.number(type_desc_index, 1, 1);
    try h.end();
    try h.end();
    try h.end();
    try h.open(class.primitive, 30);
    try h.rect(null, 0, 100, 32, 132);
    try h.open(class.terminal_holder, 31);
    try h.number(obj_flags, 4, sink);
    try h.end();
    try h.end();
    try h.open(class.signal, 20);
    try h.ref(graph.ref_kind.child, 31);
    try h.ref(graph.ref_kind.child, 11);
    try h.number(graph.attr.last_signal_kind, 2, signal_cluster);
    try h.end();
    try h.end();
    try h.end();
    const vctp = [_]u8{ 0, 0, 0, 2 } ++
        [_]u8{ 0, 7, 0x40, 0x0a, 0x00, 1, 'x' } ++
        [_]u8{ 0, 12, 0x40, 0x50, 0, 1, 0, 0, 2, 'p', 't', 0 } ++
        [_]u8{ 0, 2, 0, 0, 0, 1 };
    const dthp = [_]u8{ 0, 2, 0, 1 };
    const body = try tests.heapBody(h.b.items);
    defer gpa.free(body);
    const bytes = try (tests.Image{ .sections = &.{
        .{ .tag = "VCTP", .payload = &vctp },
        .{ .tag = "DTHP", .payload = &dthp },
        .{ .tag = "BDHb", .payload = body },
    } }).build();
    defer gpa.free(bytes);
    const d = try tests.parseBytes(bytes);
    defer d.release();
    const ts = rowsOf(rows.Terminal, d, .terminal);
    const ws = rowsOf(rows.Wire, d, .wire);
    const objects = rowsOf(rows.Object, d, .object);
    const types = rowsOf(rows.Type, d, .type);
    const t = terminalByOid(ts, objects, 11);
    try testing.expectEqual(part_flags, ts[t].part_flags);
    try testing.expectEqualStrings("x", d.bytesOf(ts[t].name));
    try testing.expectEqual(1, ws.len);
    try testing.expectEqual(3, ws[0].depth);
    try testing.expectEqual(0, ws[0].dimensions);
    try testing.expectEqual(ws[0].ends_first + 1, ws[0].source);
    try testing.expectEqual(0x50, types[ws[0].type].code);
    try testing.expectEqualStrings("pt", d.bytesOf(types[ws[0].type].label));
}

test "short-text labels, string ranges and a foreign call's library path are read" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.case_structure, 50);
    try h.rect(null, 0, 0, 100, 100);
    try h.group(graph.group.selector_ranges);
    try h.group(0x19);
    try h.number(0x01f, 1, 0);
    try h.number(0x020, 1, 1);
    try h.number(0x021, 1, 1);
    try h.number(0x022, 1, 1);
    try h.number(0x023, 1, 0);
    try h.close(0x19);
    try h.close(graph.group.selector_ranges);
    try h.group(graph.group.selector_strings);
    try h.opcode(string_opcode, "a");
    try h.opcode(string_opcode, "c");
    try h.close(graph.group.selector_strings);
    try h.open(class.case_selector_label, 55);
    try h.number(short_text_id, 4, 0x54727565);
    try h.end();
    try h.open(class.frame, 51);
    try h.end();
    try h.end();
    try h.open(class.wire, 40);
    try h.open(class.terminal_holder, 41);
    try h.open(class.constant, 42);
    try h.number(graph.attr.const_value, 2, 5);
    try h.open(class.numeric, 43);
    try h.open(class.text_label, 44);
    try h.number(short_text_id, 2, 0x6e31);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.open(class.call_library, 60);
    try h.rect(null, 0, 200, 32, 232);
    try h.opcode(graph.opcode.path, &[_]u8{ 'P', 'T', 'H', '0', 0, 0, 0, 10, 0, 0, 0, 2, 1, 'C', 3, 'x', '.', 'd' } ++ [_]u8{});
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ss = rowsOf(rows.Structure, d, .structure);
    const rs = rowsOf(rows.CaseRange, d, .case_range);
    const ks = rowsOf(rows.Constant, d, .constant);
    const ns = rowsOf(rows.Node, d, .node);
    const texts = rowsOf(rows.Text, d, .derived_text);
    try testing.expectEqualStrings("True", d.bytesOf(ss[0].label));
    try testing.expectEqualStrings("a", d.bytesOf(rs[0].text));
    try testing.expectEqualStrings("c", d.bytesOf(rs[0].high_text));
    try testing.expectEqualStrings("n1", d.bytesOf(ks[0].label));
    for (ns) |n| {
        if (n.kind != @backingInt(nodes.Kind.foreign_call)) continue;
        try testing.expectEqual(@backingInt(@import("paths.zig").Base.absolute), n.path_base);
        try testing.expectEqual(2, n.path_parts_count);
        try testing.expectEqualStrings("x.d", d.bytesOf(texts[n.path_parts_first + 1].text));
    }
}

const string_opcode = 0x2e;

test "a cluster wire whose ends carry different clusters says its ends disagree and gives each end its own cluster" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.primitive, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.open(class.terminal_holder, 11);
    try h.number(type_desc_index, 1, 2);
    try h.end();
    try h.end();
    try h.open(class.primitive, 30);
    try h.rect(null, 0, 100, 32, 132);
    try h.open(class.terminal_holder, 31);
    try h.number(obj_flags, 4, sink);
    try h.number(type_desc_index, 1, 3);
    try h.end();
    try h.end();
    try h.open(class.signal, 20);
    try h.ref(graph.ref_kind.child, 11);
    try h.ref(graph.ref_kind.child, 31);
    try h.number(graph.attr.last_signal_kind, 2, signal_cluster);
    try h.end();
    try h.end();
    try h.end();
    const vctp = [_]u8{ 0, 0, 0, 3 } ++
        [_]u8{ 0, 7, 0x40, 0x0a, 0x00, 1, 'x' } ++
        [_]u8{ 0, 12, 0x40, 0x50, 0, 1, 0, 0, 2, 'p', 't', 0 } ++
        [_]u8{ 0, 14, 0x40, 0x50, 0, 2, 0, 0, 0, 0, 2, 'q', 't', 0 } ++
        [_]u8{ 0, 3, 0, 0, 0, 1, 0, 2 };
    const dthp = [_]u8{ 0, 3, 0, 1 };
    const body = try tests.heapBody(h.b.items);
    defer gpa.free(body);
    const bytes = try (tests.Image{ .sections = &.{
        .{ .tag = "VCTP", .payload = &vctp },
        .{ .tag = "DTHP", .payload = &dthp },
        .{ .tag = "BDHb", .payload = body },
    } }).build();
    defer gpa.free(bytes);
    const d = try tests.parseBytes(bytes);
    defer d.release();
    const ws = rowsOf(rows.Wire, d, .wire);
    const types = rowsOf(rows.Type, d, .type);
    const es = rowsOf(rows.WireEnd, d, .wire_end);
    try testing.expect(ws[0].known & wires.Known.ends_disagree != 0);
    try testing.expectEqualStrings("pt", d.bytesOf(types[ws[0].type].label));
    try testing.expectEqualStrings("pt", d.bytesOf(types[es[0].type].label));
    try testing.expectEqualStrings("qt", d.bytesOf(types[es[1].type].label));
}

fn constantImage(values: []const []const u8) !*Doc {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    for (values, 0..) |v, i| {
        const oid: u16 = @intCast(40 + 4 * i);
        try h.open(class.wire, oid);
        try h.open(class.terminal_holder, oid + 1);
        try h.open(class.constant, oid + 2);
        try h.number(type_desc_index, 1, 3);
        try h.counted(graph.attr.const_value, v);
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
    const body = try tests.heapBody(h.b.items);
    defer gpa.free(body);
    const bytes = try (tests.Image{ .sections = &.{
        .{ .tag = "VCTP", .payload = &vctp },
        .{ .tag = "DTHP", .payload = &dthp },
        .{ .tag = "BDHb", .payload = body },
    } }).build();
    defer gpa.free(bytes);
    return tests.parseBytes(bytes);
}

test "a cluster constant has one element per member, read by its type, and a timestamp its seconds and fraction" {
    const value = [_]u8{ 0, 0, 0, 7 } ++ [_]u8{ 0, 0, 0, 0, 0xd6, 0x93, 0xa4, 0x00 } ++ [_]u8{ 0x80, 0, 0, 0, 0, 0, 0, 0 };
    const d = try constantImage(&.{&value});
    defer d.release();
    const ks = rowsOf(rows.Constant, d, .constant);
    try testing.expectEqual(3, ks.len);
    try testing.expectEqual(@backingInt(constants.Kind.cluster), ks[0].kind);
    try testing.expectEqual(1, ks[0].by_type);
    try testing.expectEqual(2, ks[0].elements_count);
    const members = ks[ks[0].elements_first..][0..2];
    try testing.expectEqual(@backingInt(constants.Kind.integer), members[0].kind);
    try testing.expectEqual(7, members[0].integer);
    try testing.expectEqual(none, members[0].object);
    try testing.expectEqual(@backingInt(constants.Kind.timestamp), members[1].kind);
    try testing.expectEqual(3_600_000_000, members[1].integer);
    try testing.expectEqual(1 << 63, members[1].fraction);
    try testing.expectEqual(16, members[1].raw.len);
}

fn constantImageOf(vctp: []const u8, dthp: []const u8, type_index: u32, values: []const []const u8) !*Doc {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    for (values, 0..) |v, i| {
        const oid: u16 = @intCast(40 + 4 * i);
        try h.open(class.wire, oid);
        try h.open(class.terminal_holder, oid + 1);
        try h.open(class.constant, oid + 2);
        try h.number(type_desc_index, 1, type_index);
        try h.counted(graph.attr.const_value, v);
        try h.end();
        try h.end();
        try h.end();
    }
    try h.end();
    try h.end();
    const body = try tests.heapBody(h.b.items);
    defer gpa.free(body);
    const bytes = try (tests.Image{ .sections = &.{
        .{ .tag = "VCTP", .payload = vctp },
        .{ .tag = "DTHP", .payload = dthp },
        .{ .tag = "BDHb", .payload = body },
    } }).build();
    defer gpa.free(bytes);
    return tests.parseBytes(bytes);
}

test "an array of more fixed-size elements than LW_CONSTANT_ELEMENT_ROWS_MAX has no element rows and holds them in raw" {
    const vctp = [_]u8{ 0, 0, 0, 2 } ++
        [_]u8{ 0, 5, 0x00, 0x05, 0x00 } ++
        [_]u8{ 0, 12, 0x00, 0x40, 0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0 } ++
        [_]u8{ 0, 2, 0, 0, 0, 1 };
    const dthp = [_]u8{ 0, 2, 0, 1 };
    const many = constants.element_rows_max + 1;
    var big: [4 + many]u8 = @splat(7);
    std.mem.writeInt(u32, big[0..4], many, .big);
    const small = [_]u8{ 0, 0, 0, 2, 1, 2 };
    const d = try constantImageOf(&vctp, &dthp, 2, &.{ &big, &small });
    defer d.release();
    const ks = rowsOf(rows.Constant, d, .constant);
    try testing.expectEqual(4, ks.len);
    try testing.expectEqual(@backingInt(constants.Kind.array), ks[0].kind);
    try testing.expectEqual(many, ks[0].integer);
    try testing.expectEqual(0, ks[0].elements_count);
    try testing.expectEqual(big.len, ks[0].raw.len);
    try testing.expectEqual(@backingInt(constants.Kind.array), ks[1].kind);
    try testing.expectEqual(2, ks[1].integer);
    try testing.expectEqual(2, ks[1].elements_count);
    try testing.expectEqual(2, ks[ks[1].elements_first + 1].integer);
}

test "a constant whose bytes are all zero is held with one byte more than its value, which raw leaves out" {
    const padded: [21]u8 = @splat(0);
    var odd: [21]u8 = @splat(0);
    odd[odd.len - 1] = 1;
    const d = try constantImage(&.{ &padded, &odd });
    defer d.release();
    const ks = rowsOf(rows.Constant, d, .constant);
    try testing.expectEqual(@backingInt(constants.Kind.cluster), ks[0].kind);
    try testing.expectEqual(0, ks[ks[0].elements_first + 1].integer);
    try testing.expectEqual(padded.len - 1, ks[0].raw.len);
    try testing.expectEqual(@backingInt(constants.Kind.undecoded), ks[1].kind);
    try testing.expectEqual(odd.len, ks[1].raw.len);
}

const label_mode = 0x021;
const font_run_start = 0x027;
const font_run_font = 0x028;
const font_run_list = 0x25;
const font_run_entry = 0x19;
const description = 0x19;
const tip_strip = 0xc1;
const listed_group = 0x58;
const panel_root = 0x7e;
const panel_control = 0x12;
const label_hidden = 0x08;
const mode_centred = 0x20;
const mode_inset = 0x800000;
const run_start = 3;

test "a panel label carries its mode, flags and font runs; a tip strip's first slot is the description and its second the tip, empty slots counted; a text in a list is listed; a hidden label is not drawn" {
    var bd: H = .{};
    defer bd.deinit();
    try bd.open(class.root, 1);
    try bd.end();
    var fp: H = .{};
    defer fp.deinit();
    try fp.open(panel_root, 100);
    try fp.rect(null, 0, 0, 400, 400);
    try fp.open(panel_control, 101);
    try fp.rect(null, 10, 10, 30, 90);
    try fp.open(class.text_label, 102);
    try fp.rect(null, -16, 0, 0, 40);
    try fp.number(obj_flags, 1, label_hidden);
    try fp.number(label_mode, 4, mode_centred | mode_inset);
    try fp.group(font_run_list);
    try fp.group(font_run_entry);
    try fp.number(font_run_start, 1, run_start);
    try fp.number(font_run_font, 1, 0);
    try fp.close(font_run_entry);
    try fp.close(font_run_list);
    try fp.end();
    try fp.open(tip_strip, 103);
    try fp.opcode(description, " what it does ");
    try fp.opcode(description, "a tip");
    try fp.end();
    try fp.end();
    try fp.open(panel_control, 104);
    try fp.rect(null, 40, 10, 60, 90);
    try fp.group(listed_group);
    try fp.opcode(description, "a frame name");
    try fp.close(listed_group);
    try fp.open(tip_strip, 105);
    try fp.number(description, 0, 0);
    try fp.opcode(description, "only a tip");
    try fp.end();
    try fp.end();
    try fp.end();
    const d = try image(bd.b.items, fp.b.items);
    defer d.release();
    const objects = rowsOf(rows.Object, d, .object);
    const row = struct {
        fn of(os: []const rows.Object, oid: u32) u32 {
            for (os, 0..) |o, r| if (o.oid == oid) return @intCast(r);
            return none;
        }
    };
    const control = row.of(objects, 101);
    const label = row.of(objects, 102);
    const labels = rowsOf(rows.Label, d, .label);
    try testing.expectEqual(1, labels.len);
    try testing.expectEqual(label, labels[0].object);
    try testing.expectEqual(control, labels[0].owner);
    try testing.expectEqual(@as(u32, texts_file.LabelFlags.hidden | texts_file.LabelFlags.centred | texts_file.LabelFlags.inset), labels[0].flags);
    try testing.expectEqual(none, labels[0].font);
    const runs = rowsOf(rows.TextRun, d, .text_run);
    try testing.expectEqual(1, labels[0].runs_count);
    try testing.expectEqual(run_start, runs[labels[0].runs_first].start);
    const texts = rowsOf(rows.ObjectText, d, .object_text);
    const other = row.of(objects, 104);
    const Want = struct { object: u32, kind: texts_file.Kind, text: []const u8 };
    const want = [_]Want{ .{ .object = control, .kind = .help, .text = "what it does" }, .{ .object = control, .kind = .tip, .text = "a tip" }, .{ .object = other, .kind = .listed, .text = "a frame name" }, .{ .object = other, .kind = .tip, .text = "only a tip" } };
    try testing.expectEqual(want.len, texts.len);
    for (want, texts) |w, t| {
        try testing.expectEqual(w.object, t.object);
        try testing.expectEqual(@backingInt(w.kind), t.kind);
        try testing.expectEqualStrings(w.text, d.bytesOf(t.text));
    }
    const summary = rowsOf(rows.Summary, d, .summary);
    try testing.expectEqual(row.of(objects, 100), summary[0].panel);
    try testing.expectEqual(none, summary[0].diagram);
    const ds = rowsOf(rows.Draw, d, .draw);
    var seen_control = false;
    for (ds) |x| {
        try testing.expect(x.object != label);
        if (x.object == control) seen_control = true;
    }
    try testing.expect(seen_control);
}

test "a diagram is painted with its wires before its nodes, and every class has a key unique within its heap" {
    var h: H = .{};
    defer h.deinit();
    try twoPrimitives(&h);
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const objects = rowsOf(rows.Object, d, .object);
    const ds = rowsOf(rows.Draw, d, .draw);
    var wire_at: ?usize = null;
    var first_node: ?usize = null;
    for (ds, 0..) |row, i| {
        const code = objects[row.object].class_code;
        if (code == class.signal and wire_at == null) wire_at = i;
        if (objects[row.object].role == @backingInt(@import("heap_catalogue.zig").Role.node) and first_node == null) first_node = i;
    }
    try testing.expect(wire_at.? < first_node.?);
    const classes = @import("heap_catalogue.zig").classes;
    for (classes, 0..) |a, i| {
        try testing.expect(a.key.len != 0);
        for (classes[i + 1 ..]) |b| {
            if (a.heap == b.heap) try testing.expect(!std.mem.eql(u8, abi.catalogueText(a.key), abi.catalogueText(b.key)));
        }
        if (a.heap == 0 and a.code == class.case_structure) try testing.expectEqualStrings("case_structure", abi.catalogueText(a.key));
    }
}

test "wires that leave one terminal carry one net, and a selector's strip is painted before the nodes and its text after them" {
    var h: H = .{};
    defer h.deinit();
    try twoPrimitives(&h);
    try h.open(class.primitive, 40);
    try h.rect(null, 60, 100, 92, 132);
    try h.holder(41, 42, sink, 2, 0);
    try h.end();
    try h.open(class.signal, 21);
    try h.ref(graph.ref_kind.child, 13);
    try h.ref(graph.ref_kind.child, 41);
    try h.end();
    try h.open(class.case_structure, 50);
    try h.rect(null, 0, 0, 100, 100);
    try h.number(graph.attr.d_idx, 1, 0);
    try h.open(class.case_selector_label, 55);
    try h.rect(null, 2, 40, 16, 60);
    try h.opcode(caption_opcode, " True ");
    try h.end();
    try h.open(class.frame, 51);
    try h.open(class.primitive, 56);
    try h.rect(null, 20, 10, 52, 42);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ws = rowsOf(rows.Wire, d, .wire);
    try testing.expectEqual(2, ws.len);
    try testing.expectEqual(0, ws[0].net);
    try testing.expectEqual(ws[0].net, ws[1].net);
    try testing.expectEqual(ws[0].net_type, ws[1].net_type);
    try testing.expectEqual(0, ws[0].net_flags);
    const objects = rowsOf(rows.Object, d, .object);
    const ds = rowsOf(rows.Draw, d, .draw);
    var strip: ?usize = null;
    var text: ?usize = null;
    var node: ?usize = null;
    for (ds, 0..) |row, i| {
        const oid = objects[row.object].oid;
        if (oid == 55 and row.part == @backingInt(draw.Part.strip)) strip = i;
        if (oid == 55 and row.part == @backingInt(draw.Part.text)) text = i;
        if (oid == 56) node = i;
    }
    try testing.expect(strip.? < node.?);
    try testing.expect(node.? < text.?);
}

test "a wire end says how its drawn end was placed and which way the wire arrives there" {
    var h: H = .{};
    defer h.deinit();
    try twoPrimitives(&h);
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const es = rowsOf(rows.WireEnd, d, .wire_end);
    try testing.expectEqual(@backingInt(wires.Placement.centre), es[0].placed);
    try testing.expectEqual([2]i32{ -1, 0 }, es[0].heading);
    try testing.expectEqual(@backingInt(wires.Placement.route), es[1].placed);
    try testing.expectEqual([2]i32{ 1, 0 }, es[1].heading);
    for (es) |e| try testing.expect(e.has & wires.EndHas.behind == 0);
    const w = rowsOf(rows.Wire, d, .wire)[0];
    try testing.expectEqual(w.segments_first, es[0].segment);
    try testing.expectEqual(0, es[0].segment_point);
    try testing.expectEqual(w.segments_first + w.segments_count - 1, es[1].segment);
    try testing.expectEqual(1, es[1].segment_point);
}

const path_evidence = 0xa4;

test "a net no type row speaks for carries the kind of data of the terminal that drives it" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.primitive, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.number(graph.attr.prim_res_id, 2, add_id);
    try h.open(class.terminal_holder, 13);
    try h.number(obj_flags, 4, 0);
    try h.ref(graph.ref_kind.dco, 14);
    try h.opcode(path_evidence, "p");
    try h.open(primitive_terminal, 14);
    try h.rect(graph.attr.term_bounds, 2, 24, 10, 32);
    try h.ref(graph.ref_kind.child, 13);
    try h.end();
    try h.end();
    try h.end();
    try h.open(class.primitive, 30);
    try h.rect(null, 0, 100, 32, 132);
    try h.holder(31, 32, sink, 2, 0);
    try h.end();
    try h.open(class.signal, 20);
    try h.ref(graph.ref_kind.child, 13);
    try h.ref(graph.ref_kind.child, 31);
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ws = rowsOf(rows.Wire, d, .wire);
    try testing.expectEqual(none, ws[0].net_type);
    try testing.expectEqual(@backingInt(type_codes.path), ws[0].net_carries);
}

const string_to_byte_array = 1608;

test "the output of a built-in function the catalogue knows carries what the catalogue says when nothing in the file does" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.primitive, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.number(graph.attr.prim_res_id, 2, string_to_byte_array);
    try h.holder(13, 14, 0, 2, 24);
    try h.end();
    try h.open(class.primitive, 30);
    try h.rect(null, 0, 100, 32, 132);
    try h.holder(31, 32, sink, 2, 0);
    try h.end();
    try h.open(class.signal, 20);
    try h.ref(graph.ref_kind.child, 13);
    try h.ref(graph.ref_kind.child, 31);
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const os = rowsOf(rows.Object, d, .object);
    for (os) |o| {
        if (o.oid != 13) continue;
        try testing.expectEqual(@backingInt(type_codes.u8), o.carries);
        try testing.expectEqual(@backingInt(@import("derived.zig").CarriesBasis.catalogue), o.carries_basis);
    }
    const ws = rowsOf(rows.Wire, d, .wire);
    try testing.expectEqual(none, ws[0].net_type);
    try testing.expectEqual(@backingInt(type_codes.u8), ws[0].net_carries);
}

test "the shown frame of a disable structure whose selector reads Disabled does not run, and a glyph row gives its picture" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.disable_structure, 50);
    try h.rect(null, 0, 0, 100, 100);
    try h.number(graph.attr.d_idx, 4, 1);
    try h.open(class.case_selector_label, 55);
    try h.opcode(caption_opcode, "Disabled");
    try h.end();
    try h.open(class.frame, 51);
    try h.end();
    try h.open(class.frame, 52);
    try h.end();
    try h.end();
    try h.open(class.for_loop, 60);
    try h.rect(null, 0, 200, 100, 300);
    try h.open(class.frame, 61);
    try h.open(iteration_glyph, 62);
    try h.rect(graph.attr.term_bounds, 4, 4, 20, 20);
    try h.number(graph.attr.term_bmps, 2, iteration_picture);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const fs = rowsOf(rows.Frame, d, .frame);
    const os = rowsOf(rows.Object, d, .object);
    for (fs) |f| try testing.expectEqual(@as(u32, if (os[f.object].oid == 52) structures.frame_disabled else 0), f.flags);
    var glyphs: u32 = 0;
    for (rowsOf(rows.Draw, d, .draw)) |row| {
        if (row.flags & draw.Flags.glyph == 0) {
            try testing.expectEqual(none, row.glyph);
            continue;
        }
        glyphs += 1;
        try testing.expectEqual(iteration_picture, row.glyph);
    }
    try testing.expectEqual(1, glyphs);
}

const iteration_glyph = 0x24;
const iteration_picture = 2;

const attachment_arrow = 0x0177;

test "an arrow names the object it points at and the element frame of an array it points at" {
    var h: H = .{};
    defer h.deinit();
    try h.open(class.root, 1);
    try h.open(class.frame, 2);
    try h.open(class.array, 10);
    try h.rect(null, 0, 0, 40, 60);
    try h.open(class.chrome, 11);
    try h.rect(null, 0, 0, 40, 60);
    try h.end();
    try h.open(class.chrome, 12);
    try h.rect(null, 4, 10, 40, 60);
    try h.end();
    try h.end();
    try h.open(attachment_arrow, 20);
    try h.ref(graph.ref_kind.attached_object, 10);
    try h.end();
    try h.open(class.text_label, 30);
    try h.rect(null, 100, 0, 116, 40);
    try h.opcode(caption_opcode, "note");
    try h.ref(graph.ref_kind.attachment, 20);
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const objects = rowsOf(rows.Object, d, .object);
    const ds = rowsOf(rows.Draw, d, .draw);
    var arrows: u32 = 0;
    for (ds) |row| {
        if (row.part != @backingInt(draw.Part.arrow)) {
            try testing.expectEqual(none, row.target);
            continue;
        }
        arrows += 1;
        try testing.expectEqual(10, objects[row.target].oid);
        try testing.expectEqual([4]i32{ 10, 4, 60, 40 }, row.target_rect);
    }
    try testing.expectEqual(1, arrows);
}

test "an enum or ring lists its items among its object's texts, one row per item in order, an empty item kept" {
    var bd: H = .{};
    defer bd.deinit();
    try bd.open(class.root, 1);
    try bd.end();
    var fp: H = .{};
    defer fp.deinit();
    try fp.open(graph.panel_class.dco, 100);
    try fp.open(graph.panel_class.enum_ring, 101);
    try fp.opcode(string_opcode, "\x03one\x00\x03two");
    try fp.end();
    try fp.end();
    const d = try image(bd.b.items, fp.b.items);
    defer d.release();
    const objects = rowsOf(rows.Object, d, .object);
    const texts = rowsOf(rows.ObjectText, d, .object_text);
    const expected = [_][]const u8{ "one", "", "two" };
    try testing.expectEqual(expected.len, texts.len);
    for (texts, expected) |t, e| {
        try testing.expectEqual(101, objects[t.object].oid);
        try testing.expectEqual(@backingInt(texts_file.Kind.item), t.kind);
        try testing.expectEqualStrings(e, d.bytesOf(t.text));
    }
}

test "a path record of exactly the fixed length names no path" {
    const fixed = "PTH0" ++ [_]u8{ 0, 0, 0, 0, 0, 0, 0, 1 };
    try testing.expect(!graph.recordPath(fixed));
    try testing.expect(graph.recordPath(fixed ++ [_]u8{0}));
}
