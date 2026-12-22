//! DRAFT: Generates the C header and the description from `src/c.zig`, the C interface in Zig form.
//!
//! Each public declaration of `c.zig` is, in order, one C declaration: a heading (`Note.heading`),
//! the list of build groups (`Note.build_groups`), a function (`lw_`), or `names(x)`, which gives
//! the Zig declaration `x` the C name of the declaration that holds it. An integer constant becomes
//! a `#define`; an `opaque` or a library struct a handle; an enum with no named values a scalar
//! typedef; an enum an enumeration; a `packed struct` of booleans a set of flags; an `extern struct`
//! a struct, and a row of the tables when it declares `meta`. A table whose row struct it shares
//! with others follows that struct, in table order. The rest is derived: the names of enumeration
//! values and flags, the `LW_T_` values, the row types, and every "name" of the description.
//!
//! The declarations are read twice: their types, layouts and values through comptime reflection
//! of the module, and their doc comments by parsing `c.zig` with `std.zig.Ast` and following the
//! path that each `names` takes through the files it names. A doc comment on an entry of `c.zig`
//! replaces the doc comment of the declaration it names. The doc comment of `c.zig` opens the header.
//!
//! Usage: gen_api C_ROOT (header|json|catalog) [CHECKED_IN]. The catalog is the rows of the keyed
//! catalog tables, read from the library's own catalog sources. With CHECKED_IN it fails unless that
//! file holds what it would write; otherwise it writes to standard output.
//!
//! The description is JSON, one object:
//!   - "format": "labwright_rsrc description"; "library": "labwright_rsrc"; "c_header": the header's
//!     file name; "doc": the module's documentation.
//!   - "order": every declaration in header order, then every function, as {"kind", "name"}; a
//!     kind is "heading", "constant", "handle", "scalar", "enum", "flags", "struct", "table" or
//!     "function".
//!   - "headings", "constants", "handles", "scalars", "enums", "flags", "structs", "tables",
//!     "functions": the declarations of each kind, each with "name" (the PascalCase of the C name
//!     for a type, the C name less `lw_` for a constant), "c_name" and "doc". A doc is
//!     {"summary", "body"}: the first sentence, then the rest, where "\n\n" parts paragraphs and
//!     "\n" starts an item of a list.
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
//!     "value", "doc" and "role_unknown". lw_rule's values
//!     also give "table", the table whose rows the rule applies to, or null.
//!   - A set of flags: "backing" and "bits", each with "name", "c_name", "bit", "mask", "doc",
//!     "role_unknown" and "alias_of" (the bit it is another name for, or null).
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

const internal = @import("labwright_rsrc_internal");
const std = @import("std");
const c = internal.c;
const lw = internal.lw;
const api = lw.api;
const schema = lw.schema;
const Table = api.Table;
const OpenTable = schema.Open(Table);
const Ast = std.zig.Ast;

pub const c_header = "labwright_rsrc.h";
const metas = schema.all;
const entries = @typeInfo(c).@"struct".decl_names;

/// DRAFT: Every C declaration in header order: each entry of `c.zig` that is one, and after a struct the
/// tables that share it as their row, named by their `Table` value.
pub const order = blk: {
    @setEvalBranchQuota(1_000_000);
    var out: []const [:0]const u8 = &.{};
    for (entries) |name| {
        const kind = kindOf(name);
        if (kind == .skip) continue;
        out = out ++ .{name};
        if (kind == .@"struct") for (metas) |m| {
            if (m.shared and m.row == declared(name)) out = out ++ .{@tagName(m.table)};
        };
    }
    break :blk out;
};

/// DRAFT: A table whose row struct other tables share: its value, the declaration of its `Meta`, and the
/// entry of its row struct.
const Shared = struct { table: []const u8, decl: []const u8, row: []const u8 };

const shared_tables = blk: {
    @setEvalBranchQuota(1_000_000);
    var out: []const Shared = &.{};
    for (metas) |m| {
        if (m.shared) out = out ++ .{Shared{ .table = @tagName(m.table), .decl = m.decl, .row = apiName(m.row).? }};
    }
    break :blk out;
};

comptime {
    @setEvalBranchQuota(1_000_000);
    for (metas) |m| {
        const row = apiName(m.row) orelse @compileError("no entry of c.zig names the row of table " ++ @tagName(m.table));
        if (!m.shared and !std.mem.eql(u8, row, "lw_" ++ @tagName(m.table))) @compileError("the row of table " ++ @tagName(m.table) ++ " serves it alone, so its entry is lw_" ++ @tagName(m.table) ++ ", not " ++ row);
    }
}

pub const Docs = struct {
    arena: std.mem.Allocator,
    map: std.StringHashMapUnmanaged([]const u8) = .empty,
    params: std.StringHashMapUnmanaged([]const []const u8) = .empty,
    module: []const u8 = "",

    pub fn of(d: *const Docs, key: []const u8) []const u8 {
        return d.map.get(key) orelse "";
    }
};

fn docBefore(arena: std.mem.Allocator, tree: *const Ast, first: Ast.TokenIndex) ![]const u8 {
    var t = first;
    while (t > 0 and tree.tokenTag(t - 1) == .doc_comment) t -= 1;
    var out: std.ArrayList(u8) = .empty;
    while (t < first) : (t += 1) {
        const line = std.mem.trimEnd(u8, tree.tokenSlice(t)[3..], "\r");
        if (out.items.len != 0) try out.append(arena, '\n');
        try out.appendSlice(arena, if (std.mem.startsWith(u8, line, " ")) line[1..] else line);
    }
    return unmarked(out.items);
}

fn fileDoc(arena: std.mem.Allocator, tree: *const Ast) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var t: Ast.TokenIndex = 0;
    while (tree.tokenTag(t) == .container_doc_comment) : (t += 1) {
        const line = std.mem.trimEnd(u8, tree.tokenSlice(t)[3..], "\r");
        if (out.items.len != 0) try out.append(arena, '\n');
        try out.appendSlice(arena, if (std.mem.startsWith(u8, line, " ")) line[1..] else line);
    }
    return unmarked(out.items);
}

/// DRAFT: `doc` without the review mark its first line opens with.
fn unmarked(doc: []const u8) []const u8 {
    inline for (.{ "DRAFT:", "KEEP:" }) |mark| {
        if (std.mem.startsWith(u8, doc, mark)) return std.mem.trimStart(u8, doc[mark.len..], " ");
    }
    return doc;
}

fn importOf(tree: *const Ast, node: Ast.Node.Index) ?[]const u8 {
    var buf: [2]Ast.Node.Index = undefined;
    const params = tree.builtinCallParams(&buf, node) orelse return null;
    if (!std.mem.eql(u8, tree.tokenSlice(tree.nodeMainToken(node)), "@import") or params.len != 1) return null;
    const literal = tree.tokenSlice(tree.nodeMainToken(params[0]));
    return std.mem.trim(u8, literal, "\"");
}

const Source = struct { path: []const u8, tree: Ast };

/// DRAFT: The members of one container of a source file.
const Scope = struct { file: *const Source, members: []const Ast.Node.Index };

/// DRAFT: A declaration of a source file, and the container it is a member of.
const Decl = struct { scope: Scope, node: Ast.Node.Index };

/// DRAFT: Finds the declaration that a path of `c.zig` names by parsing the files it passes through.
const Resolver = struct {
    io: std.Io,
    arena: std.mem.Allocator,
    files: std.StringHashMapUnmanaged(*Source) = .empty,

    fn load(r: *Resolver, path: []const u8) !*Source {
        if (r.files.get(path)) |f| return f;
        const f = try r.arena.create(Source);
        f.* = .{ .path = path, .tree = try Ast.parse(r.arena, try readSource(r.io, r.arena, path), .{}) };
        if (f.tree.errors.len != 0) return error.ParseFailed;
        try r.files.put(r.arena, path, f);
        return f;
    }

    fn imported(r: *Resolver, from: *const Source, file: []const u8) !Scope {
        const f = try r.load(try std.Io.Dir.path.join(r.arena, &.{ std.Io.Dir.path.dirname(from.path) orelse ".", file }));
        return .{ .file = f, .members = f.tree.rootDecls() };
    }

    fn lookup(scope: Scope, name: []const u8) ?Decl {
        const tree = &scope.file.tree;
        for (scope.members) |m| {
            const v = tree.fullVarDecl(m) orelse continue;
            if (std.mem.eql(u8, unquote(tree.tokenSlice(v.ast.mut_token + 1)), name)) return .{ .scope = scope, .node = m };
        }
        return null;
    }

    fn member(scope: Scope, name: []const u8) !Decl {
        return lookup(scope, name) orelse {
            std.debug.print("{s} declares no {s} where gen_api looks for it\n", .{ scope.file.path, name });
            return error.UnknownDeclaration;
        };
    }

    /// DRAFT: The declaration that `node`, an identifier or a field access, names from within `scope`.
    fn resolve(r: *Resolver, scope: Scope, node: Ast.Node.Index) anyerror!Decl {
        const tree = &scope.file.tree;
        switch (tree.nodeTag(node)) {
            .identifier => {
                const name = tree.tokenSlice(tree.nodeMainToken(node));
                return lookup(scope, name) orelse member(.{ .file = scope.file, .members = tree.rootDecls() }, name);
            },
            .field_access => {
                const lhs, const name = tree.nodeData(node).node_and_token;
                return member(try r.container(scope, lhs), tree.tokenSlice(name));
            },
            else => return error.NotAPath,
        }
    }

    /// DRAFT: The members of the container that `node` names from within `scope`.
    fn container(r: *Resolver, scope: Scope, node: Ast.Node.Index) !Scope {
        if (importOf(&scope.file.tree, node)) |file| return r.imported(scope.file, file);
        return try r.members(try r.final(try r.resolve(scope, node))) orelse error.NotAContainer;
    }

    /// DRAFT: The declaration `d` names when it is another name for one, else `d`.
    fn final(r: *Resolver, d: Decl) !Decl {
        var cur = d;
        while (true) {
            const tree = &cur.scope.file.tree;
            const init = tree.fullVarDecl(cur.node).?.ast.init_node.unwrap() orelse return cur;
            switch (tree.nodeTag(init)) {
                .identifier, .field_access => cur = try r.resolve(cur.scope, init),
                else => return cur,
            }
        }
    }

    /// DRAFT: The members of the container that `d`, a final declaration, declares, or null.
    fn members(r: *Resolver, d: Decl) !?Scope {
        const tree = &d.scope.file.tree;
        const init = tree.fullVarDecl(d.node).?.ast.init_node.unwrap() orelse return null;
        if (importOf(tree, init)) |file| return try r.imported(d.scope.file, file);
        var buf: [2]Ast.Node.Index = undefined;
        const decl = tree.fullContainerDecl(&buf, init) orelse return null;
        return .{ .file = d.scope.file, .members = try r.arena.dupe(Ast.Node.Index, decl.ast.members) };
    }

    fn doc(r: *Resolver, d: Decl) ![]const u8 {
        return docBefore(r.arena, &d.scope.file.tree, d.scope.file.tree.fullVarDecl(d.node).?.firstToken());
    }
};

fn readDocs(io: std.Io, arena: std.mem.Allocator, path: []const u8) !Docs {
    var r: Resolver = .{ .io = io, .arena = arena };
    const file = try r.load(path);
    const tree = &file.tree;
    const top: Scope = .{ .file = file, .members = tree.rootDecls() };
    var d: Docs = .{ .arena = arena, .module = try fileDoc(arena, tree) };
    var rows: std.StringHashMapUnmanaged(Decl) = .empty;
    for (tree.rootDecls()) |node| {
        if (tree.fullVarDecl(node)) |v| {
            if (v.visib_token == null) continue;
            const name = tree.tokenSlice(v.ast.mut_token + 1);
            const own = try docBefore(arena, tree, v.firstToken());
            var buf: [1]Ast.Node.Index = undefined;
            const call = tree.fullCall(&buf, v.ast.init_node.unwrap() orelse continue) orelse {
                try d.map.put(arena, name, own);
                continue;
            };
            if (call.ast.params.len != 1) continue;
            const target = try r.final(try r.resolve(top, call.ast.params[0]));
            try rows.put(arena, name, target);
            try d.map.put(arena, name, if (own.len != 0) own else try r.doc(target));
            const scope = try r.members(target) orelse continue;
            for (scope.members) |m| {
                const st = &scope.file.tree;
                const member_name, const first = if (st.fullContainerField(m)) |f|
                    .{ st.tokenSlice(f.ast.main_token), f.firstToken() }
                else if (st.fullVarDecl(m)) |mv|
                    .{ st.tokenSlice(mv.ast.mut_token + 1), mv.firstToken() }
                else
                    continue;
                try d.map.put(arena, try arena.print("{s}.{s}", .{ name, unquote(member_name) }), try docBefore(arena, st, first));
            }
            continue;
        }
        var buf: [1]Ast.Node.Index = undefined;
        const proto = tree.fullFnProto(&buf, node) orelse continue;
        const name = tree.tokenSlice(proto.name_token orelse continue);
        if (!std.mem.startsWith(u8, name, "lw_")) continue;
        try d.map.put(arena, name, try docBefore(arena, tree, tree.firstToken(node)));
        var params: std.ArrayList([]const u8) = .empty;
        var it = proto.iterate(tree);
        while (it.next()) |param| try params.append(arena, tree.tokenSlice(param.name_token orelse return error.NoParameterNames));
        try d.params.put(arena, name, params.items);
    }
    for (shared_tables) |s| {
        const row = rows.get(s.row) orelse return error.UnknownDeclaration;
        const inner = if (try r.members(row)) |m| Resolver.lookup(m, s.decl) else null;
        try d.map.put(arena, try tableKey(arena, s.table), try r.doc(inner orelse try Resolver.member(row.scope, s.decl)));
    }
    return d;
}

fn tableKey(arena: std.mem.Allocator, t: []const u8) ![]const u8 {
    return arena.print("table.{s}", .{t});
}

/// DRAFT: The doc comment of table `m`: of its `Meta` when it shares its row struct, else of the struct.
pub fn tableDoc(g: *Gen, comptime m: schema.Entry) ![]const u8 {
    return if (m.shared) g.doc(try tableKey(g.arena, @tagName(m.table))) else g.doc(comptime apiName(m.row).?);
}

fn unquote(s: []const u8) []const u8 {
    return if (std.mem.startsWith(u8, s, "@\"")) s[2 .. s.len - 1] else s;
}

pub fn upper(arena: std.mem.Allocator, s: []const u8) ![]const u8 {
    const out = try arena.alloc(u8, s.len);
    for (s, out) |ch, *o| o.* = std.ascii.toUpper(ch);
    return out;
}

pub const Kind = enum { heading, constant, handle, scalar, @"enum", flags, @"struct", table, function, groups, skip };

fn isNamed(V: type) bool {
    return @typeInfo(V) == .@"struct" and @hasDecl(V, "is_c_name");
}

/// DRAFT: What the entry `name` of `c.zig` is, or a table sharing its row struct when `name` is a `Table` value.
pub fn kindOf(comptime name: []const u8) Kind {
    if (!@hasDecl(c, name)) return if (@hasField(Table, name)) .table else @compileError(name ++ " is neither an entry of c.zig nor a table");
    const v = @field(c, name);
    const V = @TypeOf(v);
    if (@typeInfo(V) == .@"enum" and @hasDecl(V, "in_c_header")) return switch (v) {
        .heading => .heading,
        .build_groups => .groups,
    };
    if (@typeInfo(V) == .@"fn") return if (std.mem.startsWith(u8, name, "lw_")) .function else .skip;
    if (!isNamed(V)) return .skip;
    if (@typeInfo(@TypeOf(v.zig)) == .int) return .constant;
    if (@TypeOf(v.zig) != type) @compileError("c.zig names " ++ name ++ ", which is neither a type nor an integer");
    return switch (formOf(v.zig)) {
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

/// DRAFT: The name of entry `name` in the description: the PascalCase of its C name for a type, its C
/// name less `lw_` for a constant and the list of build groups, the entry's name otherwise.
pub fn jsonName(comptime name: []const u8) []const u8 {
    return switch (comptime kindOf(name)) {
        .heading, .function, .skip => name,
        .constant, .groups => name["lw_".len..],
        .table => if (@hasDecl(c, name)) comptime pascal(name["lw_".len..]) else name,
        .handle, .scalar, .@"enum", .flags, .@"struct" => comptime pascal(name["lw_".len..]),
    };
}

fn pascal(comptime snake_name: []const u8) []const u8 {
    var out: []const u8 = "";
    var it = std.mem.splitScalar(u8, snake_name, '_');
    while (it.next()) |w| {
        if (w.len == 0) continue;
        out = out ++ .{std.ascii.toUpper(w[0])} ++ w[1..];
    }
    return out;
}

pub fn formOf(T: type) schema.Form {
    return schema.formOf(T);
}

/// DRAFT: The entry of `c.zig` that names `T`, which is its C name, or null.
pub fn apiName(T: type) ?[]const u8 {
    return c.nameOf(T);
}

fn intC(T: type) []const u8 {
    const i = @typeInfo(T).int;
    return switch (i.bits) {
        8, 16, 32, 64 => (if (i.signedness == .signed) "int" else "uint") ++ std.fmt.comptimePrint("{d}", .{i.bits}) ++ "_t",
        else => @compileError("no C integer of " ++ @typeName(T)),
    };
}

fn IntOf(T: type) type {
    return switch (@typeInfo(T)) {
        .int => T,
        .@"enum" => |e| e.tag_type,
        .@"struct" => |s| s.backing_integer.?,
        else => @compileError("not held in an integer: " ++ @typeName(T)),
    };
}

pub fn cType(arena: std.mem.Allocator, T: type) ![]const u8 {
    return switch (comptime formOf(T)) {
        .table => "lw_table",
        .void, .untyped => "void",
        .float => if (T == f64) "double" else "float",
        .int => if (T == usize) "size_t" else intC(T),
        .span => "lw_span",
        .ref => |r| arena.print("lw_{s}_row", .{@tagName(r.table)}),
        .fourcc => "lw_fourcc",
        .key => |k| if (comptime apiName(T)) |n| n else if (k.fourcc) "lw_fourcc" else @compileError("gen_api has no C type for " ++ @typeName(T)),
        .float_bits, .version_word, .type_index, .top_position, .enumeration, .scalar, .flags, .@"struct", .handle => comptime apiName(T) orelse @compileError("no entry of c.zig names " ++ @typeName(T)),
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
        return g.docs.of(key);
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
    if (text.len != 0) return arena.print("{s}{s}{s}", .{ prefix, text, suffix });
    const head = std.mem.trimEnd(u8, prefix, ": ");
    const tail = std.mem.trimStart(u8, suffix, "; ");
    return arena.print("{s}{s}{s}", .{ head, if (head.len != 0 and tail.len != 0) "; " else "", tail });
}

pub fn roleUnknown(T: type, comptime member: []const u8) bool {
    if (!@hasDecl(T, "role_unknown")) return false;
    for (T.role_unknown) |v| if (std.mem.eql(u8, @tagName(v), member)) return true;
    return false;
}

fn marks(T: type, comptime member: []const u8) []const u8 {
    @setEvalBranchQuota(100_000);
    return if (roleUnknown(T, member)) "; role not known" else "";
}

pub fn enumPrefix(arena: std.mem.Allocator, comptime name: []const u8) ![]const u8 {
    if (std.mem.eql(u8, name, "lw_table")) return "LW_T_";
    return arena.print("{s}_", .{try upper(arena, name)});
}

pub fn flagPrefix(arena: std.mem.Allocator, comptime name: []const u8) ![]const u8 {
    const full = try upper(arena, name);
    if (!std.mem.endsWith(u8, full, "_FLAGS")) return error.FlagSetName;
    return arena.print("{s}_FLAG_", .{full[0 .. full.len - "_FLAGS".len]});
}

fn writeForward(g: *Gen, T: type) !void {
    const name = comptime apiName(T) orelse "";
    if (comptime name.len == 0 or (kindOf(name) != .@"enum" and kindOf(name) != .flags)) return;
    const n = try cType(g.arena, T);
    if (g.emitted.contains(n)) return;
    try g.out.print("enum {s} : {s};\ntypedef enum {s} {s};\n", .{ n, intC(IntOf(T)), n, n });
    try g.emitted.put(g.arena, n, {});
}

fn forwardFor(g: *Gen, T: type) !void {
    switch (@typeInfo(T)) {
        .pointer => |p| return forwardFor(g, p.child),
        .optional => |o| return forwardFor(g, o.child),
        else => try writeForward(g, if (T == OpenTable) Table else T),
    }
}

const markers = [_][]const u8{ "meta", "row_align", "nullable", "table", "span_kind", "span_pool", "empty", "CArray", "boolean_in", "fourcc", "Some", "is_table", "role_unknown", "tables" };

fn claim(g: *Gen, names: *std.StringHashMapUnmanaged([]const u8), c_name: []const u8, from: []const u8) !void {
    const got = try names.getOrPut(g.arena, c_name);
    if (got.found_existing) {
        std.debug.print("{s} and {s} both map to the C name {s}\n", .{ got.value_ptr.*, from, c_name });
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
        if (kind == .groups or kind == .function) {
            try claim(g, &names, name, name);
            continue;
        }
        if (kind == .table and !@hasDecl(c, name)) continue;
        if (kind == .constant) {
            try claim(g, &names, try upper(g.arena, name), name);
            continue;
        }
        try claim(g, &names, name, name);
        if (kind == .handle) continue;
        const T: type = declared(name);
        switch (@typeInfo(T)) {
            .@"enum" => |e| if (T != Table) inline for (e.field_names) |f| try claim(g, &names, try g.arena.print("{s}{s}", .{ try enumPrefix(g.arena, name), try upper(g.arena, f) }), name ++ "." ++ f),
            .@"struct" => |st| if (st.layout == .@"packed") inline for (st.field_names, st.field_types) |f, F| if (F == bool) try claim(g, &names, try g.arena.print("{s}{s}", .{ try flagPrefix(g.arena, name), try upper(g.arena, f) }), name ++ "." ++ f),
            else => {},
        }
        inline for (comptime declsOf(T)) |d| {
            const known = comptime for (markers) |m| {
                if (std.mem.eql(u8, m, d)) break true;
            } else false;
            const D = @TypeOf(@field(T, d));
            const nested = comptime switch (@typeInfo(D)) {
                .int, .comptime_int => true,
                .@"struct" => @hasDecl(D, "is_table"),
                else => false,
            };
            const alias = comptime D == type or @typeInfo(D) == .@"fn" or (@typeInfo(T) == .@"struct" and @typeInfo(T).@"struct".layout == .@"packed");
            if (!known and !alias and !nested and !std.mem.eql(u8, d, "count") and !std.mem.eql(u8, d, "stored_count")) {
                std.debug.print("{s}.{s} is a declaration the generator does not know\n", .{ name, d });
                return error.UnknownMarker;
            }
        }
    }
}

fn declsOf(T: type) []const [:0]const u8 {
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
                const nl = std.mem.findScalar(u8, d, '\n') orelse d.len;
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
                const value: []const u8 = if (v == std.math.maxInt(T) and T == u32) "UINT32_MAX" else if (v == std.math.maxInt(T) and T == u16) "UINT16_MAX" else if (@typeInfo(T).int.signedness == .signed and v == std.math.minInt(T)) try g.arena.print("INT{d}_MIN", .{@typeInfo(T).int.bits}) else try g.arena.print("{d}", .{v});
                try out.writeByte('\n');
                try blockComment(out, g.doc(name));
                try out.print("#define {s} {s}\n", .{ try upper(g.arena, name), value });
            },
            .handle => {
                try out.writeByte('\n');
                try blockComment(out, g.doc(name));
                try out.print("typedef struct {s} {s};\n", .{ name, name });
            },
            .scalar => {
                const T: type = declared(name);
                try out.writeByte('\n');
                try blockComment(out, g.doc(name));
                try out.print("typedef {s} {s};\n", .{ intC(IntOf(T)), name });
            },
            .@"enum" => try writeEnum(g, name),
            .flags => try writeFlags(g, name),
            .@"struct" => try writeStruct(g, name, declared(name)),
            .table => if (@hasDecl(c, name)) try writeStruct(g, name, declared(name)),
            .function => try writeFunction(g, name),
            .groups => {
                try out.print("\n/* {s}: ", .{name});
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
    for (comptime schema.build_groups, 0..) |group, i| {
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
    const T: type = declared(name);
    const out = g.out;
    const n = name;
    const prefix = try enumPrefix(g.arena, name);
    try out.writeByte('\n');
    try blockComment(out, g.doc(name));
    try out.print("typedef enum {s} : {s} {{\n", .{ n, intC(IntOf(T)) });
    try g.emitted.put(g.arena, n, {});
    const info = @typeInfo(T).@"enum";
    var members: std.ArrayList(Member) = .empty;
    if (T == Table) {
        var heading: ?[]const u8 = null;
        inline for (info.field_names, 0..) |f, i| {
            const m = metas[i];
            const h = comptime headingBefore(m);
            if (h != null and (heading == null or !std.mem.eql(u8, heading.?, h.?))) {
                if (heading != null) try members.append(g.arena, .{ .decl = "", .doc = "" });
                try members.append(g.arena, .{ .decl = try g.arena.print("  /* {s} */", .{firstLine(g.doc(h.?))}), .doc = "" });
                heading = h;
            }
            const row_c = try cType(g.arena, m.row);
            const d = if (m.shared) try g.arena.print("{s}: {s}", .{ row_c, try softText(g.arena, try tableDoc(g, m)) }) else row_c;
            try members.append(g.arena, .{ .decl = try g.arena.print("  {s}{s},", .{ prefix, try upper(g.arena, unquote(f)) }), .doc = d });
        }
        try members.append(g.arena, .{ .decl = "", .doc = "" });
        try members.append(g.arena, .{ .decl = "  LW_T_COUNT_", .doc = "" });
    } else {
        inline for (info.field_names, info.field_values, 0..) |f, v, i| {
            const sep = if (i + 1 == info.field_names.len) "" else ",";
            const suffix = comptime marks(T, f);
            const extra = if (T == lw.container.Rule) try ruleTable(g.arena, @field(T, f)) else "";
            try members.append(g.arena, .{ .decl = try g.arena.print("  {s}{s} = {d}{s}", .{ prefix, try upper(g.arena, unquote(f)), v, sep }), .doc = try withSuffix(g.arena, g.doc(name ++ "." ++ f), "", try g.arena.print("{s}{s}", .{ extra, suffix })) });
        }
    }
    try writeMembers(out, members.items);
    try out.print("}} {s};\n", .{n});
    if (T == Table) try writeRowTypes(g);
}

fn ruleTable(arena: std.mem.Allocator, r: lw.container.Rule) ![]const u8 {
    inline for (@typeInfo(lw.container.Rule).@"enum".field_names) |f| {
        if (r == @field(lw.container.Rule, f)) {
            const t = @field(lw.container.Rule.tables, f) orelse return "";
            return arena.print(" (rows of LW_T_{s})", .{try upper(arena, @tagName(t))});
        }
    }
    return "";
}

fn firstLine(d: []const u8) []const u8 {
    return d[0 .. std.mem.findScalar(u8, d, '\n') orelse d.len];
}

fn headingBefore(comptime m: schema.Entry) ?[]const u8 {
    @setEvalBranchQuota(1_000_000);
    const row = apiName(m.row).?;
    var last: ?[]const u8 = null;
    for (entries) |name| {
        if (kindOf(name) == .heading) last = name;
        if (std.mem.eql(u8, name, row)) return last;
    }
    return null;
}

fn referenced() [Table.count]bool {
    @setEvalBranchQuota(1_000_000);
    var out: [Table.count]bool = @splat(false);
    for (metas) |m| {
        for (@typeInfo(m.row).@"struct".field_types) |F| switch (formOf(F)) {
            .ref => |r| out[@backingInt(r.table)] = true,
            .run => |t| out[@backingInt(t)] = true,
            else => {},
        };
        for (m.select) |sel| for (sel.cases) |case| switch (case.is) {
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
    const T: type = declared(name);
    const out = g.out;
    const n = name;
    const prefix = try flagPrefix(g.arena, name);
    try out.writeByte('\n');
    try blockComment(out, g.doc(name));
    if (!g.emitted.contains(n)) {
        try out.print("typedef enum {s} : {s} {{\n", .{ n, intC(IntOf(T)) });
    } else try out.print("enum {s} : {s} {{\n", .{ n, intC(IntOf(T)) });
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
        try members.append(g.arena, .{ .decl = try g.arena.print("  {s}{s} = 0x{x}{s}", .{ prefix, try upper(g.arena, b.name), @as(u64, 1) << @intCast(b.bit), sep }), .doc = try withSuffix(g.arena, g.doc(try g.arena.print("{s}.{s}", .{ name, b.name })), "", suffix) });
    }
    try writeMembers(out, members.items);
    if (g.emitted.contains(n)) try out.writeAll("};\n") else try out.print("}} {s};\n", .{n});
    try g.emitted.put(g.arena, n, {});
}

fn spanPrefix(kind: lw.Span.Kind) []const u8 {
    return switch (kind) {
        .text, .utf8 => "text: ",
        .undecoded => "undecoded: ",
        .classed => "classed: ",
        .bytes => "",
    };
}

fn writeStruct(g: *Gen, comptime name: []const u8, S: type) !void {
    const out = g.out;
    const n = name;
    const info = @typeInfo(S).@"struct";
    inline for (info.field_types) |F| try forwardFor(g, F);
    try out.writeByte('\n');
    try blockComment(out, g.doc(name));
    try out.print("typedef struct {s} {{\n", .{n});
    var members: std.ArrayList(Member) = .empty;
    inline for (info.field_names, info.field_types) |f, F| {
        const raw = g.doc(name ++ "." ++ f);
        switch (comptime formOf(F)) {
            .run => |t| {
                const row = try g.arena.print("lw_{s}_row", .{@tagName(t)});
                try members.append(g.arena, .{ .decl = try g.arena.print("  {s} {s}_first;", .{ row, f }), .doc = try softText(g.arena, raw) });
                try members.append(g.arena, .{ .decl = try g.arena.print("  uint32_t {s}_count;", .{f}), .doc = "" });
            },
            .array => |a| {
                var names: std.ArrayList(u8) = .empty;
                inline for (a.names, 0..) |e, i| {
                    if (i != 0) try names.appendSlice(g.arena, ", ");
                    try names.appendSlice(g.arena, e);
                }
                try members.append(g.arena, .{ .decl = try g.arena.print("  {s} {s}[{d}];", .{ try cType(g.arena, a.element), f, a.names.len }), .doc = try withSuffix(g.arena, raw, try g.arena.print("{s}: ", .{names.items}), "") });
            },
            else => |form| {
                const prefix = comptime switch (form) {
                    .span => |sp| spanPrefix(sp.kind),
                    else => "",
                };
                try members.append(g.arena, .{ .decl = try g.arena.print("  {s} {s};", .{ try cType(g.arena, F), unquote(f) }), .doc = try withSuffix(g.arena, raw, prefix, "") });
            },
        }
    }
    try writeMembers(out, members.items);
    try out.print("}} {s};\n", .{n});
}

fn writeFunction(g: *Gen, comptime name: []const u8) !void {
    const info = @typeInfo(@TypeOf(@field(c, name))).@"fn";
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
        const param = try cType(g.arena, P.?);
        try out.print("{s}{s}{s}", .{ param, if (std.mem.endsWith(u8, param, "*")) "" else " ", names[i] });
    }
    try out.writeAll(");\n");
}

fn readSource(io: std.Io, arena: std.mem.Allocator, path: []const u8) ![:0]const u8 {
    return arena.dupeSentinel(u8, try std.Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(1 << 24)), 0);
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 3) return error.Usage;
    const docs = try readDocs(init.io, arena, args[1]);
    var text: std.Io.Writer.Allocating = .init(arena);
    var g: Gen = .{ .arena = arena, .docs = docs, .out = &text.writer };
    if (std.mem.eql(u8, args[2], "header")) try writeHeader(&g) else if (std.mem.eql(u8, args[2], "json")) try @import("gen_api_json.zig").write(&g) else if (std.mem.eql(u8, args[2], "catalog")) try @import("gen_api_catalog.zig").write(&g) else return error.Usage;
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
