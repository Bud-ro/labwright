//! DRAFT: Decodes the route that a wire records: the point table of a wire with two ends, or the branch table
//! of one with more, walked into bends or a tree of points.

const be16 = @import("../../section/bytes.zig").be16;
const lw = @import("../../labwright_rsrc.zig");
const ObjectGraph = @import("../ObjectGraph.zig");
const std = @import("std");
const Rect = ObjectGraph.Rect;

pub const Point = struct {
    x: i32,
    y: i32,

    pub fn eql(a: Point, b: Point) bool {
        return a.x == b.x and a.y == b.y;
    }
};

/// DRAFT: One axis of the diagram, so that a rule about travel along a line is written once for both
/// orientations. Coordinates along an axis grow from `low` to `high` of a rectangle.
pub const Axis = enum {
    x,
    y,

    pub fn of(horizontal: bool) Axis {
        return if (horizontal) .x else .y;
    }

    pub fn other(a: Axis) Axis {
        return if (a == .x) .y else .x;
    }

    pub fn along(a: Axis, p: anytype) @TypeOf(p.x) {
        return if (a == .x) p.x else p.y;
    }

    pub fn across(a: Axis, p: anytype) @TypeOf(p.x) {
        return if (a == .x) p.y else p.x;
    }

    pub fn point(a: Axis, at: i32, cross: i32) Point {
        return if (a == .x) .{ .x = at, .y = cross } else .{ .x = cross, .y = at };
    }

    pub fn moveTo(a: Axis, p: Point, at: i32) Point {
        return a.point(at, a.across(p));
    }

    pub fn step(a: Axis, s: i32) Point {
        return a.point(s, 0);
    }

    pub fn low(a: Axis, r: Rect) i32 {
        return if (a == .x) r.left else r.top;
    }

    pub fn high(a: Axis, r: Rect) i32 {
        return if (a == .x) r.right else r.bottom;
    }

    pub fn spans(a: Axis, r: Rect, at: i32) bool {
        return at >= a.low(r) and at < a.high(r);
    }
};

const max_points = 256;
pub const max_point_count = std.math.maxInt(u8);
pub const max_branch_runs = max_point_count - 1;
const escape = 0xff;
const negative_sign = 1;
const positive_sign = 0;
pub const pop_code = 0x03;
const direction_bits = 0x0f;

pub const Direction = enum(u8) {
    up = 0x01,
    left = 0x02,
    down = 0x04,
    right = 0x08,

    fn of(code: u8) ?Direction {
        return switch (code) {
            0x01 => .up,
            0x02 => .left,
            0x04 => .down,
            0x08 => .right,
            else => null,
        };
    }

    pub fn dx(d: Direction) i32 {
        return switch (d) {
            .left => -1,
            .right => 1,
            .up, .down => 0,
        };
    }

    pub fn dy(d: Direction) i32 {
        return switch (d) {
            .up => -1,
            .down => 1,
            .left, .right => 0,
        };
    }

    pub fn axis(d: Direction) Axis {
        return .of(d.dy() == 0);
    }

    pub fn sign(d: Direction) i32 {
        return d.dx() + d.dy();
    }

    fn reverse(d: Direction) Direction {
        return switch (d) {
            .up => .down,
            .down => .up,
            .left => .right,
            .right => .left,
        };
    }
};

pub const Junction = enum(u8) {
    cross = 0x04,
    down_right = 0x05,
    up_right = 0x06,
    up_down = 0x07,

    fn of(code: u8) ?Junction {
        return switch (code) {
            0x04 => .cross,
            0x05 => .down_right,
            0x06 => .up_right,
            0x07 => .up_down,
            else => null,
        };
    }

    fn shape(j: Junction) lw.Derived.WireSegment.Junction {
        return switch (j) {
            .cross => .cross,
            .down_right => .down_right,
            .up_right => .up_right,
            .up_down => .up_down,
        };
    }

    fn outgoing(j: Junction) []const Direction {
        return switch (j) {
            .cross => &.{ .up, .down, .right },
            .down_right => &.{ .down, .right },
            .up_right => &.{ .up, .right },
            .up_down => &.{ .up, .down },
        };
    }
};

pub const Two = struct {
    point_count: u32,
    direction: ?Direction,
    lengths: [max_points]i32 = undefined,
    signs: [max_points]i32 = undefined,
    n_lengths: u32 = 0,
    n_signs: u32 = 0,
};

fn lengthTail(table: []const u8, start: usize, out: []i32) ?u32 {
    var i = start;
    var n: u32 = 0;
    while (i < table.len) {
        var v: i32 = table[i];
        i += 1;
        if (v == escape) {
            if (i + 1 >= table.len) return null;
            v = be16(table, i);
            i += 2;
        }
        if (n >= out.len) return null;
        out[n] = v;
        n += 1;
    }
    return n;
}

pub fn decodeTwo(table: []const u8, r: *Two) bool {
    if (table.len == 0) return false;
    const n = table[0];
    r.point_count = n;
    if (n == 1) {
        if (table.len != 1) return false;
        r.direction = null;
        r.n_lengths = 0;
        r.n_signs = 0;
        return true;
    }
    if (n < 2 or table.len < 2) return false;
    r.direction = Direction.of(table[1]) orelse return false;
    var i: usize = 2;
    r.n_signs = 0;
    for (0..n - 2) |_| {
        if (i >= table.len) return false;
        const m = table[i];
        i += 1;
        if (m != positive_sign and m != negative_sign) return false;
        r.signs[r.n_signs] = if (m == positive_sign) 1 else -1;
        r.n_signs += 1;
    }
    r.n_lengths = lengthTail(table, i, &r.lengths) orelse return false;
    return r.n_lengths == n - 2;
}

pub const Branch = struct {
    point_count: u32,
    modes: []const u8,
    lengths: [max_points]i32 = undefined,
    n_lengths: u32 = 0,
};

fn bitCount(v: u8) u32 {
    return @popCount(v & direction_bits);
}

pub fn decodeBranch(table: []const u8, r: *Branch) bool {
    if (table.len < 2 or table[1] != 0) return false;
    const n = table[0];
    if (n < 2 or table.len < 1 + @as(usize, n)) return false;
    const modes = table[2 .. 1 + @as(usize, n)];
    const first = modes[0];
    if (first == 0 or first > direction_bits) return false;
    var pending: i64 = @as(i64, bitCount(first)) - 1;
    for (modes[1..]) |m| {
        if (m == positive_sign or m == negative_sign) continue;
        if (m == pop_code) {
            if (pending == 0) return false;
            pending -= 1;
            continue;
        }
        const j = Junction.of(m) orelse return false;
        pending += @as(i64, @intCast(j.outgoing().len)) - 1;
    }
    if (pending != 0) return false;
    r.n_lengths = lengthTail(table, 1 + @as(usize, n), &r.lengths) orelse return false;
    if (r.n_lengths != n - 1) return false;
    r.point_count = n;
    r.modes = modes;
    return true;
}

pub const FaceEnd = enum(u8) { none, head, tail };

pub const Bends = struct {
    points: [max_points + 2]Point = undefined,
    n: u32 = 0,
    direction: Direction,
    closing_axis: Axis,
    closing_sign: i32,
    closing_step: ?Point = null,
    head_slack: ?Point = null,
    face: FaceEnd = .none,

    pub fn slice(b: *const Bends) []const Point {
        return b.points[0..b.n];
    }

    fn push(b: *Bends, p: Point) void {
        b.points[b.n] = p;
        b.n += 1;
    }
};

pub fn walkBends(r: *const Two, origin: Point, out: *Bends) bool {
    const direction = r.direction orelse return false;
    var at = origin;
    var axis = direction.axis();
    var sign = direction.sign();
    out.n = 0;
    out.closing_step = null;
    out.head_slack = null;
    out.face = .none;
    out.push(origin);
    for (0..r.n_lengths) |k| {
        if (k > 0) sign = r.signs[k - 1];
        at = axis.moveTo(at, axis.along(at) +% r.lengths[k] *% sign);
        out.push(at);
        axis = axis.other();
    }
    out.direction = direction;
    out.closing_axis = axis;
    out.closing_sign = if (r.n_signs == 0) direction.sign() else r.signs[r.n_signs - 1];
    return true;
}

pub fn closed(r: *const Two, start: ?Point, destination: ?Point, out: *Bends) bool {
    const s = start orelse return false;
    const d = destination orelse return false;
    if (r.point_count == 1) {
        if (!s.eql(d)) return false;
        out.n = 0;
        out.closing_step = null;
        out.head_slack = null;
        out.face = .none;
        out.push(s);
        return true;
    }
    if (!walkBends(r, s, out)) return false;
    const tail = out.points[out.n - 1];
    const axis = out.closing_axis;
    if (axis.across(tail) != axis.across(d)) return false;
    const along = axis.along(d) -% axis.along(tail);
    if (along != 0 and std.math.sign(along) != out.closing_sign) return false;
    if (along != 0) out.push(d);
    return true;
}

pub fn walkAnchored(r: *const Two, anchor: Point, anchored_index: u32, far: Rect, out: *Bends) bool {
    if (r.point_count < 2) return false;
    if (anchored_index == 0) {
        if (!walkBends(r, anchor, out)) return false;
        const sign = out.closing_sign;
        const axis = out.closing_axis;
        const tail = out.points[out.n - 1];
        if (!axis.other().spans(far, axis.across(tail))) return false;
        const face = if (sign > 0) axis.low(far) else axis.high(far) -% 1;
        if ((face -% axis.along(tail)) *% sign < 0) {
            const ahead = axis.along(tail) +% sign;
            if (out.n < 2 or !axis.spans(far, axis.along(tail)) or !axis.spans(far, ahead)) return false;
            out.closing_step = axis.step(sign);
            return true;
        }
        const terminus = axis.moveTo(tail, face);
        if (!terminus.eql(tail)) {
            out.push(terminus);
            out.face = .tail;
        }
        return true;
    }
    if (!walkBends(r, .{ .x = 0, .y = 0 }, out)) return false;
    const last = out.points[out.n - 1];
    const axis = out.closing_axis;
    const sign = out.closing_sign;
    const seg0 = out.direction.sign();
    if (out.direction.axis() != axis) return false;
    const cross = axis.across(anchor) -% axis.across(last);
    if (!axis.other().spans(far, cross)) return false;
    const shift = axis.point(if (seg0 > 0) axis.high(far) -% 1 else axis.low(far), cross);
    for (out.points[0..out.n]) |*p| p.* = .{ .x = p.x +% shift.x, .y = p.y +% shift.y };
    const tail = out.points[out.n - 1];
    if (axis.across(tail) != axis.across(anchor) or (axis.along(anchor) -% axis.along(tail)) *% sign < 0) return false;
    const slack = r.n_lengths != 0;
    if (slack) out.head_slack = axis.step(-seg0);
    if (!slack) out.face = .head;
    if (!anchor.eql(tail) or slack) out.push(anchor);
    return true;
}

pub const Tree = struct {
    points: [2 * max_points + 2]Point = undefined,
    n: u32 = 0,
    run_starts: [max_points + 1]u32 = undefined,
    runs: u32 = 0,
    owner: [max_points + 1]u16 = undefined,
    junctions: [max_points]Point = undefined,
    kinds: [max_points]lw.Derived.WireSegment.Junction = undefined,
    n_junctions: u32 = 0,

    pub fn shapeAt(t: *const Tree, p: Point) lw.Derived.WireSegment.Junction {
        for (t.junctions[0..t.n_junctions], t.kinds[0..t.n_junctions]) |j, k| if (j.eql(p)) return k;
        return .none;
    }

    pub fn run(t: *const Tree, k: u32) []const Point {
        const from = t.run_starts[k];
        const to = if (k + 1 < t.runs) t.run_starts[k + 1] else t.n;
        return t.points[from..to];
    }

    pub fn leaf(t: *const Tree, k: u32) Point {
        const r = t.run(k);
        return r[r.len - 1];
    }

    fn push(t: *Tree, p: Point) void {
        t.points[t.n] = p;
        t.n += 1;
    }

    fn newRun(t: *Tree, p: Point) void {
        t.run_starts[t.runs] = t.n;
        t.runs += 1;
        t.push(p);
    }
};

const Pending = struct { at: Point, dirs: [3]Direction, n: u8, next: u8 };

pub fn walkBranch(r: *const Branch, start: Point, t: *Tree) void {
    var stack: [max_points]Pending = undefined;
    var depth: usize = 0;
    t.n = 0;
    t.runs = 0;
    t.n_junctions = 0;
    t.newRun(start);
    var pos = start;
    var prev: Direction = .right;
    for (r.modes, 0..) |m, k| {
        var direction: Direction = undefined;
        if (k == 0) {
            if (Direction.of(m)) |d| {
                direction = d;
            } else {
                var dirs: [4]Direction = undefined;
                var nd: u8 = 0;
                for ([_]Direction{ .up, .left, .down, .right }) |d| {
                    if (m & @backingInt(d) != 0) {
                        dirs[nd] = d;
                        nd += 1;
                    }
                }
                direction = dirs[0];
                var p: Pending = .{ .at = pos, .dirs = undefined, .n = nd - 1, .next = 0 };
                for (1..nd) |q| p.dirs[q - 1] = dirs[q];
                stack[depth] = p;
                depth += 1;
                t.junctions[t.n_junctions] = pos;
                t.kinds[t.n_junctions] = .origin;
                t.n_junctions += 1;
            }
        } else if (m == positive_sign or m == negative_sign) {
            const positive = m == positive_sign;
            direction = if (prev.axis() == .x) (if (positive) Direction.down else Direction.up) else (if (positive) Direction.right else Direction.left);
        } else if (m == pop_code) {
            while (depth > 0 and stack[depth - 1].next >= stack[depth - 1].n) depth -= 1;
            const top = &stack[depth - 1];
            pos = top.at;
            t.newRun(pos);
            direction = top.dirs[top.next];
            top.next += 1;
        } else {
            const blocked = prev.reverse();
            const junction = Junction.of(m).?;
            const out = junction.outgoing();
            var p: Pending = .{ .at = pos, .dirs = undefined, .n = @intCast(out.len - 1), .next = 0 };
            direction = if (out[0] == blocked) .left else out[0];
            for (out[1..], 0..) |d, q| p.dirs[q] = if (d == blocked) .left else d;
            stack[depth] = p;
            depth += 1;
            t.junctions[t.n_junctions] = pos;
            t.kinds[t.n_junctions] = junction.shape();
            t.n_junctions += 1;
        }
        pos = .{ .x = pos.x +% direction.dx() *% r.lengths[k], .y = pos.y +% direction.dy() *% r.lengths[k] };
        t.push(pos);
        prev = direction;
    }
}
