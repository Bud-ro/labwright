const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const bytes = lw.bytes;
const heap = lw.heap;

pub const name = "heap_spans";
pub const holds_instance_files = true;

pub const Key = enum { span, nesting, bounds_record, label_record };

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const edge_len = 2;

fn rowOf(id: anytype) ?usize {
    return if (id == .none) null else @intCast(@backingInt(id));
}

fn edge(body: []const u8, at: usize, index: usize) i16 {
    return @bitCast(bytes.be16(body, at + edge_len * index));
}

fn isLabelRecord(body: []const u8, at: u64, length: u32, label: []const u8) bool {
    if (at + heap.counted_header_len > body.len) return false;
    const start: usize = @intCast(at);
    if (body[start] != heap.lead.record or body[start + 1] != @backingInt(heap.Opcode.caption)) return false;
    const record_len = heap.recordLen(body, start) orelse return false;
    if (record_len != length or start + record_len > body.len) return false;
    const header_len: usize = if (body[start + 2] == heap.escaped_len) heap.escaped_header_len else heap.counted_header_len;
    const payload = body[start + header_len .. start + record_len];
    if (payload.len == 0) return false;
    var read: usize = 0;
    var i: usize = 0;
    while (i < payload.len) : (i += 1) {
        var byte = payload[i];
        if (byte == '\r') {
            if (i + 1 < payload.len and payload[i + 1] == '\n') i += 1;
            byte = '\n';
        } else if (!bytes.isPrintable(byte) and byte != '\t' and byte != '\n') {
            return false;
        }
        if (read == label.len or label[read] != byte) return false;
        read += 1;
    }
    return read == label.len;
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const objects = tables.object;
    const placed = tables.object_bounds;
    const details = tables.object_detail;
    const heaps = tables.heap;
    for (heaps.items(.objects_first), heaps.items(.objects_count), 0..) |first, count, heap_row| {
        const body = doc.heapBody(@fromBackingInt(@intCast(heap_row)));
        for (first..first + count) |object| {
            const offset = objects.items(.offset)[object];
            const end = objects.items(.end)[object];
            if (offset >= end or end > body.len) row.getPtr(.span).* += 1;
            if (rowOf(objects.items(.parent)[object])) |parent| {
                if (offset < objects.items(.offset)[parent] or end > objects.items(.end)[parent]) row.getPtr(.nesting).* += 1;
            }
            if (rowOf(objects.items(.bounds)[object])) |at| {
                const record: u64 = placed.items(.offset)[at];
                if (record + heap.rect_payload_len > body.len or
                    edge(body, @intCast(record), 0) != placed.items(.bounds_top)[at] or
                    edge(body, @intCast(record), 1) != placed.items(.bounds_left)[at] or
                    edge(body, @intCast(record), 2) != placed.items(.bounds_bottom)[at] or
                    edge(body, @intCast(record), 3) != placed.items(.bounds_right)[at])
                {
                    row.getPtr(.bounds_record).* += 1;
                }
            }
            if (rowOf(objects.items(.detail)[object])) |at| {
                if (!details.items(.present)[at].label_record) continue;
                const label = doc.text(details.items(.label_at)[at], details.items(.label_len)[at]);
                if (!isLabelRecord(body, details.items(.label_offset)[at], details.items(.label_length)[at], label)) row.getPtr(.label_record).* += 1;
            }
        }
    }
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    try common.pin(Key, report, name, paths, rows, std.enums.values(Key));
}

test isLabelRecord {
    const body = [_]u8{ 0, 0, 0, 0, heap.lead.record, 0x22, 4, 'a', '\r', '\n', 'b', heap.lead.record, 0x19, 1, 'x' };
    try std.testing.expect(isLabelRecord(&body, 4, 7, "a\nb"));
    try std.testing.expect(!isLabelRecord(&body, 4, 7, "a\r\nb"));
    try std.testing.expect(!isLabelRecord(&body, 4, 6, "a\nb"));
    try std.testing.expect(!isLabelRecord(&body, 4, 7, "a\n"));
    try std.testing.expect(!isLabelRecord(&body, 4, 7, "a\nbc"));
    try std.testing.expect(!isLabelRecord(&body, 11, 4, "x"));
    try std.testing.expect(!isLabelRecord(&body, 13, 2, ""));
    try std.testing.expect(!isLabelRecord(&body, 99, 7, "a\nb"));
}
