//! DRAFT: Converts text in a code page to UTF-8, reading it as Windows-1252 when the code page does not read
//! it. `load` inflates the double-byte tables of `code_pages.zig` once, before the first conversion.

const lw = @import("../labwright_rsrc.zig");
const pages = @import("code_pages.zig");
const std = @import("std");
const storage = @import("../storage.zig");
const zlib = @import("../container/zlib.zig");
const Encoding = lw.container.Summary.TextEncoding;
const gpa = storage.gpa;

extern fn libdeflate_deflate_decompress(d: *zlib.Decompressor, in: [*]const u8, in_len: usize, out: [*]u8, out_len: usize, actual: ?*usize) zlib.Result;

const first_high = 0x80;
const eval_per_char = 64;

const shift_jis = struct {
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

const gbk = struct {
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

const big5 = struct {
    const leads = Range{ .lo = 0xa1, .hi = 0xf9 };
    const lead_offset = 0x81;
    const low_trails = Range{ .lo = 0x40, .hi = 0x7e };
    const high_trails = Range{ .lo = 0xa1, .hi = 0xfe };
    const low_trail_offset = 0x40;
    const high_trail_offset = 0x62;
    const trails = 157;
};

const euc_kr = struct {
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

// zlinter-disable no_global_vars - the code-page table is inflated once per process, guarded by state
var state: std.atomic.Value(State) = .init(.idle);
var words: [pages.words]u16 = undefined;
// zlinter-enable no_global_vars

const deflated: [pages.deflated_len]u8 = blk: {
    @setEvalBranchQuota(pages.deflated.len * eval_per_char);
    var out: [pages.deflated_len]u8 = undefined;
    const len = std.base64.standard.decoderWithIgnore("\n").decode(&out, pages.deflated) catch @compileError("code_pages.deflated is not base64");
    if (len != out.len) @compileError("code_pages.deflated does not decode to deflated_len bytes");
    break :blk out;
};

fn inflate() error{OutOfMemory}!void {
    const d = zlib.libdeflate_alloc_decompressor() orelse return error.OutOfMemory;
    defer zlib.libdeflate_free_decompressor(d);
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
    if (b <= shift_jis.single_high) return single(b);
    if (shift_jis.halfwidth.has(b)) return .{ .code_point = @intCast(shift_jis.halfwidth_base + @as(u32, b) - shift_jis.halfwidth.lo), .len = 1 };
    const lead_offset: u8 = if (shift_jis.low_leads.has(b)) shift_jis.low_lead_offset else if (shift_jis.high_leads.has(b)) shift_jis.high_lead_offset else return null;
    if (text.len < 2) return null;
    const trail = trailIndex(text[1], shift_jis.low_trails, shift_jis.high_trails, shift_jis.low_trail_offset, shift_jis.high_trail_offset) orelse return null;
    const pointer = @as(u32, b - lead_offset) * shift_jis.trails + trail;
    if (shift_jis.private_use.has(pointer)) return pair(@intCast(shift_jis.private_use_base + pointer - shift_jis.private_use.lo));
    return pair(lookup(&pages.shift_jis, pointer));
}

fn stepGbk(text: []const u8) ?Step {
    const b = text[0];
    if (b < first_high) return single(b);
    if (b == gbk.euro_byte) return .{ .code_point = gbk.euro, .len = 1 };
    if (!gbk.leads.has(b) or text.len < 2) return null;
    const trail = trailIndex(text[1], gbk.low_trails, gbk.high_trails, gbk.low_trail_offset, gbk.high_trail_offset) orelse return null;
    return pair(lookup(&pages.gbk, @as(u32, b - gbk.lead_offset) * gbk.trails + trail));
}

fn stepBig5(text: []const u8) ?Step {
    const b = text[0];
    if (b < first_high) return single(b);
    if (!big5.leads.has(b) or text.len < 2) return null;
    const trail = trailIndex(text[1], big5.low_trails, big5.high_trails, big5.low_trail_offset, big5.high_trail_offset) orelse return null;
    return pair(lookup(&pages.big5, @as(u32, b - big5.lead_offset) * big5.trails + trail));
}

fn stepEucKr(text: []const u8) ?Step {
    const b = text[0];
    if (b < first_high) return single(b);
    if (!euc_kr.leads.has(b) or text.len < 2 or !euc_kr.trail_range.has(text[1])) return null;
    return pair(lookup(&pages.euc_kr, @as(u32, b - euc_kr.lead_offset) * euc_kr.trails + text[1] - euc_kr.trail_offset));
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

fn decode(e: Encoding, text: []const u8, out: *std.ArrayList(u8)) error{OutOfMemory}!bool {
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
