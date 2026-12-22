//! DRAFT: The zlinter rule `no_redundant_comptime_expression`: no `comptime` on an expression the
//! compiler already evaluates at compile time. That is an expression inside a container member
//! outside a function body (a declaration's type or value, a field's type or default), inside a
//! `comptime` block or expression, or an argument to a parameter that is `comptime`, or of type
//! `type`, `comptime_int` or `comptime_float`, of a function the call names by identifier or through
//! an imported file or a container type.

pub const Config = struct {
    severity: zlinter.rules.LintProblemSeverity = .@"error",
};

pub fn buildRule(_: zlinter.rules.RuleOptions) zlinter.rules.LintRule {
    return .{ .rule_id = "no_redundant_comptime_expression", .run = &run };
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
    var index: u32 = 1;
    while (index < tree.nodes.len) : (index += 1) {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        if (tree.nodeTag(node) != .@"comptime") continue;
        const reason = contextOf(tree, doc, node) orelse try argumentOf(session, doc, node) orelse continue;
        try problems.append(arena, .{
            .rule_id = rule.rule_id,
            .severity = config.severity,
            .start = .startOfToken(tree, tree.nodeMainToken(node)),
            .end = .endOfToken(tree, tree.nodeMainToken(node)),
            .message = try arena.print("Redundant `comptime`: {s}", .{reason}),
        });
    }
    return if (problems.items.len > 0) try zlinter.results.LintResult.init(doc.file_id, problems.items) else null;
}

fn contextOf(tree: Ast, doc: *const zlinter.session.LintDocument, node: Ast.Node.Index) ?[]const u8 {
    if (isContainerMember(tree, doc, node)) return null;
    var buffer: [2]Ast.Node.Index = undefined;
    var ancestors = doc.nodeAncestorIterator(node);
    while (ancestors.next()) |up| {
        const tag = tree.nodeTag(up);
        if (tag == .fn_decl or tag == .test_decl) return null;
        if (tag == .@"comptime") return "the expression is inside a comptime block or expression";
        if (tag == .root or tree.fullContainerDecl(&buffer, up) != null) return "the expression is part of a container member, which is evaluated at compile time";
    }
    return null;
}

fn isContainerMember(tree: Ast, doc: *const zlinter.session.LintDocument, node: Ast.Node.Index) bool {
    var buffer: [2]Ast.Node.Index = undefined;
    var ancestors = doc.nodeAncestorIterator(node);
    const parent = ancestors.next() orelse return false;
    return tree.nodeTag(parent) == .root or tree.fullContainerDecl(&buffer, parent) != null;
}

fn argumentOf(session: *zlinter.session.LintSession, doc: *const zlinter.session.LintDocument, node: Ast.Node.Index) !?[]const u8 {
    const tree = doc.tree(session);
    var ancestors = doc.nodeAncestorIterator(node);
    const call_node = ancestors.next() orelse return null;
    var call_buffer: [1]Ast.Node.Index = undefined;
    const call = tree.fullCall(&call_buffer, call_node) orelse return null;
    const position = for (call.ast.params, 0..) |p, i| {
        if (p == node) break i;
    } else return null;
    const callee = call.ast.fn_expr;
    switch (tree.nodeTag(callee)) {
        .identifier => {},
        .field_access => if (!try namesNamespace(session, doc, tree.nodeData(callee).node_and_token[0])) return null,
        else => return null,
    }
    const candidates = try session.resolveDeclCandidatesOfNode(session.runtime.ruleArena(), doc, callee);
    if (candidates.len == 0) return null;
    const decl = session.resolveDeclAliasCandidate(candidates[0]).decl_id;
    const decl_node = session.decl_store.declAstNode(decl) orelse return null;
    const decl_tree = session.file_store.fileTree(session.decl_store.declFileId(decl));
    var proto_buffer: [1]Ast.Node.Index = undefined;
    const proto = decl_tree.fullFnProto(&proto_buffer, decl_node) orelse return null;
    var params = proto.iterate(&decl_tree);
    var i: usize = 0;
    while (params.next()) |param| : (i += 1) {
        if (i != position) continue;
        if (param.comptime_noalias) |t| {
            if (decl_tree.tokenTag(t) == .keyword_comptime) return "the parameter is comptime";
        }
        const type_expr = param.type_expr orelse return null;
        if (decl_tree.nodeTag(type_expr) != .identifier) return null;
        const type_name = decl_tree.tokenSlice(decl_tree.nodeMainToken(type_expr));
        for (always_comptime) |name| {
            if (std.mem.eql(u8, type_name, name)) return "the parameter's type is only known at compile time";
        }
        return null;
    }
    return null;
}

const always_comptime = [_][]const u8{ "type", "comptime_int", "comptime_float" };

fn namesNamespace(session: *zlinter.session.LintSession, doc: *const zlinter.session.LintDocument, node: Ast.Node.Index) !bool {
    const candidates = try session.resolveDeclCandidatesOfNode(session.runtime.ruleArena(), doc, node);
    if (candidates.len == 0) return false;
    const decl = candidates[0].decl_id;
    if (session.decl_store.declNameToken(decl) == null) return true;
    const decl_node = session.decl_store.declAstNode(decl) orelse return false;
    const decl_tree = session.file_store.fileTree(session.decl_store.declFileId(decl));
    const var_decl = decl_tree.fullVarDecl(decl_node) orelse return false;
    const init = var_decl.ast.init_node.unwrap() orelse return false;
    var buffer: [2]Ast.Node.Index = undefined;
    return zlinter.ast.isBuiltinCallNamed(decl_tree, init, "@import") or decl_tree.fullContainerDecl(&buffer, init) != null;
}

const message_member = "Redundant `comptime`: the expression is part of a container member, which is evaluated at compile time";
const message_block = "Redundant `comptime`: the expression is inside a comptime block or expression";
const message_parameter = "Redundant `comptime`: the parameter is comptime";
const message_type_parameter = "Redundant `comptime`: the parameter's type is only known at compile time";

test "comptime is redundant where the compiler already evaluates at compile time" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\const a = comptime f(1);
        \\const S = struct {
        \\    x: u32 = comptime f(2),
        \\    const b: [comptime f(3)]u8 = undefined;
        \\    fn g() u32 {
        \\        return comptime f(4);
        \\    }
        \\};
        \\comptime {
        \\    _ = comptime f(5);
        \\}
        \\fn f(n: u32) u32 {
        \\    const c = comptime f(6);
        \\    _ = comptime blk: {
        \\        break :blk comptime f(7);
        \\    };
        \\    return n + c;
        \\}
        \\fn h(comptime n: u32, m: u32, T: type) u32 {
        \\    _ = T;
        \\    return n + m;
        \\}
        \\fn k(m: u32) u32 {
        \\    return h(comptime f(8), comptime f(9), comptime S);
        \\}
        \\test {
        \\    _ = comptime f(10);
        \\}
    , .{}, Config{}, &.{
        .{ .rule_id = "no_redundant_comptime_expression", .severity = .@"error", .slice = "comptime", .message = message_member },
        .{ .rule_id = "no_redundant_comptime_expression", .severity = .@"error", .slice = "comptime", .message = message_member },
        .{ .rule_id = "no_redundant_comptime_expression", .severity = .@"error", .slice = "comptime", .message = message_member },
        .{ .rule_id = "no_redundant_comptime_expression", .severity = .@"error", .slice = "comptime", .message = message_block },
        .{ .rule_id = "no_redundant_comptime_expression", .severity = .@"error", .slice = "comptime", .message = message_block },
        .{ .rule_id = "no_redundant_comptime_expression", .severity = .@"error", .slice = "comptime", .message = message_parameter },
        .{ .rule_id = "no_redundant_comptime_expression", .severity = .@"error", .slice = "comptime", .message = message_type_parameter },
    });
}

const Ast = std.zig.Ast;
const std = @import("std");
const zlinter = @import("zlinter");
