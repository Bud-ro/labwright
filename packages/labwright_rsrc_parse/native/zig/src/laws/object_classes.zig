const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const heap = lw.heap;
const t = lw.tables;

pub const name = "object_classes";
pub const holds_instance_files = true;

pub const class_code_count = 1024;

pub const Violation = enum { uncatalogued, wild_bounds };

pub const Classes = std.StaticBitSet(class_code_count);

pub const Row = struct {
    counts: common.Counts(Violation) = .initFill(0),
    seen: std.EnumArray(t.HeapKind, Classes) = .initFill(.empty),
};

pub const empty: Row = .{};

pub const max_coordinate = 200000;

fn namedCodes(comptime Class: type) Classes {
    @setEvalBranchQuota(class_code_count * 8);
    var codes: Classes = .empty;
    for (std.enums.values(Class)) |class| codes.set(class.code());
    return codes;
}

pub const catalogued: std.EnumArray(t.HeapKind, Classes) = .init(.{
    .block_diagram = namedCodes(heap.BdClass),
    .front_panel = namedCodes(heap.FpClass),
});

pub fn isWild(edges: [4]i32) bool {
    for (edges) |edge| {
        if (edge < -max_coordinate or edge > max_coordinate) return true;
    }
    return false;
}

pub fn see(kind: t.HeapKind, classes: []const u16, row: *Row) void {
    for (classes) |class| {
        if (class >= class_code_count or !catalogued.get(kind).isSet(class)) row.counts.getPtr(.uncatalogued).* += 1;
        if (class < class_code_count) row.seen.getPtr(kind).set(class);
    }
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const heaps = tables.heap;
    for (heaps.items(.kind), heaps.items(.objects_first), heaps.items(.objects_count)) |kind, first, count| {
        see(kind, tables.object.items(.class_code)[first..][0..count], row);
    }
    const placed = tables.object_bounds;
    for (placed.items(.abs_bounds_top), placed.items(.abs_bounds_left), placed.items(.abs_bounds_bottom), placed.items(.abs_bounds_right)) |top, left, bottom, right| {
        if (isWild(.{ top, left, bottom, right })) row.counts.getPtr(.wild_bounds).* += 1;
    }
}

pub fn unseen(kind: t.HeapKind, rows: []const Row) Classes {
    var seen: Classes = .empty;
    for (rows) |row| seen.setUnion(row.seen.get(kind));
    return catalogued.get(kind).differenceWith(seen);
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    for (paths, rows) |path, row| {
        inline for (comptime std.enums.values(Violation)) |key| {
            if (row.counts.get(key) != 0) try report.violation(name, @tagName(key), path, row.counts.get(key));
        }
    }
    inline for (comptime std.enums.values(t.HeapKind)) |kind| {
        var missing = unseen(kind, rows).iterator(.{});
        while (missing.next()) |class| report.fail(name, null, "{t} class 0x{x} is catalogued and in no VI", .{ kind, class });
    }
}

test see {
    var row: Row = empty;
    see(.block_diagram, &.{ heap.BdClass.signal.code(), heap.BdClass.constant.code(), 0x3fe, class_code_count }, &row);
    see(.front_panel, &.{heap.FpClass.numeric.code()}, &row);
    try std.testing.expectEqual(2, row.counts.get(.uncatalogued));
    try std.testing.expect(row.seen.get(.block_diagram).isSet(heap.BdClass.signal.code()));
    try std.testing.expect(!row.seen.get(.front_panel).isSet(heap.BdClass.signal.code()));
    const rows = [_]Row{row};
    try std.testing.expect(!unseen(.block_diagram, &rows).isSet(heap.BdClass.signal.code()));
    try std.testing.expect(unseen(.block_diagram, &rows).isSet(heap.BdClass.primitive.code()));
    try std.testing.expect(!unseen(.front_panel, &rows).isSet(heap.FpClass.numeric.code()));
}

test isWild {
    try std.testing.expect(!isWild(.{ -max_coordinate, 0, max_coordinate, 5 }));
    try std.testing.expect(isWild(.{ 0, 0, 0, max_coordinate + 1 }));
    try std.testing.expect(isWild(.{ -max_coordinate - 1, 0, 0, 0 }));
}
