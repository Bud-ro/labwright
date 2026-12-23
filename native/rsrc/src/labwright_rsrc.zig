//! DRAFT: Reads and writes RSRC files, such as LabVIEW VI files, and derives from them what a program
//! needs to show or convert one.
//!
//! `Doc.parse` reads a file into a `Doc`, and its example shows the whole path. A `Doc` is immutable
//! tables of fixed-size rows over one byte pool: `Table` names the tables, each in one `Table.Layer`.
//! `Doc.rows` reads a table, `Doc.emit` writes the file back, and an `Edit` makes a new `Doc` from
//! replaced stored tables.
//!
//! The rows, and the enumerations and flags of their fields, are declared one namespace per subject:
//! `container`, `sections`, `heaps`, `objects`, `types`, `links`, `diagram` and `catalog`.

/// DRAFT: The rows of what the reader knows of the format without a file, and the functions that read them.
pub const catalog = @import("catalog.zig");
/// DRAFT: The rows of the file around the sections: the file, its sections, its summary, and what the reader could not read.
pub const container = @import("container.zig");
/// DRAFT: The rows of the block diagram: nodes, terminals, wires, structures, frames and constants.
pub const diagram = @import("diagram.zig");
/// DRAFT: A parsed file: parse one, read its tables, and write it back.
pub const Doc = @import("Doc.zig");
/// DRAFT: An edit that makes a new document from a parsed one by replacing whole stored tables.
pub const Edit = @import("Edit.zig");
/// DRAFT: The types that the fields of rows are declared with: row references, runs, spans, keys and words.
pub const fields = @import("fields.zig");
/// DRAFT: The rows of the heaps of a file: heaps, records and items.
pub const heaps = @import("heaps.zig");
/// DRAFT: The rows of the links of a file: the other files it names and how it names them.
pub const links = @import("links.zig");
/// DRAFT: The rows of the objects of the heaps: controls, labels, texts and drawing.
pub const objects = @import("objects.zig");
/// DRAFT: How a table is declared, and what the declarations say of each table at compile time and at run time.
pub const schema = @import("schema.zig");
/// DRAFT: The rows of the bodies of the sections the reader decodes, one row struct per kind of section.
pub const sections = @import("sections.zig");
/// DRAFT: The rows of the types of a file: type pools, type maps, data spaces and the view of each type.
pub const types = @import("types.zig");

/// DRAFT: Every table, by number. The rows of every table are structs without padding, laid out the same on
/// every platform, whatever the table's layer.
pub const Table = enum(u16) {
    file,
    section,
    @"opaque",
    deviation,
    word,
    text,
    heap,
    record,
    item,
    type_pool,
    type,
    type_map,
    type_map_entry,
    heap_type_list,
    data_space,
    data_slot,
    link_list,
    link,
    link_part,
    text_block,
    number_block,
    number_record,
    digest,
    version,
    save_record,
    history,
    font_table,
    font,
    type_ref,
    icon,
    image,
    picture,
    picture_chunk,
    code,
    code_region,
    code_import,
    code_fixup,
    tag_store,
    tag_entry,
    variant,
    icon_edit,
    icon_layer,
    print,
    metafile,
    metafile_record,
    text_record,
    c_heap,
    directory,
    directory_entry,
    fault,
    object,
    reference,
    extent,
    node,
    terminal,
    wire,
    wire_end,
    wire_segment,
    structure,
    frame,
    case_range,
    constant,
    control,
    draw,
    derived_word,
    derived_text,
    link_name,
    link_path,
    type_view,
    type_member,
    summary,
    utf8_text,
    coverage,
    object_text,
    label,
    text_run,
    undecoded_range,
    tag,
    class,
    attribute,
    type_code,
    refnum_kind,
    measure_flavor,
    primitive,
    primitive_terminal,

    /// DRAFT: The number of tables.
    pub const count = @typeInfo(Table).@"enum".field_names.len;

    /// DRAFT: The table numbered `raw`, or null.
    pub fn of(raw: u16) ?Table {
        return if (raw < count) @fromBackingInt(raw) else null;
    }

    /// DRAFT: The table's number.
    pub fn id(t: Table) u16 {
        return @backingInt(t);
    }

    /// DRAFT: The number of stored tables, which are numbered before every other table.
    pub const stored_count = blk: {
        var n = 0;
        for (schema.all, 0..) |m, i| {
            if (m.layer != .stored) continue;
            if (i != n) @compileError("stored table " ++ @tagName(m.table) ++ " follows a table that is not stored");
            n += 1;
        }
        break :blk n;
    };

    /// DRAFT: Whether the table is stored.
    pub fn isStored(t: Table) bool {
        return @backingInt(t) < stored_count;
    }

    /// DRAFT: The alignment of every row of every table.
    pub const row_align = 4;

    /// DRAFT: Where a table's rows come from.
    pub const Layer = enum(u8) {
        /// DRAFT: What the file says and nothing else can give; `Doc.emit` writes the file from these tables alone.
        stored,
        /// DRAFT: What the stored tables mean, built by the reader when first asked for; `Doc.emit` never reads them.
        derived,
        /// DRAFT: What the reader knows without a file, read with any document, null included.
        catalog,
    };

    /// DRAFT: The layer of the table.
    pub fn layer(t: Table) Layer {
        return schema.describe(t).layer;
    }

    /// DRAFT: The row struct of table `t`.
    pub fn Row(comptime t: Table) type {
        return schema.of(t).row;
    }

    /// DRAFT: The rows of table `t`.
    pub fn Rows(comptime t: Table) type {
        return []align(row_align) const Row(t);
    }
};

test {
    _ = Doc;
    _ = Edit;
}
