//! KEEP: `no_redundant_name`: Enforces that a name does not repeat the namespace it is in.
//! https://ziglang.org/documentation/master/#Avoid-Redundancy-in-Names
//!
//! There are some exceptions when redundancy is allowed:
//! - Names aren't not flagged if it would need `@""` (`heap_2`, `heap_type`, `HeapU8`)
//! - Declarations that have the same name as their file (ex: `parse.zig` may declare `parse`)
//! - Plural namespace with singular decls (`links.Link`)

const std = @import("std");

const zlinter = @import("zlinter");
const Ast = std.zig.Ast;
const FileId = zlinter.session.FileStore.FileId;

pub const Config = struct {
    severity: zlinter.rules.LintProblemSeverity = .warning,
    /// KEEP: Exclude private declarations, which nothing refers to through their namespace.
    exclude_private: bool = true,
};

pub fn buildRule(_: zlinter.rules.RuleOptions) zlinter.rules.LintRule {
    return .{ .rule_id = @tagName(.no_redundant_name), .run = &run };
}

const Context = struct {
    rule: zlinter.rules.LintRule,
    config: Config,
    tree: Ast,
    arena: std.mem.Allocator,
    scratch: std.mem.Allocator,
    problems: *std.ArrayList(zlinter.results.LintProblem),
};

const Declaration = struct {
    name: Ast.TokenIndex,
    public: bool,
    namespace: bool,
};

fn run(
    rule: zlinter.rules.LintRule,
    session: *zlinter.session.LintSession,
    doc: *const zlinter.session.LintDocument,
    options: zlinter.rules.RunOptions,
) zlinter.rules.RunError!?zlinter.results.LintResult {
    const config = options.getConfig(Config);
    if (config.severity == .off) return null;
    const tree = doc.tree(session);
    var problems: std.ArrayList(zlinter.results.LintProblem) = .empty;
    const c: Context = .{ .rule = rule, .config = config, .tree = tree, .arena = session.runtime.sessionArena(), .scratch = session.runtime.ruleArena(), .problems = &problems };
    try check(c, try fileNames(session, doc, c.scratch), tree.rootDecls());
    var index: u32 = @backingInt(Ast.Node.Index.root);
    while (index < tree.nodes.len) : (index += 1) {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        const var_decl = tree.fullVarDecl(node) orelse continue;
        var buffer: [2]Ast.Node.Index = undefined;
        const container = tree.fullContainerDecl(&buffer, var_decl.ast.init_node.unwrap() orelse continue) orelse continue;
        try check(c, &.{tree.tokenSlice(var_decl.ast.mut_token + 1)}, container.ast.members);
    }
    return if (problems.items.len > 0) try zlinter.results.LintResult.init(doc.file_id, problems.items) else null;
}

fn check(c: Context, namespaces: []const []const u8, members: []const Ast.Node.Index) !void {
    const tree = c.tree;
    for (members) |member| {
        const decl = declaration(tree, member) orelse continue;
        if (!decl.public and c.config.exclude_private) continue;
        const name = tree.tokenSlice(decl.name);
        for (namespaces) |namespace| {
            const rest = try repeated(c.scratch, namespace, name) orelse continue;
            const message = if (rest.len > 0)
                try c.arena.print("`{s}` repeats its namespace `{s}`; prefer `{s}.{s}`", .{ name, namespace, namespace, rest })
            else if (decl.namespace and !singularSubject(namespace, name))
                try c.arena.print("`{s}` has the name of its namespace `{s}`", .{ name, namespace })
            else
                continue;
            try c.problems.append(c.arena, .{
                .rule_id = c.rule.rule_id,
                .severity = c.config.severity,
                .start = .startOfToken(tree, decl.name),
                .end = .endOfToken(tree, decl.name),
                .message = message,
            });
            break;
        }
    }
}

fn declaration(tree: Ast, member: Ast.Node.Index) ?Declaration {
    if (tree.fullVarDecl(member)) |var_decl| {
        if (var_decl.extern_export_token) |token| if (linked(tree, token)) return null;
        const public = zlinter.ast.varDeclVisibility(tree, var_decl) == .public;
        const init = var_decl.ast.init_node.unwrap() orelse return .{ .name = var_decl.ast.mut_token + 1, .public = public, .namespace = false };
        var buffer: [2]Ast.Node.Index = undefined;
        const namespace = tree.fullContainerDecl(&buffer, init) != null or (public and zlinter.ast.isBuiltinCallNamed(tree, init, "@import"));
        return .{ .name = var_decl.ast.mut_token + 1, .public = public, .namespace = namespace };
    }
    var buffer: [1]Ast.Node.Index = undefined;
    const proto = tree.fullFnProto(&buffer, member) orelse return null;
    if (proto.extern_export_inline_token) |token| if (linked(tree, token)) return null;
    return .{ .name = proto.name_token orelse return null, .public = zlinter.ast.fnProtoVisibility(tree, proto) == .public, .namespace = false };
}

fn linked(tree: Ast, token: Ast.TokenIndex) bool {
    const tag = tree.tokenTag(token);
    return tag == .keyword_extern or tag == .keyword_export;
}

fn singularSubject(namespace: []const u8, name: []const u8) bool {
    return name.len != 0 and std.ascii.isUpper(name[0]) and namespace.len == name.len + 1 and std.ascii.toLower(namespace[name.len]) == 's' and std.ascii.eqlIgnoreCase(namespace[0..name.len], name);
}

fn repeated(scratch: std.mem.Allocator, namespace: []const u8, name: []const u8) !?[]const u8 {
    const ns = try words(scratch, namespace);
    const all = try words(scratch, name);
    if (ns.len == 0 or all.len < ns.len) return null;
    const rest = if (same(ns, all[0..ns.len]))
        all[ns.len..]
    else if (same(ns, all[all.len - ns.len ..]))
        all[0 .. all.len - ns.len]
    else
        return null;
    if (rest.len == 0) return "";
    const text = try std.mem.join(scratch, if (std.mem.findScalar(u8, name, '_') != null) "_" else "", rest);
    if (std.ascii.isLower(name[0])) {
        const first = if (allUpper(rest[0])) rest[0].len else 1;
        for (text[0..first]) |*ch| ch.* = std.ascii.toLower(ch.*);
    } else if (std.ascii.isUpper(name[0])) {
        text[0] = std.ascii.toUpper(text[0]);
    }
    if (!std.zig.isValidId(text) or std.zig.primitives.isPrimitive(text)) return null;
    return text;
}

fn allUpper(word: []const u8) bool {
    for (word) |ch| {
        if (std.ascii.isLower(ch)) return false;
    }
    return true;
}

fn same(a: []const []const u8, b: []const []const u8) bool {
    for (a, b) |x, y| {
        if (!std.ascii.eqlIgnoreCase(singular(x), singular(y))) return false;
    }
    return true;
}

fn singular(word: []const u8) []const u8 {
    if (word.len > 3 and std.ascii.toLower(word[word.len - 1]) == 's' and std.ascii.toLower(word[word.len - 2]) != 's') return word[0 .. word.len - 1];
    return word;
}

fn words(scratch: std.mem.Allocator, name: []const u8) ![]const []const u8 {
    const text = if (name.len >= 3 and std.mem.startsWith(u8, name, "@\"")) name[2 .. name.len - 1] else name;
    var out: std.ArrayList([]const u8) = .empty;
    var start: usize = 0;
    for (text, 0..) |ch, i| {
        const boundary = ch == '_' or (i > start and std.ascii.isUpper(ch) and (!std.ascii.isUpper(text[i - 1]) or (i + 1 < text.len and std.ascii.isLower(text[i + 1]))));
        if (!boundary) continue;
        if (i > start) try out.append(scratch, text[start..i]);
        start = if (ch == '_') i + 1 else i;
    }
    if (text.len > start) try out.append(scratch, text[start..]);
    return out.items;
}

fn fileNames(session: *zlinter.session.LintSession, doc: *const zlinter.session.LintDocument, scratch: std.mem.Allocator) ![]const []const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    const path = doc.fileAbsPath(session);
    const base = std.Io.Dir.path.basename(path);
    const stem = base[0 .. base.len - std.Io.Dir.path.extension(base).len];
    try names.append(scratch, stem);
    for (0..session.file_store.files.len) |i| {
        const file = FileId.fromIndex(i);
        if (session.file_store.fileKind(file) != .zig or !inProject(session, file, doc.file_id)) continue;
        const tree = session.file_store.fileTree(file);
        const dir = std.Io.Dir.path.dirname(session.file_store.fileAbsPath(file)) orelse ".";
        var index: u32 = @backingInt(Ast.Node.Index.root);
        while (index < tree.nodes.len) : (index += 1) {
            const var_decl = tree.fullVarDecl(@fromBackingInt(@intCast(index))) orelse continue;
            if (zlinter.ast.varDeclVisibility(tree, var_decl) != .public) continue;
            const imported = importPath(tree, var_decl.ast.init_node.unwrap() orelse continue) orelse continue;
            if (!std.mem.eql(u8, std.Io.Dir.path.basename(imported), base)) continue;
            if (!std.mem.eql(u8, try std.Io.Dir.path.resolveAlloc(scratch, &.{ dir, imported }), path)) continue;
            const name = tree.tokenSlice(var_decl.ast.mut_token + 1);
            if (!contains(names.items, name)) try names.append(scratch, name);
        }
    }
    return names.items;
}

fn importPath(tree: Ast, node: Ast.Node.Index) ?[]const u8 {
    if (!zlinter.ast.isBuiltinCallNamed(tree, node, "@import")) return null;
    var buffer: [2]Ast.Node.Index = undefined;
    const args = tree.builtinCallParams(&buffer, node) orelse return null;
    if (args.len != 1 or tree.nodeTag(args[0]) != .string_literal) return null;
    const literal = tree.tokenSlice(tree.nodeMainToken(args[0]));
    if (literal.len < 2) return null;
    const imported = literal[1 .. literal.len - 1];
    return if (std.mem.endsWith(u8, imported, ".zig")) imported else null;
}

fn inProject(session: *const zlinter.session.LintSession, file: FileId, linted: FileId) bool {
    if (file == linted) return true;
    const path = session.file_store.fileAbsPath(file);
    if (under(path, session.runtime.zig_lib_directory) != null) return false;
    const cwd = session.runtime.cwd;
    if (!std.Io.Dir.path.isAbsolute(cwd)) return true;
    const rest = under(path, cwd) orelse return false;
    return zlinter.files.isLintableFilePath(rest) catch false;
}

fn under(path: []const u8, dir: []const u8) ?[]const u8 {
    const trimmed = std.mem.trimEnd(u8, dir, std.Io.Dir.path.sep_str);
    if (!std.Io.Dir.path.isAbsolute(dir) or !std.mem.startsWith(u8, path, trimmed)) return null;
    if (path.len <= trimmed.len + 1 or !std.Io.Dir.path.isSep(path[trimmed.len])) return null;
    return path[trimmed.len + 1 ..];
}

fn contains(names: []const []const u8, name: []const u8) bool {
    for (names) |n| {
        if (std.mem.eql(u8, n, name)) return true;
    }
    return false;
}

test {
    std.testing.refAllDecls(@This());
}

test "no_redundant_name invalid syntax should not crash" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub const HeapKind = enum {
        \\pub fn heapNew(
        \\pub const @"" = 1;
        \\pub const heap = @import(
    , .{ .filename = "heap.zig", .allow_parse_errors = true }, Config{ .exclude_private = false }, &.{});
}

test "no_redundant_name" {
    const source =
        \\pub const HeapKind = enum { a };
        \\pub const kind_of_heap = 1;
        \\pub const Heaps = struct {};
        \\pub const heap_type = u8;
        \\pub const HeapType = u8;
        \\pub const heap_2 = 2;
        \\pub const heap_2d = 2;
        \\const heap_count = 3;
        \\pub const Heapless = 4;
        \\pub const heap = 5;
        \\pub fn parseHEAP() void {}
        \\pub const HEAP_SIZE = 6;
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
        \\pub fn List(T: type) type {
        \\    return struct {
        \\        const Self = @This();
        \\        items: []T,
        \\    };
        \\}
    ;
    inline for (&.{ .warning, .@"error" }) |severity| {
        try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "heap.zig" }, Config{ .severity = severity }, &.{
            .{ .rule_id = "no_redundant_name", .severity = severity, .slice = "HeapKind", .message = "`HeapKind` repeats its namespace `heap`; prefer `heap.Kind`" },
            .{ .rule_id = "no_redundant_name", .severity = severity, .slice = "kind_of_heap", .message = "`kind_of_heap` repeats its namespace `heap`; prefer `heap.kind_of`" },
            .{ .rule_id = "no_redundant_name", .severity = severity, .slice = "Heaps", .message = "`Heaps` has the name of its namespace `heap`" },
            .{ .rule_id = "no_redundant_name", .severity = severity, .slice = "HeapType", .message = "`HeapType` repeats its namespace `heap`; prefer `heap.Type`" },
            .{ .rule_id = "no_redundant_name", .severity = severity, .slice = "parseHEAP", .message = "`parseHEAP` repeats its namespace `heap`; prefer `heap.parse`" },
            .{ .rule_id = "no_redundant_name", .severity = severity, .slice = "HEAP_SIZE", .message = "`HEAP_SIZE` repeats its namespace `heap`; prefer `heap.SIZE`" },
            .{ .rule_id = "no_redundant_name", .severity = severity, .slice = "docBytes", .message = "`docBytes` repeats its namespace `Doc`; prefer `Doc.bytes`" },
            .{ .rule_id = "no_redundant_name", .severity = severity, .slice = "doc", .message = "`doc` has the name of its namespace `Doc`" },
            .{ .rule_id = "no_redundant_name", .severity = severity, .slice = "json", .message = "`json` has the name of its namespace `json`" },
            .{ .rule_id = "no_redundant_name", .severity = severity, .slice = "JsonValue", .message = "`JsonValue` repeats its namespace `json`; prefer `json.Value`" },
        });
    }
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "heap.zig" }, Config{ .severity = .off }, &.{});
}

test "no_redundant_name exclude_private" {
    const source =
        \\const heap_count = 3;
        \\fn heapNew() void {}
    ;
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "heap.zig" }, Config{}, &.{});
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "heap.zig" }, Config{ .exclude_private = false }, &.{
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "heap_count", .message = "`heap_count` repeats its namespace `heap`; prefer `heap.count`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "heapNew", .message = "`heapNew` repeats its namespace `heap`; prefer `heap.new`" },
    });
}

test "no_redundant_name extern and export" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub extern fn heap_alloc() void;
        \\pub extern var heap_used: usize;
        \\export fn heap_free() void {}
    , .{ .filename = "heap.zig" }, Config{ .exclude_private = false }, &.{});
}

test "no_redundant_name singular subject" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub const Heap = struct {};
        \\pub const HeapKind = enum { a };
        \\pub const Heaps = struct {};
        \\pub const heap = struct {};
    , .{ .filename = "heaps.zig" }, Config{}, &.{
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "HeapKind", .message = "`HeapKind` repeats its namespace `heaps`; prefer `heaps.Kind`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "Heaps", .message = "`Heaps` has the name of its namespace `heaps`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "heap", .message = "`heap` has the name of its namespace `heaps`" },
    });
}

test "no_redundant_name names a file by its public imports" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub const store = @import("no_redundant_name_store.zig");
        \\pub fn storeGet() void {}
        \\pub fn redundantGet() void {}
    , .{ .filename = "no_redundant_name_store.zig" }, Config{}, &.{
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "store", .message = "`store` has the name of its namespace `store`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "storeGet", .message = "`storeGet` repeats its namespace `store`; prefer `store.get`" },
    });
}

test under {
    try std.testing.expectEqualStrings("a/b.zig", under("/p/a/b.zig", "/p/").?);
    try std.testing.expect(under("/pa/b.zig", "/p") == null);
}
