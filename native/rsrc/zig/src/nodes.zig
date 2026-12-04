const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const attach = @import("attach.zig");
const structures = @import("structures.zig");
const constants = @import("constants.zig");
const cat = @import("heap_catalogue.zig");
const Ctx = graph.Ctx;
const class = graph.class;
const Table = rows.Table;
const Span = rows.Span;
const gpa = doc_file.gpa;
const none = rows.none;

pub const Kind = enum(u32) { other, primitive, sub_vi, structure, constant, foreign_call, panel_terminal };
pub const Direction = enum(u8) { unknown, source, sink };
pub const Role = enum(u8) { plain, tunnel, shift_register, iteration, count, condition, selector, sequence_tunnel };

const tags = struct {
    const libd = rows.fourcc("LIbd");
    const iuvi = rows.fourcc("IUVI");
};

const vi_suffixes = [_][]const u8{ ".vi", ".vim" };

pub fn roleOf(code: u16) ?Role {
    return switch (code) {
        class.loop_tunnel, class.case_tunnel, class.disable_tunnel, class.in_place_tunnel => .tunnel,
        class.left_shift_register, class.right_shift_register => .shift_register,
        class.iteration => .iteration,
        class.count => .count,
        class.conditional, class.tunnel_condition => .condition,
        class.case_selector => .selector,
        class.sequence_tunnel, class.sequence_frame_tunnel => .sequence_tunnel,
        else => null,
    };
}

pub fn isSubViCall(code: u16) bool {
    return switch (code) {
        class.sub_vi_call, class.static_vi_reference, class.polymorphic_vi_call, class.class_method_call, class.strict_static_vi_reference, class.property_node, class.class_method_call_alt => true,
        else => false,
    };
}

pub const Out = struct {
    nodes: std.ArrayList(rows.Node) = .empty,
    terminals: std.ArrayList(rows.Terminal) = .empty,
    node_of: []u32 = &.{},
    terminal_of: []u32 = &.{},

    pub fn deinit(o: *Out) void {
        o.nodes.deinit(gpa);
        o.terminals.deinit(gpa);
        gpa.free(o.node_of);
        gpa.free(o.terminal_of);
    }
};

fn endsWithVi(name: []const u8) bool {
    for (vi_suffixes) |s| {
        if (name.len >= s.len and std.ascii.eqlIgnoreCase(name[name.len - s.len ..], s)) return true;
    }
    return false;
}

pub fn subViLink(c: *const Ctx, name: []const u8) u32 {
    if (!endsWithVi(name)) return none;
    const doc = c.doc;
    const lists = doc.get(.link_list);
    const sections = doc.get(.section);
    const links = doc.get(.link);
    const texts = doc.get(.text);
    var found: u32 = none;
    for (sections) |s| {
        if (s.tag != tags.libd) continue;
        if (s.body_table != Table.link_list.id()) return none;
        const l = lists[s.body];
        for (l.links_first..l.links_first + l.links_count) |k| {
            const link = links[k];
            if (link.kind != tags.iuvi or link.name_count == 0) continue;
            const last = texts[link.name_first + link.name_count - 1].text;
            if (!std.ascii.eqlIgnoreCase(c.pool[last.at..][0..last.len], name)) continue;
            if (found != none) return none;
            found = @intCast(k);
        }
        return found;
    }
    return none;
}

fn panelIndicator(c: *const Ctx, e: u32) ?bool {
    if (c.code(e) != class.panel_terminal) return null;
    const oid = c.firstRef(e, graph.ref_kind.dco) orelse return null;
    const d = c.find(oid);
    if (d == none or c.isDiagram(d)) return null;
    if (c.code(d) != graph.panel_class.dco or !c.facts[d].has_type_desc) return null;
    return c.objects[d].flags & graph.flag.indicator != 0;
}

pub fn isSink(c: *const Ctx, e: u32) bool {
    if (panelIndicator(c, e)) |ind| return ind;
    return c.objects[e].flags & (graph.flag.sink | graph.flag.input) != 0;
}

fn frameOf(c: *const Ctx, s: *const structures.Out, r: u32) u32 {
    var p = c.parent(r);
    while (p != none) : (p = c.parent(p)) {
        if (c.code(p) == class.frame) return s.frame_of[p];
    }
    return none;
}

fn autoIndexes(c: *const Ctx, record: u32) bool {
    var it = c.children(record);
    while (it.next()) |k| {
        if (c.code(k) == class.tunnel_indexer and c.objects[k].flags != 0) return true;
    }
    return false;
}

const Builder = struct {
    c: *const Ctx,
    x: *const attach.Index,
    o: *Out,

    fn terminal(b: *Builder, owner: u32, e: u32, role: Role, auto_index: bool) error{OutOfMemory}!void {
        const c = b.c;
        if (b.o.terminal_of[e] != none) return;
        const n = &b.o.nodes.items[owner];
        var t: rows.Terminal = .{ .object = e, .node = owner, .index = n.terminals_count, .wire = none, .stands_for = none, .type = c.objects[e].type, .direction = @backingInt(if (isSink(c, e)) Direction.sink else Direction.source), .role = @backingInt(role), .auto_index = @intFromBool(auto_index), .has_attach = 0, .attach = .{ 0, 0 }, .rect = .{ 0, 0, 0, 0 } };
        if (c.firstRef(e, graph.ref_kind.dco)) |oid| t.stands_for = c.find(oid);
        const child = b.x.dcoChild(e);
        const attach_rect = b.x.attachRect(e);
        const rect = attach_rect orelse if (c.code(e) == class.panel_terminal and !c.predates_terms) c.bounds(e) else if (child) |d| d.rect else null;
        if (rect) |r| t.rect = .{ r.left, r.top, r.right, r.bottom };
        const point = b.x.pointFrom(attach_rect, e) orelse if (child) |d| d.centre else b.x.primitiveAttach(e);
        if (point) |p| {
            t.has_attach = 1;
            t.attach = .{ p.x, p.y };
        }
        b.o.terminal_of[e] = @intCast(b.o.terminals.items.len);
        try b.o.terminals.append(gpa, t);
        n.terminals_count += 1;
    }

    fn open(b: *Builder, r: u32, kind: Kind, what: u32, frame: u32) error{OutOfMemory}!u32 {
        const row: u32 = @intCast(b.o.nodes.items.len);
        b.o.node_of[r] = row;
        try b.o.nodes.append(gpa, .{ .object = r, .kind = @backingInt(kind), .what = what, .frame = frame, .terminals_first = @intCast(b.o.terminals.items.len), .terminals_count = 0, .text = .empty, .path = .empty });
        return row;
    }

    fn records(b: *Builder, owner: u32, holder: u32) error{OutOfMemory}!void {
        const c = b.c;
        if (c.code(holder) != class.terminal_holder) return;
        var it = c.children(holder);
        while (it.next()) |rec| {
            if (roleOf(c.code(rec)) != null) try b.record(owner, rec);
        }
    }

    fn record(b: *Builder, owner: u32, rec: u32) error{OutOfMemory}!void {
        const c = b.c;
        const role = roleOf(c.code(rec)).?;
        const auto = autoIndexes(c, rec);
        for ([_]u32{ graph.ref_kind.child, graph.ref_kind.dco }) |kind| {
            var it = c.refsOf(rec, kind);
            while (it.next()) |oid| {
                const m = c.findNear(rec, oid);
                if (m == none or c.code(m) != class.terminal_holder) continue;
                try b.terminal(owner, m, role, auto);
            }
        }
    }
};

pub fn build(c: *const Ctx, x: *const attach.Index, s: *const structures.Out, k: *const constants.Out) error{OutOfMemory}!Out {
    var o: Out = .{};
    errdefer o.deinit();
    o.node_of = try gpa.alloc(u32, c.objects.len);
    @memset(o.node_of, none);
    o.terminal_of = try gpa.alloc(u32, c.objects.len);
    @memset(o.terminal_of, none);
    var b: Builder = .{ .c = c, .x = x, .o = &o };
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (!c.isDiagram(r)) continue;
        const code = obj.class_code;
        const frame = frameOf(c, s, r);
        if (code == class.panel_terminal) {
            const n = try b.open(r, .panel_terminal, none, frame);
            try b.terminal(n, r, .plain, false);
            continue;
        }
        if (code == class.constant) {
            const n = try b.open(r, .constant, k.constant_of[r], frame);
            const p = c.parent(r);
            if (p != none and x.endpointConstant(p) == r) try b.terminal(n, p, .plain, false);
            continue;
        }
        if (s.structure_of[r] != none) {
            const n = try b.open(r, .structure, s.structure_of[r], frame);
            var it = c.children(r);
            while (it.next()) |ch| {
                if (roleOf(c.code(ch)) != null) {
                    try b.record(n, ch);
                } else if (c.code(ch) == class.sequence_frame) {
                    var inner = c.children(ch);
                    while (inner.next()) |h| try b.records(n, h);
                } else {
                    try b.records(n, ch);
                }
            }
            continue;
        }
        if (obj.role != @backingInt(cat.Role.node)) continue;
        var kind: Kind = .other;
        var what: u32 = none;
        if (code == class.primitive) {
            kind = .primitive;
            what = c.facts[r].prim_res orelse none;
        } else if (isSubViCall(code)) {
            kind = .sub_vi;
            what = subViLink(c, c.trimmedLabel(r));
        } else if (code == class.call_library) {
            kind = .foreign_call;
        }
        const n = try b.open(r, kind, what, frame);
        if (kind == .foreign_call) {
            const f = c.facts[r];
            if (f.symbol != none) {
                const rec = c.records[f.symbol];
                o.nodes.items[n].text = .{ .at = rec.value, .len = rec.extent };
            }
            if (f.library != none) {
                const rec = c.records[f.library];
                if (constants.pathBody(c.pool[rec.value..][0..rec.extent])) |body| o.nodes.items[n].path = .{ .at = rec.value + body.at, .len = body.len };
            }
        }
        var it = c.children(r);
        while (it.next()) |h| {
            if (c.code(h) == class.terminal_holder) try b.terminal(n, h, .plain, false);
        }
    }
    return o;
}
