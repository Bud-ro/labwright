pub const none: u32 = std.math.maxInt(u32);
pub const no_table: u16 = std.math.maxInt(u16);
pub const no_field: u16 = std.math.maxInt(u16);

const std = @import("std");
const header = @import("c");

pub const Status = enum(c_int) { ok, not_rsrc, too_large, out_of_memory, buffer_too_small, invalid_edit, no_file_inside };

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
    heap_types,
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
    pict,
    pict_opcode,
    quicktime_image,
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
    pane_slot,
    summary,
    utf8_text,
    coverage,
    object_text,
    label,
    text_run,
    tag,
    class,
    attribute,
    type_code,
    link_kind,
    refnum_kind,
    measure_flavour,
    primitive,
    primitive_terminal,
    rule,
    @"enum",

    pub const count = @typeInfo(Table).@"enum".field_names.len;
    pub const stored_count = @backingInt(Table.fault);

    pub fn of(raw: u16) ?Table {
        return if (raw < count) @fromBackingInt(raw) else null;
    }

    pub fn id(t: Table) u16 {
        return @backingInt(t);
    }

    pub fn isStored(t: Table) bool {
        return @backingInt(t) < stored_count;
    }

    pub fn Row(comptime t: Table) type {
        return switch (t) {
            .file => File,
            .section => Section,
            .@"opaque" => Opaque,
            .deviation => Deviation,
            .word => Word,
            .text => Text,
            .heap => Heap,
            .record => Record,
            .item => Item,
            .type_pool => TypePool,
            .type => Type,
            .type_map => TypeMap,
            .type_map_entry => TypeMapEntry,
            .heap_types => HeapTypes,
            .data_space => DataSpace,
            .data_slot => DataSlot,
            .link_list => LinkList,
            .link => Link,
            .link_part => LinkPart,
            .text_block => TextBlock,
            .number_block => NumberBlock,
            .number_record => NumberRecord,
            .digest => Digest,
            .version => Version,
            .save_record => SaveRecord,
            .history => History,
            .font_table => FontTable,
            .font => Font,
            .type_ref => TypeRef,
            .icon => Icon,
            .image => Image,
            .picture => Picture,
            .picture_chunk => PictureChunk,
            .code => Code,
            .code_region => CodeRegion,
            .code_import => CodeImport,
            .code_fixup => CodeFixup,
            .tag_store => TagStore,
            .tag_entry => TagEntry,
            .variant => Variant,
            .icon_edit => IconEdit,
            .icon_layer => IconLayer,
            .print => Print,
            .metafile => Metafile,
            .metafile_record => MetafileRecord,
            .text_record => TextRecord,
            .c_heap => CHeap,
            .directory => Directory,
            .directory_entry => DirectoryEntry,
            .pict => Pict,
            .pict_opcode => PictOpcode,
            .quicktime_image => QuicktimeImage,

            .fault => Fault,
            .object => Object,
            .reference => Reference,
            .extent => Extent,
            .node => Node,
            .terminal => Terminal,
            .wire => Wire,
            .wire_end => WireEnd,
            .wire_segment => WireSegment,
            .structure => Structure,
            .frame => Frame,
            .case_range => CaseRange,
            .constant => Constant,
            .control => Control,
            .draw => Draw,
            .derived_word => Word,
            .derived_text => Text,
            .link_name => LinkName,
            .link_path => LinkPath,
            .type_view => TypeView,
            .type_member => TypeMember,
            .pane_slot => PaneSlot,
            .summary => Summary,
            .utf8_text => Utf8Text,
            .coverage => Coverage,
            .object_text => ObjectText,
            .label => Label,
            .text_run => TextRun,
            .tag => Tag,
            .class => Class,
            .attribute => Attribute,
            .type_code => TypeCode,
            .link_kind => LinkKind,
            .refnum_kind, .measure_flavour => NamedCode,
            .primitive => Primitive,
            .primitive_terminal => PrimitiveTerminal,
            .rule => RuleInfo,
            .@"enum" => EnumValue,
        };
    }
};

fn HeaderRow(comptime t: Table) type {
    return switch (t) {
        .derived_word => header.lw_word,
        .derived_text => header.lw_text,
        .refnum_kind, .measure_flavour => header.lw_named_code,
        .rule => header.lw_rule_info,
        .@"enum" => header.lw_enum_value,
        else => @field(header, "lw_" ++ @tagName(t)),
    };
}

comptime {
    @setEvalBranchQuota(2000);
    for (0..Table.count) |i| {
        const t: Table = @fromBackingInt(i);
        const R = t.Row();
        const H = HeaderRow(t);
        if (@sizeOf(R) != @sizeOf(H)) @compileError(@typeName(R) ++ " is not the size of " ++ @typeName(H));
        for (@typeInfo(R).@"struct".field_names) |name| {
            if (!@hasField(H, name) or @offsetOf(R, name) != @offsetOf(H, name) or @sizeOf(@FieldType(R, name)) != @sizeOf(@FieldType(H, name)))
                @compileError(@typeName(R) ++ "." ++ name ++ " is not where " ++ @typeName(H) ++ " holds it");
        }
    }
}

pub const Span = extern struct {
    at: u32 = 0,
    len: u32 = 0,

    pub const empty: Span = .{};
};

pub const Wrapper = enum(u16) { none, png };

pub const File = extern struct { kind: u32, creator: u32, format: u16, wrapper: u16 };

pub const Section = extern struct {
    tag: u32,
    id: i32,
    name: Span,
    data_order: u32,
    name_order: u32,
    compressed: u16,
    body_table: u16,
    body: u32,

    pub fn key(s: Section) u64 {
        return @as(u64, s.tag) << 32 | @as(u32, @bitCast(s.id));
    }
};

pub const Opaque = extern struct { bytes: Span };
pub const Deviation = extern struct { rule: u16, table: u16, row: u32, bytes: Span };
pub const Word = extern struct { value: u32 };
pub const Text = extern struct { text: Span };
pub const Heap = extern struct { section: u32, records_first: u32, records_count: u32, tail: Span };

pub const Shape = enum(u8) { object, list, number, bytes, reference, token, _ };

pub const Form = packed struct(u8) {
    long_length: bool = false,
    wide_oid: bool = false,
    unclosed: bool = false,
    opcode: bool = false,
    flag_set: bool = false,
    short_list: bool = false,
    bare_oid: bool = false,
    void_oid: bool = false,
};

pub const Record = extern struct { end: u32, id: u16, shape: u8, form: u8, value: u32, extent: u32 };

pub const ItemKind = enum(u32) { number, oid, wide_oid, number_fa, _ };

pub const Item = extern struct { value: u32, kind: u32 };

pub const TypePool = extern struct { section: u32, types_first: u32, types_count: u32, nested_count: u32, top_first: u32, top_count: u32, grammar: u32 };
pub const Type = extern struct { code: u8, flags: u8, shape: u8, has_label: u8, label: Span, a: u32, b: u32, c: u32, words_first: u32, words_count: u32, texts_first: u32, texts_count: u32, extra_first: u32, extra_count: u32, rest: Span };
pub const TypeMap = extern struct { section: u32, form: u32, pool: u32, first: u32, entries_first: u32, entries_count: u32 };
pub const TypeMapEntry = extern struct { type: u32, flags: u32 };
pub const HeapTypes = extern struct { section: u32, form: u32, a: u32, b: u32, pool: u32, words_first: u32, words_count: u32, rest: Span };
pub const DataSpace = extern struct { section: u32, slots_first: u32, slots_count: u32, rest: Span };
pub const DataSlot = extern struct { entry: u32, before: Span, value: Span };
pub const LinkList = extern struct { section: u32, version: u16, has_library: u16, root: u32, library: Span, words_first: u32, words_count: u32, links_first: u32, links_count: u32, rest: Span };
pub const Link = extern struct { kind: u32, parts_first: u32, parts_count: u32 };
pub const LinkPart = extern struct { kind: u16, slot: u16, value: u32, extent: u32, bytes: Span, skipped: Span };
pub const TextBlock = extern struct { section: u32, form: u32, value: u32, text: Span, texts_first: u32, texts_count: u32, words_first: u32, words_count: u32, slack: u32, rest: Span };
pub const NumberBlock = extern struct { section: u32, form: u32, value: u32, words_first: u32, words_count: u32, records_first: u32, records_count: u32, rest: Span };
pub const NumberRecord = extern struct { word: u32, second: u32, byte: u32 };
pub const Digest = extern struct { section: u32, form: u32, version: u32, digest: Span, second: Span, third: Span, rest: Span };
pub const Version = extern struct { section: u32, version: u32, region: u16, reserved: u16, version_text: Span, info_text: Span, rest: Span };
pub const SaveRecord = extern struct { section: u32, version: u32, status_flags: u32, option_flags: u32, flags12: u32, state_flags: u32, unknown28: u32, execution_system: i32, front_panel_grid: u32, block_diagram_grid: u32, unknown16: u16, window_flags: u16, hidden_buttons: u16, front_panel_flags: u16, priority: u16, vi_type: u16, region: u16, control_style: u16, unknown40: u32, unknown44: u32, unknown48: u32, unknown52: Span, unknown80: Span, digest96: Span, tail_form: u32, unknown112: u32, unknown116: u32, unknown136: u32, unknown140: u32, unknown120: Span, digest144: Span, tail: Span };
pub const History = extern struct { section: u32, format_version: u32, flags: u32, revision: u32, reserved12: u32, reserved28: u32, reserved32: u32, top: i16, left: i16, bottom: i16, right: i16, unknown16: u32, unknown36: u32 };
pub const FontTable = extern struct { section: u32, version: u16, platform: u16, predefined_slots: u16, reserved: u16, fonts_first: u32, fonts_count: u32, rest: Span };
pub const Font = extern struct { name_offset: u32, size: u16, flags: u8, style: u8, weight: u16, resolved_size: u16, metric_a: u16, metric_b: u16, name: Span };
pub const TypeRef = extern struct { section: u32, form: u32, index: u32, pool: u32, rest: Span };
pub const Icon = extern struct { section: u32, bits: u32, pixels: Span };
pub const Image = extern struct { section: u32, form: u32, width: u16, height: u16, depth: u16, unknown16: u16, pixel_bytes: i32, picture: u32, length12: u32, length18: u32, unknown40: u32, unknown44: u16, unknown46: u16, head: Span, pixels: Span, trailer: Span };
pub const Picture = extern struct { section: u32, form: u32, width: u32, height: u32, ticks_per_second: u32, layer_count: u32, frame_count: u32, play_time: u32, simplicity_profile: u32, bit_depth: u16, colour_type: u16, compression: u16, filter: u16, interlace: u16, reserved: u16, chunks_first: u32, chunks_count: u32, rest: Span };
pub const PictureChunk = extern struct { type: u32, data: Span };
pub const Code = extern struct { section: u32, form: u32, architecture: u32, unknown0: u32, table_at: u32, unknown12: u32, unknown16: u32, unknown24: u32, unknown28: u32, fill: u32, trailer_unknown4: u32, trailer_fill: u32, counted: u32, regions_first: u32, regions_count: u32, imports_first: u32, imports_count: u32, texts_first: u32, texts_count: u32, entries: Span, pages: Span, image: Span };
pub const CodeRegion = extern struct { offset: u32, bytes: Span, fixups_first: u32, fixups_count: u32 };
pub const CodeImport = extern struct { id: u16, group: u16, fixups_first: u32, fixups_count: u32 };
pub const CodeFixup = extern struct { kind: u16, region: u16, offset: u32, addend: u32 };
pub const TagStore = extern struct { section: u32, form: u32, framing: u32, objects_first: u32, objects_count: u32, entries_first: u32, entries_count: u32, rest: Span };
pub const TagEntry = extern struct { name: Span, variant_first: u32, variant_count: u32, value: Span };
pub const Variant = extern struct { section: u32, version: u32, pool_first: u32, pool_count: u32, name: Span, data: Span, classed: Span, edits_first: u32, edits_count: u32, attributes_first: u32, attributes_count: u32 };
pub const IconEdit = extern struct { version: Span, class_first: u32, class_count: u32, class_major: u16, class_minor: u16, class_fix: u16, class_build: u16, unknown0: u16, unknown2: u16, path_type: u32, path_first: u32, path_count: u32, composite: Span, layers_first: u32, layers_count: u32, texts_first: u32, texts_count: u32, words_first: u32, words_count: u32, font: Span, bytes_first: u32, bytes_count: u32 };
pub const IconLayer = extern struct { class_first: u32, class_count: u32, class_major: u16, class_minor: u16, class_fix: u16, class_build: u16, unknown0: i32, unknown4: i32, name: Span, unknown_end0: u8, unknown_end1: u8, unknown_end2: u16, form: u32, top: i16, left: i16, bottom: i16, right: i16, depth: u16, unknown28: u16, unknown20: u32, unknown24: u32, pixels: Span, mask: Span, picture: Span };
pub const Print = extern struct { section: u32, zero0: u32, unknown4: u32, zero16: u32, zero24: u32, pixels_per_point: u32, margin_top: u32, margin_left: u32, margin_bottom: u32, margin_right: u32, half116: u32, printable_height_pixels: u16, printable_width_pixels: u16, printable_height_points: u16, printable_width_points: u16, printable_height_points_again: u16, printable_width_points_again: u16, unknown8: u32, unknown12: u32, unknown36: u32, unknown40: u32, unknown44: u32, unknown76: u32, unknown80: u32, unknown84: u32, unknown88: u32, unknown108: u32, extra_first: u32, extra_count: u32 };
pub const Metafile = extern struct { section: u32, bounds_left: i32, bounds_top: i32, bounds_right: i32, bounds_bottom: i32, frame_left: i32, frame_top: i32, frame_right: i32, frame_bottom: i32, version: u32, file_bytes: u32, record_count: u32, handle_count: u16, reserved: u16, description_length: u32, description_offset: u32, palette_entries: u32, device_width: u32, device_height: u32, device_width_mm: u32, device_height_mm: u32, header_rest: Span, records_first: u32, records_count: u32, rest: Span };
pub const MetafileRecord = extern struct { type: u32, parameters: Span, words_first: u32, words_count: u32, bitmap_info: Span, bits: Span, windows_metafile: Span };
pub const TextRecord = extern struct { section: u32, unknown8: u32, background: u32, zero36: u32, top: i16, left: i16, bottom: i16, right: i16, unknown0: u32, unknown4: u32, unknown20: u32, unknown24: u32, unknown28: u32, unknown32: u32, unknown44: u32, unknown48: u32, unknown52: u32, unknown56: u32, unknown60: u32, unknown64: u32, unknown68: u32, runs_first: u32, runs_count: u32 };
pub const CHeap = extern struct { section: u32, records_first: u32, records_count: u32, tail: Span, values_first: u32, values_count: u32 };
pub const Directory = extern struct { section: u32, unknown0: u32, version: u32, unknown12: u32, unknown16: u32, entries_first: u32, entries_count: u32 };
pub const DirectoryEntry = extern struct { id: u32, kind: u32, version: u32, unknown12: u32, unknown16: u32, unknown20: u32, unknown24: u32, unknown28: u32, name: Span };
pub const Pict = extern struct { section: u32, size: u16, top: i16, left: i16, bottom: i16, right: i16, reserved: u16, opcodes_first: u32, opcodes_count: u32, rest: Span };
pub const PictOpcode = extern struct { opcode: u16, padding: u16, quicktime_first: u32, quicktime_count: u32, data: Span };
pub const QuicktimeImage = extern struct { section: u32, version: u16, mode: u16, matte_top: i16, matte_left: i16, matte_bottom: i16, matte_right: i16, source_top: i16, source_left: i16, source_bottom: i16, source_right: i16, accuracy: u32, matrix_first: u32, matrix_count: u32, vendor: u32, temporal_quality: u32, spatial_quality: u32, horizontal_resolution: u32, vertical_resolution: u32, data_reference_index: u16, description_version: u16, revision: u16, width: u16, height: u16, frame_count: u16, depth: u16, colour_table: i16, name: Span, extensions: Span, pixels: Span, rest: Span };
pub const Fault = extern struct { section: u32, at: u32, reason: u32 };
pub const Object = extern struct { oid: u32, record: u32, parent: u32, end: u32, class_code: u16, heap: u8, role: u8, flags: u32, bounds: [4]i32, has_bounds: u16, depth: u16, carries: u8, carries_basis: u8, holds_terminals: u16, label: Span, short_text: u32, type: u32, colors: [4]u32 };
pub const Reference = extern struct { owner: u32, record: u32, target_oid: u32, target: u32, kind: u32 };
pub const Extent = extern struct { table: u16, field: u16, row: u32, at: u32, len: u32 };
pub const Node = extern struct { object: u32, kind: u32, what: u32, variant: u32, frame: u32, inside: u32, terminals_first: u32, terminals_count: u32, candidates: u32, text: Span, path: Span, path_base: u32, path_parts_first: u32, path_parts_count: u32 };
pub const Terminal = extern struct { object: u32, node: u32, index: u32, wire: u32, stands_for: u32, type: u32, direction: u8, role: u8, flags: u8, reserved: u8, pair: u32, frame: u32, border: u32, part_flags: u32, glyph: u32, name: Span, attach: [2]i32, rect: [4]i32 };
pub const Wire = extern struct { object: u32, type_code: u8, dimensions: u8, fidelity: u8, known: u8, depth: u8, reserved: [3]u8, type: u32, frame: u32, inside: u32, net: u32 = none, net_type: u32 = none, net_carries: u8 = 0, net_reserved: [3]u8 = @splat(0), net_flags: u32 = 0, source: u32, ends_first: u32, ends_count: u32, segments_first: u32, segments_count: u32 };
pub const WireEnd = extern struct { wire: u32, terminal: u32, object: u32, oid: u32, type: u32, has: u32 = 0, anchor: [4]i32 = @splat(0), meets: [4]i32 = @splat(0), segment: u32 = none, segment_point: u32 = 0, placed: u32 = 0, heading: [2]i32 = @splat(0) };
pub const WireSegment = extern struct { from: [2]i32, to: [2]i32, from_junction: u16, to_junction: u16 };
pub const Structure = extern struct { object: u32, kind: u32, frames_first: u32, frames_count: u32, shown: u32, default_frame: u32, label: Span, label_short: u32 };
pub const Frame = extern struct { object: u32, structure: u32, index: u32, ranges_first: u32, ranges_count: u32, flags: u32 = 0 };
pub const CaseRange = extern struct { low: i32, high: i32, low_bound: u8, high_bound: u8, text_form: u16, text: Span, high_text: Span, order: u32 };
pub const Constant = extern struct { object: u32, type: u32, kind: u8, by_type: u8, reserved: u16, first_shown: u32, integer: i64, number: f64, text: Span, raw: Span, label: Span, label_short: u32, format: u32, elements_first: u32, elements_count: u32, dims_first: u32, dims_count: u32, parts_first: u32 = 0, parts_count: u32 = 0, path_base: u32 = 0, reserved2: u32 = 0, fraction: u64 = 0 };
pub const Control = extern struct { object: u32, display: u32, type: u32, pane_terminal: u32, indicator: u8, range: u8, reserved: u16, items_first: u32, items_count: u32, diagram_terminal: u32, minimum: f64, maximum: f64 };
pub const Draw = extern struct { object: u32, flags: u32, part: u32 = 0, rect: [4]i32, wire: u32 = none, glyph: u32 = none, target: u32 = none, target_rect: [4]i32 = @splat(0) };
pub const LinkName = extern struct { link: u32, texts_first: u32, texts_count: u32 };
pub const LinkPath = extern struct { link: u32, part: u32, base: u32, parts_first: u32, parts_count: u32, in_vi_lib: u32 };
pub const TypeView = extern struct { resolved: u32, element: u32, members_first: u32, members_count: u32, flags: u32 };
pub const TypeMember = extern struct { type: u32 };
pub const PaneSlot = extern struct { type: u32, control: u32 };
pub const Summary = extern struct { name: Span, title: Span, version: u32, major: u16, minor: u8, patch: u8, libraries_first: u32, libraries_count: u32, diagram: u32, panel: u32, text_encoding: u32, text_encoding_basis: u32 };
pub const Utf8Text = extern struct { source: Span, utf8: Span };
pub const Coverage = extern struct { section: u32, bytes: u32, undecoded: u32 };
pub const ObjectText = extern struct { object: u32, kind: u32, text: Span };
pub const Label = extern struct { object: u32, owner: u32, flags: u32, font: u32, runs_first: u32, runs_count: u32 };
pub const TextRun = extern struct { start: u32, font: u32 };
pub const NamedCode = extern struct { code: u32, standing: u32, name: Span };
pub const Tag = extern struct { tag: u32, body_table: u16, reserved: u16, name: Span, doc: Span };
pub const Class = extern struct { code: u16, heap: u16, role: u16, standing: u16, name: Span, key: Span };
pub const Attribute = extern struct { id: u16, space: u16, value: u16, standing: u16, name: Span };
pub const TypeCode = extern struct { code: u8, shape: u8, standing: u16, family: u32, name: Span };
pub const LinkKind = extern struct { kind: u32, standing: u32, name: Span };
pub const Primitive = extern struct { id: u32, standing: u32, name: Span, basis: u32 };
pub const PrimitiveTerminal = extern struct { id: u32, terminal: u16, by_class: u16, size: [2]i16, offset: [2]i16 };
pub const RuleInfo = extern struct { rule: u16, table: u16, reserved: u32, name: Span, doc: Span };
pub const EnumValue = extern struct { type: Span, name: Span, doc: Span, value: u32, is_flag: u32 };

pub const Standing = enum(u16) { unnamed, shape_only, inferred, confirmed };

pub const Refusal = extern struct { table: u16, field: u16, row: u32, rule: u32 };

pub const FieldType = enum(u8) { u8, u16, u32, u64, i16, i32, i64, f32, f64, fourcc, table, table_id, span, undecoded, text, row, rows, code, classed };

pub const Field = extern struct { name: [*:0]const u8, doc: [*:0]const u8, offset: u16, size: u16, type: u8, is_key: u8, refers: u16, values: ?[*:0]const u8 };

pub const TableInfo = extern struct { table: [*:0]const u8, name: [*:0]const u8, doc: [*:0]const u8, fields: [*]const Field, field_count: u16, row_size: u16, layer: u8 };

pub const Layer = enum(u8) { stored, derived, catalogue };

pub extern fn lw_describe(table: u16) ?*const TableInfo;

pub fn fieldIndex(t: Table, name: []const u8) u16 {
    const info = lw_describe(t.id()) orelse return no_field;
    for (info.fields[0..info.field_count], 0..) |f, i| {
        if (std.mem.eql(u8, std.mem.span(f.name), name)) return @intCast(i);
    }
    return no_field;
}

pub fn rowSize(t: Table) usize {
    return switch (t) {
        inline else => |c| @sizeOf(c.Row()),
    };
}

pub fn fourcc(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}
