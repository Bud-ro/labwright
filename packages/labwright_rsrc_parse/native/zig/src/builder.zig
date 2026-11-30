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

fn columnAlign(comptime Field: type) usize {
    return @max(@alignOf(Field), 1);
}

pub const Sealed = struct {
    tables: t.Tables,
    object: std.MultiArrayList(t.Object),
    storage: []align(storage_align) u8,
    inflated: []u8,

    pub const storage_align = @alignOf(u64);

    pub fn deinit(sealed: *Sealed, gpa: Allocator) void {
        sealed.object.deinit(gpa);
        gpa.free(sealed.storage);
        gpa.free(sealed.inflated);
        sealed.* = undefined;
    }
};

pub const Builder = struct {
    gpa: Allocator,
    lists: t.Lists = .{},
    strings: std.ArrayList(u8) = .empty,
    inflated: []u8 = &.{},

    pub fn deinit(b: *Builder) void {
        inline for (comptime fieldNames(t.Lists)) |name| @field(b.lists, name).deinit(b.gpa);
        b.strings.deinit(b.gpa);
        b.gpa.free(b.inflated);
        b.* = undefined;
    }

    pub fn seal(b: *Builder) Allocator.Error!Sealed {
        var size: usize = 0;
        inline for (comptime fieldNames(t.Lists)) |name| {
            if (comptime @field(t.table_buffers, name) == .tables) {
                const len = @field(b.lists, name).len;
                inline for (comptime fieldTypes(RowOf(name))) |Column| {
                    size = std.mem.alignForward(usize, size, columnAlign(Column)) + len * @sizeOf(Column);
                }
            }
        }
        size += b.strings.items.len;
        const storage = try b.gpa.alignedAlloc(u8, .fromByteUnits(Sealed.storage_align), size);
        var tables: t.Tables = .{};
        var at: usize = 0;
        inline for (comptime fieldNames(t.Lists)) |name| {
            const list = &@field(b.lists, name);
            if (comptime @field(t.table_buffers, name) == .tables) {
                const from = list.slice();
                var to: @FieldType(t.Tables, name) = .{ .ptrs = undefined, .len = list.len, .capacity = list.len };
                inline for (comptime fieldTypes(RowOf(name)), 0..) |Column, i| {
                    const bytes = list.len * @sizeOf(Column);
                    at = std.mem.alignForward(usize, at, columnAlign(Column));
                    if (bytes != 0) @memcpy(storage[at..][0..bytes], from.ptrs[i][0..bytes]);
                    to.ptrs[i] = storage[at..].ptr;
                    at += bytes;
                }
                @field(tables, name) = to;
                list.deinit(b.gpa);
                list.* = .empty;
            }
        }
        @memcpy(storage[at..][0..b.strings.items.len], b.strings.items);
        tables.strings = storage[at..][0..b.strings.items.len];
        b.strings.deinit(b.gpa);
        b.strings = .empty;
        tables.object = b.lists.object.slice();
        tables.inflated = b.inflated;
        const sealed: Sealed = .{ .tables = tables, .object = b.lists.object, .storage = storage, .inflated = b.inflated };
        b.lists.object = .empty;
        b.inflated = &.{};
        return sealed;
    }
};
