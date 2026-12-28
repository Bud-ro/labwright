//! DRAFT: Works out where the objects of a document lie in the coordinates of their heap, where each terminal
//! lies and meets its wire, and the runs of each wire's route. `compute` runs inside `Doc.parse`.

const std = @import("std");

const geometry = @import("../model/geometry.zig");
const heap = @import("heap.zig");
const model = @import("../model/tree.zig");
const End = geometry.End;
const Fork = geometry.Fork;
const Object = model.Object;
const Point = model.Point;
const Rect = model.Rect;
const Route = geometry.Route;
const Segment = geometry.Segment;
const Turn = geometry.Turn;

/// DRAFT: Works out `Object.area` and `Terminal.area` of every object of `heaps`, a front panel and a block
/// diagram saved by a LabVIEW `before86` says is older than 8.6.
pub fn place(heaps: [2]?*const model.Heap, before86: bool) void {
    for (heaps, [_]bool{ true, false }) |h, panel| {
        const present = h orelse continue;
        const p: Placer = .{ .panel = panel, .before86 = before86 and !panel };
        p.object(present.root, .{});
    }
}

const Placer = struct {
    panel: bool,
    before86: bool,

    fn object(p: Placer, o: *const Object, origin: Point) void {
        const area = @constCast(&o.area);
        area.* = shift(o.bounds, origin);
        if (p.panel and o.class == .pane and o.owner != null and o.owner.?.class == .panel_root) area.* = shift(o.bounds, .{ .v = -o.bounds.top, .h = -o.bounds.left });
        const inner = if (o.class == .source_node) origin else topLeft(area.*);
        if (o.kind == .terminal or o.kind == .tunnel or o.kind == .shift_register) o.as.terminal.area = shift(o.as.terminal.termBounds, inner);
        const c: Children = .{ .placer = p, .owner = o, .inner = inner, .outer = origin };
        heap.eachChild(o, c, Children.child);
        for (o.rest.items()) |f| c.value(f.value);
    }
};

const Children = struct {
    placer: Placer,
    owner: *const Object,
    /// DRAFT: the origin of what the owner holds, and that of the owner itself
    inner: Point,
    outer: Point,

    fn child(c: Children, o: *const Object) void {
        c.placer.object(o, c.originOf(o));
    }

    fn value(c: Children, v: model.Value) void {
        switch (v.kind) {
            .object => c.child(v.as.object),
            .list => for (v.as.list.items.items()) |item| c.value(item.value),
            .record => for (v.as.record.rest.items()) |f| c.value(f.value),
            .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .typed, .type, .integer, .single, .double => {},
        }
    }

    fn originOf(c: Children, o: *const Object) Point {
        const owner = c.owner;
        // TODO: no route checks this rule, which the old reader followed: files of LabVIEW 8.5 store no
        // compressed wire table.
        if (c.placer.before86 and isStructure(owner) and owner.kind != .flat_sequence and o.kind != .label) return c.outer;
        if (!c.placer.panel or owner.class != .pane or !member(owner, o)) return c.inner;
        const pane = owner.as.pane;
        var at = add(c.inner, pane.origin);
        const holder = owner.owner orelse return at;
        if (holder.class == .cluster) {
            at = add(at, storedTopLeft(owner));
        } else if (holder.class == .panel_root and (o.class == .chrome or o.class == .text_label)) {
            at = add(at, topLeft(owner.bounds));
        }
        return at;
    }
};

/// DRAFT: Whether `o` is one of the objects of `pane`, not one of its parts.
fn member(pane: *const Object, o: *const Object) bool {
    return std.mem.findScalar(*const Object, pane.as.pane.objects.items(), o) != null;
}

/// DRAFT: The tops and lefts of `o` and of the objects that hold it, up to the first whose bounds are empty.
fn storedTopLeft(o: *const Object) Point {
    var at: Point = .{};
    var x: ?*const Object = o;
    while (x) |y| : (x = y.owner) {
        if (std.meta.eql(y.bounds, Rect{})) break;
        at = add(at, topLeft(y.bounds));
    }
    return at;
}

fn isStructure(o: *const Object) bool {
    return o.kind == .structure or o.kind == .loop or o.kind == .flat_sequence or o.kind == .case_structure;
}

pub fn topLeft(r: Rect) Point {
    return .{ .v = r.top, .h = r.left };
}

pub fn add(a: Point, b: Point) Point {
    return .{ .v = a.v +% b.v, .h = a.h +% b.h };
}

pub fn shift(r: Rect, by: Point) Rect {
    return .{ .top = r.top +% by.v, .left = r.left +% by.h, .bottom = r.bottom +% by.v, .right = r.right +% by.h };
}

/// DRAFT: The middle of `r`, half its width and height from its top left, rounded toward its top left.
pub fn middle(r: Rect) Point {
    return .{ .v = r.top +% @divTrunc(r.bottom -% r.top, 2), .h = r.left +% @divTrunc(r.right -% r.left, 2) };
}

/// DRAFT: Works out `TerminalHolder.area` and `TerminalHolder.attach` of `o`, a terminal whose heap is placed.
pub fn terminal(o: *const Object) void {
    const h = o.as.terminal_holder;
    if (o.class == .panel_terminal) {
        h.area = o.area;
        h.attach = middle(o.area);
        return;
    }
    const d = h.dcoRef orelse return;
    switch (d.kind) {
        .terminal, .tunnel, .shift_register => {
            h.area = d.as.terminal.area;
            h.attach = add(add(middle(h.area), d.as.terminal.termHotPoint), hotPoint(d, h.direction));
        },
        .constant => {
            const c = d.as.constant.ddoRef orelse return;
            h.area = body(c);
            h.attach = middle(h.area);
        },
        else => {},
    }
}

/// DRAFT: The area of `c` but its label: where the first text label it holds that has text is shown and lies
/// inside it, the decoration it holds that shares its bottom right corner, else the union of the other objects it
/// holds, within its area.
pub fn body(c: *const Object) Rect {
    var b: Body = .{ .box = c.area };
    heap.eachChild(c, &b, Body.label);
    for (c.rest.items()) |f| b.value(f.value, Body.label);
    const label = b.found orelse return b.box;
    if (label.objFlags.label_hidden or !inside(label.area, b.box)) return b.box;
    heap.eachChild(c, &b, Body.child);
    for (c.rest.items()) |f| b.value(f.value, Body.child);
    const v = b.frame orelse b.all orelse return b.box;
    const box = b.box;
    const clipped: Rect = .{ .top = @max(v.top, box.top), .left = @max(v.left, box.left), .bottom = @min(v.bottom, box.bottom), .right = @min(v.right, box.right) };
    return if (isPositive(clipped)) clipped else box;
}

const Body = struct {
    box: Rect,
    found: ?*const Object = null,
    all: ?Rect = null,
    frame: ?Rect = null,

    fn label(b: *Body, o: *const Object) void {
        if (b.found != null or o.class != .text_label) return;
        if (std.mem.trim(u8, o.as.label.textRecField.text.items(), &std.ascii.whitespace).len != 0) b.found = o;
    }

    fn child(b: *Body, o: *const Object) void {
        if (o == b.found or std.meta.eql(o.bounds, Rect{}) or !isPositive(o.area)) return;
        b.all = if (b.all) |u| join(u, o.area) else o.area;
        const decoration = o.class == .chrome or o.class == .list_item or o.class == .attachment_arrow;
        if (b.frame == null and decoration and o.area.right == b.box.right and o.area.bottom == b.box.bottom) b.frame = o.area;
    }

    fn value(b: *Body, v: model.Value, comptime visit: fn (*Body, *const Object) void) void {
        switch (v.kind) {
            .object => visit(b, v.as.object),
            .list => for (v.as.list.items.items()) |item| b.value(item.value, visit),
            .record => for (v.as.record.rest.items()) |f| b.value(f.value, visit),
            .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .typed, .type, .integer, .single, .double => {},
        }
    }
};

pub fn isPositive(r: Rect) bool {
    return r.right > r.left and r.bottom > r.top;
}

fn inside(a: Rect, b: Rect) bool {
    return a.left >= b.left and a.top >= b.top and a.right <= b.right and a.bottom <= b.bottom;
}

fn join(a: Rect, b: Rect) Rect {
    return .{ .top = @min(a.top, b.top), .left = @min(a.left, b.left), .bottom = @max(a.bottom, b.bottom), .right = @max(a.right, b.right) };
}

/// DRAFT: Where a part that draws a terminal meets its wire when it stores no termHotPoint, from the middle of
/// its area: 8 to the left on the strip of 8 wide by which a cluster enters a Bundle or Bundle By Name node, and
/// 6 right and 6 down on a terminal of a built-in function that takes or gives a cluster.
fn hotPoint(d: *const Object, direction: model.TerminalHolder.Direction) Point {
    const a = d.as.terminal.area;
    return switch (d.class) {
        .by_name_terminal, .bundle_terminal => if (direction == .sink and a.right -% a.left == strip_width) .{ .h = -strip_width } else .{},
        .primitive_cluster_terminal => .{ .v = 6, .h = 6 },
        else => .{},
    };
}

const strip_width = 8;

/// DRAFT: Whether LabVIEW meets terminal `o` where the icon of its built-in function places it, which the file
/// does not hold.
pub fn iconPlaced(o: *const Object) bool {
    const d = o.as.terminal_holder.dcoRef orelse return false;
    return d.class == .primitive_terminal;
}

/// DRAFT: The attach of terminal `end` where its area is placed.
fn placed(end: ?*const Object) ?Point {
    const t = end orelse return null;
    const a = t.as.terminal_holder.area;
    if (a.right == a.left and a.bottom == a.top) return null;
    return t.as.terminal_holder.attach;
}

/// DRAFT: Works out `Wire.segments` and `Wire.ends` of wire `o`, whose terminals are placed: the route walked from
/// the attach of its first end.
pub fn wire(arena: std.mem.Allocator, o: *const Object) error{OutOfMemory}!void {
    const w = o.as.wire;
    const terminals = w.terminals.items();
    if (terminals.len == 0) return;
    const start = placed(terminals[0]) orelse return;
    const r = w.compressedWireTable;
    const runs = switch (r.shape) {
        .none => return,
        .point => try arena.dupe(Segment, &.{.{ .from = start, .to = start }}),
        .path => runs: {
            if (terminals.len != 2) return;
            const end = placed(terminals[1]) orelse return;
            break :runs try path(arena, r, start, end, iconPlaced(terminals[0].?) and !iconPlaced(terminals[1].?)) orelse return;
        },
        .tree => runs: {
            const walked = try tree(arena, r, start) orelse return;
            if (!meetsAll(terminals, walked)) solve(terminals, walked);
            break :runs walked;
        },
    };
    w.segments = .of(runs);
    w.ends = .of(try ends(arena, terminals, runs, r.shape));
}

/// DRAFT: Whether a leaf of `runs` meets each end of `terminals` but the first that is placed and not placed by
/// the icon of a built-in function.
fn meetsAll(terminals: []const ?*const Object, runs: []const Segment) bool {
    for (terminals[1..]) |end| {
        const t = end orelse continue;
        const at = placed(t) orelse continue;
        if (iconPlaced(t)) continue;
        for (runs, 0..) |run, k| {
            if (std.meta.eql(run.to, at) and (k + 1 == runs.len or !std.meta.eql(runs[k + 1].from, run.to))) break;
        } else return false;
    }
    return true;
}

/// DRAFT: Moves `runs`, a tree walked from an attach that is not where its first end meets it, to the one place
/// where its leaves meet every end `meetsAll` asks for, where there is exactly one; else leaves them.
fn solve(terminals: []const ?*const Object, runs: []Segment) void {
    const seed = for (terminals[1..]) |end| {
        const t = end orelse continue;
        if (placed(t) != null and !iconPlaced(t)) break t.as.terminal_holder.attach;
    } else return;
    var found: ?Point = null;
    var by: Point = .{};
    for (runs, 0..) |run, k| {
        if (k + 1 < runs.len and std.meta.eql(runs[k + 1].from, run.to)) continue;
        const move: Point = .{ .v = seed.v -% run.to.v -% by.v, .h = seed.h -% run.to.h -% by.h };
        moveAll(runs, move);
        by = add(by, move);
        if (meetsAll(terminals, runs)) {
            if (found != null and !std.meta.eql(found.?, by)) {
                found = null;
                break;
            }
            found = by;
        }
    }
    const back: Point = if (found) |f| .{ .v = f.v -% by.v, .h = f.h -% by.h } else .{ .v = -%by.v, .h = -%by.h };
    moveAll(runs, back);
}

fn moveAll(runs: []Segment, by: Point) void {
    for (runs) |*x| x.* = .{ .from = add(x.from, by), .to = add(x.to, by), .from_fork = x.from_fork, .to_fork = x.to_fork };
}

fn headingOf(from: Point, to: Point) geometry.Headings {
    return .{ .up = to.v < from.v, .left = to.h < from.h, .down = to.v > from.v, .right = to.h > from.h };
}

fn ends(arena: std.mem.Allocator, terminals: []const ?*const Object, runs: []const Segment, shape: Route.Shape) error{OutOfMemory}![]End {
    const out = try arena.alloc(End, terminals.len);
    out[0] = .{ .terminal = terminals[0].?, .segment = 0, .point = runs[0].from, .heading = headingOf(runs[0].to, runs[0].from) };
    if (shape != .tree) {
        const last = runs.len - 1;
        out[1] = .{ .terminal = terminals[1].?, .segment = @intCast(last), .point = runs[last].to, .heading = headingOf(runs[last].from, runs[last].to) };
        return out[0..2];
    }
    var n: usize = 1;
    for (runs, 0..) |run, k| {
        if (k + 1 < runs.len and std.meta.eql(runs[k + 1].from, run.to)) continue;
        const t = leafEnd(terminals, out[0..n], run.to) orelse continue;
        out[n] = .{ .terminal = t, .segment = @intCast(k), .point = run.to, .heading = headingOf(run.from, run.to) };
        n += 1;
    }
    return out[0..n];
}

/// DRAFT: The end of `terminals` not yet in `found` that a leaf at `p` meets: the one whose attach is `p`, else
/// the one terminal placed by its function's icon whose area holds `p`.
fn leafEnd(terminals: []const ?*const Object, found: []const End, p: Point) ?*const Object {
    var held: ?*const Object = null;
    var count: usize = 0;
    for (terminals[1..]) |end| {
        const t = end orelse continue;
        if (taken(found, t)) continue;
        const h = t.as.terminal_holder;
        if (placed(t) == null) continue;
        if (std.meta.eql(h.attach, p) and !iconPlaced(t)) return t;
        if (iconPlaced(t) and holds(h.area, p)) {
            held = t;
            count += 1;
        }
    }
    return if (count == 1) held else null;
}

fn taken(found: []const End, t: *const Object) bool {
    for (found) |e| {
        if (e.terminal == t) return true;
    }
    return false;
}

fn holds(r: Rect, p: Point) bool {
    return p.h >= r.left and p.h < r.right and p.v >= r.top and p.v < r.bottom;
}

/// DRAFT: One of the four directions, as a step of one pixel.
const Step = struct {
    v: i16,
    h: i16,

    fn of(heading: geometry.Headings) ?Step {
        if (heading.up) return .{ .v = -1, .h = 0 };
        if (heading.left) return .{ .v = 0, .h = -1 };
        if (heading.down) return .{ .v = 1, .h = 0 };
        if (heading.right) return .{ .v = 0, .h = 1 };
        return null;
    }

    fn horizontal(s: Step) bool {
        return s.v == 0;
    }

    /// DRAFT: The step a quarter turn from `s` gives: toward the greater coordinate where `positive`.
    fn turned(s: Step, positive: bool) Step {
        const sign: i16 = if (positive) 1 else -1;
        return if (s.horizontal()) .{ .v = sign, .h = 0 } else .{ .v = 0, .h = sign };
    }

    fn back(s: Step) Step {
        return .{ .v = -s.v, .h = -s.h };
    }

    fn eql(a: Step, b: Step) bool {
        return a.v == b.v and a.h == b.h;
    }

    fn move(s: Step, p: Point, by: u16) Point {
        const n: i16 = @bitCast(by);
        return .{ .v = p.v +% s.v *% n, .h = p.h +% s.h *% n };
    }
};

const up: Step = .{ .v = -1, .h = 0 };
const down: Step = .{ .v = 1, .h = 0 };
const left: Step = .{ .v = 0, .h = -1 };
const right: Step = .{ .v = 0, .h = 1 };

/// DRAFT: The segments of a path from `start` whose far end meets `end`: one per stored run, then the last run
/// along its axis to the coordinate of `end` on that axis. Where `pinned`, the coordinate of `start` across the
/// last run is not known and is taken from `end`, which the last run meets. Null where the path turns other
/// than positive or negative.
pub fn path(arena: std.mem.Allocator, r: Route, start: Point, end: Point, pinned: bool) error{OutOfMemory}!?[]Segment {
    var step = Step.of(r.start) orelse return null;
    const lengths = r.lengths.items();
    const turns = r.turns.items();
    for (turns) |t| {
        if (t != .positive and t != .negative) return null;
    }
    const out = try arena.alloc(Segment, lengths.len + 1);
    var n: usize = 0;
    var at = start;
    for (lengths, 0..) |l, k| {
        if (k > 0) step = step.turned(turns[k - 1] == .positive);
        const next = step.move(at, l);
        out[n] = .{ .from = at, .to = next };
        n += 1;
        at = next;
    }
    if (turns.len != 0) step = step.turned(turns[turns.len - 1] == .positive);
    if (pinned) {
        const by: Point = if (step.horizontal()) .{ .v = end.v -% at.v } else .{ .h = end.h -% at.h };
        for (out[0..n]) |*x| x.* = .{ .from = add(x.from, by), .to = add(x.to, by) };
        at = add(at, by);
    }
    const last: Point = if (step.horizontal()) .{ .v = at.v, .h = end.h } else .{ .v = end.v, .h = at.h };
    if (!std.meta.eql(last, at) or n == 0) {
        out[n] = .{ .from = at, .to = last };
        n += 1;
    }
    return out[0..n];
}

const max_forks = 256;

const Pending = struct { at: Point, fork: Fork, steps: [3]Step, count: u8, next: u8 };

/// DRAFT: The segments of a tree from `start`, each run after a `back` beginning at the fork it returns to.
/// Null where a turn is not one this walk knows or a `back` finds no fork with a direction left.
pub fn tree(arena: std.mem.Allocator, r: Route, start: Point) error{OutOfMemory}!?[]Segment {
    const lengths = r.lengths.items();
    const turns = r.turns.items();
    const out = try arena.alloc(Segment, lengths.len);
    var stack: [max_forks]Pending = undefined;
    var depth: usize = 0;
    var at = start;
    var step: Step = undefined;
    var from_fork: Fork = .none;
    const firsts = [_]Step{ up, left, down, right };
    const set = [_]bool{ r.start.up, r.start.left, r.start.down, r.start.right };
    var p: Pending = .{ .at = start, .fork = .start, .steps = undefined, .count = 0, .next = 0 };
    var first: ?Step = null;
    for (firsts, set) |s, on| {
        if (!on) continue;
        if (first == null) {
            first = s;
        } else {
            p.steps[p.count] = s;
            p.count += 1;
        }
    }
    step = first orelse return null;
    if (p.count != 0) {
        stack[0] = p;
        depth = 1;
        from_fork = .start;
    }
    for (lengths, 0..) |l, k| {
        if (k > 0) {
            switch (turns[k - 1]) {
                .positive, .negative => |t| step = step.turned(t == .positive),
                .back => {
                    while (depth > 0 and stack[depth - 1].next >= stack[depth - 1].count) depth -= 1;
                    if (depth == 0) return null;
                    const top = &stack[depth - 1];
                    at = top.at;
                    from_fork = top.fork;
                    step = top.steps[top.next];
                    top.next += 1;
                },
                .cross, .down_right, .up_right, .up_down => |t| {
                    const fork: Fork, const steps: []const Step = switch (t) {
                        .cross => .{ .cross, &.{ up, down, right } },
                        .down_right => .{ .down_right, &.{ down, right } },
                        .up_right => .{ .up_right, &.{ up, right } },
                        else => .{ .up_down, &.{ up, down } },
                    };
                    if (depth == max_forks) return null;
                    const blocked = step.back();
                    var q: Pending = .{ .at = at, .fork = fork, .steps = undefined, .count = 0, .next = 0 };
                    for (steps[1..]) |s| {
                        q.steps[q.count] = if (s.eql(blocked)) left else s;
                        q.count += 1;
                    }
                    stack[depth] = q;
                    depth += 1;
                    step = if (steps[0].eql(blocked)) left else steps[0];
                    if (k > 0) out[k - 1].to_fork = fork;
                    from_fork = fork;
                },
                // TODO: a route that stores marks returns by this turn to a point its marks name, in a direction
                // not established; such a tree is not walked.
                .unknown_2 => return null,
            }
        }
        const next = step.move(at, l);
        out[k] = .{ .from = at, .to = next, .from_fork = from_fork };
        from_fork = .none;
        at = next;
    }
    return out;
}

test place {
    var label_members: model.Label = .{};
    var label: Object = .{ .class = .text_label, .kind = .label, .oid = 3, .owner = null, .bounds = .{ .top = -14, .left = 0, .bottom = 0, .right = 30 }, .as = .{ .label = &label_members }, .rest = .empty };
    var node_members: model.Node = .{ .label = &label };
    var node: Object = .{ .class = .bundle, .kind = .node, .oid = 2, .owner = null, .bounds = .{ .top = 10, .left = 20, .bottom = 42, .right = 52 }, .as = .{ .node = &node_members }, .rest = .empty };
    const objects = [_]*const Object{&node};
    var frame_members: model.Frame = .{ .objects = .of(&objects) };
    var frame: Object = .{ .class = .frame, .kind = .frame, .oid = 1, .owner = null, .as = .{ .frame = &frame_members }, .rest = .empty };
    var loop_frames = [_]*const Object{&frame};
    var loop_members: model.Loop = .{ .structure = .{ .frames = .of(&loop_frames) } };
    var loop: Object = .{ .class = .while_loop, .kind = .loop, .oid = 4, .owner = null, .bounds = .{ .top = 100, .left = 200, .bottom = 300, .right = 400 }, .as = .{ .loop = &loop_members }, .rest = .empty };
    frame.owner = &loop;
    node.owner = &frame;
    label.owner = &node;
    const diagram: model.Heap = .{ .root = &loop };

    place(.{ null, &diagram }, false);

    try std.testing.expectEqual(Rect{ .top = 110, .left = 220, .bottom = 142, .right = 252 }, node.area);
    try std.testing.expectEqual(Rect{ .top = 96, .left = 220, .bottom = 110, .right = 250 }, label.area);

    place(.{ null, &diagram }, true);

    try std.testing.expectEqual(Rect{ .top = 10, .left = 20, .bottom = 42, .right = 52 }, node.area);
}

test path {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const r: Route = .{ .shape = .path, .start = .{ .right = true }, .turns = .of(&[_]Turn{ .positive, .negative }), .lengths = .of(&[_]u16{ 10, 5 }) };

    const segments = (try path(arena.allocator(), r, .{ .v = 0, .h = 0 }, .{ .v = 5, .h = -3 }, false)).?;
    const moved = (try path(arena.allocator(), r, .{ .v = 0, .h = 0 }, .{ .v = 7, .h = -3 }, true)).?;

    try std.testing.expectEqual(3, segments.len);
    try std.testing.expectEqual(Point{ .v = 0, .h = 10 }, segments[0].to);
    try std.testing.expectEqual(Point{ .v = 5, .h = 10 }, segments[1].to);
    try std.testing.expectEqual(Point{ .v = 5, .h = -3 }, segments[2].to);
    try std.testing.expectEqual(Point{ .v = 2, .h = 0 }, moved[0].from);
}

test tree {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const r: Route = .{ .shape = .tree, .start = .{ .right = true }, .turns = .of(&[_]Turn{ .down_right, .back }), .lengths = .of(&[_]u16{ 4, 6, 8 }) };

    const segments = (try tree(arena.allocator(), r, .{ .v = 0, .h = 0 })).?;

    try std.testing.expectEqual(3, segments.len);
    try std.testing.expectEqual(Fork.down_right, segments[0].to_fork);
    try std.testing.expectEqual(Point{ .v = 6, .h = 4 }, segments[1].to);
    try std.testing.expectEqual(Fork.down_right, segments[2].from_fork);
    try std.testing.expectEqual(Point{ .v = 0, .h = 12 }, segments[2].to);
}

test wire {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var parts: [2]model.Terminal = .{ .{ .area = .{ .top = 10, .left = 20, .bottom = 20, .right = 30 } }, .{ .area = .{ .top = 40, .left = 80, .bottom = 50, .right = 90 } } };
    var part_objects: [2]Object = undefined;
    var holder_members: [2]model.TerminalHolder = undefined;
    var holders: [2]Object = undefined;
    var wired: [2]?*const Object = undefined;
    for (&parts, &part_objects, &holder_members, &holders, &wired, 0..) |*t, *p, *m, *h, *e, k| {
        p.* = .{ .class = .sub_vi_terminal, .kind = .terminal, .oid = @intCast(10 + k), .owner = null, .as = .{ .terminal = t }, .rest = .empty };
        m.* = .{ .dcoRef = p };
        h.* = .{ .class = .terminal_holder, .kind = .terminal_holder, .oid = @intCast(20 + k), .owner = null, .as = .{ .terminal_holder = m }, .rest = .empty };
        terminal(h);
        e.* = h;
    }
    var wire_members: model.Wire = .{ .terminals = .of(&wired), .compressedWireTable = .{ .shape = .path, .start = .{ .right = true }, .turns = .of(&[_]Turn{.positive}), .lengths = .of(&[_]u16{30}) } };
    const signal: Object = .{ .class = .signal, .kind = .wire, .oid = 1, .owner = null, .as = .{ .wire = &wire_members }, .rest = .empty };

    try wire(arena.allocator(), &signal);

    try std.testing.expectEqual(Point{ .v = 15, .h = 25 }, holder_members[0].attach);
    try std.testing.expectEqual(2, wire_members.segments.len);
    try std.testing.expectEqual(Point{ .v = 45, .h = 55 }, wire_members.segments.items()[1].to);
    try std.testing.expectEqual(2, wire_members.ends.len);
    try std.testing.expectEqual(geometry.Headings{ .down = true }, wire_members.ends.items()[1].heading);
}
