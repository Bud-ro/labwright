const std = @import("std");
const Allocator = std.mem.Allocator;
const builder = @import("builder.zig");
const bytes = @import("bytes.zig");
const catalogue = @import("catalogue.zig");
const data_space = @import("data_space.zig");
const t = @import("tables.zig");
const type_map = @import("type_map.zig");

pub const Code = catalogue.ViTypeCode;
pub const RefnumKind = catalogue.ViRefnumKind;

pub const head = struct {
    pub const length = 0;
    pub const flags = 2;
    pub const code = 3;
    pub const len = t.min_descriptor_bytes;
};

pub const flag = struct {
    pub const label = 0x40;
};

pub const pool = struct {
    pub const count = 0;
    pub const descriptors = 4;
    pub const top_level_count_len = 2;
    pub const index_len = 2;
};

pub const body = struct {
    pub const count_len = 2;
    pub const index_len = 2;
    pub const dimension_len = 4;
    pub const max_length_len = 4;
    pub const tag_kind = 4;
    pub const tag_len = 6;
    pub const flavor_len = 2;
    pub const refnum_kind_len = 2;
    pub const refnum_client_count = 2;
    pub const refnum_clients = 4;
    pub const target_len = 2;
    pub const id_len = 4;
    pub const typedef_component_count = 4;
    pub const typedef_components = 8;
    pub const property_len = 1;
};

pub const unbounded_length = 0xffffffff;

pub fn shapeOf(code: Code) t.TypeShape {
    return switch (code) {
        .void_type, .boolean_u16, .boolean, .c_string, .variant, .ptr => .empty,
        .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .sgl, .dbl, .ext, .complex_sgl, .complex_dbl, .complex_ext => .numeric,
        .enum_u8, .enum_u16, .enum_u32 => .enumeration,
        .unit_sgl, .unit_dbl, .unit_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext => .unit,
        .string, .path, .picture, .sub_string => .string,
        .tag => .tag,
        .array, .array_data_pointer, .sub_array => .array,
        .cluster => .cluster,
        .measure_data => .measure_data,
        .refnum => .refnum,
        .ptr_to => .pointer_to,
        .function => .function,
        .type_def => .typedef,
        .poly_vi => .poly_vi,
        else => .unknown,
    };
}

pub fn bodyIsWhole(shape: t.TypeShape) bool {
    return switch (shape) {
        .unit, .tag, .refnum, .function, .unknown => false,
        else => true,
    };
}

pub const Run = struct {
    frame: t.TypeFrame,
    at: u32 = 0,
    count: u32 = 0,
    in_variant: bool = false,
};

fn pascalPadded(len: usize) usize {
    return 1 + len + ((1 + len) & 1);
}

fn labelEndsAt(data: []const u8, at: usize, end: usize) bool {
    const len: usize = data[at];
    return at + pascalPadded(len) == end and (len & 1 != 0 or data[end - 1] == 0);
}

const Framed = struct {
    descriptors_at: usize,
    descriptors_end: usize,
    types: usize,
    top_level_first: usize,
    top_level_count: usize,
};

const Decoder = struct {
    b: *builder.Builder,
    data: []const u8,
    inline_grammar: bool,
    numeric_property: bool,
    fault: t.TypeFault = .none,
    fault_at: usize = 0,

    const Error = Allocator.Error || error{Fault};

    fn fail(d: *Decoder, fault: t.TypeFault, at: usize) error{Fault} {
        d.fault = fault;
        d.fault_at = @min(at, d.data.len);
        return error.Fault;
    }

    fn word(d: *Decoder, value: u32) Allocator.Error!void {
        const list = &d.b.lists.type_word;
        const row = try builder.add(t.TypeWord, list, d.b.gpa);
        list.items(.value)[row] = value;
    }

    fn text(d: *Decoder, at: usize, len: usize) Allocator.Error!void {
        const list = &d.b.lists.type_text;
        const row = try builder.add(t.TypeText, list, d.b.gpa);
        list.items(.text_at)[row] = @intCast(at);
        list.items(.text_len)[row] = @intCast(len);
    }

    fn indices(d: *Decoder, at: usize, end: usize) Error!usize {
        if (at + body.count_len > end) return d.fail(.body, at);
        const count: usize = bytes.be16(d.data, at);
        const first = at + body.count_len;
        const after = first + body.index_len * count;
        if (after > end) return d.fail(.body, at);
        try builder.reserve(t.TypeWord, &d.b.lists.type_word, d.b.gpa, count);
        for (0..count) |i| try d.word(bytes.be16(d.data, first + body.index_len * i));
        return after;
    }

    fn pascals(d: *Decoder, first: usize, count: usize, end: usize) Error!usize {
        var at = first;
        for (0..count) |_| {
            if (at >= end) return d.fail(.body, at);
            try d.text(at + 1, d.data[at]);
            at += 1 + @as(usize, d.data[at]);
        }
        return at;
    }

    fn className(d: *Decoder, first: usize, end: usize) Allocator.Error!void {
        if (first >= end) return;
        const limit = first + 1 + @as(usize, d.data[first]);
        if (limit > end) return;
        const mark = d.b.lists.type_text.len;
        var at = first + 1;
        while (at < limit) {
            const len: usize = d.data[at];
            if (len == 0) {
                at += 1;
                continue;
            }
            if (at + 1 + len > limit) {
                builder.truncate(t.TypeText, &d.b.lists.type_text, mark);
                return d.text(first + 1, limit - first - 1);
            }
            try d.text(at + 1, len);
            at += 1 + len;
        }
    }

    fn labelStart(d: *Decoder, at: usize, end: usize, body_end: usize, whole: bool) Error!?usize {
        if (d.data[at + head.flags] & flag.label == 0) {
            if (whole and body_end != end) return d.fail(.body_tail, body_end);
            return null;
        }
        if (whole) {
            if (body_end >= end or !labelEndsAt(d.data, body_end, end)) return d.fail(.label, body_end);
            return body_end;
        }
        var start = end;
        const floor = @max(body_end, end -| pascalPadded(bytes.max_pascal_len));
        while (start > floor) {
            start -= 1;
            if (labelEndsAt(d.data, start, end)) return start;
        }
        return d.fail(.label, body_end);
    }

    fn descriptor(d: *Decoder, at: usize, len: usize) Error!usize {
        const data = d.data;
        const lists = &d.b.lists;
        const end = at + len;
        const first = at + head.len;
        const shape = shapeOf(@fromBackingInt(data[at + head.code]));
        var row: t.Type = .{
            .bytes_at = @intCast(at),
            .bytes_len = @intCast(len),
            .body_end = 0,
            .label_at = @intCast(end),
            .label_len = 0,
            .value = 0,
            .words_first = @intCast(lists.type_word.len),
            .words_count = 0,
            .texts_first = @intCast(lists.type_text.len),
            .texts_count = 0,
            .base = .none,
            .present = .{},
            .code = data[at + head.code],
            .flags = data[at + head.flags],
            .shape = shape,
        };
        var body_end = first;
        switch (shape) {
            .empty, .unit, .unknown => {},
            .numeric => if (d.numeric_property) {
                body_end = first + body.property_len;
                if (body_end > end) return d.fail(.body, first);
                row.value = data[first];
                row.present.property = true;
            },
            .enumeration => {
                if (first + body.count_len > end) return d.fail(.body, first);
                const count: usize = bytes.be16(data, first);
                if (count > len) return d.fail(.body, first);
                const items_end = try d.pascals(first + body.count_len, count, end);
                body_end = items_end + ((items_end - first) & 1);
                if (!d.inline_grammar) {
                    body_end += body.property_len;
                    if (body_end > end) return d.fail(.body, items_end);
                    row.value = data[body_end - body.property_len];
                    row.present.property = true;
                }
            },
            .string => {
                body_end = first + body.max_length_len;
                if (body_end > end) return d.fail(.body, first);
                row.value = bytes.be32(data, first);
            },
            .tag => {
                body_end = first + body.tag_len;
                if (body_end > end) return d.fail(.body, first);
                row.value = bytes.be16(data, first + body.tag_kind);
            },
            .array => {
                if (first + body.count_len > end) return d.fail(.body, first);
                const count: usize = bytes.be16(data, first);
                const sizes = first + body.count_len;
                body_end = sizes + body.dimension_len * count + body.index_len;
                if (body_end > end) return d.fail(.body, first);
                try builder.reserve(t.TypeWord, &lists.type_word, d.b.gpa, count);
                for (0..count) |i| try d.word(bytes.be32(data, sizes + body.dimension_len * i));
                row.value = bytes.be16(data, body_end - body.index_len);
            },
            .cluster, .function => body_end = try d.indices(first, end),
            .measure_data => {
                body_end = first + body.flavor_len;
                if (body_end > end) return d.fail(.body, first);
                row.value = bytes.be16(data, first);
            },
            .refnum => {
                body_end = first + body.refnum_kind_len;
                if (body_end > end) return d.fail(.body, first);
                row.value = bytes.be16(data, first);
                const clients = first + body.refnum_clients;
                const kind: RefnumKind = @fromBackingInt(@intCast(row.value));
                if ((kind.hasClients() orelse false) and clients <= end) {
                    const count: usize = bytes.be16(data, first + body.refnum_client_count);
                    const names = clients + body.index_len * count;
                    if (names <= end) {
                        row.present.clients = true;
                        for (0..count) |i| try d.word(bytes.be16(data, clients + body.index_len * i));
                        if (kind == .class_instance) try d.className(names, end);
                    }
                }
            },
            .pointer_to => {
                body_end = first + body.target_len;
                if (body_end > end) return d.fail(.body, first);
                row.value = bytes.be16(data, first);
            },
            .typedef => {
                const components = first + body.typedef_components;
                if (components > end) return d.fail(.body, first);
                row.value = bytes.be32(data, first);
                const count: usize = bytes.be32(data, first + body.typedef_component_count);
                if (count > len) return d.fail(.typedef_components, first + body.typedef_component_count);
                const base = try d.pascals(components, count, end);
                if (base + head.len > end) return d.fail(.body, base);
                body_end = end;
            },
            .poly_vi => {
                body_end = first + body.id_len;
                if (body_end > end) return d.fail(.body, first);
                row.value = bytes.be32(data, first);
            },
        }
        if (body_end > end) return d.fail(.body, first);
        if (shape == .typedef) {
            if (row.flags & flag.label != 0) return d.fail(.label, at);
        } else if (try d.labelStart(at, end, body_end, bodyIsWhole(shape))) |start| {
            row.label_at = @intCast(start + 1);
            row.label_len = data[start];
        }
        row.body_end = @intCast(body_end);
        row.words_count = @intCast(lists.type_word.len - row.words_first);
        row.texts_count = @intCast(lists.type_text.len - row.texts_first);
        const at_row = try builder.add(t.Type, &lists.type, d.b.gpa);
        lists.type.set(at_row, row);
        return at_row;
    }

    fn baseOffset(d: *Decoder, row: usize) usize {
        const types = d.b.lists.type.slice();
        const texts = types.items(.texts_count)[row];
        if (texts == 0) return types.items(.bytes_at)[row] + head.len + body.typedef_components;
        const last = types.items(.texts_first)[row] + texts - 1;
        const list = d.b.lists.type_text.slice();
        return list.items(.text_at)[last] + list.items(.text_len)[last];
    }

    fn run(d: *Decoder, given: Run) Error!Framed {
        const data = d.data;
        const lists = &d.b.lists;
        const first_row = lists.type.len;
        var at: usize = pool.descriptors;
        var count: usize = given.count;
        if (given.frame == .inline_run) {
            if (given.at > data.len) return d.fail(.truncated, data.len);
            at = given.at;
        } else {
            if (data.len < pool.descriptors + pool.top_level_count_len) return d.fail(.truncated, data.len);
            count = bytes.be32(data, pool.count);
        }
        const start = at;
        if (count > (data.len - at) / head.len) return d.fail(.descriptor_count, at);
        try builder.reserve(t.Type, &lists.type, d.b.gpa, count);
        for (0..count) |_| {
            if (at + head.len > data.len) return d.fail(.descriptor_extent, at);
            const len: usize = bytes.be16(data, at + head.length);
            if (len < head.len or at + len > data.len) return d.fail(.descriptor_extent, at);
            _ = try d.descriptor(at, len);
            at += len;
        }
        var framed: Framed = .{ .descriptors_at = start, .descriptors_end = at, .types = count, .top_level_first = lists.type_word.len, .top_level_count = 0 };
        if (given.frame != .inline_run) {
            if (at + pool.top_level_count_len > data.len) return d.fail(.top_level_list, at);
            const top: usize = bytes.be16(data, at);
            const list = at + pool.top_level_count_len;
            if (list + pool.index_len * top != data.len) return d.fail(.top_level_list, at);
            try builder.reserve(t.TypeWord, &lists.type_word, d.b.gpa, top);
            for (0..top) |i| try d.word(bytes.be16(data, list + pool.index_len * i));
            framed.top_level_count = top;
        }
        var row = first_row;
        while (row < lists.type.len) : (row += 1) {
            if (lists.type.items(.shape)[row] != .typedef) continue;
            const base_at = d.baseOffset(row);
            const end = lists.type.items(.bytes_at)[row] + lists.type.items(.bytes_len)[row];
            const base = try d.descriptor(base_at, end - base_at);
            lists.type.items(.base)[row] = @fromBackingInt(@intCast(base));
        }
        return framed;
    }
};

pub fn decodeRun(b: *builder.Builder, data: []const u8, section: usize, given: Run) Allocator.Error!void {
    const lists = &b.lists;
    const types = lists.type.len;
    const words = lists.type_word.len;
    const texts = lists.type_text.len;
    var d: Decoder = .{ .b = b, .data = data, .inline_grammar = given.frame != .pool, .numeric_property = given.frame == .pool or given.in_variant };
    const framed: Framed = d.run(given) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fault => faulted: {
            builder.truncate(t.Type, &lists.type, types);
            builder.truncate(t.TypeWord, &lists.type_word, words);
            builder.truncate(t.TypeText, &lists.type_text, texts);
            break :faulted .{ .descriptors_at = 0, .descriptors_end = 0, .types = 0, .top_level_first = words, .top_level_count = 0 };
        },
    };
    const row = try builder.add(t.TypePool, &lists.type_pool, b.gpa);
    lists.type_pool.set(row, .{
        .section = @fromBackingInt(@intCast(section)),
        .fault_at = @intCast(d.fault_at),
        .types_first = @intCast(types),
        .types_count = @intCast(framed.types),
        .bases_first = @intCast(types + framed.types),
        .bases_count = @intCast(lists.type.len - types - framed.types),
        .descriptors_at = @intCast(framed.descriptors_at),
        .descriptors_len = @intCast(framed.descriptors_end - framed.descriptors_at),
        .top_level_first = @intCast(framed.top_level_first),
        .top_level_count = @intCast(framed.top_level_count),
        .frame = given.frame,
        .fault = d.fault,
    });
}

const typed_tags = [_]catalogue.BlockTag{ .vctp, .tm80, .dthp };

pub fn decodeSections(b: *builder.Builder, file: []const u8) Allocator.Error!void {
    const sections = b.lists.section.slice();
    for (typed_tags) |tag| {
        for (0..sections.len) |row| {
            const len = sections.items(.body_len)[row];
            if (sections.items(.tag)[row] != tag.word() or !b.take(file, .type_bodies, len)) continue;
            const arena = if (sections.items(.compressed)[row] != 0) b.inflated else file;
            const data = arena[sections.items(.body_at)[row]..][0..len];
            switch (tag) {
                .vctp => try decodeRun(b, data, row, .{ .frame = .pool }),
                .tm80 => try type_map.decodeMap(b, data, row),
                .dthp => try type_map.decodeHeap(b, data, row),
                else => unreachable,
            }
        }
    }
    try data_space.decodeSpaces(b, file);
}

pub fn framesPool(data: []const u8) bool {
    _ = framePool(data, null) catch return false;
    return true;
}

pub const Body = union(enum) {
    empty,
    numeric: u8,
    enumeration: struct { items: []const []const u8, property: u8 = 0 },
    string: u32,
    array: struct { dimensions: []const u32, element: u16 },
    cluster: []const u16,
    function: struct { parameters: []const u16, trailer: []const u8 = &.{} },
};

pub const Descriptor = struct {
    code: Code,
    flags: u8 = 0,
    label: ?[]const u8 = null,
    body: Body = .empty,
};

fn putBe16(out: *std.ArrayList(u8), value: u16) void {
    std.mem.writeInt(u16, out.addManyAsArrayAssumeCapacity(2), value, .big);
}

fn putBe32(out: *std.ArrayList(u8), value: u32) void {
    std.mem.writeInt(u32, out.addManyAsArrayAssumeCapacity(4), value, .big);
}

pub fn encodedLen(descriptor: Descriptor) usize {
    const body_len: usize = switch (descriptor.body) {
        .empty => 0,
        .numeric => body.property_len,
        .enumeration => |e| items: {
            var len: usize = body.count_len;
            for (e.items) |item| len += 1 + item.len;
            break :items len + (len & 1) + body.property_len;
        },
        .string => body.max_length_len,
        .array => |a| body.count_len + body.dimension_len * a.dimensions.len + body.index_len,
        .cluster => |members| body.count_len + body.index_len * members.len,
        .function => |f| body.count_len + body.index_len * f.parameters.len + f.trailer.len,
    };
    return head.len + body_len + if (descriptor.label) |label| pascalPadded(label.len) else 0;
}

pub const EncodeError = Allocator.Error || error{TooLong};

pub fn encode(gpa: Allocator, out: *std.ArrayList(u8), descriptor: Descriptor) EncodeError!void {
    const len = encodedLen(descriptor);
    if (len > std.math.maxInt(u16)) return error.TooLong;
    if (descriptor.label) |label| {
        if (label.len > bytes.max_pascal_len) return error.TooLong;
    }
    switch (descriptor.body) {
        .enumeration => |e| for (e.items) |item| {
            if (item.len > bytes.max_pascal_len) return error.TooLong;
        },
        else => {},
    }
    try out.ensureUnusedCapacity(gpa, len);
    const start = out.items.len;
    putBe16(out, @intCast(len));
    out.appendAssumeCapacity(descriptor.flags | if (descriptor.label != null) @as(u8, flag.label) else 0);
    out.appendAssumeCapacity(descriptor.code.byte());
    switch (descriptor.body) {
        .empty => {},
        .numeric => |property| out.appendAssumeCapacity(property),
        .enumeration => |e| {
            putBe16(out, @intCast(e.items.len));
            for (e.items) |item| {
                out.appendAssumeCapacity(@intCast(item.len));
                out.appendSliceAssumeCapacity(item);
            }
            if ((out.items.len - start) & 1 != 0) out.appendAssumeCapacity(0);
            out.appendAssumeCapacity(e.property);
        },
        .string => |max_length| putBe32(out, max_length),
        .array => |a| {
            putBe16(out, @intCast(a.dimensions.len));
            for (a.dimensions) |size| putBe32(out, size);
            putBe16(out, a.element);
        },
        .cluster => |members| {
            putBe16(out, @intCast(members.len));
            for (members) |member| putBe16(out, member);
        },
        .function => |f| {
            putBe16(out, @intCast(f.parameters.len));
            for (f.parameters) |parameter| putBe16(out, parameter);
            out.appendSliceAssumeCapacity(f.trailer);
        },
    }
    if (descriptor.label) |label| {
        out.appendAssumeCapacity(@intCast(label.len));
        out.appendSliceAssumeCapacity(label);
        if (label.len & 1 == 0) out.appendAssumeCapacity(0);
    }
}

pub const SpecError = Allocator.Error || error{ BadTypeSpec, TypeTooLong };

fn counted(blob: []const u8, at: *usize) error{BadTypeSpec}![]const u8 {
    if (at.* >= blob.len) return error.BadTypeSpec;
    const len: usize = blob[at.*];
    if (len > blob.len - at.* - 1) return error.BadTypeSpec;
    defer at.* += 1 + len;
    return blob[at.* + 1 ..][0..len];
}

pub fn encodeSpec(gpa: Allocator, out: *std.ArrayList(u8), spec: t.TypeSpec, words: []const u32, blob: []const u8) SpecError!void {
    const code = std.math.cast(u8, spec.code) orelse return error.BadTypeSpec;
    const flags = std.math.cast(u8, spec.flags) orelse return error.BadTypeSpec;
    const shape = shapeOf(@fromBackingInt(code));
    const takes_words = shape == .array or shape == .cluster or shape == .function;
    if (flags & flag.label != 0 or spec.labelled > 1 or words.len != spec.words) return error.BadTypeSpec;
    if ((!takes_words and spec.words != 0) or (shape != .enumeration and spec.texts != 0) or (shape != .function and spec.trailer_len != 0)) return error.BadTypeSpec;
    if (spec.texts > blob.len) return error.BadTypeSpec;
    const items = try gpa.alloc([]const u8, spec.texts);
    defer gpa.free(items);
    const narrow = try gpa.alloc(u16, if (shape == .array) 0 else words.len);
    defer gpa.free(narrow);
    for (narrow, words[0..narrow.len]) |*to, from| to.* = std.math.cast(u16, from) orelse return error.BadTypeSpec;
    var at: usize = 0;
    for (items) |*item| item.* = try counted(blob, &at);
    const label = if (spec.labelled != 0) try counted(blob, &at) else null;
    if (blob.len - at != spec.trailer_len) return error.BadTypeSpec;
    const small = std.math.cast(u8, spec.value);
    const described: Body = switch (shape) {
        .empty => .empty,
        .numeric => .{ .numeric = small orelse return error.BadTypeSpec },
        .enumeration => .{ .enumeration = .{ .items = items, .property = small orelse return error.BadTypeSpec } },
        .string => .{ .string = spec.value },
        .array => .{ .array = .{ .dimensions = words, .element = std.math.cast(u16, spec.value) orelse return error.BadTypeSpec } },
        .cluster => .{ .cluster = narrow },
        .function => .{ .function = .{ .parameters = narrow, .trailer = blob[at..] } },
        else => return error.BadTypeSpec,
    };
    if (shape != .numeric and shape != .enumeration and shape != .string and shape != .array and spec.value != 0) return error.BadTypeSpec;
    encode(gpa, out, .{ .code = @fromBackingInt(code), .flags = flags, .label = label, .body = described }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.TooLong => return error.TypeTooLong,
    };
}

pub const PoolEdit = union(t.TypeEdit) {
    append: []const u8,
    replace: struct { index: u32, descriptor: []const u8 },
    top_level: []const u32,
};

pub const EditError = Allocator.Error || error{BadTypeEdit};

const PoolFrame = struct {
    count: u32,
    descriptors_end: usize,
    replaced_at: usize,
    replaced_len: usize,
};

fn framePool(data: []const u8, replaced: ?usize) error{BadTypeEdit}!PoolFrame {
    if (data.len < pool.descriptors + pool.top_level_count_len) return error.BadTypeEdit;
    const count = bytes.be32(data, pool.count);
    var frame: PoolFrame = .{ .count = count, .descriptors_end = pool.descriptors, .replaced_at = 0, .replaced_len = 0 };
    if (count > (data.len - pool.descriptors) / head.len) return error.BadTypeEdit;
    for (0..count) |index| {
        const at = frame.descriptors_end;
        if (at + head.len > data.len) return error.BadTypeEdit;
        const len: usize = bytes.be16(data, at + head.length);
        if (len < head.len or at + len > data.len) return error.BadTypeEdit;
        if (replaced == index) {
            frame.replaced_at = at;
            frame.replaced_len = len;
        }
        frame.descriptors_end = at + len;
    }
    const list = frame.descriptors_end + pool.top_level_count_len;
    if (list > data.len or list + pool.index_len * @as(usize, bytes.be16(data, frame.descriptors_end)) != data.len) return error.BadTypeEdit;
    return frame;
}

fn isDescriptor(data: []const u8) bool {
    return data.len >= head.len and bytes.be16(data, head.length) == data.len;
}

pub fn editPool(gpa: Allocator, out: *std.ArrayList(u8), data: []const u8, edit: PoolEdit) EditError!void {
    switch (edit) {
        .append => |descriptor| {
            const frame = try framePool(data, null);
            if (!isDescriptor(descriptor) or frame.count == std.math.maxInt(u32)) return error.BadTypeEdit;
            try out.ensureUnusedCapacity(gpa, data.len + descriptor.len);
            const start = out.items.len;
            out.appendSliceAssumeCapacity(data[0..frame.descriptors_end]);
            out.appendSliceAssumeCapacity(descriptor);
            out.appendSliceAssumeCapacity(data[frame.descriptors_end..]);
            bytes.putBe32(out.items[start..], pool.count, frame.count + 1);
        },
        .replace => |replace| {
            const frame = try framePool(data, replace.index);
            if (!isDescriptor(replace.descriptor) or replace.index >= frame.count) return error.BadTypeEdit;
            try out.ensureUnusedCapacity(gpa, data.len - frame.replaced_len + replace.descriptor.len);
            out.appendSliceAssumeCapacity(data[0..frame.replaced_at]);
            out.appendSliceAssumeCapacity(replace.descriptor);
            out.appendSliceAssumeCapacity(data[frame.replaced_at + frame.replaced_len ..]);
        },
        .top_level => |indices| {
            const frame = try framePool(data, null);
            if (indices.len > std.math.maxInt(u16)) return error.BadTypeEdit;
            for (indices) |index| {
                if (index > std.math.maxInt(u16)) return error.BadTypeEdit;
            }
            try out.ensureUnusedCapacity(gpa, frame.descriptors_end + pool.top_level_count_len + pool.index_len * indices.len);
            out.appendSliceAssumeCapacity(data[0..frame.descriptors_end]);
            putBe16(out, @intCast(indices.len));
            for (indices) |index| putBe16(out, @intCast(index));
        },
    }
}

pub fn undecodedTail(tables: *const t.Tables, at: usize) usize {
    const rows = tables.type;
    const label_start = if (rows.items(.flags)[at] & flag.label == 0) rows.items(.bytes_at)[at] + rows.items(.bytes_len)[at] else rows.items(.label_at)[at] - 1;
    return label_start - rows.items(.body_end)[at];
}
