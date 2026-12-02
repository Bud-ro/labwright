const std = @import("std");
const lw = @import("labwright_rsrc");
const store_file = @import("store.zig");
const record = @import("record.zig");
const Cell = store_file.Cell;
const Word = store_file.Word;
const Builder = record.Builder;
const DecodeError = record.DecodeError;
const Code = lw.catalogue.ViTypeCode;

const head = struct {
    const length = 0;
    const flags = 2;
    const code = 3;
    const len = 4;
};

const part = struct {
    const count_len = 2;
    const index_len = 2;
    const dimension_len = 4;
    const max_length_len = 4;
    const tag_kind = 4;
    const tag_len = 6;
    const flavor_len = 2;
    const refnum_kind_len = 2;
    const target_len = 2;
    const id_len = 4;
    const typedef_component_count = 4;
    const typedef_components = 8;
    const property_len = 1;
};

const pool = struct {
    const count = 0;
    const descriptors = 4;
    const top_level_count_len = 2;
    const index_len = 2;
};

const Shape = enum { empty, numeric, enumeration, unit, string, tag, array, cluster, measure_data, refnum, pointer_to, function, typedef, poly_vi, unknown };

fn shapeOf(code: Code) Shape {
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

fn bodyIsWhole(shape: Shape) bool {
    return switch (shape) {
        .unit, .tag, .refnum, .function, .unknown => false,
        else => true,
    };
}

pub const Frame = enum { pool, inline_in_pool, inline_pool };

pub const pooled_from: lw.data_space.Version = .{ .major = 8, .minor = 6 };
pub const inline_top_level = 1;

const even = 2;
const label_bit = 0x40;
const max_label = std.math.maxInt(u8);

pub const Counts = struct {
    pools: u64 = 0,
    descriptors: u64 = 0,
    opaque_descriptors: u64 = 0,
    tails: u64 = 0,
    tail_bytes: u64 = 0,
};

fn padded(len: usize) usize {
    return 1 + len + ((1 + len) & 1);
}

pub const Decoder = struct {
    b: *Builder,
    frame: Frame,
    top_level: ?u32 = null,
    counts: *Counts,

    fn be16(d: *const Decoder, at: usize) u16 {
        return std.mem.readInt(u16, d.b.body[at..][0..2], .big);
    }

    fn need(at: usize, n: usize, end: usize) DecodeError!void {
        if (at > end or n > end - at) return error.Stop;
    }

    fn texts(d: *Decoder, rule: u32, n: usize, first: usize, end: usize) DecodeError!usize {
        const b = d.b;
        try b.open();
        var at = first;
        for (0..n) |_| {
            if (at >= end) return error.Stop;
            const len = b.body[at];
            try need(at + 1, len, end);
            var t = b.span(.text, at + 1, len);
            t.lead = @backingInt(store_file.Prefix.pascal);
            try b.add(t);
            at += 1 + @as(usize, len);
        }
        try b.closeAdd(.list);
        b.point(rule, b.next() - 1);
        return at;
    }

    fn label(d: *Decoder, start: usize, end: usize) DecodeError!void {
        const b = d.b;
        const len = b.body[start];
        if (start + padded(len) != end) return error.Stop;
        const text_at = b.next();
        var t = b.span(.text, start + 1, len);
        t.lead = @backingInt(store_file.Prefix.pascal);
        try b.add(t);
        if (try b.zeros(.sibling, even, text_at, start + 1 + len, start) != end) return error.Stop;
    }

    fn endsLabel(d: *const Decoder, at: usize, end: usize) bool {
        const len = d.b.body[at];
        return at + padded(len) == end and (len & 1 != 0 or d.b.body[end - 1] == 0);
    }

    fn tail(d: *Decoder, from: usize, to: usize) DecodeError!void {
        if (to == from) return;
        try d.b.add(d.b.span(.@"opaque", from, to - from));
        d.counts.tails += 1;
        d.counts.tail_bytes += to - from;
    }

    fn descriptor(d: *Decoder, at: usize, len: usize, inner: bool) DecodeError!void {
        const b = d.b;
        const end = at + len;
        try need(at, head.len, end);
        try b.open();
        const size = if (inner) null else try b.length(.be16, at + head.length);
        if (size) |stated| {
            if (stated.value != len) return error.Stop;
        } else _ = try b.int(.be16, at + head.length);
        const flags = try b.int(.u8, at + head.flags);
        const code = try b.int(.u8, at + head.code);
        const first = at + head.len;
        const shape = shapeOf(@fromBackingInt(@as(u8, @intCast(code))));
        var body_end = first;
        switch (shape) {
            .empty, .unit, .unknown => {},
            .numeric => if (d.frame != .inline_pool) {
                try need(first, part.property_len, end);
                _ = try b.int(.u8, first);
                body_end = first + part.property_len;
            },
            .enumeration => {
                try need(first, part.count_len, end);
                const n = try b.count(.be16, first);
                if (n.value > len) return error.Stop;
                const items_end = try d.texts(n.rule, n.value, first + part.count_len, end);
                body_end = try b.zeros(.sibling, even, n.rule, items_end, first);
                if (d.frame != .inline_pool) {
                    try need(body_end, part.property_len, end);
                    _ = try b.int(.u8, body_end);
                    body_end += part.property_len;
                }
            },
            .string => {
                try need(first, part.max_length_len, end);
                _ = try b.int(.be32, first);
                body_end = first + part.max_length_len;
            },
            .tag => {
                try need(first, part.tag_len, end);
                try b.add(b.span(.@"opaque", first, part.tag_kind));
                _ = try b.int(.be16, first + part.tag_kind);
                body_end = first + part.tag_len;
            },
            .array => {
                try need(first, part.count_len, end);
                const n = try b.count(.be16, first);
                const sizes = first + part.count_len;
                try need(sizes, part.dimension_len * @as(usize, n.value) + part.index_len, end);
                try b.add(b.array(.be32, sizes, part.dimension_len * @as(usize, n.value)));
                b.point(n.rule, n.rule + 1);
                body_end = sizes + part.dimension_len * @as(usize, n.value);
                _ = try b.int(.be16, body_end);
                body_end += part.index_len;
            },
            .cluster, .function => {
                try need(first, part.count_len, end);
                const n = try b.count(.be16, first);
                const indices = first + part.count_len;
                try need(indices, part.index_len * @as(usize, n.value), end);
                try b.add(b.array(.be16, indices, part.index_len * @as(usize, n.value)));
                b.point(n.rule, n.rule + 1);
                body_end = indices + part.index_len * @as(usize, n.value);
            },
            .measure_data, .refnum, .pointer_to => {
                const n: usize = switch (shape) {
                    .measure_data => part.flavor_len,
                    .refnum => part.refnum_kind_len,
                    else => part.target_len,
                };
                try need(first, n, end);
                _ = try b.int(.be16, first);
                body_end = first + n;
            },
            .typedef => {
                if (flags & label_bit != 0) return error.Stop;
                try need(first, part.typedef_components, end);
                _ = try b.int(.be32, first);
                const n = try b.count(.be32, first + part.typedef_component_count);
                if (n.value > len) return error.Stop;
                const base = try d.texts(n.rule, n.value, first + part.typedef_components, end);
                try need(base, head.len, end);
                try d.descriptor(base, end - base, true);
                body_end = end;
            },
            .poly_vi => {
                try need(first, part.id_len, end);
                _ = try b.int(.be32, first);
                body_end = first + part.id_len;
            },
        }
        if (body_end > end) return error.Stop;
        if (shape != .typedef) {
            const whole = bodyIsWhole(shape);
            if (flags & label_bit == 0) {
                if (whole and body_end != end) return error.Stop;
                try d.tail(body_end, end);
            } else if (whole) {
                if (body_end >= end or !d.endsLabel(body_end, end)) return error.Stop;
                try d.label(body_end, end);
            } else {
                var start = end;
                const floor = @max(body_end, end -| padded(max_label));
                const found = while (start > floor) {
                    start -= 1;
                    if (d.endsLabel(start, end)) break true;
                } else false;
                if (!found) return error.Stop;
                try d.tail(body_end, start);
                try d.label(start, end);
            }
        }
        if (size) |stated| b.measure(stated.rule, stated.rule, b.next() - 1);
        try b.closeAdd(.record);
        d.counts.descriptors += 1;
    }

    fn element(d: *Decoder, at: usize, len: usize, gated: bool) DecodeError!void {
        const b = d.b;
        const kids = b.kids.items.len;
        const frames = b.frames.items.len;
        const descriptors = d.counts.descriptors;
        const tails = d.counts.tails;
        const tail_bytes = d.counts.tail_bytes;
        const mark = b.store.mark();
        const ok = if (d.descriptor(at, len, false)) true else |err| switch (err) {
            error.Stop => false,
            else => |other| return other,
        };
        if (ok and (!gated or try record.reproduces(b.store, b.kids.items[b.kids.items.len - 1], b.body[at..][0..len], at))) return;
        b.kids.shrinkRetainingCapacity(kids);
        b.frames.shrinkRetainingCapacity(frames);
        b.store.rollback(mark);
        d.counts.descriptors = descriptors;
        d.counts.tails = tails;
        d.counts.tail_bytes = tail_bytes;
        try b.add(b.span(.@"opaque", at, len));
        d.counts.opaque_descriptors += 1;
    }

    pub fn decode(d: *Decoder, gated: bool) DecodeError!Cell {
        const b = d.b;
        const body = b.body;
        if (body.len < pool.descriptors + pool.top_level_count_len) return error.Stop;
        try b.open();
        const n = try b.count(.be32, pool.count);
        var at: usize = pool.descriptors;
        if (n.value > (body.len - at) / head.len) return error.Stop;
        try b.open();
        for (0..n.value) |_| {
            if (at + head.len > body.len) return error.Stop;
            const len: usize = d.be16(at + head.length);
            if (len < head.len or at + len > body.len) return error.Stop;
            try d.element(at, len, gated);
            at += len;
        }
        try b.closeAdd(.list);
        b.point(n.rule, n.rule + 1);
        try need(at, pool.top_level_count_len, body.len);
        const top = try b.count(.be16, at);
        const list = at + pool.top_level_count_len;
        if (list + pool.index_len * @as(usize, top.value) != body.len) return error.Stop;
        if (d.top_level) |want| if (top.value != want) return error.Stop;
        try b.add(b.array(.be16, list, pool.index_len * @as(usize, top.value)));
        b.point(top.rule, top.rule + 1);
        d.counts.pools += 1;
        return b.close(.record);
    }
};
