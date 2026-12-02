const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const type_pool = @import("type_pool.zig");
const Vi = common.Vi;
const t = lw.tables;
const type_map = lw.type_map;
const Tag = lw.catalogue.BlockTag;

pub const name = "type_map";
pub const holds_instance_files = true;

pub const Key = enum {
    map_sections,
    maps,
    maps_indexed,
    maps_inlined,
    maps_faulted,
    map_entries,
    map_reencode_differs,
    map_shift_zero,
    map_past_top_level,
    map_without_pool,
    heap_sections,
    heaps,
    heaps_word,
    heaps_compact,
    heaps_inlined,
    heaps_retained,
    heaps_faulted,
    heap_entries,
    inline_types,
    inline_bases,
    inline_untiled,
    inline_index_out_of_range,
    inline_undecoded_refnum,
    inline_undecoded_function,
    inline_undecoded_other,
    inline_undecoded_whole,
    dthp_run_not_at_tail,
    dthp_idx_not_min_one,
    dthp_idx_out_of_range,
    legacy_pool_sections,
    legacy_pools_faulted,
    legacy_types,
    legacy_top_level_not_one,
    legacy_undecoded_whole,
    library_pool_sections,
    library_pools_inline,
    library_pools_unversioned,
    library_unversioned_decoded,
    own_pool_missing,
    own_pool_frame_differs,
    library_pools_faulted,
    library_types,
    library_top_level_not_one,
    library_undecoded_whole,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const required = [_]Key{ .maps, .maps_indexed, .maps_inlined, .map_entries, .heaps, .heaps_word, .heaps_compact, .heaps_inlined, .heap_entries, .inline_types, .legacy_pool_sections, .legacy_types, .library_pool_sections, .library_pools_inline, .library_types };

const zero = [_]Key{
    .maps_faulted,
    .map_reencode_differs,
    .map_shift_zero,
    .map_past_top_level,
    .map_without_pool,
    .legacy_top_level_not_one,
    .heaps_faulted,
    .inline_untiled,
    .inline_index_out_of_range,
    .inline_undecoded_whole,
    .dthp_idx_not_min_one,
    .dthp_idx_out_of_range,
    .legacy_pools_faulted,
    .legacy_undecoded_whole,
    .library_pools_unversioned,
    .library_unversioned_decoded,
    .own_pool_missing,
    .own_pool_frame_differs,
    .library_pools_faulted,
    .library_top_level_not_one,
    .library_undecoded_whole,
};

const pinned = [_]Key{ .dthp_run_not_at_tail, .heaps_retained };

const index_len = 2;

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

pub fn reencodeMap(arena: Allocator, tables: *const t.Tables, data: []const u8, map: usize) Allocator.Error![]const u8 {
    const maps = tables.type_map;
    const first = maps.items(.entries_first)[map];
    const count = maps.items(.entries_count)[map];
    var out: std.ArrayList(u8) = .empty;
    const inlined = maps.items(.form)[map] == .inlined;
    if (inlined) {
        const pool = @backingInt(maps.items(.pool)[map]);
        try out.appendSlice(arena, data[0 .. tables.type_pool.items(.descriptors_at)[@intCast(pool)] + tables.type_pool.items(.descriptors_len)[@intCast(pool)]]);
    }
    try type_map.putPackedWord(arena, &out, count);
    if (!inlined) try type_map.putPackedWord(arena, &out, maps.items(.index_shift)[map]);
    for (tables.type_map_entry.items(.type_index)[first..][0..count], tables.type_map_entry.items(.flags)[first..][0..count]) |type_index, flags| {
        if (inlined) try type_map.putPackedWord(arena, &out, type_index);
        try type_map.putPackedWord(arena, &out, flags);
    }
    return out.items;
}

fn checkInline(arena: Allocator, doc: *const lw.Doc, pool: usize, row: *Row) Allocator.Error!void {
    var counted: type_pool.Row = type_pool.empty;
    try type_pool.checkPool(arena, doc, pool, &counted);
    add(row, .inline_types, counted.get(.types));
    add(row, .inline_bases, counted.get(.bases));
    add(row, .inline_untiled, counted.get(.untiled) + counted.get(.length_word_differs));
    add(row, .inline_index_out_of_range, counted.get(.index_out_of_range) + counted.get(.top_level_out_of_range));
    add(row, .inline_undecoded_refnum, counted.get(.undecoded_refnum));
    add(row, .inline_undecoded_function, counted.get(.undecoded_function));
    add(row, .inline_undecoded_other, counted.get(.undecoded_unit) + counted.get(.undecoded_tag) + counted.get(.undecoded_unknown));
    add(row, .inline_undecoded_whole, counted.get(.undecoded_whole));
}

fn firstPool(doc: *const lw.Doc) ?usize {
    const pools = doc.tables.type_pool;
    for (pools.items(.frame), pools.items(.fault), 0..) |frame, fault, pool| {
        if (frame == .pool) return if (fault == .none) pool else null;
    }
    return null;
}

const PoolKeys = struct {
    sections: Key,
    faulted: Key,
    types: Key,
    top_level_not_one: Key,
    undecoded_whole: Key,

    const legacy: PoolKeys = .{ .sections = .legacy_pool_sections, .faulted = .legacy_pools_faulted, .types = .legacy_types, .top_level_not_one = .legacy_top_level_not_one, .undecoded_whole = .legacy_undecoded_whole };
    const library: PoolKeys = .{ .sections = .library_pool_sections, .faulted = .library_pools_faulted, .types = .library_types, .top_level_not_one = .library_top_level_not_one, .undecoded_whole = .library_undecoded_whole };
};

const Version = lw.data_space.Version;

fn memberVersion(arena: Allocator, doc: *const lw.Doc, section_id: i32) Allocator.Error!?Version {
    const sections = doc.tables.section;
    for (sections.items(.tag), sections.items(.section_id), 0..) |tag, id, row| {
        if (tag != Tag.ucrf.word() or id != section_id) continue;
        const member = try common.parsed(arena, doc.stored(common.sectionId(row))) orelse return null;
        for (member.tables.section.items(.tag), 0..) |member_tag, member_row| {
            if (member_tag != Tag.vers.word()) continue;
            const word = member.stored(common.sectionId(member_row));
            return if (word.len >= Version.word_len) Version.of(lw.bytes.be32(word, 0)) else null;
        }
        return null;
    }
    return null;
}

fn holdsLegacyPool(tag: u32, body: []const u8) bool {
    if (tag != Tag.conp.word() and tag != Tag.cpc2.word() and tag != Tag.fptd.word()) return false;
    if (body.len <= index_len) return false;
    return tag != Tag.fptd.word() or lw.bytes.be16(body, 0) != body.len;
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    var arena_state: std.heap.ArenaAllocator = .init(vi.gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    for (tables.section.items(.tag), 0..) |tag, section| {
        add(row, .map_sections, @intFromBool(tag == Tag.tm80.word()));
        add(row, .heap_sections, @intFromBool(tag == Tag.dthp.word()));
        const body = doc.body(common.sectionId(section));
        if (!holdsLegacyPool(tag, body)) continue;
        const library = tables.container.len != 0 and tables.container.items(.file_type)[0] == @backingInt(lw.container.FileType.library);
        const keys: PoolKeys = if (library) .library else .legacy;
        add(row, keys.sections, 1);
        var frame: t.TypeFrame = .inline_pool;
        if (library) {
            const version = try memberVersion(arena, doc, tables.section.items(.section_id)[section]) orelse {
                add(row, .library_pools_unversioned, 1);
                add(row, .library_unversioned_decoded, @intFromBool(tables.block_decode.items(.fault)[section] != .version));
                continue;
            };
            if (version.isAtLeast(Version.pooled_variant)) frame = .pool else add(row, .library_pools_inline, 1);
        }
        const pool = std.mem.indexOfScalar(t.SectionId, tables.type_pool.items(.section), common.sectionId(section)) orelse {
            add(row, .own_pool_missing, 1);
            continue;
        };
        add(row, .own_pool_frame_differs, @intFromBool(tables.type_pool.items(.frame)[pool] != frame));
        if (tables.type_pool.items(.fault)[pool] != .none or tables.block_decode.items(.fault)[section] != .none) {
            add(row, keys.faulted, 1);
            continue;
        }
        var counted: type_pool.Row = type_pool.empty;
        try type_pool.checkPool(arena, doc, pool, &counted);
        add(row, keys.types, counted.get(.types));
        add(row, keys.undecoded_whole, counted.get(.undecoded_whole) + counted.get(.untiled) + counted.get(.index_out_of_range) + counted.get(.top_level_out_of_range));
        add(row, keys.top_level_not_one, @intFromBool(counted.get(.top_level) != 1));
    }
    const top_level: ?usize = if (firstPool(doc)) |pool| tables.type_pool.items(.top_level_count)[pool] else null;
    const maps = tables.type_map;
    for (0..maps.len) |map| {
        add(row, .maps, 1);
        if (maps.items(.fault)[map] != .none) {
            add(row, .maps_faulted, 1);
            continue;
        }
        const count = maps.items(.entries_count)[map];
        add(row, .map_entries, count);
        const section = maps.items(.section)[map];
        const data = doc.body(section);
        if (!std.mem.eql(u8, try reencodeMap(arena, tables, data, map), data)) add(row, .map_reencode_differs, 1);
        if (maps.items(.form)[map] == .inlined) {
            add(row, .maps_inlined, 1);
            try checkInline(arena, doc, @intCast(@backingInt(maps.items(.pool)[map])), row);
        } else {
            add(row, .maps_indexed, 1);
            const shift = maps.items(.index_shift)[map];
            add(row, .map_shift_zero, @intFromBool(shift == 0));
            if (top_level) |listed| {
                add(row, .map_past_top_level, @intFromBool(@as(u64, shift) + count > listed + 1));
            } else add(row, .map_without_pool, 1);
        }
        _ = arena_state.reset(.retain_capacity);
    }
    const heaps = tables.type_heap;
    var first_compact: ?usize = null;
    for (0..heaps.len) |heap| {
        add(row, .heaps, 1);
        if (heaps.items(.fault)[heap] != .none) {
            add(row, .heaps_faulted, 1);
            continue;
        }
        switch (heaps.items(.form)[heap]) {
            .word => add(row, .heaps_word, 1),
            .compact => {
                add(row, .heaps_compact, 1);
                if (heap == 0) first_compact = heap;
            },
            .inlined => {
                add(row, .heaps_inlined, 1);
                const pool: usize = @intCast(@backingInt(heaps.items(.pool)[heap]));
                add(row, .heap_entries, tables.type_pool.items(.top_level_count)[pool]);
                try checkInline(arena, doc, pool, row);
            },
            .retained => add(row, .heaps_retained, 1),
        }
        _ = arena_state.reset(.retain_capacity);
    }
    const compact = first_compact orelse return;
    const listed = top_level orelse return;
    if (listed == 0) return;
    const heap_types = heaps.items(.heap_type_count)[compact];
    if (@as(u64, heaps.items(.first_top_level_index)[compact]) + heap_types != listed + 1) add(row, .dthp_run_not_at_tail, 1);
    var lowest: u32 = std.math.maxInt(u32);
    var highest: u32 = 0;
    for (tables.object.items(.type_desc_idx), tables.object.items(.present)) |index, present| {
        if (!present.type_desc_idx) continue;
        lowest = @min(lowest, index);
        highest = @max(highest, index);
    }
    if (lowest > highest) return;
    if (lowest != 1) add(row, .dthp_idx_not_min_one, 1);
    if (highest > heap_types) add(row, .dthp_idx_out_of_range, 1);
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    const sums = common.sum(Key, rows);
    std.debug.print("{s}:", .{name});
    inline for (comptime std.enums.values(Key)) |key| std.debug.print(" {s}={d}", .{ @tagName(key), sums.get(key) });
    std.debug.print("\n", .{});
    for (required) |key| {
        if (sums.get(key) == 0) report.fail(name, null, "{s}: expected some, actual 0", .{@tagName(key)});
    }
    if (sums.get(.maps) != sums.get(.map_sections)) report.fail(name, null, "maps: expected {d}, actual {d}", .{ sums.get(.map_sections), sums.get(.maps) });
    if (sums.get(.heaps) != sums.get(.heap_sections)) report.fail(name, null, "heaps: expected {d}, actual {d}", .{ sums.get(.heap_sections), sums.get(.heaps) });
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
    try common.pin(Key, report, name, paths, rows, &pinned);
}
