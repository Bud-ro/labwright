//! DRAFT: What the library reads from the row declarations at compile time: the entry of every table,
//! the form of each declared type, rows built with blank defaults, enumerations opened to every value,
//! keys packed into one integer and the tables each build makes.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const AnyRef = lw.fields.AnyRef;
const Build = schema.Build;
const FloatBits = lw.fields.FloatBits;
const Fourcc = lw.fields.Fourcc;
const KeyOf = schema.KeyOf;
const Selection = schema.Selection;
const Span = lw.fields.Span;
const Table = lw.Table;
const TypesIn = schema.TypesIn;
const VersionWord = lw.fields.VersionWord;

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
};

fn fieldNames(comptime fields: anytype) []const [:0]const u8 {
    var out: [fields.len][:0]const u8 = undefined;
    for (fields, &out) |f, *o| o.* = @tagName(f);
    const final = out;
    return &final;
}

fn erase(R: type) Entry {
    const m = R.meta;
    return .{ .row = R, .table = m.table, .layer = m.layer, .build = switch (m.layer) {
        .derived => |b| b,
        .stored, .catalog => null,
    }, .key = fieldNames(m.key), .sorted = fieldNames(m.sorted), .role_unknown = fieldNames(m.role_unknown), .placed_fields = m.placed_fields, .select = m.select, .types_in = m.types_in };
}

const row_files = [_]type{ @import("stored.zig"), @import("derived.zig"), lw.catalog };

/// DRAFT: Every table, by number: the row struct that names it in its `meta` declaration.
pub const all: [Table.count]Entry = blk: {
    @setEvalBranchQuota(1_000_000);
    var out: [Table.count]?Entry = @splat(null);
    for (row_files) |file| for (@typeInfo(file).@"struct".decl_names) |name| {
        const member = @field(file, name);
        if (@TypeOf(member) != type or @typeInfo(member) != .@"struct" or !@hasDecl(member, "meta")) continue;
        const i = @backingInt(member.meta.table);
        if (out[i] != null) @compileError("two row structs name table " ++ @tagName(member.meta.table));
        out[i] = erase(member);
    };
    var entries: [Table.count]Entry = undefined;
    for (&entries, out, 0..) |*a, o, i| a.* = o orelse @compileError("no row struct names table " ++ @tagName(@as(Table, @fromBackingInt(i))));
    for (entries) |m| if (fieldBytes(m.row) != @sizeOf(m.row)) @compileError("the row of table " ++ @tagName(m.table) ++ " has padding");
    for (entries) |m| if (@alignOf(m.row) != Table.row_align) @compileError("the row of table " ++ @tagName(m.table) ++ " is not aligned as every row is");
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

/// DRAFT: The parts `key` of a key of the table whose row struct is `R` packed into one integer: part 1 in
/// the lowest bits, each later part directly above the one before, each as wide as its field; a span
/// part is its offset above its length.
pub fn packKey(R: type, key: KeyOf(R)) u64 {
    var v: u64 = 0;
    comptime var shift: u7 = 0;
    inline for (comptime R.meta.key) |f| {
        const part = @field(key, @tagName(f));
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

/// DRAFT: The row of the table whose row struct is `R` holding the fields `init` gives, every other field
/// blank: none, empty, zero, false, or its enumeration's member of value zero.
pub fn row(R: type, init: Init(R)) R {
    var r: R = undefined;
    inline for (@typeInfo(R).@"struct".field_names) |name| @field(r, name) = @field(init, name);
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
    /// DRAFT: A boolean held in this integer (`lw.fields.Bool`).
    boolean: type,
    /// DRAFT: An unsigned integer with all ones for none (`lw.fields.Optional` of an integer).
    nullable: type,
    /// DRAFT: Padding of this integer that is zero (`lw.fields.Reserved`).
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
    /// DRAFT: A key of a catalog table (`lw.fields.Key`).
    key: struct { table: Table, int: type, fourcc: bool },
    /// DRAFT: A row of a table (`lw.fields.Ref`, or `lw.fields.Optional` of one).
    ref: struct { table: Table, nullable: bool },
    /// DRAFT: Rows of a table (`lw.fields.Run`).
    run: Table,
    /// DRAFT: Bytes of a pool (`Span`).
    span: struct { kind: Span.Kind, pool: Span.Pool },
    /// DRAFT: One element per name (`lw.fields.Rect`, `lw.fields.Point`, `lw.fields.Size`, `lw.fields.Colors`).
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
    if (T == lw.Type.Index) return .type_index;
    if (T == lw.Type.TopPosition) return .top_position;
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
