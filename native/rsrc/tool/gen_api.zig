//! DRAFT: Generates the C header, the description and the catalog from `src/c.zig`, the C interface in Zig form.
//!
//! Each public declaration of `c.zig` is, in order, one C declaration: a heading (`Note.heading`), a
//! function (`lw_`), or `names(x)`, which gives the Zig declaration `x` the C name of the declaration
//! that holds it. An integer constant becomes
//! a `#define`; an `opaque` or a library struct a handle; an enum with no named values a scalar
//! typedef; an enum an enumeration; a `packed struct` of booleans a set of flags; an `extern struct`
//! a struct, and a row of the tables when it declares `meta`. The rest is derived: the names of enumeration
//! values and flags, the `LW_T_` values, the row types, and the names of types in the description.
//!
//! The types, layouts and values of the declarations are read through comptime reflection of the
//! module, their doc comments by `gen_api/docs.zig`; `gen_api/header.zig`, `gen_api/json.zig` and
//! `gen_api/catalog.zig` write the three outputs from what this file shares.
//!
//! Usage: gen_api C_ROOT (header|json|catalog) [CHECKED_IN]. With CHECKED_IN it fails unless that file
//! holds what it would write; otherwise it writes to standard output.

const internal = @import("labwright_rsrc_internal");
const std = @import("std");
const c = internal.c;
const declarations = internal.declarations;

pub const entries = @typeInfo(c).@"struct".decl_names;

/// DRAFT: Every C declaration in header order: each entry of `c.zig` that is one.
pub const order = blk: {
    @setEvalBranchQuota(1_000_000);
    var out: []const [:0]const u8 = &.{};
    for (entries) |name| {
        if (kindOf(name) != .skip) out = out ++ .{name};
    }
    break :blk out;
};

comptime {
    @setEvalBranchQuota(1_000_000);
    for (declarations.all) |m| {
        const row = c.nameOf(m.row) orelse @compileError("no entry of c.zig names the row of table " ++ @tagName(m.table));
        if (!std.mem.eql(u8, row, "lw_" ++ @tagName(m.table))) @compileError("the entry of the row of table " ++ @tagName(m.table) ++ " is lw_" ++ @tagName(m.table) ++ ", not " ++ row);
    }
}

/// DRAFT: The enumerations that fields of the catalog's keyed lists hold and no entry of `c.zig` names.
/// The catalog writes them, each named `lw_` and its Zig name in snake case.
pub const catalog_enums = blk: {
    // zlinter-disable-next-line declaration_naming - a list of types, not a type
    var out: []const type = &.{};
    for (std.enums.values(internal.lw.catalog.List)) |l| for (@typeInfo(CatalogRow(l)).@"struct".field_types) |F| {
        if (CatalogRow(l).key_fields.len != 0 and declarations.formOf(F) == .enumeration and c.nameOf(F) == null and std.mem.findScalar(type, out, F) == null) out = out ++ .{F};
    };
    break :blk out;
};

pub fn CatalogRow(comptime l: internal.lw.catalog.List) type {
    return std.meta.Elem(@TypeOf(@field(internal.lw.catalog, @tagName(l))));
}

/// DRAFT: The C name of `T`: the entry of `c.zig` that names it, or the name of a catalog enumeration.
pub fn nameOf(T: type) ?[:0]const u8 {
    if (c.nameOf(T) != null or std.mem.findScalar(type, catalog_enums, T) == null) return c.nameOf(T);
    var out: [:0]const u8 = "lw";
    for (@typeName(T)[std.mem.findScalarLast(u8, @typeName(T), '.').? + 1 ..]) |ch| out = out ++ if (std.ascii.isUpper(ch)) .{ '_', std.ascii.toLower(ch) } else .{ch};
    return out;
}

/// DRAFT: The doc comments the writers give: by entry and by `entry.member`, the parameter names of
/// each function, and the doc comment of `c.zig`.
pub const Docs = struct {
    map: std.StringHashMapUnmanaged([]const u8) = .empty,
    params: std.StringHashMapUnmanaged([]const []const u8) = .empty,
    module: []const u8 = "",
};

pub fn unquote(s: []const u8) []const u8 {
    return if (std.mem.startsWith(u8, s, "@\"")) s[2 .. s.len - 1] else s;
}

pub fn upper(arena: std.mem.Allocator, s: []const u8) ![]const u8 {
    const out = try arena.alloc(u8, s.len);
    for (s, out) |ch, *o| o.* = std.ascii.toUpper(ch);
    return out;
}

pub const Kind = enum { heading, constant, handle, scalar, @"enum", flags, @"struct", table, function, skip };

/// DRAFT: What the entry `name` of `c.zig` is.
pub fn kindOf(comptime name: []const u8) Kind {
    const v = @field(c, name);
    const V = @TypeOf(v);
    if (@typeInfo(V) == .@"enum" and @hasDecl(V, "in_c_header")) return switch (v) {
        .heading => .heading,
    };
    if (@typeInfo(V) == .@"fn") return if (std.mem.startsWith(u8, name, "lw_")) .function else .skip;
    if (@typeInfo(V) != .@"struct" or !@hasDecl(V, "is_c_name")) return .skip;
    if (@typeInfo(@TypeOf(v.zig)) == .int) return .constant;
    if (@TypeOf(v.zig) != type) @compileError("c.zig names " ++ name ++ ", which is neither a type nor an integer");
    return switch (declarations.formOf(v.zig)) {
        .handle => .handle,
        .enumeration, .scalar, .table, .ref, .key, .nullable, .reserved, .fourcc, .float_bits, .version_word, .type_index, .top_position, .any_row => if (@typeInfo(v.zig).@"enum".field_names.len == 0) .scalar else .@"enum",
        .flags, .boolean => .flags,
        .@"struct", .span, .run, .array => if (@hasDecl(v.zig, "meta")) .table else .@"struct",
        .void, .untyped, .int, .float, .pointer => @compileError("c.zig names " ++ name ++ ", which the header holds no declaration of"),
    };
}

/// DRAFT: The Zig declaration that entry `name` of `c.zig` names.
pub fn declared(comptime name: []const u8) @TypeOf(@field(c, name).zig) {
    return @field(c, name).zig;
}

/// DRAFT: The name of the type entry `name` of `c.zig` in the description: the PascalCase of its C name
/// less `lw_`.
pub fn jsonName(comptime name: []const u8) []const u8 {
    var out: []const u8 = "";
    var it = std.mem.splitScalar(u8, name["lw_".len..], '_');
    while (it.next()) |w| {
        if (w.len != 0) out = out ++ .{std.ascii.toUpper(w[0])} ++ w[1..];
    }
    return out;
}

pub fn intC(T: type) []const u8 {
    const i = @typeInfo(T).int;
    return switch (i.bits) {
        8, 16, 32, 64 => (if (i.signedness == .signed) "int" else "uint") ++ std.fmt.comptimePrint("{d}", .{i.bits}) ++ "_t",
        else => @compileError("no C integer of " ++ @typeName(T)),
    };
}

pub fn cType(arena: std.mem.Allocator, T: type) ![]const u8 {
    return switch (comptime declarations.formOf(T)) {
        .table => "lw_table",
        .void, .untyped => "void",
        .float => if (T == f64) "double" else "float",
        .int => if (T == usize) "size_t" else intC(T),
        .span => "lw_span",
        .ref => |r| arena.print("lw_{s}_row", .{@tagName(r.table)}),
        .fourcc => "lw_fourcc",
        .key => |k| if (comptime c.nameOf(T)) |n| n else if (k.fourcc) "lw_fourcc" else @compileError("gen_api has no C type for " ++ @typeName(T)),
        .float_bits, .version_word, .type_index, .top_position, .enumeration, .scalar, .flags, .@"struct", .handle => comptime c.nameOf(T) orelse @compileError("no entry of c.zig names " ++ @typeName(T)),
        .boolean => |B| if (B == u8) "bool" else intC(B),
        .any_row => intC(u32),
        .nullable, .reserved => |B| intC(B),
        .pointer => |p| arena.print("{s}{s} *", .{ if (p.@"const") "const " else "", try cType(arena, p.child) }),
        .run, .array => @compileError("gen_api writes " ++ @typeName(T) ++ " as members, not as a C type"),
    };
}

pub const Gen = struct {
    arena: std.mem.Allocator,
    docs: Docs,
    out: *std.Io.Writer,
    emitted: std.StringHashMapUnmanaged(void) = .empty,

    pub fn doc(g: *Gen, key: []const u8) []const u8 {
        return g.docs.map.get(key) orelse "";
    }
};

pub fn softText(arena: std.mem.Allocator, raw: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, raw, '\n');
    var blank = false;
    var indented = false;
    while (it.next()) |line_raw| {
        const line = std.mem.trim(u8, line_raw, " ");
        if (line.len == 0) {
            blank = true;
            continue;
        }
        const starts_line = line_raw.len != 0 and line_raw[0] != ' ' and indented;
        if (out.items.len != 0) {
            if (blank) try out.appendSlice(arena, "\n\n") else if (isItem(line) or starts_line) try out.append(arena, '\n') else try out.append(arena, ' ');
        }
        indented = line_raw.len != 0 and line_raw[0] == ' ';
        blank = false;
        try out.appendSlice(arena, line);
    }
    return out.items;
}

pub fn isItem(line: []const u8) bool {
    if (std.mem.startsWith(u8, line, "- ")) return true;
    var i: usize = 0;
    while (i < line.len and std.ascii.isDigit(line[i])) i += 1;
    return i > 0 and i + 1 < line.len and line[i] == '.' and line[i + 1] == ' ';
}

pub fn roleUnknown(T: type, comptime member: []const u8) bool {
    if (!@hasDecl(T, "role_unknown")) return false;
    for (T.role_unknown) |v| if (std.mem.eql(u8, @tagName(v), member)) return true;
    return false;
}

pub fn enumPrefix(arena: std.mem.Allocator, name: []const u8) ![]const u8 {
    if (std.mem.eql(u8, name, "lw_table")) return "LW_T_";
    return arena.print("{s}_", .{try upper(arena, name)});
}

pub fn flagPrefix(arena: std.mem.Allocator, comptime name: []const u8) ![]const u8 {
    const full = try upper(arena, name);
    if (!std.mem.endsWith(u8, full, "_FLAGS")) return error.FlagSetName;
    return arena.print("{s}_FLAG_", .{full[0 .. full.len - "_FLAGS".len]});
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 3) return error.Usage;
    const docs = try @import("gen_api/docs.zig").read(init.io, arena, args[1]);
    var text: std.Io.Writer.Allocating = .init(arena);
    var g: Gen = .{ .arena = arena, .docs = docs, .out = &text.writer };
    if (std.mem.eql(u8, args[2], "header")) try @import("gen_api/header.zig").write(&g) else if (std.mem.eql(u8, args[2], "json")) try @import("gen_api/json.zig").write(&g) else if (std.mem.eql(u8, args[2], "catalog")) try @import("gen_api/catalog.zig").write(&g) else return error.Usage;
    if (args.len > 3) {
        const checked_in = try std.Io.Dir.cwd().readFileAlloc(init.io, args[3], arena, .limited(1 << 26));
        if (!std.mem.eql(u8, checked_in, text.written())) {
            std.debug.print("{s} is not what tool/gen_api.zig generates: run zig build gen\n", .{args[3]});
            return error.Stale;
        }
        return;
    }
    var buffer: [1 << 16]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buffer);
    try stdout.interface.writeAll(text.written());
    try stdout.interface.flush();
}
