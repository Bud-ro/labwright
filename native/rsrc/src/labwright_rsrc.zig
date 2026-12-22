//! DRAFT: Reads RSRC files, such as LabVIEW VI files, into a `Doc`: immutable tables of fixed-size rows over
//! one byte pool. A `Doc` writes back the file its stored tables describe, and an edit makes a new
//! `Doc` from replaced stored tables. The `lw_` functions offer the same to C.
//!
//! Each table (`Table`) lies in one layer (`Layer`):
//! - stored: what the file says; `Doc.emit` writes the file from these tables alone.
//! - derived: what the stored tables mean, built on first request, so `Doc.rows` of one can fail.
//! - catalog: what the reader knows without a file, read with `catalog`.
//!
//! The source, in reading order:
//! - `api.zig` and `api/`: the declarations of every table, row and enumeration; the C header is
//!   generated from them.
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
const OpenTable = api.table.Open(Table);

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

/// DRAFT: The `lw_status` that `lw_parse` returns for `e`.
pub fn status(e: ParseError) Status {
    return switch (e) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
        error.NotRsrc => .not_rsrc,
        error.NoFileInside => .no_file_inside,
        error.Truncated => .truncated,
        error.Damaged => .damaged,
    };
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

/// DRAFT: What the header says of each C function besides its prototype.
pub const c_functions: api.table.CFunctions(@This(), api) = .{
    .lw_parse = .{ .roles = .{ .in, .{ .length_of = 0 }, .out }, .statuses = &.{ .not_rsrc, .no_file_inside, .truncated, .damaged, .too_large, .out_of_memory, .bad_argument } },
    .lw_rows = .{ .roles = .{ .in, .in, .optional_out } },
    .lw_pool = .{ .roles = .{ .in, .optional_out } },
    .lw_find = .{ .roles = .{ .in, .in, .in } },
    .lw_open = .{ .roles = .{ .in, .in, .out }, .statuses = &.{.bad_argument} },
    .lw_retain = .{ .roles = .{.in} },
    .lw_release = .{ .roles = .{.in} },
    .lw_table_count = .{},
    .lw_row_size = .{ .roles = .{.in} },
    .lw_emit = .{ .roles = .{ .in, .in, .out, .{ .capacity_of = 2 }, .optional_out }, .statuses = &.{ .buffer_too_small, .bad_argument, .too_large, .damaged, .out_of_memory } },
    .lw_edit_begin = .{ .roles = .{ .in, .out }, .statuses = &.{ .bad_argument, .out_of_memory } },
    .lw_edit_bytes = .{ .roles = .{ .in, .in, .{ .length_of = 1 }, .out }, .statuses = &.{ .bad_argument, .too_large, .out_of_memory } },
    .lw_edit_table = .{ .roles = .{ .in, .in, .in, .{ .length_of = 2 } }, .statuses = &.{ .invalid_edit, .bad_argument, .too_large, .out_of_memory } },
    .lw_edit_commit = .{ .roles = .{ .consumed, .out, .optional_out }, .statuses = &.{ .invalid_edit, .bad_argument, .too_large, .out_of_memory } },
    .lw_edit_abort = .{ .roles = .{.consumed} },
};

/// DRAFT: Parses a file: an RSRC image, or a PNG image that carries one. On success *doc is a new document,
/// and the caller holds its one reference. The document keeps no reference to `bytes`. A null `bytes`
/// with `len` 0 is LW_STATUS_NOT_RSRC.
///
/// Returns LW_STATUS_NOT_RSRC, LW_STATUS_NO_FILE_INSIDE, LW_STATUS_TRUNCATED or LW_STATUS_DAMAGED for
/// bytes that are not a whole RSRC file; LW_STATUS_TOO_LARGE when the RSRC image passes 4 GiB, its
/// sections inflate to more than 256 MiB in all, or its pool would pass 4 GiB;
/// LW_STATUS_OUT_OF_MEMORY; and LW_STATUS_BAD_ARGUMENT for a null `doc`, or a null `bytes` with `len`
/// above 0. On failure *doc is null.
///
/// Bytes after the end of the RSRC image are kept as a deviation (LW_RULE_TRAILING_BYTES). A section
/// the reader cannot read does not fail the parse: its head row is in LW_T_OPAQUE. LW_T_FAULT holds a
/// row for that section when a reading was tried and failed. It holds none when the reader has no
/// reading for the section tag, or when a section of a tag that holds files holds no RSRC image.
pub export fn lw_parse(bytes: ?[*]const u8, len: usize, doc: ?*?*Doc) callconv(.c) Status {
    const dst = doc orelse return .bad_argument;
    dst.* = null;
    const src: []const u8 = if (len == 0) &.{} else (bytes orelse return .bad_argument)[0..len];
    dst.* = parse_file.parseFile(src) catch |e| return status(e);
    return .ok;
}

/// DRAFT: The rows of one table, and their number in *count (`count` may be null). Cast the pointer to the
/// table's row type; it is aligned for that type. A table with no rows gives null and a count of 0, as
/// do a value that is not a table and a document table asked of a null document. A catalog table
/// gives the same rows whatever `doc` is, null included.
///
/// The first call for a derived table builds it together with the other tables of its group
/// (lw_build_groups), and first builds the groups it reads. Building one group may build others along
/// the way. Out of memory: see Contracts.
pub export fn lw_rows(doc: ?*const Doc, table: OpenTable, count: ?*u32) callconv(.c) ?*const anyopaque {
    var r: schema.ErasedRows = .{ .ptr = null, .count = 0 };
    defer if (count) |c| {
        c.* = r.count;
    };
    const t = Table.of(@backingInt(table)) orelse return null;
    if (layerOf(t) == .catalog) {
        r = catalog_pool.erasedRows(t);
    } else {
        r = lazy.table(doc orelse return null, t) catch |e| fatal(e, t);
    }
    return r.ptr;
}

/// DRAFT: The byte pool that the spans of the document's rows point into, and its length in *len (`len` may
/// be null). With a null document, the catalog pool, which the spans of catalog rows point into. An
/// empty pool is a null pointer and a length of 0.
///
/// Building a derived table may lengthen a document's pool, and the pool may then move to a new
/// address. A pointer returned earlier stays valid until the document is freed, and still holds the
/// bytes it held, but a span of a row built later may lie past its end. To read such a span, call
/// lw_pool again after lw_rows.
pub export fn lw_pool(doc: ?*const Doc, len: ?*usize) callconv(.c) ?[*]const u8 {
    const pool: []const u8 = if (doc) |d| d.pool() else &catalog_pool.bytes;
    if (len) |l| l.* = pool.len;
    return if (pool.len == 0) null else pool.ptr;
}

/// DRAFT: The first row of `table` whose key equals `key`, or LW_NONE. The key is made of the fields the
/// description lists as the table's key: part 1 in the lowest bits and each later part directly above
/// the one before, each as wide as its field; a span part is ((uint64_t)at << 32) | len. The tables
/// with a key are LW_T_SECTION (((uint64_t)tag << 32) | (uint32_t)id), LW_T_OBJECT (the oid),
/// LW_T_UTF8_TEXT (the source span) and the catalog tables except LW_T_PRIMITIVE_TERMINAL. A value that is not a table,
/// a table without a key and a document table asked of a null document also give LW_NONE. A catalog
/// table is searched whatever `doc` is. Out of memory: see Contracts.
pub export fn lw_find(doc: ?*const Doc, table: OpenTable, key: u64) callconv(.c) u32 {
    const t = Table.of(@backingInt(table)) orelse return none;
    const rows = if (layerOf(t) == .catalog) catalog_pool.erasedRows(t) else lazy.table(doc orelse return none, t) catch |e| fatal(e, t);
    return keys.find(t, rows, key) orelse none;
}

/// DRAFT: The document held in a section whose lw_section.body_table is LW_T_FILE, such as an Express VI
/// instance or a library member. `section` is a row of LW_T_SECTION. Returns LW_STATUS_BAD_ARGUMENT
/// for a null `doc` or `inner` and for any other section; *inner is then null.
///
/// The inner document belongs to the outer one and needs no release. It stays valid as long as the
/// outer document, or a document an edit made from it, is alive. Each call for one section gives the
/// same pointer. A caller that keeps the inner document longer calls lw_retain on it, and later
/// lw_release.
pub export fn lw_open(doc: ?*const Doc, section: u32, inner: ?*?*Doc) callconv(.c) Status {
    const dst = inner orelse return .bad_argument;
    dst.* = null;
    const d = doc orelse return .bad_argument;
    dst.* = d.innerOf(section) orelse return .bad_argument;
    return .ok;
}

/// DRAFT: Adds a reference to the document.
pub export fn lw_retain(doc: ?*const Doc) callconv(.c) void {
    if (doc) |d| d.retain();
}

/// DRAFT: Drops a reference to the document. The last reference dropped frees the document and every
/// pointer obtained from it.
pub export fn lw_release(doc: ?*const Doc) callconv(.c) void {
    if (doc) |d| d.release();
}

/// DRAFT: The number of tables: one more than the last value of lw_table. A binding compares it, and
/// lw_row_size, with the tables it was generated for, to refuse a library built from other
/// declarations.
pub export fn lw_table_count() callconv(.c) u16 {
    return Table.count;
}

/// DRAFT: The size in bytes of a row of `table`, or 0 for a value that is not a table.
pub export fn lw_row_size(table: OpenTable) callconv(.c) u16 {
    const t = Table.of(@backingInt(table)) orelse return 0;
    return @intCast(schema.rowSize(t));
}

/// DRAFT: Writes the file that the document's stored tables describe into `out`, and its size into *len
/// (`len` may be null). For a document from lw_open, writes the inner file. A PNG wrapper is not
/// written: lw_emit writes the RSRC image alone.
///
/// When `cap` is less than the size, writes nothing to `out`, sets *len and returns
/// LW_STATUS_BUFFER_TOO_SMALL, so a first call with `cap` 0 gives the size. Returns
/// LW_STATUS_BAD_ARGUMENT for a null `doc`, for a `form` that is not a value of lw_emit_form, and for a
/// null `out` when `cap` suffices (*len is then set); LW_STATUS_TOO_LARGE when the file would pass
/// 4 GiB; LW_STATUS_DAMAGED as that status says; and LW_STATUS_OUT_OF_MEMORY.
///
/// Round trip. Take any RSRC image x that lw_parse accepts. Its LW_EMIT_FORM_INFLATED emission is x
/// with each compressed section's stored bytes replaced by the body they inflate to. A section that
/// holds a file holds that file's own LW_EMIT_FORM_INFLATED emission, at every depth. So when no
/// section at any depth is compressed, the emission is x itself. The LW_EMIT_FORM_STORED emission need
/// not equal x, but it parses to a document whose LW_EMIT_FORM_INFLATED emission is the same.
pub export fn lw_emit(doc: ?*const Doc, form: EmitForm, out: ?[*]u8, cap: usize, len: ?*usize) callconv(.c) Status {
    const d = doc orelse return .bad_argument;
    const f = for (std.enums.values(EmitForm)) |v| {
        if (v == form) break v;
    } else return .bad_argument;
    var p = emit_file.plan(d, f) catch |e| return status(e);
    defer p.deinit();
    const total: usize = @intCast(p.total);
    if (len) |l| l.* = total;
    if (cap < total) return .buffer_too_small;
    const dst = out orelse return .bad_argument;
    emit_file.write(&p, dst[0..total]) catch |e| return status(e);
    return .ok;
}

/// DRAFT: Starts an edit that makes a new document from `base`. On success *edit is the edit, and it holds a
/// reference to `base`, so the caller may release `base` before the edit ends. Returns
/// LW_STATUS_BAD_ARGUMENT for a null `base` or `edit` and LW_STATUS_OUT_OF_MEMORY; *edit is then null.
///
/// An edit replaces whole stored tables. lw_edit_commit or lw_edit_abort ends it, and nothing may use
/// it after that. Every table that is not replaced is shared between `base` and the new document.
/// Replacing a table renumbers its rows: the caller replaces every other table whose rows refer into it
/// with rows that use the new numbers. A document from lw_open may be the base, but the new document
/// is a file of its own: the edit does not change the outer document.
pub export fn lw_edit_begin(base: ?*const Doc, edit: ?*?*api.Edit) callconv(.c) Status {
    const dst = edit orelse return .bad_argument;
    dst.* = null;
    const d = base orelse return .bad_argument;
    dst.* = api.Edit.begin(d) catch return .out_of_memory;
    return .ok;
}

/// DRAFT: Adds `len` bytes to the pool of the new document, and sets *at to where they lie. The new pool
/// begins with the stored bytes of the base's pool, so spans of the base's stored rows stay valid in
/// the new document. Returns LW_STATUS_BAD_ARGUMENT for a null `edit` or `at`, or a null `bytes` with
/// `len` above 0; LW_STATUS_TOO_LARGE when the pool would pass 4 GiB; and LW_STATUS_OUT_OF_MEMORY.
/// After a failure, lw_edit_commit returns the same status.
pub export fn lw_edit_bytes(edit: ?*api.Edit, bytes: ?[*]const u8, len: usize, at: ?*api.Span) callconv(.c) Status {
    const e = edit orelse return .bad_argument;
    const dst = at orelse return .bad_argument;
    const src: []const u8 = if (len == 0) &.{} else (bytes orelse return .bad_argument)[0..len];
    const added = e.bytes(src) catch |err| return switch (err) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
    };
    dst.* = .{ .at = added.at, .len = added.len };
    return .ok;
}

/// DRAFT: Replaces one stored table with `count` rows copied from `rows`. A later call for the same table
/// replaces the rows again. Returns LW_STATUS_INVALID_EDIT for a `table` that is not a stored table;
/// LW_STATUS_BAD_ARGUMENT for a null `edit`, or a null `rows` with `count` above 0;
/// LW_STATUS_TOO_LARGE when the rows would pass 4 GiB; and LW_STATUS_OUT_OF_MEMORY. A failed call
/// leaves the edit as it was. Write zero in every reserved field.
pub export fn lw_edit_table(edit: ?*api.Edit, table: OpenTable, rows: ?*const anyopaque, count: u32) callconv(.c) Status {
    const e = edit orelse return .bad_argument;
    return e.table(@backingInt(table), rows, count);
}

/// DRAFT: Checks the new tables and makes the new document, then ends the edit whether it succeeds or not.
/// The check covers every row and span in range, every count consistent and every rule of the format
/// that the stored tables must satisfy. On success *doc is the new document, and the caller holds its
/// one reference; `base` is unchanged either way. Replacing LW_T_SECTION drops the base's rows of
/// LW_T_FAULT, which describe the base's sections.
///
/// Returns LW_STATUS_INVALID_EDIT when a rule is broken, and then writes the first broken rule to
/// *refusal (`refusal` may be null; it is written for no other status); LW_STATUS_BAD_ARGUMENT for a
/// null `edit` or `doc` (the edit, if given, is ended); the status of a failed lw_edit_bytes; and
/// LW_STATUS_OUT_OF_MEMORY. On failure *doc is null.
pub export fn lw_edit_commit(edit: ?*api.Edit, doc: ?*?*Doc, refusal: ?*api.Refusal) callconv(.c) Status {
    if (doc) |dst| dst.* = null;
    const e = edit orelse return .bad_argument;
    const dst = doc orelse {
        e.abort();
        return .bad_argument;
    };
    return e.commit(dst, refusal);
}

/// DRAFT: Ends the edit without making a document, and releases its reference to the base. Must not be called
/// after lw_edit_commit, which has already ended the edit.
pub export fn lw_edit_abort(edit: ?*api.Edit) callconv(.c) void {
    if (edit) |e| e.abort();
}

fn fatal(e: lazy.Error, t: ?Table) noreturn {
    const what = switch (e) {
        error.OutOfMemory => "out of memory",
        error.TooLarge => "a table or pool past 4 GiB",
        error.Damaged => "stored tables that do not describe a file",
    };
    std.debug.panic("labwright_rsrc: {s} while computing {s}", .{ what, if (t) |x| @tagName(x) else "the catalog pool" });
}

/// DRAFT: The library's implementation files, by folder, which its own tests, corpus laws and generators reach into.
pub const internal = struct {
    pub const builder = @import("builder.zig");
    pub const doc = @import("doc.zig");
    pub const edit = @import("edit.zig");
    pub const keys = @import("keys.zig");
    pub const rules = @import("rules.zig");
    pub const schema = @import("schema.zig");
    /// DRAFT: The file envelope: the RSRC image, the PNG that may carry it, its compressed sections, and writing it back.
    pub const container = struct {
        pub const emit = @import("container/emit.zig");
        pub const extents = @import("container/extents.zig");
        pub const parse = @import("container/parse.zig");
        pub const png = @import("container/png.zig");
        pub const zlib = @import("container/zlib.zig");
    };
    /// DRAFT: The bodies of sections: how each is read into stored rows and written back.
    pub const section = struct {
        pub const adopt = @import("section/adopt.zig");
        pub const data_space = @import("section/data_space.zig");
        pub const declared = @import("section/declared.zig");
        pub const heap = @import("section/heap.zig");
        pub const icon_edit = @import("section/icon_edit.zig");
        pub const links = @import("section/links.zig");
        pub const maps = @import("section/maps.zig");
        pub const types = @import("section/types.zig");
        pub const variant = @import("section/variant.zig");
    };
    /// DRAFT: The catalog tables, which hold what is known of the format with no document, and their pool.
    pub const catalog = struct {
        pub const classes = @import("catalog/classes.zig");
        pub const codes = @import("catalog/codes.zig");
        pub const pool = @import("catalog/pool.zig");
        pub const primitives = @import("catalog/primitives.zig");
    };
    /// DRAFT: The encodings of a file's texts and their decoding into UTF-8.
    pub const text = struct {
        pub const code_pages = @import("text/code_pages.zig");
        pub const encoding = @import("text/encoding.zig");
        pub const utf8 = @import("text/utf8.zig");
    };
    /// DRAFT: The derived tables, each computed from the stored tables on first request.
    pub const derive = struct {
        pub const attach = @import("derive/attach.zig");
        pub const constants = @import("derive/constants.zig");
        pub const controls = @import("derive/controls.zig");
        pub const coverage = @import("derive/coverage.zig");
        pub const diagram = @import("derive/diagram.zig");
        pub const draw = @import("derive/draw.zig");
        pub const graph = @import("derive/graph.zig");
        pub const lazy = @import("derive/lazy.zig");
        pub const nodes = @import("derive/nodes.zig");
        pub const objects = @import("derive/objects.zig");
        pub const paths = @import("derive/paths.zig");
        pub const structures = @import("derive/structures.zig");
        pub const summary = @import("derive/summary.zig");
        pub const texts = @import("derive/texts.zig");
        pub const type_view = @import("derive/type_view.zig");
        pub const utf8_text = @import("derive/utf8_text.zig");
        /// DRAFT: The wires of a diagram: their ends, routes, data and nets.
        pub const wire = struct {
            pub const carrier = @import("derive/wire/carrier.zig");
            pub const meet = @import("derive/wire/meet.zig");
            pub const nets = @import("derive/wire/nets.zig");
            pub const place = @import("derive/wire/place.zig");
            pub const route = @import("derive/wire/route.zig");
            pub const wires = @import("derive/wire/wires.zig");
        };
    };
};

test {
    _ = Doc;
    _ = internal.text.encoding;
    _ = internal.text.utf8;
}
