const std = @import("std");
const rows = @import("rows.zig");
const graph = @import("graph.zig");
const types = @import("types.zig");
const wires = @import("wires.zig");
const Ctx = graph.Ctx;
const Code = types.Code;
const Shape = types.Shape;
const none = rows.none;

const typedef_depth = 8;
const parent_steps = 2;

pub const class_instance: u32 = @backingInt(types.RefnumKind.class_instance);

pub const Types = struct {
    types: []const rows.Type,
    pools: []const rows.TypePool,
    words: []const rows.Word,
    texts: []const rows.Text,
    pool: []const u8,

    pub fn of(c: *const Ctx) Types {
        return .{ .types = c.doc.get(.type), .pools = c.doc.get(.type_pool), .words = c.doc.get(.word), .texts = c.doc.get(.text), .pool = c.pool };
    }

    fn bytes(t: *const Types, s: rows.Span) []const u8 {
        return t.pool[s.at..][0..s.len];
    }

    fn label(t: *const Types, start: u32) []const u8 {
        var row = start;
        for (0..typedef_depth) |_| {
            if (!t.valid(row)) return &.{};
            if (t.types[row].has_label != 0) return t.bytes(t.types[row].label);
            if (!t.isTypedef(row)) return &.{};
            row = t.types[row].b;
        }
        return &.{};
    }

    fn sameTexts(t: *const Types, a: u32, b: u32) bool {
        const x = t.types[a];
        const y = t.types[b];
        if (x.texts_count != y.texts_count) return false;
        for (0..x.texts_count) |i| {
            if (!std.mem.eql(u8, t.bytes(t.texts[x.texts_first + i].text), t.bytes(t.texts[y.texts_first + i].text))) return false;
        }
        return true;
    }

    fn indexed(t: *const Types, row: u32, index: u32) u32 {
        for (t.pools) |p| {
            if (row < p.types_first or row >= p.types_first + p.types_count + p.nested_count) continue;
            return if (index < p.types_count) p.types_first + index else none;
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
        const xs = t.words[t.types[x].words_first..][0..t.types[x].words_count];
        const ys = t.words[t.types[y].words_first..][0..t.types[y].words_count];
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
        return t.code(a) != @backingInt(Code.cluster) or t.sameMembers(a, b);
    }

    fn sameShape(t: *const Types, a: u32, b: u32) bool {
        return a == b or t.membersAgree(a, b, false);
    }

    fn valid(t: *const Types, row: u32) bool {
        return row != none and row < t.types.len;
    }

    fn code(t: *const Types, row: u32) u8 {
        return t.types[row].code;
    }

    fn isTypedef(t: *const Types, row: u32) bool {
        const x = t.types[row];
        return x.code == @backingInt(Code.type_def) and x.shape == @backingInt(Shape.typedef);
    }

    fn levelOf(t: *const Types, row: u32, array: bool) u32 {
        return if (array) t.element(row) else row;
    }

    pub fn isArray(t: *const Types, row: u32) bool {
        return t.valid(row) and t.types[row].shape == @backingInt(Shape.array);
    }

    pub fn dims(t: *const Types, row: u32) u32 {
        return t.types[row].words_count;
    }

    pub fn element(t: *const Types, row: u32) u32 {
        if (!t.isArray(row)) return none;
        const index = t.types[row].a;
        for (t.pools) |p| {
            if (row < p.types_first or row >= p.types_first + p.types_count + p.nested_count) continue;
            return if (index < p.types_count) p.types_first + index else none;
        }
        return none;
    }

    pub fn says(t: *const Types, start: u32) bool {
        const base = t.through(start);
        return base != none and t.types[base].code != @backingInt(Code.void_type);
    }

    pub fn through(t: *const Types, start: u32) u32 {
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
            if (t.code(row) == @backingInt(Code.cluster)) return row;
            if (!t.isTypedef(row)) return none;
            row = t.types[row].b;
        }
        return none;
    }

    pub fn errorCluster(t: *const Types, row: u32) bool {
        const base = t.clusterBase(row);
        if (base == none) return false;
        const members = t.words[t.types[base].words_first..][0..t.types[base].words_count];
        const shape = [_]Code{ .boolean, .i32, .string };
        if (members.len != shape.len) return false;
        for (members, shape) |m, want| {
            const p = t.indexed(base, m.value);
            if (p == none or t.code(p) != @backingInt(want)) return false;
        }
        return true;
    }

    fn isRefnum(t: *const Types, row: u32) bool {
        return t.valid(row) and t.code(row) == @backingInt(Code.refnum);
    }

    fn namesClass(t: *const Types, row: u32) bool {
        return t.isRefnum(row) and t.types[row].a == class_instance and t.types[row].texts_count != 0;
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

    fn add(e: *Ends, row: u32) void {
        if (row == none or e.n == e.list.len) return;
        for (e.list[0..e.n]) |x| if (x == row) return;
        e.list[e.n] = row;
        e.n += 1;
    }

    fn slice(e: *const Ends) []const u32 {
        return e.list[0..e.n];
    }
};

fn typeOf(c: *const Ctx, row: u32) u32 {
    return if (row == none) none else c.objects[row].type;
}

fn cluster(c: *const Ctx, t: *const Types, end: u32, array: bool) u32 {
    var row = end;
    for (0..parent_steps) |step| {
        if (row == none) return none;
        const own = if (step == 0) c.endType(row) else typeOf(c, row);
        const level = if (array) t.element(own) else own;
        if (t.clusterBase(level) != none) return if (array) own else level;
        if (!array and step == 0 and t.isArray(own) and t.dims(own) == 1) {
            const e = t.element(own);
            if (t.clusterBase(e) != none) return e;
        }
        row = c.parent(row);
    }
    return none;
}

fn partsDims(c: *const Ctx, t: *const Types, ends: []const u32) ?u32 {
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

fn classOf(c: *const Ctx, t: *const Types, e: u32, array: bool) ?struct { own: u32, class: u32 } {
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

fn refnum(c: *const Ctx, t: *const Types, ends: []const u32, recorded: ?u32) Reading {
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

fn refnumDimsRow(c: *const Ctx, t: *const Types, ends: []const u32, recorded: ?u32, d: ?u32) u32 {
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

fn scalar(c: *const Ctx, t: *const Types, ends: []const u32) Reading {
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

fn matching(c: *const Ctx, t: *const Types, ends: []const u32, code: u8, array: bool) u32 {
    for (ends) |e| {
        const own = c.endType(e);
        const base = t.through(if (array) t.element(own) else own);
        if (base != none and t.code(base) == code) return own;
    }
    return none;
}

pub const Reading = struct { type: u32 = none, disagree: bool = false };

pub fn wireType(c: *const Ctx, t: *const Types, wire: rows.Wire, ends: []const rows.WireEnd) Reading {
    if (wire.known & wires.Known.type_code == 0) return .{};
    var order: Ends = .{};
    if (wire.source != none) order.add(ends[wire.source - wire.ends_first].object);
    for (ends) |e| order.add(e.object);
    return read(c, t, wire, order.slice());
}

pub fn endType(c: *const Ctx, t: *const Types, wire: rows.Wire, end: rows.WireEnd) u32 {
    if (wire.known & wires.Known.type_code == 0 or end.object == none) return none;
    return read(c, t, wire, &.{end.object}).type;
}

fn read(c: *const Ctx, t: *const Types, wire: rows.Wire, list: []const u32) Reading {
    const recorded: ?u32 = if (wire.known & wires.Known.dimensions != 0) wire.dimensions else null;
    const array = (recorded orelse 0) > 0;
    const code: Code = @fromBackingInt(wire.type_code);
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
        else => return .{ .type = matching(c, t, list, wire.type_code, array) },
    }
}
