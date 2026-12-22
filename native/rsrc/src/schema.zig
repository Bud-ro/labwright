//! DRAFT: How a table is declared, and what the declarations say of it. A table's row struct carries a
//! `meta` declaration (`Meta`) that names its table, its layer, its key fields, its sorted fields,
//! its fields whose role is not known and the fields whose meaning depends on another (`select`).
//! Every name such a declaration holds is a field enumeration of the row, so a misspelled or removed
//! field fails to compile. At compile time `of(t)` gives what the declarations say of table `t`; at run
//! time `describe(t)` gives its fields with their offsets, sizes, types, the tables they refer to, and
//! the cases of a field whose meaning depends on another.

const api = @import("api.zig");
const lw = @import("labwright_rsrc.zig");
const std = @import("std");
const AnyRef = lw.AnyRef;
const Fourcc = lw.Fourcc;
const Optional = lw.Optional;
const Span = lw.Span;
const Table = lw.Table;
const VersionWord = lw.VersionWord;

/// DRAFT: a row, or a uint32_t that has no value
pub const none: u32 = std.math.maxInt(u32);

/// DRAFT: a table, or a uint16_t that has no value
pub const no_table: u16 = std.math.maxInt(u16);

/// DRAFT: a field index that has no value
pub const no_field: u16 = std.math.maxInt(u16);

/// DRAFT: A boolean held in an unsigned integer of `T`: 0 for false, 1 for true.
pub fn Bool(T: type) type {
    return packed struct(T) {
        set: bool,
        _: @Int(.unsigned, @bitSizeOf(T) - 1) = 0,

        /// DRAFT: The integer the boolean is held in.
        pub const boolean_in = T;
    };
}

/// DRAFT: Padding that the file does not hold, and is zero.
pub fn Reserved(T: type) type {
    return enum(T) {
        zero = 0,
        _,
    };
}

/// DRAFT: A rectangle as an array: left, top, right, bottom.
pub fn Rect(T: type) type {
    return extern struct {
        left: T,
        top: T,
        right: T,
        bottom: T,

        /// DRAFT: The C header holds it as an array of its fields.
        pub const CArray: type = T;
    };
}

/// DRAFT: A point as an array: x, y.
pub fn Point(T: type) type {
    return extern struct {
        x: T,
        y: T,

        /// DRAFT: The C header holds it as an array of its fields.
        pub const CArray: type = T;
    };
}

/// DRAFT: A size as an array: width, height.
pub fn Size(T: type) type {
    return extern struct {
        width: T,
        height: T,

        /// DRAFT: The C header holds it as an array of its fields.
        pub const CArray: type = T;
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
    pub const CArray = Optional(u32);
};

/// DRAFT: The bits of an IEEE single-precision float.
pub const FloatBits = enum(u32) {
    _,

    /// DRAFT: The float.
    pub fn value(f: FloatBits) f32 {
        return @bitCast(@backingInt(f));
    }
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
pub const Origin = union(Table.Layer) {
    stored,
    derived: Build,
    catalog,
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

/// DRAFT: What the declarations of a row struct say of its table.
pub fn Meta(R: type) type {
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
        select: []const Selection = &.{},
        /// DRAFT: Which pool the type indices and top-level positions of the rows count in.
        types_in: TypesIn = .none,
        /// DRAFT: The row struct.
        row: type = R,

        /// DRAFT: Marks a value as the declaration of a table.
        pub const is_table = true;
    };
}

/// DRAFT: A field whose meaning depends on another field of the same row, its selector. The first of
/// `cases` that holds gives the meaning; when none holds, `otherwise` does.
pub const Selection = struct {
    field: [:0]const u8,
    by: [:0]const u8,
    cases: []const Case,
    otherwise: Otherwise,

    /// DRAFT: One case of a selected field: when the selector, masked by `mask`, equals `value`, and `also`
    /// holds where there is one, the field holds `is`.
    pub const Case = struct { value: u32, mask: u32, also: ?Also = null, is: Meaning };

    /// DRAFT: What a field holds when a case of its selector holds.
    pub const Meaning = union(enum) {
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

    /// DRAFT: What a selected field holds when none of its cases holds.
    pub const Otherwise = enum {
        /// DRAFT: Nothing: 0 or all ones.
        nothing,
        /// DRAFT: A row of the table its selector, a `Table` field, names; the field is an `AnyRef`.
        selected_table_row,
        /// DRAFT: The first part of a key of its catalog table, whose next part its selector holds; the field is a `Key`.
        next_key_part,
    };

    /// DRAFT: A second condition of a case: field `field`, masked by `mask`, equals `value`.
    pub const Also = struct { field: [:0]const u8, value: u32, mask: u32 };
};

/// DRAFT: The second condition of a case that field `by` of row `R` holds `when`: a value of the field's
/// type, a set of flags whose set bits are the mask, or a boolean.
pub fn also(R: type, comptime by: std.meta.FieldEnum(R), comptime when: AlsoWhen(R, by)) Selection.Also {
    return .{ .field = @tagName(by), .value = valueOf(when), .mask = maskOf(when) };
}

fn AlsoWhen(R: type, comptime by: std.meta.FieldEnum(R)) type {
    const S = @FieldType(R, @tagName(by));
    return if (@hasDecl(S, "boolean_in")) bool else S;
}

/// DRAFT: One case of a selection as it is written: `when` is a value of the selector's type, a set of
/// flags whose set bits are the mask, or a boolean.
pub fn When(R: type, comptime by: std.meta.FieldEnum(R)) type {
    const S = @FieldType(R, @tagName(by));
    const W = if (@hasDecl(S, "boolean_in")) bool else S;
    return struct { when: W, also: ?Selection.Also = null, is: Selection.Meaning };
}

/// DRAFT: The selection of field `field` of row `R` by field `by`, with its cases in the order they are tried.
pub fn select(R: type, comptime selected: std.meta.FieldEnum(R), comptime by: std.meta.FieldEnum(R), comptime cases: []const When(R, by), comptime otherwise: Selection.Otherwise) Selection {
    const F = @FieldType(R, @tagName(selected));
    switch (otherwise) {
        .nothing => {},
        .selected_table_row => if (F != AnyRef or @FieldType(R, @tagName(by)) != Table) @compileError(@tagName(selected) ++ " names a row of the table " ++ @tagName(by) ++ " names only as an AnyRef selected by a Table"),
        .next_key_part => if (formOf(F) != .key) @compileError(@tagName(selected) ++ " is the first part of a key only as a Key"),
    }
    var out: [cases.len]Selection.Case = undefined;
    for (cases, &out) |c, *o| o.* = .{ .value = valueOf(c.when), .mask = maskOf(c.when), .also = c.also, .is = c.is };
    const final = out;
    return .{ .field = @tagName(selected), .by = @tagName(by), .cases = &final, .otherwise = otherwise };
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

/// DRAFT: What the declarations of a row struct say of its table, with the field names spelled out.
pub const Entry = struct {
    row: type,
    table: Table,
    layer: Table.Layer,
    build: ?Build,
    key: []const [:0]const u8,
    sorted: []const [:0]const u8,
    role_unknown: []const [:0]const u8,
    placed_fields: bool,
    select: []const Selection,
    types_in: TypesIn,
    /// DRAFT: The declaration that names the table: the row struct, or a table that shares another's row struct.
    decl: [:0]const u8,
    /// DRAFT: Whether the row struct serves more than one table.
    shared: bool,
};

fn fieldNames(comptime fields: anytype) []const [:0]const u8 {
    var out: [fields.len][:0]const u8 = undefined;
    for (fields, &out) |f, *o| o.* = @tagName(f);
    const final = out;
    return &final;
}

fn erase(comptime m: anytype, comptime decl: [:0]const u8, comptime shared: bool) Entry {
    return .{ .row = m.row, .table = m.table, .layer = m.layer, .build = switch (m.layer) {
        .derived => |b| b,
        .stored, .catalog => null,
    }, .key = fieldNames(m.key), .sorted = fieldNames(m.sorted), .role_unknown = fieldNames(m.role_unknown), .placed_fields = m.placed_fields, .select = m.select, .types_in = m.types_in, .decl = decl, .shared = shared };
}

const namespaces = [_]type{ lw.catalog, lw.links, lw.types, lw.sections, lw.heaps, lw.objects, lw.container, lw.diagram };

/// DRAFT: Every table that the declarations name, by number: a row struct with a `meta` declaration,
/// or a declaration of a table whose row struct another table shares.
pub const all: [Table.count]Entry = blk: {
    @setEvalBranchQuota(1_000_000);
    var out: [Table.count]?Entry = @splat(null);
    for (@typeInfo(api).@"struct".decl_names) |name| {
        const v = @field(api, name);
        const m = if (@TypeOf(v) == type) inner: {
            if (@typeInfo(v) != .@"struct" or !@hasDecl(v, "meta")) continue;
            break :inner erase(v.meta, name, false);
        } else if (@typeInfo(@TypeOf(v)) == .@"struct" and @hasDecl(@TypeOf(v), "is_table")) erase(v, name, true) else continue;
        const i = @backingInt(m.table);
        if (out[i] != null) @compileError("two declarations name table " ++ @tagName(m.table));
        out[i] = m;
    }
    for (namespaces) |ns| for (@typeInfo(ns).@"struct".decl_names) |name| {
        const member = @field(ns, name);
        if (@TypeOf(member) != type or @typeInfo(member) != .@"struct") continue;
        if (@hasDecl(member, "meta")) {
            const i = @backingInt(member.meta.table);
            if (out[i] != null) @compileError("two declarations name table " ++ @tagName(member.meta.table));
            out[i] = erase(member.meta, name, false);
            continue;
        }
        for (@typeInfo(member).@"struct".decl_names) |d| {
            const v = @field(member, d);
            if (@typeInfo(@TypeOf(v)) != .@"struct" or !@hasDecl(@TypeOf(v), "is_table")) continue;
            const i = @backingInt(v.table);
            if (out[i] != null) @compileError("two declarations name table " ++ @tagName(v.table));
            out[i] = erase(v, d, true);
        }
    };
    var entries: [Table.count]Entry = undefined;
    for (&entries, out, 0..) |*a, o, i| a.* = o orelse @compileError("no declaration names table " ++ @tagName(@as(Table, @fromBackingInt(i))));
    for (entries) |m| if (fieldBytes(m.row) != @sizeOf(m.row)) @compileError("the row of table " ++ @tagName(m.table) ++ " has padding");
    break :blk entries;
};

fn fieldBytes(R: type) usize {
    var n = 0;
    for (@typeInfo(R).@"struct".field_types) |F| n += @sizeOf(F);
    return n;
}

/// DRAFT: What the declarations say of table `t`.
pub fn of(comptime t: Table) Entry {
    @setEvalBranchQuota(1_000_000);
    return (comptime all)[@backingInt(t)];
}

/// DRAFT: What a field of type `F` holds when a builder sets nothing: none, empty, zero, false, or the
/// enumeration's member of value zero; null for a field the builder must set.
fn blankOf(F: type) ?F {
    return switch (formOf(F)) {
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
pub fn Init(R: type) type {
    const s = @typeInfo(R).@"struct";
    var attrs: [s.field_names.len]std.lang.Type.Struct.FieldAttributes = undefined;
    for (s.field_types, &attrs) |F, *a| a.* = .{ .default_value_ptr = if (blankOf(F)) |v| &v else null };
    return @Struct(.auto, null, s.field_names, s.field_types, &attrs);
}

/// DRAFT: The enum `E` made non-exhaustive, so that it can hold any value of its tag type.
pub fn Open(E: type) type {
    const info = @typeInfo(E).@"enum";
    if (info.mode == .nonexhaustive) return E;
    var values: [info.field_values.len]info.tag_type = undefined;
    for (&values, info.field_values) |*v, x| v.* = x;
    return @Enum(info.tag_type, .nonexhaustive, info.field_names, &values);
}

/// DRAFT: The parts of the key of table `t`, as `lw_find` matches them, part 1 first.
pub fn KeyOf(comptime t: Table) type {
    const m = of(t);
    var parts: [m.key.len]type = undefined;
    for (m.key, &parts) |name, *T| T.* = @FieldType(m.row, name);
    return @Struct(.auto, null, m.key, &parts, &@splat(.{}));
}

/// DRAFT: The key `lw_find` takes for the parts `key` of a key of table `t`: part 1 in the lowest bits,
/// each later part directly above the one before, each as wide as its field; a span part is its
/// offset above its length.
pub fn packKey(comptime t: Table, key: KeyOf(t)) u64 {
    const m = comptime of(t);
    var v: u64 = 0;
    comptime var shift: u7 = 0;
    inline for (m.key) |name| {
        const part = @field(key, name);
        const P = @TypeOf(part);
        const bits = @bitSizeOf(P);
        const raw: u64 = switch (comptime formOf(P)) {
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

/// DRAFT: The tables that `b` builds, in table order.
pub fn builtBy(comptime b: Build) []const Table {
    @setEvalBranchQuota(100_000);
    var out: [all.len]Table = undefined;
    var n = 0;
    for (all) |m| {
        if (m.build != b) continue;
        out[n] = m.table;
        n += 1;
    }
    const final = out[0..n].*;
    return &final;
}

/// DRAFT: The groups of derived tables that one call builds together: the tables each `Build` but
/// `parse` builds.
pub const build_groups: []const []const Table = blk: {
    @setEvalBranchQuota(100_000);
    var out: [std.enums.values(Build).len - 1][]const Table = undefined;
    var n = 0;
    for (std.enums.values(Build)) |b| {
        if (b == .parse) continue;
        out[n] = builtBy(b);
        if (out[n].len == 0) @compileError("no table is built by " ++ @tagName(b));
        n += 1;
    }
    const final = out;
    break :blk &final;
};

/// DRAFT: The row of table `t` holding the fields `init` gives, every other field blank: none, empty, zero,
/// false, or its enumeration's member of value zero.
pub fn row(comptime t: Table, init: Init(lw.Row(t))) lw.Row(t) {
    var r: lw.Row(t) = undefined;
    inline for (@typeInfo(lw.Row(t)).@"struct".field_names) |name| @field(r, name) = @field(init, name);
    return r;
}

/// DRAFT: What a type of the declarations holds: a field of a row, a parameter or result of a function,
/// or a declared type. `formOf` gives it; every reader of the declarations switches on it.
pub const Form = union(enum) {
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
    /// DRAFT: `AnyRef`.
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
    span: struct { kind: Span.Kind, pool: Span.Pool },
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

/// DRAFT: What `T`, a type of the declarations of the tables, holds.
pub fn formOf(T: type) Form {
    @setEvalBranchQuota(10_000_000);
    if (T == Table or T == Open(Table)) return .table;
    if (T == Fourcc) return .fourcc;
    if (T == FloatBits) return .float_bits;
    if (T == VersionWord) return .version_word;
    if (T == lw.types.Index) return .type_index;
    if (T == lw.types.TopPosition) return .top_position;
    if (T == AnyRef) return .any_row;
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
        else if (@hasDecl(T, "CArray"))
            .{ .array = .{ .element = T.CArray, .names = s.field_names } }
        else switch (s.layout) {
            .@"packed" => .flags,
            .@"extern" => if (@hasDecl(T, "table")) .{ .run = T.table } else .@"struct",
            .auto => .handle,
        },
        else => @compileError("the declarations hold no " ++ @typeName(T)),
    };
}

/// DRAFT: One table as the declarations describe it at run time: its fields, the size of its rows and its layer.
pub const Description = struct {
    table: [:0]const u8,
    fields: []const Field,
    row_size: u16,
    layer: Table.Layer,
    placed_fields: bool,

    /// DRAFT: One field of a table: where its bytes lie, how they are read, the table they refer to, whether its role is unknown, and the
    /// selector and cases of a field whose meaning depends on another.
    pub const Field = struct {
        name: [:0]const u8,
        offset: u16,
        size: u16,
        type: Type,
        is_key: u8,
        refers: u16,
        nullable: bool,
        role_unknown: bool,
        selector: ?[:0]const u8,
        cases: []const Case,

        /// DRAFT: How a field's bytes are read.
        pub const Type = enum(u8) { u8, u16, u32, u64, i16, i32, i64, f32, f64, fourcc, table, table_id, span, undecoded, text, row, rows, code, classed, boolean };
        /// DRAFT: One case of a field whose meaning depends on another: where the selector's value masked by `mask` is `value`.
        pub const Case = struct { value: u32, mask: u32, type: Type, refers: u16 };
    };
};

fn intType(T: type) Description.Field.Type {
    const i = @typeInfo(T).int;
    return switch (i.signedness) {
        .unsigned => switch (i.bits) {
            8 => .u8,
            16 => .u16,
            32 => .u32,
            64 => .u64,
            else => @compileError("no field type for " ++ @typeName(T)),
        },
        .signed => switch (i.bits) {
            16 => .i16,
            32 => .i32,
            64 => .i64,
            else => @compileError("no field type for " ++ @typeName(T)),
        },
    };
}

const Shape = struct { type: Description.Field.Type, refers: u16 = no_table, nullable: bool = false };

fn selects(R: type, comptime name: []const u8) bool {
    for (all) |m| if (m.row == R) for (m.select) |s| if (std.mem.eql(u8, s.by, name) and s.otherwise == .selected_table_row) return true;
    return false;
}

fn shapeOf(R: type, comptime name: []const u8, F: type) Shape {
    return switch (formOf(F)) {
        .table => .{ .type = if (selects(R, name)) .table else .table_id },
        .float => .{ .type = if (F == f64) .f64 else .f32 },
        .float_bits => .{ .type = .f32 },
        .fourcc => .{ .type = .fourcc },
        .version_word, .type_index, .top_position => .{ .type = .u32 },
        .any_row => .{ .type = .row },
        .int => .{ .type = intType(F) },
        .ref => |r| .{ .type = .row, .refers = @backingInt(r.table), .nullable = r.nullable },
        .key => |k| if (k.fourcc)
            .{ .type = .fourcc, .refers = @backingInt(k.table) }
        else if (for (all) |m| {
            if (m.row == R) break m.table == k.table;
        } else false)
            .{ .type = intType(k.int) }
        else
            .{ .type = .code, .refers = @backingInt(k.table) },
        .nullable => |B| .{ .type = intType(B), .nullable = true },
        .reserved => |B| .{ .type = intType(B) },
        .enumeration, .scalar => .{ .type = intType(@typeInfo(F).@"enum".tag_type) },
        .flags => .{ .type = intType(@typeInfo(F).@"struct".backing_integer.?) },
        .boolean => .{ .type = .boolean },
        .span => |sp| .{ .type = switch (sp.kind) {
            .text => .text,
            .utf8 => .text,
            .bytes => .span,
            .undecoded => .undecoded,
            .classed => .classed,
        }, .refers = if (sp.kind == .text) @backingInt(Table.utf8_text) else no_table },
        .run => |t| .{ .type = .rows, .refers = @backingInt(t) },
        .void, .untyped, .array, .@"struct", .handle, .pointer => @compileError("no field type for " ++ @typeName(F)),
    };
}

fn fieldCount(R: type) usize {
    var n = 0;
    for (@typeInfo(R).@"struct".field_types) |F| n += switch (formOf(F)) {
        .array => |a| a.names.len,
        else => 1,
    };
    return n;
}
fn keyPart(m: Entry, name: []const u8) u8 {
    for (m.key, 1..) |k, i| if (std.mem.eql(u8, k, name)) return i;
    return 0;
}

fn caseOf(c: Selection.Case, comptime base: Description.Field.Type) Description.Field.Case {
    const shape: Shape = switch (c.is) {
        .int => .{ .type = if (base == .u8 or base == .u16) base else .u32 },
        .fourcc => .{ .type = .fourcc },
        .span => .{ .type = .span },
        .text => .{ .type = .text, .refers = @backingInt(Table.utf8_text) },
        .row => |t| .{ .type = .row, .refers = @backingInt(t) },
        .rows => |t| .{ .type = .rows, .refers = @backingInt(t) },
        .code => |t| .{ .type = .code, .refers = @backingInt(t) },
        .code_in => |k| .{ .type = .code, .refers = @backingInt(k.table) },
        .type_index, .top_position => .{ .type = .u32 },
    };
    return .{ .value = c.value, .mask = c.mask, .type = shape.type, .refers = shape.refers };
}

fn fieldsOf(comptime m: Entry) [fieldCount(m.row)]Description.Field {
    @setEvalBranchQuota(1_000_000);
    const R: type = m.row;
    var out: [fieldCount(m.row)]Description.Field = undefined;
    var k = 0;
    for (@typeInfo(R).@"struct".field_names, @typeInfo(R).@"struct".field_types) |name, F| {
        const role_unknown = for (m.role_unknown) |x| {
            if (std.mem.eql(u8, x, name)) break true;
        } else false;
        if (formOf(F) == .array) {
            const a = formOf(F).array;
            for (a.names) |e| {
                const s = shapeOf(R, e, a.element);
                out[k] = .{ .name = name ++ "_" ++ e, .offset = @offsetOf(R, name) + @offsetOf(F, e), .size = @sizeOf(a.element), .type = s.type, .is_key = 0, .refers = s.refers, .nullable = s.nullable, .role_unknown = role_unknown, .selector = null, .cases = &.{} };
                k += 1;
            }
            continue;
        }
        const s = shapeOf(R, name, F);
        out[k] = .{ .name = name, .offset = @offsetOf(R, name), .size = @sizeOf(F), .type = s.type, .is_key = keyPart(m, name), .refers = s.refers, .nullable = s.nullable, .role_unknown = role_unknown, .selector = null, .cases = &.{} };
        for (m.select) |sel| if (std.mem.eql(u8, sel.field, name)) {
            var cases: [sel.cases.len]Description.Field.Case = undefined;
            for (sel.cases, &cases) |c, *o| o.* = caseOf(c, s.type);
            const final = cases;
            out[k].selector = sel.by;
            out[k].cases = &final;
        };
        k += 1;
    }
    return out;
}

const infos = blk: {
    @setEvalBranchQuota(10_000_000);
    var out: [Table.count]Description = undefined;
    for (all, &out) |m, *o| {
        const fields = fieldsOf(m);
        o.* = .{ .table = @tagName(m.table), .fields = &fields, .row_size = @sizeOf(m.row), .layer = m.layer, .placed_fields = m.placed_fields };
    }
    break :blk out;
};

/// DRAFT: The fields of table `t`, as the declarations give them.
pub fn describe(t: Table) *const Description {
    return &infos[@backingInt(t)];
}

/// DRAFT: The index of field `name` of table `t` among its fields, each element of an array counted as one,
/// or null when it has none of that name.
pub fn fieldIndex(t: Table, name: []const u8) ?u16 {
    for (describe(t).fields, 0..) |f, i| if (std.mem.eql(u8, f.name, name)) return @intCast(i);
    return null;
}

/// DRAFT: The index of field `f` of table `t` among its fields, known at compile time; a field that is an
/// array, counted as its elements, has no one index and is a compile error.
pub fn field(comptime t: Table, comptime f: std.meta.FieldEnum(lw.Row(t))) u16 {
    return comptime fieldIndex(t, @tagName(f)) orelse @compileError(@tagName(t) ++ "." ++ @tagName(f) ++ " is an array");
}
