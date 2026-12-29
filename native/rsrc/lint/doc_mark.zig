//! KEEP: `doc_mark`: A zlinter rule which enforces the first line of every doc comment block,
//! `///` or `//!`, to open with one of the configured strings. You can use this to mark
//! APIs in a very consistent manner (such as for stability, lifecycle, etc.)

const std = @import("std");

const zlinter = @import("zlinter");
const Ast = std.zig.Ast;

pub const Config = struct {
    severity: zlinter.rules.LintProblemSeverity = .@"error",
    marks: []const []const u8 = &.{ "DRAFT:", "KEEP:" },
};

pub fn buildRule(_: zlinter.rules.RuleOptions) zlinter.rules.LintRule {
    return .{ .rule_id = "doc_mark", .run = &run };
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
    const tree = doc.tree(session);
    var problems: std.ArrayList(zlinter.results.LintProblem) = .empty;
    var token: Ast.TokenIndex = 0;
    while (token < tree.tokens.len) : (token += 1) {
        const tag = tree.tokenTag(token);
        if (tag != .doc_comment and tag != .container_doc_comment) continue;
        if (token > 0 and tree.tokenTag(token - 1) == tag) continue;
        const line = tree.tokenSlice(token)[3..];
        const text = if (std.mem.startsWith(u8, line, " ")) line[1..] else line;
        if (marked(text, config.marks)) continue;
        try problems.append(arena, .{
            .rule_id = rule.rule_id,
            .severity = config.severity,
            .start = .startOfToken(tree, token),
            .end = .endOfToken(tree, token),
            .message = try arena.print("A doc comment opens with none of the marks {s}", .{try std.mem.join(arena, ", ", config.marks)}),
        });
    }
    return if (problems.items.len > 0) try zlinter.results.LintResult.init(doc.file_id, problems.items) else null;
}

fn marked(text: []const u8, marks: []const []const u8) bool {
    for (marks) |mark| {
        if (std.mem.startsWith(u8, text, mark)) return true;
    }
    return false;
}

test "a doc comment block is held to the mark of its first line" {
    const rule = buildRule(.{});
    try zlinter.testing.testRunRule(rule,
        \\//! DRAFT: marked
        \\//! the rest of the block is free
        \\/// KEEP: marked
        \\const a = 1;
        \\/// unmarked
        \\/// DRAFT: too late
        \\const b = 2;
        \\///DRAFT: marked without a space
        \\const c = 3;
        \\// DRAFT: not a doc comment
        \\const d = 4;
        \\fn f(
        \\    /// unmarked parameter
        \\    x: u8,
        \\) void {
        \\    _ = x;
        \\}
    , .{}, Config{}, &.{
        .{ .rule_id = "doc_mark", .severity = .@"error", .slice = "/// unmarked", .message = "A doc comment opens with none of the marks DRAFT:, KEEP:" },
        .{ .rule_id = "doc_mark", .severity = .@"error", .slice = "/// unmarked parameter", .message = "A doc comment opens with none of the marks DRAFT:, KEEP:" },
    });
}

test "the marks are configured" {
    const rule = buildRule(.{});
    try zlinter.testing.testRunRule(rule,
        \\/// KEEP: no longer enough
        \\const a = 1;
        \\/// REVIEWED: enough
        \\const b = 2;
    , .{}, Config{ .marks = &.{"REVIEWED:"} }, &.{
        .{ .rule_id = "doc_mark", .severity = .@"error", .slice = "/// KEEP: no longer enough", .message = "A doc comment opens with none of the marks REVIEWED:" },
    });
}
