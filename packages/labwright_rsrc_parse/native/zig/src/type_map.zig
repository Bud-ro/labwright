const std = @import("std");
const Allocator = std.mem.Allocator;
const builder = @import("builder.zig");
const bytes = @import("bytes.zig");
const t = @import("tables.zig");
const types = @import("types.zig");

pub const packed_word = struct {
    pub const short_len = t.min_packed_word_bytes;
    pub const long_len = 4;
    pub const long_flag = 0x8000;
    pub const value_mask = 0x7fffffff;
};

pub const inline_form = struct {
    pub const zero = 0;
    pub const count = 2;
    pub const descriptors = types.pool.descriptors;
};

pub const map = struct {
    pub const count = 0;
    pub const words_per_entry = 2;
    pub const min_entry_len = words_per_entry * packed_word.short_len;
};

pub const heap = struct {
    pub const heap_type_count = 0;
    pub const first_top_level_index = 2;
    pub const word_len = 2;
    pub const compact_len = 4;
};

pub const Word = struct {
    value: u32,
    end: usize,
};

pub fn packedWord(data: []const u8, at: usize) ?Word {
    if (at + packed_word.short_len > data.len) return null;
    const high = bytes.be16(data, at);
    if (high & packed_word.long_flag == 0) return .{ .value = high, .end = at + packed_word.short_len };
    if (at + packed_word.long_len > data.len) return null;
    return .{ .value = bytes.be32(data, at) & packed_word.value_mask, .end = at + packed_word.long_len };
}

pub fn putPackedWord(gpa: Allocator, out: *std.ArrayList(u8), value: u32) Allocator.Error!void {
    std.debug.assert(value <= packed_word.value_mask);
    if (value < packed_word.long_flag) {
        std.mem.writeInt(u16, try out.addManyAsArray(gpa, packed_word.short_len), @intCast(value), .big);
    } else {
        std.mem.writeInt(u32, try out.addManyAsArray(gpa, packed_word.long_len), value | (@as(u32, packed_word.long_flag) << 16), .big);
    }
}

fn isInline(data: []const u8) bool {
    return data.len >= inline_form.descriptors and bytes.be16(data, inline_form.zero) == 0;
}

const MapDecoder = struct {
    b: *builder.Builder,
    data: []const u8,
    row: t.TypeMap,

    const Error = Allocator.Error || error{Fault};

    fn fail(d: *MapDecoder, fault: t.TypeMapFault, at: usize) error{Fault} {
        d.row.fault = fault;
        d.row.fault_at = @intCast(@min(at, d.data.len));
        return error.Fault;
    }

    fn word(d: *MapDecoder, at: usize) Error!Word {
        return packedWord(d.data, at) orelse d.fail(.word, at);
    }

    fn entry(d: *MapDecoder, type_index: u32, flags: u32) void {
        const list = &d.b.lists.type_map_entry;
        const row = list.len;
        list.len = row + 1;
        list.items(.type_index)[row] = type_index;
        list.items(.flags)[row] = flags;
    }

    fn run(d: *MapDecoder, section: usize) Error!void {
        const data = d.data;
        const lists = &d.b.lists;
        if (data.len < packed_word.short_len) return d.fail(.truncated, data.len);
        if (!isInline(data)) {
            const count = packedWord(data, map.count) orelse return d.fail(.count, map.count);
            if (count.value > data.len / packed_word.short_len) return d.fail(.count, map.count);
            const shift = try d.word(count.end);
            d.row.index_shift = shift.value;
            try builder.reserve(t.TypeMapEntry, &lists.type_map_entry, d.b.gpa, count.value);
            var at = shift.end;
            for (0..count.value) |_| {
                const flags = try d.word(at);
                d.entry(0, flags.value);
                at = flags.end;
            }
            if (at != data.len) return d.fail(.tail, at);
            return;
        }
        d.row.form = .inlined;
        const pool = lists.type_pool.len;
        try types.decodeRun(d.b, data, section, .{ .frame = .inline_run, .at = inline_form.descriptors, .count = bytes.be16(data, inline_form.count) });
        d.row.pool = @fromBackingInt(@intCast(pool));
        const pools = lists.type_pool.slice();
        if (pools.items(.fault)[pool] != .none) return d.fail(.descriptors, pools.items(.fault_at)[pool]);
        const count_at = pools.items(.descriptors_at)[pool] + pools.items(.descriptors_len)[pool];
        const count = packedWord(data, count_at) orelse return d.fail(.count, count_at);
        if (count.value > (data.len - count_at) / map.min_entry_len) return d.fail(.count, count_at);
        try builder.reserve(t.TypeMapEntry, &lists.type_map_entry, d.b.gpa, count.value);
        const inline_types = pools.items(.types_count)[pool];
        var stray: ?usize = null;
        var at = count.end;
        for (0..count.value) |_| {
            const type_index = try d.word(at);
            const flags = try d.word(type_index.end);
            if (type_index.value >= inline_types and stray == null) stray = at;
            d.entry(type_index.value, flags.value);
            at = flags.end;
        }
        if (at != data.len) return d.fail(.tail, at);
        if (stray) |entry_at| return d.fail(.entry_index, entry_at);
    }
};

pub fn decodeMap(b: *builder.Builder, data: []const u8, section: usize) Allocator.Error!void {
    const lists = &b.lists;
    const entries = lists.type_map_entry.len;
    var d: MapDecoder = .{ .b = b, .data = data, .row = .{
        .section = @fromBackingInt(@intCast(section)),
        .fault_at = 0,
        .index_shift = 0,
        .entries_first = @intCast(entries),
        .entries_count = 0,
        .pool = .none,
        .form = .indexed,
        .fault = .none,
    } };
    d.run(section) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fault => {
            builder.truncate(t.TypeMapEntry, &lists.type_map_entry, entries);
            d.row.index_shift = 0;
        },
    };
    d.row.entries_count = @intCast(lists.type_map_entry.len - entries);
    const row = try builder.add(t.TypeMap, &lists.type_map, b.gpa);
    lists.type_map.set(row, d.row);
}

pub fn decodeHeap(b: *builder.Builder, data: []const u8, section: usize) Allocator.Error!void {
    const lists = &b.lists;
    var decoded: t.TypeHeap = .{
        .section = @fromBackingInt(@intCast(section)),
        .fault_at = 0,
        .heap_type_count = 0,
        .first_top_level_index = 0,
        .pool = .none,
        .form = .retained,
        .fault = .none,
    };
    if (data.len < heap.word_len) {
        decoded.fault = .truncated;
        decoded.fault_at = @intCast(data.len);
    } else if (data.len == heap.word_len) {
        decoded.form = .word;
        decoded.heap_type_count = bytes.be16(data, heap.heap_type_count);
    } else if (data.len == heap.compact_len) {
        decoded.form = .compact;
        decoded.heap_type_count = bytes.be16(data, heap.heap_type_count);
        decoded.first_top_level_index = bytes.be16(data, heap.first_top_level_index);
    } else if (isInline(data) and types.framesPool(data)) {
        decoded.form = .inlined;
        const pool = lists.type_pool.len;
        try types.decodeRun(b, data, section, .{ .frame = .inline_pool });
        decoded.pool = @fromBackingInt(@intCast(pool));
        const pools = lists.type_pool.slice();
        if (pools.items(.fault)[pool] != .none) {
            decoded.fault = .descriptors;
            decoded.fault_at = pools.items(.fault_at)[pool];
        } else {
            const inline_types = pools.items(.types_count)[pool];
            const list_at = pools.items(.descriptors_at)[pool] + pools.items(.descriptors_len)[pool] + types.pool.top_level_count_len;
            for (lists.type_word.items(.value)[pools.items(.top_level_first)[pool]..][0..pools.items(.top_level_count)[pool]], 0..) |index, entry| {
                if (index < inline_types) continue;
                decoded.fault = .entry_index;
                decoded.fault_at = @intCast(list_at + types.pool.index_len * entry);
                break;
            }
        }
    }
    const row = try builder.add(t.TypeHeap, &lists.type_heap, b.gpa);
    lists.type_heap.set(row, decoded);
}
