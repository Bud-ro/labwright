//! DRAFT: Writes the C header and the JSON description of the C interface in `c.zig` from one walk of its
//! types by reflection, with the doc comments of their declarations, which it reads by parsing the sources.
//!
//! Usage: gen_abi SRC_DIR (header|json) [CHECKED_IN]. With CHECKED_IN it fails unless that file holds what it
//! would write; otherwise it writes to standard output.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const abi = internal.c;
const lw = internal.lw;
const tree = lw.tree;

// zlinter-disable declaration_naming function_naming - a list of types is a value the walk passes around, not a type

const library = "labwright_rsrc";
const prefix = "lw";
const width = 110;

const Category = enum { scalar, slice, pointer, array, @"enum", flags, @"struct", @"union" };

fn category(T: type) Category {
    return switch (@typeInfo(T)) {
        .int, .float, .bool, .@"opaque" => .scalar,
        .pointer, .optional => .pointer,
        .array => .array,
        .@"enum" => .@"enum",
        .@"union" => .@"union",
        .@"struct" => |s| if (s.layout == .@"packed") .flags else if (isSlice(T)) .slice else .@"struct",
        else => @compileError("the C interface holds no " ++ @typeName(T)),
    };
}

fn isSlice(T: type) bool {
    return @hasField(T, "ptr") and @hasField(T, "len") and (T == lw.Slice(Elem(T)) or T == lw.Bytes);
}

fn Elem(S: type) type {
    return @typeInfo(@FieldType(S, "ptr")).pointer.child;
}

fn pointerInfo(T: type) std.lang.Type.Pointer {
    return @typeInfo(switch (@typeInfo(T)) {
        .optional => |o| o.child,
        else => T,
    }).pointer;
}

fn fieldNames(T: type) []const [:0]const u8 {
    return switch (@typeInfo(T)) {
        .@"union" => |u| u.field_names,
        inline else => |s| s.field_names,
    };
}

fn fieldTypes(T: type) []const type {
    return switch (@typeInfo(T)) {
        .@"union" => |u| u.field_types,
        inline else => |s| s.field_types,
    };
}

fn has(list: []const type, T: type) bool {
    for (list) |x| {
        if (x == T) return true;
    }
    return false;
}

const functions: []const []const u8 = blk: {
    var out: []const []const u8 = &.{};
    for (@typeInfo(abi).@"struct".decl_names) |name| {
        if (std.mem.startsWith(u8, name, prefix ++ "_")) out = out ++ .{name};
    }
    break :blk out;
};

/// DRAFT: Every struct, union, slice, enum and set of flags the functions reach.
const reached: []const type = blk: {
    @setEvalBranchQuota(1 << 24);
    var queue: []const type = &.{};
    for (functions) |f| {
        const info = @typeInfo(@TypeOf(@field(abi, f))).@"fn";
        for (info.param_types) |P| queue = queue ++ .{P.?};
        queue = queue ++ .{info.return_type.?};
    }
    var found: []const type = &.{};
    while (queue.len != 0) {
        const T = queue[0];
        queue = queue[1..];
        if (T == void or has(found, T)) continue;
        switch (category(T)) {
            .scalar => {},
            .pointer => queue = queue ++ .{pointerInfo(T).child},
            .array => queue = queue ++ .{@typeInfo(T).array.child},
            .slice => {
                found = found ++ .{T};
                queue = queue ++ .{Elem(T)};
            },
            .@"enum" => found = found ++ .{T},
            .flags, .@"struct", .@"union" => {
                found = found ++ .{T};
                queue = queue ++ fieldTypes(T);
            },
        }
    }
    break :blk found;
};

/// DRAFT: `reached` in the order C declares it: enums and flags, then each struct, union and slice after those
/// it holds by value.
const ordered: []const type = blk: {
    @setEvalBranchQuota(1 << 24);
    var out: []const type = &.{};
    for (reached) |T| {
        if (category(T) == .@"enum" or category(T) == .flags) out = out ++ .{T};
    }
    for (reached) |T| out = place(T, out);
    break :blk out;
};

fn place(T: type, out: []const type) []const type {
    if (has(out, T)) return out;
    var o = out;
    switch (category(T)) {
        .@"struct", .@"union" => for (fieldTypes(T)) |F| {
            o = place(Value(F), o);
        },
        .slice => {},
        .scalar, .pointer, .array, .@"enum", .flags => return o,
    }
    return o ++ .{T};
}

/// DRAFT: Whether no slice before `T` in `ordered` has the C name of `T`: C declares a slice of a pointer and of a
/// nullable pointer once.
fn firstSlice(T: type) bool {
    for (ordered) |S| {
        if (S == T) return true;
        if (category(S) == .slice and std.mem.eql(u8, cName(S), cName(T))) return false;
    }
    unreachable;
}

fn Value(F: type) type {
    return if (category(F) == .array) Value(@typeInfo(F).array.child) else F;
}

const Parent = struct { holder: type, member: []const u8 };

fn anonymousParent(U: type) ?Parent {
    if (std.mem.find(u8, @typeName(U), "__") == null) return null;
    for (reached) |S| {
        if (category(S) != .@"struct") continue;
        for (fieldNames(S), fieldTypes(S)) |name, F| {
            if (F == U) return .{ .holder = S, .member = name };
        }
    }
    @compileError("no struct holds " ++ @typeName(U));
}

/// DRAFT: The name of a struct, union, enum or set of flags: the names of its declaration and of those around it,
/// past the file, end to end, a name in the plural followed by its singular given once; a row of the catalog's is
/// named with Catalog first, an unnamed union by the struct that holds it and the member.
fn nameOf(T: type) []const u8 {
    inline for (abi.row_sources) |S| {
        if (T == abi.Row(S)) return "Catalog" ++ baseName(@typeName(S));
    }
    if (anonymousParent(T)) |p| return nameOf(p.holder) ++ .{std.ascii.toUpper(p.member[0])} ++ p.member[1..];
    return baseName(@typeName(T));
}

fn docPath(T: type) []const u8 {
    inline for (abi.row_sources) |S| {
        if (T == abi.Row(S)) return @typeName(S);
    }
    if (anonymousParent(T)) |p| return docPath(p.holder) ++ "." ++ p.member;
    return @typeName(T);
}

fn baseName(comptime full: []const u8) []const u8 {
    var out: []const u8 = "";
    var it = std.mem.splitScalar(u8, full, '.');
    while (it.next()) |part| {
        if (!std.ascii.isUpper(part[0])) continue;
        out = if (std.mem.endsWith(u8, out, part ++ "s")) out[0 .. out.len - 1] else out ++ part;
    }
    return out;
}

fn snake(comptime name: []const u8) []const u8 {
    var out: []const u8 = "";
    for (name, 0..) |ch, i| {
        out = out ++ if (std.ascii.isUpper(ch)) (if (i == 0) "" else "_") ++ .{std.ascii.toLower(ch)} else .{ch};
    }
    return out;
}

fn upper(comptime name: []const u8) []const u8 {
    var out: [name.len]u8 = undefined;
    for (name, &out) |ch, *o| o.* = std.ascii.toUpper(ch);
    const final = out;
    return &final;
}

fn cName(T: type) []const u8 {
    return prefix ++ "_" ++ if (category(T) == .slice) "slice_" ++ sliceTag(Elem(T)) else snake(nameOf(T));
}

fn sliceTag(E: type) []const u8 {
    return switch (category(E)) {
        .scalar => @typeName(E),
        .pointer => sliceTag(pointerInfo(E).child) ++ "_ptr",
        .slice => "slice_" ++ sliceTag(Elem(E)),
        .array => std.fmt.comptimePrint("{s}x{d}", .{ sliceTag(@typeInfo(E).array.child), @typeInfo(E).array.len }),
        .@"enum", .flags, .@"struct", .@"union" => snake(nameOf(E)),
    };
}

comptime {
    @setEvalBranchQuota(1 << 25);
    for (reached, 0..) |A, i| {
        for (reached[0..i]) |B| {
            if (category(A) != .slice and category(B) != .slice and std.mem.eql(u8, nameOf(A), nameOf(B))) @compileError("two types of the C interface are named " ++ nameOf(A));
        }
    }
}

const c_keywords = [_][]const u8{ "auto", "bool", "break", "case", "char", "class", "const", "continue", "default", "delete", "do", "double", "else", "enum", "explicit", "export", "extern", "false", "float", "for", "friend", "goto", "if", "inline", "int", "long", "namespace", "new", "operator", "private", "protected", "public", "register", "restrict", "return", "short", "signed", "sizeof", "static", "struct", "switch", "template", "this", "true", "typedef", "typename", "union", "unsigned", "using", "virtual", "void", "volatile", "while" };

/// DRAFT: The name of member `name` in C: the name, with an underscore after it where it is a keyword of C or C++.
fn cMember(comptime name: []const u8) []const u8 {
    for (c_keywords) |k| {
        if (std.mem.eql(u8, k, name)) return name ++ "_";
    }
    return name;
}

fn cScalar(T: type) []const u8 {
    return switch (@typeInfo(T)) {
        .bool => "bool",
        .@"opaque" => "void",
        .float => |f| if (f.bits == 32) "float" else "double",
        .int => |i| if (T == usize) "size_t" else std.fmt.comptimePrint("{s}int{d}_t", .{ if (i.signedness == .signed) "" else "u", i.bits }),
        else => unreachable,
    };
}

/// DRAFT: The C declaration of `inner` as a `T`, `qualified` saying whether `T` is const.
fn cDecl(T: type, comptime inner: []const u8, comptime qualified: bool) []const u8 {
    const q = if (qualified) "const " else "";
    if (T == void) return "void " ++ inner;
    return switch (category(T)) {
        .pointer => cDecl(pointerInfo(T).child, "*" ++ q ++ inner, pointerInfo(T).attrs.@"const"),
        .array => cDecl(@typeInfo(T).array.child, (if (inner.len != 0 and inner[0] == '*') "(" ++ inner ++ ")" else inner) ++ std.fmt.comptimePrint("[{d}]", .{@typeInfo(T).array.len}), qualified),
        .scalar => q ++ cScalar(T) ++ " " ++ inner,
        .slice, .@"enum", .flags, .@"struct", .@"union" => q ++ cName(T) ++ " " ++ inner,
    };
}

/// DRAFT: The entry of `abi.tagged` whose tag selects the member of the union that member `member` of `S` holds.
fn taggedOf(S: type, comptime member: []const u8) ?abi.Tagged {
    for (abi.tagged) |t| {
        if (t.holder == S and std.mem.eql(u8, t.member, member)) return t;
    }
    return null;
}

/// DRAFT: The values of the tag of the union `U` that select its member `name`.
fn tagsOf(U: type, comptime name: []const u8) []const comptime_int {
    const t = for (abi.tagged) |t| {
        if (@FieldType(t.holder, t.member) == U) break t;
    } else return &.{};
    const e = @typeInfo(@FieldType(t.holder, t.tag)).@"enum";
    var out: []const comptime_int = &.{};
    for (e.field_values) |v| {
        if (t.select(v)) |m| {
            if (std.mem.eql(u8, m, name)) out = out ++ .{v};
        }
    }
    return out;
}

const Docs = struct {
    map: std.StringHashMapUnmanaged([]const u8) = .empty,
    params: std.StringHashMapUnmanaged([]const []const u8) = .empty,
    module: []const u8 = "",

    fn get(d: *const Docs, key: []const u8) []const u8 {
        return d.map.get(key) orelse "";
    }
};

/// DRAFT: Reads the doc comments of the files of `dir` and of its folder model, keyed as `@typeName` names the
/// declarations and as their members extend those names.
fn readDocs(io: std.Io, arena: std.mem.Allocator, dir: []const u8) !Docs {
    var docs: Docs = .{};
    for ([_][]const u8{ "", "model" }) |sub| {
        var d = try std.Io.Dir.cwd().openDir(io, try std.Io.Dir.path.join(arena, &.{ dir, sub }), .{ .iterate = true });
        defer d.close(io);
        var it = d.iterate();
        while (try it.next(io)) |entry| {
            if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".zig")) continue;
            const stem = entry.name[0 .. entry.name.len - ".zig".len];
            const text = try arena.dupeSentinel(u8, try d.readFileAlloc(io, entry.name, arena, .limited(1 << 24)), 0);
            const ast = try std.zig.Ast.parse(arena, text, .{});
            const key = if (sub.len == 0) stem else try arena.print("{s}.{s}", .{ sub, stem });
            try record(&docs, arena, &ast, key, ast.rootDecls());
            if (std.mem.eql(u8, key, "c")) docs.module = try joined(arena, &ast, 0, .container_doc_comment);
        }
    }
    return docs;
}

fn record(docs: *Docs, arena: std.mem.Allocator, ast: *const std.zig.Ast, path: []const u8, members: []const std.zig.Ast.Node.Index) !void {
    for (members) |m| {
        var buf: [1]std.zig.Ast.Node.Index = undefined;
        var name: []const u8 = undefined;
        var first: std.zig.Ast.TokenIndex = undefined;
        var inner: ?std.zig.Ast.Node.Index = null;
        if (ast.fullVarDecl(m)) |v| {
            name = ast.tokenSlice(v.ast.mut_token + 1);
            first = v.firstToken();
            inner = v.ast.init_node.unwrap();
        } else if (ast.fullFnProto(&buf, m)) |f| {
            name = ast.tokenSlice(f.name_token orelse continue);
            first = f.firstToken();
            var params: std.ArrayList([]const u8) = .empty;
            var p = f.iterate(ast);
            while (p.next()) |param| try params.append(arena, ast.tokenSlice(param.name_token.?));
            try docs.params.put(arena, try arena.print("{s}.{s}", .{ path, name }), params.items);
        } else if (ast.fullContainerField(m)) |f| {
            name = ast.tokenSlice(f.ast.main_token);
            first = f.firstToken();
            inner = f.ast.type_expr.unwrap();
        } else continue;
        var t = first;
        while (t > 0 and ast.tokenTag(t - 1) == .doc_comment) t -= 1;
        const key = try arena.print("{s}.{s}", .{ path, name });
        try docs.map.put(arena, key, try joined(arena, ast, t, .doc_comment));
        var two: [2]std.zig.Ast.Node.Index = undefined;
        if (inner) |i| if (ast.fullContainerDecl(&two, i)) |c| try record(docs, arena, ast, key, c.ast.members);
    }
}

/// DRAFT: The comment lines of tag `tag` from token `from` on, as one line, without the mark the first opens with.
fn joined(arena: std.mem.Allocator, ast: *const std.zig.Ast, from: std.zig.Ast.TokenIndex, tag: std.zig.Token.Tag) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var t = from;
    while (t < ast.tokens.len and ast.tokenTag(t) == tag) : (t += 1) {
        const line = std.mem.trim(u8, ast.tokenSlice(t)[3..], " \r");
        if (out.items.len != 0) try out.appendSlice(arena, if (line.len == 0) "\n\n" else if (std.mem.endsWith(u8, out.items, "\n")) "" else " ");
        try out.appendSlice(arena, line);
    }
    inline for (.{ "DRAFT:", "KEEP:" }) |mark| {
        if (std.mem.startsWith(u8, out.items, mark)) return std.mem.trimStart(u8, out.items[mark.len..], " ");
    }
    return out.items;
}

const Gen = struct {
    arena: std.mem.Allocator,
    docs: Docs,
    out: *std.Io.Writer,
};

/// DRAFT: Writes `text` as lines of at most `width` columns, each opened with `lead`.
fn wrapped(out: *std.Io.Writer, text: []const u8, lead: []const u8) !void {
    var paragraphs = std.mem.splitSequence(u8, text, "\n\n");
    var first_paragraph = true;
    while (paragraphs.next()) |para| {
        if (!first_paragraph) try out.print("{s}\n", .{std.mem.trimEnd(u8, lead, " ")});
        first_paragraph = false;
        var col: usize = 0;
        var words = std.mem.tokenizeScalar(u8, para, ' ');
        while (words.next()) |word| {
            if (col != 0 and col + 1 + word.len > width) {
                try out.writeByte('\n');
                col = 0;
            }
            if (col == 0) {
                try out.writeAll(lead);
                col = lead.len;
            } else {
                try out.writeByte(' ');
                col += 1;
            }
            try out.writeAll(word);
            col += word.len;
        }
        try out.writeByte('\n');
    }
}

fn comment(g: *Gen, doc: []const u8, indent: []const u8) !void {
    if (doc.len == 0) return;
    try wrapped(g.out, doc, try g.arena.print("{s}// ", .{indent}));
}

fn writeHeader(g: *Gen) !void {
    @setEvalBranchQuota(1 << 24);
    const out = g.out;
    try out.writeAll("// " ++ library ++ ".h: generated by tool/gen_abi.zig from src/c.zig. Do not edit.\n//\n");
    try wrapped(out, g.docs.module, "// ");
    try out.writeAll("//\n");
    try wrapped(out, "Needs C23 or C++11. A member named as a keyword of C or C++ takes an underscore after its name. A set of flags is an unsigned integer and a mask of each of its members; a member wider than a bit also has its shift. Defining " ++ comptime upper(prefix) ++ "_ASSERT_LAYOUT before including the header checks every size, alignment and offset against what the library was built with.", "// ");
    try out.writeAll("\n#ifndef " ++ comptime upper(library) ++ "_H\n#define " ++ upper(library) ++ "_H\n\n#include <stdbool.h>\n#include <stddef.h>\n#include <stdint.h>\n\n#ifdef __cplusplus\nextern \"C\" {\n#endif\n\n");
    try out.print("#define {s}_ABI_VERSION {d}\n\n", .{ comptime upper(prefix), abi.abi_version });
    inline for (ordered) |T| switch (comptime category(T)) {
        .@"struct" => try out.writeAll("typedef struct " ++ comptime cName(T) ++ " " ++ cName(T) ++ ";\n"),
        .slice => if (comptime firstSlice(T)) try out.writeAll("typedef struct " ++ comptime cName(T) ++ " " ++ cName(T) ++ ";\n"),
        .@"union" => try out.writeAll("typedef union " ++ comptime cName(T) ++ " " ++ cName(T) ++ ";\n"),
        else => {},
    };
    inline for (ordered) |T| {
        const c = comptime cName(T);
        switch (comptime category(T)) {
            .@"enum" => {
                const e = @typeInfo(T).@"enum";
                try out.writeByte('\n');
                try comment(g, g.docs.get(comptime docPath(T)), "");
                try out.writeAll("typedef enum " ++ c ++ " : " ++ comptime cScalar(@Int(@typeInfo(e.tag_type).int.signedness, @sizeOf(e.tag_type) * 8)) ++ " {\n");
                inline for (e.field_names, e.field_values) |name, v| {
                    try comment(g, g.docs.get(comptime docPath(T) ++ "." ++ name), "  ");
                    try out.print("  {s}_{s} = {d},\n", .{ comptime upper(c), comptime upper(name), v });
                }
                try out.writeAll("} " ++ c ++ ";\n");
            },
            .flags => {
                const s = @typeInfo(T).@"struct";
                try out.writeByte('\n');
                try comment(g, g.docs.get(comptime docPath(T)), "");
                try out.writeAll("typedef " ++ comptime cScalar(s.backing_integer.?) ++ " " ++ c ++ ";\n");
                inline for (s.field_names, s.field_types) |name, F| {
                    if (name[0] == '_') continue;
                    const shift = @bitOffsetOf(T, name);
                    const mask = ((1 << @bitSizeOf(F)) - 1) << shift;
                    try comment(g, g.docs.get(comptime docPath(T) ++ "." ++ name), "");
                    try out.print("#define {s}_{s} 0x{x}u\n", .{ comptime upper(c), comptime upper(name), mask });
                    if (@bitSizeOf(F) > 1) try out.print("#define {s}_{s}_SHIFT {d}\n", .{ comptime upper(c), comptime upper(name), shift });
                }
            },
            .slice => {
                if (comptime !firstSlice(T)) continue;
                try out.writeAll("\nstruct " ++ c ++ " {\n  " ++ comptime cDecl(@FieldType(T, "ptr"), "ptr", false) ++ ";\n  size_t len;\n};\n");
            },
            .@"struct", .@"union" => {
                try out.writeByte('\n');
                try comment(g, g.docs.get(comptime docPath(T)), "");
                try out.writeAll(comptime (if (category(T) == .@"union") "union " else "struct ") ++ c ++ " {\n");
                inline for (comptime fieldNames(T), comptime fieldTypes(T)) |name, F| {
                    var doc = g.docs.get(comptime docPath(T) ++ "." ++ name);
                    if (comptime tree.isComputed(T, name)) doc = if (doc.len == 0) "Computed by parse." else try g.arena.print("Computed by parse: {s}", .{doc});
                    try comment(g, doc, "  ");
                    try out.writeAll("  " ++ comptime cDecl(F, cMember(name), false) ++ ";\n");
                }
                try out.writeAll("};\n");
            },
            .scalar, .pointer, .array => unreachable,
        }
    }
    inline for (functions) |f| {
        const info = @typeInfo(@TypeOf(@field(abi, f))).@"fn";
        const names = g.docs.params.get("c." ++ f).?;
        try out.writeByte('\n');
        try comment(g, g.docs.get("c." ++ f), "");
        try out.writeAll(comptime cDecl(info.return_type.?, f, false) ++ "(");
        if (info.param_types.len == 0) try out.writeAll("void");
        inline for (info.param_types, 0..) |P, i| {
            if (i != 0) try out.writeAll(", ");
            try out.writeAll(comptime cDecl(P.?, "", false));
            try out.writeAll(names[i]);
        }
        try out.writeAll(");\n");
    }
    try out.writeAll("\n#ifdef " ++ comptime upper(prefix) ++ "_ASSERT_LAYOUT\n");
    inline for (ordered) |T| {
        if (comptime category(T) == .slice and !firstSlice(T)) continue;
        const c = comptime cName(T);
        try out.print("static_assert(sizeof({s}) == {d}, \"{s}\");\n", .{ c, @sizeOf(T), c });
        switch (comptime category(T)) {
            .@"struct", .slice, .@"union" => {
                try out.print("static_assert(alignof({s}) == {d}, \"{s}\");\n", .{ c, @alignOf(T), c });
                if (comptime category(T) != .@"union") inline for (comptime fieldNames(T)) |name| {
                    try out.print("static_assert(offsetof({s}, {s}) == {d}, \"{s}.{s}\");\n", .{ c, comptime cMember(name), @offsetOf(T, name), c, name });
                };
            },
            else => {},
        }
    }
    try out.writeAll("#endif\n\n#ifdef __cplusplus\n}\n#endif\n\n#endif\n");
}

const Json = struct {
    out: *std.Io.Writer,
    first: bool = true,

    fn key(j: *Json, k: []const u8) !void {
        try j.out.writeAll(if (j.first) "" else ",");
        j.first = false;
        try j.out.print("\"{s}\":", .{k});
    }

    fn string(j: *Json, k: []const u8, v: []const u8) !void {
        try j.key(k);
        try std.json.Stringify.encodeJsonString(v, .{}, j.out);
    }

    fn doc(j: *Json, v: []const u8) !void {
        if (v.len != 0) try j.string("doc", v);
    }

    fn int(j: *Json, k: []const u8, v: anytype) !void {
        try j.key(k);
        try j.out.print("{d}", .{v});
    }

    fn flag(j: *Json, k: []const u8, v: bool) !void {
        if (!v) return;
        try j.key(k);
        try j.out.writeAll("true");
    }
};

/// DRAFT: Writes the description of type `T`: a scalar by its Zig name, `"void"` for what an untyped pointer points
/// to, `"text"` for UTF-8, and otherwise an
/// object: `ref` names a declared type, `pointer` (and `nullable`), `slice` and `array` (and `len`) give their
/// element.
fn writeType(out: *std.Io.Writer, T: type) !void {
    switch (comptime category(T)) {
        .scalar => try out.print("\"{s}\"", .{if (T == anyopaque) "void" else @typeName(T)}),
        .slice => if (comptime T == lw.Slice(u8)) try out.writeAll("\"text\"") else {
            try out.writeAll("{\"slice\":");
            try writeType(out, Elem(T));
            try out.writeAll("}");
        },
        .pointer => {
            try out.writeAll("{\"pointer\":");
            try writeType(out, pointerInfo(T).child);
            try out.writeAll(if (@typeInfo(T) == .optional) ",\"nullable\":true}" else "}");
        },
        .array => {
            try out.writeAll("{\"array\":");
            try writeType(out, @typeInfo(T).array.child);
            try out.print(",\"len\":{d}}}", .{@typeInfo(T).array.len});
        },
        else => try out.print("{{\"ref\":\"{s}\"}}", .{comptime nameOf(T)}),
    }
}

fn writeJson(g: *Gen) !void {
    @setEvalBranchQuota(1 << 24);
    const out = g.out;
    try out.writeAll("{\n \"library\": \"" ++ library ++ "\",\n");
    try out.print(" \"abi_version\": {d},\n \"doc\": ", .{abi.abi_version});
    try std.json.Stringify.encodeJsonString(g.docs.module, .{}, out);
    try out.writeAll(",\n \"types\": [");
    var first_type = true;
    inline for (ordered) |T| {
        if (comptime category(T) == .slice) continue;
        try out.writeAll(if (first_type) "\n  {" else ",\n  {");
        first_type = false;
        var j: Json = .{ .out = out };
        try j.string("kind", @tagName(comptime category(T)));
        try j.string("name", comptime nameOf(T));
        try j.string("c_name", comptime cName(T));
        switch (comptime category(T)) {
            .@"enum" => {
                const e = @typeInfo(T).@"enum";
                try j.string("backing", @typeName(@Int(@typeInfo(e.tag_type).int.signedness, @sizeOf(e.tag_type) * 8)));
                try j.int("bits", @bitSizeOf(e.tag_type));
                try j.flag("open", e.mode == .nonexhaustive);
                try j.doc(g.docs.get(comptime docPath(T)));
                try out.writeAll(",\"values\":[");
                inline for (e.field_names, e.field_values, 0..) |name, v, i| {
                    try out.writeAll(if (i == 0) "\n   {" else ",\n   {");
                    var m: Json = .{ .out = out };
                    try m.string("name", name);
                    try m.int("value", v);
                    try m.doc(g.docs.get(comptime docPath(T) ++ "." ++ name));
                    try out.writeAll("}");
                }
            },
            .flags => {
                const s = @typeInfo(T).@"struct";
                try j.string("backing", @typeName(s.backing_integer.?));
                try j.doc(g.docs.get(comptime docPath(T)));
                try out.writeAll(",\"fields\":[");
                var first = true;
                inline for (s.field_names, s.field_types) |name, F| {
                    if (name[0] == '_') continue;
                    try out.writeAll(if (first) "\n   {" else ",\n   {");
                    first = false;
                    var m: Json = .{ .out = out };
                    try m.string("name", name);
                    try m.int("bit", @bitOffsetOf(T, name));
                    try m.key("type");
                    try writeType(out, F);
                    try m.doc(g.docs.get(comptime docPath(T) ++ "." ++ name));
                    try out.writeAll("}");
                }
            },
            .@"struct", .@"union" => {
                try j.int("size", @sizeOf(T));
                try j.int("align", @alignOf(T));
                try j.doc(g.docs.get(comptime docPath(T)));
                try out.writeAll(",\"members\":[");
                inline for (comptime fieldNames(T), comptime fieldTypes(T), 0..) |name, F, i| {
                    try out.writeAll(if (i == 0) "\n   {" else ",\n   {");
                    var m: Json = .{ .out = out };
                    try m.string("name", name);
                    if (comptime !std.mem.eql(u8, cMember(name), name)) try m.string("c_name", comptime cMember(name));
                    try m.key("type");
                    try writeType(out, F);
                    if (comptime category(T) == .@"struct") try m.int("offset", @offsetOf(T, name));
                    if (comptime category(T) == .@"union") {
                        try m.key("tags");
                        try out.writeAll("[");
                        inline for (comptime tagsOf(T, name), 0..) |v, k| try out.print("{s}{d}", .{ if (k == 0) "" else ",", v });
                        try out.writeAll("]");
                    }
                    try m.flag("computed", comptime tree.isComputed(T, name));
                    try m.flag("base", comptime i == 0 and category(F) == .@"struct" and tree.isBase(F));
                    if (comptime taggedOf(T, name)) |t| try m.string("tag", t.tag);
                    try m.doc(g.docs.get(comptime docPath(T) ++ "." ++ name));
                    try out.writeAll("}");
                }
            },
            .scalar, .pointer, .array, .slice => unreachable,
        }
        try out.writeAll("]}");
    }
    try out.writeAll("\n ],\n \"functions\": [");
    inline for (functions, 0..) |f, i| {
        const info = @typeInfo(@TypeOf(@field(abi, f))).@"fn";
        const names = g.docs.params.get("c." ++ f).?;
        try out.writeAll(if (i == 0) "\n  {" else ",\n  {");
        var j: Json = .{ .out = out };
        try j.string("name", f[prefix.len + 1 ..]);
        try j.string("symbol", f);
        try j.key("returns");
        if (info.return_type.? == void) try out.writeAll("\"void\"") else try writeType(out, info.return_type.?);
        try j.doc(g.docs.get("c." ++ f));
        try out.writeAll(",\"params\":[");
        inline for (info.param_types, 0..) |P, k| {
            try out.print("{s}{{\"name\":\"{s}\",\"type\":", .{ if (k == 0) "" else ",", names[k] });
            try writeType(out, P.?);
            try out.writeAll("}");
        }
        try out.writeAll("]}");
    }
    try out.writeAll("\n ]\n}\n");
}

pub fn main(init: std.process.Init) anyerror!void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 3) return error.Usage;
    var text: std.Io.Writer.Allocating = .init(arena);
    var g: Gen = .{ .arena = arena, .docs = try readDocs(init.io, arena, args[1]), .out = &text.writer };
    if (std.mem.eql(u8, args[2], "header")) try writeHeader(&g) else if (std.mem.eql(u8, args[2], "json")) try writeJson(&g) else return error.Usage;
    if (args.len > 3) {
        const checked_in = try std.Io.Dir.cwd().readFileAlloc(init.io, args[3], arena, .limited(1 << 26));
        if (!std.mem.eql(u8, checked_in, text.written())) {
            std.debug.print("{s} is not what tool/gen_abi.zig generates: run zig build gen\n", .{args[3]});
            return error.Stale;
        }
        return;
    }
    var buffer: [1 << 16]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buffer);
    try stdout.interface.writeAll(text.written());
    try stdout.interface.flush();
}
