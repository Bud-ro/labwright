const std = @import("std");
const lw = @import("labwright_rsrc");
const api = lw.api;
const pool = lw.internal.catalogue_pool;
const gen = @import("gen_api.zig");
const Table = api.Table;

const sources = .{
    .{ Table.tag, &pool.tags },
    .{ Table.type_code, &pool.type_codes },
    .{ Table.refnum_kind, &pool.refnum_kinds },
    .{ Table.measure_flavor, &pool.measure_flavors },
    .{ Table.class, &pool.classes },
    .{ Table.attribute, &pool.attributes },
    .{ Table.primitive, &pool.primitive_rows },
};

/// Writes the rows of the keyed catalog tables, the library's own data, as the build compiles
/// them: one object per table, its rows one per line, each field by name, a text as a string.
pub fn write(g: *gen.Generator) !void {
    const out = g.out;
    try out.writeAll("{\n \"format\": \"labwright_rsrc catalog\",\n \"version\": 1,\n \"tables\": {\n");
    inline for (sources, 0..) |s, k| {
        const R = api.Row(s[0]);
        try out.print("  \"{s}\": [\n", .{@tagName(s[0])});
        for (s[1], 0..) |row, i| {
            try out.writeAll("   {");
            inline for (@typeInfo(R).@"struct".field_names, 0..) |f, j| {
                if (j != 0) try out.writeAll(", ");
                try out.print("\"{s}\": ", .{f});
                const v = @field(row, f);
                const F = @TypeOf(v);
                if (F == api.table.CatalogText) {
                    try std.json.Stringify.value(pool.bytes[v.at..][0..v.len], .{}, out);
                } else if (comptime @typeInfo(F) == .@"enum" and F != api.TypeCodeKey and F != api.ClassCodeKey and !@hasDecl(F, "fourcc") and @typeInfo(F).@"enum".field_names.len > 1) {
                    try out.print("\"{s}\"", .{if (std.enums.tagName(F, v)) |n| n else "?"});
                } else if (comptime @typeInfo(F) == .@"enum") {
                    try out.print("{d}", .{@backingInt(v)});
                } else try out.print("{d}", .{v});
            }
            try out.writeAll(if (i + 1 == s[1].len) "}\n" else "},\n");
        }
        try out.writeAll(if (k + 1 == sources.len) "  ]\n" else "  ],\n");
    }
    try out.writeAll(" }\n}\n");
}
