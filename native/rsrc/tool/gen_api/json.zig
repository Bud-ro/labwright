//! DRAFT: Writes the description, what a binding generator reads of the C interface, as JSON: one object.
//!   - "format": "labwright_rsrc description".
//!   - "order": the enums and sets of flags in header order, each as {"name"}.
//!   - "constants", "handles", "enums", "flags", "structs", "tables", "functions": the declarations of
//!     each kind. A constant gives "c_name", "doc" and "value"; a handle "name". A "name" is the
//!     PascalCase of the C name less `lw_`, but a table's is its own name. A doc is {"summary", "body"}:
//!     the first sentence, then the rest, where "\n\n" parts paragraphs and "\n" starts an item of a list.
//!   - A type is an object whose "kind" is one of: "int" (bits, signed, c_type); "float" (bits); "bool";
//!     "nullable" (bits: all ones is no value); "reserved" (bits: zero); "fourcc"; "float_bits" (a
//!     float's bits in a u32); "version_word"; "type_index"; "top_position"; "key" (catalog, fourcc: a
//!     key of the catalog list of that name); "enum" (name, c_type); "flags" (name); "table" (c_type: the
//!     u16 number of a table); "row" (table); "any_row" (a u32 row of the table that another field
//!     names); "run" (table: a u32 first row and a u32 count); "span" (a u32 offset and a u32 length in
//!     the document's pool); "array" (element, names: one element per name); "struct" (c_type); "handle"
//!     (name); "pointer" (to); "rows" (the rows of a table a function hands out); "void".
//!   - An enum: "name", "c_name", "backing" an int type, "open" when a field may hold values it does not
//!     name, and "values", each with "name", "value", "doc" and "role_unknown".
//!   - A set of flags: "name", "c_name", "backing" and "bits", each with "name", "mask", "doc" and
//!     "role_unknown".
//!   - A struct: "name", "c_name" and "fields", each with "name" and "type".
//!   - A table: "name", "id" its lw_table value, "doc", "layer" (stored or derived), "row_c_name",
//!     "row_size" and "fields", each with "name", "offset", "size", "type", "doc", "sorted" (the rows
//!     ascend by it) and "role_unknown".
//!   - A function: "c_name", "returns" a type and "params", each with "name" and "type".

const internal = @import("labwright_rsrc_internal");
const declarations = internal.declarations;
const std = @import("std");
const c_api = internal.c;
const gen = @import("../gen_api.zig");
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
        try c.j.objectField("doc");
        const text = try gen.softText(c.g.arena, c.g.doc(key));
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
        .void, .fourcc, .float_bits, .version_word, .type_index, .top_position, .any_row, .span => try c.field("kind", @tagName(form)),
        .untyped => try c.field("kind", "rows"),
        .boolean => try c.field("kind", "bool"),
        .table => {
            try c.field("kind", "table");
            try c.field("c_type", "lw_table");
        },
        .float => {
            try c.field("kind", "float");
            try c.field("bits", @bitSizeOf(T));
        },
        .nullable, .reserved => |B| {
            try c.field("kind", @tagName(form));
            try c.field("bits", bitsOf(B));
        },
        .key => |k| {
            try c.field("kind", "key");
            try c.field("catalog", @tagName(k.list));
            try c.field("fourcc", k.fourcc);
        },
        .ref => |r| {
            try c.field("kind", "row");
            try c.field("table", @tagName(r.table));
        },
        .run => |t| {
            try c.field("kind", "run");
            try c.field("table", @tagName(t));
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
            try c.field("c_type", try gen.cType(c.g.arena, T));
        },
        .pointer => |p| {
            try c.field("kind", "pointer");
            try j.objectField("to");
            try writeType(c, p.child);
        },
        .enumeration, .scalar, .flags, .@"struct", .handle => {
            const n = comptime c_api.nameOf(T) orelse @compileError("gen_api/json.zig has no type for " ++ @typeName(T));
            switch (comptime gen.kindOf(n)) {
                .@"enum" => {
                    try c.field("kind", "enum");
                    try c.field("name", comptime gen.jsonName(n));
                    try c.field("c_type", n);
                },
                .flags => {
                    try c.field("kind", "flags");
                    try c.field("name", comptime gen.jsonName(n));
                },
                .@"struct" => {
                    try c.field("kind", "struct");
                    try c.field("c_type", n);
                },
                .handle => {
                    try c.field("kind", "handle");
                    try c.field("name", comptime gen.jsonName(n));
                },
                else => @compileError("no type kind for " ++ n),
            }
        },
    }
    try j.endObject();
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
    inline for (info.field_names, info.field_types) |f, F| {
        try j.beginObject();
        try c.field("name", f);
        if (meta != null) {
            try c.field("offset", @offsetOf(S, f));
            try c.field("size", @sizeOf(F));
        }
        try j.objectField("type");
        try writeType(c, F);
        if (meta) |m| {
            try c.doc(owner ++ "." ++ f);
            try c.field("sorted", contains(m.sorted, f));
            try c.field("role_unknown", contains(m.role_unknown, f));
        }
        try j.endObject();
    }
    try j.endArray();
}

fn writeEnum(c: Ctx, comptime name: []const u8) !void {
    const T: type = gen.declared(name);
    const j = c.j;
    const info = @typeInfo(T).@"enum";
    try j.beginObject();
    try c.field("name", comptime gen.jsonName(name));
    try c.field("c_name", name);
    try j.objectField("backing");
    try writeType(c, info.tag_type);
    try c.field("open", info.mode == .nonexhaustive);
    try j.objectField("values");
    try j.beginArray();
    inline for (info.field_names, info.field_values) |f, v| {
        try j.beginObject();
        try c.field("name", f);
        try c.field("value", v);
        if (T == Table) {
            try c.doc(comptime c_api.nameOf(declarations.of(@field(Table, f)).row).?);
        } else try c.doc(name ++ "." ++ f);
        try c.field("role_unknown", gen.roleUnknown(T, f));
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
    try j.objectField("backing");
    try writeType(c, info.backing_integer.?);
    try j.objectField("bits");
    try j.beginArray();
    inline for (info.field_names, info.field_types) |f, F| {
        if (F == bool) try writeBit(c, name, T, f, @bitOffsetOf(T, f));
    }
    inline for (info.decl_names) |d| {
        if (@TypeOf(@field(T, d)) == std.meta.FieldEnum(T)) try writeBit(c, name, T, d, @bitOffsetOf(T, @tagName(@field(T, d))));
    }
    try j.endArray();
    try j.endObject();
}

fn writeBit(c: Ctx, comptime name: []const u8, T: type, comptime f: []const u8, bit: u16) !void {
    const j = c.j;
    try j.beginObject();
    try c.field("name", f);
    try c.field("mask", @as(u64, 1) << @intCast(bit));
    try c.doc(name ++ "." ++ f);
    try c.field("role_unknown", gen.roleUnknown(T, f));
    try j.endObject();
}

fn writeStruct(c: Ctx, comptime name: []const u8) !void {
    try c.j.beginObject();
    try c.field("name", comptime gen.jsonName(name));
    try c.field("c_name", name);
    try writeFields(c, name, gen.declared(name), null);
    try c.j.endObject();
}

fn writeTable(c: Ctx, comptime t: Table) !void {
    const m = comptime declarations.of(t);
    const j = c.j;
    const row_name = comptime c_api.nameOf(m.row).?;
    try j.beginObject();
    try c.field("name", @tagName(t));
    try c.field("id", @backingInt(t));
    try c.doc(row_name);
    try c.field("layer", if (m.stored) "stored" else "derived");
    try c.field("row_c_name", row_name);
    try c.field("row_size", @sizeOf(m.row));
    try writeFields(c, row_name, m.row, m);
    try j.endObject();
}

fn writeFunction(c: Ctx, comptime name: []const u8) !void {
    const info = @typeInfo(@TypeOf(@field(c_api, name))).@"fn";
    const j = c.j;
    const names = c.g.docs.params.get(name) orelse return error.NoParameterNames;
    try j.beginObject();
    try c.field("c_name", name);
    try j.objectField("returns");
    try writeType(c, info.return_type.?);
    try j.objectField("params");
    try j.beginArray();
    inline for (info.param_types, 0..) |P, i| {
        try j.beginObject();
        try c.field("name", names[i]);
        try j.objectField("type");
        try writeType(c, P.?);
        try j.endObject();
    }
    try j.endArray();
    try j.endObject();
}

fn writeSimple(c: Ctx, comptime name: []const u8, comptime kind: []const u8) !void {
    const j = c.j;
    try j.beginObject();
    if (comptime std.mem.eql(u8, kind, "constant")) {
        try c.field("c_name", try gen.upper(c.g.arena, name));
        try c.doc(name);
        try c.field("value", gen.declared(name));
    } else try c.field("name", comptime gen.jsonName(name));
    try j.endObject();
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
    try j.objectField("order");
    try j.beginArray();
    inline for (gen.order) |name| {
        const kind = comptime gen.kindOf(name);
        if (kind == .@"enum" or kind == .flags) {
            try j.beginObject();
            try c.field("name", comptime gen.jsonName(name));
            try j.endObject();
        }
    }
    try j.endArray();
    inline for (.{ "constant", "handle", "enum", "flags", "struct" }, .{ "constants", "handles", "enums", "flags", "structs" }) |kind_name, key| {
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
