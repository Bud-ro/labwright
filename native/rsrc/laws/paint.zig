//! DRAFT: The laws of what a viewer paints of a front panel and a block diagram, and the geometry it rests on.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;
const heap = internal.rsrc.heap;

/// DRAFT: The root and the paint of the front panel and of the block diagram of `vi`.
fn heaps(vi: *const lw.Vi) [2]struct { ?*const lw.tree.Object, []const lw.geometry.Paint } {
    return .{ .{ vi.front_panel.root, vi.front_panel.paint.items() }, .{ vi.block_diagram.root, vi.block_diagram.paint.items() } };
}

fn rowsInHeap(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    for (heaps(vi)) |h| {
        const root = h[0] orelse continue;
        for (h[1], 0..) |p, k| {
            if (!law.inHeap(root, p.object)) ctx.fail("row {d} paints object {d}, of another heap", .{ k, p.object.oid });
            if (p.target) |t| {
                if (!law.inHeap(root, t)) ctx.fail("the arrow of row {d} points at object {d}, of another heap", .{ k, t.oid });
            }
        }
    }
}

fn rowsSayWhat(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    for (heaps(vi)) |h| {
        for (h[1], 0..) |p, k| {
            const o = p.object;
            if (o.class == .signal and p.part == .whole and !std.meta.eql(p.rect, lw.tree.Rect{})) ctx.fail("row {d} paints wire {d} at a rect that is not empty", .{ k, o.oid });
            if (p.wire != null and !p.flags.wire_terminal and !boxOfTerminal(h[1][0..k], p)) ctx.fail("row {d} of object {d}, no wire terminal nor a row of its box, names a wire", .{ k, o.oid });
            if (p.flags.glyph and !o.kind.is(lw.tree.Terminal)) ctx.fail("row {d} paints object {d} of class {t}, which is no terminal, as a glyph", .{ k, o.oid, o.class });
            if ((p.target != null) != (p.part == .arrow)) ctx.fail("row {d} of part {t} names a target {}", .{ k, p.part, p.target != null });
        }
    }
}

/// DRAFT: Whether `p` is a fill or pattern of the box of a wire terminal: one of the rows of its object that directly
/// follow the whole row of the wire terminal in `before`.
fn boxOfTerminal(before: []const lw.geometry.Paint, p: lw.geometry.Paint) bool {
    if (p.part != .fill and p.part != .pattern) return false;
    var k = before.len;
    while (k > 0) : (k -= 1) {
        const q = before[k - 1];
        if (q.object != p.object) return false;
        if (q.part == .whole) return q.flags.wire_terminal;
    }
    return false;
}

fn selectorStrips(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    const d = &vi.block_diagram;
    if (d.root == null) return ctx.skip();
    for (d.paint.items(), 0..) |p, k| {
        if (p.part != .fill or p.object.class != .case_selector_label) continue;
        const owner = p.object.owner orelse return ctx.fail("fill row {d} paints a root", .{k});
        const structure = switch (owner.kind) {
            .structure, .loop, .flat_sequence, .case_structure, .in_place_element_structure => true,
            else => false,
        };
        if (!structure) ctx.fail("fill row {d} paints selector label {d}, held by one of class {t}", .{ k, p.object.oid, owner.class });
    }
}

fn hiddenLabels(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    for (heaps(vi)) |h| {
        for (h[1], 0..) |p, k| {
            if (p.object.class == .text_label and p.object.obj_flags.label.hidden) ctx.fail("row {d} of part {t} paints label {d}, which is hidden", .{ k, p.part, p.object.oid });
        }
    }
}

fn holds(outer: lw.tree.Rect, inner: lw.tree.Rect) bool {
    return outer.left <= inner.left and outer.top <= inner.top and outer.right >= inner.right and outer.bottom >= inner.bottom;
}

fn underConstant(o: *const lw.tree.Object) bool {
    var at = o.owner;
    while (at) |x| : (at = x.owner) {
        if (x.class == .constant) return true;
    }
    return false;
}

fn firstLabel(found: *?*const lw.tree.Object, o: *const lw.tree.Object) void {
    if (found.* != null or o.class != .text_label) return;
    if (std.mem.trim(u8, o.as.part.text_rec_field.text.items(), &std.ascii.whitespace).len != 0) found.* = o;
}

fn constantBodies(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    const d = &vi.block_diagram;
    if (d.root == null) return ctx.skip();
    for (d.paint.items(), 0..) |p, k| {
        const o = p.object;
        if (p.part != .whole or p.flags.glyph or p.flags.wire_terminal or std.meta.eql(o.bounds, lw.tree.Rect{}) or !underConstant(o)) continue;
        var found: ?*const lw.tree.Object = null;
        heap.eachChild(o, &found, firstLabel);
        const label = found orelse continue;
        if (label.obj_flags.label.hidden or !holds(o.area, label.area)) continue;
        const l = label.area;
        const r = p.rect;
        const hull: lw.tree.Rect = .{ .top = @min(r.top, l.top), .left = @min(r.left, l.left), .bottom = @max(r.bottom, l.bottom), .right = @max(r.right, l.right) };
        if (!std.meta.eql(hull, o.area)) ctx.fail("row {d} paints object {d} at {any}, which with its label spans {any}, not its area {any}", .{ k, o.oid, r, hull, o.area });
    }
}

const PaneWalk = struct {
    ctx: *Ctx,
    painted: []const *const lw.tree.Object,

    fn object(w: *const PaneWalk, o: *const lw.tree.Object) void {
        if (std.mem.findScalar(*const lw.tree.Object, w.painted, o) != null) w.ctx.fail("object {d}, under a member outside its pane, is painted", .{o.oid});
        heap.eachChild(o, w, object);
    }
};

fn paneMembers(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    const d = &vi.block_diagram;
    const root = d.root orelse return ctx.skip();
    var painted: std.ArrayList(*const lw.tree.Object) = .empty;
    defer painted.deinit(ctx.gpa);
    var walk: Stack = .{ .gpa = ctx.gpa };
    defer walk.list.deinit(ctx.gpa);
    walk.push(root);
    while (walk.list.pop()) |o| {
        heap.eachChild(o, &walk, Stack.push);
        if (o.class != .pane) continue;
        for (o.as.pane.objects.items()) |m| {
            if (m.class == .chrome or std.meta.eql(m.bounds, lw.tree.Rect{}) or holds(o.area, m.area)) continue;
            if (painted.items.len == 0) {
                for (d.paint.items()) |p| painted.append(ctx.gpa, p.object) catch law.oom();
            }
            const w: PaneWalk = .{ .ctx = ctx, .painted = painted.items };
            w.object(m);
        }
    }
}

const Stack = struct {
    gpa: std.mem.Allocator,
    list: std.ArrayList(*const lw.tree.Object) = .empty,

    fn push(s: *Stack, o: *const lw.tree.Object) void {
        s.list.append(s.gpa, o) catch law.oom();
    }
};

fn touches(a: lw.tree.Rect, b: lw.tree.Rect) bool {
    return !(a.right < b.left or a.left > b.right or a.bottom < b.top or a.top > b.bottom);
}

fn arrows(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    const d = &vi.block_diagram;
    if (d.root == null) return ctx.skip();
    for (d.paint.items()) |p| {
        if (p.part != .arrow) continue;
        const label = p.object;
        const arrow = label.as.label.attachment_ref.?;
        const target = p.target.?;
        if (arrow.class != .attachment_arrow or std.meta.eql(target.bounds, lw.tree.Rect{})) continue;
        const at: lw.tree.Rect = .{ .top = arrow.bounds.top +% label.area.top, .left = arrow.bounds.left +% label.area.left, .bottom = arrow.bounds.bottom +% label.area.top, .right = arrow.bounds.right +% label.area.left };
        if (!touches(at, label.area) or !touches(at, target.area)) ctx.fail("the arrow of label {d} at {any} touches not both the label and object {d}", .{ label.oid, at, target.oid });
    }
}

fn itemTexts(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    for (heaps(vi)) |h| {
        for (h[1], 0..) |p, k| {
            if (p.part != .text or p.object.class != .item_list) continue;
            ctx.judged += 1;
            const items = p.object.as.part.buf_value.items();
            const at = p.object.as.part.index;
            if (at < 0 or at >= items.len) {
                ctx.fail("row {d} paints item list {d}, whose index {d} names none of its {d} items", .{ k, p.object.oid, at, items.len });
                continue;
            }
            if (!std.mem.eql(u8, p.text.items(), items[@intCast(at)].items())) ctx.fail("row {d} paints item list {d} with a text other than the item its index names", .{ k, p.object.oid });
        }
    }
    if (ctx.judged == 0) ctx.skip();
}

pub const laws = [_]law.Spec{
    .{ .name = "item_lists_show_their_item", .statement = "the index of each item list the paint list states as text names one of its items, and the row's text is that item", .check = .{ .vi = itemTexts } },
    .{ .name = "paint_rows_in_heap", .statement = "every row of a heap's paint names an object of that heap, and every arrow a target of that heap", .check = .{ .vi = rowsInHeap } },
    .{ .name = "paint_rows_say_what", .statement = "a row names a wire only when it is the whole row of a wire terminal or a fill or pattern of its box that follows it, and the whole row of a wire has an empty rect; it paints a glyph only of a terminal, and names a target exactly when it is an arrow", .check = .{ .vi = rowsSayWhat } },
    .{ .name = "selector_strips_on_structures", .statement = "a fill row paints a selector label only where a structure holds it", .check = .{ .vi = selectorStrips } },
    .{ .name = "hidden_labels_unpainted", .statement = "no row paints a text label flagged hidden", .check = .{ .vi = hiddenLabels } },
    .{ .name = "constant_bodies_beside_labels", .statement = "an object under a constant whose shown label lies inside its area is painted at a rect that with that label spans exactly that area", .check = .{ .vi = constantBodies }, .expect = .{ .documents = 100, .violations = 138, .reason = "arrays, many of them members of cluster constants, whose label and the other objects they hold do not reach their edges" } },
    .{ .name = "diagram_pane_members_inside", .statement = "nothing under a bounded member of a pane of a block diagram, decorations aside, that does not lie inside the pane is painted", .check = .{ .vi = paneMembers } },
    .{ .name = "attachment_arrows_from_labels", .statement = "an attachment arrow a label of a block diagram is painted with lies, at its bounds added to the label's top left, where it touches the label and the bounded object it points at", .check = .{ .vi = arrows } },
};
