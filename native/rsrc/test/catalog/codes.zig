const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const catalog = lw.catalog;
const Table = lw.Table;

fn find(rows: anytype, comptime field: []const u8, key: anytype) ?@TypeOf(rows[0]) {
    for (rows) |r| if (std.meta.eql(@field(r, field), key)) return r;
    return null;
}

fn expectUnique(rows: anytype, comptime fields: []const []const u8) !void {
    for (rows, 0..) |a, i| for (rows[i + 1 ..]) |b| {
        var same = true;
        inline for (fields) |f| same = same and std.meta.eql(@field(a, f), @field(b, f));
        try testing.expect(!same);
    };
}

test "the key of each keyed list names one row" {
    try expectUnique(catalog.tags, &.{"tag"});
    try expectUnique(catalog.classes, &.{ "code", "heap" });
    try expectUnique(catalog.attributes, &.{ "id", "id_space" });
    try expectUnique(catalog.type_codes, &.{"code"});
    try expectUnique(catalog.refnum_kinds, &.{"code"});
    try expectUnique(catalog.measure_flavors, &.{"code"});
    try expectUnique(catalog.primitives, &.{"id"});
}

test "the lists hold the tags, type codes, refnum kinds and measure flavors the reader names" {
    try testing.expectEqual(Table.type_pool, find(catalog.tags, "tag", lw.fields.Fourcc.of("VCTP")).?.body_table);
    for ([_]u8{ 0x51, 0x71, 0xf1, 0xff }) |code| try testing.expect(find(catalog.type_codes, "code", @as(catalog.TypeCode.Key, @fromBackingInt(code))) != null);
    try testing.expectEqualStrings("class_instance", find(catalog.refnum_kinds, "code", @as(u32, 30)).?.name);
    try testing.expectEqualStrings("time_stamp", find(catalog.measure_flavors, "code", @as(u32, 6)).?.name);
}

const FamilyException = struct { code: u8, reason: []const u8 };

const families_not_known = [_]FamilyException{
    .{ .code = 0x54, .reason = "timestamps, waveforms and digital data share the code; the flavor, a key of the catalog's measure flavors, says which" },
    .{ .code = 0x60, .reason = "a block of bytes; what data it stands for is not yet decoded" },
    .{ .code = 0x62, .reason = "a void block that holds a refnum type; what data it stands for is not yet decoded" },
    .{ .code = 0x63, .reason = "an aligned block that holds another type; what data it stands for is not yet decoded" },
    .{ .code = 0x64, .reason = "a repeated block that holds another type; what data it stands for is not yet decoded" },
    .{ .code = 0x65, .reason = "an alignment marker that holds a pointer type; what data it stands for is not yet decoded" },
    .{ .code = 0x73, .reason = "a set of the one type it holds; its values are not yet decoded" },
    .{ .code = 0x74, .reason = "a map of the two types it holds; its values are not yet decoded" },
    .{ .code = 0x80, .reason = "a pointer of no stated target; what data it stands for is not yet decoded" },
    .{ .code = 0x83, .reason = "a pointer to a type of the pool; what data it stands for is not yet decoded" },
    .{ .code = 0xf2, .reason = "a polymorphic VI's selector; what data it stands for is not yet decoded" },
    .{ .code = 0x51, .reason = "its body is not yet decoded" },
    .{ .code = 0x5e, .reason = "its body is not yet decoded" },
    .{ .code = 0x61, .reason = "its body is not yet decoded" },
    .{ .code = 0xff, .reason = "its body is not yet decoded" },
};

test "a type code is of no family exactly when it is listed with the reason its family is not known" {
    for (catalog.type_codes) |t| {
        const listed = for (families_not_known) |e| {
            if (e.code == @backingInt(t.code)) break true;
        } else false;
        try testing.expectEqual(listed, t.family == .other);
    }
    for (families_not_known) |e| try testing.expect(find(catalog.type_codes, "code", @as(catalog.TypeCode.Key, @fromBackingInt(e.code))) != null);
}
