//! DRAFT: Writes the catalog as JSON: one object, "enums", the enumerations only the catalog's fields
//! hold, as the description writes them, and "lists", every list of `lw.catalog`
//! that a key names the rows of: "key" (the fields that name a row, part 1 first), "fields" as the
//! description writes a struct's, and "rows", one per line, each field by name: a text as a string, an
//! enumeration's value or a table by its name, and a key, a fourcc or an integer as its integer.

// TODO: Isn't static data like this expose-able from the C ABI? Why can't consumers just read
// the catalog directly?? Then all we'd need to do is create equivalent C typedefs for them.

const gen = @import("../gen_api.zig");
const internal = @import("labwright_rsrc_internal");
const json = @import("json.zig");
const std = @import("std");
const lw = internal.lw;
const Json = std.json.Stringify;

// TODO: Open/close scopes so that `begin[X]` and `end[X]` can be visually matched up (unless they're 2 lines away in which case leave it)
pub fn write(g: *gen.Gen) !void {
    var j: Json = .{ .writer = g.out, .options = .{ .whitespace = .indent_1 } };
    const c: json.Ctx = .{ .g = g, .j = &j };
    try j.beginObject();
    try j.objectField("enums");
    try j.beginArray();
    inline for (gen.catalog_enums) |T| try json.writeEnum(c, comptime gen.nameOf(T).?, T);
    try j.endArray();
    try j.objectField("lists");
    try j.beginObject();
    inline for (comptime std.enums.values(lw.catalog.List)) |l| {
        const R = gen.CatalogRow(l);
        if (comptime R.key_fields.len == 0) continue;
        try j.objectField(@tagName(l));
        try j.beginObject();
        try c.field("key", R.key_fields);
        try json.writeFields(c, "", R, null);
        try j.objectField("rows");
        try j.beginArray();
        for (@field(lw.catalog, @tagName(l))) |row| {
            try j.beginWriteRaw();
            try Json.value(row, .{}, g.out);
            j.endWriteRaw();
        }
        try j.endArray();
        try j.endObject();
    }
    try j.endObject();
    try j.endObject();
    try g.out.writeByte('\n');
}
