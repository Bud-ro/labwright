//! DRAFT: The laws of the geometry of a block diagram: the routes of its wires.

const internal = @import("labwright_rsrc_next");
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

pub const laws = [_]law.Spec{
    .{ .name = "routes_read", .statement = "every compressedWireTable of a wire is read as its route, one that encode writes back to the same bytes", .check = .{ .document = check(RoutesRead) }, .expect = .{ .documents = 1, .violations = 2, .reason = "the 2 broken wires of a snippet whose tables hold more lengths than runs" } },
    .{ .name = "route_shapes_fit_ends", .statement = "a wire whose route is a point or a path has two ends, and one whose route is a tree three or more", .check = .{ .document = check(RouteShapes) }, .expect = .{ .documents = 8, .violations = 15, .reason = "10 wires of one end whose route is a tree, in 6 documents, and 5 wires of two ends, in 2 documents, whose route is a tree that stores marks" } },
};
