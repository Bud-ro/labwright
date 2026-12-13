const std = @import("std");
const builtin = @import("builtin");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const encoding = @import("encoding.zig");
const pages = @import("code_pages.zig");
const envelope = @import("envelope.zig");
const Doc = doc_file.Doc;
const Table = rows.Table;
const Span = rows.Span;
const Encoding = encoding.Encoding;
const gpa = doc_file.gpa;

extern fn libdeflate_deflate_decompress(d: *envelope.Decompressor, in: [*]const u8, in_len: usize, out: [*]u8, out_len: usize, actual: ?*usize) envelope.Result;

const first_high = 0x80;
const eval_per_char = 64;

const ShiftJis = struct {
    const single_high = 0x80;
    const halfwidth = Range{ .lo = 0xa1, .hi = 0xdf };
    const halfwidth_base = 0xff61;
    const low_leads = Range{ .lo = 0x81, .hi = 0x9f };
    const high_leads = Range{ .lo = 0xe0, .hi = 0xfc };
    const low_lead_offset = 0x81;
    const high_lead_offset = 0xc1;
    const low_trails = Range{ .lo = 0x40, .hi = 0x7e };
    const high_trails = Range{ .lo = 0x80, .hi = 0xfc };
    const low_trail_offset = 0x40;
    const high_trail_offset = 0x41;
    const trails = 188;
    const private_use = Range16{ .lo = 8836, .hi = 10715 };
    const private_use_base = 0xe000;
};

const Gbk = struct {
    const euro_byte = 0x80;
    const euro = 0x20ac;
    const leads = Range{ .lo = 0x81, .hi = 0xfe };
    const lead_offset = 0x81;
    const low_trails = Range{ .lo = 0x40, .hi = 0x7e };
    const high_trails = Range{ .lo = 0x80, .hi = 0xfe };
    const low_trail_offset = 0x40;
    const high_trail_offset = 0x41;
    const trails = 190;
};

const Big5 = struct {
    const leads = Range{ .lo = 0xa1, .hi = 0xf9 };
    const lead_offset = 0x81;
    const low_trails = Range{ .lo = 0x40, .hi = 0x7e };
    const high_trails = Range{ .lo = 0xa1, .hi = 0xfe };
    const low_trail_offset = 0x40;
    const high_trail_offset = 0x62;
    const trails = 157;
};

const EucKr = struct {
    const leads = Range{ .lo = 0x81, .hi = 0xfe };
    const lead_offset = 0x81;
    const trail_range = Range{ .lo = 0x41, .hi = 0xfe };
    const trail_offset = 0x41;
    const trails = 190;
};

const Range = struct {
    lo: u8,
    hi: u8,

    fn has(r: Range, b: u8) bool {
        return b >= r.lo and b <= r.hi;
    }
};

const Range16 = struct {
    lo: u32,
    hi: u32,

    fn has(r: Range16, v: u32) bool {
        return v >= r.lo and v <= r.hi;
    }
};

const State = enum(u8) { idle, busy, done };

var state: std.atomic.Value(State) = .init(.idle);
var words: [pages.words]u16 = undefined;

const deflated: [pages.deflated_len]u8 = blk: {
    @setEvalBranchQuota(pages.deflated.len * eval_per_char);
    var out: [pages.deflated_len]u8 = undefined;
    const len = std.base64.standard.decoderWithIgnore("\n").decode(&out, pages.deflated) catch unreachable;
    if (len != out.len) @compileError("code_pages.deflated does not decode to deflated_len bytes");
    break :blk out;
};

fn inflate() error{OutOfMemory}!void {
    const d = envelope.libdeflate_alloc_decompressor() orelse return error.OutOfMemory;
    defer envelope.libdeflate_free_decompressor(d);
    const out = std.mem.sliceAsBytes(&words);
    var written: usize = 0;
    if (libdeflate_deflate_decompress(d, &deflated, deflated.len, out.ptr, out.len, &written) != .success or written != out.len) unreachable;
    var previous: u16 = 0;
    for (&words) |*w| {
        const delta = std.mem.littleToNative(u16, w.*);
        previous +%= delta;
        w.* = previous;
    }
}

pub fn load() error{OutOfMemory}!void {
    while (true) {
        switch (state.load(.acquire)) {
            .done => return,
            .idle => if (state.cmpxchgStrong(.idle, .busy, .acquire, .monotonic) == null) {
                inflate() catch |e| {
                    state.store(.idle, .release);
                    return e;
                };
                state.store(.done, .release);
                return;
            },
            .busy => std.atomic.spinLoopHint(),
        }
    }
}

fn lookup(page: *const pages.Page, pointer: u32) ?u21 {
    if (pointer < page.first or pointer - page.first >= page.count) return null;
    const v = words[page.at + pointer - page.first];
    if (v != 0) return v;
    for (pages.wide) |w| if (w.page == page and w.pointer == pointer) return w.code_point;
    return null;
}

fn trailIndex(t: u8, low: Range, high: Range, low_offset: u8, high_offset: u8) ?u32 {
    if (low.has(t)) return t - low_offset;
    if (high.has(t)) return t - high_offset;
    return null;
}

const Step = struct { code_point: u21, len: u8 };

fn single(b: u8) Step {
    return .{ .code_point = b, .len = 1 };
}

fn pair(cp: ?u21) ?Step {
    return .{ .code_point = cp orelse return null, .len = 2 };
}

fn stepShiftJis(text: []const u8) ?Step {
    const b = text[0];
    if (b <= ShiftJis.single_high) return single(b);
    if (ShiftJis.halfwidth.has(b)) return .{ .code_point = @intCast(ShiftJis.halfwidth_base + @as(u32, b) - ShiftJis.halfwidth.lo), .len = 1 };
    const lead_offset: u8 = if (ShiftJis.low_leads.has(b)) ShiftJis.low_lead_offset else if (ShiftJis.high_leads.has(b)) ShiftJis.high_lead_offset else return null;
    if (text.len < 2) return null;
    const trail = trailIndex(text[1], ShiftJis.low_trails, ShiftJis.high_trails, ShiftJis.low_trail_offset, ShiftJis.high_trail_offset) orelse return null;
    const pointer = @as(u32, b - lead_offset) * ShiftJis.trails + trail;
    if (ShiftJis.private_use.has(pointer)) return pair(@intCast(ShiftJis.private_use_base + pointer - ShiftJis.private_use.lo));
    return pair(lookup(&pages.shift_jis, pointer));
}

fn stepGbk(text: []const u8) ?Step {
    const b = text[0];
    if (b < first_high) return single(b);
    if (b == Gbk.euro_byte) return .{ .code_point = Gbk.euro, .len = 1 };
    if (!Gbk.leads.has(b) or text.len < 2) return null;
    const trail = trailIndex(text[1], Gbk.low_trails, Gbk.high_trails, Gbk.low_trail_offset, Gbk.high_trail_offset) orelse return null;
    return pair(lookup(&pages.gbk, @as(u32, b - Gbk.lead_offset) * Gbk.trails + trail));
}

fn stepBig5(text: []const u8) ?Step {
    const b = text[0];
    if (b < first_high) return single(b);
    if (!Big5.leads.has(b) or text.len < 2) return null;
    const trail = trailIndex(text[1], Big5.low_trails, Big5.high_trails, Big5.low_trail_offset, Big5.high_trail_offset) orelse return null;
    return pair(lookup(&pages.big5, @as(u32, b - Big5.lead_offset) * Big5.trails + trail));
}

fn stepEucKr(text: []const u8) ?Step {
    const b = text[0];
    if (b < first_high) return single(b);
    if (!EucKr.leads.has(b) or text.len < 2 or !EucKr.trail_range.has(text[1])) return null;
    return pair(lookup(&pages.euc_kr, @as(u32, b - EucKr.lead_offset) * EucKr.trails + text[1] - EucKr.trail_offset));
}

fn stepWindows1252(text: []const u8) ?Step {
    const b = text[0];
    if (b < first_high) return single(b);
    return .{ .code_point = lookup(&pages.windows_1252, b - first_high) orelse return null, .len = 1 };
}

fn stepOf(e: Encoding) *const fn ([]const u8) ?Step {
    return switch (e) {
        .shift_jis => stepShiftJis,
        .gbk => stepGbk,
        .big5 => stepBig5,
        .euc_kr => stepEucKr,
        .windows_1252, .utf_8 => stepWindows1252,
    };
}

pub fn hasHigh(text: []const u8) bool {
    for (text) |b| if (b >= first_high) return true;
    return false;
}

pub fn decode(e: Encoding, text: []const u8, out: *std.ArrayList(u8)) error{OutOfMemory}!bool {
    const start = out.items.len;
    if (e == .utf_8) {
        if (!std.unicode.utf8ValidateSlice(text)) return false;
        try out.appendSlice(gpa, text);
        return true;
    }
    const step = stepOf(e);
    var i: usize = 0;
    var buf: [4]u8 = undefined;
    while (i < text.len) {
        const s = step(text[i..]) orelse {
            out.shrinkRetainingCapacity(start);
            return false;
        };
        const n = std.unicode.utf8Encode(s.code_point, &buf) catch {
            out.shrinkRetainingCapacity(start);
            return false;
        };
        try out.appendSlice(gpa, buf[0..n]);
        i += s.len;
    }
    return true;
}

pub fn convert(e: Encoding, text: []const u8, out: *std.ArrayList(u8)) error{OutOfMemory}!bool {
    if (try decode(e, text, out)) return false;
    _ = try decode(.windows_1252, text, out);
    return true;
}

fn lessThan(_: void, a: Span, b: Span) bool {
    return if (a.at != b.at) a.at < b.at else a.len < b.len;
}

pub fn textSpans(doc: *const Doc, tables: *const [Table.count]?*doc_file.Block, out: *std.ArrayList(Span)) error{OutOfMemory}!void {
    const pool = doc.publishedPool();
    const endian = builtin.cpu.arch.endian();
    for (0..Table.count) |t| {
        if (t == Table.utf8_text.id()) continue;
        const info = rows.lw_describe(@intCast(t)) orelse continue;
        if (info.layer == @backingInt(rows.Layer.catalogue)) continue;
        const block = tables[t] orelse continue;
        for (info.fields[0..info.field_count]) |f| {
            const cases: []const rows.Case = if (f.cases) |c| c[0..f.case_count] else &.{};
            const selector: ?rows.Field = if (f.selector) |name| for (info.fields[0..info.field_count]) |g| {
                if (std.mem.orderZ(u8, g.name, name) == .eq) break g;
            } else null else null;
            const by_case = for (cases) |c| {
                if (c.type == @backingInt(rows.FieldType.text)) break true;
            } else false;
            if (f.type != @backingInt(rows.FieldType.text) and !by_case) continue;
            for (0..block.count) |r| {
                if (by_case) {
                    const sel = selector orelse continue;
                    const raw = block.bytes[r * info.row_size + sel.offset ..];
                    var v: u32 = 0;
                    for (0..sel.size) |k| v |= @as(u32, raw[k]) << @intCast(8 * k);
                    const holds = for (cases) |c| {
                        if (v & c.mask == c.value) break c.type == @backingInt(rows.FieldType.text);
                    } else false;
                    if (!holds) continue;
                }
                const at = block.bytes[r * info.row_size + f.offset ..];
                const span: Span = .{ .at = std.mem.readInt(u32, at[0..4], endian), .len = std.mem.readInt(u32, at[4..8], endian) };
                if (@as(u64, span.at) + span.len > pool.len) continue;
                if (hasHigh(pool[span.at..][0..span.len])) try out.append(gpa, span);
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

pub const Built = struct { rows: []rows.Utf8Text, pool: ?[]u8 };

pub fn build(doc: *const Doc, tables: *const [Table.count]?*doc_file.Block, e: Encoding) error{ OutOfMemory, TooLarge }!Built {
    try load();
    var spans: std.ArrayList(Span) = .empty;
    defer spans.deinit(gpa);
    try textSpans(doc, tables, &spans);
    if (spans.items.len == 0) return .{ .rows = &.{}, .pool = null };
    const pool = doc.publishedPool();
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    try bytes.appendSlice(gpa, pool);
    const out = try gpa.alloc(rows.Utf8Text, spans.items.len);
    errdefer gpa.free(out);
    for (spans.items, out) |s, *o| {
        const text = pool[s.at..][0..s.len];
        if (e == .utf_8 and std.unicode.utf8ValidateSlice(text)) {
            o.* = .{ .source = s, .utf8 = s };
            continue;
        }
        const at = bytes.items.len;
        _ = try convert(e, text, &bytes);
        if (bytes.items.len > std.math.maxInt(u32)) return error.TooLarge;
        o.* = .{ .source = s, .utf8 = .{ .at = @intCast(at), .len = @intCast(bytes.items.len - at) } };
    }
    if (bytes.items.len == pool.len) return .{ .rows = out, .pool = null };
    return .{ .rows = out, .pool = try bytes.toOwnedSlice(gpa) };
}

const testing = std.testing;

fn expectText(e: Encoding, source: []const u8, want: []const u8, fallback: bool) !void {
    try load();
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try testing.expectEqual(fallback, try convert(e, source, &out));
    try testing.expectEqualStrings(want, out.items);
}

test "each code page reads its own text" {
    try expectText(.shift_jis, "\x95\xb6\x8e\x9a\x97\xf1", "文字列", false);
    try expectText(.shift_jis, "\xb1\xb2", "ｱｲ", false);
    try expectText(.gbk, "\xca\xb1\xbc\xe4", "时间", false);
    try expectText(.big5, "\xbc\xc6\xad\xc8", "數值", false);
    try expectText(.euc_kr, "\xb8\xbc\xc0\xba", "맑은", false);
    try expectText(.windows_1252, "Caf\xe9 \x80", "Café €", false);
    try expectText(.utf_8, "P\xc3\xa9ter", "Péter", false);
}

test "a text its code page does not read is read as Windows-1252" {
    try expectText(.shift_jis, "No\xa0break", "No\u{a0}break", true);
    try expectText(.utf_8, "m\xb3", "m³", true);
    try expectText(.gbk, "\xff", "ÿ", true);
}
