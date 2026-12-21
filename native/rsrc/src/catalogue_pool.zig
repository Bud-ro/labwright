const std = @import("std");
const api = @import("api.zig");
const catalog = @import("catalogue.zig");
const heap_catalog = @import("heap_catalogue.zig");
const primitives = @import("primitives.zig");

fn isText(comptime T: type) bool {
    return T == api.table.CatalogText;
}

fn textCount(comptime Row: type) usize {
    var n: usize = 0;
    for (@typeInfo(Row).@"struct".field_types) |t| n += @intFromBool(isText(t));
    return n;
}

pub fn Entry(comptime Row: type) type {
    return struct { row: Row, texts: [textCount(Row)][]const u8 };
}

const sources = .{
    &catalog.tag_entries,
    &catalog.type_code_entries,
    &catalog.refnum_kind_entries,
    &catalog.measure_flavor_entries,
    &heap_catalog.class_entries,
    &heap_catalog.attribute_entries,
    &primitives.entries,
};

const quota = 10_000_000;

fn lengthOf(comptime list: anytype) usize {
    @setEvalBranchQuota(quota);
    var n: usize = 0;
    for (list) |e| {
        for (e.texts) |t| n += t.len;
    }
    return n;
}

fn baseOf(comptime k: usize) u32 {
    var n: usize = 0;
    for (0..k) |i| n += lengthOf(sources[i]);
    return n;
}

fn RowOf(comptime k: usize) type {
    return @TypeOf(sources[k][0].row);
}

fn place(comptime k: usize) [sources[k].len]RowOf(k) {
    @setEvalBranchQuota(quota);
    const Row = RowOf(k);
    var at = baseOf(k);
    var out: [sources[k].len]Row = undefined;
    for (sources[k], &out) |e, *r| {
        r.* = e.row;
        var i: usize = 0;
        const info = @typeInfo(Row).@"struct";
        for (info.field_names, info.field_types) |name, t| {
            if (!isText(t)) continue;
            @field(r.*, name) = .{ .at = at, .len = e.texts[i].len };
            at += e.texts[i].len;
            i += 1;
        }
    }
    return out;
}

pub const len = baseOf(sources.len);

pub const bytes: [len]u8 = blk: {
    @setEvalBranchQuota(quota);
    var out: [len]u8 = undefined;
    var at: usize = 0;
    for (0..sources.len) |k| {
        for (sources[k]) |e| {
            for (e.texts) |t| {
                @memcpy(out[at..][0..t.len], t);
                at += t.len;
            }
        }
    }
    break :blk out;
};

pub const tags = place(0);
pub const type_codes = place(1);
pub const refnum_kinds = place(2);
pub const measure_flavors = place(3);
pub const classes = place(4);
pub const attributes = place(5);
pub const primitive_rows = place(6);
