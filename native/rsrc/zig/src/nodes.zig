const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const attach = @import("attach.zig");
const structures = @import("structures.zig");
const constants = @import("constants.zig");
const cat = @import("heap_catalogue.zig");
const types_file = @import("types.zig");
const paths = @import("paths.zig");
const links_file = @import("links.zig");
const Ctx = graph.Ctx;
const class = graph.class;
const Table = rows.Table;
const Span = rows.Span;
const gpa = doc_file.gpa;
const none = rows.none;

const dsim = rows.fourcc("DSIM");

fn imageRow(c: *const Ctx, id: ?u32) u32 {
    const want: i32 = @bitCast(id orelse return none);
    const sections = c.doc.get(.section);
    for (c.doc.get(.image), 0..) |img, k| {
        if (img.section >= sections.len) continue;
        const s = sections[img.section];
        if (s.tag == dsim and s.id == want) return @intCast(k);
    }
    return none;
}

pub const Kind = enum(u32) { other, primitive, sub_vi, structure, constant, foreign_call, panel_terminal, border, xnode };
pub const BorderKind = enum(u32) { other, array_element, cluster_member };
pub const Direction = enum(u8) { unknown, source, sink };
pub const Role = enum(u8) { plain, tunnel, shift_left, shift_right, iteration, count, loop_condition, tunnel_condition, selector, sequence_tunnel, frame_tunnel, in_place_array, in_place_index, in_place_element };

pub const Flags = struct {
    pub const auto_index = 1;
    pub const has_attach = 2;
    pub const has_rect = 4;
    pub const inverted = 8;
};

const stop_if_true = 0x10000;
const condition_below_tunnel = 9;
const in_place_left = 0x10000;
const in_place_kind_mask = 0xe00000;
const in_place_array_bits = 0x800000;
const in_place_array_node = 0x14f;
const in_place_cluster_node = 0x150;
const in_place_border_node = 0x152;
const in_place_node = 0x153;
const typedef_depth = 8;
const sequence_local = 0x2b;

const tags = struct {
    const libd = rows.fourcc("LIbd");
    const iuvi = rows.fourcc("IUVI");
    const pupv = rows.fourcc("PUPV");
    const svvi = rows.fourcc("SVVI");
    const dyom = rows.fourcc("DyOM");
};

const Callee = struct { kind: u32, by_text: bool = false };

fn callees(code: u16) []const Callee {
    return switch (code) {
        class.polymorphic_vi_call => &.{ .{ .kind = tags.pupv }, .{ .kind = tags.iuvi } },
        class.strict_static_vi_reference => &.{ .{ .kind = tags.svvi }, .{ .kind = tags.iuvi } },
        class.class_method_call, class.class_method_call_alt => &.{ .{ .kind = tags.dyom, .by_text = true }, .{ .kind = tags.iuvi } },
        else => &.{.{ .kind = tags.iuvi }},
    };
}

fn isStaticReference(code: u16) bool {
    return code == class.static_vi_reference or code == class.strict_static_vi_reference;
}

const vi_suffixes = [_][]const u8{ ".vi", ".vim" };

pub fn roleOf(code: u16) ?Role {
    return switch (code) {
        class.loop_tunnel, class.case_tunnel, class.disable_tunnel, class.in_place_tunnel => .tunnel,
        class.left_shift_register => .shift_left,
        class.right_shift_register => .shift_right,
        class.iteration => .iteration,
        class.count => .count,
        class.conditional => .loop_condition,
        class.tunnel_condition => .tunnel_condition,
        class.case_selector => .selector,
        class.sequence_tunnel, sequence_local => .sequence_tunnel,
        class.sequence_frame_tunnel => .frame_tunnel,
        else => null,
    };
}

pub fn isSubViCall(code: u16) bool {
    return switch (code) {
        class.sub_vi_call, class.static_vi_reference, class.polymorphic_vi_call, class.class_method_call, class.strict_static_vi_reference, class.class_method_call_alt => true,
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

pub const Match = struct { link: u32 = none, candidates: u32 = 0 };

pub fn borderKind(code: u16) ?BorderKind {
    return switch (code) {
        in_place_array_node => .array_element,
        in_place_cluster_node => .cluster_member,
        in_place_border_node, in_place_node => .other,
        else => null,
    };
}

const Use = struct { oid: u32, link: u32 };

fn lessUse(_: void, a: Use, b: Use) bool {
    return a.oid < b.oid or (a.oid == b.oid and a.link < b.link);
}

pub const Uses = struct {
    items: []Use = &.{},

    pub fn of(c: *const Ctx) error{OutOfMemory}!Uses {
        const doc = c.doc;
        const lists = doc.get(.link_list);
        const links = doc.get(.link);
        const parts = doc.get(.link_part);
        const words = doc.get(.word);
        var out: std.ArrayList(Use) = .empty;
        errdefer out.deinit(gpa);
        for (doc.get(.section)) |sec| {
            if (sec.tag != tags.libd or sec.body_table != Table.link_list.id()) continue;
            const l = lists[sec.body];
            for (l.links_first..l.links_first + l.links_count) |k| {
                const link = links[k];
                for (parts[link.parts_first..][0..link.parts_count]) |p| {
                    if (p.kind != @backingInt(links_file.PartKind.words)) continue;
                    switch (@as(links_file.Slot, @fromBackingInt(p.slot))) {
                        .offsets, .legacy_offsets, .heap_api_offsets => {},
                        else => continue,
                    }
                    for (words[p.value..][0..p.extent]) |w| try out.append(gpa, .{ .oid = w.value, .link = @intCast(k) });
                }
            }
        }
        std.mem.sort(Use, out.items, {}, lessUse);
        return .{ .items = try out.toOwnedSlice(gpa) };
    }

    pub fn deinit(u: *Uses) void {
        gpa.free(u.items);
    }

    fn linksOf(u: Uses, oid: u32) []const Use {
        const lo = std.sort.lowerBound(Use, u.items, oid, struct {
            fn order(key: u32, x: Use) std.math.Order {
                return std.math.order(key, x.oid);
            }
        }.order);
        var hi = lo;
        while (hi < u.items.len and u.items[hi].oid == oid) hi += 1;
        return u.items[lo..hi];
    }
};

fn usedBy(c: *const Ctx, uses: Uses, r: u32, code: u16) Match {
    var d = r;
    while (d < c.objects[r].end) : (d += 1) {
        const hits = uses.linksOf(c.objects[d].oid);
        if (hits.len == 0) continue;
        const links = c.doc.get(.link);
        for (callees(code)) |callee| {
            var found: u32 = none;
            var count: u32 = 0;
            for (hits, 0..) |h, i| {
                if (links[h.link].kind != callee.kind or (i > 0 and hits[i - 1].link == h.link)) continue;
                count += 1;
                found = h.link;
            }
            if (count != 0) return .{ .link = if (count == 1) found else none, .candidates = count };
        }
        return .{};
    }
    return .{};
}

pub fn subViMatch(c: *const Ctx, uses: Uses, r: u32, code: u16) Match {
    const name = c.trimmedLabel(r);
    if (isStaticReference(code) and std.ascii.eqlIgnoreCase(name, ownName(c))) return .{};
    const used = usedBy(c, uses, r, code);
    if (used.candidates != 0) return used;
    if (!endsWithVi(name)) return .{};
    for (callees(code)) |callee| {
        const m = matchIn(c, name, callee);
        if (m.candidates != 0) return m;
    }
    return .{};
}

fn ownName(c: *const Ctx) []const u8 {
    for (c.doc.get(.section)) |s| {
        if (s.name_order == 0) return c.pool[s.name.at..][0..s.name.len];
    }
    return "";
}

fn matchIn(c: *const Ctx, name: []const u8, callee: Callee) Match {
    const doc = c.doc;
    const lists = doc.get(.link_list);
    const sections = doc.get(.section);
    const links = doc.get(.link);
    const parts = doc.get(.link_part);
    const texts = doc.get(.text);
    var found: u32 = none;
    var count: u32 = 0;
    for (sections) |s| {
        if (s.tag != tags.libd) continue;
        if (s.body_table != Table.link_list.id()) return .{};
        const l = lists[s.body];
        for (l.links_first..l.links_first + l.links_count) |k| {
            const link = links[k];
            if (link.kind != callee.kind) continue;
            if (!(if (callee.by_text) textPart(c, parts, link, name) else lastName(c, parts, texts, link, name))) continue;
            count += 1;
            if (found == none) found = @intCast(k);
        }
        return .{ .link = if (count == 1) found else none, .candidates = count };
    }
    return .{};
}

fn lastName(c: *const Ctx, parts: []const rows.LinkPart, texts: []const rows.Text, link: rows.Link, name: []const u8) bool {
    const link_name = links_file.firstName(parts, link) orelse return false;
    if (link_name.count == 0) return false;
    const last = texts[link_name.first + link_name.count - 1].text;
    return std.ascii.eqlIgnoreCase(c.pool[last.at..][0..last.len], name);
}

fn textPart(c: *const Ctx, parts: []const rows.LinkPart, link: rows.Link, name: []const u8) bool {
    for (parts[link.parts_first..][0..link.parts_count]) |p| {
        if (p.kind == @backingInt(links_file.PartKind.text) and std.ascii.eqlIgnoreCase(c.pool[p.bytes.at..][0..p.bytes.len], name)) return true;
    }
    return false;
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

pub fn directionOf(c: *const Ctx, e: u32, constant: bool) Direction {
    if (panelIndicator(c, e)) |ind| return if (ind) .sink else .source;
    if (isSink(c, e)) return .sink;
    if (constant) return .source;
    var parts = c.children(e);
    const part_flags = if (parts.next()) |part| c.objects[part].flags else 0;
    if (part_flags & graph.flag.part_gives != 0) return .source;
    return if (part_flags != 0) .sink else .unknown;
}

pub fn frameOf(c: *const Ctx, s: *const structures.Out, r: u32) u32 {
    var p = c.parent(r);
    while (p != none) : (p = c.parent(p)) {
        if (s.frame_of[p] != none) return s.frame_of[p];
    }
    return none;
}

fn inPlaceFrame(c: *const Ctx, s: *const structures.Out, r: u32) bool {
    const p = c.parent(r);
    if (p == none or s.frame_of[p] == none) return false;
    const srow = s.frames.items[s.frame_of[p]].structure;
    if (srow == none) return false;
    const st = s.structures.items[srow];
    return st.kind == @backingInt(structures.Kind.in_place);
}

fn rootOf(c: *const Ctx, r: u32) u32 {
    var at = r;
    while (c.objects[at].parent != none) at = c.objects[at].parent;
    return at;
}

pub fn insideOf(c: *const Ctx, s: *const structures.Out, node_of: []const u32, r: u32) u32 {
    var p = c.parent(r);
    while (p != none) : (p = c.parent(p)) {
        if (c.objects[p].role != @backingInt(cat.Role.frame) or s.frame_of[p] != none) continue;
        var q = c.parent(p);
        while (q != none) : (q = c.parent(q)) {
            if (node_of[q] != none) return node_of[q];
        }
        return none;
    }
    return none;
}

fn typeName(c: *const Ctx, type_row: u32) Span {
    const types = c.doc.get(.type);
    var row = type_row;
    for (0..typedef_depth) |_| {
        if (row == none or row >= types.len) return .empty;
        const t = types[row];
        if (t.has_label != 0) return graph.trimmedSpan(c, t.label);
        if (t.shape != @backingInt(types_file.Shape.typedef)) return .empty;
        row = t.b;
    }
    return .empty;
}

fn autoIndexes(c: *const Ctx, record: u32) bool {
    var it = c.children(record);
    while (it.next()) |k| {
        if (c.code(k) == class.tunnel_indexer and c.objects[k].flags != 0) return true;
    }
    return false;
}

const Pending = struct { node: u32, holder: u32, role: Role, flags: u8 };

const PairKind = enum { shift, condition, in_place };

const Pair = struct { a: u32, b: u32, kind: PairKind };

const Side = struct { anchor: u32 = none, indices: std.ArrayList(u32) = .empty, elements: std.ArrayList(u32) = .empty, left: bool };

const Builder = struct {
    c: *const Ctx,
    x: *const attach.Index,
    s: *const structures.Out,
    o: *Out,
    owner: []u32,
    role_of: []u8,
    border_of: []u32,
    anchor_of: []u32,
    right_of: []u32,
    pending: std.ArrayList(Pending) = .empty,
    pairs: std.ArrayList(Pair) = .empty,

    fn deinit(b: *Builder) void {
        b.pending.deinit(gpa);
        b.pairs.deinit(gpa);
    }

    fn add(b: *Builder, node: u32, e: u32, role: Role, flags: u8, border: u32) error{OutOfMemory}!void {
        if (b.owner[e] != none) return;
        b.owner[e] = node;
        if (b.border_of[e] == none) b.border_of[e] = border;
        const r: Role = if (b.role_of[e] != no_role) @fromBackingInt(b.role_of[e]) else role;
        try b.pending.append(gpa, .{ .node = node, .holder = e, .role = r, .flags = flags });
    }

    fn open(b: *Builder, r: u32, kind: Kind, what: u32, frame: u32) error{OutOfMemory}!u32 {
        const row: u32 = @intCast(b.o.nodes.items.len);
        b.o.node_of[r] = row;
        try b.o.nodes.append(gpa, .{ .object = r, .kind = @backingInt(kind), .what = what, .variant = 0, .frame = frame, .inside = insideOf(b.c, b.s, b.o.node_of, r), .terminals_first = 0, .terminals_count = 0, .candidates = 0, .text = .empty, .path = .empty, .path_base = @backingInt(paths.Base.other), .path_parts_first = 0, .path_parts_count = 0, .diagram = rootOf(b.c, r) });
        return row;
    }

    fn holders(b: *Builder, rec: u32, out: *std.ArrayList(u32)) error{OutOfMemory}!void {
        const c = b.c;
        out.clearRetainingCapacity();
        for ([_]u32{ graph.ref_kind.child, graph.ref_kind.dco }) |kind| {
            var it = c.refsOf(rec, kind);
            while (it.next()) |oid| {
                const m = c.findNear(rec, oid);
                if (m == none or c.code(m) != class.terminal_holder) continue;
                if (std.mem.indexOfScalar(u32, out.items, m) == null) try out.append(gpa, m);
            }
        }
    }

    fn inner(b: *Builder, structure: u32, h: u32) bool {
        const c = b.c;
        var p = c.parent(h);
        while (p != none) : (p = c.parent(p)) {
            if (c.code(p) != class.frame) continue;
            const f = b.s.frame_of[p];
            return f != none and b.s.frames.items[f].structure == b.s.structure_of[structure];
        }
        return false;
    }

    fn records(b: *Builder, node: u32, structure: u32, holder: u32) error{OutOfMemory}!void {
        const c = b.c;
        if (c.code(holder) != class.terminal_holder) return;
        var it = c.children(holder);
        while (it.next()) |rec| {
            if (roleOf(c.code(rec)) != null) try b.record(node, structure, rec);
        }
    }

    fn record(b: *Builder, node: u32, structure: u32, rec: u32) error{OutOfMemory}!void {
        const c = b.c;
        const role = roleOf(c.code(rec)).?;
        var flags: u8 = if (autoIndexes(c, rec)) Flags.auto_index else 0;
        if (role == .loop_condition and c.objects[rec].flags & stop_if_true == 0) flags |= Flags.inverted;
        var list: std.ArrayList(u32) = .empty;
        defer list.deinit(gpa);
        try b.holders(rec, &list);
        for (list.items) |m| try b.add(node, m, role, flags, rec);
        var it = c.children(rec);
        while (it.next()) |k| {
            if (roleOf(c.code(k)) != null) try b.record(node, structure, k);
        }
        if (role != .shift_left) return;
        const partner = b.rightOf(rec);
        if (partner == none) return;
        var other: std.ArrayList(u32) = .empty;
        defer other.deinit(gpa);
        try b.holders(partner, &other);
        for (list.items) |l| {
            for (other.items) |r| {
                if (b.inner(structure, l) == b.inner(structure, r)) {
                    try b.pairs.append(gpa, .{ .a = l, .b = r, .kind = .shift });
                    break;
                }
            }
        }
    }

    fn facing(b: *const Builder, n: rows.Node, e: u32) u32 {
        if (n.kind != @backingInt(Kind.structure)) return n.frame;
        const f = frameOf(b.c, b.s, e);
        return if (f != none and b.s.frames.items[f].structure == n.what) f else n.frame;
    }

    fn rightOf(b: *Builder, rec: u32) u32 {
        const c = b.c;
        var it = c.children(rec);
        while (it.next()) |k| if (c.code(k) == class.right_shift_register) return k;
        for (c.refs(rec)) |k| {
            const t = c.references[k].target;
            if (t != none and c.range_of[t] == c.range_of[rec] and c.code(t) == class.right_shift_register) return t;
        }
        const p = c.parent(rec);
        if (p != none and c.code(p) == class.right_shift_register) return p;
        return b.right_of[rec];
    }

    fn recordBox(b: *Builder, rec: u32) ?graph.Rect {
        return b.c.bounds(rec) orelse b.c.facts[rec].term_bounds;
    }

    fn conditions(b: *Builder, structure: u32) error{OutOfMemory}!void {
        const c = b.c;
        var recs: std.ArrayList(u32) = .empty;
        defer recs.deinit(gpa);
        for (structure + 1..c.objects[structure].end) |ri| {
            const r: u32 = @intCast(ri);
            const code = c.code(r);
            if (code != class.tunnel_condition and code != class.loop_tunnel) continue;
            if (!b.belongs(structure, r)) continue;
            try recs.append(gpa, r);
        }
        var hs: std.ArrayList(u32) = .empty;
        defer hs.deinit(gpa);
        var ts: std.ArrayList(u32) = .empty;
        defer ts.deinit(gpa);
        for (recs.items) |cond| {
            if (c.code(cond) != class.tunnel_condition) continue;
            const at = b.recordBox(cond) orelse continue;
            for (recs.items) |tun| {
                if (c.code(tun) != class.loop_tunnel) continue;
                try b.holders(tun, &ts);
                var outer: u32 = none;
                for (ts.items) |h| {
                    if (!b.inner(structure, h)) outer = h;
                }
                if (outer != none and isSink(c, outer)) continue;
                const box = b.recordBox(tun) orelse continue;
                if (box.left != at.left or at.top -% box.top != condition_below_tunnel) continue;
                const target = if (outer != none) outer else if (ts.items.len != 0) ts.items[0] else continue;
                try b.holders(cond, &hs);
                for (hs.items) |h| {
                    if (b.border_of[h] == none) b.border_of[h] = cond;
                    try b.pairs.append(gpa, .{ .a = h, .b = target, .kind = .condition });
                }
                break;
            }
        }
    }

    fn belongs(b: *Builder, structure: u32, rec: u32) bool {
        const c = b.c;
        var p = c.parent(rec);
        while (p != none) : (p = c.parent(p)) {
            if (p == structure) return true;
            if (c.code(p) != class.terminal_holder and c.code(p) != class.sequence_frame and roleOf(c.code(p)) == null) return false;
        }
        return false;
    }

    fn inPlace(b: *Builder, node: u32, structure: u32) error{OutOfMemory}!void {
        const c = b.c;
        const srow = b.s.structure_of[structure];
        const st = b.s.structures.items[srow];
        if (st.frames_count != 1) return;
        const frame = b.s.frames.items[st.frames_first].object;
        var sides: [2]std.ArrayList(Side) = .{ .empty, .empty };
        defer for (&sides) |*list| {
            for (list.items) |*x| {
                x.indices.deinit(gpa);
                x.elements.deinit(gpa);
            }
            list.deinit(gpa);
        };
        var members: std.ArrayList(u32) = .empty;
        defer members.deinit(gpa);
        var it = c.children(frame);
        while (it.next()) |n| {
            const code = c.code(n);
            if (code != in_place_array_node and code != in_place_cluster_node) continue;
            var side: Side = .{ .left = c.objects[n].flags & in_place_left != 0 };
            var hs = c.children(n);
            while (hs.next()) |h| {
                if (c.code(h) != class.terminal_holder) continue;
                var first = c.children(h);
                const rec = first.next() orelse continue;
                if (b.border_of[h] == none) b.border_of[h] = rec;
                const bits = c.objects[rec].flags & in_place_kind_mask;
                if (bits == 0) {
                    b.role_of[h] = @backingInt(Role.in_place_element);
                    try side.elements.append(gpa, h);
                    continue;
                }
                try b.holders(rec, &members);
                var outer: u32 = none;
                for (members.items) |m| if (c.parent(m) == structure) {
                    outer = m;
                    break;
                };
                if (outer == none) continue;
                if (bits == in_place_array_bits) {
                    side.anchor = outer;
                    b.anchor_of[n] = outer;
                    try b.add(node, outer, .in_place_array, 0, rec);
                } else {
                    try side.indices.append(gpa, outer);
                    try b.add(node, outer, .in_place_index, 0, rec);
                }
            }
            try sides[@intFromBool(code == in_place_cluster_node)].append(gpa, side);
        }
        for (&sides) |*list| {
            var lefts: std.ArrayList(*Side) = .empty;
            defer lefts.deinit(gpa);
            var rights: std.ArrayList(*Side) = .empty;
            defer rights.deinit(gpa);
            for (list.items) |*x| try (if (x.left) &lefts else &rights).append(gpa, x);
            for (lefts.items, 0..) |l, i| {
                if (i >= rights.items.len) break;
                const r = rights.items[i];
                if (l.anchor != none and r.anchor != none) try b.pairs.append(gpa, .{ .a = l.anchor, .b = r.anchor, .kind = .in_place });
                for (l.elements.items, 0..) |e, k| if (k < r.elements.items.len) try b.pairs.append(gpa, .{ .a = e, .b = r.elements.items[k], .kind = .in_place });
                for (l.indices.items, 0..) |e, k| if (k < r.indices.items.len) try b.pairs.append(gpa, .{ .a = e, .b = r.indices.items[k], .kind = .in_place });
            }
        }
    }

    fn nodeAbove(b: *Builder, r: u32) u32 {
        var p = r;
        while (p != none) : (p = b.c.parent(p)) {
            if (b.o.node_of[p] != none) return b.o.node_of[p];
        }
        return none;
    }

    fn orphans(b: *Builder) error{OutOfMemory}!void {
        const c = b.c;
        for (c.references) |ref| {
            if (ref.kind != graph.ref_kind.child or ref.owner == none or ref.target == none) continue;
            const h = ref.target;
            if (b.owner[h] != none or c.code(h) != class.terminal_holder or c.code(ref.owner) == class.signal) continue;
            if (c.range_of[h] != c.range_of[ref.owner]) continue;
            const node = b.nodeAbove(ref.owner);
            if (node == none) continue;
            const owner_role = roleOf(c.code(ref.owner));
            const flags: u8 = if (autoIndexes(c, ref.owner)) Flags.auto_index else 0;
            try b.add(node, h, owner_role orelse .plain, flags, if (owner_role != null) ref.owner else none);
        }
    }

    fn emit(b: *Builder) error{OutOfMemory}!void {
        const c = b.c;
        const counts = try gpa.alloc(u32, b.o.nodes.items.len + 1);
        defer gpa.free(counts);
        @memset(counts, 0);
        for (b.pending.items) |p| counts[p.node + 1] += 1;
        for (1..counts.len) |k| counts[k] += counts[k - 1];
        for (b.o.nodes.items, 0..) |*n, k| {
            n.terminals_first = counts[k];
            n.terminals_count = counts[k + 1] - counts[k];
        }
        try b.o.terminals.resize(gpa, b.pending.items.len);
        const next = counts[0..b.o.nodes.items.len];
        for (b.pending.items) |p| {
            const row = next[p.node];
            next[p.node] += 1;
            const e = p.holder;
            const n = b.o.nodes.items[p.node];
            var t: rows.Terminal = .{ .object = e, .node = p.node, .index = row - n.terminals_first, .wire = none, .stands_for = none, .type = c.objects[e].type, .direction = @backingInt(directionOf(c, e, n.kind == @backingInt(Kind.constant))), .role = @backingInt(p.role), .flags = p.flags, .reserved = 0, .pair = none, .frame = b.facing(n, e), .border = b.border_of[e], .part_flags = 0, .glyph = c.facts[e].term_bmp orelse none, .name = .empty, .attach = .{ 0, 0 }, .rect = .{ 0, 0, 0, 0 } };
            if (c.firstRef(e, graph.ref_kind.dco)) |oid| t.stands_for = c.find(oid);
            var parts = c.children(e);
            if (parts.next()) |part| {
                t.part_flags = c.objects[part].flags;
                if (t.glyph == none) t.glyph = c.facts[part].term_bmp orelse none;
                t.name = typeName(c, c.objects[part].type);
            }
            if (t.glyph == none and t.border != none) t.glyph = c.facts[t.border].term_bmp orelse none;
            const child = b.x.dcoChild(e);
            const attach_rect = b.x.attachRect(e);
            const rect = attach_rect orelse if (c.code(e) == class.panel_terminal and !c.predates_terms) c.bounds(e) else if (child) |d| d.rect else null;
            if (rect) |r| {
                t.rect = .{ r.left, r.top, r.right, r.bottom };
                t.flags |= Flags.has_rect;
            }
            const point = b.x.pointFrom(attach_rect, e) orelse if (child) |d| d.centre else b.x.primitiveAttach(e);
            if (point) |q| {
                t.flags |= Flags.has_attach;
                t.attach = .{ q.x, q.y };
            }
            b.o.terminal_of[e] = row;
            b.o.terminals.items[row] = t;
        }
        for (b.pairs.items) |p| {
            const ta = b.o.terminal_of[p.a];
            const tb = b.o.terminal_of[p.b];
            if (ta == none or tb == none) continue;
            if (b.o.terminals.items[ta].pair == none) b.o.terminals.items[ta].pair = tb;
            if (b.o.terminals.items[tb].pair == none) b.o.terminals.items[tb].pair = ta;
        }
        for (b.o.nodes.items) |*n| {
            if (n.kind != @backingInt(Kind.border)) continue;
            const anchor = b.anchor_of[n.object];
            if (anchor != none) n.what = b.o.terminal_of[anchor];
        }
    }
};

const no_role = 0xff;

const Form = struct { primitive: u32, bits: u32 };

const primitive_id = struct {
    const type_cast = 1166;
    const read_from_text_file = 8070;
};

const forms = [_]Form{
    .{ .primitive = primitive_id.read_from_text_file, .bits = graph.flag.read_lines },
    .{ .primitive = primitive_id.type_cast, .bits = graph.flag.convert_legacy },
};

fn primitiveVariant(id: u32, flags: u32) u32 {
    for (forms) |f| if (f.primitive == id) return flags & f.bits;
    return 0;
}

pub fn build(c: *const Ctx, x: *const attach.Index, s: *const structures.Out, k: *const constants.Out) error{OutOfMemory}!Out {
    var o: Out = .{};
    errdefer o.deinit();
    o.node_of = try gpa.alloc(u32, c.objects.len);
    @memset(o.node_of, none);
    o.terminal_of = try gpa.alloc(u32, c.objects.len);
    @memset(o.terminal_of, none);
    const owner = try gpa.alloc(u32, c.objects.len);
    defer gpa.free(owner);
    @memset(owner, none);
    const role_of = try gpa.alloc(u8, c.objects.len);
    defer gpa.free(role_of);
    @memset(role_of, no_role);
    const border_of = try gpa.alloc(u32, c.objects.len);
    defer gpa.free(border_of);
    @memset(border_of, none);
    const anchor_of = try gpa.alloc(u32, c.objects.len);
    defer gpa.free(anchor_of);
    @memset(anchor_of, none);
    const right_of = try gpa.alloc(u32, c.objects.len);
    defer gpa.free(right_of);
    @memset(right_of, none);
    for (c.references) |ref| {
        if (ref.owner == none or ref.target == none or c.range_of[ref.owner] != c.range_of[ref.target]) continue;
        if (c.code(ref.owner) == class.right_shift_register and c.code(ref.target) == class.left_shift_register and right_of[ref.target] == none) right_of[ref.target] = ref.owner;
    }
    var b: Builder = .{ .c = c, .x = x, .s = s, .o = &o, .owner = owner, .role_of = role_of, .border_of = border_of, .anchor_of = anchor_of, .right_of = right_of };
    defer b.deinit();
    var uses = try Uses.of(c);
    defer uses.deinit();
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (!c.isDiagram(r)) continue;
        const code = obj.class_code;
        const frame = frameOf(c, s, r);
        if (code == class.panel_terminal) {
            const n = try b.open(r, .panel_terminal, none, frame);
            try b.add(n, r, .plain, 0, none);
            continue;
        }
        if (code == class.constant) {
            const n = try b.open(r, .constant, k.constant_of[r], frame);
            const p = c.parent(r);
            if (p != none and x.endpointConstant(p) == r) try b.add(n, p, .plain, 0, none);
            continue;
        }
        if (s.structure_of[r] != none) {
            const n = try b.open(r, .structure, s.structure_of[r], frame);
            var it = c.children(r);
            while (it.next()) |ch| {
                if (roleOf(c.code(ch)) != null) {
                    try b.record(n, r, ch);
                } else if (c.code(ch) == class.sequence_frame) {
                    var inner_it = c.children(ch);
                    while (inner_it.next()) |h| try b.records(n, r, h);
                } else {
                    try b.records(n, r, ch);
                }
            }
            if (code == class.in_place) try b.inPlace(n, r);
            try b.conditions(r);
            it = c.children(r);
            while (it.next()) |ch| {
                if (c.code(ch) == class.terminal_holder) try b.add(n, ch, .plain, 0, none);
            }
            continue;
        }
        if (obj.role != @backingInt(cat.Role.node)) continue;
        var kind: Kind = .other;
        var what: u32 = none;
        var variant: u32 = 0;
        var candidates: u32 = 0;
        if (code == class.primitive) {
            kind = .primitive;
            what = c.facts[r].prim_res orelse none;
            variant = primitiveVariant(what, obj.flags);
        } else if (isSubViCall(code)) {
            kind = .sub_vi;
            const m = subViMatch(c, uses, r, code);
            what = m.link;
            candidates = m.candidates;
        } else if (code == class.xnode) {
            kind = .xnode;
            what = imageRow(c, c.facts[r].image_id);
        } else if (code == class.call_library) {
            kind = .foreign_call;
        } else if (borderKind(code)) |bk| {
            if (inPlaceFrame(c, s, r)) {
                kind = .border;
                variant = @backingInt(bk);
            }
        }
        const n = try b.open(r, kind, what, frame);
        o.nodes.items[n].variant = variant;
        o.nodes.items[n].candidates = candidates;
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
            if (c.code(h) == class.terminal_holder) try b.add(n, h, .plain, 0, none);
        }
    }
    try b.orphans();
    try b.emit();
    return o;
}
