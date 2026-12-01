const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const t = lw.tables;
const Layout = t.BlockLayout;

pub const name = "blocks";

pub const Measure = enum {
    sections,
    faulted,
    unread,
    end_differs,
    reencode_differs,
    view_differs,
    item_differs,
    bytes,
    undecoded,
    items,
};

pub const Row = struct {
    layouts: std.EnumArray(Layout, common.Counts(Measure)),
    rows_differ: u32,
    layout_differs: u32,
};

pub const empty: Row = .{ .layouts = .initFill(.initFill(0)), .rows_differ = 0, .layout_differs = 0 };

const zero = [_]Measure{ .unread, .end_differs, .reencode_differs, .view_differs, .item_differs };

const pinned = [_]Measure{.faulted};

fn add(counts: *common.Counts(Measure), measure: Measure, by: usize) void {
    counts.getPtr(measure).* += @intCast(by);
}

const Placement = struct {
    items: []const u32,
    next: usize = 0,

    fn take(placement: *Placement, at: usize) bool {
        if (placement.next >= placement.items.len or placement.items[placement.next] != at) return false;
        placement.next += 1;
        return true;
    }
};

const Agreement = struct { view: bool, items: bool };

fn agreement(layout: Layout, body: []const u8, items: []const u32) Agreement {
    switch (layout) {
        .none => return .{ .view = true, .items = items.len == 0 },
        inline else => |declared| {
            const view = lw.blocks.View(declared).init(body) orelse return .{ .view = false, .items = false };
            const list = comptime lw.block_layouts.fieldsOf(declared);
            const slots = comptime lw.blocks.markSlots(list);
            if (items.len < slots) return .{ .view = true, .items = false };
            var fields: Placement = .{ .items = items[0..slots] };
            var elements: Placement = .{ .items = items[slots..] };
            var placed = true;
            var at: usize = 0;
            comptime var variable = false;
            inline for (list, 0..) |field, index| {
                if (view.starts[index] != at) return .{ .view = false, .items = false };
                at = view.starts[index + 1];
                if (variable) placed = fields.take(view.starts[index]) and placed;
                variable = variable or comptime lw.blocks.fixedLen(field) == null;
                const value = view.get(field.name);
                switch (field.kind) {
                    .bytes, .unknown, .types => {
                        const held: ?[]const u8 = value;
                        if (held) |run_bytes| {
                            if (run_bytes.ptr != body.ptr + view.starts[index]) return .{ .view = false, .items = false };
                        } else if (view.starts[index] != body.len) return .{ .view = false, .items = false };
                    },
                    .pstrs => {
                        var strings = value;
                        while (strings.next()) |text| placed = elements.take(text.ptr - body.ptr - lw.blocks.pascal_length_len) and placed;
                    },
                    .records => |records| if (comptime lw.blocks.fixedLenOf(records.fields) == null) {
                        var entries = value;
                        while (entries.next()) |entry| placed = elements.take(entry.starts[0]) and placed;
                    },
                    else => {},
                }
            }
            return .{ .view = at == body.len, .items = placed and fields.next == fields.items.len and elements.next == elements.items.len };
        },
    }
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const rows = tables.block_decode;
    if (rows.len != tables.section.len) {
        row.rows_differ += 1;
        return;
    }
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(vi.gpa);
    for (tables.section.items(.tag), 0..) |tag, section| {
        const layout = rows.items(.layout)[section];
        const body = doc.body(common.sectionId(section));
        if (layout != lw.block_layouts.layoutOf(tag, body)) row.layout_differs += 1;
        if (layout == .none) continue;
        const counts = row.layouts.getPtr(layout);
        add(counts, .sections, 1);
        add(counts, .bytes, body.len);
        switch (rows.items(.fault)[section]) {
            .none => {},
            .unread => {
                add(counts, .unread, 1);
                continue;
            },
            else => {
                add(counts, .faulted, 1);
                continue;
            },
        }
        add(counts, .undecoded, rows.items(.undecoded)[section]);
        add(counts, .end_differs, @intFromBool(rows.items(.end)[section] != body.len));
        out.clearRetainingCapacity();
        const fault = try lw.blocks.encode(vi.gpa, &out, layout, body);
        add(counts, .reencode_differs, @intFromBool(fault != .none or !std.mem.eql(u8, out.items, body)));
        const first = rows.items(.items_first)[section];
        const count = rows.items(.items_count)[section];
        add(counts, .items, count);
        const agreed = agreement(layout, body, tables.block_item.items(.at)[first..][0..count]);
        add(counts, .view_differs, @intFromBool(!agreed.view));
        add(counts, .item_differs, @intFromBool(!agreed.items));
    }
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    var sums: std.EnumArray(Layout, common.Sums(Measure)) = .initFill(.initFill(0));
    for (paths, rows) |path, row| {
        if (row.rows_differ != 0) report.fail(name, path, "rows of block_decode: expected one per section", .{});
        if (row.layout_differs != 0) report.fail(name, path, "layout_differs: expected 0, actual {d}", .{row.layout_differs});
        for (std.enums.values(Layout)) |layout| {
            const counts = row.layouts.get(layout);
            inline for (comptime std.enums.values(Measure)) |measure| sums.getPtr(layout).getPtr(measure).* += counts.get(measure);
            for (zero) |measure| {
                if (counts.get(measure) != 0) report.fail(name, path, "{t} {t}: expected 0, actual {d}", .{ layout, measure, counts.get(measure) });
            }
            for (pinned) |measure| {
                if (counts.get(measure) == 0) continue;
                try report.violation(name, try std.fmt.allocPrint(report.arena, "{t}_{t}", .{ layout, measure }), path, counts.get(measure));
            }
        }
    }
    for (std.enums.values(Layout)) |layout| {
        if (layout == .none) continue;
        const total = sums.get(layout);
        std.debug.print("{s}: {t}:", .{ name, layout });
        inline for (comptime std.enums.values(Measure)) |measure| std.debug.print(" {s}={d}", .{ @tagName(measure), total.get(measure) });
        std.debug.print("\n", .{});
        if (total.get(.sections) == 0) report.fail(name, null, "{t} sections: expected some, actual 0", .{layout});
    }
}
