const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const enc = law.internal.encoding;
const utf8 = law.internal.utf8;
const rows = law.rows;
const Table = law.Table;
const Span = law.lw.BytesSpan;
const fallback_bit = 1;

const all_tables = std.enums.values(Table)[0..Table.count].*;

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
    return enc.ofDocument(@ptrCast(@alignCast(ctx.doc.?)), @ptrCast(ctx.rows(.object)));
}

fn encodingByBasis(ctx: *Ctx) void {
    for (ctx.rows(.summary)) |s| ctx.count(law.tallyKey(s.text_encoding_basis) << basis_shift | law.tallyKey(s.text_encoding), 1);
}

fn encodingUncontested(ctx: *Ctx) void {
    const v = verdictOf(ctx);
    if (v.contested) ctx.fail(null, law.none, "two code pages read the most texts with telling pairs; {s} chosen", .{@tagName(v.encoding)});
}

fn lessThan(_: void, a: Span, b: Span) bool {
    return if (a.at != b.at) a.at < b.at else a.len < b.len;
}

fn highTextSpans(ctx: *Ctx, out: *std.ArrayList(Span)) void {
    inline for (comptime std.enums.values(Table)) |t| {
        const info = rows.lw_describe(t.id()).?;
        const skip = t == .utf8_text or law.layerOf(t) == .catalogue;
        const bytes: []const u8 = if (skip) &.{} else std.mem.sliceAsBytes(ctx.rows(t));
        for (info.fields[0..info.field_count]) |f| {
            const cases: []const law.lw.Case = if (f.cases) |c| c[0..f.case_count] else &.{};
            const selector = for (info.fields[0..info.field_count]) |g| {
                if (f.selector != null and std.mem.orderZ(u8, g.name, f.selector.?) == .eq) break g;
            } else null;
            if (f.type != @backingInt(rows.FieldType.text) and selector == null) continue;
            var at: usize = f.offset;
            while (at + @sizeOf(Span) <= bytes.len) : (at += info.row_size) {
                if (f.type != @backingInt(rows.FieldType.text)) {
                    const row = bytes[at - f.offset ..][0..info.row_size];
                    var v: u64 = 0;
                    for (row[selector.?.offset..][0..selector.?.size], 0..) |byte, k| v |= @as(u64, byte) << @intCast(8 * k);
                    const text = for (cases) |c| {
                        if (v & c.mask == c.value) break c.type == @backingInt(rows.FieldType.text);
                    } else false;
                    if (!text) continue;
                }
                const span = std.mem.bytesToValue(Span, bytes[at..][0..@sizeOf(Span)]);
                if (utf8.hasHigh(ctx.bytes(span))) out.append(ctx.worker.gpa, span) catch law.oom();
            }
        }
    }
}

fn utf8TextOnePerSpan(ctx: *Ctx) void {
    var spans: std.ArrayList(Span) = .empty;
    defer spans.deinit(ctx.worker.gpa);
    highTextSpans(ctx, &spans);
    std.mem.sortUnstable(Span, spans.items, {}, lessThan);
    const table = ctx.rows(.utf8_text);
    var r: usize = 0;
    var i: usize = 0;
    while (i < spans.items.len or r < table.len) {
        if (i < spans.items.len and i > 0 and spans.items[i].at == spans.items[i - 1].at and spans.items[i].len == spans.items[i - 1].len) {
            i += 1;
            continue;
        }
        if (r > 0 and r < table.len and !lessThan({}, table[r - 1].source, table[r].source)) ctx.fail(.utf8_text, r, "the row does not follow the row before it", .{});
        if (i == spans.items.len or (r < table.len and lessThan({}, table[r].source, spans.items[i]))) {
            const why = if (utf8.hasHigh(ctx.bytes(table[r].source))) "is no text span" else "holds no byte of 0x80 or more";
            ctx.fail(.utf8_text, r, "the source {d}+{d} {s}", .{ table[r].source.at, table[r].source.len, why });
            r += 1;
            continue;
        }
        if (r == table.len or lessThan({}, spans.items[i], table[r].source)) {
            ctx.fail(.utf8_text, law.none, "the text span {d}+{d} has no row", .{ spans.items[i].at, spans.items[i].len });
            i += 1;
            continue;
        }
        r += 1;
        i += 1;
    }
}

fn utf8TextValid(ctx: *Ctx) void {
    for (ctx.rows(.utf8_text), 0..) |t, r| {
        if (!std.unicode.utf8ValidateSlice(ctx.bytes(t.utf8))) ctx.fail(.utf8_text, r, "the text is not valid UTF-8", .{});
    }
}

fn utf8TextByEncoding(ctx: *Ctx) void {
    const summary = ctx.rows(.summary);
    if (summary.len == 0) return;
    const e: enc.Encoding = @fromBackingInt(@backingInt(summary[0].text_encoding));
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(law.internal.doc.gpa);
    for (ctx.rows(.utf8_text), 0..) |t, r| {
        out.clearRetainingCapacity();
        const fallback = utf8.convert(e, ctx.bytes(t.source), &out) catch law.oom();
        if (!std.mem.eql(u8, out.items, ctx.bytes(t.utf8))) ctx.fail(.utf8_text, r, "the text is not its source read in {s}{s}", .{ @tagName(e), if (fallback) ", else Windows-1252" else "" });
        ctx.count(@as(u64, @backingInt(e)) << basis_shift | @intFromBool(fallback), 1);
    }
}

fn fallbackKeyName(key: u64) []const u8 {
    const e = key >> basis_shift;
    if (e >= encodings.len) return "?";
    return fallback_names[e][@intCast(key & fallback_bit)];
}

const fallback_names = blk: {
    var names: [encodings.len][2][]const u8 = undefined;
    for (encodings, 0..) |e, k| {
        names[k][0] = @tagName(e);
        names[k][1] = @tagName(e) ++ " fallback";
    }
    break :blk names;
};

const sources = [_]law.Table{ .section, .text, .type, .text_block, .link_list, .font_table, .font, .version };

pub const laws = [_]law.Law{
    .{ .name = "text_encoding_by_basis", .statement = "the number of documents whose summary says their texts are read in each code page, by what decides it (the region code of the saving version, the platform of the font table, a font name, else the bytes of the section names, stored texts, type labels, text blocks, library names, font names, version texts and object labels), equals the pinned table", .needs = &.{.summary}, .check = encodingByBasis, .key = .named, .key_name = keyName, .pins = &.{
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
    .{ .name = "utf8_text_one_per_span", .statement = "every distinct span of a text field of a stored or derived row that holds a byte of 0x80 or more has exactly one row of utf8_text, the rows ascend by source, and no row's source is ASCII", .needs = &.{.utf8_text}, .reads = &all_tables, .check = utf8TextOnePerSpan },
    .{ .name = "utf8_text_valid", .statement = "every utf8 span of utf8_text is valid UTF-8", .needs = &.{.utf8_text}, .check = utf8TextValid },
    .{ .name = "utf8_text_by_encoding", .statement = "every row of utf8_text is its source read in the document's code page, else, where the source is not valid in it, in Windows-1252; the number of rows by code page and by whether Windows-1252 was used equals the pinned table", .needs = &.{.utf8_text}, .reads = &.{.summary}, .check = utf8TextByEncoding, .key = .named, .key_name = fallbackKeyName, .pins = &.{
        .{ .key = "windows_1252", .count = 1533 },
        .{ .key = "shift_jis", .count = 508 },
        .{ .key = "gbk", .count = 2617 },
        .{ .key = "gbk fallback", .count = 111 },
        .{ .key = "big5", .count = 23 },
        .{ .key = "euc_kr", .count = 23 },
        .{ .key = "utf_8", .count = 63 },
        .{ .key = "utf_8 fallback", .count = 36 },
    } },
    .{ .name = "text_encoding_uncontested", .statement = "where the bytes decide the code page, at most one double-byte code page that reads the most texts finds telling pairs in them", .needs = &.{.object}, .reads = &sources, .check = encodingUncontested },
};
