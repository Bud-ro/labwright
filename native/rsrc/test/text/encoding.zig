const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const encoding = internal.text.encoding;
const Encoding = lw.container.Summary.TextEncoding;
const Basis = lw.container.Summary.TextEncodingBasis;
const Verdict = encoding.Verdict;

fn expectDetected(want: Encoding, texts: []const []const u8) !void {
    const got = encoding.detect(texts) orelse return error.TestExpectedVerdict;
    try testing.expectEqual(want, got.encoding);
    try testing.expectEqual(Basis.detected, got.basis);
}

test "texts of ASCII alone give no verdict" {
    try testing.expectEqual(@as(?Verdict, null), encoding.detect(&.{ "Numeric", "error in (no error)" }));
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
    try testing.expectEqual(@as(?Encoding, .shift_jis), encoding.ofRegion(@backingInt(encoding.Region.japanese)));
    try testing.expectEqual(@as(?Encoding, null), encoding.ofRegion(0));
    try testing.expectEqual(@as(?Encoding, .utf_8), encoding.ofPlatform(@backingInt(encoding.Platform.mac_os)));
    try testing.expectEqual(@as(?Encoding, .gbk), encoding.ofFont("Microsoft YaHei UI"));
    try testing.expectEqual(@as(?Encoding, null), encoding.ofFont("Segoe UI"));
}
