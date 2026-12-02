const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const blocks = lw.blocks;
const record_fields = &lw.block_layouts.font_entry;

pub const name = "font_table";
pub const holds_instance_files = true;

pub const Key = enum {
    sections,
    tables,
    records,
    named,
    unnamed,
    unnamed_not_zero,
    predefined_references,
    names_not_located,
    names_differ,
    version_differs,
    slots_differ,
    fewer_fonts_than_slots,
    platform_1,
    platform_2,
    platform_3,
    platform_4,
    platform_other,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

pub const format_version = 1;
pub const predefined_slots = 3;
pub const first_slot_digit = '0';

const required = [_]Key{ .tables, .named, .unnamed, .predefined_references, .platform_1, .platform_2, .platform_3, .platform_4 };

const zero = [_]Key{ .unnamed_not_zero, .names_not_located, .names_differ, .version_differs, .slots_differ, .fewer_fonts_than_slots, .platform_other };

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

const Platform = enum(u16) { platform_1 = 1, platform_2, platform_3, platform_4, _ };

fn platformKey(platform: Platform) Key {
    return switch (platform) {
        .platform_1 => .platform_1,
        .platform_2 => .platform_2,
        .platform_3 => .platform_3,
        .platform_4 => .platform_4,
        _ => .platform_other,
    };
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const rows = tables.block_decode;
    if (rows.len != tables.section.len) return;
    for (tables.section.items(.tag), rows.items(.layout), 0..) |tag, layout, section| {
        if (tag != lw.catalogue.BlockTag.ftab.word()) continue;
        add(row, .sections, 1);
        if (layout != .font_table) continue;
        const body = doc.body(common.sectionId(section));
        const view = blocks.View(.font_table).init(body) orelse continue;
        add(row, .tables, 1);
        add(row, .version_differs, @intFromBool(view.get("version") != format_version));
        add(row, .slots_differ, @intFromBool(view.get("predefined_slots") != predefined_slots));
        add(row, .fewer_fonts_than_slots, @intFromBool(view.get("font_count") < view.get("predefined_slots")));
        add(row, platformKey(@fromBackingInt(view.get("platform"))), 1);
        var names = view.get("names");
        var records = view.get("records");
        while (try records.next()) |record| {
            add(row, .records, 1);
            const offset = record.get("name_offset");
            if (offset == blocks.Located.unlocated) {
                add(row, .unnamed, 1);
                add(row, .unnamed_not_zero, @intFromBool(!std.mem.allEqual(u8, body[record.starts[0]..record.starts[record_fields.len]], 0)));
                continue;
            }
            add(row, .named, 1);
            const text = names.next() orelse {
                add(row, .names_differ, 1);
                continue;
            };
            add(row, .names_not_located, @intFromBool(text.ptr - body.ptr != offset + blocks.pascal_length_len));
            add(row, .predefined_references, @intFromBool(text.len == 1 and text[0] >= first_slot_digit and text[0] < first_slot_digit + predefined_slots));
        }
        add(row, .names_differ, @intFromBool(names.next() != null));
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
    if (sums.get(.tables) != sums.get(.sections)) report.fail(name, null, "tables: expected {d}, actual {d}", .{ sums.get(.sections), sums.get(.tables) });
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
}
