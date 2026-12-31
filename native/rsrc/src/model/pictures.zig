//! DRAFT: The icons and pictures of a document. Every type is laid out for C.

const Bytes = @import("slice.zig").Bytes;
const HeapRect = @import("tree.zig").Rect;
const Slice = @import("slice.zig").Slice;

/// DRAFT: An icon of 32 by 32 pixels at one depth. A VI holds its icon at up to three depths; an LLB or a
/// menu holds icons of many ids.
pub const Icon = extern struct {
    id: i32,
    /// DRAFT: empty when it has none
    name: Slice(u8),
    depth: Depth,
    /// DRAFT: the rows top first, each left to right, every pixel the index of its color in the palette of
    /// `depth`: see `catalog.icon_palettes`
    pixels: [side * side]u8,

    pub const side = 32;

    /// DRAFT: Bits per pixel.
    pub const Depth = enum(u32) { one = 1, four = 4, eight = 8 };
};

/// DRAFT: A library's icon, at depths eight and one, and the mask both share.
pub const LibraryIcon = extern struct {
    /// DRAFT: of depth eight
    color: Icon,
    /// DRAFT: of depth one
    monochrome: Icon,
    /// DRAFT: the rows top first, each left to right, 1 where the pixel shows, else 0
    mask: [Icon.side * Icon.side]u8,
};

/// DRAFT: A drawing instruction of a value of LabVIEW's picture type, which holds its instructions one after another:
/// its opcode and the bytes after the word that counts them.
pub const Instruction = extern struct {
    opcode: Opcode,
    // TODO: the operands of the instructions are not decoded.
    bytes: Bytes,

    // TODO: the opcodes 0x04, 0x09, 0x0a, 0x10, 0x12, 0x1f and 0x29 are stored; what they draw is not established.
    pub const Opcode = enum(u16) {
        /// DRAFT: a pixel map: a word that counts its pixels' bytes, its bounds, its depth and its pixels
        pixmap = 0x1d,
        /// DRAFT: a pixel map and its mask
        masked_pixmap = 0x28,
        _,
    };
};

/// DRAFT: A picture of a document, a whole PNG or MNG file.
pub const Picture = extern struct {
    id: i32,
    file: Bytes,
};

/// DRAFT: The picture of a VI snippet: its size, and the frame in which it shows what the block diagram paints.
pub const Snippet = extern struct {
    width: u32,
    height: u32,
    frame: Frame,
    /// DRAFT: the rectangle of what the block diagram paints, wires aside, in the coordinates of its heap; empty where
    /// it paints nothing of positive size
    content: HeapRect = .{},
    /// DRAFT: what to add to the horizontal coordinate of a point of the block diagram's heap for the column of the
    /// picture that shows it; 0 where `frame` is none
    offset_h: i32 = 0,
    /// DRAFT: what to add to the vertical coordinate of a point of the block diagram's heap for the row of the picture
    /// that shows it; 0 where `frame` is none
    offset_v: i32 = 0,

    /// DRAFT: The frames LabVIEW draws a snippet's picture in, around the rectangle of what the block diagram paints,
    /// wires aside: the picture may be larger still only by the text of the labels at that rectangle's right or
    /// bottom edge, where no text lies at its left or top edge on that axis.
    pub const Frame = enum(u32) {
        /// DRAFT: the picture frames the block diagram in neither frame, or the document holds no block diagram
        none,
        /// DRAFT: 8 more columns and 32 more rows: 4 to each side, a border of 2 and a margin of 2, with a title bar
        /// of 24 above
        inset_4,
        /// DRAFT: 10 more columns and 29 more rows: 5 to each side, with a title bar of 19 above
        inset_5,
        /// DRAFT: 11 more columns and 36 more rows: 8 to the left and 3 to the right, 29 above and 7 below
        inset_8,

        /// DRAFT: How far from the picture's left and top the frame shows the rectangle, and by how many columns
        /// and rows it is wider and taller than the rectangle.
        pub fn margins(f: Frame) struct { left: i64, top: i64, width: i64, height: i64 } {
            return switch (f) {
                .none => .{ .left = 0, .top = 0, .width = 0, .height = 0 },
                .inset_4 => .{ .left = 4, .top = 28, .width = 8, .height = 32 },
                .inset_5 => .{ .left = 5, .top = 24, .width = 10, .height = 29 },
                .inset_8 => .{ .left = 8, .top = 29, .width = 11, .height = 36 },
            };
        }
    };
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
    /// DRAFT: the PNG file, or the pixels of a raster, rows top first; of depth 32, four bytes a pixel: a zero
    /// byte, then its red, green and blue
    data: Bytes,
    // TODO: the bytes the image stores after its data: 6 or 7 after most PNG files, more after some; after the
    // pixels of a raster of depth 8 2048 bytes that may be its palette; and after those of a raster of depth 32 a bit
    // a pixel, rows padded to a half-word, that may be its mask, every bit set where seen; not decoded.
    unknown: Bytes,

    pub const Form = enum(u32) { png, raster };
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
