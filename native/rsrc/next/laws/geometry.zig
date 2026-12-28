//! DRAFT: The laws of the geometry of a block diagram: the routes of its wires, where they lie and where they
//! meet their ends.

const std = @import("std");

const internal = @import("labwright_rsrc_next");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;
const heap = internal.rsrc.heap;
const geometry = internal.rsrc.geometry;
const route = internal.rsrc.route;

/// DRAFT: Calls `visit.object(o)` on every object of the block diagram of `doc`.
fn walk(doc: *const lw.Doc, visit: anytype) void {
    if (doc.block_diagram) |d| Walk(@TypeOf(visit)).object(visit, d.root);
}

fn Walk(V: type) type {
    return struct {
        fn object(visit: V, o: *const lw.Object) void {
            visit.object(o);
            for (o.rest.items()) |f| value(visit, f.value);
            heap.eachChild(o, visit, object);
        }

        fn value(visit: V, v: lw.Value) void {
            switch (v.kind) {
                .object => object(visit, v.as.object),
                .record => for (v.as.record.rest.items()) |f| value(visit, f.value),
                .list => for (v.as.list.items.items()) |item| value(visit, item.value),
                .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .typed, .type, .integer, .single, .double => {},
            }
        }
    };
}

fn check(T: type) fn (*Ctx, *const lw.Doc) void {
    return struct {
        fn run(ctx: *Ctx, doc: *const lw.Doc) void {
            if (doc.block_diagram == null) return ctx.skip();
            var v: T = .{ .ctx = ctx, .doc = doc };
            walk(doc, &v);
        }
    }.run;
}

const RoutesRead = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *RoutesRead, o: *const lw.Object) void {
        if (o.kind != .wire) return;
        for (o.rest.items()) |f| {
            if (f.id == .compressedWireTable) s.ctx.fail("wire {d} keeps a compressedWireTable of {d} bytes in rest", .{ o.oid, f.value.as.bytes.len });
        }
        if (!route.fits(o.as.wire.compressedWireTable)) s.ctx.fail("the route of wire {d} is no route encode writes", .{o.oid});
    }
};

const RouteShapes = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *RouteShapes, o: *const lw.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        const ends = w.terminals.len;
        const ok = switch (w.compressedWireTable.shape) {
            .none => true,
            .point, .path => ends == 2,
            .tree => ends >= 3,
        };
        if (!ok) s.ctx.fail("wire {d} of {d} ends has a route of shape {t}{s}", .{ o.oid, ends, w.compressedWireTable.shape, if (w.compressedWireTable.marks.len != 0) " with marks" else "" });
    }
};

fn placed(t: *const lw.Object) bool {
    const a = t.as.terminal_holder.area;
    return a.right != a.left or a.bottom != a.top;
}

fn partClass(t: *const lw.Object) []const u8 {
    if (t.class == .panel_terminal) return "panel_terminal";
    const d = t.as.terminal_holder.dcoRef orelse return "none";
    return @tagName(d.class);
}

const PathsClose = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *PathsClose, o: *const lw.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        if (w.compressedWireTable.shape != .path or w.terminals.len != 2) return;
        const a = w.terminals.items()[0] orelse return;
        const b = w.terminals.items()[1] orelse return;
        if (!placed(a) or !placed(b) or geometry.iconPlaced(a) or geometry.iconPlaced(b)) return;
        const segs = w.segments.items();
        if (segs.len == 0) return s.ctx.fail("the path of wire {d} is not walked", .{o.oid});
        const at = b.as.terminal_holder.attach;
        const last = segs[segs.len - 1].to;
        if (!std.meta.eql(last, at)) s.ctx.fail("the path of wire {d} from a part of class {s} to one of class {s} ends {d},{d} from the far end's attach", .{ o.oid, partClass(a), partClass(b), last.h -% at.h, last.v -% at.v });
    }
};

const TreesReach = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *TreesReach, o: *const lw.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        if (w.compressedWireTable.shape != .tree or w.segments.len == 0) return;
        for (w.terminals.items()[1..]) |end| {
            const t = end orelse continue;
            if (!placed(t) or geometry.iconPlaced(t)) continue;
            for (w.ends.items()) |e| {
                if (e.terminal == t) break;
            } else s.ctx.fail("no leaf of the tree of wire {d} from {s}{s} meets its end {d}, a part of class {s}", .{ o.oid, partClass(w.terminals.items()[0].?), if (w.compressedWireTable.marks.len != 0) " with marks" else "", t.oid, partClass(t) });
        }
    }
};

const Walked = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Walked, o: *const lw.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        const r = w.compressedWireTable;
        const terminals = w.terminals.items();
        if (r.shape == .none or terminals.len == 0 or w.segments.len != 0) return;
        const first = terminals[0] orelse return s.ctx.fail("the first end of wire {d} names no object", .{o.oid});
        if (!placed(first)) return s.ctx.fail("the first end of wire {d}, a part of class {s}, is not placed", .{ o.oid, partClass(first) });
        if (r.shape == .path and terminals.len == 2) {
            if (terminals[1]) |b| {
                if (!placed(b)) return s.ctx.fail("the second end of wire {d}, a part of class {s}, is not placed", .{ o.oid, partClass(b) });
            }
        }
        s.ctx.fail("the route of wire {d}, a {t} of {d} ends{s}, is not walked", .{ o.oid, r.shape, terminals.len, if (r.marks.len != 0) " with marks" else "" });
    }
};

const AxisAligned = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *AxisAligned, o: *const lw.Object) void {
        if (o.kind != .wire) return;
        for (o.as.wire.segments.items()) |g| {
            if (g.from.v != g.to.v and g.from.h != g.to.h) s.ctx.fail("a segment of wire {d} is neither horizontal nor vertical", .{o.oid});
        }
    }
};

pub const laws = [_]law.Spec{
    .{ .name = "paths_close", .statement = "the path of a wire walked from the attach of its first end ends at the attach of its second, where neither is placed by the icon of a built-in function", .check = .{ .document = check(PathsClose) }, .expect = .{ .documents = 1221, .violations = 2807, .reason = "2510 paths from constants, which LabVIEW meets elsewhere than the middle of the control's box in some, 179 from feedback nodes (class 0x144) and 77 from shared library calls, whose parts are placed by no rule found, 13 from cluster terminals of built-in functions, 12 from Scan From String, 10 others, and 6 paths that turn other than positive or negative" } },
    .{ .name = "trees_reach_ends", .statement = "a leaf of the tree of a walked wire meets each of its ends that is placed and not placed by the icon of a built-in function", .check = .{ .document = check(TreesReach) }, .expect = .{ .documents = 966, .violations = 3222, .reason = "1586 ends of trees from terminals of built-in functions, 631 from constants and 487 from shared library calls, whose first point is not where the middle of their part puts it and is not found from the other ends alone, 410 of trees that store marks, and 108 of trees from other terminals" } },
    .{ .name = "routes_walked", .statement = "every wire with a route and a placed first end has segments", .check = .{ .document = check(Walked) }, .expect = .{ .documents = 480, .violations = 1084, .reason = "1073 trees that store marks and turn by unknown_2, and 11 paths that turn other than positive or negative" } },
    .{ .name = "segments_axis_aligned", .statement = "every segment of a wire is horizontal or vertical", .check = .{ .document = check(AxisAligned) } },
    .{ .name = "routes_read", .statement = "every compressedWireTable of a wire is read as its route, one that encode writes back to the same bytes", .check = .{ .document = check(RoutesRead) }, .expect = .{ .documents = 1, .violations = 2, .reason = "the 2 broken wires of a snippet whose tables hold more lengths than runs" } },
    .{ .name = "route_shapes_fit_ends", .statement = "a wire whose route is a point or a path has two ends, and one whose route is a tree three or more", .check = .{ .document = check(RouteShapes) }, .expect = .{ .documents = 8, .violations = 15, .reason = "10 wires of one end whose route is a tree, in 6 documents, and 5 wires of two ends, in 2 documents, whose route is a tree that stores marks" } },
};
