const std = @import("std");

pub const printable_first = 0x20;
pub const printable_end = 0x7f;
pub const max_pascal_len = 0xff;

pub fn be16(bytes: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, bytes[at..][0..2], .big);
}

pub fn be32(bytes: []const u8, at: usize) u32 {
    return std.mem.readInt(u32, bytes[at..][0..4], .big);
}

pub fn putBe32(bytes: []u8, at: usize, value: u32) void {
    std.mem.writeInt(u32, bytes[at..][0..4], value, .big);
}

pub fn isPrintable(byte: u8) bool {
    return byte >= printable_first and byte < printable_end;
}

pub fn allPrintable(bytes: []const u8) bool {
    for (bytes) |byte| {
        if (!isPrintable(byte)) return false;
    }
    return true;
}

pub fn countPrintable(bytes: []const u8) usize {
    var count: usize = 0;
    for (bytes) |byte| count += @intFromBool(isPrintable(byte));
    return count;
}

pub fn trailingPascalStart(bytes: []const u8) ?usize {
    if (bytes.len < 2) return null;
    var len: usize = @min(bytes.len - 1, max_pascal_len);
    while (len >= 1) : (len -= 1) {
        const at = bytes.len - 1 - len;
        if (bytes[at] == len and allPrintable(bytes[at + 1 ..])) return at;
    }
    return null;
}

test trailingPascalStart {
    try std.testing.expectEqual(4, trailingPascalStart(&.{ 0, 1, 2, 3, 2, 'a', 'b' }));
    try std.testing.expectEqual(null, trailingPascalStart(&.{ 5, 0xff, 0xfe, 0 }));
    try std.testing.expectEqual(null, trailingPascalStart(&.{}));
    try std.testing.expectEqual(null, trailingPascalStart(&.{1}));
}
