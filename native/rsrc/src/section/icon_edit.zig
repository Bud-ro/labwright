//! DRAFT: Reads and writes the icon-editor data that a variant can carry: a class name, its version, and the
//! editor's layers with their pictures, into `icon_edit`, `icon_layer`, `text` and `word` rows.

const api = @import("../api.zig");
const Builder = @import("../builder.zig").Builder;
const doc_file = @import("../doc.zig");
const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const types = @import("types.zig");
const Span = api.Span;
const gpa = doc_file.gpa;
const BodyWriter = types.BodyWriter;

pub const tag_name = "NI_IconEditor";

const word = 4;
const half = 2;
const carriage_return = 0x0d;
const class_levels = 1;
const name_align = 4;
const version_halves = 4;
const path_magic = @import("types.zig").path_magic;
const trailer_texts = 4;
const trailer_words = 4;
const trailer_bytes = 5;
const instruction_head = half + word;
const pixmap_head = word + 4 * half + half + 2 * word + half;

const PictureForm = lw.sections.IconLayer.PictureForm;

const Opcode = enum(u16) { pixmap = 0x1d, masked = 0x28 };

const Cursor = struct {
    d: []const u8,
    base: u32,
    at: usize,

    fn need(r: *const Cursor, n: usize) bool {
        return n <= r.d.len - r.at;
    }
    fn byte(r: *Cursor) ?u8 {
        if (!r.need(1)) return null;
        r.at += 1;
        return r.d[r.at - 1];
    }
    fn be16(r: *Cursor) ?u16 {
        if (!r.need(half)) return null;
        r.at += half;
        return std.mem.readInt(u16, r.d[r.at - half ..][0..half], .big);
    }
    fn be32(r: *Cursor) ?u32 {
        if (!r.need(word)) return null;
        r.at += word;
        return std.mem.readInt(u32, r.d[r.at - word ..][0..word], .big);
    }
    fn span(r: *Cursor, n: usize) ?Span {
        if (!r.need(n)) return null;
        r.at += n;
        return .{ .at = r.base + @as(u32, @intCast(r.at - n)), .len = @intCast(n) };
    }
    fn counted(r: *Cursor) ?Span {
        const n = r.be32() orelse return null;
        return r.span(n);
    }
};

const Class = struct { parts: lw.Run(.text), version: [version_halves]u16, end: usize };

fn class(b: *Builder, r: *Cursor) error{OutOfMemory}!?Class {
    const start = r.at;
    if ((r.be32() orelse return null) != class_levels) return null;
    const total = r.byte() orelse return null;
    const names = r.at;
    const parts = b.begin(.text);
    while (true) {
        const n = r.byte() orelse return null;
        if (n == 0) break;
        try b.tables.text.append(gpa, .{ .text = .of(r.span(n) orelse return null) });
    }
    if (r.at - names != total or b.tables.text.items.len == parts.first) return null;
    while ((r.at - start) % name_align != 0) if ((r.byte() orelse return null) != 0) return null;
    var c: Class = .{ .parts = parts.end(b), .version = undefined, .end = 0 };
    for (&c.version) |*v| v.* = r.be16() orelse return null;
    const len = r.be32() orelse return null;
    if (!r.need(len)) return null;
    c.end = r.at + len;
    return c;
}

const Picture = struct { form: PictureForm, top: i16 = 0, left: i16 = 0, bottom: i16 = 0, right: i16 = 0, depth: u16 = 0, unknown20: u32 = 0, unknown24: u32 = 0, unknown28: u16 = 0, pixels: Span = .empty, mask: Span = .empty, picture: Span = .empty };

fn picture(r: *Cursor, len: usize) ?Picture {
    const start = r.at;
    const whole: Picture = .{ .form = .other, .picture = r.span(len) orelse return null };
    r.at = start;
    if (len < instruction_head + pixmap_head) {
        r.at = start + len;
        return whole;
    }
    const op = r.be16().?;
    const form: PictureForm = if (op == @backingInt(Opcode.pixmap)) .pixmap else if (op == @backingInt(Opcode.masked)) .masked else .other;
    const body = r.be32().?;
    const pixel_bytes = r.be32().?;
    if (form == .other or body != len - instruction_head or pixel_bytes > len - instruction_head - pixmap_head or (form == .pixmap and pixel_bytes != len - instruction_head - pixmap_head)) {
        r.at = start + len;
        return whole;
    }
    var p: Picture = .{ .form = form };
    p.top = @bitCast(r.be16().?);
    p.left = @bitCast(r.be16().?);
    p.bottom = @bitCast(r.be16().?);
    p.right = @bitCast(r.be16().?);
    p.depth = r.be16().?;
    p.unknown20 = r.be32().?;
    p.unknown24 = r.be32().?;
    p.unknown28 = r.be16().?;
    p.pixels = r.span(pixel_bytes).?;
    p.mask = r.span(start + len - r.at).?;
    return p;
}

fn layer(b: *Builder, r: *Cursor) error{OutOfMemory}!?lw.sections.IconLayer {
    const c = (try class(b, r)) orelse return null;
    var l: lw.sections.IconLayer = std.mem.zeroes(lw.sections.IconLayer);
    l.class_name_parts = c.parts;
    l.class_major = c.version[0];
    l.class_minor = c.version[1];
    l.class_fix = c.version[2];
    l.class_build = c.version[3];
    const inner: Cursor = .{ .d = r.d[0..c.end], .base = r.base, .at = r.at };
    var q = inner;
    l.unknown_0 = @bitCast(q.be32() orelse return null);
    l.unknown_4 = @bitCast(q.be32() orelse return null);
    const len = q.be32() orelse return null;
    if (!q.need(len)) return null;
    const p = picture(&q, len) orelse return null;
    l.picture_form = p.form;
    l.rect_top = p.top;
    l.rect_left = p.left;
    l.rect_bottom = p.bottom;
    l.rect_right = p.right;
    l.depth = p.depth;
    l.picture_unknown_20 = p.unknown20;
    l.picture_unknown_24 = p.unknown24;
    l.picture_unknown_28 = p.unknown28;
    l.pixels = .of(p.pixels);
    l.mask = .of(p.mask);
    l.picture = .of(p.picture);
    l.name = .of(q.counted() orelse return null);
    l.end_unknown_0 = q.byte() orelse return null;
    l.end_unknown_1 = q.byte() orelse return null;
    l.end_unknown_2 = q.be16() orelse return null;
    if (q.at != c.end) return null;
    r.at = c.end;
    return l;
}

pub fn frame(b: *Builder, d: []const u8, base: u32) error{OutOfMemory}!?u32 {
    const m = b.mark();
    if (try frameRows(b, d, base)) |row| return row;
    b.restore(m);
    return null;
}

fn frameRows(b: *Builder, d: []const u8, base: u32) error{OutOfMemory}!?u32 {
    var r: Cursor = .{ .d = d, .base = base, .at = 0 };
    const end = std.mem.findScalar(u8, d, carriage_return) orelse return null;
    if (end == 0 or end + 1 >= d.len or d[end + 1] != 0) return null;
    for (d[0..end]) |c| if (c < ' ' or c > '~') return null;
    var e: lw.sections.IconEdit = std.mem.zeroes(lw.sections.IconEdit);
    e.version = .of(r.span(end).?);
    r.at = end + 2;
    const c = (try class(b, &r)) orelse return null;
    if (c.end != d.len) return null;
    e.class_name_parts = c.parts;
    e.class_major = c.version[0];
    e.class_minor = c.version[1];
    e.class_fix = c.version[2];
    e.class_build = c.version[3];
    e.data_unknown_0 = r.be16() orelse return null;
    e.data_unknown_2 = r.be16() orelse return null;
    const magic = r.span(path_magic.len) orelse return null;
    if (!std.mem.eql(u8, d[magic.at - base ..][0..path_magic.len], path_magic)) return null;
    const path_len = r.be32() orelse return null;
    if (!r.need(path_len)) return null;
    const path_end = r.at + path_len;
    e.path_type = r.be16() orelse return null;
    const components = r.be16() orelse return null;
    e.path_components = .{ .first = .of(b.tables.text.items.len), .count = components };
    for (0..components) |_| {
        const n = r.byte() orelse return null;
        try b.tables.text.append(gpa, .{ .text = .of(r.span(n) orelse return null) });
    }
    if (r.at != path_end) return null;
    e.composite = .of(r.counted() orelse return null);
    const layers = r.be32() orelse return null;
    if (layers > d.len) return null;
    e.layers = .{ .first = .of(b.tables.icon_layer.items.len), .count = layers };
    for (0..layers) |_| try b.tables.icon_layer.append(gpa, (try layer(b, &r)) orelse return null);
    e.texts = .{ .first = .of(b.tables.text.items.len), .count = trailer_texts };
    for (0..trailer_texts) |_| try b.tables.text.append(gpa, .{ .text = .of(r.counted() orelse return null) });
    e.words = .{ .first = .of(b.tables.word.items.len), .count = trailer_words };
    for (0..trailer_words) |_| try b.tables.word.append(gpa, .{ .value = r.be32() orelse return null });
    e.font = .of(r.counted() orelse return null);
    e.end_bytes = .{ .first = .of(b.tables.word.items.len), .count = trailer_bytes };
    for (0..trailer_bytes) |_| try b.tables.word.append(gpa, .{ .value = r.byte() orelse return null });
    if (r.at != d.len) return null;
    const row: u32 = @intCast(b.tables.icon_edit.items.len);
    try b.tables.icon_edit.append(gpa, e);
    return row;
}

const IconEditRows = struct {
    view: *const types.View,
    edits: []const lw.sections.IconEdit,
    layers: []const lw.sections.IconLayer,
};

fn putClass(tb: IconEditRows, out: *BodyWriter, parts: lw.Run(.text), version: [version_halves]u16) error{ OutOfMemory, Invalid }!usize {
    const texts = parts.get(tb.view.texts) orelse return error.Invalid;
    if (texts.len == 0) return error.Invalid;
    const start = out.at();
    try types.put32(out, class_levels);
    var total: usize = 1;
    for (texts) |t| total += 1 + t.text.len;
    if (total > std.math.maxInt(u8)) return error.Invalid;
    try out.append(gpa, @intCast(total));
    for (texts, parts.first.index()..) |t, i| {
        if (t.text.len == 0 or t.text.len > std.math.maxInt(u8)) return error.Invalid;
        const at = out.at();
        try out.append(gpa, @intCast(t.text.len));
        try out.appendSlice(gpa, tb.view.bytesOf(t.text));
        try out.mark(.text, @intCast(i), at);
    }
    try out.append(gpa, 0);
    try out.appendNTimes(gpa, 0, (name_align - (out.at() - start) % name_align) % name_align);
    for (version) |v| try types.put16(out, v);
    const len_at = out.at();
    try types.put32(out, 0);
    return len_at;
}

fn patchLength(out: *BodyWriter, len_at: usize) void {
    std.mem.writeInt(u32, out.list.items[len_at..][0..word], @intCast(out.at() - len_at - word), .big);
}

fn putPicture(tb: IconEditRows, out: *BodyWriter, l: lw.sections.IconLayer, row: u32) error{ OutOfMemory, Invalid }!void {
    const form = l.picture_form;
    if (form == .other) {
        try types.put32(out, l.picture.len);
        try out.appendSlice(gpa, tb.view.bytesOf(l.picture));
        try out.markField(.icon_layer, row, .picture, out.at() - l.picture.len);
        return;
    }
    const body = pixmap_head + @as(u64, l.pixels.len) + l.mask.len;
    if (body + instruction_head > std.math.maxInt(u32)) return error.Invalid;
    try types.put32(out, @intCast(body + instruction_head));
    try types.put16(out, @backingInt(if (form == .pixmap) Opcode.pixmap else Opcode.masked));
    try types.put32(out, @intCast(body));
    try types.put32(out, l.pixels.len);
    for ([_]i16{ l.rect_top, l.rect_left, l.rect_bottom, l.rect_right }) |v| try types.put16(out, @as(u16, @bitCast(v)));
    try types.put16(out, l.depth);
    try types.put32(out, l.picture_unknown_20);
    try types.put32(out, l.picture_unknown_24);
    try types.put16(out, l.picture_unknown_28);
    try out.appendSlice(gpa, tb.view.bytesOf(l.pixels));
    try out.markField(.icon_layer, row, .pixels, out.at() - l.pixels.len);
    try out.appendSlice(gpa, tb.view.bytesOf(l.mask));
    try out.markField(.icon_layer, row, .mask, out.at() - l.mask.len);
}

pub fn encode(tb: IconEditRows, row: u32, out: *BodyWriter) error{ OutOfMemory, Invalid }!void {
    if (row >= tb.edits.len) return error.Invalid;
    const e = tb.edits[row];
    const start = out.at();
    try out.appendSlice(gpa, tb.view.bytesOf(e.version));
    try out.append(gpa, carriage_return);
    try out.append(gpa, 0);
    const len_at = try putClass(tb, out, e.class_name_parts, .{ e.class_major, e.class_minor, e.class_fix, e.class_build });
    try types.put16(out, e.data_unknown_0);
    try types.put16(out, e.data_unknown_2);
    try out.appendSlice(gpa, path_magic);
    const components = e.path_components.get(tb.view.texts) orelse return error.Invalid;
    var path_len: usize = 2 * half;
    for (components) |t| path_len += 1 + t.text.len;
    try types.put32(out, @intCast(path_len));
    try types.put16(out, e.path_type);
    try types.put16(out, e.path_components.count);
    for (components, e.path_components.first.index()..) |t, i| {
        if (t.text.len > std.math.maxInt(u8)) return error.Invalid;
        const at = out.at();
        try out.append(gpa, @intCast(t.text.len));
        try out.appendSlice(gpa, tb.view.bytesOf(t.text));
        try out.mark(.text, @intCast(i), at);
    }
    try types.put32(out, e.composite.len);
    try out.appendSlice(gpa, tb.view.bytesOf(e.composite));
    const layers = e.layers.get(tb.layers) orelse return error.Invalid;
    try types.put32(out, e.layers.count);
    for (layers, e.layers.first.index()..) |l, i| {
        const at = out.at();
        const layer_len_at = try putClass(tb, out, l.class_name_parts, .{ l.class_major, l.class_minor, l.class_fix, l.class_build });
        try types.put32(out, @bitCast(l.unknown_0));
        try types.put32(out, @bitCast(l.unknown_4));
        try putPicture(tb, out, l, @intCast(i));
        try types.put32(out, l.name.len);
        try out.appendSlice(gpa, tb.view.bytesOf(l.name));
        try out.markField(.icon_layer, @intCast(i), .name, out.at() - l.name.len);
        try out.append(gpa, l.end_unknown_0);
        try out.append(gpa, l.end_unknown_1);
        try types.put16(out, l.end_unknown_2);
        patchLength(out, layer_len_at);
        try out.mark(.icon_layer, @intCast(i), at);
    }
    if (e.texts.count != trailer_texts or e.words.count != trailer_words or e.end_bytes.count != trailer_bytes) return error.Invalid;
    const texts = e.texts.get(tb.view.texts) orelse return error.Invalid;
    const words = e.words.get(tb.view.words) orelse return error.Invalid;
    const end_bytes = e.end_bytes.get(tb.view.words) orelse return error.Invalid;
    for (texts, e.texts.first.index()..) |t, i| {
        const at = out.at();
        try types.put32(out, t.text.len);
        try out.appendSlice(gpa, tb.view.bytesOf(t.text));
        try out.mark(.text, @intCast(i), at);
    }
    for (words, e.words.first.index()..) |w, i| {
        const at = out.at();
        try types.put32(out, w.value);
        try out.mark(.word, @intCast(i), at);
    }
    try types.put32(out, e.font.len);
    try out.appendSlice(gpa, tb.view.bytesOf(e.font));
    for (end_bytes, e.end_bytes.first.index()..) |w, i| {
        const at = out.at();
        try out.append(gpa, @truncate(w.value));
        try out.mark(.word, @intCast(i), at);
    }
    patchLength(out, len_at);
    try out.mark(.icon_edit, row, start);
}
