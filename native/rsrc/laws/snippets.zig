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
                return if (c.s.pic.at(x, y)) |px| law.shows(px, c.color) else false;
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

/// DRAFT: A snippet without a watermark whose VI holds a block diagram: its picture, its VI, the block diagram's
/// paint list with each row in the form the picture shows it in where the picture frames the content, the rectangle
/// of what it paints, and the frame the model gives with what to add to a point of the heap for its pixel.
pub const Framed = struct { pic: png.Picture, vi: *const lw.Vi, paints: []const lw.geometry.Paint, box: Rect, frame: lw.pictures.Snippet.Frame, ox: i64, oy: i64 };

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
    var f: Framed = .{ .pic = pic, .vi = vi, .paints = vi.block_diagram.paint.items(), .box = box, .frame = s.frame, .ox = s.offset_h, .oy = s.offset_v };
    if (f.frame == .none) return f;
    const memo = ctx.memo.?;
    if (memo.drawn == null) memo.drawn = asDrawn(memo.arena.allocator(), f);
    f.paints = memo.drawn.?;
    return f;
}

/// DRAFT: Row `p` of a paint list in its other form `form`.
pub fn inForm(p: lw.geometry.Paint, form: lw.catalog.Form) lw.geometry.Paint {
    var q = p;
    const left = p.rect.left + form.left;
    const top = p.rect.top + form.top;
    q.icon = form.other;
    if (form.part == .pattern) {
        const t = lw.catalog.patterns[form.other];
        q.rect = .{ .left = left, .top = top, .right = left + t.width, .bottom = top + t.height() };
        q.origin = .{ .v = top, .h = left };
        return q;
    }
    const size = png.size(lw.catalog.pictures[form.other].items()).?;
    q.part = .picture;
    q.rect = .{ .left = left, .top = top, .right = left + @as(i16, @intCast(size.width)), .bottom = top + @as(i16, @intCast(size.height)) };
    return q;
}

/// DRAFT: The place in `catalog.forms` of the first other form of row `p`; null where it has none.
fn formOf(p: lw.geometry.Paint) ?usize {
    for (lw.catalog.forms, 0..) |form, n| {
        if (form.part == p.part and form.icon == p.icon) return n;
    }
    return null;
}

/// DRAFT: The paint list of `f` with each row that `catalog.forms` gives another form in that form where the picture
/// shows it so whole and not as painted, allocated with `arena` where a row changes.
fn asDrawn(arena: std.mem.Allocator, f: Framed) []const lw.geometry.Paint {
    var out: ?[]lw.geometry.Paint = null;
    for (f.paints, 0..) |p, k| {
        if (p.flags.disabled) continue;
        const form = formOf(p) orelse continue;
        const other = inForm(p, lw.catalog.forms[form]);
        if (shownWhole(arena, f, k, p, other) or !shownWhole(arena, f, k, other, p)) continue;
        if (out == null) out = arena.dupe(lw.geometry.Paint, f.paints) catch law.oom();
        out.?[k] = other;
    }
    return out orelse f.paints;
}

/// DRAFT: Whether the picture of `f` shows `row`, in place of row `k` of its paint list, whole beside `rival`: each
/// pixel `row` paints `near` its color, and of those only `rival` paints, where there are any, not all near the color
/// it paints them and, where `row` paints none, each near the color the rows before compose there; but where a later
/// row other than a text or one with another form covers the pixel.
fn shownWhole(arena: std.mem.Allocator, f: Framed, k: usize, row: lw.geometry.Paint, rival: lw.geometry.Paint) bool {
    var inflater: internal.rsrc.zlib.Inflater = .{};
    defer inflater.deinit();
    const mine: Composed = .toned(arena, &inflater, row.rect, &.{row});
    defer arena.free(mine.pixels);
    const theirs: Composed = .toned(arena, &inflater, rival.rect, &.{rival});
    defer arena.free(theirs.pixels);
    var under: std.ArrayList(lw.geometry.Paint) = .empty;
    for (f.paints[0..k]) |q| {
        const r = rival.rect;
        if (q.rect.left < r.right and q.rect.right > r.left and q.rect.top < r.bottom and q.rect.bottom > r.top) under.append(arena, q) catch law.oom();
    }
    const beneath: Composed = .toned(arena, &inflater, rival.rect, under.items);
    defer arena.free(beneath.pixels);
    var seen: [2]u32 = .{ 0, 0 };
    var shown: u32 = 0;
    var bare = true;
    for ([_]Composed{ mine, theirs }, 0..) |picture, n| {
        var y: i64 = 0;
        while (y < picture.h) : (y += 1) {
            var x: i64 = 0;
            pixels: while (x < picture.w) : (x += 1) {
                if (!picture.shows(x, y)) continue;
                const hx = picture.box.left + x;
                const hy = picture.box.top + y;
                if (n == 1 and (mine.at(hx, hy) orelse Composed.transparent) != Composed.transparent) continue;
                for (f.paints[k + 1 ..]) |q| {
                    const r = q.rect;
                    if (q.part != .text and formOf(q) == null and hx >= r.left and hx < r.right and hy >= r.top and hy < r.bottom) continue :pixels;
                }
                const drawn = f.pic.at(hx + f.ox, hy + f.oy) orelse continue;
                const same = near(drawn, picture.color(x, y));
                if (n == 0 and !same) return false;
                seen[n] += 1;
                if (n == 0) continue;
                shown += @intFromBool(same);
                const ground = beneath.at(hx, hy) orelse Composed.transparent;
                bare = bare and (ground == Composed.transparent or near(drawn, ground));
            }
        }
    }
    return seen[0] + seen[1] != 0 and (seen[1] == 0 or (shown < seen[1] and (seen[0] != 0 or bare)));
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

/// DRAFT: How the junctions of the wires drawn along their routes in one snippet look, and the other points where
/// their routes fork, at their first point or past an end.
const Forks = struct {
    junctions: std.EnumArray(Look, u32) = .initFill(0),
    others: std.EnumArray(Look, u32) = .initFill(0),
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

fn ends(ctx: *Ctx, o: *const Object) void {
    const w = o.as.wire;
    for (w.terminals.items()) |end| {
        const t = end orelse continue;
        ctx.judged += 1;
        const met = for (w.ends.items()) |e| {
            if (e.terminal == t) break e;
        } else {
            ctx.fail("wire {d}: no run meets its end on {s}", .{ o.oid, partClass(t) });
            continue;
        };
        const a = t.as.terminal_holder.area;
        if (!onArea(met.point, a)) ctx.fail("wire {d}: its end at {d},{d} lies off the area {d},{d},{d},{d} of its terminal on {s}", .{ o.oid, met.point.h, met.point.v, a.left, a.top, a.right, a.bottom, partClass(t) });
    }
}

fn forks(s: Scene, o: *const Object, ox: i64, oy: i64, j: *Forks) void {
    const w = o.as.wire;
    for (w.junctions.items()) |p| j.junctions.getPtr(look(s, o, p, ox, oy)).* += 1;
    for (w.segments.items()) |g| {
        if (g.to_fork == .through) j.others.getPtr(look(s, o, g.to, ox, oy)).* += 1;
    }
    const first = w.segments.items()[0];
    if (first.from_fork == .start) j.others.getPtr(look(s, o, first.from, ox, oy)).* += 1;
}

/// DRAFT: Compares each wire that shows in the snippet `bytes` with its picture, recording a violation for each
/// that disagrees in `aspect`; skips the snippet where its picture does not frame its content.
fn judge(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc, aspect: Aspect) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const paints = f.paints;
    if (f.frame == .none) return ctx.skip();
    var built: Built = .{};
    defer built.deinit(ctx.gpa);
    const scene = built.scene(ctx.gpa, f.pic, paints);
    const ox = f.ox;
    const oy = f.oy;
    var j: Forks = .{};
    for (paints) |p| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !visible(o)) continue;
        const w = o.as.wire;
        if (w.compressed_wire_table.shape == .none) continue;
        const first = if (w.terminals.len > 0) w.terminals.items()[0] else null;
        const second = if (w.terminals.len > 1) w.terminals.items()[1] else null;
        if (w.segments.len == 0) {
            if (aspect == .routes) ctx.fail("wire {d}, a {t} from {s}, is not walked", .{ o.oid, w.compressed_wire_table.shape, partClass(first) });
            continue;
        }
        const t = scene.tally(o, ox, oy, scene.dominant(o, ox, oy));
        if (t.samples < least_samples) continue;
        if (aspect == .routes) ctx.judged += 1;
        if (aspect == .ends) ends(ctx, o);
        if (agrees(t.near, t.samples)) {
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
            if (aspect == .routes) ctx.fail("wire {d}, a {t} from {s} to {s}, is drawn {d},{d} from its route", .{ o.oid, w.compressed_wire_table.shape, partClass(first), partClass(second), best.dx, best.dy });
        } else {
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
    const paints = f.paints;
    if (f.frame == .none) return ctx.skip();
    var built: Built = .{};
    defer built.deinit(ctx.gpa);
    const scene = built.scene(ctx.gpa, f.pic, paints);
    for (paints) |p| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !visible(o) or o.as.wire.broken or o.as.wire.segments.len == 0) continue;
        if (internal.rsrc.paint.wireClass(o)) |name| if (!rootClass(name)) continue;
        const painted = rgbOf(p.color) orelse continue;
        const drawn = scene.dominant(o, f.ox, f.oy);
        const t = scene.tally(o, f.ox, f.oy, drawn);
        if (t.samples < least_samples or !agrees(t.near, t.samples)) continue;
        ctx.judged += 1;
        if (!agrees(scene.tally(o, f.ox, f.oy, painted).near, t.samples)) ctx.fail("wire {d} carrying {t}, a {t} at depth {d}, is drawn {x:0>6} but painted {x:0>6}", .{ o.oid, internal.rsrc.paint.wireInk(o), o.as.wire.last_signal_kind.code, o.as.wire.last_signal_kind.depth, drawn, painted });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: The rows across a run judged for the look of a wire, how far from its ends a point of it is judged, and the
/// share in quarters of the points at which a row draws the wire's color past which it is drawn in.
const look_reach = 3;
const look_end_gap = 3;
const look_quarters = 1;

const WireAspect = enum { look, margin, lines };

fn wireLooks(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    acrossWires(ctx, bytes, parsed, .look);
}

fn wireMargins(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    acrossWires(ctx, bytes, parsed, .margin);
}

fn wireLines(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    acrossWires(ctx, bytes, parsed, .lines);
}

fn acrossWires(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc, aspect: WireAspect) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const paints = f.paints;
    var built: Built = .{};
    defer built.deinit(ctx.gpa);
    const scene = built.scene(ctx.gpa, f.pic, paints);
    for (paints) |p| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !visible(o) or o.as.wire.broken or o.as.wire.segments.len == 0) continue;
        const drawn = scene.dominant(o, f.ox, f.oy);
        const t = scene.tally(o, f.ox, f.oy, drawn);
        if (drawn == white or t.samples < least_samples or !agrees(t.near, t.samples)) continue;
        var counts: [2 * look_reach + 1]u32 = @splat(0);
        var samples: u32 = 0;
        var margined: u32 = 0;
        const band = internal.rsrc.paint.wireBand(o);
        const margin = for (paints) |m| {
            if (m.object == o and m.part == .fill) break rgbOf(m.color);
        } else null;
        const own = lw.catalog.wire_bands[@backingInt(band.look)];
        const lines = band.top < own.top or band.bottom > own.bottom;
        if (aspect == .lines and !lines) continue;
        var lined: u32 = 0;
        var line_points: u32 = 0;
        const segments = o.as.wire.segments.items();
        for (segments, 0..) |g, gk| {
            const sx: i64 = std.math.sign(@as(i64, g.to.h) - g.from.h);
            const sy: i64 = std.math.sign(@as(i64, g.to.v) - g.from.v);
            const length: i64 = @intCast(@max(@abs(@as(i64, g.to.h) - g.from.h), @abs(@as(i64, g.to.v) - g.from.v)));
            var k: i64 = look_end_gap;
            while (k <= length - look_end_gap) : (k += 1) {
                const h = g.from.h + sx * k;
                const v = g.from.v + sy * k;
                const across = struct {
                    fn at(hh: i64, vv: i64, horizontal: bool, d: i64) [2]i64 {
                        return if (horizontal) .{ hh, vv + d } else .{ hh + d, vv };
                    }
                }.at;
                const horizontal = sy == 0;
                const clear = for (0..counts.len) |at| {
                    const q = across(h, v, horizontal, @as(i64, @intCast(at)) - look_reach);
                    if (scene.hidden(q[0], q[1]) or scene.crossed(o, q[0], q[1]) or nearOwn(segments, gk, q[0], q[1])) break false;
                } else true;
                if (!clear) continue;
                const lo = across(h, v, horizontal, -look_reach - 1);
                const hi = across(h, v, horizontal, look_reach + 1);
                const background = f.pic.at(lo[0] + f.ox, lo[1] + f.oy) orelse continue;
                if (f.pic.at(hi[0] + f.ox, hi[1] + f.oy) != background) continue;
                samples += 1;
                const above = across(h, v, horizontal, band.top - 1);
                const below = across(h, v, horizontal, band.bottom + 1);
                if (margin != null and f.pic.at(above[0] + f.ox, above[1] + f.oy) == margin and f.pic.at(below[0] + f.ox, below[1] + f.oy) == margin) margined += 1;
                if (aspect == .lines) {
                    var d = band.top;
                    while (d <= band.bottom) : (d += 1) {
                        if (d >= own.top and d <= own.bottom) continue;
                        const q = across(h, v, horizontal, d);
                        const color = for (paints) |m| {
                            if (m.object == o and m.part == .fill and rgbOf(m.color) != margin and q[0] >= m.rect.left and q[0] < m.rect.right and q[1] >= m.rect.top and q[1] < m.rect.bottom) break rgbOf(m.color);
                        } else continue;
                        line_points += 1;
                        if (showsColor(f.pic.at(q[0] + f.ox, q[1] + f.oy), color.?)) lined += 1;
                    }
                }
                for (&counts, 0..) |*c, at| {
                    const q = across(h, v, horizontal, @as(i64, @intCast(at)) - look_reach);
                    const px = f.pic.at(q[0] + f.ox, q[1] + f.oy) orelse continue;
                    if (px != background and px != white and px != grid_line and px != grid_cross) c.* += 1;
                }
            }
        }
        if (samples < least_samples or (aspect == .lines and line_points == 0)) continue;
        ctx.judged += 1;
        if (aspect == .lines) {
            if (!agrees(lined, line_points)) ctx.fail("wire {d} drawn {t}, a {t} at depth {d}, has the colors of its lines at {d} of {d} points", .{ o.oid, band.look, o.as.wire.last_signal_kind.code, o.as.wire.last_signal_kind.depth, lined, line_points });
            continue;
        }
        if (aspect == .margin) {
            if (!agrees(margined, samples)) ctx.fail("wire {d} drawn {t} has its margin of {?x:0>6} beside {d} of {d} points", .{ o.oid, band.look, margin, margined, samples });
            continue;
        }
        for (counts, 0..) |c, at| {
            const d = @as(i64, @intCast(at)) - look_reach;
            const inked = c * 4 > samples * look_quarters;
            const inside = d >= band.top and d <= band.bottom;
            const edge = d == band.top or d == band.bottom;
            if (inked != inside and (inked or edge)) {
                ctx.fail("wire {d} drawn {t}, a {t} at depth {d}, draws at row {d} in {d} of {d} points", .{ o.oid, band.look, o.as.wire.last_signal_kind.code, o.as.wire.last_signal_kind.depth, d, c, samples });
                break;
            }
        }
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: A point of the band of a wire of a LabVIEW class: where it lies, whether on a horizontal run, whether on
/// the first or the last row of the band, and the color the picture draws there.
const PenPoint = struct { h: i64, v: i64, horizontal: bool, edge: bool, color: u32 };

const pen_period = 8;

/// DRAFT: The color of the letter `k` of a pattern of `catalog.patterns`.
const pattern_gray = 0x111111;

/// DRAFT: The color the letter `letter` of a pattern draws in a row of color `ink`; null where it leaves the pixel,
/// or draws a tone of `ink`, which the laws do not judge.
fn letterInk(letter: u8, ink: u32) ?u32 {
    return switch (letter) {
        '#' => black,
        'k' => pattern_gray,
        'o' => lw.catalog.node_border,
        '.' => white,
        'r' => red,
        'g' => ink,
        else => null,
    };
}

/// DRAFT: Whether `name` is the qualified name of LabVIEW Object, the class every class inherits from.
fn rootClass(name: []const lw.Slice(u8)) bool {
    return name.len == 1 and std.mem.eql(u8, name[0].items(), "LabVIEW Object");
}

/// DRAFT: The color pen `pen` draws at heap point `h`, `v` of a run, at phase `p`, `q`, as `catalog.WireLook.pens`
/// gives it.
fn penColor(pen: lw.catalog.Pen, h: i64, v: i64, horizontal: bool, p: i64, q: i64) u32 {
    const x: u64 = @intCast(@mod(h + p, pen_period));
    const y: u64 = @intCast(@mod(v + q, pen_period));
    const row, const bit = if (horizontal) .{ y, x } else .{ x, y };
    return if (pen.pattern[row] >> @intCast(pen_period - 1 - bit) & 1 != 0) pen.foreground else pen.background;
}

fn classPens(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var built: Built = .{};
    defer built.deinit(ctx.gpa);
    const scene = built.scene(ctx.gpa, f.pic, paints);
    var root: std.ArrayList(PenPoint) = .empty;
    defer root.deinit(ctx.gpa);
    for (paints) |p| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !visible(o) or o.as.wire.broken) continue;
        const name = internal.rsrc.paint.wireClass(o) orelse continue;
        const band = internal.rsrc.paint.wireBand(o);
        const is_root = rootClass(name);
        var samples: u32 = 0;
        var periodic: u32 = 0;
        const segments = o.as.wire.segments.items();
        for (segments, 0..) |g, gk| {
            const horizontal = g.from.v == g.to.v;
            const sx: i64 = std.math.sign(@as(i64, g.to.h) - g.from.h);
            const sy: i64 = std.math.sign(@as(i64, g.to.v) - g.from.v);
            const length: i64 = @intCast(@max(@abs(@as(i64, g.to.h) - g.from.h), @abs(@as(i64, g.to.v) - g.from.v)));
            var k: i64 = look_end_gap;
            while (k <= length - look_end_gap) : (k += 1) {
                var d = band.top;
                while (d <= band.bottom) : (d += 1) {
                    const h = g.from.h + sx * k + if (horizontal) 0 else d;
                    const v = g.from.v + sy * k + if (horizontal) d else 0;
                    if (scene.hidden(h, v) or scene.crossed(o, h, v) or nearOwn(segments, gk, h, v)) continue;
                    const color = f.pic.at(h + f.ox, v + f.oy) orelse continue;
                    if (is_root) root.append(ctx.gpa, .{ .h = h, .v = v, .horizontal = horizontal, .edge = d == band.top or d == band.bottom, .color = color }) catch law.oom();
                    if (k + pen_period > length - look_end_gap) continue;
                    const h8 = h + sx * pen_period;
                    const v8 = v + sy * pen_period;
                    if (scene.hidden(h8, v8) or scene.crossed(o, h8, v8) or nearOwn(segments, gk, h8, v8)) continue;
                    samples += 1;
                    if (f.pic.at(h8 + f.ox, v8 + f.oy) == color) periodic += 1;
                }
            }
        }
        if (samples < least_samples) continue;
        ctx.judged += 1;
        if (!agrees(periodic, samples)) ctx.fail("wire {d} of a class, at depth {d}, repeats every {d} pixels at {d} of {d} points of its band", .{ o.oid, o.as.wire.last_signal_kind.depth, pen_period, periodic, samples });
    }
    if (root.items.len >= least_samples) {
        ctx.judged += 1;
        var best: u32 = 0;
        var q: i64 = 0;
        while (q < pen_period) : (q += 1) {
            var p: i64 = 0;
            while (p < pen_period) : (p += 1) {
                var hits: u32 = 0;
                for (root.items) |pt| {
                    const pen = if (pt.edge) lw.catalog.default_pens.edge else lw.catalog.default_pens.core;
                    if (penColor(pen, pt.h, pt.v, pt.horizontal, p, q) == pt.color) hits += 1;
                }
                best = @max(best, hits);
            }
        }
        if (!agrees(best, @intCast(root.items.len))) ctx.fail("the wires of LabVIEW Object draw the colors of its pens at {d} of {d} points at the best phase", .{ best, root.items.len });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: A point of a row of a wire's band drawn by its fill, of the wire that `FillWire` numbers.
const FillPoint = struct { h: i64, v: i64, color: u32 };

/// DRAFT: A wire whose band draws a fill, its points those of `FillPoint` from `start` to `end`.
const FillWire = struct { o: *const Object, fill: lw.catalog.WireFill, start: usize, end: usize };

const fill_period = 4;
const fill_tally_colors = 8;

/// DRAFT: Whether `fill` draws the wire's color at heap point `h`, `v` at phase `p`, as its pattern of
/// `catalog.patterns` does; a fill other than a stripe, a checker or a sparse one draws none.
fn fillDraws(fill: lw.catalog.WireFill, h: i64, v: i64, p: i64) bool {
    const role: lw.catalog.Pattern.Role = switch (fill) {
        .stripe => .wire_stripe,
        .checker => .wire_checker,
        .sparse => .wire_sparse,
        .none, .solid, .zigzag, .dashed, .weave => return false,
    };
    return lw.catalog.patterns[lw.catalog.pattern(role)].letterAt(h + p, v) == 'g';
}

/// DRAFT: Of the points of `w` at phase `p`, how many are drawn in the color most of those the fill draws are, or in
/// the other color most of the rest are, where those two colors differ.
fn fillAgreement(w: FillWire, points: []const FillPoint, p: i64) u32 {
    var colors: [2][fill_tally_colors]struct { color: u32 = 0, n: u32 = 0 } = @splat(@splat(.{}));
    for (points[w.start..w.end]) |q| {
        const side = colors[@intFromBool(fillDraws(w.fill, q.h, q.v, p))][0..];
        for (side) |*c| {
            if (c.n != 0 and c.color != q.color) continue;
            c.* = .{ .color = q.color, .n = c.n + 1 };
            break;
        }
    }
    var best: [2]struct { color: u32 = 0, n: u32 = 0 } = .{ .{}, .{} };
    for (colors, 0..) |side, k| {
        for (side) |c| if (c.n > best[k].n) {
            best[k] = .{ .color = c.color, .n = c.n };
        };
    }
    if (best[0].n != 0 and best[1].n != 0 and best[0].color == best[1].color) return @max(best[0].n, best[1].n);
    return best[0].n + best[1].n;
}

fn wireFills(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var built: Built = .{};
    defer built.deinit(ctx.gpa);
    const scene = built.scene(ctx.gpa, f.pic, paints);
    var points: std.ArrayList(FillPoint) = .empty;
    defer points.deinit(ctx.gpa);
    var wires: std.ArrayList(FillWire) = .empty;
    defer wires.deinit(ctx.gpa);
    for (paints) |p| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !visible(o) or o.as.wire.broken) continue;
        const drawn = internal.rsrc.paint.wireLook(o);
        const band = lw.catalog.wire_bands[@backingInt(drawn)];
        const fill = if (band.edged) band.inner else band.texture;
        switch (fill) {
            .stripe, .checker, .sparse => {},
            .none, .solid, .zigzag, .dashed, .weave => continue,
        }
        const edged = band.edged;
        const first = if (edged) band.top + 1 else band.top;
        const last = if (edged) band.bottom - 1 else band.bottom;
        const start = points.items.len;
        const segments = o.as.wire.segments.items();
        for (segments, 0..) |g, gk| {
            const horizontal = g.from.v == g.to.v;
            const sx: i64 = std.math.sign(@as(i64, g.to.h) - g.from.h);
            const sy: i64 = std.math.sign(@as(i64, g.to.v) - g.from.v);
            const length: i64 = @intCast(@max(@abs(@as(i64, g.to.h) - g.from.h), @abs(@as(i64, g.to.v) - g.from.v)));
            var k: i64 = look_end_gap;
            while (k <= length - look_end_gap) : (k += 1) {
                var d: i64 = first;
                while (d <= last) : (d += 1) {
                    const h = g.from.h + sx * k + if (horizontal) 0 else d;
                    const v = g.from.v + sy * k + if (horizontal) d else 0;
                    if (scene.hidden(h, v) or scene.crossed(o, h, v) or nearOwn(segments, gk, h, v)) continue;
                    const color = f.pic.at(h + f.ox, v + f.oy) orelse continue;
                    points.append(ctx.gpa, .{ .h = h, .v = v, .color = color }) catch law.oom();
                }
            }
        }
        if (points.items.len - start >= least_samples) wires.append(ctx.gpa, .{ .o = o, .fill = fill, .start = start, .end = points.items.len }) catch law.oom();
    }
    if (wires.items.len == 0) return ctx.skip();
    var phase: i64 = 0;
    var most: u64 = 0;
    var p: i64 = 0;
    while (p < fill_period) : (p += 1) {
        var total: u64 = 0;
        for (wires.items) |w| total += fillAgreement(w, points.items, p);
        if (total > most) {
            most = total;
            phase = p;
        }
    }
    for (wires.items) |w| {
        ctx.judged += 1;
        const agree = fillAgreement(w, points.items, phase);
        if (!agrees(agree, @intCast(w.end - w.start))) ctx.fail("wire {d} at depth {d}, drawn {t}, draws its {t} fill at {d} of {d} points at phase {d}", .{ w.o.oid, w.o.as.wire.last_signal_kind.depth, internal.rsrc.paint.wireLook(w.o), w.fill, agree, w.end - w.start, phase });
    }
}

/// DRAFT: Whether a node of class `c` is one `eventNodes` judges: a node that registers events, or a node on the
/// border of an In Place Element structure by which a data value reference is read or written.
fn eventNodeClass(c: lw.tree.Object.Class) bool {
    return c == .register_for_events or c == .event_refnum_node or c == .decompose_data_val_ref_node;
}

fn callCells(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        const node = (if (p.part == .pattern) p.object.owner else if (p.part == .fill and p.object.kind == .call_library) p.object else null) orelse continue;
        if (node.kind != .call_library or !node.obj_flags.call_library.shows_types or p.flags.disabled) continue;
        if (p.part == .fill and (p.rect.right - p.rect.left != 2 or p.rect.top == node.area.top + 1)) continue;
        var seen: u32 = 0;
        var agree: u32 = 0;
        var y: i64 = p.rect.top;
        while (y < p.rect.bottom) : (y += 1) {
            var x: i64 = p.rect.left;
            px: while (x < p.rect.right) : (x += 1) {
                for (paints[k + 1 ..]) |q| {
                    if (x >= q.rect.left and x < q.rect.right and y >= q.rect.top and y < q.rect.bottom) continue :px;
                }
                const want = if (p.part == .fill) rgbOf(p.color) orelse continue else if (lw.catalog.patterns[p.icon].letterAt(x - p.origin.h, y - p.origin.v) == 'g') rgbOf(p.color) orelse continue else continue;
                seen += 1;
                if (showsColor(f.pic.at(x + f.ox, y + f.oy), want)) agree += 1;
            }
        }
        if (seen == 0) continue;
        ctx.judged += 1;
        if (agree != seen) ctx.fail("a {t} of the call of a shared library {d} at {any} draws its color at {d} of {d} pixels", .{ p.part, node.oid, p.rect, agree, seen });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn eventNodes(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var node_row: ?lw.geometry.Paint = null;
    for (paints, 0..) |p, k| {
        const o = p.object;
        const node = if (eventNodeClass(o.class)) o else if (o.owner) |w| (if (eventNodeClass(w.class)) w else continue) else continue;
        if (p.part == .whole and o == node) node_row = p;
        if (node_row) |w| {
            if (borderSide(w, p)) continue;
        }
        if (p.flags.disabled or (p.part != .fill and p.part != .pattern)) continue;
        const pat = if (p.part == .pattern) lw.catalog.patterns[p.icon] else null;
        var seen: u32 = 0;
        var agree: u32 = 0;
        var y: i64 = p.rect.top;
        while (y < p.rect.bottom) : (y += 1) {
            var x: i64 = p.rect.left;
            px: while (x < p.rect.right) : (x += 1) {
                for (paints[k + 1 ..]) |q| {
                    const mine = q.object == node or q.object.owner == node;
                    if ((!mine or q.part != .fill) and x >= q.rect.left and x < q.rect.right and y >= q.rect.top and y < q.rect.bottom) continue :px;
                }
                const want: u32 = if (pat) |t| letterInk(t.letterAt(x - p.origin.h, y - p.origin.v), rgbOf(p.color) orelse black) orelse continue else rgbOf(p.color) orelse continue;
                seen += 1;
                if (showsColor(f.pic.at(x + f.ox, y + f.oy), want)) agree += 1;
            }
        }
        if (seen < least_samples and pat == null) continue;
        if (seen == 0) continue;
        ctx.judged += 1;
        if (if (pat == null) !agrees(agree, seen) else agree != seen) ctx.fail("a {t} of {t} {d} at {any} draws its colors at {d} of {d} pixels", .{ p.part, node.class, node.oid, p.rect, agree, seen });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: Whether pixel `px` shows `color`: as `law.shows` tells, or as `color` with each channel rounded to the
/// nearest multiple of 0x33, as a picture drawn in a palette of six steps a channel shows it.
fn showsColor(px: ?u32, color: u32) bool {
    const p = px orelse return false;
    if (law.shows(p, color)) return true;
    var rounded: u32 = 0;
    for ([_]u5{ 16, 8, 0 }) |shift| rounded |= (((color >> shift & 0xff) + palette_step / 2) / palette_step * palette_step) << shift;
    return p == rounded;
}

const palette_step = 0x33;

/// DRAFT: Whether a picture's pixel `a` shows `b` as `law.shows` tells, or differs from it by no more than
/// `near_step` in any channel.
fn near(a: u32, b: u32) bool {
    if (law.shows(a, b)) return true;
    for ([_]u5{ 16, 8, 0 }) |shift| {
        if (@abs(@as(i32, @intCast(a >> shift & 0xff)) - @as(i32, @intCast(b >> shift & 0xff))) > near_step) return false;
    }
    return true;
}

const near_step = 0x30;

/// DRAFT: How far on every side of a point where runs of a wire turn or fork `wireJoins` judges the picture.
const join_reach = 4;

fn wireJoins(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var built: Built = .{};
    defer built.deinit(ctx.gpa);
    const scene = built.scene(ctx.gpa, f.pic, paints);
    var phases: ?Phases = null;
    for (paints, 0..) |p, k| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !visible(o) or o.as.wire.broken or internal.rsrc.paint.wireLook(o) == .pens) continue;
        var first = k;
        while (first > 0 and paints[first - 1].object == o) first -= 1;
        const segments = o.as.wire.segments.items();
        for (segments, 0..) |g, gk| {
            for ([2]lw.tree.Point{ g.from, g.to }, 0..) |at, e| {
                if (e == 1 and gk + 1 < segments.len and std.meta.eql(segments[gk + 1].from, at)) continue;
                const kind = joinAt(segments, at) orelse continue;
                const window: Rect = .{ .left = @intCast(at.h - join_reach), .top = @intCast(at.v - join_reach), .right = @intCast(at.h + join_reach + 1), .bottom = @intCast(at.v + join_reach + 1) };
                if (!clearAround(scene, o, window)) continue;
                if (phases == null) phases = .of(f, paints);
                const picture: Composed = .of(ctx.gpa, null, window, Composed.transparent, paints[first..k], phases.?);
                defer ctx.gpa.free(picture.pixels);
                var wrong: u32 = 0;
                var v: i64 = window.top;
                while (v < window.bottom) : (v += 1) {
                    var h: i64 = window.left;
                    while (h < window.right) : (h += 1) {
                        const want = picture.at(h, v).?;
                        if (want == Composed.transparent) continue;
                        const drawn = f.pic.at(h + f.ox, v + f.oy) orelse continue;
                        if (!near(drawn, want)) wrong += 1;
                    }
                }
                ctx.judged += 1;
                if (wrong != 0) ctx.fail("wire {d} drawn {t} at its {t} at {d},{d}: {d} pixels otherwise", .{ o.oid, internal.rsrc.paint.wireLook(o), kind, at.h, at.v, wrong });
            }
        }
    }
}

fn wireTurns(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var built: Built = .{};
    defer built.deinit(ctx.gpa);
    const scene = built.scene(ctx.gpa, f.pic, paints);
    for (paints, 0..) |p, k| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !visible(o) or internal.rsrc.paint.wireLook(o) != .thin) continue;
        const segments = o.as.wire.segments.items();
        for (segments, 0..) |g, gk| {
            for ([2]lw.tree.Point{ g.from, g.to }, 0..) |at, e| {
                if (e == 1 and gk + 1 < segments.len and std.meta.eql(segments[gk + 1].from, at)) continue;
                if (joinAt(segments, at) != .turn) continue;
                const window: Rect = .{ .left = @intCast(at.h - join_reach), .top = @intCast(at.v - join_reach), .right = @intCast(at.h + join_reach + 1), .bottom = @intCast(at.v + join_reach + 1) };
                if (!clearAround(scene, o, window)) continue;
                var want: ?u32 = null;
                for (paints[k + 1 ..]) |q| {
                    if (q.object != o) break;
                    if (q.part == .fill and at.h >= q.rect.left and at.h < q.rect.right and at.v >= q.rect.top and at.v < q.rect.bottom) want = rgbOf(q.color);
                }
                const drawn = f.pic.at(at.h + f.ox, at.v + f.oy) orelse continue;
                ctx.judged += 1;
                if (!law.shows(drawn, want orelse continue)) ctx.fail("wire {d} turns at {d},{d} drawn {x:0>6} where {x:0>6} is painted", .{ o.oid, at.h, at.v, drawn, want.? });
            }
        }
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: How runs of a wire meet at a point: two at a turn, or three or more at a fork.
const Join = enum { turn, fork };

/// DRAFT: How the runs of `segments` meet at `at`, where each run that meets it reaches `join_reach` or further
/// from it and no other run comes within `crossing_reach` of the square `join_reach` around it; null elsewhere.
fn joinAt(segments: []const lw.geometry.Segment, at: lw.tree.Point) ?Join {
    var arms: [4]bool = @splat(false);
    for (segments) |g| {
        if (std.meta.eql(g.from, g.to)) continue;
        const lo_h = @min(g.from.h, g.to.h);
        const hi_h = @max(g.from.h, g.to.h);
        const lo_v = @min(g.from.v, g.to.v);
        const hi_v = @max(g.from.v, g.to.v);
        if (at.h >= lo_h and at.h <= hi_h and at.v >= lo_v and at.v <= hi_v) {
            const horizontal = g.from.v == g.to.v;
            const lo = if (horizontal) lo_h else lo_v;
            const hi = if (horizontal) hi_h else hi_v;
            const mid: i32 = if (horizontal) at.h else at.v;
            const arm: usize = if (horizontal) 0 else 1;
            if (hi > mid) {
                if (hi - mid < join_reach) return null;
                arms[arm] = true;
            }
            if (lo < mid) {
                if (mid - lo < join_reach) return null;
                arms[arm + 2] = true;
            }
        } else if (lo_h - crossing_reach <= at.h + join_reach and hi_h + crossing_reach >= at.h - join_reach and lo_v - crossing_reach <= at.v + join_reach and hi_v + crossing_reach >= at.v - join_reach) return null;
    }
    var n: u32 = 0;
    for (arms) |a| n += @intFromBool(a);
    if (n >= 3) return .fork;
    return if (n == 2 and !(arms[0] and arms[2]) and !(arms[1] and arms[3])) .turn else null;
}

/// DRAFT: Whether nothing covers `window` and no wire but `o` crosses it.
fn clearAround(scene: Scene, o: *const Object, window: Rect) bool {
    var v: i64 = window.top;
    while (v < window.bottom) : (v += 1) {
        var h: i64 = window.left;
        while (h < window.right) : (h += 1) {
            if (scene.hidden(h, v) or scene.crossed(o, h, v)) return false;
        }
    }
    return true;
}

/// DRAFT: Whether a point lies within `crossing_reach` of a segment of `segments` other than the one at `skip`.
fn nearOwn(segments: []const lw.geometry.Segment, skip: usize, h: i64, v: i64) bool {
    for (segments, 0..) |g, k| {
        if (k == skip) continue;
        if (h >= @min(g.from.h, g.to.h) - crossing_reach and h <= @max(g.from.h, g.to.h) + crossing_reach and v >= @min(g.from.v, g.to.v) - crossing_reach and v <= @max(g.from.v, g.to.v) + crossing_reach) return true;
    }
    return false;
}

fn wiresDrawn(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    judge(ctx, bytes, parsed, .routes);
}

fn junctionsDotted(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    judge(ctx, bytes, parsed, .junctions);
}

fn endsOnTerminals(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    judge(ctx, bytes, parsed, .ends);
}

/// DRAFT: Of the points of a broken wire that nothing covers, at least this many percent and at most `dashed_most`
/// are black, as dashes of black are.
const dashed_least = 30;
const dashed_most = 70;
const black = 0x000000;
const red = 0xff0000;

/// DRAFT: The pixels of an image held as a PNG file, under the white of a block diagram; null where it does not
/// decode.
fn imagePixels(gpa: std.mem.Allocator, image: *const lw.pictures.Image) ?internal.rsrc.png.Picture {
    var inflater: internal.rsrc.zlib.Inflater = .{};
    defer inflater.deinit();
    return internal.rsrc.png.picture(gpa, &inflater, image.data.items(), internal.rsrc.snippet.white) catch null;
}

fn nodeStrips(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    for (f.paints) |p| {
        const o = p.object;
        const drawn = stripDrawn(f, p) orelse continue;
        const painted = @backingInt(internal.rsrc.paint.stripKind(o));
        ctx.judged += 1;
        if (!showsColor(drawn, painted)) ctx.fail("the strip of {t} {d} is painted {x:0>6} but drawn {x:0>6}", .{ o.class, o.oid, painted, drawn });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn privateStrips(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const tan = @backingInt(lw.catalog.StripKind.private);
    for (f.paints) |p| {
        const o = p.object;
        const drawn = stripDrawn(f, p) orelse continue;
        const private = internal.rsrc.paint.stripKind(o) == .private;
        ctx.judged += 1;
        if (showsColor(drawn, tan) != private) ctx.fail("the strip of {t} {d} is drawn {x:0>6} and holds {s} private item", .{ o.class, o.oid, drawn, if (private) "a" else "no" });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: The color the picture draws the strip `p` paints above the rows of a property or invoke node linked to no
/// control in: the color most of its pixels other than black have, where enough do.
fn stripDrawn(f: Framed, p: lw.geometry.Paint) ?u32 {
    const o = p.object;
    if (p.part != .fill or (o.kind != .property_node and o.kind != .invoke_node)) return null;
    const linked = if (o.kind == .property_node) o.as.property_node.ddo_ref else o.as.invoke_node.ddo_ref;
    if (linked != null or p.rect.top != o.area.top + 1) return null;
    const painted = rgbOf(p.color) orelse return null;
    if (painted != @backingInt(internal.rsrc.paint.stripKind(o))) return null;
    var colors: [8]struct { c: u32 = 0, n: u32 = 0 } = @splat(.{});
    var y: i64 = p.rect.top;
    while (y < p.rect.bottom) : (y += 1) {
        var x: i64 = p.rect.left;
        while (x < p.rect.right) : (x += 1) {
            const c = f.pic.at(x + f.ox, y + f.oy) orelse continue;
            for (&colors) |*k| {
                if (k.c == c or k.n == 0) {
                    k.c = c;
                    k.n += 1;
                    break;
                }
            }
        }
    }
    var drawn: u32 = 0;
    var most: u32 = 0;
    for (colors) |k| {
        if (k.c != black and k.n > most) {
            most = k.n;
            drawn = k.c;
        }
    }
    return if (most < least_samples) null else drawn;
}

fn terminalPicturePixels(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .pattern or p.flags.disabled or !p.object.kind.is(lw.tree.Terminal)) continue;
        const q = for (lw.catalog.terminal_pictures, 0..) |t, n| {
            if (t.term_bmps == p.object.as.terminal.term_bmps and lw.catalog.patternOf(lw.catalog.TerminalPicture, n) == p.icon) break t;
        } else continue;
        const pattern = lw.catalog.patterns[p.icon];
        const ink = rgbOf(p.color) orelse continue;
        var seen: u32 = 0;
        var agree: u32 = 0;
        var y: i64 = p.rect.top;
        while (y < p.rect.bottom) : (y += 1) {
            var x: i64 = p.rect.left;
            while (x < p.rect.right) : (x += 1) {
                const over = for (paints[k + 1 ..]) |l| {
                    if (x >= l.rect.left and x < l.rect.right and y >= l.rect.top and y < l.rect.bottom) break true;
                } else false;
                if (over) continue;
                const want = letterInk(pattern.letterAt(x - p.rect.left, y - p.rect.top), ink) orelse q.fill;
                seen += 1;
                if (showsColor(f.pic.at(x + f.ox, y + f.oy), want)) agree += 1;
            }
        }
        if (seen < least_samples) continue;
        ctx.judged += 1;
        if (!agrees(agree, seen)) ctx.fail("the picture of {t} {d} at {any} is drawn as painted at {d} of {d} pixels", .{ p.object.class, p.object.oid, p.rect, agree, seen });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn fileImages(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .image) continue;
        const image = &f.vi.images.items()[p.icon];
        const pic = imagePixels(ctx.gpa, image) orelse continue;
        defer pic.deinit(ctx.gpa);
        var points: u64 = 0;
        var same: u64 = 0;
        var y: i64 = 0;
        while (y < image.height) : (y += 1) {
            var x: i64 = 0;
            while (x < image.width) : (x += 1) {
                const h = p.rect.left + x;
                const v = p.rect.top + y;
                const over = for (paints[k + 1 ..]) |q| {
                    if (q.part != .image and h >= q.rect.left and h < q.rect.right and v >= q.rect.top and v < q.rect.bottom) break true;
                } else false;
                if (over) continue;
                points += 1;
                if (f.pic.at(h + f.ox, v + f.oy) == pic.at(x, y)) same += 1;
            }
        }
        if (points < least_samples) continue;
        ctx.judged += 1;
        if (same * 100 < points * agreeing_percent) ctx.fail("{t} {d} drawn with image {d} matches the picture at {d} of {d} points", .{ p.object.class, p.object.oid, image.id, same, points });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn brokenDashed(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const paints = f.paints;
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
        ctx.judged += 1;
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
    const paints = f.paints;
    if (f.frame == .none) return ctx.skip();
    const ox = f.ox;
    const oy = f.oy;
    for (paints) |p| {
        const o = p.object;
        if (p.part != .whole or o.kind != .wire or !o.as.wire.broken or !visible(o) or o.as.wire.segments.len == 0) continue;
        ctx.judged += 1;
        const cross = for (paints) |q| {
            if (q.part == .pattern and q.icon == lw.catalog.pattern(.broken_cross) and q.object == o) break q;
        } else {
            ctx.fail("broken wire {d} has no cross painted", .{o.oid});
            continue;
        };
        if (!crossed(f.pic, .{ .top = cross.rect.top + 1, .left = cross.rect.left + 1, .bottom = cross.rect.bottom - 1, .right = cross.rect.right - 1 }, ox, oy)) ctx.fail("broken wire {d} is drawn without the cross at {any}", .{ o.oid, cross.rect });
    }
}

fn borderBoxes(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        const o = p.object;
        if (p.part != .whole or !p.flags.wire_terminal or p.flags.disabled or !visible(o)) continue;
        if (p.wire) |w| if (internal.rsrc.paint.wireClass(w)) |name| if (!rootClass(name)) continue;
        var end = k + 1;
        while (end < paints.len and paints[end].object == o and (paints[end].part == .fill or paints[end].part == .pattern)) end += 1;
        const picture: Composed = .of(ctx.gpa, null, p.rect, Composed.transparent, paints[k + 1 .. end], .{});
        defer ctx.gpa.free(picture.pixels);
        ctx.judged += 1;
        var wrong: u32 = 0;
        var first: struct { x: i64 = 0, y: i64 = 0, drawn: u32 = 0, color: u32 = 0 } = .{};
        var y: i64 = 0;
        while (y < picture.h) : (y += 1) {
            var x: i64 = 0;
            while (x < picture.w) : (x += 1) {
                if (!picture.shows(x, y)) continue;
                const hx = p.rect.left + x;
                const hy = p.rect.top + y;
                if (coveredBy(paints[end..], hx, hy)) continue;
                const drawn = f.pic.at(hx + f.ox, hy + f.oy) orelse continue;
                if (near(drawn, picture.color(x, y))) continue;
                if (wrong == 0) first = .{ .x = x, .y = y, .drawn = drawn, .color = picture.color(x, y) };
                wrong += 1;
            }
        }
        if (wrong > 0) ctx.fail("the box of {t} {d} of mode {t} at {any} is drawn otherwise at {d} of its pixels, first {x:0>6} at column {d} row {d} where it holds {x:0>6}", .{ o.class, o.oid, if (o.kind == .tunnel) o.as.tunnel.tunnel_type else .unstored, p.rect, wrong, first.drawn, first.x, first.y, first.color });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn whileCorners(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    for (f.paints) |p| {
        if (p.part != .pattern or p.object.class != .while_loop or p.flags.disabled) continue;
        const letters = lw.catalog.patterns[p.icon];
        var inks: [2]?u32 = .{ null, null };
        var counts: [2][2]u32 = .{ .{ 0, 0 }, .{ 0, 0 } };
        const judged = corner: {
            var y: i64 = 0;
            while (y < letters.height()) : (y += 1) {
                var x: i64 = 0;
                while (x < letters.width) : (x += 1) {
                    const drawn = f.pic.at(p.rect.left + x + f.ox, p.rect.top + y + f.oy) orelse break :corner false;
                    const ink: usize = for (&inks, 0..) |*k, n| {
                        if (k.* == null) k.* = drawn;
                        if (k.* == drawn) break n;
                    } else break :corner false;
                    counts[ink][@intFromBool(letters.letterAt(x, y) == 'g')] += 1;
                }
            }
            break :corner inks[1] != null;
        };
        if (!judged) continue;
        ctx.judged += 1;
        const right = counts[0][1] == 0 and counts[1][0] == 0 or counts[0][0] == 0 and counts[1][1] == 0;
        if (!right) ctx.fail("the {?t} of While Loop {d} at {d},{d} is drawn otherwise", .{ std.enums.fromInt(lw.catalog.Pattern.Role, p.icon), p.object.oid, p.rect.left, p.rect.top });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn browseButtons(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints) |p| {
        if (p.part != .whole or p.object.class != .control_part or p.flags.disabled) continue;
        const name = p.object.owner orelse continue;
        if (name.class != .io_name) continue;
        const a = p.object.area;
        const painted = for (paints) |q| {
            if (q.part == .fill and q.rect.left == a.left and q.rect.right == a.left + 1 and q.rect.top == a.top and q.rect.bottom == a.bottom) break true;
        } else false;
        var line: i64 = 0;
        var clear: i64 = 0;
        var y: i64 = a.top + 2;
        while (y < a.bottom - 2) : (y += 1) {
            const ring = f.pic.at(a.right - 1 + f.ox, y + f.oy) orelse break;
            const inner = f.pic.at(a.right - 2 + f.ox, y + f.oy) orelse break;
            if (ring == inner) break;
            const edge = f.pic.at(a.left + f.ox, y + f.oy) orelse break;
            const beside = f.pic.at(a.left + 1 + f.ox, y + f.oy) orelse break;
            if (edge == ring and beside != ring) line += 1 else if (edge == beside) clear += 1;
        } else {
            const rows = a.bottom - a.top - 4;
            if (line != rows and clear != rows) continue;
            ctx.judged += 1;
            if (painted != (line == rows)) ctx.fail("the browse button of I/O name {d} at {d},{d} is {s} by the picture but {s} by the paint list", .{ name.oid, a.left, a.top, if (line == rows) "drawn" else "not drawn", if (painted) "painted" else "not painted" });
        }
    }
    if (ctx.judged == 0) ctx.skip();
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
            v.ctx.judged += 1;
            const shown = coercionDot(v.pic, h.area, v.ox, v.oy);
            if (shown != (o.obj_flags.terminal_holder.coerced and !takesSubset(o))) v.ctx.fail("terminal {d} of class 0x{x}, a {t} of a part of class 0x{x}, with obj_flags 0x{x} is drawn {s}", .{ o.oid, @backingInt(o.class), h.direction, if (h.dco_ref) |d| @backingInt(d.class) else 0, o.obj_flags.word, if (shown) "with a coercion dot" else "without one" });
        }
    };
    var v: Visit = .{ .ctx = ctx, .pic = f.pic, .ox = ox, .oy = oy };
    const doc = parsed catch return;
    objects.walk(ctx.gpa, doc, f.vi, &v);
}

/// DRAFT: Whether `p` is a fill of a coercion dot: a fill of a terminal in `coercion_red`.
fn coercionFill(p: lw.geometry.Paint) bool {
    return p.part == .fill and p.object.kind == .terminal_holder and rgbOf(p.color) == coercion_red;
}

fn coercionPainted(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    const paints = f.paints;
    if (f.frame == .none) return ctx.skip();
    var k: usize = 0;
    while (k < paints.len) : (k += 1) {
        const p = paints[k];
        if (!coercionFill(p)) continue;
        const o = p.object;
        ctx.judged += 1;
        var all_red = true;
        var box = p.rect;
        while (k < paints.len and coercionFill(paints[k]) and paints[k].object == o) : (k += 1) {
            const r = paints[k].rect;
            box = .{ .top = @min(box.top, r.top), .left = @min(box.left, r.left), .bottom = @max(box.bottom, r.bottom), .right = @max(box.right, r.right) };
            var y: i64 = r.top;
            while (y < r.bottom) : (y += 1) {
                var x: i64 = r.left;
                while (x < r.right) : (x += 1) all_red = all_red and f.pic.at(x + f.ox, y + f.oy) == coercion_red;
            }
        }
        k -= 1;
        if (!all_red) ctx.fail("the coercion dot of terminal {d} of class 0x{x}, of a node of class 0x{x}, at {any} lies off red", .{ o.oid, @backingInt(o.class), if (o.as.terminal_holder.node) |n| @backingInt(n.class) else 0, box });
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
const grid_bevel = 5;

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
    const paints = f.paints;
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
            if ((dark * 2 > gray) != gridMajor(at, spacing)) ctx.fail("the grid line on {s} {d} of a grid of {d} is drawn {s}", .{ name, at, spacing, if (dark * 2 > gray) "darker" else "lighter" });
        }
    }
    for (0..h) |y| {
        for (0..w) |x| {
            if (mask[y * w + x]) continue;
            const hh = @as(i64, @intCast(x)) + f.box.left;
            const vv = @as(i64, @intCast(y)) + f.box.top;
            const want: u32 = if (hh >= 0 and vv >= 0 and hh + vv < grid_bevel) grid_line else if (hh >= 0 and vv >= 0 and hh + vv == grid_bevel and hh < grid_bevel) grid_cross else crossing: {
                if (@mod(hh, spacing) != 0 or @mod(vv, spacing) != 0) continue;
                break :crossing if (hh == 0 or gridMajor(vv, spacing)) grid_cross else grid_line;
            };
            const px = f.pic.at(hh + f.ox, vv + f.oy) orelse continue;
            if (px != grid_line and px != grid_cross and px != white) continue;
            ctx.judged += 1;
            if (px != want) ctx.fail("the grid at {d},{d} is drawn {x:0>6} where {x:0>6} is", .{ hh, vv, px, want });
        }
    }
}

/// DRAFT: Whether the grid line on column or row `at` of a grid of `spacing` is drawn in the darker gray.
fn gridMajor(at: i64, spacing: i64) bool {
    return at == 0 or (spacing <= grid_major_most and @mod(at, spacing * grid_major) == 0);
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

/// DRAFT: Whether at least `agreeing_percent` of the pixels of the outer ring of `r` show `color`.
fn ringIs(pic: png.Picture, r: Rect, ox: i64, oy: i64, color: u32) bool {
    var n: u32 = 0;
    var of: u32 = 0;
    var x: i64 = r.left;
    while (x < r.right) : (x += 1) {
        for ([2]i64{ r.top, @as(i64, r.bottom) - 1 }) |y| {
            of += 1;
            n += @intFromBool(if (pic.at(x + ox, y + oy)) |px| law.shows(px, color) else false);
        }
    }
    var y: i64 = @as(i64, r.top) + 1;
    while (y < @as(i64, r.bottom) - 1) : (y += 1) {
        for ([2]i64{ r.left, @as(i64, r.right) - 1 }) |xx| {
            of += 1;
            n += @intFromBool(if (pic.at(xx + ox, y + oy)) |px| law.shows(px, color) else false);
        }
    }
    return agrees(n, of);
}

fn rowNodesDrawn(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var node_row: ?lw.geometry.Paint = null;
    for (paints, 0..) |p, k| {
        const color = rgbOf(p.color) orelse continue;
        if (lw.catalog.borderBox(p.object.class) != null) continue;
        const r = p.rect;
        switch (p.part) {
            .whole => {
                if (!bordered(paints[k + 1 ..], p)) continue;
                node_row = p;
                ctx.judged += 1;
                if (p.object.class != .event_data_node) {
                    if (!ringIs(f.pic, r, f.ox, f.oy, color)) ctx.fail("the border of {t} {d} at {any} is not drawn {x:0>6}", .{ p.object.class, p.object.oid, r, color });
                    continue;
                }
                const top = modeOf(ctx.gpa, f.pic, .{ .top = r.top, .left = r.left + 1, .bottom = r.top + 1, .right = r.right }, f.ox, f.oy, &.{});
                const right = modeOf(ctx.gpa, f.pic, .{ .top = r.top, .left = r.right - 1, .bottom = r.bottom, .right = r.right }, f.ox, f.oy, &.{});
                if (!law.shows(top orelse 0, color) or !law.shows(right orelse 0, color)) ctx.fail("the top and right of event data node {d} at {any} are drawn {x:0>6} and {x:0>6} but painted {x:0>6}", .{ p.object.oid, r, top orelse 0, right orelse 0, color });
            },
            .fill => {
                if (node_row) |w| {
                    if (borderSide(w, p)) continue;
                }
                if (coercionFill(p) or p.flags.glyph or lw.catalog.growNode(p.object.class) != null or (p.object.kind.is(lw.tree.Structure) and p.object.class != .in_place_element_structure) or p.object.class == .case_selector_label or p.object.class == .chrome or p.object.class == .formula_node or p.object.class == .matlab_script_node or p.object.kind == .wire or (p.object.owner != null and p.object.owner.?.class == .array) or (p.object.kind == .control and underConstant(p.object))) continue;
                var end = k + 1;
                while (end < paints.len and (paints[end].part == .fill or rowArrow(paints[end]))) end += 1;
                const drawn = modeOf(ctx.gpa, f.pic, r, f.ox, f.oy, paints[k + 1 .. end]) orelse continue;
                ctx.judged += 1;
                const node = if (p.object.kind == .terminal_holder) p.object.as.terminal_holder.node orelse p.object else p.object;
                if (!law.shows(drawn, color)) ctx.fail("a fill of {t} {d} of {t} at {any} is drawn {x:0>6} but painted {x:0>6}", .{ p.object.class, p.object.oid, node.class, r, drawn, color });
            },
            else => {},
        }
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: The formula or script node whose drawing the row of `o` is part of: `o` itself or the node of its terminal.
fn textNodeOf(o: *const Object) ?*const Object {
    const node = if (o.kind == .terminal_holder) o.as.terminal_holder.node orelse return null else o;
    return if (node.class == .formula_node or node.class == .matlab_script_node) node else null;
}

fn textNodeBorders(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .fill or p.flags.disabled) continue;
        const node = textNodeOf(p.object) orelse continue;
        const color = rgbOf(p.color) orelse continue;
        var end = k + 1;
        while (end < paints.len and (paints[end].part == .fill or paints[end].part == .text) and textNodeOf(paints[end].object) == node) end += 1;
        var c: Census = .{};
        defer c.deinit(ctx.gpa);
        var y: i64 = p.rect.top;
        while (y < p.rect.bottom) : (y += 1) {
            var x: i64 = p.rect.left;
            pixels: while (x < p.rect.right) : (x += 1) {
                for (paints[k + 1 .. end]) |q| {
                    if (x >= q.rect.left and x < q.rect.right and y >= q.rect.top and y < q.rect.bottom) continue :pixels;
                }
                c.add(ctx.gpa, f.pic.at(x + f.ox, y + f.oy) orelse continue);
            }
        }
        const drawn = c.most() orelse continue;
        ctx.judged += 1;
        if (!law.shows(drawn, color)) ctx.fail("a fill of {t} {d} of {t} {d} at {any} is drawn {x:0>6} but painted {x:0>6}", .{ p.object.class, p.object.oid, node.class, node.oid, p.rect, drawn, color });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: How far in from the edges of a formula or script node its border and the black line inside it reach.
const text_node_edge = 7;

fn textNodeCode(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    for (f.paints) |p| {
        if (p.part != .text or p.flags.disabled or textNodeOf(p.object) != p.object) continue;
        const o = p.object;
        if (p.text.ptr != o.as.node.code.text.ptr) continue;
        const ground = rgbOf(o.as.node.code.background_color) orelse continue;
        const a = o.area;
        var ink: u32 = 0;
        var outside: u32 = 0;
        var first: [2]i64 = .{ 0, 0 };
        var y: i64 = a.top + text_node_edge;
        while (y < a.bottom - text_node_edge) : (y += 1) {
            var x: i64 = a.left + text_node_edge;
            pixels: while (x < a.right - text_node_edge) : (x += 1) {
                for (o.as.node.terminals.items()) |h| {
                    const t = h.as.terminal_holder.area;
                    if (x >= t.left - 1 and x < t.right + 1 and y >= t.top - 1 and y < t.bottom + 1) continue :pixels;
                }
                if (o.as.node.label) |l| {
                    const t = l.area;
                    if (x >= t.left and x < t.right and y >= t.top and y < t.bottom) continue :pixels;
                }
                const drawn = f.pic.at(x + f.ox, y + f.oy) orelse continue;
                if (law.shows(drawn, ground)) continue;
                ink += 1;
                if (x >= p.rect.left and x < p.rect.right and y >= p.rect.top and y < p.rect.bottom) continue;
                if (outside == 0) first = .{ x, y };
                outside += 1;
            }
        }
        ctx.judged += 1;
        if (ink == 0) ctx.fail("{t} {d} shows no ink of its code", .{ o.class, o.oid });
        if (outside != 0) ctx.fail("{d} pixels of ink of {t} {d} lie outside its code at {any}, first at {d}, {d}", .{ outside, o.class, o.oid, p.rect, first[0], first[1] });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: Whether `p` is a row arrow: a row of one of the patterns that draw the arrows of terminals of nodes, in
/// any of its forms.
fn rowArrow(p: lw.geometry.Paint) bool {
    if (p.part != .pattern or p.object.kind != .terminal_holder or p.object.class == .panel_terminal) return false;
    for ([_]lw.catalog.Pattern.Role{ .arrow, .pointed_arrow, .invoke_arrow, .pointed_invoke_arrow, .expanded_arrow, .variable_arrow, .shared_variable_arrow }) |r| {
        if (p.icon == lw.catalog.pattern(r)) return true;
    }
    return false;
}

/// DRAFT: Whether `p`, the whole row of a node, is that of a node drawn as rows: one of `later`, the rows after it, is
/// a fill of its object along the top of its rect in its color, the border of such a node.
fn bordered(later: []const lw.geometry.Paint, p: lw.geometry.Paint) bool {
    if (p.part != .whole or p.color.kind != .rgb or !p.object.kind.is(lw.tree.Node)) return false;
    const top: Rect = .{ .top = p.rect.top, .left = p.rect.left, .bottom = p.rect.top + 1, .right = p.rect.right };
    for (later) |q| {
        if (q.object == p.object and q.part == .fill and std.meta.eql(q.rect, top) and std.meta.eql(q.color, p.color)) return true;
    }
    return false;
}

/// DRAFT: Whether `q`, a fill, is a side of the border of a node drawn as rows whose whole row is `p`.
fn borderSide(p: lw.geometry.Paint, q: lw.geometry.Paint) bool {
    if (q.object != p.object or q.part != .fill or !std.meta.eql(q.color, p.color)) return false;
    const a = p.rect;
    const sides = [_]Rect{
        .{ .top = a.top, .left = a.left, .bottom = a.top + 1, .right = a.right },
        .{ .top = a.bottom - 1, .left = a.left, .bottom = a.bottom, .right = a.right },
        .{ .top = a.top + 1, .left = a.left, .bottom = a.bottom - 1, .right = a.left + 1 },
        .{ .top = a.top + 1, .left = a.right - 1, .bottom = a.bottom - 1, .right = a.right },
    };
    for (sides) |s| {
        if (std.meta.eql(q.rect, s)) return true;
    }
    return false;
}

fn decorationsDrawn(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var last: ?*const Object = null;
    for (paints, 0..) |p, k| {
        if (p.part != .fill or p.object.class != .chrome) continue;
        if (last != p.object) ctx.judged += 1;
        last = p.object;
        const color = rgbOf(p.color) orelse continue;
        var wrong: u32 = 0;
        var first: [2]i64 = .{ 0, 0 };
        var v: i64 = p.rect.top;
        while (v < p.rect.bottom) : (v += 1) {
            var h: i64 = p.rect.left;
            while (h < p.rect.right) : (h += 1) {
                if (coveredOutside(paints[k + 1 ..], p.object, h, v)) continue;
                const drawn = f.pic.at(h + f.ox, v + f.oy) orelse continue;
                if (law.shows(drawn, color)) continue;
                if (wrong == 0) first = .{ h, v };
                wrong += 1;
            }
        }
        if (wrong > 0) ctx.fail("a fill of decoration {d} at {any} is drawn otherwise at {d} of its pixels, first at {d}, {d}", .{ p.object.oid, p.rect, wrong, first[0], first[1] });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: How far in from the edges of a structure, or a formula or script node, the interior its background fills is
/// judged.
const frame_inset = 12;

fn frameBackgrounds(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    for (f.paints) |p| {
        const text_node = p.object.class == .formula_node or p.object.class == .matlab_script_node;
        if (p.part != .whole or !(p.object.kind.is(lw.tree.Structure) or text_node) or !visible(p.object)) continue;
        const r = p.rect;
        if (@as(i64, r.right) - r.left <= 3 * frame_inset or @as(i64, r.bottom) - r.top <= 3 * frame_inset) continue;
        const want = rgbOf(p.color) orelse continue;
        const drawn = modeOf(ctx.gpa, f.pic, .{ .top = r.top + frame_inset, .left = r.left + frame_inset, .bottom = r.bottom - frame_inset, .right = r.right - frame_inset }, f.ox, f.oy, &.{}) orelse continue;
        ctx.judged += 1;
        if (!law.shows(drawn, want)) ctx.fail("the interior of {t} {d} at {any} is painted {x:0>6} but drawn {x:0>6}", .{ p.object.class, p.object.oid, r, want, drawn });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: Whether row `k` of `paints` is the box of the strip of a selector label, its first fill.
fn selectorStrip(paints: []const lw.geometry.Paint, k: usize) bool {
    const p = paints[k];
    return p.part == .fill and p.object.class == .case_selector_label and (k == 0 or paints[k - 1].object != p.object);
}

fn subdiagramLabelsUnder(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |b, k| {
        if (b.part != .backing or b.object.as.part.part_role != .subdiagram_label or b.flags.disabled) continue;
        const background = rgbOf(b.object.as.part.background_color) orelse continue;
        for (paints, 0..) |p, at| {
            if (!selectorStrip(paints, at) or p.flags.disabled) continue;
            const r: Rect = .{ .top = @max(p.rect.top, b.rect.top), .left = @max(p.rect.left, b.rect.left), .bottom = @min(p.rect.bottom, b.rect.bottom), .right = @min(p.rect.right, b.rect.right) };
            if (!positive(r)) continue;
            var seen: u32 = 0;
            var under: u32 = 0;
            var y: i64 = r.top;
            while (y < r.bottom) : (y += 1) {
                var x: i64 = r.left;
                while (x < r.right) : (x += 1) {
                    const drawn = f.pic.at(x + f.ox, y + f.oy) orelse continue;
                    seen += 1;
                    if (law.shows(drawn, background)) under += 1;
                }
            }
            if (seen == 0) continue;
            ctx.judged += 1;
            if (at < k or under * 2 >= seen) ctx.fail("{t} {d} at {any} is painted {s} the label of the subdiagram {d} at {any}, of whose background {d} of {d} pixels of their overlap are drawn", .{ p.object.class, p.object.oid, p.rect, if (at < k) "under" else "over", b.object.oid, b.rect, under, seen });
        }
    }
    if (ctx.judged == 0) ctx.skip();
}

fn clusterShells(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .whole or p.object.class != .cluster or p.flags.disabled or k + 1 == paints.len or paints[k + 1].part != .fill or paints[k + 1].object != p.object) continue;
        var end = k + 1;
        while (end < paints.len and (paints[end].part == .fill or paints[end].part == .pattern) and paints[end].object == p.object) end += 1;
        for (paints[k + 1 .. end]) |line| {
            const want = rgbOf(line.color) orelse continue;
            if (line.part == .pattern) {
                const pat = lw.catalog.patterns[line.icon];
                ctx.judged += 1;
                var wrong: u32 = 0;
                for (pat.letters, 0..) |letter, n| {
                    if (letter != 'g') continue;
                    const x = @as(i64, line.rect.left) + @as(i64, @intCast(n % pat.width));
                    const y = @as(i64, line.rect.top) + @as(i64, @intCast(n / pat.width));
                    if (coveredBy(paints[end..], x, y)) continue;
                    const drawn = f.pic.at(x + f.ox, y + f.oy) orelse continue;
                    if (!law.shows(drawn, want)) wrong += 1;
                }
                if (wrong > 0) ctx.fail("the picture of cluster {d} at {any} is drawn otherwise at {d} of its pixels", .{ p.object.oid, line.rect, wrong });
                continue;
            }
            const drawn = modeOf(ctx.gpa, f.pic, line.rect, f.ox, f.oy, paints[end..]) orelse continue;
            ctx.judged += 1;
            if (!law.shows(drawn, want)) ctx.fail("a line of the shell of cluster {d} at {any} is drawn {x:0>6} but painted {x:0>6}", .{ p.object.oid, line.rect, drawn, want });
        }
    }
    if (ctx.judged == 0) ctx.skip();
}

fn clusterGaps(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .whole or p.object.class != .cluster or p.flags.disabled or !underConstant(p.object)) continue;
        var end = k + 1;
        while (end < paints.len and (paints[end].part == .fill or paints[end].part == .pattern) and paints[end].object == p.object) end += 1;
        const r = p.rect;
        var seen: u32 = 0;
        var wrong: u32 = 0;
        var y: i64 = r.top + 1;
        while (y < r.bottom - 1) : (y += 1) {
            var x: i64 = r.left + 1;
            while (x < r.right - 1) : (x += 1) {
                if (@min(@min(x - r.left, r.right - 1 - x), @min(y - r.top, r.bottom - 1 - y)) == cluster_inner_line) continue;
                const wired = for (paints[0..k]) |l| {
                    if (l.object.kind == .wire and l.part != .whole and x >= l.rect.left and x < l.rect.right and y >= l.rect.top and y < l.rect.bottom) break true;
                } else false;
                if (!wired or coveredBy(paints[end..], x, y) or glyphCovers(paints[k + 1 .. end], x, y)) continue;
                const drawn = f.pic.at(x + f.ox, y + f.oy) orelse continue;
                seen += 1;
                if (!law.shows(drawn, white)) wrong += 1;
            }
        }
        if (seen == 0) continue;
        ctx.judged += 1;
        if (wrong > 0) ctx.fail("cluster {d} at {any} draws {d} of the {d} pixels between and inside its lines over a wire otherwise than white", .{ p.object.oid, r, wrong, seen });
    }
    if (ctx.judged == 0) ctx.skip();
}

const cluster_inner_line = 2;

fn glyphCovers(rows: []const lw.geometry.Paint, h: i64, v: i64) bool {
    for (rows) |p| {
        if (p.part == .pattern and h >= p.rect.left and h < p.rect.right and v >= p.rect.top and v < p.rect.bottom) return true;
    }
    return false;
}

const raster_xrgb_depth = 32;

fn xnodeRasters(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .whole or p.object.class != .xnode or p.flags.disabled) continue;
        const im = p.object.as.structure.image orelse continue;
        const a = p.object.area;
        if (im.form != .raster or im.depth != raster_xrgb_depth or a.right - a.left != im.width or a.bottom - a.top != im.height) continue;
        ctx.judged += 1;
        const pixels = im.data.items();
        var wrong: u32 = 0;
        var seen: u32 = 0;
        var y: i64 = 0;
        while (y < im.height) : (y += 1) {
            var x: i64 = 0;
            while (x < im.width) : (x += 1) {
                if (coveredBy(paints[k + 1 ..], a.left + x, a.top + y)) continue;
                const drawn = f.pic.at(a.left + x + f.ox, a.top + y + f.oy) orelse continue;
                const at: usize = @intCast((y * im.width + x) * 4);
                seen += 1;
                if (drawn != std.mem.readInt(u32, pixels[at..][0..4], .big)) wrong += 1;
            }
        }
        if (wrong * 10 > seen) ctx.fail("XNode {d} at {any} is drawn otherwise than its raster at {d} of {d} pixels", .{ p.object.oid, a, wrong, seen });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: Whether `pic` holds exactly the pattern `t` at `left`, `top`: a pixel that shows `color` at each letter `g`
/// and none at each other letter or on the pixels around it.
fn exactlyAt(pic: png.Picture, left: i64, top: i64, t: lw.catalog.Pattern, color: u32) bool {
    var y: i64 = -1;
    while (y <= t.height()) : (y += 1) {
        var x: i64 = -1;
        while (x <= t.width) : (x += 1) {
            const inside = x >= 0 and y >= 0 and x < t.width and y < t.height() and t.letterAt(x, y) == 'g';
            const on = if (pic.at(left + x, top + y)) |px| law.shows(px, color) else false;
            if (on != inside) return false;
        }
    }
    return true;
}

/// DRAFT: The arrows of the rows of property and invoke nodes, and how far in from each end of a row the law looks
/// for one.
const item_arrows = [_]struct { role: lw.catalog.Pattern.Role, left: i64, right: i64 }{ .{ .role = .arrow, .left = 1, .right = 1 }, .{ .role = .invoke_arrow, .left = 2, .right = 1 } };

fn rowArrowsDrawn(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints) |p| {
        const r = p.rect;
        if (rowArrow(p)) {
            ctx.judged += 1;
            if (p.object.obj_flags.terminal_holder.coerced) continue;
            if (!exactlyAt(f.pic, @as(i64, r.left) + f.ox, @as(i64, r.top) + f.oy, lw.catalog.patterns[p.icon], rgbOf(p.color).?)) ctx.fail("the row arrow of terminal {d} of {t} at {any} is not drawn", .{ p.object.oid, p.object.as.terminal_holder.node.?.class, r });
            continue;
        }
        if (p.part != .fill or p.object.kind != .terminal_holder or r.bottom - r.top <= 1 or coercionFill(p)) continue;
        const has = for (paints) |q| {
            if (rowArrow(q) and q.object == p.object) break true;
        } else false;
        if (has) continue;
        ctx.judged += 1;
        const l = @as(i64, r.left) + f.ox;
        const rr = @as(i64, r.right) + f.ox;
        var dy: i64 = 0;
        while (dy < @as(i64, r.bottom) - r.top) : (dy += 1) {
            const t = @as(i64, r.top) + f.oy + dy;
            arrows: inline for (item_arrows) |a| {
                const painted = comptime lw.catalog.pattern(a.role);
                for ([_]u16{painted} ++ comptime otherForms(painted)) |k| {
                    const arrow = lw.catalog.patterns[k];
                    if (exactlyAt(f.pic, l + a.left, t, arrow, lw.catalog.node_border) or exactlyAt(f.pic, rr - a.right - arrow.width, t, arrow, lw.catalog.node_border)) {
                        ctx.fail("the row of terminal {d} at {any}, painted without an arrow, is drawn with one {d} rows below its top", .{ p.object.oid, r, dy });
                        break :arrows;
                    }
                }
            }
        }
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: The patterns of the other forms `catalog.forms` gives the pattern `k`.
fn otherForms(comptime k: u16) []const u16 {
    comptime var out: []const u16 = &.{};
    inline for (lw.catalog.forms) |form| {
        if (form.part == .pattern and form.icon == k) out = out ++ .{form.other};
    }
    return out;
}

/// DRAFT: The size of the box of a panel terminal not shown as an icon.
const terminal_box_width = 32;
const terminal_box_height = 16;

fn panelTerminalColors(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    for (f.paints) |p| {
        if (p.part != .whole or p.object.class != .panel_terminal) continue;
        const r = p.rect;
        if (@as(i64, r.right) - r.left != terminal_box_width or @as(i64, r.bottom) - r.top != terminal_box_height) continue;
        ctx.judged += 1;
        const top = modeOf(ctx.gpa, f.pic, .{ .top = r.top, .left = r.left, .bottom = r.top + 1, .right = r.right }, f.ox, f.oy, &.{});
        const bottom = modeOf(ctx.gpa, f.pic, .{ .top = r.bottom - 1, .left = r.left, .bottom = r.bottom, .right = r.right }, f.ox, f.oy, &.{});
        const color = rgbOf(p.color) orelse {
            ctx.fail("panel terminal {d} of a {t} at {any} is painted in no color but drawn {x:0>6}", .{ p.object.oid, typeCode(p.object), r, top orelse 0 });
            continue;
        };
        if (!law.shows(top orelse 0, color) or !law.shows(bottom orelse 0, color)) ctx.fail("panel terminal {d} of a {t} at {any} is painted {x:0>6} but its top and bottom rows drawn {x:0>6} and {x:0>6}", .{ p.object.oid, typeCode(p.object), r, color, top orelse 0, bottom orelse 0 });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: The letters of a panel terminal shown as a box that the pattern rows `rows` after its whole row compose:
/// those of its frame, each pixel of its glyph painted in `color` turning to `g` and one painted in another color
/// to `m`.
/// DRAFT: The letters of a panel terminal shown as a box as its rows compose them: a pixel of a glyph `g` in the
/// color of the terminal, else `m`, a pixel `l` of the frame a later row draws `L`, in the light tone of `light`, and a
/// pixel a fill covers `m`.
fn boxLetters(rows: []const lw.geometry.Paint, color: u32) struct { letters: [terminal_box_width * terminal_box_height]u8, light: u32 = 0 } {
    var out: @typeInfo(@TypeOf(boxLetters)).@"fn".return_type.? = .{ .letters = undefined };
    const frame = rows[0];
    @memcpy(&out.letters, lw.catalog.patterns[frame.icon].letters);
    for (rows[1..]) |glyph| {
        var y: i64 = glyph.rect.top;
        while (y < glyph.rect.bottom) : (y += 1) {
            var x: i64 = glyph.rect.left;
            while (x < glyph.rect.right) : (x += 1) {
                const at: usize = @intCast((y - frame.rect.top) * terminal_box_width + x - frame.rect.left);
                if (glyph.part == .fill) {
                    out.letters[at] = 'm';
                    continue;
                }
                switch (lw.catalog.patterns[glyph.icon].letterAt(x - glyph.origin.h, y - glyph.origin.v)) {
                    'g' => out.letters[at] = if (rgbOf(glyph.color) == color) 'g' else 'm',
                    'l' => {
                        out.letters[at] = 'L';
                        out.light = rgbOf(glyph.color) orelse 0;
                    },
                    else => {},
                }
            }
        }
    }
    return out;
}

fn terminalPictures(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .whole or p.object.class != .panel_terminal or p.flags.disabled or k + 2 >= paints.len) continue;
        if (paints[k + 1].part != .pattern or paints[k + 2].part != .pattern or paints[k + 2].object != p.object or lw.catalog.patterns[paints[k + 1].icon].letters.len != terminal_box_width * terminal_box_height) continue;
        const color = rgbOf(p.color) orelse continue;
        var end = k + 2;
        while (end < paints.len and (paints[end].part == .pattern or paints[end].part == .fill) and paints[end].object == p.object) end += 1;
        const r = paints[k + 1].rect;
        ctx.judged += 1;
        const composed = boxLetters(paints[k + 1 .. end], color);
        for (composed.letters, 0..) |letter, n| {
            const x = @as(i64, r.left) + @as(i64, @intCast(n % terminal_box_width));
            const y = @as(i64, r.top) + @as(i64, @intCast(n / terminal_box_width));
            const drawn = f.pic.at(x + f.ox, y + f.oy) orelse continue;
            if (letter == 'm' or letter == 'l') continue;
            const ink = if (letter == 'L') lw.catalog.towardWhite(composed.light, lw.catalog.pattern_light_tone) else letterInk(letter, color) orelse white;
            if (!law.shows(drawn, ink)) {
                ctx.fail("panel terminal {d} of a {t} at {any} is drawn {x:0>6} at row {d} column {d}, where its picture holds {c}", .{ p.object.oid, typeCode(p.object), r, drawn, n / terminal_box_width, n % terminal_box_width, letter });
                break;
            }
        }
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: Where the picture of a cluster lies in a cluster under a constant shown as an icon: in the tab at the
/// bottom of the icon of a type definition, else in the middle of the small box.
const icon_glyph_in_definition = [2]i64{ 13, 32 };
const icon_glyph_in_box = [2]i64{ 5, 6 };

/// DRAFT: Whether `pic` draws the picture of a cluster in `color` from `x`, `y`: every letter `g` in it, and white
/// at a letter ` ` between.
fn clusterGlyphAt(pic: png.Picture, x: i64, y: i64, color: u32) bool {
    const glyph = lw.catalog.patterns[lw.catalog.pattern(.cluster)];
    var white_seen = false;
    var dy: i64 = 0;
    while (dy < glyph.height()) : (dy += 1) {
        var dx: i64 = 0;
        while (dx < glyph.width) : (dx += 1) {
            const drawn = pic.at(x + dx, y + dy) orelse return false;
            switch (glyph.letterAt(dx, dy)) {
                'g' => if (!law.shows(drawn, color)) return false,
                else => white_seen = white_seen or drawn == white,
            }
        }
    }
    return white_seen;
}

fn clusterIcons(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    for (f.paints) |p| {
        if (p.part != .whole or p.object.class != .cluster or p.flags.disabled) continue;
        const owner = p.object.owner orelse continue;
        const defined = owner.class == .type_definition;
        const holder = if (defined) owner.owner orelse continue else owner;
        if (holder.class != .constant) continue;
        const color = f.pic.at(@divTrunc(@as(i64, p.rect.left) + p.rect.right, 2) + f.ox, @as(i64, p.rect.top) + f.oy) orelse continue;
        ctx.judged += 1;
        const at = if (defined) icon_glyph_in_definition else icon_glyph_in_box;
        const drawn = clusterGlyphAt(f.pic, @as(i64, p.rect.left) + at[0] + f.ox, @as(i64, p.rect.top) + at[1] + f.oy, color);
        const flagged = p.object.obj_flags.control.icon_view;
        if (drawn != flagged) ctx.fail("cluster {d} at {any}{s} is drawn {s} the picture of a cluster where its icon shows one, but icon_view is {}", .{ p.object.oid, p.rect, if (defined) " of a type definition" else "", if (drawn) "with" else "without", flagged });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn definesIcon(o: *const Object) bool {
    return o.class == .type_definition or o.class == .object_refnum;
}

fn constantIcons(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var inflater: internal.rsrc.zlib.Inflater = .{};
    defer inflater.deinit();
    for (paints, 0..) |p, k| {
        if (p.part != .icon or !definesIcon(p.object) or p.flags.disabled) continue;
        const t = p.object;
        const start = for (0..k) |n| {
            const q = paints[k - 1 - n];
            if (q.part == .whole and (q.object == t or q.object.owner == t)) break k - 1 - n;
        } else continue;
        var end = k + 1;
        while (end < paints.len and (paints[end].object == t or paints[end].object.owner == t)) end += 1;
        const box = paints[start].rect;
        ctx.judged += 1;
        const picture: Composed = .of(ctx.gpa, &inflater, box, Composed.transparent, paints[start + 1 .. end], .{});
        defer ctx.gpa.free(picture.pixels);
        const sq = p.rect;
        var outside: u32 = 0;
        var first: [3]i64 = .{ 0, 0, 0 };
        var differs = false;
        var y: i64 = box.top;
        while (y < box.bottom) : (y += 1) {
            var x: i64 = box.left;
            while (x < box.right) : (x += 1) {
                const drawn = f.pic.at(x + f.ox, y + f.oy) orelse continue;
                const want = picture.at(x, y).?;
                const in_square = x >= sq.left and x < sq.right and y >= sq.top and y < sq.bottom;
                if (in_square) {
                    differs = differs or (want != Composed.transparent and !law.shows(drawn, want));
                    continue;
                }
                if (want == Composed.transparent or coveredBy(paints[end..], x, y) or law.shows(drawn, want)) continue;
                if (outside == 0) first = .{ x - box.left, y - box.top, drawn };
                outside += 1;
            }
        }
        if (outside > 0) ctx.fail("{t} {d} shown as an icon at {any} is drawn otherwise than its rows compose outside the icon's square {any} at {d} pixels, first {x:0>6} at column {d} row {d}", .{ t.class, t.oid, box, sq, outside, @as(u32, @intCast(first[2])), first[0], first[1] });
        if (!differs) ctx.fail("{t} {d} shows nothing in the square {any} its icon row states", .{ t.class, t.oid, sq });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn terminalMarks(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    const marks = [_]u16{ lw.catalog.pattern(.arrow), lw.catalog.pattern(.pointed_arrow), lw.catalog.pattern(.type_definition_corner) };
    for (paints, 0..) |p, k| {
        if (p.part != .pattern or p.object.class != .panel_terminal or p.flags.disabled or std.mem.findScalar(u16, &marks, p.icon) == null) continue;
        const ink = rgbOf(p.color) orelse continue;
        const pat = lw.catalog.patterns[p.icon];
        ctx.judged += 1;
        var wrong: u32 = 0;
        var first: struct { x: i64 = 0, y: i64 = 0, drawn: u32 = 0 } = .{};
        for (pat.letters, 0..) |letter, n| {
            const color = letterInk(letter, ink) orelse continue;
            const x = @as(i64, p.rect.left) + @as(i64, @intCast(n % pat.width));
            const y = @as(i64, p.rect.top) + @as(i64, @intCast(n / pat.width));
            if (coveredBy(paints[k + 1 ..], x, y)) continue;
            const drawn = f.pic.at(x + f.ox, y + f.oy) orelse continue;
            if (law.shows(drawn, color)) continue;
            if (wrong == 0) first = .{ .x = x - p.rect.left, .y = y - p.rect.top, .drawn = drawn };
            wrong += 1;
        }
        if (wrong > 0) ctx.fail("the {?t} of panel terminal {d} at {any} is drawn otherwise at {d} of its pixels, first {x:0>6} at column {d} row {d}", .{ std.enums.fromInt(lw.catalog.Pattern.Role, p.icon), p.object.oid, p.rect, wrong, first.drawn, first.x, first.y });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn constantValues(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    for (f.paints) |p| {
        if (p.part != .text or (p.object.class != .numeric_display and p.object.class != .item_list)) continue;
        const r = p.rect;
        const background = modeOf(ctx.gpa, f.pic, r, f.ox, f.oy, &.{}) orelse continue;
        ctx.judged += 1;
        var ink: u32 = 0;
        var y: i64 = r.top;
        while (y < r.bottom) : (y += 1) {
            var x: i64 = r.left;
            while (x < r.right) : (x += 1) ink += @intFromBool((f.pic.at(x + f.ox, y + f.oy) orelse background) != background);
        }
        if (ink == 0) ctx.fail("the value of the constant whose {t} lies at {any} is not drawn there: all its pixels are {x:0>6}", .{ p.object.class, r, background });
    }
    if (ctx.judged == 0) ctx.skip();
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
    for (f.paints) |p| {
        if ((p.part != .whole and p.part != .element) or p.flags.disabled or !underConstant(p.object) or !visible(p.object)) continue;
        const color = rgbOf(p.color) orelse continue;
        const r = p.rect;
        if (r.right - r.left < 4 or r.bottom - r.top < 4) continue;
        ctx.judged += 1;
        const top = modeOf(ctx.gpa, f.pic, .{ .top = r.top, .left = r.left + 1, .bottom = r.top + 1, .right = r.right - 1 }, f.ox, f.oy, &.{});
        if (!law.shows(top orelse 0, color)) ctx.fail("{t} {d} of a {t} under a constant at {any} is painted {x:0>6} but its top row drawn {x:0>6}{s}", .{ p.object.class, p.object.oid, if (p.object.type_desc_index) |t| lw.types.resolved(t.*).code else .void, r, color, top orelse 0, if (p.part == .element) " (cell)" else "" });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn iconFills(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .whole or bordered(paints[k + 1 ..], p) or p.flags.disabled or lw.catalog.iconFill(p.object.class) == null or lw.catalog.growNode(p.object.class) != null) continue;
        const color = rgbOf(p.color) orelse continue;
        const r = p.rect;
        const drawn = modeOf(ctx.gpa, f.pic, .{ .top = r.top + 1, .left = r.left + 1, .bottom = r.bottom - 1, .right = r.right - 1 }, f.ox, f.oy, &.{}) orelse continue;
        ctx.judged += 1;
        if (!law.shows(drawn, color)) ctx.fail("the icon of {t} {d} at {any} is painted {x:0>6} but drawn {x:0>6}", .{ p.object.class, p.object.oid, r, color, drawn });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: Whether the square `r` of `pic` holds a drawing that fills it: every pixel of the ring one pixel outside it
/// is of one color, and each of its edges holds a pixel of another.
fn fillsSquare(pic: png.Picture, r: Rect, ox: i64, oy: i64) bool {
    const left = @as(i64, r.left) + ox;
    const top = @as(i64, r.top) + oy;
    const right = @as(i64, r.right) + ox;
    const bottom = @as(i64, r.bottom) + oy;
    const around = pic.at(left - 1, top - 1) orelse return false;
    var edges: [4]bool = @splat(false);
    var x = left - 1;
    while (x <= right) : (x += 1) {
        if (pic.at(x, top - 1) != around or pic.at(x, bottom) != around) return false;
        if (x < left or x >= right) continue;
        edges[0] = edges[0] or pic.at(x, top) != around;
        edges[1] = edges[1] or pic.at(x, bottom - 1) != around;
    }
    var y = top;
    while (y < bottom) : (y += 1) {
        if (pic.at(left - 1, y) != around or pic.at(right, y) != around) return false;
        edges[2] = edges[2] or pic.at(left, y) != around;
        edges[3] = edges[3] or pic.at(right - 1, y) != around;
    }
    return std.mem.allEqual(bool, &edges, true);
}

fn expressIcons(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    for (f.paints) |p| {
        if (p.part != .icon or p.object.kind != .sub_vi) continue;
        ctx.judged += 1;
        if (!fillsSquare(f.pic, p.rect, f.ox, f.oy)) ctx.fail("the icon of {t} {d} is not drawn filling {any}", .{ p.object.class, p.object.oid, p.rect });
    }
    if (ctx.judged == 0) ctx.skip();
}

const max_icon_colors = 32;

/// DRAFT: Whether a row of `later` paints a rect that holds the pixel at `h`, `v`.
fn coveredBy(later: []const lw.geometry.Paint, h: i64, v: i64) bool {
    for (later) |p| {
        const r = p.rect;
        if (h >= r.left and h < r.right and v >= r.top and v < r.bottom) return true;
    }
    return false;
}

/// DRAFT: A picture of `catalog.function_icons` decoded over white and over black, which differ where it is
/// transparent.
const IconPicture = struct {
    over_white: png.Picture,
    over_black: png.Picture,

    fn width(i: IconPicture) i64 {
        return i.over_white.width;
    }

    fn height(i: IconPicture) i64 {
        return i.over_white.height;
    }

    fn shows(i: IconPicture, x: i64, y: i64) bool {
        const w = i.over_white.at(x, y) orelse return false;
        return w == i.over_black.at(x, y).?;
    }

    fn color(i: IconPicture, x: i64, y: i64) u32 {
        return i.over_white.at(x, y).?;
    }

    /// DRAFT: Whether the pixel at `x`, `y` is opaque and lies at the picture's edge or beside a transparent pixel.
    fn outline(i: IconPicture, x: i64, y: i64) bool {
        return i.shows(x, y) and !(i.shows(x - 1, y) and i.shows(x + 1, y) and i.shows(x, y - 1) and i.shows(x, y + 1));
    }
};

/// DRAFT: The phase of a picture that the patterns of `catalog.patterns` repeated from a point the file does not
/// store share: of the offsets from the heap's origin, the one at which the pixels their rows draw are most often of
/// the color most pixels of the same pattern and letter are, a pixel of letter `g` counted only where it is `near`
/// the color of its row; zero where no row draws one.
const Phases = struct {
    at: [2]i64 = .{ 0, 0 },

    const inks = 8;
    const period = 4;

    fn of(f: Framed, paints: []const lw.geometry.Paint) Phases {
        var out: Phases = .{};
        var best: u64 = 0;
        var dy: i64 = 0;
        while (dy < period) : (dy += 1) {
            var dx: i64 = 0;
            while (dx < period) : (dx += 1) {
                var score: u64 = 0;
                for (lw.catalog.patterns, 0..) |pat, k| {
                    if (!pat.unstored_phase) continue;
                    var held: [4][inks]struct { color: u32 = 0, count: u64 = 0 } = @splat(@splat(.{}));
                    for (paints) |p| {
                        if (p.part != .pattern or p.icon != k or p.flags.disabled) continue;
                        var y: i64 = p.rect.top;
                        while (y < p.rect.bottom) : (y += 1) {
                            var x: i64 = p.rect.left;
                            while (x < p.rect.right) : (x += 1) {
                                const letter = std.mem.findScalar(u8, " #.g", pat.letterAt(x + dx - p.origin.h, y + dy - p.origin.v)).?;
                                const drawn = f.pic.at(x + f.ox, y + f.oy) orelse continue;
                                if (letter == 3) if (rgbOf(p.color)) |ink| if (!near(drawn, ink)) continue;
                                for (&held[letter]) |*h| {
                                    if (h.count != 0 and h.color != drawn) continue;
                                    h.color = drawn;
                                    h.count += 1;
                                    break;
                                }
                            }
                        }
                    }
                    for (held) |l| {
                        var most: u64 = 0;
                        for (l) |h| most = @max(most, h.count);
                        score += most;
                    }
                }
                if (score > best) {
                    best = score;
                    out.at = .{ dx, dy };
                }
            }
        }
        return out;
    }
};

/// DRAFT: The picture paint rows compose over `box` in their order: from `base`, or transparent, each fill, pattern,
/// picture and function icon, a pattern repeated from the point its row names moved by the phase of the picture where
/// its phase is not stored, a picture over what lies under its top left or white; `hole` not shown, and where
/// `edged` its edge its outline.
const Composed = struct {
    pixels: []u32,
    box: Rect,
    w: i64,
    h: i64,
    hole: Rect = .{},
    edged: bool = false,

    const transparent = 0xff000000;

    fn of(gpa: std.mem.Allocator, inflater: ?*internal.rsrc.zlib.Inflater, a: Rect, base: u32, rows: []const lw.geometry.Paint, phases: Phases) Composed {
        return compose(gpa, inflater, a, base, rows, phases, false);
    }

    /// DRAFT: The picture `of` composes, but each letter `m` and `l` in its tone of the color of its row and each
    /// picture only where it is opaque.
    fn toned(gpa: std.mem.Allocator, inflater: *internal.rsrc.zlib.Inflater, a: Rect, rows: []const lw.geometry.Paint) Composed {
        return compose(gpa, inflater, a, transparent, rows, .{}, true);
    }

    fn compose(gpa: std.mem.Allocator, inflater: ?*internal.rsrc.zlib.Inflater, a: Rect, base: u32, rows: []const lw.geometry.Paint, phases: Phases, tones: bool) Composed {
        const g: Composed = .{ .pixels = gpa.alloc(u32, @intCast(@as(i64, a.right - a.left) * (a.bottom - a.top))) catch law.oom(), .box = a, .w = a.right - a.left, .h = a.bottom - a.top };
        @memset(g.pixels, base);
        for (rows) |r| {
            const ink = r.color.stored() orelse black;
            if (r.part == .picture or r.part == .function_icon) {
                const under = g.at(r.rect.left, r.rect.top) orelse white;
                const bytes = if (r.part == .picture) lw.catalog.pictures[r.icon] else lw.catalog.function_icons[r.icon].png;
                const pic = png.picture(gpa, inflater.?, bytes.items(), if (tones or under == transparent) white else under) catch law.oom();
                defer pic.deinit(gpa);
                const dark = if (tones) png.picture(gpa, inflater.?, bytes.items(), black) catch law.oom() else pic;
                defer if (tones) dark.deinit(gpa);
                var y: i64 = 0;
                while (y < pic.height) : (y += 1) {
                    var x: i64 = 0;
                    while (x < pic.width) : (x += 1) {
                        if (pic.at(x, y).? == dark.at(x, y).?) g.set(r.rect.left + x, r.rect.top + y, pic.at(x, y).?);
                    }
                }
                continue;
            }
            var y: i64 = r.rect.top;
            while (y < r.rect.bottom) : (y += 1) {
                var x: i64 = r.rect.left;
                while (x < r.rect.right) : (x += 1) {
                    const c: u32 = switch (r.part) {
                        .fill => ink,
                        .pattern => c: {
                            const p = lw.catalog.patterns[r.icon];
                            const phase = if (p.unstored_phase) phases.at else .{ 0, 0 };
                            const letter = p.letterAt(x + phase[0] - r.origin.h, y + phase[1] - r.origin.v);
                            if (tones and letter == 'm') break :c lw.catalog.towardWhite(ink, lw.catalog.pattern_mid_tone);
                            if (tones and letter == 'l') break :c lw.catalog.towardWhite(ink, lw.catalog.pattern_light_tone);
                            break :c letterInk(letter, ink) orelse continue;
                        },
                        else => continue,
                    };
                    g.set(x, y, c);
                }
            }
        }
        return g;
    }

    fn at(g: Composed, x: i64, y: i64) ?u32 {
        const px = x - g.box.left;
        const py = y - g.box.top;
        return if (px >= 0 and py >= 0 and px < g.w and py < g.h) g.pixels[@intCast(py * g.w + px)] else null;
    }

    fn set(g: Composed, x: i64, y: i64, c: u32) void {
        const px = x - g.box.left;
        const py = y - g.box.top;
        if (px >= 0 and py >= 0 and px < g.w and py < g.h) g.pixels[@intCast(py * g.w + px)] = c;
    }

    fn width(g: Composed) i64 {
        return g.w;
    }

    fn height(g: Composed) i64 {
        return g.h;
    }

    fn shows(g: Composed, x: i64, y: i64) bool {
        if (x < 0 or y < 0 or x >= g.w or y >= g.h) return false;
        if (x >= g.hole.left and x < g.hole.right and y >= g.hole.top and y < g.hole.bottom) return false;
        return g.pixels[@intCast(y * g.w + x)] != transparent;
    }

    fn color(g: Composed, x: i64, y: i64) u32 {
        return g.pixels[@intCast(y * g.w + x)];
    }

    fn outline(g: Composed, x: i64, y: i64) bool {
        return g.edged and (x == 0 or y == 0 or x == g.w - 1 or y == g.h - 1);
    }
};

/// DRAFT: Where the border `picture` of `o` is drawn otherwise: of its pixels that no row of `later` but the frames
/// of `o` covers, those not drawn in the color most pixels of their color in the picture are drawn in; and the first.
fn mostlyMisdrawn(f: Framed, later: []const lw.geometry.Paint, o: *const Object, picture: Composed) struct { wrong: u32 = 0, x: i64 = 0, y: i64 = 0, drawn: u32 = 0, color: u32 = 0 } {
    const Count = struct { color: u32 = 0, drawn: [Phases.inks]struct { color: u32 = 0, count: u32 = 0 } = @splat(.{}) };
    var counts: [max_icon_colors]Count = undefined;
    var held: usize = 0;
    var out: @typeInfo(@TypeOf(mostlyMisdrawn)).@"fn".return_type.? = .{};
    for (0..2) |pass| {
        var y: i64 = 0;
        while (y < picture.h) : (y += 1) {
            var x: i64 = 0;
            while (x < picture.w) : (x += 1) {
                if (!picture.shows(x, y)) continue;
                const color = picture.color(x, y);
                if (coveredOutside(later, o, picture.box.left + x, picture.box.top + y)) continue;
                const drawn = f.pic.at(picture.box.left + x + f.ox, picture.box.top + y + f.oy) orelse continue;
                const c = for (counts[0..held]) |*c| {
                    if (c.color == color) break c;
                } else c: {
                    if (held == counts.len) continue;
                    counts[held] = .{ .color = color };
                    held += 1;
                    break :c &counts[held - 1];
                };
                if (pass == 0) {
                    for (&c.drawn) |*d| {
                        if (d.count != 0 and d.color != drawn) continue;
                        d.color = drawn;
                        d.count += 1;
                        break;
                    }
                    continue;
                }
                var most = c.drawn[0];
                for (c.drawn[1..]) |d| {
                    if (d.count > most.count) most = d;
                }
                if (drawn == most.color) continue;
                if (out.wrong == 0) out = .{ .x = x, .y = y, .drawn = drawn, .color = color };
                out.wrong += 1;
            }
        }
    }
    return out;
}

fn arrayIndexes(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var k: usize = 0;
    while (k < paints.len) : (k += 1) {
        const p = paints[k];
        const holder = p.object.owner orelse continue;
        if ((p.part != .fill and p.part != .pattern) or p.object.class != .numeric or holder.class != .array) continue;
        if (k > 0 and paints[k - 1].object == p.object) continue;
        var end = k + 1;
        while (end < paints.len and paints[end].object == p.object and (paints[end].part == .pattern or paints[end].part == .fill)) end += 1;
        const shown = for (paints[0..k]) |w| {
            if (w.object == holder and w.part == .whole) break !w.flags.disabled;
        } else false;
        if (!shown) continue;
        const picture: Composed = .of(ctx.gpa, null, p.object.area, Composed.transparent, paints[k..end], .{});
        defer ctx.gpa.free(picture.pixels);
        ctx.judged += 1;
        var wrong: u32 = 0;
        var first: struct { x: i64 = 0, y: i64 = 0, drawn: u32 = 0, color: u32 = 0 } = .{};
        var y: i64 = 0;
        while (y < picture.h) : (y += 1) {
            var x: i64 = 0;
            while (x < picture.w) : (x += 1) {
                if (!picture.shows(x, y)) continue;
                const hx = p.object.area.left + x;
                const hy = p.object.area.top + y;
                const over = for (paints[end..]) |l| {
                    if (l.object == p.object and l.part == .whole) continue;
                    if (hx >= l.rect.left and hx < l.rect.right and hy >= l.rect.top and hy < l.rect.bottom) break true;
                } else false;
                if (over) continue;
                const drawn = f.pic.at(hx + f.ox, hy + f.oy) orelse continue;
                if (law.shows(drawn, picture.color(x, y))) continue;
                if (wrong == 0) first = .{ .x = x, .y = y, .drawn = drawn, .color = picture.color(x, y) };
                wrong += 1;
            }
        }
        if (wrong > 0) ctx.fail("the index of array {d} at {any} is drawn otherwise at {d} of its pixels, first {x:0>6} at column {d} row {d} where it holds {x:0>6}", .{ holder.oid, p.object.area, wrong, first.drawn, first.x, first.y, first.color });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn structureBorders(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var phases: ?Phases = null;
    for (paints, 0..) |p, k| {
        const o = p.object;
        const strip = selectorStrip(paints, k);
        if ((p.part != .whole and !strip) or p.flags.disabled or (!strip and !o.kind.is(lw.tree.Structure))) continue;
        var end = k + 1;
        while (end < paints.len and paints[end].object == o and (paints[end].part == .pattern or paints[end].part == .fill)) end += 1;
        if (end == k + 1) continue;
        if (phases == null) phases = .of(f, paints);
        const box = if (strip) p.rect else o.area;
        const picture: Composed = .of(ctx.gpa, null, box, Composed.transparent, paints[if (strip) k else k + 1..end], phases.?);
        defer ctx.gpa.free(picture.pixels);
        ctx.judged += 1;
        const m = mostlyMisdrawn(f, paints[end..], o, picture);
        if (m.wrong > 0) ctx.fail("the border of {t} {d} at {any} is drawn otherwise at {d} of its pixels, first {x:0>6} at column {d} row {d} where it holds {x:0>6}", .{ o.class, o.oid, box, m.wrong, m.drawn, m.x, m.y, m.color });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: The structure whose border a terminal that draws a picture lies on, as the paint list takes it: the
/// nearest object holding it that holds diagrams or controls.
fn borderOwner(t: *const Object) ?*const Object {
    var at = t.owner;
    var hops: u32 = 0;
    while (at) |o| : (at = o.owner) {
        hops += 1;
        if (hops > terminal_hops) return null;
        switch (o.class) {
            .for_loop, .while_loop, .stacked_sequence, .case_structure, .array, .cluster, .type_definition, .root, .flat_sequence, .disable_structure, .event_structure, .timed_loop, .pane, .sequence_frame, .math_script_node, .in_place_element_structure => return o,
            else => {},
        }
    }
    return null;
}

const terminal_hops = 9;
const least_border_pixels = 8;

const BorderTerminals = struct {
    ctx: *Ctx,
    f: Framed,
    paints: []const lw.geometry.Paint,
    later: []const lw.geometry.Paint,
    owner: *const Object,
    picture: Composed,
    inks: []const [2]u32,

    fn visit(b: *const BorderTerminals, o: *const Object) void {
        internal.rsrc.heap.eachChild(o, b, visit);
        if (!o.kind.is(lw.tree.Terminal)) return;
        const t = o.as.terminal;
        if (t.term_bmps == 0 or !positive(t.term_bounds) or borderOwner(o) != b.owner) return;
        if (o.owner) |h| {
            if (h.kind == .terminal_holder and h.as.terminal_holder.dco_ref == o and h.obj_flags.terminal_holder.glyph_hidden) return;
        }
        for (t.terminals.items()) |h| {
            if (h.kind == .terminal_holder and h.as.terminal_holder.dco_ref == o and h.obj_flags.terminal_holder.glyph_hidden) return;
        }
        var painted = false;
        for (b.paints) |p| {
            if (p.object == o and p.flags.glyph) painted = true;
            if (p.object.kind == .terminal_holder and p.flags.wire_terminal and std.meta.eql(p.rect, t.area)) return;
        }
        const a = b.owner.area;
        var seen: u32 = 0;
        var agree: u32 = 0;
        var y: i64 = t.area.top;
        while (y < t.area.bottom) : (y += 1) {
            var x: i64 = t.area.left;
            while (x < t.area.right) : (x += 1) {
                if (!b.picture.shows(x - a.left, y - a.top)) continue;
                if (coveredOutside(b.later, b.owner, x, y)) continue;
                const drawn = b.f.pic.at(x + b.f.ox, y + b.f.oy) orelse continue;
                const color = b.picture.color(x - a.left, y - a.top);
                seen += 1;
                const ink = for (b.inks) |i| {
                    if (i[0] == color) break i[1];
                } else color;
                if (law.shows(drawn, ink)) agree += 1;
            }
        }
        if (seen < least_border_pixels) return;
        b.ctx.judged += 1;
        const shows = agree * 2 >= seen;
        if (shows == painted) b.ctx.fail("the picture of {t} {d} on {t} {d} at {any} is {s} but {d} of {d} pixels of the border beneath it are drawn", .{ o.class, o.oid, b.owner.class, b.owner.oid, t.area, if (painted) "painted" else "not painted", agree, seen });
    }
};

/// DRAFT: The color the most pixels of each color of `picture` are drawn in, of those that no row of `later` but
/// the frames of `o` covers.
fn inkMap(gpa: std.mem.Allocator, f: Framed, later: []const lw.geometry.Paint, o: *const Object, picture: Composed) [][2]u32 {
    var counts: std.ArrayList(struct { color: u32, drawn: u32, count: u32 }) = .empty;
    defer counts.deinit(gpa);
    var y: i64 = 0;
    while (y < picture.h) : (y += 1) {
        var x: i64 = 0;
        while (x < picture.w) : (x += 1) {
            if (!picture.shows(x, y)) continue;
            if (coveredOutside(later, o, o.area.left + x, o.area.top + y)) continue;
            const drawn = f.pic.at(o.area.left + x + f.ox, o.area.top + y + f.oy) orelse continue;
            const color = picture.color(x, y);
            for (counts.items) |*c| {
                if (c.color == color and c.drawn == drawn) {
                    c.count += 1;
                    break;
                }
            } else counts.append(gpa, .{ .color = color, .drawn = drawn, .count = 1 }) catch law.oom();
        }
    }
    var out: std.ArrayList([2]u32) = .empty;
    for (counts.items) |c| {
        const best = for (out.items) |*o2| {
            if (o2[0] == c.color) break o2;
        } else null;
        if (best == null) {
            var most = c;
            for (counts.items) |d| {
                if (d.color == c.color and d.count > most.count) most = d;
            }
            out.append(gpa, .{ c.color, most.drawn }) catch law.oom();
        }
    }
    return out.toOwnedSlice(gpa) catch law.oom();
}

fn borderTerminalPictures(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var phases: ?Phases = null;
    for (paints, 0..) |p, k| {
        const o = p.object;
        if (p.part != .whole or p.flags.disabled or !o.kind.is(lw.tree.Structure)) continue;
        var end = k + 1;
        while (end < paints.len and paints[end].object == o and (paints[end].part == .pattern or paints[end].part == .fill)) end += 1;
        if (end == k + 1) continue;
        if (phases == null) phases = .of(f, paints);
        const picture: Composed = .of(ctx.gpa, null, o.area, Composed.transparent, paints[k + 1 .. end], phases.?);
        defer ctx.gpa.free(picture.pixels);
        const later = paints[end..];
        var glyphless: std.ArrayList(lw.geometry.Paint) = .empty;
        defer glyphless.deinit(ctx.gpa);
        for (later) |l| {
            if (!l.flags.glyph) glyphless.append(ctx.gpa, l) catch law.oom();
        }
        const inks = inkMap(ctx.gpa, f, glyphless.items, o, picture);
        defer ctx.gpa.free(inks);
        const b: BorderTerminals = .{ .ctx = ctx, .f = f, .paints = paints, .later = glyphless.items, .owner = o, .picture = picture, .inks = inks };
        b.visit(o);
    }
    if (ctx.judged == 0) ctx.skip();
}

fn stripGlyphs(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    placedPictures(ctx, bytes, parsed, struct {
        fn of(o: *const Object) bool {
            return o.kind == .property_node or o.kind == .invoke_node or o.class == .call_library;
        }
    }.of);
}

fn byNamePictures(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    placedPictures(ctx, bytes, parsed, struct {
        fn of(o: *const Object) bool {
            return o.class == .bundle_by_name;
        }
    }.of);
}

/// DRAFT: Judges each pattern row outside a disabled frame of an object `judged` holds for: every pixel of its
/// letters that no later row covers is drawn in the color of its letter.
fn placedPictures(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc, judged: fn (*const Object) bool) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        const o = p.object;
        if (p.part != .pattern or p.flags.disabled or !judged(o)) continue;
        const ink = rgbOf(p.color) orelse continue;
        const pat = lw.catalog.patterns[p.icon];
        ctx.judged += 1;
        var wrong: u32 = 0;
        var first: struct { x: i64 = 0, y: i64 = 0, drawn: u32 = 0 } = .{};
        for (pat.letters, 0..) |letter, n| {
            const color = letterInk(letter, ink) orelse continue;
            const x = @as(i64, p.rect.left) + @as(i64, @intCast(n % pat.width));
            const y = @as(i64, p.rect.top) + @as(i64, @intCast(n / pat.width));
            if (x >= p.rect.right or coveredBy(paints[k + 1 ..], x, y)) continue;
            const drawn = f.pic.at(x + f.ox, y + f.oy) orelse continue;
            if (law.shows(drawn, color)) continue;
            if (wrong == 0) first = .{ .x = x - p.rect.left, .y = y - p.rect.top, .drawn = drawn };
            wrong += 1;
        }
        if (wrong > 0) ctx.fail("the {?t} picture of {t} {d} at {any} is drawn otherwise at {d} of its pixels, first {x:0>6} at column {d} row {d}", .{ std.enums.fromInt(lw.catalog.Pattern.Role, p.icon), o.class, o.oid, p.rect, wrong, first.drawn, first.x, first.y });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: Whether a row of `later` other than the whole row of a frame or structure `o` holds covers heap point
/// `h`, `v`.
fn coveredOutside(later: []const lw.geometry.Paint, o: *const Object, h: i64, v: i64) bool {
    for (later) |p| {
        if (p.part == .whole and p.object.owner != null and (p.object.owner == o or p.object.owner.?.owner == o) and p.object.kind.is(lw.tree.Structure)) continue;
        const r = p.rect;
        if (h >= r.left and h < r.right and v >= r.top and v < r.bottom) return true;
    }
    return false;
}

fn glyphNodes(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    var inflater: internal.rsrc.zlib.Inflater = .{};
    defer inflater.deinit();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .whole or p.flags.disabled or (p.object.kind != .variable and p.object.kind != .vi_server_reference)) continue;
        var end = k + 1;
        const holder = p.object.as.node.terminals.items()[0];
        while (end < paints.len and (paints[end].object == p.object or paints[end].object == holder) and (paints[end].part == .fill or paints[end].part == .picture or paints[end].part == .pattern)) end += 1;
        if (end == k + 1) continue;
        const a = p.object.area;
        if (end == paints.len or paints[end].part != .text) continue;
        const name: Rect = .{ .top = paints[end].rect.top - a.top, .left = paints[end].rect.left - a.left, .bottom = paints[end].rect.bottom - a.top, .right = paints[end].rect.right - a.left };
        var picture: Composed = .of(ctx.gpa, &inflater, a, p.color.stored() orelse black, paints[k + 1 .. end], .{});
        picture.hole = name;
        picture.edged = true;
        defer ctx.gpa.free(picture.pixels);
        ctx.judged += 1;
        const m = misdrawn(f, paints[end..], null, a.left, a.top, picture);
        if (m.wrong > 0) ctx.fail("{t} {d} at {any} is drawn otherwise at {d} of its pixels, first {x:0>6} at column {d} row {d} where it holds {x:0>6}", .{ p.object.class, p.object.oid, a, m.wrong, m.drawn, m.x, m.y, m.color });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: The side of the square a panel terminal shown as the icon of its control is drawn in.
const icon_terminal_side = 38;

fn iconTerminals(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    var inflater: internal.rsrc.zlib.Inflater = .{};
    defer inflater.deinit();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .whole or p.flags.disabled or !(p.object.class == .icon_constant or p.object.class == .panel_terminal and p.object.obj_flags.terminal_holder.view_as_icon)) continue;
        var end = k + 1;
        while (end < paints.len and paints[end].object == p.object and (paints[end].part == .picture or paints[end].part == .pattern or paints[end].part == .fill)) end += 1;
        if (end == k + 1) continue;
        const a = p.object.area;
        var picture: Composed = .of(ctx.gpa, &inflater, .{ .top = a.top, .left = a.left, .bottom = a.top + icon_terminal_side, .right = a.left + icon_terminal_side }, Composed.transparent, paints[k + 1 .. end], .{});
        defer ctx.gpa.free(picture.pixels);
        picture.edged = true;
        ctx.judged += 1;
        const m = misdrawn(f, paints[end..], null, p.object.area.left, p.object.area.top, picture);
        if (m.wrong > 0) ctx.fail("{t} {d} of {t} at {any} is drawn otherwise at {d} of its pixels, first {x:0>6} at column {d} row {d} where it holds {x:0>6}", .{ p.object.class, p.object.oid, if (p.object.class == .panel_terminal) controlClass(p.object) else p.object.class, p.object.area, m.wrong, m.drawn, m.x, m.y, m.color });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn constantBoxes(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .whole or p.flags.disabled or p.object.kind != .control or p.object.class == .cluster or p.object.class == .icon_constant or !underConstant(p.object)) continue;
        var end = k + 1;
        while (end < paints.len and paints[end].object == p.object and (paints[end].part == .fill or paints[end].part == .pattern)) end += 1;
        if (end == k + 1) continue;
        const picture: Composed = .of(ctx.gpa, null, p.object.area, Composed.transparent, paints[k + 1 .. end], .{});
        defer ctx.gpa.free(picture.pixels);
        ctx.judged += 1;
        const m = misdrawn(f, paints[end..], null, p.object.area.left, p.object.area.top, picture);
        if (m.wrong > 0) ctx.fail("{t} {d} under a constant at {any} is drawn otherwise at {d} of its pixels, first {x:0>6} at column {d} row {d} where it holds {x:0>6}", .{ p.object.class, p.object.oid, p.object.area, m.wrong, m.drawn, m.x, m.y, m.color });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn controlClass(o: *const Object) Object.Class {
    const d = o.as.terminal_holder.dco_ref orelse return .dco;
    if (d.kind != .dco) return d.class;
    return if (d.as.dco.ddo_ref) |c| c.class else .dco;
}

/// DRAFT: Where a picture is drawn otherwise than at the top left `left`, `top` of the heap: of its opaque pixels
/// that no row of `later` covers, those not drawn in the one color that each color of the picture, its outline
/// apart from the rest, is drawn in where it first is; and the first of them.
fn misdrawn(f: Framed, later: []const lw.geometry.Paint, owner: ?*const Object, left: i64, top: i64, picture: anytype) struct { wrong: u32 = 0, x: i64 = 0, y: i64 = 0, drawn: u32 = 0, color: u32 = 0 } {
    var inks: [max_icon_colors]struct { color: u32, outline: bool, drawn: u32 } = undefined;
    var held: usize = 0;
    var out: @typeInfo(@TypeOf(misdrawn)).@"fn".return_type.? = .{};
    var y: i64 = 0;
    while (y < picture.height()) : (y += 1) {
        var x: i64 = 0;
        while (x < picture.width()) : (x += 1) {
            if (!picture.shows(x, y)) continue;
            const color = picture.color(x, y);
            const outline = picture.outline(x, y);
            if (if (owner) |o| coveredOutside(later, o, left + x, top + y) else coveredBy(later, left + x, top + y)) continue;
            const drawn = f.pic.at(left + x + f.ox, top + y + f.oy) orelse continue;
            const ink = for (inks[0..held]) |i| {
                if (i.color == color and i.outline == outline) break i.drawn;
            } else ink: {
                if (held == inks.len) break :ink color;
                inks[held] = .{ .color = color, .outline = outline, .drawn = drawn };
                held += 1;
                break :ink drawn;
            };
            if (drawn == ink) continue;
            if (out.wrong == 0) out = .{ .x = x, .y = y, .drawn = drawn, .color = color };
            out.wrong += 1;
        }
    }
    return out;
}

fn functionIcons(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    var inflater: internal.rsrc.zlib.Inflater = .{};
    defer inflater.deinit();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if ((p.part != .function_icon and (p.part != .picture or p.object.kind != .primitive)) or p.flags.disabled) continue;
        const file = (if (p.part == .function_icon) lw.catalog.function_icons[p.icon].png else lw.catalog.pictures[p.icon]).items();
        const icon: IconPicture = .{ .over_white = png.picture(ctx.gpa, &inflater, file, white) catch law.oom(), .over_black = png.picture(ctx.gpa, &inflater, file, black) catch law.oom() };
        defer icon.over_white.deinit(ctx.gpa);
        defer icon.over_black.deinit(ctx.gpa);
        ctx.judged += 1;
        const m = misdrawn(f, paints[k + 1 ..], null, p.rect.left, p.rect.top, icon);
        if (m.wrong > 0) ctx.fail("the icon of {t} {d} of function {d} at {any} is drawn otherwise at {d} of its pixels, first {x:0>6} at column {d} row {d} where it holds {x:0>6}", .{ p.object.class, p.object.oid, p.object.as.primitive.prim_res_id, p.rect, m.wrong, m.drawn, m.x, m.y, m.color });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn grownIcons(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .whole or p.flags.disabled or lw.catalog.growNode(p.object.class) == null) continue;
        var end = k + 1;
        while (end < paints.len and paints[end].object == p.object and (paints[end].part == .fill or paints[end].part == .pattern)) end += 1;
        var picture: Composed = .of(ctx.gpa, null, p.object.area, p.color.stored() orelse black, paints[k + 1 .. end], .{});
        picture.edged = true;
        defer ctx.gpa.free(picture.pixels);
        ctx.judged += 1;
        const m = misdrawn(f, paints[end..], null, p.object.area.left, p.object.area.top, picture);
        if (m.wrong > 0) ctx.fail("{t} {d} at {any} is drawn otherwise at {d} of its pixels, first {x:0>6} at column {d} row {d} where it holds {x:0>6}", .{ p.object.class, p.object.oid, p.object.area, m.wrong, m.drawn, m.x, m.y, m.color });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn typeCode(o: *const Object) lw.catalog.TypeCode {
    const d = o.as.terminal_holder.dco_ref orelse return .void;
    const t = d.type_desc_index orelse return .void;
    return lw.types.resolved(t.*).code;
}

const ink_most = 0x60;

fn textInk(c: u32) bool {
    return @min(c >> 16 & 0xff, @min(c >> 8 & 0xff, c & 0xff)) < ink_most;
}

fn iconLabels(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints) |p| {
        if (p.part != .text or p.object.class != .text_label or p.flags.disabled) continue;
        const stored = p.object.area;
        const owner = p.object.owner orelse continue;
        const icon = for (paints) |q| {
            if (q.object == owner and q.part == .function_icon) break q.rect;
        } else continue;
        if (icon.left == owner.area.left and icon.top == owner.area.top) continue;
        const moved: Rect = .{ .top = stored.top + icon.top - owner.area.top, .left = stored.left + icon.left - owner.area.left, .bottom = stored.bottom + icon.top - owner.area.top, .right = stored.right + icon.left - owner.area.left };
        var inside: u32 = 0;
        var outside: u32 = 0;
        var y: i64 = @max(@min(stored.top, moved.top), f.box.top);
        while (y < @min(@max(stored.bottom, moved.bottom), f.box.bottom)) : (y += 1) {
            var x: i64 = @max(@min(stored.left, moved.left), f.box.left);
            pixels: while (x < @min(@max(stored.right, moved.right), f.box.right)) : (x += 1) {
                for (paints) |q| {
                    if (q.object == p.object) continue;
                    if (x >= q.rect.left and x < q.rect.right and y >= q.rect.top and y < q.rect.bottom) continue :pixels;
                }
                const c = f.pic.at(x + f.ox, y + f.oy) orelse continue;
                if (!textInk(c)) continue;
                if (x >= p.rect.left and x < p.rect.right and y >= p.rect.top and y < p.rect.bottom) inside += 1 else outside += 1;
            }
        }
        if (inside + outside == 0) continue;
        ctx.judged += 1;
        if (outside > 0) ctx.fail("the label {d} of {t} {d} painted at {any} for its area {any} is drawn with {d} dark pixels outside that rect and {d} inside", .{ p.object.oid, owner.class, owner.oid, p.rect, stored, outside, inside });
    }
    if (ctx.judged == 0) ctx.skip();
}

/// DRAFT: How many pixels of a fill drawn in another color and covered by no later row make it a fill the picture
/// draws text in.
const inked_least = 6;

fn rowTextsStated(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .fill or (p.object.kind != .terminal_holder and p.object.class != .call_library) or p.flags.disabled) continue;
        const color = rgbOf(p.color) orelse continue;
        const r = p.rect;
        var inked: u32 = 0;
        var inside: u32 = 0;
        var y: i64 = r.top + 1;
        while (y < r.bottom - 1) : (y += 1) {
            var x: i64 = r.left + 1;
            pixels: while (x < r.right - 1) : (x += 1) {
                const px = f.pic.at(x + f.ox, y + f.oy) orelse continue;
                inside += 1;
                if (law.shows(px, color)) continue;
                for (paints[k + 1 ..]) |q| {
                    if (q.part != .text and q.part != .whole and x >= q.rect.left and x < q.rect.right and y >= q.rect.top and y < q.rect.bottom) continue :pixels;
                }
                inked += 1;
            }
        }
        if (inked < inked_least or 2 * inked >= inside) continue;
        ctx.judged += 1;
        const stated = for (paints) |q| {
            if (q.part == .text and q.rect.left < r.right and q.rect.right > r.left and q.rect.top < r.bottom and q.rect.bottom > r.top) break true;
        } else false;
        if (!stated) ctx.fail("the picture draws {d} pixels in the fill of terminal {d} at {any} that no text row states", .{ inked, p.object.oid, r });
    }
    if (ctx.judged == 0) ctx.skip();
}

fn refnumGrounds(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        const o = p.object;
        if (p.part != .fill or p.flags.disabled or o.class != .refnum or !underConstant(o)) continue;
        const t = lw.types.resolved(internal.rsrc.heap.typeOf(o) orelse continue);
        if (t.code.shape() != .refnum or t.as.refnum.kind != .lv_object_control) continue;
        const color = rgbOf(p.color) orelse continue;
        if (p.rect.right - p.rect.left < 4 or p.rect.bottom - p.rect.top < 4 or color == rgbOf(paints[k - 1].color)) continue;
        const drawn = modeOf(ctx.gpa, f.pic, p.rect, f.ox, f.oy, paints[k + 1 ..]) orelse continue;
        ctx.judged += 1;
        if (!law.shows(drawn, color)) ctx.fail("the inside of refnum {d} under a constant at {any} is drawn {x:0>6} but painted {x:0>6}", .{ o.oid, p.rect, drawn, color });
    }
    if (ctx.judged == 0) ctx.skip();
}

pub const laws = [_]law.Spec{
    .{ .name = "snippet_terminal_marks", .statement = "in a snippet whose picture frames its content, the arrow over the box of a panel terminal outside a disabled frame and the corner of a type definition over the box of one whose control is a type definition are drawn as the paint list places them, in the form the picture shows: every pixel of their letters that no later row covers, in the color of the row or another known way of it", .check = .{ .file = terminalMarks }, .expect = .{ .documents = 2, .violations = 4, .reason = "arrows a few pictures draw in a tinted black, the cause not established" } },
    .{ .name = "snippet_constant_icons", .statement = "in a snippet whose picture frames its content, each constant of a type definition or of a LabVIEW class outside a disabled frame whose paint list draws the icon of the file its link names is drawn as its rows compose everywhere in its box outside the square of its icon row that no later row covers, and the picture draws something else inside that square", .check = .{ .file = constantIcons }, .expect = .{ .documents = 3, .violations = 3, .reason = "two constants whose pictures draw them in a paler set of colors throughout, and the tip of an attachment arrow drawn over a corner" } },
    .{ .name = "snippet_cluster_icons", .statement = "in a snippet whose picture frames its content, a cluster under a constant, directly or through a type definition, outside a disabled frame, shows the picture of a cluster in the color of the middle of its top edge where its icon places it, in the tab at the bottom of the icon of a type definition or in the middle of the small box of another, exactly where its obj_flags hold `icon_view`", .check = .{ .file = clusterIcons } },
    .{ .name = "snippet_tunnel_conditions", .statement = "in a snippet whose picture frames its content, the box of the terminal that decides whether a loop tunnel outside a disabled frame takes an iteration's value is drawn as its rows of the paint list compose, the tunnel's box drawn on below it over the terminal's area and the question mark of `tunnel_condition`, each color of the picture in one color throughout, its outline apart from the rest: every pixel that no later row covers", .check = .{ .file = tunnelConditions }, .expect = .{ .documents = 1, .violations = 1, .reason = "a box whose lower corners the picture draws black where its border is otherwise the olive gray, the cause not established" } },
    .{ .name = "snippet_attachment_arrows", .statement = "in a snippet whose picture frames its content, each attachment arrow the paint list paints is drawn within the outline `catalog.attachment_arrow` gives it between the two pixels the row states: of the pixels up to 2 outside its outline that nothing else covers and no wire crosses, each the outline covers wholly is a gray darker than half, and none it does not cover at all is a gray darker than white other than those of the grid", .check = .{ .file = attachmentArrows }, .expect = .{ .documents = 79, .violations = 187, .reason = "renders that smooth arrows past the outline, a faint pixel or more beside it or past its ends, the exact outline and ends LabVIEW draws not established; and a few arrows whose wholly covered pixels the picture draws lighter, over other drawing or where the stated ends lie off the picture's" } },
    .{ .name = "snippet_icon_labels", .statement = "in a snippet whose picture frames its content, the label of a node drawn as a function icon that does not lie at the top left of the node's area is drawn in the rect of its text row: of the pixels of the label's area and of that area moved as far as the icon lies from the top left of the node's area that no row of another object covers, none outside the rect is dark", .check = .{ .file = iconLabels } },
    .{ .name = "snippet_constant_values", .statement = "in a snippet whose picture frames its content, the value of each numeric or ring constant is drawn in the rect of the text row the paint list gives it, that of the item list of its control where it has one, else of its numeric display, the value of each further cell of an array under a constant in that rect of its element moved to the cell, the item a polymorphic selector chooses in the rect of its item list, and the index an array under a constant shows first in the rect of the display of its index: the rect holds a pixel other than its most common color", .check = .{ .file = constantValues }, .expect = .{ .documents = 3, .violations = 4, .reason = "the numeric display of a constant is drawn all white, the cause not established; and indexes of arrays LabVIEW does not draw" } },
    .{ .name = "snippet_terminal_pictures", .statement = "in a snippet whose picture frames its content, each panel terminal outside a disabled frame drawn as a box 32 pixels wide and 16 tall that the paint list paints with a frame and a glyph is drawn as they compose, the frame of `catalog.terminal_frames` for its direction and the dimensions of its array and the glyph of `catalog.terminal_glyphs` for its type or that of its elements, that of a tag for a refnum of a VISA or IVI resource, in the color the paint list paints it in or another known way of it: every pixel of its letters `g`, `#` and `.`, and of the letters `l` of the frame a later row of it draws, in the light tone of that row's color; the other pixels of `m` and `l` aside", .check = .{ .file = terminalPictures }, .expect = .{ .documents = 64, .violations = 146, .reason = "arrays draw the bracket at their right otherwise; terminals are drawn in the colors of another set; graphs of two dimensions draw their glyph otherwise; and pixels a wire or a coercion dot covers" } },
    .{ .name = "snippet_function_icons", .statement = "in a snippet whose picture frames its content, each node outside a disabled frame that the paint list paints as a function icon is drawn as the picture `catalog.function_icons` holds at the row it names, or the other form `catalog.forms` gives it where the picture shows that, at the top left of its rect, each color of the picture in one color throughout: every opaque pixel of the picture that no later row of the paint list covers, its outline apart from the rest", .check = .{ .file = functionIcons }, .expect = .{ .documents = 148, .violations = 340, .reason = "renders that smooth the edges of icons or draw parts of them in other colors" } },
    .{ .name = "snippet_grown_icons", .statement = "in a snippet whose picture frames its content, each node that grows outside a disabled frame is drawn as the picture its rows of the paint list compose, its fill, the letters of each piece of `catalog.grow_pieces`, in the form the picture shows, and each type glyph of `catalog.type_glyphs` in the color of its row, then the sides of its border, each color of the picture in one color throughout: every pixel of its area that no later row of the paint list covers, its outline apart from the rest", .check = .{ .file = grownIcons }, .expect = .{ .documents = 17, .violations = 21, .reason = "renders that draw the border, the corners, the lines or a type glyph of a node in the colors of another set, or smooth them; renders of a later version that draw the piece of a subarray without its lowest rows; an output of more than one dimension in a group of an Index Array node, for which the table holds no piece; and snippets whose picture draws a node away from where it is stored or a wire across it" } },
    .{ .name = "snippet_decorations", .statement = "in a snippet whose picture frames its content, each decoration LabVIEW draws with one of its own images is drawn as the fills the paint list gives it compose, in the look `catalog.decorations` gives that image: every pixel of each fill that no later row of another object covers is its color", .check = .{ .file = decorationsDrawn }, .expect = .{ .documents = 2, .violations = 5, .reason = "in one picture the middle ring of a box is drawn in another gray than the background it stores, and in another a few pixels of the outer ring are drawn otherwise, the causes not established" } },
    .{ .name = "snippet_constant_boxes", .statement = "in a snippet whose picture frames its content, each control under a constant outside a disabled frame other than an icon constant that the paint list draws with fills and patterns after its whole row, a Boolean control as the pattern of its value in its control part and another as a ring in its color 2 pixels wide inward from its largest chrome part inside its area, or else its area, white inside, with the bar of a string, the glyph of a path or an I/O name, the frame of the display of a ring that shows one and the marker of a numeric in hexadecimal or binary, is drawn as they compose, each color in one color throughout, which is that color but where LabVIEW draws in the colors of another set: every pixel they draw that no later row covers", .check = .{ .file = constantBoxes }, .expect = .{ .documents = 97, .violations = 140, .reason = "controls of another style, a path whose glyph is drawn a row higher in another color and Boolean buttons with letters, and an I/O name in a taller box whose glyph lies elsewhere; the pictures of refnums other than those of VI Server classes, variants, waveforms and pictures, which the catalog does not hold; scroll bars of arrays; the corner of a type definition some pictures leave out; colors of another set; and pixels a wire covers" } },
    .{ .name = "snippet_icon_terminals", .statement = "in a snippet whose picture frames its content, each panel terminal outside a disabled frame shown as the icon of its control, and each icon constant, is drawn as the picture its rows of the paint list compose, the picture `catalog.control_icons` holds for its control, its direction and the rsrc_id of its annex, of an icon constant, in the middle of its chrome part, a frame in the foreground color of that part around a box in its background color and the letters `catalog.icon_constants` gives for that image, the letters of `catalog.terminal_frames` for its direction and the picture of its type, each color of the picture in one color throughout: every pixel the picture draws that no later row of the paint list covers, its outline apart from the rest", .check = .{ .file = iconTerminals }, .expect = .{ .documents = 23, .violations = 40, .reason = "renders that smooth the corners and edges of terminals or draw them in the colors of another set; types and refnums for which the table gives no glyph; and wires across a terminal or an icon constant; and a coercion dot on a panel terminal shown as an icon, which the picture draws elsewhere on it" } },
    .{ .name = "snippet_glyph_nodes", .statement = "in a snippet whose picture frames its content, each local, global or shared variable and VI Server Reference outside a disabled frame for whose class, scope and direction `catalog.glyph_nodes` gives a row and whose name the paint list paints is drawn as the picture its rows of the paint list compose, its border in the color of its whole row, its fills, the glyph of the row, its patterns and its arrow, each color of the picture in one color throughout: every pixel of its area outside the rect of its name that no later row of the paint list covers, its outline apart from the rest", .check = .{ .file = glyphNodes }, .expect = .{ .documents = 4, .violations = 4, .reason = "borders a few pixels of which are drawn in another shade or covered by a broken wire's cross" } },
    .{ .name = "snippet_structure_borders", .statement = "in a snippet whose picture frames its content, the border of each structure outside a disabled frame that the paint list draws as rows, and the strip of each selector label, is drawn as its patterns and fills compose it, each pattern repeated from the point its row names, or where `catalog.patterns` says its phase is not stored from the heap's origin moved by the one phase of the picture that agrees best for all such patterns, each color of the border in one color throughout: every pixel the border draws that no later row of the paint list but the frames of the structure covers", .check = .{ .file = structureBorders }, .expect = .{ .documents = 49, .violations = 81, .reason = "pictures of border terminals no row paints, the conditional terminal of a For Loop; renders that smooth lines or draw them a step lighter; renders in the colors of another set; the selector of a stacked sequence, which no row paints; strips whose pagers some renders draw a row higher or in gray; and borders a wire or node is drawn across" } },
    .{ .name = "snippet_border_terminal_pictures", .statement = "in a snippet whose picture frames its content, each terminal outside a disabled frame that draws a picture, that no flag hides and no wire terminal covers, on the border of a structure the paint list draws as rows, is painted as its picture exactly where the picture covers the border: where the paint list paints the picture, fewer than half the pixels of the border beneath it that no other later row covers are drawn as the border, and where it does not, half or more are", .check = .{ .file = borderTerminalPictures } },
    .{ .name = "snippet_array_indexes", .statement = "in a snippet whose picture frames its content, the index of each array under a constant outside a disabled frame is drawn as its fills and patterns compose it, the lines at the edges of its control and of the frame of its display and the buttons of its increment and decrement parts, in the color of the array: every pixel they draw that no later row other than the index's own covers", .check = .{ .file = arrayIndexes }, .expect = .{ .documents = 10, .violations = 15, .reason = "indexes LabVIEW does not draw, nearly all of whose flags hold bits 2 and 3, which are not decoded; one drawn a pixel shorter; indexes drawn in a color a step or a shade from that of the array, as the colors of the picture's capture; and one whose left edge is drawn white near its bottom, the cause not established" } },
    .{ .name = "snippet_strip_glyphs", .statement = "in a snippet whose picture frames its content, the strip of each property or invoke node or call of a shared library outside a disabled frame draws the picture of `catalog.patterns` for each terminal of its reference, a refnum or a tag, or its error cluster that neither hides the picture of its part nor sets `unknown_27`, in that terminal's area, and where it is linked to no control for the node's kind, in the color of the node's border or another known way of it, where the paint list places them: every pixel of their letters that no later row of the paint list covers", .check = .{ .file = stripGlyphs }, .expect = .{ .documents = 5, .violations = 16, .reason = "renders in the colors of another set; a call of a shared library of LabVIEW 2012, which draws another picture of its kind; and a node drawn gray for a cause not established" } },
    .{ .name = "snippet_by_name_pictures", .statement = "in a snippet whose picture frames its content, each Bundle or Unbundle By Name node outside a disabled frame draws the arrow of its cluster, or the picture of `catalog.patterns` for its analog waveform, digital waveform or digital data, centered in its cell and in the strip above its rows, where the paint list places them: every pixel of their letters that no later row of the paint list covers, in its color or another known way of it", .check = .{ .file = byNamePictures } },
    .{ .name = "snippet_express_icons", .statement = "in a snippet whose picture frames its content, the icon of each call of an Express VI drawn expanded fills the square the paint list gives it: every pixel of the ring one pixel outside the square is of one color, and each edge of the square holds a pixel of another", .check = .{ .file = expressIcons } },
    .{ .name = "snippet_icon_fills", .statement = "in a snippet whose picture frames its content, the icon of each node outside a disabled frame that does not grow that the paint list paints in the color `catalog.icon_fills` gives for its class is filled in that color: most pixels of its rectangle inside its outer ring", .check = .{ .file = iconFills } },
    .{ .name = "snippet_panel_terminal_colors", .statement = "in a snippet whose picture frames its content, the border of each panel terminal drawn as a box 32 pixels wide and 16 tall is drawn in the color the paint list paints it in or another known way of it: most pixels of its top row and of its bottom row", .check = .{ .file = panelTerminalColors }, .expect = .{ .documents = 36, .violations = 95, .reason = "snippets of the third frame and some others draw in the colors of another set; and terminals whose top row something else covers" } },
    .{ .name = "snippet_constant_colors", .statement = "in a snippet whose picture frames its content, each object under a constant that the paint list paints in a color, that `catalog.type_colors` gives for a constant of its type, or for a terminal of the array's where it is an array or an array holds it, of the array's constant where it is that array's element, taken 6 tenths of the way to white in the element of an array whose cell holds no element of the constant's value, and each further cell of an array under a constant, in the color the paint list gives it, 4 pixels or more wide and tall and outside the frame a disable structure shows disabled, is drawn in that color or another known way of it: most pixels of its top row but its corners", .check = .{ .file = constantColors }, .expect = .{ .documents = 60, .violations = 106, .reason = "constants drawn in the colors of another set; constants with a white top row; a waveform constant of another style; cells taken toward white drawn one step darker in a channel, or drawn taken toward white where they are painted in their color; object refnums, and a few constants of other colors, for a cause not established" } },
    .{ .name = "snippet_xnode_rasters", .statement = "in a snippet whose picture frames its content, each XNode outside a disabled frame drawn with an image that is a raster of depth 32 the size of its bounds is drawn as the raster, each pixel four bytes, a zero byte then its red, green and blue: at least 90 percent of the pixels no later row of the paint list covers", .check = .{ .file = xnodeRasters } },
    .{ .name = "snippet_text_node_code", .statement = "in a snippet whose picture frames its content, the code of each formula or script node outside a disabled frame is drawn in the bounds it stores, inset from the node's area: every pixel inside the black line of its border other than in its code's background color, away from its terminals and its label, lies in them, and some does", .check = .{ .file = textNodeCode }, .expect = .{ .documents = 1, .violations = 1, .reason = "the title a MATLAB script node draws over the middle of its top edge, which no stored field gives and the paint list does not paint" } },
    .{ .name = "snippet_browse_buttons", .statement = "in a snippet whose picture frames its content, the arrow part of each I/O name outside a disabled frame whose box the picture draws beside the part, its right edge in another color than the inside, is drawn with a line down its left edge in the color of that edge exactly where the paint list paints that line: a part is judged where every row of it inside the box draws the line or leaves its left edge in the color beside it", .check = .{ .file = browseButtons } },
    .{ .name = "snippet_while_corners", .statement = "in a snippet whose picture frames its content, each corner and arrow of a While Loop outside a disabled frame is drawn in the letters of the pattern the paint list paints there, in the form the picture shows: where the pixels of its rectangle take two colors, the pixels of its letters `g` are drawn in one and the others in the other", .check = .{ .file = whileCorners }, .expect = .{ .documents = 3, .violations = 5, .reason = "a loop away from the heap's left edge drawn with the rounder corner, and one at it drawn with rounder corners throughout, the causes not established; and a picture that draws a wire where its file places the corner of a loop" } },
    .{ .name = "snippet_text_node_borders", .statement = "in a snippet whose picture frames its content, each fill of a formula or script node or of one of its terminals outside a disabled frame, the gray band and black line of its border, the frame of the title box `catalog.text_node_titles` gives its class, the ground of its code and the frame and ground of each terminal, is drawn mostly in its color, of the pixels of its rect that no later fill or text of the node or its terminals covers", .check = .{ .file = textNodeBorders } },
    .{ .name = "snippet_row_texts_stated", .statement = "in a snippet whose picture frames its content, each fill of a terminal or of a call of a shared library outside a disabled frame in which the picture draws text, `inked_least` pixels or more and fewer than half of those inside its edges in a color other than its own that no later row but a text row covers, lies under a text row of the paint list", .check = .{ .file = rowTextsStated }, .expect = .{ .documents = 1, .violations = 1, .reason = "the cell of the return value of a call drawn gray, which the paint list fills white" } },
    .{ .name = "snippet_control_refnum_grounds", .statement = "in a snippet whose picture frames its content, the inside of the box of each refnum to a control or another VI Server object under a constant outside a disabled frame is drawn in the background its largest chrome part stores: most of its pixels that no later row covers", .check = .{ .file = refnumGrounds }, .expect = .{ .documents = 4, .violations = 4, .reason = "refnums in an array constant drawn in a lighter yellow, and refnums whose VI Server class number sets bit 14 drawn in a light cyan, while their chrome stores the same yellow; the field that says so is not established" } },
    .{ .name = "snippet_row_nodes_drawn", .statement = "in a snippet whose picture frames its content, each property, invoke, constructor, event data and expanded node, each call of a shared library, each local or global variable and VI Server Reference that `catalog.glyph_nodes` draws, each Bundle or Unbundle By Name node, each node that registers events and each node that grows is drawn as the paint list paints it: its border all in the color of its whole row or another known way of it, of an event data node its top row and right column mostly; and each fill of it but of a node that grows, and of an in-place element structure and a polymorphic selector, mostly in its color or another known way of it, of the pixels of its rect no later fill or row arrow of the object covers", .check = .{ .file = rowNodesDrawn }, .expect = .{ .documents = 30, .violations = 91, .reason = "borders, lines and strips drawn in the colors of other sets, or in colors no stored field is found to give; nodes drawn gray, the cause not established; nodes that grow drawn away from where they are stored or partly covered; a VI Server Reference to an image display drawn in the color of a picture; nodes linked to graphs, for whose type the table gives no color; shaded rows drawn otherwise; calls of shared libraries, in-place element structures and polymorphic selectors drawn in other colors for causes not established" } },
    .{ .name = "snippet_subdiagram_labels_under", .statement = "in a snippet whose picture frames its content, the selector of a structure outside a disabled frame that overlaps the backing of the label of a subdiagram is painted after it and drawn over it: fewer than half the pixels of the overlap are of the label's background", .check = .{ .file = subdiagramLabelsUnder } },
    .{ .name = "snippet_cluster_gaps_over_wires", .statement = "in a snippet whose picture frames its content, where the row of a wire reaches into a cluster under a constant outside a disabled frame, the pixels of the ring 1 pixel in from the cluster's edges and those inside its line 2 pixels in from them that the wire's row covers and no later row nor the picture of a cluster covers are drawn white", .check = .{ .file = clusterGaps }, .expect = .{ .documents = 4, .violations = 4, .reason = "a picture that draws a gray shape over the top left corner of a cluster, where no row of the paint list lies, the cause not established; and clusters whose elements draw pixels no row of the paint list covers over the wire: the border of a time stamp, the corner of a type definition and the edge of another element" } },
    .{ .name = "snippet_cluster_constant_shells", .statement = "in a snippet whose picture frames its content, each line the paint list paints around the elements of a cluster under a constant outside a disabled frame, at its edges and 2 pixels in from them, the white between them and inside them, is drawn in its color: most of its pixels that no later row covers; and the picture of a cluster such a cluster a constant holds shows is drawn in its color: every pixel of its letters `g` that no later row covers", .check = .{ .file = clusterShells }, .expect = .{ .documents = 2, .violations = 17, .reason = "a snippet that draws a shell one step darker in a channel, and one that draws a cluster of an error in the olive of another set" } },
    .{ .name = "snippet_frame_backgrounds_drawn", .statement = "in a snippet whose picture frames its content, the interior of each structure, formula node and MATLAB script node that shows, wider and taller than 36 pixels, is drawn in the color the paint list paints it in, the background of the frame a structure shows or that behind the text of the node: most pixels of its rectangle 12 pixels in from its edges", .check = .{ .file = frameBackgrounds }, .expect = .{ .documents = 7, .violations = 7, .reason = "structures painted white that are drawn in colors no stored field is found to give" } },
    .{ .name = "snippet_row_arrows_drawn", .statement = "in a snippet whose picture frames its content, each row arrow the paint list paints, in the form the picture shows, is drawn exactly in its rectangle, of its shape, in its color or another known way of it where the arrow covers and not in it around it, unless its terminal is coerced; and no row of a node painted without an arrow is drawn with one at either end, in a form of the arrows of property or invoke nodes", .check = .{ .file = rowArrowsDrawn }, .expect = .{ .documents = 7, .violations = 12, .reason = "arrows drawn away from where the file places their rows or under wires, nodes drawn gray, and a row drawn with an arrow its terminal does not show, the causes not established" } },
    .{ .name = "snippet_pictures_frame_content", .statement = "the picture of a snippet without a watermark is the rectangle of what its block diagram paints, of each wire its route 3 pixels wider on every side, in one of the frames LabVIEW draws: with 8 more columns and 32 more rows, 4 to the left and 28 above, or with 10 more columns and 29 more rows, 5 to the left and 24 above, or with 11 more columns and 36 more rows, 8 to the left and 29 above; or larger still only by the text of the labels at its right or bottom edge where no text lies at its left or top edge", .check = .{ .file = framesContent }, .expect = .{ .documents = 103, .violations = 103, .reason = "snippets whose picture is smaller than every frame, or larger in a way the text of labels at the edges does not account for" } },
    .{ .name = "snippet_wires_drawn", .statement = "in the picture of a snippet without a watermark that frames its content, each wire of a frame that shows is drawn along its route: of the points of its segments that no node, terminal or label covers and that lie more than 2 pixels from the runs of every other wire that shows, at least 90 percent have within one pixel the color most of those points have, where the wire has 8 such points or more", .check = .{ .file = wiresDrawn }, .expect = .{ .documents = 60, .violations = 127, .reason = "wires drawn a few pixels from their route: braided wires of LabVIEW classes, whose gaps leave too few points beside their color, and wires at terminals of XNodes in snippets of the third frame; and wires not found near their route, the cause not established" } },
    .{ .name = "snippet_junctions_dotted", .statement = "in the picture of a snippet without a watermark that frames its content, the junctions of the wires drawn along their routes are drawn all with a dot or all without, and no other point where a route forks is drawn with one", .check = .{ .file = junctionsDotted } },
    .{ .name = "snippet_border_boxes", .statement = "in a snippet whose picture frames its content, the box of each terminal on a structure's border that a shown wire meets, outside a disabled frame and other than of a LabVIEW class whose pens its class holds, is drawn as its rows of the paint list compose: its border, the fill of its inside and the glyphs of its kind and mode, every pixel that no later row covers in a color `near` the one they give it or another known way of it", .check = .{ .file = borderBoxes }, .expect = .{ .documents = 14, .violations = 52, .reason = "pictures in the colors of another set; a snippet whose types are not decoded and whose wires are broken; queues wrapped in a type definition drawn with the look of their wire inside the box; and boxes over which a wire, a label or another box is drawn" } },
    .{ .name = "snippet_broken_wires_dashed", .statement = "in a snippet whose picture frames its content, a broken wire of a frame that shows is drawn in dashes of black: of the points of its segments that nothing covers, 30 to 70 percent are black, where it has 8 such points or more", .check = .{ .file = brokenDashed }, .expect = .{ .documents = 1, .violations = 4, .reason = "a short broken wire whose cross covers most of its dashes, and wires whose signal_state says broken but that have one source and are drawn whole in the color of their type" } },
    .{ .name = "snippet_broken_wires_crossed", .statement = "in a snippet whose picture frames its content, each broken wire of a frame that shows is drawn with its cross exactly in the box the paint list paints it in: red where the cross covers and not red elsewhere in the box", .check = .{ .file = brokenCrossed }, .expect = .{ .documents = 1, .violations = 4, .reason = "wires whose signal_state says broken but that have one source and are drawn whole in the color of their type" } },
    .{ .name = "snippet_wire_ends_on_terminals", .statement = "in a snippet without a watermark whose picture frames its content, each end of a judged wire lies on the area of its terminal, edges included", .check = .{ .file = endsOnTerminals }, .expect = .{ .documents = 37, .violations = 50, .reason = "ends on the strip by which a cluster enters a Bundle or Bundle By Name node, left of its area, where the attach lies left of its middle; ends on terminals of By Name nodes in snippets of the third frame; and ends no run meets" } },
    .{ .name = "snippet_coercion_dots_painted", .statement = "in a snippet whose picture frames its content, every pixel of each coercion dot the paint list paints is red", .check = .{ .file = coercionPainted }, .expect = .{ .documents = 12, .violations = 20, .reason = "snippets that draw no coercion dot, or draw it elsewhere on its terminal" } },
    .{ .name = "snippet_grid_on_multiples", .statement = "in a snippet whose picture frames its content and shows the block diagram's grid, every grid line lies on a multiple of the diagram_grid of its settings in the coordinates of the heap: of the columns and rows of the content with 20 pixels or more outside every node, terminal and label, the band 3 pixels around each run of a wire and the outer 10 pixels of each structure and frame, those whose pixels are mostly e2e2e2 or c9c9c9; a picture shows the grid where at least half of the columns and rows so judged at the multiples are such lines; and of those lines, line 0 and, where the diagram_grid is 10 or less, those on the multiples of 5 times it are mostly c9c9c9 of the two grays and the others mostly e2e2e2; and of the pixels so judged that are of the two grays or white, each where a column crosses a row is the gray of the row, or on column 0 c9c9c9, but that at the origin the two lines 0 leave the 5 pixels nearest it along each of them for a bevel: each pixel right of and below the origin whose column and row sum to less than 5 is e2e2e2, and those whose sum is 5, up to column 4, c9c9c9", .check = .{ .file = gridOnMultiples } },
    .{ .name = "snippet_wire_looks", .statement = "in a snippet whose picture frames its content, each shown wire that is not broken is drawn in the look the paint list gives it: where it is drawn along its route as `snippet_wire_colors` judges, of the points of its runs 3 pixels or more from their ends that nothing covers, where it has 8 such points or more, where the pixels 4 rows to either side are of one color, the first and the last row across the runs of its band, as `paint.wireBand` gives it, draw a color other than that one, white and the two grays of the grid at more than a quarter of them, and no row up to 3 pixels outside them does", .check = .{ .file = wireLooks }, .expect = .{ .documents = 42, .violations = 116, .reason = "wires of typed refnums and of measures other than waveforms inside arrays, in looks not yet transcribed; and wires beside which other drawing the paint list does not cover lies, such as the terminals on the borders of event structures" } },
    .{ .name = "snippet_wire_fills", .statement = "in a snippet whose picture frames its content, each shown wire that is not broken whose band `catalog.wire_bands` gives a stripe, checker or sparse texture, inside the edges of an edged band, the black of the error cluster's braid a stripe, draws the pixels its pattern of `catalog.patterns` draws in one color and the rest of those rows in another, at one phase for the whole picture: of the points of those rows on its runs 3 pixels or more from their ends that nothing covers, where it has 8 such points or more, at least 90 percent", .check = .{ .file = wireFills }, .expect = .{ .documents = 19, .violations = 31, .reason = "braids of the error cluster whose middle row the picture draws otherwise, the cause not established; a picture that draws the wires of a cluster of numbers as those of another cluster; and a braid of an array of clusters drawn in another pattern, the cause not established; and boolean wires whose dots a few pictures draw otherwise, at a few points or along a run, the cause not established" } },
    .{ .name = "snippet_wire_turns", .statement = "in a snippet whose picture frames its content, at each point where two runs of a shown thin wire turn, each reaching 4 pixels or further from it, in the square 4 pixels on every side of it that nothing covers, no other wire crosses and no other run of the wire comes near, the picture draws the point as the last fill of the wire over it paints it, or in another way `catalog.known_colors` gives", .check = .{ .file = wireTurns } },
    .{ .name = "snippet_wire_joins", .statement = "in a snippet whose picture frames its content, around each point where runs of a shown wire that is not broken and not of a LabVIEW class turn or fork, each run reaching 4 pixels or further from it, in the square 4 pixels on every side of it that nothing covers, no other wire crosses and no other run of the wire comes near, the wire is drawn as the rows the paint list paints of it compose, each pattern at the one phase of the picture: every pixel they draw is their color, or a color `near` it", .check = .{ .file = wireJoins }, .expect = .{ .documents = 80, .violations = 342, .reason = "renders that smooth wires or draw them in shades no color set gives; the turns of void wires, whose look is not established; pictures that draw no dot at the junctions of some looks, and boolean wires whose dot a few pictures draw all in the checker, the stored field that tells these apart not established; the dots of dotted_thick, chain_wide, wide waveform and wide braided wires and of a waveform wire forking from an upright run, whose rules are not established; and wires drawn a pixel or more from their route or beside drawing no row paints" } },
    .{ .name = "snippet_class_pens", .statement = "in a snippet whose picture frames its content, each shown wire of a LabVIEW class that is not broken draws each row of the band `paint.wireBand` gives it in a pattern that repeats every 8 pixels along its runs: of the points of its band on its runs 3 pixels or more from their ends that nothing covers and the points 8 pixels further along, where it has 8 such pairs or more, at least 90 percent have one color; and the wires of LabVIEW Object of one picture draw, at one phase, the colors the pens of `catalog.default_pens` give, as `catalog.WireLook.pens` says, at least 90 percent of those points", .check = .{ .file = classPens } },
    .{ .name = "snippet_wire_margins", .statement = "in a snippet whose picture frames its content, each shown wire that is not broken and is drawn along its route is drawn over its margin, the fills the paint list paints of it before it: of the points `snippet_wire_looks` judges, at least 90 percent have the color of the fills in the row just outside each side of its band", .check = .{ .file = wireMargins }, .expect = .{ .documents = 50, .violations = 130, .reason = "wires with few points judged, beside which a few pixels of other drawing lie, such as pictures of terminals the paint list does not paint; and wires in frames drawn in a background the frame does not store, the cause not established" } },
    .{ .name = "snippet_event_nodes", .statement = "in a snippet whose picture frames its content, each node that registers events and each node on the border of an In Place Element structure by which a data value reference is read or written, outside a disabled frame, is drawn as the paint list paints it: of each fill of it or of its terminals, where 8 or more of its pixels lie under no later row but a fill of the same node, at least 90 percent have its color, and of each pattern every pixel of its letters under no such row has the letter's color, either or that color in a palette of six steps a channel", .check = .{ .file = eventNodes } },
    .{ .name = "snippet_call_library_cells", .statement = "in a snippet whose picture frames its content, each call of a shared library outside a disabled frame that shows the types of its parameters draws the line between its columns of cells and the picture `catalog.type_glyphs` gives for the type of each cell's terminal where the paint list paints them: every pixel of the line, and of the letters of each picture, under no later row, in its color or that color in a palette of six steps a channel", .check = .{ .file = callCells }, .expect = .{ .documents = 1, .violations = 18, .reason = "pictures of types drawn in other letters, with a light yellow line on either side of the line between the columns" } },
    .{ .name = "snippet_node_strips", .statement = "in a snippet whose picture frames its content, the strip above the rows of each property or invoke node linked to no control is drawn in the color `catalog.strip_items` gives the kind of its items: the color most of its pixels other than black have, where 8 or more do, is that color or another known way of it, or that color in a palette of six steps a channel", .check = .{ .file = nodeStrips }, .expect = .{ .documents = 20, .violations = 38, .reason = "strips drawn white, of nodes of classes such as those of instrument drivers and of .NET and ActiveX, the cause not established; strips drawn in the yellows of other color sets; and nodes whose items the table does not list, each shown only beside items not shown alone" } },
    .{ .name = "snippet_private_strips", .statement = "in a snippet whose picture frames its content, the strip above the rows of a property or invoke node linked to no control is drawn tan, or in another known way of tan, exactly when the node holds an item `catalog.strip_items` states private", .check = .{ .file = privateStrips } },
    .{ .name = "snippet_terminal_picture_pixels", .statement = "in a snippet whose picture frames its content, each picture outside a disabled frame of a terminal on the border of a structure that `catalog.terminal_pictures` composes is drawn as the paint list paints it: of the pixels of its area no later row covers, where there are 8 or more, at least 90 percent have the color its pattern gives them, or the fill where the pattern leaves them, or that color in a palette of six steps a channel", .check = .{ .file = terminalPicturePixels }, .expect = .{ .documents = 8, .violations = 15, .reason = "terminals drawn in the colors of another set; terminals beneath other drawing in the picture, a picture pasted over the structure and drawing at the edge of pictures that crop it" } },
    .{ .name = "snippet_file_images", .statement = "in a snippet whose picture frames its content, each image the paint list draws a decoration with, one the file holds in PNG form, is drawn as the file holds it: of its pixels no later row covers, where there are 8 or more, at least 90 percent have the color of that pixel of the image over white", .check = .{ .file = fileImages } },
    .{ .name = "snippet_wire_lines", .statement = "in a snippet whose picture frames its content, each shown wire drawn along its route over whose margin the paint list paints fills of other colors, the lines and the gray rows of a typed refnum around the look of the value it refers to and the two lines of a waveform, is drawn with them: of the rows of its band at the points `snippet_wire_looks` judges that such a fill paints, at least 90 percent show its color, or that color in a palette of six steps a channel", .check = .{ .file = wireLines }, .expect = .{ .documents = 4, .violations = 18, .reason = "a data value reference to a LabVIEW class, whose rows inside its lines are drawn in the color of a refnum; queues of arrays of numbers drawn in lines of the color of the number, the cause not established; and wires beside which other drawing lies" } },
    .{ .name = "snippet_wire_colors", .statement = "in a snippet whose picture frames its content, each shown wire that is not broken and is drawn along its route, other than a wire of a LabVIEW class other than LabVIEW Object, whose pens its class holds,, with 8 points or more that nothing covers, is drawn in the color the paint list paints it in: at least 90 percent of those points have that color or another known way of it within one pixel", .check = .{ .file = wireColors }, .expect = .{ .documents = 50, .violations = 585, .reason = "wires drawn in the colors of another set; error clusters drawn striped; queues whose lines are drawn in the color of the value they hold, the cause not established; and others for causes not established" } },
    .{ .name = "snippet_coercion_dots", .statement = "in a snippet whose picture frames its content, a terminal of a frame that shows that a wire meets is drawn with a coercion dot inside its area exactly where it is coerced and its wire carries no subarray or substring whose elements are those of the type of the part it holds: a triangle of red pointing in from one side, 6 or 4 pixels along it", .check = .{ .file = coercionDotted }, .expect = .{ .documents = 14, .violations = 28, .reason = "snippets that draw no coercion dot or draw it elsewhere; terminals of calls of shared libraries; a panel terminal shown as an icon, whose dot is drawn otherwise; and the source side of a case tunnel, which shares the area of its coerced sink side" } },
};

/// DRAFT: The shaft and the head of the outline `catalog.attachment_arrow` gives an arrow from pixel `tail` to pixel
/// `head`, as quadrilaterals in heap coordinates; null where the pixels coincide.
fn arrowOutline(tail: lw.tree.Point, head: lw.tree.Point) ?[2][4][2]f64 {
    const a = lw.catalog.attachment_arrow;
    const foot = [2]f64{ @as(f64, @floatFromInt(tail.h)) + 0.5, @as(f64, @floatFromInt(tail.v)) + 0.5 };
    const tip = [2]f64{ @as(f64, @floatFromInt(head.h)) + 0.5, @as(f64, @floatFromInt(head.v)) + 0.5 };
    const n = std.math.hypot(tip[0] - foot[0], tip[1] - foot[1]);
    if (n == 0) return null;
    const along = [2]f64{ (tip[0] - foot[0]) / n, (tip[1] - foot[1]) / n };
    const across = [2]f64{ -along[1], along[0] };
    const q = struct {
        fn point(p: [2]f64, u: [2]f64, s: f64, v: [2]f64, t: f64) [2]f64 {
            return .{ p[0] + u[0] * s + v[0] * t, p[1] + u[1] * s + v[1] * t };
        }
    }.point;
    const reach = @max(n - @as(f64, @floatFromInt(a.shaft_stop)) / 4, 0);
    const side = @as(f64, @floatFromInt(a.shaft_width)) / 8;
    const back = -@as(f64, @floatFromInt(a.head_length)) / 4;
    const wing = @as(f64, @floatFromInt(a.head_half_width)) / 4;
    const notch = back + @as(f64, @floatFromInt(a.head_notch)) / 4;
    return .{
        .{ q(foot, along, 0, across, side), q(foot, along, reach, across, side), q(foot, along, reach, across, -side), q(foot, along, 0, across, -side) },
        .{ tip, q(tip, along, back, across, wing), q(tip, along, notch, across, 0), q(tip, along, back, across, -wing) },
    };
}

/// DRAFT: The share of the pixel at `x`, `y` that `polygon` covers.
fn coverage(polygon: [4][2]f64, x: i64, y: i64) f64 {
    var buf: [2][16][2]f64 = undefined;
    var pts: [][2]f64 = buf[0][0..4];
    @memcpy(pts, &polygon);
    const fx: f64 = @floatFromInt(x);
    const fy: f64 = @floatFromInt(y);
    const edges = [_]struct { axis: usize, bound: f64, below: bool }{ .{ .axis = 0, .bound = fx, .below = false }, .{ .axis = 0, .bound = fx + 1, .below = true }, .{ .axis = 1, .bound = fy, .below = false }, .{ .axis = 1, .bound = fy + 1, .below = true } };
    for (edges, 0..) |e, k| {
        const next = &buf[(k + 1) % 2];
        var m: usize = 0;
        for (pts, 0..) |p, i| {
            const r = pts[(i + 1) % pts.len];
            const pin = if (e.below) p[e.axis] <= e.bound else p[e.axis] >= e.bound;
            const rin = if (e.below) r[e.axis] <= e.bound else r[e.axis] >= e.bound;
            if (pin) {
                next[m] = p;
                m += 1;
            }
            if (pin != rin) {
                const f = (e.bound - p[e.axis]) / (r[e.axis] - p[e.axis]);
                next[m] = .{ p[0] + (r[0] - p[0]) * f, p[1] + (r[1] - p[1]) * f };
                m += 1;
            }
        }
        pts = next[0..m];
        if (m == 0) return 0;
    }
    var twice: f64 = 0;
    for (pts, 0..) |p, i| {
        const r = pts[(i + 1) % pts.len];
        twice += p[0] * r[1] - r[0] * p[1];
    }
    return @abs(twice) / 2;
}

const arrow_margin = 2;
const coverage_epsilon = 1e-6;

fn attachmentArrows(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    var built: Built = .{};
    defer built.deinit(ctx.gpa);
    const scene = built.scene(ctx.gpa, f.pic, paints);
    for (paints, 0..) |p, k| {
        if (!visible(p.object)) continue;
        const outline = arrowOutline(p.tail, p.tip) orelse continue;
        var lo: [2]f64 = outline[0][0];
        var hi: [2]f64 = lo;
        for (outline) |poly| for (poly) |v| for (0..2) |i| {
            lo[i] = @min(lo[i], v[i]);
            hi[i] = @max(hi[i], v[i]);
        };
        var faint: u32 = 0;
        var pale: u32 = 0;
        var inked: u32 = 0;
        var y: i64 = @as(i64, @intFromFloat(@floor(lo[1]))) - arrow_margin;
        while (y < @as(i64, @intFromFloat(@ceil(hi[1]))) + arrow_margin) : (y += 1) {
            var x: i64 = @as(i64, @intFromFloat(@floor(lo[0]))) - arrow_margin;
            while (x < @as(i64, @intFromFloat(@ceil(hi[0]))) + arrow_margin) : (x += 1) {
                if (scene.hidden(x, y) or scene.crossed(p.object, x, y) or coveredBy(paints[k + 1 ..], x, y)) continue;
                const px = f.pic.at(x + f.ox, y + f.oy) orelse continue;
                const c = coverage(outline[0], x, y) + coverage(outline[1], x, y);
                const gray = px >> 16 == px & 0xff and (px >> 8) & 0xff == px & 0xff;
                if (c >= 1 - coverage_epsilon) {
                    inked += 1;
                    if (!gray or px & 0xff > arrow_ink_most) pale += 1;
                } else if (c <= coverage_epsilon and gray and px != white and px != grid_line and px != grid_cross) faint += 1;
            }
        }
        if (inked == 0) continue;
        ctx.judged += 1;
        if (faint != 0 or pale != 0) ctx.fail("the arrow of label {d} stated from {d},{d} to {d},{d} draws ink at {d} pixels outside its outline and leaves {d} of the {d} pixels it covers wholly lighter than half", .{ p.object.oid, p.tail.h, p.tail.v, p.tip.h, p.tip.v, faint, pale, inked });
    }
    if (ctx.judged == 0) ctx.skip();
}

const arrow_ink_most = 0x7f;

fn tunnelConditions(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    if (f.frame == .none) return ctx.skip();
    const paints = f.paints;
    for (paints, 0..) |p, k| {
        if (p.part != .whole or p.flags.disabled or p.object.class != .loop_tunnel) continue;
        const c = p.object.as.tunnel.condition_ref orelse continue;
        var start = k + 1;
        while (start < paints.len and paints[start].object == p.object) start += 1;
        var end = start;
        while (end < paints.len and paints[end].object == c) end += 1;
        if (end == start) continue;
        const a = paints[start].rect;
        var picture: Composed = .of(ctx.gpa, null, a, Composed.transparent, paints[start..end], .{});
        picture.edged = true;
        defer ctx.gpa.free(picture.pixels);
        ctx.judged += 1;
        const m = misdrawn(f, paints[end..], null, a.left, a.top, picture);
        if (m.wrong > 0) ctx.fail("the condition of tunnel {d} at {any} is drawn otherwise at {d} of its pixels, first {x:0>6} at column {d} row {d} where it holds {x:0>6}", .{ p.object.oid, a, m.wrong, m.drawn, m.x, m.y, m.color });
    }
    if (ctx.judged == 0) ctx.skip();
}
