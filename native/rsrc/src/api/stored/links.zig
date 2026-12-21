//! STORED: links

const api = @import("../../api.zig");
const table = api.table;
const Ref = api.Ref;
const Run = api.Run;
const Meta = api.Meta;
const select = api.select;
const TextSpan = table.TextSpan;
const BytesSpan = table.BytesSpan;
const Undecoded = table.Undecoded;
const Bool = table.Bool;
const Fourcc = api.Fourcc;

/// One list of the file's links. The links of a list are consecutive rows, and the lists cover LW_T_LINK
/// in order.
pub const LinkList = extern struct {
    section: Ref(.section),
    version: u16,
    /// 1 when qualified_name and the words below are present in the file, between the root and the
    /// links; observed exactly in the files saved before LabVIEW 14
    has_library: Bool(u16),
    /// the four characters at the root of the list: in LIvi the file type, LVIN or in a control
    /// LVCC; else BDHP, FPHP or VIDS
    root: Fourcc,
    /// the file's own qualified name: the LabVIEW libraries that own it, outermost first, then its
    /// name, joined by ':'
    qualified_name: TextSpan,
    /// numbers; role not known
    words: Run(.word),
    links: Run(.link),
    /// what follows the last link the reader could read. Links carry no length of their own, so a
    /// link whose kind the grammar does not know ends the walk
    rest: Undecoded,

    pub const meta: Meta(LinkList) = .{
        .table = .link_list,
        .layer = .stored,
        .role_unknown = &.{.words},
        .placed_fields = true,
    };
};

/// One thing the file depends on: a VI it calls, a shared library, a LabVIEW class and the like. The
/// links of a list are consecutive rows.
pub const Link = extern struct {
    /// the link's kind, such as IUVI for a VI the file calls
    kind: Fourcc,
    /// its whole body, in file order
    parts: Run(.link_part),

    pub const meta: Meta(Link) = .{
        .table = .link,
        .layer = .stored,
    };
};

/// How a link part is written. The comment of each kind says what lw_link_part.value, extent and bytes
/// hold.
pub const LinkPartKind = enum(u16) {
    /// a qualified name. value: its first row of LW_T_TEXT. extent: its count
    name,
    /// a path. value: the path's four-character form. bytes: its body
    path,
    /// bytes: a text
    text,
    /// value: a number. extent: the bytes it took
    number,
    /// value: its first row of LW_T_WORD. extent: its count
    words,
    /// undecoded: bytes the grammar steps over; for slot LW_LINK_SLOT_API_CACHE_DATA, the bytes
    /// after a big-endian u32 that counts them
    skip,
};

/// Which piece of its kind's grammar a link part is.
pub const LinkSlot = enum(u16) {
    /// the target's qualified name: the LabVIEW libraries that own it, outermost first, then its
    /// name
    basic_name,
    /// the path of the target file: a link's first path
    basic_path,
    /// the four bytes after a path of no bytes
    path_empty_tail,
    /// the bytes after the basic path, in files of LabVIEW 8.5 and later
    basic_tail,
    /// a number of two bytes, or of four when its top bit is set
    two_word,
    /// from LabVIEW 14, a byte; unless it is 0xff, no LW_LINK_SLOT_VI_REFERENCE follows
    vi_reference_flag,
    /// twelve bytes of a typed link
    vi_reference,
    /// four bytes that end a typed link, from LabVIEW 12
    typed_tail,
    /// words: oids of objects of the linking file that use the target
    offsets,
    /// words of files before LabVIEW 8.6, read as LW_LINK_SLOT_OFFSETS
    legacy_offsets,
    /// the path of the file of the LabVIEW library that owns the target; empty when none is
    /// recorded
    heap_path,
    /// a name an IUVI link holds after its paths
    sub_vi_name,
    /// a byte; of a VIVI link, not 0 when a GUID follows
    flag,
    /// bytes of a fixed length
    fixed_skip,
    /// a qualified name of a list of names and paths
    name,
    /// the path that follows an LW_LINK_SLOT_NAME
    path,
    /// a boolean of one or two bytes
    boolean,
    /// a text with a four-byte length, whose role depends on the link's kind
    string,
    /// the number of entries of the list that follows
    count,
    /// the head of an API cache
    api_cache_head,
    /// numbers of an API cache
    api_cache,
    /// LW_LINK_SLOT_OFFSETS of a link of kind DyOM, PNOM or one whose kind ends in PI
    heap_api_offsets,
    /// four bytes before the offsets of a link to a file
    file_tail,
    /// the path of a .NET assembly, from LabVIEW 10
    assembly_path,
    /// one of the four names of a .NET assembly, before LabVIEW 8.5
    assembly_name,
    /// the name of the function a shared-library link calls
    function_name,
    /// a type descriptor, stepped over undecoded
    type_descriptor,
    /// a top-level type index after the type descriptors
    top_index,
    /// the owners of a member, outermost first
    member_owners,
    /// the length byte of a member's name record
    member_length,
    /// the tag byte of a member's name record
    member_tag,
    /// the member's name
    member_name,
    /// the GUID of a VIVI link, as 36 characters
    guid,
    /// the counted bytes of an API cache, held as LW_LINK_PART_KIND_SKIP
    api_cache_data,

    pub const not_observed = [_]LinkSlot{.assembly_name};
    pub const role_unknown = [_]LinkSlot{ .path_empty_tail, .basic_tail, .two_word, .vi_reference, .typed_tail, .sub_vi_name, .fixed_skip, .boolean, .api_cache_head, .api_cache, .file_tail, .top_index, .member_tag, .api_cache_data };
};

/// One piece of a link's body. The pieces of a link are in file order.
pub const LinkPart = extern struct {
    kind: LinkPartKind,
    slot: LinkSlot,
    /// by kind
    value: u32,
    /// by kind
    extent: u32,
    /// by kind: a path's body, or a text
    bytes: BytesSpan,
    /// bytes the grammar steps over
    rest: Undecoded,

    pub const meta: Meta(LinkPart) = .{
        .table = .link_part,
        .layer = .stored,
        .placed_fields = true,
        .select = &.{
            select(LinkPart, .value, .kind, &.{ .{ .when = .name, .is = .{ .rows = .text } }, .{ .when = .path, .is = .fourcc }, .{ .when = .number, .is = .int }, .{ .when = .words, .is = .{ .rows = .word } } }, .nothing),
            select(LinkPart, .bytes, .kind, &.{ .{ .when = .path, .is = .span }, .{ .when = .text, .is = .text } }, .nothing),
        },
    };
};
