const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const heap = lw.heap;
const spans = lw.spans;
const t = lw.tables;

pub const name = "selector_range";
pub const holds_instance_files = true;

pub const Key = enum {
    count_disagree,
    frame_out_of_range,
    frame_unreachable,
    bool_disagree,
    error_disagree,
    numeric_disagree,
    string_disagree,
    bool_agree,
    error_agree,
    numeric_agree,
    string_agree,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const violations = [_]Key{ .count_disagree, .frame_out_of_range, .frame_unreachable, .bool_disagree, .error_disagree, .numeric_disagree, .string_disagree };
const agreements = [_]Key{ .bool_agree, .error_agree, .numeric_agree, .string_agree };

pub const Bound = enum(u32) { single = 0, inclusive = 1, unbounded = 3, _ };

pub const Range = struct {
    low: i32,
    high: i32,
    low_bound: Bound,
    high_bound: Bound,
    frame: u32,

    fn isSingle(range: Range) bool {
        return range.low_bound == .single and range.high_bound == .single;
    }

    fn isClosed(range: Range) bool {
        return range.low_bound == .inclusive and range.high_bound == .inclusive;
    }
};

const default_suffix = ", Default";
const default_label = "Default";
const first_frame_is_default = 0;
const visible_frame_mask = 0x7fffffff;
const hex_word_max = 8;
const hex_escape_len = 3;
const dart_trimmed = [_]u8{ '\t', '\n', 0x0b, 0x0c, '\r', ' ', 0x85, 0xa0 };

fn isSpace(byte: u8) bool {
    return byte == ' ' or byte == '\t' or byte == '\n';
}

fn skipSpace(text: []const u8, from: usize) usize {
    var at = from;
    while (at < text.len and isSpace(text[at])) at += 1;
    return at;
}

fn respace(arena: Allocator, text: []const u8, separator: []const u8, spaced: []const u8) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var at: usize = 0;
    while (at < text.len) {
        const mark = skipSpace(text, at);
        if (std.mem.startsWith(u8, text[mark..], separator)) {
            try out.appendSlice(arena, spaced);
            at = skipSpace(text, mark + separator.len);
        } else {
            try out.append(arena, text[at]);
            at += 1;
        }
    }
    return out.items;
}

pub fn canonical(arena: Allocator, label: []const u8) Allocator.Error![]const u8 {
    const commas = try respace(arena, label, ",", ", ");
    const dots = try respace(arena, commas, "..", "..");
    return std.mem.trim(u8, dots, " \t\n");
}

fn replaceAll(arena: Allocator, text: []const u8, from: []const u8, to: []const u8) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var at: usize = 0;
    while (at < text.len) {
        if (std.mem.startsWith(u8, text[at..], from)) {
            try out.appendSlice(arena, to);
            at += from.len;
        } else {
            try out.append(arena, text[at]);
            at += 1;
        }
    }
    return out.items;
}

pub fn unescape(arena: Allocator, label: []const u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var at: usize = 0;
    while (at < label.len) {
        if (label[at] == '\\' and at + hex_escape_len <= label.len and std.ascii.isHex(label[at + 1]) and std.ascii.isHex(label[at + 2])) {
            try out.append(arena, std.fmt.parseInt(u8, label[at + 1 .. at + hex_escape_len], 16) catch unreachable);
            at += hex_escape_len;
            continue;
        }
        try out.append(arena, label[at]);
        at += 1;
    }
    const quotes = try replaceAll(arena, out.items, "\\\"", "\"");
    return replaceAll(arena, quotes, "\\\\", "\\");
}

fn hexWord(word: []const u8) ?i32 {
    if (word.len == 0 or word.len > hex_word_max) return null;
    for (word) |byte| {
        if (!std.ascii.isHex(byte)) return null;
    }
    return @bitCast(std.fmt.parseInt(u32, word, 16) catch return null);
}

pub fn fromHex(arena: Allocator, label: []const u8) Allocator.Error!?[]const u8 {
    var out: std.Io.Writer.Allocating = .init(arena);
    var words = std.mem.splitSequence(u8, label, ", ");
    var first = true;
    while (words.next()) |word| {
        if (!first) out.writer.writeAll(", ") catch return error.OutOfMemory;
        first = false;
        const split = std.mem.indexOf(u8, word, "..");
        const low = hexWord(word[0 .. split orelse word.len]) orelse return null;
        out.writer.print("{d}", .{low}) catch return error.OutOfMemory;
        if (split) |at| {
            const high = hexWord(word[at + 2 ..]) orelse return null;
            out.writer.print("..{d}", .{high}) catch return error.OutOfMemory;
        }
    }
    return out.written();
}

pub fn looksNumeric(label: []const u8) bool {
    var at: usize = 0;
    if (at < label.len and label[at] == '-') at += 1;
    if (at >= label.len or !std.ascii.isDigit(label[at])) return false;
    for (label[at + 1 ..]) |byte| {
        if (!std.ascii.isDigit(byte) and byte != '-' and byte != ' ' and byte != ',' and byte != '.') return false;
    }
    return true;
}

fn renderNumeric(writer: *std.Io.Writer, range: Range) std.Io.Writer.Error!bool {
    if (range.isSingle()) {
        try writer.print("{d}", .{range.low});
    } else if (range.isClosed()) {
        const adjacent = @as(i64, range.high) == @as(i64, range.low) + 1;
        try writer.print("{d}{s}{d}", .{ range.low, if (adjacent) ", " else "..", range.high });
    } else if (range.low_bound == .inclusive and range.high_bound == .unbounded) {
        if (range.high != std.math.maxInt(i32)) return false;
        try writer.print("{d}..", .{range.low});
    } else if (range.low_bound == .unbounded and range.high_bound == .inclusive) {
        if (range.low != std.math.minInt(i32)) return false;
        try writer.print("..{d}", .{range.high});
    } else {
        return false;
    }
    return true;
}

fn isBlank(text: []const u8) bool {
    for (text) |byte| {
        if (std.mem.indexOfScalar(u8, &dart_trimmed, byte) == null) return false;
    }
    return true;
}

pub const Verdict = enum { none, bool_agree, bool_disagree, error_agree, error_disagree, string_agree, string_disagree, numeric_agree, numeric_disagree };

pub fn judge(arena: Allocator, label: []const u8, displayed: []const Range, pool: []const []const u8) Allocator.Error!Verdict {
    var want = try canonical(arena, label);
    if (std.mem.eql(u8, want, default_label)) {
        want = "";
    } else if (std.mem.endsWith(u8, want, default_suffix)) {
        want = want[0 .. want.len - default_suffix.len];
    }
    if (displayed.len == 0) return .none;
    const wants_set = std.mem.eql(u8, want, "True") or std.mem.eql(u8, want, "Error");
    const wants_clear = std.mem.eql(u8, want, "False") or std.mem.eql(u8, want, "No Error");
    if (wants_set or wants_clear) {
        const boolean = std.mem.eql(u8, want, "True") or std.mem.eql(u8, want, "False");
        var agrees = false;
        if (displayed.len == 1) {
            const entry = displayed[0];
            const sentinel = wants_clear and entry.low_bound == .unbounded and entry.high_bound == .inclusive;
            agrees = sentinel or (entry.isSingle() and entry.low == @intFromBool(wants_set));
        }
        if (boolean) return if (agrees) .bool_agree else .bool_disagree;
        return if (agrees) .error_agree else .error_disagree;
    }
    var rendered: std.Io.Writer.Allocating = .init(arena);
    const out = &rendered.writer;
    if (pool.len != 0) {
        var blank = true;
        for (displayed, 0..) |range, i| {
            if (!range.isSingle() or range.low < 0 or range.low >= pool.len) return .none;
            const value = pool[@intCast(range.low)];
            blank = blank and isBlank(value);
            out.print("{s}\"{s}\"", .{ if (i == 0) "" else ", ", value }) catch return error.OutOfMemory;
        }
        if (std.mem.eql(u8, rendered.written(), want) or std.mem.eql(u8, rendered.written(), try unescape(arena, want))) return .string_agree;
        return if (blank) .none else .string_disagree;
    }
    for (displayed, 0..) |range, i| {
        if (i != 0) out.writeAll(", ") catch return error.OutOfMemory;
        if (!(renderNumeric(out, range) catch return error.OutOfMemory)) return .none;
    }
    if (std.mem.eql(u8, rendered.written(), want)) return .numeric_agree;
    if (try fromHex(arena, want)) |decimal| {
        if (std.mem.eql(u8, rendered.written(), decimal)) return .numeric_agree;
    }
    return if (looksNumeric(want)) .numeric_disagree else .none;
}

fn bump(row: *Row, verdict: Verdict) void {
    const key: Key = switch (verdict) {
        .none => return,
        .bool_agree => .bool_agree,
        .bool_disagree => .bool_disagree,
        .error_agree => .error_agree,
        .error_disagree => .error_disagree,
        .string_agree => .string_agree,
        .string_disagree => .string_disagree,
        .numeric_agree => .numeric_agree,
        .numeric_disagree => .numeric_disagree,
    };
    row.getPtr(key).* += 1;
}

pub fn reachability(ranges: []const Range, frame_count: u32, fallback: u32, row: *Row) void {
    for (ranges) |range| {
        if (range.frame >= frame_count) row.getPtr(.frame_out_of_range).* += 1;
    }
    for (0..frame_count) |frame| {
        if (frame == fallback) continue;
        for (ranges) |range| {
            if (range.frame == frame) break;
        } else row.getPtr(.frame_unreachable).* += 1;
    }
}

fn lessBySection(sections: []const t.SectionId, a: usize, b: usize) bool {
    return @backingInt(sections[a]) < @backingInt(sections[b]);
}

fn statedCounts(arena: Allocator, doc: *const lw.Doc) Allocator.Error!std.AutoHashMapUnmanaged(u32, u32) {
    const tables = &doc.tables;
    const heaps = tables.heap;
    const records = tables.span;
    const objects = tables.object;
    var stated: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    const order = try arena.alloc(usize, heaps.len);
    for (order, 0..) |*slot, heap_row| slot.* = heap_row;
    std.mem.sort(usize, order, heaps.items(.section), lessBySection);
    for (order) |heap_row| {
        const first = heaps.items(.spans_first)[heap_row];
        for (first..first + heaps.items(.spans_count)[heap_row]) |i| {
            if (records.items(.kind)[i] != .attribute or records.items(.id)[i] != heap.RawId.select_nright_type.raw()) continue;
            const width = records.items(.width)[i];
            if (!spans.isScalar(width) and width != .counted) continue;
            const owner = records.items(.object)[i];
            if (owner == .none) continue;
            const object: usize = @intCast(@backingInt(owner));
            if (objects.items(.class_code)[object] != heap.BdClass.case_structure.code()) continue;
            const entry = try stated.getOrPut(arena, objects.items(.oid)[object]);
            if (!entry.found_existing) entry.value_ptr.* = records.items(.value)[i];
        }
    }
    return stated;
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    var arena_state: std.heap.ArenaAllocator = .init(vi.gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const stated = try statedCounts(arena, doc);
    const heaps = tables.heap;
    const objects = tables.object;
    const frames = tables.bd_frames;
    const stored = tables.selector_range;
    const details = tables.object_detail;
    for (heaps.items(.kind), heaps.items(.objects_first), heaps.items(.objects_count)) |kind, objects_first, objects_count| {
        if (kind != .block_diagram) continue;
        const objects_end = objects_first + objects_count;
        for (objects_first..objects_end) |object| {
            if (objects.items(.class_code)[object] != heap.BdClass.case_structure.code()) continue;
            const payload: usize = @intCast(objects.items(.payload)[object]);
            const ranges_count = frames.items(.selector_ranges_count)[payload];
            if (ranges_count == 0) continue;
            const ranges_first = frames.items(.selector_ranges_first)[payload];
            const ranges = try arena.alloc(Range, ranges_count);
            for (ranges, ranges_first..) |*range, at| {
                range.* = .{
                    .low = stored.items(.low)[at],
                    .high = stored.items(.high)[at],
                    .low_bound = @fromBackingInt(stored.items(.low_bound)[at]),
                    .high_bound = @fromBackingInt(stored.items(.high_bound)[at]),
                    .frame = stored.items(.frame)[at],
                };
            }
            if (stated.get(objects.items(.oid)[object])) |count| {
                if (count != ranges_count) row.getPtr(.count_disagree).* += 1;
            }
            var frame_count: u32 = 0;
            var label: ?[]const u8 = null;
            for (object + 1..objects_end) |child| {
                if (objects.items(.offset)[child] >= objects.items(.end)[object]) break;
                if (@backingInt(objects.items(.parent)[child]) != @as(i64, @intCast(object))) continue;
                const class = objects.items(.class_code)[child];
                if (class == heap.BdClass.frame.code()) frame_count += 1;
                if (class != heap.BdClass.case_selector_label.code() or label != null) continue;
                const detail = objects.items(.detail)[child];
                if (detail == .none) continue;
                const at: usize = @intCast(@backingInt(detail));
                if (details.items(.present)[at].label) label = doc.text(details.items(.label_at)[at], details.items(.label_len)[at]);
            }
            const present = frames.items(.present)[payload];
            const fallback = if (present.default_frame) frames.items(.default_frame)[payload] else first_frame_is_default;
            reachability(ranges, frame_count, fallback, row);
            const visible = (if (present.d_idx) frames.items(.d_idx)[payload] else 0) & visible_frame_mask;
            var displayed: std.ArrayList(Range) = .empty;
            for (ranges) |range| {
                if (range.frame == visible) try displayed.append(arena, range);
            }
            const strings_first = frames.items(.selector_strings_first)[payload];
            const pool = try arena.alloc([]const u8, frames.items(.selector_strings_count)[payload]);
            for (pool, strings_first..) |*text, at| text.* = doc.text(tables.selector_string.items(.text_at)[at], tables.selector_string.items(.text_len)[at]);
            bump(row, try judge(arena, label orelse continue, displayed.items, pool));
        }
    }
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    try common.pin(Key, report, name, paths, rows, &violations);
    const sums = common.sum(Key, rows);
    for (agreements) |key| {
        if (sums.get(key) == 0) report.fail(name, null, "{t}: expected some, actual 0", .{key});
    }
}

test canonical {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    try std.testing.expectEqualStrings("1, 2..5, 7", try canonical(arena, " 1 ,2 .. 5,\t7\n"));
    try std.testing.expectEqualStrings("\"a b\", Default", try canonical(arena, "\"a b\"  ,Default"));
    try std.testing.expectEqualStrings("a . b", try canonical(arena, "a . b"));
}

test unescape {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    try std.testing.expectEqualStrings("a\tb\"c\\d", try unescape(arena, "a\\09b\\\"c\\\\d"));
    try std.testing.expectEqualStrings("\\A", try unescape(arena, "\\\\41"));
    try std.testing.expectEqualStrings("\\4", try unescape(arena, "\\4"));
    try std.testing.expectEqualStrings("\\+1", try unescape(arena, "\\+1"));
}

test fromHex {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    try std.testing.expectEqualStrings("16, -1..255", (try fromHex(arena, "10, FFFFFFFF..ff")).?);
    try std.testing.expectEqual(null, try fromHex(arena, "10, 1..2..3"));
    try std.testing.expectEqual(null, try fromHex(arena, "123456789"));
    try std.testing.expectEqual(null, try fromHex(arena, "1.."));
    try std.testing.expectEqual(null, try fromHex(arena, ""));
    try std.testing.expectEqual(null, try fromHex(arena, "+1"));
}

test looksNumeric {
    try std.testing.expect(looksNumeric("-1, 2..3"));
    try std.testing.expect(looksNumeric("7"));
    try std.testing.expect(!looksNumeric("-"));
    try std.testing.expect(!looksNumeric("a1"));
    try std.testing.expect(!looksNumeric("1a"));
    try std.testing.expect(!looksNumeric(""));
}

fn single(value: i32, frame: u32) Range {
    return .{ .low = value, .high = value, .low_bound = .single, .high_bound = .single, .frame = frame };
}

test judge {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const one = [_]Range{single(1, 0)};
    const zero = [_]Range{single(0, 0)};
    const rest = [_]Range{.{ .low = std.math.minInt(i32), .high = 0, .low_bound = .unbounded, .high_bound = .inclusive, .frame = 0 }};
    try std.testing.expectEqual(.none, try judge(arena, "True", &.{}, &.{}));
    try std.testing.expectEqual(.bool_agree, try judge(arena, "True", &one, &.{}));
    try std.testing.expectEqual(.bool_disagree, try judge(arena, "True", &zero, &.{}));
    try std.testing.expectEqual(.bool_agree, try judge(arena, "False, Default", &zero, &.{}));
    try std.testing.expectEqual(.bool_agree, try judge(arena, "False", &rest, &.{}));
    try std.testing.expectEqual(.bool_disagree, try judge(arena, "True", &rest, &.{}));
    try std.testing.expectEqual(.error_agree, try judge(arena, "Error", &one, &.{}));
    try std.testing.expectEqual(.error_disagree, try judge(arena, "No Error", &one, &.{}));
    try std.testing.expectEqual(.error_disagree, try judge(arena, "Error", &.{ single(1, 0), single(2, 0) }, &.{}));

    const pool = [_][]const u8{ "idle", "a\tb", " " };
    try std.testing.expectEqual(.string_agree, try judge(arena, "\"idle\" , \"a\\09b\"", &.{ single(0, 0), single(1, 0) }, &pool));
    try std.testing.expectEqual(.string_disagree, try judge(arena, "\"run\"", &zero, &pool));
    try std.testing.expectEqual(.none, try judge(arena, "\"run\"", &.{single(2, 0)}, &pool));
    try std.testing.expectEqual(.none, try judge(arena, "\"idle\"", &.{single(3, 0)}, &pool));
    try std.testing.expectEqual(.none, try judge(arena, "\"idle\"", &rest, &pool));

    const closed = [_]Range{ single(-3, 0), .{ .low = 4, .high = 5, .low_bound = .inclusive, .high_bound = .inclusive, .frame = 0 }, .{ .low = 16, .high = 255, .low_bound = .inclusive, .high_bound = .inclusive, .frame = 0 } };
    try std.testing.expectEqual(.numeric_agree, try judge(arena, "-3, 4, 5, 16..255", &closed, &.{}));
    try std.testing.expectEqual(.numeric_disagree, try judge(arena, "-3, 4, 5, 16..254", &closed, &.{}));
    try std.testing.expectEqual(.numeric_agree, try judge(arena, "10..FF", &.{closed[2]}, &.{}));
    try std.testing.expectEqual(.none, try judge(arena, "Sunday", &.{closed[2]}, &.{}));
    const open_high = [_]Range{.{ .low = 7, .high = std.math.maxInt(i32), .low_bound = .inclusive, .high_bound = .unbounded, .frame = 0 }};
    try std.testing.expectEqual(.numeric_agree, try judge(arena, "7..", &open_high, &.{}));
    try std.testing.expectEqual(.numeric_agree, try judge(arena, "..0", &rest, &.{}));
    const unrendered = [_]Range{.{ .low = 7, .high = 9, .low_bound = .inclusive, .high_bound = .unbounded, .frame = 0 }};
    try std.testing.expectEqual(.none, try judge(arena, "7..", &unrendered, &.{}));
    const unnamed = [_]Range{.{ .low = 7, .high = 9, .low_bound = @fromBackingInt(2), .high_bound = .inclusive, .frame = 0 }};
    try std.testing.expectEqual(.none, try judge(arena, "7..9", &unnamed, &.{}));
}

test reachability {
    var row: Row = empty;
    reachability(&.{ single(0, 0), single(1, 2) }, 3, 1, &row);
    try std.testing.expectEqual(empty, row);
    reachability(&.{ single(0, 0), single(1, 3) }, 3, 1, &row);
    try std.testing.expectEqual(1, row.get(.frame_out_of_range));
    try std.testing.expectEqual(1, row.get(.frame_unreachable));
    reachability(&.{single(0, 1)}, 3, first_frame_is_default, &row);
    try std.testing.expectEqual(2, row.get(.frame_unreachable));
}
