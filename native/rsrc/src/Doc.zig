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

const Rows = lw.Table.Rows;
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
    const section_rows = doc.rows(.section);
    const summary = (try doc.rows(.summary))[0];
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

/// DRAFT: What `Doc.rows` gives for `t`: the rows of a stored table, or of a derived one or an error.
pub fn RowsOf(comptime t: Table) type {
    return if (t.isStored()) Rows(t) else DeriveError!Rows(t);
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
pub fn open(doc: *const Doc, section: lw.fields.Ref(.section)) ?*Doc {
    const found = doc.innerOf(@backingInt(section)) orelse return null;
    found.retain();
    return found;
}

/// DRAFT: The rows of a stored table, which cannot fail, or of a derived table, computed on first
/// request; `error.OutOfMemory`, `error.TooLarge` when a derived table or the pool would pass
/// 4 GiB, or `error.Damaged` when the stored tables do not describe a file. A catalog table is
/// read with `catalog.rows`.
pub fn rows(doc: *const Doc, comptime t: Table) RowsOf(t) {
    if (comptime schema.of(t).layer == .catalog) @compileError(@tagName(t) ++ " is a catalog table: read it with catalog.rows(." ++ @tagName(t) ++ ")");
    if (comptime t.isStored()) return lazy.held(doc, t).as(t);
    return (try lazy.table(doc, t)).as(t);
}

test rows {
    const doc = try parse(@embedFile("minimal.syntheticvi"));
    defer doc.release();
    const sections = doc.rows(.section);
    const summaries = try doc.rows(.summary);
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
        const base = doc.storedPool();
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

/// DRAFT: A text of this document's rows in UTF-8. It fails as `rows(.utf8_text)` does, the first time
/// that table is computed.
pub fn text(doc: *const Doc, span: lw.fields.Span.Text) DeriveError![]const u8 {
    const all = try doc.rows(.utf8_text);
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

/// DRAFT: The rows of `t` whose `field` holds `value`, found by bisection: `field` is one whose rows are
/// in non-decreasing order (`schema.of(t).sorted`). Fails as `rows` does.
pub fn rowsBy(doc: *const Doc, comptime t: Table, comptime field: []const u8, value: @FieldType(Table.Row(t), field)) RowsOf(t) {
    comptime {
        for (schema.of(t).sorted) |name| {
            if (std.mem.eql(u8, name, field)) break;
        } else @compileError(@tagName(t) ++ "." ++ field ++ " is not sorted");
    }
    const all = if (comptime t.isStored()) doc.rows(t) else try doc.rows(t);
    const order = struct {
        fn below(key: u64, r: Table.Row(t)) std.math.Order {
            return std.math.order(key, sortKey(@field(r, field)));
        }
        fn above(key: u64, r: Table.Row(t)) std.math.Order {
            return if (sortKey(@field(r, field)) <= key) .gt else .lt;
        }
    };
    const key = sortKey(value);
    const lo = std.sort.lowerBound(Table.Row(t), all, key, order.below);
    const hi = lo + std.sort.lowerBound(Table.Row(t), all[lo..], key, order.above);
    return all[lo..hi];
}

/// DRAFT: The row of `t` whose key is `key`, or null.
pub fn find(doc: *const Doc, comptime t: Table, key: schema.KeyOf(t)) DeriveError!?lw.fields.Ref(t) {
    return if (keys.find(t, try lazy.table(doc, t), schema.packKey(t, key))) |r| .of(r) else null;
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

/// DRAFT: The rows table `t` holds now, without building it: none for a derived table not yet built.
pub fn held(doc: *const Doc, comptime t: Table) []const Table.Row(t) {
    const block = doc.tables[t.id()] orelse return &.{};
    const ptr: [*]const Table.Row(t) = @ptrCast(block.bytes.ptr);
    return ptr[0..block.count];
}

/// DRAFT: The number of rows table `t` holds now, without building it.
pub fn heldCount(doc: *const Doc, t: Table) u32 {
    const block = doc.tables[t.id()] orelse return 0;
    return block.count;
}

/// DRAFT: The stored pool, without the texts that derived tables add.
pub fn storedPool(doc: *const Doc) []const u8 {
    const stored = doc.stored_pool orelse return &.{};
    return stored.bytes;
}

/// DRAFT: The span of the text packed as `value`, or an empty span.
pub fn packedText(doc: *const Doc, value: u32) Span {
    return storage.packedSpan(doc.derived.packed_texts, value);
}

/// DRAFT: Inner document `index`, in the order the parse met them, still held by this document, or null.
pub fn innerAt(doc: *const Doc, index: u32) ?*Doc {
    const inners = doc.inners orelse return null;
    return if (index < inners.docs.len) inners.docs[index] else null;
}

/// DRAFT: The inner document of section row `section`, still held by this document, or null when its body is not a file.
pub fn innerOf(doc: *const Doc, section: u32) ?*Doc {
    const all = doc.held(.section);
    if (section >= all.len or all[section].body_table != .file) return null;
    return doc.innerAt(all[section].body.index());
}

/// DRAFT: The number of inner documents.
pub fn innerCount(doc: *const Doc) usize {
    const inners = doc.inners orelse return 0;
    return inners.docs.len;
}

fn sortKey(v: anytype) u64 {
    return switch (@typeInfo(@TypeOf(v))) {
        .@"enum" => @backingInt(v),
        else => v,
    };
}
