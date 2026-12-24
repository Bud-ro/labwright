//! DRAFT: A parsed or edited file: one block of rows per table, and the pool their spans point into. Its
//! stored and derived tables are all built before `parse`, `parsePng` or `Edit.commit` gives it, and it
//! does not change after: any number of threads may read it at once. It belongs to whoever was given it,
//! who frees it with `deinit` once nothing uses it. Every slice that `rows`, `rowBytes`, `pool`, `bytes`
//! and `text` give, and every document `inner` gives, stays valid until then.

const Doc = @This();

const build_order = @import("derive/build_order.zig");
const container_emit = @import("container/emit.zig");
const container_parse = @import("container/parse.zig");
const declarations = @import("declarations.zig");
const erased = @import("erased.zig");
const keys = @import("keys.zig");
const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const storage = @import("storage.zig");
const Table = lw.Table;
const Block = storage.Block;

const row_align = lw.Table.row_align;

/// DRAFT: The allocator of everything the document holds.
gpa: std.mem.Allocator,
/// DRAFT: The rows of each table, by table id; null for a stored table with no rows.
tables: [Table.count]?Block = @splat(null),
/// DRAFT: The pool: the bytes of the stored rows' spans, as the parse or the edit filled it, then the texts
/// that building the derived tables adds.
pool_bytes: std.ArrayList(u8) = .empty,
/// DRAFT: How many bytes at the start of `pool_bytes` the parse or the edit filled.
stored_pool_len: u32 = 0,
/// DRAFT: The documents held in sections whose body is a file, indexed by `section.body`; this document owns them.
inners: []*Doc = &.{},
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

/// DRAFT: Why `emit` fails.
pub const EmitError = error{ OutOfMemory, TooLarge, Damaged };

/// DRAFT: Parses the bytes of an RSRC file into a new `Doc`, which keeps no reference to `file`, and builds
/// every table of it and of its inner documents. Fails with `error.NotRsrc`, `error.Truncated` or
/// `error.Damaged` for bytes that are not a whole RSRC file, and with `error.TooLarge` when a size the file
/// gives passes what the library will allocate, or the file, a table or the pool 4 GiB. The document
/// belongs to the caller, who frees it with `deinit`. It allocates with `gpa` only within this call
/// and `deinit`.
pub fn parse(gpa: std.mem.Allocator, file: []const u8) ParseError!*Doc {
    return built(try container_parse.readImage(gpa, file, .none, 0));
}

test parse {
    const allocator = std.testing.allocator;
    const file = @embedFile("minimal.syntheticvi");
    const doc = try parse(allocator, file);
    defer doc.deinit();
    const section_rows = doc.rows(lw.Section);
    const summary = doc.rows(lw.Summary)[0];
    const name = doc.text(summary.name);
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
pub fn parsePng(gpa: std.mem.Allocator, file: []const u8) ParseError!*Doc {
    return built(try container_parse.readPng(gpa, file));
}

fn built(doc: *Doc) ParseError!*Doc {
    errdefer doc.deinit();
    try build_order.all(doc, {});
    return doc;
}

/// DRAFT: Frees the document and everything it holds, its inner documents included. Nothing may use the
/// document, or anything read from it, during or after the call.
pub fn deinit(doc: *Doc) void {
    const gpa = doc.gpa;
    for (doc.tables) |table| if (table) |t| gpa.free(t);
    doc.pool_bytes.deinit(gpa);
    for (doc.inners) |d| d.deinit();
    gpa.free(doc.inners);
    gpa.free(doc.stored_len);
    gpa.destroy(doc);
}

/// DRAFT: The document inside a section that holds a whole file, or null when the section holds none.
/// `doc` owns it: it stays valid until `doc` is freed, and is never freed by the caller.
pub fn inner(doc: *const Doc, section: lw.fields.Ref(lw.Section)) ?*Doc {
    return storage.innerOf(doc, @backingInt(section));
}

/// DRAFT: The rows of the table whose row struct is `R`, stored or derived. A catalog row is read with
/// `lw.catalog.rows`.
pub fn rows(doc: *const Doc, R: type) []const R {
    comptime if (R.meta.layer == .catalog) @compileError(@typeName(R) ++ " is a catalog row: read it with catalog.rows");
    return storage.held(doc, R);
}

test rows {
    const doc = try parse(std.testing.allocator, @embedFile("minimal.syntheticvi"));
    defer doc.deinit();
    const sections = doc.rows(lw.Section);
    const summaries = doc.rows(lw.Summary);
    try std.testing.expectEqual(2, sections.len);
    try std.testing.expectEqual(1, summaries.len);
}

/// DRAFT: The rows of table `t`, stored, derived or catalog, as bytes.
pub fn rowBytes(doc: *const Doc, t: Table) []align(row_align) const u8 {
    return erased.rowsOf(doc, t).asBytes(t);
}

/// DRAFT: The bytes every span of this document's rows points into.
pub fn pool(doc: *const Doc) []const u8 {
    return doc.pool_bytes.items;
}

/// DRAFT: The bytes of a span of this document's rows, as the pool holds them. A span of the catalog pool
/// is a compile error: it is read with `catalog.text`.
pub fn bytes(doc: *const Doc, span: anytype) []const u8 {
    comptime if (@hasDecl(@TypeOf(span), "span_pool") and @TypeOf(span).span_pool != .document) @compileError("Doc.bytes reads a span of a document's pool; a catalog span is read with catalog.text");
    return doc.pool()[span.at..][0..span.len];
}

/// DRAFT: A text of this document's rows in UTF-8.
pub fn text(doc: *const Doc, span: lw.fields.Span.Text) []const u8 {
    const all = doc.rows(lw.Utf8Text);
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
/// `field` is one whose rows are in non-decreasing order (`R.meta.sorted`).
pub fn rowsBy(doc: *const Doc, R: type, comptime field: std.meta.FieldEnum(R), value: @FieldType(R, @tagName(field))) []const R {
    comptime if (std.mem.findScalar(std.meta.FieldEnum(R), R.meta.sorted, field) == null) @compileError(@typeName(R) ++ "." ++ @tagName(field) ++ " is not sorted");
    const all = doc.rows(R);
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
pub fn find(doc: *const Doc, R: type, key: schema.KeyOf(R)) ?lw.fields.Ref(R) {
    const t: Table = comptime R.meta.table;
    return if (keys.find(t, erased.rowsOf(doc, t), declarations.packKey(R, key))) |r| .of(r) else null;
}

test find {
    const doc = try parse(std.testing.allocator, @embedFile("minimal.syntheticvi"));
    defer doc.deinit();
    const sections = doc.rows(lw.Section);
    const found = doc.find(lw.Section, .{ .tag = sections[1].tag, .id = sections[1].id }).?;
    try std.testing.expect(found.is(1));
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
    const doc = try parse(std.testing.allocator, file);
    defer doc.deinit();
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
