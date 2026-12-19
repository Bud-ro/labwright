const std = @import("std");

pub const signature = "\x89PNG\r\n\x1a\n";
pub const vi_chunk = "niVI";
pub const end_chunk = "IEND";
pub const type_at = 4;
pub const type_len = 4;
pub const data_at = 8;
pub const checksum_len = 4;
pub const min_chunk = data_at + checksum_len;

pub fn isPng(file: []const u8) bool {
    return std.mem.startsWith(u8, file, signature);
}

pub fn embedded(png: []const u8) error{ Truncated, Damaged, NoFileInside }![]const u8 {
    var at: u64 = signature.len;
    while (at + min_chunk <= png.len) {
        const start: usize = @intCast(at);
        const checksum_at = at + data_at + std.mem.readInt(u32, png[start..][0..4], .big);
        if (checksum_at + checksum_len > png.len) return error.Truncated;
        const end: usize = @intCast(checksum_at);
        const kind = png[start + type_at ..][0..type_len];
        if (std.mem.eql(u8, kind, vi_chunk)) {
            if (std.hash.Crc32.hash(png[start + type_at .. end]) != std.mem.readInt(u32, png[end..][0..4], .big)) return error.Damaged;
            return png[start + data_at .. end];
        }
        if (std.mem.eql(u8, kind, end_chunk)) return error.NoFileInside;
        at = checksum_at + checksum_len;
    }
    return if (at == png.len) error.NoFileInside else error.Truncated;
}
