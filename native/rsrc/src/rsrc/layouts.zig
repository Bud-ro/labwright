//! DRAFT: The grammars of the resources a document holds whole in one member: see `codec.zig`.

const std = @import("std");

const codec = @import("codec.zig");
const flat = @import("flat.zig");
const Image = @import("../model/pictures.zig").Image;
const info = @import("../model/info.zig");
const links = @import("links.zig");
const Listing = @import("../model/document.zig").Doc.Listing;
const Object = @import("../model/tree.zig").Object;
const Path = @import("../model/links.zig").Path;
const Picc = @import("../model/pictures.zig").Picc;
const pictures = @import("../model/pictures.zig");
const Slice = @import("../model/slice.zig").Slice;
const Variant = @import("../model/types.zig").Variant;

const font_table_version = "\x00\x01";
const predefined_fonts = "\x00\x03";
const font_len = 16;
const history_version = "\x00\x00\x00\x02";
const zero_word = "\x00\x00\x00\x00";

/// DRAFT: FTAB: a half-word 1, the platform, a half-word 3, the fonts after a half-word count, each a word
/// that places its name from the start of the body, 0 when it has none, and the rest of the font; then the
/// names as Pascal strings in the order of their fonts.
pub fn fonts(c: anytype, v: *info.Fonts) @TypeOf(c.*).Error!void {
    try c.constant(font_table_version);
    try c.int(u16, &v.platform);
    try c.constant(predefined_fonts);
    try c.list(u16, info.Fonts.Font, &v.items, font);
    const at = codec.at(c);
    var name_at = at;
    for (@constCast(v.items.items()), 0..) |*f, k| {
        const place_at = at - (v.items.len - k) * font_len;
        if (@TypeOf(c.*).reads) {
            const place = std.mem.readInt(u32, c.body[place_at..][0..4], .big);
            if (place == 0) continue;
            if (place != c.at) return error.Undecodable;
            try c.text(u8, &f.name);
            if (f.name.len == 0) return error.Undecodable;
        } else {
            if (f.name.len == 0) continue;
            std.mem.writeInt(u32, c.out.items[place_at..][0..4], @intCast(name_at), .big);
            try c.text(u8, &f.name);
            name_at = c.out.items.len;
        }
    }
}

fn font(c: anytype, f: *info.Fonts.Font) @TypeOf(c.*).Error!void {
    var place: u32 = 0;
    try c.int(u32, &place);
    if (@TypeOf(c.*).reads) f.name = .empty;
    try c.int(u16, &f.size);
    try c.int(u8, &f.unknown_6);
    try c.int(u8, &f.style);
    try c.int(info.Fonts.Font.Weight, &f.weight);
    try c.int(u16, &f.cell_height);
    try c.int(u16, &f.unknown_12);
    try c.int(u16, &f.unknown_14);
}

/// DRAFT: HIST: a word 2, the flags, the revision, a zero word, a word, a rect as four half-words, two zero
/// words and a word.
pub fn history(c: anytype, v: *info.History) @TypeOf(c.*).Error!void {
    try c.constant(history_version);
    try c.int(u32, &v.flags);
    try c.int(u32, &v.revision);
    try c.constant(zero_word);
    try c.int(u32, &v.unknown_16);
    try c.int(i16, &v.unknown_rect.top);
    try c.int(i16, &v.unknown_rect.left);
    try c.int(i16, &v.unknown_rect.bottom);
    try c.int(i16, &v.unknown_rect.right);
    try c.constant(zero_word ++ zero_word);
    try c.int(u32, &v.unknown_36);
}

/// DRAFT: TRec: three words, a rect as four half-words, thirteen words, then texts to the end of the body,
/// each after a word that counts its bytes.
pub fn textRecord(c: anytype, v: *info.TextRecord) @TypeOf(c.*).Error!void {
    for ([_]*u32{ &v.unknown_0, &v.unknown_4, &v.unknown_8 }) |w| try c.int(u32, w);
    try c.int(i16, &v.bounds.top);
    try c.int(i16, &v.bounds.left);
    try c.int(i16, &v.bounds.bottom);
    try c.int(i16, &v.bounds.right);
    for (&v.unknown_20) |*w| try c.int(u32, w);
    for (&v.unknown_36) |*w| try c.int(u32, w);
    for (&v.unknown_44) |*w| try c.int(u32, w);
    const n = if (@TypeOf(c.*).reads) countedTexts(c.body[c.at..]) else v.runs.len;
    try c.many(n, Slice(u8), &v.runs, countedText);
}

/// DRAFT: How many texts, each after a big-endian word that counts its bytes, `bytes` begins with.
fn countedTexts(bytes: []const u8) usize {
    var at: usize = 0;
    var n: usize = 0;
    while (bytes.len - at >= 4) : (n += 1) {
        const len = std.mem.readInt(u32, bytes[at..][0..4], .big);
        if (len > bytes.len - at - 4) return n + 1;
        at += 4 + len;
    }
    return n;
}

/// DRAFT: A text after a word that counts its bytes.
pub fn countedText(c: anytype, v: *Slice(u8)) @TypeOf(c.*).Error!void {
    try c.text(u32, v);
}

const text_unit = 32;

/// DRAFT: A text after a word that counts its bytes, then, where it is padded, zero bytes up to a multiple of 32.
pub fn storedText(c: anytype, v: *info.StoredText) @TypeOf(c.*).Error!void {
    const start = codec.at(c);
    try countedText(c, &v.text);
    if (@TypeOf(c.*).reads) {
        v.padded = c.at != c.body.len;
        if (v.padded and ((c.body.len - start - 4) % text_unit != 0 or !std.mem.allEqual(u8, c.body[c.at..], 0))) return error.Undecodable;
        c.at = c.body.len;
    } else if (v.padded) {
        const over = (c.out.items.len - start - 4) % text_unit;
        if (over != 0) try c.out.appendNTimes(c.gpa, 0, text_unit - over);
    }
}

/// DRAFT: A little-endian word.
pub fn littleWord(c: anytype, v: *u32) @TypeOf(c.*).Error!void {
    try c.little(u32, v);
}

/// DRAFT: COUT: a word 1, then two words.
pub fn cout(c: anytype, v: *[2]u32) @TypeOf(c.*).Error!void {
    try c.constant("\x00\x00\x00\x01");
    for (v) |*w| try c.int(u32, w);
}

/// DRAFT: GTMI: pairs of words after a word that counts them.
pub fn wordPairs(c: anytype, v: *Slice(info.WordPair)) @TypeOf(c.*).Error!void {
    try c.list(u32, info.WordPair, v, wordPair);
}

fn wordPair(c: anytype, v: *info.WordPair) @TypeOf(c.*).Error!void {
    try c.int(u32, &v.unknown_0);
    try c.int(u32, &v.unknown_4);
}

/// DRAFT: VIMS: the half-words 0xffff and 0, then pairs of half-words after a half-word that counts them.
pub fn halfPairs(c: anytype, v: *Slice(info.HalfPair)) @TypeOf(c.*).Error!void {
    try c.constant("\xff\xff\x00\x00");
    try c.list(u16, info.HalfPair, v, halfPair);
}

fn halfPair(c: anytype, v: *info.HalfPair) @TypeOf(c.*).Error!void {
    try c.int(u16, &v.unknown_0);
    try c.int(u16, &v.unknown_2);
}

/// DRAFT: FPRT: a half-word, a zero half-word, then a rect as four half-words.
pub fn facadeRect(c: anytype, v: *info.FacadeRect) @TypeOf(c.*).Error!void {
    try c.int(u16, &v.unknown_0);
    try c.constant("\x00\x00");
    try c.int(i16, &v.bounds.top);
    try c.int(i16, &v.bounds.left);
    try c.int(i16, &v.bounds.bottom);
    try c.int(i16, &v.bounds.right);
}

/// DRAFT: STR: one Pascal string filling the body, else a flattened variant.
pub fn str(c: anytype, v: *info.Str) @TypeOf(c.*).Error!void {
    if (@TypeOf(c.*).reads) v.kind = if (c.body.len != 0 and c.body[0] == c.body.len - 1) .text else .variant;
    switch (v.kind) {
        .text => try c.text(u8, &v.as.text),
        .variant => {
            if (@TypeOf(c.*).reads) v.as = .{ .variant = try c.arena.create(Variant) };
            try flat.variant(c, @constCast(v.as.variant), 0);
        },
    }
}

/// DRAFT: Big-endian words to the end of the body, which may be none.
pub fn allWords(c: anytype, v: *Slice(u32)) @TypeOf(c.*).Error!void {
    try words(c, v);
}

/// DRAFT: A text after a byte that counts its bytes.
pub fn pascalText(c: anytype, v: *Slice(u8)) @TypeOf(c.*).Error!void {
    try c.text(u8, v);
}

/// DRAFT: Big-endian words to the end of the body.
pub fn words(c: anytype, v: *Slice(u32)) @TypeOf(c.*).Error!void {
    const n = if (@TypeOf(c.*).reads) (c.body.len - c.at) / 4 else v.len;
    try c.many(n, u32, v, word);
}

fn word(c: anytype, v: *u32) @TypeOf(c.*).Error!void {
    try c.int(u32, v);
}

/// DRAFT: Pairs of texts after a word that counts the pairs, each text after a word that counts its bytes.
pub fn symbols(c: anytype, v: *Slice(info.Symbol)) @TypeOf(c.*).Error!void {
    try c.list(u32, info.Symbol, v, symbol);
}

fn symbol(c: anytype, v: *info.Symbol) @TypeOf(c.*).Error!void {
    try countedText(c, &v.name);
    try countedText(c, &v.value);
}

// TODO: the tags of a file before LabVIEW 8.0, each value a word that counts its bytes with itself, a type and a
// value, are not decoded.
/// DRAFT: VITS: the tags after a word that counts them, each a name after a word that counts its bytes, then a
/// flattened variant, from LabVIEW 15.0 after a word that counts its bytes.
pub fn tags(c: anytype, v: *Slice(info.NamedValue)) @TypeOf(c.*).Error!void {
    if (!c.atLeast(8, 0, 0)) return @TypeOf(c.*).refused;
    try c.list(u32, info.NamedValue, v, tag);
}

/// DRAFT: FPTS and BDTS: the objects after a word that counts them, each named by its oid, then its tags after a word
/// that counts them, as VITS holds tags.
pub fn objectTags(c: anytype, v: *Slice(info.ObjectTags)) @TypeOf(c.*).Error!void {
    if (!c.atLeast(8, 0, 0)) return @TypeOf(c.*).refused;
    try c.list(u32, info.ObjectTags, v, objectTag);
}

fn objectTag(c: anytype, v: *info.ObjectTags) @TypeOf(c.*).Error!void {
    try c.object(&v.object);
    try c.list(u32, info.NamedValue, &v.tags, tag);
}

/// DRAFT: HBUF: texts to the end of the body, each after a word that counts its bytes.
pub fn countedTextList(c: anytype, v: *Slice(Slice(u8))) @TypeOf(c.*).Error!void {
    const n = if (@TypeOf(c.*).reads) countedTexts(c.body[c.at..]) else v.len;
    try c.many(n, Slice(u8), v, countedText);
}

/// DRAFT: HBIN: a word 1, then entries of five words after a word that counts them.
pub fn hbin(c: anytype, v: *Slice(info.HbinEntry)) @TypeOf(c.*).Error!void {
    try c.constant("\x00\x00\x00\x01");
    try c.list(u32, info.HbinEntry, v, hbinEntry);
}

fn hbinEntry(c: anytype, v: *info.HbinEntry) @TypeOf(c.*).Error!void {
    for (&v.unknown) |*w| try c.int(u32, w);
}

fn tag(c: anytype, t: *info.NamedValue) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    try c.text(u32, &t.name);
    var written = t.value;
    if (!C.reads) {
        if (t.icon_edit) |edit| written.value = .{ .kind = .bytes, .as = .{ .bytes = .of(try encodeIn(c, iconEdit, edit)) } };
    }
    const value = if (C.reads) &t.value else &written;
    if (c.atLeast(15, 0, 0)) try c.sized(Variant, value, topVariant) else try topVariant(c, value);
    if (!C.reads) return;
    t.icon_edit = null;
    if (!std.mem.eql(u8, t.name.items(), icon_edit_tag) or t.value.value.kind != .bytes) return;
    var r = c.*;
    r.body = t.value.value.as.bytes.items();
    r.at = 0;
    t.icon_edit = try codec.decodeIn(info.IconEdit, iconEdit, r) orelse return;
    t.value.value = .empty;
}

/// DRAFT: The bytes `grammar` writes of `v` with the settings of the writer `c`.
fn encodeIn(c: anytype, grammar: anytype, v: anytype) @TypeOf(c.*).Error![]u8 {
    return codec.encodeIn(grammar, .{ .gpa = c.gpa, .page = c.page, .version = c.version }, v);
}

const icon_edit_tag = "NI_IconEditor";
const edit_texts = 4;
const flat_class_levels = "\x00\x00\x00\x01";
const class_align = 4;

/// DRAFT: An icon edit: the editor's version in printable ASCII, a carriage return and a zero byte, then its class and,
/// after a word that counts their bytes, two half-words, a path, bytes after a word that counts them, the layers
/// after a word that counts them, four texts and the font after words that count their bytes, four words between
/// them, and five bytes.
fn iconEdit(c: anytype, v: *info.IconEdit) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    const n = if (C.reads) std.mem.findScalar(u8, c.body, '\r') orelse return C.refused else v.version.len;
    try c.run(n, &v.version);
    for (v.version.items()) |d| {
        if (!std.ascii.isPrint(d)) return C.refused;
    }
    try c.constant("\r\x00");
    try flatClass(c, &v.class, v, editData);
}

fn editData(c: anytype, v: *info.IconEdit) @TypeOf(c.*).Error!void {
    try c.int(u16, &v.unknown_0);
    try c.int(u16, &v.unknown_2);
    try links.path(c, &v.unknown_path);
    try c.bytes(u32, &v.composite);
    try c.list(u32, info.IconEdit.Layer, &v.layers, iconLayer);
    try c.many(edit_texts, Slice(u8), &v.texts, countedText);
    for (&v.unknown_words) |*w| try c.int(u32, w);
    try countedText(c, &v.font);
    for (&v.unknown_end) |*b| try c.int(u8, b);
}

fn iconLayer(c: anytype, v: *info.IconEdit.Layer) @TypeOf(c.*).Error!void {
    try flatClass(c, &v.class, v, layerData);
}

fn layerData(c: anytype, v: *info.IconEdit.Layer) @TypeOf(c.*).Error!void {
    try c.int(i32, &v.unknown_0);
    try c.int(i32, &v.unknown_4);
    try c.sized(info.IconEdit.Layer.Picture, &v.picture, iconPicture);
    try countedText(c, &v.name);
    try c.int(u8, &v.unknown_end_0);
    try c.int(u8, &v.unknown_end_1);
    try c.int(u16, &v.unknown_end_2);
}

/// DRAFT: An object of a LabVIEW class: a word 1, a byte that counts the bytes of the names, the names as Pascal
/// strings ended by a zero byte, zero bytes up to a multiple of four from the word, the version as four half-words,
/// then what `data` reads of `v` after a word that counts its bytes.
fn flatClass(c: anytype, class: *info.FlatClass, v: anytype, data: anytype) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    const start = codec.at(c);
    try c.constant(flat_class_levels);
    var total: u8 = 1;
    if (!C.reads) {
        for (class.names.items()) |name| total +|= @intCast(@min(1 + name.len, std.math.maxInt(u8)));
    }
    try c.int(u8, &total);
    const names_at = codec.at(c);
    const n = if (C.reads) pascalsIn(c.body[c.at..@min(c.body.len, c.at + total - 1)]) orelse return C.refused else class.names.len;
    try c.many(n, Slice(u8), &class.names, codec.pascal);
    try c.constant("\x00");
    if (class.names.len == 0 or codec.at(c) - names_at != total) return C.refused;
    const over = (codec.at(c) - start) % class_align;
    const zeros: [class_align]u8 = @splat(0);
    if (over != 0) try c.constant(zeros[0 .. class_align - over]);
    for ([_]*u16{ &class.major, &class.minor, &class.fix, &class.build }) |h| try c.int(u16, h);
    try c.sized(@TypeOf(v.*), v, data);
}

/// DRAFT: How many Pascal strings fill `bytes`; null where they do not end with it.
fn pascalsIn(bytes: []const u8) ?usize {
    var at: usize = 0;
    var n: usize = 0;
    while (at < bytes.len) : (n += 1) at += 1 + @as(usize, bytes[at]);
    return if (at == bytes.len) n else null;
}

const pixmap_opcode = 0x1d;
const masked_opcode = 0x28;
const instruction_len = 6;
const pixmap_head_len = 24;

/// DRAFT: The form of the picture `bytes` hold: one drawing instruction, an opcode 0x1d or 0x28 and a word that counts
/// the bytes after it, then a word that counts the pixels' bytes and the head of a pixel map, the pixels, and for 0x28
/// a mask; else bytes not decoded.
fn pictureForm(bytes: []const u8) info.IconEdit.Layer.Picture.Form {
    if (bytes.len < instruction_len + pixmap_head_len) return .other;
    const op = std.mem.readInt(u16, bytes[0..2], .big);
    const body = std.mem.readInt(u32, bytes[2..6], .big);
    const pixels = std.mem.readInt(u32, bytes[6..10], .big);
    const room = bytes.len - instruction_len - pixmap_head_len;
    const form: info.IconEdit.Layer.Picture.Form = switch (op) {
        pixmap_opcode => .pixmap,
        masked_opcode => .masked,
        else => return .other,
    };
    if (body != bytes.len - instruction_len or pixels > room or (form == .pixmap and pixels != room)) return .other;
    return form;
}

fn iconPicture(c: anytype, v: *info.IconEdit.Layer.Picture) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (C.reads) v.* = .{ .form = pictureForm(c.body[c.at..]) };
    if (v.form == .other) return c.rest(&v.unknown);
    var op: u16 = if (v.form == .pixmap) pixmap_opcode else masked_opcode;
    try c.int(u16, &op);
    var body = std.math.cast(u32, pixmap_head_len + v.pixels.len + v.mask.len) orelse return C.refused;
    try c.int(u32, &body);
    var pixels: u32 = @intCast(v.pixels.len);
    try c.int(u32, &pixels);
    try c.int(i16, &v.bounds.top);
    try c.int(i16, &v.bounds.left);
    try c.int(i16, &v.bounds.bottom);
    try c.int(i16, &v.bounds.right);
    try c.int(u16, &v.depth);
    try c.int(u32, &v.unknown_20);
    try c.int(u32, &v.unknown_24);
    try c.int(u16, &v.unknown_28);
    try c.run(pixels, &v.pixels);
    try c.rest(&v.mask);
    if (v.form == .pixmap and v.mask.len != 0) return C.refused;
}

fn topVariant(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try flat.variant(c, v, 0);
}

/// DRAFT: An entry of the directory of an LLB: the member's id and name, and what it lists of it.
pub const Listed = struct { id: i32, name: Slice(u8), listing: Listing };

/// DRAFT: ADir: a zero word, the characters adir, a word 2 and two zero words, then the entries after a word that
/// counts them, each the member's id, its kind, a version, a word, two zero words, two words and the member's name as
/// a Pascal string, then zero bytes up to a multiple of four.
pub fn directory(c: anytype, v: *Slice(Listed)) @TypeOf(c.*).Error!void {
    try c.constant("\x00\x00\x00\x00adir\x00\x00\x00\x02\x00\x00\x00\x00\x00\x00\x00\x00");
    try c.list(u32, Listed, v, listed);
}

fn listed(c: anytype, v: *Listed) @TypeOf(c.*).Error!void {
    try c.int(i32, &v.id);
    try c.int([4]u8, &v.listing.kind);
    try c.int(@TypeOf(v.listing.version), &v.listing.version);
    try c.int(u32, &v.listing.unknown_12);
    try c.constant(zero_word ++ zero_word);
    try c.int(u32, &v.listing.unknown_24);
    try c.int(u32, &v.listing.unknown_28);
    try codec.pascal(c, &v.name);
    try c.pad(4);
}

/// DRAFT: One byte.
pub fn byte(c: anytype, v: *u8) @TypeOf(c.*).Error!void {
    try c.int(u8, v);
}

/// DRAFT: LPTH: paths after a word that counts them.
pub fn paths(c: anytype, v: *Slice(Path)) @TypeOf(c.*).Error!void {
    try c.list(u32, Path, v, links.path);
}

/// DRAFT: Pascal strings after a word that counts them.
pub fn pascalTexts(c: anytype, v: *Slice(Slice(u8))) @TypeOf(c.*).Error!void {
    try c.list(u32, Slice(u8), v, codec.pascal);
}

/// DRAFT: Pascal strings after a half-word that counts them.
pub fn shortPascalTexts(c: anytype, v: *Slice(Slice(u8))) @TypeOf(c.*).Error!void {
    try c.list(u16, Slice(u8), v, codec.pascal);
}

/// DRAFT: Sixteen-byte digests to the end of the body.
pub fn digests(c: anytype, v: *Slice([16]u8)) @TypeOf(c.*).Error!void {
    const n = if (@TypeOf(c.*).reads) (c.body.len - c.at) / 16 else v.len;
    try c.many(n, [16]u8, v, digest);
}

/// DRAFT: Objects named by their oids as words to the end of the body.
pub fn objects(c: anytype, v: *Slice(*const Object)) @TypeOf(c.*).Error!void {
    const n = if (@TypeOf(c.*).reads) (c.body.len - c.at) / 4 else v.len;
    try c.many(n, *const Object, v, object);
}

fn object(c: anytype, v: **const Object) @TypeOf(c.*).Error!void {
    try c.object(v);
}

pub fn word32(c: anytype, v: *u32) @TypeOf(c.*).Error!void {
    try c.int(u32, v);
}

/// DRAFT: A value whose member `bytes` or `file` holds the whole body.
pub fn whole(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.rest(if (@hasField(@TypeOf(v.*), "file")) &v.file else &v.bytes);
}

const png_signature = "\x89PNG\r\n\x1a\n";
const png_end = "IEND";
const image_head = 16;
const image_lengths = 22;
const padded = 0xff;
const chunk_overhead = 12;

/// DRAFT: DSIM: a zero word, the width, height and depth as half-words, a zero half-word, the length of the
/// body less 16 as a word, a half-word, the length of the body less 22 as a word, a word, a zero word, the width,
/// height and depth again, a zero word, a word, a half-word and, where that is 0xff, another; then a PNG file to
/// its IEND chunk or the pixels of a raster, and the rest of the body.
pub fn image(c: anytype, v: *Image) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    const start = codec.at(c);
    try c.constant(zero_word);
    try size(c, v);
    try c.constant("\x00\x00");
    const len_at = codec.at(c);
    var lengths: [2]u32 = @splat(0);
    try c.int(u32, &lengths[0]);
    try c.int(u16, &v.unknown_16);
    try c.int(u32, &lengths[1]);
    try c.int(u32, &v.unknown_22);
    try c.constant(zero_word);
    try size(c, v);
    try c.constant(zero_word);
    try c.int(u32, &v.unknown_40);
    try c.int(u16, &v.unknown_44);
    if (C.reads) v.unknown_46 = 0;
    if (v.unknown_44 == padded) try c.int(u16, &v.unknown_46) else if (v.unknown_46 != 0) return C.refused;
    if (C.reads) {
        if (lengths[0] != c.body.len - start - image_head or lengths[1] != c.body.len - start - image_lengths) return C.refused;
        const png = c.body.len - c.at >= png_signature.len and std.mem.eql(u8, c.body[c.at..][0..png_signature.len], png_signature);
        v.form = if (png) .png else .raster;
        try c.run(if (png) try pngLen(c.body[c.at..]) else v.unknown_22, &v.data);
    } else {
        if (v.form == .raster and v.data.len != v.unknown_22) return C.refused;
        try c.rest(&v.data);
    }
    try c.rest(&v.unknown);
    if (!C.reads) {
        const total = c.out.items.len - start;
        std.mem.writeInt(u32, c.out.items[len_at..][0..4], std.math.cast(u32, total - image_head) orelse return C.refused, .big);
        std.mem.writeInt(u32, c.out.items[len_at + 6 ..][0..4], @intCast(total - image_lengths), .big);
    }
}

fn size(c: anytype, v: *Image) @TypeOf(c.*).Error!void {
    const was = .{ v.width, v.height, v.depth };
    try c.int(u16, &v.width);
    try c.int(u16, &v.height);
    try c.int(u16, &v.depth);
    if (@TypeOf(c.*).reads and codec.at(c) > image_head and !std.meta.eql(was, .{ v.width, v.height, v.depth })) return error.Undecodable;
}

/// DRAFT: The length of the PNG file that `bytes` begin with: its signature and its chunks to its IEND chunk.
fn pngLen(bytes: []const u8) error{Undecodable}!usize {
    var at: usize = png_signature.len;
    while (bytes.len - at >= chunk_overhead) {
        const len = std.mem.readInt(u32, bytes[at..][0..4], .big);
        const kind = bytes[at + 4 ..][0..4];
        if (len > bytes.len - at - chunk_overhead) return error.Undecodable;
        at += chunk_overhead + len;
        if (std.mem.eql(u8, kind, png_end)) return at;
    }
    return error.Undecodable;
}

/// DRAFT: PICC: six half-words.
pub fn picc(c: anytype, v: *Picc) @TypeOf(c.*).Error!void {
    for (&v.unknown) |*h| try c.int(u16, h);
}

/// DRAFT: PRT: the page setup: little-endian words and half-words, a zero word at 0, 16 and 24, 28 zero bytes at
/// 48 and 8 at 120, then big-endian words to the end of the body.
pub fn pageSetup(c: anytype, v: *info.PageSetup) @TypeOf(c.*).Error!void {
    try c.constant(zero_word);
    for ([_]*u32{ &v.unknown_4, &v.unknown_8, &v.unknown_12 }) |w| try c.little(u32, w);
    try c.constant(zero_word);
    try c.little(u16, &v.printable_height_pixels);
    try c.little(u16, &v.printable_width_pixels);
    try c.constant(zero_word);
    try c.little(u16, &v.printable_height_points);
    try c.little(u16, &v.printable_width_points);
    try c.little(u32, &v.pixels_per_point);
    try c.little(u32, &v.unknown_36);
    try c.int(u32, &v.unknown_40);
    try c.int(u32, &v.unknown_44);
    try c.constant(&@as([28]u8, @splat(0)));
    for (&v.unknown_76) |*w| try c.little(u32, w);
    for (&v.margins) |*w| try c.little(u32, w);
    try c.little(u32, &v.unknown_108);
    for (&v.unknown_112) |*h| try c.little(u16, h);
    var half: u32 = @bitCast(v.unknown_116);
    try c.little(u32, &half);
    if (@TypeOf(c.*).reads) v.unknown_116 = @bitCast(half);
    try c.constant(zero_word ++ zero_word);
    try words(c, &v.unknown_tail);
}

/// DRAFT: Little-endian half-words after a little-endian half-word that counts them.
pub fn littleHalves(c: anytype, v: *Slice(u16)) @TypeOf(c.*).Error!void {
    var n: u16 = if (@TypeOf(c.*).reads) 0 else @intCast(v.len);
    try c.little(u16, &n);
    try c.many(n, u16, v, littleHalf);
}

fn littleHalf(c: anytype, v: *u16) @TypeOf(c.*).Error!void {
    try c.little(u16, v);
}

/// DRAFT: NUID: a word that counts the words after it, a zero word, then objects named by their oids.
pub fn objectList(c: anytype, v: *Slice(*const Object)) @TypeOf(c.*).Error!void {
    var n: u32 = if (@TypeOf(c.*).reads) 0 else @intCast(v.len + 1);
    try c.int(u32, &n);
    if (n == 0) return @TypeOf(c.*).refused;
    try c.constant(zero_word);
    try c.many(n - 1, *const Object, v, object);
}

/// DRAFT: SUID and BNID: a word that counts the words after it, two zero words, then pairs of an object named by its
/// oid and a word.
pub fn numberedObjects(c: anytype, v: *Slice(info.NumberedObject)) @TypeOf(c.*).Error!void {
    var n: u32 = if (@TypeOf(c.*).reads) 0 else @intCast(2 * v.len + 2);
    try c.int(u32, &n);
    if (n < 2 or n % 2 != 0) return @TypeOf(c.*).refused;
    try c.constant(zero_word ++ zero_word);
    try c.many(n / 2 - 1, info.NumberedObject, v, numberedObject);
}

fn numberedObject(c: anytype, v: *info.NumberedObject) @TypeOf(c.*).Error!void {
    try c.object(&v.object);
    try c.int(u32, &v.number);
}

/// DRAFT: BKMK: the numbered bookmarks after a word that counts them, then the bookmarks after one; each a number,
/// in the first list, then the label named by its oid and the name after a word that counts its bytes.
pub fn bookmarks(c: anytype, v: *info.Bookmarks) @TypeOf(c.*).Error!void {
    try c.list(u32, info.Bookmarks.Numbered, &v.unknown_numbered, numberedBookmark);
    try c.list(u32, info.Bookmarks.Bookmark, &v.items, bookmark);
}

fn numberedBookmark(c: anytype, v: *info.Bookmarks.Numbered) @TypeOf(c.*).Error!void {
    try c.int(u32, &v.number);
    try bookmark(c, &v.bookmark);
}

fn bookmark(c: anytype, v: *info.Bookmarks.Bookmark) @TypeOf(c.*).Error!void {
    try c.object(&v.label);
    try countedText(c, &v.name);
}

/// DRAFT: BFAL: records after a word that counts them, each two words and a byte.
pub fn bfal(c: anytype, v: *Slice(info.BfalRecord)) @TypeOf(c.*).Error!void {
    try c.list(u32, info.BfalRecord, v, bfalRecord);
}

fn bfalRecord(c: anytype, v: *info.BfalRecord) @TypeOf(c.*).Error!void {
    try c.int(u32, &v.unknown_0);
    try c.int(u32, &v.unknown_4);
    try c.int(u8, &v.unknown_8);
}

/// DRAFT: GCDI: records after a word that counts them, each a byte of its kind and, but for one that closes a scope,
/// a word.
pub fn gcdi(c: anytype, v: *Slice(info.GcdiRecord)) @TypeOf(c.*).Error!void {
    try c.list(u32, info.GcdiRecord, v, gcdiRecord);
}

fn gcdiRecord(c: anytype, v: *info.GcdiRecord) @TypeOf(c.*).Error!void {
    try c.int(info.GcdiRecord.Kind, &v.kind);
    switch (v.kind) {
        .item, .open => try c.int(u32, &v.word),
        .close => if (@TypeOf(c.*).reads) {
            v.word = 0;
        } else if (v.word != 0) return @TypeOf(c.*).refused,
        _ => return @TypeOf(c.*).refused,
    }
}

/// DRAFT: Thirteen bytes.
pub fn bytes13(c: anytype, v: *[13]u8) @TypeOf(c.*).Error!void {
    try c.int([13]u8, v);
}

/// DRAFT: Twenty bytes.
pub fn bytes20(c: anytype, v: *[20]u8) @TypeOf(c.*).Error!void {
    try c.int([20]u8, v);
}

/// DRAFT: Sixteen bytes of a digest.
pub fn digest(c: anytype, v: *[16]u8) @TypeOf(c.*).Error!void {
    try c.int([16]u8, v);
}

test fonts {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    const body = "\x00\x01\x00\x02\x00\x03\x00\x02" ++ "\x00\x00\x00\x28\x00\x0f\x04\x00\x00\x00\x00\x0f\x00\xd8\x00\xd5" ++ "\x00\x00\x00\x00\x80\x00\x84\x00\x80\x00\x00\x0f\x00\xd8\x00\xd5" ++ "\x04Sego";

    const v = (try codec.decode(info.Fonts, fonts, a, a, body, null, &texts, &fixups)).?;

    try std.testing.expectEqualStrings("Sego", v.items.items()[0].name.items());
    try std.testing.expectEqual(0, v.items.items()[1].name.len);
    try std.testing.expectEqualSlices(u8, body, try codec.encode(fonts, a, .windows_1252, null, v));
}

test textRecord {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    const body = @as([12]u8, @splat(0)) ++ "\x00\x01\x00\x02\x00\x03\x00\x04".* ++ @as([52]u8, @splat(0)) ++ "\x00\x00\x00\x02hi\x00\x00\x00\x00".*;

    const v = (try codec.decode(info.TextRecord, textRecord, a, a, &body, null, &texts, &fixups)).?;

    try std.testing.expectEqual(4, v.bounds.right);
    try std.testing.expectEqual(2, v.runs.len);
    try std.testing.expectEqualStrings("hi", v.runs.items()[0].items());
    try std.testing.expectEqualSlices(u8, &body, try codec.encode(textRecord, a, .windows_1252, null, v));
}

test image {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    const head = "\x00\x00\x00\x00\x00\x02\x00\x01\x00\x08\x00\x00";
    const raster = head ++ "\x00\x00\x00\x21\x00\x1d\x00\x00\x00\x1b\x00\x00\x00\x02\x00\x00\x00\x00\x00\x02\x00\x01\x00\x08\x00\x00\x00\x00\x00\xff\xff\xff\x00\x00" ++ "\x07\x09" ++ "\x01";
    const png = head ++ "\x00\x00\x00\x36\x00\x28\x00\x00\x00\x30\xff\xff\xfe\x00\x00\x00\x00\x00\x00\x02\x00\x01\x00\x08\x00\x00\x00\x00\x00\xff\xff\xff\x00\xff\x80\x00" ++ "\x89PNG\r\n\x1a\n\x00\x00\x00\x00IEND\x00\x00\x00\x00" ++ "\x05\x06";

    const r = (try codec.decode(Image, image, a, a, raster, null, &texts, &fixups)).?;
    const p = (try codec.decode(Image, image, a, a, png, null, &texts, &fixups)).?;

    try std.testing.expectEqual(Image.Form.raster, r.form);
    try std.testing.expectEqualSlices(u8, "\x07\x09", r.data.items());
    try std.testing.expectEqualSlices(u8, "\x01", r.unknown.items());
    try std.testing.expectEqual(Image.Form.png, p.form);
    try std.testing.expectEqual(0x8000, p.unknown_46);
    try std.testing.expectEqualSlices(u8, "\x05\x06", p.unknown.items());
    try std.testing.expectEqualSlices(u8, raster, try codec.encode(image, a, .windows_1252, null, r));
    try std.testing.expectEqualSlices(u8, png, try codec.encode(image, a, .windows_1252, null, p));
}

test tags {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    const body = "\x00\x00\x00\x02" ++
        "\x00\x00\x00\x01a" ++ "\x00\x00\x00\x15" ++ "\x19\x00\x80\x00\x00\x00\x00\x01\x00\x04\x00\x21\x00\x01\x00\x00\x01\x00\x00\x00\x00" ++
        "\x00\x00\x00\x01b" ++ "\x00\x00\x00\x1e" ++ "\x19\x00\x80\x00\x00\x00\x00\x01\x00\x08\x00\x30\xff\xff\xff\xff\x00\x01\x00\x00\x00\x00\x00\x02\x01\x02\x00\x00\x00\x00";

    const v = (try codec.decode(Slice(info.NamedValue), tags, a, a, body, null, &texts, &fixups)).?;

    try std.testing.expectEqualStrings("a", v.items()[0].name.items());
    try std.testing.expect(v.items()[0].value.value.as.boolean);
    try std.testing.expectEqual(.bytes, v.items()[1].value.value.kind);
    try std.testing.expectEqualSlices(u8, body, try codec.encode(tags, a, .windows_1252, null, v));
}

const emf_header_type = 1;
const emf_end_type = 14;
const emf_header_len = 88;
const emf_record_head = 8;
const emf_word = 4;

/// DRAFT: WEMF: a Windows enhanced metafile, its numbers little-endian: the header record, of type 1, its size, the
/// bounds, the frame, the characters " EMF", the version, the size of the metafile, the counts of records and of
/// handles, a zero half-word, the length and place of the description, the count of palette entries, the size of the
/// reference device in pixels and in millimeters and the rest of the header; then the records, each its type and its
/// size, up to the end record of type 14; then what follows.
pub fn metafile(c: anytype, v: *pictures.Metafile) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var head: [2]u32 = .{ emf_header_type, if (C.reads) 0 else std.math.cast(u32, emf_header_len + v.header_rest.len) orelse return C.refused };
    for (&head) |*w| try c.little(u32, w);
    if (head[0] != emf_header_type or head[1] < emf_header_len or head[1] % emf_word != 0) return C.refused;
    for ([_]*pictures.Metafile.Rect{ &v.bounds, &v.frame }) |r| {
        for ([_]*i32{ &r.left, &r.top, &r.right, &r.bottom }) |x| try c.little(i32, x);
    }
    try c.constant(" EMF");
    for ([_]*u32{ &v.version, &v.size, &v.record_count }) |w| try c.little(u32, w);
    try c.little(u16, &v.handle_count);
    try c.constant("\x00\x00");
    for ([_]*u32{ &v.description_length, &v.description_offset, &v.palette_entries, &v.device_width, &v.device_height, &v.device_width_mm, &v.device_height_mm }) |w| try c.little(u32, w);
    try c.run(head[1] - emf_header_len, &v.header_rest);
    if (C.reads) {
        var records: std.ArrayList(pictures.Metafile.Record) = .empty;
        while (records.items.len == 0 or records.items[records.items.len - 1].type != emf_end_type) try metafileRecord(c, try records.addOne(c.arena));
        v.records = .of(records.items);
    } else for (@constCast(v.records.items())) |*x| try metafileRecord(c, x);
    try c.rest(&v.rest);
}

/// DRAFT: The parts of the parameters `d` of a record of type `kind`: the words, the bitmap info, the bits and the
/// Windows metafile; the rest is what they leave.
const RecordParts = struct { words: usize = 0, info: usize = 0, bits: usize = 0, windows_metafile: usize = 0 };

const emf_comment_type = 70;
const emf_comment_words = 7;
const emf_comment_head = 24;
const gdi_comment = 0x43494447;
const windows_metafile_comment = 0x80000001;
const emf_palette_version = 0x300;
const emf_region_header = 32;
const emf_region_rect = 16;
/// DRAFT: A bitmap record: its type, its count of fixed words and the word of them that places its bitmap info.
const EmfBitmap = struct { kind: u32, words: usize, info_word: usize };
const emf_bitmaps = [_]EmfBitmap{ .{ .kind = 76, .words = 23, .info_word = 19 }, .{ .kind = 81, .words = 18, .info_word = 10 } };

fn emfWord(d: []const u8, k: usize) u32 {
    return std.mem.readInt(u32, d[k * emf_word ..][0..emf_word], .little);
}

/// DRAFT: Whether `d`, the parameters of a record of type `kind`, are all words of the layout of the type.
fn emfWords(kind: u32, d: []const u8) bool {
    const n = d.len / emf_word;
    if (d.len % emf_word != 0 or n == 0) return false;
    return switch (kind) {
        9, 10, 11 => n == 2,
        17, 18, 19, 20, 24, 25, 37, 48 => n == 1,
        38 => n == 5,
        49 => n >= 2 and emfWord(d, 1) & 0xffff == emf_palette_version and n == 2 + (emfWord(d, 1) >> 16),
        emf_end_type => n >= 3 and emfWord(d, 1) == emf_record_head + 2 * emf_word and n == 3 + @as(u64, emfWord(d, 0)) and emfWord(d, n - 1) == emf_record_head + d.len,
        75 => n >= 2 and d.len == 2 * emf_word + @as(u64, emfWord(d, 0)) and (emfWord(d, 0) == 0 or (d.len >= 2 * emf_word + emf_region_header and emfWord(d, 2) == emf_region_header and emfWord(d, 0) == emf_region_header + @as(u64, emfWord(d, 4)) * emf_region_rect)),
        else => false,
    };
}

fn recordParts(kind: u32, d: []const u8) RecordParts {
    if (kind == emf_comment_type) {
        if (d.len < emf_comment_words * emf_word or emfWord(d, 1) != gdi_comment or emfWord(d, 2) != windows_metafile_comment) return .{};
        const data_len: u64 = emfWord(d, 0);
        const inner = emfWord(d, 6);
        if (emf_comment_head + @as(u64, inner) != data_len or emf_word + data_len > d.len or d.len - (emf_word + data_len) >= emf_word) return .{};
        return .{ .words = emf_comment_words, .windows_metafile = inner };
    }
    if (emfWords(kind, d)) return .{ .words = d.len / emf_word };
    const b = for (emf_bitmaps) |b| {
        if (b.kind == kind) break b;
    } else return .{};
    if (d.len < b.words * emf_word) return .{};
    const info_at: u64 = emfWord(d, b.info_word);
    const info_len = emfWord(d, b.info_word + 1);
    const bits_at: u64 = emfWord(d, b.info_word + 2);
    const bits_len = emfWord(d, b.info_word + 3);
    const fixed = emf_record_head + b.words * emf_word;
    const record_len = emf_record_head + d.len;
    const framed = if (info_len == 0 and bits_len == 0) record_len == fixed else info_at == fixed and bits_at == info_at + info_len and record_len == bits_at + bits_len;
    return if (framed) .{ .words = b.words, .info = info_len, .bits = bits_len } else .{};
}

fn metafileRecord(c: anytype, x: *pictures.Metafile.Record) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var head: [2]u32 = @splat(0);
    var parts: RecordParts = .{};
    if (!C.reads) {
        head = .{ x.type, std.math.cast(u32, emf_record_head + emf_word * x.words.len + x.bitmap_info.len + x.bits.len + x.windows_metafile.len + x.rest.len) orelse return C.refused };
        parts = .{ .words = x.words.len, .info = x.bitmap_info.len, .bits = x.bits.len, .windows_metafile = x.windows_metafile.len };
    }
    for (&head) |*w| try c.little(u32, w);
    if (C.reads) {
        if (head[1] < emf_record_head or head[1] % emf_word != 0 or head[1] - emf_record_head > c.body.len - c.at) return C.refused;
        parts = recordParts(head[0], c.body[c.at..][0 .. head[1] - emf_record_head]);
        x.* = .{ .type = head[0] };
    }
    try c.many(parts.words, u32, &x.words, littleWord);
    try c.run(parts.info, &x.bitmap_info);
    try c.run(parts.bits, &x.bits);
    try c.run(parts.windows_metafile, &x.windows_metafile);
    const rest = if (C.reads) head[1] - emf_record_head - emf_word * parts.words - parts.info - parts.bits - parts.windows_metafile else x.rest.len;
    try c.run(rest, &x.rest);
}
