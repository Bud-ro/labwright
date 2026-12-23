//! DRAFT: Decides a document's text encoding: from the region its `vers` section records, a font table's platform
//! or a font's name, and otherwise by a vote of the texts that hold a byte of 0x80 or more; Windows-1252
//! when nothing decides.

const adopt = @import("../section/adopt.zig");
const codes = @import("../catalog/codes.zig");
const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const storage = @import("../storage.zig");
const Doc = lw.Doc;
const Span = lw.fields.Span;
const Encoding = lw.Summary.TextEncoding;
const Basis = lw.Summary.TextEncodingBasis;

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

pub fn detect(texts: []const []const u8) ?Verdict {
    var v: Votes = .{};
    for (texts) |t| v.add(t);
    return v.verdict();
}

pub const Region = enum(u16) { french = 1, japanese = 14, korean = 23, chinese = 33, _ };

pub fn ofRegion(region: u16) ?Encoding {
    return switch (@as(Region, @fromBackingInt(region))) {
        .french => .windows_1252,
        .japanese => .shift_jis,
        .korean => .euc_kr,
        .chinese => .gbk,
        _ => null,
    };
}

pub const Platform = enum(u16) { mac_os = 4, _ };

pub fn ofPlatform(platform: u16) ?Encoding {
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

pub fn ofFont(name: []const u8) ?Encoding {
    for (font_names) |f| if (std.mem.eql(u8, f.name, name)) return f.encoding;
    return null;
}

pub fn ofDocument(doc: *const Doc, high_texts: []const Span) Verdict {
    const sections = storage.held(doc, lw.Section);
    for (storage.held(doc, lw.Version)) |v| {
        const s = v.section.get(sections) orelse continue;
        if (s.tag != codes.tagOf(.vers) or s.id != adopt.saving_version_id) continue;
        if (ofRegion(v.region)) |e| return .{ .encoding = e, .basis = .region };
    }
    for (storage.held(doc, lw.FontTable)) |t| {
        if (ofPlatform(t.platform)) |e| return .{ .encoding = e, .basis = .platform };
    }
    for (storage.held(doc, lw.Font)) |f| {
        if (ofFont(doc.bytes(f.name))) |e| return .{ .encoding = e, .basis = .font };
    }
    var v: Votes = .{};
    for (high_texts) |t| v.add(doc.bytes(t));
    return v.verdict() orelse .{ .encoding = .windows_1252, .basis = .ascii };
}
