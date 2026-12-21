//! The description of each table at run time, as `describe` gives it: its fields with their offsets,
//! sizes, types, the tables they refer to, and the cases of a field whose meaning depends on another.

const std = @import("std");
const api = @import("api.zig");
const declare = @import("table.zig");
const Table = api.Table;
const Layer = api.table.Layer;

/// How a field's bytes are read, as `describe` gives it.
pub const FieldType = enum(u8) { u8, u16, u32, u64, i16, i32, i64, f32, f64, fourcc, table, table_id, span, undecoded, text, row, rows, code, classed, boolean };
/// One case of a field whose meaning depends on another.
pub const Case = extern struct { value: u32, mask: u32, type: FieldType, reserved: u8, refers: u16 };
/// One field of a table as `describe` gives it.
pub const Field = extern struct { name: [*:0]const u8, doc: [*:0]const u8, offset: u16, size: u16, type: FieldType, is_key: u8, refers: u16, values: ?[*:0]const u8, flags: FieldFlags, case_count: u16, selector: ?[*:0]const u8, cases: ?[*]const Case };
/// What else holds of a field.
pub const FieldFlags = packed struct(u16) { nullable: bool = false, open: bool = false, sorted: bool = false, role_unknown: bool = false, _: u12 = 0 };
/// One table as `describe` gives it.
pub const TableInfo = extern struct { table: [*:0]const u8, name: [*:0]const u8, doc: [*:0]const u8, fields: [*]const Field, field_count: u16, row_size: u16, layer: Layer, placed_fields: u8 };

const metas = declare.tableMetas(api);

fn snake(comptime pascal: []const u8) [:0]const u8 {
    comptime {
        var out: []const u8 = "lw_";
        for (pascal, 0..) |ch, i| {
            if (std.ascii.isUpper(ch)) {
                const prev_lower = i > 0 and (std.ascii.isLower(pascal[i - 1]) or std.ascii.isDigit(pascal[i - 1]));
                const next_lower = i + 1 < pascal.len and std.ascii.isLower(pascal[i + 1]);
                if (i > 0 and (prev_lower or (next_lower and std.ascii.isUpper(pascal[i - 1])))) out = out ++ "_";
                out = out ++ &[_]u8{std.ascii.toLower(ch)};
            } else out = out ++ &[_]u8{ch};
        }
        const final = out[0..out.len].* ++ [_:0]u8{};
        return &final;
    }
}

fn declName(comptime T: type) ?[]const u8 {
    inline for (api.sections) |S| for (@typeInfo(S).@"struct".decl_names) |name| {
        const v = @field(S, name);
        if (@TypeOf(v) == type and v == T) return name;
    };
    return null;
}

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

const Shape = struct { type: FieldType, refers: u16 = api.no_table, flags: FieldFlags = .{}, values: ?[*:0]const u8 = null };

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
        .ref => |r| .{ .type = .row, .refers = @backingInt(r.table), .flags = .{ .nullable = r.nullable } },
        .key => |k| if (k.fourcc)
            .{ .type = .fourcc, .refers = @backingInt(k.table) }
        else if (for (metas) |m| {
            if (m.row == R) break m.table == k.table;
        } else false)
            .{ .type = intType(k.int) }
        else
            .{ .type = .code, .refers = @backingInt(k.table) },
        .nullable => |B| .{ .type = intType(B), .flags = .{ .nullable = true } },
        .reserved => |B| .{ .type = intType(B) },
        .enumeration, .scalar => .{ .type = intType(@typeInfo(F).@"enum".tag_type), .values = snake(declName(F) orelse @compileError("no declaration of " ++ @typeName(F))), .flags = .{ .open = @typeInfo(F).@"enum".mode == .nonexhaustive } },
        .flags => .{ .type = intType(@typeInfo(F).@"struct".backing_integer.?), .values = snake(declName(F) orelse @compileError("no declaration of " ++ @typeName(F))) },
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
fn contains(list: []const [:0]const u8, name: []const u8) bool {
    for (list) |x| if (std.mem.eql(u8, x, name)) return true;
    return false;
}

fn keyPart(m: declare.TableMeta(Table), name: []const u8) u8 {
    for (m.key, 1..) |k, i| if (std.mem.eql(u8, k, name)) return i;
    return 0;
}

fn caseType(is: declare.Meaning(Table), comptime base: FieldType) Case {
    return switch (is) {
        .int => .{ .value = 0, .mask = 0, .type = if (base == .u8 or base == .u16) base else .u32, .reserved = 0, .refers = api.no_table },
        .fourcc => .{ .value = 0, .mask = 0, .type = .fourcc, .reserved = 0, .refers = api.no_table },
        .span => .{ .value = 0, .mask = 0, .type = .span, .reserved = 0, .refers = api.no_table },
        .text => .{ .value = 0, .mask = 0, .type = .text, .reserved = 0, .refers = @backingInt(Table.utf8_text) },
        .row => |t| .{ .value = 0, .mask = 0, .type = .row, .reserved = 0, .refers = @backingInt(t) },
        .rows => |t| .{ .value = 0, .mask = 0, .type = .rows, .reserved = 0, .refers = @backingInt(t) },
        .code => |t| .{ .value = 0, .mask = 0, .type = .code, .reserved = 0, .refers = @backingInt(t) },
        .code_in => |k| .{ .value = 0, .mask = 0, .type = .code, .reserved = 0, .refers = @backingInt(k.table) },
        .type_index, .top_position => .{ .value = 0, .mask = 0, .type = .u32, .reserved = 0, .refers = api.no_table },
    };
}

fn fieldsOf(comptime m: declare.TableMeta(Table)) [fieldCount(m.row)]Field {
    @setEvalBranchQuota(1_000_000);
    const R = m.row;
    var out: [fieldCount(m.row)]Field = undefined;
    var k = 0;
    for (@typeInfo(R).@"struct".field_names, @typeInfo(R).@"struct".field_types) |name, F| {
        const sorted = contains(m.sorted, name);
        const role_unknown = contains(m.role_unknown, name);
        if (declare.formOf(Table, F) == .array) {
            const a = declare.formOf(Table, F).array;
            for (a.names) |e| {
                const s = shapeOf(R, e, a.element);
                var flags = s.flags;
                flags.sorted = sorted;
                flags.role_unknown = role_unknown;
                out[k] = .{ .name = name ++ "_" ++ e, .doc = "", .offset = @offsetOf(R, name) + @offsetOf(F, e), .size = @sizeOf(a.element), .type = s.type, .is_key = 0, .refers = s.refers, .values = s.values, .flags = flags, .case_count = 0, .selector = null, .cases = null };
                k += 1;
            }
            continue;
        }
        const s = shapeOf(R, name, F);
        var flags = s.flags;
        flags.sorted = sorted;
        flags.role_unknown = role_unknown;
        var f: Field = .{ .name = name, .doc = "", .offset = @offsetOf(R, name), .size = @sizeOf(F), .type = s.type, .is_key = keyPart(m, name), .refers = s.refers, .values = s.values, .flags = flags, .case_count = 0, .selector = null, .cases = null };
        for (m.select) |sel| if (std.mem.eql(u8, sel.field, name)) {
            var cases: [sel.cases.len]Case = undefined;
            for (sel.cases, &cases) |c, *o| {
                o.* = caseType(c.is, s.type);
                o.value = c.value;
                o.mask = c.mask;
            }
            const final = cases;
            f.selector = sel.by;
            f.case_count = sel.cases.len;
            f.cases = if (sel.cases.len == 0) null else &final;
        };
        out[k] = f;
        k += 1;
    }
    return out;
}

const infos = blk: {
    @setEvalBranchQuota(10_000_000);
    var out: [Table.count]TableInfo = undefined;
    for (metas, &out) |m, *o| {
        const fields = fieldsOf(m);
        const row_decl = declName(m.row).?;
        o.* = .{ .table = @tagName(m.table), .name = snake(row_decl), .doc = "", .fields = &fields, .field_count = fields.len, .row_size = @sizeOf(m.row), .layer = m.layer, .placed_fields = @intFromBool(m.placed_fields) };
    }
    break :blk out;
};

/// The fields of table `t`, as the declarations give them.
pub fn describe(t: Table) *const TableInfo {
    return &infos[@backingInt(t)];
}

/// The index of field `name` of table `t` among its fields, each element of an array counted as one,
/// or null when it has none of that name.
pub fn fieldIndex(t: Table, name: []const u8) ?u16 {
    const info = describe(t);
    for (info.fields[0..info.field_count], 0..) |f, i| if (std.mem.eql(u8, std.mem.span(f.name), name)) return @intCast(i);
    return null;
}

/// The index of field `f` of table `t` among its fields, known at compile time; a field that is an
/// array, counted as its elements, has no one index and is a compile error.
pub fn field(comptime t: Table, comptime f: std.meta.FieldEnum(api.Row(t))) u16 {
    return comptime fieldIndex(t, @tagName(f)) orelse @compileError(@tagName(t) ++ "." ++ @tagName(f) ++ " is an array");
}

/// The size of a row of table `t`.
pub fn rowSize(t: Table) usize {
    return describe(t).row_size;
}

/// The name of rule `rule`, or null for a value that is not a rule.
pub fn ruleName(rule: u16) ?[*:0]const u8 {
    inline for (@typeInfo(api.Rule).@"enum".field_names, @typeInfo(api.Rule).@"enum".field_values) |name, v| {
        if (v == rule) return name;
    }
    return null;
}
