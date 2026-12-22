//! DRAFT: Reads RSRC files, such as LabVIEW VI files, into a `Doc`: immutable tables of fixed-size rows over
//! one byte pool. A `Doc` writes back the file its stored tables describe, and an edit makes a new
//! `Doc` from replaced stored tables. The `lw_` functions of `c.zig` offer the same to C.
//!
//! Each table (`Table`) lies in one layer (`Layer`):
//! - stored: what the file says; `Doc.emit` writes the file from these tables alone.
//! - derived: what the stored tables mean, built on first request, so `Doc.rows` of one can fail.
//! - catalog: what the reader knows without a file, read with `catalog`.
//!
//! The source, in reading order:
//! - `api.zig` and `api/`: the declarations of every table, row and enumeration.
//! - `c.zig`: the C interface, one entry per declaration of the C header, which is generated from it.
//! - `table.zig`: the vocabulary those declarations are written in.
//! - `doc.zig`: the document, and how it holds its tables and pool; `builder.zig`: the rows a parse
//!   fills, made into a document.
//! - `container/`: the file around the sections: parsing, emitting, PNG wrappers, compressed bodies.
//! - `section/`: reading section bodies into stored rows, and writing them back.
//! - `text/`: text encodings and their conversion to UTF-8.
//! - `derive/` and `derive/wire/`: the derived tables.
//! - `catalog/`: the rows of the catalog tables.
//! - `schema.zig`, `keys.zig`, `rules.zig` and `edit.zig`: field descriptions at run time, finding a
//!   row by its key, the rules of the format, and edits.
//!
//! The main path, as the doctest of `parse` runs it:
//!
//! ```zig
//! const doc = try lw.parse(bytes);
//! defer doc.release();
//! const sections = doc.rows(.section);
//! const summary = (try doc.rows(.summary))[0];
//! const name = try doc.text(summary.name);
//! const out = try doc.emit(allocator, .inflated);
//! defer allocator.free(out);
//! ```

const catalog_pool = @import("catalog/pool.zig");
const doc_file = @import("doc.zig");
const emit_file = @import("container/emit.zig");
const keys = @import("keys.zig");
const lazy = @import("derive/lazy.zig");
const parse_file = @import("container/parse.zig");
const schema = @import("schema.zig");
const std = @import("std");

/// DRAFT: The declarations of the C header: every row type, enumeration, flag set and row reference of the
/// tables, and what the declarations say of each table (`api.metaOf`). A row is an `extern struct`
/// laid out as the header's: a field that holds a row of a table is that table's `Ref` or, when it
/// can name no row, `Optional(Ref(t))`; a run is a `Run`; an enumeration a Zig `enum`, non-exhaustive
/// where the field may hold values it does not name; a set of flags a `packed struct` with a field per
/// named bit; a span says what its bytes are and which pool they lie in; an array of the header is a
/// struct of its named elements (`bounds.left`). A field whose meaning depends on another
/// (`api.metaOf(t).select`) holds the integer the header holds.
pub const api = @import("api.zig");
pub const Table = api.Table;
pub const Row = api.Row;
pub const Ref = api.Ref;
pub const Optional = api.Optional;
pub const Run = api.Run;
/// DRAFT: The parts of the key of table `t`, as `lw_find` matches them, part 1 first.
pub fn Key(comptime t: Table) type {
    return api.table.KeyOf(api, t);
}
pub const TextSpan = api.table.TextSpan;
pub const Utf8Span = api.table.Utf8Span;
pub const BytesSpan = api.table.BytesSpan;
pub const CatalogSpan = api.table.CatalogText;
pub const Status = api.Status;
pub const Layer = api.table.Layer;
pub const none = api.none;
pub const no_table = api.no_table;
pub const no_field = api.no_field;
pub const row_align = api.table.row_align;
/// DRAFT: Why `parse` fails, one error per failing `lw_status` of `lw_parse`.
pub const ParseError = parse_file.FileError;
/// DRAFT: Why building a derived table fails: `error.OutOfMemory`, `error.TooLarge` when a table or the pool would pass
/// 4 GiB, or `error.Damaged` when the stored tables do not describe a file. The C functions end the process here;
/// Zig returns the error.
pub const Error = lazy.Error;
/// DRAFT: Why `Doc.emit` fails.
pub const EmitError = emit_file.Error;
pub const EmitForm = api.EmitForm;

pub const Rows = doc_file.Rows;
pub const RowsOf = doc_file.RowsOf;

/// DRAFT: A parsed document. It is held by whoever `parse` or `open` gave it to, and by every `retain`;
/// each holder releases it once, and it is freed by the last `release`. Every slice that `rows`,
/// `rowBytes`, `pool`, `bytes` and `text` give stays valid until then.
pub const Doc = api.Doc;

/// DRAFT: Parses a file as `lw_parse` does. `error.TooLarge` when a size the file gives passes what the
/// library will allocate, or the file 4 GiB. The caller holds the document and releases it.
pub fn parse(bytes: []const u8) ParseError!*Doc {
    return parse_file.parseFile(bytes);
}

test parse {
    const allocator = std.testing.allocator;
    const bytes = @embedFile("minimal.syntheticvi");
    const doc = try parse(bytes);
    defer doc.release();
    const sections = doc.rows(.section);
    const summary = (try doc.rows(.summary))[0];
    const name = try doc.text(summary.name);
    const out = try doc.emit(allocator, .inflated);
    defer allocator.free(out);
    try std.testing.expectEqual(2, sections.len);
    try std.testing.expectEqualStrings("a name", name);
    try std.testing.expectEqualSlices(u8, bytes, out);
}

/// DRAFT: The rows of catalog table `t`, valid for the life of the process.
pub fn catalog(comptime t: Table) Rows(t) {
    comptime if (layerOf(t) != .catalog) @compileError(@tagName(t) ++ " is not a catalog table");
    return catalog_pool.erasedRows(t).asRows(t);
}

/// DRAFT: The bytes of the rows of catalog table `t`, as `lw_rows` gives them.
pub fn catalogRowBytes(t: Table) []align(row_align) const u8 {
    return catalog_pool.erasedRows(t).asBytes(t);
}

/// DRAFT: The catalog pool, which the spans of catalog rows point into; `lw_pool` with a null document.
pub fn catalogPool() []const u8 {
    return &catalog_pool.bytes;
}

/// DRAFT: A four-character code as the tables hold it, the first character in the high byte.
pub fn fourcc(comptime s: *const [4]u8) u32 {
    return @backingInt(api.Fourcc.of(s));
}

/// DRAFT: The four characters of a code the tables hold.
pub fn fourccText(v: u32) [4]u8 {
    var out: [4]u8 = undefined;
    std.mem.writeInt(u32, &out, v, .big);
    return out;
}

/// DRAFT: The bytes of a span of a catalog row, which are UTF-8.
pub fn catalogText(span: CatalogSpan) []const u8 {
    return catalogPool()[span.at..][0..span.len];
}

/// DRAFT: The row of catalog table `t` whose key is `key`, or null.
pub fn catalogFind(comptime t: Table, key: Key(t)) ?Row(t) {
    const r = keys.find(t, catalog_pool.erasedRows(t), api.table.packKey(api, t, key)) orelse return null;
    return catalog(t)[r];
}

/// DRAFT: The fields of table `t` as the declarations give them, built at compile time; static.
pub fn describe(t: Table) *const schema.TableInfo {
    return schema.describe(t);
}

/// DRAFT: The layer of table `t`.
pub fn layerOf(t: Table) Layer {
    return schema.describe(t).layer;
}

test {
    _ = Doc;
    _ = @import("text/encoding.zig");
    _ = @import("text/utf8.zig");
}
