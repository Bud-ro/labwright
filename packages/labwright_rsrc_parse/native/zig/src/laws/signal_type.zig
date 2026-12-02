const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const heap = lw.heap;
const spans = lw.spans;
const t = lw.tables;

pub const name = "signal_type";
pub const holds_instance_files = true;

pub const Key = enum { oversized_type_word, depth_out_of_range, flags_low2_set, signals };

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const violations = [_]Key{ .oversized_type_word, .depth_out_of_range, .flags_low2_set };

pub const depth_shift = 8;
pub const depth_mask = 0xf;
pub const min_depth = 1;
pub const max_depth = 6;
pub const low_flags_mask = 0x3000;

pub fn checkWord(word: u16, row: *Row) void {
    row.getPtr(.signals).* += 1;
    const depth = word >> depth_shift & depth_mask;
    if (depth < min_depth or depth > max_depth) row.getPtr(.depth_out_of_range).* += 1;
    if (word & low_flags_mask != 0) row.getPtr(.flags_low2_set).* += 1;
}

pub fn isOversized(kind: t.HeapSpanKind, width: t.HeapValueWidth, id: u16, value: u32, class: u16) bool {
    if (kind != .attribute or id != heap.RawId.last_signal_kind.raw() or class != heap.BdClass.signal.code()) return false;
    return (spans.isScalar(width) or width == .counted) and value > std.math.maxInt(u16);
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const heaps = tables.heap;
    const records = tables.span;
    const objects = tables.object;
    for (heaps.items(.kind), heaps.items(.spans_first), heaps.items(.spans_count)) |kind, first, count| {
        if (kind != .block_diagram) continue;
        for (first..first + count) |i| {
            const owner = records.items(.object)[i];
            if (owner == .none) continue;
            const class = objects.items(.class_code)[@intCast(@backingInt(owner))];
            if (isOversized(records.items(.kind)[i], records.items(.width)[i], records.items(.id)[i], records.items(.value)[i], class)) {
                row.getPtr(.oversized_type_word).* += 1;
            }
        }
    }
    for (tables.bd_signal.items(.present), tables.bd_signal.items(.last_signal_kind)) |present, word| {
        if (present.last_signal_kind) checkWord(word, row);
    }
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    try common.pin(Key, report, name, paths, rows, &violations);
    if (common.sum(Key, rows).get(.signals) == 0) report.fail(name, null, "signals: expected some, actual 0", .{});
}

test checkWord {
    var row: Row = empty;
    checkWord(0x0150, &row);
    checkWord(0x0650, &row);
    try std.testing.expectEqual(0, row.get(.depth_out_of_range));
    try std.testing.expectEqual(0, row.get(.flags_low2_set));
    checkWord(0x0050, &row);
    checkWord(0x0750, &row);
    try std.testing.expectEqual(2, row.get(.depth_out_of_range));
    checkWord(0x1150, &row);
    checkWord(0x2150, &row);
    try std.testing.expectEqual(2, row.get(.flags_low2_set));
    checkWord(0x8150, &row);
    try std.testing.expectEqual(2, row.get(.flags_low2_set));
    try std.testing.expectEqual(7, row.get(.signals));
}

test isOversized {
    const signal = heap.BdClass.signal.code();
    const raw = heap.RawId.last_signal_kind.raw();
    try std.testing.expect(isOversized(.attribute, .u24, raw, 0x10000, signal));
    try std.testing.expect(isOversized(.attribute, .u32, raw, 0x8350_0000, signal));
    try std.testing.expect(!isOversized(.attribute, .u16, raw, 0xffff, signal));
    try std.testing.expect(!isOversized(.attribute, .u32, raw + 1, 0x10000, signal));
    try std.testing.expect(!isOversized(.attribute, .u32, raw, 0x10000, heap.BdClass.constant.code()));
    try std.testing.expect(!isOversized(.record, .none, raw, 0x10000, signal));
    try std.testing.expect(!isOversized(.attribute, .f64, raw, 0x10000, signal));
}
