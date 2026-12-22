const api = @import("../api.zig");
const lw = @import("../labwright_rsrc.zig");
const schema = @import("../schema.zig");
const Table = api.Table;
const Reserved = schema.Reserved;

/// DRAFT: Why lw_edit_commit refused: the first rule it found broken, and where.
pub const Refusal = extern struct {
    table: Table,
    /// DRAFT: the field that breaks it: its index among the fields of the table's row, as the description
    /// numbers them
    field_index: u16,
    row: u32,
    rule: lw.container.Rule,
    reserved: Reserved(u16),
};
