const std = @import("std");
const Allocator = std.mem.Allocator;
const blocks = @import("blocks.zig");
const bytes_of = @import("bytes.zig");
const catalogue = @import("catalogue.zig");
const compiled_code = @import("compiled_code.zig");
const container = @import("container.zig");
const images = @import("images.zig");
const links = @import("links.zig");
const root = @import("root.zig");
const t = @import("tables.zig");
const types = @import("types.zig");

pub const Key = t.AccountKey;
pub const Totals = std.EnumArray(Key, u64);

pub const file_parts = [_]Key{ .header, .info, .info_retained, .section_lengths, .alignment, .gaps, .decoded, .undecoded, .compressed };
pub const inflated_parts = [_]Key{ .inflated_decoded, .inflated_undecoded };
pub const alignment = 4;

pub const Segment = struct {
    sec_rel: ?u32,
    bytes: []const u8,
};

pub fn segments(arena: Allocator, tables: *const t.Tables) Allocator.Error!?[]const Segment {
    const data_offset = tables.container.items(.data_offset)[0];
    const info_offset = tables.container.items(.info_offset)[0];
    if (data_offset > info_offset or info_offset > tables.file.len) return null;
    const data = tables.file[data_offset..info_offset];
    const sec_rels = try arena.dupe(u32, tables.section.items(.sec_rel));
    std.mem.sort(u32, sec_rels, {}, std.sort.asc(u32));
    var list: std.ArrayList(Segment) = .empty;
    var pos: usize = 0;
    for (sec_rels) |sec_rel| {
        if (sec_rel < pos or @as(u64, sec_rel) + container.word_size > data.len) continue;
        if (sec_rel > pos) try list.append(arena, .{ .sec_rel = null, .bytes = data[pos..sec_rel] });
        const end = @as(u64, sec_rel) + container.word_size + bytes_of.be32(data, sec_rel);
        if (end > data.len) {
            try list.append(arena, .{ .sec_rel = null, .bytes = data[sec_rel..] });
            pos = data.len;
            break;
        }
        try list.append(arena, .{ .sec_rel = sec_rel, .bytes = data[sec_rel + container.word_size .. @intCast(end)] });
        pos = @intCast(end);
    }
    if (pos < data.len) try list.append(arena, .{ .sec_rel = null, .bytes = data[pos..] });
    return list.items;
}

pub fn isAlignment(gap: []const u8, at: usize, before_section: bool) bool {
    const need = std.mem.alignForward(usize, at, alignment) - at;
    return before_section and need != 0 and gap.len == need and std.mem.allEqual(u8, gap, 0);
}

pub const Split = struct {
    decoded: u64 = 0,
    image_compressed: u64 = 0,
    image_inflated: u64 = 0,
    faulted: bool = false,

    const fault: Split = .{ .faulted = true };
};

fn find(sections: []const t.SectionId, section: usize) ?usize {
    return std.mem.indexOfScalar(u32, @ptrCast(sections), @intCast(section));
}

pub fn split(gpa: Allocator, doc: *const root.Doc, section: usize) Allocator.Error!Split {
    const tables = &doc.tables;
    const body = doc.body(@fromBackingInt(@intCast(section)));
    if (find(tables.compiled_code.items(.section), section)) |row| {
        const rows = tables.compiled_code;
        if (rows.items(.fault)[row] != .none) return .fault;
        return .{ .decoded = blocks.offsetOf(.compiled_code, "located") + compiled_code.pointer.word.len() + body.len - rows.items(.chunk_at)[row] };
    }
    if (find(tables.link_info.items(.section), section)) |row| {
        const rows = tables.link_info;
        return switch (rows.items(.walk)[row]) {
            .walked => .{ .decoded = body.len },
            .stopped => .{ .decoded = rows.items(.undecoded_at)[row] + links.header.terminator_len, .faulted = true },
            .unversioned, .short, .unread => .fault,
        };
    }
    if (find(tables.heap.items(.section), section)) |row| {
        return .{ .decoded = @as(u64, tables.heap.items(.semantic_bytes)[row]) + tables.heap.items(.value_kind_bytes)[row] };
    }
    if (find(tables.type_pool.items(.section), section)) |row| {
        const pools = tables.type_pool;
        if (pools.items(.fault)[row] != .none) return .fault;
        const first = pools.items(.types_first)[row];
        var undecoded: u64 = 0;
        for (first..first + pools.items(.types_count)[row] + pools.items(.bases_count)[row]) |described| undecoded += types.undecodedTail(tables, described);
        return .{ .decoded = body.len -| undecoded };
    }
    if (find(tables.type_map.items(.section), section)) |row| {
        return if (tables.type_map.items(.fault)[row] == .none) .{ .decoded = body.len } else .fault;
    }
    if (find(tables.type_heap.items(.section), section)) |row| {
        if (tables.type_heap.items(.fault)[row] != .none) return .fault;
        return .{ .decoded = if (tables.type_heap.items(.form)[row] == .retained) 0 else body.len };
    }
    if (find(tables.data_space.items(.section), section)) |row| {
        return if (tables.data_space.items(.fault)[row] == .none) .{ .decoded = body.len } else .fault;
    }
    const decoded = tables.block_decode;
    if (section >= decoded.len) return .{};
    const layout = decoded.items(.layout)[section];
    if (layout == .none or layout == .instance_file) return .{};
    if (decoded.items(.fault)[section] != .none) return .fault;
    if (try images.account(gpa, layout, body)) |counted| {
        return .{ .decoded = counted.model_bytes, .image_compressed = counted.compressed_content_bytes, .image_inflated = counted.inflated_content_bytes };
    }
    var held: u64 = body.len - decoded.items(.undecoded)[section];
    if (layout == .emf_metafile) {
        var records = blocks.View(.emf_metafile).init(body).?.get("records");
        while (try records.next()) |record| held -= record.get("parameters").len;
    }
    return .{ .decoded = held };
}

pub const Visit = struct {
    context: *anyopaque,
    section: *const fn (context: *anyopaque, tag: u32, bytes: u64, counted: Split) Allocator.Error!void,
};

fn add(totals: *Totals, key: Key, by: u64) void {
    totals.getPtr(key).* += by;
}

pub fn accountDoc(gpa: Allocator, doc: *const root.Doc, depth: usize, visit: ?Visit) Allocator.Error!Totals {
    var totals: Totals = .initFill(0);
    const tables = &doc.tables;
    const file = tables.file;
    if (tables.container.len == 0) return totals;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const info_offset = tables.container.items(.info_offset)[0];
    const data_offset = tables.container.items(.data_offset)[0];
    const info_at = std.math.clamp(info_offset, container.header_size, file.len);
    const regular = data_offset >= container.header_size and data_offset <= info_offset and info_offset == info_at;
    const data_at = if (regular) data_offset else info_at;
    const list: []const Segment = if (regular) try segments(arena_state.allocator(), tables) orelse &.{} else &.{};

    add(&totals, .file, file.len);
    add(&totals, .header, container.header_size);
    add(&totals, .gaps, data_at - container.header_size);
    if (list.len == 0) add(&totals, .gaps, info_at - data_at);
    var scratch: container.Diagnostic = .{};
    const read = if (!regular) 0 else if (container.InfoLayout.parse(file, &scratch)) |layout| container.header_size + container.word_size + (layout.descriptorsAt() - layout.block_list_rel) + layout.descriptor_count * container.descriptor.size + if (layout.descriptor_count != 0) layout.names().len else 0 else |_| 0;
    add(&totals, .info, read);
    add(&totals, .info_retained, file.len - info_at - read);

    const sections = tables.section;
    var at: usize = 0;
    for (list, 0..) |segment, index| {
        defer at += segment.bytes.len;
        const sec_rel = segment.sec_rel orelse {
            const before_section = index + 1 < list.len and list[index + 1].sec_rel != null;
            add(&totals, if (isAlignment(segment.bytes, at, before_section)) .alignment else .gaps, segment.bytes.len);
            continue;
        };
        at += container.word_size;
        add(&totals, .section_lengths, container.word_size);
        add(&totals, .sections, 1);
        const section = std.mem.lastIndexOfScalar(u32, sections.items(.sec_rel), sec_rel).?;
        const stored = segment.bytes;
        const tag = sections.items(.tag)[section];
        if (section < tables.block_decode.len and tables.block_decode.items(.layout)[section] == .instance_file) {
            if (try instance(gpa, stored, depth, visit)) |nested| {
                inline for (comptime std.enums.values(Key)) |key| {
                    if (key != .file) add(&totals, key, nested.get(key));
                }
                add(&totals, .instance_files, 1);
            } else {
                add(&totals, .instance_files_refused, 1);
                add(&totals, .undecoded, stored.len);
                if (visit) |visitor| try visitor.section(visitor.context, tag, stored.len, .fault);
            }
            continue;
        }
        const counted = try split(gpa, doc, section);
        add(&totals, .image_compressed, counted.image_compressed);
        add(&totals, .image_inflated, counted.image_inflated);
        if (sections.items(.compressed)[section] != 0) {
            const inflated = sections.items(.body_len)[section];
            add(&totals, .compressed, stored.len);
            add(&totals, .inflated, inflated);
            add(&totals, .inflated_decoded, counted.decoded);
            add(&totals, .inflated_undecoded, inflated - counted.decoded);
            if (visit) |visitor| try visitor.section(visitor.context, tag, inflated, counted);
        } else {
            add(&totals, .decoded, counted.decoded);
            add(&totals, .undecoded, stored.len - counted.decoded);
            if (visit) |visitor| try visitor.section(visitor.context, tag, stored.len, counted);
        }
    }
    return totals;
}

fn instance(gpa: Allocator, stored: []const u8, depth: usize, visit: ?Visit) Allocator.Error!?Totals {
    if (depth >= t.max_instance_depth) return null;
    var nested = root.Doc.parse(gpa, stored, .{ .spans = true }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return null,
    };
    defer nested.deinit(gpa);
    return try accountDoc(gpa, &nested, depth + 1, visit);
}

pub fn account(gpa: Allocator, file: []const u8, diagnostic: *container.Diagnostic) container.ParseError!Totals {
    var doc = try root.Doc.parse(gpa, file, .{ .spans = true, .diagnostic = diagnostic });
    defer doc.deinit(gpa);
    return accountDoc(gpa, &doc, 0, null);
}
