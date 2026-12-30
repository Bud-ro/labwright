//! DRAFT: The laws that hold the wires of a VI snippet to the picture of its block diagram that the snippet is.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const png = internal.rsrc.png;
const Ctx = law.Ctx;
const Object = lw.tree.Object;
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

fn positive(r: Rect) bool {
    return r.right > r.left and r.bottom > r.top;
}

fn content(paints: []const lw.geometry.Paint) ?Rect {
    var box: ?Rect = null;
    for (paints) |p| {
        if (p.object.kind == .wire or !positive(p.rect)) continue;
        const r = p.rect;
        box = if (box) |b| .{ .top = @min(b.top, r.top), .left = @min(b.left, r.left), .bottom = @max(b.bottom, r.bottom), .right = @max(b.right, r.right) } else r;
    }
    return box;
}

fn covers(o: *const Object) bool {
    return o.kind != .wire and o.kind != .frame and !o.kind.is(lw.tree.Structure);
}

const Scene = struct {
    pic: png.Picture,
    covered: []const Rect,

    fn hidden(s: Scene, h: i64, v: i64) bool {
        for (s.covered) |r| {
            if (h >= r.left and h < r.right and v >= r.top and v < r.bottom) return true;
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
                        if (!s.hidden(h, v)) visit.sample(h, v, sx, sy);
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

const white = 0xffffff;

fn partClass(t: ?*const Object) []const u8 {
    const x = t orelse return "none";
    if (x.class == .panel_terminal) return "panel_terminal";
    const d = x.as.terminal_holder.dco_ref orelse return "none";
    return @tagName(d.class);
}

/// DRAFT: The picture of `bytes`, a snippet that parses to a VI with a block diagram and no watermark, and the
/// rectangle of the heap its interior shows; null where the snippet is none such.
fn framed(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) ?struct { pic: png.Picture, vi: *const lw.Vi, box: Rect } {
    if (ctx.source != .snippet) return null;
    const doc = parsed catch return null;
    const vi = doc.vi() orelse return null;
    if (vi.block_diagram.root == null) return null;
    const status = vi.settings.status;
    if (status.evaluation or status.student) return null;
    var inflater: internal.rsrc.zlib.Inflater = .{};
    defer inflater.deinit();
    const pic = png.picture(ctx.gpa, &inflater, bytes) catch |e| switch (e) {
        error.OutOfMemory => law.oom(),
        error.NotPng, error.Damaged, error.Unsupported => {
            ctx.fail("the picture does not decode: {t}", .{e});
            return null;
        },
    };
    const box = content(vi.block_diagram.paint.items()) orelse {
        pic.deinit(ctx.gpa);
        return null;
    };
    return .{ .pic = pic, .vi = vi, .box = box };
}

fn framesContent(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    const f = framed(ctx, bytes, parsed) orelse return ctx.skip();
    defer f.pic.deinit(ctx.gpa);
    const wider = @as(i64, f.pic.width) - (@as(i64, f.box.right) - f.box.left);
    const taller = @as(i64, f.pic.height) - (@as(i64, f.box.bottom) - f.box.top);
    if (wider != frame_width or taller != frame_height) ctx.fail("the picture is {d} wider and {d} taller than the content", .{ wider, taller });
}

/// DRAFT: How much wider and taller the picture of a snippet is than what it shows: a border of 2 and a margin of
/// 2 on each side, and a title bar of 24 above.
const frame_width = 8;
const frame_height = 32;
const frame_left = 4;
const frame_top = 28;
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
};

/// DRAFT: Compares each wire that shows in the snippet `bytes` with its picture, recording a violation for each
/// that disagrees; null where the snippet is not one whose picture frames its content.
pub fn judge(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) ?Judged {
    const f = framed(ctx, bytes, parsed) orelse return null;
    defer f.pic.deinit(ctx.gpa);
    const box = f.box;
    if (@as(i64, f.pic.width) - (@as(i64, box.right) - box.left) != frame_width or @as(i64, f.pic.height) - (@as(i64, box.bottom) - box.top) != frame_height) return null;
    const paints = f.vi.block_diagram.paint.items();
    var covered: std.ArrayList(Rect) = .empty;
    defer covered.deinit(ctx.gpa);
    for (paints) |p| {
        if (covers(p.object) and positive(p.rect)) covered.append(ctx.gpa, p.rect) catch law.oom();
    }
    const scene: Scene = .{ .pic = f.pic, .covered = covered.items };
    const ox: i64 = frame_left - @as(i64, box.left);
    const oy: i64 = frame_top - @as(i64, box.top);
    var j: Judged = .{};
    for (paints) |p| {
        const o = p.object;
        if (o.kind != .wire or !visible(o)) continue;
        const w = o.as.wire;
        if (w.compressed_wire_table.shape == .none) continue;
        j.shown += 1;
        const first = if (w.terminals.len > 0) w.terminals.items()[0] else null;
        const second = if (w.terminals.len > 1) w.terminals.items()[1] else null;
        if (w.segments.len == 0) {
            j.unwalked += 1;
            ctx.fail("wire {d}, a {t} from {s}, is not walked", .{ o.oid, w.compressed_wire_table.shape, partClass(first) });
            continue;
        }
        const t = scene.tally(o, ox, oy, scene.dominant(o, ox, oy));
        if (t.samples < least_samples) continue;
        j.judged += 1;
        if (agrees(t.near, t.samples)) {
            j.agreeing += 1;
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
            ctx.fail("wire {d}, a {t} from {s} to {s}, is drawn {d},{d} from its route", .{ o.oid, w.compressed_wire_table.shape, partClass(first), partClass(second), best.dx, best.dy });
        } else {
            j.absent += 1;
            ctx.fail("wire {d}, a {t} from {s} to {s}, is not drawn along its route: {d} of {d} points", .{ o.oid, w.compressed_wire_table.shape, partClass(first), partClass(second), t.near, t.samples });
        }
    }
    return j;
}

fn wiresDrawn(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    _ = judge(ctx, bytes, parsed) orelse return ctx.skip();
}

pub const laws = [_]law.Spec{
    .{ .name = "snippet_pictures_frame_content", .statement = "the picture of a snippet without a watermark is the rectangle of what its block diagram paints, wires aside, with 8 more columns and 32 more rows: 4 to the left and 28 above", .check = .{ .file = framesContent }, .expect = .{ .documents = 273, .violations = 273, .reason = "273 snippets whose picture is larger or smaller than that, 85 in rows alone, 43 in columns alone and 145 in both; what of LabVIEW's rectangle the paint rows miss or add is not established" } },
    .{ .name = "snippet_wires_drawn", .statement = "in the picture of a snippet without a watermark that frames its content, each wire of a frame that shows is drawn along its route: of the points of its segments that no node, terminal or label covers, at least 90 percent have within one pixel the color most of those points have, where the wire has 8 such points or more", .check = .{ .file = wiresDrawn }, .expect = .{ .documents = 104, .violations = 202, .reason = "of the 8,218 wires with a route that show in the 520 snippets that frame their content, 7,778 have 8 points to judge and 7,579 of them are drawn along their routes; 84 are drawn up to 4 pixels from their route, 115 are not found within 4 pixels of it, and 3 are not walked" } },
};
