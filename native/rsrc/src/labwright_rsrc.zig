//! DRAFT: Reads and writes RSRC files, such as LabVIEW VI files, and derives from them what a program
//! needs to show or convert one.
//!
//! `parse` reads a file into a `Doc`, and its example shows the whole path. A `Doc` is immutable
//! tables of fixed-size rows over one byte pool: `Table` names the tables, each in one `Table.Layer`.
//! `Doc.rows` reads a table, `Doc.emit` writes the file back, and an `Edit` makes a new `Doc` from
//! replaced stored tables.
//!
//! The rows, and the enumerations and flags of their fields, are declared one namespace per subject:
//! `container`, `sections`, `heaps`, `objects`, `types`, `links`, `diagram` and `catalog`.

const parse_file = @import("container/parse.zig");
const std = @import("std");

/// DRAFT: How a table is declared, and what the declarations say of each table: at compile time
/// (`schema.of`), and at run time (`schema.describe`).
pub const schema = @import("schema.zig");

pub const catalog = @import("catalog.zig");
pub const container = @import("container.zig");
pub const diagram = @import("diagram.zig");
pub const Doc = @import("Doc.zig");
pub const Edit = @import("Edit.zig");
pub const fields = @import("fields.zig");
pub const heaps = @import("heaps.zig");
pub const links = @import("links.zig");
pub const objects = @import("objects.zig");
pub const sections = @import("sections.zig");
pub const types = @import("types.zig");

/// DRAFT: Every table, by number. Each value's comment names its row type. Every row type is a struct without
/// padding, laid out the same on every platform, whatever the table's layer.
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

/// DRAFT: Why `parse` fails.
pub const ParseError = error{ NotRsrc, Truncated, Damaged, TooLarge, OutOfMemory, NoFileInside };

/// DRAFT: Why building a derived table fails: `error.OutOfMemory`, `error.TooLarge` when a table or the pool would pass
/// 4 GiB, or `error.Damaged` when the stored tables do not describe a file. The C functions end the process here;
/// Zig returns the error.
pub const DeriveError = error{ OutOfMemory, TooLarge, Damaged };

/// DRAFT: Why `Doc.emit` fails.
pub const EmitError = error{ OutOfMemory, TooLarge, Damaged };

/// DRAFT: Parses a file, an RSRC image or a PNG image that carries one, into a new `Doc`, which keeps no
/// reference to `bytes`. Fails with `error.NotRsrc`, `error.NoFileInside`, `error.Truncated` or
/// `error.Damaged` for bytes that are not a whole RSRC file, and with `error.TooLarge` when a size the
/// file gives passes what the library will allocate, or the file 4 GiB. The caller holds the document
/// and releases it.
pub fn parse(bytes: []const u8) ParseError!*Doc {
    return parse_file.file(bytes);
}

test parse {
    const allocator = std.testing.allocator;
    const bytes = @embedFile("minimal.syntheticvi");
    const doc = try parse(bytes);
    defer doc.release();
    const section_rows = doc.rows(.section);
    const summary = (try doc.rows(.summary))[0];
    const name = try doc.text(summary.name);
    const out = try doc.emit(allocator, .inflated);
    defer allocator.free(out);
    try std.testing.expectEqual(2, section_rows.len);
    try std.testing.expectEqualStrings("a name", name);
    try std.testing.expectEqualSlices(u8, bytes, out);
}

test {
    _ = Doc;
    _ = Edit;
}
