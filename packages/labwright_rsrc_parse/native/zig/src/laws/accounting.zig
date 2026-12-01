const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const accounting = lw.accounting;
const heap = lw.heap;
const t = lw.tables;
const Key = accounting.Key;

pub const name = "accounting";
pub const golden = "accounting.txt";

pub const Check = enum {
    file_untiled,
    inflated_untiled,
    image_content_outside_undecoded,
    wide_escape_differs,
    sections_faulted,
    instance_files_refused,
    compressed_not_enveloped,
    enveloped_stored_plain,
};

pub const TagTotal = struct {
    tag: u32,
    sections: u64 = 0,
    bytes: u64 = 0,
    decoded: u64 = 0,
    faulted: u64 = 0,

    fn lessThan(_: void, a: TagTotal, b: TagTotal) bool {
        return a.tag < b.tag;
    }
};

pub const Row = struct {
    totals: accounting.Totals,
    checks: common.Counts(Check),
    tags: []TagTotal,
};

pub const empty: Row = .{ .totals = .initFill(0), .checks = .initFill(0), .tags = &.{} };

const zero = [_]Check{ .file_untiled, .inflated_untiled, .image_content_outside_undecoded, .wide_escape_differs, .instance_files_refused, .compressed_not_enveloped, .enveloped_stored_plain };

const Tag = lw.catalogue.BlockTag;

pub const also_stored_plain = [_]Tag{ .tm80, .vicd, .dfds };

const pinned = [_]Check{.sections_faulted};

pub const canonical_escape = [_]u8{ heap.wide_bit, 0 };

const Tags = struct {
    gpa: Allocator,
    list: std.ArrayList(TagTotal) = .empty,
    faulted: u32 = 0,

    fn section(context: *anyopaque, tag: u32, bytes: u64, counted: accounting.Split) Allocator.Error!void {
        const tags: *Tags = @ptrCast(@alignCast(context));
        tags.faulted += @intFromBool(counted.faulted);
        const total = for (tags.list.items) |*known| {
            if (known.tag == tag) break known;
        } else added: {
            try tags.list.append(tags.gpa, .{ .tag = tag });
            break :added &tags.list.items[tags.list.items.len - 1];
        };
        total.sections += 1;
        total.bytes += bytes;
        total.decoded += counted.decoded;
        total.faulted += @intFromBool(counted.faulted);
    }
};

pub fn escapesDiffer(body: []const u8, kinds: []const t.HeapSpanKind, widths: []const t.HeapValueWidth, starts: []const u32) u32 {
    var differing: u32 = 0;
    for (kinds, widths, starts) |kind, width, at| {
        if (width != .u32) continue;
        const escape_at: usize = switch (kind) {
            .object_open => heap.header.oid_at,
            .reference => heap.reference.oid_at,
            else => continue,
        };
        differing += @intFromBool(!std.mem.eql(u8, body[at + escape_at ..][0..canonical_escape.len], &canonical_escape));
    }
    return differing;
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    if (doc.tables.container.len == 0) return;
    var tags: Tags = .{ .gpa = vi.gpa };
    row.totals = try accounting.accountDoc(vi.gpa, doc, 0, .{ .context = &tags, .section = Tags.section });
    row.tags = try tags.list.toOwnedSlice(vi.gpa);
    const totals = &row.totals;
    var parts: u64 = 0;
    for (accounting.file_parts) |key| parts += totals.get(key);
    var inflated: u64 = 0;
    for (accounting.inflated_parts) |key| inflated += totals.get(key);
    row.checks.set(.file_untiled, @intFromBool(parts != totals.get(.file)));
    row.checks.set(.inflated_untiled, @intFromBool(inflated != totals.get(.inflated)));
    row.checks.set(.image_content_outside_undecoded, @intFromBool(totals.get(.image_compressed) > totals.get(.undecoded) + totals.get(.inflated_undecoded)));
    row.checks.set(.sections_faulted, tags.faulted);
    row.checks.set(.instance_files_refused, @intCast(totals.get(.instance_files_refused)));
    for (doc.tables.section.items(.tag), doc.tables.section.items(.compressed)) |word, compressed| {
        const tag: Tag = @fromBackingInt(word);
        const enveloped = tag.isEnveloped() orelse false;
        row.checks.getPtr(.compressed_not_enveloped).* += @intFromBool(compressed != 0 and !enveloped);
        row.checks.getPtr(.enveloped_stored_plain).* += @intFromBool(compressed == 0 and enveloped and std.mem.indexOfScalar(Tag, &also_stored_plain, tag) == null);
    }
    const heaps = doc.tables.heap;
    const spans = doc.tables.span;
    for (0..heaps.len) |heap_row| {
        const first = heaps.items(.spans_first)[heap_row];
        const count = heaps.items(.spans_count)[heap_row];
        row.checks.getPtr(.wide_escape_differs).* += escapesDiffer(doc.body(heaps.items(.section)[heap_row]), spans.items(.kind)[first..][0..count], spans.items(.width)[first..][0..count], spans.items(.bytes_at)[first..][0..count]);
    }
}

const max_line = 160;

fn expectLine(report: *Report, want: *std.mem.TokenIterator(u8, .scalar), text: *std.Io.Writer.Allocating, comptime format: []const u8, args: anytype) !void {
    var buffer: [max_line]u8 = undefined;
    const actual = std.fmt.bufPrint(&buffer, format, args) catch unreachable;
    if (report.update) return text.writer.print("{s}\n", .{actual});
    const expected = want.next() orelse "";
    if (!std.mem.eql(u8, expected, actual)) report.fail(name, null, "expected {s}, actual {s}", .{ expected, actual });
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    var sums: accounting.Totals = .initFill(0);
    var tags: std.ArrayList(TagTotal) = .empty;
    for (rows) |row| {
        inline for (comptime std.enums.values(Key)) |key| sums.getPtr(key).* += row.totals.get(key);
        for (row.tags) |one| {
            const total = for (tags.items) |*known| {
                if (known.tag == one.tag) break known;
            } else added: {
                try tags.append(report.arena, .{ .tag = one.tag });
                break :added &tags.items[tags.items.len - 1];
            };
            total.sections += one.sections;
            total.bytes += one.bytes;
            total.decoded += one.decoded;
            total.faulted += one.faulted;
        }
    }
    std.mem.sort(TagTotal, tags.items, {}, TagTotal.lessThan);
    std.debug.print("{s}:", .{name});
    inline for (comptime std.enums.values(Key)) |key| std.debug.print(" {s}={d}", .{ @tagName(key), sums.get(key) });
    std.debug.print("\n", .{});
    for (paths, rows) |path, row| {
        for (zero) |check| {
            if (row.checks.get(check) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(check), row.checks.get(check) });
        }
        for (pinned) |check| {
            if (row.checks.get(check) != 0) try report.violation(name, @tagName(check), path, row.checks.get(check));
        }
    }
    var text: std.Io.Writer.Allocating = .init(report.arena);
    var want = std.mem.tokenizeScalar(u8, if (report.update) "" else try report.read(golden), '\n');
    inline for (comptime std.enums.values(Key)) |key| try expectLine(report, &want, &text, "{s} {d}", .{ @tagName(key), sums.get(key) });
    for (tags.items) |one| {
        const tag = common.tagText(one.tag);
        const shown: []const u8 = if (lw.bytes.allPrintable(&tag)) &tag else "?";
        try expectLine(report, &want, &text, "tag {s} {x:0>8} sections {d} bytes {d} decoded {d} faulted {d}", .{ shown, one.tag, one.sections, one.bytes, one.decoded, one.faulted });
    }
    if (report.update) return report.write(golden, text.written());
    if (want.next() != null) report.fail(name, null, "the accounting file holds more lines than the law counts", .{});
}

test escapesDiffer {
    const body = [_]u8{ 0x10, 0x19, 0x02, 0xfe, 0x00, 0x09, 0xfd, 0x80, 0x00, 0, 0, 0, 5, 0x15, 0x77, 0x01, 0xfd, 0x81, 0x00, 0, 0, 0, 1 };
    const kinds = [_]t.HeapSpanKind{ .object_open, .reference, .reference };
    const widths = [_]t.HeapValueWidth{ .u32, .u32, .u16 };
    try std.testing.expectEqual(1, escapesDiffer(&body, &kinds, &widths, &.{ 0, 13, 13 }));
    try std.testing.expectEqual(0, escapesDiffer(&body, kinds[0..1], widths[0..1], &.{0}));
}
