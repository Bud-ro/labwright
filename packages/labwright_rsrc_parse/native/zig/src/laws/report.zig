const std = @import("std");
const Allocator = std.mem.Allocator;

pub const violations_file = "law_violations.txt";
pub const max_reported = 20;
pub const max_golden_bytes = 1 << 30;
const fields_before_path = 3;

pub const Violation = struct {
    law: []const u8,
    key: []const u8,
    path: []const u8,
    count: u32,

    fn order(a: Violation, b: Violation) std.math.Order {
        const by_law = std.mem.order(u8, a.law, b.law);
        if (by_law != .eq) return by_law;
        const by_path = std.mem.order(u8, a.path, b.path);
        if (by_path != .eq) return by_path;
        return std.mem.order(u8, a.key, b.key);
    }

    fn lessThan(_: void, a: Violation, b: Violation) bool {
        return order(a, b) == .lt;
    }
};

pub const Report = struct {
    arena: Allocator,
    io: std.Io,
    goldens: std.Io.Dir,
    update: bool,
    failures: usize = 0,
    violations: std.ArrayList(Violation) = .empty,

    pub fn fail(report: *Report, law: []const u8, path: ?[]const u8, comptime format: []const u8, args: anytype) void {
        report.failures += 1;
        if (report.failures > max_reported) return;
        std.debug.print("FAIL {s}: ", .{law});
        if (path) |file| std.debug.print("{s}: ", .{file});
        std.debug.print(format ++ "\n", args);
    }

    pub fn violation(report: *Report, law: []const u8, key: []const u8, path: []const u8, count: u32) Allocator.Error!void {
        try report.violations.append(report.arena, .{ .law = law, .key = key, .path = path, .count = count });
    }

    pub fn read(report: *Report, name: []const u8) ![]u8 {
        return report.goldens.readFileAlloc(report.io, name, report.arena, .limited(max_golden_bytes));
    }

    pub fn write(report: *Report, name: []const u8, data: []const u8) !void {
        try report.goldens.writeFile(report.io, .{ .sub_path = name, .data = data });
        std.debug.print("wrote {s}\n", .{name});
    }

    fn pinned(report: *Report) ![]Violation {
        const text = report.read(violations_file) catch |err| switch (err) {
            error.FileNotFound => return &.{},
            else => return err,
        };
        var list: std.ArrayList(Violation) = .empty;
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| try list.append(report.arena, try parseLine(line));
        return list.items;
    }

    pub fn settle(report: *Report, ran: []const []const u8) !void {
        const want = try report.pinned();
        const have = report.violations.items;
        std.mem.sort(Violation, have, {}, Violation.lessThan);
        if (report.update) {
            var kept: std.ArrayList(Violation) = .empty;
            for (want) |line| {
                if (!named(ran, line.law)) try kept.append(report.arena, line);
            }
            try kept.appendSlice(report.arena, have);
            std.mem.sort(Violation, kept.items, {}, Violation.lessThan);
            var text: std.Io.Writer.Allocating = .init(report.arena);
            for (kept.items) |line| try text.writer.print("{s} {s} {d} {s}\n", .{ line.law, line.key, line.count, line.path });
            return report.write(violations_file, text.written());
        }
        std.mem.sort(Violation, want, {}, Violation.lessThan);
        var w: usize = 0;
        var h: usize = 0;
        while (w < want.len or h < have.len) {
            if (w < want.len and !named(ran, want[w].law)) {
                w += 1;
                continue;
            }
            const side: std.math.Order = if (w == want.len) .gt else if (h == have.len) .lt else want[w].order(have[h]);
            switch (side) {
                .lt => {
                    report.fail(want[w].law, want[w].path, "{s}: expected {d}, actual 0", .{ want[w].key, want[w].count });
                    w += 1;
                },
                .gt => {
                    report.fail(have[h].law, have[h].path, "{s}: expected 0, actual {d}", .{ have[h].key, have[h].count });
                    h += 1;
                },
                .eq => {
                    if (want[w].count != have[h].count) {
                        report.fail(have[h].law, have[h].path, "{s}: expected {d}, actual {d}", .{ have[h].key, want[w].count, have[h].count });
                    }
                    w += 1;
                    h += 1;
                },
            }
        }
    }
};

fn named(names: []const []const u8, name: []const u8) bool {
    for (names) |candidate| {
        if (std.mem.eql(u8, candidate, name)) return true;
    }
    return false;
}

fn parseLine(line: []const u8) !Violation {
    var at: usize = 0;
    var fields: [fields_before_path][]const u8 = undefined;
    for (&fields) |*field| {
        const end = std.mem.indexOfScalarPos(u8, line, at, ' ') orelse return error.MalformedViolation;
        field.* = line[at..end];
        at = end + 1;
    }
    return .{ .law = fields[0], .key = fields[1], .count = try std.fmt.parseInt(u32, fields[2], 10), .path = line[at..] };
}

test parseLine {
    const line = try parseLine("container name_offset 2 a dir/with space.vi");
    try std.testing.expectEqualStrings("container", line.law);
    try std.testing.expectEqualStrings("name_offset", line.key);
    try std.testing.expectEqual(2, line.count);
    try std.testing.expectEqualStrings("a dir/with space.vi", line.path);
    try std.testing.expectError(error.MalformedViolation, parseLine("container name_offset"));
    try std.testing.expect(Violation.lessThan({}, line, try parseLine("container name_offset 2 b.vi")));
    try std.testing.expect(Violation.lessThan({}, line, try parseLine("heap_spans span 1 a.vi")));
}
