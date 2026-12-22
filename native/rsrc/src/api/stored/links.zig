const api = @import("../../api.zig");
const lw = @import("../../labwright_rsrc.zig");
const schema = @import("../../schema.zig");
const Ref = lw.Ref;
const Run = lw.Run;
const Meta = schema.Meta;
const select = schema.select;
const TextSpan = lw.Span.Text;
const BytesSpan = lw.Span.Bytes;
const Undecoded = lw.Span.Undecoded;
const Bool = schema.Bool;
const Fourcc = api.Fourcc;

/// DRAFT: One list of the file's links. The links of a list are consecutive rows, and the lists cover LW_T_LINK
/// in order.
pub const LinkList = extern struct {
    section: Ref(.section),
    version: u16,
    /// DRAFT: 1 when qualified_name and the words below are present in the file, between the root and the
    /// links; observed exactly in the files saved before LabVIEW 14
    has_library: Bool(u16),
    /// DRAFT: the four characters at the root of the list: in LIvi the file type, LVIN or in a control
    /// LVCC; else BDHP, FPHP or VIDS
    root: Fourcc,
    /// DRAFT: the file's own qualified name: the LabVIEW libraries that own it, outermost first, then its
    /// name, joined by ':'
    qualified_name: TextSpan,
    /// DRAFT: numbers; role not known
    words: Run(.word),
    links: Run(.link),
    /// DRAFT: what follows the last link the reader could read. Links carry no length of their own, so a
    /// link whose kind the grammar does not know ends the walk
    rest: Undecoded,

    pub const meta: Meta(LinkList) = .{
        .table = .link_list,
        .layer = .stored,
        .role_unknown = &.{.words},
        .placed_fields = true,
    };
};

/// DRAFT: One thing the file depends on: a VI it calls, a shared library, a LabVIEW class and the like. The
/// links of a list are consecutive rows.
pub const Link = extern struct {
    /// DRAFT: the link's kind, such as IUVI for a VI the file calls
    kind: Fourcc,
    /// DRAFT: its whole body, in file order
    parts: Run(.link_part),

    pub const meta: Meta(Link) = .{
        .table = .link,
        .layer = .stored,
    };
};

/// DRAFT: How a link part is written. The comment of each kind says what lw_link_part.value, extent and bytes
/// hold.
pub const LinkPartKind = enum(u16) {
    /// DRAFT: a qualified name. value: its first row of LW_T_TEXT. extent: its count
    name,
    /// DRAFT: a path. value: the path's four-character form. bytes: its body
    path,
    /// DRAFT: bytes: a text
    text,
    /// DRAFT: value: a number. extent: the bytes it took
    number,
    /// DRAFT: value: its first row of LW_T_WORD. extent: its count
    words,
    /// DRAFT: undecoded: bytes the grammar steps over; for slot LW_LINK_SLOT_API_CACHE_DATA, the bytes
    /// after a big-endian u32 that counts them
    skip,
};

/// DRAFT: Which piece of its kind's grammar a link part is.
pub const LinkSlot = enum(u16) {
    /// DRAFT: the target's qualified name: the LabVIEW libraries that own it, outermost first, then its
    /// name
    basic_name,
    /// DRAFT: the path of the target file: a link's first path
    basic_path,
    /// DRAFT: the four bytes after a path of no bytes
    path_empty_tail,
    /// DRAFT: the bytes after the basic path, in files of LabVIEW 8.5 and later
    basic_tail,
    /// DRAFT: a number of two bytes, or of four when its top bit is set
    two_word,
    /// DRAFT: from LabVIEW 14, a byte; unless it is 0xff, no LW_LINK_SLOT_VI_REFERENCE follows
    vi_reference_flag,
    /// DRAFT: twelve bytes of a typed link
    vi_reference,
    /// DRAFT: four bytes that end a typed link, from LabVIEW 12
    typed_tail,
    /// DRAFT: words: oids of objects of the linking file that use the target
    offsets,
    /// DRAFT: words of files before LabVIEW 8.6, read as LW_LINK_SLOT_OFFSETS
    legacy_offsets,
    /// DRAFT: the path of the file of the LabVIEW library that owns the target; empty when none is
    /// recorded
    heap_path,
    /// DRAFT: a name an IUVI link holds after its paths
    sub_vi_name,
    /// DRAFT: a byte; of a VIVI link, not 0 when a GUID follows
    flag,
    /// DRAFT: bytes of a fixed length
    fixed_skip,
    /// DRAFT: a qualified name of a list of names and paths
    name,
    /// DRAFT: the path that follows an LW_LINK_SLOT_NAME
    path,
    /// DRAFT: a boolean of one or two bytes
    boolean,
    /// DRAFT: a text with a four-byte length, whose role depends on the link's kind
    string,
    /// DRAFT: the number of entries of the list that follows
    count,
    /// DRAFT: the head of an API cache
    api_cache_head,
    /// DRAFT: numbers of an API cache
    api_cache,
    /// DRAFT: LW_LINK_SLOT_OFFSETS of a link of kind DyOM, PNOM or one whose kind ends in PI
    heap_api_offsets,
    /// DRAFT: four bytes before the offsets of a link to a file
    file_tail,
    /// DRAFT: the path of a .NET assembly, from LabVIEW 10
    assembly_path,
    /// DRAFT: one of the four names of a .NET assembly, before LabVIEW 8.5
    assembly_name,
    /// DRAFT: the name of the function a shared-library link calls
    function_name,
    /// DRAFT: a type descriptor, stepped over undecoded
    type_descriptor,
    /// DRAFT: a top-level type index after the type descriptors
    top_index,
    /// DRAFT: the owners of a member, outermost first
    member_owners,
    /// DRAFT: the length byte of a member's name record
    member_length,
    /// DRAFT: the tag byte of a member's name record
    member_tag,
    /// DRAFT: the member's name
    member_name,
    /// DRAFT: the GUID of a VIVI link, as 36 characters
    guid,
    /// DRAFT: the counted bytes of an API cache, held as LW_LINK_PART_KIND_SKIP
    api_cache_data,
    pub const role_unknown = [_]LinkSlot{ .path_empty_tail, .basic_tail, .two_word, .vi_reference, .typed_tail, .sub_vi_name, .fixed_skip, .boolean, .api_cache_head, .api_cache, .file_tail, .top_index, .member_tag, .api_cache_data };
};

/// DRAFT: One piece of a link's body. The pieces of a link are in file order.
pub const LinkPart = extern struct {
    kind: LinkPartKind,
    slot: LinkSlot,
    /// DRAFT: by kind
    value: u32,
    /// DRAFT: by kind
    extent: u32,
    /// DRAFT: by kind: a path's body, or a text
    bytes: BytesSpan,
    /// DRAFT: bytes the grammar steps over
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
