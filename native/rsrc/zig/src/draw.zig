const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const attach = @import("attach.zig");
const wires = @import("wires.zig");
const constants = @import("constants.zig");
const types = @import("types.zig");
const cat = @import("heap_catalogue.zig");
const derived = @import("derived.zig");
const Ctx = graph.Ctx;
const Rect = graph.Rect;
const Role = cat.Role;
const class = graph.class;
const gpa = doc_file.gpa;
const none = rows.none;

pub const Flags = struct {
    pub const disabled = 1;
    pub const error_case = 2;
    pub const hollow = 4;
    pub const centre_dot = 8;
    pub const wire_terminal = 16;
    pub const glyph = 32;
    pub const shell_wrap = 64;
    pub const label = 128;
};

const max_extent = 8000;
const frame_margin = 8;
const overlap_share = 0.2;
const ancestor_limit = 64;
const cluster_limit = 8;
const structure_limit = 16;
const terminal_limit = 8;
const shell_width = 40;
const shell_height = 24;
const escape_slack = 32;
const no_error = "No Error";
const disabled_label = "disabled";

const State = struct {
    c: *const Ctx,
    x: *const attach.Index,
    k: *const constants.Out,
    w: *const wires.Out,
    hidden: []bool,
    disabled: []bool,
    flags: []u32,
    keep: []bool,
    rect: []?Rect,
    resolvable: bool,
};

fn hideSubtree(s: *State, r: u32) void {
    @memset(s.hidden[r..s.c.objects[r].end], true);
}

fn role(c: *const Ctx, r: u32) Role {
    return @fromBackingInt(c.objects[r].role);
}

fn framesOf(c: *const Ctx, r: u32, list: *std.ArrayList(u32)) error{OutOfMemory}!void {
    list.clearRetainingCapacity();
    var it = c.children(r);
    while (it.next()) |k| if (c.code(k) == class.frame) try list.append(gpa, k);
}

fn displayed(c: *const Ctx, r: u32, n: usize) ?usize {
    if (!graph.isFramed(c.code(r))) return null;
    const idx = (c.facts[r].d_idx orelse 0) & 0x7fffffff;
    return if (idx < n) idx else null;
}

const Box = struct { count: u32, l: i32, t: i32, r: i32, b: i32 };

fn visit(c: *const Ctx, root: u32, box: Rect, acc: *Box) void {
    for (root..c.objects[root].end) |ri| {
        const b = c.bounds(@intCast(ri)) orelse continue;
        if (!b.positive()) continue;
        const cx = (@as(f64, @floatFromInt(b.left)) + @as(f64, @floatFromInt(b.right))) / 2;
        const cy = (@as(f64, @floatFromInt(b.top)) + @as(f64, @floatFromInt(b.bottom))) / 2;
        const fl: f64 = @floatFromInt(box.left - frame_margin);
        const fr: f64 = @floatFromInt(box.right + frame_margin);
        const ft: f64 = @floatFromInt(box.top - frame_margin);
        const fb: f64 = @floatFromInt(box.bottom + frame_margin);
        if (cx >= fl and cx <= fr and cy >= ft and cy <= fb) {
            acc.count += 1;
            acc.l = @min(acc.l, b.left);
            acc.t = @min(acc.t, b.top);
            acc.r = @max(acc.r, b.right);
            acc.b = @max(acc.b, b.bottom);
        }
    }
}

fn hiddenFrames(s: *State) error{OutOfMemory}!void {
    const c = s.c;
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
            var acc: Box = .{ .count = 0, .l = 1 << 30, .t = 1 << 30, .r = -(1 << 30), .b = -(1 << 30) };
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
                const ow = @as(i64, @min(one.r, two.r)) - @max(one.l, two.l);
                const oh = @as(i64, @min(one.b, two.b)) - @max(one.t, two.t);
                if (ow <= 0 or oh <= 0) continue;
                const a1 = (@as(i64, one.r) - one.l) * (@as(i64, one.b) - one.t);
                const a2 = (@as(i64, two.r) - two.l) * (@as(i64, two.b) - two.t);
                const min_area = @min(a1, a2);
                if (min_area > 0 and @as(f64, @floatFromInt(ow * oh)) / @as(f64, @floatFromInt(min_area)) > overlap_share) {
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
        if (obj.class_code == class.xnode and c.isDiagram(@intCast(ri))) @memset(s.hidden[ri + 1 .. obj.end], true);
    }
}

fn reanchor(s: *const State, e: u32) ?Rect {
    const c = s.c;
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

fn visibleWire(s: *const State, w: rows.Wire) bool {
    const c = s.c;
    if (s.hidden[w.object]) return false;
    var first: ?Rect = null;
    var count: u32 = 0;
    var distinct = false;
    for (s.w.ends.items[w.ends_first..][0..w.ends_count]) |e| {
        var box: ?Rect = null;
        if (e.object != none) {
            const anchor = s.x.anchor(e.object);
            if (anchor != null and anchor.?.positive()) {
                box = anchor;
            } else {
                const a = s.x.attachRect(e.object);
                box = if (a != null and a.?.positive()) a else reanchor(s, e.object);
            }
        }
        const b = box orelse continue;
        if (first) |f| {
            if (!f.eql(b)) distinct = true;
        } else first = b;
        count += 1;
    }
    _ = c;
    return count >= 2 and distinct;
}

fn isTextLabelClass(code: u16) bool {
    return code == class.text_label or code == class.case_selector_label;
}

fn isControlTerminal(code: u16) bool {
    return code == class.numeric or code == class.boolean or code == class.enum_ring or code == class.path or code == class.string;
}

fn scaffolding(c: *const Ctx, r: u32) bool {
    const code = c.code(r);
    if (code == class.chrome or code == class.pane or code == class.polymorphic_selector) return true;
    if (code == class.connector_terminal and c.bounds(r) == null) return true;
    if (code == class.numeric_display or code == class.control_part or code == class.terminal_cluster or code == class.item_list) {
        var p = c.parent(r);
        var depth: u32 = 0;
        while (p != none and depth < ancestor_limit) : (depth += 1) {
            if (isControlTerminal(c.code(p))) return true;
            p = c.parent(p);
        }
    }
    var p = c.parent(r);
    var depth: u32 = 0;
    while (p != none and depth < cluster_limit) : (depth += 1) {
        if (c.code(p) == class.cluster) {
            if (c.bounds(p)) |b| if (b.width() <= shell_width and b.height() <= shell_height) return true;
        }
        p = c.parent(p);
    }
    return false;
}

fn drawsControl(code: u16) bool {
    return switch (code) {
        class.numeric, class.boolean, class.enum_ring, class.path, class.string, class.refnum, class.object_refnum, class.variant, class.color_box => true,
        else => false,
    };
}

const TypeKind = enum { unknown, integer, other };

fn codeKind(code: u8) ?TypeKind {
    return switch (@as(types.Code, @fromBackingInt(code))) {
        .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64 => .integer,
        .sgl, .dbl, .ext, .complex_sgl, .complex_dbl, .complex_ext, .enum_u8, .enum_u16, .enum_u32, .boolean, .string, .c_string, .pascal_string, .sub_string, .path, .cluster, .array, .sub_array, .array_data_pointer, .refnum => .other,
        else => null,
    };
}

fn evidenceKind(e: u8) TypeKind {
    const ev = graph.Evidence;
    if (e & (ev.foreign | ev.path | ev.items) != 0) return .other;
    if (e & ev.numeric != 0) return if (e & ev.integer != 0) .integer else .other;
    return .unknown;
}

fn ownKind(s: *const State, r: u32) TypeKind {
    const c = s.c;
    if (c.facts[r].has_type_desc and c.objects[r].type != none) {
        if (codeKind(c.doc.get(.type)[c.objects[r].type].code)) |k| return k;
    }
    return evidenceKind(c.facts[r].evidence);
}

fn typeKind(s: *const State, r: u32) TypeKind {
    const c = s.c;
    if (s.resolvable and !c.facts[r].has_type_desc and c.isDiagram(r)) {
        if (c.firstRef(r, graph.ref_kind.dco)) |oid| {
            const d = c.find(oid);
            if (d != none) {
                const k = ownKind(s, d);
                if (k != .unknown) return k;
            }
        }
    }
    return ownKind(s, r);
}

fn integerType(s: *const State, r: u32) bool {
    return typeKind(s, r) == .integer;
}

fn inlinedSubViControl(s: *const State, r: u32) bool {
    const c = s.c;
    if (!drawsControl(c.code(r))) return false;
    var p = c.parent(r);
    var under = false;
    while (p != none) : (p = c.parent(p)) {
        const code = c.code(p);
        if (code == class.constant or code == class.terminal_holder) {
            if (code == class.constant and integerType(s, r)) {
                const row = s.k.constant_of[p];
                if (row != none) {
                    const kind: constants.Kind = @fromBackingInt(s.k.rows[row].kind);
                    if (kind != .undecoded and kind != .array) return false;
                }
            }
            under = true;
            break;
        }
    }
    if (!under) return false;
    var it = c.children(r);
    while (it.next()) |k| {
        if (c.code(k) != class.text_label or c.objects[k].flags & graph.flag.label_hidden != 0) continue;
        if (c.trimmedLabel(k).len != 0 or c.objects[k].short_text != 0) return true;
    }
    return false;
}

fn escapesConstant(c: *const Ctx, r: u32) bool {
    var chain: [ancestor_limit]u32 = undefined;
    var n: usize = 0;
    var p = c.parent(r);
    var under = false;
    while (p != none and n < ancestor_limit) {
        if (c.code(p) == class.constant) {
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
    const Out = struct {
        fn outside(b: Rect, x: Rect) bool {
            return b.right <= x.left or b.left >= x.right or b.bottom <= x.top or b.top >= x.bottom;
        }
    };
    for (chain[0..n]) |a| {
        const b = c.bounds(a) orelse continue;
        if (!b.positive() or a == anchor) continue;
        if (Out.outside(b, box)) return true;
    }
    if (isTextLabelClass(c.code(r))) return false;
    const b = c.bounds(r) orelse return false;
    return b.positive() and Out.outside(b, box);
}

fn escapesStructure(c: *const Ctx, r: u32) bool {
    if (isTextLabelClass(c.code(r)) or role(c, r) == .wire) return false;
    const b = c.bounds(r) orelse return false;
    if (!b.positive()) return false;
    var p = c.parent(r);
    var depth: u32 = 0;
    while (p != none and depth < ancestor_limit) : (depth += 1) {
        if (c.code(p) == class.wire) return false;
        if (role(c, p) == .structure) {
            if (c.bounds(p)) |box| if (box.positive()) {
                return b.right <= box.left - escape_slack or b.left >= box.right + escape_slack or b.bottom <= box.top - escape_slack or b.top >= box.bottom + escape_slack;
            };
        }
        p = c.parent(p);
    }
    return false;
}

fn nestedInStructure(c: *const Ctx, r: u32) bool {
    var p = c.parent(r);
    var depth: u32 = 0;
    while (p != none and depth < structure_limit) : (depth += 1) {
        if (role(c, p) == .structure and c.parent(p) != none) return true;
        p = c.parent(p);
    }
    return false;
}

fn drawable(s: *const State, r: u32) bool {
    const c = s.c;
    const b = c.bounds(r) orelse return false;
    if (b.bottom < b.top or b.right < b.left) return false;
    if (role(c, r) != .wire and !b.positive()) return false;
    if (b.width() >= max_extent or b.height() >= max_extent) return false;
    if (s.hidden[r]) return false;
    if (c.code(r) == class.attachment_arrow and (b.left < 0 or b.top < 0 or nestedInStructure(c, r))) return false;
    if (escapesConstant(c, r) or escapesStructure(c, r)) return false;
    if (isTextLabelClass(c.code(r)) and b.left == 0 and b.bottom == 0) return false;
    if (inlinedSubViControl(s, r)) return false;
    return !scaffolding(c, r);
}

fn labelIs(c: *const Ctx, r: u32, text: []const u8, fold: bool) bool {
    const l = c.trimmedLabel(r);
    return if (fold) std.ascii.eqlIgnoreCase(l, text) else std.mem.eql(u8, l, text);
}

fn marks(s: *State) error{OutOfMemory}!void {
    const c = s.c;
    var frames: std.ArrayList(u32) = .empty;
    defer frames.deinit(gpa);
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (!c.isDiagram(r)) continue;
        if (obj.class_code == class.case_structure) {
            var it = c.children(r);
            while (it.next()) |k| {
                if (c.code(k) == class.case_selector_label and labelIs(c, k, no_error, false)) {
                    s.flags[r] |= Flags.error_case;
                    break;
                }
            }
        }
        if (obj.class_code != class.disable_structure) continue;
        var it = c.children(r);
        var selector: u32 = none;
        while (it.next()) |k| if (c.code(k) == class.case_selector_label) {
            selector = k;
            break;
        };
        if (selector == none or !labelIs(c, selector, disabled_label, true)) continue;
        try framesOf(c, r, &frames);
        const shown = displayed(c, r, frames.items.len) orelse continue;
        const f = frames.items[shown];
        @memset(s.disabled[f + 1 .. c.objects[f].end], true);
    }
}

fn borderClass(code: u16) bool {
    return switch (code) {
        class.loop_tunnel, class.case_tunnel, class.sequence_tunnel, class.sequence_frame_tunnel, class.disable_tunnel, class.left_shift_register, class.right_shift_register, class.case_selector => true,
        else => false,
    };
}

fn borders(s: *State, visible: []const bool) error{OutOfMemory}!void {
    const c = s.c;
    var dims: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    defer dims.deinit(gpa);
    var seen: std.AutoHashMapUnmanaged(u64, void) = .empty;
    defer seen.deinit(gpa);
    for (s.w.wires.items, visible) |w, vis| {
        if (!vis) continue;
        const sk = c.facts[w.object].signal_kind orelse continue;
        const d = wires.arrayDims(sk) orelse continue;
        for (s.w.ends.items[w.ends_first..][0..w.ends_count]) |e| {
            if (e.object == none or s.x.attachRect(e.object) == null) continue;
            const t = s.x.endpointTerminal(e.object);
            if (t == none) continue;
            const key = @as(u64, t) << 32 | d;
            if ((try seen.getOrPut(gpa, key)).found_existing) continue;
            const entry = try dims.getOrPut(gpa, t);
            if (!entry.found_existing) entry.value_ptr.* = 0;
            entry.value_ptr.* += 1;
        }
    }
    for (s.w.wires.items, visible) |w, vis| {
        if (!vis) continue;
        for (s.w.ends.items[w.ends_first..][0..w.ends_count]) |e| {
            if (e.object == none or s.x.attachRect(e.object) == null) continue;
            const t = s.x.endpointTerminal(e.object);
            if (t == none or !borderClass(c.code(t))) continue;
            const flags = c.objects[t].flags;
            var f: u32 = Flags.wire_terminal;
            if (flags & graph.flag.tunnel_hollow == graph.flag.tunnel_hollow or (dims.get(t) orelse 0) > 1) f |= Flags.hollow;
            if (flags & graph.flag.tunnel_centre_dot == graph.flag.tunnel_centre_dot) f |= Flags.centre_dot;
            s.flags[t] |= f;
            s.keep[t] = true;
            if (s.rect[t] == null) s.rect[t] = s.x.attachRect(e.object);
        }
    }
}

fn glyphs(s: *State) void {
    const c = s.c;
    for (c.facts, 0..) |f, ri| {
        const r: u32 = @intCast(ri);
        const box = f.term_bounds orelse continue;
        if (f.term_bmp == null or !box.positive() or !c.isDiagram(r)) continue;
        const d = s.x.terminalDco(r);
        if (d != none and c.objects[d].flags & graph.flag.glyph_hidden == graph.flag.glyph_hidden) continue;
        var p = c.parent(r);
        var depth: u32 = 0;
        while (p != none and role(c, p) != .structure and depth < terminal_limit) : (depth += 1) p = c.parent(p);
        if (p == none or role(c, p) != .structure) continue;
        s.flags[r] |= Flags.glyph;
        s.keep[r] = true;
        if (s.rect[r] == null) {
            if (c.bounds(p)) |frame| s.rect[r] = box.shift(frame.top, frame.left);
        }
    }
}

fn contains(outer: Rect, inner: Rect) bool {
    return outer.left <= inner.left and outer.top <= inner.top and outer.right >= inner.right and outer.bottom >= inner.bottom;
}

fn area(r: Rect) i64 {
    return @as(i64, r.width()) * r.height();
}

fn largestContainerArea(c: *const Ctx, shell: u32, part: Rect) i64 {
    var best: i64 = -1;
    var it = c.children(shell);
    while (it.next()) |k| {
        if (c.code(k) != class.chrome) continue;
        const b = c.bounds(k) orelse continue;
        if (contains(b, part)) best = @max(best, area(b));
    }
    return best;
}

fn shellWraps(c: *const Ctx, shell: u32, out: *std.ArrayList(rows.Draw), flags: u32) error{OutOfMemory}!void {
    var it = c.children(shell);
    wraps: while (it.next()) |w| {
        if (c.code(w) != class.chrome) continue;
        const wrap = c.bounds(w) orelse continue;
        var others = c.children(shell);
        while (others.next()) |k| {
            const b = c.bounds(k) orelse continue;
            if (k != w and c.code(k) == class.chrome and contains(b, wrap) and !contains(wrap, b)) continue :wraps;
            if (c.code(k) == class.numeric and contains(wrap, b) and area(wrap) < largestContainerArea(c, shell, b)) continue :wraps;
        }
        try out.append(gpa, .{ .object = shell, .flags = flags | Flags.shell_wrap, .rect = .{ wrap.left, wrap.top, wrap.right, wrap.bottom } });
    }
}

fn underControl(c: *const Ctx, r: u32) bool {
    var p = c.parent(r);
    while (p != none) : (p = c.parent(p)) {
        if (role(c, p) == .control) return true;
    }
    return false;
}

fn panelDrawable(c: *const Ctx, r: u32) bool {
    const b = c.bounds(r) orelse return false;
    if (b.width() <= 0 or b.width() >= max_extent or b.height() <= 0 or b.height() >= max_extent) return false;
    if (role(c, r) == .root) return false;
    const code = c.code(r);
    if (code == class.text_label and b.left == 0 and b.bottom == 0) return false;
    if (code == class.chrome) return false;
    if (code == class.numeric_display or code == class.control_part or code == class.terminal_cluster or code == class.item_list) return !underControl(c, r);
    return true;
}

fn byDepth(c: *const Ctx, keep: []const bool, out: *std.ArrayList(u32)) error{OutOfMemory}!void {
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

fn rectOf(r: ?Rect) [4]i32 {
    const x = r orelse return .{ 0, 0, 0, 0 };
    return .{ x.left, x.top, x.right, x.bottom };
}

pub fn build(c: *const Ctx, x: *const attach.Index, k: *const constants.Out, w: *const wires.Out) error{OutOfMemory}![]rows.Draw {
    const n = c.objects.len;
    const buf = try gpa.alloc(bool, 4 * n);
    defer gpa.free(buf);
    @memset(buf, false);
    const flags = try gpa.alloc(u32, n);
    defer gpa.free(flags);
    @memset(flags, 0);
    const rects = try gpa.alloc(?Rect, n);
    defer gpa.free(rects);
    @memset(rects, null);
    var s: State = .{ .c = c, .x = x, .k = k, .w = w, .hidden = buf[0..n], .disabled = buf[n .. 2 * n], .keep = buf[2 * n .. 3 * n], .flags = flags, .rect = rects, .resolvable = derived.typeJoin(c.doc).resolvable };
    try hiddenFrames(&s);
    try marks(&s);
    const visible = try gpa.alloc(bool, w.wires.items.len);
    defer gpa.free(visible);
    for (w.wires.items, visible) |wire, *v| {
        v.* = visibleWire(&s, wire);
        if (v.*) s.keep[wire.object] = true;
    }
    try borders(&s, visible);
    glyphs(&s);
    const panel = buf[3 * n .. 4 * n];
    for (0..n) |ri| {
        const r: u32 = @intCast(ri);
        if (!c.isDiagram(r)) {
            panel[r] = panelDrawable(c, r);
            continue;
        }
        if (!s.keep[r] and drawable(&s, r)) s.keep[r] = true;
        if (s.disabled[r]) s.flags[r] |= Flags.disabled;
    }
    var order: std.ArrayList(u32) = .empty;
    defer order.deinit(gpa);
    try byDepth(c, s.keep, &order);
    const diagram_rows = order.items.len;
    try byDepth(c, panel, &order);
    var out: std.ArrayList(rows.Draw) = .empty;
    errdefer out.deinit(gpa);
    try out.ensureTotalCapacity(gpa, order.items.len);
    for (order.items, 0..) |r, i| {
        if (i >= diagram_rows) {
            const label: u32 = if (c.code(r) == class.text_label) Flags.label else 0;
            try out.append(gpa, .{ .object = r, .flags = label, .rect = rectOf(c.bounds(r)) });
            continue;
        }
        try out.append(gpa, .{ .object = r, .flags = s.flags[r], .rect = rectOf(s.rect[r] orelse c.bounds(r)) });
        if (c.code(r) == class.array) try shellWraps(c, r, &out, s.flags[r] & Flags.disabled);
    }
    return out.toOwnedSlice(gpa);
}
