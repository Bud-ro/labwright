const std = @import("std");
const rows = @import("rows.zig");
const be16 = rows.be16;
const be32 = rows.be32;
const doc_file = @import("doc.zig");
const types = @import("types.zig");
const Builder = doc_file.Builder;
const gpa = doc_file.gpa;
const Grammar = types.Grammar;
const Out = types.Out;

pub const MapForm = enum(u32) { indexed, @"inline", _ };
pub const HeapTypeListForm = enum(u32) { compact, word, @"inline", other, _ };
pub const pre86_inline_heap_types = HeapTypeListForm.@"inline";

pub const packed_word = struct {
    pub const short_len = 2;
    pub const long_len = 4;
    pub const long_flag = 0x8000;
    pub const value_mask = 0x7fffffff;
    pub const long_bit = 0x80000000;
};

pub const inline_count_at = 2;
pub const inline_descriptors_at = 4;
pub const compact_len = 4;
pub const word_len = 2;
pub const compact_first_at = 2;

pub const Word = struct { value: u32, end: usize };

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

pub fn decodeMap(b: *Builder, data: []const u8, base: u32, section: u32, file_pool: u32) types.Error!u32 {
    const entries_first: u32 = @intCast(b.type_map_entry.items.len);
    var row: rows.TypeMap = .{ .section = section, .form = @backingInt(MapForm.indexed), .pool = file_pool, .first_position = 0, .entries_first = entries_first, .entries_count = 0 };
    if (!isInline(data)) {
        const count = canonicalWord(data, 0) orelse return error.Fault;
        if (count.value > data.len / packed_word.short_len) return error.Fault;
        const shift = canonicalWord(data, count.end) orelse return error.Fault;
        row.first_position = shift.value;
        var at = shift.end;
        for (0..count.value) |i| {
            const flags = canonicalWord(data, at) orelse return error.Fault;
            try b.type_map_entry.append(gpa, .{ .type_index = shift.value + @as(u32, @intCast(i)), .flags = flags.value });
            at = flags.end;
        }
        if (at != data.len) return error.Fault;
    } else {
        var d = types.Decoder.forGrammar(b, data, base, types.pre86_inline);
        defer d.deinit();
        const types_first: u32 = @intCast(b.type.items.len);
        const n = be16(data, inline_count_at);
        const end = try d.run(inline_descriptors_at, n);
        try d.bases();
        const pool: u32 = @intCast(b.type_pool.items.len);
        try b.type_pool.append(gpa, .{ .section = section, .types_first = types_first, .types_count = n, .nested_count = @as(u32, @intCast(b.type.items.len)) - types_first - n, .top_types_first = @intCast(b.word.items.len), .top_types_count = 0, .grammar = @backingInt(types.pre86_inline) });
        row.form = @backingInt(MapForm.@"inline");
        row.pool = pool;
        const count = canonicalWord(data, end) orelse return error.Fault;
        if (count.value > data.len / packed_word.short_len) return error.Fault;
        var at = count.end;
        for (0..count.value) |_| {
            const index = canonicalWord(data, at) orelse return error.Fault;
            const flags = canonicalWord(data, index.end) orelse return error.Fault;
            try b.type_map_entry.append(gpa, .{ .type_index = index.value, .flags = flags.value });
            at = flags.end;
        }
        if (at != data.len) return error.Fault;
    }
    row.entries_count = @as(u32, @intCast(b.type_map_entry.items.len)) - entries_first;
    const index: u32 = @intCast(b.type_map.items.len);
    try b.type_map.append(gpa, row);
    return index;
}

pub fn encodeMap(v: *const types.View, pools: []const rows.TypePool, entries: []const rows.TypeMapEntry, m: rows.TypeMap, out: *Out) error{ OutOfMemory, Invalid }!void {
    const run = entries[m.entries_first..][0..m.entries_count];
    switch (@as(MapForm, @fromBackingInt(m.form))) {
        .indexed => {
            try putPacked(out, m.entries_count);
            try putPacked(out, m.first_position);
            for (run, 0..) |e, i| {
                const at = out.at();
                try putPacked(out, e.flags);
                try out.mark(.type_map_entry, m.entries_first + @as(u32, @intCast(i)), at);
            }
        },
        .@"inline" => {
            if (m.pool >= pools.len) return error.Invalid;
            const p = pools[m.pool];
            const pool_at = out.at();
            try types.put16(out, 0);
            try types.put16(out, p.types_count);
            try types.encodeRun(v, out, p.types_first, p.types_count, types.pre86_inline);
            try out.mark(.type_pool, m.pool, pool_at);
            try putPacked(out, m.entries_count);
            for (run, 0..) |e, i| {
                const at = out.at();
                try putPacked(out, e.type_index);
                try putPacked(out, e.flags);
                try out.mark(.type_map_entry, m.entries_first + @as(u32, @intCast(i)), at);
            }
        },
        _ => return error.Invalid,
    }
}

pub fn decodeHeapTypes(b: *Builder, data: []const u8, base: u32, section: u32) types.Error!u32 {
    var row: rows.HeapTypeList = .{ .section = section, .form = @backingInt(HeapTypeListForm.other), .a = 0, .b = 0, .pool = rows.none, .words_first = @intCast(b.word.items.len), .words_count = 0, .rest = .empty };
    if (data.len == word_len) {
        row.form = @backingInt(HeapTypeListForm.word);
        row.a = be16(data, 0);
    } else if (data.len == compact_len) {
        row.form = @backingInt(HeapTypeListForm.compact);
        row.a = be16(data, 0);
        row.b = be16(data, compact_first_at);
    } else if (isInline(data) and types.framesPool(data)) {
        var d = types.Decoder.forGrammar(b, data, base, types.pre86_inline);
        defer d.deinit();
        const types_first: u32 = @intCast(b.type.items.len);
        const n = be32(data, 0);
        const end = try d.run(types.pool_count_len, n);
        const top = try d.topList(end);
        if (top.end != data.len) return error.Fault;
        try d.bases();
        row.pool = @intCast(b.type_pool.items.len);
        try b.type_pool.append(gpa, .{ .section = section, .types_first = types_first, .types_count = n, .nested_count = @as(u32, @intCast(b.type.items.len)) - types_first - n, .top_types_first = top.first, .top_types_count = 0, .grammar = @backingInt(types.pre86_inline) });
        row.form = @backingInt(pre86_inline_heap_types);
        row.words_first = top.first;
        row.words_count = top.count;
    } else {
        row.rest = .{ .at = base, .len = @intCast(data.len) };
    }
    const index: u32 = @intCast(b.heap_type_list.items.len);
    try b.heap_type_list.append(gpa, row);
    return index;
}

pub fn encodeHeapTypes(v: *const types.View, pools: []const rows.TypePool, h: rows.HeapTypeList, out: *Out) error{ OutOfMemory, Invalid }!void {
    switch (@as(HeapTypeListForm, @fromBackingInt(h.form))) {
        .word => try types.put16(out, h.a),
        .compact => {
            try types.put16(out, h.a);
            try types.put16(out, h.b);
        },
        .@"inline" => {
            if (h.pool >= pools.len) return error.Invalid;
            const p = pools[h.pool];
            const pool_at = out.at();
            try types.put32(out, p.types_count);
            try types.encodeRun(v, out, p.types_first, p.types_count, types.pre86_inline);
            try out.mark(.type_pool, h.pool, pool_at);
            try types.encodeWords16(v, out, h.words_first, h.words_count);
        },
        .other => {},
        _ => return error.Invalid,
    }
    try out.appendSlice(gpa, v.bytesOf(h.rest));
}
