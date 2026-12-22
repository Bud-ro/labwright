//! KEEP: `example_tests`: A zlinter rule that enforces any tests inside implementation
//! files (ex: `src/*`) MUST demonstrate example usage (ie: `test name { ... }`).
//! Also enforces that functions have at most one example test.
//!
//! Unit tests are better left in their own file, like by mirroring the file
//! structure of `src` into a dedicated `test` folder.

/// DRAFT: Config for example_tests rule.
pub const Config = struct {
    /// DRAFT: The severity of a test that is not an example test (off, warning, error).
    severity: zlinter.rules.LintProblemSeverity = .warning,
};

/// DRAFT: Builds and returns the example_tests rule.
pub fn buildRule(_: zlinter.rules.RuleOptions) zlinter.rules.LintRule {
    return .{ .rule_id = @tagName(.example_tests), .run = &run };
}

fn run(
    rule: zlinter.rules.LintRule,
    session: *zlinter.session.LintSession,
    doc: *const zlinter.session.LintDocument,
    options: zlinter.rules.RunOptions,
) zlinter.rules.RunError!?zlinter.results.LintResult {
    const config = options.getConfig(Config);
    if (config.severity == .off) return null;
    const arena = session.runtime.sessionArena();
    var problems: std.ArrayList(zlinter.results.LintProblem) = .empty;
    const tree = doc.tree(session);
    var index: u32 = @backingInt(Ast.Node.Index.root);
    while (index < tree.nodes.len) : (index += 1) {
        var buffer: [2]Ast.Node.Index = undefined;
        const container = tree.fullContainerDecl(&buffer, @fromBackingInt(@intCast(index))) orelse continue;
        for (container.ast.members) |member| {
            if (tree.nodeTag(member) != .test_decl) continue;
            const name_token = tree.nodeData(member).opt_token_and_node[0].unwrap() orelse continue;
            const name = tree.tokenSlice(name_token);
            const message = if (tree.tokenTag(name_token) != .identifier)
                try arena.print("`test {s}` is not an example test", .{name})
            else if (!isPublic(tree, container.ast.members, name))
                try arena.print("`test {s}` names no public declaration of its container", .{name})
            else
                continue;
            try problems.append(arena, .{
                .rule_id = rule.rule_id,
                .severity = config.severity,
                .start = .startOfToken(tree, tree.nodeMainToken(member)),
                .end = .endOfToken(tree, name_token),
                .message = message,
            });
        }
    }
    return if (problems.items.len > 0) try zlinter.results.LintResult.init(doc.file_id, problems.items) else null;
}

/// DRAFT: Whether `name` is a public declaration among `members`. A name of the container itself,
/// `@This()`, is as public as the container.
fn isPublic(tree: Ast, members: []const Ast.Node.Index, name: []const u8) bool {
    for (members) |member| {
        var buffer: [1]Ast.Node.Index = undefined;
        const token, const public = if (tree.fullFnProto(&buffer, member)) |proto|
            .{ proto.name_token orelse continue, zlinter.ast.fnProtoVisibility(tree, proto) == .public }
        else if (tree.fullVarDecl(member)) |var_decl|
            .{ var_decl.ast.mut_token + 1, zlinter.ast.varDeclVisibility(tree, var_decl) == .public or isThis(tree, var_decl) }
        else
            continue;
        if (std.mem.eql(u8, tree.tokenSlice(token), name)) return public;
    }
    return false;
}

fn isThis(tree: Ast, var_decl: Ast.full.VarDecl) bool {
    const init = var_decl.ast.init_node.unwrap() orelse return false;
    return zlinter.ast.isBuiltinCallNamed(tree, init, "@This");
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
    , .{ .allow_parse_errors = true }, Config{}, &.{});
}

test "example_tests" {
    const source =
        \\const Self = @This();
        \\pub fn shown() void {}
        \\fn hidden() void {}
        \\pub const value = 1;
        \\test Self {}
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
        try zlinter.testing.testRunRule(buildRule(.{}), source, .{}, Config{ .severity = severity }, &.{
            .{ .rule_id = "example_tests", .severity = severity, .slice = "test hidden", .message = "`test hidden` names no public declaration of its container" },
            .{ .rule_id = "example_tests", .severity = severity, .slice = "test \"a named test\"", .message = "`test \"a named test\"` is not an example test" },
            .{ .rule_id = "example_tests", .severity = severity, .slice = "test shown", .message = "`test shown` names no public declaration of its container" },
            .{ .rule_id = "example_tests", .severity = severity, .slice = "test \"appends\"", .message = "`test \"appends\"` is not an example test" },
        });
    }
    try zlinter.testing.testRunRule(buildRule(.{}), source, .{}, Config{ .severity = .off }, &.{});
}

const Ast = std.zig.Ast;
const std = @import("std");
const zlinter = @import("zlinter");
