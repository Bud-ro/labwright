const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const blocks = lw.blocks;
const RecordType = lw.catalogue.EmfRecordType;

pub const name = "metafile";
pub const holds_instance_files = true;

pub const Key = enum {
    sections,
    metafiles,
    records,
    described,
    with_palette,
    type_not_catalogued,
    file_bytes_differ,
    record_count_differs,
    version_differs,
    description_outside_header,
    palette_entries_differ,
    end_record_short,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

pub const format_version = 0x10000;
pub const utf16_unit_len = @sizeOf(u16);
pub const palette_count: blocks.Scalar = .{ .word = .u32, .endian = .little };

const required = [_]Key{ .metafiles, .described, .with_palette };

const zero = [_]Key{ .type_not_catalogued, .file_bytes_differ, .record_count_differs, .version_differs, .description_outside_header, .palette_entries_differ, .end_record_short };

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

pub fn measure(body: []const u8, row: *Row) Allocator.Error!void {
    const view = blocks.View(.emf_metafile).init(body) orelse return;
    add(row, .metafiles, 1);
    add(row, .file_bytes_differ, @intFromBool(view.get("file_bytes") != body.len));
    add(row, .version_differs, @intFromBool(view.get("version") != format_version));
    const description_len = @as(u64, view.get("description_length")) * utf16_unit_len;
    const description_at = view.get("description_offset");
    add(row, .described, @intFromBool(description_len != 0));
    const declared_len = view.get("header_size") - view.get("header_rest").len;
    add(row, .description_outside_header, @intFromBool(description_len != 0 and (description_at < declared_len or description_at + description_len > view.get("header_size"))));
    var count: usize = 1;
    var records = view.get("records");
    while (try records.next()) |record| : (count += 1) {
        const kind = record.named("type", RecordType);
        add(row, .type_not_catalogued, @intFromBool(std.enums.tagName(RecordType, kind) == null));
        if (kind != .eof) continue;
        const parameters = record.get("parameters");
        if (parameters.len < palette_count.word.len()) {
            add(row, .end_record_short, 1);
            continue;
        }
        const entries = palette_count.get(parameters, 0);
        add(row, .with_palette, @intFromBool(entries != 0));
        add(row, .palette_entries_differ, @intFromBool(entries != view.get("palette_entries")));
    }
    add(row, .records, count);
    add(row, .record_count_differs, @intFromBool(count != view.get("record_count")));
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const rows = tables.block_decode;
    if (rows.len != tables.section.len) return;
    for (rows.items(.layout), 0..) |layout, section| {
        if (layout != .emf_metafile) continue;
        add(row, .sections, 1);
        try measure(doc.body(common.sectionId(section)), row);
    }
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    const sums = common.sum(Key, rows);
    std.debug.print("{s}:", .{name});
    inline for (comptime std.enums.values(Key)) |key| std.debug.print(" {s}={d}", .{ @tagName(key), sums.get(key) });
    std.debug.print("\n", .{});
    for (required) |key| {
        if (sums.get(key) == 0) report.fail(name, null, "{s}: expected some, actual 0", .{@tagName(key)});
    }
    if (sums.get(.metafiles) != sums.get(.sections)) report.fail(name, null, "metafiles: expected {d}, actual {d}", .{ sums.get(.sections), sums.get(.metafiles) });
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
}
