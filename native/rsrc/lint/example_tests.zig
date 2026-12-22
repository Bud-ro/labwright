//! KEEP: `example_tests`: A zlinter rule that enforces any tests in a `src` file MUST demonstrate
//! example usage. ie: `test name { ... }`. Also enforces that functions have at most one
//! example test and a file at most `max_per_file`.

/// DRAFT: Config for example_tests rule.
pub const Config = struct {
    /// DRAFT: The severity of a test named by a string, which documentation does not show (off, warning, error).
    string_name: zlinter.rules.LintProblemSeverity = .warning,
    /// DRAFT: The severity of an unnamed `test { ... }` block, the usual way to reach the tests of
    /// imported files (off, warning, error).
    unnamed: zlinter.rules.LintProblemSeverity = .off,
    /// DRAFT: The severity of a test named by an identifier that names no declaration of its
    /// container that it may show, as `require_public` and `functions_only` say (off, warning, error).
    no_declaration: zlinter.rules.LintProblemSeverity = .warning,
    /// DRAFT: The severity of a second example test of one declaration (off, warning, error).
    duplicate: zlinter.rules.LintProblemSeverity = .warning,
    /// DRAFT: Require the declaration that an example test names to be public, as documentation shows
    /// the example tests of public declarations only.
    require_public: bool = true,
    /// DRAFT: Require the declaration that an example test names to be a function.
    functions_only: bool = false,
};

/// DRAFT: Builds and returns the example_tests rule.
pub fn buildRule(_: zlinter.rules.RuleOptions) zlinter.rules.LintRule {
    return .{ .rule_id = @tagName(.example_tests), .run = &run };
}

const Context = struct {
    rule: zlinter.rules.LintRule,
    config: Config,
    tree: Ast,
    session: *const zlinter.session.LintSession,
    file: zlinter.session.FileStore.FileId,
    problems: *std.ArrayList(zlinter.results.LintProblem),
};

fn run(
    rule: zlinter.rules.LintRule,
    session: *zlinter.session.LintSession,
    doc: *const zlinter.session.LintDocument,
    options: zlinter.rules.RunOptions,
) zlinter.rules.RunError!?zlinter.results.LintResult {
    const config = options.getConfig(Config);
    if (config.string_name == .off and config.unnamed == .off and config.no_declaration == .off and config.duplicate == .off) return null;
    var problems: std.ArrayList(zlinter.results.LintProblem) = .empty;
    const tree = doc.tree(session);
    const c: Context = .{ .rule = rule, .config = config, .tree = tree, .session = session, .file = doc.file_id, .problems = &problems };
    var index: u32 = @backingInt(Ast.Node.Index.root);
    while (index < tree.nodes.len) : (index += 1) {
        var buffer: [2]Ast.Node.Index = undefined;
        const container = tree.fullContainerDecl(&buffer, @fromBackingInt(@intCast(index))) orelse continue;
        try check(c, container.ast.members);
    }
    return if (problems.items.len > 0) try zlinter.results.LintResult.init(doc.file_id, problems.items) else null;
}

fn check(c: Context, members: []const Ast.Node.Index) !void {
    const tree = c.tree;
    const arena = c.session.runtime.sessionArena();
    var first: std.StringHashMapUnmanaged(Ast.TokenIndex) = .empty;
    for (members) |member| {
        if (tree.nodeTag(member) != .test_decl) continue;
        const test_token = tree.nodeMainToken(member);
        const name_token = tree.nodeData(member).opt_token_and_node[0].unwrap();
        var notes: ?[]zlinter.results.LintProblemNote = null;
        const severity, const message = if (name_token) |token| blk: {
            const name = tree.tokenSlice(token);
            if (tree.tokenTag(token) != .identifier) break :blk .{ c.config.string_name, try arena.print("`test {s}` is not an example test", .{name}) };
            if (!documented(tree, members, name, c.config)) break :blk .{ c.config.no_declaration, try arena.print("`test {s}` names no {s}{s} of its container", .{ name, if (c.config.require_public) "public " else "", if (c.config.functions_only) "function" else "declaration" }) };
            const seen = try first.getOrPut(c.session.runtime.ruleArena(), name);
            if (!seen.found_existing) {
                seen.value_ptr.* = test_token;
                continue;
            }
            notes = try arena.dupe(zlinter.results.LintProblemNote, &.{note(c, seen.value_ptr.*, try arena.dupe(u8, "the first example test is here"))});
            break :blk .{ c.config.duplicate, try arena.print("`{s}` has an example test already", .{name}) };
        } else .{ c.config.unnamed, try arena.dupe(u8, "An unnamed test is not an example test") };
        if (severity == .off) continue;
        try c.problems.append(arena, .{
            .rule_id = c.rule.rule_id,
            .severity = severity,
            .start = .startOfToken(tree, test_token),
            .end = .endOfToken(tree, name_token orelse test_token),
            .message = message,
            .notes = notes,
        });
    }
}

/// DRAFT: Whether `name` is a declaration among `members` that an example test may show.
fn documented(tree: Ast, members: []const Ast.Node.Index, name: []const u8, config: Config) bool {
    for (members) |member| {
        var buffer: [1]Ast.Node.Index = undefined;
        const token, const public = if (tree.fullFnProto(&buffer, member)) |proto|
            .{ proto.name_token orelse continue, zlinter.ast.fnProtoVisibility(tree, proto) == .public }
        else if (tree.fullVarDecl(member)) |var_decl|
            if (config.functions_only) continue else .{ var_decl.ast.mut_token + 1, zlinter.ast.varDeclVisibility(tree, var_decl) == .public or isThis(tree, var_decl) }
        else
            continue;
        if (std.mem.eql(u8, tree.tokenSlice(token), name)) return public or !config.require_public;
    }
    return false;
}

/// DRAFT: Whether `var_decl` is `@This()`, a name of the container itself, which is as public as the container.
fn isThis(tree: Ast, var_decl: Ast.full.VarDecl) bool {
    const init = var_decl.ast.init_node.unwrap() orelse return false;
    return zlinter.ast.isBuiltinCallNamed(tree, init, "@This");
}

fn note(c: Context, token: Ast.TokenIndex, message: []const u8) zlinter.results.LintProblemNote {
    const location = c.tree.tokenLocation(0, token);
    return .{ .file_id = c.file, .start = .startOfToken(c.tree, token), .end = .endOfToken(c.tree, token), .line = location.line, .column = location.column, .message = message };
}

test {
    std.testing.refAllDecls(@This());
}

test "example_tests invalid syntax should not crash" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\test {
        \\test name
        \\test "x
        \\pub fn name(
    , .{ .allow_parse_errors = true }, Config{ .unnamed = .@"error" }, &.{});
}

test "example_tests" {
    const source =
        \\const Self = @This();
        \\pub fn shown() void {}
        \\fn hidden() void {}
        \\pub const value = 1;
        \\test Self {}
        \\test shown {}
        \\test shown {}
        \\test hidden {}
        \\test value {}
        \\test "a named test" {}
        \\test {}
        \\pub const Inner = struct {
        \\    pub fn inner() void {}
        \\    test inner {}
        \\    test shown {}
        \\};
        \\pub fn List(T: type) type {
        \\    return struct {
        \\        items: []T,
        \\        pub fn append() void {}
        \\        test append {}
        \\        test "appends" {}
        \\    };
        \\}
    ;
    inline for (&.{ .warning, .@"error" }) |severity| {
        try zlinter.testing.testRunRule(buildRule(.{}), source, .{}, Config{ .string_name = severity, .no_declaration = severity, .duplicate = severity }, &.{
            .{ .rule_id = "example_tests", .severity = severity, .slice = "test shown", .message = "`shown` has an example test already", .notes = &.{"the first example test is here"} },
            .{ .rule_id = "example_tests", .severity = severity, .slice = "test hidden", .message = "`test hidden` names no public declaration of its container" },
            .{ .rule_id = "example_tests", .severity = severity, .slice = "test \"a named test\"", .message = "`test \"a named test\"` is not an example test" },
            .{ .rule_id = "example_tests", .severity = severity, .slice = "test shown", .message = "`test shown` names no public declaration of its container" },
            .{ .rule_id = "example_tests", .severity = severity, .slice = "test \"appends\"", .message = "`test \"appends\"` is not an example test" },
        });
    }
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{}, Config{ .string_name = .off, .no_declaration = .off, .duplicate = .off }, &.{});
}

test "example_tests options" {
    const source =
        \\pub fn shown() void {}
        \\fn hidden() void {}
        \\pub const value = 1;
        \\test hidden {}
        \\test value {}
        \\test {}
    ;
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{}, Config{ .require_public = false, .functions_only = true, .unnamed = .@"error" }, &.{
        .{ .rule_id = "example_tests", .severity = .warning, .slice = "test value", .message = "`test value` names no function of its container" },
        .{ .rule_id = "example_tests", .severity = .@"error", .slice = "test", .message = "An unnamed test is not an example test" },
    });
}

const Ast = std.zig.Ast;
const std = @import("std");
const zlinter = @import("zlinter");
