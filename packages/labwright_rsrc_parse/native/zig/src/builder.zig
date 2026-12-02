const std = @import("std");
const Allocator = std.mem.Allocator;
const t = @import("tables.zig");

pub fn zeroRows(comptime Row: type, list: *std.MultiArrayList(Row), from: usize, to: usize) void {
    const slice = list.slice();
    inline for (comptime fieldTypes(Row), 0..) |Field, i| {
        const size = @sizeOf(Field);
        @memset(slice.ptrs[i][from * size .. to * size], 0);
    }
}

pub fn grow(comptime Row: type, list: *std.MultiArrayList(Row), gpa: Allocator, additional: usize) Allocator.Error!void {
    if (list.capacity - list.len >= additional) return;
    if (list.capacity == 0) {
        try list.setCapacity(gpa, additional);
    } else {
        try list.ensureUnusedCapacity(gpa, additional);
    }
}

pub fn reserve(comptime Row: type, list: *std.MultiArrayList(Row), gpa: Allocator, additional: usize) Allocator.Error!void {
    if (list.capacity - list.len >= additional) return;
    try grow(Row, list, gpa, additional);
    zeroRows(Row, list, list.len, list.capacity);
}

pub fn add(comptime Row: type, list: *std.MultiArrayList(Row), gpa: Allocator) Allocator.Error!usize {
    try reserve(Row, list, gpa, 1);
    const row = list.len;
    list.len = row + 1;
    return row;
}

pub fn truncate(comptime Row: type, list: *std.MultiArrayList(Row), len: usize) void {
    const dirty = list.len;
    list.len = len;
    zeroRows(Row, list, len, dirty);
}

pub fn fieldNames(comptime Struct: type) []const [:0]const u8 {
    return @typeInfo(Struct).@"struct".field_names;
}

pub fn fieldTypes(comptime Struct: type) []const type {
    return @typeInfo(Struct).@"struct".field_types;
}

fn RowOf(comptime name: []const u8) type {
    return @field(t.rows, name);
}

fn columnOf(comptime table: []const u8, comptime field: []const u8) usize {
    return @backingInt(@field(t.ColumnId, table ++ "_" ++ field));
}

fn arenaOf(comptime name: []const u8) usize {
    return @backingInt(@field(t.ColumnId, "arena_" ++ name));
}

pub const block_alignment: std.mem.Alignment = .of(t.Header);
pub const Block = []align(block_alignment.toByteUnits()) u8;

pub fn view(block: []align(block_alignment.toByteUnits()) const u8) t.Tables {
    const header: *const t.Header = @ptrCast(block.ptr);
    var tables: t.Tables = .{};
    inline for (comptime fieldNames(t.Lists)) |name| {
        var slice: @FieldType(t.Tables, name) = .{ .ptrs = undefined, .len = 0, .capacity = 0 };
        inline for (comptime fieldNames(RowOf(name)), 0..) |field, i| {
            const column = columnOf(name, field);
            slice.ptrs[i] = @constCast(block.ptr + @as(usize, @intCast(header.column_offset[column])));
            slice.len = @intCast(header.column_len[column]);
        }
        slice.capacity = slice.len;
        @field(tables, name) = slice;
    }
    inline for (t.arena_names) |name| {
        const column = arenaOf(name);
        @field(tables, name) = block[@intCast(header.column_offset[column])..][0..@intCast(header.column_len[column])];
    }
    return tables;
}

pub fn valueSteps(len: u64) u64 {
    return t.value_steps_per_byte * len;
}

pub const Draw = enum {
    envelopes,
    heap_bodies,
    type_bodies,
    slots,
    block_bodies,
    link_bodies,
    members,
    value_steps,

    fn allowance(draw: Draw, file_len: u64, inflated_len: u64) u64 {
        const read = @min(file_len + inflated_len, t.max_file_bytes);
        return switch (draw) {
            .envelopes, .members => file_len,
            .heap_bodies, .type_bodies, .slots, .block_bodies, .link_bodies => read,
            .value_steps => valueSteps(read),
        };
    }
};

pub const Builder = struct {
    gpa: Allocator,
    lists: t.Lists = .{},
    strings: std.ArrayList(u8) = .empty,
    span_strings: std.ArrayList(u8) = .empty,
    inflated: []u8 = &.{},
    meter: [draws.len]?u64 = @splat(null),

    const draws = @typeInfo(Draw).@"enum".field_values;

    pub fn left(b: *Builder, file: []const u8, draw: Draw) *u64 {
        const allowance = &b.meter[@backingInt(draw)];
        if (allowance.* == null) allowance.* = draw.allowance(file.len, b.inflated.len);
        return &allowance.*.?;
    }

    pub fn take(b: *Builder, file: []const u8, draw: Draw, amount: u64) bool {
        const allowance = b.left(file, draw);
        if (amount > allowance.*) return false;
        allowance.* -= amount;
        return true;
    }

    pub fn deinit(b: *Builder) void {
        inline for (comptime fieldNames(t.Lists)) |name| @field(b.lists, name).deinit(b.gpa);
        b.strings.deinit(b.gpa);
        b.span_strings.deinit(b.gpa);
        b.gpa.free(b.inflated);
        b.* = undefined;
    }

    pub fn seal(b: *const Builder, file: []const u8) Allocator.Error!Block {
        var header: t.Header = std.mem.zeroes(t.Header);
        var size: usize = @sizeOf(t.Header);
        inline for (comptime fieldNames(t.Lists)) |name| {
            const len = @field(b.lists, name).len;
            inline for (comptime fieldNames(RowOf(name)), comptime fieldTypes(RowOf(name))) |field, Column| {
                size = std.mem.alignForward(usize, size, @alignOf(Column));
                header.column_offset[columnOf(name, field)] = size;
                header.column_len[columnOf(name, field)] = len;
                size += len * @sizeOf(Column);
            }
        }
        const arenas = .{ .file = file, .inflated = b.inflated, .strings = b.strings.items, .span_strings = b.span_strings.items };
        inline for (t.arena_names) |name| {
            header.column_offset[arenaOf(name)] = size;
            header.column_len[arenaOf(name)] = @field(arenas, name).len;
            size += @field(arenas, name).len;
        }
        header.size = size;
        const block = try b.gpa.alignedAlloc(u8, block_alignment, size);
        @memcpy(block[0..@sizeOf(t.Header)], std.mem.asBytes(&header));
        var at: usize = @sizeOf(t.Header);
        inline for (comptime fieldNames(t.Lists)) |name| {
            const from = @field(b.lists, name).slice();
            inline for (comptime fieldNames(RowOf(name)), comptime fieldTypes(RowOf(name)), 0..) |field, Column, i| {
                const start: usize = @intCast(header.column_offset[columnOf(name, field)]);
                const len = from.len * @sizeOf(Column);
                @memset(block[at..start], 0);
                if (len != 0) @memcpy(block[start..][0..len], from.ptrs[i][0..len]);
                at = start + len;
            }
        }
        inline for (t.arena_names) |name| {
            const source: []const u8 = @field(arenas, name);
            @memcpy(block[at..][0..source.len], source);
            at += source.len;
        }
        return block;
    }
};
