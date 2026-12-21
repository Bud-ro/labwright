//! Generates the C header and the description from the declarations of `src/api.zig` and the C
//! functions of `src/labwright_rsrc.zig`.
//!
//! The declarations are read twice: their types, layouts and values through comptime reflection
//! of the module, and their doc comments by parsing the files `api.zig` imports with `std.zig.Ast`.
//! The doc comment of `api.header` opens the header. Every file of `api.headings` becomes a heading,
//! its doc comment the heading's text, and every public declaration of `api.sections` becomes, in
//! order, a C declaration and an entry of the description: an integer constant a `#define`; an `opaque` or a library
//! struct a handle; an enum with no named values a scalar typedef; an enum an enumeration; a `packed
//! struct` of booleans a set of flags; an `extern struct` a struct, and a row of the tables when it
//! declares `meta`; a `table.Meta` value a table whose row struct another table shares. Public
//! functions and the `table` namespace are the Zig interface alone. The functions of `c_functions`
//! follow every declaration, in source order.
//!
//! Usage: gen_api DECLARATIONS FUNCTIONS (header|json|catalog) [CHECKED_IN]. The catalog is the rows
//! of the keyed catalog tables, read from the library's own catalog sources. With CHECKED_IN it fails
//! unless that file holds what it would write; otherwise it writes to standard output.
//!
//! The description is JSON, one object:
//!   - "format": "labwright_rsrc description"; "version": the version of this format, an integer
//!     that grows when a member changes meaning or goes away; "library": "labwright_rsrc";
//!     "c_header": the header's file name; "doc": the module's documentation.
//!   - "order": every declaration in source order, then every function, as {"kind", "name"}; a
//!     kind is "heading", "constant", "handle", "scalar", "enum", "flags", "struct", "table" or
//!     "function".
//!   - "headings", "constants", "handles", "scalars", "enums", "flags", "structs", "tables",
//!     "functions": the declarations of each kind, each with "name" (the Zig name), "c_name" and
//!     "doc". A doc is {"summary", "body"}: the first sentence, then the rest, where "\n\n" parts
//!     paragraphs and "\n" starts an item of a list.
//!   - A type is an object whose "kind" is one of: "int" (bits, signed); "float" (bits); "bool"
//!     (bits); "nullable" (bits: all ones is no value); "reserved" (bits: zero); "fourcc";
//!     "float_bits" (a float's bits in a u32); "key" (table, bits, fourcc: a key of a catalog
//!     table); "enum" (name); "flags" (name); "table" (the u16 number of a table); "row" (table,
//!     optional); "any_row" (a u32 row of the table that the field's selector names); "run"
//!     (table: a u32 first row and a u32 count); "span" (span: text, utf8, bytes, undecoded or
//!     classed; pool: document or catalog; a u32 offset and a u32 length); "array" (element,
//!     names: one element per name); "struct" (name); "handle" (name); "pointer" (to, const, many,
//!     nullable); "void".
//!   - An enum: "backing" an int type, "open" when a field may hold values it does not name,
//!     "c_prefix" the prefix of its C value names, and "values", each with "name", "c_name",
//!     "value", "doc" and "observed" (false for a value no examined file holds). lw_rule's values
//!     also give "table", the table whose rows the rule applies to, or null.
//!   - A set of flags: "backing" and "bits", each with "name", "c_name", "bit", "mask", "doc",
//!     "observed" and "alias_of" (the bit it is another name for, or null).
//!   - A struct or a table's row: "size", "align" and "fields", each with "name", "offset",
//!     "size", "type", "doc" and, for a row, "index": the field's number among the row's fields
//!     with each element of an array counted as one, which lw_refusal.field_index and
//!     lw_extent.field_index hold; an array gives "indices", one per element.
//!   - A table: "id" its lw_table value, "c_enum" its LW_T_ name, "layer" (stored, derived or
//!     catalog), "row" the name of its row struct, "row_c_name", "row_size", "shared" when its
//!     row struct serves other tables too, "key" the fields of its key in part order (lw_find takes
//!     part 1 in the lowest bits, each later part directly above the one before, each as wide as its
//!     field; a span part is its offset above its length), "sorted" the fields its rows ascend by,
//!     "placed_fields" whether LW_T_EXTENT places single fields, and "fields". A field of a table
//!     also gives "key_part" (from 1, or 0), "sorted", "role_unknown" and, when its meaning depends
//!     on another field, "selector": {"field", "cases", "otherwise"}, each case {"value", "mask",
//!     "when" (the selector's value name, or null), "is"}, where "is" is {"kind": "int" | "fourcc" |
//!     "span" | "text"} or {"kind": "row" | "rows" | "code", "table"}; "otherwise" is
//!     "selected_table_row", "next_key_part" or "nothing".
//!   - A function: "returns" a type, "params" each with "name", "type" and "role" (in, out,
//!     optional_out, length, capacity or consumed; a length or capacity names its "of" parameter),
//!     and "statuses" the lw_status values it returns besides success.

const std = @import("std");
const lw = @import("labwright_rsrc");
const api = lw.api;
const table = api.table;
const Table = api.Table;
const OpenTable = table.Open(Table);

const version = 3;
const header_name = "labwright_rsrc.h";
const metas = table.tableMetas(api);
const decls = blk: {
    @setEvalBranchQuota(100_000);
    var out: []const [:0]const u8 = &.{};
    for (api.sections) |S| {
        if (S != api.header) for (@typeInfo(api).@"struct".decl_names) |name| {
            if (@TypeOf(@field(api, name)) == type and @field(api, name) == S) out = out ++ .{name};
        };
        out = out ++ @typeInfo(S).@"struct".decl_names;
    }
    break :blk out;
};
const functions = @typeInfo(@TypeOf(lw.c_functions)).@"struct".field_names;
const order = decls ++ functions;

const Docs = struct {
    arena: std.mem.Allocator,
    map: std.StringHashMapUnmanaged([]const u8) = .empty,
    params: std.StringHashMapUnmanaged([]const []const u8) = .empty,
    module: []const u8 = "",

    pub fn of(d: *const Docs, key: []const u8) []const u8 {
        return d.map.get(key) orelse "";
    }
};

fn docBefore(arena: std.mem.Allocator, tree: *const std.zig.Ast, first: std.zig.Ast.TokenIndex) ![]const u8 {
    var t = first;
    while (t > 0 and tree.tokenTag(t - 1) == .doc_comment) t -= 1;
    var out: std.ArrayList(u8) = .empty;
    while (t < first) : (t += 1) {
        const line = std.mem.trimEnd(u8, tree.tokenSlice(t)[3..], "\r");
        if (out.items.len != 0) try out.append(arena, '\n');
        try out.appendSlice(arena, if (std.mem.startsWith(u8, line, " ")) line[1..] else line);
    }
    return out.items;
}

fn readDocs(io: std.Io, arena: std.mem.Allocator, path: []const u8) !Docs {
    var tree = try std.zig.Ast.parse(arena, try readSource(io, arena, path), .{});
    if (tree.errors.len != 0) return error.ParseFailed;
    var d: Docs = .{ .arena = arena };
    for (tree.rootDecls()) |node| {
        const v = tree.fullVarDecl(node) orelse continue;
        const file = importOf(&tree, v.ast.init_node.unwrap() orelse continue) orelse continue;
        if (!std.mem.startsWith(u8, file, "api/")) continue;
        const source = try readSource(io, arena, try std.fs.path.join(arena, &.{ std.fs.path.dirname(path) orelse ".", file }));
        try readSection(&d, tree.tokenSlice(v.ast.mut_token + 1), source);
    }
    d.module = d.of("header");
    return d;
}

fn importOf(tree: *const std.zig.Ast, node: std.zig.Ast.Node.Index) ?[]const u8 {
    var buf: [2]std.zig.Ast.Node.Index = undefined;
    const params = tree.builtinCallParams(&buf, node) orelse return null;
    if (!std.mem.eql(u8, tree.tokenSlice(tree.nodeMainToken(node)), "@import") or params.len != 1) return null;
    const literal = tree.tokenSlice(tree.nodeMainToken(params[0]));
    return std.mem.trim(u8, literal, "\"");
}

fn readSection(d: *Docs, section: []const u8, source: [:0]const u8) !void {
    const arena = d.arena;
    var tree = try std.zig.Ast.parse(arena, source, .{});
    if (tree.errors.len != 0) return error.ParseFailed;
    var heading: std.ArrayList(u8) = .empty;
    var t: std.zig.Ast.TokenIndex = 0;
    while (tree.tokenTag(t) == .container_doc_comment) : (t += 1) {
        const line = std.mem.trimEnd(u8, tree.tokenSlice(t)[3..], "\r");
        if (heading.items.len != 0) try heading.append(arena, '\n');
        try heading.appendSlice(arena, if (std.mem.startsWith(u8, line, " ")) line[1..] else line);
    }
    try d.map.put(arena, section, heading.items);
    for (tree.rootDecls()) |node| {
        const v = tree.fullVarDecl(node) orelse continue;
        if (v.visib_token == null) continue;
        const name = tree.tokenSlice(v.ast.mut_token + 1);
        try d.map.put(arena, name, try docBefore(arena, &tree, v.firstToken()));
        const init = v.ast.init_node.unwrap() orelse continue;
        var buf: [2]std.zig.Ast.Node.Index = undefined;
        const container = tree.fullContainerDecl(&buf, init) orelse continue;
        for (container.ast.members) |m| {
            const member_name, const first = if (tree.fullContainerField(m)) |f|
                .{ tree.tokenSlice(f.ast.main_token), f.firstToken() }
            else if (tree.fullVarDecl(m)) |mv|
                .{ tree.tokenSlice(mv.ast.mut_token + 1), mv.firstToken() }
            else
                continue;
            const key = try std.fmt.allocPrint(arena, "{s}.{s}", .{ name, unquote(member_name) });
            try d.map.put(arena, key, try docBefore(arena, &tree, first));
        }
    }
}

fn readFunctions(arena: std.mem.Allocator, source: [:0]const u8, d: *Docs) !void {
    var tree = try std.zig.Ast.parse(arena, source, .{});
    if (tree.errors.len != 0) return error.ParseFailed;
    for (tree.rootDecls()) |node| {
        var buf: [1]std.zig.Ast.Node.Index = undefined;
        const proto = tree.fullFnProto(&buf, node) orelse continue;
        const name = tree.tokenSlice(proto.name_token orelse continue);
        if (!std.mem.startsWith(u8, name, "lw_")) continue;
        try d.map.put(arena, name, try docBefore(arena, &tree, tree.firstToken(node)));
        var names: std.ArrayList([]const u8) = .empty;
        var it = proto.iterate(&tree);
        while (it.next()) |param| try names.append(arena, tree.tokenSlice(param.name_token orelse return error.NoParameterNames));
        try d.params.put(arena, name, names.items);
    }
}

fn unquote(s: []const u8) []const u8 {
    return if (std.mem.startsWith(u8, s, "@\"")) s[2 .. s.len - 1] else s;
}

fn snake(arena: std.mem.Allocator, pascal_name: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (pascal_name, 0..) |ch, i| {
        if (std.ascii.isUpper(ch)) {
            const prev_lower = i > 0 and (std.ascii.isLower(pascal_name[i - 1]) or std.ascii.isDigit(pascal_name[i - 1]));
            const next_lower = i + 1 < pascal_name.len and std.ascii.isLower(pascal_name[i + 1]);
            if (i > 0 and (prev_lower or (next_lower and std.ascii.isUpper(pascal_name[i - 1])))) try out.append(arena, '_');
            try out.append(arena, std.ascii.toLower(ch));
        } else try out.append(arena, ch);
    }
    return out.items;
}

fn upper(arena: std.mem.Allocator, s: []const u8) ![]const u8 {
    const out = try arena.alloc(u8, s.len);
    for (s, out) |ch, *o| o.* = std.ascii.toUpper(ch);
    return out;
}

fn cName(arena: std.mem.Allocator, zig_name: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "lw_{s}", .{try snake(arena, zig_name)});
}

const Kind = enum { heading, constant, handle, scalar, @"enum", flags, @"struct", table, function, groups, skip };

fn isHeading(comptime name: []const u8) bool {
    @setEvalBranchQuota(100_000);
    if (!@hasDecl(api, name) or @TypeOf(@field(api, name)) != type) return false;
    inline for (api.headings) |S| if (S == @field(api, name)) return true;
    return false;
}

fn sectionOf(comptime name: []const u8) type {
    @setEvalBranchQuota(100_000);
    inline for (api.sections) |S| if (@hasDecl(S, name)) return S;
    @compileError(name ++ " is declared in no file of api.sections");
}

fn declared(comptime name: []const u8) DeclType(name) {
    return if (comptime isHeading(name)) @field(api, name) else @field(sectionOf(name), name);
}

fn DeclType(comptime name: []const u8) type {
    @setEvalBranchQuota(100_000);
    return if (isHeading(name)) type else @TypeOf(@field(sectionOf(name), name));
}

fn kindOf(comptime name: []const u8) Kind {
    if (@hasField(@TypeOf(lw.c_functions), name)) return .function;
    if (comptime isHeading(name)) return .heading;
    const v = declared(name);
    const V = @TypeOf(v);
    if (V == table.BuildGroupsHeading) return .groups;
    if (@typeInfo(V) == .int) return .constant;
    if (@typeInfo(V) == .@"fn") return .skip;
    if (V == type) {
        return switch (@typeInfo(v)) {
            .@"opaque" => .handle,
            .@"enum" => |e| if (e.field_names.len == 0) .scalar else .@"enum",
            .@"struct" => |s| switch (s.layout) {
                .@"packed" => .flags,
                .@"extern" => if (@hasDecl(v, "meta")) .table else .@"struct",
                .auto => .handle,
            },
            else => .skip,
        };
    }
    if (@typeInfo(V) == .@"struct" and @hasDecl(V, "is_table")) return .table;
    @compileError("gen_api does not know what declaration " ++ name ++ " is");
}

fn isHandle(comptime T: type) bool {
    return if (apiName(T)) |n| kindOf(n) == .handle else false;
}

fn apiName(comptime T: type) ?[]const u8 {
    @setEvalBranchQuota(100_000);
    inline for (decls) |name| {
        const v = declared(name);
        if (@TypeOf(v) == type and v == T and comptime kindOf(name) != .skip) return name;
    }
    return null;
}

fn isSpan(comptime T: type) bool {
    return @typeInfo(T) == .@"struct" and @hasDecl(T, "span_kind");
}

fn isRef(comptime T: type) bool {
    return table.isRef(T);
}

fn isRun(comptime T: type) bool {
    return @typeInfo(T) == .@"struct" and @hasDecl(T, "table") and @typeInfo(T).@"struct".layout == .@"extern";
}

fn isArray(comptime T: type) bool {
    return @typeInfo(T) == .@"struct" and @hasDecl(T, "c_array");
}

fn isBool(comptime T: type) bool {
    return @typeInfo(T) == .@"struct" and @hasDecl(T, "boolean_in");
}

fn isKey(comptime T: type) bool {
    return @typeInfo(T) == .@"enum" and @hasDecl(T, "fourcc") and @hasDecl(T, "table");
}

fn isNullable(comptime T: type) bool {
    return table.isOptionalInt(T);
}

fn isReserved(comptime T: type) bool {
    return @typeInfo(T) == .@"enum" and @typeInfo(T).@"enum".field_names.len == 1 and std.mem.eql(u8, @typeInfo(T).@"enum".field_names[0], "zero");
}

fn intC(comptime T: type) []const u8 {
    const i = @typeInfo(T).int;
    return switch (i.bits) {
        8, 16, 32, 64 => (if (i.signedness == .signed) "int" else "uint") ++ std.fmt.comptimePrint("{d}", .{i.bits}) ++ "_t",
        else => @compileError("no C integer of " ++ @typeName(T)),
    };
}

fn intOf(comptime T: type) type {
    return switch (@typeInfo(T)) {
        .int => T,
        .@"enum" => |e| e.tag_type,
        .@"struct" => |s| s.backing_integer.?,
        else => @compileError("not held in an integer: " ++ @typeName(T)),
    };
}

fn cType(arena: std.mem.Allocator, comptime T: type) ![]const u8 {
    if (T == Table or T == OpenTable) return "lw_table";
    if (T == f64) return "double";
    if (T == f32) return "float";
    if (T == usize) return "size_t";
    if (T == void) return "void";
    if (T == anyopaque) return "void";
    if (comptime isSpan(T)) return "lw_span";
    if (comptime isRef(T)) return std.fmt.allocPrint(arena, "lw_{s}_row", .{@tagName(T.table)});
    if (comptime apiName(T)) |n| return cName(arena, n);
    if (T == table.Fourcc) return "lw_fourcc";
    if (comptime isKey(T) and T.fourcc) return "lw_fourcc";
    if (comptime isBool(T)) return if (T.boolean_in == u8) "bool" else intC(T.boolean_in);
    if (@typeInfo(T) == .int) return intC(T);
    if (comptime (T == table.AnyRow or isNullable(T) or isReserved(T))) return intC(intOf(T));
    switch (@typeInfo(T)) {
        .pointer => |p| return std.fmt.allocPrint(arena, "{s}{s} *", .{ if (p.attrs.@"const") "const " else "", try cType(arena, p.child) }),
        .optional => |o| {
            const inner = try cType(arena, o.child);
            return if (std.mem.endsWith(u8, inner, "*")) inner else error.OptionalNotPointer;
        },
        else => {},
    }
    @compileError("gen_api has no C type for " ++ @typeName(T));
}

const Gen = struct {
    arena: std.mem.Allocator,
    docs: Docs,
    out: *std.Io.Writer,
    emitted: std.StringHashMapUnmanaged(void) = .empty,

    pub fn doc(g: *Gen, key: []const u8) []const u8 {
        return g.docs.of(key);
    }
};

fn softText(arena: std.mem.Allocator, raw: []const u8) ![]const u8 {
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

fn isItem(line: []const u8) bool {
    if (std.mem.startsWith(u8, line, "- ")) return true;
    var i: usize = 0;
    while (i < line.len and std.ascii.isDigit(line[i])) i += 1;
    return i > 0 and i + 1 < line.len and line[i] == '.' and line[i + 1] == ' ';
}

fn writeWrapped(out: *std.Io.Writer, text: []const u8, first_col: usize, indent: usize, limit: usize) !void {
    var col = first_col;
    var lines = std.mem.splitScalar(u8, text, '\n');
    var first_line = true;
    while (lines.next()) |line| {
        if (!first_line) {
            try out.writeByte('\n');
            try out.splatByteAll(' ', indent);
            col = indent;
        }
        first_line = false;
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        var line_start = true;
        while (words.next()) |word| {
            if (!line_start and col + 1 + word.len > limit) {
                try out.writeByte('\n');
                try out.splatByteAll(' ', indent);
                col = indent;
                line_start = true;
            }
            if (!line_start) {
                try out.writeByte(' ');
                col += 1;
            }
            try out.writeAll(word);
            col += word.len;
            line_start = false;
        }
    }
}

fn blockComment(out: *std.Io.Writer, raw: []const u8) !void {
    if (raw.len == 0) return;
    var it = std.mem.splitScalar(u8, raw, '\n');
    var first = true;
    while (it.next()) |line| {
        if (first) try out.writeAll("/* ") else if (line.len == 0) try out.writeAll(" *") else try out.writeAll(" * ");
        try out.writeAll(line);
        if (it.peek() == null) try out.writeAll(" */");
        try out.writeByte('\n');
        first = false;
    }
}

const width = 120;

const Member = struct { decl: []const u8, doc: []const u8 };

fn writeMembers(out: *std.Io.Writer, members: []const Member) !void {
    var col: usize = 0;
    for (members) |m| col = @max(col, @min(m.decl.len + 3, 28));
    for (members) |m| {
        try out.writeAll(m.decl);
        if (m.doc.len != 0) {
            const at = @max(col, m.decl.len + 1);
            try out.splatByteAll(' ', at - m.decl.len);
            try out.writeAll("/* ");
            try writeWrapped(out, m.doc, at + 3, at + 3, width - 3);
            try out.writeAll(" */");
        }
        try out.writeByte('\n');
    }
}

fn withSuffix(arena: std.mem.Allocator, raw: []const u8, prefix: []const u8, suffix: []const u8) ![]const u8 {
    const text = try softText(arena, raw);
    if (text.len != 0) return std.fmt.allocPrint(arena, "{s}{s}{s}", .{ prefix, text, suffix });
    const head = std.mem.trimEnd(u8, prefix, ": ");
    const tail = std.mem.trimStart(u8, suffix, "; ");
    return std.fmt.allocPrint(arena, "{s}{s}{s}", .{ head, if (head.len != 0 and tail.len != 0) "; " else "", tail });
}

fn notObserved(comptime T: type, comptime member: []const u8) bool {
    if (!@hasDecl(T, "not_observed")) return false;
    for (T.not_observed) |v| if (std.mem.eql(u8, @tagName(v), member)) return true;
    return false;
}

fn roleUnknown(comptime T: type, comptime member: []const u8) bool {
    if (!@hasDecl(T, "role_unknown")) return false;
    for (T.role_unknown) |v| if (std.mem.eql(u8, @tagName(v), member)) return true;
    return false;
}

fn marks(comptime T: type, comptime member: []const u8) []const u8 {
    @setEvalBranchQuota(100_000);
    return (if (roleUnknown(T, member)) "; role not known" else "") ++ (if (notObserved(T, member)) "; not observed" else "");
}

fn enumPrefix(arena: std.mem.Allocator, comptime name: []const u8) ![]const u8 {
    if (std.mem.eql(u8, name, "Table")) return "LW_T_";
    return std.fmt.allocPrint(arena, "{s}_", .{try upper(arena, try cName(arena, name))});
}

fn flagPrefix(arena: std.mem.Allocator, comptime name: []const u8) ![]const u8 {
    const full = try upper(arena, try cName(arena, name));
    if (!std.mem.endsWith(u8, full, "_FLAGS")) return error.FlagSetName;
    return std.fmt.allocPrint(arena, "{s}_FLAG_", .{full[0 .. full.len - "_FLAGS".len]});
}

fn writeForward(g: *Gen, comptime T: type) !void {
    if (comptime (@typeInfo(T) != .@"enum" and !(@typeInfo(T) == .@"struct" and @typeInfo(T).@"struct".layout == .@"packed"))) return;
    if (comptime apiName(T) == null) return;
    if (comptime @typeInfo(T) == .@"enum" and @typeInfo(T).@"enum".field_names.len == 0) return;
    const n = try cType(g.arena, T);
    if (g.emitted.contains(n)) return;
    try g.out.print("enum {s} : {s};\ntypedef enum {s} {s};\n", .{ n, intC(intOf(T)), n, n });
    try g.emitted.put(g.arena, n, {});
}

fn forwardFor(g: *Gen, comptime T: type) !void {
    switch (@typeInfo(T)) {
        .pointer => |p| return forwardFor(g, p.child),
        .optional => |o| return forwardFor(g, o.child),
        else => try writeForward(g, if (T == OpenTable) Table else T),
    }
}

const markers = [_][]const u8{ "meta", "nullable", "table", "span_kind", "span_pool", "empty", "c_array", "boolean_in", "fourcc", "Some", "is_table", "not_observed", "role_unknown", "tables", "version_word", "type_index", "top_position" };

fn pascalOf(arena: std.mem.Allocator, snake_name: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, snake_name, '_');
    while (it.next()) |w| {
        if (w.len == 0) continue;
        try out.append(arena, std.ascii.toUpper(w[0]));
        try out.appendSlice(arena, w[1..]);
    }
    return out.items;
}

fn claim(g: *Gen, names: *std.StringHashMapUnmanaged([]const u8), c: []const u8, from: []const u8) !void {
    const got = try names.getOrPut(g.arena, c);
    if (got.found_existing) {
        std.debug.print("{s} and {s} both map to the C name {s}\n", .{ got.value_ptr.*, from, c });
        return error.CNameClash;
    }
    got.value_ptr.* = from;
}

fn checkNames(g: *Gen) !void {
    @setEvalBranchQuota(1_000_000);
    var names: std.StringHashMapUnmanaged([]const u8) = .empty;
    inline for (order) |name| {
        const kind = comptime kindOf(name);
        if (kind == .skip or kind == .heading) continue;
        if (kind == .groups) {
            try claim(g, &names, "lw_build_groups", name);
            continue;
        }
        if (kind == .function) {
            try claim(g, &names, name, name);
            continue;
        }
        if (kind == .table and @TypeOf(declared(name)) != type) continue;
        const c = try cName(g.arena, name);
        if (kind == .constant) {
            try claim(g, &names, try upper(g.arena, c), name);
            continue;
        }
        if (!std.mem.eql(u8, try pascalOf(g.arena, c[3..]), name)) {
            std.debug.print("{s} does not round-trip through its C name {s}\n", .{ name, c });
            return error.NameRoundTrip;
        }
        try claim(g, &names, c, name);
        if (kind == .handle) continue;
        const T = declared(name);
        switch (@typeInfo(T)) {
            .@"enum" => |e| if (T != Table) inline for (e.field_names) |f| try claim(g, &names, try std.fmt.allocPrint(g.arena, "{s}{s}", .{ try enumPrefix(g.arena, name), try upper(g.arena, f) }), name ++ "." ++ f),
            .@"struct" => |st| if (st.layout == .@"packed") inline for (st.field_names, st.field_types) |f, F| if (F == bool) try claim(g, &names, try std.fmt.allocPrint(g.arena, "{s}{s}", .{ try flagPrefix(g.arena, name), try upper(g.arena, f) }), name ++ "." ++ f),
            else => {},
        }
        inline for (comptime declsOf(T)) |d| {
            const known = comptime for (markers) |m| {
                if (std.mem.eql(u8, m, d)) break true;
            } else false;
            const alias = comptime @TypeOf(@field(T, d)) == type or @typeInfo(@TypeOf(@field(T, d))) == .@"fn" or (@typeInfo(T) == .@"struct" and @typeInfo(T).@"struct".layout == .@"packed");
            if (!known and !alias and !std.mem.eql(u8, d, "count") and !std.mem.eql(u8, d, "stored_count")) {
                std.debug.print("{s}.{s} is a declaration the generator does not know\n", .{ name, d });
                return error.UnknownMarker;
            }
        }
    }
}

fn declsOf(comptime T: type) []const [:0]const u8 {
    return switch (@typeInfo(T)) {
        inline .@"struct", .@"enum", .@"union", .@"opaque" => |x| x.decl_names,
        else => &.{},
    };
}

fn writeHeader(g: *Gen) !void {
    try checkNames(g);
    const out = g.out;
    try out.writeAll(
        \\#ifndef LABWRIGHT_RSRC_H
        \\#define LABWRIGHT_RSRC_H
        \\
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#ifndef __cplusplus
        \\#if __STDC_VERSION__ < 202311L
        \\#include <stdbool.h>
        \\#endif
        \\#endif
        \\
        \\#ifdef __cplusplus
        \\extern "C" {
        \\#endif
        \\
        \\/* Marks a function of the reader. The reader's own build defines it as what exports a symbol from
        \\ * a shared library on the platform; a program that uses the reader sees it empty. */
        \\#ifndef LW_API
        \\#if defined(LW_BUILD) && defined(_WIN32)
        \\#define LW_API __declspec(dllexport)
        \\#elif defined(LW_BUILD) && defined(__GNUC__)
        \\#define LW_API __attribute__((visibility("default")))
        \\#else
        \\#define LW_API
        \\#endif
        \\#endif
        \\
        \\/* Generated by tool/gen_api.zig from src/api.zig: zig build gen rewrites it. */
        \\
        \\
    );
    try blockComment(out, g.docs.module);
    inline for (order) |name| {
        switch (comptime kindOf(name)) {
            .skip => {},
            .heading => {
                const d = g.doc(name);
                const nl = std.mem.indexOfScalar(u8, d, '\n') orelse d.len;
                try out.print("\n/* ---- {s} ", .{d[0..nl]});
                try out.splatByteAll('-', 90 -| (nl + 9));
                try out.writeAll(" */\n");
                const body = std.mem.trimStart(u8, d[nl..], "\n");
                if (body.len != 0) {
                    try out.writeByte('\n');
                    try blockComment(out, body);
                }
            },
            .constant => {
                const v = declared(name);
                const T = @TypeOf(v);
                const value: []const u8 = if (v == std.math.maxInt(T) and T == u32) "UINT32_MAX" else if (v == std.math.maxInt(T) and T == u16) "UINT16_MAX" else if (@typeInfo(T).int.signedness == .signed and v == std.math.minInt(T)) try std.fmt.allocPrint(g.arena, "INT{d}_MIN", .{@typeInfo(T).int.bits}) else try std.fmt.allocPrint(g.arena, "{d}", .{v});
                try out.writeByte('\n');
                try blockComment(out, g.doc(name));
                try out.print("#define {s} {s}\n", .{ try upper(g.arena, try cName(g.arena, name)), value });
            },
            .handle => {
                const n = try cName(g.arena, name);
                try out.writeByte('\n');
                try blockComment(out, g.doc(name));
                try out.print("typedef struct {s} {s};\n", .{ n, n });
            },
            .scalar => {
                const T = declared(name);
                const n = try cName(g.arena, name);
                try out.writeByte('\n');
                try blockComment(out, g.doc(name));
                try out.print("typedef {s} {s};\n", .{ intC(intOf(T)), n });
            },
            .@"enum" => try writeEnum(g, name),
            .flags => try writeFlags(g, name),
            .@"struct" => try writeStruct(g, name, declared(name)),
            .table => if (@TypeOf(declared(name)) == type) try writeStruct(g, name, declared(name)),
            .function => try writeFunction(g, name),
            .groups => {
                try out.writeAll("\n/* lw_build_groups: ");
                try blockText(g, name);
                try out.writeAll("\n");
            },
        }
    }
    try out.writeAll("\n#ifdef __cplusplus\n}\n#endif\n\n#endif\n");
}

fn blockText(g: *Gen, comptime name: []const u8) !void {
    var text: std.ArrayList(u8) = .empty;
    try text.appendSlice(g.arena, try softText(g.arena, g.doc(name)));
    try text.appendSlice(g.arena, " They are:");
    for (comptime table.buildGroups(api), 0..) |group, i| {
        try text.appendSlice(g.arena, if (i == 0) " " else "; ");
        for (group, 0..) |t, k| {
            if (k != 0) try text.appendSlice(g.arena, if (k + 1 == group.len) " and " else ", ");
            try text.appendSlice(g.arena, @tagName(t));
        }
    }
    try text.appendSlice(g.arena, ".");
    try writeWrapped(g.out, text.items, 22, 3, 100);
    try g.out.writeAll(" */");
}

fn writeEnum(g: *Gen, comptime name: []const u8) !void {
    const T = declared(name);
    const out = g.out;
    const n = try cName(g.arena, name);
    const prefix = try enumPrefix(g.arena, name);
    try out.writeByte('\n');
    try blockComment(out, g.doc(name));
    try out.print("typedef enum {s} : {s} {{\n", .{ n, intC(intOf(T)) });
    try g.emitted.put(g.arena, n, {});
    const info = @typeInfo(T).@"enum";
    var members: std.ArrayList(Member) = .empty;
    if (T == Table) {
        var heading: ?[]const u8 = null;
        inline for (info.field_names, 0..) |f, i| {
            const m = metas[i];
            const h = headingBefore(m.decl);
            if (h != null and (heading == null or !std.mem.eql(u8, heading.?, h.?))) {
                if (heading != null) try members.append(g.arena, .{ .decl = "", .doc = "" });
                try members.append(g.arena, .{ .decl = try std.fmt.allocPrint(g.arena, "  /* {s} */", .{firstLine(g.doc(h.?))}), .doc = "" });
                heading = h;
            }
            const row_c = try cType(g.arena, m.row);
            const d = if (m.shared) try std.fmt.allocPrint(g.arena, "{s}: {s}", .{ row_c, try softText(g.arena, g.doc(m.decl)) }) else row_c;
            try members.append(g.arena, .{ .decl = try std.fmt.allocPrint(g.arena, "  {s}{s},", .{ prefix, try upper(g.arena, unquote(f)) }), .doc = d });
        }
        try members.append(g.arena, .{ .decl = "", .doc = "" });
        try members.append(g.arena, .{ .decl = "  LW_T_COUNT_", .doc = "" });
    } else {
        inline for (info.field_names, info.field_values, 0..) |f, v, i| {
            const sep = if (i + 1 == info.field_names.len) "" else ",";
            const suffix = comptime marks(T, f);
            const extra = if (T == api.Rule) try ruleTable(g.arena, @field(T, f)) else "";
            try members.append(g.arena, .{ .decl = try std.fmt.allocPrint(g.arena, "  {s}{s} = {d}{s}", .{ prefix, try upper(g.arena, unquote(f)), v, sep }), .doc = try withSuffix(g.arena, g.doc(name ++ "." ++ f), "", try std.fmt.allocPrint(g.arena, "{s}{s}", .{ extra, suffix })) });
        }
    }
    try writeMembers(out, members.items);
    try out.print("}} {s};\n", .{n});
    if (T == Table) try writeRowTypes(g);
}

fn ruleTable(arena: std.mem.Allocator, r: api.Rule) ![]const u8 {
    inline for (@typeInfo(api.Rule).@"enum".field_names) |f| {
        if (r == @field(api.Rule, f)) {
            const t = @field(api.Rule.tables, f) orelse return "";
            return std.fmt.allocPrint(arena, " (rows of LW_T_{s})", .{try upper(arena, @tagName(t))});
        }
    }
    return "";
}

fn firstLine(d: []const u8) []const u8 {
    return d[0 .. std.mem.indexOfScalar(u8, d, '\n') orelse d.len];
}

fn headingBefore(decl: []const u8) ?[]const u8 {
    var last: ?[]const u8 = null;
    inline for (decls) |name| {
        if (comptime isHeading(name)) last = name;
        if (std.mem.eql(u8, name, decl)) return last;
    }
    return null;
}

fn referenced() [Table.count]bool {
    @setEvalBranchQuota(1_000_000);
    var out: [Table.count]bool = @splat(false);
    for (metas) |m| {
        for (@typeInfo(m.row).@"struct".field_types) |F| {
            if (comptime isRef(F)) out[@backingInt(@as(Table, F.table))] = true;
            if (comptime isRun(F)) out[@backingInt(@as(Table, F.table))] = true;
        }
        for (m.select) |sel| for (sel.cases) |c| switch (c.is) {
            .row, .rows => |t| out[@backingInt(t)] = true,
            else => {},
        };
    }
    return out;
}

fn writeRowTypes(g: *Gen) !void {
    const out = g.out;
    try out.writeAll(
        \\
        \\/* A row of one table, by the table it is a row of: a field of type lw_frame_row holds a row of
        \\ * LW_T_FRAME, or LW_NONE. Each is an enumeration of one value, LW_NONE, so that it indexes rows as an
        \\ * integer does while a compiler can tell the rows of two tables apart and warn when one is used where
        \\ * the other is expected. There is one for each table some field refers to. The first row of a run
        \\ * (x_first) has the row type of the run's table. */
        \\
    );
    const used = comptime referenced();
    inline for (@typeInfo(Table).@"enum".field_names, 0..) |f, i| {
        if (used[i]) {
            const u = try upper(g.arena, f);
            try out.print("typedef enum lw_{s}_row : uint32_t {{ LW_NO_{s} = LW_NONE }} lw_{s}_row;\n", .{ f, u, f });
        }
    }
}

fn writeFlags(g: *Gen, comptime name: []const u8) !void {
    const T = declared(name);
    const out = g.out;
    const n = try cName(g.arena, name);
    const prefix = try flagPrefix(g.arena, name);
    try out.writeByte('\n');
    try blockComment(out, g.doc(name));
    if (!g.emitted.contains(n)) {
        try out.print("typedef enum {s} : {s} {{\n", .{ n, intC(intOf(T)) });
    } else try out.print("enum {s} : {s} {{\n", .{ n, intC(intOf(T)) });
    const info = @typeInfo(T).@"struct";
    var members: std.ArrayList(Member) = .empty;
    const Bits = struct { name: []const u8, bit: u16 };
    var bits: std.ArrayList(Bits) = .empty;
    inline for (info.field_names, info.field_types) |f, F| {
        if (F == bool) try bits.append(g.arena, .{ .name = f, .bit = @bitOffsetOf(T, f) });
    }
    inline for (info.decl_names) |d| {
        if (@TypeOf(@field(T, d)) == std.meta.FieldEnum(T)) try bits.append(g.arena, .{ .name = d, .bit = @bitOffsetOf(T, @tagName(@field(T, d))) });
    }
    std.mem.sort(Bits, bits.items, {}, struct {
        fn lt(_: void, a: Bits, b: Bits) bool {
            return a.bit < b.bit;
        }
    }.lt);
    for (bits.items, 0..) |b, i| {
        const sep = if (i + 1 == bits.items.len) "" else ",";
        var suffix: []const u8 = "";
        inline for (info.field_names) |f| if (std.mem.eql(u8, f, b.name)) {
            suffix = comptime marks(T, f);
        };
        try members.append(g.arena, .{ .decl = try std.fmt.allocPrint(g.arena, "  {s}{s} = 0x{x}{s}", .{ prefix, try upper(g.arena, b.name), @as(u64, 1) << @intCast(b.bit), sep }), .doc = try withSuffix(g.arena, g.doc(try std.fmt.allocPrint(g.arena, "{s}.{s}", .{ name, b.name })), "", suffix) });
    }
    try writeMembers(out, members.items);
    if (g.emitted.contains(n)) try out.writeAll("};\n") else try out.print("}} {s};\n", .{n});
    try g.emitted.put(g.arena, n, {});
}

fn spanPrefix(comptime T: type) []const u8 {
    return switch (T.span_kind) {
        .text, .utf8 => "text: ",
        .undecoded => "undecoded: ",
        .classed => "classed: ",
        .bytes => "",
    };
}

fn writeStruct(g: *Gen, comptime name: []const u8, comptime S: type) !void {
    const out = g.out;
    const n = try cName(g.arena, name);
    const info = @typeInfo(S).@"struct";
    inline for (info.field_types) |F| try forwardFor(g, F);
    try out.writeByte('\n');
    try blockComment(out, g.doc(name));
    try out.print("typedef struct {s} {{\n", .{n});
    var members: std.ArrayList(Member) = .empty;
    inline for (info.field_names, info.field_types) |f, F| {
        const raw = g.doc(name ++ "." ++ f);
        if (comptime isRun(F)) {
            const row = try std.fmt.allocPrint(g.arena, "lw_{s}_row", .{@tagName(F.table)});
            try members.append(g.arena, .{ .decl = try std.fmt.allocPrint(g.arena, "  {s} {s}_first;", .{ row, f }), .doc = try softText(g.arena, raw) });
            try members.append(g.arena, .{ .decl = try std.fmt.allocPrint(g.arena, "  uint32_t {s}_count;", .{f}), .doc = "" });
        } else if (comptime isArray(F)) {
            const el = @typeInfo(F).@"struct".field_names;
            var names: std.ArrayList(u8) = .empty;
            inline for (el, 0..) |e, i| {
                if (i != 0) try names.appendSlice(g.arena, ", ");
                try names.appendSlice(g.arena, e);
            }
            try members.append(g.arena, .{ .decl = try std.fmt.allocPrint(g.arena, "  {s} {s}[{d}];", .{ try cType(g.arena, F.c_array), f, el.len }), .doc = try withSuffix(g.arena, raw, try std.fmt.allocPrint(g.arena, "{s}: ", .{names.items}), "") });
        } else {
            const prefix = comptime if (isSpan(F)) spanPrefix(F) else "";
            try members.append(g.arena, .{ .decl = try std.fmt.allocPrint(g.arena, "  {s} {s};", .{ try cType(g.arena, F), unquote(f) }), .doc = try withSuffix(g.arena, raw, prefix, "") });
        }
    }
    try writeMembers(out, members.items);
    try out.print("}} {s};\n", .{n});
}

fn writeFunction(g: *Gen, comptime name: []const u8) !void {
    const info = @typeInfo(@TypeOf(@field(lw, name))).@"fn";
    const out = g.out;
    inline for (info.param_types) |P| try forwardFor(g, P.?);
    try forwardFor(g, info.return_type.?);
    try out.writeByte('\n');
    try blockComment(out, g.doc(name));
    const names = g.docs.params.get(name) orelse return error.NoParameterNames;
    if (names.len != info.param_types.len) return error.ParameterNames;
    const ret = try cType(g.arena, info.return_type.?);
    try out.print("LW_API {s}{s}{s}(", .{ ret, if (std.mem.endsWith(u8, ret, "*")) "" else " ", name });
    if (info.param_types.len == 0) try out.writeAll("void");
    inline for (info.param_types, 0..) |P, i| {
        if (i != 0) try out.writeAll(", ");
        const c = try cType(g.arena, P.?);
        try out.print("{s}{s}{s}", .{ c, if (std.mem.endsWith(u8, c, "*")) "" else " ", names[i] });
    }
    try out.writeAll(");\n");
}

fn readSource(io: std.Io, arena: std.mem.Allocator, path: []const u8) ![:0]const u8 {
    return arena.dupeSentinel(u8, try std.Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(1 << 24)), 0);
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 4) return error.Usage;
    var docs = try readDocs(init.io, arena, args[1]);
    try readFunctions(arena, try readSource(init.io, arena, args[2]), &docs);
    var text: std.Io.Writer.Allocating = .init(arena);
    var g: Gen = .{ .arena = arena, .docs = docs, .out = &text.writer };
    if (std.mem.eql(u8, args[3], "header")) try writeHeader(&g) else if (std.mem.eql(u8, args[3], "json")) try @import("gen_api_json.zig").write(&g) else if (std.mem.eql(u8, args[3], "catalog")) try @import("gen_api_catalog.zig").write(&g) else return error.Usage;
    if (args.len > 4) {
        const checked_in = try std.Io.Dir.cwd().readFileAlloc(init.io, args[4], arena, .limited(1 << 26));
        if (!std.mem.eql(u8, checked_in, text.written())) {
            std.debug.print("{s} is not what tool/gen_api.zig generates: run zig build gen\n", .{args[4]});
            return error.Stale;
        }
        return;
    }
    var buffer: [1 << 16]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buffer);
    try stdout.interface.writeAll(text.written());
    try stdout.interface.flush();
}

pub const Generator = Gen;
pub const helpers = struct {
    pub const softTextOf = softText;
    pub const cNameOf = cName;
    pub const snakeOf = snake;
    pub const upperOf = upper;
    pub const kind = kindOf;
    pub const declaredOf = declared;
    pub const Kind_ = Kind;
    pub const notObservedIn = notObserved;
    pub const roleUnknownIn = roleUnknown;
    pub const isSpanType = isSpan;
    pub const isRefType = isRef;
    pub const isRunType = isRun;
    pub const isArrayType = isArray;
    pub const isBoolType = isBool;
    pub const isKeyType = isKey;
    pub const isNullableType = isNullable;
    pub const isReservedType = isReserved;
    pub const isHandleType = isHandle;
    pub const apiNameOf = apiName;
    pub const intOfType = intOf;
    pub const cTypeOf = cType;
    pub const enumPrefixOf = enumPrefix;
    pub const flagPrefixOf = flagPrefix;
    pub const headingOf = headingBefore;
    pub const table_metas = metas;
    pub const all_decls = order;
    pub const open_table = OpenTable;
    pub const format_version = version;
    pub const c_header = header_name;
};
