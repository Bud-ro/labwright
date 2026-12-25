//! DRAFT: Writes the description, what a binding generator reads of the C interface, as JSON: one object.
//!   - "constants", "handles", "enums", "structs", "tables", "functions": the declarations of each kind,
//!     each but a table named by its C name, "c_name". A constant gives "doc" and "value". A doc is a
//!     string, where "\n\n" parts paragraphs and "\n" starts an item of a list.
//!   - A type is an object whose "kind" is one of: "int" (bits, signed); "size" (a size_t); "float"
//!     (bits); "bool"; "nullable" (bits: all ones is no value); "reserved" (bits: zero); "fourcc";
//!     "float_bits" (a float's bits in a u32); "version_word"; "type_index"; "top_position"; "key"
//!     (catalog, fourcc: a key of the catalog list of that name); "enum" and "flags" (c_type); "table"
//!     (bits: the number of a table); "row" (table); "any_row" (a u32 row of the table that another
//!     field names); "run" (table: a u32 first row and a u32 count); "span" (a u32 offset and a u32
//!     length in the document's pool); "array" (element, names: one element per name); "struct" and
//!     "handle" (c_type); "text" (a string of a catalog row); "pointer" (to); "rows" (the rows of a
//!     table a function hands out); "void".
//!   - An enum, in header order: "backing" an int type, "open" when a field may hold values it does
//!     not name, or "flags" for a set of flags, and "values", each with "name", "value" (a flag's
//!     mask), "doc" and "role_unknown". The tables' numbers are the tables' "id". A boolean member
//!     is given only when it is true.
//!   - A struct: "fields", each with "name" and "type".
//!   - A table: "name" (its row struct is `lw_` and the name), "id", "doc", "stored" (false for a
//!     derived table), "row_size" and "fields", each with "name", "offset", "size", "type", "doc",
//!     "sorted" (the rows ascend by it) and "role_unknown".
//!   - A function: "returns" a type and "params", each with "name" and "type".

const internal = @import("labwright_rsrc_internal");
const declarations = internal.declarations;
const std = @import("std");
const c_api = internal.c;
const gen = @import("../gen_api.zig");
const Table = internal.lw.Table;

const Json = std.json.Stringify;
const Whitespace = @FieldType(Json.Options, "whitespace");

pub const Ctx = struct {
    g: *gen.Gen,
    j: *Json,

    pub fn field(c: Ctx, key: []const u8, v: anytype) !void {
        try c.j.objectField(key);
        try c.j.write(v);
    }

    /// DRAFT: Begins an object, on one line when `flat`; `end` closes it with what `begin` returns.
    fn begin(c: Ctx, flat: bool) !Whitespace {
        const was = c.j.options.whitespace;
        try c.j.beginObject();
        if (flat) c.j.options.whitespace = .minified;
        return was;
    }

    fn end(c: Ctx, was: Whitespace) !void {
        try c.j.endObject();
        c.j.options.whitespace = was;
    }

    fn doc(c: Ctx, key: []const u8) !void {
        try c.field("doc", try gen.softText(c.g.arena, c.g.doc(key)));
    }
};

fn bitsOf(T: type) u16 {
    return @typeInfo(T).int.bits;
}

pub fn writeType(c: Ctx, T: type) !void {
    const j = c.j;
    const form = comptime declarations.formOf(T);
    const was = try c.begin(true);
    switch (form) {
        .void, .fourcc, .float_bits, .version_word, .type_index, .top_position, .any_row, .span => try c.field("kind", @tagName(form)),
        .untyped => try c.field("kind", "rows"),
        .boolean => try c.field("kind", "bool"),
        .table => {
            try c.field("kind", "table");
            try c.field("bits", bitsOf(@typeInfo(Table).@"enum".tag_type));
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
        .int => if (T == usize) try c.field("kind", "size") else {
            try c.field("kind", "int");
            try c.field("bits", bitsOf(T));
            try c.field("signed", @typeInfo(T).int.signedness == .signed);
        },
        .pointer => |p| if (T == []const u8) try c.field("kind", "text") else {
            try c.field("kind", "pointer");
            try j.objectField("to");
            try writeType(c, p.child);
        },
        .enumeration, .flags, .@"struct", .handle => {
            try c.field("kind", if (form == .enumeration) "enum" else @tagName(form));
            try c.field("c_type", comptime gen.nameOf(T) orelse @compileError("gen_api/json.zig has no type for " ++ @typeName(T)));
        },
        .scalar => @compileError("no type kind for " ++ @typeName(T)),
    }
    try c.end(was);
}

fn contains(list: anytype, name: []const u8) bool {
    for (list) |x| if (std.mem.eql(u8, @tagName(x), name)) return true;
    return false;
}

pub fn writeFields(c: Ctx, comptime owner: []const u8, S: type, comptime meta: ?declarations.Entry) !void {
    const info = @typeInfo(S).@"struct";
    try c.j.objectField("fields");
    try c.j.beginArray();
    inline for (info.field_names, info.field_types) |f, F| {
        const was = try c.begin(true);
        try c.field("name", f);
        if (meta != null) {
            try c.field("offset", @offsetOf(S, f));
            try c.field("size", @sizeOf(F));
        }
        try c.j.objectField("type");
        try writeType(c, F);
        if (meta) |m| {
            try c.doc(owner ++ "." ++ f);
            if (contains(m.row.meta.sorted, f)) try c.field("sorted", true);
            if (contains(m.row.meta.role_unknown, f)) try c.field("role_unknown", true);
        }
        try c.end(was);
    }
    try c.j.endArray();
}

/// DRAFT: Writes the enumeration or the set of flags `T`, whose C name is `name`.
pub fn writeEnum(c: Ctx, comptime name: []const u8, T: type) !void {
    const flags = @typeInfo(T) == .@"struct";
    const was = try c.begin(false);
    try c.field("c_name", name);
    try c.j.objectField("backing");
    try writeType(c, if (flags) @typeInfo(T).@"struct".backing_integer.? else @typeInfo(T).@"enum".tag_type);
    if (flags) try c.field("flags", true) else if (@typeInfo(T).@"enum".mode == .nonexhaustive) try c.field("open", true);
    try c.j.objectField("values");
    try c.j.beginArray();
    if (flags) {
        const info = @typeInfo(T).@"struct";
        inline for (info.field_names, info.field_types) |f, F| {
            if (F == bool) try writeValue(c, name, T, f, @as(u64, 1) << @bitOffsetOf(T, f));
        }
        inline for (info.decl_names) |d| {
            if (@TypeOf(@field(T, d)) == std.meta.FieldEnum(T)) try writeValue(c, name, T, d, @as(u64, 1) << @bitOffsetOf(T, @tagName(@field(T, d))));
        }
    } else inline for (@typeInfo(T).@"enum".field_names, @typeInfo(T).@"enum".field_values) |f, v| try writeValue(c, name, T, f, v);
    try c.j.endArray();
    try c.end(was);
}

fn writeValue(c: Ctx, comptime name: []const u8, T: type, comptime f: []const u8, v: anytype) !void {
    const was = try c.begin(true);
    try c.field("name", f);
    try c.field("value", v);
    try c.doc(name ++ "." ++ f);
    if (gen.roleUnknown(T, f)) try c.field("role_unknown", true);
    try c.end(was);
}

fn writeTable(c: Ctx, comptime t: Table) !void {
    const m = comptime declarations.of(t);
    const was = try c.begin(false);
    try c.field("name", @tagName(t));
    try c.field("id", @backingInt(t));
    try c.doc("lw_" ++ @tagName(t));
    try c.field("stored", m.stored);
    try c.field("row_size", @sizeOf(m.row));
    try writeFields(c, "lw_" ++ @tagName(t), m.row, m);
    try c.end(was);
}

fn writeFunction(c: Ctx, comptime name: []const u8) !void {
    const info = @typeInfo(@TypeOf(@field(c_api, name))).@"fn";
    const names = c.g.docs.params.get(name) orelse return error.NoParameterNames;
    const was = try c.begin(info.param_types.len == 0);
    try c.field("c_name", name);
    try c.j.objectField("returns");
    try writeType(c, info.return_type.?);
    try c.j.objectField("params");
    try c.j.beginArray();
    inline for (info.param_types, 0..) |P, i| {
        const param = try c.begin(true);
        try c.field("name", names[i]);
        try c.j.objectField("type");
        try writeType(c, P.?);
        try c.end(param);
    }
    try c.j.endArray();
    try c.end(was);
}

/// DRAFT: Writes the description of the declarations `g` holds the docs of: one member per line at the
/// top and in each table, an object whose members hold no list of objects on one line.
pub fn write(g: *gen.Gen) !void {
    var j: Json = .{ .writer = g.out, .options = .{ .whitespace = .indent_1 } };
    const c: Ctx = .{ .g = g, .j = &j };
    try j.beginObject();
    inline for (.{ "constants", "handles", "enums", "structs", "functions" }) |key| {
        try j.objectField(key);
        try j.beginArray();
        inline for (gen.entries) |name| if (comptime std.mem.eql(u8, sectionOf(name), key)) switch (comptime gen.kindOf(name)) {
            .constant => {
                const was = try c.begin(true);
                try c.field("c_name", try gen.upper(g.arena, name));
                try c.doc(name);
                try c.field("value", gen.declared(name));
                try c.end(was);
            },
            .handle => {
                const was = try c.begin(true);
                try c.field("c_name", name);
                try c.end(was);
            },
            .@"enum", .flags => try writeEnum(c, name, gen.declared(name)),
            .@"struct" => {
                const was = try c.begin(false);
                try c.field("c_name", name);
                try writeFields(c, name, gen.declared(name), null);
                try c.end(was);
            },
            .function => try writeFunction(c, name),
            else => comptime unreachable,
        };
        try j.endArray();
    }
    try j.objectField("tables");
    try j.beginArray();
    inline for (@typeInfo(Table).@"enum".field_names) |t| try writeTable(c, @field(Table, t));
    try j.endArray();
    try j.endObject();
    try g.out.writeByte('\n');
}

/// DRAFT: The member of the description that lists entry `name` of `c.zig`; empty for none.
fn sectionOf(comptime name: []const u8) []const u8 {
    return switch (gen.kindOf(name)) {
        .constant => "constants",
        .handle => "handles",
        .@"enum", .flags => if (gen.declared(name) == Table) "" else "enums",
        .@"struct" => "structs",
        .function => "functions",
        .heading, .scalar, .table, .skip => "",
    };
}
