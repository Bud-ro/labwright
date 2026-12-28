//! DRAFT: Works out the members of the objects of a document that the file does not store: the node, wire,
//! frame, role and direction of each terminal, the source of each wire, the frames a structure shows and
//! defaults to, the selector ranges of each frame, the links a call names, and the panel terminal and label
//! of each control. `compute` runs inside `Doc.parse`.

const std = @import("std");

const assert = @import("../assert.zig").assert;
const catalog = @import("../catalog.zig");
const geometry = @import("geometry.zig");
const heap = @import("heap.zig");
const Image = @import("../model/pictures.zig").Image;
const Link = @import("../model/deps.zig").Link;
const LinkList = @import("../model/deps.zig").LinkList;
const model = @import("../model/tree.zig");
const paint = @import("paint.zig");
const Object = model.Object;
const Role = model.TerminalHolder.Role;
const Slice = @import("../model/slice.zig").Slice;
const TextRecord = @import("../model/info.zig").TextRecord;
const Version = @import("../model/versions.zig").Version;

const label_role = 16;
const shown_mask = 0x7fffffff;
const max_steps = 1 << 16;

/// DRAFT: The objects of one document that the computation works on, gathered from the walks of its heaps.
const Gathered = struct {
    holders: std.ArrayList(*const Object) = .empty,
    wires: std.ArrayList(*const Object) = .empty,
    structures: std.ArrayList(*const Object) = .empty,
    calls: std.ArrayList(*const Object) = .empty,
    controls: std.ArrayList(*const Object) = .empty,
    texts: std.ArrayList(*const Object) = .empty,

    fn add(g: *Gathered, gpa: std.mem.Allocator, o: *const Object) error{OutOfMemory}!void {
        switch (o.kind) {
            .sub_vi, .variable => try g.calls.append(gpa, o),
            .structure, .loop, .flat_sequence, .case_structure => try g.structures.append(gpa, o),
            .terminal_holder => try g.holders.append(gpa, o),
            .wire => try g.wires.append(gpa, o),
            .control => try g.controls.append(gpa, o),
            .label, .part => try g.texts.append(gpa, o),
            .other, .frame, .node, .primitive, .call_library, .property_node, .invoke_node, .terminal, .tunnel, .shift_register, .property_item, .constant, .dco, .pane, .arrow, .tip_strip => {},
        }
    }
};

/// DRAFT: Works out the computed members of the objects of `heaps`, a front panel and a block diagram whose
/// objects in the order the file stores them `order` lists, allocating the runs they hold in `arena` and what it
/// works with in `gpa`, and gives what a viewer paints of each; the calls name links of `diagram_links` and the
/// labels and parts of a file of LabVIEW 8.5 or earlier entries of `text_records`.
pub fn compute(arena: std.mem.Allocator, gpa: std.mem.Allocator, heaps: [2]?*const model.Heap, order: [2][]const *Object, version: ?Version, diagram_links: ?*const LinkList, text_records: []const TextRecord, images: []const Image) error{OutOfMemory}![2]Slice(model.Paint) {
    var g: Gathered = .{};
    defer {
        g.holders.deinit(gpa);
        g.wires.deinit(gpa);
        g.structures.deinit(gpa);
        g.calls.deinit(gpa);
        g.controls.deinit(gpa);
        g.texts.deinit(gpa);
    }
    var layouts: [2]?paint.Layout = @splat(null);
    defer for (&layouts) |*l| {
        if (l.*) |*x| x.deinit(gpa);
    };
    for (heaps, order, &layouts, [_]bool{ true, false }) |h, objects, *l, panel| {
        const present = h orelse continue;
        l.* = try paint.walk(gpa, present, objects, .{ .panel = panel, .before86 = !panel and if (version) |v| !v.atLeast(8, 6) else false });
        try children(arena, l.*.?.objects(), objects);
        for (l.*.?.objects()) |r| try g.add(gpa, r.object);
    }
    for (g.holders.items) |o| terminal(o);
    for (g.holders.items) |o| geometry.terminal(o);
    for (g.wires.items) |o| wire(o);
    for (g.wires.items) |o| try geometry.wire(arena, o);
    for (g.wires.items) |o| o.as.wire.net = net(o);
    for (g.holders.items) |o| pair(o);
    for (g.holders.items) |o| byName(o);
    for (g.structures.items) |o| try structure(arena, o);
    for (g.structures.items) |o| image(o, images);
    if (diagram_links) |l| try links(gpa, g.calls.items, l.items.items());
    for (g.controls.items) |o| control(o);
    if (text_records.len != 0) {
        for (g.texts.items) |o| textRecord(o, text_records);
    }
    for (g.holders.items) |o| panelName(o);
    var paints: [2]Slice(model.Paint) = @splat(.empty);
    for (&paints, &layouts) |*p, *l| {
        if (l.*) |*x| p.* = try x.paint(gpa, arena);
    }
    return paints;
}

/// DRAFT: Gives each object of a heap, whose rows in the order the file stores them `rows` and `order` hold, the
/// objects it holds as its own: the rows whose parent it is.
fn children(arena: std.mem.Allocator, rows: []const paint.Row, order: []const *Object) error{OutOfMemory}!void {
    var count: usize = 0;
    for (rows) |r| {
        if (r.parent != paint.none) count += 1;
    }
    const all = try arena.alloc(*const Object, count);
    var at: usize = 0;
    for (rows, order, 0..) |r, o, k| {
        const begin = at;
        var c: usize = k + 1;
        while (c < r.end) : (c = rows[c].end) {
            all[at] = order[c];
            at += 1;
        }
        o.children = .of(all[begin..at]);
    }
    assert(at == count);
}

fn image(o: *const Object, images: []const Image) void {
    const s = o.as.structure;
    if (s.imageResID == 0) return;
    for (images) |*i| {
        if (i.id == s.imageResID) s.image = i;
    }
}

/// DRAFT: Points a label or part that names a text record by its number at the record of that id.
fn textRecord(o: *const Object, text_records: []const TextRecord) void {
    for (o.rest.items()) |f| {
        if (f.id != .textRecField or f.value.kind != .number) continue;
        for (text_records) |*t| {
            if (t.id != f.value.as.number) continue;
            if (o.kind == .label) o.as.label.textRecord = t else o.as.part.textRecord = t;
            return;
        }
    }
}

fn roleOf(o: *const Object) Role {
    if (o.class == .panel_terminal) return .panel;
    const d = o.as.terminal_holder.dcoRef orelse return .plain;
    return switch (d.class) {
        .constant => .constant,
        .loop_tunnel, .case_tunnel, .disable_tunnel, .in_place_border_terminal => .tunnel,
        .sequence_tunnel => .sequence_tunnel,
        .sequence_frame_tunnel => .frame_tunnel,
        .sequence_local => .sequence_local,
        .left_shift_register => .shift_left,
        .right_shift_register => .shift_right,
        .iteration_terminal => .iteration,
        .count_terminal => .count,
        .conditional_terminal => .loop_condition,
        .for_loop_conditional_terminal => .tunnel_condition,
        .case_selector_terminal => .selector,
        .feedback_initializer_terminal, .feedback_terminal0144, .feedback_terminal0146 => .feedback,
        else => .plain,
    };
}

/// DRAFT: Whether `o`, a terminal, takes its wire's value.
fn isSink(o: *const Object) bool {
    if (o.class == .panel_terminal) {
        if (o.as.terminal_holder.dcoRef) |d| return d.objFlags.indicator;
    }
    return o.objFlags.sink or o.objFlags.input;
}

fn terminal(o: *const Object) void {
    const h = o.as.terminal_holder;
    h.role = roleOf(o);
    h.direction = if (isSink(o)) .sink else .source;
    if (h.dcoRef) |d| {
        if (d.kind == .terminal or d.kind == .tunnel or d.kind == .shift_register) h.name = typeLabel(d);
        if (d.class == .xnode_terminal) h.name = d.as.terminal.xnode_terminal_text;
        if (d.class == .property_terminal and d.as.terminal.propertyItems.len != 0) {
            const item = d.as.terminal.propertyItems.items()[0];
            if (item.kind == .property_item) h.name = item.as.property_item.propItemName;
        }
    }
    if (h.role == .panel) {
        if (h.dcoRef) |d| {
            if (d.kind == .dco and d.as.dco.terminal == null) d.as.dco.terminal = o;
        }
    }
    if (h.node != null) return;
    switch (h.role) {
        .constant, .panel => h.node = o,
        .plain => {},
        .tunnel, .sequence_tunnel, .frame_tunnel, .sequence_local, .shift_left, .shift_right, .iteration, .count, .loop_condition, .tunnel_condition, .selector, .feedback => {
            const border = h.dcoRef.?;
            for (border.as.terminal.terminals.items(), 0..) |t, k| {
                if (t == o) h.index = @intCast(k);
            }
            const outer = border.owner orelse return;
            if (outer.kind == .terminal_holder) h.node = outer.as.terminal_holder.node;
        },
    }
}

fn wire(o: *const Object) void {
    const w = o.as.wire;
    var source: ?*const Object = null;
    var sources: usize = 0;
    for (w.terminals.items()) |end| {
        const t = end orelse continue;
        t.as.terminal_holder.wire = o;
        if (t.as.terminal_holder.direction == .source) {
            sources += 1;
            source = t;
        }
    }
    w.source = if (sources == 1) source else null;
    w.dimensions = w.lastSignalKind.dimensions() orelse 0;
    const s = w.source orelse return;
    w.type = s.typeDescIndex orelse if (s.as.terminal_holder.dcoRef) |d| d.typeDescIndex else null;
}

/// DRAFT: The wire that passes `o` its value through the tunnel its source lies on: the wire of the one side
/// of the tunnel that is a sink, where the tunnel does not index; null where none does.
fn upstream(o: *const Object) ?*const Object {
    const s = o.as.wire.source orelse return null;
    const h = s.as.terminal_holder;
    switch (h.role) {
        .tunnel, .sequence_tunnel, .frame_tunnel => {},
        .plain, .constant, .panel, .sequence_local, .shift_left, .shift_right, .iteration, .count, .loop_condition, .tunnel_condition, .selector, .feedback => return null,
    }
    const border = h.dcoRef.?;
    if (border.kind == .tunnel) {
        if (border.as.tunnel.indexer) |i| {
            if (@as(u32, @bitCast(i.objFlags)) != 0) return null;
        }
    }
    var found: ?*const Object = null;
    for (border.as.terminal.terminals.items()) |t| {
        const side = t.as.terminal_holder;
        if (t == s or side.direction != .sink) continue;
        if (found != null) return null;
        found = side.wire orelse return null;
    }
    return found;
}

fn net(o: *const Object) ?*const Object {
    if (o.as.wire.source == null) return null;
    var at = o;
    var steps: usize = 0;
    while (upstream(at)) |up| : (steps += 1) {
        if (up == o or steps > max_steps) break;
        at = up;
    }
    return at;
}

/// DRAFT: Pairs a terminal of a left side of a shift register with that of its right side in the same frame,
/// and one of a right side with that of its first left side, the left sides of a stacked shift register all
/// pairing with the one right side.
fn pair(o: *const Object) void {
    const h = o.as.terminal_holder;
    const other = switch (h.role) {
        .shift_left => h.dcoRef.?.as.shift_register.rightRegister,
        .shift_right => first(h.dcoRef.?.as.shift_register.leftRegisters.items()),
        else => return,
    } orelse return;
    if (other.kind != .shift_register) return;
    for (other.as.terminal.terminals.items()) |t| {
        if (t.as.terminal_holder.frame != h.frame) continue;
        h.pair = t;
        return;
    }
}

fn first(all: []const *const Object) ?*const Object {
    return if (all.len == 0) null else all[0];
}

/// DRAFT: The first label of the type of `o` and the bases of that type where it is a typedef; empty where
/// none has one.
fn typeLabel(o: *const Object) Slice(u8) {
    var t = (o.typeDescIndex orelse return .empty).*;
    while (t.label.len == 0 and t.code.shape() == .typedef) t = t.as.typedef.base;
    return t.label;
}

/// DRAFT: Names a terminal of a Bundle or Unbundle By Name node whose part's type has no label after the member
/// its `i` names of the cluster of the node's first terminal.
fn byName(o: *const Object) void {
    const h = o.as.terminal_holder;
    if (h.name.len != 0) return;
    const d = h.dcoRef orelse return;
    const n = h.node orelse return;
    if (d.class != .by_name_terminal or n.class != .bundle_by_name or n.as.node.terminals.len == 0) return;
    const part = n.as.node.terminals.items()[0].as.terminal_holder.dcoRef orelse return;
    const t = heap.typeOf(part) orelse return;
    if (t.code.shape() != .cluster) return;
    const members = t.as.cluster.members.items();
    if (d.as.terminal.i < 0 or d.as.terminal.i >= members.len) return;
    h.name = members[@intCast(d.as.terminal.i)].label;
}

/// DRAFT: The frame of `frames` at `at`, or null where `at` names none.
fn frameAt(frames: []const *const Object, at: i64) ?*const Object {
    return if (at >= 0 and at < frames.len) frames[@intCast(at)] else null;
}

fn structure(arena: std.mem.Allocator, o: *const Object) error{OutOfMemory}!void {
    const s = o.as.structure;
    const frames = s.frames.items();
    for (frames, 0..) |f, k| f.as.frame.index = @intCast(k);
    // TODO: the high bit of dIdx is masked as the old reader masks it; what it means is not established.
    s.shown = frameAt(frames, s.dIdx & shown_mask);
    if (o.kind != .case_structure) return;
    const c = o.as.case_structure;
    c.defaultFrame = frameAt(frames, c.selectDefaultCase);
    const ranges = c.selectRangeList.items();
    if (ranges.len == 0) return;
    const counts = try arena.alloc(u32, frames.len + 1);
    @memset(counts, 0);
    for (ranges) |r| {
        if (r.frame < frames.len) counts[r.frame + 1] += 1;
    }
    for (1..counts.len) |k| counts[k] += counts[k - 1];
    const all = try arena.alloc(*const model.CaseRange, counts[frames.len]);
    for (frames, 0..) |f, k| f.as.frame.ranges = .of(all[counts[k]..counts[k + 1]]);
    for (ranges) |*r| {
        if (r.frame >= frames.len) continue;
        all[counts[r.frame]] = r;
        counts[r.frame] += 1;
    }
    assert(counts[frames.len - 1] == all.len);
}

/// DRAFT: The kinds of link a call of `class` names, the first preferred.
fn callees(class: catalog.Class) []const Link.Kind {
    return switch (class) {
        .polymorphic_vi_call => &.{ .pupv, .iuvi },
        .strict_static_vi_reference => &.{ .svvi, .iuvi },
        .class_method_call, .class_method_call0124 => &.{ .dyom, .iuvi },
        else => &.{.iuvi},
    };
}

/// DRAFT: The call of `calls` that `o` is or lies under, or null.
fn callOf(calls: []const *const Object, o: *const Object) ?usize {
    var at: ?*const Object = o;
    while (at) |x| : (at = x.owner) {
        if (x.kind == .frame) return null;
        if (x.kind == .sub_vi or x.kind == .variable) return std.mem.findScalar(*const Object, calls, x);
    }
    return null;
}

/// DRAFT: Points each call at the link whose users name it or an object under it, where one link of the kind
/// its class prefers most among those found does so.
fn links(gpa: std.mem.Allocator, calls: []const *const Object, all: []const Link) error{OutOfMemory}!void {
    const Best = struct { rank: usize, link: ?*const Link, count: u32 };
    const best = try gpa.alloc(Best, calls.len);
    defer gpa.free(best);
    @memset(best, .{ .rank = std.math.maxInt(usize), .link = null, .count = 0 });
    for (all) |*l| {
        for (l.users.items()) |u| {
            const k = callOf(calls, u) orelse continue;
            const rank = std.mem.findScalar(Link.Kind, callees(calls[k].class), l.kind) orelse continue;
            const b = &best[k];
            if (rank > b.rank or b.link == l) continue;
            b.count = if (rank < b.rank) 1 else b.count + 1;
            b.rank = rank;
            b.link = l;
        }
    }
    for (calls, best) |c, b| {
        const found = if (b.count == 1) b.link else null;
        switch (c.kind) {
            .sub_vi => c.as.sub_vi.link = found,
            .variable => c.as.variable.link = found,
            else => assert(false),
        }
    }
}

/// DRAFT: Names a panel terminal after the label of the control it stands for.
fn panelName(o: *const Object) void {
    const h = o.as.terminal_holder;
    if (h.role != .panel) return;
    const d = h.dcoRef orelse return;
    if (d.kind != .dco) return;
    const c = d.as.dco.ddoRef orelse return;
    if (c.kind != .control) return;
    const label = c.as.control.label orelse return;
    h.name = labelText(label.as.label);
}

/// DRAFT: The text of a label: its own, or of a file of LabVIEW 8.5 or earlier that of the one run of the text
/// record it names.
pub fn labelText(l: *const model.Label) Slice(u8) {
    if (l.textRecField.text.len != 0) return l.textRecField.text;
    const r = l.textRecord orelse return .empty;
    return if (r.runs.len == 1) r.runs.items()[0] else .empty;
}

fn control(o: *const Object) void {
    for (o.as.control.parts.items()) |p| {
        if (p.kind == .label and p.as.label.partRole == label_role) {
            o.as.control.label = p;
            return;
        }
    }
}

test compute {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var constant_members: model.Constant = .{};
    var constant: Object = .{ .class = .constant, .kind = .constant, .oid = 5, .owner = null, .as = .{ .constant = &constant_members }, .rest = .empty };
    var given_members: model.TerminalHolder = .{ .dcoRef = &constant };
    var given: Object = .{ .class = .terminal_holder, .kind = .terminal_holder, .oid = 4, .owner = null, .as = .{ .terminal_holder = &given_members }, .rest = .empty };
    var taken_members: model.TerminalHolder = .{};
    var taken: Object = .{ .class = .terminal_holder, .kind = .terminal_holder, .oid = 3, .owner = null, .objFlags = .{ .sink = true }, .as = .{ .terminal_holder = &taken_members }, .rest = .empty };
    const ends = [_]?*const Object{ &given, &taken };
    var wire_members: model.Wire = .{ .terminals = .of(&ends) };
    var signal: Object = .{ .class = .signal, .kind = .wire, .oid = 6, .owner = null, .as = .{ .wire = &wire_members }, .rest = .empty };
    const terminals = [_]*const Object{&taken};
    var node_members: model.Primitive = .{ .node = .{ .terminals = .of(&terminals) } };
    var node: Object = .{ .class = .primitive, .kind = .primitive, .oid = 2, .owner = null, .as = .{ .primitive = &node_members }, .rest = .empty };
    const objects = [_]*const Object{ &node, &given };
    const signals = [_]*const Object{&signal};
    var frame_members: model.Frame = .{ .objects = .of(&objects), .signals = .of(&signals) };
    var frame: Object = .{ .class = .frame, .kind = .frame, .oid = 1, .owner = null, .as = .{ .frame = &frame_members }, .rest = .empty };
    const fields = [_]model.Field{.{ .id = @fromBackingInt(0x0f5), .value = .{ .kind = .object, .as = .{ .object = &frame } } }};
    var root: Object = .{ .class = .root, .kind = .other, .oid = 7, .owner = null, .as = undefined, .rest = .of(&fields) };
    for ([_]*Object{ &node, &given, &signal }) |o| o.owner = &frame;
    taken.owner = &node;
    constant.owner = &given;
    frame.owner = &root;
    const diagram: model.Heap = .{ .root = &root };

    const order = [_]*Object{ &root, &frame, &node, &taken, &given, &constant, &signal };
    _ = try compute(arena.allocator(), std.testing.allocator, .{ null, &diagram }, .{ &.{}, &order }, null, null, &.{}, &.{});

    try std.testing.expectEqual(&frame, node_members.node.frame.?);
    try std.testing.expectEqual(&node, taken_members.node.?);
    try std.testing.expectEqual(&given, given_members.node.?);
    try std.testing.expectEqual(Role.constant, given_members.role);
    try std.testing.expectEqual(model.TerminalHolder.Direction.sink, taken_members.direction);
    try std.testing.expectEqual(&signal, taken_members.wire.?);
    try std.testing.expectEqual(&given, wire_members.source.?);
    try std.testing.expectEqual(&signal, wire_members.net.?);
    try std.testing.expectEqual(&frame, given_members.frame.?);
}
