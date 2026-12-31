//! DRAFT: The law that the selector label of a case structure shows the values of the frame it shows.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;
const heap = internal.rsrc.heap;

const label_len = 512;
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

/// DRAFT: `in` with one space after each comma, none around each `..` and none at either end.
fn canonical(in: []const u8, out: *Buffer) void {
    var i: usize = 0;
    while (i < in.len and isSpace(in[i])) i += 1;
    while (i < in.len) {
        if (in[i] == ',' or (in[i] == '.' and i + 1 < in.len and in[i + 1] == '.')) {
            out.trimEnd();
            out.add(if (in[i] == ',') ", " else "..");
            i += if (in[i] == ',') 1 else 2;
            while (i < in.len and isSpace(in[i])) i += 1;
        } else {
            out.add(in[i .. i + 1]);
            i += 1;
        }
    }
    out.trimEnd();
}

/// DRAFT: `in` with each `\XX` of two hex digits read as its byte, then each `\"` as `"` and each `\\` as `\`.
fn unescape(in: []const u8, out: *Buffer) void {
    var a: Buffer = .{};
    var i: usize = 0;
    while (i < in.len) {
        if (in[i] == '\\' and i + 2 < in.len and std.ascii.isHex(in[i + 1]) and std.ascii.isHex(in[i + 2])) {
            a.add(&.{std.fmt.parseInt(u8, in[i + 1 .. i + 3], 16) catch return});
            i += 3;
        } else {
            a.add(in[i .. i + 1]);
            i += 1;
        }
    }
    const s = a.slice();
    i = 0;
    while (i < s.len) {
        if (s[i] == '\\' and i + 1 < s.len and (s[i + 1] == '"' or s[i + 1] == '\\')) {
            out.add(s[i + 1 .. i + 2]);
            i += 2;
        } else {
            out.add(s[i .. i + 1]);
            i += 1;
        }
    }
}

fn hexWord(text: []const u8) ?i32 {
    if (text.len == 0 or text.len > hex_digits) return null;
    return @bitCast(std.fmt.parseInt(u32, text, 16) catch return null);
}

/// DRAFT: `in`, values of hex digits as a selector of a radix of 16 shows them, in decimal.
fn fromHex(in: []const u8, out: *Buffer) bool {
    var words = std.mem.splitSequence(u8, in, ", ");
    var first = true;
    while (words.next()) |w| {
        if (!first) out.add(", ");
        first = false;
        if (std.mem.find(u8, w, "..")) |dots| {
            out.print("{d}..{d}", .{ hexWord(w[0..dots]) orelse return false, hexWord(w[dots + 2 ..]) orelse return false });
        } else out.print("{d}", .{hexWord(w) orelse return false});
    }
    return true;
}

fn numericLabel(s: []const u8) bool {
    const at: usize = if (s.len > 0 and s[0] == '-') 1 else 0;
    if (at >= s.len or !std.ascii.isDigit(s[at])) return false;
    for (s[at..]) |ch| {
        if (!std.ascii.isDigit(ch) and ch != '-' and ch != ' ' and ch != ',' and ch != '.') return false;
    }
    return true;
}

fn renderNumber(r: *const lw.tree.CaseRange, out: *Buffer) bool {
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

fn textOf(o: *const lw.tree.Object) []const u8 {
    return switch (o.kind) {
        .label => internal.rsrc.diagram.labelText(o.as.part).items(),
        .part, .picture_item_part => o.as.part.text_rec_field.text.items(),
        .other, .frame, .wire, .node, .primitive, .sub_vi, .variable, .vi_server_reference, .call_library, .property_node, .invoke_node, .structure, .loop, .flat_sequence, .case_structure, .terminal_holder, .terminal, .tunnel, .shift_register, .property_item, .scale, .constant, .control, .dco, .pane, .arrow, .tip_strip, .express_vi_part, .compound_arithmetic, .compound_arithmetic_terminal, .bundle_by_name, .build_array_terminal, .conditional_terminal, .in_place_element_structure, .border_node, .border_node_pair, .root, .panel_root, .connector_pane, .annex, .tab_page, .control_group, .list_item => "",
    };
}

const Labels = struct {
    ctx: *Ctx,

    fn object(s: *Labels, o: *const lw.tree.Object) void {
        if (o.kind == .case_structure) s.check(o);
        for (o.rest.items()) |f| {
            if (f.value.kind == .object) s.object(f.value.as.object);
        }
        heap.eachChild(o, s, object);
    }

    fn check(s: *Labels, o: *const lw.tree.Object) void {
        const c = o.as.case_structure;
        const shown = c.structure.shown orelse return;
        const label = c.structure.selector_label orelse return;
        const ranges = shown.as.frame.ranges.items();
        if (ranges.len == 0) return;
        var want: Buffer = .{};
        canonical(textOf(label), &want);
        if (want.len == 0) return;
        if (std.mem.eql(u8, want.slice(), default_word)) {
            want.len = 0;
        } else if (std.mem.endsWith(u8, want.slice(), default_suffix)) want.len -= default_suffix.len;
        const w = want.slice();
        for ([_][]const u8{ "True", "False", "Error", "No Error" }, [_]bool{ true, false, true, false }) |word, set| {
            if (!std.mem.eql(u8, w, word)) continue;
            const r = ranges[0];
            const agrees = ranges.len == 1 and ((!set and r.low_bound == .open and r.high_bound == .inclusive) or (r.low_bound == .single and r.low == @intFromBool(set)));
            if (!agrees) s.ctx.fail("case structure {d} labeled '{s}' over {d} ranges from {d}", .{ o.oid, w, ranges.len, r.low });
            return;
        }
        const strings = c.select_string_list.items();
        var got: Buffer = .{};
        var blank = true;
        for (ranges, 0..) |r, k| {
            if (k > 0) got.add(", ");
            if (strings.len == 0) {
                if (!renderNumber(r, &got)) return;
                continue;
            }
            if (r.low_bound != .single or r.low < 0 or r.low >= strings.len) return;
            const t = strings[@intCast(r.low)].items();
            for (t) |ch| blank = blank and isSpace(ch);
            got.add("\"");
            got.add(t);
            got.add("\"");
        }
        var alt: Buffer = .{};
        const matches = std.mem.eql(u8, got.slice(), w) or if (strings.len != 0) blk: {
            unescape(w, &alt);
            break :blk blank or std.mem.eql(u8, got.slice(), alt.slice());
        } else (fromHex(w, &alt) and std.mem.eql(u8, got.slice(), alt.slice())) or !numericLabel(w);
        if (!matches) s.ctx.fail("case structure {d} labeled '{s}' shows a frame of values {s}", .{ o.oid, w, got.slice() });
    }
};

fn labelsMatch(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    const root = vi.block_diagram.root orelse return ctx.skip();
    var s: Labels = .{ .ctx = ctx };
    s.object(root);
}

pub const laws = [_]law.Spec{
    .{ .name = "selector_labels_match", .statement = "the selector label of a case structure reads as the values of the frame it shows: True, False, Error or No Error for a boolean or error selector, else the values in order as LabVIEW writes them, strings quoted, Default where the frame is the default", .check = .{ .vi = labelsMatch }, .expect = .{ .documents = 3, .violations = 3, .reason = "case structures whose shown frame's one value is the string of one zero byte, which the label shows as \"\"" } },
};
