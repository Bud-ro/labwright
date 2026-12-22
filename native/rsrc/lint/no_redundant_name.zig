//! DRAFT: The zlinter rule `no_redundant_name`: a name does not repeat the namespace it lives in.
//! A namespace is a file, named by its base name and by each `pub const` that binds it with
//! `@import`, or a container a constant declares. A declaration of a namespace whose words, split
//! at underscores and capitals and compared without case or a plural ending, start or end with all
//! the words of the namespace's name is flagged (`heap.HeapKind`, `Doc.docBytes`); so is a
//! container, or a public `@import`, that has the name of its namespace (`json.json`, `doc.Doc`),
//! except a type that a plural namespace declares as its own singular subject (`links.Link`,
//! `heaps.Heap`). The rest of the name has to be a word that is no keyword or primitive type name;
//! `extern` and `export` declarations keep their C names.

pub const Config = struct {
    severity: zlinter.rules.LintProblemSeverity = .@"error",
    public_only: bool = false,
};

pub fn buildRule(_: zlinter.rules.RuleOptions) zlinter.rules.LintRule {
    return .{ .rule_id = "no_redundant_name", .run = &run };
}

const Context = struct {
    rule: zlinter.rules.LintRule,
    config: Config,
    tree: Ast,
    arena: std.mem.Allocator,
    problems: *std.ArrayList(zlinter.results.LintProblem),
};

fn run(
    rule: zlinter.rules.LintRule,
    session: *zlinter.session.LintSession,
    doc: *const zlinter.session.LintDocument,
    options: zlinter.rules.RunOptions,
) zlinter.rules.RunError!?zlinter.results.LintResult {
    const config = options.getConfig(Config);
    if (config.severity == .off) return null;
    const arena = session.runtime.sessionArena();
    const tree = doc.tree(session);
    const path = doc.fileAbsPath(session);
    var problems: std.ArrayList(zlinter.results.LintProblem) = .empty;
    const c: Context = .{ .rule = rule, .config = config, .tree = tree, .arena = arena, .problems = &problems };
    var names: std.ArrayList([]const u8) = .empty;
    const base = std.Io.Dir.path.basename(path);
    try names.append(arena, base[0 .. base.len - std.Io.Dir.path.extension(base).len]);
    var bindings: std.ArrayList(Binding) = .empty;
    try projectBindings(session, arena, &bindings);
    for (bindings.items) |b| {
        if (!std.mem.eql(u8, b.target, path)) continue;
        const name = session.file_store.fileTree(b.file).tokenSlice(b.name);
        if (!contains(names.items, name)) try names.append(arena, name);
    }
    try check(c, names.items, tree.rootDecls());
    return if (problems.items.len > 0) try zlinter.results.LintResult.init(doc.file_id, problems.items) else null;
}

fn contains(names: []const []const u8, name: []const u8) bool {
    for (names) |n| {
        if (std.mem.eql(u8, n, name)) return true;
    }
    return false;
}

fn check(c: Context, outer: []const []const u8, members: []const Ast.Node.Index) !void {
    const tree = c.tree;
    for (members) |member| {
        var proto_buffer: [1]Ast.Node.Index = undefined;
        var container_buffer: [2]Ast.Node.Index = undefined;
        const name_token, const public, const inner: ?Ast.full.ContainerDecl, const namespace = if (tree.fullVarDecl(member)) |v| blk: {
            if (v.extern_export_token != null) continue;
            const init = v.ast.init_node.unwrap();
            const container = if (init) |i| tree.fullContainerDecl(&container_buffer, i) else null;
            const import = if (init) |i| zlinter.ast.isBuiltinCallNamed(tree, i, "@import") else false;
            const public = zlinter.ast.varDeclVisibility(tree, v) == .public;
            break :blk .{ v.ast.mut_token + 1, public, container, container != null or (import and public) };
        } else if (tree.nodeTag(member) == .fn_decl) blk: {
            const proto = tree.fullFnProto(&proto_buffer, member).?;
            if (proto.extern_export_inline_token) |t| if (tree.tokenTag(t) != .keyword_inline) continue;
            break :blk .{ proto.name_token orelse continue, zlinter.ast.fnProtoVisibility(tree, proto) == .public, null, false };
        } else continue;
        const name = tree.tokenSlice(name_token);
        if (public or !c.config.public_only) {
            for (outer) |namespace_name| {
                const remainder = try repeated(c.arena, namespace_name, name) orelse continue;
                const message = if (remainder.len == 0)
                    try c.arena.print("{s} `{s}` has the name of the namespace `{s}` it is in", .{ visibility(public), name, namespace_name })
                else
                    try c.arena.print("{s} `{s}` repeats its namespace `{s}`; `{s}.{s}` says the same", .{ visibility(public), name, namespace_name, namespace_name, remainder });
                if (remainder.len == 0 and (!namespace or holdsItsSubject(namespace_name, name))) continue;
                try c.problems.append(c.arena, .{
                    .rule_id = c.rule.rule_id,
                    .severity = c.config.severity,
                    .start = .startOfToken(tree, name_token),
                    .end = .endOfToken(tree, name_token),
                    .message = message,
                });
                break;
            }
        }
        if (inner) |container| try check(c, &.{name}, container.ast.members);
    }
}

/// DRAFT: Whether `name` is a type named as the singular of `namespace`, a plural: the one exception, so
/// that a namespace of a kind of thing declares that thing (`links.Link`, `heaps.Heap`).
fn holdsItsSubject(namespace: []const u8, name: []const u8) bool {
    return name.len != 0 and std.ascii.isUpper(name[0]) and namespace.len == name.len + 1 and namespace[name.len] == 's' and std.ascii.eqlIgnoreCase(namespace[0..name.len], name);
}

fn visibility(public: bool) []const u8 {
    return if (public) "Public" else "Private";
}

/// DRAFT: The rest of `name` when its words start or end with all the words of `namespace`: empty
/// when the words are the same, null when they do not repeat or the rest needs the namespace.
fn repeated(arena: std.mem.Allocator, namespace: []const u8, name: []const u8) !?[]const u8 {
    const ns = try words(arena, namespace);
    const all = try words(arena, name);
    if (ns.len == 0 or all.len < ns.len) return null;
    const rest = if (same(ns, all[0..ns.len]))
        all[ns.len..]
    else if (same(ns, all[all.len - ns.len ..]))
        all[0 .. all.len - ns.len]
    else
        return null;
    if (rest.len == 0) return "";
    if (rest.len == 1 and needsPrefix(rest[0])) return null;
    return try std.mem.join(arena, "_", rest);
}

fn same(a: []const []const u8, b: []const []const u8) bool {
    for (a, b) |x, y| {
        if (!std.mem.eql(u8, singular(x), singular(y))) return false;
    }
    return true;
}

fn singular(word: []const u8) []const u8 {
    if (word.len > 3 and std.mem.endsWith(u8, word, "s") and !std.mem.endsWith(u8, word, "ss")) return word[0 .. word.len - 1];
    return word;
}

fn words(arena: std.mem.Allocator, name: []const u8) ![]const []const u8 {
    const text = if (std.mem.startsWith(u8, name, "@\"")) name[2 .. name.len - 1] else name;
    var out: std.ArrayList([]const u8) = .empty;
    var start: usize = 0;
    for (text, 0..) |ch, i| {
        const boundary = ch == '_' or (i > start and std.ascii.isUpper(ch) and (!std.ascii.isUpper(text[i - 1]) or (i + 1 < text.len and std.ascii.isLower(text[i + 1]))));
        if (!boundary) continue;
        if (i > start) try out.append(arena, try std.ascii.allocLowerString(arena, text[start..i]));
        start = if (ch == '_') i + 1 else i;
    }
    if (text.len > start) try out.append(arena, try std.ascii.allocLowerString(arena, text[start..]));
    return out.items;
}

fn needsPrefix(word: []const u8) bool {
    if (std.zig.Token.getKeyword(word) != null or std.zig.primitives.isPrimitive(word)) return true;
    for (word, 0..) |ch, i| {
        if (!std.ascii.isDigit(ch)) break;
        if (i == word.len - 1) return true;
    }
    return false;
}

/// DRAFT: A `pub const` that binds a file of the project with `@import`.
const Binding = struct {
    file: FileId,
    name: Ast.TokenIndex,
    target: []const u8,
};

/// DRAFT: Whether `path` lies in the project: under the working directory, outside the Zig library
/// and the fetched packages. Every path is in the project when the working directory is relative.
fn inProject(session: *const zlinter.session.LintSession, path: []const u8) bool {
    const lib = session.runtime.zig_lib_directory;
    if (std.Io.Dir.path.isAbsolute(lib) and std.mem.startsWith(u8, path, lib)) return false;
    const cwd = session.runtime.cwd;
    if (!std.Io.Dir.path.isAbsolute(cwd)) return true;
    if (!std.mem.startsWith(u8, path, cwd) or path.len <= cwd.len or path[cwd.len] != std.Io.Dir.path.sep) return false;
    return !std.mem.startsWith(u8, path[cwd.len + 1 ..], "zig-pkg");
}

/// DRAFT: The `pub const` declarations of `tree`, at any depth of containers declared by a constant.
fn publicConsts(arena: std.mem.Allocator, tree: Ast, out: *std.ArrayList(Ast.Node.Index)) !void {
    try membersOf(arena, tree, tree.rootDecls(), out);
}

fn membersOf(arena: std.mem.Allocator, tree: Ast, members: []const Ast.Node.Index, out: *std.ArrayList(Ast.Node.Index)) !void {
    for (members) |member| {
        const var_decl = tree.fullVarDecl(member) orelse continue;
        const init = var_decl.ast.init_node.unwrap() orelse continue;
        if (zlinter.ast.varDeclVisibility(tree, var_decl) == .public and tree.tokenTag(var_decl.ast.mut_token) == .keyword_const) try out.append(arena, member);
        var buffer: [2]Ast.Node.Index = undefined;
        if (tree.fullContainerDecl(&buffer, init)) |container| try membersOf(arena, tree, container.ast.members, out);
    }
}

/// DRAFT: The file a `@import` of a `.zig` path at `init` in the file at `path` binds, or null.
fn importedFile(arena: std.mem.Allocator, tree: Ast, path: []const u8, init: Ast.Node.Index) !?[]const u8 {
    if (!zlinter.ast.isBuiltinCallNamed(tree, init, "@import")) return null;
    var buffer: [2]Ast.Node.Index = undefined;
    const args = tree.builtinCallParams(&buffer, init) orelse return null;
    if (args.len != 1 or tree.nodeTag(args[0]) != .string_literal) return null;
    const literal = tree.tokenSlice(tree.nodeMainToken(args[0]));
    const imported = literal[1 .. literal.len - 1];
    if (!std.mem.endsWith(u8, imported, ".zig")) return null;
    return try std.Io.Dir.path.resolveAlloc(arena, &.{ std.Io.Dir.path.dirname(path) orelse ".", imported });
}

/// DRAFT: Every `pub const` of the project's files that binds a file of the project with `@import`.
fn projectBindings(session: *zlinter.session.LintSession, arena: std.mem.Allocator, out: *std.ArrayList(Binding)) !void {
    var exports: std.ArrayList(Ast.Node.Index) = .empty;
    for (0..session.file_store.files.len) |i| {
        const file = FileId.fromIndex(i);
        const path = session.file_store.fileAbsPath(file);
        if (!std.mem.endsWith(u8, path, ".zig") or !inProject(session, path)) continue;
        const tree = session.file_store.fileTree(file);
        exports.clearRetainingCapacity();
        try publicConsts(arena, tree, &exports);
        for (exports.items) |node| {
            const var_decl = tree.fullVarDecl(node).?;
            const target = try importedFile(arena, tree, path, var_decl.ast.init_node.unwrap().?) orelse continue;
            try out.append(arena, .{ .file = file, .name = var_decl.ast.mut_token + 1, .target = target });
        }
    }
}

test "a name does not repeat its namespace" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub const HeapKind = enum { a };
        \\pub const kind_of_heap = 1;
        \\pub const Heaps = struct {};
        \\pub const heap_type = u8;
        \\pub const heap_2 = 2;
        \\const heap_count = 3;
        \\pub const Heapless = 4;
        \\pub extern fn heap_alloc() void;
        \\pub const Doc = struct {
        \\    pub fn docBytes() void {}
        \\    pub fn bytes() void {}
        \\    pub const doc = struct {};
        \\    pub fn doc2() void {}
        \\};
        \\pub const json = struct {
        \\    pub const json = struct {
        \\        pub const value = 1;
        \\    };
        \\    pub const JsonValue = 2;
        \\};
    , .{ .filename = "heap.zig" }, Config{}, &.{
        .{ .rule_id = "no_redundant_name", .severity = .@"error", .slice = "HeapKind", .message = "Public `HeapKind` repeats its namespace `heap`; `heap.kind` says the same" },
        .{ .rule_id = "no_redundant_name", .severity = .@"error", .slice = "kind_of_heap", .message = "Public `kind_of_heap` repeats its namespace `heap`; `heap.kind_of` says the same" },
        .{ .rule_id = "no_redundant_name", .severity = .@"error", .slice = "Heaps", .message = "Public `Heaps` has the name of the namespace `heap` it is in" },
        .{ .rule_id = "no_redundant_name", .severity = .@"error", .slice = "heap_count", .message = "Private `heap_count` repeats its namespace `heap`; `heap.count` says the same" },
        .{ .rule_id = "no_redundant_name", .severity = .@"error", .slice = "docBytes", .message = "Public `docBytes` repeats its namespace `Doc`; `Doc.bytes` says the same" },
        .{ .rule_id = "no_redundant_name", .severity = .@"error", .slice = "doc", .message = "Public `doc` has the name of the namespace `Doc` it is in" },
        .{ .rule_id = "no_redundant_name", .severity = .@"error", .slice = "json", .message = "Public `json` has the name of the namespace `json` it is in" },
        .{ .rule_id = "no_redundant_name", .severity = .@"error", .slice = "JsonValue", .message = "Public `JsonValue` repeats its namespace `json`; `json.value` says the same" },
    });
}

test "a plural namespace holds its own singular subject, and nothing else" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub const Heap = struct {};
        \\pub const HeapKind = enum { a };
        \\pub const Heaps = struct {};
        \\pub const heap = struct {};
    , .{ .filename = "heaps.zig" }, Config{}, &.{
        .{ .rule_id = "no_redundant_name", .severity = .@"error", .slice = "HeapKind", .message = "Public `HeapKind` repeats its namespace `heaps`; `heaps.kind` says the same" },
        .{ .rule_id = "no_redundant_name", .severity = .@"error", .slice = "Heaps", .message = "Public `Heaps` has the name of the namespace `heaps` it is in" },
        .{ .rule_id = "no_redundant_name", .severity = .@"error", .slice = "heap", .message = "Public `heap` has the name of the namespace `heaps` it is in" },
    });
}

test "public_only leaves private names alone" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\const heap_count = 3;
    , .{ .filename = "heap.zig" }, Config{ .public_only = true }, &.{});
}

const Ast = std.zig.Ast;
const FileId = zlinter.session.FileStore.FileId;
const std = @import("std");
const zlinter = @import("zlinter");
