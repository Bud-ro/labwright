const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const route = @import("route.zig");
const attach = @import("attach.zig");
const structures = @import("structures.zig");
const nodes = @import("nodes.zig");
const Ctx = graph.Ctx;
const Rect = graph.Rect;
const Point = route.Point;
const class = graph.class;
const Shape = rows.Shape;
const gpa = doc_file.gpa;
const none = rows.none;

pub const Fidelity = enum(u8) { none, walked, closed, stub };
pub const Known = struct {
    pub const type_code = 1;
    pub const dimensions = 2;
    pub const ends_disagree = 4;
};

pub const max_ends = 512;
const min_branch_ends = 3;
const type_mask = 0xff;
const depth_shift = 8;
const depth_mask = 0xf;
const min_scalar_depth = 1;

const code_range = struct {
    const first_numeric = 0x01;
    const complex_ext = 0x0e;
    const enum_u8 = 0x15;
    const enum_u32 = 0x17;
    const boolean_u16 = 0x20;
    const boolean = 0x21;
    const string = 0x30;
    const path = 0x32;
    const picture = 0x33;
    const cluster = 0x50;
    const cluster_variant = 0x51;
    const variant = 0x53;
    const measure_data = 0x54;
};

pub fn scalarDepth(code: u32) ?u32 {
    if (code >= code_range.first_numeric and code <= code_range.complex_ext) return 1;
    if (code >= code_range.enum_u8 and code <= code_range.enum_u32) return 1;
    if (code == code_range.boolean_u16 or code == code_range.boolean) return 1;
    if (code == code_range.string or code == code_range.path or code == code_range.picture) return 2;
    if (code == code_range.cluster or code == code_range.cluster_variant or code == code_range.variant or code == code_range.measure_data) return 3;
    return null;
}

pub fn arrayDims(kind: u32) ?u32 {
    const code = kind & type_mask;
    const depth = (kind >> depth_shift) & depth_mask;
    const base = scalarDepth(code) orelse return if (depth == min_scalar_depth) 0 else null;
    return if (depth < base) null else depth - base;
}

pub const Out = struct {
    wires: std.ArrayList(rows.Wire) = .empty,
    ends: std.ArrayList(rows.WireEnd) = .empty,
    segments: std.ArrayList(rows.WireSegment) = .empty,
    paths: std.ArrayList(Path) = .empty,
    nodes: std.ArrayList(PathNode) = .empty,
    wire_of: []u32 = &.{},
    unknown_dims: u32 = 0,

    pub fn deinit(o: *Out) void {
        o.wires.deinit(gpa);
        o.ends.deinit(gpa);
        o.segments.deinit(gpa);
        o.paths.deinit(gpa);
        o.nodes.deinit(gpa);
        gpa.free(o.wire_of);
    }
};

pub const PathKind = enum(u8) { none, points, tree };

pub const Path = struct { kind: PathKind = .none, first: u32 = 0, count: u32 = 0, closing: ?Point = null, slack: ?Point = null, head_walk: bool = false, patched: bool = false, source_patched: bool = false };

pub const PathNode = struct { p: Point, shape: u16 = 0, starts_run: bool = false };

pub const Ends = struct {
    n: usize = 0,
    rows: [max_ends]u32 = undefined,
    rect: [max_ends]?Rect = undefined,
    point: [max_ends]?Point = undefined,
    alt: [max_ends]?Point = undefined,
    strip: [max_ends]?Point = undefined,
    anchor: [max_ends]?Rect = undefined,
};

fn fill(x: *const attach.Index, ends: *Ends) void {
    for (0..ends.n) |i| {
        const e = ends.rows[i];
        const constant = x.constantBounds(e);
        ends.rect[i] = x.terminalBounds(e) orelse constant;
        ends.point[i] = x.pointFrom(ends.rect[i], e) orelse x.primitiveAttach(e);
        ends.alt[i] = if (x.constantElementBounds(e)) |elem| (if (ends.point[i] == null) null else x.pointFrom(elem, e)) else null;
        ends.strip[i] = x.stripTarget(e, ends.rect[i], ends.point[i]);
        ends.anchor[i] = constant orelse x.c.boundedOwnerBounds(e);
    }
}

fn twoPoints(x: *const attach.Index, r: *const route.Two, ends: *const Ends, out: *route.Bends) Fidelity {
    const pairs = [_][2]?Point{
        .{ ends.point[0], ends.strip[1] },
        .{ ends.alt[0], ends.strip[1] },
        .{ ends.point[0], ends.point[1] },
        .{ ends.alt[0], ends.point[1] },
        .{ ends.point[0], ends.alt[1] },
        .{ ends.alt[0], ends.alt[1] },
    };
    for (pairs) |p| {
        if (route.closed(r, p[0], p[1], out)) return .closed;
    }
    const head = ends.point[0];
    const tail = ends.point[1];
    var anchored: u32 = undefined;
    var anchor_point: Point = undefined;
    if (head != null and tail == null) {
        anchored = 0;
        anchor_point = head.?;
    } else if (tail != null and head == null) {
        anchored = 1;
        anchor_point = tail.?;
    } else {
        return dcoChildTier(x, r, ends, out);
    }
    if (x.exactAttach(ends.rows[anchored])) {
        if (ends.anchor[1 - anchored]) |far| {
            if (route.walkAnchored(r, anchor_point, anchored, far, out)) return .walked;
        }
    }
    return dcoChildTier(x, r, ends, out);
}

fn closesOnMeasuredAxis(x: *const attach.Index, r: *const route.Two, ends: *const Ends, out: *route.Bends) bool {
    const head = ends.point[0] orelse return false;
    if (ends.point[1] != null) return false;
    const box = ends.anchor[1] orelse return false;
    const t = x.primitiveTerminal(ends.rows[1]) orelse return false;
    if (!route.walkBends(r, head, out)) return false;
    const face_x = if (out.closing_sign > 0) box.left else box.right -% 1;
    const face_y = if (out.closing_sign > 0) box.top else box.bottom -% 1;
    const destination: Point = if (out.closing_horizontal) .{ .x = face_x, .y = t.y orelse return false } else .{ .x = t.x orelse return false, .y = face_y };
    return route.closed(r, head, destination, out);
}

fn dcoChildTier(x: *const attach.Index, r: *const route.Two, ends: *const Ends, out: *route.Bends) Fidelity {
    const fallback = [2]?attach.DcoChild{ x.dcoChild(ends.rows[0]), x.dcoChild(ends.rows[1]) };
    const uses = [2]bool{ ends.point[0] == null and fallback[0] != null, ends.point[1] == null and fallback[1] != null };
    if (!uses[0] and !uses[1]) return .none;
    var sources: [2]Point = undefined;
    var ns: usize = 0;
    if (uses[0]) {
        sources[0] = fallback[0].?.centre;
        ns = 1;
    } else {
        for ([_]?Point{ ends.point[0], ends.alt[0] }) |p| if (p) |q| {
            sources[ns] = q;
            ns += 1;
        };
    }
    var targets: [3]Point = undefined;
    var nt: usize = 0;
    if (uses[1]) {
        targets[0] = fallback[1].?.centre;
        nt = 1;
    } else {
        for ([_]?Point{ ends.strip[1], ends.point[1], ends.alt[1] }) |p| if (p) |q| {
            targets[nt] = q;
            nt += 1;
        };
    }
    for (sources[0..ns]) |s| {
        for (targets[0..nt]) |t| {
            if (route.closed(r, s, t, out)) return .closed;
        }
    }
    var anchored: u32 = undefined;
    if (uses[0] and fallback[0].?.wide_row and ends.point[1] == null) {
        anchored = 0;
    } else if (uses[1] and fallback[1].?.wide_row and ends.point[0] == null) {
        anchored = 1;
    } else return .none;
    const far = ends.anchor[1 - anchored] orelse return .none;
    if (route.walkAnchored(r, fallback[anchored].?.centre, anchored, far, out)) return .walked;
    return .none;
}

pub const end_candidates = 3;
pub const max_tried = route.max_branch_runs * end_candidates;

pub fn Multiset(comptime capacity: usize) type {
    return struct {
        points: [capacity]Point = undefined,
        counts: [capacity]u32 = undefined,
        n: usize = 0,

        const Set = @This();

        pub fn add(m: *Set, p: Point, times: u32) bool {
            for (m.points[0..m.n], 0..) |q, i| {
                if (q.eql(p)) {
                    m.counts[i] +|= times;
                    return true;
                }
            }
            if (m.n == capacity) return false;
            m.points[m.n] = p;
            m.counts[m.n] = times;
            m.n += 1;
            return true;
        }

        pub fn has(m: *const Set, p: Point) bool {
            for (m.points[0..m.n], m.counts[0..m.n]) |q, k| if (k > 0 and q.eql(p)) return true;
            return false;
        }

        fn take(m: *Set, p: Point) void {
            for (m.points[0..m.n], 0..) |q, i| {
                if (q.eql(p) and m.counts[i] > 0) {
                    m.counts[i] -= 1;
                    return;
                }
            }
        }
    };
}

const Leaves = Multiset(route.max_branch_runs);
pub const Tried = Multiset(max_tried);

fn leaves(t: *const route.Tree, m: *Leaves) bool {
    m.n = 0;
    for (0..t.runs) |k| if (!m.add(t.leaf(@intCast(k)), 1)) return false;
    return true;
}

fn shippable(r: *const route.Branch, ends: *const Ends, tree: *route.Tree) Fidelity {
    if (ends.n < min_branch_ends) return .none;
    if (ends.point[0] == null) return reverseSolved(r, ends, tree);
    var m: Leaves = .{};
    for ([_]?Point{ ends.point[0], ends.alt[0] }) |o| {
        const origin = o orelse continue;
        route.walkBranch(r, origin, tree);
        if (tree.runs != ends.n - 1) continue;
        if (!leaves(tree, &m)) continue;
        var fully = true;
        var contradiction = false;
        for (1..ends.n) |i| {
            if (ends.point[i] == null) {
                fully = false;
                continue;
            }
            var match: ?Point = null;
            for ([_]?Point{ ends.strip[i], ends.point[i], ends.alt[i] }) |cand| {
                if (cand) |p| if (m.has(p)) {
                    match = p;
                    break;
                };
            }
            const hit = match orelse {
                contradiction = true;
                break;
            };
            m.take(hit);
        }
        if (contradiction) continue;
        return if (fully) .closed else .walked;
    }
    return .none;
}

fn closesAll(ends: *const Ends, local: *const Leaves, origin: Point) bool {
    var m: Leaves = .{};
    for (local.points[0..local.n], local.counts[0..local.n]) |p, k| {
        if (!m.add(.{ .x = p.x +% origin.x, .y = p.y +% origin.y }, k)) return false;
    }
    for (1..ends.n) |i| {
        if (ends.point[i] == null) continue;
        var match: ?Point = null;
        for ([_]?Point{ ends.strip[i], ends.point[i], ends.alt[i] }) |cand| {
            if (cand) |p| if (m.has(p)) {
                match = p;
                break;
            };
        }
        const hit = match orelse return false;
        m.take(hit);
    }
    return true;
}

pub fn reverseSolved(r: *const route.Branch, ends: *const Ends, tree: *route.Tree) Fidelity {
    const head = ends.anchor[0] orelse return .none;
    route.walkBranch(r, .{ .x = 0, .y = 0 }, tree);
    if (tree.runs != ends.n - 1) return .none;
    var local: Leaves = .{};
    if (!leaves(tree, &local)) return .none;
    var seed: usize = 0;
    for (1..ends.n) |i| {
        if (ends.point[i] != null) {
            seed = i;
            break;
        }
    }
    if (seed == 0) return .none;
    var tried: Tried = .{};
    var solved: ?Point = null;
    for (0..tree.runs) |k| {
        const leaf = tree.leaf(@intCast(k));
        for ([_]?Point{ ends.strip[seed], ends.point[seed], ends.alt[seed] }) |cand| {
            const p = cand orelse continue;
            const origin: Point = .{ .x = p.x -% leaf.x, .y = p.y -% leaf.y };
            if (tried.has(origin)) continue;
            if (!tried.add(origin, 1)) return .none;
            if (origin.x < head.left or origin.x >= head.right or origin.y < head.top or origin.y >= head.bottom) continue;
            if (!closesAll(ends, &local, origin)) continue;
            if (solved != null) return .none;
            solved = origin;
        }
    }
    const s = solved orelse return .none;
    route.walkBranch(r, s, tree);
    return .walked;
}

fn dcoChildTree(x: *const attach.Index, r: *const route.Branch, ends: *const Ends, tree: *route.Tree) Fidelity {
    if (ends.n < min_branch_ends or ends.point[0] != null) return .none;
    const origin = (x.dcoChild(ends.rows[0]) orelse return .none).centre;
    route.walkBranch(r, origin, tree);
    if (tree.runs != ends.n - 1) return .none;
    var m: Leaves = .{};
    if (!leaves(tree, &m)) return .none;
    for (1..ends.n) |i| {
        var match: ?Point = null;
        const child: ?Point = if (x.dcoChild(ends.rows[i])) |d| d.centre else null;
        for ([_]?Point{ ends.strip[i], ends.point[i], ends.alt[i], child }) |cand| {
            if (cand) |p| if (m.has(p)) {
                match = p;
                break;
            };
        }
        const hit = match orelse return .none;
        m.take(hit);
    }
    return .closed;
}

fn headWalkCloses(x: *const attach.Index, ends: *const Ends, tree: *const route.Tree) bool {
    if (tree.runs != ends.n - 1) return false;
    var m: Leaves = .{};
    if (!leaves(tree, &m)) return false;
    for (1..ends.n) |i| {
        const child: ?Point = if (x.dcoChild(ends.rows[i])) |d| d.centre else null;
        var match: ?Point = null;
        for ([_]?Point{ x.primitiveAttach(ends.rows[i]), child }) |cand| {
            if (cand) |p| if (m.has(p)) {
                match = p;
                break;
            };
        }
        const hit = match orelse return false;
        m.take(hit);
    }
    return true;
}

pub const EndHas = struct {
    pub const anchor = 1;
    pub const meets = 2;
    pub const behind = 4;
};

pub const Placement = enum(u32) { none, route, face, centre, closing, stub_straight, stub_bent };

fn corners(r: Rect) [4]i32 {
    return .{ r.left, r.top, r.right, r.bottom };
}

fn endRow(x: *const attach.Index, w: u32, e: u32, oid: u32) rows.WireEnd {
    var row: rows.WireEnd = .{ .wire = w, .terminal = none, .object = e, .oid = oid, .type = none };
    if (e == none) return row;
    if (x.anchor(e)) |a| {
        row.has |= EndHas.anchor;
        row.anchor = corners(a);
    }
    if (x.attachRect(e)) |m| {
        row.has |= EndHas.meets;
        row.meets = corners(m);
    }
    return row;
}

pub fn tableBytes(c: *const Ctx, row: u32, buf: *[4]u8) ?[]const u8 {
    if (row == none) return null;
    const rec = c.records[row];
    switch (@as(Shape, @fromBackingInt(rec.shape))) {
        .bytes => return c.pool[rec.value..][0..rec.extent],
        .number => {
            const form: rows.Form = @bitCast(rec.form);
            if (rec.extent == 0 or form.flag_set) return null;
            std.mem.writeInt(u32, buf, rec.value, .big);
            return buf[4 - rec.extent ..];
        },
        else => return null,
    }
}

pub fn build(c: *const Ctx, x: *const attach.Index, s: *const structures.Out) error{OutOfMemory}!Out {
    var o: Out = .{};
    errdefer o.deinit();
    o.wire_of = try gpa.alloc(u32, c.objects.len);
    @memset(o.wire_of, none);
    const ends = try gpa.create(Ends);
    defer gpa.destroy(ends);
    const two = try gpa.create(route.Two);
    defer gpa.destroy(two);
    const branch = try gpa.create(route.Branch);
    defer gpa.destroy(branch);
    const bends = try gpa.create(route.Bends);
    defer gpa.destroy(bends);
    const tree = try gpa.create(route.Tree);
    defer gpa.destroy(tree);
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (obj.class_code != class.signal or !c.isDiagram(r)) continue;
        const f = c.facts[r];
        const w: u32 = @intCast(o.wires.items.len);
        o.wire_of[r] = w;
        var row: rows.Wire = .{ .object = r, .type_code = 0, .dimensions = 0, .fidelity = @backingInt(Fidelity.none), .known = 0, .depth = 0, .reserved = @splat(0), .type = none, .frame = nodes.frameOf(c, s, r), .inside = none, .source = none, .ends_first = @intCast(o.ends.items.len), .ends_count = 0, .segments_first = @intCast(o.segments.items.len), .segments_count = 0 };
        if (f.signal_kind) |k| {
            row.type_code = @truncate(k & type_mask);
            row.depth = @intCast((k >> depth_shift) & depth_mask);
            row.known |= Known.type_code;
            if (arrayDims(k)) |d| {
                row.dimensions = @intCast(d);
                row.known |= Known.dimensions;
            } else o.unknown_dims += 1;
        }
        ends.n = 0;
        var it = c.refsOf(r, graph.ref_kind.child);
        while (it.next()) |oid| {
            const e = c.findNear(r, oid);
            try o.ends.append(gpa, endRow(x, w, e, oid));
            if (ends.n < max_ends) {
                ends.rows[ends.n] = e;
                ends.n += 1;
            }
        }
        row.ends_count = @as(u32, @intCast(o.ends.items.len)) - row.ends_first;
        var path: Path = .{};
        var buf: [4]u8 = undefined;
        if (tableBytes(c, f.wire_table, &buf)) |table| {
            if (row.ends_count == 2 and route.decodeTwo(table, two)) {
                fill(x, ends);
                var fidelity = twoPoints(x, two, ends, bends);
                if (fidelity == .none and closesOnMeasuredAxis(x, two, ends, bends)) fidelity = .closed;
                row.fidelity = @backingInt(fidelity);
                if (fidelity != .none) {
                    path = .{ .kind = .points, .first = @intCast(o.nodes.items.len), .closing = bends.closing_step, .slack = bends.head_slack };
                    for (bends.slice(), 0..) |p, k| try o.nodes.append(gpa, .{ .p = p, .starts_run = k == 0 });
                }
            } else if (row.ends_count >= min_branch_ends and row.ends_count == ends.n and route.decodeBranch(table, branch)) {
                fill(x, ends);
                var fidelity = shippable(branch, ends, tree);
                if (fidelity == .none) fidelity = dcoChildTree(x, branch, ends, tree);
                if (fidelity == .none) {
                    if (x.primitiveAttach(ends.rows[0])) |head| {
                        route.walkBranch(branch, head, tree);
                        if (headWalkCloses(x, ends, tree)) {
                            fidelity = .closed;
                            path.head_walk = true;
                        }
                    }
                }
                row.fidelity = @backingInt(fidelity);
                if (fidelity != .none) {
                    path = .{ .kind = .tree, .first = @intCast(o.nodes.items.len), .head_walk = path.head_walk };
                    for (0..tree.runs) |k| {
                        for (tree.run(@intCast(k)), 0..) |p, q| try o.nodes.append(gpa, .{ .p = p, .shape = @backingInt(tree.shapeAt(p)), .starts_run = q == 0 });
                    }
                }
            }
        }
        path.count = @as(u32, @intCast(o.nodes.items.len)) - path.first;
        try o.paths.append(gpa, path);
        try o.wires.append(gpa, row);
    }
    return o;
}
