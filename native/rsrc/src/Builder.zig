//! DRAFT: Collects the rows and pool bytes that a parse fills, then makes the document with `finish`.

const declarations = @import("declarations.zig");
const lw = @import("labwright_rsrc.zig");
const rules = @import("rules.zig");
const std = @import("std");
const Builder = @This();
const Table = lw.Table;
const BytesSpan = lw.Span(.bytes);
const Doc = lw.Doc;

/// DRAFT: A list of rows for each stored table, named as its field of `lw.Stored`, and one for
/// `lw.Derived.faults`, the one derived table the parse fills.
const Lists: type = blk: {
    const stored = @typeInfo(lw.Stored).@"struct";
    const rows = stored.field_types ++ [_]type{@FieldType(lw.Derived, "faults")};
    var names: [rows.len][]const u8 = undefined;
    var types: [rows.len]type = undefined;
    var attrs: [rows.len]std.lang.Type.Struct.FieldAttributes = undefined;
    for (rows, &names, &types, &attrs, 0..) |F, *n, *T, *a, i| {
        n.* = if (i < stored.field_names.len) stored.field_names[i] else "faults";
        T.* = std.ArrayList(@typeInfo(F).pointer.child);
        a.* = .{ .default_value_ptr = &@as(T.*, .empty) };
    }
    break :blk @Struct(.auto, null, &names, &types, &attrs);
};

const list_names = @typeInfo(Lists).@"struct".field_names;

gpa: std.mem.Allocator,
tables: Lists = .{},
pool: std.ArrayList(u8) = .empty,
inners: std.ArrayList(*Doc) = .empty,
stored_len: std.ArrayList(u32) = .empty,
overrides: rules.Overrides = .empty,

/// DRAFT: The row count of each table the parse fills.
pub const Marks = [list_names.len]usize;

/// DRAFT: The row counts now, to return to with `restore`.
pub fn mark(b: *const Builder) Marks {
    var m: Marks = undefined;
    inline for (list_names, 0..) |name, i| m[i] = @field(b.tables, name).items.len;
    return m;
}

/// DRAFT: Drops the rows added since `m`, and rebuilds the overrides from the deviations kept.
pub fn restore(b: *Builder, m: Marks) void {
    inline for (list_names, 0..) |name, i| @field(b.tables, name).shrinkRetainingCapacity(m[i]);
    b.overrides.clearRetainingCapacity();
    for (b.tables.deviations.items, 0..) |d, i| b.overrides.putAssumeCapacity(rules.overrideKey(d.rule, d.row.index()), .{ .span = .of(d.bytes), .row = @intCast(i) });
}

pub fn deinit(b: *Builder) void {
    const gpa = b.gpa;
    inline for (list_names) |name| @field(b.tables, name).deinit(gpa);
    b.overrides.deinit(gpa);
    b.pool.deinit(gpa);
    for (b.inners.items) |d| d.deinit();
    b.inners.deinit(gpa);
    b.stored_len.deinit(gpa);
}

/// DRAFT: The run of table `t` that starts at its present row count, closed by `end`.
pub fn begin(b: *const Builder, comptime t: Table) OpenRun(t) {
    return .{ .first = @intCast(@field(b.tables, declarations.of(t).field).items.len) };
}
/// DRAFT: A run of table `t` begun at row `first`, which `end` gives with the rows added since.
pub fn OpenRun(comptime t: Table) type {
    return struct {
        first: u32,
        pub fn end(o: @This(), b: *const Builder) lw.Run(declarations.of(t).row) {
            return .{ .first = .of(o.first), .count = @intCast(@field(b.tables, declarations.of(t).field).items.len - o.first) };
        }
    };
}

/// DRAFT: Adds `data` to the pool, and gives its span.
pub fn bytes(b: *Builder, data: []const u8) error{ OutOfMemory, TooLarge }!BytesSpan {
    const at = b.pool.items.len;
    if (at + data.len > std.math.maxInt(u32)) return error.TooLarge;
    try b.pool.appendSlice(b.gpa, data);
    return .{ .at = @intCast(at), .len = @intCast(data.len) };
}

/// DRAFT: Adds `data` to the pool as the bytes of a deviation of `rule` at row `row` of `table`.
pub fn deviate(b: *Builder, rule: lw.Stored.Deviation.Rule, table: Table, row: u32, data: []const u8) error{ OutOfMemory, TooLarge }!void {
    const span = try b.bytes(data);
    try b.deviateSpan(rule, table, row, span);
}

/// DRAFT: Records bytes already in the pool as a deviation of `rule` at row `row` of `table`.
pub fn deviateSpan(b: *Builder, rule: lw.Stored.Deviation.Rule, table: Table, row: u32, span: BytesSpan) error{OutOfMemory}!void {
    const index: u32 = @intCast(b.tables.deviations.items.len);
    try b.tables.deviations.append(b.gpa, .{ .rule = rule, .table = table, .row = .of(row), .bytes = .of(span) });
    try b.overrides.put(b.gpa, rules.overrideKey(rule, row), .{ .span = span, .row = index });
}

/// DRAFT: Makes the document, taking the collected rows and pool.
pub fn finish(b: *Builder) error{OutOfMemory}!*Doc {
    const gpa = b.gpa;
    const doc = try gpa.create(Doc);
    doc.* = .{ .gpa = gpa };
    errdefer doc.deinit();
    inline for (@typeInfo(lw.Stored).@"struct".field_names) |name| @field(doc.stored, name) = try @field(b.tables, name).toOwnedSlice(gpa);
    doc.derived.faults = try b.tables.faults.toOwnedSlice(gpa);
    doc.stored_pool_len = @intCast(b.pool.items.len);
    doc.pool_bytes = b.pool;
    b.pool = .empty;
    doc.stored_len = try b.stored_len.toOwnedSlice(gpa);
    doc.inners = try b.inners.toOwnedSlice(gpa);
    return doc;
}
