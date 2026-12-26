//! DRAFT: Joins wires into nets: wires whose routes meet at a point, or at the same attachment box, are one
//! net. Fills the net fields of each wire.

const attach = @import("../attach.zig");
const carrier = @import("carrier.zig");
const lw = @import("../../labwright_rsrc.zig");
const ObjectGraph = @import("../ObjectGraph.zig");
const std = @import("std");
const types = @import("../../section/types.zig");
const wires = @import("../wires.zig");
const none = lw.schema.none;

const unknown_carries = types.keyOf(.void_type);

fn says(tv: *const carrier.Types, t: lw.Ref(lw.Stored.Type).Optional) bool {
    return if (t.unwrap()) |r| tv.says(r.index()) else false;
}

const Meeting = enum(u8) { point, box };

const Key = struct { space: u32, hidden: bool, meeting: Meeting, v: [4]i32 };

const Sets = struct {
    parent: []u32,

    fn find(s: *Sets, i: u32) u32 {
        var root = i;
        while (s.parent[root] != root) root = s.parent[root];
        var cur = i;
        while (s.parent[cur] != root) {
            const next = s.parent[cur];
            s.parent[cur] = root;
            cur = next;
        }
        return root;
    }

    fn join(s: *Sets, a: u32, b: u32) void {
        const ra = s.find(a);
        const rb = s.find(b);
        if (ra != rb) s.parent[ra] = rb;
    }
};

const Indexing = struct { space: u32, box: ObjectGraph.Rect };

const Joiner = struct {
    gpa: std.mem.Allocator,
    sets: *Sets,
    owner: *std.AutoHashMapUnmanaged(Key, u32),
    space: u32,
    hidden: bool,
    wire: u32,
    indexing: []const Indexing,

    fn meet(j: *const Joiner, meeting: Meeting, v: [4]i32) error{OutOfMemory}!void {
        const entry = try j.owner.getOrPut(j.gpa, .{ .space = j.space, .hidden = j.hidden, .meeting = meeting, .v = v });
        if (entry.found_existing) j.sets.join(j.wire, entry.value_ptr.*) else entry.value_ptr.* = j.wire;
    }

    fn point(j: *const Joiner, p: anytype) error{OutOfMemory}!void {
        for (j.indexing) |t| if (t.space == j.space and p.x >= t.box.left and p.x <= t.box.right and p.y >= t.box.top and p.y <= t.box.bottom) return;
        try j.meet(.point, .{ p.x, p.y, 0, 0 });
    }
};

fn routeMeetings(j: *const Joiner, path: wires.Path, nodes: []const wires.PathNode) error{OutOfMemory}!void {
    if (path.kind == .none) return;
    if (path.kind == .tree and path.head_walk and path.patched) return;
    const run = nodes[path.first..][0..path.count];
    for (run, 0..) |n, i| {
        const last = i + 1 == run.len or run[i + 1].starts_run;
        if (n.starts_run or i == 0 or last or n.shape != .none) try j.point(n.p);
    }
}

pub fn join(c: *const ObjectGraph, x: *const attach.Index, w: *wires.Built, visible: []const bool, terminals: []const lw.Derived.Terminal) error{OutOfMemory}!void {
    const gpa = c.doc.gpa;
    const n = w.wires.items.len;
    if (n == 0) return;
    const scratch = try gpa.alloc(u32, 2 * n);
    defer gpa.free(scratch);
    var sets: Sets = .{ .parent = scratch[0..n] };
    for (sets.parent, 0..) |*p, i| p.* = @intCast(i);
    var owner: std.AutoHashMapUnmanaged(Key, u32) = .empty;
    defer owner.deinit(gpa);
    var indexing: std.ArrayList(Indexing) = .empty;
    defer indexing.deinit(gpa);
    for (w.wires.items, visible) |wire, shown| {
        for (wire.ends.slice(w.ends.items)) |e| {
            const object = (e.object.unwrap() orelse continue).index();
            if (!(e.terminal.unwrap() orelse continue).at(terminals).flags.auto_index) continue;
            if (x.attachRect(object)) |box| try indexing.append(gpa, .{ .space = if (shown) c.range_of[wire.object.index()] else wire.frame.index(), .box = box });
        }
    }
    for (w.wires.items, w.paths.items, visible, 0..) |wire, path, shown, i| {
        const j: Joiner = .{ .gpa = gpa, .sets = &sets, .owner = &owner, .space = if (shown) c.range_of[wire.object.index()] else wire.frame.index(), .hidden = !shown, .wire = @intCast(i), .indexing = indexing.items };
        try routeMeetings(&j, path, w.nodes.items);
        for (wire.ends.slice(w.ends.items)) |e| {
            const object = (e.object.unwrap() orelse continue).index();
            if (e.terminal.unwrap()) |t| if (t.at(terminals).flags.auto_index) continue;
            const box = x.attachRect(object) orelse continue;
            if (box.positive()) try j.meet(.box, .{ box.left, box.top, box.right, box.bottom });
        }
    }
    const tv = carrier.Types.of(c);
    const first = scratch[n .. 2 * n];
    @memset(first, none);
    for (w.wires.items, 0..) |*wire, i| {
        const root = sets.find(@intCast(i));
        if (first[root] == none) first[root] = @intCast(i);
        wire.net = first[root];
    }
    for (w.wires.items) |wire| {
        const head = &w.wires.items[wire.net];
        if (head.net_type == .none and says(&tv, wire.type)) head.net_type = wire.type;
        for (wire.ends.slice(w.ends.items)) |e| {
            const object = (e.object.unwrap() orelse continue).index();
            if (tv.errorCluster(c.typeOf(object))) head.net_flags.@"error" = true;
        }
    }
    for (w.wires.items) |wire| {
        const head = &w.wires.items[wire.net];
        if (head.net_type != .none) continue;
        const drivers = if (wire.source.unwrap()) |source| w.ends.items[source.index()..][0..1] else wire.ends.slice(w.ends.items);
        for (drivers) |e| {
            const object = (e.object.unwrap() orelse continue).index();
            const o = c.objects[object];
            if (says(&tv, o.type)) {
                head.net_type = o.type;
                head.net_carries = unknown_carries;
                break;
            }
            if (head.net_carries == unknown_carries) {
                const terminal = x.endpointTerminal(object);
                head.net_carries = if (o.carries != unknown_carries or terminal == none) o.carries else c.objects[terminal].carries;
            }
        }
    }
    for (w.wires.items) |*wire| {
        const head = w.wires.items[wire.net];
        wire.net_type = head.net_type;
        wire.net_carries = if (head.net_type == .none) head.net_carries else unknown_carries;
        wire.net_flags = head.net_flags;
    }
}
