const std = @import("std");
const Allocator = std.mem.Allocator;
const bytes = @import("bytes.zig");
const container = @import("container.zig");
const inflate = @import("inflate.zig");
const t = @import("tables.zig");

pub const Edit = struct {
    sec_rel: u32,
    payload: []const u8,
    deflate: bool = false,
};

pub const Options = struct {
    realign: bool = true,
    diagnostic: ?*container.Diagnostic = null,
};

pub const Error = container.InfoLayout.Error || error{ OutOfMemory, TooLarge, NoContainer, FileMismatch, DuplicateEdit, NoSectionToEdit, UnaccountedMove };

const alignment = 4;
const no_edit = std.math.maxInt(u32);

const Segment = struct {
    sec_rel: ?u32,
    source: []const u8,
};

const Keyed = struct {
    key: u32,
    at: u32,

    fn lessThan(_: void, a: Keyed, b: Keyed) bool {
        return a.key < b.key;
    }

    fn find(sorted: []const Keyed, key: u32) []const Keyed {
        var low: usize = 0;
        var high: usize = sorted.len;
        while (low < high) {
            const mid = low + (high - low) / 2;
            if (sorted[mid].key < key) low = mid + 1 else high = mid;
        }
        var end = low;
        while (end < sorted.len and sorted[end].key == key) end += 1;
        return sorted[low..end];
    }
};

pub fn emit(gpa: Allocator, tables: *const t.Tables, file: []const u8, edits: []const Edit, options: Options) Error![]u8 {
    return emitAfter(gpa, 0, tables, file, edits, options);
}

pub fn emitAfter(gpa: Allocator, prefix: usize, tables: *const t.Tables, file: []const u8, edits: []const Edit, options: Options) Error![]u8 {
    var scratch: container.Diagnostic = .{};
    const diagnostic = options.diagnostic orelse &scratch;
    if (tables.container.len == 0) return error.NoContainer;
    const layout = try container.InfoLayout.parse(file, diagnostic);
    const data_offset: usize = tables.container.items(.data_offset)[0];
    const info_offset: usize = tables.container.items(.info_offset)[0];
    if (data_offset > info_offset or info_offset > file.len) return error.FileMismatch;
    const data = file[data_offset..info_offset];
    const own: usize = tables.container.items(.own_sections)[0];
    if (own > tables.section.len) return error.FileMismatch;

    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const sec_rels = try arena.dupe(u32, tables.section.items(.sec_rel)[0..own]);
    std.mem.sortUnstable(u32, sec_rels, {}, std.sort.asc(u32));

    const sorted_edits = try arena.alloc(Keyed, edits.len);
    for (sorted_edits, edits, 0..) |*keyed, edit, i| keyed.* = .{ .key = edit.sec_rel, .at = @intCast(i) };
    std.mem.sortUnstable(Keyed, sorted_edits, {}, Keyed.lessThan);
    for (sorted_edits[0..sorted_edits.len -| 1], sorted_edits[@min(1, sorted_edits.len)..]) |a, b| {
        if (a.key == b.key) {
            diagnostic.detail = a.key;
            return error.DuplicateEdit;
        }
    }
    const payloads = try arena.alloc([]const u8, edits.len);
    const used = try arena.alloc(bool, edits.len);
    @memset(used, false);
    for (payloads, edits) |*payload, edit| {
        if (edit.payload.len > container.max_file_len) return error.TooLarge;
        if (!edit.deflate) {
            payload.* = edit.payload;
            continue;
        }
        var deflated: std.Io.Writer.Allocating = .init(arena);
        try inflate.deflate(arena, &deflated, edit.payload);
        payload.* = deflated.written();
    }

    var segments: std.ArrayList(Segment) = .empty;
    try segments.ensureTotalCapacity(arena, 3 * sec_rels.len + 1);
    var read: usize = 0;
    var pos: u64 = 0;
    var shifted = false;
    var previous: ?u32 = null;
    const padding: [alignment]u8 = @splat(0);
    for (sec_rels) |sec_rel| {
        if (previous == sec_rel) continue;
        previous = sec_rel;
        if (sec_rel < read or @as(u64, sec_rel) + container.word_size > data.len) continue;
        const gap = data[read..sec_rel];
        const end = @as(u64, sec_rel) + container.word_size + bytes.be32(data, sec_rel);
        if (end > data.len) {
            if (gap.len != 0 and !(shifted and options.realign)) {
                segments.appendAssumeCapacity(.{ .sec_rel = null, .source = gap });
                pos += gap.len;
            }
            read = sec_rel;
            break;
        }
        if (gap.len != 0 and !(shifted and options.realign)) {
            segments.appendAssumeCapacity(.{ .sec_rel = null, .source = gap });
            pos += gap.len;
        }
        if (shifted and options.realign and pos % alignment != 0) {
            const pad = padding[0..@intCast(alignment - pos % alignment)];
            segments.appendAssumeCapacity(.{ .sec_rel = null, .source = pad });
            pos += pad.len;
        }
        const stored = data[sec_rel + container.word_size .. @intCast(end)];
        var source = stored;
        const found = Keyed.find(sorted_edits, sec_rel);
        if (found.len != 0) {
            used[found[0].at] = true;
            source = payloads[found[0].at];
        }
        if (source.len != stored.len) shifted = true;
        segments.appendAssumeCapacity(.{ .sec_rel = sec_rel, .source = source });
        pos += container.word_size + source.len;
        read = @intCast(end);
    }
    if (read < data.len and !(shifted and options.realign)) {
        segments.appendAssumeCapacity(.{ .sec_rel = null, .source = data[read..] });
        pos += data.len - read;
    }
    for (used, edits) |was_used, edit| {
        if (!was_used) {
            diagnostic.detail = edit.sec_rel;
            return error.NoSectionToEdit;
        }
    }

    if (data_offset + pos + layout.info.len > container.max_file_len) return error.TooLarge;
    const info_at: usize = @intCast(data_offset + pos);
    const out_len = info_at + layout.info.len;

    const descriptors = try arena.alloc(Keyed, layout.descriptor_count);
    for (descriptors, 0..) |*keyed, i| {
        const at = layout.descriptorsAt() + i * container.descriptor.size;
        keyed.* = .{ .key = bytes.be32(layout.info, at + container.descriptor.sec_rel), .at = @intCast(at) };
    }
    std.mem.sort(Keyed, descriptors, {}, Keyed.lessThan);
    const final_sec_rel = layout.finalEntrySecRel();

    const whole = try gpa.alloc(u8, prefix + out_len);
    errdefer gpa.free(whole);
    const out = whole[prefix..];
    @memcpy(out[0..data_offset], file[0..data_offset]);
    bytes.putBe32(out, container.header.info_offset, @intCast(info_at));
    bytes.putBe32(out, container.header.data_size, @intCast(pos));
    const info_out = out[info_at..];
    @memcpy(info_out, layout.info);
    var at = data_offset;
    for (segments.items) |segment| {
        if (segment.sec_rel) |sec_rel| {
            const moved: u32 = @intCast(at - data_offset);
            const described = Keyed.find(descriptors, sec_rel);
            if (moved != sec_rel and described.len == 0 and final_sec_rel != sec_rel) {
                diagnostic.detail = sec_rel;
                return error.UnaccountedMove;
            }
            for (described) |keyed| {
                if (bytes.be32(layout.info, keyed.at + container.descriptor.space) == container.spaceWord(.own)) {
                    bytes.putBe32(info_out, keyed.at + container.descriptor.sec_rel, moved);
                }
            }
            if (final_sec_rel == sec_rel) bytes.putBe32(info_out, layout.name_table_at + container.name_table.sec_rel, moved);
            bytes.putBe32(out, at, @intCast(segment.source.len));
            at += container.word_size;
        }
        @memcpy(out[at..][0..segment.source.len], segment.source);
        at += segment.source.len;
    }
    return whole;
}
