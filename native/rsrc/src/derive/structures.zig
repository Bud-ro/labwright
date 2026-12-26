//! DRAFT: Builds `structure`, `frame` and `case_range`: each loop, case structure, sequence and the like of a
//! diagram, its frames, and the selector values that choose each frame.

const cat = @import("../catalog/classes.zig");
const declarations = @import("../declarations.zig");
const lw = @import("../labwright_rsrc.zig");
const ObjectGraph = @import("ObjectGraph.zig");
const schema = @import("../schema.zig");
const std = @import("std");
const none = schema.none;

pub const no_default_frame = 255;
const first_frame_default = 0;
const shown_mask = 0x7fffffff;

const disabled_label = "disabled";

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

fn kindOf(code: cat.DiagramClass) ?lw.Derived.Structure.Kind {
    return switch (code) {
        .for_loop => .@"for",
        .while_loop => .@"while",
        .case_structure => .case,
        .stacked_sequence => .stacked_sequence,
        .flat_sequence => .flat_sequence,
        .disable_structure => .disable,
        .event_structure => .event,
        .timed_loop => .timed_loop,
        .in_place_element_structure => .in_place,
        .math_script_node => .math_script,
        else => null,
    };
}

fn boundOf(code: u32) ?lw.Derived.CaseRange.Bound {
    return switch (code) {
        bound_code.single => .single,
        bound_code.inclusive => .inclusive,
        bound_code.open => .open,
        else => null,
    };
}

const Selector = struct { low: i32, high: i32, low_bound: u32, high_bound: u32, frame: u32 };

pub const Built = struct {
    structures: std.ArrayList(lw.Derived.Structure) = .empty,
    frames: std.ArrayList(lw.Derived.Frame) = .empty,
    ranges: std.ArrayList(lw.Derived.CaseRange) = .empty,
    structure_of: []u32 = &.{},
    frame_of: []u32 = &.{},
    unknown_bounds: u32 = 0,

    pub fn deinit(o: *Built, gpa: std.mem.Allocator) void {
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

fn selectors(c: *const ObjectGraph, list: u32, out: *std.ArrayList(Selector)) error{OutOfMemory}!void {
    const gpa = c.doc.gpa;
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
        switch (rec.shape) {
            .object => {
                i = rec.end;
                continue;
            },
            .list => {
                if (depth - 1 < closes.len) {
                    closes[depth - 1] = rec.end;
                    depth += 1;
                    if (cat.listId(@as(u8, @truncate(rec.id))) == .entry and depth == entry_depth) {
                        open_entry = true;
                        cur = .{ .low = 0, .high = 0, .low_bound = 0, .high_bound = 0, .frame = 0 };
                    }
                }
            },
            .number => {
                if (open_entry) {
                    const v: u32 = if (rec.flags.one) 1 else rec.value;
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

const PoolString = struct { span: lw.Span(.bytes), packed_value: u32, is_span: bool };

fn poolStrings(c: *const ObjectGraph, list: u32, out: *std.ArrayList(PoolString)) error{OutOfMemory}!void {
    const gpa = c.doc.gpa;
    const records = c.records;
    const end = records[list].end;
    var i = list + 1;
    while (i < end) : (i += 1) {
        const rec = records[i];
        switch (rec.shape) {
            .object => {
                i = rec.end - 1;
            },
            .bytes => {
                if (!rec.flags.opcode) continue;
                if (rec.flags.long_length or rec.extent + text_record_head > std.math.maxInt(u8)) continue;
                try out.append(gpa, .{ .span = .{ .at = rec.value, .len = rec.extent }, .packed_value = 0, .is_span = true });
            },
            .number => {
                const v: u32 = if (rec.flags.one) 1 else rec.value;
                try out.append(gpa, .{ .span = .empty, .packed_value = v, .is_span = false });
            },
            else => {},
        }
    }
}

fn framesOf(c: *const ObjectGraph, r: u32, list: *std.ArrayList(u32)) error{OutOfMemory}!void {
    const gpa = c.doc.gpa;
    list.clearRetainingCapacity();
    var it = c.children(r);
    while (it.next()) |k| {
        if (c.class(k) == .frame) try list.append(gpa, k);
    }
    if (c.class(r) != .flat_sequence) return;
    it = c.children(r);
    while (it.next()) |s| {
        if (c.class(s) != .sequence_frame) continue;
        var inner = c.children(s);
        while (inner.next()) |k| {
            if (c.class(k) == .frame) try list.append(gpa, k);
        }
    }
}

fn selectorLabel(c: *const ObjectGraph, r: u32) lw.Span(.text) {
    var it = c.children(r);
    while (it.next()) |k| {
        if (c.class(k) == .case_selector_label) return c.trimmedLabelSpan(k);
    }
    return .empty;
}

pub fn showsDisabled(c: *const ObjectGraph, r: u32) bool {
    if (c.class(r) != .disable_structure) return false;
    var it = c.children(r);
    while (it.next()) |k| if (c.class(k) == .case_selector_label) return std.ascii.eqlIgnoreCase(c.trimmedLabel(k), disabled_label);
    return false;
}

pub fn build(c: *const ObjectGraph) error{OutOfMemory}!Built {
    const gpa = c.doc.gpa;
    var o: Built = .{};
    errdefer o.deinit(gpa);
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
    for (0..c.objects.len) |ri| {
        const r: u32 = @intCast(ri);
        if (!c.isDiagram(r)) continue;
        const kind = kindOf(c.class(r)) orelse continue;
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
                var row: lw.Derived.CaseRange = .{ .low = s.low, .high = s.high, .low_bound = lb orelse .single, .high_bound = hb orelse .single, .text_form = .number, .text = .empty, .high_text = .empty, .order = @intCast(order) };
                if (strings.items.len != 0) {
                    row.text_form = .text;
                    if (s.low >= 0 and s.low < strings.items.len) {
                        const str = strings.items[@intCast(s.low)];
                        if (str.is_span) {
                            row.text = .of(str.span);
                            if (s.high != s.low and s.high >= 0 and s.high < strings.items.len) {
                                const high = strings.items[@intCast(s.high)];
                                if (high.is_span) row.high_text = .of(high.span);
                            }
                        } else {
                            row.text_form = .packed_text;
                            row.low = @bitCast(str.packed_value);
                            row.text = c.packedText(str.packed_value);
                        }
                    }
                }
                try o.ranges.append(gpa, row);
            }
            o.frame_of[fr] = @intCast(o.frames.items.len);
            try o.frames.append(gpa, .{ .object = .of(fr), .structure = .wrap(.of(srow)), .index = @intCast(k), .ranges = .{ .first = .of(ranges_first), .count = @as(u32, @intCast(o.ranges.items.len)) - ranges_first }, .flags = .{} });
        }
        const n: u32 = @intCast(frames.items.len);
        const selector = selectorLabel(c, r);
        var shown: u32 = none;
        if (ObjectGraph.isFramed(c.class(r))) {
            const idx = (f.d_idx orelse 0) & shown_mask;
            if (idx < n) shown = first + idx;
        } else if (n == 1) {
            shown = first;
        }
        if (shown != none and kind == .disable and showsDisabled(c, r)) o.frames.items[shown].flags = .{ .disabled = true };
        var default_frame: u32 = none;
        if (kind == .case) {
            const d = f.select_default orelse first_frame_default;
            if (d != no_default_frame and d < n) default_frame = first + d;
        }
        try o.structures.append(gpa, .{ .object = .of(r), .kind = kind, .frames = .{ .first = .of(first), .count = n }, .shown = .wrap(.of(shown)), .default_frame = .wrap(.of(default_frame)), .label = selector });
    }
    for (c.objects, 0..) |obj, ri| {
        if (!c.isDiagram(@intCast(ri)) or obj.parent != .none) continue;
        var it = c.children(@intCast(ri));
        while (it.next()) |k| {
            if (c.objects[k].role != .frame or o.frame_of[k] != none) continue;
            o.frame_of[k] = @intCast(o.frames.items.len);
            try o.frames.append(gpa, declarations.row(lw.Derived.Frame, .{ .object = .of(k), .structure = .none, .ranges = .{ .first = .of(o.ranges.items.len), .count = 0 } }));
            break;
        }
    }
    return o;
}
