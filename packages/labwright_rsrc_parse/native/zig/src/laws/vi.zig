const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const Report = @import("report.zig").Report;
const t = lw.tables;

pub const tag_len = 4;

pub const Vi = struct {
    gpa: Allocator,
    path: []const u8,
    bytes: []const u8,
    doc: ?*const lw.Doc,
    status: t.Status,
    detail: u64,
};

pub fn Counts(comptime Key: type) type {
    return std.EnumArray(Key, u32);
}

pub fn Sums(comptime Key: type) type {
    return std.EnumArray(Key, u64);
}

pub fn sum(comptime Key: type, rows: []const Counts(Key)) Sums(Key) {
    var total: Sums(Key) = .initFill(0);
    for (rows) |row| {
        inline for (comptime std.enums.values(Key)) |key| total.getPtr(key).* += row.get(key);
    }
    return total;
}

pub fn pin(comptime Key: type, report: *Report, law: []const u8, paths: []const []const u8, rows: []const Counts(Key), keys: []const Key) Allocator.Error!void {
    for (paths, rows) |path, row| {
        for (keys) |key| {
            if (row.get(key) != 0) try report.violation(law, @tagName(key), path, row.get(key));
        }
    }
}

pub fn fourCc(comptime tag: *const [tag_len]u8) u32 {
    return std.mem.readInt(u32, tag, .big);
}

pub fn tagText(word: u32) [tag_len]u8 {
    var text: [tag_len]u8 = undefined;
    std.mem.writeInt(u32, &text, word, .big);
    return text;
}

pub fn inventory(gpa: Allocator, doc: *const lw.Doc) Allocator.Error![]u32 {
    var tags: std.ArrayList(u32) = .empty;
    errdefer tags.deinit(gpa);
    for (doc.tables.block.items(.tag)) |tag| {
        if (!lw.bytes.allPrintable(&tagText(tag))) break;
        if (std.mem.indexOfScalar(u32, tags.items, tag) == null) try tags.append(gpa, tag);
    }
    return tags.toOwnedSlice(gpa);
}

pub fn sectionId(row: usize) t.SectionId {
    return @fromBackingInt(@intCast(row));
}

pub fn emitted(arena: Allocator, doc: *const lw.Doc, realign: bool, edits: []const lw.Edit) Allocator.Error!?[]u8 {
    return doc.emit(arena, edits, .{ .realign = realign }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return null,
    };
}

pub fn parsed(arena: Allocator, file: []const u8) Allocator.Error!?lw.Doc {
    return lw.Doc.parse(arena, file, .{ .heaps = false }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return null,
    };
}

test inventory {
    const gpa = std.testing.allocator;
    var doc: lw.Doc = .{ .block = &.{}, .tables = .{} };
    var blocks: std.MultiArrayList(t.Block) = .empty;
    defer blocks.deinit(gpa);
    for ([_]u32{ fourCc("LVSR"), fourCc("vers"), fourCc("LVSR"), 7, fourCc("BDHb") }) |tag| {
        try blocks.append(gpa, .{ .tag = tag, .section_count_minus1 = 0, .desc_rel = 0 });
    }
    doc.tables.block = blocks.slice();
    const tags = try inventory(gpa, &doc);
    defer gpa.free(tags);
    try std.testing.expectEqualSlices(u32, &.{ fourCc("LVSR"), fourCc("vers") }, tags);
    try std.testing.expectEqualStrings("vers", &tagText(fourCc("vers")));
}
