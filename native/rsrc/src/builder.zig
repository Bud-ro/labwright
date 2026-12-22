//! DRAFT: Collects the rows and pool bytes a parse fills (`Builder`) and makes the document from them.

const api = @import("api.zig");
const doc_file = @import("doc.zig");
const lw = @import("labwright_rsrc.zig");
const rules = @import("rules.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Table = api.Table;
const Span = api.Span;
const Doc = doc_file.Doc;
const Block = doc_file.Block;
const Pool = doc_file.Pool;
const Inners = doc_file.Inners;
const gpa = doc_file.gpa;

comptime {
    for (parsed) |t| if (@alignOf(lw.Row(t)) != lw.Table.row_align) @compileError("a row the parse fills is not aligned as the document holds rows");
}

/// DRAFT: The tables the parse fills: the stored tables and the derived tables it builds with them.
pub const parsed = blk: {
    var out: [Table.count]Table = undefined;
    var n = 0;
    for (schema.all) |m| {
        if (m.layer != .stored and m.build != .parse) continue;
        out[n] = m.table;
        n += 1;
    }
    break :blk out[0..n].*;
};

/// DRAFT: A list of rows for each table the parse fills, named as the table.
const Lists: type = blk: {
    var names: [parsed.len][]const u8 = undefined;
    var types: [parsed.len]type = undefined;
    var attrs: [parsed.len]std.lang.Type.Struct.FieldAttributes = undefined;
    for (parsed, &names, &types, &attrs) |t, *n, *T, *a| {
        n.* = @tagName(t);
        T.* = std.ArrayList(lw.Row(t));
        a.* = .{ .default_value_ptr = &@as(T.*, .empty) };
    }
    break :blk @Struct(.auto, null, &names, &types, &attrs);
};

/// DRAFT: Collects the rows and pool bytes that a parse fills, then makes the document with `finish`.
pub const Builder = struct {
    tables: Lists = .{},
    pool: std.ArrayList(u8) = .empty,
    packed_text_bound: usize = 0,
    inners: std.ArrayList(*Doc) = .empty,
    stored_len: std.ArrayList(u32) = .empty,
    overrides: rules.Overrides = .empty,

    /// DRAFT: The row count of each table the parse fills.
    pub const Marks = [parsed.len]usize;

    /// DRAFT: The row counts now, to return to with `restore`.
    pub fn mark(b: *const Builder) Marks {
        var m: Marks = undefined;
        inline for (parsed, 0..) |t, i| m[i] = @field(b.tables, @tagName(t)).items.len;
        return m;
    }

    /// DRAFT: Drops the rows added since `m`, and rebuilds the overrides from the deviations kept.
    pub fn restore(b: *Builder, m: Marks) void {
        inline for (parsed, 0..) |t, i| @field(b.tables, @tagName(t)).shrinkRetainingCapacity(m[i]);
        b.overrides.clearRetainingCapacity();
        for (b.tables.deviation.items, 0..) |d, i| b.overrides.putAssumeCapacity(rules.overrideKey(d.rule, d.row.index()), .{ .span = .of(d.bytes), .row = @intCast(i) });
    }

    pub fn deinit(b: *Builder) void {
        inline for (parsed) |t| @field(b.tables, @tagName(t)).deinit(gpa);
        b.overrides.deinit(gpa);
        b.pool.deinit(gpa);
        for (b.inners.items) |d| d.release();
        b.inners.deinit(gpa);
        b.stored_len.deinit(gpa);
    }

    /// DRAFT: The run of table `t` that starts at its present row count, closed by `end`.
    pub fn begin(b: *const Builder, comptime t: Table) OpenRun(t) {
        return .{ .first = @intCast(@field(b.tables, @tagName(t)).items.len) };
    }
    /// DRAFT: A run of table `t` begun at row `first`, which `end` gives with the rows added since.
    pub fn OpenRun(comptime t: Table) type {
        return struct {
            first: u32,
            pub fn end(o: @This(), b: *const Builder) lw.Run(t) {
                return .{ .first = .of(o.first), .count = @intCast(@field(b.tables, @tagName(t)).items.len - o.first) };
            }
        };
    }

    /// DRAFT: Adds `data` to the pool, and gives its span.
    pub fn bytes(b: *Builder, data: []const u8) error{ OutOfMemory, TooLarge }!Span {
        const at = b.pool.items.len;
        if (at + data.len > std.math.maxInt(u32)) return error.TooLarge;
        try b.pool.appendSlice(gpa, data);
        return .{ .at = @intCast(at), .len = @intCast(data.len) };
    }

    /// DRAFT: Adds `data` to the pool as the bytes of a deviation of `rule` at row `row` of `table`.
    pub fn deviate(b: *Builder, rule: rules.Rule, table: Table, row: u32, data: []const u8) error{ OutOfMemory, TooLarge }!void {
        const span = try b.bytes(data);
        try b.deviateSpan(rule, table, row, span);
    }

    /// DRAFT: Records bytes already in the pool as a deviation of `rule` at row `row` of `table`.
    pub fn deviateSpan(b: *Builder, rule: rules.Rule, table: Table, row: u32, span: Span) error{OutOfMemory}!void {
        const index: u32 = @intCast(b.tables.deviation.items.len);
        try b.tables.deviation.append(gpa, .{ .rule = rule, .table = table, .row = .of(row), .bytes = .of(span) });
        try b.overrides.put(gpa, rules.overrideKey(rule, row), .{ .span = span, .row = index });
    }

    /// DRAFT: Makes the document, taking the collected rows and pool.
    pub fn finish(b: *Builder) error{OutOfMemory}!*Doc {
        const doc = try gpa.create(Doc);
        doc.* = .{ .refs = .init(1), .tables = @splat(null), .stored_pool = null, .inners = null };
        errdefer doc.release();
        inline for (parsed) |t| {
            const list = &@field(b.tables, @tagName(t));
            if (list.items.len != 0) {
                const items = try list.toOwnedSlice(gpa);
                doc.tables[t.id()] = try Block.fromSlice(lw.Row(t), items);
            }
        }
        if (b.pool.items.len != 0) {
            const len = b.pool.items.len;
            const allocation = try gpa.realloc(b.pool.allocatedSlice(), len + b.packed_text_bound);
            b.pool = .empty;
            doc.stored_pool = try Pool.withSpare(allocation, len);
            doc.owns_spare = true;
        }
        doc.stored_len = try b.stored_len.toOwnedSlice(gpa);
        if (b.inners.items.len != 0) {
            const inners = try gpa.create(Inners);
            inners.* = .{ .refs = .init(1), .docs = b.inners.toOwnedSlice(gpa) catch |e| {
                gpa.destroy(inners);
                return e;
            } };
            doc.inners = inners;
        }
        return doc;
    }
};
