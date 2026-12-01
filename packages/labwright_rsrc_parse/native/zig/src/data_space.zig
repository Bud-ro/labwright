const std = @import("std");
const Allocator = std.mem.Allocator;
const builder = @import("builder.zig");
const bytes = @import("bytes.zig");
const catalogue = @import("catalogue.zig");
const t = @import("tables.zig");
const type_map = @import("type_map.zig");
const types = @import("types.zig");

const Code = types.Code;
const Flag = catalogue.TypeMapFlag;
const Flavor = catalogue.ViMeasureDataFlavor;
const RefnumKind = types.RefnumKind;
const Tag = catalogue.BlockTag;

pub const Version = struct {
    major: u8,
    minor: u8,

    pub const word_len = 4;
    pub const variant_first: Version = .{ .major = 8, .minor = 0 };
    pub const pooled_variant: Version = .{ .major = 8, .minor = 6 };
    pub const operation_member_1: Version = .{ .major = 10, .minor = 0 };

    const digit_bits = 4;
    const digit_mask = 0x0f;
    const decimal = 10;

    pub fn of(word: u32) Version {
        const major: u8 = @truncate(word >> 24);
        const minor: u8 = @truncate(word >> 16);
        return .{ .major = (major >> digit_bits) * decimal + (major & digit_mask), .minor = minor >> digit_bits };
    }

    pub fn isAtLeast(version: Version, other: Version) bool {
        return version.major > other.major or (version.major == other.major and version.minor >= other.minor);
    }
};

pub const VersionWord = struct {
    major: u8,
    minor: u8,
    patch: u8,
    stage: catalogue.ViVersionStage,
    build: u8,

    pub fn of(word: u32) VersionWord {
        const numbered: Version = .of(word);
        const minor_patch: u8 = @truncate(word >> 16);
        return .{ .major = numbered.major, .minor = numbered.minor, .patch = minor_patch & Version.digit_mask, .stage = @fromBackingInt(@as(u8, @truncate(word >> 8))), .build = @truncate(word) };
    }

    pub fn version(word: VersionWord) Version {
        return .{ .major = word.major, .minor = word.minor };
    }
};

pub const width = struct {
    pub const length_word = 4;
    pub const handle = 4;
    pub const time_stamp = 16;
    pub const waveform_head = 24;
    pub const error_head = 5;
    pub const fixed_point = 8;
    pub const path_head = 8;
    pub const class_level = 8;
    pub const min_attribute = 8;
    pub const min_waveform = waveform_head;
    pub const table_dimensions = 8;
};

pub const path = struct {
    pub const magic = "PTH";
    pub const first_form = '0';
    pub const last_form = '2';
    pub const length = 4;
};

pub const block = struct {
    pub const size = types.head.len;
    pub const client = types.head.len + 4;
    pub const sized_len = client;
    pub const repeated_len = client + 2;
};

pub const class_name = struct {
    pub const pad = 4;
};

const dimension_mask = 0x7fffffff;
const double_width = 8;

const operation_early = [_]u8{2};
const operation_late = [_]u8{1};
const history = [_]u8{ 1, 2, 3 };
const third = [_]u8{3};
const second = [_]u8{2};

fn set(flags: u32, flag: Flag) bool {
    return flags & flag.code() != 0;
}

pub fn specialMembers(flags: u32, version: Version) []const u8 {
    if (set(flags, .front_panel_operation)) return if (version.isAtLeast(.operation_member_1)) &operation_late else &operation_early;
    if (set(flags, .chart_history)) return &history;
    if (set(flags, .member3_stored)) return &third;
    if (set(flags, .member2_stored)) return &second;
    return &.{};
}

pub fn scalarWidth(code: Code) u8 {
    return switch (code) {
        .i8, .u8, .enum_u8, .boolean => 1,
        .i16, .u16, .enum_u16, .boolean_u16 => 2,
        .i32, .u32, .sgl, .enum_u32, .unit_sgl => 4,
        .i64, .u64, .dbl, .complex_sgl, .unit_dbl, .unit_complex_sgl => 8,
        .ext, .complex_dbl, .unit_ext, .unit_complex_dbl => 16,
        else => 32,
    };
}

pub fn sampleWidth(flavor: Flavor) ?u8 {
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

pub const Context = struct {
    map: ?usize = null,
    pool: ?usize = null,
    version: u32 = 0,
    fault: t.DataSpaceFault = .none,
};

pub fn versionWord(stored: []const u8) ?u32 {
    return if (stored.len >= Version.word_len) bytes.be32(stored, 0) else null;
}

pub fn fileVersion(b: *const builder.Builder, file: []const u8) ?u32 {
    const sections = b.lists.section.slice();
    const row = std.mem.indexOfScalar(u32, sections.items(.tag), Tag.vers.word()) orelse return null;
    return versionWord(file[sections.items(.stored_at)[row]..][0..sections.items(.stored_len)[row]]);
}

const Contexts = struct {
    version: ?u32,
    pool_section: bool,
    pool: ?usize = null,
    last_of_index: std.AutoHashMapUnmanaged(u32, usize) = .empty,

    fn init(b: *const builder.Builder, file: []const u8) Allocator.Error!Contexts {
        const sections = b.lists.section.slice();
        const pool_section = std.mem.indexOfScalar(u32, sections.items(.tag), Tag.vctp.word());
        var contexts: Contexts = .{ .version = fileVersion(b, file), .pool_section = pool_section != null };
        errdefer contexts.last_of_index.deinit(b.gpa);
        const pools = b.lists.type_pool.slice();
        if (pool_section) |row| for (pools.items(.section), pools.items(.frame), 0..) |held, frame, pool| {
            if (@backingInt(held) == row and frame == .pool) contexts.pool = pool;
        };
        for (b.lists.type_map.items(.section), 0..) |section, map| try contexts.last_of_index.put(b.gpa, sections.items(.index)[@backingInt(section)], map);
        return contexts;
    }

    fn of(contexts: *const Contexts, b: *const builder.Builder, section: usize) Context {
        var context: Context = .{ .version = contexts.version orelse 0 };
        if (contexts.version == null) context.fault = .no_version;
        const maps = b.lists.type_map.slice();
        if (maps.len == 0) {
            if (context.fault == .none) context.fault = .no_map;
            return context;
        }
        const map = contexts.last_of_index.get(b.lists.section.items(.index)[section]) orelse 0;
        context.map = map;
        if (maps.items(.form)[map] == .inlined) {
            const pool = @backingInt(maps.items(.pool)[map]);
            if (pool >= 0) context.pool = @intCast(pool);
        } else context.pool = contexts.pool;
        if (context.fault != .none) return context;
        if (maps.items(.fault)[map] != .none) {
            context.fault = .context;
        } else if (context.pool) |pool| {
            if (b.lists.type_pool.items(.fault)[pool] != .none) context.fault = .context;
        } else context.fault = if (contexts.pool_section) .context else .no_pool;
        return context;
    }
};

const Scope = struct {
    first: usize,
    count: usize,
    data: []const u8,
};

const Marks = struct {
    pools: usize,
    types: usize,
    words: usize,
    texts: usize,

    fn take(b: *const builder.Builder) Marks {
        return .{ .pools = b.lists.type_pool.len, .types = b.lists.type.len, .words = b.lists.type_word.len, .texts = b.lists.type_text.len };
    }

    fn restore(marks: Marks, b: *builder.Builder) void {
        builder.truncate(t.TypePool, &b.lists.type_pool, marks.pools);
        builder.truncate(t.Type, &b.lists.type, marks.types);
        builder.truncate(t.TypeWord, &b.lists.type_word, marks.words);
        builder.truncate(t.TypeText, &b.lists.type_text, marks.texts);
    }
};

const Walk = struct {
    b: *builder.Builder,
    data: []const u8,
    section: usize,
    version: Version,
    scope: Scope,
    steps: *u64,
    top_level_first: usize = 0,
    top_level_count: ?usize = null,
    flattened: bool = false,
    fault: t.DataSpaceFault = .none,
    fault_at: usize = 0,

    const Error = Allocator.Error || error{Fault};

    fn fail(w: *Walk, fault: t.DataSpaceFault, at: usize) error{Fault} {
        w.fault = fault;
        w.fault_at = @min(at, w.data.len);
        return error.Fault;
    }

    fn fixed(w: *Walk, at: usize, len: u64) Error!usize {
        if (len > w.data.len - at) return w.fail(.value, at);
        return at + @as(usize, @intCast(len));
    }

    fn word(w: *Walk, at: usize) Error!u32 {
        if (width.length_word > w.data.len - at) return w.fail(.value, at);
        return bytes.be32(w.data, at);
    }

    fn packedWord(w: *Walk, at: usize) Error!type_map.Word {
        return type_map.packedWord(w.data, at) orelse w.fail(.value, at);
    }

    fn counted(w: *Walk, at: usize) Error!usize {
        const len = try w.word(at);
        return w.fixed(at + width.length_word, len);
    }

    fn pathEnd(w: *Walk, at: usize) Error!usize {
        if (width.path_head > w.data.len - at) return w.fail(.value, at);
        const form = w.data[at + path.magic.len];
        if (!std.mem.eql(u8, w.data[at..][0..path.magic.len], path.magic) or form < path.first_form or form > path.last_form) return w.fail(.value, at);
        return w.fixed(at + width.path_head, bytes.be32(w.data, at + path.length));
    }

    fn member(w: *Walk, scope: Scope, index: u32, at: usize) Error!usize {
        if (index >= scope.count) return w.fail(.entry_type, at);
        return scope.first + index;
    }

    fn repeated(w: *Walk, scope: Scope, row: usize, count: usize, start: usize, depth: usize) Error!usize {
        var at = start;
        for (0..count) |_| {
            const next = try w.valueEnd(scope, row, at, depth);
            if (next == at) break;
            at = next;
        }
        return at;
    }

    fn valueEnd(w: *Walk, scope: Scope, row: usize, start: usize, depth: usize) Error!usize {
        if (depth > t.max_value_depth) return w.fail(.depth, start);
        if (w.steps.* == 0) return w.fail(.work, start);
        w.steps.* -= 1;
        const lists = &w.b.lists;
        const code: Code = @fromBackingInt(lists.type.items(.code)[row]);
        const value = lists.type.items(.value)[row];
        var at = start;
        switch (lists.type.items(.shape)[row]) {
            .empty => switch (code) {
                .void_type => return at,
                .boolean, .boolean_u16 => return w.fixed(at, scalarWidth(code)),
                .c_string => return w.fixed(at, width.handle),
                .variant => return w.variantEnd(at, depth + 1),
                else => return if (w.version.isAtLeast(.pooled_variant)) at else w.fixed(at, width.handle),
            },
            .numeric, .enumeration, .unit => return w.fixed(at, scalarWidth(code)),
            .string => return if (code == .path) w.pathEnd(at) else w.counted(at),
            .tag => return w.counted(at),
            .array => {
                if (code == .array_data_pointer) return w.fixed(at, width.handle);
                if (code != .array) return w.fail(.unstored_type, at);
                const element = try w.member(scope, value, at);
                var count: u64 = 1;
                for (0..lists.type.items(.words_count)[row]) |_| {
                    count *|= try w.word(at) & dimension_mask;
                    at += width.length_word;
                }
                if (count > w.data.len - at) return w.fail(.value, at);
                return w.repeated(scope, element, @intCast(count), at, depth + 1);
            },
            .cluster => {
                const first = lists.type.items(.words_first)[row];
                for (0..lists.type.items(.words_count)[row]) |index| {
                    at = try w.valueEnd(scope, try w.member(scope, w.b.lists.type_word.items(.value)[first + index], at), at, depth + 1);
                }
                return at;
            },
            .measure_data => return w.measureEnd(@fromBackingInt(@intCast(value)), at, depth + 1),
            .refnum => return w.refnumEnd(@fromBackingInt(@intCast(value)), at),
            .pointer_to => return w.fixed(at, width.handle),
            .typedef => return w.valueEnd(scope, @intCast(@backingInt(lists.type.items(.base)[row])), at, depth + 1),
            .unknown => {
                const descriptor = scope.data[lists.type.items(.bytes_at)[row]..][0..lists.type.items(.bytes_len)[row]];
                switch (code) {
                    .void_block, .alignment_marker => return at,
                    .fixed_point => return w.fixed(at, width.fixed_point),
                    .block, .aligned_block => {
                        if (descriptor.len < block.sized_len) return w.fail(.unstored_type, at);
                        return w.fixed(at, bytes.be32(descriptor, block.size));
                    },
                    .repeated_block => {
                        if (descriptor.len < block.repeated_len) return w.fail(.unstored_type, at);
                        const client = try w.member(scope, bytes.be16(descriptor, block.client), at);
                        return w.repeated(scope, client, bytes.be32(descriptor, block.size), at, depth + 1);
                    },
                    else => return w.fail(.unstored_type, at),
                }
            },
            .function, .poly_vi => return w.fail(.unstored_type, at),
        }
    }

    fn variantEnd(w: *Walk, start: usize, depth: usize) Error!usize {
        if (depth > t.max_value_depth) return w.fail(.depth, start);
        const saved: Version = .of(try w.word(start));
        if (!saved.isAtLeast(.variant_first)) return w.fail(.value, start);
        var at = start + Version.word_len;
        if (!w.flattened and saved.isAtLeast(.pooled_variant)) {
            const named = try w.packedWord(at);
            at = named.end;
            if (named.value != 0) {
                const listed = w.top_level_count orelse return w.fail(.entry_type, at);
                if (named.value > listed) return w.fail(.entry_type, at);
                const row = try w.member(w.scope, w.b.lists.type_word.items(.value)[w.top_level_first + named.value - 1], at);
                at = try w.valueEnd(w.scope, row, at, depth + 1);
            }
        } else {
            const count = try w.word(at);
            at += width.length_word;
            const marks: Marks = .take(w.b);
            defer marks.restore(w.b);
            try types.decodeRun(w.b, w.data, w.section, .{ .frame = .inline_run, .at = @intCast(at), .count = count });
            const pools = w.b.lists.type_pool.slice();
            if (pools.items(.fault)[marks.pools] != .none) return w.fail(.value, pools.items(.fault_at)[marks.pools]);
            const own: Scope = .{ .first = pools.items(.types_first)[marks.pools], .count = pools.items(.types_count)[marks.pools], .data = w.data };
            at = pools.items(.descriptors_at)[marks.pools] + pools.items(.descriptors_len)[marks.pools];
            const has_value = try w.packedWord(at);
            at = has_value.end;
            if (has_value.value != 0) {
                const index = try w.packedWord(at);
                at = index.end;
                at = try w.valueEnd(own, try w.member(own, index.value, at), at, depth + 1);
            }
        }
        const attributes = try w.word(at);
        at += width.length_word;
        if (attributes > (w.data.len - at) / width.min_attribute) return w.fail(.value, at);
        for (0..attributes) |_| {
            at = try w.counted(at);
            at = try w.variantEnd(at, depth + 1);
        }
        return at;
    }

    fn errorClusterEnd(w: *Walk, at: usize) Error!usize {
        return w.counted(try w.fixed(at, width.error_head));
    }

    fn digitalTableEnd(w: *Walk, start: usize) Error!usize {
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
                if (count > (w.data.len - at) / width.min_waveform) return w.fail(.value, at);
                for (0..count) |_| at = try w.waveformEnd(at, double_width, depth);
                return at;
            },
            else => return w.waveformEnd(start, sampleWidth(flavor) orelse return w.fail(.unstored_type, start), depth),
        }
    }

    fn refnumEnd(w: *Walk, kind: RefnumKind, start: usize) Error!usize {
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
                if (at >= w.data.len) return w.fail(.value, at);
                const name_len = (1 + @as(usize, w.data[at]) + class_name.pad - 1) & ~@as(usize, class_name.pad - 1);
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

    fn slot(w: *Walk, entry: usize, top_level: usize, at: usize, end: usize) void {
        const list = &w.b.lists.data_space_slot;
        const row = list.len;
        list.len = row + 1;
        list.items(.entry)[row] = @intCast(entry);
        list.items(.top_level)[row] = @intCast(top_level);
        list.items(.bytes_at)[row] = @intCast(at);
        list.items(.bytes_len)[row] = @intCast(end - at);
    }

    fn run(w: *Walk, map: usize) Error!void {
        const lists = &w.b.lists;
        const maps = lists.type_map.slice();
        const first = maps.items(.entries_first)[map];
        const count = maps.items(.entries_count)[map];
        const shift = maps.items(.index_shift)[map];
        const inlined = maps.items(.form)[map] == .inlined;
        try builder.reserve(t.DataSpaceSlot, &lists.data_space_slot, w.b.gpa, count);
        var at: usize = 0;
        for (0..count) |entry| {
            const flags = lists.type_map_entry.items(.flags)[first + entry];
            if (set(flags, .unstored3) or set(flags, .unstored10) or set(flags, .unstored11)) continue;
            var top_level: usize = lists.type_map_entry.items(.type_index)[first + entry];
            var index: u32 = @intCast(top_level);
            if (!inlined) {
                const listed = w.top_level_count.?;
                const position = @as(u64, shift) + entry;
                if (position == 0 or position > listed) return w.fail(.entry_type, at);
                top_level = @intCast(position - 1);
                index = lists.type_word.items(.value)[w.top_level_first + top_level];
            }
            const row = try w.member(w.scope, index, at);
            if (set(flags, .has_save_data) or set(flags, .stored_value0)) {
                const end = try w.valueEnd(w.scope, row, at, 0);
                w.slot(entry, top_level, at, end);
                at = end;
            } else if (lists.type.items(.shape)[row] == .cluster) {
                var skip = set(flags, .first_member_skipped);
                const members_first = lists.type.items(.words_first)[row];
                const members = lists.type.items(.words_count)[row];
                for (specialMembers(flags, w.version)) |stored| {
                    if (stored >= members) continue;
                    if (skip) {
                        skip = false;
                        continue;
                    }
                    at = try w.valueEnd(w.scope, try w.member(w.scope, lists.type_word.items(.value)[members_first + stored], at), at, 0);
                }
            }
        }
        if (at != w.data.len) return w.fail(.tail, at);
    }
};

pub const Flattened = struct {
    end: ?usize,
    fault_at: usize = 0,
};

pub fn stepsOver(len: u64) u64 {
    return t.value_steps_per_byte * len;
}

pub fn flattenedEnd(b: *builder.Builder, data: []const u8, section: usize, version: Version, at: usize, steps: *u64) Allocator.Error!Flattened {
    var walk: Walk = .{ .b = b, .data = data, .section = section, .version = version, .scope = .{ .first = 0, .count = 0, .data = data }, .steps = steps, .flattened = true };
    const end = walk.variantEnd(at, 0) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fault => return .{ .end = null, .fault_at = walk.fault_at },
    };
    return .{ .end = end };
}

pub fn decode(b: *builder.Builder, data: []const u8, pool_data: []const u8, section: usize, context: Context, steps: *u64) Allocator.Error!void {
    const lists = &b.lists;
    const slots = lists.data_space_slot.len;
    var decoded: t.DataSpace = .{
        .section = @fromBackingInt(@intCast(section)),
        .fault_at = 0,
        .map = if (context.map) |map| @fromBackingInt(@intCast(map)) else .none,
        .pool = if (context.pool) |pool| @fromBackingInt(@intCast(pool)) else .none,
        .version = context.version,
        .slots_first = @intCast(slots),
        .slots_count = 0,
        .fault = context.fault,
    };
    if (context.fault == .none) {
        const pool = context.pool.?;
        const pools = lists.type_pool.slice();
        var walk: Walk = .{
            .b = b,
            .data = data,
            .section = section,
            .version = .of(context.version),
            .scope = .{ .first = pools.items(.types_first)[pool], .count = pools.items(.types_count)[pool], .data = pool_data },
            .steps = steps,
        };
        if (pools.items(.frame)[pool] == .pool) {
            walk.top_level_first = pools.items(.top_level_first)[pool];
            walk.top_level_count = pools.items(.top_level_count)[pool];
        }
        walk.run(context.map.?) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                builder.truncate(t.DataSpaceSlot, &lists.data_space_slot, slots);
                decoded.fault = walk.fault;
                decoded.fault_at = @intCast(walk.fault_at);
            },
        };
    }
    decoded.slots_count = @intCast(lists.data_space_slot.len - slots);
    const row = try builder.add(t.DataSpace, &lists.data_space, b.gpa);
    lists.data_space.set(row, decoded);
}

pub fn decodeSpaces(b: *builder.Builder, file: []const u8, budget: *u64) Allocator.Error!void {
    var slot_budget: u64 = @min(@as(u64, file.len) + b.inflated.len, std.math.maxInt(u32));
    var steps = b.valueSteps(file);
    defer b.value_steps = steps;
    var contexts: Contexts = try .init(b, file);
    defer contexts.last_of_index.deinit(b.gpa);
    for (0..b.lists.section.len) |row| {
        const sections = b.lists.section.slice();
        if (sections.items(.tag)[row] != Tag.dfds.word()) continue;
        const context = contexts.of(b, row);
        const len = sections.items(.body_len)[row];
        const entries: u64 = if (context.map) |map| b.lists.type_map.items(.entries_count)[map] else 0;
        if (len > budget.* or entries > slot_budget) continue;
        budget.* -= len;
        slot_budget -= entries;
        const held: usize = if (context.pool) |pool| @backingInt(b.lists.type_pool.items(.section)[pool]) else row;
        try decode(b, bodyOf(b, file, row), bodyOf(b, file, held), row, context, &steps);
    }
}

fn bodyOf(b: *const builder.Builder, file: []const u8, row: usize) []const u8 {
    const sections = b.lists.section.slice();
    const arena = if (sections.items(.compressed)[row] != 0) b.inflated else file;
    return arena[sections.items(.body_at)[row]..][0..sections.items(.body_len)[row]];
}
