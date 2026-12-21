pub const none: u32 = std.math.maxInt(u32);
pub const no_table: u16 = std.math.maxInt(u16);
pub const no_field: u16 = std.math.maxInt(u16);

const std = @import("std");
const api = @import("api.zig");
const schema = @import("schema.zig");
const Plain = api.table.Plain;

pub const Status = api.Status;

pub const Table = api.Table;

const typed = [_]Table{ .tag, .class, .attribute, .type_code, .refnum_kind, .measure_flavor, .primitive, .primitive_terminal };

fn isTyped(comptime t: Table) bool {
    return std.mem.indexOfScalar(Table, &typed, t) != null;
}

pub fn Row(comptime t: Table) type {
    return if (comptime isTyped(t)) api.Row(t) else Plain(api.Row(t));
}

pub const File = Plain(api.File);
pub const Section = Plain(api.Section);
pub const Opaque = Plain(api.Opaque);
pub const Deviation = Plain(api.Deviation);
pub const Word = Plain(api.Word);
pub const Text = Plain(api.Text);
pub const Heap = Plain(api.Heap);
pub const Record = Plain(api.Record);
pub const Item = Plain(api.Item);
pub const TypePool = Plain(api.TypePool);
pub const Type = Plain(api.Type);
pub const TypeMap = Plain(api.TypeMap);
pub const TypeMapEntry = Plain(api.TypeMapEntry);
pub const HeapTypeList = Plain(api.HeapTypeList);
pub const DataSpace = Plain(api.DataSpace);
pub const DataSlot = Plain(api.DataSlot);
pub const LinkList = Plain(api.LinkList);
pub const Link = Plain(api.Link);
pub const LinkPart = Plain(api.LinkPart);
pub const TextBlock = Plain(api.TextBlock);
pub const NumberBlock = Plain(api.NumberBlock);
pub const NumberRecord = Plain(api.NumberRecord);
pub const Digest = Plain(api.Digest);
pub const Version = Plain(api.Version);
pub const SaveRecord = Plain(api.SaveRecord);
pub const History = Plain(api.History);
pub const FontTable = Plain(api.FontTable);
pub const Font = Plain(api.Font);
pub const TypeRef = Plain(api.TypeRef);
pub const Icon = Plain(api.Icon);
pub const Image = Plain(api.Image);
pub const Picture = Plain(api.Picture);
pub const PictureChunk = Plain(api.PictureChunk);
pub const Code = Plain(api.Code);
pub const CodeRegion = Plain(api.CodeRegion);
pub const CodeImport = Plain(api.CodeImport);
pub const CodeFixup = Plain(api.CodeFixup);
pub const TagStore = Plain(api.TagStore);
pub const TagEntry = Plain(api.TagEntry);
pub const Variant = Plain(api.Variant);
pub const IconEdit = Plain(api.IconEdit);
pub const IconLayer = Plain(api.IconLayer);
pub const Print = Plain(api.Print);
pub const Metafile = Plain(api.Metafile);
pub const MetafileRecord = Plain(api.MetafileRecord);
pub const TextRecord = Plain(api.TextRecord);
pub const CHeap = Plain(api.CHeap);
pub const Directory = Plain(api.Directory);
pub const DirectoryEntry = Plain(api.DirectoryEntry);
pub const Fault = Plain(api.Fault);
pub const Object = Plain(api.Object);
pub const Reference = Plain(api.Reference);
pub const Extent = Plain(api.Extent);
pub const UndecodedRange = Plain(api.UndecodedRange);
pub const Node = Plain(api.Node);
pub const Terminal = Plain(api.Terminal);
pub const Wire = Plain(api.Wire);
pub const WireEnd = Plain(api.WireEnd);
pub const WireSegment = Plain(api.WireSegment);
pub const Structure = Plain(api.Structure);
pub const Frame = Plain(api.Frame);
pub const CaseRange = Plain(api.CaseRange);
pub const Constant = Plain(api.Constant);
pub const Control = Plain(api.Control);
pub const Draw = Plain(api.Draw);
pub const LinkName = Plain(api.LinkName);
pub const LinkPath = Plain(api.LinkPath);
pub const TypeView = Plain(api.TypeView);
pub const TypeMember = Plain(api.TypeMember);
pub const Summary = Plain(api.Summary);
pub const Utf8Text = Plain(api.Utf8Text);
pub const Coverage = Plain(api.Coverage);
pub const ObjectText = Plain(api.ObjectText);
pub const Label = Plain(api.Label);
pub const TextRun = Plain(api.TextRun);
pub const Tag = api.Tag;
pub const Class = api.Class;
pub const Attribute = api.Attribute;
pub const TypeCode = api.TypeCode;
pub const NamedCode = api.NamedCode;
pub const Primitive = api.Primitive;
pub const PrimitiveTerminal = api.PrimitiveTerminal;

pub const Span = api.table.PlainSpan;

pub const Wrapper = enum(u16) { none, png };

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

pub const ItemKind = enum(u32) { number, oid, wide_oid, number_fa, _ };

pub const Standing = enum(u16) { unnamed, shape_only, inferred, confirmed };

pub const Refusal = extern struct { table: u16, field_index: u16, row: u32, rule: u16, reserved: u16 = 0 };

pub const FieldType = enum(u8) { u8, u16, u32, u64, i16, i32, i64, f32, f64, fourcc, table, table_id, span, undecoded, text, row, rows, code, classed, boolean };

pub const Case = extern struct { value: u32, mask: u32, type: u8, reserved: u8, refers: u16 };

pub const Field = extern struct { name: [*:0]const u8, doc: [*:0]const u8, offset: u16, size: u16, type: u8, is_key: u8, refers: u16, values: ?[*:0]const u8, flags: u16, case_count: u16, selector: ?[*:0]const u8, cases: ?[*]const Case };

pub const TableInfo = extern struct { table: [*:0]const u8, name: [*:0]const u8, doc: [*:0]const u8, fields: [*]const Field, field_count: u16, row_size: u16, layer: u8, placed_fields: u8 };

pub const Layer = enum(u8) { stored, derived, catalog };

pub fn lw_describe(table: u16) ?*const TableInfo {
    return schema.describe(table);
}

pub fn fieldIndex(t: Table, name: []const u8) u16 {
    const info = lw_describe(t.id()) orelse return no_field;
    for (info.fields[0..info.field_count], 0..) |f, i| {
        if (std.mem.eql(u8, std.mem.span(f.name), name)) return @intCast(i);
    }
    return no_field;
}

pub fn rowSize(t: Table) usize {
    return switch (t) {
        inline else => |c| @sizeOf(Row(c)),
    };
}

pub fn be16(b: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, b[at..][0..2], .big);
}

pub fn be32(b: []const u8, at: usize) u32 {
    return std.mem.readInt(u32, b[at..][0..4], .big);
}

pub fn fourcc(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}

comptime {
    const H = api.Refusal;
    if (@sizeOf(Refusal) != @sizeOf(H)) @compileError("Refusal is not the size of lw_refusal");
    for (.{ "table", "field_index", "row", "rule", "reserved" }) |name| {
        if (@offsetOf(Refusal, name) != @offsetOf(H, name)) @compileError("Refusal." ++ name ++ " lies elsewhere than in lw_refusal");
    }
}
