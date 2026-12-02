const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const bytes = lw.bytes;
const c = lw.container;

pub const name = "container";
pub const holds_instance_files = true;

pub const Key = enum {
    descriptors,
    named,
    unnamed,
    section_id_not_ordinal,
    instance_directories,
    instances,
    file_type_vi,
    file_type_control,
    file_type_library,
    file_type_menu,
    info_layout,
    file_type,
    creator,
    format_version,
    header_copy,
    descriptor_runs,
    section_unlisted,
    section_row,
    section_id_order,
    descriptor_word8,
    name_offset,
    name_tiling,
    name_unreferenced,
    name_span,
    vi_name,
    instance_directory,
    instance_file,
    block_inventory,
    emit_identity,
    data_tiling,
    segment_edit,
    edit_noop,
    edit_grow,
    edit_shrink,
    reserved_words,
    descriptor_word16,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const required = [_]Key{ .descriptors, .named, .unnamed, .section_id_not_ordinal, .instance_directories, .instances, .file_type_vi, .file_type_control, .file_type_library, .file_type_menu };

const zero = [_]Key{
    .info_layout,
    .file_type,
    .creator,
    .format_version,
    .header_copy,
    .descriptor_runs,
    .section_unlisted,
    .section_row,
    .section_id_order,
    .descriptor_word8,
    .name_offset,
    .name_tiling,
    .name_unreferenced,
    .name_span,
    .vi_name,
    .instance_directory,
    .instance_file,
    .block_inventory,
    .emit_identity,
    .data_tiling,
    .segment_edit,
    .edit_noop,
    .edit_grow,
    .edit_shrink,
};

const pinned = [_]Key{ .reserved_words, .descriptor_word16 };

const reserved_words = [_]u32{ 0, 0, c.header_size };
const format_version = 3;
const creator = common.fourCc("LBVW");
const vi_file_type = common.fourCc("LVIN");
const control_file_type = common.fourCc("LVCC");
const library_file_type = common.fourCc("LVAR");
const menu_file_type = common.fourCc("LMNU");
const Tag = lw.catalogue.BlockTag;
const instances_tag = Tag.vins.word();
const save_record_tag = Tag.lvsr.word();
const instance_directory = struct {
    const index = 0;
    const count_len = c.word_size;
    const slot_len = 256;
};
const segment_growth: [6]u8 = @splat(0x5a);
const stored_growth: [8]u8 = @splat(0xab);
const min_shrinkable = 2;

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

fn tiles(data: []const u8, list: []const lw.accounting.Segment) bool {
    var at: usize = 0;
    for (list) |segment| {
        if (segment.sec_rel != null) {
            if (at + c.word_size > data.len or bytes.be32(data, at) != segment.bytes.len) return false;
            at += c.word_size;
        }
        if (at + segment.bytes.len > data.len or !std.mem.eql(u8, data[at..][0..segment.bytes.len], segment.bytes)) return false;
        at += segment.bytes.len;
    }
    return at == data.len;
}

fn firstSection(list: []const lw.accounting.Segment) ?lw.accounting.Segment {
    var found: ?lw.accounting.Segment = null;
    for (list) |segment| {
        const sec_rel = segment.sec_rel orelse continue;
        if (found == null or sec_rel < found.?.sec_rel.?) found = segment;
    }
    return found;
}

fn segmentEditHolds(arena: Allocator, doc: *const lw.Doc, target: lw.accounting.Segment) Allocator.Error!bool {
    const grown = try std.mem.concat(arena, u8, &.{ target.bytes, &segment_growth });
    const out = try common.emitted(arena, doc, false, &.{.{ .sec_rel = target.sec_rel.?, .payload = grown }}) orelse return false;
    const edited = try common.parsed(arena, out) orelse return false;
    const again = try common.emitted(arena, &edited, true, &.{}) orelse return false;
    if (!std.mem.eql(u8, again, out)) return false;
    const list = try lw.accounting.segments(arena, &edited.tables) orelse return false;
    for (list) |segment| {
        if (segment.sec_rel == target.sec_rel) return std.mem.eql(u8, segment.bytes, grown);
    }
    return false;
}

fn sameSection(doc: *const lw.Doc, row: usize, other: *const lw.Doc, other_row: usize) bool {
    const a = doc.tables.section;
    const b = other.tables.section;
    return a.items(.tag)[row] == b.items(.tag)[other_row] and a.items(.index)[row] == b.items(.index)[other_row];
}

fn storedEditHolds(arena: Allocator, doc: *const lw.Doc, target: usize, payload: []const u8) Allocator.Error!bool {
    const sec_rel = doc.tables.section.items(.sec_rel)[target];
    const out = try common.emitted(arena, doc, false, &.{.{ .sec_rel = sec_rel, .payload = payload }}) orelse return false;
    var diagnostic: lw.Diagnostic = .{};
    _ = c.InfoLayout.parse(out, &diagnostic) catch return false;
    const edited = try common.parsed(arena, out) orelse return false;
    var found = false;
    for (0..edited.tables.section.len) |row| {
        const stored = edited.stored(common.sectionId(row));
        if (sameSection(&edited, row, doc, target)) {
            if (!found and !std.mem.eql(u8, stored, payload)) return false;
            found = true;
            continue;
        }
        var original = doc.tables.section.len;
        while (original > 0) {
            original -= 1;
            if (sameSection(&edited, row, doc, original)) break;
        } else return false;
        if (!std.mem.eql(u8, stored, doc.stored(common.sectionId(original)))) return false;
    }
    return found;
}

fn word(info: []const u8, at: usize) u32 {
    return bytes.be32(info, at);
}

fn pascalEnd(table: []const u8, at: usize) ?usize {
    if (at >= table.len) return null;
    const end = at + 1 + table[at];
    return if (end <= table.len) end else null;
}

fn descriptorLaws(arena: Allocator, doc: *const lw.Doc, layout: c.InfoLayout, row: *Row) Allocator.Error!void {
    const info = layout.info;
    const sections = doc.tables.section;
    const names = layout.names();
    const referenced = try arena.alloc(bool, names.len);
    @memset(referenced, false);
    const entries = layout.block_list_rel + c.word_size;
    var total: u64 = 0;
    for (0..layout.block_count) |block| total += @as(u64, word(info, entries + block * c.block_entry.size + c.block_entry.section_count_minus1)) + 1;
    if (layout.descriptor_count != total) {
        add(row, .descriptor_runs, 1);
        return;
    }
    add(row, .descriptors, layout.descriptor_count);
    if (sections.len != layout.descriptor_count) {
        add(row, .section_unlisted, 1);
        return;
    }
    const info_at = doc.tables.container.items(.info_offset)[0];
    var at = layout.descriptorsAt();
    var section: usize = 0;
    for (0..layout.block_count) |block| {
        const entry = entries + block * c.block_entry.size;
        const tag = word(info, entry + c.block_entry.tag);
        var previous: ?i32 = null;
        for (0..word(info, entry + c.block_entry.section_count_minus1) + 1) |index| {
            const record = info[at..][0..c.descriptor.size];
            const id: i32 = @bitCast(word(record, c.descriptor.section_id));
            const name_offset = word(record, c.descriptor.name_offset);
            const word16 = word(record, c.descriptor.word16);
            if (sections.items(.tag)[section] != tag or sections.items(.index)[section] != index or sections.items(.section_id)[section] != id or
                sections.items(.name_offset)[section] != name_offset or sections.items(.word16)[section] != word16 or
                sections.items(.sec_rel)[section] != word(record, c.descriptor.sec_rel)) add(row, .section_row, 1);
            if (previous) |before| add(row, .section_id_order, @intFromBool(id <= before));
            previous = id;
            add(row, .section_id_not_ordinal, @intFromBool(id != index));
            add(row, .descriptor_word8, @intFromBool(word(record, c.descriptor.word8) != 0));
            add(row, .descriptor_word16, @intFromBool(word16 != 0));
            const name_at = sections.items(.name_at)[section];
            const name_len = sections.items(.name_len)[section];
            if (name_offset == c.unnamed) {
                add(row, .unnamed, 1);
                add(row, .name_span, @intFromBool(name_len != 0));
            } else if (pascalEnd(names, name_offset)) |end| {
                add(row, .named, 1);
                referenced[name_offset] = true;
                add(row, .name_span, @intFromBool(name_at != info_at + layout.name_table_at + name_offset + 1 or name_len != end - name_offset - 1));
                if (tag == save_record_tag) add(row, .vi_name, @intFromBool(name_offset != 0));
            } else add(row, .name_offset, 1);
            at += c.descriptor.size;
            section += 1;
        }
    }
    var start: usize = 0;
    while (pascalEnd(names, start)) |end| : (start = end) {
        add(row, .name_unreferenced, @intFromBool(!referenced[start]));
        add(row, .name_offset, std.mem.countScalar(bool, referenced[start + 1 .. end], true));
    }
    add(row, .name_tiling, @intFromBool(start != names.len));
    if (names.len != 0) {
        const first = names[1 .. pascalEnd(names, 0) orelse 1];
        const named = doc.name() orelse "";
        add(row, .vi_name, @intFromBool(!std.mem.eql(u8, first, named)));
    }
}

fn instanceLaws(arena: Allocator, doc: *const lw.Doc, row: *Row) Allocator.Error!void {
    const sections = doc.tables.section;
    var directory: ?[]const u8 = null;
    var instances: usize = 0;
    for (sections.items(.tag), sections.items(.index), 0..) |tag, index, section| {
        if (tag != instances_tag) continue;
        const stored = doc.stored(common.sectionId(section));
        if (index == instance_directory.index) {
            directory = stored;
            add(row, .instance_directories, 1);
            continue;
        }
        const listed = directory orelse {
            add(row, .instance_directory, 1);
            return;
        };
        const slot_at = instance_directory.count_len + instances * instance_directory.slot_len;
        instances += 1;
        add(row, .instances, 1);
        const embedded = try common.parsed(arena, stored) orelse {
            add(row, .instance_file, 1);
            continue;
        };
        add(row, .instance_file, @intFromBool(embedded.tables.container.items(.file_type)[0] != vi_file_type));
        if (slot_at + instance_directory.slot_len > listed.len) continue;
        const slot = listed[slot_at..][0..instance_directory.slot_len];
        const named = slot[1..][0..@min(slot[0], slot.len - 1)];
        const padded = std.mem.allEqual(u8, slot[1 + named.len ..], 0);
        if (!padded or !std.mem.eql(u8, named, embedded.name() orelse "")) add(row, .instance_directory, 1);
    }
    const listed = directory orelse {
        add(row, .instance_directory, @intFromBool(instances != 0));
        return;
    };
    const sized = listed.len == instance_directory.count_len + instances * instance_directory.slot_len;
    if (!sized or word(listed, 0) != instances) add(row, .instance_directory, 1);
}

fn layoutLaws(arena: Allocator, vi: *const Vi, doc: *const lw.Doc, layout: c.InfoLayout, row: *Row) Allocator.Error!void {
    const info = layout.info;
    const tables = &doc.tables;

    const whole = try common.emitted(arena, doc, true, &.{});
    if (whole == null or !std.mem.eql(u8, whole.?, vi.bytes)) add(row, .emit_identity, 1);

    const list = try lw.accounting.segments(arena, &doc.tables);
    const data = vi.bytes[tables.container.items(.data_offset)[0]..tables.container.items(.info_offset)[0]];
    if (list == null or !tiles(data, list.?)) add(row, .data_tiling, 1);

    add(row, .header_copy, @intFromBool(!std.mem.eql(u8, info[0..c.header_size], vi.bytes[0..c.header_size])));
    for (reserved_words, 0..) |want, at| {
        if (word(info, c.info.reserved + at * c.word_size) != want) {
            add(row, .reserved_words, 1);
            break;
        }
    }
    try descriptorLaws(arena, doc, layout, row);

    if (list) |known| if (firstSection(known)) |target| {
        if (!try segmentEditHolds(arena, doc, target)) add(row, .segment_edit, 1);
    };

    if (tables.section.len != 0) {
        const sec_rels = tables.section.items(.sec_rel);
        var target: usize = 0;
        for (sec_rels, 0..) |sec_rel, at| {
            if (sec_rel < sec_rels[target]) target = at;
        }
        const stored = doc.stored(common.sectionId(target));
        const same = try common.emitted(arena, doc, false, &.{.{ .sec_rel = sec_rels[target], .payload = stored }});
        if (same == null or !std.mem.eql(u8, same.?, vi.bytes)) add(row, .edit_noop, 1);
        const grown = try std.mem.concat(arena, u8, &.{ stored, &stored_growth });
        if (!try storedEditHolds(arena, doc, target, grown)) add(row, .edit_grow, 1);
        if (stored.len >= min_shrinkable and !try storedEditHolds(arena, doc, target, stored[0 .. stored.len / 2])) add(row, .edit_shrink, 1);
    }
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    var arena_state: std.heap.ArenaAllocator = .init(vi.gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const tables = &doc.tables;

    const listed = try common.inventory(arena, doc);
    for (tables.section.items(.tag)) |tag| {
        if (std.mem.indexOfScalar(u32, listed, tag) == null) {
            add(row, .block_inventory, 1);
            break;
        }
    }
    const file_type = tables.container.items(.file_type)[0];
    add(row, .file_type_vi, @intFromBool(file_type == vi_file_type));
    add(row, .file_type_control, @intFromBool(file_type == control_file_type));
    add(row, .file_type_library, @intFromBool(file_type == library_file_type));
    add(row, .file_type_menu, @intFromBool(file_type == menu_file_type));
    add(row, .file_type, @intFromBool(std.mem.indexOfScalar(u32, &.{ vi_file_type, control_file_type, library_file_type, menu_file_type }, file_type) == null));
    add(row, .creator, @intFromBool(tables.container.items(.creator)[0] != creator));
    add(row, .format_version, @intFromBool(tables.container.items(.format_version)[0] != format_version));
    try instanceLaws(arena, doc, row);

    var diagnostic: lw.Diagnostic = .{};
    const layout = c.InfoLayout.parse(vi.bytes, &diagnostic) catch {
        add(row, .info_layout, 1);
        return;
    };
    try layoutLaws(arena, vi, doc, layout, row);
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    const sums = common.sum(Key, rows);
    std.debug.print("{s}:", .{name});
    inline for (comptime std.enums.values(Key)) |key| std.debug.print(" {s}={d}", .{ @tagName(key), sums.get(key) });
    std.debug.print("\n", .{});
    for (required) |key| {
        if (sums.get(key) == 0) report.fail(name, null, "{s}: expected some, actual 0", .{@tagName(key)});
    }
    if (sums.get(.named) + sums.get(.unnamed) != sums.get(.descriptors)) report.fail(name, null, "named and unnamed: expected {d}, actual {d}", .{ sums.get(.descriptors), sums.get(.named) + sums.get(.unnamed) });
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
    try common.pin(Key, report, name, paths, rows, &pinned);
}
