//! DRAFT: The zlinter rule `no_c_name`: a file names nothing of the C interface. It flags every word
//! that begins with `lw_` or `LW_`, in code, strings and comments alike, except in the files the
//! configuration exempts by name.

pub const Config = struct {
    severity: zlinter.rules.LintProblemSeverity = .off,
    exempt: []const []const u8 = &.{},
};

pub fn buildRule(_: zlinter.rules.RuleOptions) zlinter.rules.LintRule {
    return .{ .rule_id = "no_c_name", .run = &run };
}

fn run(
    rule: zlinter.rules.LintRule,
    session: *zlinter.session.LintSession,
    doc: *const zlinter.session.LintDocument,
    options: zlinter.rules.RunOptions,
) zlinter.rules.RunError!?zlinter.results.LintResult {
    const config = options.getConfig(Config);
    if (config.severity == .off) return null;
    const name = std.Io.Dir.path.basename(session.file_store.fileAbsPath(doc.file_id));
    for (config.exempt) |e| {
        if (std.mem.eql(u8, e, name)) return null;
    }
    const arena = session.runtime.sessionArena();
    const source = doc.tree(session).source;
    var problems: std.ArrayList(zlinter.results.LintProblem) = .empty;
    var i: usize = 0;
    while (i < source.len) : (i += 1) {
        if (i > 0 and isWord(source[i - 1])) continue;
        if (!std.mem.startsWith(u8, source[i..], "lw_") and !std.mem.startsWith(u8, source[i..], "LW_")) continue;
        var end = i;
        while (end < source.len and isWord(source[end])) end += 1;
        try problems.append(arena, .{
            .rule_id = rule.rule_id,
            .severity = config.severity,
            .start = .{ .byte_offset = i },
            .end = .{ .byte_offset = end - 1 },
            .message = try arena.print("`{s}` is a name of the C interface", .{source[i..end]}),
        });
        i = end;
    }
    return if (problems.items.len > 0) try zlinter.results.LintResult.init(doc.file_id, problems.items) else null;
}

fn isWord(ch: u8) bool {
    return std.ascii.isAlphanumeric(ch) or ch == '_';
}

test "a word of the C interface is flagged wherever it stands" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\/// DRAFT: as lw_parse does
        \\const a = "LW_NONE";
        \\const lw_b = 1;
        \\const flw_c = 2;
        \\// glw_x and lw_y
    , .{ .filename = "no_c_name_case.zig" }, Config{ .severity = .@"error" }, &.{
        .{ .rule_id = "no_c_name", .severity = .@"error", .slice = "lw_parse", .message = "`lw_parse` is a name of the C interface" },
        .{ .rule_id = "no_c_name", .severity = .@"error", .slice = "LW_NONE", .message = "`LW_NONE` is a name of the C interface" },
        .{ .rule_id = "no_c_name", .severity = .@"error", .slice = "lw_b", .message = "`lw_b` is a name of the C interface" },
        .{ .rule_id = "no_c_name", .severity = .@"error", .slice = "lw_y", .message = "`lw_y` is a name of the C interface" },
    });
}

test "an exempt file and the default configuration flag nothing" {
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub const lw_none = 0;
    , .{ .filename = "c.zig" }, Config{ .severity = .@"error", .exempt = &.{"c.zig"} }, &.{});
    try zlinter.testing.testRunRule(buildRule(.{}),
        \\pub const lw_none = 0;
    , .{ .filename = "no_c_name_case.zig" }, Config{}, &.{});
}

const std = @import("std");
const zlinter = @import("zlinter");
