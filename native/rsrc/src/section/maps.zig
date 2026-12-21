//! Reads and writes the sections that index into a type pool: a type map (`type_map`,
//! `type_map_entry`) and a heap's list of types (`heap_type_list`), and the packed word they use.

const std = @import("std");
const api = @import("../api.zig");
const doc_file = @import("../doc.zig");
const types = @import("types.zig");
const be16 = types.be16;
const be32 = types.be32;
const Builder = doc_file.Builder;
const gpa = doc_file.gpa;
const Out = types.Out;

pub const pre86_inline_heap_types = api.HeapTypeListForm.@"inline";

const packed_word = struct {
    const short_len = 2;
    const long_len = 4;
    const long_flag = 0x8000;
    const value_mask = 0x7fffffff;
    const long_bit = 0x80000000;
};

const inline_count_at = 2;
const inline_descriptors_at = 4;
const compact_len = 4;
const word_len = 2;
const compact_first_at = 2;

const Word = struct { value: u32, end: usize };

pub fn packedWord(data: []const u8, at: usize) ?Word {
    if (at + packed_word.short_len > data.len) return null;
    const high = be16(data, at);
    if (high & packed_word.long_flag == 0) return .{ .value = high, .end = at + packed_word.short_len };
    if (at + packed_word.long_len > data.len) return null;
    return .{ .value = be32(data, at) & packed_word.value_mask, .end = at + packed_word.long_len };
}

pub fn canonicalWord(data: []const u8, at: usize) ?Word {
    const w = packedWord(data, at) orelse return null;
    if (w.end - at == packed_word.long_len and w.value < packed_word.long_flag) return null;
    return w;
}

pub fn putPacked(out: *Out, v: u32) error{OutOfMemory}!void {
    if (v < packed_word.long_flag) return types.put16(out, v);
    return types.put32(out, v | packed_word.long_bit);
}

fn isInline(data: []const u8) bool {
    return data.len >= inline_descriptors_at and be16(data, 0) == 0;
}

pub fn decodeMap(b: *Builder, data: []const u8, base: u32, section: u32, file_pool: ?u32) types.Error!u32 {
    const entries_first = b.tables.type_map_entry.items.len;
    var row: api.TypeMap = .{ .section = .of(section), .form = .indexed, .pool = if (file_pool) |p| .of(p) else .none, .first_position = @fromBackingInt(0), .entries = .empty };
    if (!isInline(data)) {
        const count = canonicalWord(data, 0) orelse return error.Fault;
        if (count.value > data.len / packed_word.short_len) return error.Fault;
        const shift = canonicalWord(data, count.end) orelse return error.Fault;
        row.first_position = @fromBackingInt(shift.value);
        var at = shift.end;
        for (0..count.value) |i| {
            const flags = canonicalWord(data, at) orelse return error.Fault;
            try b.tables.type_map_entry.append(gpa, .{ .type_index = shift.value + @as(u32, @intCast(i)), .flags = @bitCast(flags.value) });
            at = flags.end;
        }
        if (at != data.len) return error.Fault;
    } else {
        var d = types.Decoder.forGrammar(b, data, base, types.pre86_inline);
        defer d.deinit();
        const types_first: u32 = @intCast(b.tables.type.items.len);
        const n = be16(data, inline_count_at);
        const end = try d.run(inline_descriptors_at, n);
        try d.bases();
        const pool: u32 = @intCast(b.tables.type_pool.items.len);
        try b.tables.type_pool.append(gpa, .{ .section = .of(section), .types = .{ .first = .of(types_first), .count = n }, .nested_count = @as(u32, @intCast(b.tables.type.items.len)) - types_first - n, .top_types = .{ .first = .of(b.tables.word.items.len), .count = 0 }, .grammar = types.pre86_inline });
        row.form = .@"inline";
        row.pool = .of(pool);
        const count = canonicalWord(data, end) orelse return error.Fault;
        if (count.value > data.len / packed_word.short_len) return error.Fault;
        var at = count.end;
        for (0..count.value) |_| {
            const index = canonicalWord(data, at) orelse return error.Fault;
            const flags = canonicalWord(data, index.end) orelse return error.Fault;
            try b.tables.type_map_entry.append(gpa, .{ .type_index = index.value, .flags = @bitCast(flags.value) });
            at = flags.end;
        }
        if (at != data.len) return error.Fault;
    }
    row.entries = .{ .first = .of(entries_first), .count = @intCast(b.tables.type_map_entry.items.len - entries_first) };
    const index: u32 = @intCast(b.tables.type_map.items.len);
    try b.tables.type_map.append(gpa, row);
    return index;
}

pub fn encodeMap(v: *const types.View, pools: []const api.TypePool, entries: []const api.TypeMapEntry, m: api.TypeMap, out: *Out) error{ OutOfMemory, Invalid }!void {
    const run = m.entries.of(entries);
    const entries_first = m.entries.first.index();
    switch (m.form) {
        .indexed => {
            try putPacked(out, m.entries.count);
            try putPacked(out, @backingInt(m.first_position));
            for (run, 0..) |e, i| {
                const at = out.at();
                try putPacked(out, @bitCast(e.flags));
                try out.mark(.type_map_entry, entries_first + @as(u32, @intCast(i)), at);
            }
        },
        .@"inline" => {
            const pool = m.pool.index() orelse return error.Invalid;
            const p = m.pool.get(pools) orelse return error.Invalid;
            const pool_at = out.at();
            try types.put16(out, 0);
            try types.put16(out, p.types.count);
            try types.encodeRun(v, out, p.types.first.index(), p.types.count, types.pre86_inline);
            try out.mark(.type_pool, pool, pool_at);
            try putPacked(out, m.entries.count);
            for (run, 0..) |e, i| {
                const at = out.at();
                try putPacked(out, e.type_index);
                try putPacked(out, @bitCast(e.flags));
                try out.mark(.type_map_entry, entries_first + @as(u32, @intCast(i)), at);
            }
        },
    }
}

pub fn decodeHeapTypes(b: *Builder, data: []const u8, base: u32, section: u32) types.Error!u32 {
    var row: api.HeapTypeList = .{ .section = .of(section), .form = .other, .a = 0, .b = 0, .pool = .none, .words = .{ .first = .of(b.tables.word.items.len), .count = 0 }, .rest = .empty };
    if (data.len == word_len) {
        row.form = .word;
        row.a = be16(data, 0);
    } else if (data.len == compact_len) {
        row.form = .compact;
        row.a = be16(data, 0);
        row.b = be16(data, compact_first_at);
    } else if (isInline(data) and types.framesPool(data)) {
        var d = types.Decoder.forGrammar(b, data, base, types.pre86_inline);
        defer d.deinit();
        const types_first: u32 = @intCast(b.tables.type.items.len);
        const n = be32(data, 0);
        const end = try d.run(types.pool_count_len, n);
        const top = try d.topList(end);
        if (top.end != data.len) return error.Fault;
        try d.bases();
        row.pool = .of(b.tables.type_pool.items.len);
        try b.tables.type_pool.append(gpa, .{ .section = .of(section), .types = .{ .first = .of(types_first), .count = n }, .nested_count = @as(u32, @intCast(b.tables.type.items.len)) - types_first - n, .top_types = .{ .first = .of(top.first), .count = 0 }, .grammar = types.pre86_inline });
        row.form = pre86_inline_heap_types;
        row.words = .{ .first = .of(top.first), .count = top.count };
    } else {
        row.rest = .{ .at = base, .len = @intCast(data.len) };
    }
    const index: u32 = @intCast(b.tables.heap_type_list.items.len);
    try b.tables.heap_type_list.append(gpa, row);
    return index;
}

pub fn encodeHeapTypes(v: *const types.View, pools: []const api.TypePool, h: api.HeapTypeList, out: *Out) error{ OutOfMemory, Invalid }!void {
    switch (h.form) {
        .word => try types.put16(out, h.a),
        .compact => {
            try types.put16(out, h.a);
            try types.put16(out, h.b);
        },
        .@"inline" => {
            const pool = h.pool.index() orelse return error.Invalid;
            const p = h.pool.get(pools) orelse return error.Invalid;
            const pool_at = out.at();
            try types.put32(out, p.types.count);
            try types.encodeRun(v, out, p.types.first.index(), p.types.count, types.pre86_inline);
            try out.mark(.type_pool, pool, pool_at);
            try types.encodeWords16(v, out, h.words.first.index(), h.words.count);
        },
        .other => {},
    }
    try out.appendSlice(gpa, v.bytesOf(h.rest));
}
