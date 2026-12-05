const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const enc = law.lw.encoding;

const basis_shift = 8;
const encoding_mask = 0xff;
const encodings = std.enums.values(enc.Encoding);
const bases = std.enums.values(enc.Basis);

const key_names = blk: {
    var names: [bases.len][encodings.len][]const u8 = undefined;
    for (bases, 0..) |b, i| {
        for (encodings, 0..) |e, k| names[i][k] = @tagName(b) ++ " " ++ @tagName(e);
    }
    break :blk names;
};

fn keyName(key: u64) []const u8 {
    const b = key >> basis_shift;
    const e = key & encoding_mask;
    if (b >= bases.len or e >= encodings.len) return "?";
    return key_names[b][e];
}

fn verdictOf(ctx: *Ctx) enc.Verdict {
    _ = ctx.rows(.section);
    return enc.ofDocument(ctx.doc.?, ctx.rows(.object));
}

fn encodingByBasis(ctx: *Ctx) void {
    const v = verdictOf(ctx);
    ctx.count(@as(u64, @backingInt(v.basis)) << basis_shift | @backingInt(v.encoding), 1);
}

fn encodingUncontested(ctx: *Ctx) void {
    const v = verdictOf(ctx);
    if (v.contested) ctx.fail(null, law.none, "two code pages read the most texts with telling pairs; {s} chosen", .{@tagName(v.encoding)});
}

const sources = [_]law.Table{ .section, .text, .type, .text_block, .link_list, .font_table, .font, .version };

pub const laws = [_]law.Law{
    .{ .name = "text_encoding_by_basis", .statement = "the number of documents whose texts are read in each code page, by what decides it (the region code of the saving version, the platform of the font table, a font name, else the bytes of the section names, stored texts, type labels, text blocks, library names, font names, version texts and object labels), equals the pinned table", .needs = &.{.object}, .reads = &sources, .check = encodingByBasis, .key = .named, .key_name = keyName, .pins = &.{
        .{ .key = "ascii windows_1252", .count = 8122 },
        .{ .key = "region windows_1252", .count = 20 },
        .{ .key = "region shift_jis", .count = 32 },
        .{ .key = "region gbk", .count = 1 },
        .{ .key = "region euc_kr", .count = 2 },
        .{ .key = "platform utf_8", .count = 84 },
        .{ .key = "font shift_jis", .count = 9 },
        .{ .key = "font gbk", .count = 1670 },
        .{ .key = "font big5", .count = 29 },
        .{ .key = "font euc_kr", .count = 3 },
        .{ .key = "detected windows_1252", .count = 231 },
        .{ .key = "detected shift_jis", .count = 2 },
        .{ .key = "detected gbk", .count = 12 },
    } },
    .{ .name = "text_encoding_uncontested", .statement = "where the bytes decide the code page, at most one double-byte code page that reads the most texts finds telling pairs in them", .needs = &.{.object}, .reads = &sources, .check = encodingUncontested },
};
