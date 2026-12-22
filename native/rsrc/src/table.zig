//! DRAFT: The vocabulary that `api.zig` declares the public interface in. Each type here says
//! what a field of a row holds in a way the compiler checks and `tool/gen_api.zig` reads: a row
//! reference names its table, a span its kind and pool, a run its table, a key its catalog. A
//! table's row struct carries a `meta` declaration (`Meta`) that names its table, its layer, its key
//! fields, its sorted fields, its fields whose role is not known and the fields whose meaning depends
//! on another (`select`). Every name such a declaration holds is a field enumeration of the row, so a
//! misspelled or removed field fails to compile.

const std = @import("std");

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

/// DRAFT: What builds a derived table: the parse, with the stored tables, or one of the groups of tables
/// that one call builds together, in the order `lw_build_groups` lists them.
pub const Build = enum {
    parse,
    objects,
    summary,
    texts,
    structures,
    constants,
    graph,
    links,
    type_views,
    utf8,
    coverage,
    extents,
    undecoded,
};

/// DRAFT: Where a table's rows come from and, for a derived table, what builds them.
pub const Origin = union(Layer) {
    stored,
    derived: Build,
    catalog,
};

/// DRAFT: A row of table `t` that is always present.
pub fn Ref(comptime t: anytype) type {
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
pub const AnyRow = enum(u32) {
    _,

    /// DRAFT: The reference to row `i`.
    pub fn of(i: usize) AnyRow {
        return @fromBackingInt(@as(u32, @intCast(i)));
    }

    /// DRAFT: The row number.
    pub fn index(r: AnyRow) u32 {
        return @backingInt(r);
    }

    /// DRAFT: The row it names among `rows`, the rows of the table its selector names.
    pub fn at(r: AnyRow, rows: anytype) @TypeOf(rows[0]) {
        return rows[@backingInt(r)];
    }
};

/// DRAFT: Rows `first` up to `first + count` of table `t`, owned by the row that holds the run.
pub fn Run(comptime t: anytype) type {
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

/// DRAFT: What the bytes of a span are.
pub const SpanKind = enum {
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
pub fn Span(comptime kind: SpanKind, comptime pool: Pool) type {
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
pub const TextSpan = Span(.text, .document);
/// DRAFT: A text of a document in UTF-8.
pub const Utf8Span = Span(.utf8, .document);
/// DRAFT: Bytes of a document whose meaning the field states.
pub const BytesSpan = Span(.bytes, .document);
/// DRAFT: Undecoded bytes of a document.
pub const Undecoded = Span(.undecoded, .document);
/// DRAFT: Classed bytes of a document.
pub const Classed = Span(.classed, .document);
/// DRAFT: A text of a catalog row in UTF-8.
pub const CatalogText = Span(.utf8, .catalog);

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

/// DRAFT: The bits of an IEEE single-precision float.
pub const FloatBits = enum(u32) {
    _,

    /// DRAFT: The float.
    pub fn value(f: FloatBits) f32 {
        return @bitCast(@backingInt(f));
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

/// DRAFT: Which type pool the type indices and top-level positions of a table's rows count in.
pub const TypesIn = enum {
    /// DRAFT: the rows hold none
    none,
    /// DRAFT: the pool whose types, nested ones included, hold the row: the row of LW_T_TYPE_POOL whose
    /// types_first <= row < types_first + types_count + nested_count
    owner,
    /// DRAFT: the pool the row's field `pool` names
    pool_field,
    /// DRAFT: the document's pool of grammar LW_TYPE_GRAMMAR_POOL, its one VCTP pool
    document,
};

/// DRAFT: A type index: a type of a pool counted from 0, type index i being row types_first + i of
/// LW_T_TYPE. The table's `types_in` says which pool.
pub const TypeIndex = enum(u32) {
    _,
};

/// DRAFT: A top-level position: an entry of a pool's top-level list counted from 1, position p being the
/// type index that word top_types_first + p - 1 of LW_T_WORD holds. The table's `types_in` says which
/// pool.
pub const TopPosition = enum(u32) {
    _,
};

/// DRAFT: A key of catalog table `t`, held in `Backing`: an unsigned integer, or `Fourcc`.
pub fn Key(comptime t: anytype, comptime Backing: type) type {
    const Int = if (Backing == Fourcc) u32 else Backing;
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

/// DRAFT: A boolean held in an unsigned integer of `T`: 0 for false, 1 for true.
pub fn Bool(comptime T: type) type {
    return packed struct(T) {
        set: bool,
        _: @Int(.unsigned, @bitSizeOf(T) - 1) = 0,

        /// DRAFT: The integer the boolean is held in.
        pub const boolean_in = T;
    };
}

/// DRAFT: A `T` or none, held as `T` is with all ones for none: the form an `extern struct` can hold of
/// `?T`, since Zig gives a non-pointer optional no guaranteed layout. `T` is a row reference (`Ref`)
/// or an unsigned integer. `o.value()` is the `?T`, `Optional(T).from(v)` the field holding `v`.
pub fn Optional(comptime T: type) type {
    const is_ref = @typeInfo(T) == .@"enum" and @hasDecl(T, "nullable");
    const B = if (is_ref) u32 else T;
    if (@typeInfo(B) != .int or @typeInfo(B).int.signedness != .unsigned) @compileError("Optional holds a Ref or an unsigned integer, not " ++ @typeName(T));
    return enum(B) {
        none = std.math.maxInt(B),
        _,

        const Self = @This();
        /// DRAFT: What the field holds when it is not none.
        pub const Some = T;
        /// DRAFT: Whether the field can hold none.
        pub const nullable = true;
        /// DRAFT: The table the row belongs to, for an optional row reference.
        pub const table = if (is_ref) T.table else {};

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

/// DRAFT: Padding that the file does not hold, and is zero.
pub fn Reserved(comptime T: type) type {
    return enum(T) {
        zero = 0,
        _,
    };
}

/// DRAFT: A rectangle as an array: left, top, right, bottom.
pub fn Rect(comptime T: type) type {
    return extern struct {
        left: T,
        top: T,
        right: T,
        bottom: T,

        /// DRAFT: The C header holds it as an array of its fields.
        pub const c_array = T;
    };
}

/// DRAFT: A point as an array: x, y.
pub fn Point(comptime T: type) type {
    return extern struct {
        x: T,
        y: T,

        /// DRAFT: The C header holds it as an array of its fields.
        pub const c_array = T;
    };
}

/// DRAFT: A size as an array: width, height.
pub fn Size(comptime T: type) type {
    return extern struct {
        width: T,
        height: T,

        /// DRAFT: The C header holds it as an array of its fields.
        pub const c_array = T;
    };
}

/// DRAFT: The colors of an object as an array: background, foreground, content, chrome; each 0x00RRGGBB
/// or none.
pub const Colors = extern struct {
    background: Optional(u32),
    foreground: Optional(u32),
    content: Optional(u32),
    chrome: Optional(u32),

    /// DRAFT: The C header holds it as an array of its fields.
    pub const c_array = Optional(u32);
};

/// DRAFT: What a type of the declarations holds: a field of a row, a parameter or result of a function,
/// or a declared type. `formOf` gives it; every reader of the declarations switches on it.
pub fn Form(comptime Table: type) type {
    return union(enum) {
        /// DRAFT: `void`.
        void,
        /// DRAFT: `anyopaque`: the rows of a table a function hands out.
        untyped,
        /// DRAFT: An integer.
        int,
        /// DRAFT: `f32` or `f64`.
        float,
        /// DRAFT: A boolean held in this integer (`Bool`).
        boolean: type,
        /// DRAFT: An unsigned integer with all ones for none (`Optional` of an integer).
        nullable: type,
        /// DRAFT: Padding of this integer that is zero (`Reserved`).
        reserved: type,
        /// DRAFT: `Fourcc`.
        fourcc,
        /// DRAFT: `FloatBits`.
        float_bits,
        /// DRAFT: `VersionWord`.
        version_word,
        /// DRAFT: `TypeIndex`.
        type_index,
        /// DRAFT: `TopPosition`.
        top_position,
        /// DRAFT: `AnyRow`.
        any_row,
        /// DRAFT: A table: `Table`, or `Open(Table)`.
        table,
        /// DRAFT: A key of a catalog table (`Key`).
        key: struct { table: Table, int: type, fourcc: bool },
        /// DRAFT: A row of a table (`Ref`, or `Optional` of one).
        ref: struct { table: Table, nullable: bool },
        /// DRAFT: Rows of a table (`Run`).
        run: Table,
        /// DRAFT: Bytes of a pool (`Span`).
        span: struct { kind: SpanKind, pool: Pool },
        /// DRAFT: One element per name (`Rect`, `Point`, `Size`, `Colors`).
        array: struct { element: type, names: []const [:0]const u8 },
        /// DRAFT: An enumeration that names values.
        enumeration,
        /// DRAFT: An enumeration that names no value.
        scalar,
        /// DRAFT: A set of flags: a `packed struct` of booleans.
        flags,
        /// DRAFT: An `extern struct`.
        @"struct",
        /// DRAFT: A type a program holds only by pointer: an `opaque` or a struct of no fixed layout.
        handle,
        /// DRAFT: A pointer, or an optional one.
        pointer: struct { child: type, @"const": bool, many: bool, nullable: bool },
    };
}

/// DRAFT: What `T`, a type of the declarations of `Table`'s tables, holds.
pub fn formOf(comptime Table: type, comptime T: type) Form(Table) {
    @setEvalBranchQuota(10_000_000);
    if (T == Table or T == Open(Table)) return .table;
    if (T == Fourcc) return .fourcc;
    if (T == FloatBits) return .float_bits;
    if (T == VersionWord) return .version_word;
    if (T == TypeIndex) return .type_index;
    if (T == TopPosition) return .top_position;
    if (T == AnyRow) return .any_row;
    return switch (@typeInfo(T)) {
        .void => .void,
        .@"opaque" => if (T == anyopaque) .untyped else .handle,
        .int => .int,
        .float => .float,
        .pointer => |p| .{ .pointer = .{ .child = p.child, .@"const" = p.attrs.@"const", .many = p.size == .many, .nullable = false } },
        .optional => |o| switch (@typeInfo(o.child)) {
            .pointer => |p| .{ .pointer = .{ .child = p.child, .@"const" = p.attrs.@"const", .many = p.size == .many, .nullable = true } },
            else => @compileError("an optional that is not a pointer: " ++ @typeName(T)),
        },
        .@"enum" => |e| if (@hasDecl(T, "nullable"))
            (if (@TypeOf(T.table) == void) .{ .nullable = e.tag_type } else .{ .ref = .{ .table = T.table, .nullable = T.nullable } })
        else if (@hasDecl(T, "fourcc") and @hasDecl(T, "table"))
            .{ .key = .{ .table = T.table, .int = e.tag_type, .fourcc = T.fourcc } }
        else if (e.field_names.len == 1 and std.mem.eql(u8, e.field_names[0], "zero"))
            .{ .reserved = e.tag_type }
        else if (e.field_names.len == 0) .scalar else .enumeration,
        .@"struct" => |s| if (@hasDecl(T, "boolean_in"))
            .{ .boolean = T.boolean_in }
        else if (@hasDecl(T, "span_kind"))
            .{ .span = .{ .kind = T.span_kind, .pool = T.span_pool } }
        else if (@hasDecl(T, "c_array"))
            .{ .array = .{ .element = T.c_array, .names = s.field_names } }
        else switch (s.layout) {
            .@"packed" => .flags,
            .@"extern" => if (@hasDecl(T, "table")) .{ .run = T.table } else .@"struct",
            .auto => .handle,
        },
        else => @compileError("the declarations hold no " ++ @typeName(T)),
    };
}

/// DRAFT: What a field holds when a case of its selector holds.
pub fn Meaning(comptime Table: type) type {
    return union(enum) {
        /// DRAFT: The integer as it is stored.
        int,
        /// DRAFT: Four characters.
        fourcc,
        /// DRAFT: This field and the next, as one span of bytes.
        span,
        /// DRAFT: This field and the next, as one span of text in the file's code page.
        text,
        /// DRAFT: A row of the table.
        row: Table,
        /// DRAFT: This field and the next, as one run of rows of the table.
        rows: Table,
        /// DRAFT: A key of the catalog table.
        code: Table,
        /// DRAFT: The first part of a key of the catalog table, whose next part is `next`.
        code_in: struct { table: Table, next: u32 },
        /// DRAFT: A type index, counted in the pool the table's `types_in` names.
        type_index,
        /// DRAFT: A top-level position, counted in the pool the table's `types_in` names.
        top_position,
    };
}

/// DRAFT: A second condition of a case: field `field`, masked by `mask`, equals `value`.
pub const Also = struct { field: [:0]const u8, value: u32, mask: u32 };

/// DRAFT: The second condition of a case that field `by` of row `R` holds `when`: a value of the field's
/// type, a set of flags whose set bits are the mask, or a boolean.
pub fn also(comptime R: type, comptime by: std.meta.FieldEnum(R), comptime when: AlsoWhen(R, by)) Also {
    return .{ .field = @tagName(by), .value = valueOf(when), .mask = maskOf(when) };
}

fn AlsoWhen(comptime R: type, comptime by: std.meta.FieldEnum(R)) type {
    const S = @FieldType(R, @tagName(by));
    return if (@hasDecl(S, "boolean_in")) bool else S;
}

/// DRAFT: One case of a selected field: when the selector, masked by `mask`, equals `value`, and `also`
/// holds where there is one, the field holds `is`.
pub fn Case(comptime Table: type) type {
    return struct { value: u32, mask: u32, also: ?Also = null, is: Meaning(Table) };
}

/// DRAFT: What a selected field holds when none of its cases holds.
pub const Otherwise = enum {
    /// DRAFT: Nothing: 0 or all ones.
    nothing,
    /// DRAFT: A row of the table its selector, a `Table` field, names; the field is an `AnyRow`.
    selected_table_row,
    /// DRAFT: The first part of a key of its catalog table, whose next part its selector holds; the field is a `Key`.
    next_key_part,
};

/// DRAFT: A field whose meaning depends on another field of the same row, its selector. The first of
/// `cases` that holds gives the meaning; when none holds, `otherwise` does.
pub fn Selection(comptime Table: type) type {
    return struct { field: [:0]const u8, by: [:0]const u8, cases: []const Case(Table), otherwise: Otherwise };
}

/// DRAFT: One case of a selection as it is written: `when` is a value of the selector's type, a set of
/// flags whose set bits are the mask, or a boolean.
pub fn When(comptime R: type, comptime by: std.meta.FieldEnum(R), comptime Table: type) type {
    const S = @FieldType(R, @tagName(by));
    const W = if (@hasDecl(S, "boolean_in")) bool else S;
    return struct { when: W, also: ?Also = null, is: Meaning(Table) };
}

/// DRAFT: The selection of field `field` of row `R` by field `by`, with its cases in the order they are tried.
pub fn select(comptime R: type, comptime Table: type, comptime field: std.meta.FieldEnum(R), comptime by: std.meta.FieldEnum(R), comptime cases: []const When(R, by, Table), comptime otherwise: Otherwise) Selection(Table) {
    const F = @FieldType(R, @tagName(field));
    switch (otherwise) {
        .nothing => {},
        .selected_table_row => if (F != AnyRow or @FieldType(R, @tagName(by)) != Table) @compileError(@tagName(field) ++ " names a row of the table " ++ @tagName(by) ++ " names only as an AnyRow selected by a Table"),
        .next_key_part => if (formOf(Table, F) != .key) @compileError(@tagName(field) ++ " is the first part of a key only as a Key"),
    }
    var out: [cases.len]Case(Table) = undefined;
    for (cases, &out) |c, *o| o.* = .{ .value = valueOf(c.when), .mask = maskOf(c.when), .also = c.also, .is = c.is };
    const final = out;
    return .{ .field = @tagName(field), .by = @tagName(by), .cases = &final, .otherwise = otherwise };
}

fn valueOf(v: anytype) u32 {
    return switch (@typeInfo(@TypeOf(v))) {
        .bool => @intFromBool(v),
        .@"enum" => @backingInt(v),
        .@"struct" => @as(@typeInfo(@TypeOf(v)).@"struct".backing_integer.?, @bitCast(v)),
        .int => v,
        else => @compileError("a selector holds an integer, an enumeration, a boolean or a set of flags"),
    };
}

fn maskOf(v: anytype) u32 {
    return switch (@typeInfo(@TypeOf(v))) {
        .@"struct" => valueOf(v),
        else => std.math.maxInt(u32),
    };
}

/// DRAFT: What the declarations of a row struct say of its table.
pub fn Meta(comptime R: type, comptime Table: type) type {
    const F = std.meta.FieldEnum(R);
    return struct {
        /// DRAFT: The table whose rows these are.
        table: Table,
        /// DRAFT: Where its rows come from and, for a derived table, what builds them.
        layer: Origin,
        /// DRAFT: The fields that make the key `lw_find` matches, part 1 first.
        key: []const F = &.{},
        /// DRAFT: The fields the rows are in non-decreasing order of.
        sorted: []const F = &.{},
        /// DRAFT: The fields whose role is not known.
        role_unknown: []const F = &.{},
        /// DRAFT: Whether LW_T_EXTENT may place single fields of the table's rows.
        placed_fields: bool = false,
        /// DRAFT: The fields whose meaning depends on another field.
        select: []const Selection(Table) = &.{},
        /// DRAFT: Which pool the type indices and top-level positions of the rows count in.
        types_in: TypesIn = .none,
        /// DRAFT: The row struct.
        row: type = R,

        /// DRAFT: Marks a value as the declaration of a table.
        pub const is_table = true;
    };
}

/// DRAFT: What the declarations of a row struct say of its table, with the field names spelled out.
pub fn TableMeta(comptime Table: type) type {
    return struct {
        row: type,
        table: Table,
        layer: Layer,
        build: ?Build,
        key: []const [:0]const u8,
        sorted: []const [:0]const u8,
        role_unknown: []const [:0]const u8,
        placed_fields: bool,
        select: []const Selection(Table),
        types_in: TypesIn,
        /// DRAFT: The declaration that names the table: the row struct, or a table that shares another's row struct.
        decl: [:0]const u8,
        /// DRAFT: Whether the row struct serves more than one table.
        shared: bool,
    };
}

fn fieldNames(comptime fields: anytype) []const [:0]const u8 {
    var out: [fields.len][:0]const u8 = undefined;
    for (fields, &out) |f, *o| o.* = @tagName(f);
    const final = out;
    return &final;
}

fn erase(comptime Table: type, comptime m: anytype, comptime decl: [:0]const u8, comptime shared: bool) TableMeta(Table) {
    return .{ .row = m.row, .table = m.table, .layer = m.layer, .build = switch (m.layer) {
        .derived => |b| b,
        .stored, .catalog => null,
    }, .key = fieldNames(m.key), .sorted = fieldNames(m.sorted), .role_unknown = fieldNames(m.role_unknown), .placed_fields = m.placed_fields, .select = m.select, .types_in = m.types_in, .decl = decl, .shared = shared };
}

/// DRAFT: Every table that the files of `Api.sections` declare, by number: a row struct with a `meta`
/// declaration, or a declaration of a table whose row struct another table shares.
pub fn tableMetas(comptime Api: type) [Api.Table.count]TableMeta(Api.Table) {
    @setEvalBranchQuota(1_000_000);
    const Table = Api.Table;
    var out: [Table.count]?TableMeta(Table) = @splat(null);
    inline for (Api.sections) |S| for (@typeInfo(S).@"struct".decl_names) |name| {
        const v = @field(S, name);
        const m = if (@TypeOf(v) == type) blk: {
            if (@typeInfo(v) != .@"struct" or !@hasDecl(v, "meta")) continue;
            break :blk erase(Table, v.meta, name, false);
        } else if (@typeInfo(@TypeOf(v)) == .@"struct" and @hasDecl(@TypeOf(v), "is_table")) erase(Table, v, name, true) else continue;
        const i = @backingInt(m.table);
        if (out[i] != null) @compileError("two declarations name table " ++ @tagName(m.table));
        out[i] = m;
    };
    var all: [Table.count]TableMeta(Table) = undefined;
    for (&all, out, 0..) |*a, o, i| a.* = o orelse @compileError("no declaration names table " ++ @tagName(@as(Table, @fromBackingInt(i))));
    for (all) |m| if (fieldBytes(m.row) != @sizeOf(m.row)) @compileError("the row of table " ++ @tagName(m.table) ++ " has padding");
    return all;
}

fn fieldBytes(comptime R: type) usize {
    var n = 0;
    for (@typeInfo(R).@"struct".field_types) |F| n += @sizeOf(F);
    return n;
}

/// DRAFT: What module `Api` declares of table `t`.
pub fn tableMeta(comptime Api: type, comptime t: Api.Table) TableMeta(Api.Table) {
    return (comptime tableMetas(Api))[@backingInt(t)];
}

/// DRAFT: What a parameter of a function is for.
pub const Role = union(enum) {
    /// DRAFT: A value the function reads.
    in,
    /// DRAFT: Where the function writes a result; never null.
    out,
    /// DRAFT: Where the function writes a result, or null when the caller does not want it.
    optional_out,
    /// DRAFT: The number of bytes or rows of the parameter at this index of the function.
    length_of: u8,
    /// DRAFT: The number of bytes the parameter at this index of the function can take.
    capacity_of: u8,
    /// DRAFT: An edit that the function ends.
    consumed,
};

/// DRAFT: What the C header says of a function besides its prototype: what each parameter is for and the
/// statuses it returns.
pub fn CFunction(comptime Api: type, comptime param_count: usize) type {
    return struct {
        /// DRAFT: What each parameter is for, in order.
        roles: [param_count]Role = @splat(.in),
        /// DRAFT: The statuses the function returns other than success, when it returns one.
        statuses: []const Api.Status = &.{},
    };
}

/// DRAFT: One field for each function of `Lib` whose name begins with `lw_`, in source order, holding its
/// `CFunction`: every such function has an entry, and every entry names one.
pub fn CFunctions(comptime Lib: type, comptime Api: type) type {
    const all = @typeInfo(Lib).@"struct".decl_names;
    var n = 0;
    for (all) |name| n += @intFromBool(std.mem.startsWith(u8, name, "lw_"));
    var names: [n][]const u8 = undefined;
    var types: [n]type = undefined;
    var k = 0;
    for (all) |name| {
        if (!std.mem.startsWith(u8, name, "lw_")) continue;
        names[k] = name;
        types[k] = CFunction(Api, @typeInfo(@TypeOf(@field(Lib, name))).@"fn".param_types.len);
        k += 1;
    }
    return @Struct(.auto, null, &names, &types, &@splat(.{}));
}

/// DRAFT: What a field of type `F` holds when a builder sets nothing: none, empty, zero, false, or the
/// enumeration's member of value zero; null for a field the builder must set.
fn blankOf(comptime Table: type, comptime F: type) ?F {
    return switch (formOf(Table, F)) {
        .int, .float => 0,
        .nullable => .none,
        .ref => |r| if (r.nullable) .none else null,
        .reserved => .zero,
        .run, .span => .empty,
        .boolean => .{ .set = false },
        .flags, .array => std.mem.zeroes(F),
        .enumeration => for (@typeInfo(F).@"enum".field_values) |v| {
            if (v == 0) break @fromBackingInt(0);
        } else null,
        else => null,
    };
}

/// DRAFT: The fields of a row of `R` that a builder gives: every field, defaulting to its blank value where it has one.
pub fn Init(comptime Table: type, comptime R: type) type {
    const s = @typeInfo(R).@"struct";
    var attrs: [s.field_names.len]std.builtin.Type.Struct.FieldAttributes = undefined;
    for (s.field_types, &attrs) |F, *a| a.* = .{ .default_value_ptr = if (blankOf(Table, F)) |v| &v else null };
    return @Struct(.auto, null, s.field_names, s.field_types, &attrs);
}

/// DRAFT: The enum `E` made non-exhaustive, so that it can hold any value of its tag type.
pub fn Open(comptime E: type) type {
    const info = @typeInfo(E).@"enum";
    if (info.mode == .nonexhaustive) return E;
    var values: [info.field_values.len]info.tag_type = undefined;
    for (&values, info.field_values) |*v, x| v.* = x;
    return @Enum(info.tag_type, .nonexhaustive, info.field_names, &values);
}

/// DRAFT: The parts of the key of the table `Api` declares as `t`, in part order.
pub fn KeyOf(comptime Api: type, comptime t: Api.Table) type {
    const m = tableMeta(Api, t);
    var types: [m.key.len]type = undefined;
    for (m.key, &types) |name, *T| T.* = @FieldType(m.row, name);
    return @Struct(.auto, null, m.key, &types, &@splat(.{}));
}

/// DRAFT: The key `lw_find` takes for the parts `key` of a key of table `t`: part 1 in the lowest bits,
/// each later part directly above the one before, each as wide as its field; a span part is its
/// offset above its length.
pub fn packKey(comptime Api: type, comptime t: Api.Table, key: KeyOf(Api, t)) u64 {
    const m = comptime tableMeta(Api, t);
    var v: u64 = 0;
    comptime var shift: u7 = 0;
    inline for (m.key) |name| {
        const part = @field(key, name);
        const P = @TypeOf(part);
        const bits = @bitSizeOf(P);
        const raw: u64 = switch (comptime formOf(Api.Table, P)) {
            .span => (@as(u64, part.at) << 32) | part.len,
            .int => @as(@Int(.unsigned, bits), @bitCast(part)),
            .key, .ref, .table, .enumeration, .scalar, .fourcc, .float_bits, .version_word, .type_index, .top_position, .any_row, .nullable, .reserved => @backingInt(part),
            .void, .untyped, .float, .boolean, .run, .array, .flags, .@"struct", .handle, .pointer => @compileError("no key part of " ++ @typeName(P)),
        };
        v |= raw << @intCast(shift);
        shift += bits;
    }
    return v;
}

/// DRAFT: The number of stored tables among `metas`, which must come before every other table.
pub fn storedCount(comptime metas: anytype) usize {
    var n = 0;
    for (metas, 0..) |m, i| {
        if (m.layer != .stored) continue;
        if (i != n) @compileError("stored table " ++ @tagName(m.table) ++ " follows a table that is not stored");
        n += 1;
    }
    return n;
}

/// DRAFT: Where the C header and the description state the groups that `buildGroups` gives.
pub const BuildGroupsHeading = struct {};

/// DRAFT: The tables of module `Api` that `b` builds, in table order.
pub fn builtBy(comptime Api: type, comptime b: Build) []const Api.Table {
    const metas = tableMetas(Api);
    var out: [metas.len]Api.Table = undefined;
    var n = 0;
    for (metas) |m| {
        if (m.build != b) continue;
        out[n] = m.table;
        n += 1;
    }
    const final = out[0..n].*;
    return &final;
}

/// DRAFT: The groups of derived tables of module `Api` that one call builds together: the tables each
/// `Build` but `parse` builds.
pub fn buildGroups(comptime Api: type) []const []const Api.Table {
    var out: [std.enums.values(Build).len - 1][]const Api.Table = undefined;
    var n = 0;
    for (std.enums.values(Build)) |b| {
        if (b == .parse) continue;
        out[n] = builtBy(Api, b);
        if (out[n].len == 0) @compileError("no table is built by " ++ @tagName(b));
        n += 1;
    }
    const final = out;
    return &final;
}
