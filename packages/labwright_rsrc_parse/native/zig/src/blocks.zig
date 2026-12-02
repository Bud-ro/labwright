const std = @import("std");
const Allocator = std.mem.Allocator;
const Endian = std.builtin.Endian;
const builder = @import("builder.zig");
const bytes_of = @import("bytes.zig");
const catalogue = @import("catalogue.zig");
const compiled_code = @import("compiled_code.zig");
const container = @import("container.zig");
const data_space = @import("data_space.zig");
const types = @import("types.zig");
const layouts = @import("block_layouts.zig");
const links = @import("links.zig");
const t = @import("tables.zig");

pub const Word = enum {
    u8,
    u16,
    u32,
    i16,
    i32,

    pub fn Int(comptime word: Word) type {
        return switch (word) {
            .u8 => u8,
            .u16 => u16,
            .u32 => u32,
            .i16 => i16,
            .i32 => i32,
        };
    }

    pub fn len(word: Word) usize {
        return switch (word) {
            inline else => |w| @sizeOf(w.Int()),
        };
    }
};

pub const Scalar = struct {
    word: Word,
    endian: Endian = .big,

    pub fn get(comptime scalar: Scalar, body: []const u8, at: usize) scalar.word.Int() {
        const T = scalar.word.Int();
        return std.mem.readInt(T, body[at..][0..@sizeOf(T)], scalar.endian);
    }

    pub fn put(comptime scalar: Scalar, body: []u8, at: usize, value: scalar.word.Int()) void {
        const T = scalar.word.Int();
        std.mem.writeInt(T, body[at..][0..@sizeOf(T)], value, scalar.endian);
    }

    pub fn bits(scalar: Scalar, body: []const u8, at: usize) u32 {
        return switch (scalar.word) {
            inline else => |w| {
                const T = w.Int();
                const U = @Int(.unsigned, @bitSizeOf(T));
                return @as(U, @bitCast(std.mem.readInt(T, body[at..][0..@sizeOf(T)], scalar.endian)));
            },
        };
    }

    pub fn code(scalar: Scalar, value: u32) i64 {
        return switch (scalar.word) {
            inline else => |w| @as(w.Int(), @bitCast(@as(@Int(.unsigned, @bitSizeOf(w.Int())), @truncate(value)))),
        };
    }
};

pub fn holdsLength(scalar: Scalar, body: []const u8, at: usize) bool {
    return at + scalar.word.len() <= body.len and scalar.bits(body, at) == body.len;
}

pub fn holdsBytes(body: []const u8, at: usize, bytes: []const u8) bool {
    return at <= body.len and std.mem.startsWith(u8, body[at..], bytes);
}

pub fn fourCc(comptime text: *const [4]u8) u32 {
    return std.mem.readInt(u32, text, .big);
}

pub const Version = data_space.Version;
pub const VersionWord = data_space.VersionWord;

pub const version_scalar: Scalar = .{ .word = .u32 };

pub fn codesOf(comptime Catalogue: type) []const i64 {
    const members = @typeInfo(Catalogue).@"enum".field_values;
    comptime var codes: [members.len]i64 = undefined;
    inline for (members, &codes) |member, *code| code.* = member;
    const listed = codes;
    return &listed;
}

pub const float_len = @sizeOf(f32);
pub const pascal_length_len = @sizeOf(u8);

pub const length_scalar: Scalar = .{ .word = .u32 };

pub const Framing = enum { inclusive, bare, length_prefixed };

pub const Framings = struct {
    bare_from: Version,
    length_prefixed_from: Version,

    pub fn of(framings: Framings, version: Version) Framing {
        if (version.isAtLeast(framings.length_prefixed_from)) return .length_prefixed;
        return if (version.isAtLeast(framings.bare_from)) .bare else .inclusive;
    }
};

pub const Context = struct {
    gpa: Allocator,
    version: ?Version,
};

pub const Located = struct {
    run: u8,
    offset: u8,

    pub const unlocated = 0;
};

pub const Until = struct {
    field: u8,
    last: u32,
};

pub const Extent = union(enum) {
    fixed: u32,
    counted: u8,
    rest,
    located: Located,
    until: Until,
    sized: u8,
};

pub const Product = struct {
    factors: []const u8,
    over: u32,
};

pub const Kind = union(enum) {
    int: Scalar,
    version,
    float: Endian,
    constant: []const u8,
    bytes: Extent,
    unknown: struct { extent: Extent, lead: ?u8 = null },
    words: struct { scalar: Scalar, extent: Extent, rising: bool = false, stride: u32 = 1 },
    pstr,
    slot_pstr: u32,
    pstrs: Extent,
    records: struct { fields: []const Field, extent: Extent },
    variant: Framings,
    types: Pooled,
};

pub const Pooled = struct {
    pooled_from: Version,
    top_level: u32,

    pub fn frame(pooled: Pooled, version: Version) t.TypeFrame {
        return if (version.isAtLeast(pooled.pooled_from)) .pool else .inline_pool;
    }
};

pub const ZeroFill = struct {
    from: u8,
    unit: u32,
};

pub const Field = struct {
    name: []const u8,
    kind: Kind,
    optional: bool = false,
    of: ?[]const i64 = null,
    repeats: ?u8 = null,
    product: ?Product = null,
    spans_rest: bool = false,
    multiple_of: ?u32 = null,
    zero_fill: ?ZeroFill = null,
};

pub fn fixedLen(field: Field) ?usize {
    return switch (field.kind) {
        .int => |scalar| scalar.word.len(),
        .version => version_scalar.word.len(),
        .float => float_len,
        .constant => |bytes| bytes.len,
        .slot_pstr => |slot| slot,
        .bytes => |extent| fixedCount(extent),
        .unknown => |unknown| fixedCount(unknown.extent),
        .words => |words| if (fixedCount(words.extent)) |count| count * words.scalar.word.len() else null,
        .pstr, .pstrs, .variant, .types => null,
        .records => |records| if (fixedCount(records.extent)) |count| count * (fixedLenOf(records.fields) orelse return null) else null,
    };
}

pub fn fixedLenOf(list: []const Field) ?usize {
    var total: usize = 0;
    for (list) |field| {
        if (field.optional) return null;
        total += fixedLen(field) orelse return null;
    }
    return total;
}

fn fixedCount(extent: Extent) ?usize {
    return switch (extent) {
        .fixed => |count| count,
        .counted, .rest, .located, .until, .sized => null,
    };
}

fn fixedOffset(list: []const Field, index: usize) usize {
    var at: usize = 0;
    for (list[0..index]) |field| at += fixedLen(field).?;
    return at;
}

pub fn minLenOf(list: []const Field) usize {
    var total: usize = 0;
    for (list) |field| {
        if (field.optional) break;
        total += switch (field.kind) {
            .int => |scalar| scalar.word.len(),
            .version => version_scalar.word.len(),
            .float => float_len,
            .constant => |bytes| bytes.len,
            .bytes => |extent| fixedCount(extent) orelse 0,
            .unknown => |unknown| fixedCount(unknown.extent) orelse @intFromBool(unknown.lead != null),
            .words => |words| (fixedCount(words.extent) orelse 0) * words.scalar.word.len(),
            .pstr => pascal_length_len,
            .slot_pstr => |slot| slot,
            .pstrs => |extent| (fixedCount(extent) orelse 0) * pascal_length_len,
            .records => |records| (fixedCount(records.extent) orelse 0) * minLenOf(records.fields),
            .variant => length_scalar.word.len(),
            .types => 0,
        };
    }
    return total;
}

pub fn markSlots(list: []const Field) usize {
    var slots: usize = 0;
    var variable = false;
    for (list) |field| {
        slots += @intFromBool(variable);
        variable = variable or fixedLen(field) == null;
    }
    return slots;
}

pub fn readsVersion(list: []const Field) bool {
    for (list) |field| {
        switch (field.kind) {
            .variant => return true,
            .records => |records| if (readsVersion(records.fields)) return true,
            else => {},
        }
    }
    return false;
}

const Walk = struct {
    body: []const u8,
    context: ?Context = null,
    types: ?*builder.Builder = null,
    items_first: usize = 0,
    section: usize = 0,
    steps: *u64,
    undecoded: usize = 0,
    fault: t.BlockFault = .none,
    fault_at: usize = 0,

    const Error = error{Fault} || Allocator.Error;

    fn item(w: *Walk, at: usize) Allocator.Error!void {
        const b = w.types orelse return;
        const row = try builder.add(t.BlockItem, &b.lists.block_item, b.gpa);
        b.lists.block_item.items(.at)[row] = @intCast(at);
    }

    fn mark(w: *Walk, slot: usize, at: usize) void {
        const b = w.types orelse return;
        b.lists.block_item.items(.at)[w.items_first + slot] = @intCast(at);
    }

    fn flattened(w: *Walk, context: Context, version: Version, at: usize) Error!usize {
        var scratch: builder.Builder = .{ .gpa = context.gpa };
        defer scratch.deinit();
        const walked = try data_space.flattenedEnd(w.types orelse &scratch, w.body, w.section, version, at, w.steps);
        return walked.end orelse w.fail(.variant, walked.fault_at);
    }

    fn fail(w: *Walk, fault: t.BlockFault, at: usize) error{Fault} {
        w.fault = fault;
        w.fault_at = @min(at, w.body.len);
        return error.Fault;
    }

    fn elements(w: *Walk, extent: Extent, list: []const Field, starts: []const u32, at: usize, unit: usize) Error!?usize {
        const left = w.body.len - at;
        switch (extent) {
            .fixed => |count| {
                if (count > left / @max(unit, 1)) return w.fail(.truncated, at);
                return count;
            },
            .counted => |index| {
                const count = list[index].kind.int.bits(w.body, starts[index]);
                if (count > left / @max(unit, 1)) return w.fail(.extent, starts[index]);
                return count;
            },
            .rest => {
                if (unit == 0) return null;
                if (left % unit != 0) return w.fail(.tail, w.body.len - left % unit);
                return left / unit;
            },
            .sized => |index| {
                const stated = list[index].kind.int.bits(w.body, starts[index]);
                const held = at - starts[0];
                if (stated < held or stated - held > left) return w.fail(.extent, starts[index]);
                return stated - held;
            },
            .located, .until => unreachable,
        }
    }

    fn agrees(w: *Walk, list: []const Field, starts: []const u32, index: usize, scalar: Scalar, value: u32) bool {
        const field = list[index];
        if (field.of) |codes| {
            if (std.mem.indexOfScalar(i64, codes, scalar.code(value)) == null) return false;
        }
        if (field.multiple_of) |unit| {
            if (value % unit != 0) return false;
        }
        if (field.repeats) |first| {
            if (list[first].kind.int.bits(w.body, starts[first]) != value) return false;
        }
        if (field.product) |product| {
            var total: u64 = 1;
            for (product.factors) |factor| total *= list[factor].kind.int.bits(w.body, starts[factor]);
            if (scalar.code(value) != total / product.over) return false;
        }
        return true;
    }

    fn locatedStrings(w: *Walk, located: Located, list: []const Field, starts: []const u32, at: usize) Error!usize {
        const record = list[located.run].kind.records.fields;
        const size = fixedLenOf(record).?;
        const scalar = record[located.offset].kind.int;
        var holder = starts[located.run] + fixedOffset(record, located.offset);
        var end = at;
        while (holder < starts[located.run + 1]) : (holder += size) {
            const stated = scalar.bits(w.body, holder);
            if (stated == Located.unlocated) continue;
            if (stated != end) return w.fail(.value, holder);
            try w.item(end);
            end = try w.pascal(end);
        }
        return end;
    }

    fn until(w: *Walk, record: []const Field, ending: Until, at: usize) Error!usize {
        var inner: [layouts.max_fields + 1]u32 = undefined;
        var end = at;
        while (true) {
            if (end == w.body.len) return w.fail(.truncated, end);
            try w.item(end);
            end = try w.fields(record, end, &inner, false);
            if (record[ending.field].kind.int.bits(w.body, inner[ending.field]) == ending.last) return end;
        }
    }

    fn pascal(w: *Walk, at: usize) Error!usize {
        if (at >= w.body.len) return w.fail(.truncated, at);
        const end = at + pascal_length_len + w.body[at];
        if (end > w.body.len) return w.fail(.extent, at);
        return end;
    }

    fn one(w: *Walk, list: []const Field, starts: []const u32, index: usize, at: usize) Error!usize {
        const body = w.body;
        switch (list[index].kind) {
            .int => |scalar| {
                const end = at + scalar.word.len();
                if (end > body.len) return w.fail(.truncated, at);
                if (!w.agrees(list, starts, index, scalar, scalar.bits(body, at))) return w.fail(.value, at);
                return end;
            },
            .version => {
                const end = at + version_scalar.word.len();
                if (end > body.len) return w.fail(.truncated, at);
                return end;
            },
            .float => {
                const end = at + float_len;
                if (end > body.len) return w.fail(.truncated, at);
                return end;
            },
            .constant => |bytes| {
                if (bytes.len > body.len - at) return w.fail(.truncated, at);
                if (!std.mem.eql(u8, body[at..][0..bytes.len], bytes)) return w.fail(.value, at);
                return at + bytes.len;
            },
            .bytes => |extent| {
                const count = (try w.elements(extent, list, starts, at, 1)).?;
                if (list[index].zero_fill) |fill| if (count != 0) {
                    if (std.mem.indexOfNone(u8, body[at..][0..count], &.{0})) |filled| return w.fail(.value, at + filled);
                    if ((at + count - starts[fill.from]) % fill.unit != 0) return w.fail(.extent, at);
                };
                return at + count;
            },
            .unknown => |unknown| {
                const count = (try w.elements(unknown.extent, list, starts, at, 1)).?;
                if (unknown.lead) |lead| {
                    if (count == 0 or body[at] != lead) return w.fail(.value, at);
                }
                w.undecoded += count;
                return at + count;
            },
            .words => |words| {
                const size = words.scalar.word.len();
                const count = (try w.elements(words.extent, list, starts, at, size)).?;
                if (count % words.stride != 0) return w.fail(.value, at);
                if (words.rising) {
                    var previous: ?u32 = null;
                    for (0..count) |word| {
                        const value = words.scalar.bits(body, at + word * size);
                        if (previous) |before| {
                            if (value <= before) return w.fail(.order, at + word * size);
                        }
                        previous = value;
                    }
                }
                return at + count * size;
            },
            .pstr => return w.pascal(at),
            .slot_pstr => |slot| {
                if (slot > body.len - at) return w.fail(.truncated, at);
                const text_end = @as(usize, pascal_length_len) + body[at];
                if (text_end > slot) return w.fail(.extent, at);
                if (std.mem.indexOfNone(u8, body[at + text_end .. at + slot], &.{0})) |filled| return w.fail(.value, at + text_end + filled);
                return at + slot;
            },
            .pstrs => |extent| {
                if (extent == .located) return w.locatedStrings(extent.located, list, starts, at);
                const count = try w.elements(extent, list, starts, at, if (extent == .rest) 0 else pascal_length_len);
                var end = at;
                var done: usize = 0;
                while (if (count) |limit| done < limit else end < body.len) : (done += 1) {
                    try w.item(end);
                    end = try w.pascal(end);
                }
                return end;
            },
            .records => |records| {
                if (records.extent == .until) return w.until(records.fields, records.extent.until, at);
                const fixed = fixedLenOf(records.fields);
                const unit = fixed orelse if (records.extent == .rest) 0 else minLenOf(records.fields);
                const count = try w.elements(records.extent, list, starts, at, unit);
                var end = at;
                var done: usize = 0;
                while (if (count) |limit| done < limit else end < body.len) : (done += 1) {
                    if (fixed == null) try w.item(end);
                    end = try w.fields(records.fields, end, null, false);
                }
                return end;
            },
            .variant => |framings| {
                const context = w.context orelse return w.fail(.version, at);
                const version = context.version orelse return w.fail(.version, at);
                const framing = framings.of(version);
                var value = at;
                var end: usize = undefined;
                if (framing == .bare) {
                    end = try w.flattened(context, version, at);
                } else {
                    const size = length_scalar.word.len();
                    if (size > body.len - at) return w.fail(.truncated, at);
                    const stated: usize = length_scalar.bits(body, at);
                    value = at + size;
                    const held = if (framing == .inclusive) std.math.sub(usize, stated, size) catch return w.fail(.extent, at) else stated;
                    if (held > body.len - value) return w.fail(.extent, at);
                    end = value + held;
                }
                try w.item(value);
                return end;
            },
            .types => return body.len,
        }
    }

    fn fields(w: *Walk, list: []const Field, start: usize, given: ?[]u32, top: bool) Error!usize {
        var own: [layouts.max_fields]u32 = undefined;
        const starts: []u32 = given orelse &own;
        var at = start;
        var variable = false;
        var slot: usize = 0;
        var spanning: ?usize = null;
        for (list, 0..) |field, index| {
            starts[index] = @intCast(at);
            if (field.spans_rest) spanning = index;
            if (top and variable) {
                w.mark(slot, at);
                slot += 1;
            }
            variable = variable or fixedLen(field) == null;
            if (field.optional and at == w.body.len) continue;
            at = try w.one(list, starts, index, at);
        }
        if (given != null) starts[list.len] = @intCast(at);
        if (spanning) |index| {
            const scalar = list[index].kind.int;
            if (scalar.bits(w.body, starts[index]) != at - starts[index] - scalar.word.len()) return w.fail(.extent, starts[index]);
        }
        return at;
    }

    fn run(w: *Walk, list: []const Field, starts: []u32) Error!void {
        const end = try w.fields(list, 0, starts, true);
        if (end != w.body.len) return w.fail(.tail, end);
    }
};

pub const Decoded = struct {
    fault: t.BlockFault = .none,
    fault_at: u32 = 0,
    end: u32 = 0,
    undecoded: u32 = 0,
};

fn decodeInto(b: ?*builder.Builder, list: []const Field, body: []const u8, starts: []u32, context: ?Context, section: usize, steps: *u64) Allocator.Error!Decoded {
    if (body.len > t.max_file_bytes) return .{ .fault = .unread };
    var walk: Walk = .{ .body = body, .context = context, .types = b, .section = section, .steps = steps };
    if (b) |into| {
        const items = &into.lists.block_item;
        const slots = markSlots(list);
        walk.items_first = items.len;
        try builder.reserve(t.BlockItem, items, into.gpa, slots);
        items.len += slots;
    }
    walk.run(list, starts) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fault => {
            if (b) |into| builder.truncate(t.BlockItem, &into.lists.block_item, walk.items_first);
            return .{ .fault = walk.fault, .fault_at = @intCast(walk.fault_at), .end = @intCast(walk.fault_at), .undecoded = @intCast(walk.undecoded) };
        },
    };
    return .{ .end = @intCast(body.len), .undecoded = @intCast(walk.undecoded) };
}

pub fn decode(layout: t.BlockLayout, body: []const u8) Decoded {
    var starts: [layouts.max_fields + 1]u32 = undefined;
    var steps = builder.valueSteps(body.len);
    return decodeInto(null, layouts.fieldsOf(layout), body, &starts, null, 0, &steps) catch |err| switch (err) {
        error.OutOfMemory => unreachable,
    };
}

fn pooledOf(list: []const Field) ?Pooled {
    return if (list.len == 1 and list[0].kind == .types) list[0].kind.types else null;
}

fn decodeTypes(b: *builder.Builder, pooled: Pooled, body: []const u8, section: usize, version: ?Version) Allocator.Error!Decoded {
    const governing = version orelse return .{ .fault = .version };
    const pool = b.lists.type_pool.len;
    try types.decodeRun(b, body, section, .{ .frame = pooled.frame(governing) });
    const pools = b.lists.type_pool.slice();
    if (pools.items(.fault)[pool] != .none) {
        const at = pools.items(.fault_at)[pool];
        return .{ .fault = .types, .fault_at = at, .end = at };
    }
    if (pools.items(.top_level_count)[pool] != pooled.top_level) {
        const at = pools.items(.descriptors_at)[pool] + pools.items(.descriptors_len)[pool];
        return .{ .fault = .value, .fault_at = at, .end = at };
    }
    return .{ .end = @intCast(body.len) };
}

pub fn check(gpa: Allocator, layout: t.BlockLayout, body: []const u8, version: ?Version) Allocator.Error!Decoded {
    if (layout == .none) return .{};
    var starts: [layouts.max_fields + 1]u32 = undefined;
    var steps = builder.valueSteps(body.len);
    const decoded = try decodeInto(null, layouts.fieldsOf(layout), body, &starts, .{ .gpa = gpa, .version = version }, 0, &steps);
    const pooled = pooledOf(layouts.fieldsOf(layout)) orelse return decoded;
    if (decoded.fault != .none) return decoded;
    var b: builder.Builder = .{ .gpa = gpa };
    defer b.deinit();
    return decodeTypes(&b, pooled, body, 0, version);
}

pub const Governing = union(enum) {
    word: ?u32,
    unread,
};

const Versions = struct {
    own: ?u32,
    library: bool,
    members: std.ArrayList(Member) = .empty,
    listed: bool = false,

    const Member = struct {
        id: i32,
        governing: Governing,

        fn before(_: void, a: Member, b: Member) bool {
            return a.id < b.id;
        }

        fn order(id: i32, member: Member) std.math.Order {
            return std.math.order(id, member.id);
        }
    };

    fn init(b: *const builder.Builder, file: []const u8) Versions {
        const rows = b.lists.container.slice();
        return .{
            .own = data_space.fileVersion(b, file),
            .library = rows.len != 0 and rows.items(.file_type)[0] == @backingInt(container.FileType.library),
        };
    }

    fn of(versions: *Versions, b: *builder.Builder, file: []const u8, section: usize) Allocator.Error!Governing {
        if (!versions.library) return .{ .word = versions.own };
        const sections = b.lists.section.slice();
        if (!versions.listed) {
            versions.listed = true;
            for (sections.items(.tag), sections.items(.section_id), sections.items(.stored_at), sections.items(.stored_len)) |tag, id, at, len| {
                if (tag != catalogue.BlockTag.ucrf.word()) continue;
                if (!b.take(file, .members, len)) {
                    try versions.members.append(b.gpa, .{ .id = id, .governing = .unread });
                    continue;
                }
                var member: builder.Builder = .{ .gpa = b.gpa };
                defer member.deinit();
                var unreported: container.Diagnostic = .{};
                const stored = file[at..][0..len];
                const word = if (container.parse(&member, stored, &unreported)) |_| data_space.fileVersion(&member, stored) else |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => null,
                };
                try versions.members.append(b.gpa, .{ .id = id, .governing = .{ .word = word } });
            }
            std.mem.sort(Member, versions.members.items, {}, Member.before);
        }
        const member = std.sort.lowerBound(Member, versions.members.items, sections.items(.section_id)[section], Member.order);
        if (member == versions.members.items.len or versions.members.items[member].id != sections.items(.section_id)[section]) return .{ .word = null };
        return versions.members.items[member].governing;
    }
};

pub fn Words(comptime scalar: Scalar) type {
    return struct {
        bytes: []const u8,

        pub fn len(words: @This()) usize {
            return words.bytes.len / scalar.word.len();
        }

        pub fn at(words: @This(), index: usize) scalar.word.Int() {
            return scalar.get(words.bytes, index * scalar.word.len());
        }
    };
}

pub const PStrs = struct {
    bytes: []const u8,

    pub fn next(strings: *PStrs) ?[]const u8 {
        if (strings.bytes.len == 0) return null;
        const end = pascal_length_len + strings.bytes[0];
        defer strings.bytes = strings.bytes[end..];
        return strings.bytes[pascal_length_len..end];
    }
};

pub fn Records(comptime list: []const Field) type {
    return struct {
        body: []const u8,
        at: usize,
        end: usize,
        context: ?Context,

        pub fn next(records: *@This()) Allocator.Error!?Record(list) {
            if (records.at >= records.end) return null;
            const record = try Record(list).at(records.body, records.at, records.context);
            records.at = record.starts[list.len];
            return record;
        }
    };
}

fn Value(comptime field: Field) type {
    const T = switch (field.kind) {
        .int => |scalar| scalar.word.Int(),
        .version => VersionWord,
        .float => f32,
        .constant, .bytes, .unknown, .pstr, .slot_pstr, .variant, .types => []const u8,
        .words => |words| Words(words.scalar),
        .pstrs => PStrs,
        .records => |records| Records(records.fields),
    };
    return if (field.optional) ?T else T;
}

const name_lookup_branches = 1 << 16;

fn indexOf(comptime list: []const Field, comptime name: []const u8) usize {
    @setEvalBranchQuota(name_lookup_branches);
    for (list, 0..) |field, index| {
        if (std.mem.eql(u8, field.name, name)) return index;
    }
    @compileError("the layout has no field " ++ name);
}

pub fn Record(comptime list: []const Field) type {
    return struct {
        body: []const u8,
        starts: [list.len + 1]u32,
        context: ?Context,

        const Self = @This();

        pub fn init(body: []const u8) ?Self {
            return initIn(null, body) catch |err| switch (err) {
                error.OutOfMemory => unreachable,
            };
        }

        pub fn initIn(context: ?Context, body: []const u8) Allocator.Error!?Self {
            var record: Self = .{ .body = body, .starts = undefined, .context = context };
            var steps = builder.valueSteps(body.len);
            const decoded = try decodeInto(null, list, body, &record.starts, context, 0, &steps);
            return if (decoded.fault == .none) record else null;
        }

        pub fn at(body: []const u8, start: usize, context: ?Context) Allocator.Error!Self {
            var record: Self = .{ .body = body, .starts = undefined, .context = context };
            var steps = builder.valueSteps(body.len);
            var walk: Walk = .{ .body = body, .context = context, .steps = &steps };
            _ = walk.fields(list, start, &record.starts, false) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                error.Fault => unreachable,
            };
            return record;
        }

        pub fn get(record: *const Self, comptime name: []const u8) Value(list[indexOf(list, name)]) {
            const index = comptime indexOf(list, name);
            const field = list[index];
            const start = record.starts[index];
            const end = record.starts[index + 1];
            if (comptime field.optional) {
                if (start == end) return null;
            }
            const body = record.body;
            return switch (field.kind) {
                .int => |scalar| scalar.get(body, start),
                .version => .of(version_scalar.get(body, start)),
                .float => |endian| @bitCast(std.mem.readInt(u32, body[start..][0..float_len], endian)),
                .constant, .bytes, .unknown, .types => body[start..end],
                .pstr => body[start + pascal_length_len .. end],
                .slot_pstr => body[start + pascal_length_len ..][0..body[start]],
                .words => .{ .bytes = body[start..end] },
                .pstrs => .{ .bytes = body[start..end] },
                .records => .{ .body = body, .at = start, .end = end, .context = record.context },
                .variant => |framings| body[if (framings.of(record.context.?.version.?) == .bare) start else start + length_scalar.word.len()..end],
            };
        }

        pub fn named(record: *const Self, comptime name: []const u8, comptime Catalogue: type) Catalogue {
            return @fromBackingInt(@intCast(record.get(name)));
        }
    };
}

pub fn View(comptime layout: t.BlockLayout) type {
    return Record(layouts.fieldsOf(layout));
}

pub fn offsetOf(comptime layout: t.BlockLayout, comptime name: []const u8) usize {
    const list = comptime layouts.fieldsOf(layout);
    comptime var at: usize = 0;
    inline for (list[0..comptime indexOf(list, name)]) |field| at += comptime fixedLen(field) orelse @compileError(name ++ " follows a field the data sizes");
    return at;
}

pub fn put(comptime layout: t.BlockLayout, comptime name: []const u8, body: []u8, value: Value(layouts.fieldsOf(layout)[indexOf(layouts.fieldsOf(layout), name)])) void {
    const list = comptime layouts.fieldsOf(layout);
    const scalar = comptime list[indexOf(list, name)].kind.int;
    scalar.put(body, comptime offsetOf(layout, name), value);
}

pub fn decodeSections(b: *builder.Builder, file: []const u8) Allocator.Error!void {
    const sections = b.lists.section.slice();
    const rows = &b.lists.block_decode;
    try builder.reserve(t.BlockDecode, rows, b.gpa, sections.len);
    var starts: [layouts.max_fields + 1]u32 = undefined;
    var versions: Versions = .init(b, file);
    defer versions.members.deinit(b.gpa);
    for (0..sections.len) |section| {
        const len = sections.items(.body_len)[section];
        const arena = if (sections.items(.compressed)[section] != 0) b.inflated else file;
        const body = arena[sections.items(.body_at)[section]..][0..len];
        const tag = sections.items(.tag)[section];
        const layout = layouts.layoutOf(tag, body);
        if (links.holds(tag)) try links.decode(b, file, section, body, try versions.of(b, file, section));
        var row: t.BlockDecode = .{ .fault_at = 0, .end = 0, .undecoded = 0, .items_first = @intCast(b.lists.block_item.len), .items_count = 0, .layout = layout, .fault = .none };
        if (layout != .none) {
            if (!b.take(file, .block_bodies, len)) {
                row.fault = .unread;
            } else {
                const list = layouts.fieldsOf(layout);
                const pooled = pooledOf(list);
                const governing: Governing = if (pooled != null or readsVersion(list)) try versions.of(b, file, section) else .{ .word = null };
                var decoded: Decoded = .{ .fault = .unread };
                switch (governing) {
                    .unread => {},
                    .word => |word| if (!readsVersion(list) or b.take(file, .value_steps, builder.valueSteps(len))) {
                        const version: ?Version = if (word) |saved| .of(saved) else null;
                        var steps = builder.valueSteps(len);
                        decoded = try decodeInto(b, list, body, &starts, if (readsVersion(list)) .{ .gpa = b.gpa, .version = version } else null, section, &steps);
                        if (decoded.fault == .none) if (pooled) |pool| {
                            decoded = if (b.take(file, .type_bodies, len)) try decodeTypes(b, pool, body, section, version) else .{ .fault = .unread };
                        };
                    },
                }
                row.fault = decoded.fault;
                row.fault_at = decoded.fault_at;
                row.end = decoded.end;
                row.undecoded = decoded.undecoded;
                row.items_count = @intCast(b.lists.block_item.len - row.items_first);
            }
        }
        if (layout == .compiled_code) try compiled_code.decode(b, section, body, row.fault == .none);
        rows.appendAssumeCapacity(row);
    }
}
