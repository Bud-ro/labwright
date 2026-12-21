//! STORED: types

const std = @import("std");
const api = @import("../../api.zig");
const table = api.table;
const Ref = api.Ref;
const Optional = api.Optional;
const Run = api.Run;
const Meta = api.Meta;
const select = api.select;
const TextSpan = table.TextSpan;
const BytesSpan = table.BytesSpan;
const Undecoded = table.Undecoded;
const Bool = table.Bool;
const TopPosition = api.TopPosition;
const TypeCodeKey = api.TypeCodeKey;

/// How a type pool is written.
pub const TypeGrammar = enum(u32) {
    /// LabVIEW 8.6 and later: one pool per file, in the VCTP section
    pool,
    /// before 8.6: each section that needs types carries its own
    @"inline",
    /// a flattened variant's own: a numeric type carries its property byte and an enumeration none;
    /// the top-level list's count and indices are packed words
    variant,
};

/// One pool of type descriptors. Type index i of the pool is row types_first + i of LW_T_TYPE.
pub const TypePool = extern struct {
    section: Ref(.section),
    /// its types, in pool order
    types: Run(.type),
    /// how many rows follow those: base types nested inside typedefs
    nested_count: u32,
    /// the top-level list, each entry a type index of this pool
    top_types: Run(.word),
    grammar: TypeGrammar,

    pub const meta: Meta(TypePool) = .{
        .table = .type_pool,
        .layer = .stored,
    };
};

/// What a type descriptor holds beyond its code. The comment of each shape says what lw_type.a, b, c,
/// words, texts, extra_words and rest hold.
pub const TypeShape = enum(u8) {
    /// nothing more
    empty,
    /// a: the property byte (pool grammar only)
    numeric,
    /// a: the property byte. texts: the items
    @"enum",
    /// a: the maximum length, LW_NONE when unbounded
    string,
    /// a: the type index of the element. words: one size per dimension
    array,
    /// words: the type index of each member
    cluster,
    /// a connector pane. words: the type index of each parameter. a: the trailer's flag half-word.
    /// b: the connector pattern word: the pattern is 4800 + (b >> 3), from 4800 to 4835, and b & 7
    /// turns it, 1 a quarter turn clockwise and 2 a half turn, as the terminals of call sites lie.
    /// A turn of 3 or 6 is observed only on function types that no connector pane names, and its
    /// meaning is not established. c: the bytes of each parameter's flag word, 4 or 2; 0 when the
    /// trailer is not read, and rest then holds it. extra: each parameter's flag word
    /// (lw_parameter_flags), then one word per byte of the counted list that ends the trailer; role
    /// not known
    function,
    /// a: the flavor, a key of LW_T_MEASURE_FLAVOR
    measure,
    /// a: the kind, a key of LW_T_REFNUM_KIND. b: 1 when a client list is present. words: the type
    /// index of each client. texts, by kind:
    /// - a class instance: the qualified name of the LabVIEW class;
    /// - a control: the parts of the item's name;
    /// - a dot_net refnum: the type name;
    /// - a tag refnum of kind visa, ivi, user_defined, user_defined_tag or
    /// user_defined_tag_flattened: the name, then, except for visa, a second name whose role is not
    /// established. extra, by kind, when what follows is read:
    /// - a control: a flag half-word and an item half-word, then, when the item half-word is not 0,
    /// the four characters that name the item;
    /// - a class instance, or a data value reference: the byte after its name or client list;
    /// - an event registration: the half-word before its count, then per event a half-word, a word
    /// and a half-word;
    /// - a dot_net refnum: the word before its counted type name;
    /// - an auto_ref refnum: its lead byte, then the words after its count byte, five per entry and
    /// two more;
    /// - a tag refnum: its counted half-words, then the version word of the LabVIEW version that
    /// saved the document, as lw_save_record.version. rest: what follows when it is not read, and
    /// what follows a tag refnum's version
    refnum,
    /// a: the type index of the target
    pointer,
    /// a: the flag word. b: the row of LW_T_TYPE that holds the base. texts: the parts of its name.
    /// A typedef row carries no label: the label shown is its base's. A pool may hold a second
    /// typedef of the same name whose base is the plain integer of an enum's width, with no labels;
    /// it is read as stored
    typedef,
    /// a: the id
    poly,
    /// a: the kind. b: the four bytes before it; role not known. extra: the word after the kind,
    /// when the body holds one: the version word of the LabVIEW version that saved the document, as
    /// lw_save_record.version. rest: what follows it
    tag,
    /// rest: the whole body, undecoded. File layout of a fixed-point type (code 0x5f), 56 bytes: a
    /// flag byte, whose bit 0x08 is not established; a byte whose bit 0x40 is set for a signed
    /// type; a u16 word length; an i32 integer word length; then its minimum, its maximum and its
    /// delta. Each of those is a u16 lead, a u16 word length, an i32 integer word length and an i64
    /// mantissa, and its value is the mantissa times 2 to the power of the integer word length less
    /// the word length. Each value has a word length of its own. The lead is 0 or 1, and 1 for a
    /// negative value; role not known. The minimum and maximum are the range of the type's word
    /// length, integer word length and sign, and the delta is its step
    other,
    /// a: the size of its value in bytes, as the walk of the data space reads it
    block,
    /// a: the type index of the type it holds. b: the word before that index, which the walk of the
    /// data space reads as the size in bytes of an aligned block's value and as the number of
    /// elements of a repeated block
    block_of,
    /// a: the type index of the type it holds
    holder,
    /// words: the type index of each type it holds
    map,
    /// a: the property byte (not in the inline grammar). words: two half-words per unit, as stored,
    /// whose roles are not established
    unit,
};

/// One type descriptor.
pub const Type = extern struct {
    code: TypeCodeKey,
    /// the flag byte, without the has-label bit, which has_label holds
    flags: u8,
    /// what it holds beyond its code; follows from code
    shape: TypeShape,
    /// 1 when the type carries a label, which may be empty; the flag byte says so apart from the
    /// label's length
    has_label: Bool(u8),
    /// the label the type carries, which may be empty
    label: TextSpan,
    /// by shape
    a: u32,
    /// by shape
    b: u32,
    /// by shape
    c: u32,
    /// by shape
    words: Run(.word),
    /// by shape
    texts: Run(.text),
    /// by shape
    extra_words: Run(.word),
    /// the part of the body the reader does not read
    rest: Undecoded,

    pub const meta: Meta(Type) = .{
        .table = .type,
        .layer = .stored,
        .placed_fields = true,
        .types_in = .owner,
        .select = &.{
            select(Type, .a, .shape, &.{ .{ .when = .numeric, .is = .int }, .{ .when = .@"enum", .is = .int }, .{ .when = .string, .is = .int }, .{ .when = .array, .is = .type_index }, .{ .when = .function, .is = .int }, .{ .when = .measure, .is = .{ .code = .measure_flavor } }, .{ .when = .refnum, .is = .{ .code = .refnum_kind } }, .{ .when = .pointer, .is = .type_index }, .{ .when = .typedef, .is = .int }, .{ .when = .poly, .is = .int }, .{ .when = .tag, .is = .int }, .{ .when = .block, .is = .int }, .{ .when = .block_of, .is = .type_index }, .{ .when = .holder, .is = .type_index }, .{ .when = .unit, .is = .int } }, .nothing),
            select(Type, .b, .shape, &.{ .{ .when = .function, .is = .int }, .{ .when = .refnum, .is = .int }, .{ .when = .typedef, .is = .{ .row = .type } }, .{ .when = .tag, .is = .int }, .{ .when = .block_of, .is = .int } }, .nothing),
            select(Type, .c, .shape, &.{.{ .when = .function, .is = .int }}, .nothing),
        },
    };
};

/// How the entries of a type map name their types.
pub const TypeMapForm = enum(u32) {
    /// by top-level position in the file's pool
    indexed,
    /// by type index in the section's own pool
    @"inline",
};

/// Which top-level types have a default value in the data space, and how it is stored.
///
/// File layout: in LW_TYPE_MAP_FORM_INDEXED, packed words (see Flattened values): the entry count,
/// first_position, then each entry's flags. In LW_TYPE_MAP_FORM_INLINE, a zero u16, a u16 count, that
/// many type descriptors in the inline grammar, then packed words: the entry count and each entry's type
/// index and flags.
pub const TypeMap = extern struct {
    section: Ref(.section),
    form: TypeMapForm,
    /// the pool its entries index: the file's pool, or in the inline form the section's own;
    /// LW_NONE in the indexed form when the document holds no VCTP pool
    pool: Optional(Ref(.type_pool)),
    /// indexed form: the top-level position its first entry describes
    first_position: TopPosition,
    entries: Run(.type_map_entry),

    pub const meta: Meta(TypeMap) = .{
        .table = .type_map,
        .layer = .stored,
        .types_in = .pool_field,
    };
};

/// Bits of lw_type_map_entry.flags whose role is named; the others are carried as they are.
pub const TypeMapFlags = packed struct(u32) {
    /// the entry's whole value is stored
    whole_value: bool = false,
    _1: u1 = 0,
    /// a cluster entry of which one member is stored: member 2, counted from 0, before LabVIEW
    /// 10.0, and member 1 from 10.0
    panel_operation: bool = false,
    /// no value is stored
    bit3: bool = false,
    /// a cluster entry of which members 1 to 3, counted from 0, are stored
    chart_history: bool = false,
    /// read as a cluster entry of which member 3, counted from 0, is stored
    member3_stored: bool = false,
    /// read as a cluster entry of which member 2, counted from 0, is stored
    member2_stored: bool = false,
    _7: u2 = 0,
    /// read as leaving out the first of the members a cluster entry stores
    first_member_skipped: bool = false,
    /// no value is stored
    bit10: bool = false,
    /// no value is stored. Before LabVIEW 10.0, the value of a constant that names the entry is the
    /// default value of its type
    bit11: bool = false,
    _12: u1 = 0,
    /// the entry's whole value is stored, unless the entry has LW_TYPE_MAP_FLAG_BIT3,
    /// LW_TYPE_MAP_FLAG_BIT10 or LW_TYPE_MAP_FLAG_BIT11
    has_save_data: bool = false,
    _14: u18 = 0,

    pub const not_observed = [_]std.meta.FieldEnum(TypeMapFlags){ .member3_stored, .member2_stored, .first_member_skipped, .bit10 };
};

/// One entry of a type map.
pub const TypeMapEntry = extern struct {
    /// LW_TYPE_MAP_FORM_INDEXED: a top-level position, counted from 1, always the map's
    /// first_position plus the entry's place in the map. LW_TYPE_MAP_FORM_INLINE: a type index,
    /// counted from 0
    type_index: u32,
    flags: TypeMapFlags,

    pub const meta: Meta(TypeMapEntry) = .{
        .table = .type_map_entry,
        .layer = .stored,
    };
};

/// How a heap type list is written. The comment of each form says what lw_heap_type_list's fields hold.
pub const HeapTypeListForm = enum(u32) {
    /// a: how many types the heaps use. b: the top-level position of the first. An
    /// object's typeDescIndex attribute (0x13a) is a position in that run, counted from 1
    compact,
    /// a: one word; role not known
    word,
    /// pool: the section's own pool. words: one type index per heap type; an object's typeDescIndex
    /// attribute (0x13a) is a position in words, counted from 1
    @"inline",
    /// rest: the whole body
    other,
};

/// Where the types that heap objects name begin.
pub const HeapTypeList = extern struct {
    section: Ref(.section),
    form: HeapTypeListForm,
    /// by form
    a: u32,
    /// by form
    b: u32,
    /// the section's own pool, or LW_NONE
    pool: Optional(Ref(.type_pool)),
    /// by form
    words: Run(.word),
    /// the part of the body the reader does not read
    rest: Undecoded,

    pub const meta: Meta(HeapTypeList) = .{
        .table = .heap_type_list,
        .layer = .stored,
        .placed_fields = true,
        .types_in = .document,
        .select = &.{
            select(HeapTypeList, .b, .form, &.{.{ .when = .compact, .is = .top_position }}, .nothing),
        },
    };
};

/// The default values of a data space.
pub const DataSpace = extern struct {
    section: Ref(.section),
    slots: Run(.data_slot),
    /// what follows the last value the reader could measure
    rest: Undecoded,

    pub const meta: Meta(DataSpace) = .{
        .table = .data_space,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// One default value of a type-map entry, flattened by the entry's type. What an entry stores, by its
/// flags, first match:
///   1. LW_TYPE_MAP_FLAG_BIT3, LW_TYPE_MAP_FLAG_BIT10 or LW_TYPE_MAP_FLAG_BIT11: nothing, and it has no slot;
///   2. LW_TYPE_MAP_FLAG_HAS_SAVE_DATA or LW_TYPE_MAP_FLAG_WHOLE_VALUE: its whole value;
///   3. for a cluster entry, some of its members, end to end: with LW_TYPE_MAP_FLAG_PANEL_OPERATION
///      member 2 (counted from 0) in a file saved before LabVIEW 10.0 and member 1 from 10.0; with
///      LW_TYPE_MAP_FLAG_CHART_HISTORY members 1 to 3.
/// Before LabVIEW 10.0, every control and every diagram constant names its entry by its tdOffset
/// attribute (0x127): a place among the entries of the file's type map, counted from 0. From 10.0 none
/// does, and most entries are blocks of the compiled data space; which control or constant such an
/// entry belongs to is undecoded.
pub const DataSlot = extern struct {
    /// the entry it is the value of
    entry: Ref(.type_map_entry),
    /// the bytes between the previous value and this one
    rest: Undecoded,
    /// the flattened value; for a cluster entry that stores only some of its members, those members
    /// flattened end to end
    value: BytesSpan,

    pub const meta: Meta(DataSlot) = .{
        .table = .data_slot,
        .layer = .stored,
        .placed_fields = true,
    };
};
