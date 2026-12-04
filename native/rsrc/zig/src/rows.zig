pub const none: u32 = std.math.maxInt(u32);
pub const abi: u32 = 3;
pub const no_table: u16 = std.math.maxInt(u16);

const std = @import("std");

pub const Status = enum(c_int) { ok, not_rsrc, too_large, out_of_memory, buffer_too_small, invalid_edit };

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
    fault,
    object,
    reference,
    extent,
    tag,
    class,
    attribute,
    type_code,
    link_kind,
    rule,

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
            .fault => Fault,
            .object => Object,
            .reference => Reference,
            .extent => Extent,
            .tag => Tag,
            .class => Class,
            .attribute => Attribute,
            .type_code => TypeCode,
            .link_kind => LinkKind,
            .rule => RuleInfo,
        };
    }
};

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
    reserved: u2 = 0,
};

pub const Record = extern struct { end: u32, id: u16, shape: u8, form: u8, value: u32, extent: u32 };

pub const ItemKind = enum(u32) { number, oid, wide_oid, number_fa, _ };

pub const Item = extern struct { value: u32, kind: u32 };

pub const TypePool = extern struct { section: u32, types_first: u32, types_count: u32, nested_count: u32, top_first: u32, top_count: u32, grammar: u32 };
pub const Type = extern struct { code: u8, flags: u8, shape: u8, has_label: u8, label: Span, a: u32, b: u32, words_first: u32, words_count: u32, texts_first: u32, texts_count: u32, rest: Span };
pub const TypeMap = extern struct { section: u32, form: u32, pool: u32, first: u32, entries_first: u32, entries_count: u32 };
pub const TypeMapEntry = extern struct { type: u32, flags: u32 };
pub const HeapTypes = extern struct { section: u32, form: u32, a: u32, b: u32, pool: u32, words_first: u32, words_count: u32, rest: Span };
pub const DataSpace = extern struct { section: u32, slots_first: u32, slots_count: u32, rest: Span };
pub const DataSlot = extern struct { entry: u32, before: Span, value: Span };
pub const LinkList = extern struct { section: u32, version: u16, has_library: u16, root: u32, library: Span, words_first: u32, words_count: u32, links_first: u32, links_count: u32, rest: Span };
pub const Link = extern struct { kind: u32, name_first: u32, name_count: u32, path: u32, parts_first: u32, parts_count: u32 };
pub const LinkPart = extern struct { kind: u16, slot: u16, value: u32, extent: u32, bytes: Span, skipped: Span };
pub const Fault = extern struct { section: u32, at: u32, reason: u32 };
pub const Object = extern struct { oid: u32, record: u32, parent: u32, end: u32, class_code: u16, heap: u8, role: u8, flags: u32, bounds: [4]i16, has_bounds: u16, depth: u16, label: Span, type: u32, colors: [4]u32 };
pub const Reference = extern struct { owner: u32, record: u32, target_oid: u32, target: u32, kind: u32 };
pub const Extent = extern struct { table: u16, reserved: u16, row: u32, at: u32, len: u32 };
pub const Tag = extern struct { tag: u32, body_table: u16, reserved: u16, name: [*:0]const u8, doc: [*:0]const u8 };
pub const Class = extern struct { code: u16, heap: u16, role: u16, standing: u16, name: [*:0]const u8 };
pub const Attribute = extern struct { id: u16, space: u16, value: u16, standing: u16, name: [*:0]const u8 };
pub const TypeCode = extern struct { code: u8, shape: u8, standing: u16, reserved: u32, name: [*:0]const u8 };
pub const LinkKind = extern struct { kind: u32, standing: u32, name: [*:0]const u8 };
pub const RuleInfo = extern struct { rule: u16, table: u16, reserved: u32, name: [*:0]const u8, doc: [*:0]const u8 };

pub const Standing = enum(u16) { unnamed, shape_only, inferred, confirmed };

pub const Refusal = extern struct { table: u16, field: u16, row: u32, rule: u32 };

pub const FieldType = enum(u8) { u8, u16, u32, u64, i16, i32, f64, fourcc, table, span, undecoded, text, row, rows, code, cstr };

pub const Field = extern struct { name: [*:0]const u8, doc: [*:0]const u8, offset: u16, size: u16, type: u8, is_key: u8, refers: u16 };

pub const TableInfo = extern struct { name: [*:0]const u8, doc: [*:0]const u8, fields: [*]const Field, field_count: u16, row_size: u16, layer: u8 };

pub const Layer = enum(u8) { stored, derived, catalogue };

pub extern fn lw_describe(table: u16) ?*const TableInfo;

pub fn rowSize(t: Table) usize {
    return switch (t) {
        inline else => |c| @sizeOf(c.Row()),
    };
}

pub fn fourcc(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}
