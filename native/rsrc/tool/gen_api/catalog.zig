//! DRAFT: Writes the catalog, every list of `lw.catalog` that a key names the rows of, with its rows as
//! the build compiles them, as JSON: one object, "format": "labwright_rsrc catalog", and "lists", one
//! member per list with "key" (the fields that name a row, part 1 first), "fields" (each "name" and
//! "type", a type as the description writes it or {"kind": "text"}) and "rows", one per line, each
//! field by name: a text as a string, an enumeration's value or a table by its name, and a key, a
//! fourcc or an integer as its integer.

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
    if (F == []const u8) {
        try j.beginObject();
        try c.field("kind", "text");
        try j.endObject();
    } else try json.writeType(c, F);
}

fn writeValue(out: *std.Io.Writer, v: anytype) !void {
    const F = @TypeOf(v);
    if (F == []const u8) return std.json.Stringify.value(v, .{}, out);
    switch (comptime declarations.formOf(F)) {
        .enumeration, .table => try out.print("\"{s}\"", .{if (std.enums.tagName(F, v)) |n| n else "?"}),
        .key, .fourcc => try out.print("{d}", .{@backingInt(v)}),
        .int => try out.print("{d}", .{v}),
        else => @compileError("a catalog row holds no " ++ @typeName(F)),
    }
}

pub fn write(g: *gen.Gen) !void {
    const out = g.out;
    try out.writeAll("{\n \"format\": \"labwright_rsrc catalog\",\n \"lists\": {");
    var sep: []const u8 = "\n";
    inline for (comptime std.enums.values(List)) |l| {
        if (comptime Row(l).key_fields.len == 0) continue;
        const info = @typeInfo(Row(l)).@"struct";
        const rows = @field(lw.catalog, @tagName(l));
        try out.print("{s}  \"{s}\": {{\n   \"key\": ", .{ sep, @tagName(l) });
        sep = ",\n";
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
        try out.writeAll("   ]\n  }");
    }
    try out.writeAll("\n }\n}\n");
}
