//! KEEP: Static data for the RSRC format
//!
//! `.vi`'s originate from the original Macintosh [resource fork format](https://en.wikipedia.org/wiki/Resource_fork).
//! As such there is quite a bit of overlap in concepts and block types. Descriptions
//! and information pertaining to the [Resource Container](https://labviewwiki.org/wiki/Resource_Container)
//! format are accessible here.
//!
//! This represents the "best-guess" mappings for the format's various tags,
//! classes, attributes, type codes, primitive blocks, etc. It is the result of
//! parsing tens of thousands of files, however even with such a breadth many features
//! or types are missing.

const lw = @import("labwright_rsrc.zig");
const std = @import("std");

const class_file = @import("catalog/classes.zig");
const codes = @import("catalog/codes.zig");
const fields = @import("fields.zig");
const primitive_file = @import("catalog/primitives.zig");

/// KEEP: Well-known resource tags (4 letter strings) and descriptions
pub const tags: []const Tag = &codes.tags;
/// KEEP: Class codes and descriptions used in the block diagrams / front panels
pub const classes: []const Class = &class_file.classes;
pub const attributes: []const Attribute = &class_file.attributes;
pub const type_codes: []const TypeCode = &codes.type_codes;
pub const refnum_kinds: []const RefnumKind = &codes.refnum_kinds;
pub const measure_flavors: []const MeasureFlavor = &codes.measure_flavors;
/// KEEP: Built-in "primitive" functions. This lists IDs and the names they map to (from the LabVIEW manual)
pub const primitives: []const Primitive = &primitive_file.primitives;
/// KEEP: Connection points on the primitive
pub const primitive_terminals: []const PrimitiveTerminal = &primitive_file.terminals;

/// DRAFT: The lists of the catalog, each named as its slice is. The `key_fields` of a list's row struct are the
/// fields that together name one of its rows, part 1 first; none where no key names a row.
pub const List = enum {
    tags,
    classes,
    attributes,
    type_codes,
    refnum_kinds,
    measure_flavors,
    primitives,
    primitive_terminals,
};

comptime {
    var slices = 0;
    for (@typeInfo(@This()).@"struct".decl_names) |name| {
        const T = @TypeOf(@field(@This(), name));
        if (@typeInfo(T) != .pointer or @typeInfo(T).pointer.size != .slice) continue;
        if (!@hasField(List, name)) @compileError("the list " ++ name ++ " is not a member of List");
        slices += 1;
    }
    if (slices != @typeInfo(List).@"enum".field_names.len) @compileError("a member of List names no list");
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
pub const Tag = struct {
    /// DRAFT: the section tag; the key
    tag: lw.Fourcc,
    /// DRAFT: the table that usually holds the head row of a section with this tag; `lw.Stored.Section.body_table`
    /// says which table does
    body_table: lw.Table,
    name: []const u8,
    /// DRAFT: what its sections hold
    doc: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(Tag) = &.{.tag};
};

/// DRAFT: What the reader knows of one object class of one heap.
pub const Class = struct {
    /// DRAFT: the class code; with `heap`, the key
    code: Code,
    heap: lw.Stored.Heap.Kind,
    /// DRAFT: the part its objects play in the tree
    role: Role,
    standing: Standing,
    /// DRAFT: the name as a person reads it: "case structure"
    name: []const u8,
    /// DRAFT: the name as a program uses it, lower case with underscores, unique within the heap and
    /// unchanged between versions of the reader: "case_structure"
    key: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(Class) = &.{ .code, .heap };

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

    /// DRAFT: A class code. With its heap, it is the key of a row of the catalog's classes.
    pub const Code = fields.Key(.classes, u16);
};

/// DRAFT: What the reader knows of one record id, in the id space of the record's shape and flags.
pub const Attribute = struct {
    /// DRAFT: the record id; with `id_space`, the key
    id: u16,
    id_space: IdSpace,
    value_kind: ValueKind,
    standing: Standing,
    name: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(Attribute) = &.{ .id, .id_space };

    /// DRAFT: Which records share one space of ids: the space of a record's shape and flags.
    pub const IdSpace = enum(u16) {
        /// DRAFT: `lw.Stored.Record.Shape.number`, and `lw.Stored.Record.Shape.bytes` without `lw.Stored.Record.Flags.opcode`
        attribute,
        /// DRAFT: `lw.Stored.Record.Shape.bytes` with `lw.Stored.Record.Flags.opcode`
        opcode,
        /// DRAFT: `lw.Stored.Record.Shape.reference`
        reference,
        /// DRAFT: `lw.Stored.Record.Shape.list`
        list,
        /// DRAFT: `lw.Stored.Record.Shape.token`
        token,
    };

    /// DRAFT: How a record's value is read. The reader reads nothing of the bytes of an `lw.Stored.Record.Shape.bytes` record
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
pub const TypeCode = struct {
    /// DRAFT: the type code; the key
    code: Key,
    /// DRAFT: the bytes of one flattened value of the code, big-endian; 0 where the code fixes none
    width: u8,
    numeric_kind: NumericKind,
    family: Family,
    name: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(TypeCode) = &.{.code};

    /// DRAFT: A type code: the key of a row of the catalog's type codes.
    pub const Key = fields.Key(.type_codes, u8);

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
pub const RefnumKind = struct {
    /// DRAFT: the code; the key
    code: u32,
    name: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(RefnumKind) = &.{.code};
};

/// DRAFT: What the reader knows of each flavor of measurement type.
pub const MeasureFlavor = struct {
    /// DRAFT: the code; the key
    code: u32,
    name: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(MeasureFlavor) = &.{.code};
};

/// DRAFT: What the reader knows of one built-in function.
pub const Primitive = struct {
    /// DRAFT: the primResID attribute; the key
    id: u32,
    name: []const u8,
    name_basis: NameBasis,

    pub const key_fields: []const std.meta.FieldEnum(Primitive) = &.{.id};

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
pub const PrimitiveTerminal = struct {
    /// DRAFT: a key of `primitives`; or, when by_class is true, the class code of a diagram node
    id: u32,
    /// DRAFT: the `lw.Derived.Terminal.index` of the terminal, counted from 0
    terminal_index: u16,
    /// DRAFT: true when id is a class code
    by_class: bool,
    /// DRAFT: of the icon
    width: i16,
    /// DRAFT: of the icon
    height: i16,
    /// DRAFT: from the icon's left; `not_measured` when it was not measured
    offset_x: i16,
    /// DRAFT: from the icon's top; `not_measured` when it was not measured
    offset_y: i16,

    pub const key_fields: []const std.meta.FieldEnum(PrimitiveTerminal) = &.{};

    /// DRAFT: An offset of a `PrimitiveTerminal` that was not measured.
    pub const not_measured: i16 = std.math.minInt(i16);
};
