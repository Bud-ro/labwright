//! DRAFT: The code pages LabVIEW stores text in, and the conversions between them and UTF-8. The tables of
//! `code_pages.zig` are the WHATWG indexes; they are inflated once per process, before the first
//! conversion, together with the reverse table that encoding reads. A character with more than one code
//! is encoded with the lowest, so a text that uses another does not convert back.

const std = @import("std");

const pages = @import("code_pages.zig");

pub const CodePage = @import("../model/versions.zig").CodePage;
const Region = @import("../model/versions.zig").Region;
const Slice = @import("../model/slice.zig").Slice;

const first_high = 0x80;
const eval_per_char = 64;

/// DRAFT: How the codes of a double-byte page map to pointers of its index: a lead byte, then a trail byte
/// from one of two ranges.
const Grid = struct {
    page: *const pages.Page,
    leads: [2]Range,
    trails: [2]Range,
    width: u32,

    fn pointer(g: Grid, lead: u8, trail: u8) ?u32 {
        const l = index(g.leads, lead) orelse return null;
        return l * g.width + (index(g.trails, trail) orelse return null);
    }

    fn bytes(g: Grid, p: u32) [2]u8 {
        return .{ byteAt(g.leads, p / g.width), byteAt(g.trails, p % g.width) };
    }
};

const Range = struct { lo: u8, hi: u8 };

fn index(ranges: [2]Range, b: u8) ?u32 {
    var base: u32 = 0;
    for (ranges) |r| {
        if (b >= r.lo and b <= r.hi) return base + b - r.lo;
        base += @as(u32, r.hi) + 1 - r.lo;
    }
    return null;
}

fn byteAt(ranges: [2]Range, k: u32) u8 {
    const first = @as(u32, ranges[0].hi) + 1 - ranges[0].lo;
    return if (k < first) @intCast(ranges[0].lo + k) else @intCast(ranges[1].lo + k - first);
}

const shift_jis: Grid = .{ .page = &pages.shift_jis, .leads = .{ .{ .lo = 0x81, .hi = 0x9f }, .{ .lo = 0xe0, .hi = 0xfc } }, .trails = .{ .{ .lo = 0x40, .hi = 0x7e }, .{ .lo = 0x80, .hi = 0xfc } }, .width = 188 };
const shift_jis_single_high = 0x80;
const shift_jis_halfwidth: Range = .{ .lo = 0xa1, .hi = 0xdf };
const shift_jis_halfwidth_base: u21 = 0xff61;
const shift_jis_private: struct { lo: u32, hi: u32 } = .{ .lo = 8836, .hi = 10715 };
const shift_jis_private_base: u21 = 0xe000;
const gbk: Grid = .{ .page = &pages.gbk, .leads = .{ .{ .lo = 0x81, .hi = 0xfe }, .{ .lo = 1, .hi = 0 } }, .trails = .{ .{ .lo = 0x40, .hi = 0x7e }, .{ .lo = 0x80, .hi = 0xfe } }, .width = 190 };
const gbk_euro_byte = 0x80;
const gbk_euro: u21 = 0x20ac;
const big5: Grid = .{ .page = &pages.big5, .leads = .{ .{ .lo = 0x81, .hi = 0xfe }, .{ .lo = 1, .hi = 0 } }, .trails = .{ .{ .lo = 0x40, .hi = 0x7e }, .{ .lo = 0xa1, .hi = 0xfe } }, .width = 157 };
const euc_kr: Grid = .{ .page = &pages.euc_kr, .leads = .{ .{ .lo = 0x81, .hi = 0xfe }, .{ .lo = 1, .hi = 0 } }, .trails = .{ .{ .lo = 0x41, .hi = 0xfe }, .{ .lo = 1, .hi = 0 } }, .width = 190 };

const State = enum(u8) { idle, busy, done };

// zlinter-disable no_global_vars - the tables are inflated once per process, guarded by state
var state: std.atomic.Value(State) = .init(.idle);
var words: [pages.words]u16 = undefined;
/// DRAFT: every code point of a table with its pointer, as `code_point << 32 | at`, ascending
var reverse: [pages.words]u64 = undefined;
// zlinter-enable no_global_vars

const deflated: [pages.deflated_len]u8 = blk: {
    @setEvalBranchQuota(pages.deflated.len * eval_per_char);
    var out: [pages.deflated_len]u8 = undefined;
    const len = std.base64.standard.decoderWithIgnore("\n").decode(&out, pages.deflated) catch @compileError("code_pages.deflated is not base64");
    if (len != out.len) @compileError("code_pages.deflated does not decode to deflated_len bytes");
    break :blk out;
};

const Decompressor = opaque {};
const Result = enum(c_int) { success, bad_data, short_output, insufficient_space, _ };
extern fn libdeflate_alloc_decompressor() ?*Decompressor;
extern fn libdeflate_free_decompressor(d: ?*Decompressor) void;
extern fn libdeflate_deflate_decompress(d: *Decompressor, in: [*]const u8, in_len: usize, out: [*]u8, out_len: usize, actual: ?*usize) Result;

fn inflate() error{OutOfMemory}!void {
    const d = libdeflate_alloc_decompressor() orelse return error.OutOfMemory;
    defer libdeflate_free_decompressor(d);
    const out = std.mem.sliceAsBytes(&words);
    var written: usize = 0;
    if (libdeflate_deflate_decompress(d, &deflated, deflated.len, out.ptr, out.len, &written) != .success or written != out.len) unreachable;
    var previous: u16 = 0;
    for (&words, &reverse, 0..) |*w, *r, at| {
        previous +%= std.mem.littleToNative(u16, w.*);
        w.* = previous;
        r.* = @as(u64, previous) << 32 | at;
    }
    std.mem.sortUnstable(u64, &reverse, {}, std.sort.asc(u64));
}

fn load() error{OutOfMemory}!void {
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

fn lookup(page: *const pages.Page, p: u32) ?u21 {
    if (p < page.first or p - page.first >= page.count) return null;
    const v = words[page.at + p - page.first];
    if (v != 0) return v;
    for (pages.wide) |w| {
        if (w.page == page and w.pointer == p) return w.code_point;
    }
    return null;
}

/// DRAFT: The lowest pointer of `page` whose code point is `cp`.
fn find(page: *const pages.Page, cp: u21) ?u32 {
    for (pages.wide) |w| {
        if (w.page == page and w.code_point == cp) return w.pointer;
    }
    var lo: usize = 0;
    var hi: usize = reverse.len;
    const key = @as(u64, cp) << 32 | page.at;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (reverse[mid] < key) lo = mid + 1 else hi = mid;
    }
    if (lo == reverse.len or reverse[lo] >> 32 != cp) return null;
    const at: u32 = @truncate(reverse[lo]);
    if (at >= page.at + page.count) return null;
    return at - page.at + page.first;
}

const Step = struct { code_point: u21, len: u8 };

fn pair(g: Grid, text: []const u8) ?Step {
    if (text.len < 2) return null;
    const p = g.pointer(text[0], text[1]) orelse return null;
    const cp = lookup(g.page, p) orelse return null;
    if (find(g.page, cp) != p) return null;
    return .{ .code_point = cp, .len = 2 };
}

fn step(page: CodePage, text: []const u8) ?Step {
    const b = text[0];
    switch (page) {
        .windows_1252 => return .{ .code_point = if (b < first_high) b else lookup(&pages.windows_1252, b - first_high) orelse return null, .len = 1 },
        .shift_jis => {
            if (b <= shift_jis_single_high) return .{ .code_point = b, .len = 1 };
            if (b >= shift_jis_halfwidth.lo and b <= shift_jis_halfwidth.hi) return .{ .code_point = @intCast(shift_jis_halfwidth_base + @as(u32, b) - shift_jis_halfwidth.lo), .len = 1 };
            if (text.len >= 2) {
                const p = shift_jis.pointer(b, text[1]) orelse return null;
                if (p >= shift_jis_private.lo and p <= shift_jis_private.hi) return .{ .code_point = @intCast(shift_jis_private_base + p - shift_jis_private.lo), .len = 2 };
            }
            return pair(shift_jis, text);
        },
        .gbk => {
            if (b < first_high) return .{ .code_point = b, .len = 1 };
            if (b == gbk_euro_byte) return .{ .code_point = gbk_euro, .len = 1 };
            return pair(gbk, text);
        },
        .euc_kr => return if (b < first_high) .{ .code_point = b, .len = 1 } else pair(euc_kr, text),
        .big5 => return if (b < first_high) .{ .code_point = b, .len = 1 } else pair(big5, text),
        .utf_8 => unreachable,
    }
}

fn ascii(text: []const u8) bool {
    for (text) |b| {
        if (b >= first_high) return false;
    }
    return true;
}

/// DRAFT: Whether `bytes` hold a control character but tab, line feed and carriage return: bytes no text holds.
pub fn binary(bytes: []const u8) bool {
    for (bytes) |b| {
        if (b < ' ' and b != '\t' and b != '\n' and b != '\r') return true;
    }
    return false;
}

/// DRAFT: Whether `text`, stored in `page`, converts to UTF-8 and back to the same bytes.
pub fn reads(page: CodePage, text: []const u8) error{OutOfMemory}!bool {
    if (ascii(text)) return true;
    if (page == .utf_8) return std.unicode.utf8ValidateSlice(text);
    try load();
    var i: usize = 0;
    while (i < text.len) i += (step(page, text[i..]) orelse return false).len;
    return true;
}

/// DRAFT: `text`, stored in `page`, in UTF-8: `text` itself when it is ASCII, else allocated with `gpa`; or
/// null when it does not convert to UTF-8 and back to the same bytes.
pub fn toUtf8(gpa: std.mem.Allocator, page: CodePage, text: []const u8) error{OutOfMemory}!?[]const u8 {
    if (ascii(text)) return text;
    if (page == .utf_8) return if (std.unicode.utf8ValidateSlice(text)) text else null;
    try load();
    var out: std.ArrayList(u8) = try .initCapacity(gpa, text.len * 2);
    errdefer out.deinit(gpa);
    var i: usize = 0;
    while (i < text.len) {
        const s = step(page, text[i..]) orelse {
            out.deinit(gpa);
            return null;
        };
        var buf: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(s.code_point, &buf) catch {
            out.deinit(gpa);
            return null;
        };
        try out.appendSlice(gpa, buf[0..n]);
        i += s.len;
    }
    return try out.toOwnedSlice(gpa);
}

fn code(page: CodePage, cp: u21, buf: *[2]u8) ?[]const u8 {
    if (cp < first_high or (page == .shift_jis and cp == shift_jis_single_high)) {
        buf[0] = @intCast(cp);
        return buf[0..1];
    }
    switch (page) {
        .windows_1252 => {
            buf[0] = @intCast(first_high + (find(&pages.windows_1252, cp) orelse return null));
            return buf[0..1];
        },
        .shift_jis => {
            if (cp >= shift_jis_halfwidth_base and cp <= shift_jis_halfwidth_base + shift_jis_halfwidth.hi - shift_jis_halfwidth.lo) {
                buf[0] = @intCast(cp - shift_jis_halfwidth_base + shift_jis_halfwidth.lo);
                return buf[0..1];
            }
            const private_end = shift_jis_private_base + shift_jis_private.hi - shift_jis_private.lo;
            const p = if (cp >= shift_jis_private_base and cp <= private_end) cp - shift_jis_private_base + shift_jis_private.lo else find(shift_jis.page, cp) orelse return null;
            buf.* = shift_jis.bytes(p);
            return buf;
        },
        .gbk => {
            if (cp == gbk_euro) {
                buf[0] = gbk_euro_byte;
                return buf[0..1];
            }
            buf.* = gbk.bytes(find(gbk.page, cp) orelse return null);
            return buf;
        },
        .euc_kr => {
            buf.* = euc_kr.bytes(find(euc_kr.page, cp) orelse return null);
            return buf;
        },
        .big5 => {
            buf.* = big5.bytes(find(big5.page, cp) orelse return null);
            return buf;
        },
        .utf_8 => unreachable,
    }
}

/// DRAFT: `utf8` in `page`: `utf8` itself when it is ASCII, else allocated with `gpa`; or null when a
/// character has no code in `page`.
pub fn fromUtf8(gpa: std.mem.Allocator, page: CodePage, utf8: []const u8) error{OutOfMemory}!?[]const u8 {
    if (ascii(utf8) or page == .utf_8) return utf8;
    try load();
    var out: std.ArrayList(u8) = try .initCapacity(gpa, utf8.len);
    errdefer out.deinit(gpa);
    var it: std.unicode.Utf8Iterator = .{ .bytes = utf8, .i = 0 };
    while (it.nextCodepoint()) |cp| {
        var buf: [2]u8 = undefined;
        try out.appendSlice(gpa, code(page, cp, &buf) orelse {
            out.deinit(gpa);
            return null;
        });
    }
    return try out.toOwnedSlice(gpa);
}

test toUtf8 {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const name = "\x96\xbc\x8f\xcc\x96\xa2\x90\xdd\x92\xe8 4";

    const utf8 = (try toUtf8(a, .shift_jis, name)).?;

    try std.testing.expectEqualStrings("名称未設定 4", utf8);
    try std.testing.expectEqualStrings(name, (try fromUtf8(a, .shift_jis, utf8)).?);
    try std.testing.expectEqualStrings("H\xc3\x9cll\xc2\xb0", (try toUtf8(a, .windows_1252, "H\xdcll\xb0")).?);
    try std.testing.expectEqual(null, try toUtf8(a, .gbk, "\xff\xff"));
}

const DoubleByte = struct { page: CodePage, leads: Range, trails: Range };

/// DRAFT: The double-byte pages a document's texts may establish, each with the pairs of its codes that
/// tell it from the others.
const telling = [_]DoubleByte{
    .{ .page = .shift_jis, .leads = .{ .lo = 0x81, .hi = 0x9f }, .trails = .{ .lo = 0x40, .hi = 0xfc } },
    .{ .page = .big5, .leads = .{ .lo = 0xa1, .hi = 0xf9 }, .trails = .{ .lo = 0x40, .hi = 0x7e } },
    .{ .page = .gbk, .leads = .{ .lo = 0xa1, .hi = 0xf7 }, .trails = .{ .lo = 0xa1, .hi = 0xfe } },
};

fn tellingPairs(d: DoubleByte, text: []const u8) ?u32 {
    var n: u32 = 0;
    var i: usize = 0;
    while (i < text.len) {
        const s = step(d.page, text[i..]) orelse return null;
        if (s.len == 2 and text[i] >= d.leads.lo and text[i] <= d.leads.hi and text[i + 1] >= d.trails.lo and text[i + 1] <= d.trails.hi) n += 1;
        i += s.len;
    }
    return n;
}

fn highPair(text: []const u8) bool {
    if (text.len < 2) return false;
    for (text[0 .. text.len - 1], text[1..]) |a, b| {
        if (a >= first_high and b >= first_high) return true;
    }
    return false;
}

fn control(text: []const u8) bool {
    for (text) |b| {
        if (b < ' ' and b != '\t' and b != '\n' and b != '\r') return true;
    }
    return false;
}

/// DRAFT: The page that texts with a byte of 0x80 or more and no control but tab, line feed and carriage
/// return establish: of the double-byte pages, the one that reads the most of those with two such bytes in a
/// row, ties going to the one that finds the most telling pairs, then to the first, unless at least as many
/// are UTF-8, which establishes UTF-8; Windows-1252 when neither establishes a page.
fn vote(texts: []const *Slice(u8)) error{OutOfMemory}!CodePage {
    try load();
    var utf_8: u32 = 0;
    var read: [telling.len]u32 = @splat(0);
    var told: [telling.len]u32 = @splat(0);
    for (texts) |t| {
        const b = t.items();
        if (ascii(b) or control(b)) continue;
        if (std.unicode.utf8ValidateSlice(b)) {
            utf_8 += 1;
        } else if (highPair(b)) {
            for (telling, &read, &told) |d, *r, *e| {
                const n = tellingPairs(d, b) orelse continue;
                r.* += 1;
                e.* += n;
            }
        }
    }
    var best: usize = 0;
    for (read[1..], told[1..], 1..) |r, e, k| {
        if (r > read[best] or (r == read[best] and e > told[best])) best = k;
    }
    if (utf_8 != 0 and utf_8 >= read[best]) return .utf_8;
    return if (told[best] != 0) telling[best].page else .windows_1252;
}

/// DRAFT: The code page of a document's texts: that of the region that saved it, else the one its texts
/// establish, if every text converts to UTF-8 and back to the same bytes in it; else Windows-1252, in which
/// every byte is a character.
pub fn choose(region: Region, texts: []const *Slice(u8)) error{OutOfMemory}!CodePage {
    const page: CodePage = switch (region) {
        .japanese => .shift_jis,
        .korean => .euc_kr,
        .chinese => .gbk,
        .french => .windows_1252,
        .us, _ => try vote(texts),
    };
    for (texts) |t| {
        if (!try reads(page, t.items())) return .windows_1252;
    }
    return page;
}

test choose {
    var gbk_text: Slice(u8) = .of("\xb2\xe2\xca\xd4");
    var latin: Slice(u8) = .of("caf\xe9");
    var sjis: Slice(u8) = .of("\x96\xbc\x8f\xcc");
    var plain: Slice(u8) = .of("plain");

    try std.testing.expectEqual(.gbk, try choose(.us, &.{ &gbk_text, &plain }));
    try std.testing.expectEqual(.windows_1252, try choose(.us, &.{ &gbk_text, &latin }));
    try std.testing.expectEqual(.shift_jis, try choose(.us, &.{&sjis}));
    try std.testing.expectEqual(.windows_1252, try choose(.us, &.{&plain}));
    try std.testing.expectEqual(.windows_1252, try choose(.japanese, &.{ &sjis, &latin }));

    var controlled: Slice(u8) = .of("\x83\x81\x83\x43\x0f");
    var kanji: Slice(u8) = .of("\x95\xb6\x8e\x9a\x97\xf1");
    var unit: Slice(u8) = .of("Volume (m\xc2\xb3)");
    var accented: Slice(u8) = .of("P\xc3\xa9ter");
    var lone: Slice(u8) = .of("Cha\xeene de format");
    var trail_in_ascii: Slice(u8) = .of("\xbc\xc6\xad\xc8\xb3\x5d\xa9\x77");
    var hanzi: Slice(u8) = .of("\xce\xb4\xc3\xfc\xc3\xfb");
    var unread: Slice(u8) = .of("\xef\xbb\xbf\xff");
    var copyright: Slice(u8) = .of("Copyright \xa9 2018");
    var swedish: Slice(u8) = .of("[A-Z\xc5\xc4\xd60-9]");

    try std.testing.expectEqual(.shift_jis, try choose(.us, &.{ &controlled, &kanji }));
    try std.testing.expectEqual(.utf_8, try choose(.us, &.{ &unit, &accented }));
    try std.testing.expectEqual(.windows_1252, try choose(.us, &.{&lone}));
    try std.testing.expectEqual(.big5, try choose(.us, &.{&trail_in_ascii}));
    try std.testing.expectEqual(.windows_1252, try choose(.us, &.{ &hanzi, &unread, &copyright }));
    try std.testing.expectEqual(.windows_1252, try choose(.us, &.{&swedish}));
}
