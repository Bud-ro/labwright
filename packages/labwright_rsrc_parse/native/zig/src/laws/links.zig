const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const links = lw.links;
const Kind = lw.catalogue.LinkKind;

pub const name = "links";
pub const holds_instance_files = true;

pub const Key = enum {
    sections,
    rows,
    walked,
    stopped,
    unversioned,
    short,
    unread,
    start_plain,
    start_library,
    library_after_13,
    entries,
    entries_stated,
    count_differs,
    untiled,
    kind_unlisted,
    name_outside_entry,
    path_outside_entry,
    named,
    names,
    name_unprintable,
    members,
    members_named,
    member_misframed,
    member_not_vi,
    member_path_not_class,
    with_path_record,
    paths,
    path_empty,
    path_other,
    sub_vis,
    sub_vis_named,
    sub_vis_with_path,
    undecoded_bytes,
    version_differs,
    terminator_differs,
    root_differs,
    root_of_control,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

pub const vi_extension = ".vi";
pub const class_extension = ".lvclass";
pub const format_version = 1;
pub const terminator = 3;

const required = [_]Key{ .walked, .start_plain, .start_library, .entries, .named, .paths, .sub_vis, .sub_vis_named, .sub_vis_with_path, .root_of_control, .members, .members_named };

const zero = [_]Key{ .member_misframed, .member_not_vi, .member_path_not_class, .name_unprintable, .short, .unread, .unversioned, .count_differs, .untiled, .kind_unlisted, .name_outside_entry, .path_outside_entry, .version_differs, .terminator_differs, .root_differs, .library_after_13 };

const pinned = [_]Key{.stopped};

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

const control_root = lw.blocks.fourCc("LVCC");

fn rootOf(tag: u32) u32 {
    const Tag = lw.catalogue.BlockTag;
    const fourCc = lw.blocks.fourCc;
    return if (tag == Tag.livi.word()) fourCc("LVIN") else if (tag == Tag.libd.word()) fourCc("BDHP") else if (tag == Tag.lifp.word()) fourCc("FPHP") else fourCc("VIDS");
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    for (tables.section.items(.tag)) |tag| add(row, .sections, @intFromBool(links.holds(tag)));
    const infos = tables.link_info;
    const entries = tables.link_entry;
    const major: ?u8 = if (std.mem.indexOfScalar(u32, tables.section.items(.tag), lw.catalogue.BlockTag.vers.word())) |vers| saved: {
        break :saved if (lw.data_space.versionWord(doc.stored(common.sectionId(vers)))) |word| lw.blocks.Version.of(word).major else null;
    } else null;
    for (0..infos.len) |info| {
        add(row, .rows, 1);
        const section = infos.items(.section)[info];
        const body = doc.body(section);
        const walk = infos.items(.walk)[info];
        add(row, switch (walk) {
            .walked => .walked,
            .stopped => .stopped,
            .unversioned => .unversioned,
            .short => .short,
            .unread => .unread,
        }, 1);
        if (walk == .short or walk == .unread) continue;
        const end = body.len - links.header.terminator_len;
        const start = infos.items(.start)[info];
        add(row, switch (start) {
            .plain => .start_plain,
            .library => .start_library,
        }, 1);
        if (major) |saved| add(row, .library_after_13, @intFromBool(start == .library and saved >= links.header.first_unlibraried_major));
        add(row, .version_differs, @intFromBool(lw.bytes.be16(body, 0) != format_version));
        add(row, .terminator_differs, @intFromBool(lw.bytes.be16(body, end) != terminator));
        const tag = tables.section.items(.tag)[@backingInt(section)];
        const root = lw.bytes.be32(body, links.header.root_kind_at);
        const of_control = tag == lw.catalogue.BlockTag.livi.word() and root == control_root;
        add(row, .root_of_control, @intFromBool(of_control));
        add(row, .root_differs, @intFromBool(!of_control and root != rootOf(tag)));
        const first = infos.items(.entries_first)[info];
        const count = infos.items(.entries_count)[info];
        const stops = infos.items(.undecoded_at)[info];
        add(row, .entries, count);
        add(row, .entries_stated, infos.items(.entry_count)[info]);
        add(row, .count_differs, @intFromBool(walk == .walked and count != infos.items(.entry_count)[info]));
        add(row, .undecoded_bytes, end - stops);
        var at = infos.items(.entries_at)[info];
        for (first..first + count) |entry| {
            const entry_at = entries.items(.at)[entry];
            const entry_end = entries.items(.end)[entry];
            add(row, .untiled, @intFromBool(entry_at != at or entry_end < entry_at + links.entry.head_len or entry_end > end));
            at = entry_end;
            const kind: Kind = @fromBackingInt(entries.items(.kind)[entry]);
            add(row, .kind_unlisted, @intFromBool(std.enums.tagName(Kind, kind) == null));
            add(row, .sub_vis, @intFromBool(kind == .iuvi));
            const name_at = entries.items(.qualified_name_at)[entry];
            const names_member = kind.namesMember() orelse false;
            var member_named = false;
            if (name_at != 0) {
                add(row, .named, 1);
                add(row, .sub_vis_named, @intFromBool(kind == .iuvi));
                var text_at: usize = name_at + 4;
                const components = lw.bytes.be32(body, name_at);
                for (0..components) |component| {
                    var text = body[text_at + 1 ..][0..body[text_at]];
                    text_at += 1 + text.len;
                    add(row, .names, 1);
                    if (names_member and component + 1 == components) {
                        add(row, .members, 1);
                        text = links.memberName(text) orelse {
                            add(row, .member_misframed, 1);
                            continue;
                        };
                        member_named = text.len != 0;
                        add(row, .members_named, @intFromBool(member_named));
                        add(row, .member_not_vi, @intFromBool(member_named and !std.ascii.endsWithIgnoreCase(text, vi_extension)));
                    }
                    add(row, .name_unprintable, @intFromBool(!lw.bytes.allPrintable(text)));
                }
                add(row, .member_misframed, @intFromBool(names_member and components == 0));
                add(row, .name_outside_entry, @intFromBool(name_at < entry_at + links.entry.head_len or text_at > entry_end));
            }
            const path_at = entries.items(.path_at)[entry];
            if (member_named) add(row, .member_path_not_class, @intFromBool(!std.ascii.endsWithIgnoreCase(body[path_at..][0..entries.items(.path_len)[entry]], class_extension)));
            if (path_at != 0) {
                add(row, .with_path_record, 1);
                const path_len = entries.items(.path_len)[entry];
                add(row, .path_outside_entry, @intFromBool(path_at < entry_at + links.entry.head_len or path_at + path_len > entry_end));
                const stated = lw.bytes.be32(body, path_at + links.path.length_at);
                add(row, if (path_len != 0) .paths else if (stated == 0) .path_empty else .path_other, 1);
                add(row, .sub_vis_with_path, @intFromBool(kind == .iuvi and path_len != 0));
            }
        }
        add(row, .untiled, @intFromBool(at != stops and count != 0 and walk == .walked));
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
    if (sums.get(.rows) != sums.get(.sections)) report.fail(name, null, "rows: expected {d}, actual {d}", .{ sums.get(.sections), sums.get(.rows) });
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
    try common.pin(Key, report, name, paths, rows, &pinned);
}
