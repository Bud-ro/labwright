//! DRAFT: A PNG image that carries an RSRC file in its `niVI` chunk, as a VI snippet does.

const std = @import("std");

/// DRAFT: The eight bytes every PNG image starts with.
pub const signature = "\x89PNG\r\n\x1a\n";
const file_chunk = "niVI";
const end_chunk = "IEND";
const length_len = 4;
const type_len = 4;
const crc_len = 4;

/// DRAFT: The RSRC file that the PNG image `png` carries, after checking its chunk's CRC.
pub fn file(png: []const u8) error{ NotRsrc, Damaged, NoFileInside }![]const u8 {
    if (!std.mem.startsWith(u8, png, signature)) return error.NotRsrc;
    var at: u64 = signature.len;
    while (at + length_len + type_len + crc_len <= png.len) {
        const start: usize = @intCast(at);
        const data_at = start + length_len + type_len;
        const crc_at = data_at + @as(u64, std.mem.readInt(u32, png[start..][0..length_len], .big));
        if (crc_at + crc_len > png.len) return error.Damaged;
        const end: usize = @intCast(crc_at);
        const kind = png[start + length_len ..][0..type_len];
        if (std.mem.eql(u8, kind, file_chunk)) {
            if (std.hash.Crc32.hash(png[start + length_len .. end]) != std.mem.readInt(u32, png[end..][0..crc_len], .big)) return error.Damaged;
            return png[data_at..end];
        }
        if (std.mem.eql(u8, kind, end_chunk)) return error.NoFileInside;
        at = crc_at + crc_len;
    }
    return if (at == png.len) error.NoFileInside else error.Damaged;
}

test file {
    const chunk_type_and_data = file_chunk ++ "RSRC";
    var crc: [crc_len]u8 = undefined;
    std.mem.writeInt(u32, &crc, std.hash.Crc32.hash(chunk_type_and_data), .big);
    const png = signature ++ "\x00\x00\x00\x04" ++ chunk_type_and_data ++ crc;
    try std.testing.expectEqualStrings("RSRC", try file(png));
    try std.testing.expectError(error.NoFileInside, file(signature));
    try std.testing.expectError(error.NotRsrc, file("RSRC"));
}
