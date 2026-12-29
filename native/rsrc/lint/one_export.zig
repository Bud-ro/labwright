//! KEEP: `one_export`: A zlinter rule which ensures symbols are only exported a single time.
//! This ensures that every API from the library has a clear and obvious access point.

const std = @import("std");

const zlinter = @import("zlinter");
const Ast = std.zig.Ast;
const DeclId = zlinter.session.DeclStore.DeclId;
const FileId = zlinter.session.FileStore.FileId;

pub const Config = struct {
    severity: zlinter.rules.LintProblemSeverity = .warning,
    /// DRAFT: Allow a type a second public name, as the Zig standard library lifts the main type of
    /// a namespace beside it (`std.HashMap` is `std.hash_map.HashMap`). A type is a name that starts
    /// with a capital.
    allow_types: bool = true,
};

pub fn buildRule(_: zlinter.rules.RuleOptions) zlinter.rules.LintRule {
    return .{ .rule_id = @tagName(.one_export), .run = &run };
}

const PublicConst = struct {
    node: Ast.Node.Index,
    name: Ast.TokenIndex,
    init: Ast.Node.Index,
};

const Target = struct {
    decl: DeclId,
    name: []const u8,
};

const Named = union(enum) {
    none,
    public: Target,
    private: Target,
};

const Binding = struct {
    file: FileId,
    name: Ast.TokenIndex,
    path: []const u8,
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
    var consts: std.ArrayList(PublicConst) = .empty;
    try publicConsts(session.runtime.ruleArena(), tree, &consts);
    var problems: std.ArrayList(zlinter.results.LintProblem) = .empty;
    try secondNames(rule, config, session, doc, consts.items, &problems);
    try secondNamespaces(rule, config, session, doc, consts.items, &problems);
    return if (problems.items.len > 0) try zlinter.results.LintResult.init(doc.file_id, problems.items) else null;
}

fn secondNames(
    rule: zlinter.rules.LintRule,
    config: Config,
    session: *zlinter.session.LintSession,
    doc: *const zlinter.session.LintDocument,
    consts: []const PublicConst,
    problems: *std.ArrayList(zlinter.results.LintProblem),
) !void {
    const arena = session.runtime.sessionArena();
    const tree = doc.tree(session);
    var first_name: std.AutoHashMapUnmanaged(DeclId, Ast.TokenIndex) = .empty;
    for (consts) |c| {
        switch (tree.nodeTag(c.init)) {
            .identifier, .field_access => {},
            else => continue,
        }
        const name = tree.tokenSlice(c.name);
        if (deprecated(tree, c.node) or (config.allow_types and std.ascii.isUpper(name[0]))) continue;
        const note: zlinter.results.LintProblemNote, const target = switch (try follow(session, doc, c)) {
            .none => continue,
            .public => |target| .{ declNote(session, target.decl, try arena.print("`{s}` is public here", .{target.name})) orelse continue, target },
            .private => |target| blk: {
                const first = try first_name.getOrPut(session.runtime.ruleArena(), target.decl);
                if (!first.found_existing) {
                    first.value_ptr.* = c.name;
                    continue;
                }
                break :blk .{ tokenNote(session, doc.file_id, first.value_ptr.*, try arena.print("`{s}` names it first", .{tree.tokenSlice(first.value_ptr.*)})), target };
            },
        };
        try problems.append(arena, .{
            .rule_id = rule.rule_id,
            .severity = config.severity,
            .start = .startOfToken(tree, c.name),
            .end = .endOfNode(tree, c.init),
            .message = try arena.print("`{s}` is a second public name of `{s}`", .{ name, target.name }),
            .notes = try arena.dupe(zlinter.results.LintProblemNote, &.{note}),
        });
    }
}

fn secondNamespaces(
    rule: zlinter.rules.LintRule,
    config: Config,
    session: *zlinter.session.LintSession,
    doc: *const zlinter.session.LintDocument,
    consts: []const PublicConst,
    problems: *std.ArrayList(zlinter.results.LintProblem),
) !void {
    const arena = session.runtime.sessionArena();
    const scratch = session.runtime.ruleArena();
    const tree = doc.tree(session);
    var own: std.ArrayList(Binding) = .empty;
    try bindingsOf(scratch, tree, doc.file_id, doc.fileAbsPath(session), consts, &.{}, &own);
    if (own.items.len == 0) return;
    var basenames: std.ArrayList([]const u8) = .empty;
    for (own.items) |b| try basenames.append(scratch, std.Io.Dir.path.basename(b.path));
    var all: std.ArrayList(Binding) = .empty;
    var file_consts: std.ArrayList(PublicConst) = .empty;
    for (0..session.file_store.files.len) |i| {
        const file = FileId.fromIndex(i);
        if (file == doc.file_id) {
            try all.appendSlice(scratch, own.items);
            continue;
        }
        if (session.file_store.fileKind(file) != .zig or !inProject(session, file, doc.file_id)) continue;
        const file_tree = session.file_store.fileTree(file);
        file_consts.clearRetainingCapacity();
        try publicConsts(scratch, file_tree, &file_consts);
        try bindingsOf(scratch, file_tree, file, session.file_store.fileAbsPath(file), file_consts.items, basenames.items, &all);
    }
    for (own.items) |b| {
        var notes: std.ArrayList(zlinter.results.LintProblemNote) = .empty;
        for (all.items) |other| {
            if (!std.mem.eql(u8, other.path, b.path) or (other.file == b.file and other.name == b.name)) continue;
            const other_tree = session.file_store.fileTree(other.file);
            try notes.append(arena, tokenNote(session, other.file, other.name, try arena.print("`{s}` binds it too", .{other_tree.tokenSlice(other.name)})));
        }
        if (notes.items.len == 0) continue;
        try problems.append(arena, .{
            .rule_id = rule.rule_id,
            .severity = config.severity,
            .start = .startOfToken(tree, b.name),
            .end = .endOfToken(tree, b.name),
            .message = try arena.print("`{s}` binds `{s}`, which another public declaration binds as well", .{ tree.tokenSlice(b.name), std.Io.Dir.path.basename(b.path) }),
            .notes = notes.items,
        });
    }
}

fn publicConsts(scratch: std.mem.Allocator, tree: Ast, out: *std.ArrayList(PublicConst)) !void {
    var index: u32 = @backingInt(Ast.Node.Index.root);
    while (index < tree.nodes.len) : (index += 1) {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        const var_decl = tree.fullVarDecl(node) orelse continue;
        if (zlinter.ast.varDeclVisibility(tree, var_decl) != .public or tree.tokenTag(var_decl.ast.mut_token) != .keyword_const) continue;
        const init = var_decl.ast.init_node.unwrap() orelse continue;
        try out.append(scratch, .{ .node = node, .name = var_decl.ast.mut_token + 1, .init = init });
    }
    std.mem.sort(PublicConst, out.items, {}, before);
}

fn before(_: void, a: PublicConst, b: PublicConst) bool {
    return a.name < b.name;
}

fn bindingsOf(scratch: std.mem.Allocator, tree: Ast, file: FileId, path: []const u8, consts: []const PublicConst, basenames: []const []const u8, out: *std.ArrayList(Binding)) !void {
    for (consts) |c| {
        const imported = importPath(tree, c.init) orelse continue;
        if (basenames.len > 0 and !contains(basenames, std.Io.Dir.path.basename(imported))) continue;
        const resolved = try std.Io.Dir.path.resolveAlloc(scratch, &.{ std.Io.Dir.path.dirname(path) orelse ".", imported });
        try out.append(scratch, .{ .file = file, .name = c.name, .path = resolved });
    }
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

fn follow(session: *zlinter.session.LintSession, doc: *const zlinter.session.LintDocument, alias: PublicConst) !Named {
    var node = alias.init;
    const first_here = throughPrivateImport(doc.tree(session), alias.init);
    for (0..max_hops) |_| {
        const candidates = try session.resolveDeclCandidatesOfNode(session.runtime.ruleArena(), doc, node);
        if (candidates.len == 0) return .none;
        const decl = candidates[0].decl_id;
        if (session.decl_store.declKind(decl) != .declaration) return .none;
        const name_token = session.decl_store.declNameToken(decl) orelse return .none;
        const file = session.decl_store.declFileId(decl);
        if (!inProject(session, file, doc.file_id)) return .none;
        const decl_node = session.decl_store.declAstNode(decl) orelse return .none;
        if (file == doc.file_id and decl_node == alias.node) return .none;
        const tree = session.file_store.fileTree(file);
        const target: Target = .{ .decl = decl, .name = tree.tokenSlice(name_token) };
        var buffer: [1]Ast.Node.Index = undefined;
        if (tree.fullFnProto(&buffer, decl_node)) |proto| return if (zlinter.ast.fnProtoVisibility(tree, proto) == .public and (file == doc.file_id or !first_here)) .{ .public = target } else .{ .private = target };
        const var_decl = tree.fullVarDecl(decl_node) orelse return .none;
        if (zlinter.ast.varDeclVisibility(tree, var_decl) == .public) return if (file == doc.file_id or !first_here) .{ .public = target } else .{ .private = target };
        const init = var_decl.ast.init_node.unwrap() orelse return .{ .private = target };
        if (zlinter.ast.isBuiltinCallNamed(tree, init, "@import")) return .none;
        switch (tree.nodeTag(init)) {
            .identifier, .field_access => if (file == doc.file_id) {
                node = init;
                continue;
            },
            else => {},
        }
        return .{ .private = target };
    }
    return .none;
}

const max_hops = 16;

/// DRAFT: Whether `node` reaches its declaration through an `@import` that the file keeps private.
/// The alias is then the first public name the file gives the declaration.
fn throughPrivateImport(tree: Ast, node: Ast.Node.Index) bool {
    var base = node;
    while (tree.nodeTag(base) == .field_access) base = tree.nodeData(base).node_and_token[0];
    if (zlinter.ast.isBuiltinCallNamed(tree, base, "@import")) return true;
    if (tree.nodeTag(base) != .identifier) return false;
    const name = tree.tokenSlice(tree.nodeMainToken(base));
    for (tree.rootDecls()) |decl| {
        const var_decl = tree.fullVarDecl(decl) orelse continue;
        if (!std.mem.eql(u8, tree.tokenSlice(var_decl.ast.mut_token + 1), name)) continue;
        const init = var_decl.ast.init_node.unwrap() orelse return false;
        return zlinter.ast.varDeclVisibility(tree, var_decl) != .public and zlinter.ast.isBuiltinCallNamed(tree, init, "@import");
    }
    return false;
}

fn deprecated(tree: Ast, node: Ast.Node.Index) bool {
    var token = tree.firstToken(node);
    while (token > 0 and tree.tokenTag(token - 1) == .doc_comment) {
        token -= 1;
        const text = std.mem.trim(u8, tree.tokenSlice(token)[3..], &std.ascii.whitespace);
        if (std.ascii.startsWithIgnoreCase(text, "deprecated")) return true;
    }
    return false;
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

fn declNote(session: *const zlinter.session.LintSession, decl: DeclId, message: []const u8) ?zlinter.results.LintProblemNote {
    const location = session.declLocation(decl) orelse return null;
    return .{ .file_id = location.file_id, .start = location.start, .end = location.end, .line = location.line, .column = location.column, .message = message };
}

fn tokenNote(session: *const zlinter.session.LintSession, file: FileId, token: Ast.TokenIndex, message: []const u8) zlinter.results.LintProblemNote {
    const tree = session.file_store.fileTree(file);
    const location = tree.tokenLocation(0, token);
    return .{ .file_id = file, .start = .startOfToken(tree, token), .end = .endOfToken(tree, token), .line = location.line, .column = location.column, .message = message };
}

test {
    std.testing.refAllDecls(@This());
}

test "one_export invalid syntax should not crash" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub const a = ;
        \\pub const b = c.;
        \\pub const d = @import(;
        \\pub const e = @import("
        \\pub const f
    , .{ .allow_parse_errors = true }, Config{}, &.{});
}

test "one_export second public name" {
    const source =
        \\const std = @import("std");
        \\pub const Public = struct {
        \\    pub fn method() void {}
        \\};
        \\const Private = struct {};
        \\const Hidden = Private;
        \\pub const Alias = Public;
        \\pub const method = Public.method;
        \\pub const One = Private;
        \\pub const Two = Hidden;
        \\pub const Allocator = std.mem.Allocator;
        \\pub const Made = Make(u8);
        \\fn Make(T: type) type {
        \\    return struct { t: T };
        \\}
        \\pub const ns = struct {
        \\    pub const Again = Public;
        \\};
        \\const S = struct { field: u8 };
        \\pub const value = Default.field;
        \\const Default = S{ .field = 1 };
        \\const Self = @This();
        \\pub const This = Self;
        \\/// Deprecated: use `Public`.
        \\pub const Old = Public;
        \\pub const none: u8 = undefined;
    ;
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{}, Config{}, &.{
        .{ .rule_id = "one_export", .severity = .warning, .slice = "method = Public.method", .message = "`method` is a second public name of `method`", .notes = &.{"`method` is public here"} },
    });
    inline for (&.{ .warning, .@"error" }) |severity| {
        try zlinter.testing.testRunRule(buildRule(.{}), source, .{}, Config{ .severity = severity, .allow_types = false }, &.{
            .{ .rule_id = "one_export", .severity = severity, .slice = "Alias = Public", .message = "`Alias` is a second public name of `Public`", .notes = &.{"`Public` is public here"} },
            .{ .rule_id = "one_export", .severity = severity, .slice = "method = Public.method", .message = "`method` is a second public name of `method`", .notes = &.{"`method` is public here"} },
            .{ .rule_id = "one_export", .severity = severity, .slice = "Two = Hidden", .message = "`Two` is a second public name of `Private`", .notes = &.{"`One` names it first"} },
            .{ .rule_id = "one_export", .severity = severity, .slice = "Again = Public", .message = "`Again` is a second public name of `Public`", .notes = &.{"`Public` is public here"} },
        });
    }
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{}, Config{ .severity = .off }, &.{});
}

test under {
    try std.testing.expectEqualStrings("a/b.zig", under("/p/a/b.zig", "/p/").?);
    try std.testing.expect(under("/pa/b.zig", "/p") == null);
    try std.testing.expect(under("/p", "/p") == null);
    try std.testing.expect(under("/p/a.zig", "p") == null);
}

test "one_export second public namespace" {
    const source =
        \\pub const a = @import("one_export_twice.zig");
        \\pub const b = @import("one_export_twice.zig");
        \\pub const c = @import("std");
        \\const d = @import("one_export_twice.zig");
        \\pub const e = @import("other.zig");
    ;
    inline for (&.{ .warning, .@"error" }) |severity| {
        try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "one_export_twice.zig" }, Config{ .severity = severity }, &.{
            .{ .rule_id = "one_export", .severity = severity, .slice = "a", .message = "`a` binds `one_export_twice.zig`, which another public declaration binds as well", .notes = &.{"`b` binds it too"} },
            .{ .rule_id = "one_export", .severity = severity, .slice = "b", .message = "`b` binds `one_export_twice.zig`, which another public declaration binds as well", .notes = &.{"`a` binds it too"} },
        });
    }
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{ .filename = "one_export_twice.zig" }, Config{ .severity = .off }, &.{});
}
