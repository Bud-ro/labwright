//! DRAFT: The laws that hold the wires of a VI snippet to the picture of its block diagram that the snippet is.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const objects = @import("objects.zig");
const lw = internal.lw;
const png = internal.rsrc.png;
const Ctx = law.Ctx;
const Object = lw.tree.Object;
const Point = lw.tree.Point;
const Rect = lw.tree.Rect;

fn visible(o: *const Object) bool {
    var at: ?*const Object = o.owner;
    while (at) |x| : (at = x.owner) {
        if (x.kind != .frame) continue;
        const s = x.owner orelse continue;
        if (!s.kind.is(lw.tree.Structure)) continue;
        if (s.as.structure.shown != x) return false;
    }
    return true;
}

pub const positive = internal.rsrc.snippet.positive;

fn covers(o: *const Object) bool {
    return o.kind != .wire and o.kind != .frame and !o.kind.is(lw.tree.Structure);
}

/// DRAFT: The band around a run of a wire where the picture draws another wire crossing it, with the gap LabVIEW
/// leaves on either side.
const Crossing = struct { wire: *const Object, band: Rect };

const crossing_reach = 2;

const Scene = struct {
    pic: png.Picture,
    covered: []const Rect,
    crossings: []const Crossing = &.{},

    fn hidden(s: Scene, h: i64, v: i64) bool {
        for (s.covered) |r| {
            if (h >= r.left and h < r.right and v >= r.top and v < r.bottom) return true;
        }
        return false;
    }

    fn crossed(s: Scene, o: *const Object, h: i64, v: i64) bool {
        for (s.crossings) |c| {
            const r = c.band;
            if (c.wire != o and h >= r.left and h <= r.right and v >= r.top and v <= r.bottom) return true;
        }
        return false;
    }

    const Tally = struct { samples: u32 = 0, exact: u32 = 0, near: u32 = 0 };

    fn Walk(V: type) type {
        return struct {
            fn run(s: Scene, o: *const Object, visit: *V) void {
                for (o.as.wire.segments.items()) |g| {
                    const sx: i64 = std.math.sign(@as(i64, g.to.h) - g.from.h);
                    const sy: i64 = std.math.sign(@as(i64, g.to.v) - g.from.v);
                    var h: i64 = g.from.h;
                    var v: i64 = g.from.v;
                    while (true) : ({
                        h += sx;
                        v += sy;
                    }) {
                        if (!s.hidden(h, v) and !s.crossed(o, h, v)) visit.sample(h, v, sx, sy);
                        if (h == g.to.h and v == g.to.v) break;
                    }
                }
            }
        };
    }

    fn dominant(s: Scene, o: *const Object, ox: i64, oy: i64) u32 {
        const Count = struct {
            s: Scene,
            ox: i64,
            oy: i64,
            colors: [16]struct { c: u32, n: u32 } = @splat(.{ .c = white, .n = 0 }),

            fn sample(c: *@This(), h: i64, v: i64, _: i64, _: i64) void {
                const px = c.s.pic.at(h + c.ox, v + c.oy) orelse return;
                if (px == white) return;
                for (&c.colors) |*k| {
                    if (k.c == px or k.n == 0) {
                        k.c = px;
                        k.n += 1;
                        return;
                    }
                }
            }
        };
        var c: Count = .{ .s = s, .ox = ox, .oy = oy };
        Walk(Count).run(s, o, &c);
        var best: u32 = white;
        var n: u32 = 0;
        for (c.colors) |k| {
            if (k.n > n) {
                best = k.c;
                n = k.n;
            }
        }
        return best;
    }

    fn tally(s: Scene, o: *const Object, ox: i64, oy: i64, color: u32) Tally {
        const Count = struct {
            s: Scene,
            ox: i64,
            oy: i64,
            color: u32,
            t: Tally = .{},

            fn is(c: *@This(), x: i64, y: i64) bool {
                return c.s.pic.at(x, y) == c.color;
            }

            fn sample(c: *@This(), h: i64, v: i64, sx: i64, sy: i64) void {
                const x = h + c.ox;
                const y = v + c.oy;
                c.t.samples += 1;
                if (c.is(x, y) or c.is(x - sx, y - sy) or c.is(x + sx, y + sy)) c.t.exact += 1;
                for ([_]i64{ -1, 0, 1 }) |dy| {
                    for ([_]i64{ -1, 0, 1 }) |dx| {
                        if (c.is(x + dx, y + dy)) {
                            c.t.near += 1;
                            return;
                        }
                    }
                }
            }
        };
        var c: Count = .{ .s = s, .ox = ox, .oy = oy, .color = color };
        Walk(Count).run(s, o, &c);
        return c.t;
    }
};

pub const white = internal.rsrc.snippet.white;

fn partClass(t: ?*const Object) []const u8 {
    const x = t orelse return "none";
    if (x.class == .panel_terminal) return "panel_terminal";
    const d = x.as.terminal_holder.dco_ref orelse return "none";
    return @tagName(d.class);
}

/// DRAFT: A snippet without a watermark whose VI holds a block diagram: its picture, its VI, the rectangle of what
/// the block diagram paints, and the frame the model gives with what to add to a point of the heap for its pixel.
pub const Framed = struct { pic: png.Picture, vi: *const lw.Vi, box: Rect, frame: lw.pictures.Snippet.Frame, ox: i64, oy: i64 };

/// DRAFT: The snippet `bytes` as `Framed` holds it; null where the snippet is none such.
pub fn framed(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) ?Framed {
    if (ctx.source != .snippet) return null;
    const doc = parsed catch return null;
    const vi = doc.vi() orelse return null;
    if (vi.block_diagram.root == null) return null;
    const status = vi.settings.status;
    if (status.evaluation or status.student) return null;
    const box = internal.rsrc.snippet.content(vi.block_diagram.paint.items()) orelse return null;
    const pic = ctx.memo.?.picture(bytes) catch |e| {
        ctx.fail("the picture does not decode: {t}", .{e});
        return null;
    };
    const s = doc.snippet.?;
    return .{ .pic = pic, .vi = vi, .box = box, .frame = s.frame, .ox = s.offset_h, .oy = s.offset_v };
}

fn framesContent(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) ctx.fail("the picture is {d} wider and {d} taller than the content", .{ @as(i64, f.pic.width) - (@as(i64, f.box.right) - f.box.left), @as(i64, f.pic.height) - (@as(i64, f.box.bottom) - f.box.top) });
}

const least_samples = 8;
const agreeing_percent = 90;
const max_shift = 4;

fn agrees(part: u32, whole: u32) bool {
    return @as(u64, part) * 100 >= @as(u64, whole) * agreeing_percent;
}

/// DRAFT: How the wires that show in one snippet compare with its picture.
pub const Judged = struct {
    shown: u32 = 0,
    judged: u32 = 0,
    agreeing: u32 = 0,
    displaced: u32 = 0,
    absent: u32 = 0,
    unwalked: u32 = 0,
    /// DRAFT: of the junctions of the wires drawn along their routes, those drawn with a dot, without one, whose look
    /// is not read, and those a node, terminal or label covers
    junctions: std.EnumArray(Look, u32) = .initFill(0),
    /// DRAFT: of the other points where the routes of those wires fork, at their first point or past an end
    others: std.EnumArray(Look, u32) = .initFill(0),
    /// DRAFT: of the ends of the judged wires, those that lie on the area of their terminal, off it, and those no run
    /// of the wire meets
    ends_on: u32 = 0,
    ends_off: u32 = 0,
    ends_unmet: u32 = 0,
};

/// DRAFT: Which of the comparisons `judge` makes records a violation.
pub const Aspect = enum { routes, junctions, ends };

/// DRAFT: How a point where three runs of a wire meet looks in the picture.
pub const Look = enum {
    dot,
    plain,
    /// DRAFT: not read: the point is not where exactly three runs meet, or something else is drawn beside it
    unread,
    covered,
};

/// DRAFT: How far from a point a junction's dot reaches, at most, and from how far the picture shows what lies
/// beneath: a dot covers the pixels 2 and 3 away from the point toward the side no run leaves it on, and the
/// pixels 4 and 5 away show what lies beneath.
const dot_near = 2;
const dot_far = 3;
const beneath_near = 4;
const beneath_far = 5;

const Heading = enum(u2) { up, left, down, right };
const steps = [4][2]i64{ .{ 0, -1 }, .{ -1, 0 }, .{ 0, 1 }, .{ 1, 0 } };

/// DRAFT: How the point `p` of wire `o` looks: where three runs meet it, whether the pixels on the fourth side that a
/// dot covers differ from those beyond, which show what lies beneath.
fn look(s: Scene, o: *const Object, p: Point, ox: i64, oy: i64) Look {
    if (s.hidden(p.h, p.v)) return .covered;
    var leaves: [4]bool = @splat(false);
    for (o.as.wire.segments.items()) |g| {
        for ([2]Point{ g.from, g.to }, [2]Point{ g.to, g.from }) |here, there| {
            if (!std.meta.eql(here, p) or std.meta.eql(here, there)) continue;
            const h: Heading = if (there.v < here.v) .up else if (there.h < here.h) .left else if (there.v > here.v) .down else .right;
            leaves[@backingInt(h)] = true;
        }
    }
    if (std.mem.count(bool, &leaves, &.{true}) != 3) return .unread;
    const free = std.mem.findScalar(bool, &leaves, false).?;
    const step = steps[free];
    const At = struct {
        pic: png.Picture,
        x: i64,
        y: i64,
        step: [2]i64,
        fn at(a: @This(), away: i64, side: i64) ?u32 {
            return a.pic.at(a.x + away * a.step[0] + side * a.step[1], a.y + away * a.step[1] + side * a.step[0]);
        }
    };
    const a: At = .{ .pic = s.pic, .x = p.h + ox, .y = p.v + oy, .step = step };
    const beneath = a.at(beneath_far, 0) orelse return .unread;
    var differ: u32 = 0;
    for ([_]i64{ -1, 0, 1 }) |side| {
        if (a.at(beneath_near, side) != beneath or a.at(beneath_far, side) != beneath) return .unread;
        for ([_]i64{ dot_near, dot_far }) |away| differ += @intFromBool(a.at(away, side) != beneath);
    }
    return switch (differ) {
        0 => .plain,
        1 => .unread,
        else => .dot,
    };
}

fn onArea(p: Point, a: Rect) bool {
    return p.h >= a.left and p.h <= a.right and p.v >= a.top and p.v <= a.bottom;
}

fn ends(ctx: *Ctx, o: *const Object, j: *Judged, aspect: Aspect) void {
    const w = o.as.wire;
    for (w.terminals.items()) |end| {
        const t = end orelse continue;
        const met = for (w.ends.items()) |e| {
            if (e.terminal == t) break e;
        } else {
            j.ends_unmet += 1;
            if (aspect == .ends) ctx.fail("wire {d}: no run meets its end on {s}", .{ o.oid, partClass(t) });
            continue;
        };
        const a = t.as.terminal_holder.area;
        if (onArea(met.point, a)) {
            j.ends_on += 1;
            continue;
        }
        j.ends_off += 1;
        if (aspect == .ends) ctx.fail("wire {d}: its end at {d},{d} lies off the area {d},{d},{d},{d} of its terminal on {s}", .{ o.oid, met.point.h, met.point.v, a.left, a.top, a.right, a.bottom, partClass(t) });
    }
}

fn forks(s: Scene, o: *const Object, ox: i64, oy: i64, j: *Judged) void {
    const w = o.as.wire;
    for (w.junctions.items()) |p| j.junctions.getPtr(look(s, o, p, ox, oy)).* += 1;
    for (w.segments.items()) |g| {
        if (g.to_fork == .through) j.others.getPtr(look(s, o, g.to, ox, oy)).* += 1;
    }
    const first = w.segments.items()[0];
    if (first.from_fork == .start) j.others.getPtr(look(s, o, first.from, ox, oy)).* += 1;
}

/// DRAFT: Compares each wire that shows in the snippet `bytes` with its picture, recording a violation for each
/// that disagrees in `aspect`; null where the snippet is not one whose picture frames its content.
pub fn judge(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc, aspect: Aspect) ?Judged {
    const f = framed(ctx, bytes, parsed) orelse return null;
    const paints = f.vi.block_diagram.paint.items();
    if (f.frame == .none) return null;
    var built: Built = .{};
    defer built.deinit(ctx.gpa);
    const scene = built.scene(ctx.gpa, f.pic, paints);
    const ox = f.ox;
    const oy = f.oy;
    var j: Judged = .{};
    for (paints) |p| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !visible(o)) continue;
        const w = o.as.wire;
        if (w.compressed_wire_table.shape == .none) continue;
        j.shown += 1;
        const first = if (w.terminals.len > 0) w.terminals.items()[0] else null;
        const second = if (w.terminals.len > 1) w.terminals.items()[1] else null;
        if (w.segments.len == 0) {
            j.unwalked += 1;
            if (aspect == .routes) ctx.fail("wire {d}, a {t} from {s}, is not walked", .{ o.oid, w.compressed_wire_table.shape, partClass(first) });
            continue;
        }
        const t = scene.tally(o, ox, oy, scene.dominant(o, ox, oy));
        if (t.samples < least_samples) continue;
        j.judged += 1;
        ends(ctx, o, &j, aspect);
        if (agrees(t.near, t.samples)) {
            j.agreeing += 1;
            forks(scene, o, ox, oy, &j);
            continue;
        }
        var best: struct { dx: i64 = 0, dy: i64 = 0, exact: u32 = 0 } = .{};
        var dy: i64 = -max_shift;
        while (dy <= max_shift) : (dy += 1) {
            var dx: i64 = -max_shift;
            while (dx <= max_shift) : (dx += 1) {
                const u = scene.tally(o, ox + dx, oy + dy, scene.dominant(o, ox + dx, oy + dy));
                if (u.exact > best.exact) best = .{ .dx = dx, .dy = dy, .exact = u.exact };
            }
        }
        if (agrees(best.exact, t.samples)) {
            j.displaced += 1;
            if (aspect == .routes) ctx.fail("wire {d}, a {t} from {s} to {s}, is drawn {d},{d} from its route", .{ o.oid, w.compressed_wire_table.shape, partClass(first), partClass(second), best.dx, best.dy });
        } else {
            j.absent += 1;
            if (aspect == .routes) ctx.fail("wire {d}, a {t} from {s} to {s}, is not drawn along its route: {d} of {d} points", .{ o.oid, w.compressed_wire_table.shape, partClass(first), partClass(second), t.near, t.samples });
        }
    }
    if (aspect == .junctions) {
        const dots = j.junctions.get(.dot);
        const plain = j.junctions.get(.plain);
        if (dots > 0 and plain > 0) ctx.fail("{d} junctions are drawn with a dot and {d} without", .{ dots, plain });
        const others = j.others.get(.dot);
        if (others > 0) ctx.fail("{d} points where a route forks but no junction lies are drawn with a dot", .{others});
    }
    return j;
}

/// DRAFT: What a `Scene` of a snippet covers: the rectangles of its nodes, terminals and labels, and the bands
/// around the runs of its shown wires.
const Built = struct {
    covered: std.ArrayList(Rect) = .empty,
    crossings: std.ArrayList(Crossing) = .empty,

    fn deinit(b: *Built, gpa: std.mem.Allocator) void {
        b.covered.deinit(gpa);
        b.crossings.deinit(gpa);
    }

    fn scene(b: *Built, gpa: std.mem.Allocator, pic: png.Picture, paints: []const lw.geometry.Paint) Scene {
        for (paints) |p| {
            if (covers(p.object) and positive(p.rect)) b.covered.append(gpa, p.rect) catch law.oom();
        }
        for (paints) |p| {
            if (p.part != .whole or p.object.kind != .wire or !visible(p.object)) continue;
            for (p.object.as.wire.segments.items()) |g| {
                const band: Rect = .{ .left = @min(g.from.h, g.to.h) - crossing_reach, .right = @max(g.from.h, g.to.h) + crossing_reach, .top = @min(g.from.v, g.to.v) - crossing_reach, .bottom = @max(g.from.v, g.to.v) + crossing_reach };
                b.crossings.append(gpa, .{ .wire = p.object, .band = band }) catch law.oom();
            }
        }
        return .{ .pic = pic, .covered = b.covered.items, .crossings = b.crossings.items };
    }
};

fn rgbOf(c: lw.tree.Color) ?u32 {
    if (c.kind != .rgb) return null;
    return @as(u32, c.red) << 16 | @as(u32, c.green) << 8 | c.blue;
}

fn wireColors(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const paints = f.vi.block_diagram.paint.items();
    if (f.frame == .none) return ctx.skip();
    var built: Built = .{};
    defer built.deinit(ctx.gpa);
    const scene = built.scene(ctx.gpa, f.pic, paints);
    var judged: u32 = 0;
    for (paints) |p| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !visible(o) or o.as.wire.broken or o.as.wire.segments.len == 0) continue;
        const painted = rgbOf(p.color) orelse continue;
        const drawn = scene.dominant(o, f.ox, f.oy);
        const t = scene.tally(o, f.ox, f.oy, drawn);
        if (t.samples < least_samples or !agrees(t.near, t.samples)) continue;
        judged += 1;
        if (!agrees(scene.tally(o, f.ox, f.oy, painted).near, t.samples)) ctx.fail("wire {d} carrying {t}, a {t} at depth {d}, is drawn {x:0>6} but painted {x:0>6}", .{ o.oid, internal.rsrc.paint.wireInk(o), o.as.wire.last_signal_kind.code, o.as.wire.last_signal_kind.depth, drawn, painted });
    }
    if (judged == 0) ctx.skip();
}

fn wiresDrawn(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    _ = judge(ctx, bytes, parsed, .routes) orelse return ctx.skip();
}

fn junctionsDotted(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    _ = judge(ctx, bytes, parsed, .junctions) orelse return ctx.skip();
}

fn endsOnTerminals(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    _ = judge(ctx, bytes, parsed, .ends) orelse return ctx.skip();
}

/// DRAFT: Of the points of a broken wire that nothing covers, at least this many percent and at most `dashed_most`
/// are black, as dashes of black are.
const dashed_least = 30;
const dashed_most = 70;
const black = 0x000000;

fn brokenDashed(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const paints = f.vi.block_diagram.paint.items();
    if (f.frame == .none) return ctx.skip();
    var covered: std.ArrayList(Rect) = .empty;
    defer covered.deinit(ctx.gpa);
    for (paints) |p| {
        if (covers(p.object) and positive(p.rect)) covered.append(ctx.gpa, p.rect) catch law.oom();
    }
    const scene: Scene = .{ .pic = f.pic, .covered = covered.items };
    const ox = f.ox;
    const oy = f.oy;
    for (paints) |p| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !o.as.wire.broken or !visible(o) or o.as.wire.segments.len == 0) continue;
        const Count = struct {
            s: Scene,
            ox: i64,
            oy: i64,
            points: u32 = 0,
            black: u32 = 0,
            fn sample(c: *@This(), h: i64, v: i64, _: i64, _: i64) void {
                c.points += 1;
                if (c.s.pic.at(h + c.ox, v + c.oy) == black) c.black += 1;
            }
        };
        var c: Count = .{ .s = scene, .ox = ox, .oy = oy };
        Scene.Walk(Count).run(scene, o, &c);
        if (c.points < least_samples) continue;
        if (c.black * 100 < c.points * dashed_least or c.black * 100 > c.points * dashed_most) ctx.fail("broken wire {d}: {d} of its {d} points are black", .{ o.oid, c.black, c.points });
    }
}

/// DRAFT: The pixels of the cross LabVIEW draws on a broken wire, a row of its box each, its left column the highest
/// bit.
const cross_rows = [_]u8{ 0b01000010, 0b11100111, 0b01101110, 0b00011100, 0b00111000, 0b01110110, 0b11100111, 0b01000010 };

/// DRAFT: Whether the box `r` of `pic` holds the cross exactly: red where it covers, other than red where it does not.
fn crossed(pic: png.Picture, r: Rect, ox: i64, oy: i64) bool {
    if (@as(i64, r.bottom) - r.top != cross_rows.len or @as(i64, r.right) - r.left != 8) return false;
    for (cross_rows, 0..) |bits, y| {
        for (0..8) |x| {
            const covers_it = bits >> @intCast(7 - x) & 1 == 1;
            const px = pic.at(r.left + @as(i64, @intCast(x)) + ox, r.top + @as(i64, @intCast(y)) + oy);
            if ((px == coercion_red) != covers_it) return false;
        }
    }
    return true;
}

fn brokenCrossed(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const paints = f.vi.block_diagram.paint.items();
    if (f.frame == .none) return ctx.skip();
    const ox = f.ox;
    const oy = f.oy;
    for (paints) |p| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !o.as.wire.broken or !visible(o) or o.as.wire.segments.len == 0) continue;
        const cross = for (paints) |q| {
            if (q.part == .broken_cross and q.object == o) break q;
        } else {
            ctx.fail("broken wire {d} has no cross painted", .{o.oid});
            continue;
        };
        if (!crossed(f.pic, cross.rect, ox, oy)) ctx.fail("broken wire {d} is drawn without the cross at {any}", .{ o.oid, cross.rect });
    }
}

/// DRAFT: How a loop tunnel is drawn: its picture is a square with a border of one pixel, `tunnel_side` wide, filled
/// solid, or filled with brackets across its middle row, one pixel in from the border, or otherwise.
const TunnelLook = enum { solid, brackets, other };

const tunnel_side = 9;

fn tunnelLook(pic: png.Picture, r: Rect, ox: i64, oy: i64) ?TunnelLook {
    if (r.right - r.left != tunnel_side or r.bottom - r.top != tunnel_side) return null;
    const y = @divFloor(@as(i64, r.top) + r.bottom, 2) + oy;
    const x = @as(i64, r.left) + ox;
    const middle = pic.at(x + tunnel_side / 2, y) orelse return null;
    const fill = pic.at(x + 1, y) orelse return null;
    const bracket = pic.at(x + 2, y) orelse return null;
    if (bracket == middle) return .solid;
    return if (fill == middle) .brackets else .other;
}

fn tunnelsBracketed(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const paints = f.vi.block_diagram.paint.items();
    if (f.frame == .none) return ctx.skip();
    const ox = f.ox;
    const oy = f.oy;
    for (paints) |p| {
        const o = p.object;
        if (o.kind != .tunnel or !p.flags.wire_terminal or !visible(o)) continue;
        if (o.as.tunnel.indexer == null) continue;
        const shown = tunnelLook(f.pic, p.rect, ox, oy) orelse continue;
        if ((shown == .brackets) != o.as.tunnel.indexes) ctx.fail("tunnel {d} of type {t} with obj_flags 0x{x} is drawn {t}", .{ o.oid, o.as.tunnel.tunnel_type, o.obj_flags.word, shown });
    }
}

fn dotted(pic: png.Picture, r: Rect, ox: i64, oy: i64) ?bool {
    if (r.right - r.left != tunnel_side or r.bottom - r.top != tunnel_side) return null;
    const y = @divFloor(@as(i64, r.top) + r.bottom, 2) + oy;
    const x = @as(i64, r.left) + ox + tunnel_side / 2;
    const middle = pic.at(x, y) orelse return null;
    const left = pic.at(x - 1, y) orelse return null;
    const right = pic.at(x + 1, y) orelse return null;
    return middle != white and left == white and right == white;
}

fn tunnelsDotted(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const paints = f.vi.block_diagram.paint.items();
    if (f.frame == .none) return ctx.skip();
    const ox = f.ox;
    const oy = f.oy;
    for (paints) |p| {
        const o = p.object;
        if (o.kind != .tunnel or o.class == .loop_tunnel or !p.flags.wire_terminal or !visible(o)) continue;
        const shown = dotted(f.pic, p.rect, ox, oy) orelse continue;
        if (shown != o.obj_flags.tunnel.uses_default) ctx.fail("tunnel {d} with obj_flags 0x{x} is drawn {s}", .{ o.oid, o.obj_flags.word, if (shown) "with a dot" else "without one" });
    }
}

/// DRAFT: The color LabVIEW draws a coercion dot in, and the lengths of the edge of the terminal along which it
/// draws one: a triangle whose rows, from that edge inward, are 2 shorter at each end than the row before.
const coercion_red = 0xff0000;
const coercion_bases = [_]i64{ 6, 4 };

/// DRAFT: Whether a coercion dot lies in `r`: a triangle of `coercion_red` pointing in from any side, with no
/// pixel of that color touching it.
fn coercionDot(pic: png.Picture, r: Rect, ox: i64, oy: i64) bool {
    var y: i64 = r.top;
    while (y < r.bottom) : (y += 1) {
        var x: i64 = r.left;
        while (x < r.right) : (x += 1) {
            if (pic.at(x + ox, y + oy) != coercion_red) continue;
            for (steps) |in| {
                const along = [2]i64{ in[1], in[0] };
                for (coercion_bases) |base| {
                    if (triangle(pic, x + ox, y + oy, in, along, base)) return true;
                }
            }
        }
    }
    return false;
}

fn triangle(pic: png.Picture, x: i64, y: i64, in: [2]i64, along: [2]i64, base: i64) bool {
    var depth: i64 = -1;
    while (depth <= @divTrunc(base, 2)) : (depth += 1) {
        var i: i64 = -1;
        while (i <= base) : (i += 1) {
            const inside = depth >= 0 and depth < @divTrunc(base, 2) and i >= depth and i < base - depth;
            const px = pic.at(x + depth * in[0] + i * along[0], y + depth * in[1] + i * along[1]);
            if ((px == coercion_red) != inside) return false;
        }
    }
    return true;
}

/// DRAFT: Whether the wire of terminal `o` carries a subarray or substring whose elements are those of the type of
/// the part `o` holds, innermost arrays aside.
fn takesSubset(o: *const Object) bool {
    const h = o.as.terminal_holder;
    const w = h.wire.?.as.wire;
    const carried = lw.types.resolved((w.type orelse return false).*).code;
    if (carried != .sub_array and carried != .sub_string) return false;
    var t = lw.types.resolved(((h.dco_ref orelse return false).type_desc_index orelse return false).*);
    while (t.code == .array) t = lw.types.resolved(t.as.array.element);
    return t.code == w.last_signal_kind.code;
}

fn coercionDotted(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const ox = f.ox;
    const oy = f.oy;
    const Visit = struct {
        ctx: *Ctx,
        pic: png.Picture,
        ox: i64,
        oy: i64,
        pub fn object(v: *@This(), held: objects.Held) void {
            const o = held.object;
            if (o.kind != .terminal_holder or !visible(o)) return;
            const h = o.as.terminal_holder;
            if (h.wire == null or !positive(h.area)) return;
            const shown = coercionDot(v.pic, h.area, v.ox, v.oy);
            if (shown != (o.obj_flags.terminal_holder.coerced and !takesSubset(o))) v.ctx.fail("terminal {d} of class 0x{x}, a {t} of a part of class 0x{x}, with obj_flags 0x{x} is drawn {s}", .{ o.oid, @backingInt(o.class), h.direction, if (h.dco_ref) |d| @backingInt(d.class) else 0, o.obj_flags.word, if (shown) "with a coercion dot" else "without one" });
        }
    };
    var v: Visit = .{ .ctx = ctx, .pic = f.pic, .ox = ox, .oy = oy };
    const doc = parsed catch return;
    objects.walk(ctx.gpa, doc, f.vi, &v);
}

/// DRAFT: Whether every pixel of the coercion dot the row `p` paints is `coercion_red` in `pic`.
fn paintedRed(pic: png.Picture, p: lw.geometry.Paint, ox: i64, oy: i64) bool {
    const r = p.rect;
    const vertical = !p.flags.from_top and !p.flags.from_bottom;
    const depth: i64 = if (vertical) @as(i64, r.right) - r.left else @as(i64, r.bottom) - r.top;
    const base: i64 = if (vertical) @as(i64, r.bottom) - r.top else @as(i64, r.right) - r.left;
    var d: i64 = 0;
    while (d < depth) : (d += 1) {
        var i: i64 = d;
        while (i < base - d) : (i += 1) {
            const x: i64 = if (vertical) r.left + d else r.left + i;
            const y: i64 = if (vertical) r.top + i else if (p.flags.from_top) r.top + d else r.bottom - 1 - d;
            if (pic.at(x + ox, y + oy) != coercion_red) return false;
        }
    }
    return true;
}

fn coercionPainted(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const paints = f.vi.block_diagram.paint.items();
    if (f.frame == .none) return ctx.skip();
    const ox = f.ox;
    const oy = f.oy;
    for (paints) |p| {
        if (p.part != .coercion_dot) continue;
        const o = p.object;
        if (!paintedRed(f.pic, p, ox, oy)) ctx.fail("the coercion dot of terminal {d} of class 0x{x}, of a node of class 0x{x}, at {any} lies off red", .{ o.oid, @backingInt(o.class), if (o.as.terminal_holder.node) |n| @backingInt(n.class) else 0, p.rect });
    }
}

/// DRAFT: The colors of the diagram grid's lines and of its darker lines, every how many lines a darker one lies
/// where the grid's spacing is at most `grid_major_most`, line 0 being darker at any spacing, how far around a wire's runs its band reaches, how many uncovered pixels a column or row needs to be judged, and
/// what share of them, in percent, makes it a line.
const grid_line = 0xe2e2e2;
const grid_cross = 0xc9c9c9;
const grid_major = 5;
const grid_major_most = 10;
const grid_wire_reach = 3;
const grid_least = 20;
const grid_border = 10;
const grid_percent = 50;

/// DRAFT: Of the columns or rows of a snippet's content, the uncovered pixels of each, how many of them are of the
/// grid's colors and how many of its darker color.
const GridCounts = struct { free: []u32, gray: []u32, dark: []u32 };

fn markRect(mask: []bool, box: Rect, width: i64, left: i64, top: i64, right: i64, bottom: i64) void {
    var y = @max(top, box.top);
    while (y < @min(bottom, box.bottom)) : (y += 1) {
        var x = @max(left, box.left);
        while (x < @min(right, box.right)) : (x += 1) mask[@intCast((y - box.top) * width + x - box.left)] = true;
    }
}

/// DRAFT: Marks in `mask`, a pixel of the content `box` each, the pixels a row of `paints` covers: those of a node,
/// terminal or label, those of a band around a wire's runs, and those of the border band of a structure or frame,
/// whose interior shows the grid.
fn gridCovered(mask: []bool, box: Rect, paints: []const lw.geometry.Paint) void {
    const w: i64 = @as(i64, box.right) - box.left;
    for (paints) |p| {
        const r = p.rect;
        if (p.object.kind == .wire) {
            for (p.object.as.wire.segments.items()) |g| markRect(mask, box, w, @as(i64, @min(g.from.h, g.to.h)) - grid_wire_reach, @as(i64, @min(g.from.v, g.to.v)) - grid_wire_reach, @as(i64, @max(g.from.h, g.to.h)) + grid_wire_reach + 1, @as(i64, @max(g.from.v, g.to.v)) + grid_wire_reach + 1);
        } else if (p.object.kind == .frame or p.object.kind.is(lw.tree.Structure)) {
            markRect(mask, box, w, r.left, r.top, r.right, @as(i64, r.top) + grid_border);
            markRect(mask, box, w, r.left, @as(i64, r.bottom) - grid_border, r.right, r.bottom);
            markRect(mask, box, w, r.left, r.top, @as(i64, r.left) + grid_border, r.bottom);
            markRect(mask, box, w, @as(i64, r.right) - grid_border, r.top, r.right, r.bottom);
        } else markRect(mask, box, w, r.left, r.top, r.right, r.bottom);
    }
}

fn gridOnMultiples(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const spacing: i64 = f.vi.settings.diagram_grid;
    if (spacing == 0) return ctx.skip();
    const paints = f.vi.block_diagram.paint.items();
    const w: usize = @intCast(@as(i64, f.box.right) - f.box.left);
    const h: usize = @intCast(@as(i64, f.box.bottom) - f.box.top);
    var axes: [2]GridCounts = undefined;
    for (&axes, [2]usize{ w, h }) |*a, n| {
        a.free = ctx.gpa.alloc(u32, n) catch law.oom();
        a.gray = ctx.gpa.alloc(u32, n) catch law.oom();
        a.dark = ctx.gpa.alloc(u32, n) catch law.oom();
        @memset(a.free, 0);
        @memset(a.gray, 0);
        @memset(a.dark, 0);
    }
    defer for (axes) |a| {
        ctx.gpa.free(a.free);
        ctx.gpa.free(a.gray);
        ctx.gpa.free(a.dark);
    };
    const mask = ctx.gpa.alloc(bool, w * h) catch law.oom();
    defer ctx.gpa.free(mask);
    @memset(mask, false);
    gridCovered(mask, f.box, paints);
    for (0..h) |y| {
        for (0..w) |x| {
            const hh = @as(i64, @intCast(x)) + f.box.left;
            const vv = @as(i64, @intCast(y)) + f.box.top;
            if (mask[y * w + x]) continue;
            const px = f.pic.at(hh + f.ox, vv + f.oy) orelse continue;
            const gray = px == grid_line or px == grid_cross;
            axes[0].free[x] += 1;
            axes[1].free[y] += 1;
            axes[0].gray[x] += @intFromBool(gray);
            axes[1].gray[y] += @intFromBool(gray);
            axes[0].dark[x] += @intFromBool(px == grid_cross);
            axes[1].dark[y] += @intFromBool(px == grid_cross);
        }
    }
    var multiples: u32 = 0;
    var drawn: u32 = 0;
    for (axes, [2]i64{ f.box.left, f.box.top }) |a, start| {
        for (a.free, a.gray, 0..) |free, gray, i| {
            if (free < grid_least or @mod(@as(i64, @intCast(i)) + start, spacing) != 0) continue;
            multiples += 1;
            drawn += @intFromBool(gray * 100 > free * grid_percent);
        }
    }
    if (multiples == 0 or drawn * 2 < multiples) return ctx.skip();
    for (axes, [2]i64{ f.box.left, f.box.top }, [2][]const u8{ "column", "row" }) |a, start, name| {
        for (a.free, a.gray, a.dark, 0..) |free, gray, dark, i| {
            const at = @as(i64, @intCast(i)) + start;
            if (free < grid_least or gray * 100 <= free * grid_percent) continue;
            if (@mod(at, spacing) != 0) ctx.fail("a grid line lies on {s} {d}, off the multiples of {d}", .{ name, at, spacing });
            const major = at == 0 or (spacing <= grid_major_most and @mod(at, spacing * grid_major) == 0);
            if ((dark * 2 > gray) != major) ctx.fail("the grid line on {s} {d} of a grid of {d} is drawn {s}", .{ name, at, spacing, if (dark * 2 > gray) "darker" else "lighter" });
        }
    }
}

/// DRAFT: How many pixels of a region of a picture have each color.
pub const Census = struct {
    counts: std.AutoHashMapUnmanaged(u32, u32) = .empty,

    pub fn add(c: *Census, gpa: std.mem.Allocator, px: u32) void {
        const e = c.counts.getOrPut(gpa, px) catch law.oom();
        e.value_ptr.* = if (e.found_existing) e.value_ptr.* + 1 else 1;
    }

    /// DRAFT: The color most of the counted pixels have, the least such color where several tie; null where none
    /// was counted.
    pub fn most(c: Census) ?u32 {
        var best: ?u32 = null;
        var n: u32 = 0;
        var it = c.counts.iterator();
        while (it.next()) |e| {
            if (e.value_ptr.* > n or (e.value_ptr.* == n and e.key_ptr.* < best.?)) {
                best = e.key_ptr.*;
                n = e.value_ptr.*;
            }
        }
        return best;
    }

    pub fn has(c: Census, color: u32) bool {
        return c.counts.contains(color);
    }

    pub fn deinit(c: *Census, gpa: std.mem.Allocator) void {
        c.counts.deinit(gpa);
    }
};

/// DRAFT: The color most pixels of `r` of the heap have in `pic`, where a point of the heap lies `ox`, `oy` from its
/// pixel, leaving out those the rect of a row of `over` holds; null where none is left.
fn modeOf(gpa: std.mem.Allocator, pic: png.Picture, r: Rect, ox: i64, oy: i64, over: []const lw.geometry.Paint) ?u32 {
    var c: Census = .{};
    defer c.deinit(gpa);
    var y: i64 = r.top;
    while (y < r.bottom) : (y += 1) {
        var x: i64 = r.left;
        pixels: while (x < r.right) : (x += 1) {
            for (over) |q| {
                if (x >= q.rect.left and x < q.rect.right and y >= q.rect.top and y < q.rect.bottom) continue :pixels;
            }
            c.add(gpa, pic.at(x + ox, y + oy) orelse continue);
        }
    }
    return c.most();
}

/// DRAFT: Whether at least `agreeing_percent` of the pixels of the outer ring of `r` are `color`.
fn ringIs(pic: png.Picture, r: Rect, ox: i64, oy: i64, color: u32) bool {
    var n: u32 = 0;
    var of: u32 = 0;
    var x: i64 = r.left;
    while (x < r.right) : (x += 1) {
        for ([2]i64{ r.top, @as(i64, r.bottom) - 1 }) |y| {
            of += 1;
            n += @intFromBool(pic.at(x + ox, y + oy) == color);
        }
    }
    var y: i64 = @as(i64, r.top) + 1;
    while (y < @as(i64, r.bottom) - 1) : (y += 1) {
        for ([2]i64{ r.left, @as(i64, r.right) - 1 }) |xx| {
            of += 1;
            n += @intFromBool(pic.at(xx + ox, y + oy) == color);
        }
    }
    return agrees(n, of);
}

fn rowNodesDrawn(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.vi.block_diagram.paint.items();
    var judged: u32 = 0;
    for (paints, 0..) |p, k| {
        const color = rgbOf(p.color) orelse continue;
        const r = p.rect;
        switch (p.part) {
            .whole => {
                if (!p.flags.rows) continue;
                judged += 1;
                if (p.object.class != .event_data_node) {
                    if (!ringIs(f.pic, r, f.ox, f.oy, color)) ctx.fail("the border of {t} {d} at {any} is not drawn {x:0>6}", .{ p.object.class, p.object.oid, r, color });
                    continue;
                }
                const top = modeOf(ctx.gpa, f.pic, .{ .top = r.top, .left = r.left + 1, .bottom = r.top + 1, .right = r.right }, f.ox, f.oy, &.{});
                const right = modeOf(ctx.gpa, f.pic, .{ .top = r.top, .left = r.right - 1, .bottom = r.bottom, .right = r.right }, f.ox, f.oy, &.{});
                if (top != color or right != color) ctx.fail("the top and right of event data node {d} at {any} are drawn {x:0>6} and {x:0>6} but painted {x:0>6}", .{ p.object.oid, r, top orelse 0, right orelse 0, color });
            },
            .fill => {
                var end = k + 1;
                while (end < paints.len and (paints[end].part == .fill or paints[end].part == .row_arrow)) end += 1;
                const drawn = modeOf(ctx.gpa, f.pic, r, f.ox, f.oy, paints[k + 1 .. end]) orelse continue;
                judged += 1;
                const node = if (p.object.kind == .terminal_holder) p.object.as.terminal_holder.node orelse p.object else p.object;
                if (drawn != color) ctx.fail("a fill of {t} {d} of {t} at {any} is drawn {x:0>6} but painted {x:0>6}", .{ p.object.class, p.object.oid, node.class, r, drawn, color });
            },
            else => {},
        }
    }
    if (judged == 0) ctx.skip();
}

/// DRAFT: How far in from the edges of a structure, or a formula or script node, the interior its background fills is
/// judged.
const frame_inset = 12;

fn frameBackgrounds(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    var judged: u32 = 0;
    for (f.vi.block_diagram.paint.items()) |p| {
        const text_node = p.object.class == .formula_node or p.object.class == .matlab_script_node;
        if (p.part != .whole or !(p.object.kind.is(lw.tree.Structure) or text_node) or !visible(p.object)) continue;
        const r = p.rect;
        if (@as(i64, r.right) - r.left <= 3 * frame_inset or @as(i64, r.bottom) - r.top <= 3 * frame_inset) continue;
        const want = rgbOf(p.color) orelse continue;
        const drawn = modeOf(ctx.gpa, f.pic, .{ .top = r.top + frame_inset, .left = r.left + frame_inset, .bottom = r.bottom - frame_inset, .right = r.right - frame_inset }, f.ox, f.oy, &.{}) orelse continue;
        judged += 1;
        if (drawn != want) ctx.fail("the interior of {t} {d} at {any} is painted {x:0>6} but drawn {x:0>6}", .{ p.object.class, p.object.oid, r, want, drawn });
    }
    if (judged == 0) ctx.skip();
}

/// DRAFT: Whether `pic` holds exactly a row arrow `w` wide and `h` tall at `left`, `top`, of the shape `rounded` says:
/// `color` where it covers and not `color` on the pixels around it.
fn arrowAt(pic: png.Picture, left: i64, top: i64, w: i64, h: i64, rounded: bool, color: u32) bool {
    var k: i64 = -1;
    while (k <= h) : (k += 1) {
        const width = if (k < 0 or k >= h) 0 else if (!rounded) @min(@min(k + 1, h - k), w) else if (k == 0 or k == h - 1) 1 else if (k * 2 + 1 == h) w else w - 1;
        var x: i64 = -1;
        while (x <= w) : (x += 1) {
            if ((pic.at(left + x, top + k) == color) != (x >= 0 and x < width)) return false;
        }
    }
    return true;
}

/// DRAFT: The sizes of the arrows of the rows of property and invoke nodes, and how far in from each end of a row
/// the law looks for one.
const item_arrows = [_]struct { w: i64, h: i64, left: i64, right: i64 }{ .{ .w = 3, .h = 6, .left = 1, .right = 1 }, .{ .w = 2, .h = 4, .left = 2, .right = 1 } };

fn rowArrowsDrawn(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.vi.block_diagram.paint.items();
    var judged: u32 = 0;
    for (paints) |p| {
        const r = p.rect;
        switch (p.part) {
            .row_arrow => {
                judged += 1;
                const w = @as(i64, r.right) - r.left;
                const h = @as(i64, r.bottom) - r.top;
                if (p.object.obj_flags.terminal_holder.coerced) continue;
                if (!arrowAt(f.pic, @as(i64, r.left) + f.ox, @as(i64, r.top) + f.oy, w, h, p.flags.rounded, rgbOf(p.color).?)) ctx.fail("the row arrow of terminal {d} of {t} at {any} is not drawn", .{ p.object.oid, p.object.as.terminal_holder.node.?.class, r });
            },
            .fill => {
                if (p.object.kind != .terminal_holder or r.bottom - r.top <= 1) continue;
                const has = for (paints) |q| {
                    if (q.part == .row_arrow and q.object == p.object) break true;
                } else false;
                if (has) continue;
                judged += 1;
                const l = @as(i64, r.left) + f.ox;
                const rr = @as(i64, r.right) + f.ox;
                var dy: i64 = 0;
                while (dy < @as(i64, r.bottom) - r.top) : (dy += 1) {
                    const t = @as(i64, r.top) + f.oy + dy;
                    for (item_arrows) |a| {
                        if (arrowAt(f.pic, l + a.left, t, a.w, a.h, false, black) or arrowAt(f.pic, rr - a.right - a.w, t, a.w, a.h, false, black)) {
                            ctx.fail("the row of terminal {d} at {any}, painted without an arrow, is drawn with one {d} rows below its top", .{ p.object.oid, r, dy });
                            break;
                        }
                    }
                }
            },
            else => {},
        }
    }
    if (judged == 0) ctx.skip();
}

/// DRAFT: The size of the box of a panel terminal not shown as an icon.
const terminal_box_width = 32;
const terminal_box_height = 16;

fn panelTerminalColors(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    var judged: u32 = 0;
    for (f.vi.block_diagram.paint.items()) |p| {
        if (p.part != .whole or p.object.class != .panel_terminal) continue;
        const r = p.rect;
        if (@as(i64, r.right) - r.left != terminal_box_width or @as(i64, r.bottom) - r.top != terminal_box_height) continue;
        judged += 1;
        const top = modeOf(ctx.gpa, f.pic, .{ .top = r.top, .left = r.left, .bottom = r.top + 1, .right = r.right }, f.ox, f.oy, &.{});
        const bottom = modeOf(ctx.gpa, f.pic, .{ .top = r.bottom - 1, .left = r.left, .bottom = r.bottom, .right = r.right }, f.ox, f.oy, &.{});
        const color = rgbOf(p.color) orelse {
            ctx.fail("panel terminal {d} of a {t} at {any} is painted in no color but drawn {x:0>6}", .{ p.object.oid, typeCode(p.object), r, top orelse 0 });
            continue;
        };
        if (top != color or bottom != color) ctx.fail("panel terminal {d} of a {t} at {any} is painted {x:0>6} but its top and bottom rows drawn {x:0>6} and {x:0>6}", .{ p.object.oid, typeCode(p.object), r, color, top orelse 0, bottom orelse 0 });
    }
    if (judged == 0) ctx.skip();
}

/// DRAFT: The picture `catalog.terminal_pictures` gives for panel terminal `o`; null where it gives none.
fn terminalPictureOf(o: *const Object) ?lw.catalog.TerminalPicture {
    const d = o.as.terminal_holder.dco_ref orelse return null;
    const t = lw.types.resolved((d.type_desc_index orelse return null).*);
    const element = if (t.code == .array) lw.types.resolved(t.as.array.element).code else .void;
    return lw.catalog.terminalPicture(t.code, element, d.obj_flags.dco.indicator);
}

fn letterColor(letter: u8, color: u32) u32 {
    return switch (letter) {
        'B' => color,
        'X' => black,
        else => white,
    };
}

fn terminalPictures(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    var judged: u32 = 0;
    for (f.vi.block_diagram.paint.items()) |p| {
        if (p.part != .whole or p.object.class != .panel_terminal or p.flags.disabled) continue;
        const r = p.rect;
        if (@as(i64, r.right) - r.left != terminal_box_width or @as(i64, r.bottom) - r.top != terminal_box_height) continue;
        const color = rgbOf(p.color) orelse continue;
        const picture = terminalPictureOf(p.object) orelse continue;
        judged += 1;
        for (picture.rows, 0..) |letter, k| {
            const x = @as(i64, r.left) + @as(i64, @intCast(k % terminal_box_width));
            const y = @as(i64, r.top) + @as(i64, @intCast(k / terminal_box_width));
            const drawn = f.pic.at(x + f.ox, y + f.oy) orelse continue;
            if (letter == 'M' or letter == 'L') continue;
            if (drawn != letterColor(letter, color)) {
                ctx.fail("panel terminal {d} of a {t} at {any} is drawn {x:0>6} at row {d} column {d}, where its picture holds {c}", .{ p.object.oid, typeCode(p.object), r, drawn, k / terminal_box_width, k % terminal_box_width, letter });
                break;
            }
        }
    }
    if (judged == 0) ctx.skip();
}

fn constantValues(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    var judged: u32 = 0;
    for (f.vi.block_diagram.paint.items()) |p| {
        if (p.part != .text or (p.object.class != .numeric_display and p.object.class != .item_list)) continue;
        const r = p.rect;
        const background = modeOf(ctx.gpa, f.pic, r, f.ox, f.oy, &.{}) orelse continue;
        judged += 1;
        var ink: u32 = 0;
        var y: i64 = r.top;
        while (y < r.bottom) : (y += 1) {
            var x: i64 = r.left;
            while (x < r.right) : (x += 1) ink += @intFromBool((f.pic.at(x + f.ox, y + f.oy) orelse background) != background);
        }
        if (ink == 0) ctx.fail("the value of the constant whose {t} lies at {any} is not drawn there: all its pixels are {x:0>6}", .{ p.object.class, r, background });
    }
    if (judged == 0) ctx.skip();
}

fn underConstant(o: *const Object) bool {
    var at = o.owner;
    while (at) |x| : (at = x.owner) {
        if (x.class == .constant) return true;
    }
    return false;
}

fn constantColors(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    var judged: u32 = 0;
    for (f.vi.block_diagram.paint.items()) |p| {
        if ((p.part != .whole and p.part != .element) or p.flags.disabled or !underConstant(p.object) or !visible(p.object)) continue;
        const color = rgbOf(p.color) orelse continue;
        const r = p.rect;
        if (r.right - r.left < 4 or r.bottom - r.top < 4) continue;
        judged += 1;
        const top = modeOf(ctx.gpa, f.pic, .{ .top = r.top, .left = r.left + 1, .bottom = r.top + 1, .right = r.right - 1 }, f.ox, f.oy, &.{});
        if (top != color) ctx.fail("{t} {d} of a {t} under a constant at {any} is painted {x:0>6} but its top row drawn {x:0>6}{s}", .{ p.object.class, p.object.oid, if (p.object.type_desc_index) |t| lw.types.resolved(t.*).code else .void, r, color, top orelse 0, if (p.flags.shell_wrap) " (shell wrap)" else if (p.part == .element) " (cell)" else "" });
    }
    if (judged == 0) ctx.skip();
}

fn iconFills(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    var judged: u32 = 0;
    for (f.vi.block_diagram.paint.items()) |p| {
        if (p.part != .whole or p.flags.rows or p.flags.disabled or lw.catalog.iconFill(p.object.class) == null) continue;
        const color = rgbOf(p.color) orelse continue;
        const r = p.rect;
        const drawn = modeOf(ctx.gpa, f.pic, .{ .top = r.top + 1, .left = r.left + 1, .bottom = r.bottom - 1, .right = r.right - 1 }, f.ox, f.oy, &.{}) orelse continue;
        judged += 1;
        if (drawn != color) ctx.fail("the icon of {t} {d} at {any} is painted {x:0>6} but drawn {x:0>6}", .{ p.object.class, p.object.oid, r, color, drawn });
    }
    if (judged == 0) ctx.skip();
}

fn typeCode(o: *const Object) lw.catalog.TypeCode {
    const d = o.as.terminal_holder.dco_ref orelse return .void;
    const t = d.type_desc_index orelse return .void;
    return lw.types.resolved(t.*).code;
}

pub const laws = [_]law.Spec{
    .{ .name = "snippet_constant_values", .statement = "in a snippet whose picture frames its content, the value of each numeric or ring constant is drawn in the rect of the text row the paint list gives it, that of the item list of its control where it has one, else of its numeric display, and the item a polymorphic selector chooses in the rect of its item list: the rect holds a pixel other than its most common color", .check = .{ .file = constantValues }, .expect = .{ .documents = 1, .violations = 1, .reason = "the numeric display of one constant, 11 pixels wide, is drawn all white" } },
    .{ .name = "snippet_terminal_pictures", .statement = "in a snippet whose picture frames its content, each panel terminal outside a disabled frame drawn as a box 32 pixels wide and 16 tall for whose type, element type and direction `catalog.terminal_pictures` gives a picture is drawn as that picture in the color the paint list paints it in: every pixel of its letters `B`, `X` and `.`, those of `M` and `L` aside", .check = .{ .file = terminalPictures }, .expect = .{ .documents = 159, .violations = 351, .reason = "of the 1,541 terminals judged, 1,190 are drawn so; 130 of LabVIEW 2017 to 2025 draw their arrow 4c4c3d, where most terminals of those versions draw it black; 40 of arrays draw the bracket at their right 2 pixels wide or one column off; 62 are drawn in the colors that hold 0x66 where the painted ones hold 0x7f and 22 in colors of other sets, 4192f6, 0d770d, ff7b00 and others; 45 hold another color where the picture is white and 46 white or black where it is the type color, most of them under a wire or a coercion dot; and 6 are drawn in other colors" } },
    .{ .name = "snippet_icon_fills", .statement = "in a snippet whose picture frames its content, the icon of each node outside a disabled frame that the paint list paints in the color `catalog.icon_fills` gives for its class is filled in that color: most pixels of its rectangle inside its outer ring", .check = .{ .file = iconFills }, .expect = .{ .documents = 3, .violations = 6, .reason = "4 icons of one snippet are filled ffffce, a color of another set, and an insert into array and a register for events, each of its own snippet, are filled white" } },
    .{ .name = "snippet_panel_terminal_colors", .statement = "in a snippet whose picture frames its content, the border of each panel terminal drawn as a box 32 pixels wide and 16 tall is drawn in the color the paint list paints it in: most pixels of its top row and of its bottom row", .check = .{ .file = panelTerminalColors }, .expect = .{ .documents = 61, .violations = 127, .reason = "of the 1,627 such panel terminals in 498 snippets, 1,500 are drawn in their painted color; 63 in 23 snippets of the third frame are drawn in the colors that hold 0x66 where the painted ones hold 0x7f, 666600, 006600, 006666 and 660066; 36 of waveforms or arrays of them, in 28 snippets, for whose types the table gives no color, are drawn 993300, 990000, 00007f or 007f00; 23 are drawn in colors of other sets, 0d770d, 1c8823, ff7b00, 4192f6, f017f0, f51cfc, 1c1cfc or ffcb98; and 5 have a top row that something else covers" } },
    .{ .name = "snippet_constant_colors", .statement = "in a snippet whose picture frames its content, each object under a constant that the paint list paints in a color, that `catalog.type_colors` gives for its type or, where an array holds it, for the array's, taken 6 tenths of the way to white in the element of an array whose cell holds no element of the constant's value, and each further cell of an array under a constant, in the color the paint list gives it, 4 pixels or more wide and tall and outside the frame a disable structure shows disabled, is drawn in that color: most pixels of its top row but its corners", .check = .{ .file = constantColors }, .expect = .{ .documents = 58, .violations = 110, .reason = "28 in 11 snippets in the colors that hold 0x66 where the painted ones hold 0x7f; 27 with a white top row; 14 taken toward white drawn one step darker in a channel, ff98ff, 9898ff, ffcb98 or ffcb99; 14 in colors of other sets, 4192f6, ff7b00, 007b00 and 0d770d; 7 object refnums in c60063; 8 drawn taken toward white where they are painted in their color, 2 of them cells, 1 the element of an array in a cluster, whose value the rule does not read, and 5 elements of 4 snippets; 5 painted ffcc99 drawn 9999ff; 3 painted 9999ff drawn 6666ff; and 4 in other colors" } },
    .{ .name = "snippet_row_nodes_drawn", .statement = "in a snippet whose picture frames its content, each property, invoke, constructor, event data and expanded node and each call of a shared library is drawn as the paint list paints it: its border all in the color of its whole row, of an event data node its top row and right column mostly; and each fill of it, and of an in-place element structure, a polymorphic selector, and a ring or I/O name under a constant, mostly in its color, of the pixels of its rect no later fill or row arrow of the object covers", .check = .{ .file = rowNodesDrawn }, .expect = .{ .documents = 75, .violations = 244, .reason = "35 borders of property, invoke and constructor nodes are not drawn in the color of their version, 25 of them painted 4c4c3d and 10 black; of event data nodes, 2 have borders drawn 444444 and handles drawn cccccc, and the right column of one is drawn ffffff; 71 lines of rows are drawn 4c4c3d, the color of the border, 5 are drawn 999999 or 1c1c23 and 2 white; 19 rows are filled dddddd, 18 of them shaded; strips are drawn otherwise than ffffcc, 9 ccffff and 5 d1bb80, colors no stored field is found to give, 5 993300 on nodes linked to graphs, for whose type the table gives no color, 6 ffffce, ffffeb or f5f5d1, and 3 cccc99; 2 fills are drawn f5f5fc; and 2 bars are drawn ff7b00 and 1c1cfc; of calls of shared libraries, in 11 snippets, 12 borders are not drawn in the color of their version, 8 rows are drawn cccccc and 3 inputs of the return value white, 6 lines are drawn white, 4 rows ffaf00, 2 rows 7f7f7f and one strip white; of in-place element structures, 2 inner lines in 2 snippets of LabVIEW 2021 are drawn 444444 and 2 in 2 snippets of LabVIEW 2009 ffffcc; of polymorphic selectors, the 21 fills of 3 in 3 snippets are not drawn in their colors; of the arrows of rings, the 2 lowest rows of 3 in one snippet are drawn 0909ff and 1313ff, one arrow is drawn white and one, in another snippet, under a wire" } },
    .{ .name = "snippet_frame_backgrounds_drawn", .statement = "in a snippet whose picture frames its content, the interior of each structure, formula node and MATLAB script node that shows, wider and taller than 36 pixels, is drawn in the color the paint list paints it in, the background of the frame a structure shows or that behind the text of the node: most pixels of its rectangle 12 pixels in from its edges", .check = .{ .file = frameBackgrounds }, .expect = .{ .documents = 7, .violations = 7, .reason = "of the 838 structures and 5 formula and script nodes judged, 836 are drawn in their color, 2 structures a0ffec and fff3b8 and the rest ffffff; of the 7 painted ffffff, 4 are drawn ffffcc or ffffd7 and 3, in 3 snippets of the ni-kb collection, f5f5fc, colors no stored field is found to give" } },
    .{ .name = "snippet_row_arrows_drawn", .statement = "in a snippet whose picture frames its content, each row arrow the paint list paints is drawn exactly in its rectangle, of its shape, in its color where the arrow covers and not in it around it, unless its terminal is coerced; and no row of a node painted without an arrow is drawn with one at either end, of the size of the arrows of property or invoke nodes", .check = .{ .file = rowArrowsDrawn }, .expect = .{ .documents = 14, .violations = 31, .reason = "31 arrows in 14 snippets of LabVIEW 2014, 2017 and 2021, 23 of them of the ni-kb collection, are drawn otherwise; every arrow of the snippets of LabVIEW 2024 and later is drawn rounded, and no row painted without an arrow is drawn with one" } },
    .{ .name = "snippet_pictures_frame_content", .statement = "the picture of a snippet without a watermark is the rectangle of what its block diagram paints, wires aside, in one of the frames LabVIEW draws: with 8 more columns and 32 more rows, 4 to the left and 28 above, or with 10 more columns and 29 more rows, 5 to the left and 24 above, or with 11 more columns and 36 more rows, 8 to the left and 29 above; or larger still only by the text of the labels at its right or bottom edge where no text lies at its left or top edge", .check = .{ .file = framesContent }, .expect = .{ .documents = 152, .violations = 152, .reason = "40 snippets whose picture is narrower than 8 columns more than the content or shorter than 29 rows more; and 112 larger in a way the text of labels at the edges does not account for: 52 whose columns are those of a frame and rows are not, 18 whose rows are and columns are not, 40 whose columns and rows are neither, and 2 whose columns and rows are each those of a different frame" } },
    .{ .name = "snippet_wires_drawn", .statement = "in the picture of a snippet without a watermark that frames its content, each wire of a frame that shows is drawn along its route: of the points of its segments that no node, terminal or label covers and that lie more than 2 pixels from the runs of every other wire that shows, at least 90 percent have within one pixel the color most of those points have, where the wire has 8 such points or more", .check = .{ .file = wiresDrawn }, .expect = .{ .documents = 64, .violations = 159, .reason = "of the 10,811 wires with a route that show in the 630 snippets that frame their content, 9,876 have 8 points to judge and 9,717 of them are drawn along their routes; 96 are drawn up to 4 pixels from their route, 17 of them braided wires of LabVIEW classes in three snippets of one VI, whose gaps leave fewer than 90 percent of their points beside their color, and 22 in 7 snippets of the third frame, most of them at a terminal of an XNode; and 63 are not found within 4 pixels of it, 3 of them in those 7 snippets" } },
    .{ .name = "snippet_junctions_dotted", .statement = "in the picture of a snippet without a watermark that frames its content, the junctions of the wires drawn along their routes are drawn all with a dot or all without, and no other point where a route forks is drawn with one", .check = .{ .file = junctionsDotted } },
    .{ .name = "snippet_loop_tunnels_bracketed", .statement = "in a snippet whose picture frames its content, a loop tunnel that a shown wire meets is drawn with brackets exactly where it indexes", .check = .{ .file = tunnelsBracketed }, .expect = .{ .documents = 1, .violations = 1, .reason = "307 tunnels are drawn with brackets, every one indexing, 74 of them without bit 24 of their obj_flags and 25 with an indexer whose obj_flags are zero; the one exception is an indexing tunnel of a snippet whose picture draws its objects away from where they are stored, its comments too" } },
    .{ .name = "snippet_default_tunnels_dotted", .statement = "in a snippet whose picture frames its content, a tunnel other than a loop's that a shown wire meets is drawn with a dot at its center, white on either side of it, exactly where it uses_default", .check = .{ .file = tunnelsDotted }, .expect = .{ .documents = 1, .violations = 7, .reason = "7 tunnels that use_default, all in one snippet of the third frame, are drawn without the dot" } },
    .{ .name = "snippet_broken_wires_dashed", .statement = "in a snippet whose picture frames its content, a broken wire of a frame that shows is drawn in dashes of black: of the points of its segments that nothing covers, 30 to 70 percent are black, where it has 8 such points or more", .check = .{ .file = brokenDashed }, .expect = .{ .documents = 3, .violations = 6, .reason = "of the 9 broken wires judged, 5 are drawn with a red cross, of which the 3 longer hold and the 2 others are one wire of 23 points of one VI in two snippets, a quarter of them black, whose cross covers most of its dashes; and 4 wires of one snippet whose signal_state says broken, each with one source, are drawn whole in the color of their type" } },
    .{ .name = "snippet_broken_wires_crossed", .statement = "in a snippet whose picture frames its content, each broken wire of a frame that shows is drawn with its cross exactly in the box the paint list paints it in: red where the cross covers and not red elsewhere in the box", .check = .{ .file = brokenCrossed }, .expect = .{ .documents = 1, .violations = 4, .reason = "of the 9 broken wires, 5 are drawn with the cross; 4 wires of one snippet whose signal_state says broken, each with one source, are drawn whole in the color of their type" } },
    .{ .name = "snippet_wire_ends_on_terminals", .statement = "in a snippet without a watermark whose picture frames its content, each end of a judged wire lies on the area of its terminal, edges included", .check = .{ .file = endsOnTerminals }, .expect = .{ .documents = 34, .violations = 44, .reason = "of the 20,726 ends of the 9,876 judged wires, 37 lie off the area of their terminal: 25 on the strip by which a cluster enters a Bundle or Bundle By Name node, 4 pixels left of it, where the attach lies 8 left of its middle, and 12 in 8 snippets of the third frame on terminals of By Name nodes; 7 are met by no run, 2 of them on terminals of built-in functions and 5 on terminals of Bundle or Unbundle By Name nodes" } },
    .{ .name = "snippet_coercion_dots_painted", .statement = "in a snippet whose picture frames its content, every pixel of each coercion dot the paint list paints is red", .check = .{ .file = coercionPainted }, .expect = .{ .documents = 11, .violations = 19, .reason = "of the 151 coercion dots painted in 87 snippets, 12 of them on panel terminals, 132 lie on red; 3 in one snippet of the third frame lie off it; 6 in 3 snippets that draw no coercion dot at all are drawn without, and 4 in 2 snippets that draw one at another; 6 are drawn elsewhere on their terminal: on a terminal of an invoke node one 3 rows lower and another on the bottom edge, on one of a property node a row higher, on one of a subVI 2 rows lower, on one of a subVI on the top edge a column left, and on a panel terminal drawn 3 rows below its area" } },
    .{ .name = "snippet_grid_on_multiples", .statement = "in a snippet whose picture frames its content and shows the block diagram's grid, every grid line lies on a multiple of the diagram_grid of its settings in the coordinates of the heap: of the columns and rows of the content with 20 pixels or more outside every node, terminal and label, the band 3 pixels around each run of a wire and the outer 10 pixels of each structure and frame, those whose pixels are mostly e2e2e2 or c9c9c9; a picture shows the grid where at least half of the columns and rows so judged at the multiples are such lines; and of those lines, line 0 and, where the diagram_grid is 10 or less, those on the multiples of 5 times it are mostly c9c9c9 of the two grays and the others mostly e2e2e2", .check = .{ .file = gridOnMultiples } },
    .{ .name = "snippet_wire_colors", .statement = "in a snippet whose picture frames its content, each shown wire that is not broken and is drawn along its route, with 8 points or more that nothing covers, is drawn in the color the paint list paints it in: at least 90 percent of those points have that color within one pixel", .check = .{ .file = wireColors }, .expect = .{ .documents = 71, .violations = 743, .reason = "of the 9,562 wires judged in 621 snippets, 8,819 are drawn in their painted color; of the 743 others, 376 in 26 snippets of the third frame, drawn in the colors that hold 0x66 where the painted ones hold 0x7f, are drawn 006666, 660066, 006600 or ff6600, or as error clusters in 000000 and ffff00, and 18 of them in other colors; 142 in 2 snippets are drawn in ff7b00, 007b00 and 007b7b, 52 in 4 snippets in 4192f6, 0d770d, f017f0 and f59433, 80 typed refnums at depth 4 or more in 14 snippets in other colors, most of them ff00ff, ff7f00 or 007f00, 47 refnums at depth 3 of LabVIEW classes in 9 snippets in colors of their own, and 46 others" } },
    .{ .name = "snippet_coercion_dots", .statement = "in a snippet whose picture frames its content, a terminal of a frame that shows that a wire meets is drawn with a coercion dot inside its area exactly where it is coerced and its wire carries no subarray or substring whose elements are those of the type of the part it holds: a triangle of red pointing in from one side, 6 or 4 pixels along it", .check = .{ .file = coercionDotted }, .expect = .{ .documents = 14, .violations = 28, .reason = "of the 24,374 terminals judged, 1,754 of them panel terminals, 205 are coerced, every one a sink, 29 of them panel terminals; 7 in 3 snippets of the third frame are drawn without a dot; 35 of these take a subarray or substring of their own elements and are drawn without a dot, and 137 others with one; 2 at terminals of a call of a shared library in one snippet are drawn without; 13 in 6 snippets whose pictures draw no coercion dot at all are drawn without; 4 in 2 snippets that draw dots elsewhere are drawn without, 2 of a subVI and 2 left shift registers; a panel terminal shown as an icon is drawn with a dot whose rows are not those of the triangle; and the source side of a case tunnel shares the area of its sink side, which is coerced and drawn with the dot" } },
};
