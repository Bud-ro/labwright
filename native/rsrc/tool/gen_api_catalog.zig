const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const api = lw.api;
const pool = internal.catalog.pool;
const gen = @import("gen_api.zig");
const Table = api.Table;

const keyed = blk: {
    var out: [pool.sources.len]Table = undefined;
    var n = 0;
    for (pool.sources) |s| {
        if (api.metaOf(s[0]).key.len == 0) continue;
        out[n] = s[0];
        n += 1;
    }
    break :blk out[0..n].*;
};

/// DRAFT: Writes the rows of the keyed catalog tables, the library's own data, as the build compiles
/// them: one object per table, its rows one per line, each field by name, a text as a string.
pub fn write(g: *gen.Generator) !void {
    const out = g.out;
    try out.writeAll("{\n \"format\": \"labwright_rsrc catalog\",\n \"tables\": {\n");
    inline for (keyed, 0..) |t, k| {
        const R = api.Row(t);
        const rows = pool.rows(t);
        try out.print("  \"{s}\": [\n", .{@tagName(t)});
        for (rows, 0..) |row, i| {
            try out.writeAll("   {");
            inline for (@typeInfo(R).@"struct".field_names, 0..) |f, j| {
                if (j != 0) try out.writeAll(", ");
                try out.print("\"{s}\": ", .{f});
                const v = @field(row, f);
                const F = @TypeOf(v);
                switch (comptime gen.helpers.formOfType(F)) {
                    .span => try std.json.Stringify.value(pool.bytes[v.at..][0..v.len], .{}, out),
                    .enumeration, .table => try out.print("\"{s}\"", .{if (std.enums.tagName(F, v)) |n| n else "?"}),
                    .key, .ref, .nullable, .reserved, .scalar, .fourcc, .float_bits, .version_word, .type_index, .top_position, .any_row => try out.print("{d}", .{@backingInt(v)}),
                    .int, .float, .boolean, .flags => try out.print("{d}", .{v}),
                    .void, .untyped, .run, .array, .@"struct", .handle, .pointer => @compileError("a catalog row holds no " ++ @typeName(F)),
                }
            }
            try out.writeAll(if (i + 1 == rows.len) "}\n" else "},\n");
        }
        try out.writeAll(if (k + 1 == keyed.len) "  ]\n" else "  ],\n");
    }
    try out.writeAll(" }\n}\n");
}
