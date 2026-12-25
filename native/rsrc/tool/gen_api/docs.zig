//! DRAFT: Reads the doc comments of the C interface by parsing `c.zig` with `std.zig.Ast` and following
//! the path that each `names` takes through the files it names. A doc comment on an entry of `c.zig`
//! replaces the doc comment of the declaration it names. The doc comment of `c.zig` opens the header.
//!
//! A doc comment read outside `c.zig` names a declaration by its Zig path in a code span, which the
//! header and the description give as that declaration's C name: `lw_x` for a type, the `LW_` name of
//! a constant, a value, a bit or a table, `lw_x.field` for a field, and for a function the `lw_`
//! function whose entry of `exposed` names it. The path is resolved as the documentation site
//! resolves it: its first part looked up from the documented declaration outward, each later part a
//! member of the part before. A code span shaped as a path that names nothing the header holds fails
//! the generator, unless it starts with a field of a container around the documented declaration; so
//! does a dotted path to a declaration the header holds outside a code span.

const gen = @import("../gen_api.zig");
const internal = @import("labwright_rsrc_internal");
const std = @import("std");
const c = internal.c;
const Ast = std.zig.Ast;

/// DRAFT: The doc comment lines of `tree` from token `from` up to token `to`, without the review mark
/// the first line opens with.
fn joined(arena: std.mem.Allocator, tree: *const Ast, from: Ast.TokenIndex, to: Ast.TokenIndex) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (from..to) |t| {
        const line = std.mem.trimEnd(u8, tree.tokenSlice(@intCast(t))[3..], "\r");
        if (out.items.len != 0) try out.append(arena, '\n');
        try out.appendSlice(arena, if (std.mem.startsWith(u8, line, " ")) line[1..] else line);
    }
    inline for (.{ "DRAFT:", "KEEP:" }) |mark| {
        if (std.mem.startsWith(u8, out.items, mark)) return std.mem.trimStart(u8, out.items[mark.len..], " ");
    }
    return out.items;
}

fn commentBefore(arena: std.mem.Allocator, tree: *const Ast, first: Ast.TokenIndex) ![]const u8 {
    var t = first;
    while (t > 0 and tree.tokenTag(t - 1) == .doc_comment) t -= 1;
    return joined(arena, tree, t, first);
}

fn isBuiltin(tree: *const Ast, node: Ast.Node.Index, name: []const u8) bool {
    var buf: [2]Ast.Node.Index = undefined;
    _ = tree.builtinCallParams(&buf, node) orelse return false;
    return std.mem.eql(u8, tree.tokenSlice(tree.nodeMainToken(node)), name);
}

fn importOf(tree: *const Ast, node: Ast.Node.Index) ?[]const u8 {
    var buf: [2]Ast.Node.Index = undefined;
    const params = tree.builtinCallParams(&buf, node) orelse return null;
    if (!std.mem.eql(u8, tree.tokenSlice(tree.nodeMainToken(node)), "@import") or params.len != 1) return null;
    return std.mem.trim(u8, tree.tokenSlice(tree.nodeMainToken(params[0])), "\"");
}

const Source = struct { path: []const u8, tree: Ast };

/// DRAFT: The members of one container of a source file, the declaration that declares it (the root
/// for a file), and the scope that declaration lies in.
const Scope = struct {
    file: *const Source,
    node: Ast.Node.Index,
    members: []const Ast.Node.Index,
    parent: ?*const Scope = null,
};

/// DRAFT: A member of a container of a source file, a declaration, a function or a field, and the
/// container it is a member of.
const Decl = struct { scope: Scope, node: Ast.Node.Index };

/// DRAFT: What a path names once its aliases are followed: a member of a container, or a file (its root).
const Target = struct { file: *const Source, node: Ast.Node.Index };

/// DRAFT: The C name of each declaration of the library that the header holds.
const CNames = std.AutoHashMapUnmanaged(Target, []const u8);

/// DRAFT: Finds the declarations that paths name by parsing the files they pass through.
const Resolver = struct {
    io: std.Io,
    arena: std.mem.Allocator,
    files: std.StringHashMapUnmanaged(*Source) = .empty,

    fn load(r: *Resolver, path: []const u8) !*Source {
        if (r.files.get(path)) |f| return f;
        const f = try r.arena.create(Source);
        const text = try r.arena.dupeSentinel(u8, try std.Io.Dir.cwd().readFileAlloc(r.io, path, r.arena, .limited(1 << 24)), 0);
        f.* = .{ .path = path, .tree = try Ast.parse(r.arena, text, .{}) };
        if (f.tree.errors.len != 0) return error.ParseFailed;
        try r.files.put(r.arena, path, f);
        return f;
    }

    fn root(f: *const Source) Scope {
        return .{ .file = f, .node = .root, .members = f.tree.rootDecls() };
    }

    /// DRAFT: The file `file` imports from `from`, or null for a module that is not a file of the library.
    fn imported(r: *Resolver, from: *const Source, file: []const u8) !?Scope {
        if (!std.mem.endsWith(u8, file, ".zig")) return null;
        return root(try r.load(try std.Io.Dir.path.join(r.arena, &.{ std.Io.Dir.path.dirname(from.path) orelse ".", file })));
    }

    /// DRAFT: The name of member `m` when it is a declaration or a function, or, with `fields`, a field.
    fn nameOf(tree: *const Ast, m: Ast.Node.Index, fields: bool) ?[]const u8 {
        if (tree.fullVarDecl(m)) |v| return tree.tokenSlice(v.ast.mut_token + 1);
        var buf: [1]Ast.Node.Index = undefined;
        if (tree.fullFnProto(&buf, m)) |p| return tree.tokenSlice(p.name_token orelse return null);
        if (fields) if (tree.fullContainerField(m)) |f| return tree.tokenSlice(f.ast.main_token);
        return null;
    }

    /// DRAFT: The member of `scope` named `name`: a declaration or a function, or, with `fields`, a field.
    fn child(scope: Scope, name: []const u8, fields: bool) ?Decl {
        for (scope.members) |m| {
            const n = nameOf(&scope.file.tree, m, fields) orelse continue;
            if (std.mem.eql(u8, gen.unquote(n), name)) return .{ .scope = scope, .node = m };
        }
        return null;
    }

    /// DRAFT: The declaration or function `name` names from within `scope`: a member of `scope` or of a
    /// scope around it, the nearest first.
    fn lookup(scope: Scope, name: []const u8) ?Decl {
        var s: ?*const Scope = &scope;
        while (s) |cur| : (s = cur.parent) {
            if (child(cur.*, name, false)) |d| return d;
        }
        return null;
    }

    /// DRAFT: The declaration that `node`, an identifier or a field access, names from within `scope`.
    fn resolve(r: *Resolver, scope: Scope, node: Ast.Node.Index) anyerror!Decl {
        const tree = &scope.file.tree;
        switch (tree.nodeTag(node)) {
            .identifier => return lookup(scope, tree.tokenSlice(tree.nodeMainToken(node))) orelse error.UnknownDeclaration,
            .field_access => {
                const lhs, const name = tree.nodeData(node).node_and_token;
                return child(try r.container(scope, lhs), tree.tokenSlice(name), false) orelse error.UnknownDeclaration;
            },
            else => return error.NotAPath,
        }
    }

    /// DRAFT: The members of the container that `node` names from within `scope`.
    fn container(r: *Resolver, scope: Scope, node: Ast.Node.Index) !Scope {
        if (importOf(&scope.file.tree, node)) |file| return try r.imported(scope.file, file) orelse error.NotAContainer;
        return try r.members(try r.final(try r.resolve(scope, node))) orelse error.NotAContainer;
    }

    /// DRAFT: The declaration `d` names when it is another name for one, else `d`.
    fn final(r: *Resolver, d: Decl) !Decl {
        var cur = d;
        while (true) {
            const tree = &cur.scope.file.tree;
            const v = tree.fullVarDecl(cur.node) orelse return cur;
            const init = v.ast.init_node.unwrap() orelse return cur;
            switch (tree.nodeTag(init)) {
                .identifier, .field_access => cur = try r.resolve(cur.scope, init),
                else => return cur,
            }
        }
    }

    /// DRAFT: The members of the container that `d`, a final declaration, declares, or null.
    fn members(r: *Resolver, d: Decl) !?Scope {
        const tree = &d.scope.file.tree;
        const v = tree.fullVarDecl(d.node) orelse return null;
        const init = v.ast.init_node.unwrap() orelse return null;
        if (importOf(tree, init)) |file| return try r.imported(d.scope.file, file);
        if (isBuiltin(tree, init, "@This")) return d.scope;
        var buf: [2]Ast.Node.Index = undefined;
        const decl = tree.fullContainerDecl(&buf, init) orelse return null;
        const parent = try r.arena.create(Scope);
        parent.* = d.scope;
        return .{ .file = d.scope.file, .node = d.node, .members = try r.arena.dupe(Ast.Node.Index, decl.ast.members), .parent = parent };
    }

    /// DRAFT: What `d` names once its aliases are followed.
    fn target(r: *Resolver, d: Decl) !Target {
        const f = try r.final(d);
        const tree = &f.scope.file.tree;
        if (tree.fullVarDecl(f.node)) |v| if (v.ast.init_node.unwrap()) |init| {
            if (importOf(tree, init)) |file| if (try r.imported(f.scope.file, file)) |s| return .{ .file = s.file, .node = .root };
            if (isBuiltin(tree, init, "@This")) return .{ .file = f.scope.file, .node = f.scope.node };
        };
        return .{ .file = f.scope.file, .node = f.node };
    }

    /// DRAFT: What the dotted `path` names from within `scope` as the documentation site resolves a code
    /// span: the first part a declaration looked up from `scope` outward, each later part a member of
    /// what the part before names. Null when it names nothing.
    fn named(r: *Resolver, scope: Scope, p: []const u8) ?Target {
        return r.target(r.declOf(scope, p) orelse return null) catch null;
    }

    fn declOf(r: *Resolver, scope: Scope, p: []const u8) ?Decl {
        var it = std.mem.splitScalar(u8, p, '.');
        var d = lookup(scope, gen.unquote(it.first())) orelse return null;
        while (it.next()) |name| {
            const s = (r.members(r.final(d) catch return null) catch return null) orelse return null;
            d = child(s, gen.unquote(name), true) orelse return null;
        }
        return d;
    }

    fn doc(r: *Resolver, d: Decl) ![]const u8 {
        const tree = &d.scope.file.tree;
        const first = if (tree.fullVarDecl(d.node)) |v| v.firstToken() else if (tree.fullContainerField(d.node)) |f| f.firstToken() else tree.firstToken(d.node);
        return commentBefore(r.arena, tree, first);
    }
};

/// DRAFT: Writes the doc comments of declarations outside `c.zig` in the header's terms.
const Translator = struct {
    r: *Resolver,
    names: *const CNames,
    failed: *bool,

    /// DRAFT: `doc`, read in `scope`, with each code span that names a declaration the header holds
    /// replaced by its C name. A code span that starts with a field of a container around `scope`
    /// stays as it is; any other code span shaped as a path is an error.
    fn translate(t: Translator, scope: Scope, doc: []const u8) ![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        var i: usize = 0;
        while (std.mem.findScalarPos(u8, doc, i, '`')) |open| {
            const close = std.mem.findScalarPos(u8, doc, open + 1, '`') orelse break;
            const span = doc[open + 1 .. close];
            try out.appendSlice(t.r.arena, doc[i..open]);
            i = close + 1;
            if (isPath(span)) {
                if (t.r.named(scope, span)) |found| if (t.names.get(found)) |c_name| {
                    if (endsWithArticleA(out.items)) try out.insert(t.r.arena, out.items.len - 1, 'n');
                    try out.appendSlice(t.r.arena, c_name);
                    continue;
                };
                if (!fieldAround(scope, span[0 .. std.mem.findScalar(u8, span, '.') orelse span.len])) {
                    std.debug.print("{s}: the code span `{s}` names nothing the C header holds\n", .{ scope.file.path, span });
                    t.failed.* = true;
                }
            }
            try out.appendSlice(t.r.arena, doc[open .. close + 1]);
        }
        try out.appendSlice(t.r.arena, doc[i..]);
        try t.check(scope, out.items);
        return out.items;
    }

    /// DRAFT: Whether `text` ends with the article "a" and one space or line break. Every C name is
    /// spelled out when read aloud, so it takes "an".
    fn endsWithArticleA(text: []const u8) bool {
        const n = text.len;
        if (n < 2 or !std.ascii.isWhitespace(text[n - 1])) return false;
        if (text[n - 2] != 'a' and text[n - 2] != 'A') return false;
        return n == 2 or !isTail(text[n - 3]);
    }

    /// DRAFT: Fails when `text`, read in `scope`, names outside a code span a dotted path to a
    /// declaration the header holds.
    fn check(t: Translator, scope: Scope, text: []const u8) !void {
        var i: usize = 0;
        var in_span = false;
        while (i < text.len) {
            if (text[i] == '`') in_span = !in_span;
            const starts = !in_span and isHead(text[i]) and (i == 0 or !(isTail(text[i - 1]) or text[i - 1] == '.'));
            if (!starts) {
                i += 1;
                continue;
            }
            var end = i;
            var dots: usize = 0;
            while (end < text.len and isTail(text[end])) : (end += 1) {
                if (end + 2 < text.len and text[end + 1] == '.' and isHead(text[end + 2])) {
                    end += 1;
                    dots += 1;
                }
            }
            if (dots != 0) if (t.r.named(scope, text[i..end])) |found| if (t.names.contains(found)) {
                std.debug.print("{s}: the generated doc names the Zig path {s}: write it in a code span\n", .{ scope.file.path, text[i..end] });
                t.failed.* = true;
            };
            i = end;
        }
    }

    fn fieldAround(scope: Scope, name: []const u8) bool {
        var s: ?*const Scope = &scope;
        while (s) |cur| : (s = cur.parent) {
            const d = Resolver.child(cur.*, name, true) orelse continue;
            if (cur.file.tree.fullContainerField(d.node) != null) return true;
        }
        return false;
    }
};

fn isHead(ch: u8) bool {
    return std.ascii.isAlphabetic(ch) or ch == '_';
}

fn isTail(ch: u8) bool {
    return std.ascii.isAlphanumeric(ch) or ch == '_';
}

/// DRAFT: Whether `span` is shaped as a path: identifiers, or `@"…"` names, joined by dots.
fn isPath(span: []const u8) bool {
    var it = std.mem.splitScalar(u8, span, '.');
    while (it.next()) |part| {
        if (std.mem.startsWith(u8, part, "@\"") and part.len > 3 and part[part.len - 1] == '"') continue;
        if (part.len == 0 or !isHead(part[0])) return false;
        for (part) |ch| if (!isTail(ch)) return false;
    }
    return true;
}

/// DRAFT: The C name of entry `name` when it names a declaration, and the C names of the members a doc
/// may name: the values of an enumeration, the bits of a set of flags and the fields of a struct, each
/// as member and C name.
fn cNamesOf(arena: std.mem.Allocator, name: []const u8) !struct { ?[]const u8, []const [2][]const u8 } {
    @setEvalBranchQuota(1_000_000);
    inline for (gen.entries) |e| if (std.mem.eql(u8, e, name)) {
        var out: std.ArrayList([2][]const u8) = .empty;
        switch (comptime gen.kindOf(e)) {
            .@"enum" => {
                const prefix = try gen.enumPrefix(arena, e);
                inline for (@typeInfo(gen.declared(e)).@"enum".field_names) |f| try out.append(arena, .{ f, try std.mem.concat(arena, u8, &.{ prefix, try gen.upper(arena, f) }) });
            },
            .flags => {
                const T: type = gen.declared(e);
                const prefix = try gen.flagPrefix(arena, e);
                inline for (@typeInfo(T).@"struct".field_names, @typeInfo(T).@"struct".field_types) |f, F| {
                    if (F == bool) try out.append(arena, .{ f, try std.mem.concat(arena, u8, &.{ prefix, try gen.upper(arena, f) }) });
                }
                inline for (@typeInfo(T).@"struct".decl_names) |d| {
                    if (@TypeOf(@field(T, d)) == std.meta.FieldEnum(T)) try out.append(arena, .{ d, try std.mem.concat(arena, u8, &.{ prefix, try gen.upper(arena, d) }) });
                }
            },
            .@"struct", .table => inline for (@typeInfo(gen.declared(e)).@"struct".field_names) |f| {
                try out.append(arena, .{ f, e ++ "." ++ f });
            },
            .heading, .constant, .handle, .scalar, .function, .skip => {},
        }
        return .{ switch (comptime gen.kindOf(e)) {
            .constant => try gen.upper(arena, e),
            .handle, .scalar, .@"enum", .flags, .@"struct", .table => e,
            .heading, .function, .skip => null,
        }, out.items };
    };
    return .{ null, &.{} };
}

/// DRAFT: The declaration an entry of `c.zig` names, and the members of it that a doc may name.
const Entry = struct { decl: Decl, members: []const [2][]const u8 };

fn claimTarget(arena: std.mem.Allocator, names: *CNames, t: Target, c_name: []const u8) !void {
    const got = try names.getOrPut(arena, t);
    if (got.found_existing and !std.mem.eql(u8, got.value_ptr.*, c_name)) {
        std.debug.print("{s} and {s} name one Zig declaration\n", .{ got.value_ptr.*, c_name });
        return error.CNameClash;
    }
    got.value_ptr.* = c_name;
}

/// DRAFT: The C name of each declaration of the library that an entry of `c.zig` names, of the members
/// of those declarations that the header holds, and of each function a C function exposes; and in
/// `entries` what each entry names. Fails when two declarations take one C name.
fn readNames(r: *Resolver, top: Scope, entries: *std.StringHashMapUnmanaged(Entry)) !CNames {
    const tree = &top.file.tree;
    var names: CNames = .empty;
    for (tree.rootDecls()) |node| {
        const v = tree.fullVarDecl(node) orelse continue;
        if (v.visib_token == null) continue;
        const name = tree.tokenSlice(v.ast.mut_token + 1);
        var buf: [1]Ast.Node.Index = undefined;
        const call = tree.fullCall(&buf, v.ast.init_node.unwrap() orelse continue) orelse continue;
        if (call.ast.params.len != 1) continue;
        const target = (if (r.resolve(top, call.ast.params[0])) |d| r.final(d) else |e| e) catch |e| {
            std.debug.print("gen_api finds no declaration that the entry {s} of c.zig names\n", .{name});
            return e;
        };
        const c_name, const members = try cNamesOf(r.arena, name);
        try entries.put(r.arena, name, .{ .decl = target, .members = members });
        if (c_name) |n| try claimTarget(r.arena, &names, try r.target(target), n);
        const scope = try r.members(target) orelse continue;
        for (members) |m| {
            const member = Resolver.child(scope, m[0], true) orelse {
                std.debug.print("{s} declares no member {s}\n", .{ name, m[0] });
                return error.UnknownDeclaration;
            };
            try claimTarget(r.arena, &names, try r.target(member), m[1]);
        }
    }
    inline for (@typeInfo(@TypeOf(c.exposed)).@"struct".field_names) |f| if (@field(c.exposed, f)) |p| {
        const found = r.named(top, try std.mem.concat(r.arena, u8, &.{ "lw.", p })) orelse return error.UnknownDeclaration;
        try claimTarget(r.arena, &names, found, f);
    };
    var taken: std.StringHashMapUnmanaged(void) = .empty;
    var it = names.valueIterator();
    while (it.next()) |n| if ((try taken.getOrPut(r.arena, n.*)).found_existing) {
        std.debug.print("two Zig declarations take the C name {s}\n", .{n.*});
        return error.CNameClash;
    };
    return names;
}

/// DRAFT: The doc comments of `c.zig` at `path` and of the declarations its entries name, in the
/// header's terms.
pub fn read(io: std.Io, arena: std.mem.Allocator, path: []const u8) !gen.Docs {
    var r: Resolver = .{ .io = io, .arena = arena };
    const file = try r.load(path);
    const tree = &file.tree;
    const top = Resolver.root(file);
    var module_end: Ast.TokenIndex = 0;
    while (tree.tokenTag(module_end) == .container_doc_comment) module_end += 1;
    var d: gen.Docs = .{ .module = try joined(arena, tree, 0, module_end) };
    var entries: std.StringHashMapUnmanaged(Entry) = .empty;
    const names = try readNames(&r, top, &entries);
    var failed = false;
    const t: Translator = .{ .r = &r, .names = &names, .failed = &failed };
    try t.check(top, d.module);
    for (tree.rootDecls()) |node| {
        if (tree.fullVarDecl(node)) |v| {
            if (v.visib_token == null) continue;
            const name = tree.tokenSlice(v.ast.mut_token + 1);
            const own = try commentBefore(arena, tree, v.firstToken());
            try t.check(top, own);
            const entry = entries.get(name) orelse {
                try d.map.put(arena, name, own);
                continue;
            };
            const inner = try r.members(entry.decl);
            try d.map.put(arena, name, if (own.len != 0) own else try t.translate(inner orelse entry.decl.scope, try r.doc(entry.decl)));
            const scope = inner orelse continue;
            for (entry.members) |m| {
                const member = Resolver.child(scope, m[0], true).?;
                try d.map.put(arena, try arena.print("{s}.{s}", .{ name, m[0] }), try t.translate(scope, try r.doc(member)));
            }
            continue;
        }
        var buf: [1]Ast.Node.Index = undefined;
        const proto = tree.fullFnProto(&buf, node) orelse continue;
        const name = tree.tokenSlice(proto.name_token orelse continue);
        if (!std.mem.startsWith(u8, name, "lw_")) continue;
        const own = try commentBefore(arena, tree, tree.firstToken(node));
        try t.check(top, own);
        try d.map.put(arena, name, own);
        var params: std.ArrayList([]const u8) = .empty;
        var it = proto.iterate(tree);
        while (it.next()) |param| try params.append(arena, tree.tokenSlice(param.name_token orelse return error.NoParameterNames));
        try d.params.put(arena, name, params.items);
    }
    inline for (gen.catalog_enums) |T| {
        const scope = (try r.members(r.declOf(top, "lw." ++ @typeName(T)).?)).?;
        inline for (@typeInfo(T).@"enum".field_names) |f| try d.map.put(arena, comptime gen.nameOf(T).? ++ "." ++ f, try t.translate(scope, try r.doc(Resolver.child(scope, f, true).?)));
    }
    if (failed) return error.DocNamesZig;
    return d;
}
