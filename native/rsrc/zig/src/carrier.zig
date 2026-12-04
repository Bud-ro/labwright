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

    pub fn of(c: *const Ctx) Types {
        return .{ .types = c.doc.get(.type), .pools = c.doc.get(.type_pool) };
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
        const own = typeOf(c, row);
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
    for (ends) |e| if (t.refnumDims(typeOf(c, e)) == 0) return 0;
    return null;
}

fn refnum(c: *const Ctx, t: *const Types, ends: []const u32, recorded: ?u32) u32 {
    const d = recorded orelse partsDims(c, t, ends);
    const array = (d orelse 0) > 0;
    for (ends) |e| {
        var row = e;
        var it = c.children(e);
        while (row != none) : (row = it.next() orelse none) {
            const own = typeOf(c, row);
            const level = if (array) (if (t.element(own) != none) t.element(own) else own) else own;
            if (t.namesClass(t.through(level))) return own;
        }
    }
    const dims = d orelse return none;
    if (recorded == null) {
        for (ends) |e| {
            var it = c.children(e);
            while (it.next()) |part| if (t.refnumDims(typeOf(c, part)) == dims) return typeOf(c, part);
        }
    }
    for (ends) |e| if (t.refnumDims(typeOf(c, e)) == dims) return typeOf(c, e);
    return none;
}

fn scalar(c: *const Ctx, t: *const Types, ends: []const u32) u32 {
    for (ends) |e| {
        const own = typeOf(c, e);
        const base = t.through(own);
        if (base != none and !t.isArray(base)) return own;
    }
    return none;
}

fn matching(c: *const Ctx, t: *const Types, ends: []const u32, code: u8, array: bool) u32 {
    for (ends) |e| {
        const own = typeOf(c, e);
        const base = t.through(if (array) t.element(own) else own);
        if (base != none and t.code(base) == code) return own;
    }
    return none;
}

pub fn wireType(c: *const Ctx, t: *const Types, wire: rows.Wire, ends: []const rows.WireEnd) u32 {
    if (wire.known & wires.Known.type_code == 0) return none;
    var order: Ends = .{};
    if (wire.source != none) order.add(ends[wire.source - wire.ends_first].object);
    for (ends) |e| order.add(e.object);
    const list = order.slice();
    const recorded: ?u32 = if (wire.known & wires.Known.dimensions != 0) wire.dimensions else null;
    const array = (recorded orelse 0) > 0;
    const code: Code = @fromBackingInt(wire.type_code);
    switch (code) {
        .cluster, .cluster_variant => {
            for (list) |e| {
                const r = cluster(c, t, e, array);
                if (r != none) return r;
            }
            return none;
        },
        .refnum, .typed_refnum => return refnum(c, t, list, recorded),
        .untyped => return scalar(c, t, list),
        else => return matching(c, t, list, wire.type_code, array),
    }
}
