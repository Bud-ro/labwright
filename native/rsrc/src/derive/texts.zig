//! DRAFT: Builds `object_text`, `label` and `text_run`: the texts that objects carry besides their labels, how
//! each label is set, and the font runs of each label.

const api = @import("../api.zig");
const cat = @import("../catalog/classes.zig");
const codes = @import("../catalog/codes.zig");
const doc_file = @import("../doc.zig");
const graph = @import("graph.zig");
const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const ObjectGraph = graph.ObjectGraph;
const Span = api.Span;
const Kind = lw.objects.Text.Kind;
const gpa = doc_file.gpa;
const none = api.none;

const label_mode = 0x021;

const mode = struct {
    const centered = 0x20;
    const inset = 0x800000;
};

const font_id_bias = 3;
const bold_weight = 1000;

fn kindOf(id: cat.OpcodeId) ?Kind {
    return switch (id) {
        .description => .help,
        .format_string => .format,
        .plot_name => .plot_name,
        .symbol_name => .symbol,
        .method_name => .method,
        .item_label => .item_label,
        else => null,
    };
}

const Found = struct { object: u32, kind: Kind, record: u32, text: Span };

const Run = struct { start: u32, font: u32, color: ?u32 };

const RunSpan = struct { first: u32, count: u32 };

const Scope = struct { end: u32, object: u32, closed: bool, id: u16, slots: u32 = 0 };

const Capture = struct { active: bool = false, owner: u32 = 0, depth: u32 = 0, run_open: bool = false, first: usize = 0, start: u32 = 0, font: u32 = 0, color: ?u32 = null };

pub const Texts = struct {
    texts: []lw.objects.Text,
    labels: []lw.objects.Label,
    runs: []lw.objects.TextRun,

    pub fn deinit(o: *Texts) void {
        gpa.free(o.texts);
        gpa.free(o.labels);
        gpa.free(o.runs);
    }
};

const Walk = struct {
    c: *const ObjectGraph,
    found: std.ArrayList(Found) = .empty,
    runs: std.ArrayList(Run) = .empty,
    runs_of: []RunSpan,
    mode_of: []?u32,
    role_of: []?u32,
    scopes: std.ArrayList(Scope) = .empty,

    fn deinit(w: *Walk) void {
        w.found.deinit(gpa);
        w.runs.deinit(gpa);
        w.scopes.deinit(gpa);
    }

    fn owner(w: *const Walk) u32 {
        const s = w.ownerScope() orelse return none;
        return s.object;
    }

    fn ownerScope(w: *const Walk) ?*Scope {
        var i = w.scopes.items.len;
        while (i > 0) {
            i -= 1;
            if (w.scopes.items[i].object != none) return &w.scopes.items[i];
        }
        return null;
    }

    fn inAnyList(w: *const Walk) bool {
        const s = w.scopes.items;
        return s.len != 0 and s[s.len - 1].object == none;
    }

    fn tipSlot(w: *const Walk, o: u32) ?u32 {
        if (o == none or w.c.class(o) != .tip_strip) return null;
        const s = w.ownerScope().?;
        s.slots += 1;
        return s.slots - 1;
    }

    fn inEntryOf(w: *const Walk, list: cat.ListId) bool {
        const s = w.scopes.items;
        return s.len >= 2 and cat.listId(s[s.len - 1].id) == .entry and cat.listId(s[s.len - 2].id) == list;
    }

    fn inList(w: *const Walk, first: cat.ListId, last: cat.ListId) bool {
        const s = w.scopes.items;
        return s.len >= 1 and s[s.len - 1].id >= @backingInt(first) and s[s.len - 1].id <= @backingInt(last);
    }

    fn close(w: *Walk, cap: *Capture) void {
        cap.depth -= 1;
        if (cap.run_open and cap.depth == 1) {
            w.runs.appendAssumeCapacity(.{ .start = cap.start, .font = cap.font, .color = cap.color });
            cap.run_open = false;
        }
        if (cap.depth != 0) return;
        const n = w.runs.items.len - cap.first;
        if (n != 0 and w.runs_of[cap.owner].count == 0) {
            w.runs_of[cap.owner] = .{ .first = @intCast(cap.first), .count = @intCast(n) };
        } else {
            w.runs.shrinkRetainingCapacity(cap.first);
        }
        cap.* = .{};
    }

    fn heap(w: *Walk, first: u32, count: u32, next_object: *u32) error{OutOfMemory}!void {
        const c = w.c;
        var cap: Capture = .{};
        w.scopes.clearRetainingCapacity();
        const last = first + count;
        var i = first;
        while (i <= last) : (i += 1) {
            while (w.scopes.items.len != 0 and w.scopes.items[w.scopes.items.len - 1].end <= i) {
                const s = w.scopes.pop().?;
                if (s.object == none and s.closed and cap.active) w.close(&cap);
            }
            if (i == last) break;
            const rec = c.records[i];
            const form = rec.flags;
            const id_byte: u8 = @truncate(rec.id);
            const o = w.owner();
            switch (rec.shape) {
                .object => {
                    const row = next_object.*;
                    next_object.* += 1;
                    try w.scopes.append(gpa, .{ .end = rec.end, .object = row, .closed = !form.unclosed, .id = rec.id });
                },
                .list => {
                    if (cap.active) {
                        cap.depth += 1;
                        if (cat.listId(id_byte) == .entry and cap.depth == 2) {
                            cap.run_open = true;
                            cap.start = 0;
                            cap.font = 0;
                            cap.color = null;
                            try w.runs.ensureUnusedCapacity(gpa, 1);
                        }
                    }
                    if (o != none and !cap.active and cat.listId(id_byte) == .font_run_list) cap = .{ .active = true, .owner = o, .depth = 1, .first = w.runs.items.len };
                    try w.scopes.append(gpa, .{ .end = rec.end, .object = none, .closed = !form.unclosed, .id = rec.id });
                },
                .number => {
                    if (o == none) continue;
                    const value: u32 = if (form.one) 1 else rec.value;
                    if (cap.active and cap.owner == o and cap.run_open) switch (cat.fontRunId(rec.id)) {
                        .start => {
                            cap.start = value;
                            continue;
                        },
                        .font => {
                            cap.font = value;
                            continue;
                        },
                        .color => {
                            cap.color = value;
                            continue;
                        },
                        _ => {},
                    };
                    if (rec.id == label_mode and c.class(o) == .text_label and w.mode_of[o] == null) w.mode_of[o] = value;
                    if (cat.attributeId(rec.id) == .partRole and w.role_of[o] == null and w.scopes.getLast().object == o) w.role_of[o] = value;
                    if (cat.opcodeId(id_byte) == .description and rec.extent == 0) _ = w.tipSlot(o);
                },
                .bytes => {
                    if (o != none and !form.opcode and cat.attributeId(rec.id) == .propItemName and rec.extent != 0 and c.class(o) == .property_item and c.isDiagram(o)) {
                        try w.found.append(gpa, .{ .object = o, .kind = .property_item, .record = i, .text = .{ .at = rec.value, .len = rec.extent } });
                        continue;
                    }
                    if (o == none or !form.opcode or rec.extent == 0) continue;
                    var kind = kindOf(cat.opcodeId(id_byte)) orelse continue;
                    if (kind == .plot_name and w.inEntryOf(.graph_value_list)) continue;
                    if (kind == .help and w.inList(.ring_values, .ring_values)) continue;
                    if (kind == .item_label and w.inList(.std_num_min_list, .std_num_inc_list)) continue;
                    if (kind == .item_label and w.inEntryOf(.plot_image_list)) continue;
                    var text: Span = .{ .at = rec.value, .len = rec.extent };
                    if (kind == .help) {
                        if (w.tipSlot(o)) |slot| {
                            if (slot != 0) kind = .tip;
                        } else if (w.inAnyList()) kind = .listed;
                        text = graph.trimmedSpan(c, text);
                        if (text.len == 0) continue;
                    }
                    try w.found.append(gpa, .{ .object = o, .kind = kind, .record = i, .text = text });
                },
                else => {},
            }
        }
    }
};

pub fn isLabel(o: lw.objects.Object) bool {
    return switch (o.heap) {
        .diagram => switch (cat.diagramClass(@backingInt(o.class_code))) {
            .text_label, .case_selector_label => true,
            else => false,
        },
        .panel => cat.panelClass(@backingInt(o.class_code)) == .text_label,
    };
}

fn fontTable(doc: *const doc_file.Doc) ?lw.sections.FontTable {
    for (doc.held(.section)) |s| {
        if (s.tag != codes.tagOf(.FTAB)) continue;
        if (s.body_table != .font_table) return null;
        return s.body.at(doc.held(.font_table));
    }
    return null;
}

fn fontRow(table: ?lw.sections.FontTable, font_id: u32) lw.Optional(lw.Ref(.font)) {
    const t = table orelse return .none;
    const index = @as(u64, font_id) + font_id_bias;
    return if (index < t.fonts.count) .of(t.fonts.first.index() + @as(u32, @intCast(index))) else .none;
}

fn byObject(_: void, a: Found, b: Found) bool {
    if (a.object != b.object) return a.object < b.object;
    if (a.record != b.record) return a.record < b.record;
    return a.text.at < b.text.at;
}

fn itemsWhole(bytes: []const u8) bool {
    var i: usize = 0;
    while (i < bytes.len) {
        const len = bytes[i];
        i += 1;
        if (len > bytes.len - i) return false;
        i += len;
    }
    return true;
}

fn items(c: *const ObjectGraph, found: *std.ArrayList(Found)) error{OutOfMemory}!void {
    for (c.facts, 0..) |f, ri| {
        if (f.string_table == none) continue;
        const at = c.records[f.string_table].value;
        const bytes = c.recordBytes(f.string_table);
        if (!itemsWhole(bytes)) continue;
        var i: usize = 0;
        while (i < bytes.len) {
            const len = bytes[i];
            i += 1;
            try found.append(gpa, .{ .object = @intCast(ri), .kind = .item, .record = f.string_table, .text = .{ .at = at + @as(u32, @intCast(i)), .len = len } });
            i += len;
        }
    }
}

fn bubble(c: *const ObjectGraph, found: []Found) error{OutOfMemory}!void {
    const has = try gpa.alloc(u8, c.objects.len);
    defer gpa.free(has);
    @memset(has, 0);
    const bit = struct {
        fn of(k: Kind) u8 {
            return if (k == .help) 1 else 2;
        }
    };
    for (found) |f| {
        if ((f.kind == .help or f.kind == .tip) and c.objects[f.object].has_bounds.set) has[f.object] |= bit.of(f.kind);
    }
    for (found) |*f| {
        if (f.kind != .help and f.kind != .tip) continue;
        if (c.objects[f.object].has_bounds.set) continue;
        const parent = c.parent(f.object);
        if (parent == none) continue;
        const target = c.boundedOwner(parent);
        if (target == none) continue;
        if (has[target] & bit.of(f.kind) != 0) {
            f.object = none;
            continue;
        }
        has[target] |= bit.of(f.kind);
        f.object = target;
    }
}

pub fn build(c: *const ObjectGraph) error{OutOfMemory}!Texts {
    const doc = c.doc;
    const n = c.objects.len;
    const runs_of = try gpa.alloc(RunSpan, n);
    defer gpa.free(runs_of);
    @memset(runs_of, .{ .first = 0, .count = 0 });
    const mode_of = try gpa.alloc(?u32, n);
    defer gpa.free(mode_of);
    @memset(mode_of, null);
    const role_of = try gpa.alloc(?u32, n);
    defer gpa.free(role_of);
    @memset(role_of, null);
    var w: Walk = .{ .c = c, .runs_of = runs_of, .mode_of = mode_of, .role_of = role_of };
    defer w.deinit();
    var next_object: u32 = 0;
    const heaps = doc.held(.heap);
    for (codes.heap_tags) |tag| {
        for (doc.held(.section)) |s| {
            if (s.tag != tag or s.body_table != .heap) continue;
            const h = s.body.at(heaps);
            try w.heap(h.records.first.index(), h.records.count, &next_object);
        }
    }
    try bubble(c, w.found.items);
    try items(c, &w.found);
    std.mem.sort(Found, w.found.items, {}, byObject);
    var texts: std.ArrayList(lw.objects.Text) = .empty;
    errdefer texts.deinit(gpa);
    for (w.found.items) |f| {
        if (f.object == none) continue;
        try texts.append(gpa, .{ .object = .of(f.object), .kind = f.kind, .text = .of(f.text) });
    }
    const table = fontTable(doc);
    const fonts = doc.held(.font);
    var labels: std.ArrayList(lw.objects.Label) = .empty;
    errdefer labels.deinit(gpa);
    var runs: std.ArrayList(lw.objects.TextRun) = .empty;
    errdefer runs.deinit(gpa);
    for (c.objects, 0..) |o, ri| {
        if (!isLabel(o)) continue;
        const r: u32 = @intCast(ri);
        var flags: lw.objects.Label.Flags = .{};
        if (cat.diagramClass(@backingInt(o.class_code)) == .text_label) {
            flags.hidden = o.flags.label_hidden;
            flags.no_backing = o.flags.label_no_backing;
            const m = mode_of[r] orelse 0;
            flags.centered = m & mode.centered != 0;
            flags.inset = m & mode.inset != 0;
        }
        const own = runs_of[r];
        const first: u32 = @intCast(runs.items.len);
        for (w.runs.items[own.first..][0..own.count]) |run| try runs.append(gpa, .{ .start = run.start, .font = fontRow(table, run.font), .color = .from(run.color) });
        const font: lw.Optional(lw.Ref(.font)) = if (own.count != 0) runs.items[first].font else .none;
        if (font.value()) |f| flags.bold = f.at(fonts).weight == bold_weight;
        try labels.append(gpa, .{ .object = .of(r), .owner = .of(c.parent(r)), .flags = flags, .font = font, .runs = .{ .first = .of(first), .count = own.count }, .part_role = .from(role_of[r]) });
    }
    const t = try texts.toOwnedSlice(gpa);
    errdefer gpa.free(t);
    const l = try labels.toOwnedSlice(gpa);
    errdefer gpa.free(l);
    return .{ .texts = t, .labels = l, .runs = try runs.toOwnedSlice(gpa) };
}
