//! DRAFT: The stored tables of a document, one field per table in table order, and the row struct of each:
//! what the file says and nothing else can give. `lw.Doc.emit` writes the file from these tables alone.

const fields = @import("fields.zig");
const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Table = lw.Table;
const Ref = lw.Ref;
const Optional = fields.Optional;
const Run = lw.Run;
const Meta = schema.Meta;
const select = schema.select;
const TextSpan = lw.Span(.text);
const BytesSpan = lw.Span(.bytes);
const AnyRef = fields.AnyRef;
const Undecoded = lw.Span(.undecoded);
const Classed = lw.Span(.classed);
const Bool = fields.Bool;
const Reserved = fields.Reserved;
const Fourcc = lw.Fourcc;
const VersionWord = lw.VersionWord;

file: []const File = &.{},
sections: []const Section = &.{},
opaques: []const Opaque = &.{},
deviations: []const Deviation = &.{},
words: []const Word = &.{},
texts: []const Text = &.{},
heaps: []const Heap = &.{},
records: []const Record = &.{},
items: []const Item = &.{},
type_pools: []const TypePool = &.{},
types: []const Type = &.{},
type_maps: []const TypeMap = &.{},
type_map_entries: []const TypeMapEntry = &.{},
heap_type_lists: []const HeapTypeList = &.{},
data_spaces: []const DataSpace = &.{},
data_slots: []const DataSlot = &.{},
link_lists: []const LinkList = &.{},
links: []const Link = &.{},
link_parts: []const LinkPart = &.{},
text_blocks: []const TextBlock = &.{},
number_blocks: []const NumberBlock = &.{},
number_records: []const NumberRecord = &.{},
digests: []const Digest = &.{},
versions: []const Version = &.{},
save_records: []const SaveRecord = &.{},
histories: []const History = &.{},
font_tables: []const FontTable = &.{},
fonts: []const Font = &.{},
type_refs: []const TypeRef = &.{},
icons: []const Icon = &.{},
images: []const Image = &.{},
pictures: []const Picture = &.{},
picture_chunks: []const PictureChunk = &.{},
codes: []const Code = &.{},
code_regions: []const CodeRegion = &.{},
code_imports: []const CodeImport = &.{},
code_fixups: []const CodeFixup = &.{},
tag_stores: []const TagStore = &.{},
tag_entries: []const TagEntry = &.{},
variants: []const Variant = &.{},
icon_edits: []const IconEdit = &.{},
icon_layers: []const IconLayer = &.{},
prints: []const Print = &.{},
metafiles: []const Metafile = &.{},
metafile_records: []const MetafileRecord = &.{},
text_records: []const TextRecord = &.{},
c_heaps: []const CHeap = &.{},
directories: []const Directory = &.{},
directory_entries: []const DirectoryEntry = &.{},

/// DRAFT: The file as a whole; one row. Offsets, sizes, the second copy of the header and all padding are
/// not stored: `lw.Doc.emit` works them out.
/// The body of a UCRF section, and of each VINS section but the one of lowest id, is a whole file:
/// `lw.Doc.inner` gives its document.
///
/// File layout: the RSRC image starts at image_at of the bytes given to `lw.Doc.parse` or `lw.Doc.parsePng`. Its first
/// 32 bytes are the header. The first section starts at offset 32 of the image, plus the length of the bytes of the
/// deviation of rule `Deviation.Rule.data_lead` when there is one. The sections follow in data_order. Each is a
/// big-endian u32 length and that many stored bytes, then the bytes of the section's deviation of rule
/// `Deviation.Rule.section_gap` when it has one, else zero bytes up to the next offset of the image that is a
/// multiple of 4. The info area starts where the last section's padding ends; it holds a copy of the
/// header, the block list, the section descriptors and the name table.
/// When `Section.compressed` is 0, a section's stored bytes are its body. When it is 1, they are a
/// big-endian u32, the length of the body inflated, then a zlib stream (RFC 1950) that inflates to the
/// body; that word, the stream and the padding after them are not in the `lw.Doc.EmitForm.inflated` form.
/// `Section.compressed` says which a section is: the stored bytes are not to be sniffed. Byte k of a
/// section's body is byte at + 4 + k of the `lw.Doc.EmitForm.inflated` emission, where `lw.Derived.Extent.at` is that of the
/// section's row extent (`Table.extent`); a byte of a compressed section has no stored position of its own.
/// A document from `lw.Doc.inner` was parsed from its section's inflated body.
pub const File = extern struct {
    /// DRAFT: what the file is: LVIN a VI, LVCC a control, LVAR a library, LMNU a menu
    kind: Fourcc,
    /// DRAFT: the program that wrote the file, as the header names it
    creator: Fourcc,
    /// DRAFT: the format version word of the header
    format: u16,
    /// DRAFT: what the RSRC image was found inside; `lw.Doc.emit` writes the image alone
    wrapper: Wrapper,
    /// DRAFT: where the RSRC image starts in the bytes `lw.Doc.parse` or `lw.Doc.parsePng` was
    /// given: 0 when unwrapped; in a PNG, the start of the niVI chunk's data, whose type is the
    /// four bytes at image_at - 4 and whose length is the big-endian u32 at image_at - 8; 0 for a
    /// document from `lw.Doc.inner`
    image_at: u32,

    pub const meta: Meta(File) = .{
        .table = .file,
        .placed_fields = true,
    };

    /// DRAFT: What the RSRC image was found inside.
    pub const Wrapper = enum(u16) {
        /// DRAFT: nothing: the bytes are the RSRC image
        none,
        /// DRAFT: a PNG image, in its niVI chunk
        png,
    };
};

/// DRAFT: One section. The rows are in the order the file lists the sections, block by block. No two sections
/// of a document share both a tag and an id.
pub const Section = extern struct {
    /// DRAFT: the section tag, which its block shares
    tag: fields.Key(.tags, Fourcc),
    /// DRAFT: the section's id within its block
    id: i32,
    /// DRAFT: its name; empty when the section has none. A section of a VI that holds a file is observed
    /// to have none
    name: TextSpan,
    /// DRAFT: its place among the sections in the data area, counted from 0
    data_order: u32,
    /// DRAFT: its place among the named sections in the name table, counted from 0; `schema.none` when it has no
    /// name
    name_order: Optional(u32),
    /// DRAFT: 1 when its stored bytes are compressed (see `File`)
    compressed: Bool(u16),
    /// DRAFT: the table that holds its head row; `Table.file` for a section that holds a file
    body_table: Table,
    /// DRAFT: its head row in that table. For `Table.file`, the section's place among the sections of this
    /// document that hold a file, in section order; `lw.Doc.inner` gives that file
    body: AnyRef,

    pub const meta: Meta(Section) = .{
        .table = .section,
        .placed_fields = true,
        .select = &.{
            select(Section, .body, .body_table, &.{.{ .when = .file, .is = .int }}, .selected_table_row),
        },
    };
};

/// DRAFT: The body of a section the reader does not read.
/// The sections of many tags have their body here, as the body_table of the catalog's tags says.
pub const Opaque = extern struct {
    /// DRAFT: the section's body
    bytes: Undecoded,

    pub const meta: Meta(Opaque) = .{
        .table = .@"opaque",
        .placed_fields = true,
    };
};

/// DRAFT: A place where the file does not hold what a rule of the format implies. `lw.Doc.emit` applies every rule
/// except where a row here says otherwise, so a file that follows the rules has no rows.
pub const Deviation = extern struct {
    rule: Rule,
    /// DRAFT: the table of the row the rule applies to
    table: Table,
    row: AnyRef,
    /// DRAFT: what the file holds in place of what the rule implies
    bytes: BytesSpan,

    pub const meta: Meta(Deviation) = .{
        .table = .deviation,
        .select = &.{
            select(Deviation, .row, .table, &.{}, .selected_table_row),
        },
    };

    /// DRAFT: A rule of the format that a deviation or a refusal names. A rule whose rows lie in one table names
    /// it in parentheses. A rule that names bytes says what the bytes of its deviation
    /// hold.
    pub const Rule = enum(u16) {
        /// DRAFT: the info area begins with a copy of the 32-byte file header; bytes: the copy the file holds
        header_copy,
        /// DRAFT: the three words after the header copy are 0, 0 and 32; bytes: the 12 bytes the file holds
        reserved_words,
        /// DRAFT: the header's data size is the info offset less the data offset; bytes: the word the file
        /// holds
        data_size,
        /// DRAFT: the first section of the data area starts at the data offset; bytes: what lies before it
        data_lead,
        /// DRAFT: the file ends where the info area ends; bytes: what follows it
        trailing_bytes,
        /// DRAFT: a section's stored bytes are followed by zero bytes up to the next multiple of 4; bytes:
        /// what follows them up to the next section or the info area
        section_gap,
        /// DRAFT: the word at offset 8 of a section descriptor is zero; bytes: the word the file holds
        descriptor_word8,
        /// DRAFT: the word at offset 16 of a section descriptor is zero; bytes: the word the file holds
        descriptor_word16,
        /// DRAFT: a heap begins with its body length less 4; bytes: the word the file holds
        heap_length,
        /// DRAFT: a type descriptor begins with its own length; bytes: the word the file holds, which for a
        /// base nested in a typedef exceeds its extent
        type_length,
        /// DRAFT: a link list's entry count is the number of links it holds; bytes: the count the file holds
        /// where the walk stopped early
        link_count,
        /// DRAFT: a link list ends with the word 3; bytes: the word the file holds
        link_terminator,
        /// DRAFT: every row a field names lies inside its table
        row_range,
        /// DRAFT: every span lies inside the pool
        span_range,
        /// DRAFT: a table field names a table that can hold the row
        table_code,
        /// DRAFT: every boolean field holds 0 or 1
        boolean,
        /// DRAFT: `Table.file` has exactly one row
        file_row,
        /// DRAFT: the sections of one tag are contiguous
        block_order,
        /// DRAFT: data_order numbers the sections 0 to n-1
        data_order,
        /// DRAFT: name_order numbers the named sections 0 to n-1, and an unnamed section has an empty name
        name_order,
        /// DRAFT: each head row belongs to exactly one section and names it back
        section_body,
        /// DRAFT: a deviation names a row of its rule's table, with bytes of the rule's size
        deviation_target,
        /// DRAFT: the heaps, then the c heaps, own consecutive runs of records in section order
        heap_records,
        /// DRAFT: scopes nest, and only an unclosed scope's record lies open at the end of its heap
        record_scope,
        /// DRAFT: a record's fields can be written as one record form
        record_form,
        /// DRAFT: an item's kind and value fit the list that holds it
        item_form,
        /// DRAFT: the rows of a typed section can be written as its body
        typed_form,
        /// DRAFT: a c heap holds one value per object or reference whose oid tag 0xfd stands bare, and four
        /// per number of no bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87,
        /// 0x8b, 0xd6, 0x10d, 0x129, 0x163 or 0x164
        c_heap_values,

        /// DRAFT: The table whose rows each rule applies to; null for a rule that the rows of every table obey.
        pub const tables: std.enums.EnumFieldStruct(Rule, ?Table, null) = .{
            .header_copy = .file,
            .reserved_words = .file,
            .data_size = .file,
            .data_lead = .file,
            .trailing_bytes = .file,
            .section_gap = .section,
            .descriptor_word8 = .section,
            .descriptor_word16 = .section,
            .heap_length = .heap,
            .type_length = .type,
            .link_count = .link_list,
            .link_terminator = .link_list,
            .row_range = null,
            .span_range = null,
            .table_code = null,
            .boolean = null,
            .file_row = .file,
            .block_order = .section,
            .data_order = .section,
            .name_order = .section,
            .section_body = .section,
            .deviation_target = .deviation,
            .heap_records = .heap,
            .record_scope = .record,
            .record_form = .record,
            .item_form = .item,
            .typed_form = .section,
            .c_heap_values = .c_heap,
        };
    };
};

/// DRAFT: Lists of numbers owned by rows of stored tables.
pub const Word = extern struct {
    /// DRAFT: one number of a list that a row owns
    value: u32,

    pub const meta: Meta(Word) = .{
        .table = .word,
    };
};

/// DRAFT: Lists of texts owned by rows of stored tables.
pub const Text = extern struct {
    /// DRAFT: one text of a list that a row owns
    text: TextSpan,

    pub const meta: Meta(Text) = .{
        .table = .text,
    };
};

/// DRAFT: One heap: the records of a block diagram or a front panel. The body of a BDHb or FPHb section.
pub const Heap = extern struct {
    section: Ref(Section),
    /// DRAFT: its records, in file order
    records: Run(Record),
    /// DRAFT: what follows the last record the reader could frame
    rest: Undecoded,

    pub const meta: Meta(Heap) = .{
        .table = .heap,
        .placed_fields = true,
    };

    /// DRAFT: Which heap an object belongs to.
    pub const Kind = enum(u8) {
        /// DRAFT: the block diagram: the heap of a BDHb section, or of a BDHc section
        diagram,
        /// DRAFT: the front panel: the heap of an FPHb section, or of an FPHc section
        panel,
    };
};

/// DRAFT: One record of a heap. The rows are every record of every heap, in file order. Some records open a
/// scope that later records sit inside, which makes a heap's stream a tree. The record that closes a
/// scope is not a row: it follows from the record that opened it.
///
/// File layout: a `Heap`'s body is a big-endian u32 length, then the records. A record begins with a
/// lead byte and an id byte; its id is the lead's low two bits (the page) above the id byte. By lead:
///   - 0x04 to 0x06: a `Shape.number` of no value bytes.
///   - above 0x1f with a low nibble of 4 to 6: an attribute. A high nibble of 0xc makes it an
///     `Shape.bytes` record: its third byte is its length (or 0xff and a big-endian u16, or 0xfe
///     and a big-endian u32), then its bytes. Any other high nibble makes it a `Shape.number`
///     record, followed by its value, big-endian, in as many bytes as the high nibble says: 2 one, 4 two,
///     6 three, 8 four; 0 and 0xe none, 0xe being `Flags.one`.
///   - 0x10 to 0x13 whose fourth byte is an item tag: opens a scope. It is a `Shape.object`
///     when its third byte is 2 and its items are 0xfe with the class code (big-endian u16), then 0xfd
///     with the oid. Otherwise it is a `Shape.list` of as many items as its third byte says:
///     big-endian u16 numbers after one 0xfb, or each a tag and a value (0xfd an oid; 0xfe or 0xfa a
///     big-endian u16).
///   - 0x14 to 0x17 whose third byte is 1 and fourth 0xfd: a `Shape.reference`, the oid after it.
///   - 0x08 to 0x0b: closes the open scope of that page and id byte, and is no row.
///   - any other lead up to 0x1f: a `Shape.token` of those two bytes.
/// An oid is a big-endian u16 below 0x8000, else 0x80 0x00 and a big-endian u32. An `CHeap` differs
/// where `Flags` says.
pub const Record = extern struct {
    /// DRAFT: one past the last row inside its scope; its own row + 1 when it opens none
    end: u32,
    /// DRAFT: its id: 10 bits, the page in bits 8 and 9. The row of the catalog's attributes that documents it
    /// has this id and, as its id_space, the id space of the record's shape and flags;
    /// a `Shape.object` record's id is documented in none
    id: u16,
    shape: Shape,
    flags: Flags,
    /// DRAFT: by shape. Which bytes of `Shape.bytes` records are undecoded, `lw.Table.undecoded_range`
    /// says
    value: u32,
    /// DRAFT: by shape
    extent: u32,

    pub const meta: Meta(Record) = .{
        .table = .record,
        .placed_fields = true,
        .select = &.{
            select(Record, .id, .shape, &.{
                .{ .when = .object, .is = .int },
                .{ .when = .bytes, .also = schema.also(Record, .flags, .{ .opcode = true }), .is = .{ .code_in = .{ .list = .attributes, .next = @backingInt(lw.catalog.Attribute.IdSpace.opcode) } } },
                .{ .when = .bytes, .is = .{ .code_in = .{ .list = .attributes, .next = @backingInt(lw.catalog.Attribute.IdSpace.attribute) } } },
                .{ .when = .number, .is = .{ .code_in = .{ .list = .attributes, .next = @backingInt(lw.catalog.Attribute.IdSpace.attribute) } } },
                .{ .when = .reference, .is = .{ .code_in = .{ .list = .attributes, .next = @backingInt(lw.catalog.Attribute.IdSpace.reference) } } },
                .{ .when = .list, .is = .{ .code_in = .{ .list = .attributes, .next = @backingInt(lw.catalog.Attribute.IdSpace.list) } } },
                .{ .when = .token, .is = .{ .code_in = .{ .list = .attributes, .next = @backingInt(lw.catalog.Attribute.IdSpace.token) } } },
            }, .nothing),
            select(Record, .value, .shape, &.{ .{ .when = .object, .is = .int }, .{ .when = .list, .is = .{ .rows = .item } }, .{ .when = .number, .is = .int }, .{ .when = .bytes, .is = .span }, .{ .when = .reference, .is = .int }, .{ .when = .token, .is = .int } }, .nothing),
        },
    };

    /// DRAFT: What a record is. The comment of each shape says what `Record.value` and `Record.extent` hold.
    pub const Shape = enum(u8) {
        /// DRAFT: opens an object. value: its oid. extent: its class code
        object,
        /// DRAFT: opens a list scope. value: its first row of `lw.Table.item`. extent: its item count
        list,
        /// DRAFT: an attribute that holds a number. value: the number. extent: the bytes it took, 0 to 4
        number,
        /// DRAFT: an attribute that holds bytes. value: their offset in the pool. extent: their length
        bytes,
        /// DRAFT: names another object. value: its oid. extent: 0
        reference,
        /// DRAFT: two bytes that open nothing. value: the first of them
        token,
    };

    /// DRAFT: Bits of `Record.flags`. All are clear in a record of `Heap` written the usual way.
    pub const Flags = packed struct(u8) {
        /// DRAFT: a length is written in the next wider of its three forms than it needs
        long_length: bool = false,
        /// DRAFT: the oid of an object or reference fits two bytes and is written in six
        wide_oid: bool = false,
        /// DRAFT: the scope this record opens is never closed
        unclosed: bool = false,
        /// DRAFT: a `Shape.bytes` record whose id is an opcode, not an attribute id
        opcode: bool = false,
        /// DRAFT: a `Shape.number` record of no bytes that stands for 1, not 0
        one: bool = false,
        /// DRAFT: a `Shape.list` record whose items share one tag byte
        short_list: bool = false,
        /// DRAFT: an object or reference of `CHeap` whose tag 0xfd has no oid after it; value: 0
        bare_oid: bool = false,
        /// DRAFT: an object or reference of `CHeap` with the tag 0xf8 in place of 0xfd and no oid after it;
        /// value: 0
        void_oid: bool = false,
    };
};

/// DRAFT: One item of a record that is a list.
pub const Item = extern struct {
    /// DRAFT: a number or an oid
    value: u32,
    kind: Kind,

    pub const meta: Meta(Item) = .{
        .table = .item,
    };

    /// DRAFT: How an item of a list is written.
    pub const Kind = enum(u32) {
        number,
        /// DRAFT: an oid written in two bytes
        oid,
        /// DRAFT: an oid written in six bytes
        wide_oid,
        /// DRAFT: a number under the item tag 0xfa; how it differs from `Kind.number` is not established
        number_fa,
    };
};

/// DRAFT: One pool of type descriptors. Type index i of the pool is row types_first + i of `lw.Table.type`.
/// The body of a VCTP section is one pool.
pub const TypePool = extern struct {
    section: Ref(Section),
    /// DRAFT: its types, in pool order
    types: Run(Type),
    /// DRAFT: how many rows follow those: base types nested inside typedefs
    nested_count: u32,
    /// DRAFT: the top-level list, each entry a type index of this pool
    top_types: Run(Word),
    grammar: Grammar,

    pub const meta: Meta(TypePool) = .{
        .table = .type_pool,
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

/// DRAFT: One type descriptor. A `TypePool` owns it through `TypePool.types`.
pub const Type = extern struct {
    code: lw.catalog.TypeCode.Key,
    /// DRAFT: the flag byte, without the has-label bit, which has_label holds
    flags: u8,
    /// DRAFT: what it holds beyond its code; follows from code
    shape: Shape,
    /// DRAFT: 1 when the type carries a label, which may be empty; the flag byte says so apart from the
    /// label's length
    has_label: bool,
    /// DRAFT: the label the type carries, which may be empty
    label: TextSpan,
    /// DRAFT: by shape
    a: u32,
    /// DRAFT: by shape
    b: u32,
    /// DRAFT: by shape
    c: u32,
    /// DRAFT: by shape
    words: Run(Word),
    /// DRAFT: by shape
    texts: Run(Text),
    /// DRAFT: by shape
    extra_words: Run(Word),
    /// DRAFT: the part of the body the reader does not read
    rest: Undecoded,

    pub const meta: Meta(Type) = .{
        .table = .type,
        .placed_fields = true,
        .select = &.{
            select(Type, .a, .shape, &.{ .{ .when = .numeric, .is = .int }, .{ .when = .@"enum", .is = .int }, .{ .when = .string, .is = .int }, .{ .when = .array, .is = .type_index }, .{ .when = .function, .is = .int }, .{ .when = .measure, .is = .{ .code = .measure_flavors } }, .{ .when = .refnum, .is = .{ .code = .refnum_kinds } }, .{ .when = .pointer, .is = .type_index }, .{ .when = .typedef, .is = .int }, .{ .when = .poly, .is = .int }, .{ .when = .tag, .is = .int }, .{ .when = .block, .is = .int }, .{ .when = .block_of, .is = .type_index }, .{ .when = .holder, .is = .type_index }, .{ .when = .unit, .is = .int } }, .nothing),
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
        /// (`lw.Derived.TypeMember.Flags`), then one word per byte of the counted list that ends the trailer; role
        /// not known
        function,
        /// DRAFT: a: the flavor, a key of the catalog's measure flavors
        measure,
        /// DRAFT: a: the kind, a key of the catalog's refnum kinds. b: 1 when a client list is present. words: the type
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
        /// saved the document, as `SaveRecord.version`. rest: what follows when it is not read, and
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
        /// `SaveRecord.version`. rest: what follows it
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

    /// DRAFT: A type index: a type of a pool counted from 0, type index i being row types_first + i of
    /// `lw.Table.type`. A type index in a row of `lw.Table.type` counts in the pool that holds the row; one
    /// in a row of `lw.Table.type_map`, in the pool that the row's `TypeMap.pool` names; one in a row of
    /// `lw.Table.heap_type_list` or `lw.Table.type_ref`, in the document's VCTP pool.
    pub const Index = enum(u32) {
        _,
    };

    /// DRAFT: A top-level position: an entry of a pool's top-level list counted from 1, position p being the
    /// type index that word top_types_first + p - 1 of `lw.Table.word` holds. It counts in the pool a
    /// type index of the same row counts in (`Index`).
    pub const TopPosition = enum(u32) {
        _,
    };
};

/// DRAFT: Which top-level types have a default value in the data space, and how it is stored.
/// The body of a TM80 section.
///
/// File layout: in `Form.indexed`, packed words (see Flattened values): the entry count,
/// first_position, then each entry's flags. In `Form.inline`, a zero u16, a u16 count, that
/// many type descriptors in the inline grammar, then packed words: the entry count and each entry's type
/// index and flags.
pub const TypeMap = extern struct {
    section: Ref(Section),
    form: Form,
    /// DRAFT: the pool its entries index: the file's pool, or in the inline form the section's own;
    /// `schema.none` in the indexed form when the document holds no VCTP pool
    pool: Ref(TypePool).Optional,
    /// DRAFT: indexed form: the top-level position its first entry describes
    first_position: Type.TopPosition,
    entries: Run(TypeMapEntry),

    pub const meta: Meta(TypeMap) = .{
        .table = .type_map,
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
pub const TypeMapEntry = extern struct {
    /// DRAFT: `TypeMap.Form.indexed`: a top-level position, counted from 1, always the map's
    /// first_position plus the entry's place in the map. `TypeMap.Form.inline`: a type index,
    /// counted from 0
    type_index: u32,
    flags: Flags,

    pub const meta: Meta(TypeMapEntry) = .{
        .table = .type_map_entry,
    };

    /// DRAFT: Bits of `TypeMapEntry.flags` whose role is named; the others are carried as they are.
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

/// DRAFT: Where the types that heap objects name begin. The body of a DTHP section.
pub const HeapTypeList = extern struct {
    section: Ref(Section),
    form: Form,
    /// DRAFT: by form
    a: u32,
    /// DRAFT: by form
    b: u32,
    /// DRAFT: the section's own pool, or `schema.none`
    pool: Ref(TypePool).Optional,
    /// DRAFT: by form
    words: Run(Word),
    /// DRAFT: the part of the body the reader does not read
    rest: Undecoded,

    pub const meta: Meta(HeapTypeList) = .{
        .table = .heap_type_list,
        .placed_fields = true,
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

/// DRAFT: The default values of a data space. The body of a DFDS section.
pub const DataSpace = extern struct {
    section: Ref(Section),
    slots: Run(DataSlot),
    /// DRAFT: what follows the last value the reader could measure
    rest: Undecoded,

    pub const meta: Meta(DataSpace) = .{
        .table = .data_space,
        .placed_fields = true,
    };
};

/// DRAFT: One default value of a type-map entry, flattened by the entry's type. A `DataSpace` owns it through
/// `DataSpace.slots`. What an entry stores, by its flags, first match:
///   1. `TypeMapEntry.Flags.bit3`, `TypeMapEntry.Flags.bit10` or `TypeMapEntry.Flags.bit11`: nothing, and it has no slot;
///   2. `TypeMapEntry.Flags.has_save_data` or `TypeMapEntry.Flags.whole_value`: its whole value;
///   3. for a cluster entry, some of its members, end to end: with `TypeMapEntry.Flags.panel_operation`
///      member 2 (counted from 0) in a file saved before LabVIEW 10.0 and member 1 from 10.0; with
///      `TypeMapEntry.Flags.chart_history` members 1 to 3.
/// Before LabVIEW 10.0, every control and every diagram constant names its entry by its tdOffset
/// attribute (0x127): a place among the entries of the file's type map, counted from 0. From 10.0 none
/// does, and most entries are blocks of the compiled data space; which control or constant such an
/// entry belongs to is undecoded.
pub const DataSlot = extern struct {
    /// DRAFT: the entry it is the value of
    entry: Ref(TypeMapEntry),
    /// DRAFT: the bytes between the previous value and this one
    rest: Undecoded,
    /// DRAFT: the flattened value; for a cluster entry that stores only some of its members, those members
    /// flattened end to end
    value: BytesSpan,

    pub const meta: Meta(DataSlot) = .{
        .table = .data_slot,
        .placed_fields = true,
    };
};

/// DRAFT: One list of the file's links. The links of a list are consecutive rows, and the lists cover `lw.Table.link`
/// in order. The body of a LIbd, LIds, LIfp or LIvi section.
pub const LinkList = extern struct {
    section: Ref(Section),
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
    words: Run(Word),
    links: Run(Link),
    /// DRAFT: what follows the last link the reader could read. Links carry no length of their own, so a
    /// link whose kind the grammar does not know ends the walk
    rest: Undecoded,

    pub const meta: Meta(LinkList) = .{
        .table = .link_list,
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
    parts: Run(LinkPart),

    pub const meta: Meta(Link) = .{
        .table = .link,
    };
};

/// DRAFT: One piece of a link's body. The pieces of a link are in file order.
pub const LinkPart = extern struct {
    kind: Kind,
    slot: Slot,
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
        .placed_fields = true,
        .select = &.{
            select(LinkPart, .value, .kind, &.{ .{ .when = .name, .is = .{ .rows = .text } }, .{ .when = .path, .is = .fourcc }, .{ .when = .number, .is = .int }, .{ .when = .words, .is = .{ .rows = .word } } }, .nothing),
            select(LinkPart, .bytes, .kind, &.{ .{ .when = .path, .is = .span }, .{ .when = .text, .is = .text } }, .nothing),
        },
    };

    /// DRAFT: How a link part is written. The comment of each kind says what `LinkPart.value`, extent and bytes
    /// hold.
    pub const Kind = enum(u16) {
        /// DRAFT: a qualified name. value: its first row of `lw.Table.text`. extent: its count
        name,
        /// DRAFT: a path. value: the path's four-character form. bytes: its body
        path,
        /// DRAFT: bytes: a text
        text,
        /// DRAFT: value: a number. extent: the bytes it took
        number,
        /// DRAFT: value: its first row of `lw.Table.word`. extent: its count
        words,
        /// DRAFT: undecoded: bytes the grammar steps over; for slot `Slot.api_cache_data`, the bytes
        /// after a big-endian u32 that counts them
        skip,
    };

    /// DRAFT: Which piece of its kind's grammar a link part is.
    pub const Slot = enum(u16) {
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
        /// DRAFT: from LabVIEW 14, a byte; unless it is 0xff, no `Slot.vi_reference` follows
        vi_reference_flag,
        /// DRAFT: twelve bytes of a typed link
        vi_reference,
        /// DRAFT: four bytes that end a typed link, from LabVIEW 12
        typed_tail,
        /// DRAFT: words: oids of objects of the linking file that use the target
        offsets,
        /// DRAFT: words of files before LabVIEW 8.6, read as `Slot.offsets`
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
        /// DRAFT: the path that follows a `Slot.name`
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
        /// DRAFT: `Slot.offsets` of a link of kind DyOM, PNOM or one whose kind ends in PI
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
        /// DRAFT: the counted bytes of an API cache, held as `Kind.skip`
        api_cache_data,
        pub const role_unknown = [_]Slot{ .path_empty_tail, .basic_tail, .two_word, .vi_reference, .typed_tail, .sub_vi_name, .fixed_skip, .boolean, .api_cache_head, .api_cache, .file_tail, .top_index, .member_tag, .api_cache_data };
    };
};

/// DRAFT: A section made of texts. The sections of many tags are text blocks, as the body_table of the catalog's tags says.
pub const TextBlock = extern struct {
    section: Ref(Section),
    form: Form,
    /// DRAFT: by form
    value: u32,
    /// DRAFT: by form
    text: TextSpan,
    /// DRAFT: by form
    texts: Run(Text),
    /// DRAFT: by form
    words: Run(Word),
    /// DRAFT: how many zero bytes follow the text
    slack: u32,
    /// DRAFT: what follows the structure the form describes
    rest: Undecoded,

    pub const meta: Meta(TextBlock) = .{
        .table = .text_block,
        .placed_fields = true,
        .select = &.{
            select(TextBlock, .value, .form, &.{ .{ .when = .path, .is = .int }, .{ .when = .bookmarks, .is = .int } }, .nothing),
        },
    };

    /// DRAFT: How a text block is written. The comment of each form says what `TextBlock`'s fields hold.
    pub const Form = enum(u32) {
        /// DRAFT: text: one Pascal string, a length byte and the text
        pascal,
        /// DRAFT: text: a u32 length and the text. slack: the zero bytes after it
        counted,
        /// DRAFT: a PTH0 path. value: its path type. texts: its components
        path,
        /// DRAFT: texts: a u32 count and one Pascal string per text
        list,
        /// DRAFT: the conditional-compilation symbols a VI was saved against, each name paired with its value:
        /// LabVIEW's own TARGET_TYPE, TARGET_BITNESS, RUN_TIME_ENGINE and OS, or ones a project defines.
        /// A u32 count, then that many names and that many values, each a u32 length and text. texts:
        /// the names, then the values
        symbols,
        /// DRAFT: two counted tables of entries, each a u32 length and text; the first table's entries are
        /// each led by two words, the second's by one. value: the first table's entry count. words: the
        /// leading words in file order. texts: the entries' texts in file order
        bookmarks,
        /// DRAFT: texts: a u32 count and one 256-byte field per text, a Pascal string and zero fill
        slots,
        /// DRAFT: a u32 count and that many PTH0 paths, each the magic, a u32 length of what follows it, a u16
        /// path type and a u16-counted list of Pascal strings. words: per path, its type and its
        /// component count. texts: the components in file order
        paths,
        /// DRAFT: texts: each a u32 length and the text, to the end of the section
        counted_list,
        /// DRAFT: texts: a u16 count and one Pascal string per text
        short_list,
    };
};

/// DRAFT: A section made of numbers: tables of object ids, small fixed records, counted lists.
/// The sections of many tags are number blocks, as the body_table of the catalog's tags says.
pub const NumberBlock = extern struct {
    section: Ref(Section),
    form: Form,
    /// DRAFT: by form
    value: u32,
    words: Run(Word),
    /// DRAFT: by form
    records: Run(NumberRecord),
    /// DRAFT: what follows the numbers the form describes
    rest: Undecoded,

    pub const meta: Meta(NumberBlock) = .{
        .table = .number_block,
        .placed_fields = true,
        .select = &.{
            select(NumberBlock, .value, .form, &.{.{ .when = .zeros, .is = .int }}, .nothing),
        },
    };

    /// DRAFT: How a number block is written. The comment of each form says what `NumberBlock`'s fields hold.
    pub const Form = enum(u32) {
        /// DRAFT: words: big-endian u32 words from the start of the body; rest follows them
        words,
        /// DRAFT: a big-endian u32 count, then words: that many big-endian u32 words
        counted,
        /// DRAFT: words: big-endian u16 numbers that fill the body
        halves,
        /// DRAFT: a little-endian u16 count, then words: that many little-endian u16 numbers
        little_counted,
        /// DRAFT: a big-endian u32 count, then records: that many `NumberRecord` of two big-endian u32 words
        /// and a byte
        records,
        /// DRAFT: a big-endian u32 count, then records: that many `NumberRecord` of a lead byte
        /// (`NumberRecord.Scope`) and, unless the lead closes a scope, a big-endian u32 word
        scopes,
        /// DRAFT: value: how many zero bytes lead the body; rest follows them
        zeros,
        /// DRAFT: words: the bytes that fill the body
        bytes,
        /// DRAFT: words: little-endian u32 words from the start of the body; rest follows them
        little_words,
    };
};

/// DRAFT: One record of a number block of form `NumberBlock.Form.records` or `NumberBlock.Form.scopes`.
pub const NumberRecord = extern struct {
    /// DRAFT: the first word. `NumberBlock.Form.records`: never less than the previous record's.
    /// `NumberBlock.Form.scopes`: the word after the lead; zero after `Scope.close`
    word: u32,
    /// DRAFT: `NumberBlock.Form.records`: the second word. `NumberBlock.Form.scopes`: zero
    unknown_4: u32,
    /// DRAFT: `NumberBlock.Form.records`: the byte after the two words. `NumberBlock.Form.scopes`: zero
    unknown_8: u8,
    /// DRAFT: `NumberBlock.Form.scopes`: the lead. `NumberBlock.Form.records`: `Scope.none`
    scope: Scope,
    reserved: Reserved(u16),

    pub const meta: Meta(NumberRecord) = .{
        .table = .number_record,
        .role_unknown = &.{ .unknown_4, .unknown_8 },
        .placed_fields = true,
    };

    /// DRAFT: The lead byte of a record of form `NumberBlock.Form.scopes`. The records that open and close scopes nest
    /// as brackets.
    pub const Scope = enum(u8) {
        /// DRAFT: no lead: a record of form `NumberBlock.Form.records`
        none,
        /// DRAFT: a word follows
        item,
        /// DRAFT: a word follows; opens a scope
        open,
        /// DRAFT: no word follows; closes the scope opened last
        close,
    };
};

/// DRAFT: A section of 16-byte digests. What a digest is computed from is not established. The first digest of
/// a BDPW section is observed to be the MD5 digest of no bytes in most files.
/// The body of a BDPW, CCSG, OBSG, RTSG or SCSR section.
pub const Digest = extern struct {
    section: Ref(Section),
    form: Form,
    /// DRAFT: `Form.versioned`: the version word
    version: u32,
    /// DRAFT: the first 16-byte digest
    digest: Classed,
    /// DRAFT: the second 16-byte digest; empty when the section holds one
    second: Classed,
    /// DRAFT: the third 16-byte digest; empty when the section holds fewer
    third: Classed,
    /// DRAFT: what follows the third digest
    rest: Undecoded,

    pub const meta: Meta(Digest) = .{
        .table = .digest,
        .placed_fields = true,
    };

    /// DRAFT: How a digest section is written.
    pub const Form = enum(u32) {
        /// DRAFT: the digests alone
        plain,
        /// DRAFT: a little-endian u32 version, then the digests
        versioned,
    };
};

/// DRAFT: A version record: the version of LabVIEW that saved the file, or of a part of it.
/// The body of a vers section.
pub const Version = extern struct {
    section: Ref(Section),
    version: VersionWord,
    region: u16,
    reserved: Reserved(u16),
    /// DRAFT: the version as text
    version_text: TextSpan,
    /// DRAFT: the record's second text, after the version text
    info_text: TextSpan,
    /// DRAFT: what follows the two texts
    rest: Undecoded,

    pub const meta: Meta(Version) = .{
        .table = .version,
        .placed_fields = true,
    };
};

/// DRAFT: The save record: a version word, the VI's kind, its settings and its status bits.
/// The body of an LVSR section.
pub const SaveRecord = extern struct {
    section: Ref(Section),
    /// DRAFT: the version that saved the record, with a patch digit of 0. It is not the full version that
    /// saved the file, which the row `lw.Derived.Summary.version_row` names holds
    version: VersionWord,
    status_flags: StatusFlags,
    option_flags: OptionFlags,
    /// DRAFT: further option bits
    flags_12: u32,
    /// DRAFT: state bits, some with a role not known
    state_flags: StateFlags,
    unknown_28: u32,
    execution_system: ExecutionSystem,
    /// DRAFT: the front panel's grid size in pixels
    panel_grid: u32,
    /// DRAFT: the block diagram's grid size in pixels
    diagram_grid: u32,
    unknown_16: u16,
    /// DRAFT: window bits, some with a role not known
    window_flags: WindowFlags,
    /// DRAFT: the toolbar buttons hidden, and bits with a role not known
    hidden_button_flags: HiddenButtonFlags,
    /// DRAFT: front-panel bits, some with a role not known
    panel_flags: PanelFlags,
    priority: Priority,
    kind: Kind,
    /// DRAFT: the region code of the LabVIEW version that saved the file, as the version section of id 4
    /// gives it
    region: u16,
    /// DRAFT: the style of new controls
    control_style: ControlStyle,
    /// DRAFT: a word, observed to be zero or four printable characters
    unknown_40: u32,
    /// DRAFT: the same word again
    unknown_44: u32,
    unknown_48: u32,
    /// DRAFT: 16 bytes: a version-4 GUID, in Microsoft's byte order or in big-endian order, or 16 zero
    /// bytes, in every file but a few
    unknown_52: BytesSpan,
    /// DRAFT: 16 bytes of the same form as unknown_52
    unknown_80: BytesSpan,
    /// DRAFT: the 16-byte digest at offset 96; empty when the record ends there. It is observed to be the
    /// MD5 digest of no bytes, also in files whose BDPW digest is not, so it is not the block-diagram
    /// password
    digest_96: Classed,
    /// DRAFT: which of the fields below follow digest_96
    tail_form: TailForm,
    unknown_112: u32,
    unknown_116: u32,
    /// DRAFT: `TailForm.guid_byte`: the byte at offset 136. `TailForm.guid_words` and
    /// `TailForm.digest`: the word there
    unknown_136: u32,
    unknown_140: u32,
    /// DRAFT: the 16 bytes at offset 120, of the same form as unknown_52
    unknown_120: BytesSpan,
    /// DRAFT: `TailForm.digest`: the 16 bytes at offset 144, a digest. Some records are observed to
    /// hold the MD5 digest of no bytes, and others 16 zero bytes
    digest_144: Classed,
    /// DRAFT: `TailForm.other`: what follows digest_96
    rest: Undecoded,

    pub const meta: Meta(SaveRecord) = .{
        .table = .save_record,
        .role_unknown = &.{ .unknown_28, .unknown_16, .unknown_40, .unknown_44, .unknown_48, .unknown_52, .unknown_80, .unknown_112, .unknown_116, .unknown_136, .unknown_140, .unknown_120 },
        .placed_fields = true,
    };

    /// DRAFT: Bits of `SaveRecord.status_flags`: settings of the VI, the broken state recorded when it was saved,
    /// and the edition that saved it. A bit without a comment is named, and its meaning is not established
    /// beyond the name.
    pub const StatusFlags = packed struct(u32) {
        bad_signal: bool = false,
        bad_node: bool = false,
        bad_sub_vi_link: bool = false,
        bad_sub_vi: bool = false,
        not_reservable: bool = false,
        /// DRAFT: several instances of the VI may run in parallel
        reentrant: bool = false,
        /// DRAFT: close the front panel after the VI runs, if it was closed before the call
        close_after_call: bool = false,
        pooled_reentrancy: bool = false,
        load_panel: bool = false,
        no_diagram: bool = false,
        show_panel_on_load: bool = false,
        dynamic_dispatch: bool = false,
        /// DRAFT: suspend when called
        breakpoint_set: bool = false,
        /// DRAFT: observed set in every file whose BDPW section's first digest is not the MD5 digest of no
        /// bytes, and in others; not every file it is set in has an owning library, and its meaning is
        /// not established
        library_protected: bool = false,
        run_on_open: bool = false,
        show_panel_on_call: bool = false,
        bad_compile: bool = false,
        /// DRAFT: a subroutine-priority VI; priority is then `Priority.subroutine`
        subroutine: bool = false,
        record_data_space: bool = false,
        compiler_bug: bool = false,
        typedef: bool = false,
        strict_typedef: bool = false,
        bad_data_display_object: bool = false,
        control_edit_changed: bool = false,
        save_parallel: bool = false,
        /// DRAFT: the owning library has a problem that stops the VI running
        library_issues_no_run: bool = false,
        allow_auto_preallocation: bool = false,
        /// DRAFT: saved by an evaluation copy: its pictures carry a watermark
        evaluation: bool = false,
        /// DRAFT: saved by a student copy: its pictures carry a watermark
        student: bool = false,
        has_insane_items: bool = false,
        property_type_issues: bool = false,
        broken_polymorphic_vi: bool = false,
    };

    /// DRAFT: Bits of `SaveRecord.option_flags`. A bit's meaning is not established beyond its name, except where
    /// its comment says more.
    pub const OptionFlags = packed struct(u32) {
        tagged_and_not_edited: bool = false,
        hide_instance_vi_caption: bool = false,
        /// DRAFT: hidden from the hierarchy window and the lists of unopened sub-VIs
        system_vi: bool = false,
        visible_vi: bool = false,
        debug_window_vi: bool = false,
        template_mask: bool = false,
        /// DRAFT: transactions are disabled: the VI is a template
        suppress_transaction: bool = false,
        /// DRAFT: a dynamic-dispatch VI that always calls its parent
        always_calls_parent: bool = false,
        undo_redo_changed_no_types: bool = false,
        /// DRAFT: the diagram is safe to inline
        inlinable_diagram: bool = false,
        /// DRAFT: the compiled code is saved in a separate file
        source_only: bool = false,
        inline_if_possible: bool = false,
        transaction_failing: bool = false,
        sse_optimization_off: bool = false,
        student_only: bool = false,
        evaluation_only: bool = false,
        /// DRAFT: a polymorphic VI that adapts to the wired type
        allow_polymorphic_type_adapt: bool = false,
        /// DRAFT: inlined into static callers
        should_inline: bool = false,
        recalculate_panel_data_space: bool = false,
        /// DRAFT: a polymorphic VI, while polymorphic VIs are observed of kind `Kind.polymorphic`
        polymorphic_vi: bool = false,
        can_pass_class_to_dll: bool = false,
        undo_redo_in_progress: bool = false,
        /// DRAFT: draw the instance icon rather than the polymorphic VI's
        draw_instance_icon: bool = false,
        /// DRAFT: show the polymorphic selector when the VI is placed on a diagram
        show_polymorphic_selector: bool = false,
        /// DRAFT: clear charts and other indicators when called
        clear_indicators_on_call: bool = false,
        default_grown_view: bool = false,
        do_not_clone: bool = false,
        private_data_for_class: bool = false,
        /// DRAFT: an instance VI of an Express VI
        instance_vi: bool = false,
        default_error_handling: bool = false,
        remote_panel: bool = false,
        suppress_instance_halo: bool = false,
    };

    /// DRAFT: Bits of `SaveRecord.window_flags` whose name is known.
    pub const WindowFlags = packed struct(u16) {
        _0: u1 = 0,
        /// DRAFT: floating, or hidden when the LabVIEW software is not the active application;
        /// `WindowFlags.bit9` repeats it
        floating: bool = false,
        _2: u1 = 0,
        can_close: bool = false,
        can_resize: bool = false,
        can_minimize: bool = false,
        transparent: bool = false,
        _7: u2 = 0,
        /// DRAFT: observed set exactly when `WindowFlags.floating` is
        bit9: bool = false,
        _10: u6 = 0,

        pub const role_unknown = [_]std.meta.FieldEnum(WindowFlags){.bit9};
    };

    /// DRAFT: Bits of `SaveRecord.hidden_button_flags`, the toolbar buttons hidden while the VI runs, whose name is
    /// known.
    pub const HiddenButtonFlags = packed struct(u16) {
        run: bool = false,
        _1: u4 = 0,
        run_continuously: bool = false,
        _6: u1 = 0,
        abort: bool = false,
        _8: u8 = 0,
    };

    /// DRAFT: Bits of `SaveRecord.panel_flags` whose name is known.
    pub const PanelFlags = packed struct(u16) {
        vertical_scroll_bar: bool = false,
        horizontal_scroll_bar: bool = false,
        title_bar: bool = false,
        /// DRAFT: show the toolbar while the VI runs
        toolbar: bool = false,
        /// DRAFT: show the menu bar while the VI runs
        menu_bar: bool = false,
        /// DRAFT: center the window when the VI runs
        auto_center: bool = false,
        /// DRAFT: maximize the window when the VI runs
        size_to_screen: bool = false,
        /// DRAFT: no default run-time shortcut menus on front-panel objects
        no_runtime_popup: bool = false,
        /// DRAFT: highlight the Boolean control whose shortcut key is Enter
        mark_return_button: bool = false,
        _9: u1 = 0,
        /// DRAFT: keep the window's proportions across monitor resolutions
        scale_proportionally: bool = false,
        _11: u5 = 0,
    };

    /// DRAFT: Bits of `SaveRecord.state_flags` whose name is known.
    pub const StateFlags = packed struct(u32) {
        _0: u9 = 0,
        /// DRAFT: breakpoints, probes, highlighting and single-stepping are allowed
        debug_capable: bool = false,
        _10: u5 = 0,
        /// DRAFT: print the front panel every time the VI completes
        print_after_execution: bool = false,
        _16: u16 = 0,
    };

    /// DRAFT: The values of `SaveRecord.priority` that have a name; the file may hold others.
    pub const Priority = enum(u16) {
        background = 0,
        normal = 1,
        above_normal = 2,
        high = 3,
        time_critical = 4,
        /// DRAFT: subroutine priority, set together with `StatusFlags.subroutine`
        subroutine = 5,
        _,
    };

    /// DRAFT: The values of `SaveRecord.kind` that have a name; the file may hold others.
    pub const Kind = enum(u16) {
        dialog = 0,
        probe = 1,
        /// DRAFT: a VI with a front panel and a block diagram
        standard = 2,
        clipboard = 3,
        /// DRAFT: the VI behind a global variable
        global = 4,
        hierarchy = 5,
        /// DRAFT: a custom control or indicator
        control = 6,
        config = 7,
        proxy_caller = 8,
        proxy_callee = 9,
        /// DRAFT: a simulation subsystem
        subsystem = 10,
        /// DRAFT: a polymorphic VI. Its instances are the files of its VIVI links; its CPST section holds one
        /// menu text per instance, not the instances' names: the entry in the node's Select Type menu,
        /// where ':' nests submenus. Its CPSP section holds, per instance, the text drawn in the
        /// polymorphic VI selector
        polymorphic = 11,
        /// DRAFT: an XControl facade
        facade = 12,
        /// DRAFT: an XControl method
        method = 13,
        _,
    };

    /// DRAFT: The values of `SaveRecord.execution_system` that have a name; the file may hold others.
    pub const ExecutionSystem = enum(i32) {
        same_as_caller = -1,
        user_interface = 0,
        standard = 1,
        instrument_io = 2,
        data_acquisition = 3,
        other1 = 4,
        other2 = 5,
        _,
    };

    /// DRAFT: The values of `SaveRecord.control_style` that have a name; the file may hold others.
    pub const ControlStyle = enum(u16) {
        modern = 0,
        classic = 1,
        system = 2,
        silver = 3,
        nxg = 4,
        _,
    };

    /// DRAFT: What follows the digest at offset 96 of a save record.
    pub const TailForm = enum(u32) {
        /// DRAFT: nothing follows digest_96
        none,
        /// DRAFT: unknown_112 and unknown_116
        words,
        /// DRAFT: those words, then unknown_120
        guid,
        /// DRAFT: those, then unknown_136 as one byte
        guid_byte,
        /// DRAFT: those words and unknown_120, then unknown_136 and unknown_140
        guid_words,
        /// DRAFT: those, then digest_144
        digest,
        /// DRAFT: rest: what follows digest_96 takes none of these forms
        other,
    };
};

/// DRAFT: The revision history record. The body of a HIST section.
pub const History = extern struct {
    section: Ref(Section),
    format_version: u32,
    flags: u32,
    /// DRAFT: the revision number the History window shows
    revision: u32,
    zero_12: u32,
    zero_28: u32,
    zero_32: u32,
    unknown_rect_top: i16,
    unknown_rect_left: i16,
    unknown_rect_bottom: i16,
    unknown_rect_right: i16,
    unknown_16: u32,
    unknown_36: u32,

    pub const meta: Meta(History) = .{
        .table = .history,
        .role_unknown = &.{ .zero_12, .zero_28, .zero_32, .unknown_rect_top, .unknown_rect_left, .unknown_rect_bottom, .unknown_rect_right, .unknown_16, .unknown_36 },
        .placed_fields = true,
    };
};

/// DRAFT: The font table that the heaps' text runs name fonts from. The body of an FTAB section.
pub const FontTable = extern struct {
    section: Ref(Section),
    version: u16,
    /// DRAFT: the platform that saved it; `lw.Derived.Summary.TextEncodingBasis.platform` reads it
    platform: u16,
    /// DRAFT: how many of the leading fonts are predefined
    predefined_slots: u16,
    reserved: Reserved(u16),
    fonts: Run(Font),
    /// DRAFT: what follows the names
    rest: Undecoded,

    pub const meta: Meta(FontTable) = .{
        .table = .font_table,
        .placed_fields = true,
    };
};

/// DRAFT: One font of a font table.
///
/// File layout: the names follow the records as Pascal strings, packed in the order of the fonts that
/// have one.
pub const Font = extern struct {
    /// DRAFT: where its name lies, from the start of the body; 0 when it has none
    name_offset: u32,
    /// DRAFT: the point size; 0x8000 when unset
    size: u16,
    /// DRAFT: bits
    unknown_6: u8,
    style: u8,
    /// DRAFT: the weight; 0x8000 when unset
    weight: u16,
    /// DRAFT: the pixel size it renders at
    resolved_size: u16,
    /// DRAFT: a metric
    unknown_12: u16,
    /// DRAFT: a metric
    unknown_14: u16,
    /// DRAFT: the font's name; empty when it has none
    name: TextSpan,

    pub const meta: Meta(Font) = .{
        .table = .font,
        .role_unknown = &.{ .unknown_6, .unknown_12, .unknown_14 },
        .placed_fields = true,
    };
};

/// DRAFT: A section that names one type: the connector pane's (CONP, CPC2, CPD2) or the front panel's datalog
/// type (FPTD). The type the CONP section names is `lw.Derived.Summary.connector`. CPC2 names a second connector type,
/// whose role beside CONP's is not established; in a polymorphic VI it is a function type where CONP
/// names the polymorphic VI type. A CPD2 section is observed to repeat the index of the CPC2 section
/// beside it.
///
/// FPTD names the type a datalog of the VI's panel would use, observed to be a datalog refnum whose record is a
/// two-member cluster, the second member being the cluster of the front panel's data items. The first
/// member's role is not known.
pub const TypeRef = extern struct {
    section: Ref(Section),
    form: Form,
    /// DRAFT: `Form.index`: the top-level position in the document's one VCTP pool
    index: Type.TopPosition,
    /// DRAFT: `Form.pool`: the section's own pool; otherwise `schema.none`
    pool: Ref(TypePool).Optional,
    /// DRAFT: `Form.prefixed`: the bytes after the length
    rest: Undecoded,

    pub const meta: Meta(TypeRef) = .{
        .table = .type_ref,
        .placed_fields = true,
    };

    /// DRAFT: How a type reference names its type.
    pub const Form = enum(u32) {
        /// DRAFT: index: a big-endian u16 top-level position, counted from 1, in the document's one VCTP pool
        index,
        /// DRAFT: pool: the section's own type pool, whose one top-level type is the type
        pool,
        /// DRAFT: a big-endian u16 equal to the body's length, then rest
        prefixed,
    };
};

/// DRAFT: A 32 by 32 icon of palette indices, rows top to bottom. The body of an ICON, icl4 or icl8 section.
pub const Icon = extern struct {
    section: Ref(Section),
    /// DRAFT: bits per pixel: 8, 4 or 1
    depth: u32,
    /// DRAFT: the pixels: 32 * 32 * depth / 8 bytes. At 1 bit the pixels are packed most significant bit
    /// first, 1 black and 0 white. At 8 bits each byte is an index into the classic Macintosh
    /// 256-color system palette. At 4 bits each nibble is an index into a palette that is not
    /// established
    pixels: BytesSpan,

    pub const meta: Meta(Icon) = .{
        .table = .icon,
        .placed_fields = true,
    };
};

/// DRAFT: A data-space image. The head repeats the geometry and holds zero words; `lw.Doc.emit` writes those.
/// The body of a DSIM section.
pub const Image = extern struct {
    section: Ref(Section),
    form: Form,
    /// DRAFT: the width the head records
    width: u16,
    /// DRAFT: the height the head records
    height: u16,
    /// DRAFT: bits per pixel
    depth: u16,
    /// DRAFT: not `Form.header`: the half-word at offset 16
    unknown_16: u16,
    /// DRAFT: the raster's size in bytes; a negative value before a PNG image
    pixel_bytes: i32,
    /// DRAFT: the PNG forms: the PNG image; otherwise `schema.none`
    picture: Ref(Picture).Optional,
    /// DRAFT: not `Form.header`: the word at offset 12, the number of bytes after it
    length_12: u32,
    /// DRAFT: not `Form.header`: the word at offset 18, the number of bytes after it
    length_18: u32,
    /// DRAFT: not `Form.header`: the word at offset 40
    unknown_40: u32,
    /// DRAFT: not `Form.header`: the half-word at offset 44
    unknown_44: u16,
    /// DRAFT: `Form.padded_png`: the half-word at offset 46
    unknown_46: u16,
    /// DRAFT: `Form.header`: the 6 bytes after the geometry
    head: Undecoded,
    /// DRAFT: `Form.raster`: width * height * depth / 8 bytes of pixels, whose channel order and
    /// row padding are not established
    pixels: Classed,
    /// DRAFT: what follows the PNG image or the pixels
    rest: Undecoded,

    pub const meta: Meta(Image) = .{
        .table = .image,
        .role_unknown = &.{ .unknown_16, .unknown_40, .unknown_44, .unknown_46 },
        .placed_fields = true,
    };

    /// DRAFT: How a data-space image is written.
    pub const Form = enum(u32) {
        /// DRAFT: the geometry alone
        header,
        /// DRAFT: the head and six more bytes, then a PNG image
        png,
        /// DRAFT: the head and eight more bytes, then a PNG image
        padded_png,
        /// DRAFT: the head and six more bytes, then pixels
        raster,
    };
};

/// DRAFT: A PNG or MNG stream. Its signature, chunk lengths and checksums are not stored.
/// The body of an MNGI section.
pub const Picture = extern struct {
    section: Ref(Section),
    form: Form,
    /// DRAFT: the width of the image, or of an MNG frame
    width: u32,
    /// DRAFT: the height of the image, or of an MNG frame
    height: u32,
    /// DRAFT: MNG: ticks per second
    ticks_per_second: u32,
    /// DRAFT: MNG: the layer count its header states
    layer_count: u32,
    /// DRAFT: MNG: the frame count its header states
    frame_count: u32,
    /// DRAFT: MNG: the play time
    play_time: u32,
    /// DRAFT: MNG: the simplicity profile
    simplicity_profile: u32,
    /// DRAFT: PNG: the bit depth
    bit_depth: u16,
    /// DRAFT: PNG: the color type
    color_type: u16,
    /// DRAFT: PNG: the compression method
    compression: u16,
    /// DRAFT: PNG: the filter method
    filter: u16,
    /// DRAFT: PNG: the interlace method
    interlace: u16,
    reserved: Reserved(u16),
    /// DRAFT: its chunks, the end chunk last
    chunks: Run(PictureChunk),
    /// DRAFT: what follows the end chunk
    rest: Undecoded,

    pub const meta: Meta(Picture) = .{
        .table = .picture,
        .placed_fields = true,
    };

    /// DRAFT: Which picture format a picture is.
    pub const Form = enum(u32) {
        png,
        mng,
    };
};

/// DRAFT: One chunk of a picture after its header.
pub const PictureChunk = extern struct {
    type: Fourcc,
    /// DRAFT: the chunk's data; the file holds its checksum
    data: BytesSpan,

    pub const meta: Meta(PictureChunk) = .{
        .table = .picture_chunk,
        .placed_fields = true,
    };
};

/// DRAFT: Compiled code for one architecture. The regions are classed as machine code and data for the
/// architecture; the reader frames every count, offset and word around them, and does not interpret
/// them. Integers in the file are little-endian, except `architecture`, and so are those of the imports
/// and fixups. Offsets are from the start of the section. The body of a VICD section.
///
/// File layout: the header is five words, unknown_0, architecture, table_at, unknown_12 and unknown_16,
/// and the characters "code". `Form.regions` and `Form.lists` are read for the
/// architectures i386 and m386, whose address words are 4 bytes, and wx64, mx64 and AM64, whose address
/// words are 8. After the header:
/// In `Form.regions`:
///   1. unknown_24, unknown_28, an address word of zero, and the offset of the trailer as an address word;
///   2. `fill` zero bytes, then the regions back to back, up to table_at;
///   3. the fixup table: the word 0xBADEEBAD, the number of imports, the number of regions, two zero words
///      and each region's offset; each import as its two half-words, a count and that many fixups; then
///      each region's offset again, a count and that many fixups;
///   4. the trailer: the characters "CODE", trailer_unknown_4, two address words of zero, the trailer's
///      offset again, a count of texts, and each text as a word of its length and its bytes, padded with
///      zero bytes to a multiple of four.
/// In `Form.lists`:
///   1. unknown_24 and unknown_28 when unknown_12 has bit 0x100, an address word of zero, and the offset of
///      the trailer as an address word;
///   2. one region, up to table_at;
///   3. entries, then an address word of zero;
///   4. pages, then `fill` zero bytes up to the trailer;
///   5. the trailer: the characters "CODE", trailer_unknown_4, trailer_fill zero bytes, the trailer's offset
///      again as an address word, and, when `counted` is 1, a count of texts and the texts as in
///      `Form.regions`.
pub const Code = extern struct {
    section: Ref(Section),
    form: Form,
    architecture: Fourcc,
    /// DRAFT: the word at offset 0; in `Form.regions`, an offset that lies in a region
    unknown_0: u32,
    /// DRAFT: the word at offset 8: where the regions end, and where the fixup table begins in
    /// `Form.regions` and the entries in `Form.lists`
    table_at: u32,
    unknown_12: u32,
    unknown_16: u32,
    /// DRAFT: `Form.regions`, and `Form.lists` when unknown_12 has bit 0x100: the word at
    /// offset 24
    unknown_24: u32,
    /// DRAFT: `Form.regions`, and `Form.lists` when unknown_12 has bit 0x100: the word at
    /// offset 28
    unknown_28: u32,
    /// DRAFT: `Form.regions`: how many zero bytes lie between the header and the first region.
    /// `Form.lists`: how many lie between the pages and the trailer
    fill: u32,
    /// DRAFT: `Form.regions` and `Form.lists`: the word after "CODE"
    trailer_unknown_4: u32,
    /// DRAFT: `Form.lists`: how many zero bytes lie between trailer_unknown_4 and the trailer's
    /// offset, a multiple of four
    trailer_fill: u32,
    /// DRAFT: `Form.lists`: 1 when the trailer ends with a count of texts, 0 when it ends with the
    /// trailer's offset
    counted: u32,
    /// DRAFT: its regions, in file order
    regions: Run(CodeRegion),
    /// DRAFT: the imports of its fixup table, in file order
    imports: Run(CodeImport),
    /// DRAFT: the trailer's texts, printable ASCII; role not known
    texts: Run(Text),
    /// DRAFT: `Form.lists`: the list at table_at, eight bytes an entry: an offset word into the
    /// region and two half-words (role not known). The entry whose offset word is 1 closes the list
    /// and is its last
    entries: BytesSpan,
    /// DRAFT: `Form.lists`: a half-word count of 64 KiB pages, then for each page a half-word count
    /// and that many half-word offsets in it; each offset is the place of an address word in the
    /// region whose value is an offset into the region
    pages: BytesSpan,
    /// DRAFT: `Form.image`: what follows the header
    rest: Undecoded,

    pub const meta: Meta(Code) = .{
        .table = .code,
        .role_unknown = &.{ .unknown_0, .unknown_12, .unknown_16, .unknown_24, .unknown_28, .trailer_unknown_4, .texts, .entries },
        .placed_fields = true,
    };

    /// DRAFT: How a code section is written.
    pub const Form = enum(u32) {
        /// DRAFT: only the header is read: rest holds what follows it
        image,
        /// DRAFT: regions, a fixup table and a trailer, laid out as `Code` says
        regions,
        /// DRAFT: one region, a list of entries, a list of pages and a trailer, laid out as `Code` says
        lists,
    };
};

/// DRAFT: One region of a code section: one of the regions of form `Code.Form.regions`, or the one region of
/// form `Code.Form.lists`, which lists no fixups.
pub const CodeRegion = extern struct {
    /// DRAFT: where it begins in the section
    offset: u32,
    /// DRAFT: machine code and data for the section's architecture
    bytes: Classed,
    /// DRAFT: the fixups the table lists after this region's offset. Each one's unknown_8 word, added to
    /// that offset, does not pass the fixup table
    fixups: Run(CodeFixup),

    pub const meta: Meta(CodeRegion) = .{
        .table = .code_region,
        .placed_fields = true,
    };
};

/// DRAFT: One import of a code section's fixup table: two framed half-words and the fixups listed after
/// them.
pub const CodeImport = extern struct {
    unknown_0: u16,
    unknown_2: u16,
    fixups: Run(CodeFixup),

    pub const meta: Meta(CodeImport) = .{
        .table = .code_import,
        .role_unknown = &.{ .unknown_0, .unknown_2 },
        .placed_fields = true,
    };
};

/// DRAFT: One fixup of an import or a region of a code section: a place in a region, and the words the table
/// gives it.
pub const CodeFixup = extern struct {
    /// DRAFT: the first half-word. In i386 sections, a fixup whose unknown_0 is 2 lies right after a byte
    /// 0xE8, the x86 call opcode
    unknown_0: u16,
    /// DRAFT: the region the place lies in: its place among the section's regions, counted from 0
    region: u16,
    /// DRAFT: where the place lies, from the start of that region
    offset: u32,
    /// DRAFT: the third word; `CodeRegion.fixups` bounds it
    unknown_8: u32,

    pub const meta: Meta(CodeFixup) = .{
        .table = .code_fixup,
        .role_unknown = &.{ .unknown_0, .unknown_8 },
        .placed_fields = true,
    };
};

/// DRAFT: A store of name and value tags. A tag is a name and variant pair that VI Server's Set Tag method
/// attaches to an object and Get Tag reads back. A tag set with Is Persistent? true is saved with the
/// VI: in VITS when it belongs to the VI, in BDTS or FPTS when it belongs to an object of the block
/// diagram or the front panel. Names are free strings chosen by whoever sets them, so no closed set
/// exists.
pub const TagStore = extern struct {
    section: Ref(Section),
    form: Form,
    value_framing: ValueFraming,
    /// DRAFT: `Form.diagram`: an oid and a tag count per object, two words each
    objects: Run(Word),
    entries: Run(TagEntry),
    /// DRAFT: what follows the last entry
    rest: Undecoded,

    pub const meta: Meta(TagStore) = .{
        .table = .tag_store,
        .placed_fields = true,
    };

    /// DRAFT: Which kind of tag store a tag store is.
    pub const Form = enum(u32) {
        /// DRAFT: entries: the VI's tags
        vi,
        /// DRAFT: the BDTS and FPTS sections. objects: an oid and a tag count per object. entries: their tags
        /// in turn
        diagram,
    };

    /// DRAFT: How a tag's value is framed. VI tag stores are observed to frame values bare in files saved by
    /// LabVIEW 8 through 14, with a length from LabVIEW 15, and with a length that counts itself in LabVIEW 7.
    pub const ValueFraming = enum(u32) {
        /// DRAFT: the flattened variant alone
        bare,
        /// DRAFT: a big-endian u32 length, then the flattened variant
        length,
        /// DRAFT: a big-endian u32 length that counts its own four bytes, then the value
        self_length,
    };
};

/// DRAFT: One name and value tag: a name and a flattened variant. A `TagStore` owns it through `TagStore.entries`.
pub const TagEntry = extern struct {
    name: TextSpan,
    /// DRAFT: the value, when the reader frames it; otherwise `schema.none`
    variant: Ref(Variant).Optional,
    /// DRAFT: the value, framed as its store says, when the reader does not frame it
    value: Undecoded,

    pub const meta: Meta(TagEntry) = .{
        .table = .tag_entry,
        .placed_fields = true,
    };
};

/// DRAFT: A flattened variant: the version word of the LabVIEW version that flattened it, its own types, the
/// value of its top-level type flattened by that type, and its attributes, each a u32-counted name and a
/// variant. The body of an "STR " section outside a VI library.
pub const Variant = extern struct {
    section: Ref(Section),
    version: VersionWord,
    /// DRAFT: its types and top-level list: a pool of grammar `TypePool.Grammar.variant`
    pool: Ref(TypePool),
    /// DRAFT: an attribute's name; empty for a variant that is not an attribute
    name: TextSpan,
    /// DRAFT: the value of the one top-level type, flattened by it; empty when the list is empty
    data: BytesSpan,
    /// DRAFT: when the top-level type's code is 0x30, a string, and one of its bytes is below 0x20 other
    /// than tab, line feed and carriage return: the string's bytes after its length word, which
    /// `data` then holds alone, unless an icon edit frames them; empty otherwise
    classed: Classed,
    /// DRAFT: the icon edit that frames the string's bytes after its length word, for a value of the tag
    /// NI_IconEditor that the reader frames; otherwise `schema.none`
    icon_edit: Ref(IconEdit).Optional,
    /// DRAFT: its attributes, none of which has attributes of its own
    attributes: Run(Variant),

    pub const meta: Meta(Variant) = .{
        .table = .variant,
        .placed_fields = true,
    };
};

/// DRAFT: The icon editor's document, as a VI keeps it in its tag NI_IconEditor: the bytes of a string variant
/// after its length word, in the one form the reader frames.
///
/// File layout: the version text, a carriage return and a zero byte, then a flattened object of one
/// class level:
///   1. the u32 1, the count of levels;
///   2. the qualified name of its class: a byte that counts the bytes after it to the end of the name,
///      each part as a Pascal string, and a zero byte; then zero bytes up to a multiple of four from the
///      count;
///   3. the class version as four u16;
///   4. the u32 length of the object's data;
///   5. that data: data_unknown_0 and data_unknown_2 as u16; a path (the characters "PTH0", the u32 length
///      of what follows, the u16 path type, a u16 count and the components as Pascal strings); the
///      composite picture, u32-counted; a u32 count of layers and the layers, each a flattened object of
///      the same shape whose data `IconLayer` describes; four u32-counted texts; four u32 words; the
///      font name, u32-counted; five bytes.
pub const IconEdit = extern struct {
    /// DRAFT: the version, in ASCII, before the carriage return
    version: TextSpan,
    /// DRAFT: the parts of the qualified name of its class
    class_name_parts: Run(Text),
    class_major: u16,
    class_minor: u16,
    class_fix: u16,
    class_build: u16,
    data_unknown_0: u16,
    data_unknown_2: u16,
    path_type: u32,
    path_components: Run(Text),
    /// DRAFT: the picture after the path, as picture drawing instructions
    composite: Classed,
    /// DRAFT: its layers, in file order
    layers: Run(IconLayer),
    /// DRAFT: the four texts after the layers; role not known
    texts: Run(Text),
    /// DRAFT: the four words after the texts; role not known
    words: Run(Word),
    font: TextSpan,
    /// DRAFT: the five bytes after the font name, one per row; role not known
    end_bytes: Run(Word),

    pub const meta: Meta(IconEdit) = .{
        .table = .icon_edit,
        .role_unknown = &.{ .data_unknown_0, .data_unknown_2, .texts, .words, .end_bytes },
    };
};

/// DRAFT: One layer of an icon edit.
///
/// File layout: the layer's data is unknown_0 and unknown_4 as i32, its picture, u32-counted, its name,
/// u32-counted, then end_unknown_0, end_unknown_1 and end_unknown_2 as u16. A picture of form
/// `PictureForm.pixmap` or `PictureForm.masked` is one drawing instruction: the u16 opcode,
/// the u32 length of what follows, the u32 length of the pixels, rect_top, rect_left, rect_bottom and
/// rect_right as i16, depth as u16, picture_unknown_20 and picture_unknown_24 as u32, picture_unknown_28
/// as u16, the pixels and, for opcode 0x28, the mask.
pub const IconLayer = extern struct {
    /// DRAFT: the parts of the qualified name of its class
    class_name_parts: Run(Text),
    class_major: u16,
    class_minor: u16,
    class_fix: u16,
    class_build: u16,
    unknown_0: i32,
    unknown_4: i32,
    name: TextSpan,
    end_unknown_0: u8,
    end_unknown_1: u8,
    end_unknown_2: u16,
    picture_form: PictureForm,
    /// DRAFT: the top of the rectangle the pixels fill
    rect_top: i16,
    /// DRAFT: the left of the rectangle the pixels fill
    rect_left: i16,
    /// DRAFT: the bottom of the rectangle the pixels fill
    rect_bottom: i16,
    /// DRAFT: the right of the rectangle the pixels fill
    rect_right: i16,
    /// DRAFT: bits per pixel
    depth: u16,
    picture_unknown_28: u16,
    picture_unknown_20: u32,
    picture_unknown_24: u32,
    /// DRAFT: the pixels, whose row layout is not established
    pixels: Classed,
    /// DRAFT: `PictureForm.masked`: what follows the pixels
    mask: Classed,
    /// DRAFT: `PictureForm.other`: the whole picture
    picture: Classed,

    pub const meta: Meta(IconLayer) = .{
        .table = .icon_layer,
        .role_unknown = &.{ .unknown_0, .unknown_4, .end_unknown_0, .end_unknown_1, .end_unknown_2, .picture_unknown_28, .picture_unknown_20, .picture_unknown_24 },
        .placed_fields = true,
    };

    /// DRAFT: How an icon layer's picture is read.
    pub const PictureForm = enum(u32) {
        /// DRAFT: picture: the whole picture, not read
        other,
        /// DRAFT: one drawing instruction of opcode 0x1d: the pixel head and the pixels
        pixmap,
        /// DRAFT: one drawing instruction of opcode 0x28: the pixel head, the pixels and a mask
        masked,
    };
};

/// DRAFT: Print settings. Integers and floats in the file are little-endian, except unknown_40 and unknown_44.
/// The printable area in points over 72, plus the margins, is the paper's size in inches.
/// The body of a "PRT " section.
///
/// File layout: 28 zero bytes follow unknown_44, and 8 follow unknown_116.
pub const Print = extern struct {
    section: Ref(Section),
    zero_0: u32,
    /// DRAFT: a word: 1 or 0x01000000
    unknown_4: u32,
    zero_16: u32,
    zero_24: u32,
    /// DRAFT: how many pixels make a point
    pixels_per_point: f32,
    /// DRAFT: the top margin in inches
    margin_top: f32,
    /// DRAFT: the left margin in inches
    margin_left: f32,
    /// DRAFT: the bottom margin in inches
    margin_bottom: f32,
    /// DRAFT: the right margin in inches
    margin_right: f32,
    /// DRAFT: a float: one half
    unknown_116: f32,
    printable_height_pixels: u16,
    printable_width_pixels: u16,
    printable_height_points: u16,
    printable_width_points: u16,
    printable_height_points_again: u16,
    printable_width_points_again: u16,
    unknown_8: u32,
    unknown_12: u32,
    unknown_36: u32,
    unknown_40: u32,
    unknown_44: u32,
    unknown_76: u32,
    unknown_80: u32,
    unknown_84: u32,
    unknown_88: u32,
    unknown_108: u32,
    /// DRAFT: the big-endian u32 words after the record
    extra_words: Run(Word),

    pub const meta: Meta(Print) = .{
        .table = .print,
        .role_unknown = &.{ .zero_0, .unknown_4, .zero_16, .zero_24, .unknown_116, .unknown_8, .unknown_12, .unknown_36, .unknown_40, .unknown_44, .unknown_76, .unknown_80, .unknown_84, .unknown_88, .unknown_108 },
        .placed_fields = true,
    };
};

/// DRAFT: A Windows enhanced metafile. Integers in the file are little-endian. The body of a WEMF section.
pub const Metafile = extern struct {
    section: Ref(Section),
    /// DRAFT: the left of the bounds, in device units
    bounds_left: i32,
    /// DRAFT: the top of the bounds, in device units
    bounds_top: i32,
    /// DRAFT: the right of the bounds, in device units
    bounds_right: i32,
    /// DRAFT: the bottom of the bounds, in device units
    bounds_bottom: i32,
    /// DRAFT: the left of the frame, in hundredths of a millimeter
    frame_left: i32,
    /// DRAFT: the top of the frame, in hundredths of a millimeter
    frame_top: i32,
    /// DRAFT: the right of the frame, in hundredths of a millimeter
    frame_right: i32,
    /// DRAFT: the bottom of the frame, in hundredths of a millimeter
    frame_bottom: i32,
    version: u32,
    /// DRAFT: the size the header states
    file_bytes: u32,
    header_record_count: u32,
    handle_count: u16,
    reserved: Reserved(u16),
    description_length: u32,
    description_offset: u32,
    palette_entries: u32,
    device_width: u32,
    device_height: u32,
    device_width_mm: u32,
    device_height_mm: u32,
    header_rest: Undecoded,
    /// DRAFT: its records, the end record last
    records: Run(MetafileRecord),
    /// DRAFT: what follows the end record
    rest: Undecoded,

    pub const meta: Meta(Metafile) = .{
        .table = .metafile,
        .placed_fields = true,
    };
};

/// DRAFT: One record of a metafile after its header. Records of the types below are read into words and
/// classed spans, when their sizes agree; other records keep their parameters in rest.
///
/// File layout, by record type of the open specification [MS-EMF]; every word is little-endian:
///   - 76 (EMR_BITBLT) and 81 (EMR_STRETCHDIBITS), when their offsets place the bitmap right after their
///     fixed fields: those fields (23 or 18 words, in the specification's order), the bitmap's header and
///     color table (bitmap_info), and its pixels (bits).
///   - 70 (EMR_COMMENT), whose data is a public comment holding a Windows metafile (identifier GDIC,
///     comment type 0x80000001): seven words (the data size, the identifier, the comment type, three words
///     not interpreted and the metafile's size), the metafile (windows_metafile), and the bytes that pad the
///     record (rest).
///   - 9, 10 and 11 (EMR_SETWINDOWEXTEX, EMR_SETWINDOWORGEX, EMR_SETVIEWPORTEXTEX): two words.
///   - 17 to 20, 24, 25, 37 and 48 (EMR_SETMAPMODE, EMR_SETBKMODE, EMR_SETPOLYFILLMODE, EMR_SETROP2,
///     EMR_SETTEXTCOLOR, EMR_SETBKCOLOR, EMR_SELECTOBJECT, EMR_SELECTPALETTE): one word.
///   - 38 (EMR_CREATEPEN): five words.
///   - 49 (EMR_CREATEPALETTE): a handle, the palette's version 0x300 and entry count as the low and high
///     halves of one word, and each entry.
///   - 14 (EMR_EOF): the entry count, the offset 16, each palette entry and the record's size.
///   - 75 (EMR_EXTSELECTCLIPRGN): the region's size, the mode and the region, a 32-byte header and its
///     rectangles.
pub const MetafileRecord = extern struct {
    type: u32,
    /// DRAFT: the part of the record's parameters that is not read
    rest: Undecoded,
    /// DRAFT: the fixed fields of a bitmap record or a public comment record, or all of a record read as
    /// words
    words: Run(Word),
    /// DRAFT: a bitmap record's DIB header and color table, which its words place; empty when it has none
    bitmap_info: Classed,
    /// DRAFT: a bitmap record's DIB pixels, which its words place; empty when it has none
    bits: Classed,
    /// DRAFT: the Windows metafile that a public comment record's words place; empty when it has none
    windows_metafile: Classed,

    pub const meta: Meta(MetafileRecord) = .{
        .table = .metafile_record,
        .placed_fields = true,
    };
};

/// DRAFT: A text record (a TRec section): one piece of text on the panel or diagram of a file saved before
/// LabVIEW 8.6, which a label names by the section's id (attribute 0x12d): the text's bounds, a
/// background color and the text itself.
pub const TextRecord = extern struct {
    section: Ref(Section),
    unknown_8: u32,
    /// DRAFT: the background color as 0x00RRGGBB, 0x01000000 meaning transparent
    background: u32,
    zero_36: u32,
    rect_top: i16,
    rect_left: i16,
    rect_bottom: i16,
    rect_right: i16,
    unknown_0: u32,
    unknown_4: u32,
    unknown_20: u32,
    unknown_24: u32,
    unknown_28: u32,
    unknown_32: u32,
    unknown_44: u32,
    unknown_48: u32,
    unknown_52: u32,
    unknown_56: u32,
    unknown_60: u32,
    unknown_64: u32,
    unknown_68: u32,
    /// DRAFT: its runs, each a u32 length and the text
    runs: Run(Text),

    pub const meta: Meta(TextRecord) = .{
        .table = .text_record,
        .role_unknown = &.{ .unknown_8, .zero_36, .unknown_0, .unknown_4, .unknown_20, .unknown_24, .unknown_28, .unknown_32, .unknown_44, .unknown_48, .unknown_52, .unknown_56, .unknown_60, .unknown_64, .unknown_68 },
        .placed_fields = true,
    };
};

/// DRAFT: A heap in the c encoding: a BDHc or FPHc section. Its records are read by the rules of `Record`,
/// except that an object or reference holds no oid (`Record.Flags.bare_oid`, `Record.Flags.void_oid`).
///
/// File layout: a big-endian u32 that counts the bytes after it, the stream of records, a table of
/// big-endian u16 values, and a big-endian u32 that gives the table's length in bytes.
pub const CHeap = extern struct {
    section: Ref(Section),
    /// DRAFT: the records of the stream
    records: Run(Record),
    /// DRAFT: what follows the last record of the stream the reader could frame
    rest: Undecoded,
    /// DRAFT: the values of the table, in order
    values: Run(Word),

    pub const meta: Meta(CHeap) = .{
        .table = .c_heap,
        .placed_fields = true,
    };
};

/// DRAFT: A LabVIEW library's directory, an ADir section.
///
/// File layout: big-endian u32 words, the second the characters adir, then a big-endian u32 count and
/// that many entries.
pub const Directory = extern struct {
    section: Ref(Section),
    unknown_0: u32,
    /// DRAFT: the word after adir: the directory's format
    version: u32,
    unknown_12: u32,
    unknown_16: u32,
    entries: Run(DirectoryEntry),

    pub const meta: Meta(Directory) = .{
        .table = .directory,
        .role_unknown = &.{ .unknown_0, .unknown_12, .unknown_16 },
        .placed_fields = true,
    };
};

/// DRAFT: One entry of a directory: one member of the LabVIEW library.
///
/// File layout: eight big-endian u32 words and a Pascal string, then zero bytes up to a multiple of four
/// bytes from the start of the section.
pub const DirectoryEntry = extern struct {
    /// DRAFT: the id of the UCRF section that holds the member; the member is the row of
    /// `lw.Table.section` whose key is the tag UCRF (0x55435246) and this id
    id: u32,
    /// DRAFT: the member's kind, as `File.kind` gives it for a member that is a file
    kind: Fourcc,
    /// DRAFT: the member's `SaveRecord.version`, where the member has one
    version: VersionWord,
    unknown_12: u32,
    unknown_16: u32,
    unknown_20: u32,
    unknown_24: u32,
    unknown_28: u32,
    /// DRAFT: the member's name, as its UCRF section is named
    name: TextSpan,

    pub const meta: Meta(DirectoryEntry) = .{
        .table = .directory_entry,
        .role_unknown = &.{ .unknown_12, .unknown_16, .unknown_20, .unknown_24, .unknown_28 },
        .placed_fields = true,
    };
};
