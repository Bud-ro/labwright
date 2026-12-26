const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const utf8 = internal.text.utf8;
const gpa = testing.allocator;
const Encoding = lw.Derived.Summary.TextEncoding;

fn expectText(e: Encoding, source: []const u8, want: []const u8, fallback: bool) !void {
    try utf8.load();
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try testing.expectEqual(fallback, try utf8.convert(gpa, e, source, &out));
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
