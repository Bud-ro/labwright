const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const types = @import("types.zig");
const Builder = doc_file.Builder;
const Span = rows.Span;
const gpa = doc_file.gpa;
const Out = types.Out;

pub const tag_name = "NI_IconEditor";

const word = 4;
const half = 2;
const carriage_return = 0x0d;
const class_levels = 1;
const name_align = 4;
const version_halves = 4;
const path_magic = "PTH0";
const trailer_texts = 4;
const trailer_words = 4;
const trailer_bytes = 5;
const instruction_head = half + word;
const pixmap_head = word + 4 * half + half + 2 * word + half;

pub const PictureForm = enum(u32) { other, pixmap, masked };

const Opcode = enum(u16) { pixmap = 0x1d, masked = 0x28 };

const R = struct {
    d: []const u8,
    base: u32,
    at: usize,

    fn need(r: *const R, n: usize) bool {
        return n <= r.d.len - r.at;
    }
    fn byte(r: *R) ?u8 {
        if (!r.need(1)) return null;
        r.at += 1;
        return r.d[r.at - 1];
    }
    fn be16(r: *R) ?u16 {
        if (!r.need(half)) return null;
        r.at += half;
        return std.mem.readInt(u16, r.d[r.at - half ..][0..half], .big);
    }
    fn be32(r: *R) ?u32 {
        if (!r.need(word)) return null;
        r.at += word;
        return std.mem.readInt(u32, r.d[r.at - word ..][0..word], .big);
    }
    fn span(r: *R, n: usize) ?Span {
        if (!r.need(n)) return null;
        r.at += n;
        return .{ .at = r.base + @as(u32, @intCast(r.at - n)), .len = @intCast(n) };
    }
    fn counted(r: *R) ?Span {
        const n = r.be32() orelse return null;
        return r.span(n);
    }
};

const Class = struct { first: u32, count: u32, version: [version_halves]u16, end: usize };

fn class(b: *Builder, r: *R) error{OutOfMemory}!?Class {
    const start = r.at;
    if ((r.be32() orelse return null) != class_levels) return null;
    const total = r.byte() orelse return null;
    const names = r.at;
    const first: u32 = @intCast(b.text.items.len);
    while (true) {
        const n = r.byte() orelse return null;
        if (n == 0) break;
        try b.text.append(gpa, .{ .text = r.span(n) orelse return null });
    }
    if (r.at - names != total or b.text.items.len == first) return null;
    while ((r.at - start) % name_align != 0) if ((r.byte() orelse return null) != 0) return null;
    var c: Class = .{ .first = first, .count = @as(u32, @intCast(b.text.items.len)) - first, .version = undefined, .end = 0 };
    for (&c.version) |*v| v.* = r.be16() orelse return null;
    const len = r.be32() orelse return null;
    if (!r.need(len)) return null;
    c.end = r.at + len;
    return c;
}

const Picture = struct { form: PictureForm, top: i16 = 0, left: i16 = 0, bottom: i16 = 0, right: i16 = 0, depth: u16 = 0, unknown20: u32 = 0, unknown24: u32 = 0, unknown28: u16 = 0, pixels: Span = .empty, mask: Span = .empty, picture: Span = .empty };

fn picture(r: *R, len: usize) ?Picture {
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

fn layer(b: *Builder, r: *R) error{OutOfMemory}!?rows.IconLayer {
    const c = (try class(b, r)) orelse return null;
    var l: rows.IconLayer = std.mem.zeroes(rows.IconLayer);
    l.class_name_parts_first = c.first;
    l.class_name_parts_count = c.count;
    l.class_major = c.version[0];
    l.class_minor = c.version[1];
    l.class_fix = c.version[2];
    l.class_build = c.version[3];
    const inner: R = .{ .d = r.d[0..c.end], .base = r.base, .at = r.at };
    var q = inner;
    l.unknown_0 = @bitCast(q.be32() orelse return null);
    l.unknown_4 = @bitCast(q.be32() orelse return null);
    const len = q.be32() orelse return null;
    if (!q.need(len)) return null;
    const p = picture(&q, len) orelse return null;
    l.picture_form = @backingInt(p.form);
    l.rect_top = p.top;
    l.rect_left = p.left;
    l.rect_bottom = p.bottom;
    l.rect_right = p.right;
    l.depth = p.depth;
    l.picture_unknown_20 = p.unknown20;
    l.picture_unknown_24 = p.unknown24;
    l.picture_unknown_28 = p.unknown28;
    l.pixels = p.pixels;
    l.mask = p.mask;
    l.picture = p.picture;
    l.name = q.counted() orelse return null;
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
    var r: R = .{ .d = d, .base = base, .at = 0 };
    const end = std.mem.indexOfScalar(u8, d, carriage_return) orelse return null;
    if (end == 0 or end + 1 >= d.len or d[end + 1] != 0) return null;
    for (d[0..end]) |c| if (c < ' ' or c > '~') return null;
    var e: rows.IconEdit = std.mem.zeroes(rows.IconEdit);
    e.version = r.span(end).?;
    r.at = end + 2;
    const c = (try class(b, &r)) orelse return null;
    if (c.end != d.len) return null;
    e.class_name_parts_first = c.first;
    e.class_name_parts_count = c.count;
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
    e.path_components_first = @intCast(b.text.items.len);
    for (0..components) |_| {
        const n = r.byte() orelse return null;
        try b.text.append(gpa, .{ .text = r.span(n) orelse return null });
    }
    if (r.at != path_end) return null;
    e.path_components_count = components;
    e.composite = r.counted() orelse return null;
    const layers = r.be32() orelse return null;
    if (layers > d.len) return null;
    e.layers_first = @intCast(b.icon_layer.items.len);
    for (0..layers) |_| try b.icon_layer.append(gpa, (try layer(b, &r)) orelse return null);
    e.layers_count = layers;
    e.texts_first = @intCast(b.text.items.len);
    for (0..trailer_texts) |_| try b.text.append(gpa, .{ .text = r.counted() orelse return null });
    e.texts_count = trailer_texts;
    e.words_first = @intCast(b.word.items.len);
    for (0..trailer_words) |_| try b.word.append(gpa, .{ .value = r.be32() orelse return null });
    e.words_count = trailer_words;
    e.font = r.counted() orelse return null;
    e.end_bytes_first = @intCast(b.word.items.len);
    for (0..trailer_bytes) |_| try b.word.append(gpa, .{ .value = r.byte() orelse return null });
    e.end_bytes_count = trailer_bytes;
    if (r.at != d.len) return null;
    const row: u32 = @intCast(b.icon_edit.items.len);
    try b.icon_edit.append(gpa, e);
    return row;
}

pub const Tables = struct {
    v: *const types.View,
    edits: []const rows.IconEdit,
    layers: []const rows.IconLayer,
};

fn putClass(tb: Tables, out: *Out, first: u32, count: u32, version: [version_halves]u16) error{ OutOfMemory, Invalid }!usize {
    if (count == 0 or @as(u64, first) + count > tb.v.texts.len) return error.Invalid;
    const start = out.at();
    try types.put32(out, class_levels);
    var total: usize = 1;
    for (tb.v.texts[first..][0..count]) |t| total += 1 + t.text.len;
    if (total > std.math.maxInt(u8)) return error.Invalid;
    try out.append(gpa, @intCast(total));
    for (tb.v.texts[first..][0..count], first..) |t, i| {
        if (t.text.len == 0 or t.text.len > std.math.maxInt(u8)) return error.Invalid;
        const at = out.at();
        try out.append(gpa, @intCast(t.text.len));
        try out.appendSlice(gpa, tb.v.bytesOf(t.text));
        try out.mark(.text, @intCast(i), at);
    }
    try out.append(gpa, 0);
    try out.appendNTimes(gpa, 0, (name_align - (out.at() - start) % name_align) % name_align);
    for (version) |v| try types.put16(out, v);
    const len_at = out.at();
    try types.put32(out, 0);
    return len_at;
}

fn patchLength(out: *Out, len_at: usize) void {
    std.mem.writeInt(u32, out.list.items[len_at..][0..word], @intCast(out.at() - len_at - word), .big);
}

fn putPicture(tb: Tables, out: *Out, l: rows.IconLayer, row: u32) error{ OutOfMemory, Invalid }!void {
    const form: PictureForm = std.enums.fromInt(PictureForm, l.picture_form) orelse return error.Invalid;
    if (form == .other) {
        try types.put32(out, l.picture.len);
        try out.appendSlice(gpa, tb.v.bytesOf(l.picture));
        try out.markField(.icon_layer, row, "picture", out.at() - l.picture.len);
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
    try out.appendSlice(gpa, tb.v.bytesOf(l.pixels));
    try out.markField(.icon_layer, row, "pixels", out.at() - l.pixels.len);
    try out.appendSlice(gpa, tb.v.bytesOf(l.mask));
    try out.markField(.icon_layer, row, "mask", out.at() - l.mask.len);
}

pub fn encode(tb: Tables, row: u32, out: *Out) error{ OutOfMemory, Invalid }!void {
    if (row >= tb.edits.len) return error.Invalid;
    const e = tb.edits[row];
    const start = out.at();
    try out.appendSlice(gpa, tb.v.bytesOf(e.version));
    try out.append(gpa, carriage_return);
    try out.append(gpa, 0);
    const len_at = try putClass(tb, out, e.class_name_parts_first, e.class_name_parts_count, .{ e.class_major, e.class_minor, e.class_fix, e.class_build });
    try types.put16(out, e.data_unknown_0);
    try types.put16(out, e.data_unknown_2);
    try out.appendSlice(gpa, path_magic);
    if (@as(u64, e.path_components_first) + e.path_components_count > tb.v.texts.len) return error.Invalid;
    var path_len: usize = 2 * half;
    for (tb.v.texts[e.path_components_first..][0..e.path_components_count]) |t| path_len += 1 + t.text.len;
    try types.put32(out, @intCast(path_len));
    try types.put16(out, e.path_type);
    try types.put16(out, e.path_components_count);
    for (tb.v.texts[e.path_components_first..][0..e.path_components_count], e.path_components_first..) |t, i| {
        if (t.text.len > std.math.maxInt(u8)) return error.Invalid;
        const at = out.at();
        try out.append(gpa, @intCast(t.text.len));
        try out.appendSlice(gpa, tb.v.bytesOf(t.text));
        try out.mark(.text, @intCast(i), at);
    }
    try types.put32(out, e.composite.len);
    try out.appendSlice(gpa, tb.v.bytesOf(e.composite));
    if (@as(u64, e.layers_first) + e.layers_count > tb.layers.len) return error.Invalid;
    try types.put32(out, e.layers_count);
    for (tb.layers[e.layers_first..][0..e.layers_count], e.layers_first..) |l, i| {
        const at = out.at();
        const layer_len_at = try putClass(tb, out, l.class_name_parts_first, l.class_name_parts_count, .{ l.class_major, l.class_minor, l.class_fix, l.class_build });
        try types.put32(out, @bitCast(l.unknown_0));
        try types.put32(out, @bitCast(l.unknown_4));
        try putPicture(tb, out, l, @intCast(i));
        try types.put32(out, l.name.len);
        try out.appendSlice(gpa, tb.v.bytesOf(l.name));
        try out.markField(.icon_layer, @intCast(i), "name", out.at() - l.name.len);
        try out.append(gpa, l.end_unknown_0);
        try out.append(gpa, l.end_unknown_1);
        try types.put16(out, l.end_unknown_2);
        patchLength(out, layer_len_at);
        try out.mark(.icon_layer, @intCast(i), at);
    }
    if (e.texts_count != trailer_texts or e.words_count != trailer_words or e.end_bytes_count != trailer_bytes) return error.Invalid;
    if (@as(u64, e.texts_first) + e.texts_count > tb.v.texts.len) return error.Invalid;
    if (@as(u64, e.words_first) + e.words_count > tb.v.words.len or @as(u64, e.end_bytes_first) + e.end_bytes_count > tb.v.words.len) return error.Invalid;
    for (tb.v.texts[e.texts_first..][0..e.texts_count], e.texts_first..) |t, i| {
        const at = out.at();
        try types.put32(out, t.text.len);
        try out.appendSlice(gpa, tb.v.bytesOf(t.text));
        try out.mark(.text, @intCast(i), at);
    }
    for (tb.v.words[e.words_first..][0..e.words_count], e.words_first..) |w, i| {
        const at = out.at();
        try types.put32(out, w.value);
        try out.mark(.word, @intCast(i), at);
    }
    try types.put32(out, e.font.len);
    try out.appendSlice(gpa, tb.v.bytesOf(e.font));
    for (tb.v.words[e.end_bytes_first..][0..e.end_bytes_count], e.end_bytes_first..) |w, i| {
        const at = out.at();
        try out.append(gpa, @truncate(w.value));
        try out.mark(.word, @intCast(i), at);
    }
    patchLength(out, len_at);
    try out.mark(.icon_edit, row, start);
}
