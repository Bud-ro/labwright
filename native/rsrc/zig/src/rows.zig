pub const none: u32 = std.math.maxInt(u32);
pub const no_table: u16 = std.math.maxInt(u16);
pub const no_field: u16 = std.math.maxInt(u16);

const std = @import("std");
const types = @import("lw_types");

pub const Status = enum(c_int) { ok, not_rsrc, too_large, out_of_memory, buffer_too_small, invalid_edit, no_file_inside, truncated, damaged, bad_argument };

pub const Table = types.Table;

pub const Row = types.plain.Row;

pub const File = types.plain.File;
pub const Section = types.plain.Section;
pub const Opaque = types.plain.Opaque;
pub const Deviation = types.plain.Deviation;
pub const Word = types.plain.Word;
pub const Text = types.plain.Text;
pub const Heap = types.plain.Heap;
pub const Record = types.plain.Record;
pub const Item = types.plain.Item;
pub const TypePool = types.plain.TypePool;
pub const Type = types.plain.Type;
pub const TypeMap = types.plain.TypeMap;
pub const TypeMapEntry = types.plain.TypeMapEntry;
pub const HeapTypes = types.plain.HeapTypes;
pub const DataSpace = types.plain.DataSpace;
pub const DataSlot = types.plain.DataSlot;
pub const LinkList = types.plain.LinkList;
pub const Link = types.plain.Link;
pub const LinkPart = types.plain.LinkPart;
pub const TextBlock = types.plain.TextBlock;
pub const NumberBlock = types.plain.NumberBlock;
pub const NumberRecord = types.plain.NumberRecord;
pub const Digest = types.plain.Digest;
pub const Version = types.plain.Version;
pub const SaveRecord = types.plain.SaveRecord;
pub const History = types.plain.History;
pub const FontTable = types.plain.FontTable;
pub const Font = types.plain.Font;
pub const TypeRef = types.plain.TypeRef;
pub const Icon = types.plain.Icon;
pub const Image = types.plain.Image;
pub const Picture = types.plain.Picture;
pub const PictureChunk = types.plain.PictureChunk;
pub const Code = types.plain.Code;
pub const CodeRegion = types.plain.CodeRegion;
pub const CodeImport = types.plain.CodeImport;
pub const CodeFixup = types.plain.CodeFixup;
pub const TagStore = types.plain.TagStore;
pub const TagEntry = types.plain.TagEntry;
pub const Variant = types.plain.Variant;
pub const IconEdit = types.plain.IconEdit;
pub const IconLayer = types.plain.IconLayer;
pub const Print = types.plain.Print;
pub const Metafile = types.plain.Metafile;
pub const MetafileRecord = types.plain.MetafileRecord;
pub const TextRecord = types.plain.TextRecord;
pub const CHeap = types.plain.CHeap;
pub const Directory = types.plain.Directory;
pub const DirectoryEntry = types.plain.DirectoryEntry;
pub const Fault = types.plain.Fault;
pub const Object = types.plain.Object;
pub const Reference = types.plain.Reference;
pub const Extent = types.plain.Extent;
pub const Node = types.plain.Node;
pub const Terminal = types.plain.Terminal;
pub const Wire = types.plain.Wire;
pub const WireEnd = types.plain.WireEnd;
pub const WireSegment = types.plain.WireSegment;
pub const Structure = types.plain.Structure;
pub const Frame = types.plain.Frame;
pub const CaseRange = types.plain.CaseRange;
pub const Constant = types.plain.Constant;
pub const Control = types.plain.Control;
pub const Draw = types.plain.Draw;
pub const LinkName = types.plain.LinkName;
pub const LinkPath = types.plain.LinkPath;
pub const TypeView = types.plain.TypeView;
pub const TypeMember = types.plain.TypeMember;
pub const Summary = types.plain.Summary;
pub const Utf8Text = types.plain.Utf8Text;
pub const Coverage = types.plain.Coverage;
pub const ObjectText = types.plain.ObjectText;
pub const Label = types.plain.Label;
pub const TextRun = types.plain.TextRun;
pub const Tag = types.plain.Tag;
pub const Class = types.plain.Class;
pub const Attribute = types.plain.Attribute;
pub const TypeCode = types.plain.TypeCode;
pub const NamedCode = types.plain.NamedCode;
pub const Primitive = types.plain.Primitive;
pub const PrimitiveTerminal = types.plain.PrimitiveTerminal;
pub const RuleInfo = types.plain.RuleInfo;
pub const EnumValue = types.plain.EnumValue;

pub const Span = types.plain.Span;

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
    const H = @import("c").lw_refusal;
    if (@sizeOf(Refusal) != @sizeOf(H)) @compileError("Refusal is not the size of lw_refusal");
    for (.{ "table", "field_index", "row", "rule", "reserved" }) |name| {
        if (@offsetOf(Refusal, name) != @offsetOf(H, name)) @compileError("Refusal." ++ name ++ " lies elsewhere than in lw_refusal");
    }
}
