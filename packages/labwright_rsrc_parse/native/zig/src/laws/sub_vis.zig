const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const links = lw.links;
const Kind = lw.catalogue.LinkKind;
const PathType = lw.catalogue.ViPathType;

pub const name = "sub_vis";
pub const holds_instance_files = true;

pub const Key = enum {
    diagrams,
    diagrams_stopped,
    entries,
    outside_diagram,
    unnamed,
    instance_links,
    instance_unlisted,
    named,
    name_vi,
    name_other_extension,
    name_has_separator,
    name_unprintable,
    self_calls,
    repeated,
    with_path,
    without_path,
    path_names_another,
    path_relative,
    path_without_file,
    path_climbs_past_limit,
    class_members,
    class_member_outside_diagram,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

pub const instance_qualifier = "Instance";
pub const vi_extension = ".vi";
pub const separators = "/\\";
pub const climb_limit = 20;
pub const count_len = 4;

const required = [_]Key{ .diagrams, .entries, .instance_links, .named, .name_vi, .name_other_extension, .unnamed, .self_calls, .repeated, .with_path, .path_relative, .class_members };

const zero = [_]Key{ .class_member_outside_diagram, .outside_diagram, .name_has_separator, .path_names_another, .path_without_file, .path_climbs_past_limit };

const pinned = [_]Key{.instance_unlisted};

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

const Names = struct {
    body: []const u8,
    at: usize,
    left: u32,

    fn init(body: []const u8, name_at: u32) Names {
        return .{ .body = body, .at = name_at + count_len, .left = if (name_at == 0 or name_at + count_len > body.len) 0 else lw.bytes.be32(body, name_at) };
    }

    fn next(names: *Names) ?[]const u8 {
        if (names.left == 0 or names.at >= names.body.len) return null;
        const end = names.at + lw.blocks.pascal_length_len + names.body[names.at];
        if (end > names.body.len) return null;
        const text = names.body[names.at + lw.blocks.pascal_length_len .. end];
        names.at = end;
        names.left -= 1;
        return text;
    }
};

fn instanceIndex(first: []const u8, last: []const u8, count: usize) ?usize {
    if (count != 2 or !std.mem.eql(u8, first, instance_qualifier)) return null;
    return std.fmt.parseInt(usize, last, 10) catch null;
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const infos = tables.link_info;
    const entries = tables.link_entry;
    const own = if (tables.container.len == 0) "" else tables.file[tables.container.items(.name_at)[0]..][0..tables.container.items(.name_len)[0]];
    for (0..infos.len) |info| {
        const section = infos.items(.section)[info];
        const diagram = tables.section.items(.tag)[@backingInt(section)] == lw.catalogue.BlockTag.libd.word();
        add(row, .diagrams, @intFromBool(diagram));
        add(row, .diagrams_stopped, @intFromBool(diagram and infos.items(.walk)[info] == .stopped));
        const body = doc.body(section);
        const first = infos.items(.entries_first)[info];
        const end = first + infos.items(.entries_count)[info];
        for (first..end) |entry| {
            const kind = entries.items(.kind)[entry];
            if (kind == Kind.dyom.word() or kind == Kind.pnom.word()) add(row, if (diagram) .class_members else .class_member_outside_diagram, 1);
            if (kind != Kind.iuvi.word()) continue;
            if (!diagram) {
                add(row, .outside_diagram, 1);
                continue;
            }
            add(row, .entries, 1);
            var names: Names = .init(body, entries.items(.qualified_name_at)[entry]);
            const components = names.left;
            var outermost: []const u8 = "";
            var last: []const u8 = "";
            while (names.next()) |text| {
                if (names.left + 1 == components) outermost = text;
                last = text;
            }
            const path_len = entries.items(.path_len)[entry];
            add(row, if (path_len != 0) .with_path else .without_path, 1);
            if (components == 0) {
                add(row, .unnamed, 1);
                continue;
            }
            if (instanceIndex(outermost, last, components)) |index| {
                add(row, .instance_links, 1);
                add(row, .instance_unlisted, @intFromBool(index >= tables.instance.len));
                continue;
            }
            add(row, .named, 1);
            add(row, if (std.ascii.endsWithIgnoreCase(last, vi_extension)) .name_vi else .name_other_extension, 1);
            add(row, .name_has_separator, @intFromBool(std.mem.indexOfAny(u8, last, separators) != null));
            add(row, .name_unprintable, @intFromBool(!lw.bytes.allPrintable(last)));
            add(row, .self_calls, @intFromBool(std.ascii.eqlIgnoreCase(last, own)));
            for (first..entry) |earlier| {
                if (entries.items(.kind)[earlier] != Kind.iuvi.word()) continue;
                var before: Names = .init(body, entries.items(.qualified_name_at)[earlier]);
                var earlier_last: []const u8 = "";
                while (before.next()) |text| earlier_last = text;
                if (std.ascii.eqlIgnoreCase(earlier_last, last)) {
                    add(row, .repeated, 1);
                    break;
                }
            }
            if (path_len == 0) continue;
            const path = lw.blocks.View(.path).init(body[entries.items(.path_at)[entry]..][0..path_len]).?;
            var parts = path.get("components");
            var file: []const u8 = "";
            var climbs: usize = 0;
            var climbing = true;
            while (parts.next()) |part| {
                climbing = climbing and part.len == 0;
                climbs += @intFromBool(climbing);
                file = part;
            }
            const relative = path.named("path_type", PathType) == .relative;
            add(row, .path_relative, @intFromBool(relative));
            add(row, .path_without_file, @intFromBool(file.len == 0));
            add(row, .path_climbs_past_limit, @intFromBool(relative and climbs > climb_limit));
            add(row, .path_names_another, @intFromBool(file.len != 0 and !std.ascii.eqlIgnoreCase(file, last)));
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
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
    try common.pin(Key, report, name, paths, rows, &pinned);
}
