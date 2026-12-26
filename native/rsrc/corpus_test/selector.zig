const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const std = @import("std");
const Ctx = law.Ctx;

const label_len = 512;
const max_ranges = 64;
const hex_digits = 8;
const default_suffix = ", Default";
const default_word = "Default";

const Buffer = struct {
    bytes: [label_len]u8 = undefined,
    len: usize = 0,

    fn slice(b: *const Buffer) []const u8 {
        return b.bytes[0..b.len];
    }

    fn add(b: *Buffer, text: []const u8) void {
        const n = @min(text.len, label_len - b.len);
        @memcpy(b.bytes[b.len..][0..n], text[0..n]);
        b.len += n;
    }

    fn print(b: *Buffer, comptime format: []const u8, args: anytype) void {
        const written = std.mem.print(b.bytes[b.len..], format, args) catch return;
        b.len += written.len;
    }

    fn trimEnd(b: *Buffer) void {
        while (b.len > 0 and isSpace(b.bytes[b.len - 1])) b.len -= 1;
    }
};

fn isSpace(ch: u8) bool {
    return ch == ' ' or ch == '\t' or ch == '\r' or ch == '\n';
}

fn canonical(in: []const u8, out: *Buffer) void {
    var i: usize = 0;
    while (i < in.len) {
        if (in[i] == ',') {
            out.trimEnd();
            out.add(", ");
            i += 1;
            while (i < in.len and isSpace(in[i])) i += 1;
        } else if (in[i] == '.' and i + 1 < in.len and in[i + 1] == '.') {
            out.trimEnd();
            out.add("..");
            i += 2;
            while (i < in.len and isSpace(in[i])) i += 1;
        } else {
            out.add(in[i .. i + 1]);
            i += 1;
        }
    }
    out.trimEnd();
    var lead: usize = 0;
    while (lead < out.len and isSpace(out.bytes[lead])) lead += 1;
    std.mem.copyForwards(u8, out.bytes[0 .. out.len - lead], out.bytes[lead..out.len]);
    out.len -= lead;
}

fn unescape(in: []const u8, out: *Buffer) void {
    var a: Buffer = .{};
    var i: usize = 0;
    while (i < in.len) {
        if (in[i] == '\\' and i + 2 < in.len and std.ascii.isHex(in[i + 1]) and std.ascii.isHex(in[i + 2])) {
            // zlinter-disable-next-line no_swallow_error - both digits are hex, checked above
            a.add(&.{std.fmt.parseInt(u8, in[i + 1 .. i + 3], 16) catch unreachable});
            i += 3;
        } else {
            a.add(in[i .. i + 1]);
            i += 1;
        }
    }
    var b: Buffer = .{};
    i = 0;
    while (i < a.len) {
        if (a.bytes[i] == '\\' and i + 1 < a.len and a.bytes[i + 1] == '"') {
            b.add("\"");
            i += 2;
        } else {
            b.add(a.bytes[i .. i + 1]);
            i += 1;
        }
    }
    i = 0;
    while (i < b.len) {
        if (b.bytes[i] == '\\' and i + 1 < b.len and b.bytes[i + 1] == '\\') {
            out.add("\\");
            i += 2;
        } else {
            out.add(b.bytes[i .. i + 1]);
            i += 1;
        }
    }
}

fn hexWord(text: []const u8) ?i32 {
    if (text.len == 0 or text.len > hex_digits) return null;
    const v = std.fmt.parseInt(u32, text, 16) catch return null;
    return @bitCast(v);
}

fn fromHex(in: []const u8, out: *Buffer) bool {
    var words = std.mem.splitSequence(u8, in, ", ");
    var first = true;
    while (words.next()) |w| {
        if (!first) out.add(", ");
        first = false;
        if (std.mem.find(u8, w, "..")) |dots| {
            const lo = hexWord(w[0..dots]) orelse return false;
            const hi = hexWord(w[dots + 2 ..]) orelse return false;
            out.print("{d}..{d}", .{ lo, hi });
        } else {
            out.print("{d}", .{hexWord(w) orelse return false});
        }
    }
    return true;
}

fn numericLabel(s: []const u8) bool {
    var at: usize = 0;
    if (at < s.len and s[at] == '-') at += 1;
    if (at >= s.len or !std.ascii.isDigit(s[at])) return false;
    for (s[at..]) |ch| {
        if (!(std.ascii.isDigit(ch) or ch == '-' or ch == ' ' or ch == ',' or ch == '.')) return false;
    }
    return true;
}

fn renderNumber(r: lw.Derived.CaseRange, out: *Buffer) bool {
    if (r.low_bound == .single) {
        out.print("{d}", .{r.low});
    } else if (r.low_bound == .inclusive and r.high_bound == .inclusive) {
        if (@as(i64, r.high) == @as(i64, r.low) + 1) out.print("{d}, {d}", .{ r.low, r.high }) else out.print("{d}..{d}", .{ r.low, r.high });
    } else if (r.low_bound == .inclusive and r.high_bound == .open and r.high == std.math.maxInt(i32)) {
        out.print("{d}..", .{r.low});
    } else if (r.low_bound == .open and r.high_bound == .inclusive and r.low == std.math.minInt(i32)) {
        out.print("..{d}", .{r.high});
    } else return false;
    return true;
}

fn lessOrder(_: void, a: lw.Derived.CaseRange, b: lw.Derived.CaseRange) bool {
    return a.order < b.order;
}

fn labelsMatch(ctx: *Ctx) void {
    const frames = ctx.rows(lw.Derived.Frame);
    const all = ctx.rows(lw.Derived.CaseRange);
    for (ctx.rows(lw.Derived.Structure), 0..) |s, i| {
        if (s.kind != .case or s.shown == .none) continue;
        const shown = s.shown.unwrap().?.at(frames);
        if (shown.ranges.count == 0 or shown.ranges.count > max_ranges) continue;
        var raw: Buffer = .{};
        if (s.label.len == 0) continue;
        raw.add(ctx.bytes(s.label));
        var want: Buffer = .{};
        canonical(raw.slice(), &want);
        if (std.mem.eql(u8, want.slice(), default_word)) {
            want.len = 0;
        } else if (std.mem.endsWith(u8, want.slice(), default_suffix)) want.len -= default_suffix.len;
        var ranges: [max_ranges]lw.Derived.CaseRange = undefined;
        const n = shown.ranges.count;
        @memcpy(ranges[0..n], shown.ranges.slice(all));
        std.mem.sort(lw.Derived.CaseRange, ranges[0..n], {}, lessOrder);
        const w = want.slice();
        const is_true = std.mem.eql(u8, w, "True");
        const is_false = std.mem.eql(u8, w, "False");
        const is_error = std.mem.eql(u8, w, "Error");
        const is_ok = std.mem.eql(u8, w, "No Error");
        var quoted: [label_len]u8 = undefined;
        if (is_true or is_false or is_error or is_ok) {
            const set = is_true or is_error;
            const agrees = n == 1 and ((!set and ranges[0].low_bound == .open and ranges[0].high_bound == .inclusive) or
                (ranges[0].low_bound == .single and ranges[0].low == @intFromBool(set)));
            if (!agrees) ctx.fail(.structure, i, "label \"{s}\" over {d} ranges from {d}", .{ law.quote(&quoted, w), n, ranges[0].low });
            continue;
        }
        var texts = false;
        for (ranges[0..n]) |r| texts = texts or r.text_form != .number;
        var got: Buffer = .{};
        var blank = true;
        const renderable = for (ranges[0..n], 0..) |r, k| {
            if (k > 0) got.add(", ");
            if (texts) {
                if (r.text_form == .number or r.high_text.len != 0) break false;
                var v: Buffer = .{};
                v.add(ctx.bytes(r.text));
                for (v.slice()) |ch| blank = blank and isSpace(ch);
                got.add("\"");
                got.add(v.slice());
                got.add("\"");
            } else if (!renderNumber(r, &got)) break false;
        } else true;
        if (!renderable) continue;
        var alt: Buffer = .{};
        var shown_text: [label_len]u8 = undefined;
        if (texts) {
            unescape(w, &alt);
            if (!blank and !std.mem.eql(u8, got.slice(), w) and !std.mem.eql(u8, got.slice(), alt.slice())) ctx.fail(.structure, i, "label \"{s}\", shown frame's values {s}", .{ law.quote(&quoted, w), law.quote(&shown_text, got.slice()) });
        } else {
            if (!std.mem.eql(u8, got.slice(), w) and !(fromHex(w, &alt) and std.mem.eql(u8, got.slice(), alt.slice())) and numericLabel(w)) ctx.fail(.structure, i, "label \"{s}\", shown frame's values {s}", .{ law.quote(&quoted, w), law.quote(&shown_text, got.slice()) });
        }
    }
}

pub const laws = [_]law.Spec{
    .{ .name = "selector_labels_match", .statement = "the selector values of a case structure's shown frame read as its selector label", .needs = &.{ .structure, .frame, .case_range }, .check = labelsMatch },
};
