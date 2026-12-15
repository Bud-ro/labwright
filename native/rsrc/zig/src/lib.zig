const std = @import("std");
const c = @import("c");
const refs = @import("refs");
const row_types = @import("rows.zig");
const doc_file = @import("doc.zig");
const parse_file = @import("parse.zig");
const emit_file = @import("emit.zig");
const enums_file = @import("enums.zig");
const lazy = @import("lazy.zig");

/// Every row type, enumeration, flag set and row reference of the tables, generated from
/// `lw_describe` and `LW_T_ENUM_VALUE` into `src/generated/lw_types.zig` by `zig build gen`, which
/// `zig build test` checks is current. A row is an `extern struct` laid out as the header's; its
/// fields are named as `lw_describe` names them: `lw_object.bounds[4]` is `left`, `top`, `right`
/// and `bottom`, and `lw_wire.ends_first` with `ends_count` is `ends`, a `Run`. A field that holds
/// a row of a table is that table's row reference (`types.FrameRow`), an enumeration the field
/// holds is a Zig `enum` (non-exhaustive where the field may hold values it does not name), a set
/// of flags a `packed struct` with a field per named bit, and a span says which pool it points into.
/// A field whose meaning depends on another (`lw_field.selector`) is a plain integer, read as the
/// case of its selector that `lw_describe` lists says. `Row(t).Key` holds the parts of a table's
/// key, and a field that names a catalog row with its selector gives that row's key, as
/// `object.classKey()`.
pub const types = @import("lw_types");
/// Every table, `lw_table`.
pub const Table = types.Table;
/// The row type of table `t`.
pub const Row = types.Row;
/// The row reference of table `t`: a row number or `.none`. `r.at(rows)` is the row, `r` not
/// `.none`; `r.get(rows)` the row, or null when `r` is `.none` or past `rows`; `r.index()` the
/// number, or null for `.none`; `r.is(i)` whether it is row `i`; `Ref(t).of(i)` the reference to
/// row `i`.
pub const Ref = types.Ref;
/// The Zig type of an enumeration of the header, by the name `lw_field.values` gives it.
pub const Enum = types.Enum;
/// Rows `first` up to `first + count` of table `t`. `run.of(rows)` is those rows, `run.nth(k)` the
/// reference to the `k`th of them, `run.end()` the number of the row after them and `run.has(r)`
/// whether row `r` is one of them.
pub fn Run(comptime t: Table) type {
    return refs.Run(t, Row(t));
}
/// A text of a document in the code page of the file: `Doc.text` reads it in UTF-8, `Doc.bytes`
/// as the file holds it.
pub const TextSpan = refs.TextSpan;
/// Bytes of a document's pool, read with `Doc.bytes`.
pub const BytesSpan = refs.BytesSpan;
/// Bytes of the catalog pool, read with `catalogText`.
pub const CatalogSpan = refs.CatalogSpan;
/// The outcome of a C function, `lw_status`.
pub const Status = row_types.Status;
/// Where a table's rows come from, `lw_layer`.
pub const Layer = types.Layer;
/// How a field's bytes are read, `lw_field_type`.
pub const FieldType = types.FieldType;
/// One case of a field whose meaning depends on another, as `lw_case` lays it out.
pub const Case = extern struct { value: u32, mask: u32, type: FieldType, reserved: u8, refers: Table };
/// One field of a table, as `lw_field` lays it out.
pub const Field = extern struct { name: [*:0]const u8, doc: [*:0]const u8, offset: u16, size: u16, type: FieldType, is_key: u8, refers: Table, values: ?[*:0]const u8, flags: types.FieldFlags, case_count: u16, selector: ?[*:0]const u8, cases: ?[*]const Case };
/// One table, as `lw_table_info` lays it out.
pub const TableInfo = extern struct { table: [*:0]const u8, name: [*:0]const u8, doc: [*:0]const u8, fields: [*]const Field, field_count: u16, row_size: u16, layer: Layer, placed_fields: u8 };
/// `LW_NONE`: a row, or a u32, that has no value.
pub const none = row_types.none;
/// `LW_NO_TABLE`: a table, or a u16, that has no value.
pub const no_table = row_types.no_table;
/// `LW_NO_FIELD`: a field index that has no value.
pub const no_field = row_types.no_field;
/// The alignment every row pointer has at least.
pub const row_align = refs.row_align;

/// Why `parse` fails, one error per failing `lw_status` of `lw_parse`.
pub const ParseError = parse_file.FileError;
/// Why building a derived table fails: `error.OutOfMemory`, `error.TooLarge` when a table or the pool would pass
/// 4 GiB, or `error.Damaged` when the stored tables do not describe a file. The C functions end the process here;
/// Zig returns the error.
pub const Error = lazy.Error;
/// Why `Doc.emit` fails.
pub const EmitError = emit_file.Error;
/// How `Doc.emit` writes compressed sections, `lw_emit_form`.
pub const EmitForm = emit_file.Form;

comptime {
    for (.{ .{ Case, row_types.Case }, .{ Field, row_types.Field }, .{ TableInfo, row_types.TableInfo } }) |pair| {
        if (@sizeOf(pair[0]) != @sizeOf(pair[1])) @compileError(@typeName(pair[0]) ++ " is not laid out as the header's");
        for (@typeInfo(pair[1]).@"struct".field_names) |name| if (@offsetOf(pair[0], name) != @offsetOf(pair[1], name)) @compileError(@typeName(pair[0]) ++ "." ++ name ++ " is not where the header has it");
    }
    if (row_align != doc_file.row_align) @compileError("rows are not aligned as the document holds them");
    @setEvalBranchQuota(100_000);
    for (0..Table.count) |i| {
        sameLayout(Row(@fromBackingInt(i)));
        for (0..i) |j| if (Row(@fromBackingInt(i)) == Row(@fromBackingInt(j))) @compileError("two tables share the row type " ++ @typeName(Row(@fromBackingInt(i))));
    }
}

comptime {
    @setEvalBranchQuota(1_000_000);
    const declared = @import("api");
    for (declared.declare.tableMetas(declared)) |m| apiLayout(m.row, @field(c, Row(@field(Table, @tagName(m.table))).header_name));
}

fn apiLayout(comptime A: type, comptime H: type) void {
    if (@sizeOf(A) != @sizeOf(H)) @compileError(@typeName(A) ++ " is not the size of " ++ @typeName(H));
    for (@typeInfo(A).@"struct".field_names) |name| {
        const F = @FieldType(A, name);
        const run = @hasField(H, name ++ "_first");
        const h = if (run) name ++ "_first" else name;
        if (!@hasField(H, h) or @offsetOf(H, h) != @offsetOf(A, name)) @compileError(@typeName(A) ++ "." ++ name ++ " is not where " ++ @typeName(H) ++ " holds it");
        const size = if (run) @sizeOf(@FieldType(H, h)) + @sizeOf(@FieldType(H, name ++ "_count")) else @sizeOf(@FieldType(H, h));
        if (size != @sizeOf(F)) @compileError(@typeName(A) ++ "." ++ name ++ " is not the size " ++ @typeName(H) ++ " gives it");
    }
}

fn sameLayout(comptime R: type) void {
    const H = @field(c, R.header_name);
    const header = @typeInfo(H).@"struct".field_names;
    if (@sizeOf(R) != @sizeOf(H)) @compileError(@typeName(R) ++ " is not the size of " ++ R.header_name);
    for (@typeInfo(R).@"struct".field_names) |name| {
        const at = @offsetOf(R, name);
        const size = @sizeOf(@FieldType(R, name));
        const h = for (header) |h| {
            if (@offsetOf(H, h) <= at and at < @offsetOf(H, h) + @sizeOf(@FieldType(H, h))) break h;
        } else @compileError(@typeName(R) ++ "." ++ name ++ " lies outside " ++ R.header_name);
        const h_at = @offsetOf(H, h);
        const T = @FieldType(H, h);
        const element = @typeInfo(T) == .array and @sizeOf(@typeInfo(T).array.child) == size and (at - h_at) % size == 0;
        var end = at;
        for (header) |n| {
            if (@offsetOf(H, n) == end and end < at + size) end += @sizeOf(@FieldType(H, n));
        }
        const joined = h_at == at and end == at + size;
        if (!element and !joined) @compileError(@typeName(R) ++ "." ++ name ++ " is not where " ++ R.header_name ++ " holds it");
    }
}

/// The rows of table `t`.
pub fn Rows(comptime t: Table) type {
    return refs.Rows(Row(t));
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

    /// The bytes of a `TextSpan` or a `BytesSpan` of this document's rows, as the pool holds them.
    pub fn bytes(d: *const Doc, span: anytype) []const u8 {
        comptime if (@TypeOf(span) != TextSpan and @TypeOf(span) != BytesSpan) @compileError("Doc.bytes reads a TextSpan or a BytesSpan; a CatalogSpan is read with catalogText");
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
    /// in non-decreasing order (`LW_FIELD_FLAG_SORTED`, `Row(t).sorted`). Fails as `rows` does.
    pub fn rowsBy(d: *const Doc, comptime t: Table, comptime field: []const u8, value: @FieldType(Row(t), field)) RowsOf(t) {
        comptime {
            for (Row(t).sorted) |name| {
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

    /// The row of `t` whose key is `key`, or `.none`.
    pub fn find(d: *const Doc, comptime t: Table, key: Row(t).Key) Error!Ref(t) {
        return if (try lazy.find(d.of(), t, key.packed64())) |r| .of(r) else .none;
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

/// The rows of catalog table `t`, valid for the life of the process. Fails only when building `.enum_value` runs
/// out of memory, where the C functions end the process.
pub fn catalog(comptime t: Table) error{OutOfMemory}!Rows(t) {
    comptime if (layerOf(t) != .catalog) @compileError(@tagName(t) ++ " is not a catalog table");
    return cast(t, try lazy.catalogRows(t));
}

/// The bytes of the rows of catalog table `t`, as `lw_rows` gives them.
pub fn catalogRowBytes(t: Table) error{OutOfMemory}![]align(row_align) const u8 {
    return bytesOf(t, try lazy.catalogRows(t));
}

/// The catalog pool, which the spans of catalog rows point into; `lw_pool` with a null document.
pub fn catalogPool() error{OutOfMemory}![]const u8 {
    return enums_file.catalogBytes();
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
pub fn catalogText(span: CatalogSpan) error{OutOfMemory}![]const u8 {
    return (try catalogPool())[span.at..][0..span.len];
}

/// The row of catalog table `t` whose key is `key`, or null.
pub fn catalogFind(comptime t: Table, key: Row(t).Key) error{OutOfMemory}!?Row(t) {
    const r = try lazy.catalogFind(t, key.packed64()) orelse return null;
    return (try catalog(t))[r];
}

/// The description of table `t`, as `lw_describe` gives it; static.
pub fn describe(t: Table) *const TableInfo {
    return @ptrCast(row_types.lw_describe(t.id()).?);
}

/// The layer of table `t`.
pub fn layerOf(t: Table) Layer {
    return if (t.isStored()) .stored else if (lazy.isCatalog(t)) .catalog else .derived;
}
