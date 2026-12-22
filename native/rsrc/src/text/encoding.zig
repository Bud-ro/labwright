//! DRAFT: Decides a document's text encoding: from the region its `vers` section records, a font table's platform
//! or a font's name, and otherwise by a vote of the texts that hold a byte of 0x80 or more; Windows-1252
//! when nothing decides.

const adopt = @import("../section/adopt.zig");
const api = @import("../api.zig");
const codes = @import("../catalog/codes.zig");
const doc_file = @import("../doc.zig");
const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const Doc = doc_file.Doc;
const Span = api.Span;
const Encoding = lw.container.Summary.TextEncoding;
const Basis = lw.container.Summary.TextEncodingBasis;

pub const Verdict = struct { encoding: Encoding, basis: Basis, contested: bool = false };

const Range = struct {
    lo: u8,
    hi: u8,

    fn has(r: Range, b: u8) bool {
        return b >= r.lo and b <= r.hi;
    }
};

fn inAny(ranges: []const Range, b: u8) bool {
    for (ranges) |r| if (r.has(b)) return true;
    return false;
}

const first_high = 0x80;
const allowed_controls = [_]u8{ '\t', '\n', '\r' };

/// DRAFT: Whether `c` is a control character other than tab, line feed and carriage return.
pub fn isStrayControl(c: u8) bool {
    return c < ' ' and std.mem.findScalar(u8, &allowed_controls, c) == null;
}

const DoubleByte = struct {
    encoding: Encoding,
    leads: []const Range,
    trails: []const Range,
    singles: []const Range = &.{},
    telling_leads: []const Range,
    telling_trails: []const Range,
};

const code_pages = [_]DoubleByte{
    .{
        .encoding = .shift_jis,
        .leads = &.{ .{ .lo = 0x81, .hi = 0x9f }, .{ .lo = 0xe0, .hi = 0xfc } },
        .trails = &.{ .{ .lo = 0x40, .hi = 0x7e }, .{ .lo = 0x80, .hi = 0xfc } },
        .singles = &.{.{ .lo = 0xa1, .hi = 0xdf }},
        .telling_leads = &.{.{ .lo = 0x81, .hi = 0x9f }},
        .telling_trails = &.{.{ .lo = 0x40, .hi = 0xfc }},
    },
    .{
        .encoding = .gbk,
        .leads = &.{.{ .lo = 0x81, .hi = 0xfe }},
        .trails = &.{ .{ .lo = 0x40, .hi = 0x7e }, .{ .lo = 0x80, .hi = 0xfe } },
        .telling_leads = &.{.{ .lo = 0xa1, .hi = 0xf7 }},
        .telling_trails = &.{.{ .lo = 0xa1, .hi = 0xfe }},
    },
    .{
        .encoding = .big5,
        .leads = &.{.{ .lo = 0x81, .hi = 0xfe }},
        .trails = &.{ .{ .lo = 0x40, .hi = 0x7e }, .{ .lo = 0xa1, .hi = 0xfe } },
        .telling_leads = &.{.{ .lo = 0xa1, .hi = 0xf9 }},
        .telling_trails = &.{.{ .lo = 0x40, .hi = 0x7e }},
    },
    .{
        .encoding = .euc_kr,
        .leads = &.{.{ .lo = 0x81, .hi = 0xfe }},
        .trails = &.{ .{ .lo = 0x41, .hi = 0x5a }, .{ .lo = 0x61, .hi = 0x7a }, .{ .lo = 0x81, .hi = 0xfe } },
        .telling_leads = &.{},
        .telling_trails = &.{},
    },
};

const page = struct {
    const shift_jis = 0;
    const gbk = 1;
    const big5 = 2;
    const euc_kr = 3;
};

fn readsAs(cp: DoubleByte, text: []const u8) ?u32 {
    var telling: u32 = 0;
    var i: usize = 0;
    while (i < text.len) {
        const b = text[i];
        if (b < first_high or inAny(cp.singles, b)) {
            i += 1;
            continue;
        }
        if (!inAny(cp.leads, b) or i + 1 >= text.len or !inAny(cp.trails, text[i + 1])) return null;
        if (inAny(cp.telling_leads, b) and inAny(cp.telling_trails, text[i + 1])) telling += 1;
        i += 2;
    }
    return telling;
}

fn isBinary(text: []const u8) bool {
    for (text) |b| {
        if (isStrayControl(b)) return true;
    }
    return false;
}

fn hasHigh(text: []const u8) bool {
    for (text) |b| if (b >= first_high) return true;
    return false;
}

fn hasHighPair(text: []const u8) bool {
    if (text.len < 2) return false;
    for (text[0 .. text.len - 1], text[1..]) |a, b| if (a >= first_high and b >= first_high) return true;
    return false;
}

const Votes = struct {
    any_high: bool = false,
    utf_8: u32 = 0,
    texts: [code_pages.len]u32 = @splat(0),
    telling: [code_pages.len]u32 = @splat(0),

    fn add(v: *Votes, text: []const u8) void {
        if (!hasHigh(text)) return;
        v.any_high = true;
        if (isBinary(text)) return;
        if (std.unicode.utf8ValidateSlice(text)) {
            v.utf_8 += 1;
            return;
        }
        if (!hasHighPair(text)) return;
        for (code_pages, 0..) |cp, k| {
            const telling = readsAs(cp, text) orelse continue;
            v.texts[k] += 1;
            v.telling[k] += telling;
        }
    }

    fn verdict(v: *const Votes) ?Verdict {
        if (!v.any_high) return null;
        var best = v.utf_8;
        for (v.texts) |n| best = @max(best, n);
        if (best == 0) return .{ .encoding = .windows_1252, .basis = .detected };
        if (v.utf_8 == best) return .{ .encoding = .utf_8, .basis = .detected };
        var top: [code_pages.len]bool = undefined;
        var told: u32 = 0;
        for (&top, v.texts, v.telling) |*t, n, e| {
            t.* = n == best;
            told += @intFromBool(t.* and e != 0);
        }
        const contested = told > 1;
        const e = v.telling;
        const encoding: Encoding = if (top[page.shift_jis] and e[page.shift_jis] != 0 and e[page.shift_jis] >= e[page.gbk])
            .shift_jis
        else if (top[page.big5] and e[page.big5] != 0)
            .big5
        else if (top[page.gbk] and e[page.gbk] != 0)
            .gbk
        else if (top[page.euc_kr] and !top[page.shift_jis] and !top[page.gbk] and !top[page.big5])
            .euc_kr
        else
            .windows_1252;
        return .{ .encoding = encoding, .basis = .detected, .contested = contested };
    }
};

fn detect(texts: []const []const u8) ?Verdict {
    var v: Votes = .{};
    for (texts) |t| v.add(t);
    return v.verdict();
}

const Region = enum(u16) { french = 1, japanese = 14, korean = 23, chinese = 33, _ };

fn ofRegion(region: u16) ?Encoding {
    return switch (@as(Region, @fromBackingInt(region))) {
        .french => .windows_1252,
        .japanese => .shift_jis,
        .korean => .euc_kr,
        .chinese => .gbk,
        _ => null,
    };
}

const Platform = enum(u16) { mac_os = 4, _ };

fn ofPlatform(platform: u16) ?Encoding {
    return switch (@as(Platform, @fromBackingInt(platform))) {
        .mac_os => .utf_8,
        _ => null,
    };
}

const FontName = struct { name: []const u8, encoding: Encoding };

const font_names = [_]FontName{
    .{ .name = "Microsoft YaHei UI", .encoding = .gbk },
    .{ .name = "SimSun", .encoding = .gbk },
    .{ .name = "Microsoft JhengHei UI", .encoding = .big5 },
    .{ .name = "Yu Gothic UI", .encoding = .shift_jis },
    .{ .name = "\x83\x81\x83\x43\x83\x8a\x83\x49", .encoding = .shift_jis },
    .{ .name = "\xb8\xbc\xc0\xba\x20\xb0\xed\xb5\xf1", .encoding = .euc_kr },
};

fn ofFont(name: []const u8) ?Encoding {
    for (font_names) |f| if (std.mem.eql(u8, f.name, name)) return f.encoding;
    return null;
}

pub fn ofDocument(doc: *const Doc, high_texts: []const Span) Verdict {
    const sections = doc.held(.section);
    for (doc.held(.version)) |v| {
        const s = v.section.get(sections) orelse continue;
        if (s.tag != codes.tagOf(.vers) or s.id != adopt.saving_version_id) continue;
        if (ofRegion(v.region)) |e| return .{ .encoding = e, .basis = .region };
    }
    for (doc.held(.font_table)) |t| {
        if (ofPlatform(t.platform)) |e| return .{ .encoding = e, .basis = .platform };
    }
    for (doc.held(.font)) |f| {
        if (ofFont(doc.bytes(f.name))) |e| return .{ .encoding = e, .basis = .font };
    }
    var v: Votes = .{};
    for (high_texts) |t| v.add(doc.bytes(t));
    return v.verdict() orelse .{ .encoding = .windows_1252, .basis = .ascii };
}

const testing = std.testing;

fn expectDetected(want: Encoding, texts: []const []const u8) !void {
    const got = detect(texts) orelse return error.TestExpectedVerdict;
    try testing.expectEqual(want, got.encoding);
    try testing.expectEqual(Basis.detected, got.basis);
}

test "texts of ASCII alone give no verdict" {
    try testing.expectEqual(@as(?Verdict, null), detect(&.{ "Numeric", "error in (no error)" }));
}

test "a text holding a control byte votes for no code page" {
    try expectDetected(.windows_1252, &.{"\xbf\xec\x0f\xcd"});
    try expectDetected(.shift_jis, &.{ "\x83\x81\x83\x43\x0f", "\x95\xb6\x8e\x9a\x97\xf1" });
}

test "valid UTF-8 is UTF-8" {
    try expectDetected(.utf_8, &.{ "Volume (m\xc2\xb3)", "P\xc3\xa9ter" });
}

test "lone high bytes between ASCII are Windows-1252" {
    try expectDetected(.windows_1252, &.{ "Cha\xeene de format", "Volume (m\xb3)" });
}

test "kana and level-one kanji are Shift-JIS" {
    try expectDetected(.shift_jis, &.{"\x95\xb6\x8e\x9a\x97\xf1"});
    try expectDetected(.shift_jis, &.{"\x83\x7e\x83\x8a\x95\x62\x91\xd2\x8b\x40\x8e\x9e\x8a\xd4"});
}

test "GB2312 hanzi are GBK" {
    try expectDetected(.gbk, &.{ "\xce\xb4\xc3\xfc\xc3\xfb 6", "\xca\xb1\xbc\xe4\xb2\xee\xb1\xf0" });
}

test "a trail byte in the ASCII range after a high lead is Big5" {
    try expectDetected(.big5, &.{"\xbc\xc6\xad\xc8\xb3\x5d\xa9\x77"});
}

test "a run no double-byte code page reads is Windows-1252" {
    try expectDetected(.windows_1252, &.{"[A-Z\xc5\xc4\xd60-9]"});
}

test "the most texts decide, and a text no code page reads does not vote" {
    try expectDetected(.gbk, &.{ "\xce\xb4\xc3\xfc\xc3\xfb", "\xef\xbb\xbf\xff", "Copyright \xa9 2018" });
}

test "hints map the codes the corpus shows" {
    try testing.expectEqual(@as(?Encoding, .shift_jis), ofRegion(@backingInt(Region.japanese)));
    try testing.expectEqual(@as(?Encoding, null), ofRegion(0));
    try testing.expectEqual(@as(?Encoding, .utf_8), ofPlatform(@backingInt(Platform.mac_os)));
    try testing.expectEqual(@as(?Encoding, .gbk), ofFont("Microsoft YaHei UI"));
    try testing.expectEqual(@as(?Encoding, null), ofFont("Segoe UI"));
}
