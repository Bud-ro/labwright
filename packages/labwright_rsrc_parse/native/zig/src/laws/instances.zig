const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const instances = lw.instances;

pub const name = "instances";

pub const Key = enum {
    sections,
    directories,
    files,
    rows,
    listed,
    slots,
    faulted,
    directory_not_first,
    file_first,
    directory_compressed,
    file_compressed,
    slots_unpaired,
    name_empty,
    name_unprintable,
    files_parsed,
    own_name_differs,
    nested,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const required = [_]Key{ .directories, .files, .listed, .files_parsed };

const zero = [_]Key{ .faulted, .directory_not_first, .file_first, .directory_compressed, .file_compressed, .slots_unpaired, .name_empty, .name_unprintable, .own_name_differs };

const pinned = [_]Key{.nested};

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const decoded = tables.block_decode;
    if (decoded.len != tables.section.len) return;
    const sections = tables.section;
    for (sections.items(.tag), sections.items(.index), sections.items(.compressed), decoded.items(.layout), decoded.items(.fault), 0..) |tag, index, compressed, layout, fault, section| {
        if (tag != lw.catalogue.BlockTag.vins.word()) continue;
        add(row, .sections, 1);
        add(row, .faulted, @intFromBool(fault != .none));
        if (fault != .none) continue;
        switch (layout) {
            .instance_directory => {
                add(row, .directories, 1);
                add(row, .directory_not_first, @intFromBool(index != 0));
                add(row, .directory_compressed, compressed);
                add(row, .slots, instances.Directory.init(doc.body(common.sectionId(section))).?.get("count"));
            },
            .instance_file => {
                add(row, .files, 1);
                add(row, .file_first, @intFromBool(index == 0));
                add(row, .file_compressed, compressed);
            },
            else => {},
        }
    }
    const rows = tables.instance;
    add(row, .rows, rows.len);
    for (rows.items(.section), rows.items(.directory), rows.items(.slot_at)) |section, directory, slot_at| {
        const at = @backingInt(section);
        const stored = tables.file[sections.items(.stored_at)[at]..][0..sections.items(.stored_len)[at]];
        var parsed = lw.Doc.parse(vi.gpa, stored, .{ .heaps = false }) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => continue,
        };
        defer parsed.deinit(vi.gpa);
        add(row, .files_parsed, 1);
        add(row, .nested, parsed.tables.instance.len);
        if (slot_at == instances.unlisted) continue;
        add(row, .listed, 1);
        const listed = instances.name(doc.body(directory), slot_at);
        add(row, .name_empty, @intFromBool(listed.len == 0));
        add(row, .name_unprintable, @intFromBool(!lw.bytes.allPrintable(listed)));
        const own = parsed.tables.container;
        add(row, .own_name_differs, @intFromBool(!std.mem.eql(u8, listed, parsed.tables.file[own.items(.name_at)[0]..][0..own.items(.name_len)[0]])));
    }
    add(row, .slots_unpaired, @intFromBool(row.get(.slots) != row.get(.listed) or row.get(.files) != row.get(.rows) or row.get(.files_parsed) != row.get(.rows)));
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    const sums = common.sum(Key, rows);
    std.debug.print("{s}:", .{name});
    inline for (comptime std.enums.values(Key)) |key| std.debug.print(" {s}={d}", .{ @tagName(key), sums.get(key) });
    std.debug.print("\n", .{});
    for (required) |key| {
        if (sums.get(key) == 0) report.fail(name, null, "{s}: expected some, actual 0", .{@tagName(key)});
    }
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
    try common.pin(Key, report, name, paths, rows, &pinned);
}
