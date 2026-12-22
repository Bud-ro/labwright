//! DRAFT: Builds `draw`: what a viewer paints for each diagram and panel, part by part in the order to paint
//! it, with whether each part is hidden or disabled and where it lies. It joins the wires into nets and
//! places their segments before writing their rows.

const api = @import("../api.zig");
const attach = @import("attach.zig");
const cat = @import("../catalog/classes.zig");
const constants = @import("constants.zig");
const doc_file = @import("../doc.zig");
const graph = @import("graph.zig");
const lw = @import("../labwright_rsrc.zig");
const nets = @import("wire/nets.zig");
const place = @import("wire/place.zig");
const schema = @import("../schema.zig");
const std = @import("std");
const structures = @import("structures.zig");
const wires = @import("wire/wires.zig");
const ObjectGraph = graph.ObjectGraph;
const Rect = graph.Rect;
const Role = lw.catalog.Class.Role;
const Flags = lw.objects.Draw.Flags;
const Part = lw.objects.Draw.Part;
const DrawRect = schema.Rect(i32);
const gpa = doc_file.gpa;
const none = api.none;

const max_extent = 8000;
const frame_margin = 8;
const overlap_parts = 5;
const far_away = 1 << 30;
const ancestor_limit = 64;
const cluster_limit = 8;
const terminal_limit = 8;
const shell_width = 40;
const shell_height = 24;
const escape_slack = 32;
const no_error = "No Error";

const State = struct {
    graph: *const ObjectGraph,
    attach: *const attach.Index,
    constants: *const constants.Constants,
    wires: *wires.Wires,
    hidden: []bool,
    disabled: []bool,
    flags: []Flags,
    keep: []bool,
    rect: []?Rect,
};

fn hideSubtree(s: *State, r: u32) void {
    @memset(s.hidden[r..s.graph.objects[r].end], true);
}

fn role(c: *const ObjectGraph, r: u32) Role {
    return c.objects[r].role;
}

fn framesOf(c: *const ObjectGraph, r: u32, list: *std.ArrayList(u32)) error{OutOfMemory}!void {
    list.clearRetainingCapacity();
    var it = c.children(r);
    while (it.next()) |k| if (c.class(k) == .frame) try list.append(gpa, k);
}

fn displayed(c: *const ObjectGraph, r: u32, n: usize) ?usize {
    if (!graph.isFramed(c.class(r))) return null;
    const idx = (c.facts[r].d_idx orelse 0) & 0x7fffffff;
    return if (idx < n) idx else null;
}

pub const Box = struct { count: u32 = 0, l: i64 = far_away, t: i64 = far_away, r: i64 = -far_away, b: i64 = -far_away };

fn visit(c: *const ObjectGraph, root: u32, box: Rect, acc: *Box) void {
    const fl = 2 * (@as(i64, box.left) - frame_margin);
    const fr = 2 * (@as(i64, box.right) + frame_margin);
    const ft = 2 * (@as(i64, box.top) - frame_margin);
    const fb = 2 * (@as(i64, box.bottom) + frame_margin);
    for (root..c.objects[root].end) |ri| {
        const b = c.bounds(@intCast(ri)) orelse continue;
        if (!b.positive()) continue;
        const cx2 = @as(i64, b.left) + b.right;
        const cy2 = @as(i64, b.top) + b.bottom;
        if (cx2 >= fl and cx2 <= fr and cy2 >= ft and cy2 <= fb) {
            acc.count += 1;
            acc.l = @max(-far_away, @min(acc.l, b.left));
            acc.t = @max(-far_away, @min(acc.t, b.top));
            acc.r = @min(far_away, @max(acc.r, b.right));
            acc.b = @min(far_away, @max(acc.b, b.bottom));
        }
    }
}

pub fn overlaps(one: Box, two: Box) bool {
    const ow = @min(one.r, two.r) - @max(one.l, two.l);
    const oh = @min(one.b, two.b) - @max(one.t, two.t);
    if (ow <= 0 or oh <= 0) return false;
    const least = @min((one.r - one.l) * (one.b - one.t), (two.r - two.l) * (two.b - two.t));
    return least > 0 and ow * oh > @divFloor(least, overlap_parts);
}

fn hiddenFrames(s: *State) error{OutOfMemory}!void {
    const c = s.graph;
    var frames: std.ArrayList(u32) = .empty;
    defer frames.deinit(gpa);
    var boxes: std.ArrayList(Box) = .empty;
    defer boxes.deinit(gpa);
    for (c.objects, 0..) |_, ri| {
        const r: u32 = @intCast(ri);
        if (!c.isDiagram(r) or role(c, r) != .structure) continue;
        const box = c.bounds(r) orelse continue;
        if (!box.positive()) continue;
        try framesOf(c, r, &frames);
        if (frames.items.len < 2) continue;
        if (displayed(c, r, frames.items.len)) |v| {
            for (frames.items, 0..) |f, i| if (i != v) hideSubtree(s, f);
            continue;
        }
        boxes.clearRetainingCapacity();
        for (frames.items) |f| {
            var acc: Box = .{};
            visit(c, f, box, &acc);
            try boxes.append(gpa, acc);
        }
        var candidates: usize = 0;
        var single: usize = 0;
        for (boxes.items, 0..) |b, i| {
            if (b.count != 0) {
                candidates += 1;
                single = i;
            }
        }
        if (candidates < 2) {
            for (frames.items, 0..) |f, i| {
                if (if (candidates == 0) i > 0 else i != single) hideSubtree(s, f);
            }
            continue;
        }
        var overlapping = false;
        outer: for (boxes.items, 0..) |one, i| {
            if (one.count == 0) continue;
            for (boxes.items[i + 1 ..]) |two| {
                if (two.count == 0) continue;
                if (overlaps(one, two)) {
                    overlapping = true;
                    break :outer;
                }
            }
        }
        if (!overlapping) continue;
        var fullest: usize = 0;
        var first = true;
        for (boxes.items, 0..) |b, i| {
            if (b.count == 0) continue;
            if (first or b.count > boxes.items[fullest].count) fullest = i;
            first = false;
        }
        for (frames.items, 0..) |f, i| if (i != fullest) hideSubtree(s, f);
    }
    for (c.objects, 0..) |obj, ri| {
        const code = c.class(@intCast(ri));
        if (code == .xnode and c.isDiagram(@intCast(ri))) @memset(s.hidden[ri + 1 .. obj.end], true);
        if (code != .pane or !c.isDiagram(@intCast(ri))) continue;
        const box = c.bounds(@intCast(ri)) orelse continue;
        var it = c.children(@intCast(ri));
        while (it.next()) |k| {
            const b = c.bounds(k) orelse continue;
            if (b.left < box.left or b.top < box.top or b.right > box.right or b.bottom > box.bottom) hideSubtree(s, k);
        }
    }
}

fn reanchor(s: *const State, e: u32) ?Rect {
    const c = s.graph;
    var cur = e;
    var depth: u32 = 0;
    while (cur != none and depth < ancestor_limit) : (depth += 1) {
        if (!s.hidden[cur]) {
            if (c.bounds(cur)) |b| if (b.positive()) return if (c.parent(cur) == none) null else b;
        }
        cur = c.parent(cur);
    }
    return null;
}

fn patchAnchors(s: *const State, w: *wires.Wires) void {
    for (w.wires.items, w.paths.items) |wire, *path| {
        for (wire.ends.of(w.ends.items), 0..) |*e, i| {
            const object = e.object.index() orelse continue;
            const anchor = s.attach.anchor(object);
            if (anchor != null and anchor.?.positive()) continue;
            const meets = s.attach.attachRect(object);
            const resolved = if (meets != null and meets.?.positive()) meets else reanchor(s, object);
            const r = resolved orelse {
                e.flags.has_anchor = false;
                e.anchor = rectOf(null);
                continue;
            };
            e.flags.has_anchor = true;
            e.anchor = rectOf(r);
            path.patched = true;
            if (i == 0) path.source_patched = true;
        }
    }
}

fn visibleWire(s: *const State, w: lw.diagram.Wire) bool {
    if (s.hidden[w.object.index()]) return false;
    var first: ?Rect = null;
    var count: u32 = 0;
    var distinct = false;
    for (w.ends.of(s.wires.ends.items)) |e| {
        var box: ?Rect = null;
        if (e.object.index()) |object| {
            const anchor = s.attach.anchor(object);
            if (anchor != null and anchor.?.positive()) {
                box = anchor;
            } else {
                const a = s.attach.attachRect(object);
                box = if (a != null and a.?.positive()) a else reanchor(s, object);
            }
        }
        const b = box orelse continue;
        if (first) |f| {
            if (!f.eql(b)) distinct = true;
        } else first = b;
        count += 1;
    }
    return count >= 2 and distinct;
}

fn isTextLabelClass(code: cat.DiagramClass) bool {
    return code == .text_label or code == .case_selector_label;
}

fn scaffolding(c: *const ObjectGraph, r: u32) bool {
    const code = c.class(r);
    if (code == .chrome or code == .pane or code == .polymorphic_selector) return true;
    if (code == .connector_terminal and c.bounds(r) == null) return true;
    if (code == .io_name and c.parent(r) != none and c.class(c.parent(r)) == .refnum) return true;
    if (code == .numeric_display or code == .control_part or code == .terminal_cluster or code == .item_list) {
        var p = c.parent(r);
        var depth: u32 = 0;
        while (p != none and depth < ancestor_limit) : (depth += 1) {
            if (graph.isControlTerminal(c.class(p))) return true;
            p = c.parent(p);
        }
    }
    var p = c.parent(r);
    var depth: u32 = 0;
    while (p != none and depth < cluster_limit) : (depth += 1) {
        if (c.class(p) == .cluster) {
            if (c.bounds(p)) |b| if (b.width() <= shell_width and b.height() <= shell_height) return true;
        }
        p = c.parent(p);
    }
    return false;
}

fn underConstant(c: *const ObjectGraph, r: u32) bool {
    var p = c.parent(r);
    var depth: u32 = 0;
    while (p != none and depth < ancestor_limit) : (depth += 1) {
        if (c.class(p) == .constant) return true;
        p = c.parent(p);
    }
    return false;
}

fn escapesConstant(c: *const ObjectGraph, r: u32) bool {
    var chain: [ancestor_limit]u32 = undefined;
    var n: usize = 0;
    var p = c.parent(r);
    var under = false;
    while (p != none and n < ancestor_limit) {
        if (c.class(p) == .constant) {
            under = true;
            break;
        }
        chain[n] = p;
        n += 1;
        p = c.parent(p);
    }
    if (!under) return false;
    var anchor: u32 = none;
    var k = n;
    while (k > 0) {
        k -= 1;
        if (c.bounds(chain[k])) |b| if (b.positive()) {
            anchor = chain[k];
            break;
        };
    }
    if (anchor == none) return false;
    const box = c.bounds(anchor).?;
    for (chain[0..n]) |a| {
        const b = c.bounds(a) orelse continue;
        if (!b.positive() or a == anchor) continue;
        if (disjoint(b, box)) return true;
    }
    if (isTextLabelClass(c.class(r))) return false;
    const b = c.bounds(r) orelse return false;
    return b.positive() and disjoint(b, box);
}

fn disjoint(a: Rect, b: Rect) bool {
    return a.right <= b.left or a.left >= b.right or a.bottom <= b.top or a.top >= b.bottom;
}

fn escapesStructure(c: *const ObjectGraph, r: u32) bool {
    if (isTextLabelClass(c.class(r)) or role(c, r) == .wire) return false;
    const b = c.bounds(r) orelse return false;
    if (!b.positive()) return false;
    var p = c.parent(r);
    var depth: u32 = 0;
    while (p != none and depth < ancestor_limit) : (depth += 1) {
        if (c.class(p) == .wire) return false;
        if (role(c, p) == .structure) {
            if (c.bounds(p)) |box| if (box.positive()) {
                return b.right <= box.left - escape_slack or b.left >= box.right + escape_slack or b.bottom <= box.top - escape_slack or b.top >= box.bottom + escape_slack;
            };
        }
        p = c.parent(p);
    }
    return false;
}

fn drawable(s: *const State, r: u32) bool {
    const c = s.graph;
    const b = c.bounds(r) orelse return false;
    if (b.bottom < b.top or b.right < b.left) return false;
    if (role(c, r) != .wire and !b.positive()) return false;
    if (b.width() >= max_extent or b.height() >= max_extent) return false;
    if (s.hidden[r] or c.class(r) == .wire) return false;
    if (c.class(r) == .attachment_arrow) return false;
    if (escapesConstant(c, r) or escapesStructure(c, r)) return false;
    if (isTextLabelClass(c.class(r)) and b.left == 0 and b.bottom == 0) return false;
    return !scaffolding(c, r);
}

fn labelIs(c: *const ObjectGraph, r: u32, text: []const u8, fold: bool) bool {
    const l = c.trimmedLabel(r);
    return if (fold) std.ascii.eqlIgnoreCase(l, text) else std.mem.eql(u8, l, text);
}

fn marks(s: *State) error{OutOfMemory}!void {
    const c = s.graph;
    var frames: std.ArrayList(u32) = .empty;
    defer frames.deinit(gpa);
    for (0..c.objects.len) |ri| {
        const r: u32 = @intCast(ri);
        if (!c.isDiagram(r)) continue;
        const code = c.class(r);
        if (code == .case_structure) {
            var it = c.children(r);
            while (it.next()) |k| {
                if (c.class(k) == .case_selector_label and labelIs(c, k, no_error, false)) {
                    s.flags[r].error_case = true;
                    break;
                }
            }
        }
        if (code != .disable_structure) continue;
        if (!structures.showsDisabled(c, r)) continue;
        try framesOf(c, r, &frames);
        const shown = displayed(c, r, frames.items.len) orelse continue;
        const f = frames.items[shown];
        @memset(s.disabled[f + 1 .. c.objects[f].end], true);
    }
}

fn borderClass(code: cat.DiagramClass) bool {
    return switch (code) {
        .loop_tunnel, .case_tunnel, .sequence_tunnel, .sequence_frame_tunnel, .disable_tunnel, .left_shift_register, .right_shift_register, .case_selector_terminal => true,
        else => false,
    };
}

fn borders(s: *State, visible: []const bool) error{OutOfMemory}!void {
    const c = s.graph;
    var dims: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    defer dims.deinit(gpa);
    var seen: std.AutoHashMapUnmanaged(u64, void) = .empty;
    defer seen.deinit(gpa);
    for (s.wires.wires.items, visible) |w, vis| {
        if (!vis) continue;
        const sk = c.facts[w.object.index()].signal_kind orelse continue;
        const d = wires.arrayDims(sk) orelse continue;
        for (w.ends.of(s.wires.ends.items)) |e| {
            const object = e.object.index() orelse continue;
            if (s.attach.attachRect(object) == null) continue;
            const t = s.attach.endpointTerminal(object);
            if (t == none) continue;
            const key = @as(u64, t) << 32 | d;
            if ((try seen.getOrPut(gpa, key)).found_existing) continue;
            const entry = try dims.getOrPut(gpa, t);
            if (!entry.found_existing) entry.value_ptr.* = 0;
            entry.value_ptr.* += 1;
        }
    }
    for (s.wires.wires.items, visible) |w, vis| {
        if (!vis) continue;
        for (w.ends.of(s.wires.ends.items)) |e| {
            const object = e.object.index() orelse continue;
            if (s.attach.attachRect(object) == null) continue;
            const t = s.attach.endpointTerminal(object);
            if (t == none or !borderClass(c.class(t))) continue;
            const flags = c.objects[t].flags;
            s.flags[t].wire_terminal = true;
            if (flags.tunnel_hollow or (dims.get(t) orelse 0) > 1) s.flags[t].hollow = true;
            if (flags.bit20 and flags.bit21) s.flags[t].center_dot = true;
            s.keep[t] = true;
            if (s.rect[t] == null) s.rect[t] = s.attach.attachRect(object);
        }
    }
}

fn glyphs(s: *State, owner: []u32) error{OutOfMemory}!void {
    const c = s.graph;
    var taken: std.AutoHashMapUnmanaged(Rect, void) = .empty;
    defer taken.deinit(gpa);
    for (s.flags, 0..) |f, r| if (f.wire_terminal) {
        if (s.rect[r]) |b| try taken.put(gpa, b, {});
    };
    for (c.facts, 0..) |f, ri| {
        const r: u32 = @intCast(ri);
        const box = f.term_bounds orelse continue;
        if (f.term_bmp == null or !box.positive() or !c.isDiagram(r)) continue;
        const d = s.attach.terminalDco(r);
        if (d != none and c.objects[d].flags.glyph_hidden) continue;
        var p = c.parent(r);
        var depth: u32 = 0;
        while (p != none and role(c, p) != .structure and depth < terminal_limit) : (depth += 1) p = c.parent(p);
        if (p == none or role(c, p) != .structure or !s.keep[p]) continue;
        const frame = c.bounds(p) orelse continue;
        const at = box.shift(frame.top, frame.left);
        if (taken.contains(at)) continue;
        owner[r] = p;
    }
}

fn shellWraps(c: *const ObjectGraph, shell: u32, out: *std.ArrayList(lw.objects.Draw), disabled: bool) error{OutOfMemory}!void {
    var list: std.ArrayList(Rect) = .empty;
    defer list.deinit(gpa);
    try place.wrapRects(c, shell, &list);
    for (list.items) |wrap| try out.append(gpa, drawOf(shell, .{ .disabled = disabled, .shell_wrap = true }, wrap));
}

fn underControl(c: *const ObjectGraph, r: u32) bool {
    var p = c.parent(r);
    while (p != none) : (p = c.parent(p)) {
        if (role(c, p) == .control) return true;
    }
    return false;
}

fn panelDrawable(c: *const ObjectGraph, r: u32) bool {
    const b = c.bounds(r) orelse return false;
    if (b.width() <= 0 or b.width() >= max_extent or b.height() <= 0 or b.height() >= max_extent) return false;
    if (role(c, r) == .root) return false;
    const code = c.class(r);
    if (code == .text_label and (c.objects[r].flags.label_hidden or (b.left == 0 and b.bottom == 0))) return false;
    if (code == .chrome) return false;
    if (code == .numeric_display or code == .control_part or code == .terminal_cluster or code == .item_list) return !underControl(c, r);
    return true;
}

fn byDepth(c: *const ObjectGraph, keep: []const bool, out: *std.ArrayList(u32)) error{OutOfMemory}!void {
    var max_depth: u32 = 0;
    var total: usize = 0;
    for (keep, 0..) |k, r| if (k) {
        max_depth = @max(max_depth, c.objects[r].depth);
        total += 1;
    };
    const counts = try gpa.alloc(u32, max_depth + 2);
    defer gpa.free(counts);
    @memset(counts, 0);
    for (keep, 0..) |k, r| if (k) {
        counts[c.objects[r].depth + 1] += 1;
    };
    for (1..counts.len) |d| counts[d] += counts[d - 1];
    const base = out.items.len;
    try out.resize(gpa, base + total);
    for (keep, 0..) |k, r| if (k) {
        const d = c.objects[r].depth;
        out.items[base + counts[d]] = @intCast(r);
        counts[d] += 1;
    };
}

fn rectOf(r: ?Rect) DrawRect {
    const x = r orelse return .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
    return .{ .left = x.left, .top = x.top, .right = x.right, .bottom = x.bottom };
}

fn drawOf(object: u32, flags: Flags, rect: ?Rect) lw.objects.Draw {
    return .{ .object = .of(object), .flags = flags, .part = .whole, .rect = rectOf(rect), .wire = .none, .glyph = .none, .target = .none, .target_rect = rectOf(null) };
}

pub fn build(c: *const ObjectGraph, x: *const attach.Index, k: *const constants.Constants, w: *wires.Wires, terminals: []const lw.diagram.Terminal) error{OutOfMemory}![]lw.objects.Draw {
    const n = c.objects.len;
    const buf = try gpa.alloc(bool, 4 * n);
    defer gpa.free(buf);
    @memset(buf, false);
    const flags = try gpa.alloc(Flags, n);
    defer gpa.free(flags);
    @memset(flags, .{});
    const rects = try gpa.alloc(?Rect, n);
    defer gpa.free(rects);
    @memset(rects, null);
    var s: State = .{ .graph = c, .attach = x, .constants = k, .wires = w, .hidden = buf[0..n], .disabled = buf[n .. 2 * n], .keep = buf[2 * n .. 3 * n], .flags = flags, .rect = rects };
    try hiddenFrames(&s);
    try marks(&s);
    const visible = try gpa.alloc(bool, w.wires.items.len);
    defer gpa.free(visible);
    for (w.wires.items, visible) |wire, *v| {
        v.* = visibleWire(&s, wire);
        if (v.*) s.keep[wire.object.index()] = true;
    }
    patchAnchors(&s, w);
    try nets.join(c, x, w, visible, terminals);
    try borders(&s, visible);
    const panel = buf[3 * n .. 4 * n];
    for (0..n) |ri| {
        const r: u32 = @intCast(ri);
        if (!c.isDiagram(r)) {
            panel[r] = panelDrawable(c, r);
            continue;
        }
        if (!s.keep[r] and drawable(&s, r)) {
            s.keep[r] = true;
            if (underConstant(c, r) and s.rect[r] == null) s.rect[r] = c.body(r);
        }
        if (s.disabled[r]) s.flags[r].disabled = true;
    }
    const owner = try gpa.alloc(u32, n);
    defer gpa.free(owner);
    @memset(owner, none);
    try glyphs(&s, owner);
    try place.finish(c, x, w, s.keep);
    var order: std.ArrayList(u32) = .empty;
    defer order.deinit(gpa);
    try byDepth(c, s.keep, &order);
    var out: std.ArrayList(lw.objects.Draw) = .empty;
    errdefer out.deinit(gpa);
    try paintOrder(&s, visible, order.items, owner, &out);
    try annotate(&s, visible, out.items);
    order.clearRetainingCapacity();
    try byDepth(c, panel, &order);
    for (order.items) |r| try out.append(gpa, drawOf(r, .{ .label = c.class(r) == .text_label }, c.bounds(r)));
    return out.toOwnedSlice(gpa);
}

const Phase = enum(u8) { decoration, wire, structure, selector, wire_terminal, wire_object, solid, label };

fn phaseOf(s: *const State, visible: []const bool, r: u32) Phase {
    const c = s.graph;
    if (s.flags[r].wire_terminal) return .wire_terminal;
    const code = c.class(r);
    if (code == .case_selector_label) return if (selectsFrame(c, r)) .selector else .label;
    if (code == .text_label) return .label;
    return switch (role(c, r)) {
        .decoration => .decoration,
        .structure => .structure,
        .wire => if (code == .signal and s.wires.wire_of[r] != none and visible[s.wires.wire_of[r]]) .wire else .wire_object,
        .unknown, .root, .frame, .node, .terminal, .terminal_cluster, .pane, .container, .control, .part => .solid,
    };
}

fn selectsFrame(c: *const ObjectGraph, r: u32) bool {
    const p = c.parent(r);
    return p != none and role(c, p) == .structure;
}

fn chromeRank(code: cat.DiagramClass) u8 {
    return switch (code) {
        .loop_tunnel, .case_tunnel => 0,
        .left_shift_register, .right_shift_register => 1,
        else => 2,
    };
}

const no_rect: Rect = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };

const Ranked = struct { row: u32, key: i64 };

fn byKey(_: void, a: Ranked, b: Ranked) bool {
    return a.key < b.key;
}

fn drawRow(s: *const State, r: u32) lw.objects.Draw {
    return drawOf(r, s.flags[r], s.rect[r] orelse s.graph.bounds(r));
}

fn paintOrder(s: *const State, visible: []const bool, depth_order: []const u32, owner: []const u32, out: *std.ArrayList(lw.objects.Draw)) error{OutOfMemory}!void {
    const c = s.graph;
    var glyphs_of: std.AutoHashMapUnmanaged(u32, std.ArrayList(u32)) = .empty;
    defer {
        var it = glyphs_of.valueIterator();
        while (it.next()) |l| l.deinit(gpa);
        glyphs_of.deinit(gpa);
    }
    for (owner, 0..) |p, r| if (p != none) {
        const entry = try glyphs_of.getOrPut(gpa, p);
        if (!entry.found_existing) entry.value_ptr.* = .empty;
        try entry.value_ptr.append(gpa, @intCast(r));
    };
    var appearance: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    defer appearance.deinit(gpa);
    for (s.wires.wires.items, visible) |w, v| {
        if (!v) continue;
        for (w.ends.of(s.wires.ends.items)) |e| {
            const object = e.object.index() orelse continue;
            const t = s.attach.endpointTerminal(object);
            if (t == none or !s.flags[t].wire_terminal) continue;
            const entry = try appearance.getOrPut(gpa, t);
            if (!entry.found_existing) entry.value_ptr.* = appearance.count() - 1;
        }
    }
    var ranked: std.ArrayList(Ranked) = .empty;
    defer ranked.deinit(gpa);
    try out.ensureUnusedCapacity(gpa, depth_order.len);
    for (depth_order) |r| if (phaseOf(s, visible, r) == .decoration) out.appendAssumeCapacity(drawRow(s, r));
    for (s.wires.wires.items, visible, 0..) |w, v, i| if (v) {
        var row = drawRow(s, w.object.index());
        row.wire = .of(i);
        try out.append(gpa, row);
    };
    for (depth_order) |r| {
        if (phaseOf(s, visible, r) != .structure) continue;
        try out.append(gpa, drawRow(s, r));
        if (c.class(r) == .array) try shellWraps(c, r, out, s.flags[r].disabled);
        if (glyphs_of.get(r)) |list| for (list.items) |g| {
            const frame = c.bounds(r).?;
            const box = c.facts[g].term_bounds.?;
            var flags = s.flags[g];
            flags.wire_terminal = false;
            flags.glyph = true;
            flags.disabled = flags.disabled or s.flags[r].disabled;
            var row = drawOf(g, flags, box.shift(frame.top, frame.left));
            row.glyph = .of(c.facts[g].term_bmp.?);
            try out.append(gpa, row);
        };
    }
    try ranked.ensureUnusedCapacity(gpa, depth_order.len);
    try rankedPhase(s, visible, depth_order, &appearance, &ranked, .selector, .strip, out);
    for ([_]Phase{ .wire_terminal, .wire_object, .solid }) |phase| try rankedPhase(s, visible, depth_order, &appearance, &ranked, phase, .whole, out);
    ranked.clearRetainingCapacity();
    for (depth_order) |r| {
        if (phaseOf(s, visible, r) == .label and backed(s, r)) ranked.appendAssumeCapacity(.{ .row = r, .key = -Rect.area(s.rect[r] orelse c.bounds(r) orelse no_rect) });
    }
    std.sort.block(Ranked, ranked.items, {}, byKey);
    for (ranked.items) |x| try out.append(gpa, partRow(s, x.row, .backing));
    for (depth_order) |r| if (arrowed(c, r)) try out.append(gpa, partRow(s, r, .arrow));
    for (depth_order) |r| if (captioned(s, r)) try out.append(gpa, partRow(s, r, .text));
}

fn rankedPhase(s: *const State, visible: []const bool, depth_order: []const u32, appearance: *const std.AutoHashMapUnmanaged(u32, u32), ranked: *std.ArrayList(Ranked), phase: Phase, part: Part, out: *std.ArrayList(lw.objects.Draw)) error{OutOfMemory}!void {
    const c = s.graph;
    ranked.clearRetainingCapacity();
    for (depth_order) |r| {
        if (phaseOf(s, visible, r) != phase) continue;
        const key: i64 = switch (phase) {
            .wire_terminal => @as(i64, chromeRank(c.class(r))) << 32 | (appearance.get(r) orelse 0),
            .wire_object => 0,
            .decoration, .wire, .structure, .selector, .solid, .label => -Rect.area(s.rect[r] orelse c.bounds(r) orelse no_rect),
        };
        ranked.appendAssumeCapacity(.{ .row = r, .key = key });
    }
    std.sort.block(Ranked, ranked.items, {}, byKey);
    for (ranked.items) |x| try out.append(gpa, partRow(s, x.row, part));
}

fn partRow(s: *const State, r: u32, part: Part) lw.objects.Draw {
    var row = drawRow(s, r);
    row.part = part;
    return row;
}

fn backed(s: *const State, r: u32) bool {
    const c = s.graph;
    const o = c.objects[r];
    if (o.flags.label_hidden or o.colors.background == .none) return false;
    const holder = o.parent.index() orelse return false;
    return switch (c.class(holder)) {
        .frame => true,
        .array => !o.flags.label_no_backing,
        else => false,
    };
}

fn arrowed(c: *const ObjectGraph, r: u32) bool {
    return c.bounds(r) != null and arrowTarget(c, r) != null;
}

fn annotate(s: *const State, visible: []const bool, out: []lw.objects.Draw) error{OutOfMemory}!void {
    const c = s.graph;
    var square: std.AutoHashMapUnmanaged(DrawRect, lw.Ref(.wire)) = .empty;
    defer square.deinit(gpa);
    for (s.wires.wires.items, visible, 0..) |w, v, wi| {
        if (!v) continue;
        for (w.ends.of(s.wires.ends.items)) |e| {
            const object = e.object.index() orelse continue;
            if (!e.flags.has_anchor) continue;
            if (e.anchor.right -% e.anchor.left <= 0 and e.anchor.bottom -% e.anchor.top <= 0) continue;
            const at = s.attach.attachRect(object) orelse continue;
            try square.put(gpa, rectOf(at), .of(wi));
        }
    }
    for (out) |*row| {
        switch (row.part) {
            .whole => if (row.flags.wire_terminal) {
                row.wire = .from(square.get(row.rect));
            },
            .arrow => if (arrowTarget(c, row.object.index())) |target| {
                row.target = .of(target);
                row.target_rect = rectOf(targetRect(c, target));
            },
            else => {},
        }
    }
}

fn arrowTarget(c: *const ObjectGraph, r: u32) ?u32 {
    const oid = c.firstRef(r, .attachmentRef) orelse return null;
    const glyph = c.findNear(r, oid);
    if (glyph == none) return null;
    const target = c.firstRef(glyph, .attachedObjectRef) orelse return null;
    const found = c.findNear(glyph, target);
    return if (found == none) null else found;
}

fn targetRect(c: *const ObjectGraph, r: u32) ?Rect {
    const own = c.bounds(r) orelse {
        const box = c.facts[r].term_bounds orelse return null;
        const frame = c.boundedOwnerBounds(c.parent(r)) orelse return null;
        return box.shift(frame.top, frame.left);
    };
    if (c.class(r) != .array) return own;
    var frame: ?Rect = null;
    var it = c.children(r);
    while (it.next()) |k| {
        if (c.class(k) != .chrome) continue;
        const b = c.bounds(k) orelse continue;
        if (b.right != own.right or b.bottom != own.bottom) continue;
        if (b.left <= own.left and b.top <= own.top) continue;
        if (frame == null or b.area() > frame.?.area()) frame = b;
    }
    return frame orelse own;
}

fn captioned(s: *const State, r: u32) bool {
    const c = s.graph;
    const o = c.objects[r];
    return switch (c.class(r)) {
        .case_selector_label => true,
        .text_label => !o.flags.label_hidden,
        else => switch (role(c, r)) {
            .structure, .node => false,
            .unknown, .root, .frame, .terminal, .terminal_cluster, .wire, .decoration, .pane, .container, .control, .part => o.label.len != 0 or s.constants.constant_of[r] != none,
        },
    };
}
