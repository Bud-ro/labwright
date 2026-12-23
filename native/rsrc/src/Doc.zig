//! DRAFT: A parsed or edited file: one block of rows per table, and the pools their spans point into. It is
//! held by whoever `parse`, `parsePng` or `open` gave it to, and by every `retain`; each holder releases it
//! once, and it is freed by the last `release`. Every slice that `rows`, `rowBytes`, `pool`, `bytes` and
//! `text` give stays valid until then.

const Doc = @This();

const container_emit = @import("container/emit.zig");
const container_parse = @import("container/parse.zig");
const keys = @import("keys.zig");
const lazy = @import("derive/lazy.zig");
const lw = @import("labwright_rsrc.zig");
const png = @import("container/png.zig");
const schema = @import("schema.zig");
const std = @import("std");
const storage = @import("storage.zig");
const Table = lw.Table;
const Span = lw.fields.Span;
const Refs = std.atomic.Value(u32);
const Block = storage.Block;
const Pool = storage.Pool;
const Inners = storage.Inners;
const gpa = storage.gpa;

const row_align = lw.Table.row_align;

/// DRAFT: The number of holds on the document.
///
/// TODO: This seems kind of pointless. There's always going to
/// be a single owner, so we should treat it as such. A `dispose()`
/// would be fine enough. This also gets rid of `release` and other
/// complexity. However doing this design will probably require us
/// to switch up how allocation is done. That's fine because I want to
/// do this anyways, `parse` should REALLY take an allocator, among other things.
refs: Refs,
/// DRAFT: The rows of each table, by table id; null for a stored table with no rows and a derived table not yet built.
tables: [Table.count]?*Block,
/// DRAFT: The pool of the stored rows' spans, as the parse or the edit filled it.
stored_pool: ?*Pool,
/// DRAFT: The documents held in sections whose body is a file, indexed by `section.body`.
inners: ?*Inners,
/// DRAFT: Whether the spare capacity of `stored_pool` is this document's to fill.
owns_spare: bool = false,
/// DRAFT: Which groups of derived tables are built, and what building them adds besides their rows.
derived: lazy.State = .{},
/// DRAFT: The stored length of each section's body, as the file gives it; empty for a document an edit made.
stored_len: []const u32 = &.{},

/// DRAFT: How `emit` writes compressed sections.
pub const EmitForm = enum(i32) {
    /// DRAFT: compressed sections are compressed again; the bytes may differ from those parsed
    stored,
    /// DRAFT: compressed sections, at every depth of nesting, are written inflated; the round trip and
    /// `Table.extent` are stated in this form
    inflated,
    _,
};

/// DRAFT: Why `parse` and `parsePng` fail.
pub const ParseError = error{ NotRsrc, Truncated, Damaged, TooLarge, OutOfMemory, NoFileInside };

/// DRAFT: Why building a derived table fails: `error.OutOfMemory`, `error.TooLarge` when a table or the pool would pass
/// 4 GiB, or `error.Damaged` when the stored tables do not describe a file. The C functions end the process here;
/// Zig returns the error.
pub const DeriveError = error{ OutOfMemory, TooLarge, Damaged };

/// DRAFT: Why `emit` fails.
pub const EmitError = error{ OutOfMemory, TooLarge, Damaged };

/// DRAFT: Parses the bytes of an RSRC file into a new `Doc`, which keeps no reference to `file`. Fails with
/// `error.NotRsrc`, `error.Truncated` or `error.Damaged` for bytes that are not a whole RSRC file, and with
/// `error.TooLarge` when a size the file gives passes what the library will allocate, or the file 4 GiB.
/// The caller holds the document and releases it.
pub fn parse(file: []const u8) ParseError!*Doc {
    return container_parse.readImage(file, .none, 0);
}

test parse {
    const allocator = std.testing.allocator;
    const file = @embedFile("minimal.syntheticvi");
    const doc = try parse(file);
    defer doc.release();
    const section_rows = try doc.rows(lw.Section);
    const summary = (try doc.rows(lw.Summary))[0];
    const name = try doc.text(summary.name);
    const out = try doc.emit(allocator, .inflated);
    defer allocator.free(out);
    try std.testing.expectEqual(2, section_rows.len);
    try std.testing.expectEqualStrings("a name", name);
    try std.testing.expectEqualSlices(u8, file, out);
}

/// DRAFT: Parses the RSRC file that a PNG image carries in its niVI chunk, as `parse` parses one. Fails with
/// `error.NotRsrc` for bytes that do not begin with the PNG signature, `error.NoFileInside` for a PNG image
/// that has no niVI chunk, and `error.Truncated` or `error.Damaged` for a PNG image cut short or a chunk
/// whose CRC does not match.
pub fn parsePng(file: []const u8) ParseError!*Doc {
    const image = try png.embedded(file);
    return container_parse.readImage(image, .png, std.math.cast(u32, image.ptr - file.ptr) orelse return error.TooLarge);
}

/// DRAFT: Holds the document once more.
pub fn retain(doc: *const Doc) void {
    _ = @constCast(&doc.refs).fetchAdd(1, .monotonic);
}

/// DRAFT: Lets go of one hold; the last frees the document.
pub fn release(doc: *const Doc) void {
    const d = @constCast(doc);
    if (d.refs.fetchSub(1, .acq_rel) != 1) return;
    for (d.tables) |table| if (table) |block| block.release();
    if (d.stored_pool) |p| p.release();
    d.derived.release();
    if (d.inners) |inners| inners.release();
    gpa.free(d.stored_len);
    gpa.destroy(d);
}

/// DRAFT: The document inside a section that holds a whole file, or null when the section holds none.
/// The caller holds it, as it holds a document `parse` gives, and releases it; it stays valid after
/// the outer document is released.
pub fn open(doc: *const Doc, section: lw.fields.Ref(lw.Section)) ?*Doc {
    const found = storage.innerOf(doc, @backingInt(section)) orelse return null;
    found.retain();
    return found;
}

/// DRAFT: The rows of the table whose row struct is `R`. A stored table never fails. A derived table is
/// computed on first request, and fails with `error.OutOfMemory`, `error.TooLarge` when the table or
/// the pool would pass 4 GiB, or `error.Damaged` when the stored tables do not describe a file. A
/// catalog row is read with `lw.catalog.rows`.
pub fn rows(doc: *const Doc, R: type) DeriveError![]const R {
    const t: Table = comptime R.meta.table;
    const found: []const R = switch (comptime R.meta.layer) {
        .catalog => @compileError(@typeName(R) ++ " is a catalog row: read it with catalog.rows"),
        .stored => lazy.held(doc, t).as(t),
        .derived => (try lazy.table(doc, t)).as(t),
    };
    return found;
}

test rows {
    const doc = try parse(@embedFile("minimal.syntheticvi"));
    defer doc.release();
    const sections = try doc.rows(lw.Section);
    const summaries = try doc.rows(lw.Summary);
    try std.testing.expectEqual(2, sections.len);
    try std.testing.expectEqual(1, summaries.len);
}

/// DRAFT: The rows of table `t`, stored or derived, as bytes. Fails as `rows` does.
pub fn rowBytes(doc: *const Doc, t: Table) DeriveError![]align(row_align) const u8 {
    return (try lazy.table(doc, t)).asBytes(t);
}

/// DRAFT: The bytes every span of this document's rows points into. Asking for a derived table may
/// lengthen the pool; a slice given before stays valid, but a span of the new rows may lie past
/// its end, so a later `pool` is needed for them.
pub fn pool(doc: *const Doc) []const u8 {
    const published = @atomicLoad(?*Pool, &doc.derived.text_pool, .acquire) orelse @atomicLoad(?*Pool, &doc.derived.label_pool, .acquire) orelse {
        const base = storage.storedPool(doc);
        return base.ptr[0 .. base.len + @atomicLoad(u32, &doc.derived.spare_len, .acquire)];
    };
    return published.bytes;
}

/// DRAFT: The bytes of a span of this document's rows, as the pool holds them. A span of the catalog pool
/// is a compile error: it is read with `catalog.text`.
pub fn bytes(doc: *const Doc, span: anytype) []const u8 {
    comptime if (@hasDecl(@TypeOf(span), "span_pool") and @TypeOf(span).span_pool != .document) @compileError("Doc.bytes reads a span of a document's pool; a catalog span is read with catalog.text");
    return doc.pool()[span.at..][0..span.len];
}

/// DRAFT: A text of this document's rows in UTF-8. It fails as `rows(lw.Utf8Text)` does, the first time
/// that table is computed.
pub fn text(doc: *const Doc, span: lw.fields.Span.Text) DeriveError![]const u8 {
    const all = try doc.rows(lw.Utf8Text);
    var lo: usize = 0;
    var hi: usize = all.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const s = all[mid].source;
        if (s.at < span.at or (s.at == span.at and s.len < span.len)) lo = mid + 1 else hi = mid;
    }
    if (lo < all.len and all[lo].source.at == span.at and all[lo].source.len == span.len) return doc.bytes(all[lo].utf8);
    return doc.bytes(span);
}

/// DRAFT: The rows of the table whose row struct is `R` whose `field` holds `value`, found by bisection:
/// `field` is one whose rows are in non-decreasing order (`R.meta.sorted`). Fails as `rows` does.
pub fn rowsBy(doc: *const Doc, R: type, comptime field: std.meta.FieldEnum(R), value: @FieldType(R, @tagName(field))) DeriveError![]const R {
    comptime if (std.mem.findScalar(std.meta.FieldEnum(R), R.meta.sorted, field) == null) @compileError(@typeName(R) ++ "." ++ @tagName(field) ++ " is not sorted");
    const all = try doc.rows(R);
    const order = struct {
        fn below(key: u64, r: R) std.math.Order {
            return std.math.order(key, sortKey(@field(r, @tagName(field))));
        }
        fn above(key: u64, r: R) std.math.Order {
            return if (sortKey(@field(r, @tagName(field))) <= key) .gt else .lt;
        }
    };
    const key = sortKey(value);
    const lo = std.sort.lowerBound(R, all, key, order.below);
    const hi = lo + std.sort.lowerBound(R, all[lo..], key, order.above);
    return all[lo..hi];
}

/// DRAFT: The row of the table whose row struct is `R` whose key is `key`, or null.
pub fn find(doc: *const Doc, R: type, key: schema.KeyOf(R)) DeriveError!?lw.fields.Ref(R) {
    const t: Table = comptime R.meta.table;
    return if (keys.find(t, try lazy.table(doc, t), schema.packKey(R, key))) |r| .of(r) else null;
}

/// DRAFT: The file the stored tables describe, written in form `form`. `error.TooLarge` when it would
/// pass 4 GiB; `error.Damaged` when the stored tables do not describe a file, which no document
/// that `parse` or an edit gives has. The bytes are allocated with `allocator` and belong to the
/// caller, who frees them with `allocator.free`.
pub fn emit(doc: *const Doc, allocator: std.mem.Allocator, form: EmitForm) EmitError![]u8 {
    var p = try container_emit.plan(doc, form);
    defer p.deinit();
    const out = try allocator.alloc(u8, @intCast(p.total));
    errdefer allocator.free(out);
    try container_emit.write(&p, out);
    return out;
}

test emit {
    const file = @embedFile("minimal.syntheticvi");
    const doc = try parse(file);
    defer doc.release();
    const out = try doc.emit(std.testing.allocator, .inflated);
    defer std.testing.allocator.free(out);
    try std.testing.expectEqualSlices(u8, file, out);
}

fn sortKey(v: anytype) u64 {
    return switch (@typeInfo(@TypeOf(v))) {
        .@"enum" => @backingInt(v),
        else => v,
    };
}
