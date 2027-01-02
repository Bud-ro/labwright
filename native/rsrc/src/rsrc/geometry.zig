//! DRAFT: Works out where the objects of a document lie in the coordinates of their heap, where each terminal
//! lies and meets its wire, and the runs of each wire's route, inside `Doc.parse`.

const std = @import("std");

const catalog = @import("../catalog.zig");
const geometry = @import("../model/geometry.zig");
const heap = @import("heap.zig");
const model = @import("../model/tree.zig");
const End = geometry.End;
const Fork = geometry.Segment.Fork;
const Object = model.Object;
const Point = model.Point;
const Rect = model.Rect;
const Route = geometry.Route;
const Segment = geometry.Segment;
const Turn = geometry.Route.Turn;

/// DRAFT: How the objects of one heap are placed: of a front panel, and saved by a LabVIEW older than 8.6.
pub const Placing = struct {
    panel: bool,
    before86: bool,

    /// DRAFT: Works out `Object.area` of `o`, whose owner's objects lie from `origin`, and the `Terminal.area` of
    /// a part, and gives the origin of the objects `o` holds.
    pub fn object(p: Placing, o: *Object, origin: Point) Point {
        o.area = shift(o.bounds, origin);
        if (p.panel and o.class == .pane and o.owner != null and o.owner.?.class == .panel_root) o.area = shift(o.bounds, .{ .v = -o.bounds.top, .h = -o.bounds.left });
        // TODO: the bounds of a source node or a feedback node do not move what it holds; what they record is not established.
        const inner = if (o.class == .source_node or o.class == .feedback_node) origin else topLeft(o.area);
        if (o.kind.is(model.Terminal)) o.as.terminal.area = shift(o.as.terminal.term_bounds, inner);
        return inner;
    }

    /// DRAFT: The origin of `child`, which `owner` holds in field `field`, from `inner`, the origin of what the
    /// owner holds, and `outer`, that of the owner itself.
    pub fn originOf(p: Placing, owner: *const Object, child: *const Object, field: catalog.FieldId, inner: Point, outer: Point) Point {
        // TODO: no route checks this rule: files of LabVIEW 8.5 store no compressed wire table.
        if (p.before86 and isStructure(owner) and owner.kind != .flat_sequence and child.kind != .label) return outer;
        if (p.before86 and drawsRows(owner)) return outer;
        if (owner.class != .pane or field != .objects) return inner;
        if (!p.panel) return if (child.class == .chrome) inner else add(inner, negate(membersTopLeft(owner)));
        var at = add(inner, owner.as.pane.origin);
        const holder = owner.owner orelse return at;
        if (holder.class == .cluster) {
            at = add(at, storedTopLeft(owner));
        } else if (holder.class == .panel_root and (child.class == .chrome or child.class == .text_label)) {
            at = add(at, topLeft(owner.bounds));
        }
        return at;
    }
};

/// DRAFT: The least top and left of the bounds of the members of pane `o`, decorations aside, which a pane of a
/// block diagram lays out from its top left.
fn membersTopLeft(o: *const Object) Point {
    var at: ?Point = null;
    for (o.as.pane.objects.items()) |m| {
        if (m.class == .chrome or std.meta.eql(m.bounds, Rect{})) continue;
        const t = topLeft(m.bounds);
        at = if (at) |a| .{ .v = @min(a.v, t.v), .h = @min(a.h, t.h) } else t;
    }
    return at orelse .{};
}

fn negate(a: Point) Point {
    return .{ .v = -%a.v, .h = -%a.h };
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

/// DRAFT: Whether `o` is a node drawn expanded: its label lies in the node or a terminal of it is drawn as a row.
fn drawsRows(o: *const Object) bool {
    if (!o.kind.is(model.Node)) return false;
    if (o.as.node.label) |l| {
        if (l.kind == .label and l.obj_flags.label.in_node) return true;
    }
    for (o.as.node.terminals.items()) |h| {
        if (h.kind == .terminal_holder and h.obj_flags.terminal_holder.node_row) return true;
    }
    return false;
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
    const d = h.dco_ref orelse return;
    if (d.kind.is(model.Terminal)) {
        h.area = d.as.terminal.area;
        if (h.node) |n| {
            if (n.kind == .primitive and d.kind == .terminal) h.area = shift(h.area, iconOffset(n));
        }
        if (h.node) |n| {
            if (h.direction == .source and sharesWithSink(n, o) and middle(h.area).h < middle(n.area).h) h.area = mirrored(h.area, n.area);
        }
        h.attach = add(add(middle(h.area), d.as.terminal.term_hot_point), hotPoint(d, h.direction));
    } else if (d.kind == .constant) {
        const c = d.as.constant.ddo_ref orelse return;
        h.area = frame(c) orelse body(c);
        h.attach = middle(h.area);
    }
}

/// DRAFT: Whether a sink of node `n` other than terminal `t` holds the part `t` holds: an input and an output that
/// one part draws, as those of a parameter of a shared library call or of a row of Scan From String are.
fn sharesWithSink(n: *const Object, t: *const Object) bool {
    if (!n.kind.is(model.Node)) return false;
    for (n.as.node.terminals.items()) |x| {
        if (x != t and x.as.terminal_holder.dco_ref == t.as.terminal_holder.dco_ref and x.as.terminal_holder.direction == .sink) return true;
    }
    return false;
}

/// DRAFT: `r` reflected across the vertical line through the middle of `across`: where an output lies whose part an
/// input of its node shares and stores on the left half of the node, across the node from that input.
fn mirrored(r: Rect, across: Rect) Rect {
    return .{ .top = r.top, .bottom = r.bottom, .left = across.left +% across.right -% r.right, .right = across.left +% across.right -% r.left };
}

/// DRAFT: The frame of the value control `c` shows, or the control a type definition holds shows: the area of its
/// part of role frame; null where it has none, as a Boolean has none.
fn frame(c: *const Object) ?Rect {
    var x = c;
    while (x.class == .type_definition) x = for (x.children.items()) |y| {
        if (y.kind == .control) break y;
    } else return null;
    for (x.children.items()) |p| {
        if (p.kind.is(model.Part) and p.as.part.part_role == .frame) return p.area;
    }
    return null;
}

/// DRAFT: The area of `c` but its label: where the first text label it holds that has text is shown and lies
/// inside it, the decoration it holds that shares its bottom right corner, else the union of the other objects it
/// holds, within its area.
pub fn body(c: *const Object) Rect {
    var b: Body = .{ .box = c.area };
    heap.eachChild(c, &b, Body.label);
    for (c.rest.items()) |f| b.value(f.value, Body.label);
    const label = b.found orelse return b.box;
    if (label.obj_flags.label.hidden or !inside(label.area, b.box)) return b.box;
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
        if (std.mem.trim(u8, o.as.part.text_rec_field.text.items(), &std.ascii.whitespace).len != 0) b.found = o;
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
            .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .type, .data => {},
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

/// DRAFT: Where a part that draws a terminal meets its wire when it stores no term_hot_point, from the middle of
/// its area: 8 to the left on the strip of 8 wide by which a cluster enters a Bundle or Bundle By Name node.
fn hotPoint(d: *const Object, direction: model.TerminalHolder.Direction) Point {
    const a = d.as.terminal.area;
    return switch (d.class) {
        .by_name_terminal, .bundle_terminal => if (direction == .sink and a.right -% a.left == strip_width) .{ .h = -strip_width } else .{},
        else => .{},
    };
}

const strip_width = 8;

/// DRAFT: Where the term_bounds of the terminals of `n`, a node of a built-in function, count from in the node:
/// the offset `catalog.icon_offsets` gives, else that which centers the box of their term_bounds in the node.
pub fn iconOffset(n: *const Object) Point {
    var box: ?Rect = null;
    for (n.as.primitive.node.terminals.items()) |t| {
        const d = t.as.terminal_holder.dco_ref orelse continue;
        if (d.kind != .terminal) continue;
        const r = d.as.terminal.term_bounds;
        box = if (box) |b| join(b, r) else r;
    }
    const b = box orelse return .{};
    var at: Point = .{ .v = centered(b.top, b.bottom), .h = centered(b.left, b.right) };
    for (catalog.icon_offsets) |o| {
        if (o.id != n.as.primitive.prim_res_id) continue;
        switch (o.axis) {
            .v => at.v = o.at,
            .h => at.h = o.at,
        }
    }
    return at;
}

fn centered(low: i16, high: i16) i16 {
    return @divFloor(catalog.primitive_side - (high -% low) + 1, 2) -% low;
}

/// DRAFT: The attach of terminal `end` where its area is placed.
fn placed(end: ?*const Object) ?Point {
    const t = end orelse return null;
    const a = t.as.terminal_holder.area;
    if (a.right == a.left and a.bottom == a.top) return null;
    return t.as.terminal_holder.attach;
}

/// DRAFT: Works out `Wire.segments`, `Wire.ends` and `Wire.junctions` of wire `o`, whose terminals are placed: the route walked from
/// the attach of its first end.
pub fn wire(arena: std.mem.Allocator, o: *const Object) error{OutOfMemory}!void {
    const w = o.as.wire;
    const terminals = w.terminals.items();
    if (terminals.len == 0) return;
    const start = placed(terminals[0]) orelse return;
    const r = w.compressed_wire_table;
    const runs = switch (r.shape) {
        .none => return,
        .point => try arena.dupe(Segment, &.{.{ .from = start, .to = start }}),
        .path => runs: {
            if (terminals.len != 2) return;
            const end = placed(terminals[1]) orelse return;
            break :runs try path(arena, r, start, end) orelse try tree(arena, r, start, end) orelse return;
        },
        .tree => runs: {
            const walked = try tree(arena, r, start, null) orelse return;
            if (!meetsAll(terminals, walked)) solve(terminals, walked);
            break :runs walked;
        },
    };
    w.segments = .of(runs);
    w.ends = .of(try ends(arena, terminals, runs, r.shape));
    w.junctions = .of(try junctions(arena, runs));
}

/// DRAFT: The points where `runs` fork at a turn, in the order the runs reach them; a turn that forks sets the
/// fork of the far end of the run before it, so each such point is the far end of one run.
fn junctions(arena: std.mem.Allocator, runs: []const Segment) error{OutOfMemory}![]Point {
    var n: usize = 0;
    for (runs) |run| n += @intFromBool(forksAtTurn(run.to_fork));
    const out = try arena.alloc(Point, n);
    n = 0;
    for (runs) |run| {
        if (!forksAtTurn(run.to_fork)) continue;
        out[n] = run.to;
        n += 1;
    }
    return out;
}

fn forksAtTurn(f: Fork) bool {
    return switch (f) {
        .cross, .down_right, .up_right, .up_down => true,
        .none, .start, .through => false,
    };
}

/// DRAFT: Whether a leaf of `runs` meets each end of `terminals` but the first that is placed.
fn meetsAll(terminals: []const ?*const Object, runs: []const Segment) bool {
    for (terminals[1..]) |end| {
        const t = end orelse continue;
        const at = placed(t) orelse continue;
        for (runs, 0..) |run, k| {
            if (std.meta.eql(run.to, at) and endsAt(runs, k)) break;
        } else return false;
    }
    return true;
}

/// DRAFT: Whether an end of a tree may meet the far point of run `k` of `runs`: a leaf, where no run goes on, or a
/// point the route runs through.
fn endsAt(runs: []const Segment, k: usize) bool {
    return k + 1 == runs.len or !std.meta.eql(runs[k + 1].from, runs[k].to) or runs[k].to_fork == .through;
}

/// DRAFT: Moves `runs`, a tree walked from an attach that is not where its first end meets it, to the one place
/// where its leaves meet every end `meetsAll` asks for, where there is exactly one; else leaves them.
fn solve(terminals: []const ?*const Object, runs: []Segment) void {
    const seed = for (terminals[1..]) |end| {
        const t = end orelse continue;
        if (placed(t) != null) break t.as.terminal_holder.attach;
    } else return;
    var found: ?Point = null;
    var by: Point = .{};
    for (runs, 0..) |run, k| {
        if (!endsAt(runs, k)) continue;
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
        if (!endsAt(runs, k)) continue;
        while (leafEnd(terminals, out[0..n], run.to)) |t| {
            out[n] = .{ .terminal = t, .segment = @intCast(k), .point = run.to, .heading = headingOf(run.from, run.to) };
            n += 1;
        }
    }
    return out[0..n];
}

/// DRAFT: The end of `terminals` not yet in `found` that a leaf at `p` meets: the one whose attach is `p`.
fn leafEnd(terminals: []const ?*const Object, found: []const End, p: Point) ?*const Object {
    for (terminals[1..]) |end| {
        const t = end orelse continue;
        if (taken(found, t) or placed(t) == null) continue;
        if (std.meta.eql(t.as.terminal_holder.attach, p)) return t;
    }
    return null;
}

fn taken(found: []const End, t: *const Object) bool {
    for (found) |e| {
        if (e.terminal == t) return true;
    }
    return false;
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
/// along its axis to the coordinate of `end` on that axis. Null where the path forks or goes back.
pub fn path(arena: std.mem.Allocator, r: Route, start: Point, end: Point) error{OutOfMemory}!?[]Segment {
    var step = Step.of(r.start) orelse return null;
    const lengths = r.lengths.items();
    const turns = r.turns.items();
    for (turns) |t| {
        if (t != .positive and t != .negative and t != .straight) return null;
    }
    const out = try arena.alloc(Segment, lengths.len + 1);
    var n: usize = 0;
    var at = start;
    for (lengths, 0..) |l, k| {
        if (k > 0 and turns[k - 1] != .straight) step = step.turned(turns[k - 1] == .positive);
        const next = step.move(at, l);
        out[n] = .{ .from = at, .to = next };
        n += 1;
        at = next;
    }
    if (turns.len != 0 and turns[turns.len - 1] != .straight) step = step.turned(turns[turns.len - 1] == .positive);
    const last = along(step, at, end);
    if (!std.meta.eql(last, at) or n == 0) {
        out[n] = .{ .from = at, .to = last };
        n += 1;
    }
    return out[0..n];
}

/// DRAFT: The point a run from `at` that takes `step` reaches at the coordinate of `end` on its axis.
fn along(step: Step, at: Point, end: Point) Point {
    return if (step.horizontal()) .{ .v = at.v, .h = end.h } else .{ .v = end.v, .h = at.h };
}

const max_forks = 256;

const Pending = struct { at: Point, fork: Fork, steps: [3]Step, count: u8, next: u8 };

/// DRAFT: The segments of a tree from `start`, each run after a `back` beginning at the fork it returns to, the
/// points its marks name `through`. A path that forks, whose far end lies at `end`, walks alike, and where a turn
/// follows its last run, a last run after that turn goes along its axis to the coordinate of `end` on that axis.
/// Null where a `back` finds no fork with a direction left.
pub fn tree(arena: std.mem.Allocator, r: Route, start: Point, end: ?Point) error{OutOfMemory}!?[]Segment {
    const lengths = r.lengths.items();
    const turns = r.turns.items();
    const last = end != null and turns.len == lengths.len and lengths.len != 0;
    const out = try arena.alloc(Segment, lengths.len + @intFromBool(last));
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
    for (0..out.len) |k| {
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
                .straight => {},
            }
        }
        const next = if (k < lengths.len) step.move(at, lengths[k]) else along(step, at, end.?);
        out[k] = .{ .from = at, .to = next, .from_fork = from_fork };
        from_fork = .none;
        at = next;
    }
    var mark: usize = 0;
    for (r.marks.items(), 0..) |m, i| {
        mark += m + @intFromBool(i > 0);
        if (mark < out.len and out[mark].to_fork == .none) out[mark].to_fork = .through;
    }
    return out;
}

test path {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const r: Route = .{ .shape = .path, .start = .{ .right = true }, .turns = .of(&[_]Turn{ .positive, .negative }), .lengths = .of(&[_]u16{ 10, 5 }) };

    const segments = (try path(arena.allocator(), r, .{ .v = 0, .h = 0 }, .{ .v = 5, .h = -3 })).?;

    try std.testing.expectEqual(3, segments.len);
    try std.testing.expectEqual(Point{ .v = 0, .h = 10 }, segments[0].to);
    try std.testing.expectEqual(Point{ .v = 5, .h = 10 }, segments[1].to);
    try std.testing.expectEqual(Point{ .v = 5, .h = -3 }, segments[2].to);
}

test tree {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const r: Route = .{ .shape = .tree, .start = .{ .right = true }, .turns = .of(&[_]Turn{ .down_right, .back }), .lengths = .of(&[_]u16{ 4, 6, 8 }) };

    const segments = (try tree(arena.allocator(), r, .{ .v = 0, .h = 0 }, null)).?;

    try std.testing.expectEqual(3, segments.len);
    try std.testing.expectEqual(Fork.down_right, segments[0].to_fork);
    try std.testing.expectEqual(Point{ .v = 6, .h = 4 }, segments[1].to);
    try std.testing.expectEqual(Fork.down_right, segments[2].from_fork);
    try std.testing.expectEqual(Point{ .v = 0, .h = 12 }, segments[2].to);
    try std.testing.expectEqualSlices(Point, &.{.{ .v = 0, .h = 4 }}, try junctions(arena.allocator(), segments));

    const marked: Route = .{ .shape = .tree, .start = .{ .right = true }, .marks = .of("\x00"), .turns = .of(&[_]Turn{ .straight, .positive }), .lengths = .of(&[_]u16{ 4, 6, 2 }) };

    const through = (try tree(arena.allocator(), marked, .{ .v = 0, .h = 0 }, null)).?;

    try std.testing.expectEqual(Fork.through, through[0].to_fork);
    try std.testing.expectEqual(Point{ .v = 0, .h = 10 }, through[1].to);
    try std.testing.expectEqual(Point{ .v = 2, .h = 10 }, through[2].to);
    try std.testing.expectEqual(0, (try junctions(arena.allocator(), through)).len);

    const forked: Route = .{ .shape = .path, .start = .{ .right = true }, .turns = .of(&[_]Turn{ .negative, .up_right, .positive, .back }), .lengths = .of(&[_]u16{ 26, 9, 95, 177 }) };

    const walked = (try tree(arena.allocator(), forked, .{ .v = 9, .h = 0 }, .{ .v = 0, .h = 75 })).?;

    try std.testing.expectEqual(5, walked.len);
    try std.testing.expectEqual(Point{ .v = -95, .h = 203 }, walked[3].to);
    try std.testing.expectEqual(Point{ .v = 0, .h = 26 }, walked[4].from);
    try std.testing.expectEqual(Point{ .v = 0, .h = 75 }, walked[4].to);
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
        m.* = .{ .dco_ref = p };
        h.* = .{ .class = .terminal_holder, .kind = .terminal_holder, .oid = @intCast(20 + k), .owner = null, .as = .{ .terminal_holder = m }, .rest = .empty };
        terminal(h);
        e.* = h;
    }
    var wire_members: model.Wire = .{ .terminals = .of(&wired), .compressed_wire_table = .{ .shape = .path, .start = .{ .right = true }, .turns = .of(&[_]Turn{.positive}), .lengths = .of(&[_]u16{30}) } };
    const signal: Object = .{ .class = .signal, .kind = .wire, .oid = 1, .owner = null, .as = .{ .wire = &wire_members }, .rest = .empty };

    try wire(arena.allocator(), &signal);

    try std.testing.expectEqual(Point{ .v = 15, .h = 25 }, holder_members[0].attach);
    try std.testing.expectEqual(2, wire_members.segments.len);
    try std.testing.expectEqual(Point{ .v = 45, .h = 55 }, wire_members.segments.items()[1].to);
    try std.testing.expectEqual(2, wire_members.ends.len);
    try std.testing.expectEqual(geometry.Headings{ .down = true }, wire_members.ends.items()[1].heading);
}
