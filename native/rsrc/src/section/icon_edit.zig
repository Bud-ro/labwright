//! DRAFT: Reads and writes the icon-editor data that a variant can carry: a class name, its version, and the
//! editor's layers with their pictures, into `icon_edit`, `icon_layer`, `text` and `word` rows.

const Builder = @import("../Builder.zig");
const Cursor = @import("bytes.zig").Cursor;
const Error = @import("bytes.zig").Fault || error{OutOfMemory};
const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const storage = @import("../storage.zig");
const types = @import("types.zig");
const Span = lw.fields.Span;
const gpa = storage.gpa;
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

const Class = struct { parts: lw.fields.Run(.text), version: [version_halves]u16, end: usize };

fn class(b: *Builder, r: *Cursor) Error!Class {
    const start = r.at;
    if ((try r.int(.be32)) != class_levels) return error.Fault;
    const total = try r.int(.u8);
    const names = r.at;
    const parts = b.begin(.text);
    while (true) {
        const n = try r.int(.u8);
        if (n == 0) break;
        try b.tables.text.append(gpa, .{ .text = .of(try r.span(n)) });
    }
    if (r.at - names != total or b.tables.text.items.len == parts.first) return error.Fault;
    while ((r.at - start) % name_align != 0) if ((try r.int(.u8)) != 0) return error.Fault;
    var c: Class = .{ .parts = parts.end(b), .version = undefined, .end = 0 };
    for (&c.version) |*v| v.* = try r.int(.be16);
    const len = try r.int(.be32);
    try r.need(len);
    c.end = r.at + len;
    return c;
}

const Picture = struct { form: PictureForm, top: i16 = 0, left: i16 = 0, bottom: i16 = 0, right: i16 = 0, depth: u16 = 0, unknown20: u32 = 0, unknown24: u32 = 0, unknown28: u16 = 0, pixels: Span = .empty, mask: Span = .empty, picture: Span = .empty };

fn picture(r: *Cursor, len: usize) Error!Picture {
    const start = r.at;
    const whole: Picture = .{ .form = .other, .picture = try r.span(len) };
    r.at = start;
    if (len < instruction_head + pixmap_head) {
        r.at = start + len;
        return whole;
    }
    const op = try r.int(.be16);
    const form: PictureForm = if (op == @backingInt(Opcode.pixmap)) .pixmap else if (op == @backingInt(Opcode.masked)) .masked else .other;
    const body = try r.int(.be32);
    const pixel_bytes = try r.int(.be32);
    if (form == .other or body != len - instruction_head or pixel_bytes > len - instruction_head - pixmap_head or (form == .pixmap and pixel_bytes != len - instruction_head - pixmap_head)) {
        r.at = start + len;
        return whole;
    }
    var p: Picture = .{ .form = form };
    p.top = @bitCast(try r.int(.be16));
    p.left = @bitCast(try r.int(.be16));
    p.bottom = @bitCast(try r.int(.be16));
    p.right = @bitCast(try r.int(.be16));
    p.depth = try r.int(.be16);
    p.unknown20 = try r.int(.be32);
    p.unknown24 = try r.int(.be32);
    p.unknown28 = try r.int(.be16);
    p.pixels = try r.span(pixel_bytes);
    p.mask = try r.span(start + len - r.at);
    return p;
}

fn layer(b: *Builder, r: *Cursor) Error!lw.sections.IconLayer {
    const c = try class(b, r);
    var l: lw.sections.IconLayer = std.mem.zeroes(lw.sections.IconLayer);
    l.class_name_parts = c.parts;
    l.class_major = c.version[0];
    l.class_minor = c.version[1];
    l.class_fix = c.version[2];
    l.class_build = c.version[3];
    const inner: Cursor = .{ .d = r.d[0..c.end], .base = r.base, .at = r.at };
    var q = inner;
    l.unknown_0 = @bitCast(try q.int(.be32));
    l.unknown_4 = @bitCast(try q.int(.be32));
    const len = try q.int(.be32);
    try q.need(len);
    const p = try picture(&q, len);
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
    l.name = .of(try q.counted());
    l.end_unknown_0 = try q.int(.u8);
    l.end_unknown_1 = try q.int(.u8);
    l.end_unknown_2 = try q.int(.be16);
    if (q.at != c.end) return error.Fault;
    r.at = c.end;
    return l;
}

pub fn frame(b: *Builder, d: []const u8, base: u32) error{OutOfMemory}!?u32 {
    const m = b.mark();
    return frameRows(b, d, base) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        b.restore(m);
        return null;
    };
}

fn frameRows(b: *Builder, d: []const u8, base: u32) Error!u32 {
    var r: Cursor = .{ .d = d, .base = base };
    const end = std.mem.findScalar(u8, d, carriage_return) orelse return error.Fault;
    if (end == 0 or end + 1 >= d.len or d[end + 1] != 0) return error.Fault;
    for (d[0..end]) |c| if (c < ' ' or c > '~') return error.Fault;
    var e: lw.sections.IconEdit = std.mem.zeroes(lw.sections.IconEdit);
    e.version = .of(try r.span(end));
    r.at = end + 2;
    const c = try class(b, &r);
    if (c.end != d.len) return error.Fault;
    e.class_name_parts = c.parts;
    e.class_major = c.version[0];
    e.class_minor = c.version[1];
    e.class_fix = c.version[2];
    e.class_build = c.version[3];
    e.data_unknown_0 = try r.int(.be16);
    e.data_unknown_2 = try r.int(.be16);
    const magic = try r.span(path_magic.len);
    if (!std.mem.eql(u8, d[magic.at - base ..][0..path_magic.len], path_magic)) return error.Fault;
    const path_len = try r.int(.be32);
    try r.need(path_len);
    const path_end = r.at + path_len;
    e.path_type = try r.int(.be16);
    const components = try r.int(.be16);
    e.path_components = .{ .first = .of(b.tables.text.items.len), .count = components };
    for (0..components) |_| {
        const n = try r.int(.u8);
        try b.tables.text.append(gpa, .{ .text = .of(try r.span(n)) });
    }
    if (r.at != path_end) return error.Fault;
    e.composite = .of(try r.counted());
    const layers = try r.int(.be32);
    if (layers > d.len) return error.Fault;
    e.layers = .{ .first = .of(b.tables.icon_layer.items.len), .count = layers };
    for (0..layers) |_| try b.tables.icon_layer.append(gpa, try layer(b, &r));
    e.texts = .{ .first = .of(b.tables.text.items.len), .count = trailer_texts };
    for (0..trailer_texts) |_| try b.tables.text.append(gpa, .{ .text = .of(try r.counted()) });
    e.words = .{ .first = .of(b.tables.word.items.len), .count = trailer_words };
    for (0..trailer_words) |_| try b.tables.word.append(gpa, .{ .value = try r.int(.be32) });
    e.font = .of(try r.counted());
    e.end_bytes = .{ .first = .of(b.tables.word.items.len), .count = trailer_bytes };
    for (0..trailer_bytes) |_| try b.tables.word.append(gpa, .{ .value = try r.int(.u8) });
    if (r.at != d.len) return error.Fault;
    const row: u32 = @intCast(b.tables.icon_edit.items.len);
    try b.tables.icon_edit.append(gpa, e);
    return row;
}

const Rows = struct {
    view: *const types.View,
    edits: []const lw.sections.IconEdit,
    layers: []const lw.sections.IconLayer,
};

fn putClass(tb: Rows, out: *BodyWriter, parts: lw.fields.Run(.text), version: [version_halves]u16) error{ OutOfMemory, Invalid }!usize {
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

fn putPicture(tb: Rows, out: *BodyWriter, l: lw.sections.IconLayer, row: u32) error{ OutOfMemory, Invalid }!void {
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

pub fn encode(tb: Rows, row: u32, out: *BodyWriter) error{ OutOfMemory, Invalid }!void {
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
