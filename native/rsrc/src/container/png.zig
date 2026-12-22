//! DRAFT: Finds the RSRC image that a PNG file carries in its `niVI` chunk, after checking the chunk's CRC.

const std = @import("std");

pub const signature = "\x89PNG\r\n\x1a\n";
const vi_chunk = "niVI";
const end_chunk = "IEND";
const type_at = 4;
const type_len = 4;
const data_at = 8;
const checksum_len = 4;
const min_chunk = data_at + checksum_len;

pub fn hasSignature(file: []const u8) bool {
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
