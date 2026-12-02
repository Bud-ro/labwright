const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const blocks = lw.blocks;
const PathType = lw.catalogue.ViPathType;

pub const name = "paths";
pub const holds_instance_files = true;

pub const Key = enum {
    sections,
    paths,
    help_paths,
    dll_paths,
    absolute,
    relative,
    type_not_stored,
    components,
    unset,
    help_from_help_directory,
    help_elsewhere,
    component_count_differs,
    length_differs,
    component_unprintable,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

pub const unset_component = "<Not A Path>";
pub const help_directory = "<helpdir>";

const required = [_]Key{ .help_paths, .dll_paths, .absolute, .relative, .unset, .help_from_help_directory };

const zero = [_]Key{ .type_not_stored, .component_count_differs, .length_differs };

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const rows = tables.block_decode;
    if (rows.len != tables.section.len) return;
    for (tables.section.items(.tag), rows.items(.layout), 0..) |tag, layout, section| {
        if (layout != .path) continue;
        add(row, .sections, 1);
        const body = doc.body(common.sectionId(section));
        const view = blocks.View(.path).init(body) orelse continue;
        add(row, .paths, 1);
        const help = tag == lw.catalogue.BlockTag.hlpp.word();
        add(row, if (help) .help_paths else .dll_paths, 1);
        const kind = view.named("path_type", PathType);
        add(row, switch (kind) {
            .absolute => .absolute,
            .relative => .relative,
            else => .type_not_stored,
        }, 1);
        add(row, .length_differs, @intFromBool(view.get("length") != body.len - view.starts[2]));
        var components = view.get("components");
        var count: usize = 0;
        var first: []const u8 = "";
        while (components.next()) |component| : (count += 1) {
            if (count == 0) first = component;
            add(row, .component_unprintable, @intFromBool(!lw.bytes.allPrintable(component)));
        }
        add(row, .components, count);
        add(row, .component_count_differs, @intFromBool(count != view.get("component_count")));
        const unset = kind == .relative and count == 1 and std.mem.eql(u8, first, unset_component);
        add(row, .unset, @intFromBool(unset));
        if (help and !unset) add(row, if (kind == .absolute and std.mem.eql(u8, first, help_directory)) .help_from_help_directory else .help_elsewhere, 1);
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
    if (sums.get(.paths) != sums.get(.sections)) report.fail(name, null, "paths: expected {d}, actual {d}", .{ sums.get(.sections), sums.get(.paths) });
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
}
