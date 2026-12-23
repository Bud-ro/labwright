//! DRAFT: Reads the type that a wire carries, and the type at each of its ends, from the type code the wire
//! records and the types of the objects at its ends.

const lw = @import("../../labwright_rsrc.zig");
const ObjectGraph = @import("../ObjectGraph.zig");
const std = @import("std");
const storage = @import("../../storage.zig");
const types = @import("../../section/types.zig");
const wires = @import("../wires.zig");
const Code = types.Code;
const none = lw.schema.none;

const typedef_depth = types.typedef_depth;
const parent_steps = 2;

const class_instance: u32 = @backingInt(types.RefnumKind.class_instance);

pub const Types = struct {
    types: []const lw.Type,
    pools: []const lw.TypePool,
    words: []const lw.Word,
    texts: []const lw.Text,
    pool: []const u8,

    pub fn of(c: *const ObjectGraph) Types {
        return .{ .types = storage.held(c.doc, lw.Type), .pools = storage.held(c.doc, lw.TypePool), .words = storage.held(c.doc, lw.Word), .texts = storage.held(c.doc, lw.Text), .pool = c.pool };
    }

    fn bytes(t: *const Types, s: lw.fields.Span.Text) []const u8 {
        return t.pool[s.at..][0..s.len];
    }

    fn label(t: *const Types, start: u32) []const u8 {
        var row = start;
        for (0..typedef_depth) |_| {
            if (!t.valid(row)) return &.{};
            if (t.types[row].has_label.set) return t.bytes(t.types[row].label);
            if (!t.isTypedef(row)) return &.{};
            row = t.types[row].b;
        }
        return &.{};
    }

    fn sameTexts(t: *const Types, a: u32, b: u32) bool {
        const x = t.types[a];
        const y = t.types[b];
        if (x.texts.count != y.texts.count) return false;
        for (x.texts.slice(t.texts), y.texts.slice(t.texts)) |p, q| {
            if (!std.mem.eql(u8, t.bytes(p.text), t.bytes(q.text))) return false;
        }
        return true;
    }

    fn indexed(t: *const Types, row: u32, index: u32) u32 {
        for (t.pools) |p| {
            const first = p.types.first.index();
            if (row < first or row >= first + p.types.count + p.nested_count) continue;
            return if (index < p.types.count) first + index else none;
        }
        return none;
    }

    fn sameMembers(t: *const Types, a: u32, b: u32) bool {
        return t.membersAgree(a, b, true);
    }

    fn membersAgree(t: *const Types, a: u32, b: u32, labels: bool) bool {
        const x = t.clusterBase(a);
        const y = t.clusterBase(b);
        if (x == none or y == none) return x == y;
        const xs = t.types[x].words.slice(t.words);
        const ys = t.types[y].words.slice(t.words);
        if (xs.len != ys.len) return false;
        for (xs, ys) |mx, my| {
            const p = t.indexed(x, mx.value);
            const q = t.indexed(y, my.value);
            if ((p == none) != (q == none)) return false;
            if (p == none) continue;
            if (t.code(p) != t.code(q)) return false;
            if (labels and !std.mem.eql(u8, t.label(p), t.label(q))) return false;
        }
        return true;
    }

    fn sameDescriptor(t: *const Types, a: u32, b: u32) bool {
        if (a == b) return true;
        if (t.code(a) != t.code(b) or !std.mem.eql(u8, t.label(a), t.label(b))) return false;
        return t.code(a) != .cluster or t.sameMembers(a, b);
    }

    fn sameShape(t: *const Types, a: u32, b: u32) bool {
        return a == b or t.membersAgree(a, b, false);
    }

    fn valid(t: *const Types, row: u32) bool {
        return row != none and row < t.types.len;
    }

    fn code(t: *const Types, row: u32) Code {
        return types.codeOf(t.types[row].code);
    }

    fn isTypedef(t: *const Types, row: u32) bool {
        return t.code(row) == .typedef and t.types[row].shape == .typedef;
    }

    fn levelOf(t: *const Types, row: u32, array: bool) u32 {
        return if (array) t.element(row) else row;
    }

    fn isArray(t: *const Types, row: u32) bool {
        return t.valid(row) and t.types[row].shape == .array;
    }

    fn dims(t: *const Types, row: u32) u32 {
        return t.types[row].words.count;
    }

    fn element(t: *const Types, row: u32) u32 {
        if (!t.isArray(row)) return none;
        return t.indexed(row, t.types[row].a);
    }

    pub fn says(t: *const Types, start: u32) bool {
        const base = t.through(start);
        return base != none and t.code(base) != .void_type;
    }

    fn through(t: *const Types, start: u32) u32 {
        var row = start;
        for (0..typedef_depth) |_| {
            if (!t.valid(row)) return none;
            if (!t.isTypedef(row)) return row;
            row = t.types[row].b;
        }
        return none;
    }

    fn clusterBase(t: *const Types, start: u32) u32 {
        var row = start;
        for (0..typedef_depth) |_| {
            if (!t.valid(row)) return none;
            if (t.code(row) == .cluster) return row;
            if (!t.isTypedef(row)) return none;
            row = t.types[row].b;
        }
        return none;
    }

    pub fn errorCluster(t: *const Types, row: u32) bool {
        const base = t.clusterBase(row);
        if (base == none) return false;
        const members = t.types[base].words.slice(t.words);
        const shape = [_]Code{ .boolean, .i32, .string };
        if (members.len != shape.len) return false;
        for (members, shape) |m, want| {
            const p = t.indexed(base, m.value);
            if (p == none or t.code(p) != want) return false;
        }
        return true;
    }

    fn isRefnum(t: *const Types, row: u32) bool {
        return t.valid(row) and t.code(row) == .refnum;
    }

    fn namesClass(t: *const Types, row: u32) bool {
        return t.isRefnum(row) and t.types[row].a == class_instance and t.types[row].texts.count != 0;
    }

    fn refnumDims(t: *const Types, row: u32) ?u32 {
        const own = t.through(row);
        if (own == none) return null;
        if (t.isRefnum(own)) return 0;
        if (!t.isArray(own)) return null;
        return if (t.isRefnum(t.through(t.element(row)))) t.dims(own) else null;
    }
};

const Ends = struct {
    list: [wires.max_ends]u32 = undefined,
    n: usize = 0,

    fn add(e: *Ends, object: lw.fields.Optional(lw.fields.Ref(lw.Object))) void {
        const row = object.index() orelse return;
        if (e.n == e.list.len) return;
        for (e.list[0..e.n]) |x| if (x == row) return;
        e.list[e.n] = row;
        e.n += 1;
    }

    fn slice(e: *const Ends) []const u32 {
        return e.list[0..e.n];
    }
};

fn typeOf(c: *const ObjectGraph, row: u32) u32 {
    return if (row == none) none else c.typeOf(row);
}

fn cluster(c: *const ObjectGraph, t: *const Types, end: u32, array: bool) u32 {
    var at: ?u32 = if (end == none) null else end;
    for (0..parent_steps) |step| {
        const row = at orelse return none;
        const own = if (step == 0) c.endType(row) else c.typeOf(row);
        const level = if (array) t.element(own) else own;
        if (t.clusterBase(level) != none) return if (array) own else level;
        if (!array and step == 0 and t.isArray(own) and t.dims(own) == 1) {
            const e = t.element(own);
            if (t.clusterBase(e) != none) return e;
        }
        at = c.parent(row);
    }
    return none;
}

fn partsDims(c: *const ObjectGraph, t: *const Types, ends: []const u32) ?u32 {
    var answer: ?u32 = null;
    for (ends) |e| {
        var it = c.children(e);
        while (it.next()) |part| {
            const d = t.refnumDims(typeOf(c, part)) orelse continue;
            if (answer) |a| if (a != d) return null;
            answer = d;
        }
    }
    if (answer != null) return answer;
    for (ends) |e| if (t.refnumDims(c.endType(e)) == 0) return 0;
    return null;
}

fn classOf(c: *const ObjectGraph, t: *const Types, e: u32, array: bool) ?struct { own: u32, class: u32 } {
    var row = e;
    var it = c.children(e);
    while (row != none) : (row = it.next() orelse none) {
        const own = typeOf(c, row);
        const level = if (array) (if (t.element(own) != none) t.element(own) else own) else own;
        const class = t.through(level);
        if (t.namesClass(class)) return .{ .own = own, .class = class };
    }
    return null;
}

fn refnum(c: *const ObjectGraph, t: *const Types, ends: []const u32, recorded: ?u32) Reading {
    const d = recorded orelse partsDims(c, t, ends);
    const array = (d orelse 0) > 0;
    var first: ?@TypeOf(classOf(c, t, 0, false).?) = null;
    var disagree = false;
    for (ends) |e| {
        const found = classOf(c, t, e, array) orelse continue;
        if (first) |f| {
            if (!t.sameTexts(f.class, found.class)) disagree = true;
        } else first = found;
    }
    if (first) |f| return .{ .type = f.own, .disagree = disagree };
    return .{ .type = refnumDimsRow(c, t, ends, recorded, d) };
}

fn refnumDimsRow(c: *const ObjectGraph, t: *const Types, ends: []const u32, recorded: ?u32, d: ?u32) u32 {
    const dims = d orelse return none;
    if (recorded == null) {
        for (ends) |e| {
            var it = c.children(e);
            while (it.next()) |part| if (t.refnumDims(typeOf(c, part)) == dims) return typeOf(c, part);
        }
    }
    for (ends) |e| if (t.refnumDims(c.endType(e)) == dims) return c.endType(e);
    return none;
}

fn scalar(c: *const ObjectGraph, t: *const Types, ends: []const u32) Reading {
    var out: Reading = .{};
    var first: u32 = none;
    for (ends) |e| {
        const own = c.endType(e);
        const base = t.through(own);
        if (base == none or t.isArray(base) or !t.says(base)) continue;
        if (first == none) {
            first = base;
            out.type = own;
        } else if (!t.sameDescriptor(first, base)) out.disagree = true;
    }
    return out;
}

fn matching(c: *const ObjectGraph, t: *const Types, ends: []const u32, code: Code, array: bool) u32 {
    for (ends) |e| {
        const own = c.endType(e);
        const base = t.through(if (array) t.element(own) else own);
        if (base != none and t.code(base) == code) return own;
    }
    return none;
}

const Reading = struct { type: u32 = none, disagree: bool = false };

pub fn wireType(c: *const ObjectGraph, t: *const Types, wire: lw.Wire, ends: []const lw.WireEnd) Reading {
    if (!wire.flags.has_type_code) return .{};
    var order: Ends = .{};
    if (wire.source.index()) |source| order.add(ends[source - wire.ends.first.index()].object);
    for (ends) |e| order.add(e.object);
    return read(c, t, wire, order.slice());
}

pub fn endType(c: *const ObjectGraph, t: *const Types, wire: lw.Wire, end: lw.WireEnd) u32 {
    const object = end.object.index() orelse return none;
    if (!wire.flags.has_type_code) return none;
    return read(c, t, wire, &.{object}).type;
}

fn read(c: *const ObjectGraph, t: *const Types, wire: lw.Wire, list: []const u32) Reading {
    const recorded: ?u32 = if (wire.flags.has_dimensions) wire.dimensions else null;
    const array = (recorded orelse 0) > 0;
    const code = types.codeOf(wire.type_code);
    switch (code) {
        .cluster, .cluster_variant => {
            var out: Reading = .{};
            for (list) |e| {
                const r = cluster(c, t, e, array);
                if (r == none) continue;
                if (out.type == none) {
                    out.type = r;
                } else if (!t.sameShape(t.levelOf(out.type, array), t.levelOf(r, array))) out.disagree = true;
            }
            return out;
        },
        .refnum, .typed_refnum => return refnum(c, t, list, recorded),
        .untyped => return scalar(c, t, list),
        else => return .{ .type = matching(c, t, list, code, array) },
    }
}
