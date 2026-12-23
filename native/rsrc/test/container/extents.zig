const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const Table = lw.Table;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const fieldOf = rsrc.fieldOf;
const parseBytes = rsrc.parseBytes;

test "the file header's fields and a declared row's written fields are marked as extents after the row, a text without its length and an empty one not at all" {
    const vers = [_]u8{ 0x08, 0x60, 0x80, 0x00, 0, 0, 3, '8', '.', '6', 0 };
    const image = try (Image{ .sections = &.{.{ .tag = "vers", .payload = &vers }} }).build();
    defer gpa.free(image);
    const d = try parseBytes(image);
    defer d.release();
    const extents = try d.rows(lw.Extent);
    const Want = struct { table: Table, field: []const u8, len: u32, skip: u32 = 0 };
    const header = [_]Want{ .{ .table = .file, .field = "format", .len = 2 }, .{ .table = .file, .field = "kind", .len = 4 }, .{ .table = .file, .field = "creator", .len = 4 } };
    for (header, 1..) |w, k| {
        try testing.expectEqual(w.table, extents[k].table);
        try testing.expectEqual(fieldOf(w.table, w.field), extents[k].field_index);
        try testing.expectEqual(w.len, extents[k].len);
    }
    const fields = [_]Want{ .{ .table = .version, .field = "version", .len = 4 }, .{ .table = .version, .field = "region", .len = 2 }, .{ .table = .version, .field = "version_text", .len = 3, .skip = 1 } };
    var at: usize = 0;
    while (extents[at].table != .version) at += 1;
    try testing.expect(extents[at].field_index == .none);
    try testing.expectEqual(vers.len, extents[at].len);
    var pos = extents[at].at;
    for (fields, at + 1..) |w, k| {
        pos += w.skip;
        try testing.expectEqual(fieldOf(w.table, w.field), extents[k].field_index);
        try testing.expectEqual(pos, extents[k].at);
        try testing.expectEqual(w.len, extents[k].len);
        pos += w.len;
    }
    for (extents[at + 1 + fields.len ..]) |e| try testing.expect(e.table != .version);
}
