const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const heap = lw.heap;
const t = lw.tables;

pub const name = "heap_tiers";
pub const holds_instance_files = true;

pub const Key = enum { range, tiling, record_len, stop, totals, incomplete, framed_only, heaps, spans };

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const violations = [_]Key{ .range, .tiling, .record_len, .stop, .totals, .incomplete, .framed_only };

pub const Framing = struct {
    at: []const u32,
    len: []const u32,
    tier: []const t.HeapDecodeTier,
    framed_end: u32,
    semantic_bytes: u32,
    value_kind_bytes: u32,
};

pub fn check(body: []const u8, framing: Framing, row: *Row) void {
    var at: u64 = heap.first_record;
    var graded: u64 = 0;
    for (framing.at, framing.len, framing.tier) |span_at, span_len, tier| {
        if (span_at != at or span_len < t.min_record_bytes or at + span_len > body.len) {
            row.getPtr(.tiling).* += 1;
            return;
        }
        if (heap.recordLen(body, span_at) != span_len) row.getPtr(.record_len).* += 1;
        switch (tier) {
            .semantic, .value_kind_known => graded += span_len,
            .framed => row.getPtr(.framed_only).* += 1,
        }
        at += span_len;
    }
    if (framing.framed_end != at) row.getPtr(.tiling).* += 1;
    if (at < body.len) {
        row.getPtr(.incomplete).* += 1;
        const next = heap.recordLen(body, @intCast(at));
        if (next != null and at + next.? <= body.len) row.getPtr(.stop).* += 1;
    }
    if (@as(u64, framing.semantic_bytes) + framing.value_kind_bytes != graded) row.getPtr(.totals).* += 1;
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const heaps = doc.tables.heap;
    const spans = doc.tables.span;
    var next: u64 = 0;
    for (0..heaps.len) |heap_row| {
        const first = heaps.items(.spans_first)[heap_row];
        const count = heaps.items(.spans_count)[heap_row];
        row.getPtr(.heaps).* += 1;
        if (first != next or @as(u64, first) + count > spans.len) {
            row.getPtr(.range).* += 1;
            return;
        }
        next = first + count;
        row.getPtr(.spans).* += count;
        check(doc.heapBody(@fromBackingInt(@intCast(heap_row))), .{
            .at = spans.items(.bytes_at)[first..][0..count],
            .len = spans.items(.bytes_len)[first..][0..count],
            .tier = spans.items(.tier)[first..][0..count],
            .framed_end = heaps.items(.framed_end)[heap_row],
            .semantic_bytes = heaps.items(.semantic_bytes)[heap_row],
            .value_kind_bytes = heaps.items(.value_kind_bytes)[heap_row],
        }, row);
    }
    if (next != spans.len) row.getPtr(.range).* += 1;
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    try common.pin(Key, report, name, paths, rows, &violations);
    const sums = common.sum(Key, rows);
    if (sums.get(.heaps) == 0) report.fail(name, null, "heaps: expected some, actual 0", .{});
    if (sums.get(.spans) == 0) report.fail(name, null, "spans: expected some, actual 0", .{});
}

test check {
    const body = [_]u8{ 0, 0, 0, 14, 0x24, 0xaf, 9, heap.lead.record, 0x44, 0, heap.lead.marker, heap.marker_tag, 0, 0, 0, 0, 0, 0xff };
    const at = [_]u32{ 4, 7, 10 };
    const len = [_]u32{ 3, 3, heap.marker_len };
    const tier = [_]t.HeapDecodeTier{ .semantic, .value_kind_known, .framed };
    const sound: Framing = .{ .at = &at, .len = &len, .tier = &tier, .framed_end = 17, .semantic_bytes = 3, .value_kind_bytes = 3 };
    var row: Row = empty;
    check(&body, sound, &row);
    var want: Row = empty;
    want.set(.incomplete, 1);
    want.set(.framed_only, 1);
    try std.testing.expectEqual(want, row);

    var broken = sound;
    broken.framed_end = 18;
    row = empty;
    check(&body, broken, &row);
    try std.testing.expectEqual(1, row.get(.tiling));

    broken = sound;
    broken.at = &.{ 4, 8, 10 };
    row = empty;
    check(&body, broken, &row);
    try std.testing.expectEqual(1, row.get(.tiling));

    broken = sound;
    broken.len = &.{ 3, 4, 6 };
    row = empty;
    check(&body, broken, &row);
    try std.testing.expectEqual(1, row.get(.record_len));

    broken = sound;
    broken.semantic_bytes = 4;
    row = empty;
    check(&body, broken, &row);
    try std.testing.expectEqual(1, row.get(.totals));

    broken = sound;
    broken.at = at[0..2];
    broken.len = len[0..2];
    broken.tier = tier[0..2];
    broken.framed_end = 10;
    row = empty;
    check(&body, broken, &row);
    try std.testing.expectEqual(1, row.get(.stop));
}
