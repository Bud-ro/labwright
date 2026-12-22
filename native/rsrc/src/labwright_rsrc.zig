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
//! - this file: the vocabulary those declarations are written in; `schema.zig`: how a table is
//!   declared, and what the declarations say of it at compile time and at run time.
//! - `doc.zig`: the document, and how it holds its tables and pool; `builder.zig`: the rows a parse
//!   fills, made into a document.
//! - `container/`: the file around the sections: parsing, emitting, PNG wrappers, compressed bodies.
//! - `section/`: reading section bodies into stored rows, and writing them back.
//! - `text/`: text encodings and their conversion to UTF-8.
//! - `derive/` and `derive/wire/`: the derived tables.
//! - `catalog/`: the rows of the catalog tables.
//! - `keys.zig`, `rules.zig` and `edit.zig`: finding a row by its key, the rules of the format, and
//!   edits.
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
const keys = @import("keys.zig");
const parse_file = @import("container/parse.zig");
const std = @import("std");

/// DRAFT: The declarations of the C header: every row type, enumeration, flag set and row reference of the
/// tables, and what the declarations say of each table (`schema.of`). A row is an `extern struct`
/// laid out as the header's: a field that holds a row of a table is that table's `Ref` or, when it
/// can name no row, `Optional(Ref(t))`; a run is a `Run`; an enumeration a Zig `enum`, non-exhaustive
/// where the field may hold values it does not name; a set of flags a `packed struct` with a field per
/// named bit; a span says what its bytes are and which pool they lie in; an array of the header is a
/// struct of its named elements (`bounds.left`). A field whose meaning depends on another
/// (`schema.of(t).select`) holds the integer the header holds.
pub const api = @import("api.zig");
/// DRAFT: How a table is declared, and what the declarations say of each table: at compile time
/// (`schema.of`), and at run time (`schema.describe`).
pub const schema = @import("schema.zig");

pub const links = @import("links.zig");
pub const Status = api.Status;
pub const EmitForm = api.EmitForm;
pub const RowsOf = doc_file.RowsOf;
/// DRAFT: A parsed document. It is held by whoever `parse` or `open` gave it to, and by every `retain`;
/// each holder releases it once, and it is freed by the last `release`. Every slice that `rows`,
/// `rowBytes`, `pool`, `bytes` and `text` give stays valid until then.
pub const Doc = api.Doc;

/// DRAFT: Every table, by number. Each value's comment names its row type. Every row type is a struct without
/// padding, laid out the same on every platform, whatever the table's layer.
pub const Table = enum(u16) {
    file,
    section,
    @"opaque",
    deviation,
    word,
    text,
    heap,
    record,
    item,
    type_pool,
    type,
    type_map,
    type_map_entry,
    heap_type_list,
    data_space,
    data_slot,
    link_list,
    link,
    link_part,
    text_block,
    number_block,
    number_record,
    digest,
    version,
    save_record,
    history,
    font_table,
    font,
    type_ref,
    icon,
    image,
    picture,
    picture_chunk,
    code,
    code_region,
    code_import,
    code_fixup,
    tag_store,
    tag_entry,
    variant,
    icon_edit,
    icon_layer,
    print,
    metafile,
    metafile_record,
    text_record,
    c_heap,
    directory,
    directory_entry,
    fault,
    object,
    reference,
    extent,
    node,
    terminal,
    wire,
    wire_end,
    wire_segment,
    structure,
    frame,
    case_range,
    constant,
    control,
    draw,
    derived_word,
    derived_text,
    link_name,
    link_path,
    type_view,
    type_member,
    summary,
    utf8_text,
    coverage,
    object_text,
    label,
    text_run,
    undecoded_range,
    tag,
    class,
    attribute,
    type_code,
    refnum_kind,
    measure_flavor,
    primitive,
    primitive_terminal,

    /// DRAFT: The number of tables.
    pub const count = @typeInfo(Table).@"enum".field_names.len;

    /// DRAFT: The table numbered `raw`, or null.
    pub fn of(raw: u16) ?Table {
        return if (raw < count) @fromBackingInt(raw) else null;
    }

    /// DRAFT: The table's number.
    pub fn id(t: Table) u16 {
        return @backingInt(t);
    }

    /// DRAFT: The number of stored tables, which are numbered before every other table.
    pub const stored_count = blk: {
        var n = 0;
        for (schema.all, 0..) |m, i| {
            if (m.layer != .stored) continue;
            if (i != n) @compileError("stored table " ++ @tagName(m.table) ++ " follows a table that is not stored");
            n += 1;
        }
        break :blk n;
    };

    /// DRAFT: Whether the table is stored.
    pub fn isStored(t: Table) bool {
        return @backingInt(t) < stored_count;
    }

    /// DRAFT: The alignment of every row of every table.
    pub const row_align = 4;

    /// DRAFT: Where a table's rows come from.
    pub const Layer = enum(u8) {
        /// DRAFT: What the file says and nothing else can give; `lw_emit` writes the file from these tables alone.
        stored,
        /// DRAFT: What the stored tables mean, built by the reader when first asked for; `lw_emit` never reads them.
        derived,
        /// DRAFT: What the reader knows without a file, read with any document, null included.
        catalog,
    };

    /// DRAFT: The layer of the table.
    pub fn layer(t: Table) Layer {
        return schema.describe(t).layer;
    }
};

/// DRAFT: The row struct of table `t`.
pub fn Row(comptime t: Table) type {
    return schema.of(t).row;
}

/// DRAFT: The rows of table `t`.
pub fn Rows(comptime t: Table) type {
    return []align(Table.row_align) const Row(t);
}

/// DRAFT: Why `parse` fails, one error per failing `lw_status` of `lw_parse`.
pub const ParseError = error{ NotRsrc, Truncated, Damaged, TooLarge, OutOfMemory, NoFileInside };

/// DRAFT: Why building a derived table fails: `error.OutOfMemory`, `error.TooLarge` when a table or the pool would pass
/// 4 GiB, or `error.Damaged` when the stored tables do not describe a file. The C functions end the process here;
/// Zig returns the error.
pub const DeriveError = error{ OutOfMemory, TooLarge, Damaged };

/// DRAFT: Why `Doc.emit` fails.
pub const EmitError = error{ OutOfMemory, TooLarge, Damaged };

/// DRAFT: A row of table `t` that is always present.
pub fn Ref(comptime t: Table) type {
    return enum(u32) {
        _,

        const Self = @This();
        /// DRAFT: The table the row belongs to.
        pub const table = t;
        /// DRAFT: Whether the reference can name no row.
        pub const nullable = false;

        /// DRAFT: The reference to row `i`.
        pub fn of(i: usize) Self {
            return @fromBackingInt(@as(u32, @intCast(i)));
        }

        /// DRAFT: Whether it is row `i`.
        pub fn is(r: Self, i: usize) bool {
            return @backingInt(r) == i;
        }

        /// DRAFT: The row number.
        pub fn index(r: Self) u32 {
            return @backingInt(r);
        }

        /// DRAFT: The row it names among `rows`.
        pub fn at(r: Self, rows: anytype) @TypeOf(rows[0]) {
            return rows[@backingInt(r)];
        }

        /// DRAFT: The row it names among `rows`, or null when it lies past them.
        pub fn get(r: Self, rows: anytype) ?@TypeOf(rows[0]) {
            if (@backingInt(r) >= rows.len) return null;
            return rows[@backingInt(r)];
        }
    };
}

/// DRAFT: A row of the table that another field of the row names: the field `select` names as its selector.
pub const AnyRef = enum(u32) {
    _,

    /// DRAFT: The reference to row `i`.
    pub fn of(i: usize) AnyRef {
        return @fromBackingInt(@as(u32, @intCast(i)));
    }

    /// DRAFT: The row number.
    pub fn index(r: AnyRef) u32 {
        return @backingInt(r);
    }

    /// DRAFT: The row it names among `rows`, the rows of the table its selector names.
    pub fn at(r: AnyRef, rows: anytype) @TypeOf(rows[0]) {
        return rows[@backingInt(r)];
    }
};

/// DRAFT: Rows `first` up to `first + count` of table `t`, owned by the row that holds the run.
pub fn Run(comptime t: Table) type {
    return extern struct {
        first: Ref(t),
        count: u32,

        const Self = @This();
        /// DRAFT: The table the rows belong to.
        pub const table = t;
        /// DRAFT: The run of no rows.
        pub const empty: Self = .{ .first = @fromBackingInt(0), .count = 0 };

        /// DRAFT: The rows among all the rows of the table.
        pub fn of(run: Self, rows: anytype) @TypeOf(rows) {
            return rows[@backingInt(run.first)..][0..run.count];
        }

        /// DRAFT: The rows among all the rows of the table, or null when the run passes their end.
        pub fn get(run: Self, rows: anytype) ?@TypeOf(rows) {
            if (@as(u64, @backingInt(run.first)) + run.count > rows.len) return null;
            return rows[@backingInt(run.first)..][0..run.count];
        }

        /// DRAFT: The reference to the `k`th row of the run.
        pub fn nth(run: Self, k: usize) Ref(t) {
            return .of(@backingInt(run.first) + k);
        }

        /// DRAFT: The row after the last.
        pub fn end(run: Self) u32 {
            return @backingInt(run.first) + run.count;
        }

        /// DRAFT: Whether row `r` is one of the run's.
        pub fn has(run: Self, r: Ref(t)) bool {
            return @backingInt(r) -% @backingInt(run.first) < run.count;
        }
    };
}

/// DRAFT: A `T` or none, held as `T` is with all ones for none: the form an `extern struct` can hold of
/// `?T`, since Zig gives a non-pointer optional no guaranteed layout. `T` is a row reference (`Ref`)
/// or an unsigned integer. `o.value()` is the `?T`, `Optional(T).from(v)` the field holding `v`.
pub fn Optional(T: type) type {
    const is_ref = @typeInfo(T) == .@"enum" and @hasDecl(T, "nullable");
    const B: type = if (is_ref) u32 else T;
    if (@typeInfo(B) != .int or @typeInfo(B).int.signedness != .unsigned) @compileError("Optional holds a Ref or an unsigned integer, not " ++ @typeName(T));
    return enum(B) {
        none = std.math.maxInt(B),
        _,

        const Self = @This();
        /// DRAFT: What the field holds when it is not none.
        pub const Some: type = T;
        /// DRAFT: Whether the field can hold none.
        pub const nullable = true;
        /// DRAFT: The table the row belongs to, for an optional row reference.
        pub const table = if (is_ref) T.table else @as(void, {});

        /// DRAFT: The value, or null for none.
        pub fn value(o: Self) ?T {
            if (o == .none) return null;
            return if (is_ref) @fromBackingInt(@backingInt(o)) else @backingInt(o);
        }

        /// DRAFT: The field holding `v`, or none for null.
        pub fn from(v: ?T) Self {
            const x = v orelse return .none;
            return @fromBackingInt(if (is_ref) @backingInt(x) else x);
        }

        /// DRAFT: The reference to row `i`.
        pub fn of(i: usize) Self {
            return @fromBackingInt(@as(B, @intCast(i)));
        }

        /// DRAFT: Whether it is row `i`.
        pub fn is(r: Self, i: usize) bool {
            return @backingInt(r) == i;
        }

        /// DRAFT: The row number, or null for none.
        pub fn index(r: Self) ?B {
            if (r == .none) return null;
            return @backingInt(r);
        }

        /// DRAFT: The row it names among `rows`; `r` is not none.
        pub fn at(r: Self, rows: anytype) @TypeOf(rows[0]) {
            std.debug.assert(r != .none);
            return rows[@backingInt(r)];
        }

        /// DRAFT: The row it names among `rows`, or null when it is none or lies past them.
        pub fn get(r: Self, rows: anytype) ?@TypeOf(rows[0]) {
            if (@backingInt(r) >= rows.len) return null;
            return rows[@backingInt(r)];
        }
    };
}

/// DRAFT: A key of catalog table `t`, held in `Backing`: an unsigned integer, or `Fourcc`.
pub fn Key(comptime t: Table, Backing: type) type {
    const Int: type = if (Backing == Fourcc) u32 else Backing;
    return enum(Int) {
        _,

        /// DRAFT: The catalog table whose key it is.
        pub const table = t;
        /// DRAFT: Whether the key is four characters.
        pub const fourcc = Backing == Fourcc;

        /// DRAFT: The key of the four characters `s`, for a key of four characters.
        pub fn of(comptime s: *const [4]u8) @This() {
            if (!fourcc) @compileError("a key of " ++ @tagName(t) ++ " is not four characters");
            return @fromBackingInt(std.mem.readInt(u32, s, .big));
        }
    };
}

/// DRAFT: Four characters held in a word, the first in the high byte.
pub const Fourcc = enum(u32) {
    _,

    /// DRAFT: The word that holds the four characters `s`.
    pub fn of(comptime s: *const [4]u8) Fourcc {
        return @fromBackingInt(std.mem.readInt(u32, s, .big));
    }

    /// DRAFT: The four characters.
    pub fn text(f: Fourcc) [4]u8 {
        var out: [4]u8 = undefined;
        std.mem.writeInt(u32, &out, @backingInt(f), .big);
        return out;
    }
};

/// DRAFT: A LabVIEW version held in a word: the major version as a BCD byte in bits 24 to 31, the minor in
/// bits 20 to 23, the patch in bits 16 to 19, the stage byte in bits 8 to 15 and the build byte in bits
/// 0 to 7.
pub const VersionWord = enum(u32) {
    _,

    /// DRAFT: The major version.
    pub fn major(v: VersionWord) u8 {
        const bcd: u8 = @truncate(@backingInt(v) >> 24);
        return (bcd >> 4) * 10 + (bcd & 0x0f);
    }

    /// DRAFT: The minor version.
    pub fn minor(v: VersionWord) u4 {
        return @truncate(@backingInt(v) >> 20);
    }

    /// DRAFT: The patch version.
    pub fn patch(v: VersionWord) u4 {
        return @truncate(@backingInt(v) >> 16);
    }

    /// DRAFT: The stage byte.
    pub fn stage(v: VersionWord) u8 {
        return @truncate(@backingInt(v) >> 8);
    }

    /// DRAFT: The build byte.
    pub fn build(v: VersionWord) u8 {
        return @truncate(@backingInt(v));
    }

    /// DRAFT: Whether the version is `release` or later, by major, minor and patch; the stage and build are not compared.
    pub fn atLeast(v: VersionWord, release: Release) bool {
        const r: VersionWord = @fromBackingInt(@intCast(@backingInt(release)));
        if (v.major() != r.major()) return v.major() > r.major();
        if (v.minor() != r.minor()) return v.minor() > r.minor();
        return v.patch() >= r.patch();
    }

    /// DRAFT: The stage byte of a version word.
    pub const Stage = enum(u8) {
        development = 0x20,
        alpha = 0x40,
        beta = 0x60,
        release = 0x80,
        _,
    };

    /// DRAFT: The releases at which some part of the format changes, each as the version word of its first build.
    pub const Release = enum(u32) {
        v4_5 = 0x04500000,
        v6_0 = 0x06000000,
        v8_0 = 0x08000000,
        v8_0_3 = 0x08030000,
        v8_0_4 = 0x08040000,
        v8_1 = 0x08100000,
        v8_2 = 0x08200000,
        v8_5 = 0x08500000,
        v8_6 = 0x08600000,
        v9_0 = 0x09000000,
        v10_0 = 0x10000000,
        v11_0_3 = 0x11030000,
        v12_0 = 0x12000000,
        v14_0 = 0x14000000,
        v15_0 = 0x15000000,
        v16_0 = 0x16000000,
        v20_0 = 0x20000000,
    };
};

/// DRAFT: A run of bytes in a pool: `len` bytes from offset `at`.
pub const Span = extern struct {
    at: u32,
    len: u32,

    /// DRAFT: The empty span.
    pub const empty: Span = .{ .at = 0, .len = 0 };

    /// DRAFT: The span of the same bytes as `s`, a span of any kind.
    pub fn of(s: anytype) Span {
        return .{ .at = s.at, .len = s.len };
    }

    /// DRAFT: What the bytes of a span are.
    pub const Kind = enum {
        /// DRAFT: Text as the file holds it, in the code page the document's summary names.
        text,
        /// DRAFT: Text in UTF-8.
        utf8,
        /// DRAFT: Bytes whose meaning the field states.
        bytes,
        /// DRAFT: Bytes the reader carries and writes back without decoding their structure.
        undecoded,
        /// DRAFT: Bytes whose kind is known, such as machine code, a digest or pixels, which the reader does not
        /// interpret.
        classed,
    };

    /// DRAFT: Which pool a span points into.
    pub const Pool = enum {
        /// DRAFT: The document's pool.
        document,
        /// DRAFT: The catalog pool, which does not depend on a document.
        catalog,
    };

    /// DRAFT: `len` bytes from offset `at` of a pool, holding bytes of kind `kind`.
    pub fn Typed(comptime kind: Kind, comptime pool: Pool) type {
        return extern struct {
            at: u32,
            len: u32,

            /// DRAFT: What the bytes are.
            pub const span_kind = kind;
            /// DRAFT: Which pool they lie in.
            pub const span_pool = pool;
            /// DRAFT: The empty span.
            pub const empty: @This() = .{ .at = 0, .len = 0 };

            /// DRAFT: The span of the same bytes as `s`, a span of any kind.
            pub fn of(s: anytype) @This() {
                return .{ .at = s.at, .len = s.len };
            }
        };
    }

    /// DRAFT: A text of a document in the code page of the file.
    pub const Text = Typed(.text, .document);
    /// DRAFT: A text of a document in UTF-8.
    pub const Utf8 = Typed(.utf8, .document);
    /// DRAFT: Bytes of a document whose meaning the field states.
    pub const Bytes = Typed(.bytes, .document);
    /// DRAFT: Undecoded bytes of a document.
    pub const Undecoded = Typed(.undecoded, .document);
    /// DRAFT: Classed bytes of a document.
    pub const Classed = Typed(.classed, .document);
    /// DRAFT: A text of a catalog row in UTF-8.
    pub const Catalog = Typed(.utf8, .catalog);
};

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
    comptime if (t.layer() != .catalog) @compileError(@tagName(t) ++ " is not a catalog table");
    return catalog_pool.erasedRows(t).asRows(t);
}

/// DRAFT: The bytes of the rows of catalog table `t`, as `lw_rows` gives them.
pub fn catalogRowBytes(t: Table) []align(Table.row_align) const u8 {
    return catalog_pool.erasedRows(t).asBytes(t);
}

/// DRAFT: The catalog pool, which the spans of catalog rows point into; `lw_pool` with a null document.
pub fn catalogPool() []const u8 {
    return &catalog_pool.bytes;
}

/// DRAFT: The bytes of a span of a catalog row, which are UTF-8.
pub fn catalogText(span: Span.Catalog) []const u8 {
    return catalogPool()[span.at..][0..span.len];
}

/// DRAFT: The row of catalog table `t` whose key is `key`, or null.
pub fn catalogFind(comptime t: Table, key: schema.KeyOf(t)) ?Row(t) {
    const r = keys.find(t, catalog_pool.erasedRows(t), schema.packKey(t, key)) orelse return null;
    return catalog(t)[r];
}

test {
    _ = Doc;
    _ = @import("text/encoding.zig");
    _ = @import("text/utf8.zig");
}
