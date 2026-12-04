const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const cat = @import("heap_catalogue.zig");
const Ctx = graph.Ctx;
const class = graph.class;
const Shape = rows.Shape;
const Form = rows.Form;
const gpa = doc_file.gpa;
const none = rows.none;

pub const Kind = enum(u32) { other, for_loop, while_loop, case, stacked_sequence, flat_sequence, disable, event, timed_loop, in_place, math_script };

pub const Bound = enum(u8) { single, inclusive, open };
pub const TextForm = enum(u16) { number, text, packed_text };

pub const no_default_frame = 255;
pub const first_frame_default = 0;
pub const shown_mask = 0x7fffffff;
pub const frame_disabled = 1;

const disabled_label = "disabled";

const entry_group = 0x19;
const entry_depth = 2;

const range_attr = struct {
    const low = 0x01f;
    const high = 0x020;
    const low_bound = 0x021;
    const high_bound = 0x022;
    const frame = 0x023;
};

const bound_code = struct {
    const single = 0;
    const inclusive = 1;
    const open = 3;
};

const text_record_head = 3;

pub fn kindOf(code: u16) ?Kind {
    return switch (code) {
        class.for_loop => .for_loop,
        class.while_loop => .while_loop,
        class.case_structure => .case,
        class.stacked_sequence => .stacked_sequence,
        class.flat_sequence => .flat_sequence,
        class.disable_structure => .disable,
        class.event_structure => .event,
        class.timed_loop => .timed_loop,
        class.in_place => .in_place,
        class.math_script => .math_script,
        else => null,
    };
}

pub fn boundOf(code: u32) ?Bound {
    return switch (code) {
        bound_code.single => .single,
        bound_code.inclusive => .inclusive,
        bound_code.open => .open,
        else => null,
    };
}

pub const Selector = struct { low: i32, high: i32, low_bound: u32, high_bound: u32, frame: u32 };

pub const Out = struct {
    structures: std.ArrayList(rows.Structure) = .empty,
    frames: std.ArrayList(rows.Frame) = .empty,
    ranges: std.ArrayList(rows.CaseRange) = .empty,
    structure_of: []u32 = &.{},
    frame_of: []u32 = &.{},
    unknown_bounds: u32 = 0,

    pub fn deinit(o: *Out) void {
        o.structures.deinit(gpa);
        o.frames.deinit(gpa);
        o.ranges.deinit(gpa);
        gpa.free(o.structure_of);
        gpa.free(o.frame_of);
    }
};

fn signedAt(value: u32, width: u32) i32 {
    return switch (width) {
        1 => @as(i8, @bitCast(@as(u8, @truncate(value)))),
        2 => @as(i16, @bitCast(@as(u16, @truncate(value)))),
        3 => @as(i32, @as(i24, @bitCast(@as(u24, @truncate(value))))),
        else => @bitCast(value),
    };
}

pub fn selectors(c: *const Ctx, list: u32, out: *std.ArrayList(Selector)) error{OutOfMemory}!void {
    const records = c.records;
    const end = records[list].end;
    var depth: u32 = 1;
    var closes: [64]u32 = undefined;
    var open_entry = false;
    var cur: Selector = .{ .low = 0, .high = 0, .low_bound = 0, .high_bound = 0, .frame = 0 };
    var i = list + 1;
    while (i < end) {
        while (depth > 1 and closes[depth - 2] <= i) {
            depth -= 1;
            if (open_entry and depth == 1) {
                try out.append(gpa, cur);
                open_entry = false;
            }
        }
        const rec = records[i];
        switch (@as(Shape, @fromBackingInt(rec.shape))) {
            .object => {
                i = rec.end;
                continue;
            },
            .list => {
                if (depth - 1 < closes.len) {
                    closes[depth - 1] = rec.end;
                    depth += 1;
                    if (@as(u8, @truncate(rec.id)) == entry_group and depth == entry_depth) {
                        open_entry = true;
                        cur = .{ .low = 0, .high = 0, .low_bound = 0, .high_bound = 0, .frame = 0 };
                    }
                }
            },
            .number => {
                if (open_entry) {
                    const form: Form = @bitCast(rec.form);
                    const v: u32 = if (form.flag_set) 1 else rec.value;
                    switch (rec.id) {
                        range_attr.low => cur.low = signedAt(v, rec.extent),
                        range_attr.high => cur.high = signedAt(v, rec.extent),
                        range_attr.low_bound => cur.low_bound = v,
                        range_attr.high_bound => cur.high_bound = v,
                        range_attr.frame => cur.frame = v,
                        else => {},
                    }
                }
            },
            else => {},
        }
        i += 1;
    }
    while (depth > 1) {
        depth -= 1;
        if (open_entry and depth == 1) {
            try out.append(gpa, cur);
            open_entry = false;
        }
    }
}

pub const PoolString = struct { span: rows.Span, packed_value: u32, is_span: bool };

pub fn poolStrings(c: *const Ctx, list: u32, out: *std.ArrayList(PoolString)) error{OutOfMemory}!void {
    const records = c.records;
    const end = records[list].end;
    var i = list + 1;
    while (i < end) : (i += 1) {
        const rec = records[i];
        switch (@as(Shape, @fromBackingInt(rec.shape))) {
            .object => {
                i = rec.end - 1;
            },
            .bytes => {
                const form: Form = @bitCast(rec.form);
                if (!form.opcode) continue;
                if (form.long_length or rec.extent + text_record_head > std.math.maxInt(u8)) continue;
                try out.append(gpa, .{ .span = .{ .at = rec.value, .len = rec.extent }, .packed_value = 0, .is_span = true });
            },
            .number => {
                const form: Form = @bitCast(rec.form);
                const v: u32 = if (form.flag_set) 1 else rec.value;
                try out.append(gpa, .{ .span = .empty, .packed_value = v, .is_span = false });
            },
            else => {},
        }
    }
}

pub fn framesOf(c: *const Ctx, r: u32, list: *std.ArrayList(u32)) error{OutOfMemory}!void {
    list.clearRetainingCapacity();
    var it = c.children(r);
    while (it.next()) |k| {
        if (c.code(k) == class.frame) try list.append(gpa, k);
    }
    if (c.code(r) != class.flat_sequence) return;
    it = c.children(r);
    while (it.next()) |s| {
        if (c.code(s) != class.sequence_frame) continue;
        var inner = c.children(s);
        while (inner.next()) |k| {
            if (c.code(k) == class.frame) try list.append(gpa, k);
        }
    }
}

const Label = struct { label: rows.Span = .empty, short: u32 = 0 };

fn selectorLabel(c: *const Ctx, r: u32) Label {
    var it = c.children(r);
    while (it.next()) |k| {
        if (c.code(k) != class.case_selector_label) continue;
        if (c.objects[k].label.len != 0) return .{ .label = c.trimmedLabelSpan(k) };
        return .{ .short = c.objects[k].short_text };
    }
    return .{};
}

pub fn showsDisabled(c: *const Ctx, r: u32) bool {
    if (c.code(r) != class.disable_structure) return false;
    var it = c.children(r);
    while (it.next()) |k| if (c.code(k) == class.case_selector_label) return std.ascii.eqlIgnoreCase(c.trimmedLabel(k), disabled_label);
    return false;
}

pub fn build(c: *const Ctx) error{OutOfMemory}!Out {
    var o: Out = .{};
    errdefer o.deinit();
    o.structure_of = try gpa.alloc(u32, c.objects.len);
    @memset(o.structure_of, none);
    o.frame_of = try gpa.alloc(u32, c.objects.len);
    @memset(o.frame_of, none);
    var frames: std.ArrayList(u32) = .empty;
    defer frames.deinit(gpa);
    var sel: std.ArrayList(Selector) = .empty;
    defer sel.deinit(gpa);
    var strings: std.ArrayList(PoolString) = .empty;
    defer strings.deinit(gpa);
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (!c.isDiagram(r)) continue;
        const kind = kindOf(obj.class_code) orelse continue;
        try framesOf(c, r, &frames);
        const srow: u32 = @intCast(o.structures.items.len);
        o.structure_of[r] = srow;
        const first: u32 = @intCast(o.frames.items.len);
        const f = c.facts[r];
        sel.clearRetainingCapacity();
        strings.clearRetainingCapacity();
        if (f.selector_ranges != none) try selectors(c, f.selector_ranges, &sel);
        if (f.selector_strings != none) try poolStrings(c, f.selector_strings, &strings);
        for (frames.items, 0..) |fr, k| {
            const ranges_first: u32 = @intCast(o.ranges.items.len);
            for (sel.items, 0..) |s, order| {
                if (s.frame != k) continue;
                const lb = boundOf(s.low_bound);
                const hb = boundOf(s.high_bound);
                if (lb == null or hb == null) o.unknown_bounds += 1;
                var row: rows.CaseRange = .{ .low = s.low, .high = s.high, .low_bound = @backingInt(lb orelse .single), .high_bound = @backingInt(hb orelse .single), .text_form = @backingInt(TextForm.number), .text = .empty, .high_text = .empty, .order = @intCast(order) };
                if (strings.items.len != 0) {
                    row.text_form = @backingInt(TextForm.text);
                    if (s.low >= 0 and s.low < strings.items.len) {
                        const str = strings.items[@intCast(s.low)];
                        if (str.is_span) {
                            row.text = str.span;
                            if (s.high != s.low and s.high >= 0 and s.high < strings.items.len) {
                                const high = strings.items[@intCast(s.high)];
                                if (high.is_span) row.high_text = high.span;
                            }
                        } else {
                            row.text_form = @backingInt(TextForm.packed_text);
                            row.low = @bitCast(str.packed_value);
                        }
                    }
                }
                try o.ranges.append(gpa, row);
            }
            o.frame_of[fr] = @intCast(o.frames.items.len);
            try o.frames.append(gpa, .{ .object = fr, .structure = srow, .index = @intCast(k), .ranges_first = ranges_first, .ranges_count = @as(u32, @intCast(o.ranges.items.len)) - ranges_first });
        }
        const n: u32 = @intCast(frames.items.len);
        const selector = selectorLabel(c, r);
        var shown: u32 = none;
        if (graph.isFramed(obj.class_code)) {
            const idx = (f.d_idx orelse 0) & shown_mask;
            if (idx < n) shown = first + idx;
        } else if (n == 1) {
            shown = first;
        }
        if (shown != none and kind == .disable and showsDisabled(c, r)) o.frames.items[shown].flags = frame_disabled;
        var default_frame: u32 = none;
        if (kind == .case) {
            const d = f.select_default orelse first_frame_default;
            if (d != no_default_frame and d < n) default_frame = first + d;
        }
        try o.structures.append(gpa, .{ .object = r, .kind = @backingInt(kind), .frames_first = first, .frames_count = n, .shown = shown, .default_frame = default_frame, .label = selector.label, .label_short = selector.short });
    }
    for (c.objects, 0..) |obj, ri| {
        if (!c.isDiagram(@intCast(ri)) or obj.parent != none) continue;
        var it = c.children(@intCast(ri));
        while (it.next()) |k| {
            if (c.objects[k].role != @backingInt(cat.Role.frame) or o.frame_of[k] != none) continue;
            o.frame_of[k] = @intCast(o.frames.items.len);
            try o.frames.append(gpa, .{ .object = k, .structure = none, .index = 0, .ranges_first = @intCast(o.ranges.items.len), .ranges_count = 0 });
            break;
        }
    }
    return o;
}
