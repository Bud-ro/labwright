//! DRAFT: The laws of the colors a document stores, and of how the pictures of snippets draw them.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const objects = @import("objects.zig");
const snippets = @import("snippets.zig");
const lw = internal.lw;
const Ctx = law.Ctx;
const Color = lw.tree.Color;
const Rect = lw.tree.Rect;

const Stored = struct {
    ctx: *Ctx,

    pub fn field(s: *Stored, site: anytype) void {
        const f = site.field;
        if (f.value.kind != .color) return;
        const c = f.value.as.color;
        if (c.kind != .system or lw.catalog.systemColor(c.index) != null) return;
        s.ctx.fail("system color {d} in field {t} of {s} on the {s}", .{ c.index, f.id, if (site.owner) |o| @tagName(o.class) else "a record", if (site.panel) "front panel" else "block diagram" });
    }
};

fn established(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    var s: Stored = .{ .ctx = ctx };
    objects.walk(ctx.gpa, doc, vi, &s);
}

const Census = snippets.Census;

/// DRAFT: Where a label's text lies in the picture: the census of the pixels of its interior, one pixel in from its
/// rectangle, of the ring that is the rectangle's edge, of the band two pixels wide around it, and of all of it.
const Region = struct {
    interior: Census = .{},
    ring: Census = .{},
    band: Census = .{},
    whole: Census = .{},

    const band_width = 2;

    fn of(gpa: std.mem.Allocator, pic: internal.rsrc.png.Picture, r: Rect, ox: i64, oy: i64) Region {
        var g: Region = .{};
        var y: i64 = @as(i64, r.top) - band_width;
        while (y < @as(i64, r.bottom) + band_width) : (y += 1) {
            var x: i64 = @as(i64, r.left) - band_width;
            while (x < @as(i64, r.right) + band_width) : (x += 1) {
                const px = pic.at(x + ox, y + oy) orelse continue;
                if (y < r.top or y >= r.bottom or x < r.left or x >= r.right) {
                    g.band.add(gpa, px);
                    continue;
                }
                g.whole.add(gpa, px);
                if (y == r.top or y == r.bottom - 1 or x == r.left or x == r.right - 1) g.ring.add(gpa, px) else g.interior.add(gpa, px);
            }
        }
        return g;
    }

    fn deinit(g: *Region, gpa: std.mem.Allocator) void {
        inline for (.{ &g.interior, &g.ring, &g.band, &g.whole }) |c| c.deinit(gpa);
    }
};

fn rgb(c: Color) u32 {
    return @as(u32, c.red) << 16 | @as(u32, c.green) << 8 | c.blue;
}

/// DRAFT: What a law over the labels of a snippet's picture checks of each label.
const LabelCheck = *const fn (ctx: *Ctx, p: lw.geometry.Paint, g: Region) void;

/// DRAFT: Calls `check` on the text of each label of a frame that shows, in a snippet whose picture frames its
/// content, with its region of the picture.
fn labels(comptime check: LabelCheck) fn (*Ctx, []const u8, lw.Doc.ParseError!*const lw.Doc) void {
    return struct {
        fn run(ctx: *Ctx, bytes: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
            const f = snippets.framed(ctx, bytes, parsed) orelse return ctx.skip();
            const paints = f.vi.block_diagram.paint.items();
            if (f.frame == .none) return ctx.skip();
            const ox = f.ox;
            const oy = f.oy;
            for (paints) |p| {
                if (p.object.kind != .label or p.part != .text or !inset(p.rect)) continue;
                var g = Region.of(ctx.gpa, f.pic, p.rect, ox, oy);
                defer g.deinit(ctx.gpa);
                check(ctx, p, g);
            }
        }
    }.run;
}

fn inset(r: Rect) bool {
    return r.right - r.left > 2 and r.bottom - r.top > 2;
}

fn rgbFill(ctx: *Ctx, p: lw.geometry.Paint, g: Region) void {
    const o = p.object;
    const bg = o.as.part.background_color;
    if (bg.kind != .rgb) return;
    const most = g.interior.most() orelse return;
    ctx.judged += 1;
    if (most != rgb(bg)) ctx.fail("label {d} of {t}: its background is {x:0>6} but most of its interior is {x:0>6}", .{ o.oid, if (o.owner) |w| w.class else o.class, rgb(bg), most });
}

fn transparentFill(ctx: *Ctx, p: lw.geometry.Paint, g: Region) void {
    const o = p.object;
    if (o.as.part.background_color.kind != .transparent) return;
    const inside = g.interior.most() orelse return;
    const around = g.band.most() orelse return;
    ctx.judged += 1;
    if (inside != around) ctx.fail("label {d} of {t}: its background is transparent but most of its interior is {x:0>6} and most of the band around it {x:0>6}", .{ o.oid, if (o.owner) |w| w.class else o.class, inside, around });
}

fn systemDrawn(ctx: *Ctx, p: lw.geometry.Paint, g: Region) void {
    const o = p.object;
    const part = o.as.part;
    const holder = if (o.owner) |w| w.class else o.class;
    if (system(part.background_color)) |color| {
        const most = g.interior.most() orelse return;
        if (most != color) ctx.fail("label {d} of {t}: its background is system color {d} but most of its interior is {x:0>6}", .{ o.oid, holder, part.background_color.index, most });
    }
    if (system(part.fg_color)) |color| {
        const most = g.ring.most() orelse return;
        if (most != color) ctx.fail("label {d} of {t}: its border is system color {d} but most of its edge is {x:0>6}", .{ o.oid, holder, part.fg_color.index, most });
    }
    for (part.text_rec_field.runs.items()) |r| {
        const color = system(r.color) orelse continue;
        if (!g.whole.has(color)) ctx.fail("label {d} of {t}: a run of its text is system color {d}, which no pixel of it has", .{ o.oid, holder, r.color.index });
    }
}

fn system(c: Color) ?u32 {
    return if (c.kind == .system) lw.catalog.systemColor(c.index) else null;
}

pub const laws = [_]law.Spec{
    .{ .name = "system_colors_established", .statement = "every system color a document stores is one whose color `catalog.system_colors` gives", .check = .{ .vi = established }, .expect = .{ .documents = 3383, .violations = 26150, .reason = "the colors of the system colors the snippets show are established; the others are not, as the corpus holds no picture of a front panel and the block diagrams of the snippets show them nowhere or only on hidden parts" } },
    .{ .name = "snippet_rgb_label_fills", .statement = "in a snippet whose picture frames its content, most of the interior of a label whose background is a red, green and blue color has that color", .check = .{ .file = labels(rgbFill) }, .expect = .{ .documents = 31, .violations = 115, .reason = "snippets of the third frame draw comments and some labels in the colors of another set; a snippet draws its comments away from where they are stored; some comments are drawn in a near color under a frame a disable structure shows disabled or for a cause not established; the labels of refnum constants are drawn in the constant's fill; and a frame's label is drawn white" } },
    .{ .name = "snippet_transparent_label_fills", .statement = "in a snippet whose picture frames its content, a label whose background is transparent draws none: most of its interior has the color most of the band two pixels wide around it has", .check = .{ .file = labels(transparentFill) }, .expect = .{ .documents = 20, .violations = 28, .reason = "the texts of refnum, string, cluster and enum constants show the constant's fill inside and its border around; labels of while loops lie on the loop's border, which is not drawn behind them; labels of terminals whose text covers most of their interior, or that overlap other objects; and a snippet that draws its block diagram gray draws its labels white" } },
    .{ .name = "snippet_system_colors_drawn", .statement = "in a snippet whose picture frames its content, a label draws its system colors as `catalog.system_colors` gives them: most of its interior has its background's, most of its edge its border's, and some pixel the color of each run of its text", .check = .{ .file = labels(systemDrawn) } },
};
