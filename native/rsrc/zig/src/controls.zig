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
    const cpmp = rows.fourcc("CPMp");
    const fptd = rows.fourcc("FPTD");
    const vctp = rows.fourcc("VCTP");
    const library = rows.fourcc("LVAR");
};

const ddo_ref = 0x053;
const unwired = 0xffff;
const data_log = 0x0001;
const record_members = 2;
const items_member = 1;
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

const Resolved = struct { type: u32, pool: PoolView, inline_pool: bool };

fn typeRef(doc: *const doc_file.Doc, tag: u32) ?Resolved {
    const s = firstSection(doc, tag) orelse return null;
    if (s.body_table != Table.type_ref.id()) return null;
    const t = doc.get(.type_ref)[s.body];
    switch (@as(declared.TypeRefForm, @fromBackingInt(t.form))) {
        .index => {
            const p = viPool(doc) orelse return null;
            if (t.index == 0) return null;
            const row = topType(doc, p, t.index - 1);
            return if (row == none) null else .{ .type = row, .pool = p, .inline_pool = false };
        },
        .pool => {
            if (t.pool == none) return null;
            const p = PoolView.of(doc.get(.type_pool)[t.pool]);
            const row = topType(doc, p, 0);
            return if (row == none) null else .{ .type = row, .pool = p, .inline_pool = true };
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

fn panelItems(doc: *const doc_file.Doc) ?struct { members: []const rows.Word, pool: PoolView, inline_pool: bool } {
    const ref = typeRef(doc, tags.fptd) orelse return null;
    const all = doc.get(.type);
    const words = doc.get(.word);
    const refnum = all[ref.type];
    if (refnum.shape != @backingInt(types.Shape.refnum) or refnum.a != data_log or refnum.words_count != 1) return null;
    const record_row = ref.pool.at(words[refnum.words_first].value);
    if (record_row == none) return null;
    const record = all[record_row];
    if (record.shape != @backingInt(types.Shape.cluster) or record.words_count != record_members) return null;
    const items_row = ref.pool.at(words[record.words_first + items_member].value);
    if (items_row == none) return null;
    const items = all[items_row];
    if (items.shape != @backingInt(types.Shape.cluster)) return null;
    return .{ .members = words[items.words_first..][0..items.words_count], .pool = ref.pool, .inline_pool = ref.inline_pool };
}

fn typeName(c: *const Ctx, type_row: u32) ?[]const u8 {
    if (type_row == none) return null;
    const all = c.doc.get(.type);
    var t = all[type_row];
    if (t.has_label == 0 and t.shape == @backingInt(types.Shape.typedef) and t.b < all.len) t = all[t.b];
    if (t.has_label == 0) return null;
    const text = std.mem.trim(u8, c.pool[t.label.at..][0..t.label.len], &std.ascii.whitespace);
    return if (text.len == 0) null else text;
}

fn paneTerminals(c: *const Ctx, controls: []const u32, out: []u32) error{OutOfMemory}!void {
    const doc = c.doc;
    const pane = paneType(doc) orelse return;
    const count = doc.get(.type)[pane.type].words_count;
    if (firstSection(doc, tags.cpmp)) |s| {
        if (s.body_table != Table.number_block.id()) return;
        const map = doc.get(.number_block)[s.body];
        const words = doc.get(.word)[map.words_first..][0..map.words_count];
        const items = try dataItems(c, controls);
        defer gpa.free(items);
        for (0..count) |i| {
            if (i >= words.len or words[i].value == unwired) continue;
            const w = words[i].value;
            if (w >= items.len or items[w] == none) continue;
            const k = items[w];
            if (out[k] == none) out[k] = @intCast(i);
        }
        return;
    }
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

fn dataItems(c: *const Ctx, controls: []const u32) error{OutOfMemory}![]u32 {
    const n = controls.len;
    const reversed = try gpa.alloc(u32, n);
    defer gpa.free(reversed);
    for (0..n) |k| reversed[k] = @intCast(n - 1 - k);
    const items = panelItems(c.doc) orelse {
        const out = try gpa.alloc(u32, n);
        @memcpy(out, reversed);
        return out;
    };
    const bound = try gpa.alloc(bool, n);
    defer gpa.free(bound);
    @memset(bound, false);
    const out = try gpa.alloc(u32, items.members.len);
    const all = c.doc.get(.type);
    for (items.members, 0..) |m, i| {
        out[i] = none;
        const member_row = items.pool.at(m.value);
        if (member_row == none) continue;
        const member = all[member_row];
        const named = if (member.has_label == 0 and member.shape == @backingInt(types.Shape.typedef) and member.b < all.len) all[member.b] else member;
        const member_label: ?[]const u8 = if (named.has_label != 0) c.pool[named.label.at..][0..named.label.len] else null;
        const Match = struct {
            fn sameType(cc: *const Ctx, r: u32, row: u32, inline_pool: bool) bool {
                return inline_pool or cc.objects[r].type == row;
            }
            fn sameName(cc: *const Ctx, r: u32, label: ?[]const u8) bool {
                const l = label orelse return false;
                const name = typeName(cc, cc.objects[r].type) orelse return false;
                return std.mem.eql(u8, name, l);
            }
        };
        var hit: u32 = none;
        const positional: u32 = if (i < n and !bound[reversed[i]]) reversed[i] else none;
        if (positional != none and Match.sameType(c, controls[positional], member_row, items.inline_pool) and Match.sameName(c, controls[positional], member_label)) {
            hit = positional;
        } else {
            for (reversed) |k| {
                if (!bound[k] and Match.sameType(c, controls[k], member_row, items.inline_pool) and Match.sameName(c, controls[k], member_label)) {
                    hit = k;
                    break;
                }
            }
            if (hit == none and positional != none and Match.sameType(c, controls[positional], member_row, items.inline_pool)) hit = positional;
            if (hit == none) {
                for (reversed) |k| {
                    if (!bound[k] and Match.sameName(c, controls[k], member_label)) {
                        hit = k;
                        break;
                    }
                }
            }
        }
        if (hit != none) bound[hit] = true;
        out[i] = hit;
    }
    return out;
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
        if (c.isDiagram(r) or obj.class_code != graph.panel_class.dco) continue;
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
        var row: rows.Control = .{ .object = r, .display = display, .type = obj.type, .pane_terminal = none, .indicator = @intCast(obj.flags & graph.flag.indicator), .range = 0, .reserved = 0, .minimum = 0, .maximum = 0, .items_first = @intCast(items.items.len), .items_count = 0, .diagram_terminal = none };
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
    try paneTerminals(c, typed.items, panes);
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
