//! DRAFT: The description of each table at run time, as `describe` gives it: its fields with their offsets,
//! sizes, types, the tables they refer to, and the cases of a field whose meaning depends on another.

const std = @import("std");
const api = @import("api.zig");
const declare = @import("table.zig");
const Table = api.Table;
const Layer = api.table.Layer;

/// DRAFT: How a field's bytes are read.
pub const FieldType = enum(u8) { u8, u16, u32, u64, i16, i32, i64, f32, f64, fourcc, table, table_id, span, undecoded, text, row, rows, code, classed, boolean };
/// DRAFT: One case of a field whose meaning depends on another: where the selector's value masked by `mask` is `value`.
pub const Case = struct { value: u32, mask: u32, type: FieldType, refers: u16 };
/// DRAFT: One field of a table: where its bytes lie, how they are read, the table they refer to, whether its role is unknown, and the
/// selector and cases of a field whose meaning depends on another.
pub const Field = struct { name: [:0]const u8, offset: u16, size: u16, type: FieldType, is_key: u8, refers: u16, nullable: bool, role_unknown: bool, selector: ?[:0]const u8, cases: []const Case };
/// DRAFT: One table: its fields, the size of its rows and its layer.
pub const TableInfo = struct { table: [:0]const u8, fields: []const Field, row_size: u16, layer: Layer, placed_fields: bool };

const metas = declare.tableMetas(api);

fn intType(comptime T: type) FieldType {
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

const Shape = struct { type: FieldType, refers: u16 = api.no_table, nullable: bool = false };

fn selects(comptime R: type, comptime name: []const u8) bool {
    for (metas) |m| if (m.row == R) for (m.select) |s| if (std.mem.eql(u8, s.by, name) and s.otherwise == .selected_table_row) return true;
    return false;
}

fn shapeOf(comptime R: type, comptime name: []const u8, comptime F: type) Shape {
    return switch (declare.formOf(Table, F)) {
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
        else if (for (metas) |m| {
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
        }, .refers = if (sp.kind == .text) @backingInt(Table.utf8_text) else api.no_table },
        .run => |t| .{ .type = .rows, .refers = @backingInt(t) },
        .void, .untyped, .array, .@"struct", .handle, .pointer => @compileError("no field type for " ++ @typeName(F)),
    };
}

fn fieldCount(comptime R: type) usize {
    var n = 0;
    for (@typeInfo(R).@"struct".field_types) |F| n += switch (declare.formOf(Table, F)) {
        .array => |a| a.names.len,
        else => 1,
    };
    return n;
}
fn keyPart(m: declare.TableMeta(Table), name: []const u8) u8 {
    for (m.key, 1..) |k, i| if (std.mem.eql(u8, k, name)) return i;
    return 0;
}

fn caseOf(c: declare.Case(Table), comptime base: FieldType) Case {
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

fn fieldsOf(comptime m: declare.TableMeta(Table)) [fieldCount(m.row)]Field {
    @setEvalBranchQuota(1_000_000);
    const R = m.row;
    var out: [fieldCount(m.row)]Field = undefined;
    var k = 0;
    for (@typeInfo(R).@"struct".field_names, @typeInfo(R).@"struct".field_types) |name, F| {
        const role_unknown = for (m.role_unknown) |x| {
            if (std.mem.eql(u8, x, name)) break true;
        } else false;
        if (declare.formOf(Table, F) == .array) {
            const a = declare.formOf(Table, F).array;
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
            var cases: [sel.cases.len]Case = undefined;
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
    var out: [Table.count]TableInfo = undefined;
    for (metas, &out) |m, *o| {
        const fields = fieldsOf(m);
        o.* = .{ .table = @tagName(m.table), .fields = &fields, .row_size = @sizeOf(m.row), .layer = m.layer, .placed_fields = m.placed_fields };
    }
    break :blk out;
};

/// DRAFT: The fields of table `t`, as the declarations give them.
pub fn describe(t: Table) *const TableInfo {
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
pub fn field(comptime t: Table, comptime f: std.meta.FieldEnum(api.Row(t))) u16 {
    return comptime fieldIndex(t, @tagName(f)) orelse @compileError(@tagName(t) ++ "." ++ @tagName(f) ++ " is an array");
}

/// DRAFT: The size of a row of table `t`.
pub fn rowSize(t: Table) usize {
    return describe(t).row_size;
}

/// DRAFT: The rows of a table named at run time, read as that table's rows or as bytes.
pub const ErasedRows = struct {
    ptr: ?*const anyopaque,
    count: u32,

    /// DRAFT: The rows of `items`, a slice of rows.
    pub fn of(items: anytype) ErasedRows {
        return .{ .ptr = if (items.len == 0) null else items.ptr, .count = @intCast(items.len) };
    }

    pub fn asRows(r: ErasedRows, comptime t: Table) []align(api.table.row_align) const api.Row(t) {
        const p = r.ptr orelse return &.{};
        const many: [*]align(api.table.row_align) const api.Row(t) = @ptrCast(@alignCast(p));
        return many[0..r.count];
    }

    pub fn asBytes(r: ErasedRows, t: Table) []align(api.table.row_align) const u8 {
        const p = r.ptr orelse return &.{};
        const many: [*]align(api.table.row_align) const u8 = @ptrCast(@alignCast(p));
        return many[0 .. @as(usize, r.count) * rowSize(t)];
    }
};
