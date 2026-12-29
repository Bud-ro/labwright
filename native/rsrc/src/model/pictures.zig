//! DRAFT: The icons and pictures of a document. Every type is laid out for C.

const Bytes = @import("slice.zig").Bytes;
const Slice = @import("slice.zig").Slice;

/// DRAFT: An icon of 32 by 32 pixels at one depth. A VI holds its icon at up to three depths; an LLB or a
/// menu holds icons of many ids.
pub const Icon = extern struct {
    id: i32,
    /// DRAFT: empty when it has none
    name: Slice(u8),
    depth: Depth,
    /// DRAFT: the rows top first, each left to right, every pixel the index of its color in the palette of
    /// `depth`: see `rgb`
    pixels: [side * side]u8,

    pub const side = 32;

    /// DRAFT: Bits per pixel.
    pub const Depth = enum(u32) { one = 1, four = 4, eight = 8 };

    /// DRAFT: The color of `index` at `depth` as 0xRRGGBB: at depth one 0 is white and 1 black; at four and
    /// eight the Mac OS standard palettes, whose eight-bit palette is a cube of six levels of each primary,
    /// red slowest, from white, then ramps of ten levels of red, green, blue and gray, then black.
    pub fn rgb(depth: Depth, index: u8) u32 {
        return switch (depth) {
            .one => if (index == 0) white else black,
            .four => sixteen[index & 0xf],
            .eight => if (index < cube_len) cubeColor(index) else if (index == black_index) black else rampColor(index - cube_len),
        };
    }

    test rgb {
        const std = @import("std");
        try std.testing.expectEqual(0xffffff, rgb(.eight, 0));
        try std.testing.expectEqual(0xffff00, rgb(.eight, 5));
        try std.testing.expectEqual(0xccffff, rgb(.eight, 36));
        try std.testing.expectEqual(0xee0000, rgb(.eight, 215));
        try std.testing.expectEqual(0x111111, rgb(.eight, 254));
        try std.testing.expectEqual(0x000000, rgb(.eight, 255));
        try std.testing.expectEqual(0xdd0000, rgb(.four, 3));
    }

    const white = 0xffffff;
    const black = 0x000000;
    const black_index = 255;
    const levels = 6;
    const level_step = 0x33;
    const cube_len = levels * levels * levels - 1;
    const ramp_len = 10;
    const ramp = [ramp_len]u8{ 0xee, 0xdd, 0xbb, 0xaa, 0x88, 0x77, 0x55, 0x44, 0x22, 0x11 };
    const sixteen = [16]u32{ 0xffffff, 0xffff00, 0xff6600, 0xdd0000, 0xff0099, 0x330099, 0x0000dd, 0x0099ff, 0x00bb00, 0x006600, 0x663300, 0x996633, 0xbbbbbb, 0x888888, 0x444444, 0x000000 };

    fn cubeColor(i: u8) u32 {
        const r: u32 = 0xff - level_step * @as(u32, i / (levels * levels));
        const g: u32 = 0xff - level_step * @as(u32, i / levels % levels);
        const b: u32 = 0xff - level_step * @as(u32, i % levels);
        return r << 16 | g << 8 | b;
    }

    fn rampColor(i: u8) u32 {
        const v: u32 = ramp[i % ramp_len];
        return switch (i / ramp_len) {
            0 => v << 16,
            1 => v << 8,
            2 => v,
            else => v << 16 | v << 8 | v,
        };
    }
};

/// DRAFT: A picture of a document, a whole PNG or MNG file.
pub const Picture = extern struct {
    id: i32,
    file: Bytes,
};

/// DRAFT: An image of a document, which an XNode and other objects draw: its size and depth, and a PNG file
/// or the pixels of a raster.
pub const Image = extern struct {
    id: i32,
    width: u16,
    height: u16,
    /// DRAFT: bits per pixel
    depth: u16,
    // TODO: not decoded; 29 in nearly every image, else 40.
    unknown_16: u16,
    // TODO: of a raster, the count of bytes of its pixels, which is width by height by depth over 8 in every
    // raster; of a PNG image, not decoded.
    unknown_22: u32,
    // TODO: not decoded; 0x00ffffff in every image.
    unknown_40: u32,
    // TODO: not decoded; 0 in most images, else 0xff, where `unknown_46` follows it.
    unknown_44: u16,
    // TODO: not decoded; stored where `unknown_44` is 0xff: 0 or 0x8000 before a PNG file, else 0.
    unknown_46: u16,
    form: Form,
    /// DRAFT: the PNG file, or the pixels of a raster, rows top first
    data: Bytes,
    // TODO: the bytes the image stores after its data: 6 or 7 after most PNG files, more after some, and after
    // the pixels of a raster of depth 8 2048 bytes that may be its palette; not decoded.
    unknown: Bytes,

    pub const Form = enum(u32) { png, raster };
};

// TODO: what a PICC resource records is not known; every one is twelve bytes, held as six half-words.
pub const Picc = extern struct {
    id: i32,
    unknown: [6]u16,
};

/// DRAFT: A Windows enhanced metafile (WEMF): its header, then its records, the end record last.
pub const Metafile = extern struct {
    id: i32,
    /// DRAFT: in device units
    bounds: Rect,
    /// DRAFT: in hundredths of a millimeter
    frame: Rect,
    version: u32,
    /// DRAFT: the size of the metafile the header states
    size: u32,
    /// DRAFT: the count of records the header states
    record_count: u32,
    handle_count: u16,
    description_length: u32,
    description_offset: u32,
    palette_entries: u32,
    /// DRAFT: the size of the reference device, in pixels
    device_width: u32,
    device_height: u32,
    /// DRAFT: the size of the reference device, in millimeters
    device_width_mm: u32,
    device_height_mm: u32,
    /// DRAFT: the bytes of the header past its fields
    header_rest: Bytes,
    records: Slice(Record),
    /// DRAFT: the bytes after the end record
    rest: Bytes,

    pub const Rect = extern struct { left: i32, top: i32, right: i32, bottom: i32 };

    /// DRAFT: A record of a metafile: its type and its parameters, read as little-endian words where the type gives
    /// their layout: all of them for a record of a fixed layout, the fixed fields of a bitmap record or of a comment
    /// that holds a Windows metafile, followed by what those fields place.
    pub const Record = extern struct {
        type: u32,
        words: Slice(u32) = .empty,
        /// DRAFT: of a bitmap record, the header and colors of its bitmap
        bitmap_info: Bytes = .empty,
        /// DRAFT: of a bitmap record, the pixels of its bitmap
        bits: Bytes = .empty,
        /// DRAFT: of a comment, the Windows metafile it holds
        windows_metafile: Bytes = .empty,
        /// DRAFT: the parameters not read
        rest: Bytes = .empty,
    };
};
