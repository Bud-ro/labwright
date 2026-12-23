//! DRAFT: The heaps of a file: their records and items.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const Ref = lw.fields.Ref;
const Run = lw.fields.Run;
const Meta = schema.Meta;
const select = schema.select;
const Undecoded = lw.fields.Span.Undecoded;

/// DRAFT: One heap: the records of a block diagram or a front panel.
pub const Heap = extern struct {
    section: Ref(.section),
    /// DRAFT: its records, in file order
    records: Run(.record),
    /// DRAFT: what follows the last record the reader could frame
    rest: Undecoded,

    pub const meta: Meta(Heap) = .{
        .table = .heap,
        .layer = .stored,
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

/// DRAFT: A heap in the c encoding: a BDHc or FPHc section. Its records are read by the rules of `Record`,
/// except that an object or reference holds no oid (`Record.Flags.bare_oid`, `Record.Flags.void_oid`).
///
/// File layout: a big-endian u32 that counts the bytes after it, the stream of records, a table of
/// big-endian u16 values, and a big-endian u32 that gives the table's length in bytes.
// zlinter-disable-next-line no_redundant_name - CHeap is the name the format gives a heap in the c encoding, not heaps.C
pub const CHeap = extern struct {
    section: Ref(.section),
    /// DRAFT: the records of the stream
    records: Run(.record),
    /// DRAFT: what follows the last record of the stream the reader could frame
    rest: Undecoded,
    /// DRAFT: the values of the table, in order
    values: Run(.word),

    pub const meta: Meta(CHeap) = .{
        .table = .c_heap,
        .layer = .stored,
        .placed_fields = true,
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
    /// DRAFT: its id: 10 bits, the page in bits 8 and 9. The row of `lw.Table.attribute` that documents it has
    /// the key (space << 16) | id, where space is the `lw.catalog.Attribute.IdSpace` of the record's shape and flags, as
    /// the description's selector of this field gives it; a `Shape.object` record's id is
    /// documented in none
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
        .layer = .stored,
        .placed_fields = true,
        .select = &.{
            select(Record, .id, .shape, &.{
                .{ .when = .object, .is = .int },
                .{ .when = .bytes, .also = schema.also(Record, .flags, .{ .opcode = true }), .is = .{ .code_in = .{ .table = .attribute, .next = @backingInt(lw.catalog.Attribute.IdSpace.opcode) } } },
                .{ .when = .bytes, .is = .{ .code_in = .{ .table = .attribute, .next = @backingInt(lw.catalog.Attribute.IdSpace.attribute) } } },
                .{ .when = .number, .is = .{ .code_in = .{ .table = .attribute, .next = @backingInt(lw.catalog.Attribute.IdSpace.attribute) } } },
                .{ .when = .reference, .is = .{ .code_in = .{ .table = .attribute, .next = @backingInt(lw.catalog.Attribute.IdSpace.reference) } } },
                .{ .when = .list, .is = .{ .code_in = .{ .table = .attribute, .next = @backingInt(lw.catalog.Attribute.IdSpace.list) } } },
                .{ .when = .token, .is = .{ .code_in = .{ .table = .attribute, .next = @backingInt(lw.catalog.Attribute.IdSpace.token) } } },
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
        .layer = .stored,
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
