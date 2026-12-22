//! DRAFT: Where a wire meets a terminal of a node's icon: the offsets that `primitive_terminal` holds for the
//! icon of the node's primitive at the node's size.

const cat = @import("../../catalog/classes.zig");
const graph = @import("../graph.zig");
const lw = @import("../../labwright_rsrc.zig");
const primitives = @import("../../catalog/primitives.zig");
const route = @import("route.zig");
const ObjectGraph = graph.ObjectGraph;
const Point = route.Point;
const none = lw.schema.none;

pub const Partial = struct { x: ?i32, y: ?i32 };

pub fn iconKey(c: *const ObjectGraph, r: u32) ?i64 {
    if (c.facts[r].prim_res) |id| return id;
    if (singleOp(c.class(r))) return -@as(i64, @backingInt(c.class(r)));
    return null;
}

fn singleOp(code: cat.DiagramClass) bool {
    return switch (code) {
        .build_array, .bundle, .concatenate_strings, .index_array, .compound_arithmetic, .format_into_string, .merge_errors, .replace_array_subset => true,
        else => false,
    };
}

pub fn primitiveAttach(c: *const ObjectGraph, e: u32) ?Point {
    const t = primitiveTerminal(c, e) orelse return null;
    return .{ .x = t.x orelse return null, .y = t.y orelse return null };
}

pub fn primitiveTerminal(c: *const ObjectGraph, e: u32) ?Partial {
    if (e == none or c.class(e) != .terminal_holder) return null;
    const p = c.parent(e);
    if (p == none) return null;
    const box = c.bounds(p) orelse return null;
    const key = iconKey(c, p) orelse return null;
    var index: u16 = 0;
    var found = false;
    var it = c.children(p);
    while (it.next()) |k| {
        if (c.class(k) != .terminal_holder) continue;
        if (k == e) {
            found = true;
            break;
        }
        index += 1;
    }
    if (!found) return null;
    const w = box.right -% box.left;
    const h = box.bottom -% box.top;
    for (primitives.offsets) |o| {
        if (o.key == key and o.terminal == index and o.width == w and o.height == h) {
            return .{ .x = if (o.dx == primitives.unknown_offset) null else box.left +% o.dx, .y = if (o.dy == primitives.unknown_offset) null else box.top +% o.dy };
        }
    }
    return null;
}
