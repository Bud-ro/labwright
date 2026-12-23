//! DRAFT: The catalog: what the reader knows of the format without a file, with the functions that read it.

const declarations = @import("declarations.zig");
const keys = @import("keys.zig");
const lw = @import("labwright_rsrc.zig");
const pool_file = @import("catalog/pool.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Table = lw.Table;
const Meta = schema.Meta;
const select = schema.select;
const Bool = lw.fields.Bool;
const Reserved = lw.fields.Reserved;
const Point = lw.fields.Point;
const Span = lw.fields.Span;
const Size = lw.fields.Size;
const Fourcc = lw.fields.Fourcc;

/// DRAFT: The rows of the catalog table whose row struct is `R`, valid for the life of the process.
pub fn rows(R: type) []const R {
    const t: Table = comptime R.meta.table;
    comptime if (R.meta.layer != .catalog) @compileError(@typeName(R) ++ " is not a catalog row: read it with Doc.rows");
    return pool_file.erasedRows(t).as(t);
}

/// DRAFT: The rows of catalog table `t` as bytes.
pub fn rowBytes(t: Table) []align(Table.row_align) const u8 {
    return pool_file.erasedRows(t).asBytes(t);
}

/// DRAFT: The catalog pool, which the spans of catalog rows point into.
pub fn pool() []const u8 {
    return &pool_file.bytes;
}

/// DRAFT: The bytes of a span of a catalog row, which are UTF-8.
pub fn text(span: Span.Catalog) []const u8 {
    return pool()[span.at..][0..span.len];
}

/// DRAFT: The row of the catalog table whose row struct is `R` whose key is `key`, or null.
pub fn find(R: type, key: schema.KeyOf(R)) ?R {
    const t: Table = comptime R.meta.table;
    const r = keys.find(t, pool_file.erasedRows(t), declarations.packKey(R, key)) orelse return null;
    return rows(R)[r];
}

/// DRAFT: How sure the reader is of a name it gives.
pub const Standing = enum(u16) {
    /// DRAFT: the reader gives no name
    unnamed,
    /// DRAFT: the name says only what part the thing plays, with its code: "Node (0x0189)"
    shape_only,
    /// DRAFT: the name is a reading that is not established
    inferred,
    /// DRAFT: the name is established
    confirmed,
};

/// DRAFT: What the reader knows of one section tag.
pub const Tag = extern struct {
    /// DRAFT: the section tag; the key
    tag: Fourcc,
    /// DRAFT: the table that usually holds the head row of a section with this tag; `lw.Section.body_table`
    /// says which table does
    body_table: Table,
    reserved: Reserved(u16),
    name: Span.Catalog,
    /// DRAFT: what its sections hold
    doc: Span.Catalog,

    pub const meta: Meta(Tag) = .{
        .table = .tag,
        .layer = .catalog,
        .key = &.{.tag},
    };
};

/// DRAFT: What the reader knows of one object class of one heap.
pub const Class = extern struct {
    /// DRAFT: the class code; with `heap` above it, (heap << 16) | code is the key
    code: Code,
    heap: lw.Heap.Kind,
    /// DRAFT: the part its objects play in the tree
    role: Role,
    standing: Standing,
    reserved: Reserved(u16),
    /// DRAFT: the name as a person reads it: "case structure"
    name: Span.Catalog,
    /// DRAFT: the name as a program uses it, lower case with underscores, unique within the heap and
    /// unchanged between versions of the reader: "case_structure"
    key: Span.Catalog,

    pub const meta: Meta(Class) = .{
        .table = .class,
        .layer = .catalog,
        .key = &.{ .code, .heap },
    };

    /// DRAFT: What part an object class plays in the tree.
    pub const Role = enum(u8) {
        unknown,
        /// DRAFT: the root of a diagram or panel
        root,
        /// DRAFT: a structure: a loop, a case structure, a sequence
        structure,
        /// DRAFT: a frame of a structure, or the top frame of a diagram
        frame,
        node,
        terminal,
        terminal_cluster,
        /// DRAFT: a wire or a part of one
        wire,
        decoration,
        pane,
        container,
        /// DRAFT: a control or indicator
        control,
        part,
    };

    /// DRAFT: A class code. With its heap, it is the key of a row of `Table.class`.
    pub const Code = lw.fields.Key(Class, u16);
};

/// DRAFT: What the reader knows of one record id, in the id space of the record's shape and flags.
pub const Attribute = extern struct {
    /// DRAFT: the record id; with `id_space` above it, (space << 16) | id is the key
    id: u16,
    id_space: IdSpace,
    value_kind: ValueKind,
    standing: Standing,
    name: Span.Catalog,

    pub const meta: Meta(Attribute) = .{
        .table = .attribute,
        .layer = .catalog,
        .key = &.{ .id, .id_space },
    };

    /// DRAFT: Which records share one space of ids: the space of a record's shape and flags.
    pub const IdSpace = enum(u16) {
        /// DRAFT: `lw.Record.Shape.number`, and `lw.Record.Shape.bytes` without `lw.Record.Flags.opcode`
        attribute,
        /// DRAFT: `lw.Record.Shape.bytes` with `lw.Record.Flags.opcode`
        opcode,
        /// DRAFT: `lw.Record.Shape.reference`
        reference,
        /// DRAFT: `lw.Record.Shape.list`
        list,
        /// DRAFT: `lw.Record.Shape.token`
        token,
    };

    /// DRAFT: How a record's value is read. The reader reads nothing of the bytes of an `lw.Record.Shape.bytes` record
    /// whose attribute is of kind `ValueKind.unknown` or `ValueKind.number`.
    pub const ValueKind = enum(u16) {
        unknown,
        number,
        flag,
        color,
        @"enum",
        ordinal,
        coordinate,
        size,
        point,
        /// DRAFT: up to four characters packed in a number, the first in the highest byte
        packed_text,
        rect,
        f64,
        oid,
        text,
        string_table,
        path,
        flattened,
        /// DRAFT: a number, or bytes: the compressed table of a wire's segments, which the wire derivation
        /// reads
        wire_table,
    };
};

/// DRAFT: What the reader knows of one type code.
pub const TypeCode = extern struct {
    /// DRAFT: the type code; the key
    code: Key,
    /// DRAFT: the bytes of one flattened value of the code, big-endian; 0 where the code fixes none
    width: u8,
    numeric_kind: NumericKind,
    family: Family,
    name: Span.Catalog,

    pub const meta: Meta(TypeCode) = .{
        .table = .type_code,
        .layer = .catalog,
        .key = &.{.code},
    };

    /// DRAFT: A type code: the key of a row of `Table.type_code`.
    pub const Key = lw.fields.Key(TypeCode, u8);

    /// DRAFT: What kind of data a type code stands for, as a viewer or a code generator sorts types.
    pub const Family = enum(u8) {
        other,
        /// DRAFT: no data
        void,
        /// DRAFT: signed and unsigned integers of every width
        integer,
        /// DRAFT: real floating-point numbers of every width
        float,
        complex,
        fixed_point,
        /// DRAFT: an integer with named values
        @"enum",
        boolean,
        string,
        path,
        picture,
        timestamp,
        array,
        cluster,
        variant,
        /// DRAFT: waveforms and digital data
        waveform,
        refnum,
        /// DRAFT: an object of a LabVIEW class
        class,
        /// DRAFT: a connector pane
        function,
        typedef,
        /// DRAFT: names of channels, tasks, resources and the like
        tag,
    };

    /// DRAFT: What kind of number a type code's values are.
    pub const NumericKind = enum(u8) {
        /// DRAFT: not a number: a boolean, or a code whose values have no fixed width
        none,
        /// DRAFT: a two's-complement integer
        signed,
        /// DRAFT: an unsigned integer, the value of an enum among them
        unsigned,
        /// DRAFT: a binary floating-point number; of 16 bytes, extended precision
        float,
        /// DRAFT: two floating-point numbers of half the width each, the real part and then the imaginary part
        complex,
    };
};

/// DRAFT: What the reader knows of each kind of refnum type.
pub const RefnumKind = extern struct {
    /// DRAFT: the code; the key
    code: u32,
    name: Span.Catalog,

    pub const meta: Meta(RefnumKind) = .{
        .table = .refnum_kind,
        .layer = .catalog,
        .key = &.{.code},
    };
};

/// DRAFT: What the reader knows of each flavor of measurement type.
pub const MeasureFlavor = extern struct {
    /// DRAFT: the code; the key
    code: u32,
    name: Span.Catalog,

    pub const meta: Meta(MeasureFlavor) = .{
        .table = .measure_flavor,
        .layer = .catalog,
        .key = &.{.code},
    };
};

/// DRAFT: What the reader knows of one built-in function.
pub const Primitive = extern struct {
    /// DRAFT: the primResID attribute; the key
    id: u32,
    name: Span.Catalog,
    name_basis: NameBasis,

    pub const meta: Meta(Primitive) = .{
        .table = .primitive,
        .layer = .catalog,
        .key = &.{.id},
    };

    /// DRAFT: How the name of a built-in function is known.
    pub const NameBasis = enum(u32) {
        /// DRAFT: the id has no name
        none,
        /// DRAFT: a label that files give nodes with the id
        corpus_label,
        /// DRAFT: the position of the id among neighboring ids whose names are known
        adjacency,
        /// DRAFT: the icon drawn for the id, matched by eye to a documented function
        review,
        /// DRAFT: the names that files give the id's terminals, matched to the terminal list of one documented
        /// function
        terminal_names,
    };
};

/// DRAFT: Where a wire meets a terminal of a node drawn at one size. These rows are not read from any file:
/// they are measurements the reader carries. The rows ascend by id, then by_class, terminal_index, width
/// and height, so the rows of one id are found by bisection.
pub const PrimitiveTerminal = extern struct {
    /// DRAFT: a key of `Table.primitive`; or, when by_class is 1, the class code of a diagram node
    id: u32,
    /// DRAFT: the `lw.Terminal.index` of the terminal, counted from 0
    terminal_index: u16,
    /// DRAFT: 1 when id is a class code
    by_class: Bool(u16),
    /// DRAFT: of the icon
    size: Size(i16),
    /// DRAFT: from the icon's left top; `not_measured` on an axis that was not measured
    offset: Point(i16),

    pub const meta: Meta(PrimitiveTerminal) = .{
        .table = .primitive_terminal,
        .layer = .catalog,
        .sorted = &.{.id},
        .select = &.{
            select(PrimitiveTerminal, .id, .by_class, &.{ .{ .when = false, .is = .{ .code = .primitive } }, .{ .when = true, .is = .int } }, .nothing),
        },
    };

    /// DRAFT: An axis of `PrimitiveTerminal.offset` that was not measured.
    pub const not_measured: i16 = std.math.minInt(i16);
};
