//! DRAFT: The rows of a table named at run time, as a document and the C functions give them and an edit takes them.

const catalog_pool = @import("catalog/pool.zig");
const declarations = @import("declarations.zig");
const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const storage = @import("storage.zig");
const Edit = lw.Edit;
const Table = lw.Table;

/// DRAFT: The size of a row of table `t`.
pub fn rowSize(t: Table) usize {
    return schema.describe(t).row_size;
}

/// DRAFT: The rows of a table named at run time, read as that table's rows or as bytes.
pub const Rows = struct {
    ptr: ?*const anyopaque,
    count: u32,

    /// DRAFT: The rows of `items`, a slice of rows.
    pub fn of(items: anytype) Rows {
        return .{ .ptr = if (items.len == 0) null else items.ptr, .count = @intCast(items.len) };
    }

    pub fn as(r: Rows, comptime t: Table) []align(Table.row_align) const declarations.of(t).row {
        const p = r.ptr orelse return &.{};
        const many: [*]align(Table.row_align) const declarations.of(t).row = @ptrCast(@alignCast(p));
        return many[0..r.count];
    }

    pub fn asBytes(r: Rows, t: Table) []align(Table.row_align) const u8 {
        const p = r.ptr orelse return &.{};
        const many: [*]align(Table.row_align) const u8 = @ptrCast(@alignCast(p));
        return many[0 .. @as(usize, r.count) * rowSize(t)];
    }
};

/// DRAFT: The rows of table `t` of `doc`, or the catalog's rows for a catalog table.
pub fn rowsOf(doc: *const lw.Doc, t: Table) Rows {
    if (t.layer() == .catalog) return catalog_pool.erasedRows(t);
    const rows = doc.tables[t.id()] orelse return .{ .ptr = null, .count = 0 };
    return .{ .ptr = if (rows.len == 0) null else rows.ptr, .count = storage.heldCount(doc, t) };
}

/// DRAFT: Replaces the stored table `t` of edit `e` with a copy of `rows`, rows of that table as bytes.
/// `error.TooLarge` when they pass 4 GiB. A failed call leaves the edit as it was.
pub fn replace(e: *Edit, t: Table, rows: []const u8) error{ OutOfMemory, TooLarge }!void {
    std.debug.assert(t.isStored() and rows.len % rowSize(t) == 0);
    if (rows.len > std.math.maxInt(u32)) return error.TooLarge;
    const copy = try storage.copyBlock(e.gpa, rows);
    const i = t.id();
    if (e.tables[i]) |old| e.gpa.free(old);
    e.tables[i] = copy;
    e.replaced[i] = true;
}
