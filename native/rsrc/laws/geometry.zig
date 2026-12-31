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
fn walk(vi: *const lw.Vi, visit: anytype) void {
    if (vi.block_diagram.root) |root| Walk(@TypeOf(visit)).object(visit, root);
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
                .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .type, .data => {},
            }
        }
    };
}

fn check(T: type) fn (*Ctx, *const lw.Doc, *const lw.Vi) void {
    return struct {
        fn run(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
            if (vi.block_diagram.root == null) return ctx.skip();
            var v: T = .{ .ctx = ctx, .vi = vi };
            walk(vi, &v);
        }
    }.run;
}

/// DRAFT: The side of the icon an Express VI draws, and how far below its rows, or its header where it shows none,
/// its node ends.
const express_icon_side = 32;
const express_grip = 9;

fn restRect(o: *const lw.tree.Object, id: lw.catalog.FieldId) ?lw.tree.Rect {
    for (o.rest.items()) |f| {
        if (f.id == id and f.value.kind == .rect) return f.value.as.rect;
    }
    return null;
}

fn moved(r: lw.tree.Rect, by: lw.tree.Rect) lw.tree.Rect {
    return .{ .top = r.top - by.top, .left = r.left - by.left, .bottom = r.bottom - by.top, .right = r.right - by.left };
}

const ExpressParts = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *ExpressParts, o: *const lw.tree.Object) void {
        if (o.kind != .express_vi_part) return;
        s.ctx.judged += 1;
        const n = o.owner orelse return s.ctx.fail("express part {d} has no owner", .{o.oid});
        if (n.kind != .sub_vi or o.held_in != @as(lw.catalog.FieldId, @fromBackingInt(0x07d))) return s.ctx.fail("express part {d} is held in field 0x{x} of {t}", .{ o.oid, @backingInt(o.held_in), n.class });
        const v = s.vi.version orelse return;
        const by: lw.tree.Rect = if (v.major < 8 or (v.major == 8 and v.minor < 6)) n.bounds else .{};
        const b = n.bounds;
        const w = b.right - b.left;
        const icon = moved(o.as.express_vi_part.icon_bounds, by);
        if (icon.right - icon.left != express_icon_side or icon.bottom - icon.top != express_icon_side or icon.left != @divFloor(w - express_icon_side, 2)) s.ctx.fail("express part {d}: icon {any} in a node {d} wide", .{ o.oid, icon, w });
        const header = moved(o.as.express_vi_part.header_bounds, by);
        if (header.top != 0 or header.left != 0 or header.right != w or icon.top < header.top or icon.bottom > header.bottom) s.ctx.fail("express part {d}: header {any} holding icon {any} in a node {d} wide", .{ o.oid, header, icon, w });
        var first: ?i32 = null;
        var last: i32 = 0;
        for (n.as.node.terminals.items()) |h| {
            if (h.kind != .terminal_holder or !h.obj_flags.terminal_holder.node_row) continue;
            const t = h.as.terminal_holder.area;
            first = @min(first orelse t.top, t.top);
            last = @max(last, @as(i32, t.bottom) - n.area.top);
        }
        const height = b.bottom - b.top;
        const top = (first orelse {
            if (height != header.bottom + express_grip) s.ctx.fail("express part {d}: a node {d} tall with no rows below a header {any}", .{ o.oid, height, header });
            return;
        }) - n.area.top;
        const rows = moved(restRect(o, .rows_bounds) orelse return s.ctx.fail("express part {d} stores no rows", .{o.oid}), by);
        if (rows.top != top or rows.bottom != last or rows.left != 0 or rows.right != w or header.bottom != top + 1 or height != rows.bottom + express_grip) s.ctx.fail("express part {d}: header {any}, rows {any} for rows {d} to {d} of a node {d} tall", .{ o.oid, header, rows, top, last, height });
    }
};

const RoutesRead = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *RoutesRead, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        for (o.rest.items()) |f| {
            if (f.id == .compressed_wire_table) s.ctx.fail("wire {d} keeps a compressed_wire_table of {d} bytes in rest", .{ o.oid, f.value.as.bytes.len });
        }
        if (!route.fits(o.as.wire.compressed_wire_table)) s.ctx.fail("the route of wire {d} is no route encode writes", .{o.oid});
    }
};

const RouteShapes = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *RouteShapes, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        const ends = w.terminals.len;
        const ok = switch (w.compressed_wire_table.shape) {
            .none => true,
            .point, .path => ends == 2,
            .tree => ends >= 3,
        };
        if (!ok) s.ctx.fail("wire {d} of {d} ends has a route of shape {t}{s}", .{ o.oid, ends, w.compressed_wire_table.shape, if (w.compressed_wire_table.marks.len != 0) " with marks" else "" });
    }
};

fn placed(t: *const lw.tree.Object) bool {
    const a = t.as.terminal_holder.area;
    return a.right != a.left or a.bottom != a.top;
}

fn partClass(t: *const lw.tree.Object) []const u8 {
    if (t.class == .panel_terminal) return "panel_terminal";
    const d = t.as.terminal_holder.dco_ref orelse return "none";
    return @tagName(d.class);
}

const PathsClose = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *PathsClose, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        if (w.compressed_wire_table.shape != .path or w.terminals.len != 2) return;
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
    vi: *const lw.Vi,

    pub fn object(s: *TreesReach, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        if (w.compressed_wire_table.shape != .tree or w.segments.len == 0) return;
        for (w.terminals.items()[1..]) |end| {
            const t = end orelse continue;
            if (!placed(t)) continue;
            for (w.ends.items()) |e| {
                if (e.terminal == t) break;
            } else s.ctx.fail("no leaf of the tree of wire {d} from {s}{s} meets its end {d}, a part of class {s}", .{ o.oid, partClass(w.terminals.items()[0].?), if (w.compressed_wire_table.marks.len != 0) " with marks" else "", t.oid, partClass(t) });
        }
    }
};

const Walked = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *Walked, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        const r = w.compressed_wire_table;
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

/// DRAFT: The places in the turns of route `r` of the points between its runs that its marks name.
fn marked(r: lw.geometry.Route, buf: []usize) []usize {
    var at: usize = 0;
    var n: usize = 0;
    for (r.marks.items(), 0..) |m, i| {
        at += m + @intFromBool(i > 0);
        if (n < buf.len) {
            buf[n] = at;
            n += 1;
        }
    }
    return buf[0..n];
}

const max_marks = 256;

const MarksMeetEnds = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *MarksMeetEnds, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        const r = w.compressed_wire_table;
        if (r.shape != .tree or w.segments.len == 0) return;
        var buf: [max_marks]usize = undefined;
        for (marked(r, &buf)) |k| {
            s.ctx.judged += 1;
            if (k >= w.segments.len) {
                s.ctx.fail("a mark of wire {d} names point {d} of {d} runs", .{ o.oid, k, w.segments.len });
                continue;
            }
            const p = w.segments.items()[k].to;
            for (w.terminals.items()) |end| {
                const t = end orelse continue;
                if (placed(t) and std.meta.eql(t.as.terminal_holder.attach, p)) break;
            } else s.ctx.fail("no end of wire {d} meets the point {d} its marks name", .{ o.oid, k });
        }
    }
};

const StraightAtMarks = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *StraightAtMarks, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const r = o.as.wire.compressed_wire_table;
        if (r.shape != .tree) return;
        var buf: [max_marks]usize = undefined;
        const at = marked(r, &buf);
        for (r.turns.items(), 0..) |t, k| {
            if (t == .straight and std.mem.findScalar(usize, at, k) == null) s.ctx.fail("the tree of wire {d} goes straight at point {d}, which its marks do not name", .{ o.oid, k });
        }
    }
};

const AxisAligned = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *AxisAligned, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        for (o.as.wire.segments.items()) |g| {
            if (g.from.v != g.to.v and g.from.h != g.to.h) s.ctx.fail("a segment of wire {d} is neither horizontal nor vertical", .{o.oid});
        }
    }
};

const EndsOnSegments = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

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
    vi: *const lw.Vi,

    pub fn object(s: *Depths, o: *const lw.tree.Object) void {
        if (o.class != .signal) return;
        const k = o.as.wire.last_signal_kind;
        if (@as(u16, @bitCast(k)) == 0) return;
        const depth = k.depth;
        if (depth < 1 or depth > max_depth) s.ctx.fail("wire {d} records depth {d}", .{ o.oid, depth });
    }
};

const DepthsCount = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *DepthsCount, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        const dims = w.last_signal_kind.dimensions() orelse return;
        const t = lw.types.resolved((w.type orelse return).*);
        const held: usize = if (t.code == .array) t.as.array.dimensions.len else 0;
        if (dims != held) s.ctx.fail("wire {d} records {d} dimensions and carries {d}", .{ o.oid, dims, held });
    }
};

const Square = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *Square, o: *const lw.tree.Object) void {
        if (o.kind != .primitive) return;
        const side = lw.catalog.primitive_side;
        if (o.bounds.right -% o.bounds.left != side or o.bounds.bottom -% o.bounds.top != side) s.ctx.fail("the node {d} of built-in function {d} is not {d} by {d}", .{ o.oid, o.as.primitive.prim_res_id, side, side });
    }
};

const ElementCells = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *ElementCells, o: *const lw.tree.Object) void {
        if (o.class != .array or o.kind != .control) return;
        const k = o.owner orelse return;
        if (k.class != .constant) return;
        const e = (o.as.control.ddo_ref orelse return).area;
        const w = @as(i32, e.right) - e.left;
        const h = @as(i32, e.bottom) - e.top;
        if (w <= 0 or h <= 0) return;
        var grid: ?lw.tree.Rect = null;
        for (o.as.control.parts.items()) |p| {
            const g = p.area;
            if (p.class != .chrome or g.left > e.left or g.top > e.top or g.right < e.right or g.bottom < e.bottom) continue;
            if (grid == null or area(g) < area(grid.?)) grid = g;
        }
        const g = grid orelse return s.ctx.fail("no decoration of array {d} holds its element", .{o.oid});
        const sides = [4]i32{ e.left - g.left, e.top - g.top, g.right - e.right, g.bottom - e.bottom };
        const steps = [4]i32{ w, h, w, h };
        for (sides, steps) |d, step| {
            if (@rem(d, step) != 0) return s.ctx.fail("the element of array {d}, {d} by {d}, lies {any} in from the sides of the smallest decoration holding it", .{ o.oid, w, h, sides });
        }
    }

    fn area(r: lw.tree.Rect) i64 {
        return (@as(i64, r.right) - r.left) * (@as(i64, r.bottom) - r.top);
    }
};

const Named = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *Named, o: *const lw.tree.Object) void {
        if (o.kind != .primitive) return;
        const id = o.as.primitive.prim_res_id;
        for (lw.catalog.primitives) |p| {
            if (p.id == id) return;
        }
        s.ctx.fail("built-in function {d} has no name", .{id});
    }
};

const Indexing = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *Indexing, o: *const lw.tree.Object) void {
        if (o.kind != .tunnel) return;
        if (!o.as.tunnel.indexes) return;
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
    vi: *const lw.Vi,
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

fn basicRoutes(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (!std.mem.endsWith(u8, ctx.path, basic_snippet) or vi.block_diagram.root == null) return ctx.skip();
    var v: BasicRoutes = .{ .ctx = ctx, .vi = vi };
    walk(vi, &v);
    if (v.at != basic_segments.len) ctx.fail("{d} segments, not {d}", .{ v.at, basic_segments.len });
}

const PaneMembers = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *PaneMembers, o: *const lw.tree.Object) void {
        if (o.class != .pane or o.owner == null or !law.inHeap(s.vi.block_diagram.root.?, o)) return;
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

const ConstantFrames = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *ConstantFrames, o: *const lw.tree.Object) void {
        if (o.kind != .constant) return;
        var c = o.as.constant.ddo_ref orelse return;
        while (c.class == .type_definition) c = for (c.children.items()) |x| {
            if (x.kind == .control) break x;
        } else return s.ctx.fail("the type definition of constant {d} holds no control", .{o.oid});
        var frames: usize = 0;
        var others: usize = 0;
        for (c.children.items()) |p| {
            if (!p.kind.is(lw.tree.Part)) continue;
            frames += @intFromBool(p.as.part.part_role == .frame);
            others += @intFromBool(p.as.part.part_role != .label);
        }
        const want: usize = if (c.class == .boolean or others == 0) 0 else 1;
        if (frames != want) s.ctx.fail("the {t} of constant {d} holds {d} parts of role frame", .{ c.class, o.oid, frames });
    }
};

pub const laws = [_]law.Spec{
    .{ .name = "diagram_pane_members_from_corner", .statement = "the bounded members of a pane of a block diagram, decorations aside, laid out so that the least of their tops and lefts is the pane's top left, lie inside the pane where it is wider and taller than 32", .check = .{ .vi = check(PaneMembers) }, .expect = .{ .documents = 12, .violations = 22, .reason = "members that pass the right or bottom edge of their pane; the cause is not established" } },
    .{ .name = "signal_depths_count_dimensions", .statement = "the depth of the last_signal_kind of a wire that carries a type less the depth of a scalar of its code is the count of dimensions of the type", .check = .{ .vi = check(DepthsCount) }, .expect = .{ .documents = 410, .violations = 1541, .reason = "what LabVIEW last drew a wire as is not kept in step with its type: wires record one dimension and carry no array, or record a count other than their type's" } },
    .{ .name = "array_constant_cells", .statement = "the element of an array under a constant lies in the smallest of the array's decorations that holds its box a whole number of its widths in from the left and the right of that decoration and a whole number of its heights in from the top and the bottom", .check = .{ .vi = check(ElementCells) }, .expect = .{ .documents = 49, .violations = 62, .reason = "arrays whose element lies a further pixel or few in from the left or the top of that decoration; their cells lie on the lattice of the element" } },
    .{ .name = "primitives_square", .statement = "the node of every built-in function is as wide and as tall as `catalog.primitive_side`", .check = .{ .vi = check(Square) } },
    .{ .name = "express_parts_frame_nodes", .statement = "the express part of a call of an Express VI is held in its field 0x07d; from the node's top left, or in a file before LabVIEW 8.6 in the coordinates of the node's bounds, its icon_bounds are 32 pixels square, centered across the node, inside its header_bounds, which span the node's width from its top; its rows_bounds span the areas of the terminals drawn as rows and the node's width, the header ending one pixel below the top of the first row; and the node ends 9 pixels below its rows, or below its header where it shows none", .check = .{ .vi = check(ExpressParts) }, .expect = .{ .documents = 8, .violations = 8, .reason = "express parts of files of LabVIEW 8.5, whose terminals drawn as rows have areas that lie the top of the node further down than their rows_bounds: their bounds, in the coordinates of the node's bounds, moved by the node's again" } },
    .{ .name = "primitives_named", .statement = "the catalog names every built-in function a node calls", .check = .{ .vi = check(Named) }, .expect = .{ .documents = 299, .violations = 410, .reason = "nodes of built-in functions that the catalog does not name yet" } },
    .{ .name = "constant_frames", .statement = "the control that shows the value of a constant, or the control its type definition holds, holds exactly one part of role frame, unless it is a Boolean, which holds none, or holds no part but its label", .check = .{ .vi = check(ConstantFrames) } },
    .{ .name = "paths_close", .statement = "the path of a wire walked from the attach of its first end ends at the attach of its second", .check = .{ .vi = check(PathsClose) }, .expect = .{ .documents = 18, .violations = 20, .reason = "paths from terminals of built-in functions; from icon constants whose frame is larger than their area and numeric constants whose increment arrows lie left of their area; and a few others, the cause not established" } },
    .{ .name = "trees_reach_ends", .statement = "a leaf of the tree of a walked wire meets each of its ends that is placed", .check = .{ .vi = check(TreesReach) }, .expect = .{ .documents = 145, .violations = 314, .reason = "ends of trees from constants and feedback nodes (class 0x144) whose first point no rule found places and is not found from the other ends alone, ends of trees that store marks, and ends of trees from terminals whose attach is not established" } },
    .{ .name = "routes_walked", .statement = "every wire with a route and a placed first end has segments", .check = .{ .vi = check(Walked) } },
    .{ .name = "ends_on_segments", .statement = "every end of a wire lies at the start of the wire's first segment, for its first end, or at the end of the segment it names, and is one of the wire's ends", .check = .{ .vi = check(EndsOnSegments) } },
    .{ .name = "wire_depth_in_range", .statement = "every wire that records a last_signal_kind records a depth from 1 to 6", .check = .{ .vi = check(Depths) }, .expect = .{ .documents = 2, .violations = 2, .reason = "wires whose last_signal_kind gives depth 7, which no rule explains yet" } },
    .{ .name = "indexing_splits_nets", .statement = "the wires of the sides of a tunnel whose indexer indexes are in different nets", .check = .{ .vi = check(Indexing) } },
    .{ .name = "basic_snippet_routes", .statement = "the wires of the snippet basic.png run along the segments pinned for it, from the attach of their first end to that of their last", .check = .{ .vi = basicRoutes } },
    .{ .name = "marks_meet_ends", .statement = "each point between the runs of a walked tree that its marks name, the first after as many runs as the first mark and each other one run more than its mark after the one before, is where an end of the wire meets it", .check = .{ .vi = check(MarksMeetEnds) }, .expect = .{ .documents = 8, .violations = 14, .reason = "points that no end is found to meet; the cause is not established" } },
    .{ .name = "routes_straight_at_marks", .statement = "a tree goes straight on between two runs only at a point its marks name", .check = .{ .vi = check(StraightAtMarks) } },
    .{ .name = "segments_axis_aligned", .statement = "every segment of a wire is horizontal or vertical", .check = .{ .vi = check(AxisAligned) } },
    .{ .name = "routes_read", .statement = "every compressed_wire_table of a wire is read as its route, one that encode writes back to the same bytes", .check = .{ .vi = check(RoutesRead) }, .expect = .{ .documents = 1, .violations = 2, .reason = "broken wires whose tables hold more lengths than runs" } },
    .{ .name = "route_shapes_fit_ends", .statement = "a wire whose route is a point or a path has two ends, and one whose route is a tree three or more", .check = .{ .vi = check(RouteShapes) }, .expect = .{ .documents = 8, .violations = 15, .reason = "wires of one end whose route is a tree, and wires of two ends whose route is a tree that stores marks; the cause is not established" } },
};
