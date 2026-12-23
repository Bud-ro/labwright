//! DRAFT: The types of a file: its type pools, type maps and data spaces, and the derived view of each type.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Ref = lw.fields.Ref;
const Optional = lw.fields.Optional;
const Run = lw.fields.Run;
const Meta = schema.Meta;
const select = schema.select;
const TextSpan = lw.fields.Span.Text;
const BytesSpan = lw.fields.Span.Bytes;
const Bool = lw.fields.Bool;
const Undecoded = lw.fields.Span.Undecoded;

/// DRAFT: One pool of type descriptors. Type index i of the pool is row types_first + i of `lw.Table.type`.
pub const Pool = extern struct {
    section: Ref(.section),
    /// DRAFT: its types, in pool order
    types: Run(.type),
    /// DRAFT: how many rows follow those: base types nested inside typedefs
    nested_count: u32,
    /// DRAFT: the top-level list, each entry a type index of this pool
    top_types: Run(.word),
    grammar: Grammar,

    pub const meta: Meta(Pool) = .{
        .table = .type_pool,
        .layer = .stored,
    };

    /// DRAFT: How a type pool is written.
    pub const Grammar = enum(u32) {
        /// DRAFT: LabVIEW 8.6 and later: one pool per file, in the VCTP section
        pool,
        /// DRAFT: before 8.6: each section that needs types carries its own
        @"inline",
        /// DRAFT: a flattened variant's own: a numeric type carries its property byte and an enumeration none;
        /// the top-level list's count and indices are packed words
        variant,
    };
};

/// DRAFT: One type descriptor.
pub const Type = extern struct {
    code: lw.catalog.TypeCode.Key,
    /// DRAFT: the flag byte, without the has-label bit, which has_label holds
    flags: u8,
    /// DRAFT: what it holds beyond its code; follows from code
    shape: Shape,
    /// DRAFT: 1 when the type carries a label, which may be empty; the flag byte says so apart from the
    /// label's length
    has_label: Bool(u8),
    /// DRAFT: the label the type carries, which may be empty
    label: TextSpan,
    /// DRAFT: by shape
    a: u32,
    /// DRAFT: by shape
    b: u32,
    /// DRAFT: by shape
    c: u32,
    /// DRAFT: by shape
    words: Run(.word),
    /// DRAFT: by shape
    texts: Run(.text),
    /// DRAFT: by shape
    extra_words: Run(.word),
    /// DRAFT: the part of the body the reader does not read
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

    /// DRAFT: What a type descriptor holds beyond its code. The comment of each shape says what `Type.a`, b, c,
    /// words, texts, extra_words and rest hold.
    pub const Shape = enum(u8) {
        /// DRAFT: nothing more
        empty,
        /// DRAFT: a: the property byte (pool grammar only)
        numeric,
        /// DRAFT: a: the property byte. texts: the items
        @"enum",
        /// DRAFT: a: the maximum length, `schema.none` when unbounded
        string,
        /// DRAFT: a: the type index of the element. words: one size per dimension
        array,
        /// DRAFT: words: the type index of each member
        cluster,
        /// DRAFT: a connector pane. words: the type index of each parameter. a: the trailer's flag half-word.
        /// b: the connector pattern word: the pattern is 4800 + (b >> 3), from 4800 to 4835, and b & 7
        /// turns it, 1 a quarter turn clockwise and 2 a half turn, as the terminals of call sites lie.
        /// A turn of 3 or 6 is observed only on function types that no connector pane names, and its
        /// meaning is not established. c: the bytes of each parameter's flag word, 4 or 2; 0 when the
        /// trailer is not read, and rest then holds it. extra: each parameter's flag word
        /// (`Member.Flags`), then one word per byte of the counted list that ends the trailer; role
        /// not known
        function,
        /// DRAFT: a: the flavor, a key of `lw.Table.measure_flavor`
        measure,
        /// DRAFT: a: the kind, a key of `lw.Table.refnum_kind`. b: 1 when a client list is present. words: the type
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
        /// saved the document, as `lw.sections.SaveRecord.version`. rest: what follows when it is not read, and
        /// what follows a tag refnum's version
        refnum,
        /// DRAFT: a: the type index of the target
        pointer,
        /// DRAFT: a: the flag word. b: the row of `lw.Table.type` that holds the base. texts: the parts of its name.
        /// A typedef row carries no label: the label shown is its base's. A pool may hold a second
        /// typedef of the same name whose base is the plain integer of an enum's width, with no labels;
        /// it is read as stored
        typedef,
        /// DRAFT: a: the id
        poly,
        /// DRAFT: a: the kind. b: the four bytes before it; role not known. extra: the word after the kind,
        /// when the body holds one: the version word of the LabVIEW version that saved the document, as
        /// `lw.sections.SaveRecord.version`. rest: what follows it
        tag,
        /// DRAFT: rest: the whole body, undecoded. File layout of a fixed-point type (code 0x5f), 56 bytes: a
        /// flag byte, whose bit 0x08 is not established; a byte whose bit 0x40 is set for a signed
        /// type; a u16 word length; an i32 integer word length; then its minimum, its maximum and its
        /// delta. Each of those is a u16 lead, a u16 word length, an i32 integer word length and an i64
        /// mantissa, and its value is the mantissa times 2 to the power of the integer word length less
        /// the word length. Each value has a word length of its own. The lead is 0 or 1, and 1 for a
        /// negative value; role not known. The minimum and maximum are the range of the type's word
        /// length, integer word length and sign, and the delta is its step
        other,
        /// DRAFT: a: the size of its value in bytes, as the walk of the data space reads it
        block,
        /// DRAFT: a: the type index of the type it holds. b: the word before that index, which the walk of the
        /// data space reads as the size in bytes of an aligned block's value and as the number of
        /// elements of a repeated block
        block_of,
        /// DRAFT: a: the type index of the type it holds
        holder,
        /// DRAFT: words: the type index of each type it holds
        map,
        /// DRAFT: a: the property byte (not in the inline grammar). words: two half-words per unit, as stored,
        /// whose roles are not established
        unit,
    };
};

/// DRAFT: Which top-level types have a default value in the data space, and how it is stored.
///
/// File layout: in `Form.indexed`, packed words (see Flattened values): the entry count,
/// first_position, then each entry's flags. In `Form.inline`, a zero u16, a u16 count, that
/// many type descriptors in the inline grammar, then packed words: the entry count and each entry's type
/// index and flags.
pub const Map = extern struct {
    section: Ref(.section),
    form: Form,
    /// DRAFT: the pool its entries index: the file's pool, or in the inline form the section's own;
    /// `schema.none` in the indexed form when the document holds no VCTP pool
    pool: Optional(Ref(.type_pool)),
    /// DRAFT: indexed form: the top-level position its first entry describes
    first_position: TopPosition,
    entries: Run(.type_map_entry),

    pub const meta: Meta(Map) = .{
        .table = .type_map,
        .layer = .stored,
        .types_in = .pool_field,
    };

    /// DRAFT: How the entries of a type map name their types.
    pub const Form = enum(u32) {
        /// DRAFT: by top-level position in the file's pool
        indexed,
        /// DRAFT: by type index in the section's own pool
        @"inline",
    };
};

/// DRAFT: One entry of a type map.
pub const MapEntry = extern struct {
    /// DRAFT: `Map.Form.indexed`: a top-level position, counted from 1, always the map's
    /// first_position plus the entry's place in the map. `Map.Form.inline`: a type index,
    /// counted from 0
    type_index: u32,
    flags: Flags,

    pub const meta: Meta(MapEntry) = .{
        .table = .type_map_entry,
        .layer = .stored,
    };

    /// DRAFT: Bits of `MapEntry.flags` whose role is named; the others are carried as they are.
    pub const Flags = packed struct(u32) {
        /// DRAFT: the entry's whole value is stored
        whole_value: bool = false,
        _1: u1 = 0,
        /// DRAFT: a cluster entry of which one member is stored: member 2, counted from 0, before LabVIEW
        /// 10.0, and member 1 from 10.0
        panel_operation: bool = false,
        /// DRAFT: no value is stored
        bit3: bool = false,
        /// DRAFT: a cluster entry of which members 1 to 3, counted from 0, are stored
        chart_history: bool = false,
        /// DRAFT: read as a cluster entry of which member 3, counted from 0, is stored
        member3_stored: bool = false,
        /// DRAFT: read as a cluster entry of which member 2, counted from 0, is stored
        member2_stored: bool = false,
        _7: u2 = 0,
        /// DRAFT: read as leaving out the first of the members a cluster entry stores
        first_member_skipped: bool = false,
        /// DRAFT: no value is stored
        bit10: bool = false,
        /// DRAFT: no value is stored. Before LabVIEW 10.0, the value of a constant that names the entry is the
        /// default value of its type
        bit11: bool = false,
        _12: u1 = 0,
        /// DRAFT: the entry's whole value is stored, unless the entry has `Flags.bit3`,
        /// `Flags.bit10` or `Flags.bit11`
        has_save_data: bool = false,
        _14: u18 = 0,
    };
};

/// DRAFT: Where the types that heap objects name begin.
pub const HeapTypeList = extern struct {
    section: Ref(.section),
    form: Form,
    /// DRAFT: by form
    a: u32,
    /// DRAFT: by form
    b: u32,
    /// DRAFT: the section's own pool, or `schema.none`
    pool: Optional(Ref(.type_pool)),
    /// DRAFT: by form
    words: Run(.word),
    /// DRAFT: the part of the body the reader does not read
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

    /// DRAFT: How a heap type list is written. The comment of each form says what `HeapTypeList`'s fields hold.
    pub const Form = enum(u32) {
        /// DRAFT: a: how many types the heaps use. b: the top-level position of the first. An
        /// object's typeDescIndex attribute (0x13a) is a position in that run, counted from 1
        compact,
        /// DRAFT: a: one word; role not known
        word,
        /// DRAFT: pool: the section's own pool. words: one type index per heap type; an object's typeDescIndex
        /// attribute (0x13a) is a position in words, counted from 1
        @"inline",
        /// DRAFT: rest: the whole body
        other,
    };
};

/// DRAFT: The default values of a data space.
pub const DataSpace = extern struct {
    section: Ref(.section),
    slots: Run(.data_slot),
    /// DRAFT: what follows the last value the reader could measure
    rest: Undecoded,

    pub const meta: Meta(DataSpace) = .{
        .table = .data_space,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: One default value of a type-map entry, flattened by the entry's type. What an entry stores, by its
/// flags, first match:
///   1. `MapEntry.Flags.bit3`, `MapEntry.Flags.bit10` or `MapEntry.Flags.bit11`: nothing, and it has no slot;
///   2. `MapEntry.Flags.has_save_data` or `MapEntry.Flags.whole_value`: its whole value;
///   3. for a cluster entry, some of its members, end to end: with `MapEntry.Flags.panel_operation`
///      member 2 (counted from 0) in a file saved before LabVIEW 10.0 and member 1 from 10.0; with
///      `MapEntry.Flags.chart_history` members 1 to 3.
/// Before LabVIEW 10.0, every control and every diagram constant names its entry by its tdOffset
/// attribute (0x127): a place among the entries of the file's type map, counted from 0. From 10.0 none
/// does, and most entries are blocks of the compiled data space; which control or constant such an
/// entry belongs to is undecoded.
pub const DataSlot = extern struct {
    /// DRAFT: the entry it is the value of
    entry: Ref(.type_map_entry),
    /// DRAFT: the bytes between the previous value and this one
    rest: Undecoded,
    /// DRAFT: the flattened value; for a cluster entry that stores only some of its members, those members
    /// flattened end to end
    value: BytesSpan,

    pub const meta: Meta(DataSlot) = .{
        .table = .data_slot,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: What one type comes to once the rows it points at are followed. Row i describes row i of `lw.Table.type`.
pub const View = extern struct {
    /// DRAFT: this type with every typedef around it removed; its own row when it is no typedef
    resolved: Ref(.type),
    /// DRAFT: for an array (after `resolved`): its element type; otherwise `schema.none`
    element: Optional(Ref(.type)),
    /// DRAFT: for a cluster or a function (after `resolved`): its members or parameters, in order
    members: Run(.type_member),
    flags: Flags,
    pool: Optional(Ref(.type_pool)),

    pub const meta: Meta(View) = .{
        .table = .type_view,
        .layer = .{ .derived = .type_views },
    };

    /// DRAFT: Bits of `View.flags`.
    pub const Flags = packed struct(u32) {
        /// DRAFT: a cluster of a boolean, a 32-bit integer and a string: an error
        error_cluster: bool = false,
        _1: u31 = 0,
    };
};

/// DRAFT: One member of a cluster or one parameter of a function, in order. The members of the view of
/// `lw.container.Summary.connector`, when that is a function type, are the slots of the connector pane.
pub const Member = extern struct {
    /// DRAFT: its type, or `schema.none` when the index the file holds names no type
    type: Optional(Ref(.type)),
    /// DRAFT: for a parameter of a function: its flag word as the function's trailer holds it; 0 for a
    /// member of a cluster, and when the trailer is not read
    flags: Flags,

    pub const meta: Meta(Member) = .{
        .table = .type_member,
        .layer = .{ .derived = .type_views },
    };

    /// DRAFT: Bits of a function parameter's flag word (`Member.flags`).
    pub const Flags = packed struct(u32) {
        _0: u8 = 0,
        /// DRAFT: an output: the control on its slot is an indicator
        output: bool = false,
        bit9: bool = false,
        /// DRAFT: set only on outputs. The low byte of the word is then observed to name an input slot, mostly
        /// one of the same type code
        bit10: bool = false,
        recommended: bool = false,
        /// DRAFT: a required parameter. Whether a parameter with neither this nor
        /// `Flags.recommended` is optional is not established
        required: bool = false,
        _13: u2 = 0,
        /// DRAFT: set only on parameters whose type is a refnum of kind class instance (a LabVIEW class)
        bit15: bool = false,
        bit16: bool = false,
        bit17: bool = false,
        _18: u14 = 0,

        pub const role_unknown = [_]std.meta.FieldEnum(Flags){ .bit9, .bit10, .bit15, .bit16, .bit17 };
    };
};

/// DRAFT: A type index: a type of a pool counted from 0, type index i being row types_first + i of
/// `lw.Table.type`. The table's `types_in` says which pool.
pub const Index = enum(u32) {
    _,
};

/// DRAFT: A top-level position: an entry of a pool's top-level list counted from 1, position p being the
/// type index that word top_types_first + p - 1 of `lw.Table.word` holds. The table's `types_in` says which
/// pool.
pub const TopPosition = enum(u32) {
    _,
};
