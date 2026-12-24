const declarations = @import("declarations.zig");
const schema = @import("schema.zig");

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
        for (declarations.all, 0..) |m, i| {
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
        /// DRAFT: What the stored tables mean, built by the reader before it gives a document; `Doc.emit` never reads them.
        derived,
        /// DRAFT: What the reader knows without a file, read with any document, null included.
        catalog,
    };

    /// DRAFT: The layer of the table.
    pub fn layer(t: Table) Layer {
        return schema.describe(t).layer;
    }
};
