const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const types = @import("types.zig");
const type_view = @import("type_view.zig");
const paths = @import("paths.zig");
const Ctx = graph.Ctx;
const class = graph.class;
const Shape = rows.Shape;
const Form = rows.Form;
const Span = rows.Span;
const Code = types.Code;
const gpa = doc_file.gpa;
const none = rows.none;

pub const Kind = enum(u8) { undecoded, integer, float, boolean, text, path, array, cluster, refnum, timestamp, type_default, complex };

const word = 4;
const max_dims = 8;
const max_depth = 64;
pub const element_rows_max = 4096;
const zero_pad = 1;
const boolean_len = 1;
const timestamp_seconds = 8;
const timestamp_len = 16;
const ext_len = 16;
const path_count_at = 2;
const path_body_head = 4;
const max_scalar = 8;
const printable_first = 0x20;
const printable_end = 0x7f;

pub const path_magic = "PTH0";
pub const path_head = 8;
pub const path_fixed = 12;

pub const Out = struct {
    rows: []rows.Constant = &.{},
    constant_of: []u32 = &.{},
    control_defaults: []u32 = &.{},
    dims: []rows.Word = &.{},
    parts: []rows.Text = &.{},

    pub fn deinit(o: *Out) void {
        gpa.free(o.rows);
        gpa.free(o.dims);
        gpa.free(o.parts);
        gpa.free(o.constant_of);
        gpa.free(o.control_defaults);
    }
};

const Flat = struct {
    bytes: []const u8,
    span: Span,
    scalar: bool,
    buf: [4]u8 = undefined,
};

fn sizeOf(code: u8) ?usize {
    const s = types.scalarOf(code);
    return switch (s.numeric) {
        .signed, .unsigned => s.width,
        .float => if (s.width <= max_scalar) s.width else null,
        .none, .complex => null,
    };
}

fn fixedSize(all: []const rows.Type, type_row: u32) ?usize {
    if (type_row >= all.len) return null;
    const code = all[type_view.resolve(all, type_row)].code;
    if (code == @backingInt(Code.boolean)) return boolean_len;
    return sizeOf(code);
}

fn signedCode(code: u8) bool {
    return types.scalarOf(code).numeric == .signed;
}

const Number = union(enum) { int: i64, float: f64 };

fn numberAt(b: []const u8, code: u8, size: usize) Number {
    if (floating(code) and size == 4) return .{ .float = @as(f32, @bitCast(std.mem.readInt(u32, b[0..4], .big))) };
    if (floating(code) and size == 8) return .{ .float = @bitCast(std.mem.readInt(u64, b[0..8], .big)) };
    var v: u64 = 0;
    for (b[0..size]) |x| v = v << 8 | x;
    if (signedCode(code) and size < max_scalar) {
        const shift: u6 = @intCast(64 - 8 * size);
        return .{ .int = @as(i64, @bitCast(v << shift)) >> shift };
    }
    return .{ .int = @bitCast(v) };
}

fn floating(code: u8) bool {
    return types.scalarOf(code).numeric == .float;
}

fn floatAt(b: []const u8) f64 {
    return switch (b.len) {
        4 => @as(f32, @bitCast(std.mem.readInt(u32, b[0..4], .big))),
        8 => @bitCast(std.mem.readInt(u64, b[0..8], .big)),
        else => @floatCast(@as(f128, @bitCast(std.mem.readInt(u128, b[0..ext_len], .big)))),
    };
}

fn setNumber(row: *rows.Constant, n: Number) void {
    switch (n) {
        .int => |v| {
            row.kind = @backingInt(Kind.integer);
            row.integer = v;
        },
        .float => |v| {
            row.kind = @backingInt(Kind.float);
            row.number = v;
        },
    }
}

fn unpad(row: *rows.Constant, f: Flat) void {
    if (!f.scalar) row.raw.len -= zero_pad;
}

fn sub(f: Flat, at: usize, len: usize) Span {
    if (!f.scalar) return .{ .at = f.span.at + @as(u32, @intCast(at)), .len = @intCast(len) };
    return .empty;
}

const Builder = struct {
    c: *const Ctx,
    pools: type_view.Pools,
    rowless: bool = false,
    elements: std.ArrayList(rows.Constant) = .empty,
    dims: std.ArrayList(rows.Word) = .empty,
    parts: std.ArrayList(rows.Text) = .empty,

    const Marks = struct { elements: usize, dims: usize, parts: usize };

    fn marks(b: *const Builder) Marks {
        return .{ .elements = b.elements.items.len, .dims = b.dims.items.len, .parts = b.parts.items.len };
    }

    fn restore(b: *Builder, m: Marks) void {
        b.elements.shrinkRetainingCapacity(m.elements);
        b.dims.shrinkRetainingCapacity(m.dims);
        b.parts.shrinkRetainingCapacity(m.parts);
    }

    fn typed(b: *Builder, row: *rows.Constant, f: Flat, type_row: u32) error{OutOfMemory}!bool {
        const all = b.c.doc.get(.type);
        if (type_row >= all.len) return false;
        const t = all[type_view.resolve(all, type_row)];
        const flat = f.bytes;
        if (sizeOf(t.code)) |size| {
            if (flat.len == 0) return false;
            if (flat.len > size) {
                if (flat.len != size + zero_pad or !std.mem.allEqual(u8, flat, 0)) return false;
                setNumber(row, numberAt(flat, t.code, size));
                unpad(row, f);
                return true;
            }
            if (flat.len < size and floating(t.code)) return false;
            const code = if (flat.len < size) @backingInt(Code.u64) else t.code;
            setNumber(row, numberAt(flat, code, flat.len));
            return true;
        }
        if (try b.whole(row, f, type_row, flat.len)) return true;
        if (flat.len < zero_pad or !std.mem.allEqual(u8, flat, 0)) return false;
        if (!try b.whole(row, f, type_row, flat.len - zero_pad)) return false;
        unpad(row, f);
        return true;
    }

    fn whole(b: *Builder, row: *rows.Constant, f: Flat, type_row: u32, len: usize) error{OutOfMemory}!bool {
        const saved = row.*;
        const m = b.marks();
        var at: usize = 0;
        if (try b.value(row, f, len, &at, type_row, 0) and at == len) return true;
        b.restore(m);
        row.* = saved;
        return false;
    }

    fn value(b: *Builder, row: *rows.Constant, f: Flat, end: usize, at: *usize, type_row: u32, depth: u32) error{OutOfMemory}!bool {
        const all = b.c.doc.get(.type);
        if (depth > max_depth or type_row >= all.len) return false;
        const r = type_view.resolve(all, type_row);
        const t = all[r];
        const bytes = f.bytes[0..end];
        if (sizeOf(t.code)) |size| {
            const v = take(bytes, at, size) orelse return false;
            setNumber(row, numberAt(v, t.code, size));
            return true;
        }
        const scalar = types.scalarOf(t.code);
        if (scalar.numeric == .complex) {
            const half = scalar.width / 2;
            const from = at.*;
            const v = take(bytes, at, scalar.width) orelse return false;
            const first = try b.reserve(none, 2);
            for (0..2) |k| {
                const e = &b.elements.items[first + k];
                e.kind = @backingInt(Kind.float);
                e.number = floatAt(v[k * half ..][0..half]);
                e.raw = sub(f, from + k * half, half);
            }
            row.kind = @backingInt(Kind.complex);
            row.elements_first = @intCast(first);
            row.elements_count = 2;
            return true;
        }
        switch (@as(Code, @fromBackingInt(t.code))) {
            .boolean => {
                const v = take(bytes, at, boolean_len) orelse return false;
                row.kind = @backingInt(Kind.boolean);
                row.integer = v[0];
                return true;
            },
            .string, .tag => return counted(row, f, bytes, at),
            .ext => {
                const v = take(bytes, at, ext_len) orelse return false;
                row.kind = @backingInt(Kind.float);
                row.number = floatAt(v);
                return true;
            },
            .path => {
                if (f.scalar) return false;
                const from = at.*;
                const head = take(bytes, at, path_head) orelse return false;
                if (!std.mem.eql(u8, head[0..path_magic.len], path_magic)) return false;
                const content = std.mem.readInt(u32, head[path_magic.len..][0..word], .big);
                const body = take(bytes, at, content) orelse return false;
                if (!componentsFill(body)) return false;
                row.kind = @backingInt(Kind.path);
                row.text = sub(f, from + path_head, content);
                try b.pathParts(row);
                return true;
            },
            .array => {
                if (t.shape != @backingInt(types.Shape.array)) return false;
                const dims = t.words_count;
                if (dims < 1 or dims > max_dims) return false;
                const element = b.pools.indexed(r, t.a);
                if (element == none) return false;
                const dims_first = b.dims.items.len;
                var count: u64 = 1;
                for (0..dims) |_| {
                    const d = take(bytes, at, word) orelse return false;
                    const n = std.mem.readInt(u32, d[0..word], .big);
                    count = std.math.mul(u64, count, n) catch return false;
                    try b.dims.append(gpa, .{ .value = n });
                }
                if (count > end - at.*) return false;
                row.kind = @backingInt(Kind.array);
                row.dimensions_first = @intCast(dims_first);
                row.dimensions_count = dims;
                row.integer = @intCast(count);
                if (count > element_rows_max and depth < max_depth) {
                    if (fixedSize(all, element)) |size| {
                        _ = take(bytes, at, count * size) orelse return false;
                        return true;
                    }
                }
                if (b.rowless) {
                    for (0..@intCast(count)) |_| {
                        const m = b.marks();
                        var e = blank(none, element);
                        if (!try b.value(&e, f, end, at, element, depth + 1)) return false;
                        b.restore(m);
                    }
                    return true;
                }
                const first = try b.reserve(element, @intCast(count));
                for (0..@intCast(count)) |k| if (!try b.part(f, end, at, element, first + k, depth)) return false;
                row.elements_first = @intCast(first);
                row.elements_count = @intCast(count);
                return true;
            },
            .cluster => {
                if (t.shape != @backingInt(types.Shape.cluster)) return false;
                const words = b.c.doc.get(.word);
                if (@as(u64, t.words_first) + t.words_count > words.len) return false;
                const members = words[t.words_first..][0..t.words_count];
                const first = try b.reserve(none, members.len);
                for (members, 0..) |w, k| {
                    const member = b.pools.indexed(r, w.value);
                    if (member == none) return false;
                    b.elements.items[first + k].type = member;
                    if (!try b.part(f, end, at, member, first + k, depth)) return false;
                }
                row.kind = @backingInt(Kind.cluster);
                row.elements_first = @intCast(first);
                row.elements_count = @intCast(members.len);
                return true;
            },
            .measure_data => {
                if (t.a != @backingInt(types.MeasureFlavor.time_stamp)) return false;
                const v = take(bytes, at, timestamp_len) orelse return false;
                row.kind = @backingInt(Kind.timestamp);
                row.integer = std.mem.readInt(i64, v[0..timestamp_seconds], .big);
                row.fraction = std.mem.readInt(u64, v[timestamp_seconds..][0..timestamp_seconds], .big);
                return true;
            },
            .refnum => {
                const kind: types.RefnumKind = @fromBackingInt(@as(u16, @truncate(t.a)));
                if (kind == .visa or kind == .ivi or kind == .user_defined_tag) return counted(row, f, bytes, at);
                if (!kind.flattensAsWord()) return false;
                const v = take(bytes, at, word) orelse return false;
                row.kind = @backingInt(Kind.refnum);
                row.integer = std.mem.readInt(u32, v[0..word], .big);
                return true;
            },
            else => return false,
        }
    }

    fn reserve(b: *Builder, type_row: u32, count: usize) error{OutOfMemory}!usize {
        const first = b.elements.items.len;
        try b.elements.appendNTimes(gpa, blank(none, type_row), count);
        return first;
    }

    fn part(b: *Builder, f: Flat, end: usize, at: *usize, type_row: u32, slot: usize, depth: u32) error{OutOfMemory}!bool {
        var e = b.elements.items[slot];
        e.type = type_row;
        const from = at.*;
        if (!try b.value(&e, f, end, at, type_row, depth + 1)) return false;
        e.raw = sub(f, from, at.* - from);
        b.elements.items[slot] = e;
        return true;
    }

    fn pathParts(b: *Builder, row: *rows.Constant) error{OutOfMemory}!void {
        if (row.text.len == 0) return;
        const first: u32 = @intCast(b.parts.items.len);
        const base = try paths.decode(b.c.pool[row.text.at..][0..row.text.len], row.text.at, &b.parts);
        row.path_components_first = first;
        row.path_components_count = @as(u32, @intCast(b.parts.items.len)) - first;
        row.path_base = @backingInt(base);
    }
};

fn counted(row: *rows.Constant, f: Flat, bytes: []const u8, at: *usize) bool {
    const head = take(bytes, at, word) orelse return false;
    const len = std.mem.readInt(u32, head[0..word], .big);
    const from = at.*;
    _ = take(bytes, at, len) orelse return false;
    row.kind = @backingInt(Kind.text);
    row.text = sub(f, from, len);
    return true;
}

fn take(bytes: []const u8, at: *usize, len: u64) ?[]const u8 {
    if (at.* > bytes.len or len > bytes.len - at.*) return null;
    const out = bytes[at.*..][0..@intCast(len)];
    at.* += @intCast(len);
    return out;
}

fn componentsFill(body: []const u8) bool {
    if (body.len < path_body_head) return false;
    const count = std.mem.readInt(u16, body[path_count_at..][0..2], .big);
    var at: usize = path_body_head;
    for (0..count) |_| {
        if (at >= body.len) return false;
        at += 1 + @as(usize, body[at]);
    }
    return at == body.len;
}

fn blank(object: u32, type_row: u32) rows.Constant {
    return .{ .object = object, .type = type_row, .kind = @backingInt(Kind.undecoded), .reserved_1 = 0, .reserved_2 = 0, .first_shown = 0, .integer = 0, .number = 0, .text = .empty, .raw = .empty, .label = .empty, .format = .empty, .elements_first = 0, .elements_count = 0, .dimensions_first = 0, .dimensions_count = 0, .path_base = @backingInt(paths.Base.none) };
}

fn printable(c: u8) bool {
    return c >= printable_first and c < printable_end;
}

pub fn pathBody(bytes: []const u8) ?Span {
    if (bytes.len < path_fixed or !std.mem.eql(u8, bytes[0..path_magic.len], path_magic)) return null;
    const content = std.mem.readInt(u32, bytes[4..8], .big);
    const end: usize = @intCast(@min(path_head + @as(u64, content), bytes.len));
    const count = std.mem.readInt(u16, bytes[10..12], .big);
    if (count == 0 or path_fixed >= bytes.len) return null;
    const len = bytes[path_fixed];
    if (path_fixed + 1 + @as(usize, len) > bytes.len) return null;
    for (bytes[path_fixed + 1 ..][0..len]) |x| if (!printable(x)) return null;
    return .{ .at = path_head, .len = @intCast(end - path_head) };
}

fn shownLabel(c: *const Ctx, r: u32) rows.Span {
    var shells = c.children(r);
    while (shells.next()) |shell| {
        var parts = c.children(shell);
        while (parts.next()) |part| {
            if (c.code(part) != class.text_label) continue;
            const t = graph.trimmedSpan(c, c.objects[part].label);
            if (t.len != 0) return t;
        }
    }
    return .empty;
}

fn firstShown(c: *const Ctx, r: u32) u32 {
    var shells = c.children(r);
    while (shells.next()) |shell| {
        if (c.code(shell) == class.array) return c.facts[shell].first_shown;
    }
    return 0;
}

fn formatOf(c: *const Ctx, r: u32) u32 {
    var terminals = c.children(r);
    while (terminals.next()) |t| {
        var parts = c.children(t);
        while (parts.next()) |p| {
            if (c.code(p) == class.numeric_display and c.facts[p].format_style != 0) return c.facts[p].format_style;
        }
    }
    var last: u32 = 0;
    for (r + 1..c.objects[r].end) |d| {
        if (c.code(@intCast(d)) == class.numeric_display and c.facts[d].format_style != 0) last = c.facts[d].format_style;
    }
    return last;
}

const Pre100Default = union(enum) { slot: Span, unstored };

fn pre100DefaultValue(c: *const Ctx, r: u32) ?Pre100Default {
    const offset = c.facts[r].pre100_td_offset orelse return null;
    const maps = c.doc.get(.type_map);
    if (maps.len != 1 or offset >= maps[0].entries_count) return null;
    const entry = maps[0].entries_first + offset;
    const slots = c.doc.get(.data_slot);
    const at = std.sort.lowerBound(rows.DataSlot, slots, entry, struct {
        fn order(e: u32, s: rows.DataSlot) std.math.Order {
            return std.math.order(e, s.entry);
        }
    }.order);
    if (at < slots.len and slots[at].entry == entry) return .{ .slot = slots[at].value };
    return if (c.doc.get(.type_map_entry)[entry].flags & @backingInt(@import("dataspace.zig").Flag.bit11) != 0) .unstored else null;
}

fn stored(b: *Builder, row: *rows.Constant, rec_row: u32) error{OutOfMemory}!void {
    const c = b.c;
    const rec = c.records[rec_row];
    var f: Flat = .{ .bytes = &.{}, .span = .empty, .scalar = rec.shape == @backingInt(Shape.number) };
    if (f.scalar) {
        const form: Form = @bitCast(rec.flags);
        if (rec.extent == 0 or form.flag_set) return;
        std.mem.writeInt(u32, &f.buf, rec.value, .big);
        f.bytes = f.buf[4 - rec.extent ..];
    } else if (rec.shape == @backingInt(Shape.bytes)) {
        f.span = .{ .at = rec.value, .len = rec.extent };
        f.bytes = c.pool[rec.value..][0..rec.extent];
        row.raw = f.span;
    } else return;
    if (row.type != none) _ = try b.typed(row, f, row.type);
}

fn slotted(b: *Builder, row: *rows.Constant, span: Span) error{OutOfMemory}!void {
    row.raw = span;
    if (row.type != none) _ = try b.typed(row, .{ .bytes = b.c.pool[span.at..][0..span.len], .span = span, .scalar = false }, row.type);
}

pub fn readDefaults(c: *const Ctx) error{OutOfMemory}![]u32 {
    var b: Builder = .{ .c = c, .pools = .{ .pools = c.doc.get(.type_pool) }, .rowless = true };
    defer b.elements.deinit(gpa);
    defer b.dims.deinit(gpa);
    defer b.parts.deinit(gpa);
    var out: std.ArrayList(u32) = .empty;
    errdefer out.deinit(gpa);
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (!isControl(c, r) or c.facts[r].default_data == none) continue;
        const rec = c.records[c.facts[r].default_data];
        if (rec.shape != @backingInt(Shape.bytes)) continue;
        const m = b.marks();
        var row = blank(r, obj.type);
        try stored(&b, &row, c.facts[r].default_data);
        b.restore(m);
        if (row.kind != @backingInt(Kind.undecoded)) try out.append(gpa, rec.value);
    }
    std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
    return out.toOwnedSlice(gpa);
}

pub fn isControl(c: *const Ctx, r: u32) bool {
    return !c.isDiagram(r) and c.objects[r].class_code == graph.panel_class.dco;
}

pub fn build(c: *const Ctx) error{OutOfMemory}!Out {
    var b: Builder = .{ .c = c, .pools = .{ .pools = c.doc.get(.type_pool) } };
    defer b.elements.deinit(gpa);
    defer b.dims.deinit(gpa);
    defer b.parts.deinit(gpa);
    var list: std.ArrayList(rows.Constant) = .empty;
    defer list.deinit(gpa);
    const constant_of = try gpa.alloc(u32, c.objects.len);
    errdefer gpa.free(constant_of);
    @memset(constant_of, none);
    var defaults: std.ArrayList(u32) = .empty;
    defer defaults.deinit(gpa);
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (obj.class_code != class.constant or !c.isDiagram(r)) continue;
        var row = blank(r, obj.type);
        row.label = shownLabel(c, r);
        row.format = c.doc.packedText(formatOf(c, r));
        row.first_shown = firstShown(c, r);
        constant_of[r] = @intCast(list.items.len);
        const rec_row = c.facts[r].const_value;
        if (rec_row != none) {
            try stored(&b, &row, rec_row);
        } else if (pre100DefaultValue(c, r)) |d| switch (d) {
            .slot => |span| try slotted(&b, &row, span),
            .unstored => row.kind = @backingInt(Kind.type_default),
        };
        try list.append(gpa, row);
    }
    b.rowless = true;
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (!isControl(c, r)) continue;
        var row = blank(r, obj.type);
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
    var dims: std.ArrayList(rows.Word) = .empty;
    defer dims.deinit(gpa);
    var parts: std.ArrayList(rows.Text) = .empty;
    defer parts.deinit(gpa);
    var i: usize = 0;
    while (i < list.items.len) : (i += 1) {
        var row = list.items[i];
        if (row.dimensions_count != 0) {
            const first: u32 = @intCast(dims.items.len);
            try dims.appendSlice(gpa, b.dims.items[row.dimensions_first..][0..row.dimensions_count]);
            row.dimensions_first = first;
        }
        if (row.path_components_count != 0) {
            const first: u32 = @intCast(parts.items.len);
            try parts.appendSlice(gpa, b.parts.items[row.path_components_first..][0..row.path_components_count]);
            row.path_components_first = first;
        }
        if (row.elements_count != 0) {
            const first: u32 = @intCast(list.items.len);
            try list.appendSlice(gpa, b.elements.items[row.elements_first..][0..row.elements_count]);
            row.elements_first = first;
            if (row.kind == @backingInt(Kind.cluster) and row.object != none and c.isDiagram(row.object)) memberObjects(c, row.object, list.items[first..]);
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

const member_list = 0x55;

fn memberObjects(c: *const Ctx, object: u32, members: []rows.Constant) void {
    const display = for (object..c.objects[object].end) |d| {
        if (c.code(@intCast(d)) == class.cluster) break d;
    } else return;
    const start = c.objects[display].record;
    var k = start + 1;
    while (k < c.records[start].end) : (k += 1) {
        const rec = c.records[k];
        if (rec.shape == @backingInt(Shape.object)) {
            k = rec.end - 1;
            continue;
        }
        if (rec.shape != @backingInt(Shape.list) or rec.id != member_list) continue;
        var n: usize = 0;
        for (c.records[k + 1 .. rec.end]) |x| n += @intFromBool(x.shape == @backingInt(Shape.reference));
        if (n != members.len) return;
        n = 0;
        for (c.records[k + 1 .. rec.end]) |x| if (x.shape == @backingInt(Shape.reference)) {
            members[n].object = c.findNear(@intCast(display), x.value);
            n += 1;
        };
        return;
    }
}
