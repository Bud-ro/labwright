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

// TODO: Can we drop key_fields?? Seems like a codegen quirk. I'd prefer to move more things out of the code
// and into mappings or special cases in the codegen stuff if it's just extraneous info.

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

// TODO: What is the point of this? It relates to `Key` but that is also dubious.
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

// TODO: The library's 1.0.0 release should delete this and all references to it.
// We should be pretty sure of everything!
/// KEEP: How certain the name of something is.
pub const Standing = enum(u16) {
    unnamed,
    shape_only,
    inferred,
    confirmed,
};

pub const Tag = struct {
    tag: lw.Fourcc,
    /// DRAFT: Table that (usually) corresponds to the tag, see `lw.Stored.Section.body_table`
    body_table: lw.Table,
    name: []const u8,
    doc: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(Tag) = &.{.tag};
};

pub const Class = struct {
    // TODO: The model of this is really weird, I don't get what `Key` is doing for us
    /// DRAFT: the class code; with `heap`, the key
    code: Code,
    heap: lw.Stored.Heap.Kind,
    /// DRAFT: the part its objects play in the tree
    role: Role,
    standing: Standing,
    name: []const u8,
    // TODO: Why do we need this? Isn't the numeric code sufficient?
    /// DRAFT: the name as a program uses it, lower case with underscores, unique within the heap and
    /// unchanged between versions of the reader: "case_structure"
    key: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(Class) = &.{ .code, .heap };

    pub const Role = enum(u8) {
        unknown,
        /// KEEP: The root element for the block diagram or front panel
        root,
        /// KEEP: A structure. e.g. Loop, case structure, sequence
        structure,
        /// KEEP: Frame of a structure or the top frame of a diagram
        frame,
        node,
        terminal,
        terminal_cluster,
        wire,
        decoration,
        pane,
        container,
        control,
        part,
    };

    pub const Code = fields.Key(.classes, u16);
};

pub const Attribute = struct {
    id: u16,
    id_space: IdSpace,
    value_kind: ValueKind,
    standing: Standing,
    name: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(Attribute) = &.{ .id, .id_space };

    /// DRAFT: Which records share one space of ids: the space of a record's shape and flags.
    pub const IdSpace = enum(u16) {
        // TODO: It's weird that you can have an "attribute" Attribute.
        // Feels like we need different naming or maybe separate enums. For
        // consumers of the library it'd be totally fine to have another 4-5 arrays.
        attribute,
        opcode,
        reference,
        list,
        token,
    };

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
        // TODO: Isn't our vocab for this just called "fourcc"?
        /// DRAFT: up to four characters packed in a number, the first in the highest byte
        packed_text,
        rect,
        f64,
        oid,
        text,
        string_table,
        path,
        flattened,
        wire_table,
    };
};

pub const TypeCode = struct {
    code: Key,
    /// KEEP: Width. 0 when the length is not fixed.
    width: u8,
    numeric_kind: NumericKind,
    family: Family,
    name: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(TypeCode) = &.{.code};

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

pub const RefnumKind = struct {
    code: u32,
    name: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(RefnumKind) = &.{.code};
};

pub const MeasureFlavor = struct {
    code: u32,
    name: []const u8,

    pub const key_fields: []const std.meta.FieldEnum(MeasureFlavor) = &.{.code};
};

pub const Primitive = struct {
    id: u32,
    name: []const u8,
    name_basis: NameBasis,

    pub const key_fields: []const std.meta.FieldEnum(Primitive) = &.{.id};

    // TODO: There's probably an opportunity to just collapse all "certainty" into
    // a single enum type rather than having bespoke little things like this.
    // We should also consider totally dropping this stuff and simply having comments on our lists.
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

// TODO: I want to derive this stuff. It probably corresponds exactly to the normal terminals,
// and it probably is derivable. There's like an entire thing in the manual about connector panes
// which seems consistent with the wiki's 36 patterns: https://labviewwiki.org/wiki/Connector_pane
/// DRAFT: Where a wire meets a terminal of a node drawn at one size. These rows are not read from any file:
/// they are measurements the reader carries. The rows ascend by id, then by_class, terminal_index, width
/// and height, so the rows of one id are found by bisection.
pub const PrimitiveTerminal = struct {
    id: u32,
    terminal_index: u16,
    /// DRAFT: true when id is a class code
    by_class: bool,
    width: i16,
    height: i16,
    /// DRAFT: Icon offset from the left
    offset_x: i16,
    /// DRAFT: Icon offset from the top
    offset_y: i16,

    pub const key_fields: []const std.meta.FieldEnum(PrimitiveTerminal) = &.{};

    // TODO: I _hate_ side channels like this. Maybe it's okay?
    /// DRAFT: `offset_x` and `offset_y` special value
    pub const not_measured: i16 = std.math.minInt(i16);
};
