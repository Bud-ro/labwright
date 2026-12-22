//! DRAFT: The zlinter rule `example_tests`: an example test, `test name { … }`, names a public function
//! of the container it is declared in, which the documentation shows it with. A function has at most
//! one example test, and a file at most `max_per_file`; the tests past that number are flagged.

pub const Config = struct {
    severity: zlinter.rules.LintProblemSeverity = .@"error",
    max_per_file: u32 = 3,
};

pub fn buildRule(_: zlinter.rules.RuleOptions) zlinter.rules.LintRule {
    return .{ .rule_id = "example_tests", .run = &run };
}

const Context = struct {
    rule: zlinter.rules.LintRule,
    config: Config,
    tree: Ast,
    arena: std.mem.Allocator,
    problems: *std.ArrayList(zlinter.results.LintProblem),
    count: *u32,
};

fn run(
    rule: zlinter.rules.LintRule,
    session: *zlinter.session.LintSession,
    doc: *const zlinter.session.LintDocument,
    options: zlinter.rules.RunOptions,
) zlinter.rules.RunError!?zlinter.results.LintResult {
    const config = options.getConfig(Config);
    if (config.severity == .off) return null;
    var problems: std.ArrayList(zlinter.results.LintProblem) = .empty;
    var count: u32 = 0;
    const tree = doc.tree(session);
    try check(.{ .rule = rule, .config = config, .tree = tree, .arena = session.runtime.sessionArena(), .problems = &problems, .count = &count }, tree.rootDecls());
    return if (problems.items.len > 0) try zlinter.results.LintResult.init(doc.file_id, problems.items) else null;
}

fn check(c: Context, members: []const Ast.Node.Index) !void {
    const tree = c.tree;
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    for (members) |member| {
        if (tree.nodeTag(member) != .test_decl) {
            var buffer: [2]Ast.Node.Index = undefined;
            const v = tree.fullVarDecl(member) orelse continue;
            const container = tree.fullContainerDecl(&buffer, v.ast.init_node.unwrap() orelse continue) orelse continue;
            try check(c, container.ast.members);
            continue;
        }
        const name_token = tree.nodeData(member).opt_token_and_node[0].unwrap() orelse continue;
        if (tree.tokenTag(name_token) != .identifier) continue;
        const name = tree.tokenSlice(name_token);
        const message = if (!publicFunction(tree, members, name))
            try c.arena.print("`test {s}` names no public function of its container", .{name})
        else if ((try seen.getOrPut(c.arena, name)).found_existing)
            try c.arena.print("`{s}` has an example test already", .{name})
        else blk: {
            c.count.* += 1;
            if (c.count.* <= c.config.max_per_file) continue;
            break :blk try c.arena.print("`test {s}` is example test {d} of the file, past the {d} allowed", .{ name, c.count.*, c.config.max_per_file });
        };
        try c.problems.append(c.arena, .{
            .rule_id = c.rule.rule_id,
            .severity = c.config.severity,
            .start = .startOfToken(tree, tree.firstToken(member)),
            .end = .endOfToken(tree, name_token),
            .message = message,
        });
    }
}

fn publicFunction(tree: Ast, members: []const Ast.Node.Index, name: []const u8) bool {
    for (members) |member| {
        var buffer: [1]Ast.Node.Index = undefined;
        const proto = tree.fullFnProto(&buffer, member) orelse continue;
        const token = proto.name_token orelse continue;
        if (std.mem.eql(u8, tree.tokenSlice(token), name)) return zlinter.ast.fnProtoVisibility(tree, proto) == .public;
    }
    return false;
}

test "an example test names a public function of its container, once" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub fn shown() void {}
        \\fn hidden() void {}
        \\pub const value = 1;
        \\test shown {}
        \\test shown {}
        \\test hidden {}
        \\test value {}
        \\test "a named test" {}
        \\pub const Inner = struct {
        \\    pub fn inner() void {}
        \\    test inner {}
        \\    test shown {}
        \\};
    , .{}, Config{}, &.{
        .{ .rule_id = "example_tests", .severity = .@"error", .slice = "test shown", .message = "`shown` has an example test already" },
        .{ .rule_id = "example_tests", .severity = .@"error", .slice = "test hidden", .message = "`test hidden` names no public function of its container" },
        .{ .rule_id = "example_tests", .severity = .@"error", .slice = "test value", .message = "`test value` names no public function of its container" },
        .{ .rule_id = "example_tests", .severity = .@"error", .slice = "test shown", .message = "`test shown` names no public function of its container" },
    });
}

test "a file has at most the configured number of example tests" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub fn a() void {}
        \\pub fn b() void {}
        \\pub fn c() void {}
        \\test a {}
        \\test b {}
        \\test c {}
    , .{}, Config{ .max_per_file = 2 }, &.{
        .{ .rule_id = "example_tests", .severity = .@"error", .slice = "test c", .message = "`test c` is example test 3 of the file, past the 2 allowed" },
    });
}

const Ast = std.zig.Ast;
const std = @import("std");
const zlinter = @import("zlinter");
