const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const blocks = lw.blocks;
const entry_fields = &lw.block_layouts.tag_entry;
const framings = entry_fields[entry_fields.len - 1].kind.variant;

pub const name = "tag_store";
pub const holds_instance_files = true;

pub const Key = enum {
    stores,
    stores_viewed,
    entries,
    entries_length_prefixed,
    entries_bare,
    entries_inclusive,
    count_differs,
    content_framing_differs,
    name_unprintable,
    value_of_another_version,
    value_empty,
    diagram_stores,
    diagram_stores_viewed,
    diagram_stores_empty,
    diagram_objects,
    diagram_objects_untagged,
    diagram_entries,
    diagram_count_differs,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const required = [_]Key{ .stores, .entries_length_prefixed, .entries_bare, .entries_inclusive, .diagram_stores, .diagram_objects, .diagram_entries };

const zero = [_]Key{ .count_differs, .content_framing_differs, .name_unprintable, .value_empty, .diagram_count_differs };

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

fn contentFraming(body: []const u8, framed_at: usize) blocks.Framing {
    const size = blocks.length_scalar.word.len();
    if (framed_at + size > body.len) return .bare;
    const word = blocks.length_scalar.bits(body, framed_at);
    if (word > body.len - framed_at) return .bare;
    return if (framed_at + size < body.len and body[framed_at + size] == 0) .inclusive else .length_prefixed;
}

fn entry(row: *Row, body: []const u8, tag: *const blocks.Record(entry_fields), version: blocks.Version) void {
    const framing = framings.of(version);
    add(row, .entries, 1);
    add(row, switch (framing) {
        .length_prefixed => .entries_length_prefixed,
        .bare => .entries_bare,
        .inclusive => .entries_inclusive,
    }, 1);
    const text = tag.get("name");
    add(row, .name_unprintable, @intFromBool(text.len == 0 or !lw.bytes.allPrintable(text)));
    const value = tag.get("value");
    add(row, .value_empty, @intFromBool(value.len == 0));
    add(row, .content_framing_differs, @intFromBool(contentFraming(body, tag.starts[entry_fields.len - 1]) != framing));
    if (framing != .inclusive) {
        if (lw.data_space.versionWord(value)) |word| add(row, .value_of_another_version, @intFromBool(!std.meta.eql(blocks.Version.of(word), version)));
    }
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const rows = tables.block_decode;
    if (rows.len != tables.section.len) return;
    const vers = std.mem.indexOfScalar(u32, tables.section.items(.tag), lw.catalogue.BlockTag.vers.word());
    const word = if (vers) |section| lw.data_space.versionWord(doc.stored(common.sectionId(section))) else null;
    const context: blocks.Context = .{ .gpa = vi.gpa, .version = if (word) |saved| .of(saved) else null };
    for (tables.section.items(.tag), rows.items(.layout), 0..) |tag, layout, section| {
        const body = doc.body(common.sectionId(section));
        if (tag == lw.catalogue.BlockTag.vits.word()) {
            add(row, .stores, 1);
            if (layout != .tag_store) continue;
            const view = try blocks.View(.tag_store).initIn(context, body) orelse continue;
            add(row, .stores_viewed, 1);
            var listed: usize = 0;
            var entries = view.get("entries");
            while (try entries.next()) |tagged| : (listed += 1) entry(row, body, &tagged, context.version.?);
            add(row, .count_differs, @intFromBool(listed != view.get("count")));
        } else if (tag == lw.catalogue.BlockTag.bdts.word()) {
            add(row, .diagram_stores, 1);
            if (layout != .diagram_tag_store) continue;
            const view = try blocks.View(.diagram_tag_store).initIn(context, body) orelse continue;
            add(row, .diagram_stores_viewed, 1);
            var listed: usize = 0;
            var objects = view.get("objects");
            while (try objects.next()) |object| : (listed += 1) {
                add(row, .diagram_objects, 1);
                var tags: usize = 0;
                var entries = object.get("tags");
                while (try entries.next()) |tagged| : (tags += 1) {
                    add(row, .diagram_entries, 1);
                    entry(row, body, &tagged, context.version.?);
                }
                add(row, .diagram_objects_untagged, @intFromBool(tags == 0));
                add(row, .diagram_count_differs, @intFromBool(tags != object.get("tag_count")));
            }
            add(row, .diagram_stores_empty, @intFromBool(listed == 0));
            add(row, .diagram_count_differs, @intFromBool(listed != view.get("count")));
        }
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
    if (sums.get(.stores_viewed) != sums.get(.stores)) report.fail(name, null, "stores_viewed: expected {d}, actual {d}", .{ sums.get(.stores), sums.get(.stores_viewed) });
    if (sums.get(.diagram_stores_viewed) != sums.get(.diagram_stores)) report.fail(name, null, "diagram_stores_viewed: expected {d}, actual {d}", .{ sums.get(.diagram_stores), sums.get(.diagram_stores_viewed) });
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
}
