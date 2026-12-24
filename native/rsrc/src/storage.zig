//! DRAFT: The storage a document holds its rows and pool in, and the readers of what it holds now.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Doc = lw.Doc;
const Span = lw.fields.Span;
const Table = lw.Table;
const row_align = Table.row_align;

/// DRAFT: The rows of one table, as bytes.
pub const Block = []align(row_align) u8;

/// DRAFT: The rows `items` as a block, which takes them.
pub fn block(T: type, items: []T) Block {
    return std.mem.sliceAsBytes(items);
}

/// DRAFT: A block allocated with `gpa` holding a copy of `bytes`.
pub fn copyBlock(gpa: std.mem.Allocator, bytes: []const u8) error{OutOfMemory}!Block {
    const owned = try gpa.alignedAlloc(u8, .fromByteUnits(row_align), bytes.len);
    @memcpy(owned, bytes);
    return owned;
}

/// DRAFT: A text packed into a number record: the record's value, and the span of its text.
pub const PackedText = struct { value: u32, span: Span };

/// DRAFT: The span of the text packed as `value` among `all`, which ascend by value, or an empty span.
pub fn packedSpan(all: []const PackedText, value: u32) Span {
    var lo: usize = 0;
    var hi: usize = all.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (all[mid].value < value) lo = mid + 1 else hi = mid;
    }
    return if (lo < all.len and all[lo].value == value) all[lo].span else .empty;
}

/// DRAFT: The rows the table whose row struct is `R` holds now in `doc`. While the derived tables of `doc`
/// are being built, a derived table not built yet holds none.
pub fn held(doc: *const Doc, R: type) []const R {
    const rows = doc.tables[comptime R.meta.table.id()] orelse return &.{};
    return std.mem.bytesAsSlice(R, rows);
}

/// DRAFT: The number of rows table `t` holds now in `doc`, as `held` counts them.
pub fn heldCount(doc: *const Doc, t: Table) u32 {
    const rows = doc.tables[t.id()] orelse return 0;
    return @intCast(rows.len / schema.describe(t).row_size);
}

/// DRAFT: The bytes of the pool of `doc` that the spans of its stored rows point into, without the texts
/// that building the derived tables adds after them.
pub fn storedPool(doc: *const Doc) []const u8 {
    return doc.pool_bytes.items[0..doc.stored_pool_len];
}

/// DRAFT: Inner document `index` of `doc`, in the order the parse met them, or null.
pub fn innerAt(doc: *const Doc, index: u32) ?*Doc {
    return if (index < doc.inners.len) doc.inners[index] else null;
}

/// DRAFT: The inner document of section row `section` of `doc`, or null when its body is not a file.
pub fn innerOf(doc: *const Doc, section: u32) ?*Doc {
    const all = held(doc, lw.Section);
    if (section >= all.len or all[section].body_table != .file) return null;
    return innerAt(doc, all[section].body.index());
}

/// DRAFT: The number of inner documents of `doc`.
pub fn innerCount(doc: *const Doc) usize {
    return doc.inners.len;
}
