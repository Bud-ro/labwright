//! DRAFT: A parsed or edited file: the rows of its stored and derived tables, and the pool their spans
//! point into. Its tables are all built before `parse`, `parsePng` or `Edit.commit` gives it, and it
//! does not change after: any number of threads may read it at once. It belongs to whoever was given it,
//! who frees it with `deinit` once nothing uses it. Every table, every slice that `rowBytes`, `pool`,
//! `bytes` and `text` give, and every document `inner` gives, stays valid until then.

const Doc = @This();

const build_order = @import("derive/build_order.zig");
const container_emit = @import("container/emit.zig");
const container_parse = @import("container/parse.zig");
const declarations = @import("declarations.zig");
const lw = @import("labwright_rsrc.zig");
const std = @import("std");
const Table = lw.Table;

/// DRAFT: The allocator of everything the document holds.
gpa: std.mem.Allocator,
/// DRAFT: The stored tables.
stored: lw.Stored = .{},
/// DRAFT: The derived tables. While they are being built, a table not built yet is empty.
derived: lw.Derived = .{},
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
    const section_rows = doc.stored.sections;
    const summary = doc.derived.summary[0];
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
    inline for (@typeInfo(lw.Stored).@"struct".field_names) |name| gpa.free(@field(doc.stored, name));
    inline for (@typeInfo(lw.Derived).@"struct".field_names) |name| gpa.free(@field(doc.derived, name));
    doc.pool_bytes.deinit(gpa);
    for (doc.inners) |d| d.deinit();
    gpa.free(doc.inners);
    gpa.free(doc.stored_len);
    gpa.destroy(doc);
}

/// DRAFT: The document inside a section that holds a whole file, or null when the section holds none.
/// `doc` owns it: it stays valid until `doc` is freed, and is never freed by the caller.
pub fn inner(doc: *const Doc, section: lw.fields.Ref(lw.Section)) ?*Doc {
    const s = section.get(doc.stored.sections) orelse return null;
    if (s.body_table != .file) return null;
    return if (s.body.index() < doc.inners.len) doc.inners[s.body.index()] else null;
}

/// DRAFT: The rows of table `t`, stored or derived.
pub fn rows(doc: *const Doc, comptime t: Table) []const declarations.of(t).row {
    const e = comptime declarations.of(t);
    return if (e.stored) @field(doc.stored, e.field) else @field(doc.derived, e.field);
}

/// DRAFT: The rows of table `t`, stored or derived, as bytes.
pub fn rowBytes(doc: *const Doc, t: Table) []const u8 {
    return switch (t) {
        inline else => |known| std.mem.sliceAsBytes(doc.rows(known)),
    };
}

/// DRAFT: The bytes every span of this document's rows points into.
pub fn pool(doc: *const Doc) []const u8 {
    return doc.pool_bytes.items;
}

/// DRAFT: The bytes of the pool that the spans of the stored rows point into, without the texts that
/// building the derived tables adds after them.
pub fn storedPool(doc: *const Doc) []const u8 {
    return doc.pool_bytes.items[0..doc.stored_pool_len];
}

/// DRAFT: The bytes of a span of this document's rows, as the pool holds them.
pub fn bytes(doc: *const Doc, span: anytype) []const u8 {
    return doc.pool()[span.at..][0..span.len];
}

/// DRAFT: A text of this document's rows in UTF-8.
pub fn text(doc: *const Doc, span: lw.fields.Span(.text)) []const u8 {
    const all = doc.derived.utf8_texts;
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
