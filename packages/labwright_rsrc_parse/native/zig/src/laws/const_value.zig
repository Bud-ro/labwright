const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const heap = lw.heap;
const t = lw.tables;

pub const name = "const_value";
pub const holds_instance_files = true;

pub const Key = enum { records_off_dco, multi_record_constants, bool_non_binary, records };

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const violations = [_]Key{ .records_off_dco, .multi_record_constants, .bool_non_binary };

pub const Value = struct {
    width: t.HeapValueWidth,
    value: u32,
    count: u32 = 1,

    pub fn isNonBinary(first: Value) bool {
        return switch (first.width) {
            .u8, .u16, .u24, .u32 => first.value > 1,
            .none, .flag, .f64, .text, .rect, .counted => false,
        };
    }
};

pub const Records = struct {
    kind: []const t.HeapSpanKind,
    width: []const t.HeapValueWidth,
    id: []const u16,
    object: []const t.OptionalObjectId,
    value: []const u32,
};

pub const Objects = struct {
    first: u32,
    class_code: []const u16,
    parent: []const t.OptionalObjectId,
};

pub fn check(gpa: Allocator, records: Records, objects: Objects, row: *Row) Allocator.Error!void {
    const values = try gpa.alloc(?Value, objects.class_code.len);
    defer gpa.free(values);
    @memset(values, null);
    for (records.kind, records.width, records.id, records.object, records.value) |kind, width, id, owner, value| {
        if (kind != .attribute or id != heap.RawId.const_value.raw() or owner == .none) continue;
        row.getPtr(.records).* += 1;
        const object: usize = @intCast(@backingInt(owner) - @as(i64, objects.first));
        if (objects.class_code[object] != heap.BdClass.constant.code()) {
            row.getPtr(.records_off_dco).* += 1;
        } else if (values[object]) |*first| {
            first.count += 1;
        } else {
            values[object] = .{ .width = width, .value = value };
        }
    }
    for (values) |held| {
        const first = held orelse continue;
        if (first.count > 1) row.getPtr(.multi_record_constants).* += 1;
    }
    for (objects.class_code, objects.parent) |class, parent| {
        if (class != heap.BdClass.boolean.code() or parent == .none) continue;
        const owner: usize = @intCast(@backingInt(parent) - @as(i64, objects.first));
        const first = values[owner] orelse continue;
        if (!first.isNonBinary()) continue;
        row.getPtr(.bool_non_binary).* += 1;
        values[owner] = null;
    }
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const heaps = tables.heap;
    const records = tables.span;
    const objects = tables.object;
    for (heaps.items(.kind), heaps.items(.spans_first), heaps.items(.spans_count), heaps.items(.objects_first), heaps.items(.objects_count)) |kind, first, count, objects_first, objects_count| {
        if (kind != .block_diagram) continue;
        try check(vi.gpa, .{
            .kind = records.items(.kind)[first..][0..count],
            .width = records.items(.width)[first..][0..count],
            .id = records.items(.id)[first..][0..count],
            .object = records.items(.object)[first..][0..count],
            .value = records.items(.value)[first..][0..count],
        }, .{
            .first = objects_first,
            .class_code = objects.items(.class_code)[objects_first..][0..objects_count],
            .parent = objects.items(.parent)[objects_first..][0..objects_count],
        }, row);
    }
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    try common.pin(Key, report, name, paths, rows, &violations);
    if (common.sum(Key, rows).get(.records) == 0) report.fail(name, null, "records: expected some, actual 0", .{});
}

fn objectId(row: i32) t.OptionalObjectId {
    return @fromBackingInt(row);
}

test check {
    const gpa = std.testing.allocator;
    const raw = heap.RawId.const_value.raw();
    const constant = heap.BdClass.constant.code();
    const boolean = heap.BdClass.boolean.code();
    const classes = [_]u16{ constant, boolean, constant, boolean, heap.BdClass.signal.code(), constant, boolean };
    const parents = [_]t.OptionalObjectId{ .none, objectId(10), .none, objectId(12), .none, .none, objectId(15) };
    const objects: Objects = .{ .first = 10, .class_code = &classes, .parent = &parents };
    const kinds = [_]t.HeapSpanKind{ .attribute, .attribute, .attribute, .attribute, .attribute, .record, .attribute, .attribute };
    const widths = [_]t.HeapValueWidth{ .u8, .u16, .u8, .u8, .counted, .none, .u8, .flag };
    const ids = [_]u16{ raw, raw, raw, raw + 1, raw, raw, raw, raw };
    const owners = [_]t.OptionalObjectId{ objectId(10), objectId(12), objectId(14), objectId(12), objectId(15), objectId(15), .none, objectId(12) };
    const values = [_]u32{ 1, 7, 0, 0, 9, 0, 0, 1 };
    var row: Row = empty;
    try check(gpa, .{ .kind = &kinds, .width = &widths, .id = &ids, .object = &owners, .value = &values }, objects, &row);
    var want: Row = empty;
    want.set(.records, 5);
    want.set(.records_off_dco, 1);
    want.set(.multi_record_constants, 1);
    want.set(.bool_non_binary, 1);
    try std.testing.expectEqual(want, row);
}
