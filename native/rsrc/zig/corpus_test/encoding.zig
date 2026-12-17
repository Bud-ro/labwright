const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const enc = law.internal.encoding;
const utf8 = law.internal.utf8;
const rows = law.rows;
const Table = law.Table;
const Span = law.lw.BytesSpan;

const all_tables = std.enums.values(Table)[0..Table.count].*;

const bases = std.enums.values(enc.Basis);

fn verdictOf(ctx: *Ctx) enc.Verdict {
    var spans: std.ArrayList(Span) = .empty;
    defer spans.deinit(ctx.worker.gpa);
    highTextSpans(ctx, &spans);
    _ = ctx.rows(.section);
    return enc.ofDocument(@ptrCast(@alignCast(ctx.doc.?)), @ptrCast(spans.items));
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
        const skip = t == .utf8_text or law.layerOf(t) == .catalog;
        const bytes: []const u8 = if (skip) &.{} else std.mem.sliceAsBytes(ctx.rows(t));
        for (info.fields[0..info.field_count]) |f| {
            const cases: []const law.lw.Case = if (f.cases) |c| c[0..f.case_count] else &.{};
            const selector = for (info.fields[0..info.field_count]) |g| {
                if (f.selector != null and std.mem.orderZ(u8, g.name, f.selector.?) == .eq) break g;
            } else null;
            if (f.type != .text and selector == null) continue;
            var at: usize = f.offset;
            while (at + @sizeOf(Span) <= bytes.len) : (at += info.row_size) {
                if (f.type != .text) {
                    const row = bytes[at - f.offset ..][0..info.row_size];
                    var v: u64 = 0;
                    for (row[selector.?.offset..][0..selector.?.size], 0..) |byte, k| v |= @as(u64, byte) << @intCast(8 * k);
                    const text = for (cases) |c| {
                        if (v & c.mask == c.value) break c.type == .text;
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
    }
}

fn asciiBasis(ctx: *Ctx) void {
    const summary = ctx.rows(.summary);
    if (summary.len == 0) return;
    const rows_count = ctx.rows(.utf8_text).len;
    switch (summary[0].text_encoding_basis) {
        .ascii => if (rows_count != 0) ctx.fail(.summary, 0, "basis ascii, yet {d} texts hold a byte of 0x80 or more", .{rows_count}),
        .detected => if (rows_count == 0) ctx.fail(.summary, 0, "basis detected, yet no text holds a byte of 0x80 or more", .{}),
        else => {},
    }
}

pub const laws = [_]law.Law{
    .{ .name = "utf8_text_one_per_span", .statement = "every distinct span of a text field of a stored or derived row that holds a byte of 0x80 or more has exactly one row of utf8_text, the rows ascend by source, and no row's source is ASCII", .needs = &.{.utf8_text}, .reads = &all_tables, .check = utf8TextOnePerSpan },
    .{ .name = "utf8_text_valid", .statement = "every utf8 span of utf8_text is valid UTF-8", .needs = &.{.utf8_text}, .check = utf8TextValid },
    .{ .name = "utf8_text_by_encoding", .statement = "every row of utf8_text is its source read in the document's code page, else, where the source is not valid in it, in Windows-1252", .needs = &.{.utf8_text}, .reads = &.{.summary}, .check = utf8TextByEncoding },
    .{ .name = "text_encoding_uncontested", .statement = "where the bytes decide the code page, at most one double-byte code page that reads the most texts finds telling pairs in them", .needs = &.{.object}, .reads = &all_tables, .check = encodingUncontested, .expect = .{ .documents = 2, .violations = 2, .reason = "two files whose one text with bytes of 0x80 or more is a short regular expression of Swedish letters in Windows-1252, which GBK and Big5 both read with telling pairs" } },
    .{ .name = "text_encoding_ascii_basis", .statement = "the code page's basis is LW_TEXT_ENCODING_BASIS_ASCII only where utf8_text has no row, and LW_TEXT_ENCODING_BASIS_DETECTED only where it has some", .needs = &.{ .summary, .utf8_text }, .check = asciiBasis },
};
