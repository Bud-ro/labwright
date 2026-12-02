const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const heap = lw.heap;

pub const name = "heap_structure";
pub const holds_instance_files = true;

pub const Key = enum { not_structural, block_diagram_heaps, front_panel_heaps };

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const length_word = heap.first_record;
const min_len = 2 * length_word;

pub fn isStructural(body: []const u8) bool {
    if (body.len < min_len) return false;
    const lead = body[heap.first_record];
    const framed = lead == heap.lead.record or (lead >= heap.lead.close_first and lead <= heap.lead.open_last);
    return framed and lw.bytes.be32(body, 0) == body.len - length_word;
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    for (doc.tables.section.items(.tag), 0..) |tag, section| {
        const seen: Key = if (tag == heap.tagWord(.block_diagram)) .block_diagram_heaps else if (tag == heap.tagWord(.front_panel)) .front_panel_heaps else continue;
        row.getPtr(seen).* += 1;
        if (!isStructural(doc.body(common.sectionId(section)))) row.getPtr(.not_structural).* += 1;
    }
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    try common.pin(Key, report, name, paths, rows, &.{.not_structural});
    const sums = common.sum(Key, rows);
    if (sums.get(.block_diagram_heaps) == 0) report.fail(name, null, "block diagram heaps: expected some, actual 0", .{});
    if (sums.get(.front_panel_heaps) == 0) report.fail(name, null, "front panel heaps: expected some, actual 0", .{});
}

test isStructural {
    try std.testing.expect(isStructural(&.{ 0, 0, 0, 4, heap.lead.record, 0x22, 1, 'a' }));
    try std.testing.expect(isStructural(&.{ 0, 0, 0, 4, heap.lead.open_first, 0, 0, 0 }));
    try std.testing.expect(!isStructural(&.{ 0, 0, 0, 5, heap.lead.record, 0x22, 1, 'a' }));
    try std.testing.expect(!isStructural(&.{ 0, 0, 0, 4, heap.lead.ref, 0, 0, 0 }));
    try std.testing.expect(!isStructural(&.{ 0, 0, 0, 3, heap.lead.record, 0, 0 }));
}
