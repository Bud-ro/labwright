const std = @import("std");
const row_types = @import("rows.zig");
const schema = @import("schema.zig");
const doc_file = @import("doc.zig");
const parse_file = @import("parse.zig");
const emit_file = @import("emit.zig");
const catalog_pool = @import("catalogue_pool.zig");
const lazy = @import("lazy.zig");
const OpenTable = api.table.Open(Table);

/// The declarations of the C header: every row type, enumeration, flag set and row reference of the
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
/// The parts of the key of table `t`, as `lw_find` matches them, part 1 first.
pub fn Key(comptime t: Table) type {
    return api.table.KeyOf(api, t);
}
pub const TextSpan = api.table.TextSpan;
pub const Utf8Span = api.table.Utf8Span;
pub const BytesSpan = api.table.BytesSpan;
pub const CatalogSpan = api.table.CatalogText;
pub const Status = api.Status;
pub const Layer = api.table.Layer;
/// How a field's bytes are read, as `describe` gives it.
pub const FieldType = row_types.FieldType;
/// One case of a field whose meaning depends on another.
pub const Case = extern struct { value: u32, mask: u32, type: FieldType, reserved: u8, refers: u16 };
/// One field of a table as `describe` gives it.
pub const Field = extern struct { name: [*:0]const u8, doc: [*:0]const u8, offset: u16, size: u16, type: FieldType, is_key: u8, refers: u16, values: ?[*:0]const u8, flags: FieldFlags, case_count: u16, selector: ?[*:0]const u8, cases: ?[*]const Case };
/// What else holds of a field.
pub const FieldFlags = packed struct(u16) { nullable: bool = false, open: bool = false, sorted: bool = false, role_unknown: bool = false, _: u12 = 0 };
/// One table as `describe` gives it.
pub const TableInfo = extern struct { table: [*:0]const u8, name: [*:0]const u8, doc: [*:0]const u8, fields: [*]const Field, field_count: u16, row_size: u16, layer: Layer, placed_fields: u8 };
pub const none = api.none;
pub const no_table = api.no_table;
pub const no_field = api.no_field;
pub const row_align = api.table.row_align;
/// Why `parse` fails, one error per failing `lw_status` of `lw_parse`.
pub const ParseError = parse_file.FileError;
/// Why building a derived table fails: `error.OutOfMemory`, `error.TooLarge` when a table or the pool would pass
/// 4 GiB, or `error.Damaged` when the stored tables do not describe a file. The C functions end the process here;
/// Zig returns the error.
pub const Error = lazy.Error;
/// Why `Doc.emit` fails.
pub const EmitError = emit_file.Error;
pub const EmitForm = api.EmitForm;

comptime {
    for (.{ .{ Case, row_types.Case }, .{ Field, row_types.Field }, .{ TableInfo, row_types.TableInfo } }) |pair| {
        if (@sizeOf(pair[0]) != @sizeOf(pair[1])) @compileError(@typeName(pair[0]) ++ " is not laid out as the library's own");
        for (@typeInfo(pair[1]).@"struct".field_names) |name| if (@offsetOf(pair[0], name) != @offsetOf(pair[1], name)) @compileError(@typeName(pair[0]) ++ "." ++ name ++ " is not where the library's own has it");
    }
    if (row_align != doc_file.row_align) @compileError("rows are not aligned as the document holds them");
    @setEvalBranchQuota(100_000);
    for (0..Table.count) |i| {
        const t: Table = @fromBackingInt(i);
        if (@sizeOf(Row(t)) != @sizeOf(row_types.Row(t))) @compileError(@tagName(t) ++ ": the declared row and the library's own differ in size");
    }
}

/// The rows of table `t`.
pub fn Rows(comptime t: Table) type {
    return []align(row_align) const Row(t);
}

/// What `Doc.rows` gives for `t`: the rows of a stored table, or of a derived one or an error.
pub fn RowsOf(comptime t: Table) type {
    return if (t.isStored()) Rows(t) else Error!Rows(t);
}

/// A parsed document. It is held by whoever `parse` or `open` gave it to, and by every `retain`;
/// each holder releases it once, and it is freed by the last `release`. Every slice that `rows`,
/// `rowBytes`, `pool`, `bytes` and `text` give stays valid until then.
pub const Doc = opaque {
    fn of(d: *const Doc) *doc_file.Doc {
        return @ptrCast(@alignCast(@constCast(d)));
    }

    fn from(d: *doc_file.Doc) *Doc {
        return @ptrCast(d);
    }

    /// Holds the document once more.
    pub fn retain(d: *const Doc) void {
        d.of().retain();
    }

    /// Lets go of one hold; the last frees the document.
    pub fn release(d: *const Doc) void {
        d.of().release();
    }

    /// The document inside a section that holds a whole file, or null when the section holds none.
    /// Unlike `lw_open`, it is held by the caller, as a document `parse` gives is, who releases it;
    /// it stays valid after the outer document is released.
    pub fn open(d: *const Doc, section: Ref(.section)) ?*Doc {
        const inner = d.of().openSection(@backingInt(section)) orelse return null;
        inner.retain();
        return from(inner);
    }

    /// The rows of a stored table, which cannot fail, or of a derived table, computed on first
    /// request; `error.OutOfMemory`, or `error.TooLarge` when a derived table or the pool would pass
    /// 4 GiB. A catalog table is read with `catalog`.
    pub fn rows(d: *const Doc, comptime t: Table) RowsOf(t) {
        if (comptime layerOf(t) == .catalog) @compileError(@tagName(t) ++ " is a catalog table: read it with catalog(." ++ @tagName(t) ++ ")");
        if (comptime t.isStored()) return cast(t, lazy.held(d.of(), t));
        return cast(t, try lazy.table(d.of(), t));
    }

    /// The bytes of the rows of table `t`, stored or derived, as `lw_rows` gives them. Fails as `rows` does.
    pub fn rowBytes(d: *const Doc, t: Table) Error![]align(row_align) const u8 {
        return bytesOf(t, try lazy.table(d.of(), t));
    }

    /// The bytes every span of this document's rows points into. Asking for a derived table may
    /// lengthen the pool; a slice given before stays valid, but a span of the new rows may lie past
    /// its end, so a later `pool` is needed for them.
    pub fn pool(d: *const Doc) []const u8 {
        return d.of().publishedPool();
    }

    /// The bytes of a span of this document's rows, as the pool holds them.
    pub fn bytes(d: *const Doc, span: anytype) []const u8 {
        comptime if (!@hasDecl(@TypeOf(span), "span_pool") or @TypeOf(span).span_pool != .document) @compileError("Doc.bytes reads a span of a document's pool; a CatalogSpan is read with catalogText");
        return d.pool()[span.at..][0..span.len];
    }

    /// A text of this document's rows in UTF-8. It fails as `rows(.utf8_text)` does, the first time
    /// that table is computed.
    pub fn text(d: *const Doc, span: TextSpan) Error![]const u8 {
        const all = try d.rows(.utf8_text);
        var lo: usize = 0;
        var hi: usize = all.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const s = all[mid].source;
            if (s.at < span.at or (s.at == span.at and s.len < span.len)) lo = mid + 1 else hi = mid;
        }
        if (lo < all.len and all[lo].source.at == span.at and all[lo].source.len == span.len) return d.bytes(all[lo].utf8);
        return d.bytes(span);
    }

    /// The rows of `t` whose `field` holds `value`, found by bisection: `field` is one whose rows are
    /// in non-decreasing order (`types.metaOf(t).sorted`). Fails as `rows` does.
    pub fn rowsBy(d: *const Doc, comptime t: Table, comptime field: []const u8, value: @FieldType(Row(t), field)) RowsOf(t) {
        comptime {
            for (api.metaOf(t).sorted) |name| {
                if (std.mem.eql(u8, name, field)) break;
            } else @compileError(@tagName(t) ++ "." ++ field ++ " is not sorted");
        }
        const all = if (comptime t.isStored()) d.rows(t) else try d.rows(t);
        const Order = struct {
            fn below(key: u64, r: Row(t)) std.math.Order {
                return std.math.order(key, sortKey(@field(r, field)));
            }
            fn above(key: u64, r: Row(t)) std.math.Order {
                return if (sortKey(@field(r, field)) <= key) .gt else .lt;
            }
        };
        const key = sortKey(value);
        const lo = std.sort.lowerBound(Row(t), all, key, Order.below);
        const hi = lo + std.sort.lowerBound(Row(t), all[lo..], key, Order.above);
        return all[lo..hi];
    }

    /// The row of `t` whose key is `key`, or null.
    pub fn find(d: *const Doc, comptime t: Table, key: Key(t)) Error!?Ref(t) {
        return if (try lazy.find(d.of(), t, api.table.packKey(api, t, key))) |r| .of(r) else null;
    }

    /// The file the stored tables describe, as `lw_emit` writes it. `error.TooLarge` when it would
    /// pass 4 GiB; `error.Damaged` when the stored tables do not describe a file, which no document
    /// that `parse` or an edit gives has. The bytes are allocated with `gpa` and belong to the
    /// caller, who frees them with `gpa.free`.
    pub fn emit(d: *const Doc, gpa: std.mem.Allocator, form: EmitForm) EmitError![]u8 {
        var p = try emit_file.plan(d.of(), form);
        defer p.deinit();
        const out = try gpa.alloc(u8, @intCast(p.total));
        errdefer gpa.free(out);
        try emit_file.write(&p, out);
        return out;
    }
};

/// Parses a file as `lw_parse` does. `error.TooLarge` when a size the file gives passes what the
/// library will allocate, or the file 4 GiB. The caller holds the document and releases it.
pub fn parse(bytes: []const u8) ParseError!*Doc {
    return Doc.from(try parse_file.parseFile(bytes));
}

/// The `lw_status` that `lw_parse` returns for `e`.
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

fn sortKey(v: anytype) u64 {
    return switch (@typeInfo(@TypeOf(v))) {
        .@"enum" => @backingInt(v),
        else => v,
    };
}

fn cast(comptime t: Table, r: lazy.Raw) Rows(t) {
    const p = r.ptr orelse return &.{};
    const many: [*]align(row_align) const Row(t) = @ptrCast(@alignCast(p));
    return many[0..r.count];
}

fn bytesOf(t: Table, r: lazy.Raw) []align(row_align) const u8 {
    const p = r.ptr orelse return &.{};
    const many: [*]align(row_align) const u8 = @ptrCast(@alignCast(p));
    return many[0 .. @as(usize, r.count) * row_types.rowSize(t)];
}

/// The rows of catalog table `t`, valid for the life of the process.
pub fn catalog(comptime t: Table) Rows(t) {
    comptime if (layerOf(t) != .catalog) @compileError(@tagName(t) ++ " is not a catalog table");
    return cast(t, lazy.catalogRows(t));
}

/// The bytes of the rows of catalog table `t`, as `lw_rows` gives them.
pub fn catalogRowBytes(t: Table) []align(row_align) const u8 {
    return bytesOf(t, lazy.catalogRows(t));
}

/// The catalog pool, which the spans of catalog rows point into; `lw_pool` with a null document.
pub fn catalogPool() []const u8 {
    return &catalog_pool.bytes;
}

/// A four-character code as the tables hold it, the first character in the high byte.
pub fn fourcc(comptime s: *const [4]u8) u32 {
    return row_types.fourcc(s);
}

/// The four characters of a code the tables hold.
pub fn fourccText(v: u32) [4]u8 {
    var out: [4]u8 = undefined;
    std.mem.writeInt(u32, &out, v, .big);
    return out;
}

/// The bytes of a span of a catalog row, which are UTF-8.
pub fn catalogText(span: CatalogSpan) []const u8 {
    return catalogPool()[span.at..][0..span.len];
}

/// The row of catalog table `t` whose key is `key`, or null.
pub fn catalogFind(comptime t: Table, key: Key(t)) ?Row(t) {
    const r = lazy.catalogFind(t, api.table.packKey(api, t, key)) orelse return null;
    return catalog(t)[r];
}

/// The fields of table `t` as the declarations give them, built at compile time; static.
pub fn describe(t: Table) *const TableInfo {
    return @ptrCast(schema.describe(t.id()).?);
}

/// The layer of table `t`.
pub fn layerOf(t: Table) Layer {
    return if (t.isStored()) .stored else if (lazy.isCatalog(t)) .catalog else .derived;
}

/// What the header says of each C function besides its prototype.
pub const c_functions: api.table.CFunctions(@This(), api) = .{
    .lw_parse = .{ .after = .reading, .roles = .{ .in, .{ .length_of = 0 }, .out }, .statuses = &.{ .not_rsrc, .no_file_inside, .truncated, .damaged, .too_large, .out_of_memory, .bad_argument } },
    .lw_rows = .{ .roles = .{ .in, .in, .optional_out } },
    .lw_pool = .{ .after = .build_groups, .roles = .{ .in, .optional_out } },
    .lw_find = .{ .roles = .{ .in, .in, .in } },
    .lw_open = .{ .roles = .{ .in, .in, .out }, .statuses = &.{.bad_argument} },
    .lw_retain = .{ .roles = .{.in} },
    .lw_release = .{ .roles = .{.in} },
    .lw_table_count = .{},
    .lw_row_size = .{ .roles = .{.in} },
    .lw_emit = .{ .after = .EmitForm, .roles = .{ .in, .in, .out, .{ .capacity_of = 2 }, .optional_out }, .statuses = &.{ .buffer_too_small, .bad_argument, .too_large, .damaged, .out_of_memory } },
    .lw_edit_begin = .{ .after = .Refusal, .roles = .{ .in, .out }, .statuses = &.{ .bad_argument, .out_of_memory } },
    .lw_edit_bytes = .{ .roles = .{ .in, .in, .{ .length_of = 1 }, .out }, .statuses = &.{ .bad_argument, .too_large, .out_of_memory } },
    .lw_edit_table = .{ .roles = .{ .in, .in, .in, .{ .length_of = 2 } }, .statuses = &.{ .invalid_edit, .bad_argument, .too_large, .out_of_memory } },
    .lw_edit_commit = .{ .roles = .{ .consumed, .out, .optional_out }, .statuses = &.{ .invalid_edit, .bad_argument, .too_large, .out_of_memory } },
    .lw_edit_abort = .{ .roles = .{.consumed} },
};

comptime {
    if (@import("root") == @This()) for (@typeInfo(@TypeOf(c_functions)).@"struct".field_names) |name| @export(&@field(@This(), name), .{ .name = name });
}

/// Parses a file: an RSRC image, or a PNG image that carries one. On success *doc is a new document,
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
pub fn lw_parse(bytes: ?[*]const u8, len: usize, doc: ?*?*api.Doc) callconv(.c) Status {
    const dst = doc orelse return .bad_argument;
    dst.* = null;
    const src: []const u8 = if (len == 0) &.{} else (bytes orelse return .bad_argument)[0..len];
    dst.* = parse_file.parseFile(src) catch |e| return status(e);
    return .ok;
}

/// The rows of one table, and their number in *count (`count` may be null). Cast the pointer to the
/// table's row type; it is aligned for that type. A table with no rows gives null and a count of 0, as
/// do a value that is not a table and a document table asked of a null document. A catalog table
/// gives the same rows whatever `doc` is, null included.
///
/// The first call for a derived table builds it together with the other tables of its group
/// (lw_build_groups), and first builds the groups it reads. Building one group may build others along
/// the way. Out of memory: see Contracts.
pub fn lw_rows(doc: ?*const api.Doc, table: OpenTable, count: ?*u32) callconv(.c) ?*const anyopaque {
    var r: lazy.Raw = .{ .ptr = null, .count = 0 };
    defer if (count) |c| {
        c.* = r.count;
    };
    const t = Table.of(@backingInt(table)) orelse return null;
    if (lazy.isCatalog(t)) {
        r = lazy.catalogRows(t);
    } else {
        r = lazy.table(doc orelse return null, t) catch |e| fatal(e, t);
    }
    return r.ptr;
}

/// The byte pool that the spans of the document's rows point into, and its length in *len (`len` may
/// be null). With a null document, the catalog pool, which the spans of catalog rows point into. An
/// empty pool is a null pointer and a length of 0.
///
/// Building a derived table may lengthen a document's pool, and the pool may then move to a new
/// address. A pointer returned earlier stays valid until the document is freed, and still holds the
/// bytes it held, but a span of a row built later may lie past its end. To read such a span, call
/// lw_pool again after lw_rows.
pub fn lw_pool(doc: ?*const api.Doc, len: ?*usize) callconv(.c) ?[*]const u8 {
    const pool: []const u8 = if (doc) |d| d.publishedPool() else &catalog_pool.bytes;
    if (len) |l| l.* = pool.len;
    return if (pool.len == 0) null else pool.ptr;
}

/// The first row of `table` whose key equals `key`, or LW_NONE. The key is made of the fields the
/// description lists as the table's key: part 1 in the lowest bits and each later part directly above
/// the one before, each as wide as its field; a span part is ((uint64_t)at << 32) | len. The tables
/// with a key are LW_T_SECTION (((uint64_t)tag << 32) | (uint32_t)id), LW_T_OBJECT (the oid),
/// LW_T_UTF8_TEXT (the source span) and the catalog tables except LW_T_PRIMITIVE_TERMINAL. A value that is not a table,
/// a table without a key and a document table asked of a null document also give LW_NONE. A catalog
/// table is searched whatever `doc` is. Out of memory: see Contracts.
pub fn lw_find(doc: ?*const api.Doc, table: OpenTable, key: u64) callconv(.c) u32 {
    const t = Table.of(@backingInt(table)) orelse return none;
    const found = if (lazy.isCatalog(t)) lazy.catalogFind(t, key) else lazy.find(doc orelse return none, t, key) catch |e| fatal(e, t);
    return found orelse none;
}

/// The document held in a section whose lw_section.body_table is LW_T_FILE, such as an Express VI
/// instance or a library member. `section` is a row of LW_T_SECTION. Returns LW_STATUS_BAD_ARGUMENT
/// for a null `doc` or `inner` and for any other section; *inner is then null.
///
/// The inner document belongs to the outer one and needs no release. It stays valid as long as the
/// outer document, or a document an edit made from it, is alive. Each call for one section gives the
/// same pointer. A caller that keeps the inner document longer calls lw_retain on it, and later
/// lw_release.
pub fn lw_open(doc: ?*const api.Doc, section: u32, inner: ?*?*api.Doc) callconv(.c) Status {
    const dst = inner orelse return .bad_argument;
    dst.* = null;
    const d = doc orelse return .bad_argument;
    dst.* = d.openSection(section) orelse return .bad_argument;
    return .ok;
}

/// Adds a reference to the document.
pub fn lw_retain(doc: ?*const api.Doc) callconv(.c) void {
    if (doc) |d| @constCast(d).retain();
}

/// Drops a reference to the document. The last reference dropped frees the document and every
/// pointer obtained from it.
pub fn lw_release(doc: ?*const api.Doc) callconv(.c) void {
    if (doc) |d| @constCast(d).release();
}

/// The number of tables: one more than the last value of lw_table. A binding compares it, and
/// lw_row_size, with the tables it was generated for, to refuse a library built from other
/// declarations.
pub fn lw_table_count() callconv(.c) u16 {
    return Table.count;
}

/// The size in bytes of a row of `table`, or 0 for a value that is not a table.
pub fn lw_row_size(table: OpenTable) callconv(.c) u16 {
    const t = Table.of(@backingInt(table)) orelse return 0;
    return @intCast(row_types.rowSize(t));
}

/// Writes the file that the document's stored tables describe into `out`, and its size into *len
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
pub fn lw_emit(doc: ?*const api.Doc, form: EmitForm, out: ?[*]u8, cap: usize, len: ?*usize) callconv(.c) Status {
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

/// Starts an edit that makes a new document from `base`. On success *edit is the edit, and it holds a
/// reference to `base`, so the caller may release `base` before the edit ends. Returns
/// LW_STATUS_BAD_ARGUMENT for a null `base` or `edit` and LW_STATUS_OUT_OF_MEMORY; *edit is then null.
///
/// An edit replaces whole stored tables. lw_edit_commit or lw_edit_abort ends it, and nothing may use
/// it after that. Every table that is not replaced is shared between `base` and the new document.
/// Replacing a table renumbers its rows: the caller replaces every other table whose rows refer into it
/// with rows that use the new numbers. A document from lw_open may be the base, but the new document
/// is a file of its own: the edit does not change the outer document.
pub fn lw_edit_begin(base: ?*const api.Doc, edit: ?*?*api.Edit) callconv(.c) Status {
    const dst = edit orelse return .bad_argument;
    dst.* = null;
    const d = base orelse return .bad_argument;
    dst.* = api.Edit.begin(@constCast(d)) catch return .out_of_memory;
    return .ok;
}

/// Adds `len` bytes to the pool of the new document, and sets *at to where they lie. The new pool
/// begins with the stored bytes of the base's pool, so spans of the base's stored rows stay valid in
/// the new document. Returns LW_STATUS_BAD_ARGUMENT for a null `edit` or `at`, or a null `bytes` with
/// `len` above 0; LW_STATUS_TOO_LARGE when the pool would pass 4 GiB; and LW_STATUS_OUT_OF_MEMORY.
/// After a failure, lw_edit_commit returns the same status.
pub fn lw_edit_bytes(edit: ?*api.Edit, bytes: ?[*]const u8, len: usize, at: ?*api.Span) callconv(.c) Status {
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

/// Replaces one stored table with `count` rows copied from `rows`. A later call for the same table
/// replaces the rows again. Returns LW_STATUS_INVALID_EDIT for a `table` that is not a stored table;
/// LW_STATUS_BAD_ARGUMENT for a null `edit`, or a null `rows` with `count` above 0;
/// LW_STATUS_TOO_LARGE when the rows would pass 4 GiB; and LW_STATUS_OUT_OF_MEMORY. A failed call
/// leaves the edit as it was. Write zero in every reserved field.
pub fn lw_edit_table(edit: ?*api.Edit, table: OpenTable, rows: ?*const anyopaque, count: u32) callconv(.c) Status {
    const e = edit orelse return .bad_argument;
    return e.table(@backingInt(table), rows, count);
}

/// Checks the new tables and makes the new document, then ends the edit whether it succeeds or not.
/// The check covers every row and span in range, every count consistent and every rule of the format
/// that the stored tables must satisfy. On success *doc is the new document, and the caller holds its
/// one reference; `base` is unchanged either way. Replacing LW_T_SECTION drops the base's rows of
/// LW_T_FAULT, which describe the base's sections.
///
/// Returns LW_STATUS_INVALID_EDIT when a rule is broken, and then writes the first broken rule to
/// *refusal (`refusal` may be null; it is written for no other status); LW_STATUS_BAD_ARGUMENT for a
/// null `edit` or `doc` (the edit, if given, is ended); the status of a failed lw_edit_bytes; and
/// LW_STATUS_OUT_OF_MEMORY. On failure *doc is null.
pub fn lw_edit_commit(edit: ?*api.Edit, doc: ?*?*api.Doc, refusal: ?*api.Refusal) callconv(.c) Status {
    if (doc) |dst| dst.* = null;
    const e = edit orelse return .bad_argument;
    const dst = doc orelse {
        e.abort();
        return .bad_argument;
    };
    return e.commit(dst, @ptrCast(refusal));
}

/// Ends the edit without making a document, and releases its reference to the base. Must not be called
/// after lw_edit_commit, which has already ended the edit.
pub fn lw_edit_abort(edit: ?*api.Edit) callconv(.c) void {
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

/// The library's implementation files, which its own tests, corpus laws and generators reach into.
pub const internal = struct {
    pub const catalogue_pool = @import("catalogue_pool.zig");
    pub const constants = @import("constants.zig");
    pub const derived = @import("derived.zig");
    pub const doc = @import("doc.zig");
    pub const draw = @import("draw.zig");
    pub const edit = @import("edit.zig");
    pub const emit = @import("emit.zig");
    pub const encoding = @import("encoding.zig");
    pub const envelope = @import("envelope.zig");
    pub const graph = @import("graph.zig");
    pub const heap = @import("heap.zig");
    pub const heap_catalogue = @import("heap_catalogue.zig");
    pub const links = @import("links.zig");
    pub const nodes = @import("nodes.zig");
    pub const parse = @import("parse.zig");
    pub const paths = @import("paths.zig");
    pub const png = @import("png.zig");
    pub const route = @import("route.zig");
    pub const rows = @import("rows.zig");
    pub const rules = @import("rules.zig");
    pub const schema = @import("schema.zig");
    pub const structures = @import("structures.zig");
    pub const texts = @import("texts.zig");
    pub const types = @import("types.zig");
    pub const utf8 = @import("utf8.zig");
    pub const wires = @import("wires.zig");
};

test {
    _ = internal.encoding;
    _ = internal.utf8;
}
