const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const route = @import("route.zig");
const attach = @import("attach.zig");
const wires = @import("wires.zig");
const cat = @import("heap_catalogue.zig");
const Ctx = graph.Ctx;
const Rect = graph.Rect;
const Point = route.Point;
const Role = cat.Role;
const class = graph.class;
const gpa = doc_file.gpa;
const none = rows.none;

const exact_max = 16;
const container_min = 17;
const three_points = 3;
const four_points = 4;

pub fn wrapRects(c: *const Ctx, shell: u32, out: *std.ArrayList(Rect)) error{OutOfMemory}!void {
    var it = c.children(shell);
    wraps: while (it.next()) |w| {
        if (c.code(w) != class.chrome) continue;
        const wrap = c.bounds(w) orelse continue;
        var others = c.children(shell);
        while (others.next()) |k| {
            const b = c.bounds(k) orelse continue;
            if (k != w and c.code(k) == class.chrome and contains(b, wrap) and !contains(wrap, b)) continue :wraps;
            if (c.code(k) == class.numeric and contains(wrap, b) and area(wrap) < largestContainerArea(c, shell, b)) continue :wraps;
        }
        try out.append(gpa, wrap);
    }
}

fn contains(outer: Rect, inner: Rect) bool {
    return outer.left <= inner.left and outer.top <= inner.top and outer.right >= inner.right and outer.bottom >= inner.bottom;
}

fn area(r: Rect) i64 {
    return @as(i64, r.width()) * r.height();
}

fn largestContainerArea(c: *const Ctx, shell: u32, part: Rect) i64 {
    var best: i64 = -1;
    var it = c.children(shell);
    while (it.next()) |k| {
        if (c.code(k) != class.chrome) continue;
        const b = c.bounds(k) orelse continue;
        if (contains(b, part)) best = @max(best, area(b));
    }
    return best;
}

fn holds(r: Rect, p: Point) bool {
    return p.x >= r.left and p.x < r.right and p.y >= r.top and p.y < r.bottom;
}

fn centre(r: Rect) Point {
    return .{ .x = @divFloor(r.left +% r.right, 2), .y = @divFloor(r.top +% r.bottom, 2) };
}

fn midpoint(r: Rect) Point {
    return .{ .x = r.left +% @divTrunc(r.right -% r.left, 2), .y = r.top +% @divTrunc(r.bottom -% r.top, 2) };
}

fn sign(v: i32) i32 {
    return if (v > 0) 1 else if (v < 0) -1 else 0;
}

const Heap = struct {
    cover: std.ArrayList(Rect) = .empty,
    icons: std.ArrayList(Rect) = .empty,
    furniture: std.ArrayList(Rect) = .empty,
    shells: std.ArrayList(u32) = .empty,

    fn deinit(h: *Heap) void {
        h.cover.deinit(gpa);
        h.icons.deinit(gpa);
        h.furniture.deinit(gpa);
        h.shells.deinit(gpa);
    }

    fn isIcon(h: *const Heap, r: ?Rect) bool {
        const b = r orelse return false;
        for (h.icons.items) |i| if (i.eql(b)) return true;
        return false;
    }
};

const Placement = wires.Placement;

const Tip = struct { end: usize = 0, placed: Placement = .route, behind: bool = false, heading: ?Point = null };

fn travel(from: Point, to: Point) Point {
    return .{ .x = sign(to.x -% from.x), .y = sign(to.y -% from.y) };
}

fn axisStep(horizontal: bool, s: i32) Point {
    return if (horizontal) .{ .x = s, .y = 0 } else .{ .x = 0, .y = s };
}

const Placer = struct {
    c: *const Ctx,
    x: *const attach.Index,
    w: *wires.Out,
    heap: *const Heap,
    wrap: *std.ArrayList(Rect),
    pts: std.ArrayList(Point) = .empty,
    legs: std.ArrayList(Point) = .empty,
    starts: std.ArrayList(u32) = .empty,
    tips: [2]Tip = .{ .{}, .{} },

    fn tipsAt(p: *Placer, first: usize, last: usize, placed: Placement) void {
        p.tips = .{ .{ .end = first, .placed = placed }, .{ .end = last, .placed = placed } };
    }

    fn end(p: *const Placer, wire: rows.Wire, i: usize) rows.WireEnd {
        return p.w.ends.items[wire.ends_first + i];
    }

    fn anchorOf(p: *const Placer, wire: rows.Wire, i: usize) ?Rect {
        const e = p.end(wire, i);
        return if (e.has & wires.EndHas.anchor != 0) rectOf(e.anchor) else null;
    }

    fn meetsOf(p: *const Placer, wire: rows.Wire, i: usize) ?Rect {
        const e = p.end(wire, i);
        return if (e.has & wires.EndHas.meets != 0) rectOf(e.meets) else null;
    }

    fn owner(p: *const Placer, e: u32) u32 {
        return if (e == none) none else p.c.parent(e);
    }

    fn inkEdge(p: *const Placer, object: u32, horizontal: bool, cross: i32, s: i32) ?i32 {
        if (object == none or attach.iconKey(p.c, object) == null) return null;
        const b = p.c.bounds(object) orelse return null;
        if (horizontal) {
            if (cross < b.top or cross >= b.bottom) return null;
            return if (s >= 0) b.left else b.right;
        }
        if (cross < b.left or cross >= b.right) return null;
        return if (s >= 0) b.top else b.bottom;
    }

    fn wireAttachPoint(p: *const Placer, e: u32) ?Point {
        if (e == none) return null;
        return p.x.pointFrom(p.x.attachRect(e), e);
    }

    fn startLeg(p: *Placer) error{OutOfMemory}!void {
        try p.starts.append(gpa, @intCast(p.legs.items.len));
    }

    fn leg(p: *Placer, points: []const Point) error{OutOfMemory}!void {
        try p.startLeg();
        try p.legs.appendSlice(gpa, points);
    }

    fn slideSlackHead(p: *Placer, wire: rows.Wire, slack: Point) void {
        const pts = p.pts.items;
        const t = p.x.primitiveTerminal(p.end(wire, 0).object);
        const tx: ?i32 = if (t) |q| q.x else null;
        const ty: ?i32 = if (t) |q| q.y else null;
        const head = pts[0];
        const slide: ?i32 = if (slack.x != 0) (if (tx) |v| v -% head.x else null) else (if (ty) |v| v -% head.y else null);
        const resolved = tx != null and ty != null and slide != null and slide.? *% (slack.x +% slack.y) >= 0 and
            (if (slack.x != 0) head.y == ty.? else head.x == tx.?);
        if (!resolved) {
            p.pts.clearRetainingCapacity();
            return;
        }
        const d: Point = if (slack.x != 0) .{ .x = slide.?, .y = 0 } else .{ .x = 0, .y = slide.? };
        for (pts[0 .. pts.len - 1]) |*q| q.* = .{ .x = q.x +% d.x, .y = q.y +% d.y };
    }

    fn reanchor(p: *Placer, wire: rows.Wire) void {
        var shift: ?Point = null;
        var conflict = false;
        if (wire.ends_count == 2) {
            const pts = p.pts.items;
            for ([_]struct { usize, Point }{ .{ 0, pts[0] }, .{ 1, pts[pts.len - 1] } }) |pair| {
                const e = p.end(wire, pair[0]).object;
                if (e == none or p.wireAttachPoint(e) != null) continue;
                const child = p.x.dcoChild(e) orelse continue;
                if (!child.centre.eql(pair[1])) continue;
                const t = p.x.primitiveAttach(e) orelse continue;
                const d: Point = .{ .x = t.x -% pair[1].x, .y = t.y -% pair[1].y };
                if (d.x == 0 and d.y == 0) continue;
                if (shift) |s| {
                    if (!s.eql(d)) conflict = true;
                } else shift = d;
            }
        }
        if (conflict) {
            p.pts.clearRetainingCapacity();
        } else if (shift) |d| {
            for (p.pts.items) |*q| q.* = .{ .x = q.x +% d.x, .y = q.y +% d.y };
        }
        const pts = p.pts.items;
        const source = p.anchorOf(wire, 0);
        if (pts.len >= 2 and p.heap.isIcon(source)) {
            const mid = centre(source.?);
            const head = pts[0];
            pts[0] = if (head.y == pts[1].y) .{ .x = mid.x, .y = head.y } else .{ .x = head.x, .y = mid.y };
            p.tips[0].placed = .centre;
        }
    }

    fn extendIntoSink(p: *Placer, wire: rows.Wire, path: wires.Path, sink: Rect) error{OutOfMemory}!void {
        const far = p.end(wire, wire.ends_count - 1).object;
        const farObj = if (far == none) none else p.c.boundedOwner(far);
        const pts = p.pts.items;
        const last = pts[pts.len - 1];
        if (path.closing) |step| {
            const horizontal = step.x != 0;
            const sgn = step.x +% step.y;
            const face = p.inkEdge(farObj, horizontal, if (horizontal) last.y else last.x, sgn);
            const from = if (horizontal) last.x else last.y;
            const ahead = if (face) |f| (f -% from) *% sgn > 0 else false;
            const at = if (ahead) face.? else from +% sgn;
            try p.pts.append(gpa, if (horizontal) .{ .x = at, .y = last.y } else .{ .x = last.x, .y = at });
            p.tips[1].placed = if (ahead) .face else .closing;
            if (!ahead) {
                const near = if (horizontal) (if (sgn > 0) sink.left else sink.right) else (if (sgn > 0) sink.top else sink.bottom);
                p.tips[1].behind = (near -% from) *% sgn <= 0;
            }
            return;
        }
        const mid = centre(sink);
        const prior = pts[pts.len - 2];
        if (last.y == prior.y) {
            const s: i32 = if (last.x >= prior.x) 1 else -1;
            const edge = p.inkEdge(farObj, true, last.y, s);
            const at = edge orelse mid.x;
            if (at != prior.x) {
                pts[pts.len - 1] = .{ .x = at, .y = last.y };
                p.tips[1].placed = if (edge != null) .face else .centre;
            }
        } else {
            const s: i32 = if (last.y >= prior.y) 1 else -1;
            const edge = p.inkEdge(farObj, false, last.x, s);
            const at = edge orelse mid.y;
            if (at != prior.y) {
                pts[pts.len - 1] = .{ .x = last.x, .y = at };
                p.tips[1].placed = if (edge != null) .face else .centre;
            }
        }
    }

    fn trimToFurniture(p: *Placer, wire: rows.Wire, head: bool) void {
        const pts = p.pts.items;
        const a = p.anchorOf(wire, if (head) 0 else wire.ends_count - 1) orelse return;
        if (!a.positive() or p.heap.isIcon(a)) return;
        const at: usize = if (head) 0 else pts.len - 1;
        const e = pts[at];
        const next = if (head) pts[1] else pts[pts.len - 2];
        if (!holds(a, e)) return;
        const horizontal = e.y == next.y;
        if (!horizontal and e.x != next.x) return;
        const s = if (horizontal) sign(next.x -% e.x) else sign(next.y -% e.y);
        if (s == 0) return;
        const ea = if (horizontal) e.x else e.y;
        const na = if (horizontal) next.x else next.y;
        var best: ?i32 = null;
        for (p.heap.furniture.items) |f| {
            if (f.left < a.left or f.top < a.top or f.right > a.right or f.bottom > a.bottom) continue;
            if (if (horizontal) e.y < f.top or e.y >= f.bottom else e.x < f.left or e.x >= f.right) continue;
            if (holds(f, e)) return;
            const near = if (horizontal) (if (s > 0) f.left else f.right -% 1) else (if (s > 0) f.top else f.bottom -% 1);
            const along = (near -% ea) *% s;
            const limit = (na -% ea) *% s;
            if (along <= 0 or along > limit) continue;
            if (best == null or along < (best.? -% ea) *% s) best = near;
        }
        const b = best orelse return;
        pts[at] = if (horizontal) .{ .x = b, .y = e.y } else .{ .x = e.x, .y = b };
        p.tips[if (head) 0 else 1].placed = .face;
    }

    fn underNodes(p: *const Placer, points: []const Point) bool {
        var k: usize = 1;
        while (k < points.len) : (k += 1) {
            const a = points[k - 1];
            const b = points[k];
            const horizontal = a.y == b.y;
            const lo = if (horizontal) @min(a.x, b.x) else @min(a.y, b.y);
            const hi = if (horizontal) @max(a.x, b.x) else @max(a.y, b.y);
            var at = lo;
            var progressed = true;
            while (at <= hi and progressed) {
                progressed = false;
                for (p.heap.cover.items) |box| {
                    const cross_ok = if (horizontal) a.y >= box.top and a.y < box.bottom else a.x >= box.left and a.x < box.right;
                    if (!cross_ok) continue;
                    const box_lo = if (horizontal) box.left else box.top;
                    const box_hi = if (horizontal) box.right else box.bottom;
                    if (box_lo <= at +% 1 and box_hi > at) {
                        at = box_hi;
                        progressed = true;
                    }
                }
            }
            if (at <= hi) return false;
        }
        return points.len != 0;
    }

    fn underSink(p: *Placer, wire: rows.Wire) bool {
        const pts = p.pts.items;
        const last = pts[pts.len - 1];
        const sink = p.anchorOf(wire, wire.ends_count - 1);
        if (wire.ends_count < 2 or !p.heap.isIcon(sink)) return p.underNodes(pts);
        const b = sink.?;
        const inside: Point = .{ .x = if (last.x == b.right) b.right -% 1 else last.x, .y = if (last.y == b.bottom) b.bottom -% 1 else last.y };
        pts[pts.len - 1] = inside;
        defer pts[pts.len - 1] = last;
        return p.underNodes(pts);
    }

    fn straightStub(p: *Placer, wire: rows.Wire, r: *const route.Two) error{OutOfMemory}!void {
        const dir = r.direction orelse return;
        if (r.point_count != 2 or wire.ends_count != 2) return;
        const horizontal = dir.dy() == 0;
        var cross: ?i32 = null;
        var distinct: u32 = 0;
        for (0..2) |i| {
            var v: ?i32 = null;
            if (p.meetsOf(wire, i)) |m| if (m.positive()) {
                v = if (horizontal) m.top +% @divTrunc(m.bottom -% m.top, 2) else m.left +% @divTrunc(m.right -% m.left, 2);
            };
            if (v == null) {
                if (p.x.primitiveTerminal(p.end(wire, i).object)) |t| v = if (horizontal) t.y else t.x;
            }
            const value = v orelse continue;
            if (cross == null) {
                cross = value;
                distinct = 1;
            } else if (cross.? != value) distinct = 2;
        }
        if (distinct != 1) return;
        const at = cross.?;
        const low_end: usize = if (dir.dx() > 0 or dir.dy() > 0) 0 else 1;
        const lo = p.visibleBound(wire, low_end, horizontal, at, true) orelse return;
        const hi = p.visibleBound(wire, 1 - low_end, horizontal, at, false) orelse return;
        if (lo.at > hi.at and !(lo.icon or hi.icon)) return;
        p.tipsAt(low_end, 1 - low_end, .stub_straight);
        const along: Point = .{ .x = dir.dx(), .y = dir.dy() };
        for (&p.tips) |*t| {
            t.heading = if (t.end == 1) along else .{ .x = -along.x, .y = -along.y };
        }
        if (horizontal) try p.leg(&.{ .{ .x = lo.at, .y = at }, .{ .x = hi.at, .y = at } }) else try p.leg(&.{ .{ .x = at, .y = lo.at }, .{ .x = at, .y = hi.at } });
    }

    const Bound = struct { at: i32, icon: bool = false };

    fn visibleBound(p: *const Placer, wire: rows.Wire, i: usize, horizontal: bool, cross: i32, low_side: bool) ?Bound {
        if (p.meetsOf(wire, i)) |m| if (m.positive()) {
            return .{ .at = if (horizontal) (if (low_side) m.right else m.left -% 1) else (if (low_side) m.bottom else m.top -% 1) };
        };
        const o = p.owner(p.end(wire, i).object);
        if (o == none) return null;
        if (p.inkEdge(o, horizontal, cross, if (low_side) -1 else 1)) |edge| return .{ .at = if (low_side) edge else edge -% 1, .icon = true };
        const b = p.c.bounds(o) orelse return null;
        const in_span = if (horizontal) cross >= b.top and cross < b.bottom else cross >= b.left and cross < b.right;
        if (!in_span) return null;
        return .{ .at = if (horizontal) (if (low_side) b.right else b.left -% 1) else (if (low_side) b.bottom else b.top -% 1) };
    }

    fn closingSign(r: *const route.Two, dir: route.Direction) i32 {
        return if (r.n_signs == 0) dir.dx() + dir.dy() else r.signs[r.n_signs - 1];
    }

    fn threePointStub(p: *Placer, wire: rows.Wire, r: *const route.Two) error{OutOfMemory}!void {
        const dir = r.direction orelse return;
        if (r.point_count != three_points or r.n_lengths != 1 or wire.ends_count != 2) return;
        const len0 = r.lengths[0];
        for ([_][2]usize{ .{ 0, 1 }, .{ 1, 0 } }) |pair| {
            const tail = pair[0];
            const head = pair[1];
            const a = p.meetsOf(wire, tail) orelse continue;
            if (!a.positive()) continue;
            if (p.meetsOf(wire, head) != null) continue;
            const he = p.end(wire, head).object;
            const terminal = p.x.primitiveTerminal(he);
            const head_owner = p.owner(he);
            const closing = closingSign(r, dir);
            if (head_owner == none) return;
            const head_box = p.c.bounds(head_owner) orelse return;
            const start = midpoint(a);
            const bend: Point = .{ .x = start.x +% dir.dx() *% len0, .y = start.y +% dir.dy() *% len0 };
            const closing_horizontal = dir.dx() == 0;
            const arrival = if (closing_horizontal) bend.y else bend.x;
            const catalogued: ?i32 = if (terminal) |t| (if (closing_horizontal) t.y else t.x) else null;
            const vis: Point = .{
                .x = if (dir.dx() == 0) start.x else (if (dir.dx() > 0) a.right else a.left -% 1),
                .y = if (dir.dy() == 0) start.y else (if (dir.dy() > 0) a.bottom else a.top -% 1),
            };
            if (catalogued != null and catalogued.? == arrival) {
                const edge = p.inkEdge(head_owner, closing_horizontal, arrival, closing) orelse return;
                const far = edge -% closing;
                p.tipsAt(tail, head, .stub_bent);
                p.tips[1].heading = axisStep(closing_horizontal, closing);
                try p.leg(&.{ vis, bend, if (closing_horizontal) .{ .x = far, .y = bend.y } else .{ .x = bend.x, .y = far } });
                return;
            }
            const prim: ?i32 = if (terminal) |t| (if (dir.dx() == 0) t.y else t.x) else null;
            if (prim) |pc| {
                const closing_cross = pc +% (dir.dx() +% dir.dy()) *% len0;
                const attach_cross = if (dir.dx() == 0) start.y else start.x;
                const to_attach: i32 = if (dir.dx() == 0)
                    (if (start.x >= head_box.right) 1 else if (start.x < head_box.left) -1 else 0)
                else
                    (if (start.y >= head_box.bottom) 1 else if (start.y < head_box.top) -1 else 0);
                if (closing_cross == attach_cross and closing == to_attach) {
                    const edge = p.inkEdge(head_owner, dir.dx() == 0, closing_cross, -closing) orelse return;
                    const near = if (dir.dx() == 0) (if (closing > 0) a.left -% 1 else a.right) else (if (closing > 0) a.top -% 1 else a.bottom);
                    p.tipsAt(head, tail, .stub_bent);
                    p.tips[0].heading = axisStep(dir.dx() == 0, -closing);
                    p.tips[1].heading = axisStep(dir.dx() == 0, closing);
                    if (dir.dx() == 0) {
                        try p.leg(&.{ .{ .x = edge, .y = closing_cross }, .{ .x = near, .y = closing_cross } });
                    } else {
                        try p.leg(&.{ .{ .x = closing_cross, .y = edge }, .{ .x = closing_cross, .y = near } });
                    }
                    return;
                }
            }
            if (terminal == null and bend.x > head_box.left and bend.x < head_box.right and bend.y > head_box.top and bend.y < head_box.bottom) {
                p.tipsAt(tail, head, .stub_bent);
                try p.leg(&.{ vis, bend });
            }
            return;
        }
    }

    fn walkedStub(p: *Placer, wire: rows.Wire, r: *const route.Two, has_points: bool, bends: *route.Bends) error{OutOfMemory}!void {
        if (has_points or r.point_count < three_points or r.direction == null or r.n_lengths != r.point_count - 2 or wire.ends_count != 2) return;
        const he = p.end(wire, 0).object;
        const head = p.x.primitiveAttach(he) orelse return;
        if (p.meetsOf(wire, 0)) |m| if (m.positive()) return;
        if (!route.walkBends(r, head, bends)) return;
        const pts = bends.slice();
        const last = pts[pts.len - 1];
        const ch = bends.closing_horizontal;
        const s = bends.closing_sign;
        const arrival = if (ch) last.y else last.x;
        var terminus: ?i32 = null;
        const fe = p.end(wire, 1).object;
        const far_meets = p.meetsOf(wire, 1);
        if (far_meets != null and far_meets.?.positive()) {
            const f = far_meets.?;
            const cross = if (ch) f.top +% @divTrunc(f.bottom -% f.top, 2) else f.left +% @divTrunc(f.right -% f.left, 2);
            if (cross == arrival) terminus = if (ch) (if (s > 0) f.left -% 1 else f.right) else (if (s > 0) f.top -% 1 else f.bottom);
        } else {
            var far_cross: ?i32 = null;
            if (p.x.primitiveTerminal(fe)) |t| far_cross = if (ch) t.y else t.x;
            if (far_cross == null) {
                if (p.x.dcoChild(fe)) |d| {
                    const cross = if (ch) d.centre.y else d.centre.x;
                    if (cross == arrival) far_cross = cross;
                }
            }
            const fo = p.owner(fe);
            const far_box: ?Rect = if (fo == none) null else p.c.bounds(fo);
            if (far_cross != null and far_cross.? == arrival and far_box != null) {
                const b = far_box.?;
                terminus = if (p.inkEdge(fo, ch, arrival, s)) |edge| edge -% s else if (s > 0) (if (ch) b.left else b.top) -% 1 else (if (ch) b.right else b.bottom);
            }
        }
        const t = terminus orelse return;
        const behind = (t -% (if (ch) last.x else last.y)) *% s < 0;
        if (behind and p.inkEdge(p.owner(fe), ch, arrival, s) == null) return;
        p.tipsAt(0, 1, .stub_walked);
        p.tips[1].heading = axisStep(ch, s);
        try p.startLeg();
        try p.legs.appendSlice(gpa, pts);
        try p.legs.append(gpa, if (ch) .{ .x = t, .y = last.y } else .{ .x = last.x, .y = t });
    }

    fn coveredStub(p: *Placer, wire: rows.Wire, r: *const route.Two, has_points: bool, bends: *route.Bends) error{OutOfMemory}!void {
        if (has_points or r.point_count < four_points or r.direction == null or r.n_lengths != r.point_count - 2 or wire.ends_count != 2) return;
        for ([_][2]usize{ .{ 0, 1 }, .{ 1, 0 } }) |pair| {
            const a = p.meetsOf(wire, pair[0]) orelse continue;
            if (!a.positive()) continue;
            if (p.meetsOf(wire, pair[1]) != null) continue;
            if (!route.walkBends(r, midpoint(a), bends)) return;
            const pts = bends.slice();
            for (pts[1..]) |b| if (!holds(a, b)) return;
            const last = pts[pts.len - 1];
            const ch = bends.closing_horizontal;
            const s = bends.closing_sign;
            const arrival = if (ch) last.y else last.x;
            const he = p.end(wire, pair[1]).object;
            const t = p.x.primitiveTerminal(he) orelse return;
            const catalogued = (if (ch) t.y else t.x) orelse return;
            if (catalogued != arrival) return;
            const ho = p.owner(he);
            if (ho == none) return;
            const edge = p.inkEdge(ho, ch, arrival, s) orelse return;
            const terminus = edge -% s;
            const border = if (ch) (if (s > 0) a.right else a.left -% 1) else (if (s > 0) a.bottom else a.top -% 1);
            p.tipsAt(pair[0], pair[1], .stub_straight);
            p.tips[0].heading = axisStep(ch, -s);
            p.tips[1].heading = axisStep(ch, s);
            if (ch) try p.leg(&.{ .{ .x = border, .y = arrival }, .{ .x = terminus, .y = arrival } }) else try p.leg(&.{ .{ .x = arrival, .y = border }, .{ .x = arrival, .y = terminus } });
            return;
        }
    }

    fn containerFaceStub(p: *Placer, wire: rows.Wire, r: *const route.Two) error{OutOfMemory}!void {
        const dir = r.direction orelse return;
        if (wire.ends_count != 2) return;
        const ch = if (r.point_count == 2) dir.horizontal() else if (r.point_count % 2 == 0) dir.horizontal() else !dir.horizontal();
        const cs: i32 = if (r.point_count > 2 and r.n_signs == 0) 0 else closingSign(r, dir);
        const toward = r.point_count == 2 or (dir.horizontal() == ch and dir.dx() + dir.dy() == -cs);
        if (cs == 0 or !toward) return;
        for ([_][2]usize{ .{ 0, 1 }, .{ 1, 0 } }) |pair| {
            const exact_end = pair[0];
            const exact = p.meetsOf(wire, exact_end) orelse continue;
            const container = p.meetsOf(wire, pair[1]) orelse continue;
            if (exact.width() <= 0 or exact.width() > exact_max or exact.height() <= 0 or exact.height() > exact_max) continue;
            if (container.width() < container_min or container.height() < container_min) continue;
            const ap = p.wireAttachPoint(p.end(wire, exact_end).object) orelse continue;
            var to_exact: i32 = undefined;
            var cross: i32 = undefined;
            var lo: i32 = undefined;
            var hi: i32 = undefined;
            if (ch) {
                cross = ap.y;
                if (cross <= container.top or cross >= container.bottom) continue;
                if (container.right <= exact.left) {
                    to_exact = 1;
                    lo = container.right;
                    hi = exact.left -% 1;
                } else if (exact.right <= container.left) {
                    to_exact = -1;
                    lo = exact.right;
                    hi = container.left -% 1;
                } else continue;
            } else {
                cross = ap.x;
                if (cross <= container.left or cross >= container.right) continue;
                if (container.bottom <= exact.top) {
                    to_exact = 1;
                    lo = container.bottom;
                    hi = exact.top -% 1;
                } else if (exact.bottom <= container.top) {
                    to_exact = -1;
                    lo = exact.bottom;
                    hi = container.top -% 1;
                } else continue;
            }
            const want: i32 = if (r.point_count == 2) (if (exact_end == 0) -to_exact else to_exact) else to_exact;
            if (cs != want or lo > hi) continue;
            for (p.heap.shells.items) |shell| {
                const b = p.c.bounds(shell).?;
                if (!b.eql(container)) continue;
                p.wrap.clearRetainingCapacity();
                try wrapRects(p.c, shell, p.wrap);
                var face: ?i32 = null;
                for (p.wrap.items) |wr| {
                    const wlo = if (ch) wr.top else wr.left;
                    const whi = if (ch) wr.bottom else wr.right;
                    const wf = if (ch) (if (to_exact == 1) wr.right else wr.left) else (if (to_exact == 1) wr.bottom else wr.top);
                    if (cross <= wlo or cross >= whi) continue;
                    face = if (face) |f| (if (to_exact == 1) @max(f, wf) else @min(f, wf)) else wf;
                }
                if (face) |f| {
                    if (to_exact == 1) lo = f else hi = f -% 1;
                }
                break;
            }
            if (lo > hi) continue;
            if (to_exact == 1) p.tipsAt(pair[1], exact_end, .stub_straight) else p.tipsAt(exact_end, pair[1], .stub_straight);
            p.tips[0].heading = axisStep(ch, -1);
            p.tips[1].heading = axisStep(ch, 1);
            if (ch) try p.leg(&.{ .{ .x = lo, .y = cross }, .{ .x = hi, .y = cross } }) else try p.leg(&.{ .{ .x = cross, .y = lo }, .{ .x = cross, .y = hi } });
            return;
        }
    }

    fn record(p: *Placer, wire: rows.Wire, tree: bool) void {
        if (wire.segments_count == 0 or wire.ends_count == 0) return;
        const ends = p.w.ends.items[wire.ends_first..][0..wire.ends_count];
        const run = p.legs.items[0..if (p.starts.items.len > 1) p.starts.items[1] else p.legs.items.len];
        if (tree) {
            for (ends) |*e| e.placed = @backingInt(Placement.route);
            if (run.len >= 2) ends[0].heading = .{ sign(run[0].x -% run[1].x), sign(run[0].y -% run[1].y) };
            if (p.starts.items.len != 0 and p.starts.items[0] == 0) ends[0].segment = wire.segments_first;
            return;
        }
        if (p.starts.items.len != 1) return;
        for (p.tips, 0..) |t, k| {
            if (t.end >= ends.len) continue;
            const e = &ends[t.end];
            e.placed = @backingInt(t.placed);
            e.segment = if (k == 0) wire.segments_first else wire.segments_first + wire.segments_count - 1;
            e.segment_point = @intCast(k);
            if (t.behind) e.has |= wires.EndHas.behind;
            const at = if (k == 0) run[0] else run[run.len - 1];
            const from = if (run.len < 2) at else if (k == 0) run[1] else run[run.len - 2];
            const h = t.heading orelse travel(from, at);
            e.heading = .{ h.x, h.y };
            const stub = switch (t.placed) {
                .stub_straight, .stub_walked => true,
                else => false,
            };
            if (stub and (at.x -% from.x) *% h.x +% (at.y -% from.y) *% h.y < 0 and p.heap.isIcon(if (e.has & wires.EndHas.anchor != 0) rectOf(e.anchor) else null)) e.has |= wires.EndHas.behind;
        }
    }

    fn emit(p: *Placer, segments: *std.ArrayList(rows.WireSegment), shapes: ?[]const u16) error{OutOfMemory}!void {
        for (p.starts.items, 0..) |first, k| {
            const stop = if (k + 1 < p.starts.items.len) p.starts.items[k + 1] else @as(u32, @intCast(p.legs.items.len));
            const run = p.legs.items[first..stop];
            if (run.len == 1) try segments.append(gpa, .{ .from = .{ run[0].x, run[0].y }, .to = .{ run[0].x, run[0].y }, .from_junction = 0, .to_junction = 0 });
            var q: usize = 1;
            while (q < run.len) : (q += 1) {
                const fj: u16 = if (shapes) |sh| sh[first + q - 1] else 0;
                const tj: u16 = if (shapes) |sh| sh[first + q] else 0;
                try segments.append(gpa, .{ .from = .{ run[q - 1].x, run[q - 1].y }, .to = .{ run[q].x, run[q].y }, .from_junction = fj, .to_junction = tj });
            }
        }
    }
};

fn rectOf(v: [4]i32) Rect {
    return .{ .left = v[0], .top = v[1], .right = v[2], .bottom = v[3] };
}

fn tableBytes(c: *const Ctx, row: u32, buf: *[4]u8) ?[]const u8 {
    return wires.tableBytes(c, row, buf);
}

pub fn finish(c: *const Ctx, x: *const attach.Index, w: *wires.Out, drawn: []const bool) error{OutOfMemory}!void {
    var heaps: std.AutoHashMapUnmanaged(u32, Heap) = .empty;
    defer {
        var it = heaps.valueIterator();
        while (it.next()) |h| h.deinit();
        heaps.deinit(gpa);
    }
    for (c.objects, 0..) |_, ri| {
        const r: u32 = @intCast(ri);
        if (!c.isDiagram(r)) continue;
        const b = c.bounds(r) orelse continue;
        const entry = try heaps.getOrPut(gpa, c.range_of[r]);
        if (!entry.found_existing) entry.value_ptr.* = .{};
        const h = entry.value_ptr;
        const code = c.code(r);
        if (code == class.chrome or code == class.numeric_display) try h.furniture.append(gpa, b);
        if (!drawn[r]) continue;
        const role: Role = @fromBackingInt(c.objects[r].role);
        if (role == .node and b.positive()) try h.cover.append(gpa, b);
        if (attach.iconKey(c, r) != null) try h.icons.append(gpa, b);
        if (code == class.array) try h.shells.append(gpa, r);
    }
    const empty: Heap = .{};
    var wrap: std.ArrayList(Rect) = .empty;
    defer wrap.deinit(gpa);
    var p: Placer = .{ .c = c, .x = x, .w = w, .heap = &empty, .wrap = &wrap };
    defer {
        p.pts.deinit(gpa);
        p.legs.deinit(gpa);
        p.starts.deinit(gpa);
    }
    var shapes: std.ArrayList(u16) = .empty;
    defer shapes.deinit(gpa);
    const two = try gpa.create(route.Two);
    defer gpa.destroy(two);
    const bends = try gpa.create(route.Bends);
    defer gpa.destroy(bends);
    for (w.wires.items, w.paths.items) |*wire, path| {
        p.heap = heaps.getPtr(c.range_of[wire.object]) orelse &empty;
        p.pts.clearRetainingCapacity();
        p.legs.clearRetainingCapacity();
        p.starts.clearRetainingCapacity();
        shapes.clearRetainingCapacity();
        p.tipsAt(0, if (wire.ends_count == 0) 0 else wire.ends_count - 1, .route);
        wire.segments_first = @intCast(w.segments.items.len);
        const nodes = w.nodes.items[path.first..][0..path.count];
        var stub_eligible = path.kind == .none;
        switch (path.kind) {
            .tree => if (!(path.head_walk and path.patched)) {
                for (nodes) |n| {
                    if (n.starts_run) try p.startLeg();
                    try p.legs.append(gpa, n.p);
                    try shapes.append(gpa, n.shape);
                }
            },
            .points => {
                for (nodes) |n| try p.pts.append(gpa, n.p);
                if (p.pts.items.len >= 2 and wire.ends_count >= 2) {
                    if (path.slack) |slack| p.slideSlackHead(wire.*, slack) else p.reanchor(wire.*);
                    if (p.pts.items.len != 0) {
                        const sink = p.anchorOf(wire.*, wire.ends_count - 1);
                        if (p.heap.isIcon(sink)) try p.extendIntoSink(wire.*, path, sink.?);
                    }
                }
                if (p.pts.items.len >= 2 and wire.ends_count >= 2) {
                    p.trimToFurniture(wire.*, true);
                    p.trimToFurniture(wire.*, false);
                }
                if (p.pts.items.len >= 2) {
                    if (!p.underSink(wire.*)) try p.leg(p.pts.items) else stub_eligible = true;
                } else if (p.pts.items.len == 1) try p.leg(p.pts.items);
            },
            .none => {},
        }
        var stub = false;
        if (stub_eligible and !path.source_patched and p.starts.items.len == 0) {
            var buf: [4]u8 = undefined;
            const f = c.facts[wire.object];
            if (tableBytes(c, f.wire_table, &buf)) |table| {
                if (route.decodeTwo(table, two)) {
                    const has_points = path.kind == .points;
                    try p.straightStub(wire.*, two);
                    if (p.starts.items.len == 0) try p.threePointStub(wire.*, two);
                    if (p.starts.items.len == 0) try p.walkedStub(wire.*, two, has_points, bends);
                    if (p.starts.items.len == 0) try p.coveredStub(wire.*, two, has_points, bends);
                    if (p.starts.items.len == 0) try p.containerFaceStub(wire.*, two);
                    stub = p.starts.items.len != 0;
                }
            }
        }
        try p.emit(&w.segments, if (path.kind == .tree) shapes.items else null);
        wire.segments_count = @as(u32, @intCast(w.segments.items.len)) - wire.segments_first;
        if (stub) wire.fidelity = @backingInt(wires.Fidelity.stub) else if (wire.segments_count == 0) wire.fidelity = @backingInt(wires.Fidelity.none);
        p.record(wire.*, path.kind == .tree);
    }
}
