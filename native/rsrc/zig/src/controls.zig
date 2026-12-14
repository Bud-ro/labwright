const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const types = @import("types.zig");
const declared = @import("declared.zig");
const Ctx = graph.Ctx;
const Table = rows.Table;
const gpa = doc_file.gpa;
const none = rows.none;

const tags = struct {
    const conp = rows.fourcc("CONP");
    const vctp = rows.fourcc("VCTP");
    const library = rows.fourcc("LVAR");
};

const ddo_ref = 0x053;
const bubble_depth = 12;
const printable_first = 0x20;
const printable_end = 0x7f;

pub const Range = struct {
    pub const minimum = 1;
    pub const maximum = 2;
};

pub const Out = struct {
    rows: []rows.Control = &.{},
    control_of: []u32 = &.{},
    items: []rows.Text = &.{},

    pub fn deinit(o: *Out) void {
        gpa.free(o.items);
        gpa.free(o.rows);
        gpa.free(o.control_of);
    }
};

fn firstSection(doc: *const doc_file.Doc, tag: u32) ?rows.Section {
    for (doc.get(.section)) |s| {
        if (s.tag == tag) return s;
    }
    return null;
}

const PoolView = struct {
    types_first: u32,
    types_count: u32,
    top_first: u32,
    top_count: u32,

    fn of(p: rows.TypePool) PoolView {
        return .{ .types_first = p.types_first, .types_count = p.types_count, .top_first = p.top_first, .top_count = p.top_count };
    }

    fn at(v: PoolView, index: u32) u32 {
        return if (index < v.types_count) v.types_first + index else none;
    }
};

fn viPool(doc: *const doc_file.Doc) ?PoolView {
    const s = firstSection(doc, tags.vctp) orelse return null;
    if (s.body_table != Table.type_pool.id()) return null;
    return PoolView.of(doc.get(.type_pool)[s.body]);
}

fn topType(doc: *const doc_file.Doc, p: PoolView, position: u32) u32 {
    if (position >= p.top_count) return none;
    return p.at(doc.get(.word)[p.top_first + position].value);
}

const Resolved = struct { type: u32, pool: PoolView };

fn typeRef(doc: *const doc_file.Doc, tag: u32) ?Resolved {
    const s = firstSection(doc, tag) orelse return null;
    if (s.body_table != Table.type_ref.id()) return null;
    const t = doc.get(.type_ref)[s.body];
    switch (@as(declared.TypeRefForm, @fromBackingInt(t.form))) {
        .index => {
            const p = viPool(doc) orelse return null;
            if (t.index == 0) return null;
            const row = topType(doc, p, t.index - 1);
            return if (row == none) null else .{ .type = row, .pool = p };
        },
        .pool => {
            if (t.pool == none) return null;
            const p = PoolView.of(doc.get(.type_pool)[t.pool]);
            const row = topType(doc, p, 0);
            return if (row == none) null else .{ .type = row, .pool = p };
        },
        else => return null,
    }
}

fn paneType(doc: *const doc_file.Doc) ?Resolved {
    if (doc.get(.file)[0].kind == tags.library) return null;
    const pane = typeRef(doc, tags.conp) orelse return null;
    return if (doc.get(.type)[pane.type].shape == @backingInt(types.Shape.function)) pane else null;
}

pub fn paneSlots(doc: *const doc_file.Doc, controls: []const rows.Control) error{OutOfMemory}![]rows.PaneSlot {
    const pane = paneType(doc) orelse return gpa.alloc(rows.PaneSlot, 0);
    const all = doc.get(.type);
    const f = all[pane.type];
    const out = try gpa.alloc(rows.PaneSlot, f.words_count);
    for (out, doc.get(.word)[f.words_first..][0..f.words_count], 0..) |*slot, w, i| {
        const row = pane.pool.at(w.value);
        slot.* = .{ .type = if (row != none and all[row].code != @backingInt(types.Code.void_type)) row else none, .control = none };
        for (controls, 0..) |ctl, k| if (ctl.pane_terminal == i) {
            slot.control = @intCast(k);
            break;
        };
    }
    return out;
}

fn paneTerminals(c: *const Ctx, controls: []const u32, out: []u32) void {
    const pane = paneType(c.doc) orelse return;
    const count = c.doc.get(.type)[pane.type].words_count;
    var unnumbered: u32 = 0;
    var unnumbered_at: u32 = none;
    for (controls, 0..) |r, k| {
        if (c.facts[r].con_num == null) {
            unnumbered += 1;
            unnumbered_at = @intCast(k);
        }
    }
    for (0..count) |i| {
        var found: u32 = none;
        var hits: u32 = 0;
        for (controls, 0..) |r, k| {
            if (c.facts[r].con_num == @as(u32, @intCast(i))) {
                hits += 1;
                found = @intCast(k);
            }
        }
        if (hits == 1) {
            if (out[found] == none) out[found] = @intCast(i);
        } else if (hits == 0 and i == 0 and unnumbered == 1) {
            if (out[unnumbered_at] == none) out[unnumbered_at] = 0;
        }
    }
}

pub fn build(c: *const Ctx) error{OutOfMemory}!Out {
    var list: std.ArrayList(rows.Control) = .empty;
    defer list.deinit(gpa);
    const control_of = try gpa.alloc(u32, c.objects.len);
    errdefer gpa.free(control_of);
    @memset(control_of, none);
    var items: std.ArrayList(rows.Text) = .empty;
    defer items.deinit(gpa);
    var typed: std.ArrayList(u32) = .empty;
    defer typed.deinit(gpa);
    var typed_rows: std.ArrayList(u32) = .empty;
    defer typed_rows.deinit(gpa);
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (!@import("constants.zig").isControl(c, r)) continue;
        control_of[r] = @intCast(list.items.len);
        var display: u32 = none;
        if (c.firstRef(r, ddo_ref)) |oid| display = c.findNear(r, oid);
        if (display == none) {
            var it = c.children(r);
            while (it.next()) |k| {
                const role: @import("heap_catalogue.zig").Role = @fromBackingInt(c.objects[k].role);
                if (role == .control or (role == .container and c.objects[k].has_bounds != 0)) {
                    display = k;
                    break;
                }
            }
        }
        var row: rows.Control = .{ .object = r, .display = display, .type = obj.type, .pane_terminal = none, .indicator = @intCast(obj.flags & graph.flag.indicator), .range = 0, .reserved = 0, .minimum = 0, .maximum = 0, .items_first = @intCast(items.items.len), .items_count = 0, .diagram_terminal = none, .default_value = none };
        if (display != none) {
            const f = c.facts[display];
            if (f.std_min) |v| {
                row.range |= Range.minimum;
                row.minimum = v;
            }
            if (f.std_max) |v| {
                row.range |= Range.maximum;
                row.maximum = v;
            }
            const source = itemSource(c, display);
            if (source != none) try parseItems(c, source, &items);
        }
        row.items_count = @as(u32, @intCast(items.items.len)) - row.items_first;
        if (c.facts[r].has_type_desc) {
            try typed.append(gpa, r);
            try typed_rows.append(gpa, @intCast(list.items.len));
        }
        try list.append(gpa, row);
    }
    const panes = try gpa.alloc(u32, typed.items.len);
    defer gpa.free(panes);
    @memset(panes, none);
    paneTerminals(c, typed.items, panes);
    for (panes, typed_rows.items) |p, row| list.items[row].pane_terminal = p;
    const texts = try items.toOwnedSlice(gpa);
    errdefer gpa.free(texts);
    return .{ .rows = try list.toOwnedSlice(gpa), .control_of = control_of, .items = texts };
}

fn isControlTerminal(code: u16) bool {
    return code == graph.class.numeric or code == graph.class.boolean or code == graph.class.enum_ring or code == graph.class.path or code == graph.class.string;
}

pub fn validItems(bytes: []const u8) bool {
    var i: usize = 0;
    var any = false;
    while (i < bytes.len) {
        const len = bytes[i];
        i += 1;
        if (len == 0) continue;
        if (i + len > bytes.len) return false;
        for (bytes[i..][0..len]) |b| if (b < printable_first or b >= printable_end) return false;
        i += len;
        any = true;
    }
    return any;
}

fn hasItems(c: *const Ctx, r: u32) bool {
    const rec = c.facts[r].string_table;
    return rec != none and validItems(c.recordBytes(rec));
}

pub fn itemSource(c: *const Ctx, display: u32) u32 {
    if (hasItems(c, display)) return display;
    for (display + 1..c.objects[display].end) |ri| {
        const r: u32 = @intCast(ri);
        if (!hasItems(c, r)) continue;
        var p = c.parent(r);
        var depth: u32 = 0;
        while (p != none and depth < bubble_depth) : (depth += 1) {
            if (isControlTerminal(c.code(p))) break;
            p = c.parent(p);
        }
        if (p == display and depth < bubble_depth) return r;
    }
    return none;
}

pub fn parseItems(c: *const Ctx, r: u32, out: *std.ArrayList(rows.Text)) error{OutOfMemory}!void {
    const rec = c.records[c.facts[r].string_table];
    const bytes = c.pool[rec.value..][0..rec.extent];
    var i: usize = 0;
    while (i < bytes.len) {
        const len = bytes[i];
        i += 1;
        if (len == 0) continue;
        try out.append(gpa, .{ .text = .{ .at = rec.value + @as(u32, @intCast(i)), .len = len } });
        i += len;
    }
}

fn partRole(c: *const Ctx, r: u32) ?u32 {
    const open = c.objects[r].record;
    var k = open + 1;
    while (k < c.records[open].end) {
        const rec = c.records[k];
        if (rec.shape == @backingInt(rows.Shape.object)) {
            k = rec.end;
            continue;
        }
        if (rec.shape == @backingInt(rows.Shape.number) and rec.id == graph.attr.part_role) return rec.value;
        k += 1;
    }
    return null;
}

pub fn labelAll(c: *const Ctx, list: []rows.Control, labels: []const rows.Label) error{OutOfMemory}!void {
    const of_owner = try gpa.alloc(u32, c.objects.len);
    defer gpa.free(of_owner);
    @memset(of_owner, none);
    for (labels, 0..) |l, k| {
        if (l.owner != none and of_owner[l.owner] == none and partRole(c, l.object) == graph.part_role.label) of_owner[l.owner] = @intCast(k);
    }
    for (list) |*row| {
        if (row.display != none and of_owner[row.display] != none) {
            row.label = of_owner[row.display];
            continue;
        }
        var it = c.children(row.object);
        while (it.next()) |k| {
            if (of_owner[k] == none) continue;
            row.label = of_owner[k];
            break;
        }
    }
}
