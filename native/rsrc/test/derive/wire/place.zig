const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const cat = internal.catalog.classes;
const DiagramClass = cat.DiagramClass;
const Point = lw.schema.Point(i32);
const diagram = @import("../../fixtures/diagram.zig");
const H = diagram.H;
const primitive_terminal = diagram.primitive_terminal;
const signal_dbl = diagram.signal_dbl;
const route_right = diagram.route_right;
const image = diagram.image;
const twoPrimitives = diagram.twoPrimitives;

test "a route walked back from its tail slides its head onto the terminal a sub-VI call's pane gives it" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.sub_vi_call, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.open(DiagramClass.terminal_holder, 11);
    try h.open(sub_vi_pane_part, 12);
    try h.rect(cat.AttributeId.termBounds, 8, 24, 16, 32);
    try h.end();
    try h.end();
    try h.end();
    try h.open(DiagramClass.panel_terminal, 30);
    try h.rect(null, 60, 100, 76, 132);
    try h.end();
    try h.open(DiagramClass.signal, 20);
    try h.ref(cat.ReferenceId.childRef, 11);
    try h.ref(cat.ReferenceId.childRef, 30);
    try h.number(cat.AttributeId.lastSignalKind, 2, signal_dbl);
    try h.counted(cat.AttributeId.compressedWireTable, &.{ 4, route_right, 0, 0, 10, 56 });
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ws = try d.rows(.wire);
    const ss = try d.rows(.wire_segment);
    try testing.expectEqual(lw.diagram.Wire.RouteFidelity.walked, ws[0].route_fidelity);
    try testing.expectEqual(3, ws[0].segments.count);
    try testing.expectEqual(Point{ .x = 28, .y = 12 }, ws[0].segments.first.at(ss).from);
    try testing.expectEqual(Point{ .x = 38, .y = 12 }, ws[0].segments.first.at(ss).to);
    try testing.expectEqual(Point{ .x = 116, .y = 68 }, ws[0].segments.nth(2).at(ss).to);
}

const sub_vi_pane_part = 0x33;

test "a route from a constant closes on a primitive's terminal whose closing coordinate alone is measured, at the face of its icon" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.terminal_holder, 60);
    try h.open(DiagramClass.constant, 61);
    try h.open(DiagramClass.numeric, 62);
    try h.rect(null, 2, 0, 18, 32);
    try h.end();
    try h.end();
    try h.end();
    try h.open(DiagramClass.primitive, 10);
    try h.rect(null, 0, 100, 32, 132);
    try h.number(cat.AttributeId.primResID, 2, partly_measured_id);
    for ([_]u16{ 11, 13, 15 }, [_]i16{ 0, 8, 24 }) |oid, left| {
        try h.open(DiagramClass.terminal_holder, oid);
        try h.open(primitive_terminal, oid + 1);
        try h.rect(cat.AttributeId.termBounds, 2, left, 10, left + 8);
        try h.end();
        try h.end();
    }
    try h.end();
    try h.open(DiagramClass.signal, 20);
    try h.ref(cat.ReferenceId.childRef, 60);
    try h.ref(cat.ReferenceId.childRef, 13);
    try h.number(cat.AttributeId.lastSignalKind, 2, signal_dbl);
    try h.counted(cat.AttributeId.compressedWireTable, &.{ 2, route_right });
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ws = try d.rows(.wire);
    try testing.expectEqual(lw.diagram.Wire.RouteFidelity.closed, ws[0].route_fidelity);
    try testing.expectEqual(1, ws[0].segments.count);
    const ss = try d.rows(.wire_segment);
    try testing.expectEqual(Point{ .x = 16, .y = 10 }, ws[0].segments.first.at(ss).from);
    try testing.expectEqual(Point{ .x = 100, .y = 10 }, ws[0].segments.first.at(ss).to);
}

const partly_measured_id = 1044;

test "a wire end says how its drawn end was placed and which way the wire arrives there" {
    var h: H = .{};
    defer h.deinit();
    try twoPrimitives(&h);
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const es = try d.rows(.wire_end);
    try testing.expectEqual(lw.diagram.WireEnd.Placement.center, es[0].placement);
    try testing.expectEqual(Point{ .x = -1, .y = 0 }, es[0].heading);
    try testing.expectEqual(lw.diagram.WireEnd.Placement.route, es[1].placement);
    try testing.expectEqual(Point{ .x = 1, .y = 0 }, es[1].heading);
    for (es) |e| try testing.expect(!e.flags.behind);
    const w = (try d.rows(.wire))[0];
    try testing.expectEqual(w.segments.first, es[0].segment.value());
    try testing.expectEqual(0, es[0].segment_point);
    try testing.expectEqual(w.segments.nth(w.segments.count - 1), es[1].segment.value());
    try testing.expectEqual(1, es[1].segment_point);
}
