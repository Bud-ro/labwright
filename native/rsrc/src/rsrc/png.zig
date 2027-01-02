//! DRAFT: A PNG file that carries an RSRC file in its `niVI` chunk, as a VI snippet does, and the picture it
//! shows.

const std = @import("std");

const zlib = @import("zlib.zig");

pub const signature = "\x89PNG\r\n\x1a\n";
const file_chunk = "niVI";
const end_chunk = "IEND";
const header_chunk = "IHDR";
const palette_chunk = "PLTE";
const data_chunk = "IDAT";
const header_len = 13;
const length_len = 4;
const type_len = 4;
const crc_len = 4;

/// DRAFT: The RSRC file that the PNG file `png` carries, after checking its chunk's CRC.
pub fn file(png: []const u8) error{ NotRsrc, Damaged }![]const u8 {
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
        if (std.mem.eql(u8, kind, end_chunk)) return error.NotRsrc;
        at = crc_at + crc_len;
    }
    return if (at == png.len) error.NotRsrc else error.Damaged;
}

/// DRAFT: The chunks of a PNG file in the order it stores them, each its type and its data.
const Chunks = struct {
    png: []const u8,
    at: usize = signature.len,

    fn next(c: *Chunks) error{Damaged}!?struct { kind: []const u8, data: []const u8 } {
        if (c.at + length_len + type_len + crc_len > c.png.len) return if (c.at == c.png.len) null else error.Damaged;
        const len = std.mem.readInt(u32, c.png[c.at..][0..length_len], .big);
        const data_at = c.at + length_len + type_len;
        if (data_at + @as(u64, len) + crc_len > c.png.len) return error.Damaged;
        defer c.at = data_at + len + crc_len;
        return .{ .kind = c.png[c.at + length_len ..][0..type_len], .data = c.png[data_at..][0..len] };
    }
};

/// DRAFT: How a PNG file stores the samples of a pixel.
const ColorType = enum(u8) {
    gray = 0,
    rgb = 2,
    indexed = 3,
    gray_alpha = 4,
    rgba = 6,
    _,

    fn samples(t: ColorType) ?u8 {
        return switch (t) {
            .gray, .indexed => 1,
            .gray_alpha => 2,
            .rgb => 3,
            .rgba => 4,
            _ => null,
        };
    }
};

/// DRAFT: How a row of a PNG file is stored, from the bytes of the row above and the pixel before.
const Filter = enum(u8) { none, sub, up, average, paeth, _ };

/// DRAFT: The pixels of a picture, row after row from the top, each as 0xRRGGBB, a pixel that is not opaque
/// laid over the color the picture was decoded over.
pub const Picture = struct {
    width: u32,
    height: u32,
    pixels: []u32,

    /// DRAFT: The pixel at column `x` and row `y`, or null outside the picture.
    pub fn at(p: Picture, x: i64, y: i64) ?u32 {
        if (x < 0 or y < 0 or x >= p.width or y >= p.height) return null;
        return p.pixels[@intCast(@as(u64, @intCast(y)) * p.width + @as(u64, @intCast(x)))];
    }

    pub fn deinit(p: Picture, gpa: std.mem.Allocator) void {
        gpa.free(p.pixels);
    }
};

const max_side = 1 << 14;

pub const Size = struct { width: u32, height: u32 };

/// DRAFT: The width and height the header of the PNG file `png` gives, or null where it has no such header.
pub fn size(png: []const u8) ?Size {
    if (!std.mem.startsWith(u8, png, signature)) return null;
    var chunks: Chunks = .{ .png = png };
    const header = (chunks.next() catch return null) orelse return null;
    if (!std.mem.eql(u8, header.kind, header_chunk) or header.data.len != header_len) return null;
    return .{ .width = std.mem.readInt(u32, header.data[0..4], .big), .height = std.mem.readInt(u32, header.data[4..8], .big) };
}

/// DRAFT: The picture the PNG file `png` shows over the color `under`, 0xRRGGBB, of 8 bits a sample and not
/// interlaced, allocated with `gpa`.
pub fn picture(gpa: std.mem.Allocator, inflater: *zlib.Inflater, png: []const u8, under: u32) error{ OutOfMemory, NotPng, Damaged, Unsupported }!Picture {
    if (!std.mem.startsWith(u8, png, signature)) return error.NotPng;
    var chunks: Chunks = .{ .png = png };
    const header = (try chunks.next()) orelse return error.Damaged;
    if (!std.mem.eql(u8, header.kind, header_chunk) or header.data.len != header_len) return error.Damaged;
    const width = std.mem.readInt(u32, header.data[0..4], .big);
    const height = std.mem.readInt(u32, header.data[4..8], .big);
    const color: ColorType = @fromBackingInt(@intCast(header.data[9]));
    if (header.data[8] != 8 or header.data[12] != 0 or width == 0 or height == 0 or width > max_side or height > max_side) return error.Unsupported;
    const bpp: usize = color.samples() orelse return error.Unsupported;
    var palette: []const u8 = &.{};
    var data: std.ArrayList(u8) = .empty;
    defer data.deinit(gpa);
    while (try chunks.next()) |c| {
        if (std.mem.eql(u8, c.kind, palette_chunk)) palette = c.data;
        if (std.mem.eql(u8, c.kind, data_chunk)) try data.appendSlice(gpa, c.data);
        if (std.mem.eql(u8, c.kind, end_chunk)) break;
    }
    const stride = bpp * width;
    const raw = try gpa.alloc(u8, (stride + 1) * height);
    defer gpa.free(raw);
    if (!try inflater.stream(raw, data.items)) return error.Damaged;
    const pixels = try gpa.alloc(u32, @as(usize, width) * height);
    errdefer gpa.free(pixels);
    const zero = try gpa.alloc(u8, stride);
    defer gpa.free(zero);
    @memset(zero, 0);
    var above: []const u8 = zero;
    for (0..height) |y| {
        const line = raw[y * (stride + 1) ..][0 .. stride + 1];
        const row = line[1..];
        unfilter(std.enums.fromInt(Filter, line[0]) orelse return error.Damaged, row, above, bpp);
        for (0..width) |x| {
            const px = row[x * bpp ..][0..bpp];
            pixels[y * width + x] = switch (color) {
                .gray => gray(px[0]),
                .gray_alpha => over(gray(px[0]), px[1], under),
                .rgb => rgb(px[0], px[1], px[2]),
                .rgba => over(rgb(px[0], px[1], px[2]), px[3], under),
                .indexed => indexed: {
                    const i = @as(usize, px[0]) * 3;
                    if (i + 3 > palette.len) return error.Damaged;
                    break :indexed rgb(palette[i], palette[i + 1], palette[i + 2]);
                },
                _ => unreachable,
            };
        }
        above = row;
    }
    return .{ .width = width, .height = height, .pixels = pixels };
}

fn unfilter(f: Filter, row: []u8, above: []const u8, bpp: usize) void {
    for (row, 0..) |*b, i| {
        const a: u8 = if (i >= bpp) row[i - bpp] else 0;
        const c: u8 = if (i >= bpp) above[i - bpp] else 0;
        b.* +%= switch (f) {
            .none, _ => 0,
            .sub => a,
            .up => above[i],
            .average => @intCast((@as(u16, a) + above[i]) / 2),
            .paeth => paeth(a, above[i], c),
        };
    }
}

fn paeth(a: u8, b: u8, c: u8) u8 {
    const p = @as(i16, a) + b - c;
    const pa = @abs(p - a);
    const pb = @abs(p - b);
    const pc = @abs(p - c);
    return if (pa <= pb and pa <= pc) a else if (pb <= pc) b else c;
}

fn rgb(r: u8, g: u8, b: u8) u32 {
    return @as(u32, r) << 16 | @as(u32, g) << 8 | b;
}

fn gray(v: u8) u32 {
    return rgb(v, v, v);
}

fn over(color: u32, alpha: u8, under: u32) u32 {
    var out: u32 = 0;
    inline for (.{ 16, 8, 0 }) |shift| {
        const c: u32 = (color >> shift) & 0xff;
        const u: u32 = (under >> shift) & 0xff;
        out |= ((c * alpha + u * (0xff - @as(u32, alpha)) + 0x7f) / 0xff) << shift;
    }
    return out;
}

test picture {
    const gpa = std.testing.allocator;
    var deflater: zlib.Deflater = .{};
    defer deflater.deinit();
    var inflater: zlib.Inflater = .{};
    defer inflater.deinit();
    const raw = [_]u8{ @backingInt(Filter.none), 0x10, 0x20, 0x30, 0x01, 0x01, 0x01, @backingInt(Filter.up), 0x01, 0x00, 0x00, 0x00, 0x00, 0x00 };
    const envelope = try deflater.deflate(gpa, &raw);
    defer gpa.free(envelope);
    const ihdr = header_chunk ++ "\x00\x00\x00\x02\x00\x00\x00\x02\x08\x02\x00\x00\x00";
    const z = envelope[length_len..];
    var png: std.ArrayList(u8) = .empty;
    defer png.deinit(gpa);
    try png.appendSlice(gpa, signature ++ "\x00\x00\x00\x0d" ++ ihdr ++ "\x00\x00\x00\x00");
    var len: [4]u8 = undefined;
    std.mem.writeInt(u32, &len, @intCast(z.len), .big);
    try png.appendSlice(gpa, &len);
    try png.appendSlice(gpa, data_chunk);
    try png.appendSlice(gpa, z);
    try png.appendSlice(gpa, "\x00\x00\x00\x00\x00\x00\x00\x00" ++ end_chunk ++ "\x00\x00\x00\x00");

    const p = try picture(gpa, &inflater, png.items, 0xffffff);
    defer p.deinit(gpa);

    try std.testing.expectEqual(Size{ .width = 2, .height = 2 }, size(png.items).?);
    try std.testing.expectEqual(null, size(signature));

    try std.testing.expectEqual(0x102030, p.at(0, 0).?);
    try std.testing.expectEqual(0x010101, p.at(1, 0).?);
    try std.testing.expectEqual(0x112030, p.at(0, 1).?);
    try std.testing.expectEqual(null, p.at(2, 0));
    try std.testing.expectEqual(0xffffff, over(0, 0, 0xffffff));
    try std.testing.expectEqual(0x102030, over(0, 0, 0x102030));
}

test file {
    const chunk_type_and_data = file_chunk ++ "RSRC";
    var crc: [crc_len]u8 = undefined;
    std.mem.writeInt(u32, &crc, std.hash.Crc32.hash(chunk_type_and_data), .big);
    const png = signature ++ "\x00\x00\x00\x04" ++ chunk_type_and_data ++ crc;

    try std.testing.expectEqualStrings("RSRC", try file(png));
    try std.testing.expectError(error.NotRsrc, file(signature));
    try std.testing.expectError(error.NotRsrc, file("RSRC"));
}
