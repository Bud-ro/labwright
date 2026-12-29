//! DRAFT: What a document records about itself beside its panels and diagrams: its fonts, its history and
//! its signatures. Every type is laid out for C.

const Object = @import("tree.zig").Object;
const Path = @import("deps.zig").Path;
const Rect = @import("tree.zig").Rect;
const Slice = @import("slice.zig").Slice;
const Variant = @import("tree.zig").Variant;

// TODO: which texts name which font, and the roles of the three predefined fonts, are not decoded.
/// DRAFT: The fonts of a document; the first three are predefined.
pub const Fonts = extern struct {
    // TODO: the platform that saved the fonts; 2 in nearly every file, else 1, 3 or 4.
    platform: u16,
    items: Slice(Font),
};

pub const Font = extern struct {
    // TODO: bold is read as the inspector draws labels to match LabVIEW's renders of snippets, which no corpus law
    // establishes; three fonts hold a weight of 1, whose meaning is not known.
    pub const Weight = enum(u16) { normal = 0, bold = 1000, not_set = 0x8000, _ };

    /// DRAFT: empty for a font named by its place alone
    name: Slice(u8),
    /// DRAFT: in points; 0x8000 when not set
    size: u16,
    // TODO: not decoded; 0, 4, 128 or 132 in nearly every font.
    unknown_6: u8,
    // TODO: the style bits are not decoded.
    style: u8,
    weight: Weight,
    // TODO: equal to `size` in most fonts that set one; the inspector lays out a line of text this many pixels
    // high to match LabVIEW's renders of snippets, which no corpus law establishes.
    cell_height: u16,
    // TODO: not decoded.
    unknown_12: u16,
    // TODO: not decoded.
    unknown_14: u16,
};

/// DRAFT: A text of the front panel or block diagram of a file of LabVIEW 8.5 or earlier, which a label or a part
/// names by id.
pub const TextRecord = extern struct {
    id: i32,
    // TODO: not decoded.
    unknown_0: u32,
    // TODO: not decoded.
    unknown_4: u32,
    // TODO: not decoded.
    unknown_8: u32,
    // TODO: not decoded; read as the bounds of the text by the old reader.
    bounds: Rect,
    // TODO: not decoded.
    unknown_20: [4]u32,
    // TODO: read as the background color by the old reader, 0x01000000 for none; not established.
    unknown_36: [2]u32,
    // TODO: not decoded.
    unknown_44: [7]u32,
    /// DRAFT: the texts of its runs, in order
    runs: Slice(Slice(u8)),
};

/// DRAFT: The revision history of a VI, which the History window shows.
pub const History = extern struct {
    // TODO: not decoded; 1024 in nearly every file.
    flags: u32,
    /// DRAFT: the revision number
    revision: u32,
    // TODO: not decoded; 0 or 4.
    unknown_16: u32,
    // TODO: not decoded; zero in nearly every file.
    unknown_rect: Rect,
    // TODO: not decoded.
    unknown_36: u32,
};

/// DRAFT: A text after a word that counts its bytes, as STRG and HLPW store one.
pub const StoredText = extern struct {
    text: Slice(u8),
    // TODO: whether zero bytes follow the text up to a multiple of 32 bytes, as in some files; what decides it is not
    // known.
    padded: bool,
};

// TODO: what a STR resource holds the string or variant of is not known: in a VI variants by id, in an LLB the texts
// "libraryn VIs" and "libraryn Ctrls" of ids 1 and 2.
/// DRAFT: A STR resource: one Pascal string filling it, else a flattened variant.
pub const Str = extern struct {
    id: i32,
    kind: Kind,
    as: extern union {
        text: Slice(u8),
        variant: *const Variant,
    },

    pub const Kind = enum(u32) { text, variant };
};

/// DRAFT: Two words whose meaning is not known.
pub const WordPair = extern struct {
    unknown_0: u32,
    unknown_4: u32,
};

/// DRAFT: Two half-words whose meaning is not known.
pub const HalfPair = extern struct {
    unknown_0: u16,
    unknown_2: u16,
};

// TODO: a record stored only in facade VIs; what it means is not known.
pub const FacadeRect = extern struct {
    // TODO: 0x0800 in every file.
    unknown_0: u16,
    bounds: Rect,
};

/// DRAFT: A named value a VI or control keeps beside its panels and diagrams.
pub const NamedValue = extern struct {
    name: Slice(u8),
    /// DRAFT: its value; of no bytes where `icon_edit` holds the string it is
    value: Variant,
    /// DRAFT: of the tag NI_IconEditor, the icon edit its string holds
    icon_edit: ?*const IconEdit = null,
};

/// DRAFT: What the icon editor keeps of a VI's icon: its version, then an object of a LabVIEW class that holds the
/// layers the icon is composed of.
pub const IconEdit = extern struct {
    /// DRAFT: the version of the icon editor, in printable ASCII
    version: Slice(u8),
    class: FlatClass,
    // TODO: two half-words not decoded.
    unknown_0: u16,
    unknown_2: u16,
    // TODO: a path not decoded.
    unknown_path: Path,
    // TODO: bytes the old reader named the composite; not decoded.
    composite: Slice(u8),
    layers: Slice(IconLayer),
    // TODO: four texts not decoded.
    texts: Slice(Slice(u8)),
    unknown_words: [4]u32,
    /// DRAFT: the name of a font
    font: Slice(u8),
    unknown_end: [5]u8,
};

/// DRAFT: The class an object of a LabVIEW class is flattened as: its qualified name, outermost first, and its version.
pub const FlatClass = extern struct {
    names: Slice(Slice(u8)),
    major: u16,
    minor: u16,
    fix: u16,
    build: u16,
};

/// DRAFT: A layer of an icon edit, an object of a LabVIEW class of its own: its picture and its name.
pub const IconLayer = extern struct {
    class: FlatClass,
    unknown_0: i32,
    unknown_4: i32,
    picture: IconPicture,
    name: Slice(u8),
    unknown_end_0: u8,
    unknown_end_1: u8,
    unknown_end_2: u16,
};

/// DRAFT: The picture of a layer: one drawing instruction of a pixel map, or of a pixel map and a mask, or bytes
/// not decoded.
pub const IconPicture = extern struct {
    form: Form,
    bounds: Rect = .{},
    /// DRAFT: the bits of a pixel
    depth: u16 = 0,
    unknown_20: u32 = 0,
    unknown_24: u32 = 0,
    unknown_28: u16 = 0,
    pixels: Slice(u8) = .empty,
    /// DRAFT: of form masked, the mask
    mask: Slice(u8) = .empty,
    // TODO: of form other, the bytes not decoded.
    unknown: Slice(u8) = .empty,

    pub const Form = enum(u32) { pixmap, masked, other };
};

// TODO: what LabVIEW keeps of the page setup for printing is not decoded. The names are those the old reader gave,
// which no corpus law establishes; the words are little-endian, in a few files byte-swapped.
/// DRAFT: The page setup of a VI for printing.
pub const PageSetup = extern struct {
    // TODO: 1, or 0x01000000 in a few files.
    unknown_4: u32,
    unknown_8: u32,
    unknown_12: u32,
    printable_height_pixels: u16,
    printable_width_pixels: u16,
    printable_height_points: u16,
    printable_width_points: u16,
    pixels_per_point: u32,
    unknown_36: u32,
    // TODO: big-endian; 2 in nearly every file.
    unknown_40: u32,
    // TODO: big-endian; 0 or 1.
    unknown_44: u32,
    unknown_76: [4]u32,
    margins: [4]u32,
    unknown_108: u32,
    // TODO: equal to the printable height and width in points in every file but one.
    unknown_112: [2]u16,
    // TODO: one half in every file.
    unknown_116: f32,
    // TODO: big-endian words after the record; one file holds two.
    unknown_tail: Slice(u32),
};

/// DRAFT: The bookmarks of the block diagram: free labels whose text holds a word led by '#'.
pub const Bookmarks = extern struct {
    // TODO: a list of the bookmarks each after a number, beside the plain list; what the number means is not known.
    unknown_numbered: Slice(NumberedBookmark),
    items: Slice(Bookmark),
};

pub const Bookmark = extern struct {
    label: *const Object,
    /// DRAFT: a word of the label's text led by '#', or in some files a line of the text that holds one
    name: Slice(u8),
};

pub const NumberedBookmark = extern struct {
    number: u32,
    bookmark: Bookmark,
};

/// DRAFT: An object of the block diagram and a number beside it, as SUID and BNID pair them.
pub const NumberedObject = extern struct {
    object: *const Object,
    // TODO: not decoded; it does not fall from one pair to the next in most lists.
    number: u32,
};

// TODO: what a BFAL record means is not decoded.
pub const BfalRecord = extern struct {
    // TODO: the oid of an object of the block diagram in nearly every record, not falling from one record to the next.
    unknown_0: u32,
    unknown_4: u32,
    // TODO: odd in nearly every record.
    unknown_8: u8,
};

// TODO: what a GCDI record means is not decoded.
pub const GcdiRecord = extern struct {
    kind: Kind,
    /// DRAFT: 0 in a record that closes a scope, which stores none
    word: u32,

    pub const Kind = enum(u8) { item = 1, open = 2, close = 3, _ };
};

/// DRAFT: The tags of an object of the front panel or block diagram.
pub const ObjectTags = extern struct {
    object: *const Object,
    tags: Slice(NamedValue),
};

// TODO: an entry of HBIN, beside the texts of HBUF; not decoded.
pub const HbinEntry = extern struct {
    unknown: [5]u32,
};

/// DRAFT: A conditional compilation symbol and its value when the VI was saved.
pub const Symbol = extern struct {
    name: Slice(u8),
    value: Slice(u8),
};

// TODO: the regions of machine code and data, the fixups and the trailer are not decoded. The old reader framed them,
// its words little-endian: a word, the architecture (i386 and m386 of 4-byte addresses, wx64, mx64 and AM64 of 8), the
// place of the fixup table, a word whose bit 0x100 adds two words after the head, a word and the characters code; then
// a zero address and an address that places the trailer. In one form the table is the mark 0xBADEEBAD, the counts of
// imports and regions, two zero words and the start of each region, the regions filling the body from the head to the
// table; then each import, two half-words and its fixups, then each region's start and its fixups, a fixup a half-word,
// the index of its region, an offset and a word, all after a word that counts them; then the trailer, the characters
// CODE, a word, two zero addresses and its own place, and texts each after a word that counts it, padded to four. In
// the other form one region runs to the table, then pairs of words up to a word 1, a zero address, runs of half-words
// each after a half-word that counts them, after a half-word that counts the runs, zeros, the trailer and, where the
// body goes on, the texts.
/// DRAFT: The compiled code of a VI for one target.
pub const Code = extern struct {
    id: i32,
    bytes: Slice(u8),
};
