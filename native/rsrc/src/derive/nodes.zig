//! DRAFT: Builds `node` and `terminal`: one node per diagram object that data flows through, with its kind,
//! frame and path, and one terminal per place a wire can attach to it, with its direction.

const attach = @import("attach.zig");
const cat = @import("../catalog/classes.zig");
const constants = @import("constants.zig");
const declarations = @import("../declarations.zig");
const lw = @import("../labwright_rsrc.zig");
const meet = @import("wire/meet.zig");
const ObjectGraph = @import("ObjectGraph.zig");
const schema = @import("../schema.zig");
const std = @import("std");
const structures = @import("structures.zig");
const TextSpan = lw.Span(.text);
const codes = @import("../catalog/codes.zig");
const TerminalRole = lw.Derived.Terminal.Role;
const TerminalFlags = lw.Derived.Terminal.Flags;
const none = schema.none;

fn imageRow(c: *const ObjectGraph, id: ?u32) u32 {
    const want: i32 = @bitCast(id orelse return none);
    const sections = c.doc.stored.sections;
    for (c.doc.stored.images, 0..) |img, k| {
        const s = img.section.get(sections) orelse continue;
        if (s.tag == codes.tagOf(.DSIM) and s.id == want) return @intCast(k);
    }
    return none;
}

const condition_below_tunnel = 9;
const in_place_left = 0x10000;
const in_place_kind_mask = 0xe00000;
const in_place_array_bits = 0x800000;
const typedef_depth = @import("../section/types.zig").typedef_depth;

const tags = struct {
    const iuvi: lw.Fourcc = .of("IUVI");
    const pupv: lw.Fourcc = .of("PUPV");
    const svvi: lw.Fourcc = .of("SVVI");
    const dyom: lw.Fourcc = .of("DyOM");
};

fn callees(code: cat.DiagramClass) []const lw.Fourcc {
    return switch (code) {
        .polymorphic_vi_call => &.{ tags.pupv, tags.iuvi },
        .strict_static_vi_reference => &.{ tags.svvi, tags.iuvi },
        .class_method_call, .class_method_call0124 => &.{ tags.dyom, tags.iuvi },
        else => &.{tags.iuvi},
    };
}

fn roleOf(code: cat.DiagramClass) ?TerminalRole {
    return switch (code) {
        .loop_tunnel, .case_tunnel, .disable_tunnel, .in_place_border_terminal => .tunnel,
        .left_shift_register => .shift_left,
        .right_shift_register => .shift_right,
        .iteration_terminal => .iteration,
        .count_terminal => .count,
        .conditional_terminal => .loop_condition,
        .for_loop_conditional_terminal => .tunnel_condition,
        .case_selector_terminal => .selector,
        .sequence_tunnel, .sequence_local => .sequence_tunnel,
        .sequence_frame_tunnel => .frame_tunnel,
        else => null,
    };
}

fn isSubViCall(code: cat.DiagramClass) bool {
    return switch (code) {
        .sub_vi_call, .polymorphic_vi_call, .class_method_call, .strict_static_vi_reference, .class_method_call0124 => true,
        else => false,
    };
}

pub const Built = struct {
    nodes: std.ArrayList(lw.Derived.Node) = .empty,
    terminals: std.ArrayList(lw.Derived.Terminal) = .empty,
    node_of: []u32 = &.{},
    terminal_of: []u32 = &.{},

    pub fn deinit(o: *Built, gpa: std.mem.Allocator) void {
        o.nodes.deinit(gpa);
        o.terminals.deinit(gpa);
        gpa.free(o.node_of);
        gpa.free(o.terminal_of);
    }
};

fn borderKind(code: cat.DiagramClass) ?lw.Derived.Node.BorderKind {
    return switch (code) {
        .in_place_node014f => .array_element,
        .in_place_node0150 => .cluster_member,
        .in_place_node0152, .in_place_node0153 => .other,
        else => null,
    };
}

const Use = struct { oid: u32, link: u32 };

fn lessUse(_: void, a: Use, b: Use) bool {
    return a.oid < b.oid or (a.oid == b.oid and a.link < b.link);
}

const Uses = struct {
    items: []Use = &.{},

    fn of(c: *const ObjectGraph) error{OutOfMemory}!Uses {
        const gpa = c.doc.gpa;
        const doc = c.doc;
        const lists = doc.stored.link_lists;
        const links = doc.stored.links;
        const parts = doc.stored.link_parts;
        const words = doc.stored.words;
        var out: std.ArrayList(Use) = .empty;
        errdefer out.deinit(gpa);
        for (doc.stored.sections) |sec| {
            if (sec.tag != codes.tagOf(.LIbd) or sec.body_table != .link_list) continue;
            const l = sec.body.at(lists);
            for (l.links.slice(links), l.links.first.index()..) |link, k| {
                for (link.parts.slice(parts)) |p| {
                    if (p.kind != .words) continue;
                    switch (p.slot) {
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

    fn deinit(u: *Uses, gpa: std.mem.Allocator) void {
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

fn usedBy(c: *const ObjectGraph, uses: Uses, r: u32, code: cat.DiagramClass) u32 {
    var d = r;
    while (d < c.objects[r].end) : (d += 1) {
        const hits = uses.linksOf(c.objects[d].oid);
        if (hits.len == 0) continue;
        const links = c.doc.stored.links;
        for (callees(code)) |kind| {
            var found: u32 = none;
            var count: u32 = 0;
            for (hits, 0..) |h, i| {
                if (links[h.link].kind != kind or (i > 0 and hits[i - 1].link == h.link)) continue;
                count += 1;
                found = h.link;
            }
            if (count != 0) return if (count == 1) found else none;
        }
    }
    return none;
}

fn subViMatch(c: *const ObjectGraph, uses: Uses, r: u32, code: cat.DiagramClass) u32 {
    const name = c.trimmedLabel(r);
    if (code == .strict_static_vi_reference and std.ascii.eqlIgnoreCase(name, ownName(c))) return none;
    return usedBy(c, uses, r, code);
}

fn ownName(c: *const ObjectGraph) []const u8 {
    for (c.doc.stored.sections) |s| {
        if (s.name_order.unwrap() == 0) return c.pool[s.name.at..][0..s.name.len];
    }
    return "";
}

fn panelIndicator(c: *const ObjectGraph, e: u32) ?bool {
    if (c.class(e) != .panel_terminal) return null;
    const oid = c.firstRef(e, .dcoRef) orelse return null;
    const d = c.find(oid);
    if (d == none or c.isDiagram(d)) return null;
    if (c.panelClass(d) != .dco or !c.facts[d].has_type_desc) return null;
    return c.objects[d].flags.indicator;
}

fn isSink(c: *const ObjectGraph, e: u32) bool {
    if (panelIndicator(c, e)) |ind| return ind;
    const flags = c.objects[e].flags;
    return flags.sink or flags.input;
}

pub fn directionOf(c: *const ObjectGraph, e: u32, constant: bool) lw.Derived.Terminal.Direction {
    if (panelIndicator(c, e)) |ind| return if (ind) .sink else .source;
    const flags = c.objects[e].flags;
    if (flags.sink) return .sink;
    var parts = c.children(e);
    const part_flags: lw.Derived.Object.Flags = if (parts.next()) |part| c.objects[part].flags else .{};
    if (part_flags.indicator) return .source;
    if (flags.input) return .sink;
    if (constant) return .source;
    return if (word(part_flags) != 0) .sink else .unknown;
}

fn word(flags: lw.Derived.Object.Flags) u32 {
    return @bitCast(flags);
}

pub fn frameOf(c: *const ObjectGraph, s: *const structures.Built, r: u32) u32 {
    var it = c.ancestors(r);
    while (it.next()) |p| if (s.frame_of[p] != none) return s.frame_of[p];
    return none;
}

fn inPlaceFrame(c: *const ObjectGraph, s: *const structures.Built, r: u32) bool {
    const p = c.parent(r) orelse return false;
    if (s.frame_of[p] == none) return false;
    const st = (s.frames.items[s.frame_of[p]].structure.unwrap() orelse return false).get(s.structures.items) orelse return false;
    return st.kind == .in_place;
}

fn rootOf(c: *const ObjectGraph, r: u32) u32 {
    var at = r;
    while (c.objects[at].parent.unwrap()) |p| at = p.index();
    return at;
}

pub fn insideOf(c: *const ObjectGraph, s: *const structures.Built, node_of: []const u32, r: u32) u32 {
    var it = c.ancestors(r);
    while (it.next()) |p| {
        if (c.objects[p].role != .frame or s.frame_of[p] != none) continue;
        var up = c.ancestors(p);
        while (up.next()) |q| if (node_of[q] != none) return node_of[q];
        return none;
    }
    return none;
}

fn typeName(c: *const ObjectGraph, type_row: u32) TextSpan {
    const types = c.doc.stored.types;
    var row = type_row;
    for (0..typedef_depth) |_| {
        if (row == none or row >= types.len) return .empty;
        const t = types[row];
        if (t.has_label) return ObjectGraph.trimmedSpan(c, t.label);
        if (t.shape != .typedef) return .empty;
        row = t.b;
    }
    return .empty;
}

fn autoIndexes(c: *const ObjectGraph, record: u32) bool {
    var it = c.children(record);
    while (it.next()) |k| {
        if (c.class(k) == .tunnel_indexer and word(c.objects[k].flags) != 0) return true;
    }
    return false;
}

const Pending = struct { node: u32, holder: u32, role: TerminalRole, flags: TerminalFlags };

const PairKind = enum { shift, condition, in_place };

const Pair = struct { a: u32, b: u32, kind: PairKind };

const Side = struct { anchor: u32 = none, indices: std.ArrayList(u32) = .empty, elements: std.ArrayList(u32) = .empty, left: bool };

const Builder = struct {
    graph: *const ObjectGraph,
    attach: *const attach.Index,
    structures: *const structures.Built,
    out: *Built,
    owner: []u32,
    role_of: []u8,
    border_of: []u32,
    anchor_of: []u32,
    pending: std.ArrayList(Pending) = .empty,
    pairs: std.ArrayList(Pair) = .empty,

    fn deinit(b: *Builder) void {
        const gpa = b.graph.doc.gpa;
        b.pending.deinit(gpa);
        b.pairs.deinit(gpa);
    }

    fn add(b: *Builder, node: u32, e: u32, role: TerminalRole, flags: TerminalFlags, border: u32) error{OutOfMemory}!void {
        const gpa = b.graph.doc.gpa;
        if (b.owner[e] != none) return;
        b.owner[e] = node;
        if (b.border_of[e] == none) b.border_of[e] = border;
        const r: TerminalRole = if (b.role_of[e] != no_role) @fromBackingInt(b.role_of[e]) else role;
        try b.pending.append(gpa, .{ .node = node, .holder = e, .role = r, .flags = flags });
    }

    fn open(b: *Builder, r: u32, kind: lw.Derived.Node.Kind, what: u32, frame: u32) error{OutOfMemory}!u32 {
        const gpa = b.graph.doc.gpa;
        const row: u32 = @intCast(b.out.nodes.items.len);
        b.out.node_of[r] = row;
        try b.out.nodes.append(gpa, declarations.row(lw.Derived.Node, .{
            .object = .of(r),
            .kind = kind,
            .what = .wrap(what),
            .border = .other,
            .frame = .of(frame),
            .inside = .wrap(.of(insideOf(b.graph, b.structures, b.out.node_of, r))),
            .path_base = .none,
            .diagram = .of(rootOf(b.graph, r)),
        }));
        return row;
    }

    fn holders(b: *Builder, rec: u32, out: *std.ArrayList(u32)) error{OutOfMemory}!void {
        const gpa = b.graph.doc.gpa;
        const c = b.graph;
        out.clearRetainingCapacity();
        for ([_]cat.ReferenceId{ .childRef, .dcoRef }) |kind| {
            var it = c.refsOf(rec, kind);
            while (it.next()) |oid| {
                const m = c.findNear(rec, oid);
                if (m == none or c.class(m) != .terminal_holder) continue;
                if (std.mem.findScalar(u32, out.items, m) == null) try out.append(gpa, m);
            }
        }
    }

    fn inner(b: *Builder, structure: u32, h: u32) bool {
        const c = b.graph;
        var it = c.ancestors(h);
        while (it.next()) |p| {
            if (c.class(p) != .frame) continue;
            const f = b.structures.frame_of[p];
            return f != none and @backingInt(b.structures.frames.items[f].structure) == b.structures.structure_of[structure];
        }
        return false;
    }

    fn records(b: *Builder, node: u32, structure: u32, holder: u32) error{OutOfMemory}!void {
        const c = b.graph;
        if (c.class(holder) != .terminal_holder) return;
        var it = c.children(holder);
        while (it.next()) |rec| {
            if (roleOf(c.class(rec)) != null) try b.record(node, structure, rec);
        }
    }

    fn record(b: *Builder, node: u32, structure: u32, rec: u32) error{OutOfMemory}!void {
        const gpa = b.graph.doc.gpa;
        const c = b.graph;
        const role = roleOf(c.class(rec)).?;
        var flags: TerminalFlags = .{ .auto_index = autoIndexes(c, rec) };
        if (role == .loop_condition and !c.objects[rec].flags.concatenate) flags.inverted = true;
        var list: std.ArrayList(u32) = .empty;
        defer list.deinit(gpa);
        try b.holders(rec, &list);
        for (list.items) |m| try b.add(node, m, role, flags, rec);
        var it = c.children(rec);
        while (it.next()) |k| {
            if (roleOf(c.class(k)) != null) try b.record(node, structure, k);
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

    fn facing(b: *const Builder, n: lw.Derived.Node, e: u32) u32 {
        if (n.kind != .structure) return n.frame.index();
        const f = frameOf(b.graph, b.structures, e);
        return if (f != none and @backingInt(b.structures.frames.items[f].structure) == @backingInt(n.what)) f else n.frame.index();
    }

    fn rightOf(b: *Builder, rec: u32) u32 {
        const c = b.graph;
        var it = c.children(rec);
        while (it.next()) |k| if (c.class(k) == .right_shift_register) return k;
        for (c.refs(rec)) |k| {
            const t = (c.references[k].target.unwrap() orelse continue).index();
            if (c.range_of[t] == c.range_of[rec] and c.class(t) == .right_shift_register) return t;
        }
        return none;
    }

    fn recordBox(b: *Builder, rec: u32) ?ObjectGraph.Rect {
        return b.graph.bounds(rec) orelse b.graph.facts[rec].term_bounds;
    }

    fn conditions(b: *Builder, structure: u32) error{OutOfMemory}!void {
        const gpa = b.graph.doc.gpa;
        const c = b.graph;
        var recs: std.ArrayList(u32) = .empty;
        defer recs.deinit(gpa);
        for (structure + 1..c.objects[structure].end) |ri| {
            const r: u32 = @intCast(ri);
            const code = c.class(r);
            if (code != .for_loop_conditional_terminal and code != .loop_tunnel) continue;
            if (!b.belongs(structure, r)) continue;
            try recs.append(gpa, r);
        }
        var hs: std.ArrayList(u32) = .empty;
        defer hs.deinit(gpa);
        var ts: std.ArrayList(u32) = .empty;
        defer ts.deinit(gpa);
        for (recs.items) |cond| {
            if (c.class(cond) != .for_loop_conditional_terminal) continue;
            const at = b.recordBox(cond) orelse continue;
            for (recs.items) |tun| {
                if (c.class(tun) != .loop_tunnel) continue;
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
        const c = b.graph;
        var it = c.ancestors(rec);
        while (it.next()) |p| {
            if (p == structure) return true;
            if (c.class(p) != .terminal_holder and c.class(p) != .sequence_frame and roleOf(c.class(p)) == null) return false;
        }
        return false;
    }

    fn inPlace(b: *Builder, node: u32, structure: u32) error{OutOfMemory}!void {
        const gpa = b.graph.doc.gpa;
        const c = b.graph;
        const srow = b.structures.structure_of[structure];
        const st = b.structures.structures.items[srow];
        if (st.frames.count != 1) return;
        const frame = st.frames.first.at(b.structures.frames.items).object.index();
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
            const code = c.class(n);
            if (code != .in_place_node014f and code != .in_place_node0150) continue;
            var side: Side = .{ .left = word(c.objects[n].flags) & in_place_left != 0 };
            var hs = c.children(n);
            while (hs.next()) |h| {
                if (c.class(h) != .terminal_holder) continue;
                var first = c.children(h);
                const rec = first.next() orelse continue;
                if (b.border_of[h] == none) b.border_of[h] = rec;
                const bits = word(c.objects[rec].flags) & in_place_kind_mask;
                if (bits == 0) {
                    b.role_of[h] = @backingInt(TerminalRole.in_place_element);
                    try side.elements.append(gpa, h);
                    continue;
                }
                try b.holders(rec, &members);
                const outer = for (members.items) |m| {
                    if (c.parent(m) == structure) break m;
                } else continue;
                if (bits == in_place_array_bits) {
                    side.anchor = outer;
                    b.anchor_of[n] = outer;
                    try b.add(node, outer, .in_place_array, .{}, rec);
                } else {
                    try side.indices.append(gpa, outer);
                    try b.add(node, outer, .in_place_index, .{}, rec);
                }
            }
            try sides[@intFromBool(code == .in_place_node0150)].append(gpa, side);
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

    fn nodeAbove(b: *Builder, r: u32) ?u32 {
        if (b.out.node_of[r] != none) return b.out.node_of[r];
        var it = b.graph.ancestors(r);
        while (it.next()) |p| if (b.out.node_of[p] != none) return b.out.node_of[p];
        return null;
    }

    fn orphans(b: *Builder) error{OutOfMemory}!void {
        const c = b.graph;
        for (c.references) |ref| {
            if (cat.referenceId(ref.record_id) != .childRef or ref.owner.is(none)) continue;
            const h = (ref.target.unwrap() orelse continue).index();
            const owner = ref.owner.index();
            if (b.owner[h] != none or c.class(h) != .terminal_holder or c.class(owner) == .signal) continue;
            if (c.range_of[h] != c.range_of[owner]) continue;
            const node = b.nodeAbove(owner) orelse continue;
            const owner_role = roleOf(c.class(owner));
            try b.add(node, h, owner_role orelse .plain, .{ .auto_index = autoIndexes(c, owner) }, if (owner_role != null) owner else none);
        }
    }

    fn emit(b: *Builder) error{OutOfMemory}!void {
        const gpa = b.graph.doc.gpa;
        const c = b.graph;
        const counts = try gpa.alloc(u32, b.out.nodes.items.len + 1);
        defer gpa.free(counts);
        @memset(counts, 0);
        for (b.pending.items) |p| counts[p.node + 1] += 1;
        for (1..counts.len) |k| counts[k] += counts[k - 1];
        for (b.out.nodes.items, 0..) |*n, k| {
            n.terminals = .{ .first = .of(counts[k]), .count = counts[k + 1] - counts[k] };
        }
        try b.out.terminals.resize(gpa, b.pending.items.len);
        const next = counts[0..b.out.nodes.items.len];
        for (b.pending.items) |p| {
            const row = next[p.node];
            next[p.node] += 1;
            const e = p.holder;
            const n = b.out.nodes.items[p.node];
            var t = declarations.row(lw.Derived.Terminal, .{
                .object = .of(e),
                .node = .of(p.node),
                .index = row - n.terminals.first.index(),
                .type = .wrap(.of(c.endType(e))),
                .direction = directionOf(c, e, n.kind == .constant),
                .role = p.role,
                .flags = p.flags,
                .frame = .of(b.facing(n, e)),
                .border = .wrap(.of(b.border_of[e])),
                .glyph = .wrap(c.facts[e].term_bmp),
            });
            if (c.firstRef(e, .dcoRef)) |oid| t.stands_for = .wrap(.of(c.find(oid)));
            var parts = c.children(e);
            if (parts.next()) |part| {
                t.part_flags = c.objects[part].flags;
                if (t.glyph == .none) t.glyph = .wrap(c.facts[part].term_bmp);
                t.name = typeName(c, c.typeOf(part));
            }
            if (t.glyph == .none) {
                if (t.border.unwrap()) |border| t.glyph = .wrap(c.facts[border.index()].term_bmp);
            }
            const child = b.attach.dcoChild(e);
            const attach_rect = b.attach.attachRect(e);
            const rect = attach_rect orelse if (c.class(e) == .panel_terminal and !c.pre86_without_terms) c.bounds(e) else if (child) |d| d.rect else null;
            if (rect) |r| {
                t.rect = .{ .left = r.left, .top = r.top, .right = r.right, .bottom = r.bottom };
                t.flags.has_rect = true;
            }
            const point = b.attach.pointFrom(attach_rect, e) orelse if (child) |d| d.center else meet.primitiveAttach(b.attach.graph, e);
            if (point) |q| {
                t.flags.has_attach = true;
                t.attach = .{ .x = q.x, .y = q.y };
            }
            b.out.terminal_of[e] = row;
            b.out.terminals.items[row] = t;
        }
        for (b.pairs.items) |p| {
            const ta = b.out.terminal_of[p.a];
            const tb = b.out.terminal_of[p.b];
            if (ta == none or tb == none) continue;
            if (b.out.terminals.items[ta].pair == .none) b.out.terminals.items[ta].pair = .wrap(.of(tb));
            if (b.out.terminals.items[tb].pair == .none) b.out.terminals.items[tb].pair = .wrap(.of(ta));
        }
        for (b.out.nodes.items) |*n| {
            if (n.kind != .border) continue;
            const anchor = b.anchor_of[n.object.index()];
            if (anchor != none) n.what = .wrap(b.out.terminal_of[anchor]);
        }
    }
};

const no_role = 0xff;

const VariantBits = struct { primitive: u32, bits: lw.Derived.Object.Flags };

const primitive_id = struct {
    const type_cast = 1166;
    const read_from_text_file = 8070;
};

const variant_bits = [_]VariantBits{
    .{ .primitive = primitive_id.read_from_text_file, .bits = .{ .read_lines = true } },
    .{ .primitive = primitive_id.type_cast, .bits = .{ .convert_legacy = true } },
};

fn primitiveVariant(id: u32, flags: lw.Derived.Object.Flags) u32 {
    for (variant_bits) |f| if (f.primitive == id) return word(flags) & word(f.bits);
    return 0;
}

pub fn build(c: *const ObjectGraph, x: *const attach.Index, s: *const structures.Built, k: *const constants.Built) error{OutOfMemory}!Built {
    const gpa = c.doc.gpa;
    var o: Built = .{};
    errdefer o.deinit(gpa);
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
    var b: Builder = .{ .graph = c, .attach = x, .structures = s, .out = &o, .owner = owner, .role_of = role_of, .border_of = border_of, .anchor_of = anchor_of };
    defer b.deinit();
    var uses = try Uses.of(c);
    defer uses.deinit(gpa);
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (!c.isDiagram(r)) continue;
        const code = c.class(r);
        const frame = frameOf(c, s, r);
        if (code == .panel_terminal) {
            const n = try b.open(r, .panel_terminal, none, frame);
            try b.add(n, r, .plain, .{}, none);
            continue;
        }
        if (code == .constant) {
            const n = try b.open(r, .constant, k.constant_of[r], frame);
            if (c.parent(r)) |p| if (x.endpointConstant(p) == r) try b.add(n, p, .plain, .{}, none);
            continue;
        }
        if (s.structure_of[r] != none) {
            const n = try b.open(r, .structure, s.structure_of[r], frame);
            var it = c.children(r);
            while (it.next()) |ch| {
                if (roleOf(c.class(ch)) != null) {
                    try b.record(n, r, ch);
                } else if (c.class(ch) == .sequence_frame) {
                    var inner_it = c.children(ch);
                    while (inner_it.next()) |h| try b.records(n, r, h);
                } else {
                    try b.records(n, r, ch);
                }
            }
            if (code == .in_place_element_structure) try b.inPlace(n, r);
            try b.conditions(r);
            it = c.children(r);
            while (it.next()) |ch| {
                if (c.class(ch) == .terminal_holder) try b.add(n, ch, .plain, .{}, none);
            }
            continue;
        }
        if (obj.role != .node) continue;
        var kind: lw.Derived.Node.Kind = .other;
        var what: u32 = none;
        var variant: u32 = 0;
        var border: lw.Derived.Node.BorderKind = .other;
        if (code == .primitive) {
            kind = .primitive;
            what = c.facts[r].prim_res orelse none;
            variant = primitiveVariant(what, obj.flags);
        } else if (isSubViCall(code)) {
            kind = .sub_vi;
            what = subViMatch(c, uses, r, code);
        } else if (code == .variable) {
            kind = .variable;
            what = usedBy(c, uses, r, code);
        } else if (code == .xnode) {
            kind = .xnode;
            what = imageRow(c, c.facts[r].image_id);
        } else if (code == .call_library) {
            kind = .foreign_call;
        } else if (borderKind(code)) |bk| {
            if (inPlaceFrame(c, s, r)) {
                kind = .border;
                border = bk;
            }
        }
        const n = try b.open(r, kind, what, frame);
        o.nodes.items[n].variant = variant;
        o.nodes.items[n].border = border;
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
            if (c.class(h) == .terminal_holder) try b.add(n, h, .plain, .{}, none);
        }
    }
    try b.orphans();
    try b.emit();
    return o;
}
