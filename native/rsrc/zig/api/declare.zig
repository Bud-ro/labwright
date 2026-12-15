//! The vocabulary that `labwright_rsrc.zig` declares the public interface in. Each type here says
//! what a field of a row holds in a way the compiler checks and `tool/gen_api.zig` reads: a row
//! reference names its table, a span its kind and pool, a run its table, a key its catalog. A
//! table's row struct carries a `meta` declaration (`Meta`) that names its table, its layer, its key
//! fields, its sorted fields, its fields whose role is not known and the fields whose meaning depends
//! on another (`select`). Every name such a declaration holds is a field enumeration of the row, so a
//! misspelled or removed field fails to compile.

const std = @import("std");

/// The alignment of every row of every table.
pub const row_align = 4;

/// Where a table's rows come from.
pub const Layer = enum(u8) {
    /// What the file says and nothing else can give; `lw_emit` writes the file from these tables alone.
    stored,
    /// What the stored tables mean, built by the reader when first asked for; `lw_emit` never reads them.
    derived,
    /// What the reader knows without a file, read with any document, null included.
    catalog,
};

/// A row of table `t` that is always present.
pub fn Ref(comptime t: anytype) type {
    return enum(u32) {
        _,

        const Self = @This();
        /// The table the row belongs to.
        pub const table = t;
        /// Whether the reference can name no row.
        pub const nullable = false;

        /// The reference to row `i`.
        pub fn of(i: usize) Self {
            return @fromBackingInt(@as(u32, @intCast(i)));
        }

        /// Whether it is row `i`.
        pub fn is(r: Self, i: usize) bool {
            return @backingInt(r) == i;
        }

        /// The row number.
        pub fn index(r: Self) u32 {
            return @backingInt(r);
        }

        /// The row it names among `rows`.
        pub fn at(r: Self, rows: anytype) @TypeOf(rows[0]) {
            return rows[@backingInt(r)];
        }

        /// The row it names among `rows`, or null when it lies past them.
        pub fn get(r: Self, rows: anytype) ?@TypeOf(rows[0]) {
            return if (@backingInt(r) < rows.len) rows[@backingInt(r)] else null;
        }
    };
}

/// A row of table `t`, or `.none`.
pub fn OptRef(comptime t: anytype) type {
    return enum(u32) {
        none = std.math.maxInt(u32),
        _,

        const Self = @This();
        /// The table the row belongs to.
        pub const table = t;
        /// Whether the reference can name no row.
        pub const nullable = true;

        /// The reference to row `i`.
        pub fn of(i: usize) Self {
            return @fromBackingInt(@as(u32, @intCast(i)));
        }

        /// Whether it is row `i`.
        pub fn is(r: Self, i: usize) bool {
            return @backingInt(r) == i;
        }

        /// The row number, or null for `.none`.
        pub fn index(r: Self) ?u32 {
            return if (r == .none) null else @backingInt(r);
        }

        /// The row it names among `rows`; `r` is not `.none`.
        pub fn at(r: Self, rows: anytype) @TypeOf(rows[0]) {
            std.debug.assert(r != .none);
            return rows[@backingInt(r)];
        }

        /// The row it names among `rows`, or null when it is `.none` or lies past them.
        pub fn get(r: Self, rows: anytype) ?@TypeOf(rows[0]) {
            return if (@backingInt(r) < rows.len) rows[@backingInt(r)] else null;
        }
    };
}

/// A row of the table that another field of the row names: the field `select` names as its selector.
pub const AnyRow = enum(u32) { _ };

/// Rows `first` up to `first + count` of table `t`, owned by the row that holds the run.
pub fn Run(comptime t: anytype) type {
    return extern struct {
        first: Ref(t),
        count: u32,

        const Self = @This();
        /// The table the rows belong to.
        pub const table = t;

        /// The rows among all the rows of the table.
        pub fn of(run: Self, rows: anytype) @TypeOf(rows[0..0]) {
            return rows[@backingInt(run.first)..][0..run.count];
        }

        /// The reference to the `k`th row of the run.
        pub fn nth(run: Self, k: usize) Ref(t) {
            return .of(@backingInt(run.first) + k);
        }

        /// The row after the last.
        pub fn end(run: Self) u32 {
            return @backingInt(run.first) + run.count;
        }

        /// Whether row `r` is one of the run's.
        pub fn has(run: Self, r: Ref(t)) bool {
            return @backingInt(r) -% @backingInt(run.first) < run.count;
        }
    };
}

/// What the bytes of a span are.
pub const SpanKind = enum {
    /// Text as the file holds it, in the code page the document's summary names.
    text,
    /// Text in UTF-8.
    utf8,
    /// Bytes whose meaning the field states.
    bytes,
    /// Bytes the reader carries and writes back without decoding their structure.
    undecoded,
    /// Bytes whose kind is known, such as machine code, a digest or pixels, which the reader does not
    /// interpret.
    classed,
};

/// Which pool a span points into.
pub const Pool = enum {
    /// The document's pool.
    document,
    /// The catalog pool, which does not depend on a document.
    catalog,
};

/// `len` bytes from offset `at` of a pool, holding bytes of kind `kind`.
pub fn Span(comptime kind: SpanKind, comptime pool: Pool) type {
    return extern struct {
        at: u32,
        len: u32,

        /// What the bytes are.
        pub const span_kind = kind;
        /// Which pool they lie in.
        pub const span_pool = pool;
        /// The empty span.
        pub const empty: @This() = .{ .at = 0, .len = 0 };
    };
}

/// A text of a document in the code page of the file.
pub const TextSpan = Span(.text, .document);
/// A text of a document in UTF-8.
pub const Utf8Span = Span(.utf8, .document);
/// Bytes of a document whose meaning the field states.
pub const BytesSpan = Span(.bytes, .document);
/// Undecoded bytes of a document.
pub const Undecoded = Span(.undecoded, .document);
/// Classed bytes of a document.
pub const Classed = Span(.classed, .document);
/// A text of a catalog row in UTF-8.
pub const CatalogText = Span(.utf8, .catalog);

/// Four characters held in a word, the first in the high byte.
pub const Fourcc = enum(u32) {
    _,

    /// The four characters.
    pub fn text(f: Fourcc) [4]u8 {
        var out: [4]u8 = undefined;
        std.mem.writeInt(u32, &out, @backingInt(f), .big);
        return out;
    }
};

/// The bits of an IEEE single-precision float.
pub const FloatBits = enum(u32) {
    _,

    /// The float.
    pub fn value(f: FloatBits) f32 {
        return @bitCast(@backingInt(f));
    }
};

/// A key of catalog table `t`, held in `Backing`: an unsigned integer, or `Fourcc`.
pub fn Key(comptime t: anytype, comptime Backing: type) type {
    const Int = if (Backing == Fourcc) u32 else Backing;
    return enum(Int) {
        _,

        /// The catalog table whose key it is.
        pub const table = t;
        /// Whether the key is four characters.
        pub const fourcc = Backing == Fourcc;
    };
}

/// A boolean held in an unsigned integer of `T`: 0 for false, 1 for true.
pub fn Bool(comptime T: type) type {
    return packed struct(T) {
        set: bool,
        _: @Int(.unsigned, @bitSizeOf(T) - 1) = 0,

        /// The integer the boolean is held in.
        pub const boolean_in = T;
    };
}

/// An unsigned integer of `T` that holds all ones when it has no value.
pub fn Nullable(comptime T: type) type {
    return enum(T) {
        none = std.math.maxInt(T),
        _,

        /// The integer, or null for `.none`.
        pub fn value(n: @This()) ?T {
            return if (n == .none) null else @backingInt(n);
        }
    };
}

/// Padding that the file does not hold, and is zero.
pub fn Reserved(comptime T: type) type {
    return enum(T) {
        zero = 0,
        _,
    };
}

/// A rectangle as an array: left, top, right, bottom.
pub fn Rect(comptime T: type) type {
    return extern struct {
        left: T,
        top: T,
        right: T,
        bottom: T,

        /// The C header holds it as an array of its fields.
        pub const c_array = T;
    };
}

/// A point as an array: x, y.
pub fn Point(comptime T: type) type {
    return extern struct {
        x: T,
        y: T,

        /// The C header holds it as an array of its fields.
        pub const c_array = T;
    };
}

/// A size as an array: width, height.
pub fn Size(comptime T: type) type {
    return extern struct {
        width: T,
        height: T,

        /// The C header holds it as an array of its fields.
        pub const c_array = T;
    };
}

/// The colors of an object as an array: background, foreground, content, chrome; each 0x00RRGGBB
/// or none.
pub const Colors = extern struct {
    background: Nullable(u32),
    foreground: Nullable(u32),
    content: Nullable(u32),
    chrome: Nullable(u32),

    /// The C header holds it as an array of its fields.
    pub const c_array = Nullable(u32);
};

/// What a field holds when a case of its selector holds.
pub fn Meaning(comptime Table: type) type {
    return union(enum) {
        /// The integer as it is stored.
        int,
        /// Four characters.
        fourcc,
        /// This field and the next, as one span of bytes.
        span,
        /// This field and the next, as one span of text in the file's code page.
        text,
        /// A row of the table.
        row: Table,
        /// This field and the next, as one run of rows of the table.
        rows: Table,
        /// A key of the catalog table.
        code: Table,
    };
}

/// One case of a selected field: when the selector, masked by `mask`, equals `value`, the field
/// holds `is`.
pub fn Case(comptime Table: type) type {
    return struct { value: u32, mask: u32, is: Meaning(Table) };
}

/// What a selected field holds when none of its cases holds.
pub const Otherwise = enum {
    /// Nothing: 0 or all ones.
    nothing,
    /// A row of the table its selector, a `Table` field, names; the field is an `AnyRow`.
    selected_table_row,
    /// The first part of a key of its catalog table, whose next part its selector holds; the field is a `Key`.
    next_key_part,
};

/// A field whose meaning depends on another field of the same row, its selector. The first of
/// `cases` that holds gives the meaning; when none holds, `otherwise` does.
pub fn Selection(comptime Table: type) type {
    return struct { field: [:0]const u8, by: [:0]const u8, cases: []const Case(Table), otherwise: Otherwise };
}

/// One case of a selection as it is written: `when` is a value of the selector's type, a set of
/// flags whose set bits are the mask, or a boolean.
pub fn When(comptime R: type, comptime by: std.meta.FieldEnum(R), comptime Table: type) type {
    const S = @FieldType(R, @tagName(by));
    const W = if (@hasDecl(S, "boolean_in")) bool else S;
    return struct { when: W, is: Meaning(Table) };
}

/// The selection of field `field` of row `R` by field `by`, with its cases in the order they are tried.
pub fn select(comptime R: type, comptime Table: type, comptime field: std.meta.FieldEnum(R), comptime by: std.meta.FieldEnum(R), comptime cases: []const When(R, by, Table), comptime otherwise: Otherwise) Selection(Table) {
    const F = @FieldType(R, @tagName(field));
    switch (otherwise) {
        .nothing => {},
        .selected_table_row => if (F != AnyRow or @FieldType(R, @tagName(by)) != Table) @compileError(@tagName(field) ++ " names a row of the table " ++ @tagName(by) ++ " names only as an AnyRow selected by a Table"),
        .next_key_part => if (!@hasDecl(F, "fourcc")) @compileError(@tagName(field) ++ " is the first part of a key only as a Key"),
    }
    var out: [cases.len]Case(Table) = undefined;
    for (cases, &out) |c, *o| o.* = .{ .value = valueOf(c.when), .mask = maskOf(c.when), .is = c.is };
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

/// What the declarations of a row struct say of its table.
pub fn Meta(comptime R: type, comptime Table: type) type {
    const F = std.meta.FieldEnum(R);
    return struct {
        /// The table whose rows these are.
        table: Table,
        /// Where its rows come from.
        layer: Layer,
        /// The fields that make the key `lw_find` matches, part 1 first.
        key: []const F = &.{},
        /// The fields the rows are in non-decreasing order of.
        sorted: []const F = &.{},
        /// The fields whose role is not known.
        role_unknown: []const F = &.{},
        /// Whether LW_T_EXTENT may place single fields of the table's rows.
        placed_fields: bool = false,
        /// The fields whose meaning depends on another field.
        select: []const Selection(Table) = &.{},
        /// The row struct.
        row: type = R,

        /// Marks a value as the declaration of a table.
        pub const is_table = true;
    };
}

/// What the declarations of a row struct say of its table, with the field names spelled out.
pub fn TableMeta(comptime Table: type) type {
    return struct {
        row: type,
        table: Table,
        layer: Layer,
        key: []const [:0]const u8,
        sorted: []const [:0]const u8,
        role_unknown: []const [:0]const u8,
        placed_fields: bool,
        select: []const Selection(Table),
        /// The declaration that names the table: the row struct, or a table that shares another's row struct.
        decl: [:0]const u8,
        /// Whether the row struct serves more than one table.
        shared: bool,
    };
}

fn names(comptime fields: anytype) []const [:0]const u8 {
    var out: [fields.len][:0]const u8 = undefined;
    for (fields, &out) |f, *o| o.* = @tagName(f);
    const final = out;
    return &final;
}

fn erase(comptime Table: type, comptime m: anytype, comptime decl: [:0]const u8, comptime shared: bool) TableMeta(Table) {
    return .{ .row = m.row, .table = m.table, .layer = m.layer, .key = names(m.key), .sorted = names(m.sorted), .role_unknown = names(m.role_unknown), .placed_fields = m.placed_fields, .select = m.select, .decl = decl, .shared = shared };
}

/// Every table that module `Api` declares, by number: a row struct with a `meta` declaration, or a
/// declaration of a table whose row struct another table shares.
pub fn tableMetas(comptime Api: type) [Api.Table.count]TableMeta(Api.Table) {
    @setEvalBranchQuota(1_000_000);
    const Table = Api.Table;
    var out: [Table.count]?TableMeta(Table) = @splat(null);
    for (@typeInfo(Api).@"struct".decl_names) |name| {
        const v = @field(Api, name);
        const m = if (@TypeOf(v) == type) blk: {
            if (@typeInfo(v) != .@"struct" or !@hasDecl(v, "meta")) continue;
            break :blk erase(Table, v.meta, name, false);
        } else if (@typeInfo(@TypeOf(v)) == .@"struct" and @hasDecl(@TypeOf(v), "is_table")) erase(Table, v, name, true) else continue;
        const i = @backingInt(m.table);
        if (out[i] != null) @compileError("two declarations name table " ++ @tagName(m.table));
        out[i] = m;
    }
    var all: [Table.count]TableMeta(Table) = undefined;
    for (&all, out, 0..) |*a, o, i| a.* = o orelse @compileError("no declaration names table " ++ @tagName(@as(Table, @fromBackingInt(i))));
    return all;
}

/// What module `Api` declares of table `t`.
pub fn tableMeta(comptime Api: type, comptime t: Api.Table) TableMeta(Api.Table) {
    return (comptime tableMetas(Api))[@backingInt(t)];
}

/// What a parameter of a function is for.
pub const Role = union(enum) {
    /// A value the function reads.
    in,
    /// Where the function writes a result; never null.
    out,
    /// Where the function writes a result, or null when the caller does not want it.
    optional_out,
    /// The number of bytes or rows of the parameter at this index of the function.
    length_of: u8,
    /// The number of bytes the parameter at this index of the function can take.
    capacity_of: u8,
    /// An edit that the function ends.
    consumed,
};

/// A function of the C interface: its signature, what each parameter is for and the statuses it
/// returns.
pub fn Function(comptime Status: type, comptime Signature: type) type {
    const n = @typeInfo(Signature).@"fn".param_types.len;
    return struct {
        /// What each parameter is for, in order.
        roles: [n]Role = @splat(.in),
        /// The statuses the function returns other than success, when it returns one.
        statuses: []const Status = &.{},

        /// The signature the library exports.
        pub const signature = Signature;
    };
}

/// A heading of the C header that the declarations after it, up to the next heading, fall under.
pub const Heading = struct {};
