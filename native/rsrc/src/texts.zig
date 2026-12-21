const std = @import("std");
const api = @import("api.zig");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const cat = @import("heap_catalogue.zig");
const Ctx = graph.Ctx;
const Span = rows.Span;
const Shape = rows.Shape;
const Form = rows.Form;
const Table = rows.Table;
const gpa = doc_file.gpa;
const none = rows.none;

pub const Kind = enum(u32) { help, tip, format, plot_name, symbol, method, item_label, item, listed, property_item };

pub const LabelFlags = struct {
    pub const hidden = 1;
    pub const centered = 2;
    pub const inset = 4;
    pub const no_backing = 8;
    pub const bold = 16;
};

const opcode = struct {
    const description = 0x19;
    const format_string = 0x74;
    const plot_name = 0x27;
    const symbol_name = 0xc4;
    const method_name = 0xb6;
    const item_label = 0x20;
};

const attr = struct {
    const label_mode = 0x021;
    const part_role = 0x0df;
    const prop_item_name = 0x231;
};

const property_item = 0x110;

const mode = struct {
    const centered = 0x20;
    const inset = 0x800000;
};

const graph_value_list = 0x28d;
const ring_value_list = 0x1ea;
const std_num_min_list = 0x220;
const std_num_inc_list = 0x222;
const plot_image_list = 0x242;

const tip_strip = 0xc1;
const font_id_bias = 3;
const bold_weight = 1000;

const tags = struct {
    const diagram = rows.fourcc("BDHb");
    const panel = rows.fourcc("FPHb");
    const ftab = rows.fourcc("FTAB");
};

fn kindOf(id: u8) ?Kind {
    return switch (id) {
        opcode.description => .help,
        opcode.format_string => .format,
        opcode.plot_name => .plot_name,
        opcode.symbol_name => .symbol,
        opcode.method_name => .method,
        opcode.item_label => .item_label,
        else => null,
    };
}

const Found = struct { object: u32, kind: Kind, record: u32, text: Span };

const Run = struct { start: u32, font: u32, color: u32 };

const RunSpan = struct { first: u32, count: u32 };

const Scope = struct { end: u32, object: u32, closed: bool, id: u16, slots: u32 = 0 };

const Capture = struct { active: bool = false, owner: u32 = 0, depth: u32 = 0, run_open: bool = false, first: usize = 0, start: u32 = 0, font: u32 = 0, color: u32 = none };

pub const Out = struct {
    texts: []rows.ObjectText,
    labels: []rows.Label,
    runs: []rows.TextRun,

    pub fn deinit(o: *Out) void {
        gpa.free(o.texts);
        gpa.free(o.labels);
        gpa.free(o.runs);
    }
};

const Walk = struct {
    c: *const Ctx,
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
        if (o == none or w.c.code(o) != tip_strip) return null;
        const s = w.ownerScope().?;
        s.slots += 1;
        return s.slots - 1;
    }

    fn inEntryOf(w: *const Walk, list: u16) bool {
        const s = w.scopes.items;
        return s.len >= 2 and s[s.len - 1].id == cat.group.entry and s[s.len - 2].id == list;
    }

    fn inList(w: *const Walk, first: u16, last: u16) bool {
        const s = w.scopes.items;
        return s.len >= 1 and s[s.len - 1].id >= first and s[s.len - 1].id <= last;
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
            const form: Form = @bitCast(rec.flags);
            const id_byte: u8 = @truncate(rec.id);
            const o = w.owner();
            switch (@as(Shape, @fromBackingInt(rec.shape))) {
                .object => {
                    const row = next_object.*;
                    next_object.* += 1;
                    try w.scopes.append(gpa, .{ .end = rec.end, .object = row, .closed = !form.unclosed, .id = rec.id });
                },
                .list => {
                    if (cap.active) {
                        cap.depth += 1;
                        if (id_byte == cat.group.entry and cap.depth == 2) {
                            cap.run_open = true;
                            cap.start = 0;
                            cap.font = 0;
                            cap.color = none;
                            try w.runs.ensureUnusedCapacity(gpa, 1);
                        }
                    }
                    if (o != none and !cap.active and id_byte == cat.group.font_run_list) cap = .{ .active = true, .owner = o, .depth = 1, .first = w.runs.items.len };
                    try w.scopes.append(gpa, .{ .end = rec.end, .object = none, .closed = !form.unclosed, .id = rec.id });
                },
                .number => {
                    if (o == none) continue;
                    const value: u32 = if (form.flag_set) 1 else rec.value;
                    if (cap.active and cap.owner == o and cap.run_open and (rec.id == cat.font_run.start or rec.id == cat.font_run.font_id or rec.id == cat.font_run.text_color)) {
                        switch (rec.id) {
                            cat.font_run.start => cap.start = value,
                            cat.font_run.font_id => cap.font = value,
                            else => cap.color = value,
                        }
                        continue;
                    }
                    if (rec.id == attr.label_mode and c.code(o) == graph.class.text_label and w.mode_of[o] == null) w.mode_of[o] = value;
                    if (rec.id == attr.part_role and w.role_of[o] == null and w.scopes.getLast().object == o) w.role_of[o] = value;
                    if (id_byte == opcode.description and rec.extent == 0) _ = w.tipSlot(o);
                },
                .bytes => {
                    if (o != none and !form.opcode and rec.id == attr.prop_item_name and rec.extent != 0 and c.code(o) == property_item and c.isDiagram(o)) {
                        try w.found.append(gpa, .{ .object = o, .kind = .property_item, .record = i, .text = .{ .at = rec.value, .len = rec.extent } });
                        continue;
                    }
                    if (o == none or !form.opcode or rec.extent == 0) continue;
                    var kind = kindOf(id_byte) orelse continue;
                    if (kind == .plot_name and w.inEntryOf(graph_value_list)) continue;
                    if (kind == .help and w.inList(ring_value_list, ring_value_list)) continue;
                    if (kind == .item_label and w.inList(std_num_min_list, std_num_inc_list)) continue;
                    if (kind == .item_label and w.inEntryOf(plot_image_list)) continue;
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

pub fn isLabel(code: u16, heap: u8) bool {
    return code == graph.class.text_label or (heap == @backingInt(api.HeapKind.diagram) and code == graph.class.case_selector_label);
}

fn fontTable(doc: *const doc_file.Doc) ?rows.FontTable {
    for (doc.get(.section)) |s| {
        if (s.tag != tags.ftab) continue;
        if (s.body_table != Table.font_table.id()) return null;
        return doc.get(.font_table)[s.body];
    }
    return null;
}

fn fontRow(table: ?rows.FontTable, font_id: u32) u32 {
    const t = table orelse return none;
    const index = @as(u64, font_id) + font_id_bias;
    return if (index < t.fonts_count) t.fonts_first + @as(u32, @intCast(index)) else none;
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

fn items(c: *const Ctx, found: *std.ArrayList(Found)) error{OutOfMemory}!void {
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

fn bubble(c: *const Ctx, found: []Found) error{OutOfMemory}!void {
    const has = try gpa.alloc(u8, c.objects.len);
    defer gpa.free(has);
    @memset(has, 0);
    const bit = struct {
        fn of(k: Kind) u8 {
            return if (k == .help) 1 else 2;
        }
    };
    for (found) |f| {
        if ((f.kind == .help or f.kind == .tip) and c.objects[f.object].has_bounds != 0) has[f.object] |= bit.of(f.kind);
    }
    for (found) |*f| {
        if (f.kind != .help and f.kind != .tip) continue;
        if (c.objects[f.object].has_bounds != 0) continue;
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

pub fn build(c: *const Ctx) error{OutOfMemory}!Out {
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
    const heaps = doc.get(.heap);
    for ([_]u32{ tags.diagram, tags.panel }) |tag| {
        for (doc.get(.section)) |s| {
            if (s.tag != tag or s.body_table != Table.heap.id()) continue;
            const h = heaps[s.body];
            try w.heap(h.records_first, h.records_count, &next_object);
        }
    }
    try bubble(c, w.found.items);
    try items(c, &w.found);
    std.mem.sort(Found, w.found.items, {}, byObject);
    var texts: std.ArrayList(rows.ObjectText) = .empty;
    errdefer texts.deinit(gpa);
    for (w.found.items) |f| {
        if (f.object == none) continue;
        try texts.append(gpa, .{ .object = f.object, .kind = @backingInt(f.kind), .text = f.text });
    }
    const table = fontTable(doc);
    const fonts = doc.get(.font);
    var labels: std.ArrayList(rows.Label) = .empty;
    errdefer labels.deinit(gpa);
    var runs: std.ArrayList(rows.TextRun) = .empty;
    errdefer runs.deinit(gpa);
    for (c.objects, 0..) |o, ri| {
        if (!isLabel(o.class_code, o.heap)) continue;
        const r: u32 = @intCast(ri);
        var flags: u32 = 0;
        if (o.class_code == graph.class.text_label) {
            if (o.flags & graph.flag.label_hidden != 0) flags |= LabelFlags.hidden;
            if (o.flags & graph.flag.label_no_backing != 0) flags |= LabelFlags.no_backing;
            const m = mode_of[r] orelse 0;
            if (m & mode.centered != 0) flags |= LabelFlags.centered;
            if (m & mode.inset != 0) flags |= LabelFlags.inset;
        }
        const own = runs_of[r];
        const first: u32 = @intCast(runs.items.len);
        for (w.runs.items[own.first..][0..own.count]) |run| try runs.append(gpa, .{ .start = run.start, .font = fontRow(table, run.font), .color = run.color });
        const font = if (own.count != 0) runs.items[first].font else none;
        if (font != none and fonts[font].weight == bold_weight) flags |= LabelFlags.bold;
        try labels.append(gpa, .{ .object = r, .owner = o.parent, .flags = flags, .font = font, .runs_first = first, .runs_count = own.count, .part_role = role_of[r] orelse none });
    }
    const t = try texts.toOwnedSlice(gpa);
    errdefer gpa.free(t);
    const l = try labels.toOwnedSlice(gpa);
    errdefer gpa.free(l);
    return .{ .texts = t, .labels = l, .runs = try runs.toOwnedSlice(gpa) };
}
