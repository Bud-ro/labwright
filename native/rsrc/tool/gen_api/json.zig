//! DRAFT: Writes the description, the C interface as JSON: one object.
//!   - "format": "labwright_rsrc description"; "library": "labwright_rsrc"; "c_header": the header's
//!     file name; "doc": the module's documentation.
//!   - "order": every heading, declaration and function in header order, as {"kind", "name"}; a
//!     kind is "heading", "constant", "handle", "scalar", "enum", "flags", "struct", "table" or
//!     "function".
//!   - "headings", "constants", "handles", "scalars", "enums", "flags", "structs", "tables",
//!     "functions": the declarations of each kind. A heading gives "name", "title" (the first line of its
//!     doc comment) and "body"; any other declaration "name" (the PascalCase of the C name for a type,
//!     the C name less `lw_` for a constant, the table's own name for a table), "doc" and, but for a
//!     table, "c_name"; a constant also "type" and "value", a scalar "type". A doc is
//!     {"summary", "body"}: the first sentence, then the rest, where "\n\n" parts paragraphs and
//!     "\n" starts an item of a list.
//!   - A type is an object whose "kind" is one of: "int" (bits, signed); "float" (bits); "bool"
//!     (bits); "nullable" (bits: all ones is no value); "reserved" (bits: zero); "fourcc";
//!     "float_bits" (a float's bits in a u32); "version_word"; "type_index"; "top_position"; "key"
//!     (catalog, bits, fourcc: a key of the catalog list of that name); "enum" (name); "flags" (name);
//!     "table" (the u16 number of a table); "row" (table, optional); "any_row" (a u32 row of the table
//!     that the field's selector names); "run" (table: a u32 first row and a u32 count); "span" (span:
//!     text, utf8, bytes, undecoded or classed; a u32 offset and a u32 length in the document's pool);
//!     "array" (element, names: one element per name); "struct" (name); "handle" (name); "pointer" (to,
//!     const, many, nullable); "rows" (the rows of a table a function hands out); "void". Each type but
//!     a run, an array and rows also gives "c_type".
//!   - An enum: "backing" an int type, "open" when a field may hold values it does not name,
//!     "c_prefix" the prefix of its C value names, and "values", each with "name", "c_name",
//!     "value", "doc" and "role_unknown". lw_rule's values
//!     also give "table", the table whose rows the rule applies to, or null.
//!   - A set of flags: "backing", "c_prefix" and "bits", each with "name", "c_name", "bit", "mask",
//!     "doc", "role_unknown" and "alias_of" (the bit it is another name for, or null).
//!   - A struct or a table's row: "size", "align" and "fields", each with "name", "offset",
//!     "size", "type", "doc" and, for a row, "index": the field's number among the row's fields
//!     with each element of an array counted as one, which lw_refusal.field_index and
//!     lw_extent.field_index hold; an array gives "indices", one per element.
//!   - A table: "id" its lw_table value, "c_enum" its LW_T_ name, "layer" (stored or derived), "row"
//!     the name of its row struct, "row_c_name", "row_size", "sorted" the fields its rows ascend by,
//!     "placed_fields" whether LW_T_EXTENT places single fields, "types_in" the pool its type indices
//!     and top-level positions count in, and "fields". A field of a table
//!     also gives "sorted", "role_unknown" and, when its meaning depends
//!     on another field, "selector": {"field", "cases", "otherwise"}, each case {"value", "mask",
//!     "when" (the selector's value name, or null), "also", "is"}, where "also" is a second condition
//!     {"field", "value", "mask", "when"} or null and "is" is {"kind": "int" | "fourcc" | "span" |
//!     "text" | "type_index" | "top_position"}, {"kind": "row" | "rows", "table"} or {"kind": "code",
//!     "catalog"}, with "next_part" for a key whose next part the case fixes; "otherwise" is
//!     "selected_table_row", "next_key_part" or "nothing".
//!   - A function: "returns" a type, "params" each with "name", "type", "role" (in, out,
//!     optional_out, length, capacity or consumed; a length or capacity names its "of" parameter) and
//!     "null_on_failure" (an out parameter to a handle, which holds null when the function fails),
//!     and "statuses" the lw_status values it returns besides success.

const internal = @import("labwright_rsrc_internal");
const declarations = internal.declarations;
const std = @import("std");
const c_api = internal.c;
const gen = @import("../gen_api.zig");
const schema = internal.lw.schema;
const Table = internal.lw.Table;

const Json = std.json.Stringify;

pub const Ctx = struct {
    g: *gen.Gen,
    j: *Json,

    pub fn field(c: Ctx, key: []const u8, v: anytype) !void {
        try c.j.objectField(key);
        try c.j.write(v);
    }

    fn doc(c: Ctx, key: []const u8) !void {
        try c.docText(c.g.doc(key));
    }

    fn docText(c: Ctx, raw: []const u8) !void {
        try c.j.objectField("doc");
        const text = try gen.softText(c.g.arena, raw);
        const cut = summaryEnd(text);
        try c.j.beginObject();
        try c.field("summary", text[0..cut]);
        try c.field("body", std.mem.trimStart(u8, text[cut..], " \n"));
        try c.j.endObject();
    }
};

fn summaryEnd(text: []const u8) usize {
    var i: usize = 0;
    while (i + 1 < text.len) : (i += 1) {
        if (text[i] == '\n' and text[i + 1] == '\n') return i;
        if (text[i] == '.' and (text[i + 1] == ' ' or text[i + 1] == '\n')) {
            const next = std.mem.trimStart(u8, text[i + 1 ..], " \n");
            if (next.len != 0 and (std.ascii.isUpper(next[0]) or next[0] == '-' or std.ascii.isDigit(next[0]))) return i + 1;
        }
    }
    return text.len;
}

fn bitsOf(T: type) u16 {
    return @typeInfo(T).int.bits;
}

pub fn writeType(c: Ctx, T: type) !void {
    const j = c.j;
    const form = comptime declarations.formOf(T);
    try j.beginObject();
    switch (form) {
        .void, .table, .fourcc, .float_bits, .version_word, .type_index, .top_position, .any_row => try c.field("kind", @tagName(form)),
        .untyped => try c.field("kind", "rows"),
        .float => {
            try c.field("kind", "float");
            try c.field("bits", @bitSizeOf(T));
        },
        .boolean => |B| {
            try c.field("kind", "bool");
            try c.field("bits", bitsOf(B));
        },
        .nullable, .reserved => |B| {
            try c.field("kind", @tagName(form));
            try c.field("bits", bitsOf(B));
        },
        .key => |k| {
            try c.field("kind", "key");
            try c.field("catalog", @tagName(k.list));
            try c.field("bits", bitsOf(k.int));
            try c.field("fourcc", k.fourcc);
        },
        .ref => |r| {
            try c.field("kind", "row");
            try c.field("table", @tagName(r.table));
            try c.field("optional", r.nullable);
        },
        .run => |t| {
            try c.field("kind", "run");
            try c.field("table", @tagName(t));
        },
        .span => |kind| {
            try c.field("kind", "span");
            try c.field("span", @tagName(kind));
        },
        .array => |a| {
            try c.field("kind", "array");
            try j.objectField("element");
            try writeType(c, a.element);
            try c.field("names", a.names);
        },
        .int => {
            try c.field("kind", "int");
            try c.field("bits", bitsOf(T));
            try c.field("signed", @typeInfo(T).int.signedness == .signed);
        },
        .pointer => |p| {
            try c.field("kind", "pointer");
            try c.field("nullable", p.nullable);
            try c.field("const", p.@"const");
            try c.field("many", p.many);
            try j.objectField("to");
            try writeType(c, p.child);
        },
        .enumeration, .scalar, .flags, .@"struct", .handle => {
            const n = comptime c_api.nameOf(T) orelse @compileError("gen_api/json.zig has no type for " ++ @typeName(T));
            try c.field("kind", switch (comptime gen.kindOf(n)) {
                .@"enum" => "enum",
                .flags => "flags",
                .@"struct" => "struct",
                .handle => "handle",
                else => @compileError("no type kind for " ++ n),
            });
            try c.field("name", comptime gen.jsonName(n));
        },
    }
    switch (form) {
        .run, .array, .untyped => {},
        else => try c.field("c_type", try gen.cType(c.g.arena, T)),
    }
    try j.endObject();
}

fn indexCount(F: type) usize {
    return switch (declarations.formOf(F)) {
        .array => |a| a.names.len,
        else => 1,
    };
}

fn contains(list: []const [:0]const u8, name: []const u8) bool {
    for (list) |x| if (std.mem.eql(u8, x, name)) return true;
    return false;
}

fn writeFields(c: Ctx, comptime owner: []const u8, S: type, comptime meta: ?declarations.Entry) !void {
    const j = c.j;
    const info = @typeInfo(S).@"struct";
    try j.objectField("fields");
    try j.beginArray();
    comptime var index: usize = 0;
    inline for (info.field_names, info.field_types) |f, F| {
        try j.beginObject();
        try c.field("name", f);
        try c.field("offset", @offsetOf(S, f));
        try c.field("size", @sizeOf(F));
        try j.objectField("type");
        try writeType(c, F);
        try c.doc(owner ++ "." ++ f);
        if (meta) |m| {
            try c.field("index", index);
            if (comptime declarations.formOf(F) == .array) {
                var ix: [indexCount(F)]usize = undefined;
                for (&ix, 0..) |*x, k| x.* = index + k;
                try c.field("indices", ix);
            }
            try c.field("sorted", contains(m.sorted, f));
            try c.field("role_unknown", contains(m.role_unknown, f));
            inline for (m.select) |sel| {
                if (comptime std.mem.eql(u8, sel.field, f)) try writeSelector(c, S, sel);
            }
        }
        index += comptime indexCount(F);
        try j.endObject();
    }
    try j.endArray();
}

fn writeMeaning(c: Ctx, is: schema.Selection.Meaning) !void {
    try c.j.beginObject();
    try c.field("kind", if (is == .code_in) "code" else @tagName(is));
    switch (is) {
        .row, .rows => |t| try c.field("table", @tagName(t)),
        .code => |l| try c.field("catalog", @tagName(l)),
        .code_in => |k| {
            try c.field("catalog", @tagName(k.list));
            try c.field("next_part", k.next);
        },
        else => {},
    }
    try c.j.endObject();
}

fn whenName(S: type, comptime by: []const u8, value: u32) ?[]const u8 {
    const B = @FieldType(S, by);
    if (B == Table) return if (std.enums.fromInt(Table, value)) |t| @tagName(t) else null;
    if (comptime declarations.formOf(B) == .boolean) return if (value == 1) "true" else "false";
    switch (@typeInfo(B)) {
        .@"enum" => |e| inline for (e.field_names, e.field_values) |n, v| if (v == value) return n,
        .@"struct" => |s| inline for (s.field_names, s.field_types) |n, T| if (T == bool and (@as(u64, 1) << @bitOffsetOf(B, n)) == value) return n,
        else => {},
    }
    return null;
}

fn writeSelector(c: Ctx, S: type, comptime sel: schema.Selection) !void {
    const j = c.j;
    try j.objectField("selector");
    try j.beginObject();
    try c.field("field", sel.by);
    try j.objectField("cases");
    try j.beginArray();
    inline for (sel.cases) |cs| {
        try j.beginObject();
        try c.field("value", cs.value);
        try c.field("mask", cs.mask);
        try c.field("when", whenName(S, sel.by, cs.value));
        try j.objectField("also");
        if (cs.also) |a| {
            try j.beginObject();
            try c.field("field", a.field);
            try c.field("value", a.value);
            try c.field("mask", a.mask);
            try c.field("when", whenName(S, a.field, a.value));
            try j.endObject();
        } else try j.write(null);
        try j.objectField("is");
        try writeMeaning(c, cs.is);
        try j.endObject();
    }
    try j.endArray();
    try c.field("otherwise", @tagName(sel.otherwise));
    try j.endObject();
}

fn writeEnum(c: Ctx, comptime name: []const u8) !void {
    const T: type = gen.declared(name);
    const j = c.j;
    const info = @typeInfo(T).@"enum";
    try j.beginObject();
    try c.field("name", comptime gen.jsonName(name));
    try c.field("c_name", name);
    try c.doc(name);
    try j.objectField("backing");
    try writeType(c, info.tag_type);
    try c.field("open", info.mode == .nonexhaustive);
    const prefix = try gen.enumPrefix(c.g.arena, name);
    try c.field("c_prefix", prefix);
    try j.objectField("values");
    try j.beginArray();
    inline for (info.field_names, info.field_values) |f, v| {
        try j.beginObject();
        try c.field("name", f);
        try c.field("c_name", try c.g.arena.print("{s}{s}", .{ prefix, try gen.upper(c.g.arena, f) }));
        try c.field("value", v);
        if (T == Table) {
            try c.doc(comptime c_api.nameOf(declarations.of(@field(Table, f)).row).?);
        } else try c.doc(name ++ "." ++ f);
        try c.field("role_unknown", gen.roleUnknown(T, f));
        if (T == internal.lw.Deviation.Rule) {
            const t = @field(internal.lw.Deviation.Rule.tables, f);
            try c.field("table", if (t) |x| @tagName(x) else null);
        }
        try j.endObject();
    }
    try j.endArray();
    try j.endObject();
}

fn writeFlags(c: Ctx, comptime name: []const u8) !void {
    const T: type = gen.declared(name);
    const j = c.j;
    const info = @typeInfo(T).@"struct";
    try j.beginObject();
    try c.field("name", comptime gen.jsonName(name));
    try c.field("c_name", name);
    try c.doc(name);
    try j.objectField("backing");
    try writeType(c, info.backing_integer.?);
    const prefix = try gen.flagPrefix(c.g.arena, name);
    try c.field("c_prefix", prefix);
    try j.objectField("bits");
    try j.beginArray();
    inline for (info.field_names, info.field_types) |f, F| {
        if (F == bool) try writeBit(c, name, T, prefix, f, @bitOffsetOf(T, f), null);
    }
    inline for (info.decl_names) |d| {
        if (@TypeOf(@field(T, d)) == std.meta.FieldEnum(T)) {
            const target = @tagName(@field(T, d));
            try writeBit(c, name, T, prefix, d, @bitOffsetOf(T, target), target);
        }
    }
    try j.endArray();
    try j.endObject();
}

fn writeBit(c: Ctx, comptime name: []const u8, T: type, prefix: []const u8, comptime f: []const u8, bit: u16, alias: ?[]const u8) !void {
    const j = c.j;
    try j.beginObject();
    try c.field("name", f);
    try c.field("c_name", try c.g.arena.print("{s}{s}", .{ prefix, try gen.upper(c.g.arena, f) }));
    try c.field("bit", bit);
    try c.field("mask", @as(u64, 1) << @intCast(bit));
    try c.doc(name ++ "." ++ f);
    try c.field("role_unknown", gen.roleUnknown(T, f));
    try c.field("alias_of", alias);
    try j.endObject();
}

fn writeStruct(c: Ctx, comptime name: []const u8) !void {
    const S: type = gen.declared(name);
    try c.j.beginObject();
    try c.field("name", comptime gen.jsonName(name));
    try c.field("c_name", name);
    try c.doc(name);
    try c.field("size", @sizeOf(S));
    try c.field("align", @alignOf(S));
    try writeFields(c, name, S, null);
    try c.j.endObject();
}

fn writeTable(c: Ctx, comptime t: Table) !void {
    const m = comptime declarations.of(t);
    const j = c.j;
    const row_name = comptime c_api.nameOf(m.row).?;
    try j.beginObject();
    try c.field("name", @tagName(t));
    try c.field("id", @backingInt(t));
    try c.field("c_enum", try c.g.arena.print("LW_T_{s}", .{try gen.upper(c.g.arena, @tagName(t))}));
    try c.doc(row_name);
    try c.field("layer", if (m.stored) "stored" else "derived");
    try c.field("row", comptime gen.jsonName(row_name));
    try c.field("row_c_name", row_name);
    try c.field("row_size", @sizeOf(m.row));
    try c.field("sorted", m.sorted);
    try c.field("placed_fields", m.placed_fields);
    try c.field("types_in", @tagName(m.types_in));
    try writeFields(c, row_name, m.row, m);
    try j.endObject();
}

fn writeFunction(c: Ctx, comptime name: []const u8) !void {
    const v = @field(c_api.signatures, name);
    const info = @typeInfo(@TypeOf(@field(c_api, name))).@"fn";
    const j = c.j;
    const names = c.g.docs.params.get(name) orelse return error.NoParameterNames;
    try j.beginObject();
    try c.field("name", name);
    try c.field("c_name", name);
    try c.doc(name);
    try j.objectField("returns");
    try writeType(c, info.return_type.?);
    try j.objectField("params");
    try j.beginArray();
    inline for (info.param_types, 0..) |P, i| {
        try j.beginObject();
        try c.field("name", names[i]);
        try j.objectField("type");
        try writeType(c, P.?);
        const role = v.roles[i];
        try c.field("role", switch (role) {
            .length_of => "length",
            .capacity_of => "capacity",
            else => @tagName(role),
        });
        switch (role) {
            .length_of, .capacity_of => |of| try c.field("of", names[of]),
            else => {},
        }
        try c.field("null_on_failure", comptime role == .out and handleOut(P.?));
        try j.endObject();
    }
    try j.endArray();
    try j.objectField("statuses");
    try j.beginArray();
    for (v.statuses) |s| try j.write(@tagName(s));
    try j.endArray();
    try j.endObject();
}

fn tableNameOf(comptime name: []const u8) []const u8 {
    @setEvalBranchQuota(100_000);
    for (declarations.all) |m| if (m.row == gen.declared(name)) return @tagName(m.table);
    unreachable;
}

fn writeSimple(c: Ctx, comptime name: []const u8, comptime kind: []const u8) !void {
    const j = c.j;
    try j.beginObject();
    try c.field("name", comptime gen.jsonName(name));
    if (comptime std.mem.eql(u8, kind, "heading")) {
        const d = c.g.doc(name);
        const nl = std.mem.findScalar(u8, d, '\n') orelse d.len;
        try c.field("title", d[0..nl]);
        try c.field("body", try gen.softText(c.g.arena, std.mem.trimStart(u8, d[nl..], "\n")));
    } else {
        const c_name = if (comptime std.mem.eql(u8, kind, "constant")) try gen.upper(c.g.arena, name) else name;
        try c.field("c_name", c_name);
        try c.doc(name);
        if (comptime std.mem.eql(u8, kind, "constant")) {
            const v = gen.declared(name);
            try j.objectField("type");
            try writeType(c, @TypeOf(v));
            try c.field("value", v);
        } else if (comptime std.mem.eql(u8, kind, "scalar")) {
            try j.objectField("type");
            try writeType(c, gen.declared(name));
        }
    }
    try j.endObject();
}

fn handleOut(P: type) bool {
    const Outer = @typeInfo(@typeInfo(P).optional.child).pointer.child;
    return @typeInfo(Outer) == .optional and declarations.formOf(@typeInfo(@typeInfo(Outer).optional.child).pointer.child) == .handle;
}

/// DRAFT: Writes the description of the declarations `g` holds the docs of: one member per line at the
/// top and in each table, an object whose members hold no list of objects on one line.
pub fn write(g: *gen.Gen) !void {
    var raw: std.Io.Writer.Allocating = .init(g.arena);
    const out = g.out;
    g.out = &raw.writer;
    try writeMinified(g);
    g.out = out;
    const value = try std.json.parseFromSliceLeaky(std.json.Value, g.arena, raw.written(), .{});
    try layout(out, value, 0);
    try out.writeByte('\n');
}

fn holdsObjects(v: std.json.Value) bool {
    return switch (v) {
        .array => |a| for (a.items) |x| {
            if (x == .object or holdsObjects(x)) break true;
        } else false,
        .object => |o| for (o.values()) |x| {
            if (x == .array and holdsObjects(x)) break true;
        } else false,
        else => false,
    };
}

fn layout(out: *std.Io.Writer, v: std.json.Value, depth: usize) !void {
    if (!holdsObjects(v)) return std.json.Stringify.value(v, .{}, out);
    switch (v) {
        .array => |a| {
            try out.writeAll("[\n");
            for (a.items, 0..) |x, i| {
                try out.splatByteAll(' ', depth + 1);
                try layout(out, x, depth + 1);
                try out.writeAll(if (i + 1 == a.items.len) "\n" else ",\n");
            }
            try out.splatByteAll(' ', depth);
            try out.writeAll("]");
        },
        .object => |o| {
            try out.writeAll("{\n");
            for (o.keys(), o.values(), 0..) |k, x, i| {
                try out.splatByteAll(' ', depth + 1);
                try std.json.Stringify.value(k, .{}, out);
                try out.writeAll(": ");
                try layout(out, x, depth + 1);
                try out.writeAll(if (i + 1 == o.count()) "\n" else ",\n");
            }
            try out.splatByteAll(' ', depth);
            try out.writeAll("}");
        },
        else => unreachable,
    }
}

fn writeMinified(g: *gen.Gen) !void {
    var j: Json = .{ .writer = g.out, .options = .{} };
    const c: Ctx = .{ .g = g, .j = &j };
    try j.beginObject();
    try c.field("format", "labwright_rsrc description");
    try c.field("library", "labwright_rsrc");
    try c.field("c_header", gen.c_header);
    try c.docText(g.docs.module);
    try j.objectField("order");
    try j.beginArray();
    inline for (gen.order) |name| {
        const kind = comptime gen.kindOf(name);
        try j.beginObject();
        try c.field("kind", @tagName(kind));
        try c.field("name", comptime if (kind == .table) tableNameOf(name) else gen.jsonName(name));
        try j.endObject();
    }
    try j.endArray();
    inline for (.{ "heading", "constant", "handle", "scalar", "enum", "flags", "struct" }, .{ "headings", "constants", "handles", "scalars", "enums", "flags", "structs" }) |kind_name, key| {
        try j.objectField(key);
        try j.beginArray();
        inline for (gen.order) |name| {
            if (comptime std.mem.eql(u8, @tagName(gen.kindOf(name)), kind_name)) {
                if (comptime std.mem.eql(u8, kind_name, "enum")) try writeEnum(c, name) else if (comptime std.mem.eql(u8, kind_name, "flags")) try writeFlags(c, name) else if (comptime std.mem.eql(u8, kind_name, "struct")) try writeStruct(c, name) else try writeSimple(c, name, kind_name);
            }
        }
        try j.endArray();
    }
    try j.objectField("tables");
    try j.beginArray();
    inline for (@typeInfo(Table).@"enum".field_names) |t| try writeTable(c, @field(Table, t));
    try j.endArray();
    try j.objectField("functions");
    try j.beginArray();
    inline for (gen.order) |name| {
        if (comptime gen.kindOf(name) == .function) try writeFunction(c, name);
    }
    try j.endArray();
    try j.endObject();
    try g.out.writeByte('\n');
}
