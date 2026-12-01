const std = @import("std");
const Allocator = std.mem.Allocator;
const blocks = @import("blocks.zig");
const builder = @import("builder.zig");
const catalogue = @import("catalogue.zig");
const layouts = @import("block_layouts.zig");
const t = @import("tables.zig");

pub const Header = blocks.View(.compiled_code);
pub const Architecture = catalogue.CodeArchitecture;

pub const pointer: blocks.Scalar = .{ .word = .u32, .endian = .little };
pub const modern_header_bit = 0x100;
pub const legacy_pointer_at = 28;
pub const modern_pointer_at = 36;
pub const wide_pointer_shift = 4;
pub const name_alignment = 4;
pub const name_length: blocks.Scalar = .{ .word = .u32, .endian = .little };

pub fn Form(comptime chunk: t.CodeChunk) type {
    return blocks.Record(fieldsOf(chunk));
}

pub fn fieldsOf(comptime chunk: t.CodeChunk) []const blocks.Field {
    return switch (chunk) {
        .bare32 => &layouts.code_chunk_bare32,
        .bare64 => &layouts.code_chunk_bare64,
        .table32 => &layouts.code_table_head32,
        .table64 => &layouts.code_table_head64,
    };
}

pub fn lenOf(chunk: t.CodeChunk) usize {
    return switch (chunk) {
        inline else => |form| comptime blocks.fixedLenOf(fieldsOf(form)).?,
    };
}

pub fn pointerAt(layout_word: u32, wide: bool) u32 {
    const base: u32 = if (layout_word & modern_header_bit != 0) modern_pointer_at else legacy_pointer_at;
    return base + @as(u32, if (wide) wide_pointer_shift else 0);
}

pub fn nameEnd(body: []const u8, at: usize) ?usize {
    if (name_length.word.len() > body.len - at) return null;
    const text = at + name_length.word.len();
    const padded = std.mem.alignForward(u64, name_length.bits(body, at), name_alignment);
    return if (padded > body.len - text) null else @intCast(text + padded);
}

pub const Located = struct {
    fault: t.CodeFault = .none,
    fault_at: u32 = 0,
    chunk: t.CodeChunk = .bare32,
    pointer_at: u32 = 0,
    chunk_at: u32 = 0,
    names_at: u32 = 0,
    count: u32 = 0,

    fn fail(located: Located, fault: t.CodeFault, at: usize) Located {
        var failed = located;
        failed.fault = fault;
        failed.fault_at = @intCast(at);
        return failed;
    }
};

pub fn locate(body: []const u8) Located {
    const header = Header.init(body) orelse return .{ .fault = .header };
    const wide = header.named("architecture", Architecture).is64Bit() orelse return .{ .fault = .architecture, .fault_at = @intCast(header.starts[1]) };
    var located: Located = .{ .pointer_at = pointerAt(header.get("layout_word"), wide) };
    const pointer_end = located.pointer_at + pointer.word.len();
    if (pointer_end > body.len) return located.fail(.pointer, located.pointer_at);
    const chunk_at: usize = pointer.get(body, located.pointer_at);
    if (chunk_at < pointer_end or chunk_at > body.len or body.len - chunk_at < lenOf(.bare32)) return located.fail(.outside, located.pointer_at);
    located.chunk_at = @intCast(chunk_at);
    const tail = body[chunk_at..];
    switch (wide) {
        inline else => |is_wide| {
            const bare: t.CodeChunk = if (is_wide) .bare64 else .bare32;
            const table: t.CodeChunk = if (is_wide) .table64 else .table32;
            if (tail.len == comptime lenOf(bare)) {
                located.chunk = bare;
                const chunk = Form(bare).init(tail) orelse return located.fail(.tag, chunk_at);
                if (chunk.get("self_offset") != chunk_at) return located.fail(.self_offset, chunk_at + chunk.starts[comptime selfIndex(bare)]);
                return located;
            }
            located.chunk = table;
            const head_len = comptime lenOf(table);
            if (tail.len < head_len) return located.fail(if (blocks.holdsBytes(tail, 0, chunk_tag)) .head else .tag, chunk_at);
            const chunk = Form(table).init(tail[0..head_len]) orelse return located.fail(.tag, chunk_at);
            if (chunk.get("self_offset") != chunk_at) return located.fail(.self_offset, chunk_at + chunk.starts[comptime selfIndex(table)]);
            located.count = chunk.get("count");
            located.names_at = @intCast(chunk_at + head_len);
            if (located.count > (tail.len - head_len) / name_length.word.len()) return located.fail(.count, located.names_at - name_length.word.len());
            return located;
        },
    }
}

pub const chunk_tag = layouts.code_chunk_bare32[0].kind.constant;

fn selfIndex(comptime chunk: t.CodeChunk) usize {
    for (fieldsOf(chunk), 0..) |field, index| {
        if (std.mem.eql(u8, field.name, "self_offset")) return index;
    }
    unreachable;
}

pub fn decode(b: *builder.Builder, section: usize, body: []const u8, readable: bool) Allocator.Error!void {
    const row = try builder.add(t.CompiledCode, &b.lists.compiled_code, b.gpa);
    const first = b.lists.code_symbol.len;
    var located: Located = if (readable) locate(body) else .{ .fault = .header };
    if (located.fault == .none and located.names_at != 0) {
        try builder.reserve(t.CodeSymbol, &b.lists.code_symbol, b.gpa, located.count);
        var at: usize = located.names_at;
        for (0..located.count) |_| {
            const end = nameEnd(body, at) orelse break;
            const symbol = b.lists.code_symbol.len;
            b.lists.code_symbol.len = symbol + 1;
            b.lists.code_symbol.items(.at)[symbol] = @intCast(at);
            at = end;
        }
        if (b.lists.code_symbol.len - first != located.count or at != body.len) {
            builder.truncate(t.CodeSymbol, &b.lists.code_symbol, first);
            located = located.fail(.names, at);
        }
    }
    const rows = b.lists.compiled_code.slice();
    rows.items(.section)[row] = @fromBackingInt(@intCast(section));
    rows.items(.fault)[row] = located.fault;
    rows.items(.fault_at)[row] = located.fault_at;
    rows.items(.chunk)[row] = located.chunk;
    rows.items(.pointer_at)[row] = located.pointer_at;
    rows.items(.chunk_at)[row] = located.chunk_at;
    rows.items(.symbols_first)[row] = @intCast(first);
    rows.items(.symbols_count)[row] = @intCast(b.lists.code_symbol.len - first);
}
