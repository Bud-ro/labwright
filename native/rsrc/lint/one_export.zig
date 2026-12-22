//! DRAFT: The zlinter rule `one_export`: a declaration of the project is public under one name.
//! It flags a `pub const` whose value is an identifier or a field access that names, through any
//! private aliases, a public declaration of the project, or a private declaration that another
//! `pub const` of the same file already names; and each `pub const` that binds a file of the project
//! with `@import` when another `pub const` binds the same file. A declaration of the standard library
//! or of a dependency, a call such as `Run(.x)`, and a field are not declarations of the project.

pub const Config = struct {
    severity: zlinter.rules.LintProblemSeverity = .@"error",
};

pub fn buildRule(_: zlinter.rules.RuleOptions) zlinter.rules.LintRule {
    return .{ .rule_id = "one_export", .run = &run };
}

const Named = union(enum) {
    none,
    public: DeclId,
    private: DeclId,
};

const Binding = struct {
    file: FileId,
    name: Ast.TokenIndex,
    target: []const u8,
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
    var problems: std.ArrayList(zlinter.results.LintProblem) = .empty;
    var first_name: std.AutoHashMapUnmanaged(DeclId, Ast.TokenIndex) = .empty;
    var exports: std.ArrayList(Ast.Node.Index) = .empty;
    try publicConsts(arena, tree, &exports);
    for (exports.items) |node| {
        const var_decl = tree.fullVarDecl(node).?;
        const init = var_decl.ast.init_node.unwrap().?;
        const name = var_decl.ast.mut_token + 1;
        switch (tree.nodeTag(init)) {
            .identifier, .field_access => {},
            else => continue,
        }
        const message = switch (try follow(session, doc, init)) {
            .none => continue,
            .public => |target| try arena.print("`{s}` is a second public name of `{s}`, public at {s}", .{ tree.tokenSlice(name), declName(session, target), try where(session, target) }),
            .private => |target| if (first_name.get(target)) |first|
                try arena.print("`{s}` is a second public name of `{s}` at {s}, which `{s}` names at line {d}", .{ tree.tokenSlice(name), declName(session, target), try where(session, target), tree.tokenSlice(first), tree.tokenLocation(0, first).line + 1 })
            else {
                try first_name.put(arena, target, name);
                continue;
            },
        };
        try problems.append(arena, problem(rule, config, tree, name, init, message));
    }
    var bindings: std.ArrayList(Binding) = .empty;
    try projectBindings(session, arena, &bindings);
    for (bindings.items) |b| {
        if (b.file != doc.file_id) continue;
        var others: std.ArrayList(u8) = .empty;
        for (bindings.items) |o| {
            if (std.mem.eql(u8, o.target, b.target) and !(o.file == b.file and o.name == b.name)) {
                const o_tree = session.file_store.fileTree(o.file);
                try others.print(arena, "{s}{s}:{d} `{s}`", .{ if (others.items.len == 0) "" else ", ", relative(session, session.file_store.fileAbsPath(o.file)), o_tree.tokenLocation(0, o.name).line + 1, o_tree.tokenSlice(o.name) });
            }
        }
        if (others.items.len == 0) continue;
        const message = try arena.print("`{s}` binds {s} as a public namespace, as does {s}", .{ tree.tokenSlice(b.name), relative(session, b.target), others.items });
        try problems.append(arena, problem(rule, config, tree, b.name, b.name, message));
    }
    return if (problems.items.len > 0) try zlinter.results.LintResult.init(doc.file_id, problems.items) else null;
}

fn problem(rule: zlinter.rules.LintRule, config: Config, tree: Ast, name: Ast.TokenIndex, end: anytype, message: []const u8) zlinter.results.LintProblem {
    return .{
        .rule_id = rule.rule_id,
        .severity = config.severity,
        .start = .startOfToken(tree, name),
        .end = if (@TypeOf(end) == Ast.Node.Index) .endOfNode(tree, end) else .endOfToken(tree, end),
        .message = message,
    };
}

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

fn follow(session: *zlinter.session.LintSession, doc: *const zlinter.session.LintDocument, start: Ast.Node.Index) !Named {
    var node = start;
    for (0..max_hops) |_| {
        const candidates = try session.resolveDeclCandidatesOfNode(session.runtime.ruleArena(), doc, node);
        if (candidates.len == 0) return .none;
        const decl = candidates[0].decl_id;
        if (session.decl_store.declKind(decl) != .declaration) return .none;
        if (session.decl_store.declNameToken(decl) == null) return .none;
        const file = session.decl_store.declFileId(decl);
        if (!inProject(session, session.file_store.fileAbsPath(file))) return .none;
        const decl_node = session.decl_store.declAstNode(decl) orelse return .none;
        const tree = session.file_store.fileTree(file);
        var buffer: [1]Ast.Node.Index = undefined;
        if (tree.fullFnProto(&buffer, decl_node)) |proto| return if (zlinter.ast.fnProtoVisibility(tree, proto) == .public) .{ .public = decl } else .{ .private = decl };
        const var_decl = tree.fullVarDecl(decl_node) orelse return .none;
        if (zlinter.ast.varDeclVisibility(tree, var_decl) == .public) return .{ .public = decl };
        const init = var_decl.ast.init_node.unwrap() orelse return .{ .private = decl };
        if (zlinter.ast.isBuiltinCallNamed(tree, init, "@import")) return .none;
        switch (tree.nodeTag(init)) {
            .identifier, .field_access => if (file == doc.file_id) {
                node = init;
            } else return .{ .private = decl },
            else => return .{ .private = decl },
        }
    }
    return .none;
}

const max_hops = 16;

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
            const init = var_decl.ast.init_node.unwrap().?;
            if (!zlinter.ast.isBuiltinCallNamed(tree, init, "@import")) continue;
            var buffer: [2]Ast.Node.Index = undefined;
            const args = tree.builtinCallParams(&buffer, init) orelse continue;
            if (args.len != 1 or tree.nodeTag(args[0]) != .string_literal) continue;
            const literal = tree.tokenSlice(tree.nodeMainToken(args[0]));
            const imported = literal[1 .. literal.len - 1];
            if (!std.mem.endsWith(u8, imported, ".zig")) continue;
            const target = try std.Io.Dir.path.resolveAlloc(arena, &.{ std.Io.Dir.path.dirname(path) orelse ".", imported });
            try out.append(arena, .{ .file = file, .name = var_decl.ast.mut_token + 1, .target = target });
        }
    }
}

fn inProject(session: *const zlinter.session.LintSession, path: []const u8) bool {
    const lib = session.runtime.zig_lib_directory;
    if (std.Io.Dir.path.isAbsolute(lib) and std.mem.startsWith(u8, path, lib)) return false;
    const cwd = session.runtime.cwd;
    if (!std.Io.Dir.path.isAbsolute(cwd)) return true;
    if (!std.mem.startsWith(u8, path, cwd) or path.len <= cwd.len or path[cwd.len] != std.Io.Dir.path.sep) return false;
    return !std.mem.startsWith(u8, path[cwd.len + 1 ..], "zig-pkg");
}

fn relative(session: *const zlinter.session.LintSession, path: []const u8) []const u8 {
    const cwd = session.runtime.cwd;
    return if (std.mem.startsWith(u8, path, cwd) and path.len > cwd.len and path[cwd.len] == std.Io.Dir.path.sep) path[cwd.len + 1 ..] else std.Io.Dir.path.basename(path);
}

fn declName(session: *const zlinter.session.LintSession, decl: DeclId) []const u8 {
    const tree = session.file_store.fileTree(session.decl_store.declFileId(decl));
    return tree.tokenSlice(session.decl_store.declNameToken(decl).?);
}

fn where(session: *const zlinter.session.LintSession, decl: DeclId) ![]const u8 {
    const file = session.decl_store.declFileId(decl);
    const line = if (session.declLocation(decl)) |l| l.line + 1 else 0;
    return session.runtime.sessionArena().print("{s}:{d}", .{ relative(session, session.file_store.fileAbsPath(file)), line });
}

test "a declaration has one public name" {
    try zlinter.testing.testRunRule(buildRule(.{}),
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
    , .{ .filename = "one_export_case.zig" }, Config{}, &.{
        .{ .rule_id = "one_export", .severity = .@"error", .slice = "Alias = Public", .message = "`Alias` is a second public name of `Public`, public at one_export_case.zig:2" },
        .{ .rule_id = "one_export", .severity = .@"error", .slice = "method = Public.method", .message = "`method` is a second public name of `method`, public at one_export_case.zig:3" },
        .{ .rule_id = "one_export", .severity = .@"error", .slice = "Two = Hidden", .message = "`Two` is a second public name of `Private` at one_export_case.zig:5, which `One` names at line 9" },
        .{ .rule_id = "one_export", .severity = .@"error", .slice = "Again = Public", .message = "`Again` is a second public name of `Public`, public at one_export_case.zig:2" },
    });
}

test "a file is bound as a public namespace once" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub const a = @import("one_export_twice.zig");
        \\pub const b = @import("one_export_twice.zig");
        \\pub const c = @import("std");
        \\const d = @import("one_export_twice.zig");
    , .{ .filename = "one_export_twice.zig" }, Config{}, &.{
        .{ .rule_id = "one_export", .severity = .@"error", .slice = "a", .message = "`a` binds one_export_twice.zig as a public namespace, as does one_export_twice.zig:2 `b`" },
        .{ .rule_id = "one_export", .severity = .@"error", .slice = "b", .message = "`b` binds one_export_twice.zig as a public namespace, as does one_export_twice.zig:1 `a`" },
    });
}

const Ast = std.zig.Ast;
const DeclId = zlinter.session.DeclStore.DeclId;
const FileId = zlinter.session.FileStore.FileId;
const std = @import("std");
const zlinter = @import("zlinter");
