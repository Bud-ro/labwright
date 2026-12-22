//! DRAFT: Enforces that a name does not repeat the namespace it is in.
//!
//! A declaration is referred to through its namespace, so the namespace's name already says what
//! the declaration repeats; the Zig style guide calls this out under "Avoid Redundancy in Names".
//! A namespace is a file, named by its base name and by every public constant of the project that
//! binds it with `@import`, or a container that a constant declares. Words are split at underscores
//! and capitals and compared without case or a plural ending.
//!
//! **Good:**
//!
//! ```zig
//! // json.zig
//! pub const Value = union(enum) { ... };
//! pub fn parse() void { ... }
//! ```
//!
//! **Bad:**
//!
//! ```zig
//! // json.zig
//! pub const JsonValue = union(enum) { ... };
//! pub fn parseJson() void { ... }
//! pub const json = struct { ... };
//! ```
//!
//! A name is not flagged when what is left would need `@""` to be a name (`heap_2`, `heap_type`,
//! `HeapU8`), and a declaration with exactly its namespace's name is flagged only when it is
//! itself a namespace (a container or a public `@import`), so `parse.zig` may declare `parse`.

/// DRAFT: Config for no_redundant_name rule.
pub const Config = struct {
    /// DRAFT: The severity of a name whose words start or end with the words of its namespace's name,
    /// such as `json.JsonValue` (off, warning, error).
    repeated_namespace: zlinter.rules.LintProblemSeverity = .warning,
    /// DRAFT: The severity of a container, or a public `@import`, that has the name of the namespace
    /// it is in, such as `json.json` or `heap.Heap` (off, warning, error).
    same_name: zlinter.rules.LintProblemSeverity = .warning,
    /// DRAFT: Exclude private declarations, which nothing refers to through their namespace.
    exclude_private: bool = true,
    /// DRAFT: Exclude `extern` declarations, which keep the names of the code they come from.
    exclude_extern: bool = true,
    /// DRAFT: Exclude `export` declarations, whose names live in the one global namespace of the
    /// code that links against them.
    exclude_export: bool = true,
    /// DRAFT: Exclude a type that a plural namespace declares as its singular subject, such as
    /// `links.Link`.
    exclude_singular_subject: bool = true,
    /// DRAFT: File base names that do not name a namespace: entry points and build scripts, which
    /// nothing imports under that name. A public `@import` of such a file still names it.
    exclude_file_names: []const []const u8 = &.{ "build", "lib", "main", "mod", "root" },
    /// DRAFT: Declaration names that are never flagged; by default the names `std.fmt` and `std.json`
    /// look up on a type.
    exclude_names: []const []const u8 = &.{ "format", "jsonParse", "jsonParseFromValue", "jsonStringify" },
};

/// DRAFT: Builds and returns the no_redundant_name rule.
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
    if (config.repeated_namespace == .off and config.same_name == .off) return null;
    const tree = doc.tree(session);
    var problems: std.ArrayList(zlinter.results.LintProblem) = .empty;
    const c: Context = .{ .rule = rule, .config = config, .tree = tree, .arena = session.runtime.sessionArena(), .scratch = session.runtime.ruleArena(), .problems = &problems };
    try check(c, try fileNames(session, doc, config, c.scratch), tree.rootDecls());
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
        const decl = declaration(tree, member, c.config) orelse continue;
        if (!decl.public and c.config.exclude_private) continue;
        const name = tree.tokenSlice(decl.name);
        if (contains(c.config.exclude_names, name)) continue;
        for (namespaces) |namespace| {
            const rest = try repeated(c.scratch, namespace, name) orelse continue;
            const severity, const message = if (rest.len > 0)
                .{ c.config.repeated_namespace, try c.arena.print("`{s}` repeats its namespace `{s}`; prefer `{s}.{s}`", .{ name, namespace, namespace, rest }) }
            else if (decl.namespace and !(c.config.exclude_singular_subject and singularSubject(namespace, name)))
                .{ c.config.same_name, try c.arena.print("`{s}` has the name of its namespace `{s}`", .{ name, namespace }) }
            else
                continue;
            if (severity == .off) continue;
            try c.problems.append(c.arena, .{
                .rule_id = c.rule.rule_id,
                .severity = severity,
                .start = .startOfToken(tree, decl.name),
                .end = .endOfToken(tree, decl.name),
                .message = message,
            });
            break;
        }
    }
}

fn declaration(tree: Ast, member: Ast.Node.Index, config: Config) ?Declaration {
    if (tree.fullVarDecl(member)) |var_decl| {
        if (var_decl.extern_export_token) |token| if (excluded(tree, token, config)) return null;
        const public = zlinter.ast.varDeclVisibility(tree, var_decl) == .public;
        const init = var_decl.ast.init_node.unwrap() orelse return .{ .name = var_decl.ast.mut_token + 1, .public = public, .namespace = false };
        var buffer: [2]Ast.Node.Index = undefined;
        const namespace = tree.fullContainerDecl(&buffer, init) != null or (public and zlinter.ast.isBuiltinCallNamed(tree, init, "@import"));
        return .{ .name = var_decl.ast.mut_token + 1, .public = public, .namespace = namespace };
    }
    var buffer: [1]Ast.Node.Index = undefined;
    const proto = tree.fullFnProto(&buffer, member) orelse return null;
    if (proto.extern_export_inline_token) |token| if (excluded(tree, token, config)) return null;
    return .{ .name = proto.name_token orelse return null, .public = zlinter.ast.fnProtoVisibility(tree, proto) == .public, .namespace = false };
}

fn excluded(tree: Ast, token: Ast.TokenIndex, config: Config) bool {
    const tag = tree.tokenTag(token);
    return (tag == .keyword_extern and config.exclude_extern) or (tag == .keyword_export and config.exclude_export);
}

/// DRAFT: Whether `name` is a type named as the singular of `namespace`, a plural (`links.Link`).
fn singularSubject(namespace: []const u8, name: []const u8) bool {
    return name.len != 0 and std.ascii.isUpper(name[0]) and namespace.len == name.len + 1 and std.ascii.toLower(namespace[name.len]) == 's' and std.ascii.eqlIgnoreCase(namespace[0..name.len], name);
}

/// DRAFT: The rest of `name`, in the case style of `name`, when its words start or end with all the
/// words of `namespace`: empty when the words are the same, null when they do not repeat or the
/// rest is no name without `@""`.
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

/// DRAFT: The words of `name`, split at underscores, at a capital after a lowercase letter or digit,
/// and before the last capital of a run of capitals followed by a lowercase letter.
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

/// DRAFT: The names of the file of `doc`: its base name, unless excluded, and the name of every
/// public constant of the project that binds it with `@import`.
fn fileNames(session: *zlinter.session.LintSession, doc: *const zlinter.session.LintDocument, config: Config, scratch: std.mem.Allocator) ![]const []const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    const path = doc.fileAbsPath(session);
    const base = std.Io.Dir.path.basename(path);
    const stem = base[0 .. base.len - std.Io.Dir.path.extension(base).len];
    if (!contains(config.exclude_file_names, stem)) try names.append(scratch, stem);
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

/// DRAFT: The path of a `.zig` file that `node`, an `@import`, names.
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

/// DRAFT: Whether `file` is `linted`, or lies under the working directory where zlinter would lint it
/// and outside the Zig library. Every file is when the working directory is relative.
fn inProject(session: *const zlinter.session.LintSession, file: FileId, linted: FileId) bool {
    if (file == linted) return true;
    const path = session.file_store.fileAbsPath(file);
    if (under(path, session.runtime.zig_lib_directory) != null) return false;
    const cwd = session.runtime.cwd;
    if (!std.Io.Dir.path.isAbsolute(cwd)) return true;
    const rest = under(path, cwd) orelse return false;
    return zlinter.files.isLintableFilePath(rest) catch false;
}

/// DRAFT: The rest of `path` below the absolute directory `dir`, or null when it is not below it.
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
    , .{ .filename = "heap.zig", .allow_parse_errors = true }, Config{ .repeated_namespace = .@"error", .same_name = .@"error", .exclude_private = false }, &.{});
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
        \\    pub fn jsonParse() void {}
        \\};
        \\pub fn List(T: type) type {
        \\    return struct {
        \\        const Self = @This();
        \\        items: []T,
        \\    };
        \\}
    ;
    inline for (&.{ .warning, .@"error" }) |severity| {
        try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "heap.zig" }, Config{ .repeated_namespace = severity, .same_name = severity }, &.{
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
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "heap.zig" }, Config{ .repeated_namespace = .off }, &.{
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "Heaps", .message = "`Heaps` has the name of its namespace `heap`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "doc", .message = "`doc` has the name of its namespace `Doc`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "json", .message = "`json` has the name of its namespace `json`" },
    });
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "heap.zig" }, Config{ .repeated_namespace = .off, .same_name = .off }, &.{});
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

test "no_redundant_name exclude_extern and exclude_export" {
    const source =
        \\pub extern fn heap_alloc() void;
        \\pub extern var heap_used: usize;
        \\export fn heap_free() void {}
    ;
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "heap.zig" }, Config{}, &.{});
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "heap.zig" }, Config{ .exclude_extern = false, .exclude_export = false, .exclude_private = false }, &.{
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "heap_alloc", .message = "`heap_alloc` repeats its namespace `heap`; prefer `heap.alloc`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "heap_used", .message = "`heap_used` repeats its namespace `heap`; prefer `heap.used`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "heap_free", .message = "`heap_free` repeats its namespace `heap`; prefer `heap.free`" },
    });
}

test "no_redundant_name exclude_singular_subject" {
    const source =
        \\pub const Heap = struct {};
        \\pub const HeapKind = enum { a };
        \\pub const Heaps = struct {};
        \\pub const heap = struct {};
    ;
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "heaps.zig" }, Config{}, &.{
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "HeapKind", .message = "`HeapKind` repeats its namespace `heaps`; prefer `heaps.Kind`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "Heaps", .message = "`Heaps` has the name of its namespace `heaps`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "heap", .message = "`heap` has the name of its namespace `heaps`" },
    });
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "heaps.zig" }, Config{ .exclude_singular_subject = false, .repeated_namespace = .off }, &.{
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "Heap", .message = "`Heap` has the name of its namespace `heaps`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "Heaps", .message = "`Heaps` has the name of its namespace `heaps`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "heap", .message = "`heap` has the name of its namespace `heaps`" },
    });
}

test "no_redundant_name exclude_file_names and exclude_names" {
    const source =
        \\pub fn rootNode() void {}
        \\pub fn format() void {}
        \\pub const Inner = struct {
        \\    pub fn innerFormat() void {}
        \\};
    ;
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "root.zig" }, Config{ .exclude_names = &.{"innerFormat"} }, &.{});
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "root.zig" }, Config{ .exclude_file_names = &.{} }, &.{
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "rootNode", .message = "`rootNode` repeats its namespace `root`; prefer `root.node`" },
        .{ .rule_id = "no_redundant_name", .severity = .warning, .slice = "innerFormat", .message = "`innerFormat` repeats its namespace `Inner`; prefer `Inner.format`" },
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

const Ast = std.zig.Ast;
const FileId = zlinter.session.FileStore.FileId;
const std = @import("std");
const zlinter = @import("zlinter");
