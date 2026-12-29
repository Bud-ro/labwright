//! DRAFT: The laws of the geometry of a block diagram: the routes of its wires, where they lie and where they
//! meet their ends.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;
const heap = internal.rsrc.heap;
const route = internal.rsrc.route;

/// DRAFT: Calls `visit.object(o)` on every object of the block diagram of `doc`.
fn walk(doc: *const lw.Doc, visit: anytype) void {
    if (doc.block_diagram) |d| Walk(@TypeOf(visit)).object(visit, d.root);
}

fn Walk(V: type) type {
    return struct {
        fn object(visit: V, o: *const lw.tree.Object) void {
            visit.object(o);
            for (o.rest.items()) |f| value(visit, f.value);
            heap.eachChild(o, visit, object);
        }

        fn value(visit: V, v: lw.tree.Value) void {
            switch (v.kind) {
                .object => object(visit, v.as.object),
                .record => for (v.as.record.rest.items()) |f| value(visit, f.value),
                .list => for (v.as.list.items.items()) |item| value(visit, item.value),
                .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .typed, .type, .integer, .single, .double, .extended, .complex_single, .complex_double, .timestamp, .path, .refnum, .array, .cluster, .variant => {},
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

    pub fn object(s: *RoutesRead, o: *const lw.tree.Object) void {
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

    pub fn object(s: *RouteShapes, o: *const lw.tree.Object) void {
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

fn placed(t: *const lw.tree.Object) bool {
    const a = t.as.terminal_holder.area;
    return a.right != a.left or a.bottom != a.top;
}

fn partClass(t: *const lw.tree.Object) []const u8 {
    if (t.class == .panel_terminal) return "panel_terminal";
    const d = t.as.terminal_holder.dcoRef orelse return "none";
    return @tagName(d.class);
}

const PathsClose = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *PathsClose, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        if (w.compressedWireTable.shape != .path or w.terminals.len != 2) return;
        const a = w.terminals.items()[0] orelse return;
        const b = w.terminals.items()[1] orelse return;
        if (!placed(a) or !placed(b)) return;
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

    pub fn object(s: *TreesReach, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        if (w.compressedWireTable.shape != .tree or w.segments.len == 0) return;
        for (w.terminals.items()[1..]) |end| {
            const t = end orelse continue;
            if (!placed(t)) continue;
            for (w.ends.items()) |e| {
                if (e.terminal == t) break;
            } else s.ctx.fail("no leaf of the tree of wire {d} from {s}{s} meets its end {d}, a part of class {s}", .{ o.oid, partClass(w.terminals.items()[0].?), if (w.compressedWireTable.marks.len != 0) " with marks" else "", t.oid, partClass(t) });
        }
    }
};

const Walked = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Walked, o: *const lw.tree.Object) void {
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

    pub fn object(s: *AxisAligned, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        for (o.as.wire.segments.items()) |g| {
            if (g.from.v != g.to.v and g.from.h != g.to.h) s.ctx.fail("a segment of wire {d} is neither horizontal nor vertical", .{o.oid});
        }
    }
};

const EndsOnSegments = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *EndsOnSegments, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        const segs = w.segments.items();
        for (w.ends.items(), 0..) |e, k| {
            if (e.segment >= segs.len) return s.ctx.fail("end {d} of wire {d} names segment {d} of {d}", .{ k, o.oid, e.segment, segs.len });
            const g = segs[e.segment];
            const at = if (k == 0) g.from else g.to;
            if (!std.meta.eql(at, e.point)) s.ctx.fail("end {d} of wire {d} lies off its segment", .{ k, o.oid });
            if (std.mem.findScalar(?*const lw.tree.Object, w.terminals.items(), e.terminal) == null) s.ctx.fail("end {d} of wire {d} names no end of it", .{ k, o.oid });
        }
    }
};

const max_depth = 6;

const Depths = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Depths, o: *const lw.tree.Object) void {
        if (o.class != .signal) return;
        const k = o.as.wire.lastSignalKind;
        if (@as(u16, @bitCast(k)) == 0) return;
        const depth = k.depth;
        if (depth < 1 or depth > max_depth) s.ctx.fail("wire {d} records depth {d}", .{ o.oid, depth });
    }
};

const DepthsCount = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *DepthsCount, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        const dims = w.lastSignalKind.dimensions() orelse return;
        const t = lw.types.resolved((w.type orelse return).*);
        const held: usize = if (t.code == .array) t.as.array.dimensions.len else 0;
        if (dims != held) s.ctx.fail("wire {d} records {d} dimensions and carries {d}", .{ o.oid, dims, held });
    }
};

const Square = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Square, o: *const lw.tree.Object) void {
        if (o.kind != .primitive) return;
        const side = lw.catalog.primitive_side;
        if (o.bounds.right -% o.bounds.left != side or o.bounds.bottom -% o.bounds.top != side) s.ctx.fail("the node {d} of built-in function {d} is not {d} by {d}", .{ o.oid, o.as.primitive.primResID, side, side });
    }
};

const Named = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Named, o: *const lw.tree.Object) void {
        if (o.kind != .primitive) return;
        const id = o.as.primitive.primResID;
        for (lw.catalog.primitives) |p| {
            if (p.id == id) return;
        }
        s.ctx.fail("built-in function {d} has no name", .{id});
    }
};

const Indexing = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Indexing, o: *const lw.tree.Object) void {
        if (o.kind != .tunnel) return;
        const i = o.as.tunnel.indexer orelse return;
        if (@as(u32, @bitCast(i.objFlags)) == 0) return;
        const sides = o.as.tunnel.terminal.terminals.items();
        for (sides, 0..) |a, k| {
            const wa = a.as.terminal_holder.wire orelse continue;
            for (sides[k + 1 ..]) |b| {
                const wb = b.as.terminal_holder.wire orelse continue;
                if (wa != wb and wa.as.wire.net != null and wa.as.wire.net == wb.as.wire.net) s.ctx.fail("the wires of two sides of indexing tunnel {d} share a net", .{o.oid});
            }
        }
    }
};

const basic_snippet = "/rcpacini__LabVIEW-VI-Snippet/Examples/Snippets/basic.png";

const basic_segments = [_][2]lw.tree.Point{
    .{ .{ .h = 74, .v = 9 }, .{ .h = 102, .v = 9 } },
    .{ .{ .h = 102, .v = 9 }, .{ .h = 102, .v = 21 } },
    .{ .{ .h = 102, .v = 21 }, .{ .h = 117, .v = 21 } },
    .{ .{ .h = 74, .v = 43 }, .{ .h = 102, .v = 43 } },
    .{ .{ .h = 102, .v = 43 }, .{ .h = 102, .v = 31 } },
    .{ .{ .h = 102, .v = 31 }, .{ .h = 117, .v = 31 } },
    .{ .{ .h = 127, .v = 26 }, .{ .h = 159, .v = 26 } },
};

const BasicRoutes = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,
    at: usize = 0,

    pub fn object(s: *BasicRoutes, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        for (o.as.wire.segments.items()) |g| {
            defer s.at += 1;
            if (s.at >= basic_segments.len) return s.ctx.fail("more than {d} segments", .{basic_segments.len});
            const want = basic_segments[s.at];
            if (!std.meta.eql(g.from, want[0]) or !std.meta.eql(g.to, want[1])) s.ctx.fail("segment {d} runs {d},{d} to {d},{d}, not {d},{d} to {d},{d}", .{ s.at, g.from.h, g.from.v, g.to.h, g.to.v, want[0].h, want[0].v, want[1].h, want[1].v });
        }
    }
};

fn basicRoutes(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!std.mem.endsWith(u8, ctx.path, basic_snippet) or doc.block_diagram == null) return ctx.skip();
    var v: BasicRoutes = .{ .ctx = ctx, .doc = doc };
    walk(doc, &v);
    if (v.at != basic_segments.len) ctx.fail("{d} segments, not {d}", .{ v.at, basic_segments.len });
}

const PaneMembers = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *PaneMembers, o: *const lw.tree.Object) void {
        if (o.class != .pane or o.owner == null or !law.inHeap(s.doc.block_diagram.?, o)) return;
        const a = o.area;
        if (@as(i32, a.right) - a.left <= collapsed or @as(i32, a.bottom) - a.top <= collapsed) return;
        for (o.as.pane.objects.items()) |m| {
            if (m.class == .chrome or std.meta.eql(m.bounds, lw.tree.Rect{})) continue;
            const b = m.area;
            if (b.left < a.left or b.top < a.top or b.right > a.right or b.bottom > a.bottom) s.ctx.fail("member {d} of pane {d} lies at {any}, outside {any}", .{ m.oid, o.oid, b, a });
        }
    }
};

const collapsed = 32;

pub const laws = [_]law.Spec{
    .{ .name = "diagram_pane_members_from_corner", .statement = "the bounded members of a pane of a block diagram, decorations aside, laid out so that the least of their tops and lefts is the pane's top left, lie inside the pane where it is wider and taller than 32", .check = .{ .document = check(PaneMembers) }, .expect = .{ .documents = 12, .violations = 22, .reason = "22 members of 12 documents that pass the right or bottom edge of their pane" } },
    .{ .name = "signal_depths_count_dimensions", .statement = "the depth of the lastSignalKind of a wire that carries a type less the depth of a scalar of its code is the count of dimensions of the type", .check = .{ .document = check(DepthsCount) }, .expect = .{ .documents = 410, .violations = 1541, .reason = "1263 wires record one dimension and carry no array, and 278 others record a count other than their type's; what LabVIEW last drew a wire as is not kept in step with its type" } },
    .{ .name = "primitives_square", .statement = "the node of every built-in function is as wide and as tall as `catalog.primitive_side`", .check = .{ .document = check(Square) } },
    .{ .name = "primitives_named", .statement = "the catalog names every built-in function a node calls", .check = .{ .document = check(Named) }, .expect = .{ .documents = 362, .violations = 526, .reason = "526 nodes of 46 built-in functions that the catalog does not name yet" } },
    .{ .name = "paths_close", .statement = "the path of a wire walked from the attach of its first end ends at the attach of its second", .check = .{ .document = check(PathsClose) }, .expect = .{ .documents = 430, .violations = 863, .reason = "408 paths from constants, 331 from feedback nodes (class 0x144) and 79 from shared library calls, whose first point no rule found places, 12 from terminals of built-in functions, 12 from Scan From String, 10 others, and 11 paths that turn other than positive or negative" } },
    .{ .name = "trees_reach_ends", .statement = "a leaf of the tree of a walked wire meets each of its ends that is placed", .check = .{ .document = check(TreesReach) }, .expect = .{ .documents = 581, .violations = 1565, .reason = "680 ends of trees from shared library calls, 57 from constants and 71 from feedback nodes (class 0x144), whose first point no rule found places and is not found from the other ends alone, 458 of trees that store marks, 61 of trees from terminals of built-in functions and 238 of trees from other terminals" } },
    .{ .name = "routes_walked", .statement = "every wire with a route and a placed first end has segments", .check = .{ .document = check(Walked) }, .expect = .{ .documents = 480, .violations = 1084, .reason = "1073 trees that store marks and turn by unknown_2, and 11 paths that turn other than positive or negative" } },
    .{ .name = "ends_on_segments", .statement = "every end of a wire lies at the start of the wire's first segment, for its first end, or at the end of the segment it names, and is one of the wire's ends", .check = .{ .document = check(EndsOnSegments) } },
    .{ .name = "wire_depth_in_range", .statement = "every wire that records a lastSignalKind records a depth from 1 to 6", .check = .{ .document = check(Depths) }, .expect = .{ .documents = 2, .violations = 2, .reason = "two DCAF editor VIs each carry a wire whose lastSignalKind gives depth 7" } },
    .{ .name = "indexing_splits_nets", .statement = "the wires of the sides of a tunnel whose indexer indexes are in different nets", .check = .{ .document = check(Indexing) } },
    .{ .name = "basic_snippet_routes", .statement = "the wires of the snippet basic.png run along the segments pinned for it, from the attach of their first end to that of their last", .check = .{ .document = basicRoutes } },
    .{ .name = "segments_axis_aligned", .statement = "every segment of a wire is horizontal or vertical", .check = .{ .document = check(AxisAligned) } },
    .{ .name = "routes_read", .statement = "every compressedWireTable of a wire is read as its route, one that encode writes back to the same bytes", .check = .{ .document = check(RoutesRead) }, .expect = .{ .documents = 1, .violations = 2, .reason = "the 2 broken wires of a snippet whose tables hold more lengths than runs" } },
    .{ .name = "route_shapes_fit_ends", .statement = "a wire whose route is a point or a path has two ends, and one whose route is a tree three or more", .check = .{ .document = check(RouteShapes) }, .expect = .{ .documents = 8, .violations = 15, .reason = "10 wires of one end whose route is a tree, in 6 documents, and 5 wires of two ends, in 2 documents, whose route is a tree that stores marks" } },
};
