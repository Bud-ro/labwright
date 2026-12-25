//! DRAFT: Builds `constant` and `derived_word`: the value of each diagram constant and of each control's
//! default, read by its type, then the elements and members of both.

const be16 = @import("../section/bytes.zig").be16;
const be32 = @import("../section/bytes.zig").be32;
const cat = @import("../catalog/classes.zig");
const declarations = @import("../declarations.zig");
const lw = @import("../labwright_rsrc.zig");
const ObjectGraph = @import("ObjectGraph.zig");
const paths = @import("paths.zig");
const schema = @import("../schema.zig");
const std = @import("std");
const type_view = @import("type_view.zig");
const types = @import("../section/types.zig");
const BytesSpan = lw.Span(.bytes);
const Ref = lw.Ref;
const Code = types.Code;
const none = schema.none;

const word = 4;
const max_dims = 8;
const max_depth = 64;
const zero_pad = 1;
const boolean_len = 1;
const timestamp_seconds = 8;
const timestamp_len = 16;
const ext_len = 16;
const max_scalar = 8;

const path_magic = types.path_magic;
const path_head = types.path.body_at;
const path_fixed = types.path.body_at + types.path.components_at;

pub const Built = struct {
    rows: []lw.Derived.Constant = &.{},
    constant_of: []u32 = &.{},
    control_defaults: []u32 = &.{},
    dims: []lw.Derived.Word = &.{},
    parts: []lw.Derived.Text = &.{},

    pub fn deinit(o: *Built, gpa: std.mem.Allocator) void {
        gpa.free(o.rows);
        gpa.free(o.dims);
        gpa.free(o.parts);
        gpa.free(o.constant_of);
        gpa.free(o.control_defaults);
    }
};

const Flat = struct {
    bytes: []const u8,
    span: BytesSpan,
    scalar: bool,
    buf: [4]u8 = undefined,
};

fn sizeOf(code: Code) ?usize {
    const s = types.scalarOf(code);
    return switch (s.numeric) {
        .signed, .unsigned => s.width,
        .float => if (s.width <= max_scalar) s.width else null,
        .none, .complex => null,
    };
}

fn fixedSize(all: []const lw.Stored.Type, type_row: u32) ?usize {
    if (type_row >= all.len) return null;
    const code = types.codeOf(all[type_view.resolve(all, type_row)].code);
    if (code == .boolean) return boolean_len;
    return sizeOf(code);
}

fn signedCode(code: Code) bool {
    return types.scalarOf(code).numeric == .signed;
}

const Number = union(enum) { int: i64, float: f64 };

fn numberAt(b: []const u8, code: Code, size: usize) Number {
    if (floating(code) and size == 4) return .{ .float = @as(f32, @bitCast(be32(b, 0))) };
    if (floating(code) and size == 8) return .{ .float = @bitCast(std.mem.readInt(u64, b[0..8], .big)) };
    var v: u64 = 0;
    for (b[0..size]) |x| v = v << 8 | x;
    if (signedCode(code) and size < max_scalar) {
        const shift: u6 = @intCast(64 - 8 * size);
        return .{ .int = @as(i64, @bitCast(v << shift)) >> shift };
    }
    return .{ .int = @bitCast(v) };
}

fn floating(code: Code) bool {
    return types.scalarOf(code).numeric == .float;
}

fn floatAt(b: []const u8) f64 {
    return switch (b.len) {
        4 => @as(f32, @bitCast(be32(b, 0))),
        8 => @bitCast(std.mem.readInt(u64, b[0..8], .big)),
        else => @floatCast(@as(f128, @bitCast(std.mem.readInt(u128, b[0..ext_len], .big)))),
    };
}

fn setNumber(row: *lw.Derived.Constant, n: Number) void {
    switch (n) {
        .int => |v| {
            row.kind = .integer;
            row.integer = v;
        },
        .float => |v| {
            row.kind = .float;
            row.number = v;
        },
    }
}

fn unpad(row: *lw.Derived.Constant, f: Flat) void {
    if (!f.scalar) row.raw.len -= zero_pad;
}

fn sub(f: Flat, at: usize, len: usize) BytesSpan {
    if (!f.scalar) return .{ .at = f.span.at + @as(u32, @intCast(at)), .len = @intCast(len) };
    return .empty;
}

const Builder = struct {
    graph: *const ObjectGraph,
    pools: type_view.Pools,
    rowless: bool = false,
    elements: std.ArrayList(lw.Derived.Constant) = .empty,
    dims: std.ArrayList(lw.Derived.Word) = .empty,
    parts: std.ArrayList(lw.Derived.Text) = .empty,

    const Marks = struct { elements: usize, dims: usize, parts: usize };

    fn marks(b: *const Builder) Marks {
        return .{ .elements = b.elements.items.len, .dims = b.dims.items.len, .parts = b.parts.items.len };
    }

    fn restore(b: *Builder, m: Marks) void {
        b.elements.shrinkRetainingCapacity(m.elements);
        b.dims.shrinkRetainingCapacity(m.dims);
        b.parts.shrinkRetainingCapacity(m.parts);
    }

    fn typed(b: *Builder, row: *lw.Derived.Constant, f: Flat, type_row: u32) error{OutOfMemory}!bool {
        const all = b.graph.doc.stored.types;
        if (type_row >= all.len) return false;
        const code = types.codeOf(all[type_view.resolve(all, type_row)].code);
        const flat = f.bytes;
        if (sizeOf(code)) |size| {
            if (flat.len == 0) return false;
            if (flat.len > size) {
                if (flat.len != size + zero_pad or !std.mem.allEqual(u8, flat, 0)) return false;
                setNumber(row, numberAt(flat, code, size));
                unpad(row, f);
                return true;
            }
            if (flat.len < size and floating(code)) return false;
            setNumber(row, numberAt(flat, if (flat.len < size) .u64 else code, flat.len));
            return true;
        }
        if (try b.whole(row, f, type_row, flat.len)) return true;
        if (flat.len < zero_pad or !std.mem.allEqual(u8, flat, 0)) return false;
        if (!try b.whole(row, f, type_row, flat.len - zero_pad)) return false;
        unpad(row, f);
        return true;
    }

    fn whole(b: *Builder, row: *lw.Derived.Constant, f: Flat, type_row: u32, len: usize) error{OutOfMemory}!bool {
        const saved = row.*;
        const m = b.marks();
        var at: usize = 0;
        if (try b.value(row, f, len, &at, type_row, 0) and at == len) return true;
        b.restore(m);
        row.* = saved;
        return false;
    }

    fn value(b: *Builder, row: *lw.Derived.Constant, f: Flat, end: usize, at: *usize, type_row: u32, depth: u32) error{OutOfMemory}!bool {
        const gpa = b.graph.doc.gpa;
        const all = b.graph.doc.stored.types;
        if (depth > max_depth or type_row >= all.len) return false;
        const r = type_view.resolve(all, type_row);
        const t = all[r];
        const code = types.codeOf(t.code);
        const bytes = f.bytes[0..end];
        if (sizeOf(code)) |size| {
            const v = take(bytes, at, size) orelse return false;
            setNumber(row, numberAt(v, code, size));
            return true;
        }
        const scalar = types.scalarOf(code);
        if (scalar.numeric == .complex) {
            const half = scalar.width / 2;
            const from = at.*;
            const v = take(bytes, at, scalar.width) orelse return false;
            const first = try b.reserve(.none, 2);
            for (0..2) |k| {
                const e = &b.elements.items[first + k];
                e.kind = .float;
                e.number = floatAt(v[k * half ..][0..half]);
                e.raw = .of(sub(f, from + k * half, half));
            }
            row.kind = .complex;
            row.elements = .{ .first = .of(first), .count = 2 };
            return true;
        }
        switch (code) {
            .boolean => {
                const v = take(bytes, at, boolean_len) orelse return false;
                row.kind = .boolean;
                row.integer = v[0];
                return true;
            },
            .string, .tag => return counted(row, f, bytes, at),
            .ext => {
                const v = take(bytes, at, ext_len) orelse return false;
                row.kind = .float;
                row.number = floatAt(v);
                return true;
            },
            .path => {
                if (f.scalar) return false;
                const from = at.*;
                const head = take(bytes, at, path_head) orelse return false;
                if (!std.mem.eql(u8, head[0..path_magic.len], path_magic)) return false;
                const content = be32(head, path_magic.len);
                const body = take(bytes, at, content) orelse return false;
                if (!componentsFill(body)) return false;
                row.kind = .path;
                row.text = .of(sub(f, from + path_head, content));
                try b.pathParts(row);
                return true;
            },
            .array => {
                if (t.shape != .array) return false;
                const dims = t.words.count;
                if (dims < 1 or dims > max_dims) return false;
                const element = b.pools.indexed(r, t.a);
                if (element == none) return false;
                const dims_first = b.dims.items.len;
                var count: u64 = 1;
                for (0..dims) |_| {
                    const d = take(bytes, at, word) orelse return false;
                    const n = be32(d, 0);
                    count = std.math.mul(u64, count, n) catch return false;
                    try b.dims.append(gpa, .{ .value = n });
                }
                if (count > end - at.*) return false;
                row.kind = .array;
                row.dimensions = .{ .first = .of(dims_first), .count = dims };
                row.integer = @intCast(count);
                if (count > lw.Derived.Constant.element_rows_max and depth < max_depth) {
                    if (fixedSize(all, element)) |size| {
                        _ = take(bytes, at, count * size) orelse return false;
                        return true;
                    }
                }
                if (b.rowless) {
                    for (0..@intCast(count)) |_| {
                        const m = b.marks();
                        var e = blank(.none, .wrap(.of(element)));
                        if (!try b.value(&e, f, end, at, element, depth + 1)) return false;
                        b.restore(m);
                    }
                    return true;
                }
                const first = try b.reserve(.wrap(.of(element)), @intCast(count));
                for (0..@intCast(count)) |k| if (!try b.part(f, end, at, element, first + k, depth)) return false;
                row.elements = .{ .first = .of(first), .count = @intCast(count) };
                return true;
            },
            .cluster => {
                if (t.shape != .cluster) return false;
                const members = t.words.get(b.graph.doc.stored.words) orelse return false;
                const first = try b.reserve(.none, members.len);
                for (members, 0..) |w, k| {
                    const member = b.pools.indexed(r, w.value);
                    if (member == none) return false;
                    b.elements.items[first + k].type = .wrap(.of(member));
                    if (!try b.part(f, end, at, member, first + k, depth)) return false;
                }
                row.kind = .cluster;
                row.elements = .{ .first = .of(first), .count = @intCast(members.len) };
                return true;
            },
            .measure_data => {
                if (t.a != @backingInt(types.MeasureFlavor.time_stamp)) return false;
                const v = take(bytes, at, timestamp_len) orelse return false;
                row.kind = .timestamp;
                row.integer = std.mem.readInt(i64, v[0..timestamp_seconds], .big);
                row.fraction = std.mem.readInt(u64, v[timestamp_seconds..][0..timestamp_seconds], .big);
                return true;
            },
            .refnum => {
                const kind: types.RefnumKind = @fromBackingInt(@as(u16, @truncate(t.a)));
                if (kind == .visa or kind == .ivi or kind == .user_defined_tag) return counted(row, f, bytes, at);
                if (!kind.flattensAsWord()) return false;
                const v = take(bytes, at, word) orelse return false;
                row.kind = .refnum;
                row.integer = be32(v, 0);
                return true;
            },
            else => return false,
        }
    }

    fn reserve(b: *Builder, ty: Ref(lw.Stored.Type).Optional, count: usize) error{OutOfMemory}!usize {
        const gpa = b.graph.doc.gpa;
        const first = b.elements.items.len;
        try b.elements.appendNTimes(gpa, blank(.none, ty), count);
        return first;
    }

    fn part(b: *Builder, f: Flat, end: usize, at: *usize, type_row: u32, slot: usize, depth: u32) error{OutOfMemory}!bool {
        var e = b.elements.items[slot];
        e.type = .wrap(.of(type_row));
        const from = at.*;
        if (!try b.value(&e, f, end, at, type_row, depth + 1)) return false;
        e.raw = .of(sub(f, from, at.* - from));
        b.elements.items[slot] = e;
        return true;
    }

    fn pathParts(b: *Builder, row: *lw.Derived.Constant) error{OutOfMemory}!void {
        const gpa = b.graph.doc.gpa;
        if (row.text.len == 0) return;
        const first: u32 = @intCast(b.parts.items.len);
        const base = try paths.decode(gpa, b.graph.pool[row.text.at..][0..row.text.len], row.text.at, &b.parts);
        row.path_components = .{ .first = .of(first), .count = @as(u32, @intCast(b.parts.items.len)) - first };
        row.path_base = base;
    }
};

fn counted(row: *lw.Derived.Constant, f: Flat, bytes: []const u8, at: *usize) bool {
    const head = take(bytes, at, word) orelse return false;
    const len = be32(head, 0);
    const from = at.*;
    _ = take(bytes, at, len) orelse return false;
    row.kind = .text;
    row.text = .of(sub(f, from, len));
    return true;
}

fn take(bytes: []const u8, at: *usize, len: u64) ?[]const u8 {
    if (at.* > bytes.len or len > bytes.len - at.*) return null;
    const out = bytes[at.*..][0..@intCast(len)];
    at.* += @intCast(len);
    return out;
}

fn componentsFill(body: []const u8) bool {
    if (body.len < types.path.components_at) return false;
    const count = be16(body, types.path.count_at);
    var at: usize = types.path.components_at;
    for (0..count) |_| {
        if (at >= body.len) return false;
        at += 1 + @as(usize, body[at]);
    }
    return at == body.len;
}

fn blank(object: Ref(lw.Derived.Object).Optional, ty: Ref(lw.Stored.Type).Optional) lw.Derived.Constant {
    return declarations.row(lw.Derived.Constant, .{ .object = object, .type = ty, .path_base = .none });
}

pub fn pathBody(bytes: []const u8) ?BytesSpan {
    if (bytes.len < path_fixed or !std.mem.eql(u8, bytes[0..path_magic.len], path_magic)) return null;
    const content = be32(bytes, types.path.length_at);
    const end: usize = @intCast(@min(path_head + @as(u64, content), bytes.len));
    const count = be16(bytes, path_head + types.path.count_at);
    if (count == 0 or path_fixed >= bytes.len) return null;
    const len = bytes[path_fixed];
    if (path_fixed + 1 + @as(usize, len) > bytes.len) return null;
    for (bytes[path_fixed + 1 ..][0..len]) |x| if (!std.ascii.isPrint(x)) return null;
    return .{ .at = path_head, .len = @intCast(end - path_head) };
}

fn shownLabel(c: *const ObjectGraph, r: u32) lw.Span(.text) {
    var shells = c.children(r);
    while (shells.next()) |shell| {
        var parts = c.children(shell);
        while (parts.next()) |part| {
            if (c.class(part) != .text_label) continue;
            const t = ObjectGraph.trimmedSpan(c, c.objects[part].label);
            if (t.len != 0) return t;
        }
    }
    return .empty;
}

fn firstShown(c: *const ObjectGraph, r: u32) u32 {
    var shells = c.children(r);
    while (shells.next()) |shell| {
        if (c.class(shell) == .array) return c.facts[shell].first_shown;
    }
    return 0;
}

fn formatOf(c: *const ObjectGraph, r: u32) u32 {
    var terminals = c.children(r);
    while (terminals.next()) |t| {
        var parts = c.children(t);
        while (parts.next()) |p| {
            if (c.class(p) == .numeric_display and c.facts[p].format_style != 0) return c.facts[p].format_style;
        }
    }
    var last: u32 = 0;
    for (r + 1..c.objects[r].end) |d| {
        if (c.class(@intCast(d)) == .numeric_display and c.facts[d].format_style != 0) last = c.facts[d].format_style;
    }
    return last;
}

const Pre100Default = union(enum) { slot: BytesSpan, unstored };

fn pre100DefaultValue(c: *const ObjectGraph, r: u32) ?Pre100Default {
    const offset = c.facts[r].pre100_td_offset orelse return null;
    const maps = c.doc.stored.type_maps;
    if (maps.len != 1 or offset >= maps[0].entries.count) return null;
    const entry = maps[0].entries.nth(offset);
    const slots = c.doc.stored.data_slots;
    const at = std.sort.lowerBound(lw.Stored.DataSlot, slots, entry.index(), struct {
        fn order(e: u32, s: lw.Stored.DataSlot) std.math.Order {
            return std.math.order(e, s.entry.index());
        }
    }.order);
    if (at < slots.len and slots[at].entry == entry) return .{ .slot = .of(slots[at].value) };
    return if (entry.at(c.doc.stored.type_map_entries).flags.bit11) .unstored else null;
}

fn stored(b: *Builder, row: *lw.Derived.Constant, rec_row: u32) error{OutOfMemory}!void {
    const c = b.graph;
    const rec = c.records[rec_row];
    var f: Flat = .{ .bytes = &.{}, .span = .empty, .scalar = rec.shape == .number };
    if (f.scalar) {
        if (rec.extent == 0 or rec.flags.one) return;
        std.mem.writeInt(u32, &f.buf, rec.value, .big);
        f.bytes = f.buf[4 - rec.extent ..];
    } else if (rec.shape == .bytes) {
        f.span = .{ .at = rec.value, .len = rec.extent };
        f.bytes = c.pool[rec.value..][0..rec.extent];
        row.raw = .of(f.span);
    } else return;
    if (row.type.unwrap()) |ty| _ = try b.typed(row, f, ty.index());
}

fn slotted(b: *Builder, row: *lw.Derived.Constant, span: BytesSpan) error{OutOfMemory}!void {
    row.raw = .of(span);
    if (row.type.unwrap()) |ty| _ = try b.typed(row, .{ .bytes = b.graph.pool[span.at..][0..span.len], .span = span, .scalar = false }, ty.index());
}

pub fn readDefaults(c: *const ObjectGraph) error{OutOfMemory}![]u32 {
    const gpa = c.doc.gpa;
    var b: Builder = .{ .graph = c, .pools = .{ .pools = c.doc.stored.type_pools }, .rowless = true };
    defer b.elements.deinit(gpa);
    defer b.dims.deinit(gpa);
    defer b.parts.deinit(gpa);
    var out: std.ArrayList(u32) = .empty;
    errdefer out.deinit(gpa);
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (!isControl(c, r) or c.facts[r].default_data == none) continue;
        const rec = c.records[c.facts[r].default_data];
        if (rec.shape != .bytes) continue;
        const m = b.marks();
        var row = blank(.wrap(.of(r)), obj.type);
        try stored(&b, &row, c.facts[r].default_data);
        b.restore(m);
        if (row.kind != .undecoded) try out.append(gpa, rec.value);
    }
    std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
    return out.toOwnedSlice(gpa);
}

pub fn isControl(c: *const ObjectGraph, r: u32) bool {
    return !c.isDiagram(r) and c.panelClass(r) == .dco;
}

pub fn build(c: *const ObjectGraph) error{OutOfMemory}!Built {
    const gpa = c.doc.gpa;
    var b: Builder = .{ .graph = c, .pools = .{ .pools = c.doc.stored.type_pools } };
    defer b.elements.deinit(gpa);
    defer b.dims.deinit(gpa);
    defer b.parts.deinit(gpa);
    var list: std.ArrayList(lw.Derived.Constant) = .empty;
    defer list.deinit(gpa);
    const constant_of = try gpa.alloc(u32, c.objects.len);
    errdefer gpa.free(constant_of);
    @memset(constant_of, none);
    var defaults: std.ArrayList(u32) = .empty;
    defer defaults.deinit(gpa);
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (c.class(r) != .constant or !c.isDiagram(r)) continue;
        var row = blank(.wrap(.of(r)), obj.type);
        row.label = shownLabel(c, r);
        row.format = .of(c.packedText(formatOf(c, r)));
        row.first_shown = firstShown(c, r);
        constant_of[r] = @intCast(list.items.len);
        const rec_row = c.facts[r].const_value;
        if (rec_row != none) {
            try stored(&b, &row, rec_row);
        } else if (pre100DefaultValue(c, r)) |d| switch (d) {
            .slot => |span| try slotted(&b, &row, span),
            .unstored => row.kind = .type_default,
        };
        try list.append(gpa, row);
    }
    b.rowless = true;
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (!isControl(c, r)) continue;
        var row = blank(.wrap(.of(r)), obj.type);
        const rec_row = c.facts[r].default_data;
        if (rec_row != none) {
            try stored(&b, &row, rec_row);
        } else if (pre100DefaultValue(c, r)) |d| switch (d) {
            .slot => |span| try slotted(&b, &row, span),
            .unstored => {
                try defaults.append(gpa, none);
                continue;
            },
        } else {
            try defaults.append(gpa, none);
            continue;
        }
        try defaults.append(gpa, @intCast(list.items.len));
        try list.append(gpa, row);
    }
    var dims: std.ArrayList(lw.Derived.Word) = .empty;
    defer dims.deinit(gpa);
    var parts: std.ArrayList(lw.Derived.Text) = .empty;
    defer parts.deinit(gpa);
    var i: usize = 0;
    while (i < list.items.len) : (i += 1) {
        var row = list.items[i];
        if (row.dimensions.count != 0) {
            const first = dims.items.len;
            try dims.appendSlice(gpa, row.dimensions.slice(b.dims.items));
            row.dimensions.first = .of(first);
        }
        if (row.path_components.count != 0) {
            const first = parts.items.len;
            try parts.appendSlice(gpa, row.path_components.slice(b.parts.items));
            row.path_components.first = .of(first);
        }
        if (row.elements.count != 0) {
            const first = list.items.len;
            try list.appendSlice(gpa, row.elements.slice(b.elements.items));
            row.elements.first = .of(first);
            if (row.kind == .cluster) if (row.object.unwrap()) |object| if (c.isDiagram(object.index())) memberObjects(c, object.index(), list.items[first..]);
        }
        list.items[i] = row;
    }
    const dims_owned = try dims.toOwnedSlice(gpa);
    errdefer gpa.free(dims_owned);
    const parts_owned = try parts.toOwnedSlice(gpa);
    errdefer gpa.free(parts_owned);
    const defaults_owned = try defaults.toOwnedSlice(gpa);
    errdefer gpa.free(defaults_owned);
    return .{ .rows = try list.toOwnedSlice(gpa), .constant_of = constant_of, .control_defaults = defaults_owned, .dims = dims_owned, .parts = parts_owned };
}

fn memberObjects(c: *const ObjectGraph, object: u32, members: []lw.Derived.Constant) void {
    const display = for (object..c.objects[object].end) |d| {
        if (c.class(@intCast(d)) == .cluster) break d;
    } else return;
    const start = c.objects[display].record.index();
    var k = start + 1;
    while (k < c.records[start].end) : (k += 1) {
        const rec = c.records[k];
        if (rec.shape == .object) {
            k = rec.end - 1;
            continue;
        }
        if (rec.shape != .list or cat.listId(rec.id) != .member_list) continue;
        var n: usize = 0;
        for (c.records[k + 1 .. rec.end]) |x| n += @intFromBool(x.shape == .reference);
        if (n != members.len) return;
        n = 0;
        for (c.records[k + 1 .. rec.end]) |x| if (x.shape == .reference) {
            members[n].object = .wrap(.of(c.findNear(@intCast(display), x.value)));
            n += 1;
        };
        return;
    }
}
