//! DRAFT: Indexes, from the references between diagram objects, the object that owns each terminal and the
//! terminal holder or panel terminal that refers back to its owner, and finds where each attaches.

const api = @import("../api.zig");
const cat = @import("../catalog/classes.zig");
const doc_file = @import("../doc.zig");
const graph = @import("graph.zig");
const route = @import("wire/route.zig");
const std = @import("std");
const ObjectGraph = graph.ObjectGraph;
const Rect = graph.Rect;
const Point = route.Point;
const gpa = doc_file.gpa;
const none = api.none;

const ambiguous = none - 1;
const shift_register_offset = 4;
const strip_width = 8;
const strip_target_offset = 8;

pub const DcoChild = struct { center: Point, wide_row: bool, rect: Rect };

pub const Index = struct {
    graph: *const ObjectGraph,
    terminal_of: []u32,
    dco_of: []u32,

    pub fn deinit(x: *Index) void {
        gpa.free(x.terminal_of);
        gpa.free(x.dco_of);
    }

    fn isEndpointClass(code: cat.DiagramClass) bool {
        return code == .terminal_holder or code == .panel_terminal;
    }

    pub fn endpointTerminal(x: *const Index, e: u32) u32 {
        if (e == none or !isEndpointClass(x.graph.class(e))) return none;
        const t = x.terminal_of[e];
        return if (t == ambiguous) none else t;
    }

    pub fn terminalDco(x: *const Index, t: u32) u32 {
        const d = x.dco_of[t];
        return if (d == ambiguous) none else d;
    }

    pub fn endpointConstant(x: *const Index, e: u32) u32 {
        const c = x.graph;
        if (e == none or c.class(e) != .terminal_holder) return none;
        var it = c.children(e);
        while (it.next()) |k| if (c.class(k) == .constant) return k;
        return none;
    }

    pub fn constantBounds(x: *const Index, e: u32) ?Rect {
        const c = x.graph;
        if (c.pre86_without_terms) return null;
        const k = x.endpointConstant(e);
        if (k == none) return null;
        var it = c.children(k);
        while (it.next()) |ch| if (c.bounds(ch) != null) return c.body(ch);
        return null;
    }

    pub fn constantElementBounds(x: *const Index, e: u32) ?Rect {
        const c = x.graph;
        if (c.pre86_without_terms) return null;
        const k = x.endpointConstant(e);
        if (k == none) return null;
        var it = c.children(k);
        while (it.next()) |ch| {
            if (c.bounds(ch) == null) continue;
            if (c.class(ch) != .array) return null;
            var element: ?Rect = null;
            var kids = c.children(ch);
            while (kids.next()) |kid| {
                const kb = c.bounds(kid) orelse continue;
                if (c.class(kid) == .chrome or c.class(kid) == .text_label) continue;
                if (element == null or kb.left > element.?.left) element = kb;
            }
            return element;
        }
        return null;
    }

    pub fn terminalBounds(x: *const Index, e: u32) ?Rect {
        const c = x.graph;
        if (c.pre86_without_terms) return null;
        const t = x.endpointTerminal(e);
        if (t == none) return null;
        const rel = c.facts[t].term_bounds orelse return null;
        const frame = c.boundedOwnerBounds(c.parent(t)) orelse return null;
        return rel.shift(frame.top, frame.left);
    }

    pub fn dcoChild(x: *const Index, e: u32) ?DcoChild {
        const c = x.graph;
        if (c.pre86_without_terms) return null;
        if (e == none or c.class(e) != .terminal_holder or c.bounds(e) != null) return null;
        var part: u32 = none;
        var it = c.children(e);
        while (it.next()) |k| {
            if (c.facts[k].term_bounds == null) continue;
            if (part != none) return null;
            part = k;
        }
        if (part == none) return null;
        const rel = c.facts[part].term_bounds.?;
        const frame = c.boundedOwnerBounds(e) orelse return null;
        const l = frame.left +% rel.left;
        const t = frame.top +% rel.top;
        const w = rel.right -% rel.left;
        const h = rel.bottom -% rel.top;
        return .{ .center = .{ .x = l +% @divTrunc(w, 2), .y = t +% @divTrunc(h, 2) }, .wide_row = c.class(part) == .by_name_terminal and w > h, .rect = rel.shift(frame.top, frame.left) };
    }

    pub fn attachRect(x: *const Index, e: u32) ?Rect {
        return x.terminalBounds(e) orelse x.constantBounds(e);
    }

    pub fn pointFrom(x: *const Index, attach_rect: ?Rect, e: u32) ?Point {
        const c = x.graph;
        var rect = attach_rect;
        if (rect == null) {
            if (c.pre86_without_terms) return null;
            if (e == none or c.class(e) != .panel_terminal) return null;
            rect = c.bounds(e) orelse return null;
        }
        const r = rect.?;
        var px = r.left +% @divTrunc(r.right -% r.left, 2);
        if (attach_rect != null) {
            const t = x.endpointTerminal(e);
            if (t != none) {
                if (c.class(t) == .right_shift_register) px -%= shift_register_offset else if (c.class(t) == .left_shift_register) px +%= shift_register_offset;
            }
        }
        return .{ .x = px, .y = r.top +% @divTrunc(r.bottom -% r.top, 2) };
    }

    pub fn stripTarget(x: *const Index, e: u32, attach_rect: ?Rect, point: ?Point) ?Point {
        const r = attach_rect orelse return null;
        const p = point orelse return null;
        if (r.right -% r.left != strip_width) return null;
        const t = x.endpointTerminal(e);
        if (t == none) return null;
        const code = x.graph.class(t);
        if (code != .by_name_terminal and code != .bundle_terminal) return null;
        return .{ .x = p.x -% strip_target_offset, .y = p.y };
    }

    pub fn anchor(x: *const Index, e: u32) ?Rect {
        if (x.constantBounds(e)) |b| return b;
        return x.graph.boundedOwnerBounds(e);
    }

    pub fn exactAttach(x: *const Index, e: u32) bool {
        const c = x.graph;
        const t = x.endpointTerminal(e);
        if (t == none) return x.constantBounds(e) == null;
        const p = c.parent(t);
        if (p == none) return false;
        const frame = c.boundedOwner(p);
        return frame != none and c.objects[frame].role == .structure;
    }
};

fn claim(index: []u32, key: u32, owner: u32) void {
    const prev = index[key];
    if (prev == ambiguous) return;
    if (prev == none) {
        index[key] = owner;
    } else if (prev != owner) {
        index[key] = ambiguous;
    }
}

pub fn build(c: *const ObjectGraph) error{OutOfMemory}!Index {
    const n = c.objects.len;
    const terminal_of = try gpa.alloc(u32, n);
    errdefer gpa.free(terminal_of);
    const dco_of = try gpa.alloc(u32, n);
    @memset(terminal_of, none);
    @memset(dco_of, none);
    for (c.objects, 0..) |_, ri| {
        const t: u32 = @intCast(ri);
        if (!c.isDiagram(t) or c.facts[t].term_bounds == null) continue;
        var it = c.refsOf(t, .childRef);
        while (it.next()) |oid| {
            const target = c.findNear(t, oid);
            if (target == none) continue;
            claim(terminal_of, target, t);
            if (!Index.isEndpointClass(c.class(target))) continue;
            if (!c.hasRef(target, .dcoRef, c.objects[t].oid)) continue;
            claim(dco_of, t, target);
        }
    }
    return .{ .graph = c, .terminal_of = terminal_of, .dco_of = dco_of };
}
