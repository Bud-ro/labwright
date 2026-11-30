const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const bytes = lw.bytes;
const c = lw.container;

pub const name = "container";

pub const Key = enum {
    emit_identity,
    data_tiling,
    peel,
    pre_gap_marker,
    pre_gap_zero,
    pre_gap_flags,
    final_entry_descriptor,
    final_entry,
    reserved_words,
    name_offset,
    name_table_header,
    descriptor_word0,
    descriptor_space,
    name_mismatch,
    name_table_sec_rel,
    segment_edit,
    edit_noop,
    edit_grow,
    edit_shrink,
    block_inventory,
    embedded_vi,
    library_names,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const reserved = struct {
    const at = c.header_size;
    const marker_at = at + 2 * c.word_size;
    const marker = c.header_size;
};
const pre_gap_space_at = c.word_size;
const font_table = lw.catalogue.BlockTag.ftab.word();
const tag_store = lw.catalogue.BlockTag.vits.word();
const embedded_vis = lw.catalogue.BlockTag.vins.word();
const library_names = lw.catalogue.BlockTag.libn.word();
const resource_magic = "RSRC";
const vi_file_type = "LVIN";
const segment_growth: [6]u8 = @splat(0x5a);
const stored_growth: [8]u8 = @splat(0xab);
const min_shrinkable = 2;

fn tiles(data: []const u8, list: []const common.Segment) bool {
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

fn firstSection(list: []const common.Segment) ?common.Segment {
    var found: ?common.Segment = null;
    for (list) |segment| {
        const sec_rel = segment.sec_rel orelse continue;
        if (found == null or sec_rel < found.?.sec_rel.?) found = segment;
    }
    return found;
}

fn segmentEditHolds(arena: Allocator, doc: *const lw.Doc, target: common.Segment) Allocator.Error!bool {
    const grown = try std.mem.concat(arena, u8, &.{ target.bytes, &segment_growth });
    const out = try common.emitted(arena, doc, false, &.{.{ .sec_rel = target.sec_rel.?, .payload = grown }}) orelse return false;
    const edited = try common.parsed(arena, out) orelse return false;
    const again = try common.emitted(arena, &edited, true, &.{}) orelse return false;
    if (!std.mem.eql(u8, again, out)) return false;
    const list = try common.segments(arena, &edited) orelse return false;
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
    for (0..common.ownSections(&edited)) |row| {
        const stored = edited.stored(common.sectionId(row));
        if (sameSection(&edited, row, doc, target)) {
            if (!found and !std.mem.eql(u8, stored, payload)) return false;
            found = true;
            continue;
        }
        var original = common.ownSections(doc);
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

fn layoutLaws(arena: Allocator, vi: *const Vi, doc: *const lw.Doc, layout: c.InfoLayout, row: *Row) Allocator.Error!void {
    const info = layout.info;
    const tables = &doc.tables;
    const own = common.ownSections(doc);

    const whole = try common.emitted(arena, doc, true, &.{});
    if (whole == null or !std.mem.eql(u8, whole.?, vi.bytes)) row.getPtr(.emit_identity).* += 1;

    const list = try common.segments(arena, doc);
    const data = vi.bytes[tables.container.items(.data_offset)[0]..tables.container.items(.info_offset)[0]];
    if (list == null or !tiles(data, list.?)) row.getPtr(.data_tiling).* += 1;

    const entries = layout.block_list_rel + c.word_size;
    if (layout.descriptor_count != 0) {
        var total: u64 = 0;
        for (0..layout.block_count) |block| total += @as(u64, word(info, entries + block * c.block_entry.size + c.block_entry.section_count_minus1)) + 1;
        if (layout.descriptor_count < total) row.getPtr(.peel).* += 1;
    }

    if (layout.descriptor_count != 0 and layout.has_final_entry) {
        const pre_gap = layout.block_list_rel + layout.blockListLength();
        const flags = word(info, pre_gap + pre_gap_space_at);
        const entry = entries + layout.block_count * c.block_entry.size;
        const tag = word(info, entry + c.block_entry.tag);
        const marks_table = tag == font_table or tag == tag_store;
        const own_word = c.spaceWord(.own);
        if (!marks_table) row.getPtr(.pre_gap_marker).* += 1;
        if (word(info, entry + c.block_entry.section_count_minus1) != 0 or word(info, pre_gap) != 0) row.getPtr(.pre_gap_zero).* += 1;
        if ((flags == own_word) != (tables.section.len > own) or (flags != own_word and flags != c.spaceWord(.embedded))) row.getPtr(.pre_gap_flags).* += 1;
        if (layout.finalEntrySecRel() == null) row.getPtr(.final_entry_descriptor).* += 1;
        if (marks_table) {
            const listed = try common.inventory(arena, doc);
            if (std.mem.indexOfScalar(u32, listed, tag) == null) row.getPtr(.final_entry).* += 1;
        }
    }

    if (word(info, reserved.at) != 0 or word(info, reserved.at + c.word_size) != 0 or word(info, reserved.marker_at) != reserved.marker) {
        row.getPtr(.reserved_words).* += 1;
    }
    const name_len = layout.name_end - layout.name_at;
    if (layout.block_list_rel == c.info.min_name_offset and name_len != 0 and word(info, c.info.vi_name_offset) != info.len - name_len) {
        row.getPtr(.name_offset).* += 1;
    }

    if (layout.descriptor_count != 0) {
        if (layout.name_at - layout.name_table_at != c.name_table.header_size) row.getPtr(.name_table_header).* += 1;
        for (0..layout.descriptor_count) |index| {
            const at = layout.descriptorsAt() + index * c.descriptor.size;
            const space = word(info, at + c.descriptor.space);
            if (word(info, at) != 0) row.getPtr(.descriptor_word0).* += 1;
            if (space != c.spaceWord(.own) and space != c.spaceWord(.embedded)) row.getPtr(.descriptor_space).* += 1;
        }
        if (name_len != 0) if (doc.name()) |named| {
            if (!std.mem.eql(u8, named, info[layout.name_at + 1 .. layout.name_end])) row.getPtr(.name_mismatch).* += 1;
        };
    }

    if (layout.nameTableSecRel()) |sec_rel| {
        if (sec_rel >= tables.container.items(.data_size)[0]) row.getPtr(.name_table_sec_rel).* += 1;
    }

    if (list) |known| if (firstSection(known)) |target| {
        if (!try segmentEditHolds(arena, doc, target)) row.getPtr(.segment_edit).* += 1;
    };

    if (own != 0) {
        const sec_rels = tables.section.items(.sec_rel)[0..own];
        var target: usize = 0;
        for (sec_rels, 0..) |sec_rel, at| {
            if (sec_rel < sec_rels[target]) target = at;
        }
        const stored = doc.stored(common.sectionId(target));
        const same = try common.emitted(arena, doc, false, &.{.{ .sec_rel = sec_rels[target], .payload = stored }});
        if (same == null or !std.mem.eql(u8, same.?, vi.bytes)) row.getPtr(.edit_noop).* += 1;
        const grown = try std.mem.concat(arena, u8, &.{ stored, &stored_growth });
        if (!try storedEditHolds(arena, doc, target, grown)) row.getPtr(.edit_grow).* += 1;
        if (stored.len >= min_shrinkable and !try storedEditHolds(arena, doc, target, stored[0 .. stored.len / 2])) row.getPtr(.edit_shrink).* += 1;
    }
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    var arena_state: std.heap.ArenaAllocator = .init(vi.gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const tables = &doc.tables;
    const own = common.ownSections(doc);

    const listed = try common.inventory(arena, doc);
    for (tables.section.items(.tag)[0..own]) |tag| {
        if (std.mem.indexOfScalar(u32, listed, tag) == null) {
            row.getPtr(.block_inventory).* += 1;
            break;
        }
    }

    for (own..tables.section.len) |section| {
        const stored = doc.stored(common.sectionId(section));
        const tag = tables.section.items(.tag)[section];
        if (tag == embedded_vis) {
            const framed = stored.len >= c.header.file_type + vi_file_type.len and std.mem.startsWith(u8, stored, resource_magic) and
                std.mem.eql(u8, stored[c.header.file_type..][0..vi_file_type.len], vi_file_type);
            if (!framed or try common.parsed(arena, stored) == null) row.getPtr(.embedded_vi).* += 1;
        } else if (tag == library_names) {
            if (bytes.countPrintable(stored) < stored.len / 2) row.getPtr(.library_names).* += 1;
        }
    }

    var diagnostic: lw.Diagnostic = .{};
    const layout = c.InfoLayout.parse(vi.bytes, &diagnostic) catch return;
    try layoutLaws(arena, vi, doc, layout, row);
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    try common.pin(Key, report, name, paths, rows, std.enums.values(Key));
}
