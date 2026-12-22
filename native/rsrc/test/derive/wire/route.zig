const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const api = lw.api;
const wires = internal.derive.wire.wires;
const route = internal.derive.wire.route;
const diagram = @import("../../fixtures/diagram.zig");
const route_right = diagram.route_right;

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
    try testing.expectEqual(api.RouteFidelity.walked, wires.reverseSolved(&r, &ends, &tree));
    try testing.expectEqual(origin, tree.points[0]);
    var tried: wires.Tried = .{};
    for (0..wires.max_tried) |k| try testing.expect(tried.add(.{ .x = @intCast(k), .y = 0 }));
    try testing.expect(!tried.add(.{ .x = -1, .y = 0 }));
    try testing.expect(tried.has(.{ .x = 0, .y = 0 }));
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
