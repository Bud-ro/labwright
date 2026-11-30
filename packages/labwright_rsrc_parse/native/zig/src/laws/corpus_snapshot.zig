const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const corpus = @import("corpus.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const t = lw.tables;

pub const name = "corpus_snapshot";
pub const golden = "corpus_snapshot.json";
pub const generated_by = "zig build laws -- <corpus> --update";
const max_message = 256;
const first_printable = 0x20;

pub const Row = struct {
    status: t.Status = .ok,
    detail: u64 = 0,
    front_panel: u32 = 0,
    block_diagram: u32 = 0,
    blocks: []const u32 = &.{},
};

pub const empty: Row = .{};

const Golden = struct {
    generatedBy: []const u8,
    groups: []const Group,
    errors: []const Refusal,

    const Group = struct { blocks: []const []const u8, files: []const File };
    const File = struct { name: []const u8, fp: u32, bd: u32 };
    const Refusal = struct { name: []const u8, @"error": []const u8 };
};

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    row.status = vi.status;
    row.detail = vi.detail;
    const doc = vi.doc orelse return;
    const blocks = try common.inventory(vi.gpa, doc);
    std.mem.sort(u32, blocks, {}, std.sort.asc(u32));
    row.blocks = blocks;
    const heaps = doc.tables.heap;
    for (heaps.items(.kind), heaps.items(.objects_count)) |kind, count| switch (kind) {
        .front_panel => row.front_panel += count,
        .block_diagram => row.block_diagram += count,
    };
}

pub fn describe(buffer: *[max_message]u8, status: t.Status, detail: u64) []const u8 {
    const message = t.messageOf(status);
    const at = std.mem.indexOf(u8, message, t.detail_marker) orelse return message;
    return std.fmt.bufPrint(buffer, "{s}{d}{s}", .{ message[0..at], detail, message[at + t.detail_marker.len ..] }) catch unreachable;
}

fn writeString(out: *std.Io.Writer, text: []const u8) std.Io.Writer.Error!void {
    try out.writeByte('"');
    for (text) |byte| switch (byte) {
        '"' => try out.writeAll("\\\""),
        '\\' => try out.writeAll("\\\\"),
        '\n' => try out.writeAll("\\n"),
        '\r' => try out.writeAll("\\r"),
        '\t' => try out.writeAll("\\t"),
        std.ascii.control_code.bs => try out.writeAll("\\b"),
        std.ascii.control_code.ff => try out.writeAll("\\f"),
        else => if (byte < first_printable) try out.print("\\u{x:0>4}", .{byte}) else try out.writeByte(byte),
    };
    try out.writeByte('"');
}

fn blocksOrder(a: []const u32, b: []const u32) std.math.Order {
    return std.mem.order(u32, a, b);
}

const ByBlocks = struct {
    rows: []const Row,

    fn lessThan(by: ByBlocks, a: u32, b: u32) bool {
        return switch (blocksOrder(by.rows[a].blocks, by.rows[b].blocks)) {
            .lt => true,
            .gt => false,
            .eq => a < b,
        };
    }
};

fn render(arena: Allocator, paths: []const []const u8, rows: []const Row) ![]const u8 {
    var parsed: std.ArrayList(u32) = .empty;
    for (rows, 0..) |row, at| {
        if (row.status == .ok) try parsed.append(arena, @intCast(at));
    }
    std.mem.sort(u32, parsed.items, ByBlocks{ .rows = rows }, ByBlocks.lessThan);

    var text: std.Io.Writer.Allocating = .init(arena);
    const out = &text.writer;
    try out.writeAll("{\n  \"generatedBy\": ");
    try writeString(out, generated_by);
    try out.writeAll(",\n  \"groups\": [\n");
    var first: usize = 0;
    while (first < parsed.items.len) {
        const blocks = rows[parsed.items[first]].blocks;
        var end = first + 1;
        while (end < parsed.items.len and blocksOrder(blocks, rows[parsed.items[end]].blocks) == .eq) end += 1;
        try out.writeAll("    {\n      \"blocks\": [");
        for (blocks, 0..) |tag, at| {
            if (at != 0) try out.writeByte(',');
            try writeString(out, &common.tagText(tag));
        }
        try out.writeAll("],\n      \"files\": [\n");
        for (parsed.items[first..end], first..) |file, at| {
            try out.writeAll("        {\"name\":");
            try writeString(out, paths[file]);
            try out.print(",\"fp\":{d},\"bd\":{d}}}{s}\n", .{ rows[file].front_panel, rows[file].block_diagram, if (at + 1 == end) "" else "," });
        }
        try out.print("      ]\n    }}{s}\n", .{if (end == parsed.items.len) "" else ","});
        first = end;
    }
    try out.writeAll("  ],\n  \"errors\": [\n");
    const refused = rows.len - parsed.items.len;
    var written: usize = 0;
    var buffer: [max_message]u8 = undefined;
    for (paths, rows) |path, row| {
        if (row.status == .ok) continue;
        written += 1;
        try out.writeAll("    {\"name\":");
        try writeString(out, path);
        try out.writeAll(",\"error\":");
        try writeString(out, describe(&buffer, row.status, row.detail));
        try out.print("}}{s}\n", .{if (written == refused) "" else ","});
    }
    try out.writeAll("  ]\n}\n");
    return text.written();
}

fn find(paths: []const []const u8, path: []const u8) ?usize {
    var low: usize = 0;
    var high: usize = paths.len;
    while (low < high) {
        const mid = low + (high - low) / 2;
        if (corpus.utf16Less({}, paths[mid], path)) low = mid + 1 else high = mid;
    }
    return if (low < paths.len and std.mem.eql(u8, paths[low], path)) low else null;
}

fn hasTag(blocks: []const u32, tag: []const u8) bool {
    for (blocks) |word| {
        if (std.mem.eql(u8, &common.tagText(word), tag)) return true;
    }
    return false;
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    if (report.update) return report.write(golden, try render(report.arena, paths, rows));
    const want = try std.json.parseFromSliceLeaky(Golden, report.arena, try report.read(golden), .{});
    const listed = try report.arena.alloc(bool, paths.len);
    @memset(listed, false);
    var buffer: [max_message]u8 = undefined;
    for (want.groups) |group| {
        for (group.files) |file| {
            const at = find(paths, file.name) orelse continue;
            const row = rows[at];
            listed[at] = true;
            if (row.status != .ok) {
                report.fail(name, file.name, "expected to parse, actual {s}", .{describe(&buffer, row.status, row.detail)});
                continue;
            }
            if (row.front_panel != file.fp) report.fail(name, file.name, "front-panel objects: expected {d}, actual {d}", .{ file.fp, row.front_panel });
            if (row.block_diagram != file.bd) report.fail(name, file.name, "block-diagram objects: expected {d}, actual {d}", .{ file.bd, row.block_diagram });
            for (group.blocks) |tag| {
                if (!hasTag(row.blocks, tag)) report.fail(name, file.name, "block {s}: expected, actual absent", .{tag});
            }
            for (row.blocks) |word| {
                const tag = common.tagText(word);
                for (group.blocks) |expected| {
                    if (std.mem.eql(u8, expected, &tag)) break;
                } else report.fail(name, file.name, "block {s}: expected absent, actual present", .{&tag});
            }
        }
    }
    for (want.errors) |refusal| {
        const at = find(paths, refusal.name) orelse continue;
        listed[at] = true;
        const actual = if (rows[at].status == .ok) "a parsed document" else describe(&buffer, rows[at].status, rows[at].detail);
        if (!std.mem.eql(u8, refusal.@"error", actual)) report.fail(name, refusal.name, "expected {s}, actual {s}", .{ refusal.@"error", actual });
    }
    for (paths, listed) |path, known| {
        if (!known) report.fail(name, path, "expected in the snapshot, actual absent", .{});
    }
}

test render {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const lvsr = common.fourCc("LVSR");
    const vers = common.fourCc("vers");
    const paths = [_][]const u8{ "a.vi", "b \"q\".vi", "c.vi", "d.vi" };
    const rows = [_]Row{
        .{ .front_panel = 1, .block_diagram = 2, .blocks = &.{ lvsr, vers } },
        .{ .status = .truncated_word, .detail = 9 },
        .{ .blocks = &.{lvsr} },
        .{ .front_panel = 3, .blocks = &.{ lvsr, vers } },
    };
    const text = try render(arena, &paths, &rows);
    try std.testing.expectEqualStrings(
        \\{
        \\  "generatedBy": "zig build laws -- <corpus> --update",
        \\  "groups": [
        \\    {
        \\      "blocks": ["LVSR"],
        \\      "files": [
        \\        {"name":"c.vi","fp":0,"bd":0}
        \\      ]
        \\    },
        \\    {
        \\      "blocks": ["LVSR","vers"],
        \\      "files": [
        \\        {"name":"a.vi","fp":1,"bd":2},
        \\        {"name":"d.vi","fp":3,"bd":0}
        \\      ]
        \\    }
        \\  ],
        \\  "errors": [
        \\    {"name":"b \"q\".vi","error":"truncated u32 at 9"}
        \\  ]
        \\}
        \\
    , text);
    const back = try std.json.parseFromSliceLeaky(Golden, arena, text, .{});
    try std.testing.expectEqualStrings("b \"q\".vi", back.errors[0].name);
    try std.testing.expectEqual(1, find(&paths, "b \"q\".vi"));
    try std.testing.expectEqual(null, find(&paths, "e.vi"));
}
