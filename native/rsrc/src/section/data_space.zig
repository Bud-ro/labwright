//! Reads a data-space section by walking the type map that governs it: one `data_slot` per value the
//! map lists, holding the value and the bytes before it, under a `data_space` row with the bytes after
//! the last. The same walk measures flattened values for the variant and tag-store readers, and
//! `encode` writes the slots back.

const std = @import("std");
const api = @import("../api.zig");
const doc_file = @import("../doc.zig");
const types = @import("types.zig");
const maps = @import("maps.zig");
const links = @import("links.zig");
const be32 = types.be32;
const Builder = doc_file.Builder;
const Code = types.Code;
const Flavor = types.MeasureFlavor;
const RefnumKind = types.RefnumKind;
const gpa = doc_file.gpa;
const Out = types.Out;

pub const Version = struct {
    major: u8,
    minor: u8,

    pub const variant_first: Version = .{ .major = 8, .minor = 0 };
    const pooled_variant: Version = .{ .major = 8, .minor = 6 };
    const operation_member_1: Version = .{ .major = 10, .minor = 0 };

    pub fn of(word: u32) Version {
        const v = links.Version.of(word);
        return .{ .major = v.major, .minor = v.minor };
    }

    pub fn atLeast(v: Version, o: Version) bool {
        return v.major > o.major or (v.major == o.major and v.minor >= o.minor);
    }

    fn pre86(v: Version) bool {
        return !v.atLeast(pooled_variant);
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
const class_name_pad = 4;
const dimension_mask = 0x7fffffff;
const max_depth = 64;
pub const max_steps = 1 << 24;

const operation_early = [_]u8{2};
const operation_late = [_]u8{1};
const history = [_]u8{ 1, 2, 3 };
const third = [_]u8{3};
const second = [_]u8{2};

fn specialMembers(flags: api.TypeMapFlags, version: Version) []const u8 {
    if (flags.panel_operation) return if (version.atLeast(Version.operation_member_1)) &operation_late else &operation_early;
    if (flags.chart_history) return &history;
    if (flags.member3_stored) return &third;
    if (flags.member2_stored) return &second;
    return &.{};
}

fn scalarWidth(code: Code) u8 {
    const bytes = types.scalarOf(code).width;
    return if (bytes == 0) width.widest else bytes;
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

const Scope = struct { first: u32, count: u32 };

const Fault = error{Fault};
const Error = Fault || error{OutOfMemory};

const Walk = struct {
    b: *Builder,
    data: []const u8,
    base: u32,
    version: Version,
    scope: Scope,
    top_types_first: u32 = 0,
    top_types_count: ?u32 = null,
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
        const t = w.b.tables.type.items[row];
        const code = types.codeOf(t.code);
        var at = start;
        switch (t.shape) {
            .empty => switch (code) {
                .void_type => return at,
                .boolean, .boolean_u16 => return w.fixed(at, scalarWidth(code)),
                .c_string => return w.fixed(at, width.handle),
                .variant => return w.variantEnd(at, depth + 1),
                else => return if (w.version.pre86()) w.fixed(at, width.handle) else at,
            },
            .numeric, .@"enum" => return w.fixed(at, scalarWidth(code)),
            .string => return if (code == .path) w.pathEnd(at) else w.counted(at),
            .tag => return w.counted(at),
            .array => {
                if (code == .array_data_pointer) return w.fixed(at, width.handle);
                if (code != .array) return w.fail(at);
                const element = try w.member(scope, t.a, at);
                var count: u64 = 1;
                for (0..t.words.count) |_| {
                    count *|= try w.word(at) & dimension_mask;
                    at += width.length_word;
                }
                if (count > w.data.len - at) return w.fail(at);
                return w.repeated(scope, element, count, at, depth + 1);
            },
            .cluster => {
                for (t.words.of(w.b.tables.word.items)) |index_word| {
                    const index = index_word.value;
                    at = try w.valueEnd(scope, try w.member(scope, index, at), at, depth + 1);
                }
                return at;
            },
            .measure => return w.measureEnd(@fromBackingInt(@as(u16, @truncate(t.a))), at, depth + 1),
            .refnum => return w.refnumEnd(@fromBackingInt(@as(u16, @truncate(t.a))), at),
            .pointer => return w.fixed(at, width.handle),
            .typedef => {
                if (t.b >= w.b.tables.type.items.len) return w.fail(at);
                return w.valueEnd(scope, t.b, at, depth + 1);
            },
            .unit => return w.fixed(at, scalarWidth(code)),
            .block => return w.fixed(at, t.a),
            .block_of => switch (code) {
                .aligned_block => return w.fixed(at, t.b),
                .repeated_block => return w.repeated(scope, try w.member(scope, t.a, at), t.b, at, depth + 1),
                else => return w.fail(at),
            },
            .holder => switch (code) {
                .void_block, .alignment_marker => return at,
                else => return w.fail(at),
            },
            .other => switch (code) {
                .fixed_point => return w.fixed(at, width.fixed_point),
                else => return w.fail(at),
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
                const listed = w.top_types_count orelse return w.fail(at);
                if (named.value > listed) return w.fail(at);
                const row = try w.member(w.scope, w.b.tables.word.items[w.top_types_first + named.value - 1].value, at);
                at = try w.valueEnd(w.scope, row, at, depth + 1);
            }
        } else {
            const count = try w.word(at);
            at += width.length_word;
            const m = typeMarks(w.b);
            defer restoreTypes(w.b, m);
            var d = types.Decoder.forGrammar(w.b, w.data, w.base, .variant);
            defer d.deinit();
            const first: u32 = @intCast(w.b.tables.type.items.len);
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
    return .{ .types = b.tables.type.items.len, .words = b.tables.word.items.len, .texts = b.tables.text.items.len, .deviations = b.tables.deviation.items.len };
}

fn restoreTypes(b: *Builder, m: TypeMarks) void {
    for (b.tables.deviation.items[m.deviations..]) |d| _ = b.overrides.remove(doc_file.overrideKey(d.rule, d.row.index()));
    b.tables.type.shrinkRetainingCapacity(m.types);
    b.tables.word.shrinkRetainingCapacity(m.words);
    b.tables.text.shrinkRetainingCapacity(m.texts);
    b.tables.deviation.shrinkRetainingCapacity(m.deviations);
}

pub fn flattenedEnd(b: *Builder, data: []const u8, base: u32, version: u32, at: usize, steps: *u64) error{OutOfMemory}!?usize {
    var w: Walk = .{ .b = b, .data = data, .base = base, .version = Version.of(version), .scope = .{ .first = 0, .count = 0 }, .steps = steps, .flattened = true };
    return w.variantEnd(at, 0) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fault => return null,
    };
}

const Context = struct {
    map: u32,
    pool: u32,
    version: u32,
};

const Decoded = struct { row: u32, fault_at: ?usize };

pub fn decode(b: *Builder, data: []const u8, base: u32, section: u32, context: Context, steps: *u64) error{OutOfMemory}!?Decoded {
    const m = b.tables.type_map.items[context.map];
    const p = b.tables.type_pool.items[context.pool];
    var w: Walk = .{ .b = b, .data = data, .base = base, .version = Version.of(context.version), .scope = .{ .first = p.types.first.index(), .count = p.types.count }, .steps = steps };
    if (p.grammar == .pool) {
        w.top_types_first = p.top_types.first.index();
        w.top_types_count = p.top_types.count;
    }
    const indexed = m.form == .indexed;
    const slots_first = b.tables.data_slot.items.len;
    var at: usize = 0;
    var last_end: usize = 0;
    var fault: ?usize = null;
    for (0..m.entries.count) |i| {
        const e = m.entries.nth(i).at(b.tables.type_map_entry.items);
        const step = entry(&w, e, indexed, at) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                fault = w.fault_at;
                break;
            },
        };
        if (step.slot) |value_end| {
            try b.tables.data_slot.append(gpa, .{ .entry = m.entries.nth(i), .rest = .{ .at = base + @as(u32, @intCast(last_end)), .len = @intCast(at - last_end) }, .value = .{ .at = base + @as(u32, @intCast(at)), .len = @intCast(value_end - at) } });
            last_end = value_end;
        }
        at = step.end;
    }
    if (fault == null and at != data.len) fault = at;
    const slots_count: u32 = @intCast(b.tables.data_slot.items.len - slots_first);
    if (fault != null and slots_count == 0) return null;
    const row: u32 = @intCast(b.tables.data_space.items.len);
    try b.tables.data_space.append(gpa, .{ .section = .of(section), .slots = .{ .first = .of(slots_first), .count = slots_count }, .rest = .{ .at = base + @as(u32, @intCast(last_end)), .len = @intCast(data.len - last_end) } });
    return .{ .row = row, .fault_at = fault };
}

const Step = struct { end: usize, slot: ?usize };

fn entry(w: *Walk, e: api.TypeMapEntry, indexed: bool, at: usize) Error!Step {
    const flags = e.flags;
    if (flags.bit3 or flags.bit10 or flags.bit11) return .{ .end = at, .slot = null };
    var index = e.type_index;
    if (indexed) {
        const listed = w.top_types_count orelse return w.fail(at);
        if (e.type_index == 0 or e.type_index > listed) return w.fail(at);
        index = w.b.tables.word.items[w.top_types_first + e.type_index - 1].value;
    }
    const row = try w.member(w.scope, index, at);
    if (flags.has_save_data or flags.whole_value) {
        const end = try w.valueEnd(w.scope, row, at, 0);
        return .{ .end = end, .slot = end };
    }
    var pos = at;
    const t = w.b.tables.type.items[row];
    if (t.shape == .cluster) {
        var skip = flags.first_member_skipped;
        for (specialMembers(flags, w.version)) |stored| {
            if (stored >= t.words.count) continue;
            if (skip) {
                skip = false;
                continue;
            }
            const index2 = t.words.nth(stored).at(w.b.tables.word.items).value;
            pos = try w.valueEnd(w.scope, try w.member(w.scope, index2, pos), pos, 0);
        }
    }
    return .{ .end = pos, .slot = if (pos != at) pos else null };
}

pub fn encode(v: *const types.View, d: api.DataSpace, slots: []const api.DataSlot, out: *Out) error{OutOfMemory}!void {
    for (d.slots.of(slots), d.slots.first.index()..) |s, i| {
        const row: u32 = @intCast(i);
        const at = out.at();
        try out.appendSlice(gpa, v.bytesOf(s.rest));
        try out.markField(.data_slot, row, "rest", at);
        const value_at = out.at();
        try out.appendSlice(gpa, v.bytesOf(s.value));
        try out.markField(.data_slot, row, "value", value_at);
        try out.mark(.data_slot, row, at);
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
