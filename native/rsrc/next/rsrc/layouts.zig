//! DRAFT: The grammars of the resources a document holds whole in one member: see `codec.zig`.

const std = @import("std");

const codec = @import("codec.zig");
const info = @import("../model/info.zig");
const Object = @import("../model/tree.zig").Object;
const Slice = @import("../model/slice.zig").Slice;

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
    try c.list(u16, info.Font, &v.items, font);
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

fn font(c: anytype, f: *info.Font) @TypeOf(c.*).Error!void {
    var place: u32 = 0;
    try c.int(u32, &place);
    if (@TypeOf(c.*).reads) f.name = .empty;
    try c.int(u16, &f.size);
    try c.int(u8, &f.unknown_6);
    try c.int(u8, &f.style);
    try c.int(u16, &f.weight);
    try c.int(u16, &f.unknown_10);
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

/// DRAFT: Pascal strings after a word that counts them.
pub fn pascalTexts(c: anytype, v: *Slice(Slice(u8))) @TypeOf(c.*).Error!void {
    try c.list(u32, Slice(u8), v, codec.pascal);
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

    const v = (try codec.decode(info.Fonts, fonts, a, body, null, &texts, &fixups)).?;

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

    const v = (try codec.decode(info.TextRecord, textRecord, a, &body, null, &texts, &fixups)).?;

    try std.testing.expectEqual(4, v.bounds.right);
    try std.testing.expectEqual(2, v.runs.len);
    try std.testing.expectEqualStrings("hi", v.runs.items()[0].items());
    try std.testing.expectEqualSlices(u8, &body, try codec.encode(textRecord, a, .windows_1252, null, v));
}
