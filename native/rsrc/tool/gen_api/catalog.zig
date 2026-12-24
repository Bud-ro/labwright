//! DRAFT: Writes the catalog, every list of `lw.catalog` with its rows as the build compiles them, as
//! JSON: one object, "format": "labwright_rsrc catalog", and "lists", one member per list with "key"
//! (the fields that name a row, part 1 first), "fields" (each "name" and "type", a type as the
//! description writes it or {"kind": "text"} or {"kind": "bool"}) and "rows", one per line, each field
//! by name: a text as a string, an enumeration's value or a table by its name, a key or a fourcc as its
//! integer and an array as an array.

const gen = @import("../gen_api.zig");
const internal = @import("labwright_rsrc_internal");
const json = @import("json.zig");
const std = @import("std");
const declarations = internal.declarations;
const lw = internal.lw;
const List = lw.catalog.List;

fn Row(comptime l: List) type {
    return @typeInfo(@TypeOf(@field(lw.catalog, @tagName(l)))).pointer.child;
}

fn writeType(g: *gen.Gen, F: type) !void {
    var j: std.json.Stringify = .{ .writer = g.out };
    const c: json.Ctx = .{ .g = g, .j = &j };
    if (F == []const u8 or F == bool) {
        try j.beginObject();
        try c.field("kind", if (F == bool) "bool" else "text");
        try j.endObject();
    } else try json.writeType(c, F);
}

fn writeValue(out: *std.Io.Writer, v: anytype) !void {
    const F = @TypeOf(v);
    if (F == []const u8) return std.json.Stringify.value(v, .{}, out);
    if (F == bool) return out.print("{}", .{v});
    switch (comptime declarations.formOf(F)) {
        .enumeration, .table => try out.print("\"{s}\"", .{if (std.enums.tagName(F, v)) |n| n else "?"}),
        .key, .fourcc => try out.print("{d}", .{@backingInt(v)}),
        .int => try out.print("{d}", .{v}),
        .array => |a| {
            try out.writeAll("[");
            inline for (a.names, 0..) |n, i| try out.print("{s}{d}", .{ if (i == 0) "" else ", ", @field(v, n) });
            try out.writeAll("]");
        },
        else => @compileError("a catalog row holds no " ++ @typeName(F)),
    }
}

pub fn write(g: *gen.Gen) !void {
    const out = g.out;
    try out.writeAll("{\n \"format\": \"labwright_rsrc catalog\",\n \"lists\": {\n");
    const lists = comptime std.enums.values(List);
    inline for (lists, 0..) |l, k| {
        const info = @typeInfo(Row(l)).@"struct";
        const rows = @field(lw.catalog, @tagName(l));
        try out.print("  \"{s}\": {{\n   \"key\": ", .{@tagName(l)});
        try std.json.Stringify.value(Row(l).key_fields, .{}, out);
        try out.writeAll(",\n   \"fields\": [\n");
        inline for (info.field_names, info.field_types, 0..) |f, F, i| {
            try out.print("    {{\"name\":\"{s}\",\"type\":", .{f});
            try writeType(g, F);
            try out.writeAll(if (i + 1 == info.field_names.len) "}\n" else "},\n");
        }
        try out.writeAll("   ],\n   \"rows\": [\n");
        for (rows, 0..) |row, i| {
            try out.writeAll("    {");
            inline for (info.field_names, 0..) |f, n| {
                try out.print("{s}\"{s}\": ", .{ if (n == 0) "" else ", ", f });
                try writeValue(out, @field(row, f));
            }
            try out.writeAll(if (i + 1 == rows.len) "}\n" else "},\n");
        }
        try out.writeAll(if (k + 1 == lists.len) "   ]\n  }\n" else "   ]\n  },\n");
    }
    try out.writeAll(" }\n}\n");
}
