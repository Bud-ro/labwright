//! DRAFT: Where the picture of a VI snippet shows what its block diagram paints.

const std = @import("std");

const Paint = @import("../model/geometry.zig").Paint;
const png = @import("png.zig");
const Rect = @import("../model/tree.zig").Rect;
const Snippet = @import("../model/pictures.zig").Snippet;
const zlib = @import("zlib.zig");

pub const white = 0xffffff;

pub fn positive(r: Rect) bool {
    return r.right > r.left and r.bottom > r.top;
}

/// DRAFT: The rectangle of what `paints` paint, of each wire its route `wire_reach` wider on every side, or null where they paint nothing of positive size.
pub fn content(paints: []const Paint) ?Rect {
    var box: ?Rect = null;
    for (paints) |p| {
        const r = if (p.object.kind == .wire and p.part == .whole) route(p) orelse continue else p.rect;
        if (!positive(r)) continue;
        box = if (box) |b| .{ .top = @min(b.top, r.top), .left = @min(b.left, r.left), .bottom = @max(b.bottom, r.bottom), .right = @max(b.right, r.right) } else r;
    }
    return box;
}

/// DRAFT: How far past the route of a wire, on every side, the rectangle of what a block diagram paints reaches.
const wire_reach = 3;

fn route(p: Paint) ?Rect {
    const segments = p.object.as.wire.segments.items();
    if (segments.len == 0) return null;
    var b: Rect = .{ .top = std.math.maxInt(i16), .left = std.math.maxInt(i16), .bottom = std.math.minInt(i16), .right = std.math.minInt(i16) };
    for (segments) |g| {
        b = .{ .top = @min(b.top, g.from.v, g.to.v), .left = @min(b.left, g.from.h, g.to.h), .bottom = @max(b.bottom, g.from.v, g.to.v), .right = @max(b.right, g.from.h, g.to.h) };
    }
    return .{ .top = b.top - wire_reach, .left = b.left - wire_reach, .bottom = b.bottom + wire_reach, .right = b.right + wire_reach };
}

/// DRAFT: The picture of the snippet `bytes` whose block diagram `paints` paint, and the first frame in which it
/// shows them; the frame is none where there is no such frame or `paints` paint nothing.
pub fn of(gpa: std.mem.Allocator, inflater: *zlib.Inflater, bytes: []const u8, paints: []const Paint) error{OutOfMemory}!Snippet {
    const size = png.size(bytes) orelse return .{ .width = 0, .height = 0, .frame = .none };
    var out: Snippet = .{ .width = size.width, .height = size.height, .frame = .none };
    const box = content(paints) orelse return out;
    out.content = box;
    var pixels: Pixels = .{ .gpa = gpa, .inflater = inflater, .bytes = bytes };
    defer pixels.deinit();
    for ([_]Snippet.Frame{ .inset_4, .inset_5, .inset_8 }) |f| {
        if (!try fits(&pixels, size, paints, box, f)) continue;
        const m = f.margins();
        out.frame = f;
        out.offset_h = @intCast(m.left - box.left);
        out.offset_v = @intCast(m.top - box.top);
        return out;
    }
    return out;
}

/// DRAFT: The pixels of a snippet's picture, decoded the first time they are asked for; null where they do not
/// decode.
const Pixels = struct {
    gpa: std.mem.Allocator,
    inflater: *zlib.Inflater,
    bytes: []const u8,
    decoded: ?png.Picture = null,
    failed: bool = false,

    fn get(p: *Pixels) error{OutOfMemory}!?png.Picture {
        if (p.decoded == null and !p.failed) {
            p.decoded = png.picture(p.gpa, p.inflater, p.bytes, white) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.NotPng, error.Damaged, error.Unsupported => null,
            };
            p.failed = p.decoded == null;
        }
        return p.decoded;
    }

    fn deinit(p: *Pixels) void {
        if (p.decoded) |d| d.deinit(p.gpa);
    }
};

fn fits(pixels: *Pixels, size: png.Size, paints: []const Paint, box: Rect, f: Snippet.Frame) error{OutOfMemory}!bool {
    const m = f.margins();
    const w: i64 = @as(i64, box.right) - box.left;
    const h: i64 = @as(i64, box.bottom) - box.top;
    const wider = @as(i64, size.width) - w - m.width;
    const taller = @as(i64, size.height) - h - m.height;
    if (wider < 0 or taller < 0) return false;
    if (wider == 0 and taller == 0) return true;
    var right_text = false;
    var bottom_text = false;
    for (paints) |p| {
        if (p.part != .text or !positive(p.rect)) continue;
        if (wider > 0 and p.rect.left == box.left) return false;
        if (taller > 0 and p.rect.top == box.top) return false;
        right_text = right_text or p.rect.right == box.right;
        bottom_text = bottom_text or p.rect.bottom == box.bottom;
    }
    if ((wider > 0 and !right_text) or (taller > 0 and !bottom_text)) return false;
    const pic = try pixels.get() orelse return false;
    const past: Past = .{ .pic = pic, .paints = paints, .box = box, .left = m.left, .top = m.top };
    if (wider > 0 and !past.onlyText(.{ .left = m.left + w, .right = m.left + w + wider, .top = m.top, .bottom = m.top + h }, .right)) return false;
    if (taller > 0 and !past.onlyText(.{ .left = m.left, .right = m.left + w, .top = m.top + h, .bottom = m.top + h + taller }, .bottom)) return false;
    return true;
}

/// DRAFT: The pixels of a picture past the content it frames.
const Past = struct {
    pic: png.Picture,
    paints: []const Paint,
    box: Rect,
    left: i64,
    top: i64,

    const Band = struct { left: i64, right: i64, top: i64, bottom: i64 };
    const Edge = enum { right, bottom };

    /// DRAFT: Whether every pixel of `band` that is not white lies beside the text of a label at the content's `edge`:
    /// in its rows past the right edge, in its columns past the bottom edge.
    fn onlyText(past: Past, band: Band, edge: Edge) bool {
        var y = band.top;
        while (y < band.bottom) : (y += 1) {
            var x = band.left;
            while (x < band.right) : (x += 1) {
                if (past.pic.at(x, y) == white) continue;
                const h = x - past.left + past.box.left;
                const v = y - past.top + past.box.top;
                for (past.paints) |p| {
                    if (p.part != .text or !positive(p.rect)) continue;
                    if (switch (edge) {
                        .right => p.rect.right == past.box.right and v >= p.rect.top and v < p.rect.bottom,
                        .bottom => p.rect.bottom == past.box.bottom and h >= p.rect.left and h < p.rect.right,
                    }) break;
                } else return false;
            }
        }
        return true;
    }
};
