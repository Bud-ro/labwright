//! DRAFT: Makes `wire_segment`: the route of each drawn wire, moved and trimmed to meet what its ends are on.

const api = @import("../../api.zig");
const attach = @import("../attach.zig");
const graph = @import("../graph.zig");
const lw = @import("../../labwright_rsrc.zig");
const meet = @import("meet.zig");
const route = @import("route.zig");
const schema = @import("../../schema.zig");
const std = @import("std");
const storage = @import("../../storage.zig");
const wires = @import("wires.zig");
const ObjectGraph = graph.ObjectGraph;
const Rect = graph.Rect;
const Point = route.Point;
const gpa = storage.gpa;
const none = api.none;

const exact_max = 16;
const container_min = 17;
const three_points = 3;
const four_points = 4;

pub fn wrapRects(c: *const ObjectGraph, shell: u32, out: *std.ArrayList(Rect)) error{OutOfMemory}!void {
    var it = c.children(shell);
    wraps: while (it.next()) |w| {
        if (c.class(w) != .chrome) continue;
        const wrap = c.bounds(w) orelse continue;
        var others = c.children(shell);
        while (others.next()) |k| {
            const b = c.bounds(k) orelse continue;
            if (k != w and c.class(k) == .chrome and contains(b, wrap) and !contains(wrap, b)) continue :wraps;
            if (c.class(k) == .numeric and contains(wrap, b) and wrap.area() < largestContainerArea(c, shell, b)) continue :wraps;
        }
        try out.append(gpa, wrap);
    }
}

fn contains(outer: Rect, inner: Rect) bool {
    return outer.left <= inner.left and outer.top <= inner.top and outer.right >= inner.right and outer.bottom >= inner.bottom;
}

fn largestContainerArea(c: *const ObjectGraph, shell: u32, part: Rect) i64 {
    var best: i64 = -1;
    var it = c.children(shell);
    while (it.next()) |k| {
        if (c.class(k) != .chrome) continue;
        const b = c.bounds(k) orelse continue;
        if (contains(b, part)) best = @max(best, b.area());
    }
    return best;
}

fn holds(r: Rect, p: Point) bool {
    return p.x >= r.left and p.x < r.right and p.y >= r.top and p.y < r.bottom;
}

fn center(r: Rect) Point {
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

const Placement = lw.diagram.WireEnd.Placement;

const Tip = struct { end: usize = 0, placed: Placement = .route, behind: bool = false, heading: ?Point = null };

fn travel(from: Point, to: Point) Point {
    return .{ .x = sign(to.x -% from.x), .y = sign(to.y -% from.y) };
}

fn axisStep(horizontal: bool, s: i32) Point {
    return if (horizontal) .{ .x = s, .y = 0 } else .{ .x = 0, .y = s };
}

const Placer = struct {
    graph: *const ObjectGraph,
    attach: *const attach.Index,
    wires: *wires.Built,
    heap: *const Heap,
    pts: std.ArrayList(Point) = .empty,
    legs: std.ArrayList(Point) = .empty,
    starts: std.ArrayList(u32) = .empty,
    tips: [2]Tip = .{ .{}, .{} },

    fn tipsAt(p: *Placer, first: usize, last: usize, placed: Placement) void {
        p.tips = .{ .{ .end = first, .placed = placed }, .{ .end = last, .placed = placed } };
    }

    fn end(p: *const Placer, wire: lw.diagram.Wire, i: usize) lw.diagram.WireEnd {
        return wire.ends.nth(i).at(p.wires.ends.items);
    }

    fn objectAt(p: *const Placer, wire: lw.diagram.Wire, i: usize) u32 {
        return p.end(wire, i).object.index() orelse none;
    }

    fn anchorOf(p: *const Placer, wire: lw.diagram.Wire, i: usize) ?Rect {
        const e = p.end(wire, i);
        return if (e.flags.has_anchor) rectOf(e.anchor) else null;
    }

    fn meetsOf(p: *const Placer, wire: lw.diagram.Wire, i: usize) ?Rect {
        const e = p.end(wire, i);
        return if (e.flags.has_meets) rectOf(e.meets) else null;
    }

    fn owner(p: *const Placer, e: u32) u32 {
        return if (e == none) none else p.graph.parent(e);
    }

    fn inkEdge(p: *const Placer, object: u32, horizontal: bool, cross: i32, s: i32) ?i32 {
        if (object == none or meet.iconKey(p.graph, object) == null) return null;
        const b = p.graph.bounds(object) orelse return null;
        if (horizontal) {
            if (cross < b.top or cross >= b.bottom) return null;
            return if (s >= 0) b.left else b.right;
        }
        if (cross < b.left or cross >= b.right) return null;
        return if (s >= 0) b.top else b.bottom;
    }

    fn wireAttachPoint(p: *const Placer, e: u32) ?Point {
        if (e == none) return null;
        return p.attach.pointFrom(p.attach.attachRect(e), e);
    }

    fn terminalPoint(p: *const Placer, e: u32, box: ?Rect) ?meet.Partial {
        const q = p.wireAttachPoint(e) orelse (p.attach.dcoChild(e) orelse return null).center;
        if (box) |b| if (!holds(b, q)) return null;
        return .{ .x = q.x, .y = q.y };
    }

    fn startLeg(p: *Placer) error{OutOfMemory}!void {
        try p.starts.append(gpa, @intCast(p.legs.items.len));
    }

    fn leg(p: *Placer, points: []const Point) error{OutOfMemory}!void {
        try p.startLeg();
        try p.legs.appendSlice(gpa, points);
    }

    fn slideSlackHead(p: *Placer, wire: lw.diagram.Wire, slack: Point) void {
        const pts = p.pts.items;
        const e = p.objectAt(wire, 0);
        const t = meet.primitiveTerminal(p.graph, e) orelse p.terminalPoint(e, p.anchorOf(wire, 0));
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

    fn reanchor(p: *Placer, wire: lw.diagram.Wire) void {
        const pts = p.pts.items;
        const source = p.anchorOf(wire, 0);
        if (pts.len >= 2 and p.heap.isIcon(source)) {
            const mid = center(source.?);
            const head = pts[0];
            pts[0] = if (head.y == pts[1].y) .{ .x = mid.x, .y = head.y } else .{ .x = head.x, .y = mid.y };
            p.tips[0].placed = .center;
        }
    }

    fn extendIntoSink(p: *Placer, wire: lw.diagram.Wire, path: wires.Path, sink: Rect) error{OutOfMemory}!void {
        const far = p.objectAt(wire, wire.ends.count - 1);
        const far_obj = if (far == none) none else p.graph.boundedOwner(far);
        const pts = p.pts.items;
        const last = pts[pts.len - 1];
        if (path.closing) |step| {
            const horizontal = step.x != 0;
            const sgn = step.x +% step.y;
            const face = p.inkEdge(far_obj, horizontal, if (horizontal) last.y else last.x, sgn);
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
        const mid = center(sink);
        const prior = pts[pts.len - 2];
        if (last.y == prior.y) {
            const s: i32 = if (last.x >= prior.x) 1 else -1;
            const edge = p.inkEdge(far_obj, true, last.y, s);
            const at = edge orelse mid.x;
            if (at != prior.x) {
                pts[pts.len - 1] = .{ .x = at, .y = last.y };
                p.tips[1].placed = if (edge != null) .face else .center;
            }
        } else {
            const s: i32 = if (last.y >= prior.y) 1 else -1;
            const edge = p.inkEdge(far_obj, false, last.x, s);
            const at = edge orelse mid.y;
            if (at != prior.y) {
                pts[pts.len - 1] = .{ .x = last.x, .y = at };
                p.tips[1].placed = if (edge != null) .face else .center;
            }
        }
    }

    fn trimToFurniture(p: *Placer, wire: lw.diagram.Wire, head: bool) void {
        const pts = p.pts.items;
        const a = p.anchorOf(wire, if (head) 0 else wire.ends.count - 1) orelse return;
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

    fn underSink(p: *Placer, wire: lw.diagram.Wire) bool {
        const pts = p.pts.items;
        const last = pts[pts.len - 1];
        const sink = p.anchorOf(wire, wire.ends.count - 1);
        if (wire.ends.count < 2 or !p.heap.isIcon(sink)) return p.underNodes(pts);
        const b = sink.?;
        const inside: Point = .{ .x = if (last.x == b.right) b.right -% 1 else last.x, .y = if (last.y == b.bottom) b.bottom -% 1 else last.y };
        pts[pts.len - 1] = inside;
        defer pts[pts.len - 1] = last;
        return p.underNodes(pts);
    }

    fn straightStub(p: *Placer, wire: lw.diagram.Wire, r: *const route.Two) error{OutOfMemory}!void {
        const dir = r.direction orelse return;
        if (r.point_count != 2 or wire.ends.count != 2) return;
        const horizontal = dir.dy() == 0;
        var cross: ?i32 = null;
        var distinct: u32 = 0;
        for (0..2) |i| {
            var v: ?i32 = null;
            if (p.meetsOf(wire, i)) |m| if (m.positive()) {
                v = if (horizontal) m.top +% @divTrunc(m.bottom -% m.top, 2) else m.left +% @divTrunc(m.right -% m.left, 2);
            };
            if (v == null) {
                if (meet.primitiveTerminal(p.graph, p.objectAt(wire, i))) |t| v = if (horizontal) t.y else t.x;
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

    fn visibleBound(p: *const Placer, wire: lw.diagram.Wire, i: usize, horizontal: bool, cross: i32, low_side: bool) ?Bound {
        if (p.meetsOf(wire, i)) |m| if (m.positive()) {
            return .{ .at = if (horizontal) (if (low_side) m.right else m.left -% 1) else (if (low_side) m.bottom else m.top -% 1) };
        };
        const o = p.owner(p.objectAt(wire, i));
        if (o == none) return null;
        if (p.inkEdge(o, horizontal, cross, if (low_side) -1 else 1)) |edge| return .{ .at = if (low_side) edge else edge -% 1, .icon = true };
        const b = p.graph.bounds(o) orelse return null;
        const in_span = if (horizontal) cross >= b.top and cross < b.bottom else cross >= b.left and cross < b.right;
        if (!in_span) return null;
        return .{ .at = if (horizontal) (if (low_side) b.right else b.left -% 1) else (if (low_side) b.bottom else b.top -% 1) };
    }

    fn closingSign(r: *const route.Two, dir: route.Direction) i32 {
        return if (r.n_signs == 0) dir.dx() + dir.dy() else r.signs[r.n_signs - 1];
    }

    fn threePointStub(p: *Placer, wire: lw.diagram.Wire, r: *const route.Two) error{OutOfMemory}!void {
        const dir = r.direction orelse return;
        if (r.point_count != three_points or r.n_lengths != 1 or wire.ends.count != 2) return;
        const len0 = r.lengths[0];
        for ([_][2]usize{ .{ 0, 1 }, .{ 1, 0 } }) |pair| {
            const tail = pair[0];
            const head = pair[1];
            const a = p.meetsOf(wire, tail) orelse continue;
            if (!a.positive()) continue;
            if (p.meetsOf(wire, head) != null) continue;
            const he = p.objectAt(wire, head);
            const terminal = meet.primitiveTerminal(p.graph, he);
            const head_owner = p.owner(he);
            const closing = closingSign(r, dir);
            if (head_owner == none) return;
            const head_box = p.graph.bounds(head_owner) orelse return;
            const start = midpoint(a);
            const bend: Point = .{ .x = start.x +% dir.dx() *% len0, .y = start.y +% dir.dy() *% len0 };
            const closing_horizontal = dir.dx() == 0;
            const arrival = if (closing_horizontal) bend.y else bend.x;
            const cataloged: ?i32 = if (terminal) |t| (if (closing_horizontal) t.y else t.x) else null;
            const vis: Point = .{
                .x = if (dir.dx() == 0) start.x else (if (dir.dx() > 0) a.right else a.left -% 1),
                .y = if (dir.dy() == 0) start.y else (if (dir.dy() > 0) a.bottom else a.top -% 1),
            };
            if (cataloged != null and cataloged.? == arrival) {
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

    fn coveredStub(p: *Placer, wire: lw.diagram.Wire, r: *const route.Two, has_points: bool, bends: *route.Bends) error{OutOfMemory}!void {
        if (has_points or r.point_count < four_points or r.direction == null or r.n_lengths != r.point_count - 2 or wire.ends.count != 2) return;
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
            const he = p.objectAt(wire, pair[1]);
            const t = meet.primitiveTerminal(p.graph, he) orelse return;
            const cataloged = (if (ch) t.y else t.x) orelse return;
            if (cataloged != arrival) return;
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

    fn containerFaceStub(p: *Placer, wire: lw.diagram.Wire, r: *const route.Two) error{OutOfMemory}!void {
        const dir = r.direction orelse return;
        if (wire.ends.count != 2) return;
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
            const ap = p.wireAttachPoint(p.objectAt(wire, exact_end)) orelse continue;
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
            if (to_exact == 1) p.tipsAt(pair[1], exact_end, .stub_straight) else p.tipsAt(exact_end, pair[1], .stub_straight);
            p.tips[0].heading = axisStep(ch, -1);
            p.tips[1].heading = axisStep(ch, 1);
            if (ch) try p.leg(&.{ .{ .x = lo, .y = cross }, .{ .x = hi, .y = cross } }) else try p.leg(&.{ .{ .x = cross, .y = lo }, .{ .x = cross, .y = hi } });
            return;
        }
    }

    fn recordTree(p: *Placer, wire: lw.diagram.Wire, nodes: []const wires.PathNode) void {
        const ends = wire.ends.of(p.wires.ends.items);
        ends[0].placement = .route;
        ends[0].segment = .from(wire.segments.first);
        if (nodes.len >= 2 and !nodes[1].starts_run) ends[0].heading = pointOf(travel(nodes[1].p, nodes[0].p));
        var seg = wire.segments.first.index();
        for (nodes, 0..) |n, j| {
            const inner = j > 0 and !n.starts_run;
            const last = j + 1 == nodes.len or nodes[j + 1].starts_run;
            if (inner or last) seg += 1;
            const from = if (inner) nodes[j - 1].p else n.p;
            if (!last or n.leaf_end == 0 or n.leaf_end >= ends.len) continue;
            const e = &ends[n.leaf_end];
            e.placement = .route;
            e.segment = .of(seg - 1);
            e.segment_point = 1;
            e.heading = pointOf(travel(from, n.p));
        }
    }

    fn record(p: *Placer, wire: lw.diagram.Wire, tree: ?[]const wires.PathNode) void {
        if (wire.segments.count == 0 or wire.ends.count == 0) return;
        if (tree) |nodes| return p.recordTree(wire, nodes);
        const ends = wire.ends.of(p.wires.ends.items);
        const run = p.legs.items[0..if (p.starts.items.len > 1) p.starts.items[1] else p.legs.items.len];
        if (p.starts.items.len != 1) return;
        for (p.tips, 0..) |t, k| {
            if (t.end >= ends.len) continue;
            const e = &ends[t.end];
            e.placement = t.placed;
            e.segment = .from(wire.segments.nth(if (k == 0) 0 else wire.segments.count - 1));
            e.segment_point = @intCast(k);
            if (t.behind) e.flags.behind = true;
            const at = if (k == 0) run[0] else run[run.len - 1];
            const from = if (run.len < 2) at else if (k == 0) run[1] else run[run.len - 2];
            const h = t.heading orelse travel(from, at);
            e.heading = pointOf(h);
            const stub = switch (t.placed) {
                .stub_straight => true,
                else => false,
            };
            if (stub and (at.x -% from.x) *% h.x +% (at.y -% from.y) *% h.y < 0 and p.heap.isIcon(if (e.flags.has_anchor) rectOf(e.anchor) else null)) e.flags.behind = true;
        }
    }

    fn emit(p: *Placer, segments: *std.ArrayList(lw.diagram.WireSegment), shapes: ?[]const lw.diagram.WireSegment.Junction) error{OutOfMemory}!void {
        for (p.starts.items, 0..) |first, k| {
            const stop = if (k + 1 < p.starts.items.len) p.starts.items[k + 1] else @as(u32, @intCast(p.legs.items.len));
            const run = p.legs.items[first..stop];
            if (run.len == 1) try segments.append(gpa, .{ .from = pointOf(run[0]), .to = pointOf(run[0]), .from_junction = .none, .to_junction = .none });
            var q: usize = 1;
            while (q < run.len) : (q += 1) {
                const fj: lw.diagram.WireSegment.Junction = if (shapes) |sh| sh[first + q - 1] else .none;
                const tj: lw.diagram.WireSegment.Junction = if (shapes) |sh| sh[first + q] else .none;
                try segments.append(gpa, .{ .from = pointOf(run[q - 1]), .to = pointOf(run[q]), .from_junction = fj, .to_junction = tj });
            }
        }
    }
};

fn rectOf(v: schema.Rect(i32)) Rect {
    return .{ .left = v.left, .top = v.top, .right = v.right, .bottom = v.bottom };
}

fn pointOf(q: Point) schema.Point(i32) {
    return .{ .x = q.x, .y = q.y };
}

fn tableBytes(c: *const ObjectGraph, row: u32, buf: *[4]u8) ?[]const u8 {
    return wires.tableBytes(c, row, buf);
}

pub fn finish(c: *const ObjectGraph, x: *const attach.Index, w: *wires.Built, drawn: []const bool) error{OutOfMemory}!void {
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
        const code = c.class(r);
        if (code == .chrome or code == .numeric_display) try h.furniture.append(gpa, b);
        if (!drawn[r]) continue;
        if (c.objects[r].role == .node and b.positive()) try h.cover.append(gpa, b);
        if (meet.iconKey(c, r) != null) try h.icons.append(gpa, b);
        if (code == .array) try h.shells.append(gpa, r);
    }
    const empty: Heap = .{};
    var p: Placer = .{ .graph = c, .attach = x, .wires = w, .heap = &empty };
    defer {
        p.pts.deinit(gpa);
        p.legs.deinit(gpa);
        p.starts.deinit(gpa);
    }
    var shapes: std.ArrayList(lw.diagram.WireSegment.Junction) = .empty;
    defer shapes.deinit(gpa);
    const two = try gpa.create(route.Two);
    defer gpa.destroy(two);
    const bends = try gpa.create(route.Bends);
    defer gpa.destroy(bends);
    for (w.wires.items, w.paths.items) |*wire, path| {
        p.heap = heaps.getPtr(c.range_of[wire.object.index()]) orelse &empty;
        p.pts.clearRetainingCapacity();
        p.legs.clearRetainingCapacity();
        p.starts.clearRetainingCapacity();
        shapes.clearRetainingCapacity();
        p.tipsAt(0, if (wire.ends.count == 0) 0 else wire.ends.count - 1, .route);
        wire.segments.first = .of(w.segments.items.len);
        const nodes = w.nodes.items[path.first..][0..path.count];
        var stub_eligible = path.kind == .none;
        var hidden = false;
        switch (path.kind) {
            .tree => if (!(path.head_walk and path.patched)) {
                for (nodes) |n| {
                    if (n.starts_run) try p.startLeg();
                    try p.legs.append(gpa, n.p);
                    try shapes.append(gpa, n.shape);
                }
            },
            .points => {
                switch (path.face) {
                    .none => {},
                    .head => p.tips[0].placed = .face,
                    .tail => p.tips[1].placed = .face,
                }
                for (nodes) |n| try p.pts.append(gpa, n.p);
                if (p.pts.items.len >= 2 and wire.ends.count >= 2) {
                    if (path.slack) |slack| p.slideSlackHead(wire.*, slack) else p.reanchor(wire.*);
                    if (p.pts.items.len != 0) {
                        const sink = p.anchorOf(wire.*, wire.ends.count - 1);
                        if (p.heap.isIcon(sink)) try p.extendIntoSink(wire.*, path, sink.?);
                    }
                }
                if (p.pts.items.len >= 2 and wire.ends.count >= 2) {
                    p.trimToFurniture(wire.*, true);
                    p.trimToFurniture(wire.*, false);
                }
                if (p.pts.items.len >= 2) {
                    hidden = p.underSink(wire.*);
                    if (hidden) stub_eligible = true else try p.leg(p.pts.items);
                } else if (p.pts.items.len == 1) try p.leg(p.pts.items);
            },
            .none => {},
        }
        var stub = false;
        if (stub_eligible and !path.source_patched and p.starts.items.len == 0) {
            var buf: [4]u8 = undefined;
            const f = c.facts[wire.object.index()];
            if (tableBytes(c, f.wire_table, &buf)) |table| {
                if (route.decodeTwo(table, two)) {
                    const has_points = path.kind == .points;
                    try p.straightStub(wire.*, two);
                    if (p.starts.items.len == 0) try p.threePointStub(wire.*, two);
                    if (p.starts.items.len == 0) try p.coveredStub(wire.*, two, has_points, bends);
                    if (p.starts.items.len == 0) try p.containerFaceStub(wire.*, two);
                    stub = p.starts.items.len != 0;
                }
            }
        }
        try p.emit(&w.segments, if (path.kind == .tree) shapes.items else null);
        wire.segments.count = @as(u32, @intCast(w.segments.items.len)) - wire.segments.first.index();
        if (!hidden) {
            if (stub) wire.route_fidelity = .stub else if (wire.segments.count == 0) wire.route_fidelity = .none;
        }
        p.record(wire.*, if (path.kind == .tree) nodes else null);
    }
}
