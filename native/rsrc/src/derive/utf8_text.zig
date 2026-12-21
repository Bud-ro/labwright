//! The UTF-8 text of every span of a document's rows whose bytes are not all ASCII, decoded by the
//! document's text encoding.
const std = @import("std");
const builtin = @import("builtin");
const api = @import("../api.zig");
const schema = @import("../schema.zig");
const doc_file = @import("../doc.zig");
const utf8 = @import("../text/utf8.zig");
const Doc = doc_file.Doc;
const Table = api.Table;
const Span = api.Span;
const Encoding = api.TextEncoding;
const gpa = doc_file.gpa;

fn lessThan(_: void, a: Span, b: Span) bool {
    return if (a.at != b.at) a.at < b.at else a.len < b.len;
}

pub fn textSpans(doc: *const Doc, tables: *const [Table.count]?*doc_file.Block, out: *std.ArrayList(Span)) error{OutOfMemory}!void {
    const pool = doc.pool();
    const endian = builtin.cpu.arch.endian();
    for (0..Table.count) |t| {
        const table: Table = @fromBackingInt(@as(u16, @intCast(t)));
        if (table == .utf8_text) continue;
        const info = schema.describe(table);
        if (info.layer == .catalog) continue;
        const block = tables[t] orelse continue;
        for (info.fields[0..info.field_count]) |f| {
            const cases: []const schema.Case = if (f.cases) |c| c[0..f.case_count] else &.{};
            const selector: ?schema.Field = if (f.selector) |name| for (info.fields[0..info.field_count]) |g| {
                if (std.mem.orderZ(u8, g.name, name) == .eq) break g;
            } else null else null;
            const by_case = for (cases) |c| {
                if (c.type == .text) break true;
            } else false;
            if (f.type != .text and !by_case) continue;
            for (0..block.count) |r| {
                if (by_case) {
                    const sel = selector orelse continue;
                    const raw = block.bytes[r * info.row_size + sel.offset ..];
                    var v: u32 = 0;
                    for (0..sel.size) |k| v |= @as(u32, raw[k]) << @intCast(8 * k);
                    const holds = for (cases) |c| {
                        if (v & c.mask == c.value) break c.type == .text;
                    } else false;
                    if (!holds) continue;
                }
                const at = block.bytes[r * info.row_size + f.offset ..];
                const span: Span = .{ .at = std.mem.readInt(u32, at[0..4], endian), .len = std.mem.readInt(u32, at[4..8], endian) };
                if (@as(u64, span.at) + span.len > pool.len) continue;
                if (utf8.hasHigh(pool[span.at..][0..span.len])) try out.append(gpa, span);
            }
        }
    }
    std.mem.sortUnstable(Span, out.items, {}, lessThan);
    var kept: usize = 0;
    for (out.items) |s| {
        if (kept != 0 and out.items[kept - 1].at == s.at and out.items[kept - 1].len == s.len) continue;
        out.items[kept] = s;
        kept += 1;
    }
    out.shrinkRetainingCapacity(kept);
}

pub const Built = struct { rows: []api.Utf8Text, pool: ?[]u8 };

pub fn build(doc: *const Doc, tables: *const [Table.count]?*doc_file.Block, e: Encoding) error{ OutOfMemory, TooLarge }!Built {
    try utf8.load();
    var spans: std.ArrayList(Span) = .empty;
    defer spans.deinit(gpa);
    try textSpans(doc, tables, &spans);
    if (spans.items.len == 0) return .{ .rows = &.{}, .pool = null };
    const pool = doc.pool();
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    try bytes.appendSlice(gpa, pool);
    const out = try gpa.alloc(api.Utf8Text, spans.items.len);
    errdefer gpa.free(out);
    for (spans.items, out) |s, *o| {
        const text = pool[s.at..][0..s.len];
        if (e == .utf_8 and std.unicode.utf8ValidateSlice(text)) {
            o.* = .{ .source = .of(s), .utf8 = .of(s) };
            continue;
        }
        const at = bytes.items.len;
        _ = try utf8.convert(e, text, &bytes);
        if (bytes.items.len > std.math.maxInt(u32)) return error.TooLarge;
        o.* = .{ .source = .of(s), .utf8 = .{ .at = @intCast(at), .len = @intCast(bytes.items.len - at) } };
    }
    if (bytes.items.len == pool.len) return .{ .rows = out, .pool = null };
    return .{ .rows = out, .pool = try bytes.toOwnedSlice(gpa) };
}
