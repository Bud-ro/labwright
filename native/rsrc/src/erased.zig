//! DRAFT: The rows of a table named at run time, as the C functions and the lazy tables pass them.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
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

    pub fn as(r: Rows, comptime t: Table) []align(Table.row_align) const schema.of(t).row {
        const p = r.ptr orelse return &.{};
        const many: [*]align(Table.row_align) const schema.of(t).row = @ptrCast(@alignCast(p));
        return many[0..r.count];
    }

    pub fn asBytes(r: Rows, t: Table) []align(Table.row_align) const u8 {
        const p = r.ptr orelse return &.{};
        const many: [*]align(Table.row_align) const u8 = @ptrCast(@alignCast(p));
        return many[0 .. @as(usize, r.count) * rowSize(t)];
    }
};
