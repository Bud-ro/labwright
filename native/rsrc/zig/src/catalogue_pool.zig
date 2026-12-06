const std = @import("std");
const rows = @import("rows.zig");
const rules = @import("rules.zig");
const catalogue = @import("catalogue.zig");
const heap_catalogue = @import("heap_catalogue.zig");
const primitives = @import("primitives.zig");
const enums = @import("enums.zig");
const Span = rows.Span;

fn textCount(comptime Row: type) usize {
    var n: usize = 0;
    for (@typeInfo(Row).@"struct".field_types) |t| n += @intFromBool(t == Span);
    return n;
}

pub fn Entry(comptime Row: type) type {
    return struct { row: Row, texts: [textCount(Row)][]const u8 };
}

const sources = .{
    &rules.entries,
    &catalogue.tag_entries,
    &catalogue.type_code_entries,
    &catalogue.link_kind_entries,
    &catalogue.refnum_kind_entries,
    &catalogue.measure_flavour_entries,
    &heap_catalogue.class_entries,
    &heap_catalogue.attribute_entries,
    &primitives.entries,
    &enums.private_entries,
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
            if (t != Span) continue;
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

pub const rule_infos = place(0);
pub const tags = place(1);
pub const type_codes = place(2);
pub const link_kinds = place(3);
pub const refnum_kinds = place(4);
pub const measure_flavours = place(5);
pub const classes = place(6);
pub const attributes = place(7);
pub const primitive_rows = place(8);
pub const private_enum_values = place(9);

pub fn text(span: Span) []const u8 {
    return bytes[span.at..][0..span.len];
}
