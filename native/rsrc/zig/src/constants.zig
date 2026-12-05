const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const types = @import("types.zig");
const type_view = @import("type_view.zig");
const Ctx = graph.Ctx;
const class = graph.class;
const Shape = rows.Shape;
const Form = rows.Form;
const Span = rows.Span;
const Code = types.Code;
const gpa = doc_file.gpa;
const none = rows.none;

pub const Kind = enum(u8) { undecoded, integer, float, boolean, text, path, array };

const word = 4;
const max_dims = 8;
const max_scalar = 8;
const int_certain_ceil = 0x800000;
const sign_byte = 0x80;
const double_floor = 1e-12;
const double_ceil = 1e12;
const zero_lengths = [_]usize{ 5, 9 };
const guessed_text_len = 4;
const guessed_text_payload = 8;
const max_bool_bytes = 2;
const item_depth = 16;
const printable_first = 0x20;
const printable_end = 0x7f;
const escaped_len = 0xff;
const long_head_min = 4;
const short_string_min = 5;
const rect_len = 8;
const tiny_string = 2;
const tiny_slack = 8;
const printable_share_num = 9;
const printable_share_den = 10;

pub const path_magic = "PTH0";
pub const path_head = 8;
pub const path_type_relative = 1;
pub const path_fixed = 12;

pub const Out = struct {
    rows: []rows.Constant = &.{},
    constant_of: []u32 = &.{},
    dims: []rows.Word = &.{},

    pub fn deinit(o: *Out) void {
        gpa.free(o.rows);
        gpa.free(o.dims);
        gpa.free(o.constant_of);
    }
};

const Flat = struct {
    bytes: []const u8,
    span: Span,
    scalar: bool,
    buf: [4]u8 = undefined,
};

fn sizeOf(code: u8) ?usize {
    return switch (@as(Code, @fromBackingInt(code))) {
        .i8, .u8, .enum_u8 => 1,
        .i16, .u16, .enum_u16 => 2,
        .i32, .u32, .enum_u32, .sgl => 4,
        .i64, .u64, .dbl => 8,
        else => null,
    };
}

fn signedCode(code: u8) bool {
    return switch (@as(Code, @fromBackingInt(code))) {
        .i8, .i16, .i32, .i64 => true,
        else => false,
    };
}

const Number = union(enum) { int: i64, float: f64 };

fn numberAt(b: []const u8, code: u8, size: usize) Number {
    if (code == @backingInt(Code.sgl) and size == 4) return .{ .float = @as(f32, @bitCast(std.mem.readInt(u32, b[0..4], .big))) };
    if (code == @backingInt(Code.dbl) and size == 8) return .{ .float = @bitCast(std.mem.readInt(u64, b[0..8], .big)) };
    var v: u64 = 0;
    for (b[0..size]) |x| v = v << 8 | x;
    if (signedCode(code) and size < max_scalar) {
        const shift: u6 = @intCast(64 - 8 * size);
        return .{ .int = @as(i64, @bitCast(v << shift)) >> shift };
    }
    return .{ .int = @bitCast(v) };
}

fn setNumber(row: *rows.Constant, n: Number) bool {
    switch (n) {
        .int => |v| {
            row.kind = @backingInt(Kind.integer);
            row.integer = v;
        },
        .float => |v| {
            if (!std.math.isFinite(v)) return false;
            row.kind = @backingInt(Kind.float);
            row.number = v;
        },
    }
    return true;
}

fn sub(f: Flat, at: usize, len: usize) Span {
    if (!f.scalar) return .{ .at = f.span.at + @as(u32, @intCast(at)), .len = @intCast(len) };
    return .empty;
}

const Builder = struct {
    c: *const Ctx,
    pool: ?rows.TypePool,
    elements: std.ArrayList(rows.Constant) = .empty,
    dims: std.ArrayList(rows.Word) = .empty,

    fn typed(b: *Builder, row: *rows.Constant, f: Flat, type_row: u32) error{OutOfMemory}!bool {
        const all = b.c.doc.get(.type);
        if (type_row >= all.len) return false;
        const t = all[type_view.resolve(all, type_row)];
        const flat = f.bytes;
        if (sizeOf(t.code)) |size| {
            if (flat.len == 0 or flat.len > size) return false;
            const float = t.code == @backingInt(Code.sgl) or t.code == @backingInt(Code.dbl);
            if (flat.len < size and float) return false;
            const code = if (flat.len < size) @backingInt(Code.u64) else t.code;
            return setNumber(row, numberAt(flat, code, flat.len));
        }
        if (t.code == @backingInt(Code.string)) {
            if (f.scalar or flat.len < word) return false;
            const declared = std.mem.readInt(u32, flat[0..word], .big);
            if (word + @as(u64, declared) == flat.len) {
                row.kind = @backingInt(Kind.text);
                row.text = sub(f, word, declared);
                return true;
            }
            if (declared == 0 and flat.len == word + 1 and flat[word] == 0) {
                row.kind = @backingInt(Kind.text);
                row.text = sub(f, word, 0);
                return true;
            }
            return false;
        }
        if (t.code == @backingInt(Code.path)) {
            if (f.scalar) return false;
            const body = flattenedPathBody(flat) orelse return false;
            row.kind = @backingInt(Kind.path);
            row.text = sub(f, body.at, body.len);
            return true;
        }
        if (t.code != @backingInt(Code.array) or t.shape != @backingInt(types.Shape.array)) return false;
        const p = b.pool orelse return false;
        if (t.a >= p.types_count) return false;
        const element_row = p.types_first + t.a;
        const element = all[element_row];
        const dims = t.words_count;
        if (dims < 1 or dims > max_dims) return false;
        const element_size = sizeOf(element.code);
        if ((element_size == null and element.code != @backingInt(Code.string)) or flat.len < word * dims) return false;
        var count: u64 = 1;
        for (0..dims) |d| count = std.math.mul(u64, count, std.mem.readInt(u32, flat[word * d ..][0..word], .big)) catch return false;
        const head = word * dims;
        const empty_padded = count == 0 and flat.len == head + 1 and flat[flat.len - 1] == 0;
        const mark = b.elements.items.len;
        if (element_size) |size| {
            const expected = std.math.add(u64, head, std.math.mul(u64, count, size) catch return false) catch return false;
            if (flat.len != expected and !empty_padded) return false;
            {
                for (0..@intCast(count)) |k| {
                    var e: rows.Constant = blank(none, element_row);
                    e.by_type = 1;
                    e.raw = sub(f, head + k * size, size);
                    switch (numberAt(flat[head + k * size ..], element.code, size)) {
                        .int => |v| {
                            e.kind = @backingInt(Kind.integer);
                            e.integer = v;
                        },
                        .float => |v| {
                            e.kind = @backingInt(Kind.float);
                            e.number = v;
                        },
                    }
                    try b.elements.append(gpa, e);
                }
            }
        } else {
            var at: usize = head;
            for (0..@intCast(count)) |_| {
                if (at + word > flat.len) {
                    b.elements.shrinkRetainingCapacity(mark);
                    return false;
                }
                const len = std.mem.readInt(u32, flat[at..][0..word], .big);
                if (at + word + @as(u64, len) > flat.len) {
                    b.elements.shrinkRetainingCapacity(mark);
                    return false;
                }
                {
                    var e: rows.Constant = blank(none, element_row);
                    e.by_type = 1;
                    e.kind = @backingInt(Kind.text);
                    e.raw = sub(f, at, word + len);
                    e.text = sub(f, at + word, len);
                    try b.elements.append(gpa, e);
                }
                at += word + len;
            }
            if (at != flat.len and !empty_padded) {
                b.elements.shrinkRetainingCapacity(mark);
                return false;
            }
        }
        row.kind = @backingInt(Kind.array);
        row.dims_first = @intCast(b.dims.items.len);
        row.dims_count = dims;
        for (0..dims) |d| try b.dims.append(gpa, .{ .value = std.mem.readInt(u32, flat[word * d ..][0..word], .big) });
        row.elements_first = @intCast(mark);
        row.elements_count = @intCast(b.elements.items.len - mark);
        return true;
    }
};

fn blank(object: u32, type_row: u32) rows.Constant {
    return .{ .object = object, .type = type_row, .kind = @backingInt(Kind.undecoded), .by_type = 0, .reserved = 0, .first_shown = 0, .integer = 0, .number = 0, .text = .empty, .raw = .empty, .label = .empty, .label_short = 0, .format = 0, .elements_first = 0, .elements_count = 0, .dims_first = 0, .dims_count = 0 };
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

fn flattenedPathBody(bytes: []const u8) ?Span {
    if (bytes.len < path_fixed or !std.mem.eql(u8, bytes[0..path_magic.len], path_magic)) return null;
    const content = std.mem.readInt(u32, bytes[4..8], .big);
    if (path_head + @as(u64, content) != bytes.len) return null;
    const count = std.mem.readInt(u16, bytes[10..12], .big);
    var at: usize = path_fixed;
    for (0..count) |_| {
        if (at >= bytes.len) return null;
        at += 1 + @as(usize, bytes[at]);
    }
    if (at != bytes.len) return null;
    return .{ .at = path_head, .len = content };
}

pub fn relativePathBody(bytes: []const u8) ?Span {
    if (bytes.len < path_fixed or !std.mem.eql(u8, bytes[0..path_magic.len], path_magic)) return null;
    const content = std.mem.readInt(u32, bytes[4..8], .big);
    const end = path_head + @as(u64, content);
    if (end > bytes.len) return null;
    const kind = std.mem.readInt(u16, bytes[8..10], .big);
    const count = std.mem.readInt(u16, bytes[10..12], .big);
    if (kind != path_type_relative or count < 1) return null;
    var at: u64 = path_fixed;
    for (0..count) |_| {
        if (at >= end) return null;
        const len = bytes[@intCast(at)];
        if (at + 1 + len > end) return null;
        at += 1 + len;
    }
    if (at != end) return null;
    return .{ .at = path_head, .len = content };
}

fn subtreeHasItems(c: *const Ctx, r: u32, depth: u32) bool {
    if (c.facts[r].string_table != none and @import("controls.zig").validItems(c.recordBytes(c.facts[r].string_table))) return true;
    if (depth >= item_depth) return false;
    var it = c.children(r);
    while (it.next()) |k| if (subtreeHasItems(c, k, depth + 1)) return true;
    return false;
}

pub fn walkText(c: *const Ctx, rec_row: u32) ?Span {
    const rec = c.records[rec_row];
    if (rec.shape != @backingInt(Shape.bytes)) return null;
    const form: Form = @bitCast(rec.form);
    const bytes = c.pool[rec.value..][0..rec.extent];
    const escaped = form.long_length or rec.extent >= escaped_len;
    if (escaped) {
        if (bytes.len < long_head_min) return null;
        const len = std.mem.readInt(u32, bytes[0..word], .big);
        const to = @min(word + @as(u64, len), bytes.len);
        const str = bytes[word..@intCast(to)];
        if (str.len == 0) return null;
        var good: usize = 0;
        for (str) |x| {
            if (printable(x)) good += 1;
        }
        if (good * printable_share_den < str.len * printable_share_num) return null;
        if (good != str.len or good == 0) return null;
        return .{ .at = rec.value + word, .len = @intCast(str.len) };
    }
    if (rec.extent == rect_len or rec.extent < short_string_min) return null;
    const len = std.mem.readInt(u32, bytes[0..word], .big);
    if (len < 1 or @as(u64, len) + word > bytes.len) return null;
    const slack = bytes.len - word - len;
    if (len <= tiny_string and slack >= tiny_slack) return null;
    for (bytes[word..][0..len]) |x| if (!printable(x)) return null;
    return .{ .at = rec.value + word, .len = len };
}

const Shown = struct { label: rows.Span = .empty, short: u32 = 0 };

fn shownLabel(c: *const Ctx, r: u32) Shown {
    var shells = c.children(r);
    while (shells.next()) |shell| {
        var parts = c.children(shell);
        while (parts.next()) |part| {
            if (c.code(part) != class.text_label) continue;
            const label = c.objects[part].label;
            if (label.len != 0) {
                const t = graph.trimmedSpan(c, label);
                if (t.len != 0) return .{ .label = t };
            } else if (c.objects[part].short_text != 0) return .{ .short = c.objects[part].short_text };
        }
    }
    return .{};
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

pub fn build(c: *const Ctx, pool: ?rows.TypePool) error{OutOfMemory}!Out {
    var b: Builder = .{ .c = c, .pool = pool };
    defer b.elements.deinit(gpa);
    defer b.dims.deinit(gpa);
    var list: std.ArrayList(rows.Constant) = .empty;
    defer list.deinit(gpa);
    const constant_of = try gpa.alloc(u32, c.objects.len);
    errdefer gpa.free(constant_of);
    @memset(constant_of, none);
    for (c.objects, 0..) |obj, ri| {
        const r: u32 = @intCast(ri);
        if (obj.class_code != class.constant or !c.isDiagram(r)) continue;
        var row = blank(r, obj.type);
        const shown = shownLabel(c, r);
        row.label = shown.label;
        row.label_short = shown.short;
        row.format = formatOf(c, r);
        row.first_shown = firstShown(c, r);
        constant_of[r] = @intCast(list.items.len);
        const rec_row = c.facts[r].const_value;
        if (rec_row == none) {
            try list.append(gpa, row);
            continue;
        }
        const rec = c.records[rec_row];
        var f: Flat = .{ .bytes = &.{}, .span = .empty, .scalar = rec.shape == @backingInt(Shape.number) };
        if (f.scalar) {
            const form: Form = @bitCast(rec.form);
            if (rec.extent == 0 or form.flag_set) {
                try list.append(gpa, row);
                continue;
            }
            std.mem.writeInt(u32, &f.buf, rec.value, .big);
            f.bytes = f.buf[4 - rec.extent ..];
        } else if (rec.shape == @backingInt(Shape.bytes)) {
            f.span = .{ .at = rec.value, .len = rec.extent };
            f.bytes = c.pool[rec.value..][0..rec.extent];
            row.raw = f.span;
        } else {
            try list.append(gpa, row);
            continue;
        }
        if (f.scalar) f.bytes = f.buf[4 - rec.extent ..];
        if (obj.type != none and try b.typed(&row, f, obj.type)) {
            row.by_type = 1;
            try list.append(gpa, row);
            continue;
        }
        row.kind = @backingInt(Kind.undecoded);
        const walk = walkText(c, rec_row);
        guess(c, r, f, &row);
        if (row.kind == @backingInt(Kind.text) or row.kind == @backingInt(Kind.path)) {
            if (walk) |w| row.text = w;
        } else if (row.kind == @backingInt(Kind.undecoded)) {
            if (walk) |w| {
                row.kind = @backingInt(Kind.text);
                row.text = w;
            }
        }
        try list.append(gpa, row);
    }
    const base: u32 = @intCast(list.items.len);
    for (list.items) |*row| {
        if (row.kind == @backingInt(Kind.array)) row.elements_first += base;
    }
    try list.appendSlice(gpa, b.elements.items);
    const dims = try b.dims.toOwnedSlice(gpa);
    errdefer gpa.free(dims);
    return .{ .rows = try list.toOwnedSlice(gpa), .constant_of = constant_of, .dims = dims };
}

fn guess(c: *const Ctx, r: u32, f: Flat, row: *rows.Constant) void {
    var it = c.children(r);
    const first_child = it.next() orelse return;
    const carrier = c.code(first_child);
    const flat = f.bytes;
    switch (carrier) {
        class.path => {
            if (f.scalar) return;
            const body = relativePathBody(flat) orelse return;
            row.kind = @backingInt(Kind.path);
            row.text = .{ .at = f.span.at + body.at, .len = body.len };
        },
        class.string => {
            if (f.scalar or flat.len != guessed_text_payload) return;
            if (std.mem.readInt(u32, flat[0..word], .big) != guessed_text_len) return;
            for (flat[word..]) |x| if (!printable(x)) return;
            row.kind = @backingInt(Kind.text);
            row.text = .{ .at = f.span.at + word, .len = guessed_text_len };
        },
        class.boolean => {
            if (!f.scalar or flat.len > max_bool_bytes) return;
            var v: u32 = 0;
            for (flat) |x| v = v << 8 | x;
            if (v > 1) return;
            row.kind = @backingInt(Kind.boolean);
            row.integer = v;
        },
        class.enum_ring, class.type_definition, class.numeric => {
            if (carrier != class.numeric and !subtreeHasItems(c, r, 0)) return;
            if (f.scalar) {
                var v: u64 = 0;
                for (flat) |x| v = v << 8 | x;
                if (v != 0 and (flat[0] >= sign_byte or v >= int_certain_ceil)) return;
                row.kind = @backingInt(Kind.integer);
                row.integer = @intCast(v);
                return;
            }
            if (carrier != class.numeric) return;
            for (zero_lengths) |n| {
                if (flat.len == n and std.mem.allEqual(u8, flat, 0)) {
                    row.kind = @backingInt(Kind.integer);
                    row.integer = 0;
                    return;
                }
            }
            if (flat.len == f64_len) {
                const v: f64 = @bitCast(std.mem.readInt(u64, flat[0..8], .big));
                if (!std.math.isFinite(v)) return;
                const a = @abs(v);
                if (v == 0 or (a >= double_floor and a <= double_ceil)) {
                    row.kind = @backingInt(Kind.float);
                    row.number = v;
                }
            }
        },
        else => {},
    }
}

const f64_len = 8;
