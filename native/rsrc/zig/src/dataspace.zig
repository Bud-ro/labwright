const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const types = @import("types.zig");
const maps = @import("maps.zig");
const links = @import("links.zig");
const Builder = doc_file.Builder;
const Code = types.Code;
const Shape = types.Shape;
const gpa = doc_file.gpa;
const Out = types.Out;

pub const Flag = enum(u32) {
    stored_value0 = 0x0001,
    front_panel_operation = 0x0004,
    unstored3 = 0x0008,
    chart_history = 0x0010,
    member3_stored = 0x0020,
    member2_stored = 0x0040,
    first_member_skipped = 0x0200,
    unstored10 = 0x0400,
    unstored11 = 0x0800,
    has_save_data = 0x2000,

    fn in(f: Flag, flags: u32) bool {
        return flags & @backingInt(f) != 0;
    }
};

pub const Flavor = enum(u16) {
    old_float64_waveform = 0x0001,
    int16_waveform = 0x0002,
    float64_waveform = 0x0003,
    float32_waveform = 0x0005,
    time_stamp = 0x0006,
    digital_data = 0x0007,
    digital_waveform = 0x0008,
    dynamic_data = 0x0009,
    float_ext_waveform = 0x000a,
    uint8_waveform = 0x000b,
    uint16_waveform = 0x000c,
    uint32_waveform = 0x000d,
    int8_waveform = 0x000e,
    int32_waveform = 0x000f,
    complex64_waveform = 0x0010,
    complex128_waveform = 0x0011,
    complex_ext_waveform = 0x0012,
    int64_waveform = 0x0013,
    uint64_waveform = 0x0014,
    _,
};

const RefnumKind = enum(u16) {
    imaq = 0x000b,
    visa = 0x000e,
    ivi = 0x000f,
    user_defined_tag = 0x0015,
    user_defined_tag_flattened = 0x001d,
    class_instance = 0x001e,
    _,
};

pub const Version = struct {
    major: u8,
    minor: u8,

    pub const variant_first: Version = .{ .major = 8, .minor = 0 };
    pub const pooled_variant: Version = .{ .major = 8, .minor = 6 };
    pub const operation_member_1: Version = .{ .major = 10, .minor = 0 };

    pub fn of(word: u32) Version {
        const v = links.Version.of(word);
        return .{ .major = v.major, .minor = v.minor };
    }

    pub fn atLeast(v: Version, o: Version) bool {
        return v.major > o.major or (v.major == o.major and v.minor >= o.minor);
    }
};

const width = struct {
    const length_word = 4;
    const handle = 4;
    const time_stamp = 16;
    const waveform_head = 24;
    const error_head = 5;
    const fixed_point = 8;
    const path_head = 8;
    const class_level = 8;
    const min_attribute = 8;
    const table_dimensions = 8;
    const double = 8;
    const widest = 32;
};

const path_magic = "PTH";
const path_first_form = '0';
const path_last_form = '2';
const block_size_at = 0;
const block_client_at = 4;
const class_name_pad = 4;
const dimension_mask = 0x7fffffff;
const max_depth = 64;
pub const max_steps = 1 << 24;

const operation_early = [_]u8{2};
const operation_late = [_]u8{1};
const history = [_]u8{ 1, 2, 3 };
const third = [_]u8{3};
const second = [_]u8{2};

fn specialMembers(flags: u32, version: Version) []const u8 {
    if (Flag.front_panel_operation.in(flags)) return if (version.atLeast(Version.operation_member_1)) &operation_late else &operation_early;
    if (Flag.chart_history.in(flags)) return &history;
    if (Flag.member3_stored.in(flags)) return &third;
    if (Flag.member2_stored.in(flags)) return &second;
    return &.{};
}

fn scalarWidth(code: u8) u8 {
    return switch (@as(Code, @fromBackingInt(code))) {
        .i8, .u8, .enum_u8, .boolean => 1,
        .i16, .u16, .enum_u16, .boolean_u16 => 2,
        .i32, .u32, .sgl, .enum_u32, .unit_sgl => 4,
        .i64, .u64, .dbl, .complex_sgl, .unit_dbl, .unit_complex_sgl => 8,
        .ext, .complex_dbl, .unit_ext, .unit_complex_dbl => 16,
        else => width.widest,
    };
}

fn sampleWidth(flavor: Flavor) ?u8 {
    return switch (flavor) {
        .uint8_waveform, .int8_waveform => 1,
        .int16_waveform, .uint16_waveform => 2,
        .float32_waveform, .uint32_waveform, .int32_waveform => 4,
        .old_float64_waveform, .float64_waveform, .complex64_waveform, .int64_waveform, .uint64_waveform => 8,
        .float_ext_waveform, .complex128_waveform => 16,
        .complex_ext_waveform => 32,
        else => null,
    };
}

fn be16(b: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, b[at..][0..2], .big);
}

fn be32(b: []const u8, at: usize) u32 {
    return std.mem.readInt(u32, b[at..][0..4], .big);
}

const Scope = struct { first: u32, count: u32 };

pub const Fault = error{Fault};
const Error = Fault || error{OutOfMemory};

const Walk = struct {
    b: *Builder,
    data: []const u8,
    base: u32,
    version: Version,
    scope: Scope,
    top_first: u32 = 0,
    top_count: ?u32 = null,
    steps: *u64,
    flattened: bool = false,
    fault_at: usize = 0,

    fn fail(w: *Walk, at: usize) Fault {
        w.fault_at = @min(at, w.data.len);
        return error.Fault;
    }

    fn fixed(w: *Walk, at: usize, len: u64) Fault!usize {
        if (at > w.data.len or len > w.data.len - at) return w.fail(at);
        return at + @as(usize, @intCast(len));
    }

    fn word(w: *Walk, at: usize) Fault!u32 {
        if (at > w.data.len or width.length_word > w.data.len - at) return w.fail(at);
        return be32(w.data, at);
    }

    fn counted(w: *Walk, at: usize) Fault!usize {
        const len = try w.word(at);
        return w.fixed(at + width.length_word, len);
    }

    fn pathEnd(w: *Walk, at: usize) Fault!usize {
        if (at > w.data.len or width.path_head > w.data.len - at) return w.fail(at);
        const form = w.data[at + path_magic.len];
        if (!std.mem.eql(u8, w.data[at..][0..path_magic.len], path_magic) or form < path_first_form or form > path_last_form) return w.fail(at);
        return w.fixed(at + width.path_head, be32(w.data, at + width.length_word));
    }

    fn member(w: *Walk, scope: Scope, index: u32, at: usize) Fault!u32 {
        if (index >= scope.count) return w.fail(at);
        return scope.first + index;
    }

    fn repeated(w: *Walk, scope: Scope, row: u32, count: u64, start: usize, depth: usize) Error!usize {
        var at = start;
        var i: u64 = 0;
        while (i < count) : (i += 1) {
            const next = try w.valueEnd(scope, row, at, depth);
            if (next == at) break;
            at = next;
        }
        return at;
    }

    fn valueEnd(w: *Walk, scope: Scope, row: u32, start: usize, depth: usize) Error!usize {
        if (depth > max_depth or w.steps.* == 0) return w.fail(start);
        w.steps.* -= 1;
        const t = w.b.type.items[row];
        const code: Code = @fromBackingInt(t.code);
        var at = start;
        switch (@as(Shape, @fromBackingInt(t.shape))) {
            .empty => switch (code) {
                .void_type => return at,
                .boolean, .boolean_u16 => return w.fixed(at, scalarWidth(t.code)),
                .c_string => return w.fixed(at, width.handle),
                .variant => return w.variantEnd(at, depth + 1),
                else => return if (w.version.atLeast(Version.pooled_variant)) at else w.fixed(at, width.handle),
            },
            .numeric, .enumeration => return w.fixed(at, scalarWidth(t.code)),
            .string => return if (code == .path) w.pathEnd(at) else w.counted(at),
            .tag => return w.counted(at),
            .array => {
                if (code == .array_data_pointer) return w.fixed(at, width.handle);
                if (code != .array) return w.fail(at);
                const element = try w.member(scope, t.a, at);
                var count: u64 = 1;
                for (0..t.words_count) |_| {
                    count *|= try w.word(at) & dimension_mask;
                    at += width.length_word;
                }
                if (count > w.data.len - at) return w.fail(at);
                return w.repeated(scope, element, count, at, depth + 1);
            },
            .cluster => {
                for (0..t.words_count) |i| {
                    const index = w.b.word.items[t.words_first + i].value;
                    at = try w.valueEnd(scope, try w.member(scope, index, at), at, depth + 1);
                }
                return at;
            },
            .measure => return w.measureEnd(@fromBackingInt(@as(u16, @truncate(t.a))), at, depth + 1),
            .refnum => return w.refnumEnd(@fromBackingInt(@as(u16, @truncate(t.a))), at),
            .pointer => return w.fixed(at, width.handle),
            .typedef => {
                if (t.b >= w.b.type.items.len) return w.fail(at);
                return w.valueEnd(scope, t.b, at, depth + 1);
            },
            .other => {
                const rest = w.b.pool.items[t.rest.at..][0..t.rest.len];
                switch (code) {
                    .unit_sgl, .unit_dbl, .unit_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext => return w.fixed(at, scalarWidth(t.code)),
                    .void_block, .alignment_marker => return at,
                    .fixed_point => return w.fixed(at, width.fixed_point),
                    .block, .aligned_block => {
                        if (rest.len < block_client_at) return w.fail(at);
                        return w.fixed(at, be32(rest, block_size_at));
                    },
                    .repeated_block => {
                        if (rest.len < block_client_at + 2) return w.fail(at);
                        const client = try w.member(scope, be16(rest, block_client_at), at);
                        return w.repeated(scope, client, be32(rest, block_size_at), at, depth + 1);
                    },
                    else => return w.fail(at),
                }
            },
            else => return w.fail(at),
        }
    }

    fn variantEnd(w: *Walk, start: usize, depth: usize) Error!usize {
        if (depth > max_depth) return w.fail(start);
        const saved = Version.of(try w.word(start));
        if (!saved.atLeast(Version.variant_first)) return w.fail(start);
        var at = start + width.length_word;
        if (!w.flattened and saved.atLeast(Version.pooled_variant)) {
            const named = maps.packedWord(w.data, at) orelse return w.fail(at);
            at = named.end;
            if (named.value != 0) {
                const listed = w.top_count orelse return w.fail(at);
                if (named.value > listed) return w.fail(at);
                const row = try w.member(w.scope, w.b.word.items[w.top_first + named.value - 1].value, at);
                at = try w.valueEnd(w.scope, row, at, depth + 1);
            }
        } else {
            const count = try w.word(at);
            at += width.length_word;
            const m = typeMarks(w.b);
            defer restoreTypes(w.b, m);
            var d = types.Decoder.forGrammar(w.b, w.data, w.base, .variant);
            defer d.deinit();
            const first: u32 = @intCast(w.b.type.items.len);
            at = d.run(at, count) catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.Fault => return w.fail(d.fault_at),
            };
            d.bases() catch |e| switch (e) {
                error.OutOfMemory => return error.OutOfMemory,
                error.Fault => return w.fail(d.fault_at),
            };
            const own: Scope = .{ .first = first, .count = count };
            const has_value = maps.packedWord(w.data, at) orelse return w.fail(at);
            at = has_value.end;
            if (has_value.value != 0) {
                const index = maps.packedWord(w.data, at) orelse return w.fail(at);
                at = index.end;
                at = try w.valueEnd(own, try w.member(own, index.value, at), at, depth + 1);
            }
        }
        const attributes = try w.word(at);
        at += width.length_word;
        if (attributes > (w.data.len - at) / width.min_attribute) return w.fail(at);
        for (0..attributes) |_| {
            at = try w.counted(at);
            at = try w.variantEnd(at, depth + 1);
        }
        return at;
    }

    fn errorClusterEnd(w: *Walk, at: usize) Fault!usize {
        return w.counted(try w.fixed(at, width.error_head));
    }

    fn digitalTableEnd(w: *Walk, start: usize) Fault!usize {
        const transitions = try w.word(start);
        const at = try w.fixed(start + width.length_word, @as(u64, width.length_word) * transitions);
        const table_rows = try w.word(at);
        const columns = try w.word(at + width.length_word);
        return w.fixed(at + width.table_dimensions, @as(u64, table_rows) * columns);
    }

    fn waveformEnd(w: *Walk, start: usize, sample: u8, depth: usize) Error!usize {
        var at = try w.fixed(start, width.waveform_head);
        const count = try w.word(at);
        at = try w.fixed(at + width.length_word, @as(u64, count) * sample);
        at = try w.errorClusterEnd(at);
        return w.variantEnd(at, depth);
    }

    fn measureEnd(w: *Walk, flavor: Flavor, start: usize, depth: usize) Error!usize {
        switch (flavor) {
            .time_stamp => return w.fixed(start, width.time_stamp),
            .digital_data => return w.digitalTableEnd(start),
            .digital_waveform => {
                var at = try w.fixed(start, width.waveform_head);
                at = try w.digitalTableEnd(at);
                at = try w.errorClusterEnd(at);
                return w.variantEnd(at, depth);
            },
            .dynamic_data => {
                const count = try w.word(start);
                var at = start + width.length_word;
                if (count > (w.data.len - at) / width.waveform_head) return w.fail(at);
                for (0..count) |_| at = try w.waveformEnd(at, width.double, depth);
                return at;
            },
            else => return w.waveformEnd(start, sampleWidth(flavor) orelse return w.fail(start), depth),
        }
    }

    fn refnumEnd(w: *Walk, kind: RefnumKind, start: usize) Fault!usize {
        switch (kind) {
            .imaq, .visa, .ivi, .user_defined_tag => return w.counted(start),
            .user_defined_tag_flattened => {
                var at = try w.counted(start);
                at = try w.counted(at);
                at = try w.counted(at);
                return w.counted(try w.fixed(at, width.handle));
            },
            .class_instance => {
                const levels = try w.word(start);
                var at = start + width.length_word;
                if (levels == 0) return at;
                if (at >= w.data.len) return w.fail(at);
                const name_len = (1 + @as(usize, w.data[at]) + class_name_pad - 1) & ~@as(usize, class_name_pad - 1);
                at = try w.fixed(at, name_len);
                const single_zero = levels == 1 and try w.word(at) == 0 and try w.word(at + width.length_word) == 0;
                at = try w.fixed(at, @as(u64, width.class_level) * levels);
                if (single_zero) return at;
                for (0..levels) |_| at = try w.counted(at);
                return at;
            },
            else => return w.fixed(start, width.handle),
        }
    }
};

const TypeMarks = struct { types: usize, words: usize, texts: usize, deviations: usize };

fn typeMarks(b: *const Builder) TypeMarks {
    return .{ .types = b.type.items.len, .words = b.word.items.len, .texts = b.text.items.len, .deviations = b.deviation.items.len };
}

fn restoreTypes(b: *Builder, m: TypeMarks) void {
    for (b.deviation.items[m.deviations..]) |d| _ = b.overrides.remove(doc_file.overrideKey(@fromBackingInt(d.rule), d.row));
    b.type.shrinkRetainingCapacity(m.types);
    b.word.shrinkRetainingCapacity(m.words);
    b.text.shrinkRetainingCapacity(m.texts);
    b.deviation.shrinkRetainingCapacity(m.deviations);
}

pub fn flattenedEnd(b: *Builder, data: []const u8, base: u32, version: u32, at: usize, steps: *u64) error{OutOfMemory}!?usize {
    var w: Walk = .{ .b = b, .data = data, .base = base, .version = Version.of(version), .scope = .{ .first = 0, .count = 0 }, .steps = steps, .flattened = true };
    return w.variantEnd(at, 0) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fault => return null,
    };
}

pub const Context = struct {
    map: u32,
    pool: u32,
    version: u32,
};

pub const Decoded = struct { row: u32, fault_at: ?usize };

pub fn decode(b: *Builder, data: []const u8, base: u32, section: u32, context: Context, steps: *u64) error{OutOfMemory}!?Decoded {
    const m = b.type_map.items[context.map];
    const p = b.type_pool.items[context.pool];
    var w: Walk = .{ .b = b, .data = data, .base = base, .version = Version.of(context.version), .scope = .{ .first = p.types_first, .count = p.types_count }, .steps = steps };
    const pooled = p.grammar == @backingInt(types.Grammar.pool);
    if (pooled) {
        w.top_first = p.top_first;
        w.top_count = p.top_count;
    }
    const indexed = m.form == @backingInt(maps.MapForm.indexed);
    const slots_first: u32 = @intCast(b.data_slot.items.len);
    var at: usize = 0;
    var last_end: usize = 0;
    var fault: ?usize = null;
    for (0..m.entries_count) |i| {
        const e = b.type_map_entry.items[m.entries_first + i];
        const step = entry(&w, e, indexed, at) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                fault = w.fault_at;
                break;
            },
        };
        if (step.slot) |value_end| {
            try b.data_slot.append(gpa, .{ .entry = m.entries_first + @as(u32, @intCast(i)), .before = .{ .at = base + @as(u32, @intCast(last_end)), .len = @intCast(at - last_end) }, .value = .{ .at = base + @as(u32, @intCast(at)), .len = @intCast(value_end - at) } });
            last_end = value_end;
        }
        at = step.end;
    }
    if (fault == null and at != data.len) fault = at;
    const slots_count = @as(u32, @intCast(b.data_slot.items.len)) - slots_first;
    if (fault != null and slots_count == 0) return null;
    const row: u32 = @intCast(b.data_space.items.len);
    try b.data_space.append(gpa, .{ .section = section, .slots_first = slots_first, .slots_count = slots_count, .rest = .{ .at = base + @as(u32, @intCast(last_end)), .len = @intCast(data.len - last_end) } });
    return .{ .row = row, .fault_at = fault };
}

const Step = struct { end: usize, slot: ?usize };

fn entry(w: *Walk, e: rows.TypeMapEntry, indexed: bool, at: usize) Error!Step {
    const flags = e.flags;
    if (Flag.unstored3.in(flags) or Flag.unstored10.in(flags) or Flag.unstored11.in(flags)) return .{ .end = at, .slot = null };
    var index = e.type;
    if (indexed) {
        const listed = w.top_count orelse return w.fail(at);
        if (e.type == 0 or e.type > listed) return w.fail(at);
        index = w.b.word.items[w.top_first + e.type - 1].value;
    }
    const row = try w.member(w.scope, index, at);
    if (Flag.has_save_data.in(flags) or Flag.stored_value0.in(flags)) {
        const end = try w.valueEnd(w.scope, row, at, 0);
        return .{ .end = end, .slot = end };
    }
    var pos = at;
    const t = w.b.type.items[row];
    if (t.shape == @backingInt(Shape.cluster)) {
        var skip = Flag.first_member_skipped.in(flags);
        for (specialMembers(flags, w.version)) |stored| {
            if (stored >= t.words_count) continue;
            if (skip) {
                skip = false;
                continue;
            }
            const index2 = w.b.word.items[t.words_first + stored].value;
            pos = try w.valueEnd(w.scope, try w.member(w.scope, index2, pos), pos, 0);
        }
    }
    return .{ .end = pos, .slot = null };
}

pub fn encode(v: *const types.View, d: rows.DataSpace, slots: []const rows.DataSlot, out: *Out) error{OutOfMemory}!void {
    for (slots[d.slots_first..][0..d.slots_count], 0..) |s, i| {
        const at = out.at();
        try out.appendSlice(gpa, v.bytesOf(s.before));
        try out.appendSlice(gpa, v.bytesOf(s.value));
        try out.mark(.data_slot, d.slots_first + @as(u32, @intCast(i)), at);
    }
    try out.appendSlice(gpa, v.bytesOf(d.rest));
}

const own_value_depth = 1;

pub fn ownValueEnd(b: *Builder, data: []const u8, base: u32, version: u32, first: u32, count: u32, row: u32, at: usize, steps: *u64) error{OutOfMemory}!?usize {
    var w: Walk = .{ .b = b, .data = data, .base = base, .version = Version.of(version), .scope = .{ .first = first, .count = count }, .steps = steps, .flattened = true };
    return w.valueEnd(w.scope, row, at, own_value_depth) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fault => return null,
    };
}
