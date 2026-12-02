const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;

pub const name = "reemit";
pub const holds_instance_files = true;

pub const Key = enum { redeflate, reencoded, realigned, grown, aligned, moved_packed, moved_realigned, moved_shrunk, moved_last };

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const growth: [3]u8 = @splat(0);
const alignment = 4;
const stored_growth: [5]u8 = @splat(0xc3);
const min_shrinkable = 2;

fn isSegment(list: []const lw.accounting.Segment, sec_rel: u32) bool {
    for (list) |segment| {
        if (segment.sec_rel == sec_rel) return true;
    }
    return false;
}

fn enveloped(arena: Allocator, body: []const u8) Allocator.Error![]const u8 {
    var out: std.Io.Writer.Allocating = .init(arena);
    try lw.inflate.deflate(arena, &out, body);
    return out.written();
}

fn opens(arena: Allocator, payload: []const u8, body: []const u8) Allocator.Error!bool {
    const back = try arena.alloc(u8, body.len);
    const len = try lw.inflate.inflateInto(payload, back) orelse return false;
    return len == body.len and std.mem.eql(u8, back, body);
}

fn sameContent(doc: *const lw.Doc, again: *const lw.Doc) bool {
    const a = doc.tables.section;
    const b = again.tables.section;
    if (a.len != b.len) return false;
    for (0..a.len) |row| {
        if (a.items(.tag)[row] != b.items(.tag)[row] or a.items(.index)[row] != b.items(.index)[row] or
            a.items(.compressed)[row] != b.items(.compressed)[row] or
            !std.mem.eql(u8, doc.body(common.sectionId(row)), again.body(common.sectionId(row)))) return false;
    }
    return true;
}

fn holds(arena: Allocator, doc: *const lw.Doc, realign: bool, edits: []const lw.Edit) Allocator.Error!bool {
    const out = try common.emitted(arena, doc, realign, edits) orelse return false;
    const again = try common.parsed(arena, out) orelse return false;
    return sameContent(doc, &again);
}

fn onlyPayloadChanged(arena: Allocator, doc: *const lw.Doc, target: usize, payload: []const u8, realign: bool) Allocator.Error!bool {
    const before = doc.tables.section;
    const edit: lw.Edit = .{ .sec_rel = before.items(.sec_rel)[target], .payload = payload };
    const out = try common.emitted(arena, doc, realign, &.{edit}) orelse return false;
    const again = try common.parsed(arena, out) orelse return false;
    const after = again.tables.section;
    if (after.len != before.len) return false;
    for (0..before.len) |row| {
        if (before.items(.tag)[row] != after.items(.tag)[row] or before.items(.index)[row] != after.items(.index)[row] or
            before.items(.section_id)[row] != after.items(.section_id)[row] or before.items(.name_offset)[row] != after.items(.name_offset)[row] or
            before.items(.word16)[row] != after.items(.word16)[row] or !std.mem.eql(u8, doc.sectionName(common.sectionId(row)), again.sectionName(common.sectionId(row)))) return false;
        const want = if (row == target) payload else doc.stored(common.sectionId(row));
        if (!std.mem.eql(u8, again.stored(common.sectionId(row)), want)) return false;
    }
    return true;
}

fn movingEdits(arena: Allocator, doc: *const lw.Doc, list: []const lw.accounting.Segment, row: *Row) Allocator.Error!void {
    const sections = doc.tables.section;
    var lowest: ?usize = null;
    var highest: ?usize = null;
    for (sections.items(.sec_rel), 0..) |sec_rel, at| {
        if (!isSegment(list, sec_rel)) continue;
        if (lowest == null or sec_rel < sections.items(.sec_rel)[lowest.?]) lowest = at;
        if (highest == null or sec_rel > sections.items(.sec_rel)[highest.?]) highest = at;
    }
    if (lowest) |target| {
        const stored = doc.stored(common.sectionId(target));
        const grown = try std.mem.concat(arena, u8, &.{ stored, &stored_growth });
        if (!try onlyPayloadChanged(arena, doc, target, grown, false)) row.getPtr(.moved_packed).* += 1;
        if (!try onlyPayloadChanged(arena, doc, target, grown, true)) row.getPtr(.moved_realigned).* += 1;
        if (stored.len >= min_shrinkable and !try onlyPayloadChanged(arena, doc, target, stored[0 .. stored.len / 2], true)) row.getPtr(.moved_shrunk).* += 1;
    }
    if (highest) |target| {
        const grown = try std.mem.concat(arena, u8, &.{ doc.stored(common.sectionId(target)), &stored_growth });
        if (!try onlyPayloadChanged(arena, doc, target, grown, true)) row.getPtr(.moved_last).* += 1;
    }
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    var arena_state: std.heap.ArenaAllocator = .init(vi.gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const list = try lw.accounting.segments(arena, &doc.tables) orelse return;
    const sections = doc.tables.section;
    const own = sections.len;
    try movingEdits(arena, doc, list, row);
    if (own == 0) return;

    var edits: std.ArrayList(lw.Edit) = .empty;
    for (sections.items(.sec_rel)[0..own], sections.items(.compressed)[0..own], 0..) |sec_rel, compressed, section| {
        if (std.mem.indexOfScalar(u32, sections.items(.sec_rel)[0..section], sec_rel) != null or !isSegment(list, sec_rel)) continue;
        if (compressed == 0) {
            try edits.append(arena, .{ .sec_rel = sec_rel, .payload = doc.stored(common.sectionId(section)) });
            continue;
        }
        const body = doc.body(common.sectionId(section));
        const payload = try enveloped(arena, body);
        if (!try opens(arena, payload, body)) row.getPtr(.redeflate).* += 1;
        try edits.append(arena, .{ .sec_rel = sec_rel, .payload = payload });
    }
    if (!try holds(arena, doc, false, edits.items)) row.getPtr(.reencoded).* += 1;
    if (!try holds(arena, doc, true, edits.items)) row.getPtr(.realigned).* += 1;

    const first = common.sectionId(0);
    const compressed = sections.items(.compressed)[0] != 0;
    const grown = try std.mem.concat(arena, u8, &.{ doc.body(first), &growth });
    const edit: lw.Edit = .{ .sec_rel = sections.items(.sec_rel)[0], .payload = grown, .deflate = compressed };
    const out = try common.emitted(arena, doc, true, &.{edit});
    const again = if (out) |file| try common.parsed(arena, file) else null;
    const regrown = if (again) |*edited| edited.tables.section.len == own and std.mem.eql(u8, edited.body(first), grown) and
        edited.tables.section.items(.compressed)[0] == sections.items(.compressed)[0] else false;
    if (!regrown) {
        row.getPtr(.grown).* += 1;
        return;
    }
    for (again.?.tables.section.items(.sec_rel)[0..own]) |sec_rel| {
        if (sec_rel % alignment != 0) row.getPtr(.aligned).* += 1;
    }
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    try common.pin(Key, report, name, paths, rows, std.enums.values(Key));
}
