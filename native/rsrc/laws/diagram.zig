//! DRAFT: The laws of what a block diagram and a front panel mean: the nodes, terminals, wires, structures,
//! frames and controls, and the members `Doc.parse` computes for them.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;
const heap = internal.rsrc.heap;

/// DRAFT: Calls `visit.object(o)` on every object of the heaps of `doc` that `heap`, the block diagram when
/// `diagram_only`, holds: those its members own and those of `rest`.
fn walk(vi: *const lw.Vi, diagram_only: bool, visit: anytype) void {
    for (law.roots(vi), [_]bool{ true, false }) |root, panel| {
        if (diagram_only and panel) continue;
        if (root) |r| Walk(@TypeOf(visit)).object(visit, r);
    }
}

fn Walk(V: type) type {
    return struct {
        fn object(visit: V, o: *const lw.tree.Object) void {
            visit.object(o);
            for (o.rest.items()) |f| value(visit, f.value);
            heap.eachChild(o, visit, object);
        }

        fn value(visit: V, v: lw.tree.Value) void {
            switch (v.kind) {
                .object => object(visit, v.as.object),
                .record => for (v.as.record.rest.items()) |f| value(visit, f.value),
                .list => for (v.as.list.items.items()) |item| value(visit, item.value),
                .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .type, .data => {},
            }
        }
    };
}

fn check(T: type, comptime diagram_only: bool) fn (*Ctx, *const lw.Doc, *const lw.Vi) void {
    return struct {
        fn run(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
            const h = if (diagram_only) vi.block_diagram.root != null else law.anyHeap(vi);
            if (!h) return ctx.skip();
            var v: T = .{ .ctx = ctx, .vi = vi };
            walk(vi, diagram_only, &v);
        }
    }.run;
}

fn isNode(o: *const lw.tree.Object) bool {
    return o.kind.is(lw.tree.Node);
}

fn isStructure(o: *const lw.tree.Object) bool {
    return o.kind.is(lw.tree.Structure);
}

fn isTextNode(o: *const lw.tree.Object) bool {
    return o.class == .formula_node or o.class == .matlab_script_node or o.class == .math_script_node;
}

fn isTextNodeTerminal(o: *const lw.tree.Object) bool {
    return o.class == .formula_node_terminal or o.class == .matlab_script_terminal or o.class == .math_script_terminal;
}

fn stored(t: lw.tree.Text) bool {
    return t.background_color.kind != .default;
}

const TextNodes = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *TextNodes, o: *const lw.tree.Object) void {
        for (o.rest.items()) |f| {
            if (f.id == .code or f.id == .line_numbers or f.id == .variable_name) s.ctx.fail("{t} {d} keeps field {t} in rest", .{ o.class, o.oid, f.id });
        }
        if (isNode(o) and (stored(o.as.node.code) or stored(o.as.node.line_numbers)) != isTextNode(o)) s.ctx.fail("{t} {d} stores its code {}, its line numbers {}", .{ o.class, o.oid, stored(o.as.node.code), stored(o.as.node.line_numbers) });
        if (isNode(o) and isTextNode(o) and !(stored(o.as.node.code) and stored(o.as.node.line_numbers))) s.ctx.fail("{t} {d} stores its code {}, its line numbers {}", .{ o.class, o.oid, stored(o.as.node.code), stored(o.as.node.line_numbers) });
        if (o.kind.is(lw.tree.Terminal) and stored(o.as.terminal.variable_name) != isTextNodeTerminal(o)) s.ctx.fail("{t} {d} stores a variable name {}", .{ o.class, o.oid, stored(o.as.terminal.variable_name) });
    }
};

/// DRAFT: Whether `name` occurs in `code` as a whole word: no letter, digit or underscore just before or after it.
fn wordIn(code: []const u8, name: []const u8) bool {
    if (name.len == 0) return false;
    var from: usize = 0;
    while (std.mem.findPos(u8, code, from, name)) |at| : (from = at + 1) {
        const before = at == 0 or !isWordByte(code[at - 1]);
        const after = at + name.len == code.len or !isWordByte(code[at + name.len]);
        if (before and after) return true;
    }
    return false;
}

fn isWord(name: []const u8) bool {
    for (name) |c| {
        if (!isWordByte(c)) return false;
    }
    return name.len != 0;
}

fn isWordByte(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}

const TextNodeVariables = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *TextNodeVariables, o: *const lw.tree.Object) void {
        if (!isNode(o) or !isTextNode(o)) return;
        const code = o.as.node.code.text.items();
        for (o.as.node.terminals.items()) |h| {
            const d = h.as.terminal_holder.dco_ref orelse continue;
            if (!isTextNodeTerminal(d)) continue;
            const name = d.as.terminal.variable_name.text.items();
            if (!std.mem.eql(u8, h.as.terminal_holder.name.items(), name)) s.ctx.fail("terminal {d} of {t} {d} is named {s}, its variable {s}", .{ h.oid, o.class, o.oid, h.as.terminal_holder.name.items(), name });
            if (!isWord(name)) continue;
            s.ctx.judged += 1;
            if (!wordIn(code, name)) s.ctx.fail("the variable {s} {x} of terminal {d} of {t} {d} is no word of its code", .{ name, name, h.oid, o.class, o.oid });
        }
    }
};

const TextNodeLines = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *TextNodeLines, o: *const lw.tree.Object) void {
        if (!isNode(o) or !isTextNode(o)) return;
        const numbers = o.as.node.line_numbers.text.items();
        s.ctx.judged += 1;
        if (numbers.len == 1 and numbers[0] == 0) return;
        const lines = std.mem.count(u8, o.as.node.code.text.items(), "\n") + 1;
        var expected: std.ArrayList(u8) = .empty;
        defer expected.deinit(s.ctx.gpa);
        for (1..lines + 1) |k| expected.print(s.ctx.gpa, "{d}\n", .{k}) catch law.oom();
        if (!std.mem.eql(u8, expected.items, numbers)) s.ctx.fail("{t} {d} numbers the {d} lines of its code {any}", .{ o.class, o.oid, lines, numbers });
    }
};

const NodeTerminals = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *NodeTerminals, o: *const lw.tree.Object) void {
        if (!isNode(o)) return;
        for (o.as.node.terminals.items(), 0..) |t, k| {
            const h = t.as.terminal_holder;
            if (h.node != o or h.index != k) s.ctx.fail("terminal {d} of node {d} names node {?d}, place {d}", .{ t.oid, o.oid, if (h.node) |n| n.oid else null, h.index });
        }
    }
};

const VariableTerminals = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *VariableTerminals, o: *const lw.tree.Object) void {
        if (o.class != .variable) return;
        const terminals = o.as.node.terminals.items();
        if (terminals.len != 1) return s.ctx.fail("variable node {d} has {d} terminals", .{ o.oid, terminals.len });
        const t = terminals[0];
        const h = t.as.terminal_holder;
        const w = h.wire orelse return;
        if ((w.as.wire.source == t) != (h.direction == .source)) return s.ctx.fail("terminal {d} of variable node {d} is a {t} but its wire's source is {?d}", .{ t.oid, o.oid, h.direction, if (w.as.wire.source) |x| x.oid else null });
        for (w.as.wire.terminals.items()) |e| {
            const x = e orelse continue;
            if (x != t and x.kind == .terminal_holder and h.direction == .source and x.as.terminal_holder.direction != .sink) s.ctx.fail("terminal {d} of the wire variable node {d} reads into is a source", .{ x.oid, o.oid });
        }
    }
};

const VariableScopes = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *VariableScopes, o: *const lw.tree.Object) void {
        if (o.class != .variable) return;
        const link = o.as.variable.link orelse return;
        if (link.kind != .iuvi) s.ctx.fail("variable node {d} links to a {t}", .{ o.oid, link.kind });
    }
};

const ViServerReferences = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    const application = 1;
    const this_vi = 2;

    pub fn object(s: *ViServerReferences, o: *const lw.tree.Object) void {
        if (o.kind != .vi_server_reference) return;
        const terminals = o.as.node.terminals.items();
        if (terminals.len != 1) return s.ctx.fail("VI Server Reference {d} has {d} terminals", .{ o.oid, terminals.len });
        const h = terminals[0].as.terminal_holder;
        if (h.direction != .source) s.ctx.fail("the terminal of VI Server Reference {d} is a sink", .{o.oid});
        const part = h.dco_ref orelse return s.ctx.fail("the terminal of VI Server Reference {d} holds no part", .{o.oid});
        const t = heap.typeOf(part) orelse return;
        if (t.code != .refnum or t.as.refnum.kind != .lv_object_control) return s.ctx.fail("the terminal of VI Server Reference {d} is a {t}", .{ o.oid, t.code });
        const class = t.as.refnum.as.control.vi_server_class;
        const refers = o.as.vi_server_reference.ddo_ref != null;
        if (refers == (class == application or class == this_vi)) s.ctx.fail("VI Server Reference {d} of class {d} refers to {s}", .{ o.oid, class, if (refers) "a control" else "none" });
    }
};

const EventSources = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *EventSources, o: *const lw.tree.Object) void {
        if (o.class != .register_for_events) return;
        var refnum: ?*const lw.types.Type = null;
        var sources: usize = 0;
        for (o.as.node.terminals.items()) |h| {
            const d = h.as.terminal_holder.dco_ref orelse continue;
            const t = heap.typeOf(d) orelse continue;
            if (d.class == .register_for_events_terminal) sources += 1;
            if (t.code.shape() == .refnum and t.as.refnum.kind == .event_registration) refnum = t;
        }
        const events = (refnum orelse return).as.refnum.as.event_registration.events.items();
        if (events.len != sources) return s.ctx.fail("Register For Events {d} registers {d} events through {d} terminals", .{ o.oid, events.len, sources });
        const list = s.vi.types.list.items();
        var k: usize = 0;
        for (o.as.node.terminals.items()) |h| {
            const d = h.as.terminal_holder.dco_ref orelse continue;
            if (d.class != .register_for_events_terminal) continue;
            defer k += 1;
            s.ctx.judged += 1;
            const t = (d.type_desc_index orelse continue).*;
            const source = events[k].source;
            if (source >= list.len or &list[source] != t) s.ctx.fail("event {d} of Register For Events {d} names type {d} as its source, not that of its terminal", .{ k, o.oid, source });
        }
    }
};

const ClassNames = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    const strict = " (strict)";

    pub fn object(s: *ClassNames, o: *const lw.tree.Object) void {
        const name = if (o.kind == .property_node and o.obj_flags.property_node.long_names) o.as.property_node.node_name.items() else if (o.kind == .invoke_node and o.obj_flags.invoke_node.long_names) o.as.invoke_node.node_name.items() else return;
        for (o.as.node.terminals.items()) |h| {
            const d = h.as.terminal_holder.dco_ref orelse continue;
            if (d.class != .ref_error_terminal) continue;
            const t = heap.typeOf(d) orelse continue;
            if (t.code != .refnum or t.as.refnum.kind != .lv_object_control or t.as.refnum.as.control.item != 0) continue;
            const class = t.as.refnum.as.control.vi_server_class;
            s.ctx.judged += 1;
            const shown = if (std.mem.endsWith(u8, name, strict)) name[0 .. name.len - strict.len] else name;
            const known = lw.catalog.viServerClass(class) orelse return s.ctx.fail("node {d} names class 0x{x}, which the catalog does not name, \"{s}\"", .{ o.oid, class, shown });
            if (!std.mem.eql(u8, shown, known)) s.ctx.fail("node {d} names class 0x{x} \"{s}\", not \"{s}\"", .{ o.oid, class, shown, known });
        }
    }
};

fn classNames(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.region != .us) return ctx.skip();
    check(ClassNames, true)(ctx, doc, vi);
}

const SubdiagramLabels = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *SubdiagramLabels, o: *const lw.tree.Object) void {
        if (o.kind != .frame) return;
        var count: u32 = 0;
        for (o.as.frame.objects.items()) |x| {
            if (x.kind != .label) continue;
            s.ctx.judged += 1;
            switch (x.as.part.part_role) {
                .subdiagram_label => count += 1,
                else => |r| if (@backingInt(r) != 0) s.ctx.fail("label {d} of frame {d} has part_role {d}", .{ x.oid, o.oid, @backingInt(r) }),
            }
        }
        if (count == 0) return;
        const st = o.owner orelse return s.ctx.fail("frame {d} holds a subdiagram label and no structure holds it", .{o.oid});
        if (count > 1 or !isStructure(st)) s.ctx.fail("frame {d} of class 0x{x} holds {d} subdiagram labels", .{ o.oid, @backingInt(st.class), count });
    }
};

const ArrayCells = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *ArrayCells, o: *const lw.tree.Object) void {
        if (o.class != .array or o.kind != .control) return;
        const k = o.owner orelse return;
        if (k.class != .constant) return;
        const e = (o.as.control.ddo_ref orelse return).area;
        const w = @as(i32, e.right) - e.left;
        const h = @as(i32, e.bottom) - e.top;
        if (w <= 0 or h <= 0) return;
        s.ctx.judged += 1;
        for (o.as.control.parts.items()) |p| {
            const a = p.area;
            if (p.class == .chrome and a.left <= e.left and a.top <= e.top and a.right >= e.right and a.bottom >= e.bottom and @rem(@as(i32, a.right) - a.left, w) == 0 and @rem(@as(i32, a.bottom) - a.top, h) == 0) return;
        }
        s.ctx.fail("array {d} under a constant has no decoration holding its element {any} a whole number of it wide and tall", .{ o.oid, e });
    }
};

const TreeControls = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *TreeControls, o: *const lw.tree.Object) void {
        if (o.class != .tree_control) return;
        s.ctx.judged += 1;
        const holder = o.owner orelse return s.ctx.fail("tree control {d} has no owner", .{o.oid});
        if (o.held_in == .parts) {
            if (holder.class != .graph) s.ctx.fail("tree control {d} is a part of an object of class 0x{x}", .{ o.oid, @backingInt(holder.class) });
            return;
        }
        if (o.held_in != .ddo_ref) return s.ctx.fail("tree control {d} is held in field 0x{x}", .{ o.oid, @backingInt(o.held_in) });
        const t = heap.typeOf(holder) orelse return;
        if (t.code != .refnum) return;
        const class = if (t.as.refnum.kind == .lv_object_control) t.as.refnum.as.control.vi_server_class else 0;
        const name = lw.catalog.viServerClass(class) orelse "";
        if (!std.mem.eql(u8, name, "TreeControl")) s.ctx.fail("the refnum of tree control {d} is of VI Server class 0x{x}", .{ o.oid, class });
    }
};

const NodeFrames = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *NodeFrames, o: *const lw.tree.Object) void {
        if (!isNode(o)) return;
        const f = o.as.node.frame orelse return s.ctx.fail("node {d} of class 0x{x} lies in no frame", .{ o.oid, @backingInt(o.class) });
        var at = o.owner;
        while (at) |x| : (at = x.owner) {
            if (x.kind == .frame) break;
        }
        if (at != f) s.ctx.fail("node {d} names frame {d}, not the nearest frame that holds it", .{ o.oid, f.oid });
    }
};

const BorderNodes = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *BorderNodes, o: *const lw.tree.Object) void {
        if (o.kind != .border_node) return;
        const frame = o.owner orelse return s.ctx.fail("border node {d} has no owner", .{o.oid});
        const structure = frame.owner orelse return s.ctx.fail("border node {d} lies in a frame of no structure", .{o.oid});
        if (frame.kind != .frame or structure.class != .in_place_element_structure) s.ctx.fail("border node {d} of class 0x{x} is not held by the frame of an In Place Element structure", .{ o.oid, @backingInt(o.class) });
    }
};

/// DRAFT: The width of a call of a shared library that shows the types of its parameters, its border included.
const type_cells_width = 40;

const CallCells = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *CallCells, o: *const lw.tree.Object) void {
        if (o.kind != .call_library) return;
        s.ctx.judged += 1;
        const narrow = o.area.right - o.area.left == type_cells_width;
        if (narrow != o.obj_flags.call_library.shows_types) s.ctx.fail("call of a shared library {d}, {d} wide, {s} the types of its parameters", .{ o.oid, o.area.right - o.area.left, if (o.obj_flags.call_library.shows_types) "shows" else "does not show" });
    }
};

const Pairs = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *Pairs, o: *const lw.tree.Object) void {
        if (o.kind == .border_node) {
            const p = o.as.border_node.border_node_pair orelse return s.ctx.fail("border node {d} names no border node pair", .{o.oid});
            if (p.kind != .border_node_pair or (p.as.border_node_pair.left_border_node != o and p.as.border_node_pair.right_border_node != o)) s.ctx.fail("border node {d} names object {d}, a border node pair of neither of its sides", .{ o.oid, p.oid });
        }
        if (o.kind == .border_node_pair) {
            const pi = o.as.border_node_pair;
            const structure = o.owner orelse return s.ctx.fail("border node pair {d} has no owner", .{o.oid});
            if (structure.kind != .in_place_element_structure) return s.ctx.fail("border node pair {d} is held by an object of class 0x{x}", .{ o.oid, @backingInt(structure.class) });
            for ([_]?*const lw.tree.Object{ pi.left_border_node, pi.right_border_node }) |n| {
                const node = n orelse return s.ctx.fail("border node pair {d} lacks a side", .{o.oid});
                if (node.kind != .border_node or node.owner == null or node.owner.?.owner != structure) s.ctx.fail("border node pair {d} names node {d}, no border node of its structure", .{ o.oid, node.oid });
            }
            if (pi.left_border_node != null and pi.right_border_node != null and pi.left_border_node.?.class != pi.right_border_node.?.class) s.ctx.fail("the sides of border node pair {d} are of two classes", .{o.oid});
        }
    }
};

const TerminalNodes = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *TerminalNodes, o: *const lw.tree.Object) void {
        if (o.kind != .terminal_holder) return;
        const h = o.as.terminal_holder;
        const n = h.node orelse return s.ctx.fail("terminal {d} of class 0x{x} and role {t} has no node", .{ o.oid, @backingInt(o.class), h.role });
        if (n != o and !isNode(n)) s.ctx.fail("the node of terminal {d} is an object of class 0x{x}", .{ o.oid, @backingInt(n.class) });
        if (h.frame == null) s.ctx.fail("terminal {d} lies in no frame", .{o.oid});
    }
};

const WireEnds = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *WireEnds, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        var source_is_end = w.source == null;
        for (w.terminals.items()) |end| {
            const t = end orelse continue;
            if (t.as.terminal_holder.wire != o) s.ctx.fail("terminal {d}, an end of wire {d}, names wire {?d}", .{ t.oid, o.oid, if (t.as.terminal_holder.wire) |x| x.oid else null });
            if (w.source == t) source_is_end = true;
        }
        if (!source_is_end) s.ctx.fail("the source of wire {d} is not one of its ends", .{o.oid});
    }
};

const Indexers = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *Indexers, o: *const lw.tree.Object) void {
        if (o.kind != .tunnel) return;
        const i = o.as.tunnel.indexer orelse return;
        if (!o.as.tunnel.indexes) return;
        const outer = lw.types.resolved((o.type_desc_index orelse return).*);
        // TODO: a tunnel that indexes a sub-array, a set or a map, whose element the law does not judge.
        if (outer.code != .array) return;
        const inner = lw.types.resolved((i.type_desc_index orelse return s.ctx.fail("the indexer {d} of tunnel {d} has no type", .{ i.oid, o.oid })).*);
        const a = outer.as.array;
        const element = lw.types.resolved(a.element);
        const fits = if (a.dimensions.len == 1) inner == element or inner.code == element.code or (inner.code == .sub_string and element.code == .string) else inner.code == .sub_array or (inner.code == .array and inner.as.array.dimensions.len + 1 == a.dimensions.len);
        if (!fits) s.ctx.fail("the indexer {d} of tunnel {d} of {d} dimensions has a type of code {t}", .{ i.oid, o.oid, a.dimensions.len, inner.code });
    }
};

fn reference(o: *const lw.tree.Object, id: lw.catalog.FieldId) ?*const lw.tree.Object {
    for (o.rest.items()) |f| {
        if (f.id == id and f.value.kind == .reference) return f.value.as.reference;
    }
    return null;
}

fn borderNodePairs(o: *const lw.tree.Object) []const lw.tree.Value.List.Item {
    for (o.rest.items()) |f| {
        if (f.id == .border_node_pairs and f.value.kind == .list) return f.value.as.list.items.items();
    }
    return &.{};
}

const InPlacePairs = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *InPlacePairs, o: *const lw.tree.Object) void {
        if (o.class != .in_place_element_structure) return;
        const frames = o.as.structure.frames.items();
        if (frames.len != 1) return s.ctx.fail("In Place Element structure {d} has {d} frames", .{ o.oid, frames.len });
        const pairs = borderNodePairs(o);
        for (pairs) |item| {
            if (item.value.kind != .object) return s.ctx.fail("structure {d} lists a pair that is no object", .{o.oid});
            const p = item.value.as.object;
            const left = reference(p, .left_border_node) orelse return s.ctx.fail("pair {d} names no left node", .{p.oid});
            const right = reference(p, .right_border_node) orelse return s.ctx.fail("pair {d} names no right node", .{p.oid});
            if (left.owner != frames[0] or right.owner != frames[0] or left.class != right.class) s.ctx.fail("pair {d} names nodes {d} and {d}, of classes 0x{x} and 0x{x}, not both of its frame and of one class", .{ p.oid, left.oid, right.oid, @backingInt(left.class), @backingInt(right.class) });
        }
        for (frames[0].as.frame.objects.items()) |n| {
            if (reference(n, .border_node_pair) == null) continue;
            var named: usize = 0;
            for (pairs) |item| {
                if (item.value.kind != .object) continue;
                if (reference(item.value.as.object, .left_border_node) == n) named += 1;
                if (reference(item.value.as.object, .right_border_node) == n) named += 1;
            }
            if (named != 1) s.ctx.fail("border node {d} of structure {d} is named by {d} pairs", .{ n.oid, o.oid, named });
        }
    }
};

const InPlaceRoles = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    fn outside(t: *const lw.tree.Object, s: *const lw.tree.Object) ?*const lw.tree.Object {
        const d = t.as.terminal_holder.dco_ref orelse return null;
        if (d.kind != .terminal) return null;
        for (d.as.terminal.terminals.items()) |x| {
            if (x.owner == s) return x;
        }
        return null;
    }

    fn check(s: *InPlaceRoles, o: *const lw.tree.Object, n: *const lw.tree.Object, left: bool) usize {
        var values: usize = 0;
        var elements: usize = 0;
        for (n.as.node.terminals.items()) |t| {
            const h = t.as.terminal_holder;
            switch (h.role) {
                .in_place_value => {
                    values += 1;
                    const x = outside(t, o) orelse {
                        s.ctx.fail("the value terminal {d} of border node {d} has no terminal outside", .{ t.oid, n.oid });
                        continue;
                    };
                    if (x.as.terminal_holder.direction != if (left) lw.tree.TerminalHolder.Direction.sink else .source) s.ctx.fail("the value terminal {d} outside border node {d} is a {t}", .{ x.oid, n.oid, x.as.terminal_holder.direction });
                },
                .in_place_element => {
                    elements += 1;
                    if (h.direction != if (left) lw.tree.TerminalHolder.Direction.source else .sink) s.ctx.fail("the element terminal {d} of border node {d} is a {t}", .{ t.oid, n.oid, h.direction });
                },
                else => s.ctx.fail("terminal {d} of border node {d} has role {t}", .{ t.oid, n.oid, h.role }),
            }
        }
        if (values != 1) s.ctx.fail("border node {d} has {d} value terminals", .{ n.oid, values });
        return elements;
    }

    pub fn object(s: *InPlaceRoles, o: *const lw.tree.Object) void {
        if (o.class != .in_place_element_structure) return;
        for (borderNodePairs(o)) |item| {
            if (item.value.kind != .object) continue;
            const left = reference(item.value.as.object, .left_border_node) orelse continue;
            const right = reference(item.value.as.object, .right_border_node) orelse continue;
            if (left.class != .decompose_cluster_node) continue;
            const l = s.check(o, left, true);
            const r = s.check(o, right, false);
            if (l != r) s.ctx.fail("of pair {d}, the left node has {d} element terminals and the right {d}", .{ item.value.as.object.oid, l, r });
        }
    }
};

const LibraryPaths = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *LibraryPaths, o: *const lw.tree.Object) void {
        if (o.kind != .call_library) return;
        const c = o.as.call_library;
        if (c.path.len != 0 and c.library.kind == .none) s.ctx.fail("the path of call {d} holds {d} bytes that are no flattened path", .{ o.oid, c.path.len });
        if (c.path.len == 0 and c.library.kind != .none) s.ctx.fail("call {d} names a library and holds no path", .{o.oid});
    }
};

const WireStates = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *WireStates, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        const state = w.signal_state;
        if (state.broken and (state.unknown_0 or w.last_signal_kind.code != .untyped)) s.ctx.fail("broken wire {d} sets bit 0 or was last drawn as {t}", .{ o.oid, w.last_signal_kind.code });
        var joined: usize = 0;
        for (w.terminals.items()) |end| {
            if (end != null) joined += 1;
        }
        const loose = joined < 2 or (w.segments.len > 0 and leaves(w.segments.items()) > joined);
        if (w.segments.len == 0 and joined >= 2) return;
        if (loose != state.loose_end) s.ctx.fail("wire {d} of {d} terminals, whose route has {d} ends, has loose_end {}", .{ o.oid, joined, leaves(w.segments.items()), state.loose_end });
    }

    /// DRAFT: How many points of `segments` end exactly one run.
    fn leaves(segments: anytype) usize {
        var n: usize = 0;
        for (segments, 0..) |g, k| {
            for ([2]lw.tree.Point{ g.from, g.to }, 0..) |p, side| {
                var meets: usize = 0;
                for (segments, 0..) |h, j| {
                    if (std.meta.eql(h.from, p) and !(j == k and side == 0)) meets += 1;
                    if (std.meta.eql(h.to, p) and !(j == k and side == 1)) meets += 1;
                }
                if (meets == 0) n += 1;
            }
        }
        return n;
    }
};

const OneSource = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *OneSource, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        if (w.source != null or w.broken) return;
        var sources: usize = 0;
        for (w.terminals.items()) |end| {
            const t = end orelse continue;
            if (t.as.terminal_holder.direction == .source) sources += 1;
        }
        s.ctx.fail("wire {d} of {d} ends has {d} sources", .{ o.oid, w.terminals.len, sources });
    }
};

const Nets = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *Nets, o: *const lw.tree.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        const n = w.net orelse {
            if (w.source != null) s.ctx.fail("wire {d} has a source and no net", .{o.oid});
            return;
        };
        if (n.as.wire.net != n) s.ctx.fail("the net of wire {d} is wire {d}, whose net is another", .{ o.oid, n.oid });
        if (w.type == null and law.namesTypes(s.vi)) s.ctx.fail("wire {d} has a source and no type", .{o.oid});
    }
};

const Frames = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    fn own(s: *Frames, o: *const lw.tree.Object, what: []const u8, f: ?*const lw.tree.Object) void {
        const x = f orelse return;
        if (x.owner != o) s.ctx.fail("the {s} frame of structure {d} is not its own", .{ what, o.oid });
    }

    pub fn object(s: *Frames, o: *const lw.tree.Object) void {
        if (!isStructure(o)) return;
        const st = o.as.structure;
        for (st.frames.items(), 0..) |f, k| {
            if (f.owner != o or f.as.frame.index != k) s.ctx.fail("frame {d} of structure {d} is not its own at place {d}", .{ f.oid, o.oid, k });
        }
        s.own(o, "shown", st.shown);
        if (o.kind == .case_structure) s.own(o, "default", o.as.case_structure.default_frame);
    }
};

const SourceNodes = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    fn owns(f: *const lw.tree.Object, x: *const lw.tree.Object) bool {
        return x.owner == f and x.held_in == .source_nodes;
    }

    fn listed(f: *const lw.tree.Object, x: *const lw.tree.Object) bool {
        for (f.as.frame.objects.items()) |y| {
            if (y == x) return true;
            if (y.kind == .flat_sequence and x.owner == y) return true;
        }
        return false;
    }

    pub fn object(s: *SourceNodes, o: *const lw.tree.Object) void {
        if (o.kind != .frame) return;
        for (o.as.frame.source_nodes.items(), 0..) |x, k| {
            if (k == 0) {
                if (x.class != .source_node or !owns(o, x)) s.ctx.fail("the first source node of frame {d} is {t} {d}, not a source node of its own", .{ o.oid, x.class, x.oid });
            } else if (owns(o, x)) {
                if (x.class == .source_node or !isNode(x)) s.ctx.fail("frame {d} holds {t} {d} among its source nodes as its own", .{ o.oid, x.class, x.oid });
            } else if (!listed(o, x)) s.ctx.fail("frame {d} names {t} {d} among its source nodes, which its objects do not hold", .{ o.oid, x.class, x.oid });
        }
    }
};

const Shown = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *Shown, o: *const lw.tree.Object) void {
        if (!isStructure(o) or o.kind == .flat_sequence) return;
        const st = o.as.structure;
        if (st.frames.len == 0) return;
        if (st.d_idx & 0x7fffffff >= st.frames.len) s.ctx.fail("structure {d} of class 0x{x} and {d} frames shows frame {d}", .{ o.oid, @backingInt(o.class), st.frames.len, st.d_idx });
    }
};

const EventLabels = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *EventLabels, o: *const lw.tree.Object) void {
        if (o.class != .event_structure) return;
        const st = o.as.structure;
        const l = st.selector_label orelse return;
        const shown = st.shown orelse return;
        if (l.kind != .label and l.kind != .part) return;
        const text = std.mem.trim(u8, l.as.part.text_rec_field.text.items(), &std.ascii.whitespace);
        if (text.len < 2 or text[0] != '[') return;
        const close = std.mem.findScalar(u8, text, ']') orelse return;
        const named = std.fmt.parseInt(u32, text[1..close], 10) catch return;
        s.ctx.judged += 1;
        if (named != shown.as.frame.index) s.ctx.fail("event structure {d} of {d} frames with d_idx {d} shows frame {d}, but its label names frame {d}", .{ o.oid, st.frames.len, st.d_idx, shown.as.frame.index, named });
    }
};

const PanelNames = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *PanelNames, o: *const lw.tree.Object) void {
        if (o.class != .panel_terminal) return;
        const label = o.as.terminal_holder.label orelse return;
        if (label.kind != .label) return s.ctx.fail("the label of panel terminal {d} is of class 0x{x}", .{ o.oid, @backingInt(label.class) });
        const text = internal.rsrc.diagram.labelText(label.as.part).items();
        if (text.len != 0) s.ctx.fail("the label of panel terminal {d} holds '{s}'", .{ o.oid, text });
    }
};

fn topFrames(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    const root = vi.block_diagram.root orelse return ctx.skip();
    if (root.kind != .root) return ctx.fail("the root of the block diagram is of class 0x{x}", .{@backingInt(root.class)});
    const top = root.as.root.root orelse return ctx.fail("the root of the block diagram holds no object", .{});
    if (top.kind != .frame) ctx.fail("the root of the block diagram holds an object of class 0x{x}", .{@backingInt(top.class)});
}

/// DRAFT: The ranges of a case structure: those of select_range_list, or of select_range_list_2 that LabVIEW writes in its
/// place.
fn rangesOf(c: *const lw.tree.CaseStructure) []const lw.tree.CaseRange {
    return if (c.select_range_list.len != 0) c.select_range_list.items() else c.select_range_list_2.items();
}

const CaseRanges = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *CaseRanges, o: *const lw.tree.Object) void {
        if (o.kind != .case_structure) return;
        const c = o.as.case_structure;
        if (c.select_range_list.len != 0 and c.select_range_list_2.len != 0) s.ctx.fail("case structure {d} holds both lists of ranges", .{o.oid});
        const ranges = rangesOf(c);
        const frames = c.structure.frames.items();
        var counted: usize = 0;
        for (frames) |f| counted += f.as.frame.ranges.len;
        if (counted != ranges.len) s.ctx.fail("case structure {d} has {d} ranges, {d} of them on its frames", .{ o.oid, ranges.len, counted });
        for (ranges) |r| {
            if (c.select_string_list.len != 0 and (r.low < 0 or r.low >= c.select_string_list.len or r.high < 0 or r.high >= c.select_string_list.len)) s.ctx.fail("a range of case structure {d} names a string outside its {d}", .{ o.oid, c.select_string_list.len });
        }
        if (ranges.len == 0) return;
        for (frames) |f| {
            if (f.as.frame.ranges.len == 0 and c.default_frame != f) s.ctx.fail("frame {d} of case structure {d} has no range and is not the default", .{ f.as.frame.index, o.oid });
        }
    }
};

/// DRAFT: The type code of the selector of `c`: that of the part its selector terminal holds, else of the terminal.
fn selectorCode(c: *const lw.tree.CaseStructure) ?lw.catalog.TypeCode {
    const t = c.structure.selector_ref orelse return null;
    const of = if (t.kind == .terminal_holder) t.as.terminal_holder.dco_ref orelse t else t;
    const entry = of.type_desc_index orelse t.type_desc_index orelse return null;
    return entry.*.code;
}

const WideSelectors = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *WideSelectors, o: *const lw.tree.Object) void {
        if (o.kind != .case_structure or s.vi.heap_form == .split) return;
        const c = o.as.case_structure;
        var second = c.select_range_list_2.len != 0;
        for (o.rest.items()) |f| {
            if (f.id == .select_range_list_2) second = true;
        }
        const code = selectorCode(c) orelse return s.ctx.fail("case structure {d} has a selector of no type", .{o.oid});
        if (second != (code == .i64 or code == .u64)) s.ctx.fail("case structure {d} of a selector of code {t} {s} select_range_list_2", .{ o.oid, code, if (second) "stores" else "does not store" });
    }
};

const RangeCounts = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *RangeCounts, o: *const lw.tree.Object) void {
        if (o.kind != .case_structure) return;
        const n = rangesOf(o.as.case_structure).len;
        const stated = o.as.case_structure.select_n_right_type;
        if (stated != n) s.ctx.fail("case structure {d} states {d} ranges and holds {d}", .{ o.oid, stated, n });
    }
};

const ShiftPairs = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *ShiftPairs, o: *const lw.tree.Object) void {
        if (o.kind != .terminal_holder) return;
        const h = o.as.terminal_holder;
        if (h.role != .shift_left and h.role != .shift_right) return;
        const p = h.pair orelse return s.ctx.fail("shift register terminal {d} has no pair", .{o.oid});
        const ph = p.as.terminal_holder;
        const want: lw.tree.TerminalHolder.Role = if (h.role == .shift_left) .shift_right else .shift_left;
        if (ph.role != want or ph.frame != h.frame) s.ctx.fail("shift register terminal {d} pairs with {d} of role {t}", .{ o.oid, p.oid, ph.role });
        if (h.role == .shift_right and ph.pair != o) s.ctx.fail("the left side shift register terminal {d} pairs with does not pair back", .{o.oid});
    }
};

const Calls = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *Calls, o: *const lw.tree.Object) void {
        if (o.kind != .sub_vi) return;
        if (o.as.sub_vi.link == null) s.ctx.fail("call {d} of class {t} names no link", .{ o.oid, o.class });
    }
};

fn callsLink(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (law.keeps(doc, "LIbd")) return ctx.skip();
    check(Calls, true)(ctx, doc, vi);
}

const PanelTerminals = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *PanelTerminals, o: *const lw.tree.Object) void {
        if (o.class != .panel_terminal) return;
        const d = o.as.terminal_holder.dco_ref orelse return s.ctx.fail("panel terminal {d} names no object", .{o.oid});
        if (d.kind != .dco) return s.ctx.fail("panel terminal {d} names an object of class 0x{x}", .{ o.oid, @backingInt(d.class) });
        if (d.as.dco.terminal != o) s.ctx.fail("panel terminal {d} names a DCO another panel terminal stands for", .{o.oid});
    }
};

/// DRAFT: The side of the square of a panel terminal that LabVIEW draws as the icon of its control.
const icon_terminal_side = 38;

const HolderFlags = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *HolderFlags, o: *const lw.tree.Object) void {
        if (o.kind != .terminal_holder) return;
        const f = o.obj_flags.terminal_holder;
        const b = o.bounds;
        const icon = o.class == .panel_terminal and b.right - b.left == icon_terminal_side and b.bottom - b.top == icon_terminal_side;
        if (f.view_as_icon != icon) s.ctx.fail("terminal holder {d} of class 0x{x} and bounds {d} by {d} sets view_as_icon {}", .{ o.oid, @backingInt(o.class), b.right - b.left, b.bottom - b.top, f.view_as_icon });
        const tunnel = if (o.as.terminal_holder.dco_ref) |d| d.class == .loop_tunnel else false;
        if (f.loop_tunnel != tunnel) s.ctx.fail("terminal holder {d} sets loop_tunnel {} and holds a loop tunnel {}", .{ o.oid, f.loop_tunnel, tunnel });
    }
};

/// DRAFT: Whether `n` is a node whose label is drawn inside it.
fn expanded(n: *const lw.tree.Object) bool {
    if (!isNode(n)) return false;
    const l = n.as.node.label orelse return false;
    return l.kind == .label and (l.obj_flags.label.in_node or l.obj_flags.label.hidden);
}

const NodeRows = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *NodeRows, o: *const lw.tree.Object) void {
        if (o.kind == .label and o.obj_flags.label.in_node) {
            const n = o.owner orelse return s.ctx.fail("label {d} in_node has no owner", .{o.oid});
            if (!isNode(n) or n.as.node.label != o) return s.ctx.fail("label {d} in_node is held by an object of class 0x{x} that it does not label", .{ o.oid, @backingInt(n.class) });
            const a = o.area;
            const b = n.area;
            if (a.left < b.left or a.right > b.right or a.top < b.top or a.bottom > b.bottom) s.ctx.fail("label {d} in_node of a node of class 0x{x} lies at {any} outside its node at {any}", .{ o.oid, @backingInt(n.class), a, b });
        }
        if (o.kind != .terminal_holder) return;
        const h = o.as.terminal_holder;
        const n = h.node orelse return;
        if (o.obj_flags.terminal_holder.node_row and !expanded(n)) return s.ctx.fail("terminal holder {d} of a node of class 0x{x} sets node_row where the node's label, hidden {?}, does not set in_node", .{ o.oid, @backingInt(n.class), if (n.as.node.label) |l| l.obj_flags.label.hidden else null });
        if (!o.obj_flags.terminal_holder.node_row) return;
        if (h.area.left != n.area.left or h.area.right != n.area.right) s.ctx.fail("node row {d} of a node of class 0x{x} lies at {any}, its node at {any}", .{ o.oid, @backingInt(n.class), h.area, n.area });
    }
};

const UnwiredTags = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *UnwiredTags, o: *const lw.tree.Object) void {
        if (o.kind != .terminal_holder or !o.obj_flags.terminal_holder.unknown_27) return;
        const h = o.as.terminal_holder;
        const n = h.node orelse return s.ctx.fail("terminal holder {d} sets unknown_27 outside a node", .{o.oid});
        const d = h.dco_ref orelse return s.ctx.fail("terminal holder {d} sets unknown_27 and holds no part", .{o.oid});
        const tag = if (d.type_desc_index) |t| lw.types.inkOf(t.*) == .tag else false;
        if (n.kind != .property_node or d.class != .ref_error_terminal or !tag or h.wire != null) s.ctx.fail("terminal holder {d} of {t} sets unknown_27 on {t}, a tag {}, wired {}", .{ o.oid, n.class, d.class, tag, h.wire != null });
    }
};

const ControlLabels = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *ControlLabels, o: *const lw.tree.Object) void {
        if (o.kind != .control) return;
        var label: ?usize = null;
        var caption: ?usize = null;
        for (o.as.control.parts.items(), 0..) |p, k| {
            if (p.kind != .label) continue;
            if (p.as.part.part_role == .label) {
                if (label != null) s.ctx.fail("control {d} has two labels", .{o.oid});
                label = k;
            }
            if (p.as.part.part_role == .caption and caption == null) caption = k;
        }
        if (label != null and caption != null and caption.? > label.?) s.ctx.fail("the caption of control {d} follows its label", .{o.oid});
    }
};

const ByName = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *ByName, o: *const lw.tree.Object) void {
        if (o.class != .bundle_by_name) return;
        var sinks: usize = 0;
        for (o.as.node.terminals.items()) |t| {
            if (t.as.terminal_holder.direction == .sink) sinks += 1;
        }
        const n = o.as.node.terminals.len;
        const unbundle = o.obj_flags.bundle_by_name.unbundle;
        const ok = if (unbundle) sinks == 1 else sinks + 1 == n;
        if (!ok) s.ctx.fail("bundle by name {d} that unbundles {} has {d} sinks of {d} terminals", .{ o.oid, unbundle, sinks, n });
    }
};

const IndexerFlags = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *IndexerFlags, o: *const lw.tree.Object) void {
        if (o.kind != .tunnel) return;
        const i = o.as.tunnel.indexer orelse return;
        if (i.kind != .terminal) return s.ctx.fail("the indexer {d} of tunnel {d} is of kind {t}", .{ i.oid, o.oid, i.kind });
        const t = o.obj_flags.tunnel;
        const f = i.obj_flags.terminal;
        const w = i.obj_flags.word;
        const f24 = w >> 24 & 1 != 0;
        if (f24 != t.unknown_24 or f.indicator != t.indicator or w & ~@as(u32, 1 | 1 << 22 | 1 << 24) != 0) s.ctx.fail("the indexer {d} of tunnel {d} has obj_flags 0x{x}, the tunnel 0x{x}", .{ i.oid, o.oid, i.obj_flags.word, o.obj_flags.word });
    }
};

const TunnelTypes = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *TunnelTypes, o: *const lw.tree.Object) void {
        if (o.kind != .tunnel) return;
        const t = o.as.tunnel;
        const f = o.obj_flags.tunnel;
        if (t.indexer == null) {
            if (t.tunnel_type == .indexing or f.unknown_22 or f.unknown_24) s.ctx.fail("tunnel {d} of type {t} with obj_flags 0x{x} has no indexer", .{ o.oid, t.tunnel_type, o.obj_flags.word });
            return;
        }
        if (f.unknown_24 and !t.indexes) s.ctx.fail("tunnel {d} sets bit 24 but does not index", .{o.oid});
        const major = if (s.vi.version) |v| v.major else 0;
        if (t.tunnel_type == .unstored and f.unknown_22 and major >= first_typed_major) s.ctx.fail("tunnel {d} of a file of LabVIEW {d} stores no type but sets bit 22", .{ o.oid, major });
    }

    /// DRAFT: The first major version of LabVIEW whose files store a type on every tunnel that indexes.
    const first_typed_major = 12;
};

const InputIndicators = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *InputIndicators, o: *const lw.tree.Object) void {
        if (o.kind != .terminal_holder or !o.obj_flags.terminal_holder.input) return;
        const d = o.as.terminal_holder.dco_ref orelse return;
        if (d.owner != o or !d.kind.is(lw.tree.Terminal) or !d.obj_flags.terminal.indicator) return;
        const h = o.as.terminal_holder;
        if (h.wire != null or h.direction != .source) s.ctx.fail("terminal {d} of class 0x{x}, an input of an indicator part, has a wire {} and is a {t}", .{ o.oid, @backingInt(o.class), h.wire != null, h.direction });
    }
};

/// DRAFT: Whether `v` is a value whose flattened bytes are all zero.
fn zero(v: lw.tree.Value) bool {
    return switch (v.kind) {
        .number => v.as.number == 0,
        .boolean => !v.as.boolean,
        .text => v.as.text.len == 0,
        .bytes => std.mem.allEqual(u8, v.as.bytes.items(), 0),
        .data => zeroData(v.as.data.*),
        .texts, .rect, .point, .color, .object, .record, .list, .reference, .type => false,
    };
}

fn zeroData(v: lw.types.Data) bool {
    return switch (v.kind) {
        .boolean => !v.as.boolean,
        .integer => v.as.integer == 0,
        .single => @as(u32, @bitCast(v.as.single)) == 0,
        .double => @as(u64, @bitCast(v.as.double)) == 0,
        .refnum => v.as.refnum == 0,
        .text => v.as.text.len == 0,
        .bytes => std.mem.allEqual(u8, v.as.bytes.items(), 0),
        .typed => std.mem.allEqual(u8, v.as.typed.items(), 0),
        .extended => std.mem.allEqual(u8, &v.as.extended, 0),
        .timestamp => v.as.timestamp.seconds == 0 and v.as.timestamp.fraction == 0,
        .array => for (v.as.array.dimensions.items()) |d| {
            if (d != 0) break false;
        } else true,
        .cluster => for (v.as.cluster.items()) |m| {
            if (!zeroData(m)) break false;
        } else true,
        .picture => v.as.picture.len == 0,
        .complex_single, .complex_double, .path, .variant, .class_instance, .flattened_tag, .fixed_point, .object => false,
    };
}

const UnstoredDefaults = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *UnstoredDefaults, o: *const lw.tree.Object) void {
        if (o.class != .constant) return;
        var held: ?lw.tree.Value = null;
        var at: ?i32 = null;
        for (o.rest.items()) |f| {
            if (f.id == .default_data and held == null) held = f.value;
            if (f.id == .td_offset and f.value.kind == .number and at == null) at = f.value.as.number;
        }
        const v = held orelse return;
        const k = at orelse return;
        const space = for (s.vi.data_spaces.items()) |d| {
            if (d.id == 0) break d;
        } else return;
        if (k < 0 or k >= space.flags.len) return;
        const i: usize = @intCast(k);
        if (!space.flags.items()[i].bit_11) return;
        if (space.values.len != 0 and !internal.eql(space.values.items()[i], lw.types.Data.empty)) return;
        if (!zero(v)) s.ctx.fail("constant {d} of type {?t} holds a default_data of kind {t} that is not zero", .{ o.oid, if (o.type_desc_index) |t| lw.types.resolved(t.*).code else null, v.kind });
    }
};

fn unstoredDefaults(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    const v = (vi.version orelse return ctx.skip()).*;
    if (v.atLeast(10, 0)) return ctx.skip();
    check(UnstoredDefaults, true)(ctx, doc, vi);
}

const Names = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *Names, o: *const lw.tree.Object) void {
        if (o.kind != .terminal_holder or !law.namesTypes(s.vi)) return;
        const d = o.as.terminal_holder.dco_ref orelse return;
        if (d.class != .by_name_terminal and d.class != .property_terminal and d.class != .xnode_terminal) return;
        if (o.as.terminal_holder.name.len == 0) s.ctx.fail("terminal {d} of a part of class {t} has no name", .{ o.oid, d.class });
    }
};

const TextRecords = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *TextRecords, o: *const lw.tree.Object) void {
        if (o.kind != .label and o.kind != .part) return;
        const named = o.as.part.text_record;
        for (o.rest.items()) |f| {
            if (f.id != .text_rec_field or f.value.kind != .number) continue;
            if (named == null) s.ctx.fail("object {d} names text record {d}, which the document does not hold", .{ o.oid, f.value.as.number });
        }
    }
};

fn textRecordsDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (law.undecoded(ctx, doc, &.{"TRec"}) == 0 and vi.front_panel.text_records.len == 0 and vi.block_diagram.text_records.len == 0) ctx.skip();
}

const RunsAscend = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *RunsAscend, o: *const lw.tree.Object) void {
        if (o.kind != .label and o.kind != .part) return;
        const t = o.as.part.text_rec_field;
        const runs = t.runs.items();
        for (runs[0..runs.len -| 1], runs[@min(1, runs.len)..]) |a, b| {
            if (b.start <= a.start) s.ctx.fail("the runs of the text of object {d} start at {d}, then {d}", .{ o.oid, a.start, b.start });
        }
        if (runs.len != 0 and runs[runs.len - 1].start > t.text.len) s.ctx.fail("a run of the text of object {d} starts past its end", .{o.oid});
    }
};

const RunFonts = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,

    pub fn object(s: *RunFonts, o: *const lw.tree.Object) void {
        if (o.kind != .label and o.kind != .part) return;
        const t = o.as.part.text_rec_field;
        const fonts = s.vi.fonts.items.items();
        for (t.runs.items()) |r| {
            const font = r.font orelse {
                s.ctx.fail("a run of the text of object {d} names font {d} of {d}", .{ o.oid, r.font_index, fonts.len });
                continue;
            };
            if (font != &fonts[r.font_index + lw.info.Fonts.predefined]) s.ctx.fail("a run of the text of object {d} names another font than its index", .{o.oid});
        }
    }
};

pub const laws = [_]law.Spec{
    .{ .name = "text_nodes_hold_code", .statement = "every formula node, MATLAB script node and MathScript node stores its code and the numbers of its lines, and every terminal of one the name of its variable; no other object stores any of them", .check = .{ .vi = check(TextNodes, false) } },
    .{ .name = "text_node_variables_in_code", .statement = "the variable of each terminal of a formula or script node is the name the terminal shows, and where it is a word of letters, digits and underscores, a word of the node's code", .check = .{ .vi = check(TextNodeVariables, true) }, .expect = .{ .documents = 1, .violations = 1, .reason = "an output of a formula node whose code does not name its variable" } },
    .{ .name = "text_node_line_numbers", .statement = "the line numbers of a formula or script node are a zero byte, or the numbers of the lines of its code from 1, each followed by a line feed", .check = .{ .vi = check(TextNodeLines, true) } },
    .{ .name = "runs_name_fonts", .statement = "every font run names one of the document's fonts, never a predefined one: the font its index names among those after the predefined", .check = .{ .vi = check(RunFonts, false) } },
    .{ .name = "node_terminals_owned", .statement = "every terminal a node lists names that node and its place in the list", .check = .{ .vi = check(NodeTerminals, true) } },
    .{ .name = "call_library_type_cells_narrow", .statement = "a call of a shared library is 40 pixels wide, its border included, exactly where its obj_flags say it shows the types of its parameters", .check = .{ .vi = check(CallCells, true) } },
    .{ .name = "border_nodes_in_place", .statement = "every border node is held by the frame of an In Place Element structure", .check = .{ .vi = check(BorderNodes, true) } },
    .{ .name = "border_node_pairs_join_border_nodes", .statement = "every border node names a border node pair of which it is the left or the right side, and every border node pair is held by an In Place Element structure and names as its two sides border nodes of one class held by that structure's frames", .check = .{ .vi = check(Pairs, true) } },
    .{ .name = "variable_terminals_directed", .statement = "every local or global variable node has one terminal; where a wire meets it, the terminal is the wire's source exactly where it is a source, the node reading its variable into every other end of the wire, each a sink, and where it is a sink the node writes the variable", .check = .{ .vi = check(VariableTerminals, true) } },
    .{ .name = "variables_global_by_link", .statement = "a variable node that links to anything links to the VI that holds its variable as a VI it uses: a global variable, drawn with a globe; one that links to nothing is a local variable, drawn with a house", .check = .{ .vi = check(VariableScopes, true) } },
    .{ .name = "event_sources_typed", .statement = "every Register For Events node whose output is an event registration refnum registers one event through each of its terminals that take events, in their order, and each event names as its source the place in the VI's list of types of the type of its terminal", .check = .{ .vi = check(EventSources, true) } },
    .{ .name = "vi_server_references_typed", .statement = "every VI Server Reference has one terminal, a source whose part is a control refnum; the reference refers to a control or pane of its front panel exactly when the VI Server class of the refnum is neither that of the VI nor that of the application", .check = .{ .vi = check(ViServerReferences, true) }, .expect = .{ .documents = 3, .violations = 3, .reason = "references in the facade VI of an XControl, of a class that is neither, that refer to no control; what they refer to is not established" } },
    .{ .name = "vi_server_class_names", .statement = "a property or invoke node of a document saved in the US region that shows long names, whose reference is a control refnum of a built-in class, stores as the name of its class the name `catalog.vi_server_classes` gives the refnum's class, followed by \" (strict)\" where the refnum is strictly typed", .check = .{ .vi = classNames } },
    .{ .name = "subdiagram_labels", .statement = "a label among the objects of a frame is a free label, of part_role 0, or the label of the frame's subdiagram, of part_role subdiagram_label; a frame holds at most one subdiagram label, and only a frame of a structure does", .check = .{ .vi = check(SubdiagramLabels, true) } },
    .{ .name = "array_constant_cells", .statement = "an array under a constant whose element has an area has a decoration that holds the element's area and is a whole number of it wide and tall, the cells in which it shows its elements", .check = .{ .vi = check(ArrayCells, true) }, .expect = .{ .documents = 1, .violations = 1, .reason = "an array none of whose decorations holding its element is a whole number of it wide and tall; how it lays out its cells is not established" } },
    .{ .name = "tree_controls", .statement = "an object of class tree_control is the control of an object of a front panel or of a refnum, which is of VI Server class TreeControl, or a part of a graph", .check = .{ .vi = check(TreeControls, false) } },
    .{ .name = "nodes_in_their_frames", .statement = "every node of a block diagram names as its frame the nearest frame that holds it", .check = .{ .vi = check(NodeFrames, true) } },
    .{ .name = "terminals_have_nodes", .statement = "every terminal of a block diagram has a node, which is a node or the terminal itself, and lies in a frame", .check = .{ .vi = check(TerminalNodes, true) } },
    .{ .name = "wire_ends_owned", .statement = "every end of a wire names that wire, so no terminal ends two wires, and the source of a wire is one of its ends", .check = .{ .vi = check(WireEnds, true) } },
    .{ .name = "wires_have_one_source", .statement = "every wire that LabVIEW does not record as broken has exactly one end that is no sink, as `TerminalHolder.Direction` says", .check = .{ .vi = check(OneSource, true) }, .expect = .{ .documents = 1, .violations = 2, .reason = "wires whose two ends are both sinks while their signal_state says neither broken nor loose_end; the cause is not established" } },
    .{ .name = "wire_states", .statement = "a wire whose signal_state says broken sets no bit 0 and was last drawn as of no type, and one says loose_end exactly where the wire joins fewer than two terminals or its route has more ends than the terminals it joins, where the route is walked", .check = .{ .vi = check(WireStates, true) }, .expect = .{ .documents = 1, .violations = 4, .reason = "wires that say loose_end but join two terminals along a route of two ends, last drawn as of no type; what leaves them loose is not established" } },
    .{ .name = "indexers_typed_by_element", .statement = "the indexer of every tunnel that indexes an array has the type of what one iteration takes of it: of one dimension its element, a string element's indexer possibly a substring, else an array of one dimension fewer or a sub-array", .check = .{ .vi = check(Indexers, true) } },
    .{ .name = "in_place_pairs_named", .statement = "every pair an In Place Element structure of one frame lists names two border nodes of its frame of one class, and every node of its frame that names a border_node_pair is named by exactly one pair", .check = .{ .vi = check(InPlacePairs, true) } },
    .{ .name = "in_place_pairs_match", .statement = "of every pair of border nodes of class 0x150 of an In Place Element structure, each node has one terminal of the value its dco_agg_ref names, which has a terminal outside the structure, and its other terminals are elements inside it alone; both have as many elements; outside the left node the value terminal is a sink and its elements are sources, outside the right node the value terminal is a source and its elements are sinks", .check = .{ .vi = check(InPlaceRoles, true) } },
    .{ .name = "call_library_paths_flattened", .statement = "the path of every call of a shared library that holds bytes holds a path whole in LabVIEW's flattened form, which names its library", .check = .{ .vi = check(LibraryPaths, true) } },
    .{ .name = "nets_rooted", .statement = "every wire with a source has a net, a wire that is its own net, and, in a document whose heaps name the types of their objects, a type", .check = .{ .vi = check(Nets, true) } },
    .{ .name = "structure_frames_owned", .statement = "the frames of a structure are its own, each at its place, and the frames it shows and defaults to are its own", .check = .{ .vi = check(Frames, true) } },
    .{ .name = "frame_source_nodes", .statement = "the source_nodes of a frame begin with a source node it holds as its own; each after it is a node that the frame holds as its own there, or one its objects hold or a frame of a flat sequence its objects hold, to which it refers", .check = .{ .vi = check(SourceNodes, true) } },
    .{ .name = "event_labels_name_shown_frames", .statement = "the selector label of an event structure names, by the index in brackets that opens it, the frame the structure shows: the one its d_idx, the high bit aside, names counting around its frames from the first", .check = .{ .vi = check(EventLabels, true) }, .expect = .{ .documents = 2, .violations = 2, .reason = "a label a snippet keeps from another frame, whose picture shows the frame d_idx names; and a heap in the split form, whose d_idx is not established" } },
    .{ .name = "shown_frames_named", .statement = "the d_idx of a structure with frames, its high bit aside, names one of them", .check = .{ .vi = check(Shown, true) }, .expect = .{ .documents = 47, .violations = 137, .reason = "structures of snippets whose d_idx names a frame they do not hold; and structures of heaps in the split form, whose d_idx names no frame they hold, often one past their td_offset: what it names in that form is not established" } },
    .{ .name = "top_frames_are_diagrams", .statement = "the root of every block diagram is an object of class root whose root is a frame", .check = .{ .vi = topFrames } },
    .{ .name = "case_frames_reachable", .statement = "a case structure holds its ranges in select_range_list or select_range_list_2, never both; every range names one of its frames and, of a selector of strings, strings of its list; where it has ranges, every frame has some or is the default", .check = .{ .vi = check(CaseRanges, true) } },
    .{ .name = "case_ranges_of_wide_selectors", .statement = "a case structure of heaps in the whole form stores select_range_list_2, decoded or in rest, exactly when its selector is of a 64-bit integer type", .check = .{ .vi = check(WideSelectors, true) } },
    .{ .name = "case_range_counts_stated", .statement = "the select_n_right_type of a case structure counts its ranges, of select_range_list or of select_range_list_2", .check = .{ .vi = check(RangeCounts, true) }, .expect = .{ .documents = 3, .violations = 3, .reason = "case structures whose select_range_list_2 stays in rest, its first two fields bytes, not decoded" } },
    .{ .name = "shift_registers_paired", .statement = "every terminal of a shift register pairs with a terminal of the other side in its frame, and the left one a right one pairs with pairs back", .check = .{ .vi = check(ShiftPairs, true) } },
    .{ .name = "calls_link", .statement = "every call of a subVI names the link of the block diagram whose users name it or an object under it, one link of the kind its class prefers", .check = .{ .vi = callsLink }, .expect = .{ .documents = 5, .violations = 5, .reason = "class method calls (class 0x124) of templates that no link's users name" } },
    .{ .name = "panel_terminals_stand_for_controls", .statement = "every panel terminal names a DCO of the front panel, for which it alone stands", .check = .{ .vi = check(PanelTerminals, true) } },
    .{ .name = "panel_terminals_named_by_controls", .statement = "the label of a panel terminal holds no text of its own: it shows the label of the control the terminal stands for, which names the terminal", .check = .{ .vi = check(PanelNames, true) } },
    .{ .name = "terminal_holders_flag_icons_and_loop_tunnels", .statement = "a terminal holder sets view_as_icon exactly where it is a panel terminal whose bounds are 38 by 38, the square of a control's icon, and loop_tunnel exactly where the part it holds is a loop tunnel", .check = .{ .vi = check(HolderFlags, true) } },
    .{ .name = "unknown_27_on_unwired_tags", .statement = "a terminal holder sets `unknown_27` only where it is an unwired terminal of the reference of a property node, a tag", .check = .{ .vi = check(UnwiredTags, true) } },
    .{ .name = "node_rows_of_expanded_nodes", .statement = "a label that sets in_node is the label of its node and lies inside the node's area; a terminal holder sets node_row only where it is a terminal of a node whose label sets in_node or is hidden, and a node row is exactly as wide as its node", .check = .{ .vi = check(NodeRows, true) } },
    .{ .name = "label_roles", .statement = "a control has at most one label (part_role 16), and where it has a caption (part_role 82) too the caption comes first", .check = .{ .vi = check(ControlLabels, false) } },
    .{ .name = "by_name_directions", .statement = "a Bundle By Name node (class 0x63) that unbundles has exactly one sink, and one that does not exactly one source", .check = .{ .vi = check(ByName, true) } },
    .{ .name = "indexers_flag_their_tunnels", .statement = "the indexer of a tunnel is a terminal whose obj_flags set no bit but 0, 22 and 24, and bits 0 and 24 exactly where the tunnel's set indicator and bit 24", .check = .{ .vi = check(IndexerFlags, true) } },
    .{ .name = "tunnels_index_by_type", .statement = "a tunnel whose type is indexing, or whose obj_flags set bit 22 or 24, has an indexer; bit 24 is set only on a tunnel that indexes; and a tunnel that indexes by bit 22 without storing a type lies only in a file of LabVIEW 11 or earlier", .check = .{ .vi = check(TunnelTypes, true) } },
    .{ .name = "input_indicator_terminals", .statement = "a terminal whose obj_flags hold input and the obj_flags of the part it owns indicator has no wire and is a source", .check = .{ .vi = check(InputIndicators, true) } },
    .{ .name = "pre100_unstored_constants_zero", .statement = "in a file before LabVIEW 10.0, a constant that holds a default_data and whose td_offset names an entry of the data space of id 0 of bit_11 that holds no value holds zero there", .check = .{ .vi = unstoredDefaults }, .expect = .{ .documents = 1, .violations = 1, .reason = "a variant constant whose default_data holds bytes that are not all zero; whether they are the flattened empty variant is not known" } },
    .{ .name = "terminals_named", .statement = "in a document whose heap types are decoded and whose heaps are in the whole form, every terminal of a by-name terminal, a property terminal or an XNode terminal has a name", .check = .{ .vi = check(Names, true) }, .expect = .{ .documents = 90, .violations = 294, .reason = "terminals of By Name nodes for which neither the type of their part nor the member of the cluster of the node's first terminal has a label, and property terminals whose first property has no name or that list none" } },
    .{ .name = "text_records_decoded", .statement = "no TRec resource of a VI or a control stays undecoded: each is a text record an object of the front panel or of the block diagram names", .check = .{ .vi = textRecordsDecoded }, .expect = .{ .documents = 1, .violations = 1499, .reason = "a file of LabVIEW 7.0 whose front panel and block diagram are not decoded, so no object names its text records" } },
    .{ .name = "text_records_named", .statement = "every label or part that names a text record by number names one the document holds", .check = .{ .vi = check(TextRecords, false) } },
    .{ .name = "text_runs_ascend", .statement = "the font runs of a text start in ascending order, none past the text's end", .check = .{ .vi = check(RunsAscend, false) }, .expect = .{ .documents = 9, .violations = 11, .reason = "texts with a run that starts past their end; the cause is not established" } },
};
