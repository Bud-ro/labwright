const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const code = lw.compiled_code;
const t = lw.tables;

pub const name = "compiled_code";
pub const holds_instance_files = true;

pub const Key = enum {
    sections,
    rows,
    located,
    faulted,
    plain,
    i386,
    m386,
    wx64,
    mx64,
    am64,
    modern_header,
    bare32,
    bare64,
    table32,
    table64,
    tables_without_names,
    symbols,
    symbol_bytes,
    symbol_unprintable,
    symbol_padding_nonzero,
    zeros_nonzero,
    pointer_differs,
    chunk_not_last,
    symbols_differ,
    code_ends_at_chunk,
    code_ends_before_chunk,
    code_ends_past_chunk,
    undecoded_bytes,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const required = [_]Key{ .i386, .m386, .wx64, .mx64, .am64, .modern_header, .bare32, .bare64, .table32, .table64, .tables_without_names, .symbols, .plain };

const zero = [_]Key{ .faulted, .symbol_unprintable, .symbol_padding_nonzero, .pointer_differs, .chunk_not_last, .symbols_differ };

const pinned = [_]Key{.zeros_nonzero};

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

fn nonzero(words: anytype) usize {
    var count: usize = 0;
    for (0..words.len()) |index| count += @intFromBool(words.at(index) != 0);
    return count;
}

fn zeros(comptime chunk: t.CodeChunk, head: []const u8) usize {
    const view = code.Form(chunk).init(head).?;
    var count = nonzero(view.get("zeros"));
    if (comptime chunk == .bare64 or chunk == .table64) count += @intFromBool(view.get("zero") != 0);
    return count;
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    for (tables.section.items(.tag)) |tag| add(row, .sections, @intFromBool(tag == lw.catalogue.BlockTag.vicd.word()));
    const rows = tables.compiled_code;
    add(row, .rows, rows.len);
    for (0..rows.len) |at| {
        const section = rows.items(.section)[at];
        if (rows.items(.fault)[at] != .none) {
            add(row, .faulted, 1);
            continue;
        }
        add(row, .located, 1);
        add(row, .plain, @intFromBool(tables.section.items(.compressed)[@backingInt(section)] == 0));
        const body = doc.body(section);
        const header = code.Header.init(body).?;
        const architecture = header.named("architecture", code.Architecture);
        add(row, switch (architecture) {
            .i386 => .i386,
            .m386 => .m386,
            .wx64 => .wx64,
            .mx64 => .mx64,
            .am64 => .am64,
            _ => .faulted,
        }, 1);
        const layout_word = header.get("layout_word");
        add(row, .modern_header, @intFromBool(layout_word & code.modern_header_bit != 0));
        const pointer_at = rows.items(.pointer_at)[at];
        const chunk_at = rows.items(.chunk_at)[at];
        add(row, .pointer_differs, @intFromBool(pointer_at != code.pointerAt(layout_word, architecture.is64Bit().?) or code.pointer.get(body, pointer_at) != chunk_at));
        const chunk = rows.items(.chunk)[at];
        const head = body[chunk_at..][0..code.lenOf(chunk)];
        add(row, .zeros_nonzero, switch (chunk) {
            inline else => |form| zeros(form, head),
        });
        add(row, switch (chunk) {
            .bare32 => .bare32,
            .bare64 => .bare64,
            .table32 => .table32,
            .table64 => .table64,
        }, 1);
        const count = rows.items(.symbols_count)[at];
        const table = chunk == .table32 or chunk == .table64;
        add(row, .tables_without_names, @intFromBool(table and count == 0));
        add(row, .symbols, count);
        var next: usize = chunk_at + head.len;
        for (tables.code_symbol.items(.at)[rows.items(.symbols_first)[at]..][0..count]) |symbol| {
            add(row, .symbols_differ, @intFromBool(symbol != next));
            const text = body[symbol + code.name_length.word.len() ..][0..code.name_length.get(body, symbol)];
            next = code.nameEnd(body, symbol).?;
            add(row, .symbol_bytes, text.len);
            add(row, .symbol_unprintable, @intFromBool(!lw.bytes.allPrintable(text)));
            add(row, .symbol_padding_nonzero, @intFromBool(std.mem.indexOfNone(u8, body[symbol + code.name_length.word.len() + text.len .. next], &.{0}) != null));
        }
        add(row, .chunk_not_last, @intFromBool(next != body.len));
        const code_end = @as(u64, header.get("code_start")) + header.get("code_size");
        add(row, if (code_end == chunk_at) .code_ends_at_chunk else if (code_end < chunk_at) .code_ends_before_chunk else .code_ends_past_chunk, 1);
        add(row, .undecoded_bytes, chunk_at - lw.blocks.offsetOf(.compiled_code, "located") - code.pointer.word.len());
    }
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    const sums = common.sum(Key, rows);
    std.debug.print("{s}:", .{name});
    inline for (comptime std.enums.values(Key)) |key| std.debug.print(" {s}={d}", .{ @tagName(key), sums.get(key) });
    std.debug.print("\n", .{});
    for (required) |key| {
        if (sums.get(key) == 0) report.fail(name, null, "{s}: expected some, actual 0", .{@tagName(key)});
    }
    for (paths, rows) |path, row| {
        if (row.get(.rows) != row.get(.sections)) report.fail(name, path, "rows: expected {d}, actual {d}", .{ row.get(.sections), row.get(.rows) });
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
    try common.pin(Key, report, name, paths, rows, &pinned);
}
