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
