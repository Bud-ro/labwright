//! DRAFT: Lays out the catalog tables at compile time: gathers the rows that `codes.zig`, `classes.zig` and
//! `primitives.zig` list, places every text of those rows in the one catalog pool, and points each
//! row's spans into it.

const api = @import("../api.zig");
const classes = @import("classes.zig");
const codes = @import("codes.zig");
const ErasedRows = @import("../erased.zig").ErasedRows;
const lw = @import("../labwright_rsrc.zig");
const primitives = @import("primitives.zig");
const schema = @import("../schema.zig");
const Table = api.Table;

fn isText(T: type) bool {
    return T == lw.Span.Catalog;
}

fn textCount(Row: type) usize {
    var n: usize = 0;
    for (@typeInfo(Row).@"struct".field_types) |t| n += @intFromBool(isText(t));
    return n;
}

pub fn Entry(Row: type) type {
    return struct { row: Row, texts: [textCount(Row)][]const u8 };
}

/// DRAFT: The entries of each catalog table, in the order their texts lie in the pool.
pub const sources = .{
    .{ Table.tag, &codes.tag_entries },
    .{ Table.type_code, &codes.type_code_entries },
    .{ Table.refnum_kind, &codes.refnum_kind_entries },
    .{ Table.measure_flavor, &codes.measure_flavor_entries },
    .{ Table.class, &classes.class_entries },
    .{ Table.attribute, &classes.attribute_entries },
    .{ Table.primitive, &primitives.entries },
    .{ Table.primitive_terminal, &primitives.terminal_entries },
};

comptime {
    for (schema.all) |m| {
        var n = 0;
        for (sources) |s| n += @intFromBool(s[0] == m.table);
        if (n != @intFromBool(m.layer == .catalog)) @compileError(@tagName(m.table) ++ " is not a catalog table with one source, or a table of another layer with none");
    }
}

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
    for (0..k) |i| n += lengthOf(sources[i][1]);
    return n;
}

fn RowOf(comptime k: usize) type {
    const Row = lw.Row(sources[k][0]);
    if (@TypeOf(sources[k][1][0].row) != Row) @compileError("the entries of " ++ @tagName(sources[k][0]) ++ " are not its rows");
    return Row;
}

fn place(comptime k: usize) [sources[k][1].len]RowOf(k) {
    @setEvalBranchQuota(quota);
    const Row = RowOf(k);
    var at = baseOf(k);
    var out: [sources[k][1].len]Row = undefined;
    for (sources[k][1], &out) |e, *r| {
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

const len = baseOf(sources.len);

pub const bytes: [len]u8 = blk: {
    @setEvalBranchQuota(quota);
    var out: [len]u8 = undefined;
    var at: usize = 0;
    for (0..sources.len) |k| {
        for (sources[k][1]) |e| {
            for (e.texts) |t| {
                @memcpy(out[at..][0..t.len], t);
                at += t.len;
            }
        }
    }
    break :blk out;
};

fn Placed(comptime t: Table) type {
    const k = for (sources, 0..) |s, k| {
        if (s[0] == t) break k;
    } else @compileError(@tagName(t) ++ " is not a catalog table");
    return struct {
        const all = place(k);
    };
}

/// DRAFT: The rows of catalog table `t`, their texts placed in the pool.
pub fn rows(comptime t: Table) []const lw.Row(t) {
    return &Placed(t).all;
}

const erased = blk: {
    var out: [Table.count]ErasedRows = @splat(.{ .ptr = null, .count = 0 });
    for (sources) |source| out[source[0].id()] = .of(rows(source[0]));
    break :blk out;
};

/// DRAFT: The rows of catalog table `t`, as `lw_rows` gives them; none for a table of another layer.
pub fn erasedRows(t: Table) ErasedRows {
    return erased[t.id()];
}
