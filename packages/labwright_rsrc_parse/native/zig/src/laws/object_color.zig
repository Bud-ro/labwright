const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const heap = lw.heap;
const t = lw.tables;

pub const name = "object_color";
pub const holds_instance_files = true;

pub const Key = enum {
    objects,
    background,
    background_bounded,
    foreground,
    foreground_bounded,
    content,
    content_bounded,
    shared_in_range,
    structure,
    structure_bounded,
    structure_on_structure,
    border,
    chrome_in_range,
    plotted,
    plotted_bounded,
    plotted_graphs,
    plot_colors,
    plot_colors_in_range,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const max_rgb = heap.transparent.rgb_mask;

const Ratio = struct { part: Key, whole: Key, percent: u64 };

const required = [_]Key{ .background, .foreground, .content, .structure, .border, .plot_colors };

const mostly = [_]Ratio{
    .{ .part = .foreground_bounded, .whole = .foreground, .percent = 99 },
    .{ .part = .content_bounded, .whole = .content, .percent = 99 },
    .{ .part = .background_bounded, .whole = .background, .percent = 90 },
    .{ .part = .structure_bounded, .whole = .structure, .percent = 90 },
    .{ .part = .structure_on_structure, .whole = .structure, .percent = 90 },
};

const every = [_][2]Key{
    .{ .plot_colors_in_range, .plot_colors },
    .{ .plotted_bounded, .plotted },
    .{ .plotted_graphs, .plotted },
};

fn add(row: *Row, key: Key, by: u32) void {
    row.getPtr(key).* += by;
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const objects = tables.object;
    const colors = tables.object_color;
    const graphs = tables.fp_graph;
    for (tables.heap.items(.kind), tables.heap.items(.objects_first), tables.heap.items(.objects_count)) |kind, first, count| {
        for (first..first + count) |object| {
            const bounded = objects.items(.bounds)[object] != .none;
            const class = objects.items(.class_code)[object];
            add(row, .objects, 1);
            if (objects.items(.color)[object] != .none) {
                const at: usize = @intCast(@backingInt(objects.items(.color)[object]));
                const present = colors.items(.present)[at];
                const shared = [_]struct { bool, u32, Key, Key }{
                    .{ present.bg_rgb, colors.items(.bg_rgb)[at], .background, .background_bounded },
                    .{ present.fg_rgb, colors.items(.fg_rgb)[at], .foreground, .foreground_bounded },
                    .{ present.content_rgb, colors.items(.content_rgb)[at], .content, .content_bounded },
                };
                for (shared) |color| {
                    if (!color[0]) continue;
                    add(row, color[2], 1);
                    add(row, color[3], @intFromBool(bounded));
                    add(row, .shared_in_range, @intFromBool(color[1] <= max_rgb));
                }
                if (present.chrome_rgb) {
                    add(row, .chrome_in_range, @intFromBool(colors.items(.chrome_rgb)[at] <= max_rgb));
                    switch (kind) {
                        .front_panel => add(row, .border, 1),
                        .block_diagram => {
                            add(row, .structure, 1);
                            add(row, .structure_bounded, @intFromBool(bounded));
                            add(row, .structure_on_structure, @intFromBool(heap.isStructure(class)));
                        },
                    }
                }
            }
            if (kind != .front_panel or class != heap.FpClass.graph.code()) continue;
            const graph: usize = @intCast(objects.items(.payload)[object]);
            const plot_colors = graphs.items(.plot_colors_count)[graph];
            if (plot_colors == 0) continue;
            add(row, .plotted, 1);
            add(row, .plotted_bounded, @intFromBool(bounded));
            add(row, .plotted_graphs, 1);
            add(row, .plot_colors, plot_colors);
            for (tables.plot_color.items(.rgb)[graphs.items(.plot_colors_first)[graph]..][0..plot_colors]) |rgb| {
                add(row, .plot_colors_in_range, @intFromBool(rgb <= max_rgb));
            }
        }
    }
}

pub fn finish(report: *Report, _: []const []const u8, rows: []const Row) !void {
    const sums = common.sum(Key, rows);
    std.debug.print("{s}:", .{name});
    inline for (comptime std.enums.values(Key)) |key| std.debug.print(" {s}={d}", .{ @tagName(key), sums.get(key) });
    std.debug.print("\n", .{});
    for (required) |key| {
        if (sums.get(key) == 0) report.fail(name, null, "{s}: expected some, actual 0", .{@tagName(key)});
    }
    const shared = sums.get(.background) + sums.get(.foreground) + sums.get(.content);
    if (sums.get(.shared_in_range) != shared) report.fail(name, null, "shared_in_range: expected {d}, actual {d}", .{ shared, sums.get(.shared_in_range) });
    const chrome = sums.get(.structure) + sums.get(.border);
    if (sums.get(.chrome_in_range) != chrome) report.fail(name, null, "chrome_in_range: expected {d}, actual {d}", .{ chrome, sums.get(.chrome_in_range) });
    for (every) |pair| {
        if (sums.get(pair[0]) != sums.get(pair[1])) {
            report.fail(name, null, "{s}: expected {d}, actual {d}", .{ @tagName(pair[0]), sums.get(pair[1]), sums.get(pair[0]) });
        }
    }
    for (mostly) |ratio| {
        if (sums.get(ratio.part) * 100 <= sums.get(ratio.whole) * ratio.percent) {
            report.fail(name, null, "{s}: expected over {d}% of {d}, actual {d}", .{ @tagName(ratio.part), ratio.percent, sums.get(ratio.whole), sums.get(ratio.part) });
        }
    }
}
