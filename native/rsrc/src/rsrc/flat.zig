//! DRAFT: Values in LabVIEW's flattened form, read and written by one grammar of `codec.zig`: each value of a
//! type after its typedefs, numbers big-endian in the bytes of their width, a boolean in one byte, a string after
//! its count of bytes, a path as a link stores one, an array after the size of each dimension, and a cluster as
//! its members end to end.

const std = @import("std");

const Bytes = @import("../model/slice.zig").Bytes;
const catalog = @import("../catalog.zig");
const codec = @import("codec.zig");
const links = @import("links.zig");
const model = @import("../model/tree.zig");
const Path = @import("../model/links.zig").Path;
const Slice = @import("../model/slice.zig").Slice;
const text = @import("text.zig");
const type_list = @import("types.zig");
const types = @import("../model/types.zig");
const Data = types.Data;
const Type = types.Type;
const Variant = types.Variant;
const ClassInstance = types.ClassInstance;
const FlattenedTag = types.FlattenedTag;
const Instruction = @import("../model/pictures.zig").Instruction;
const Version = @import("../model/versions.zig").Version;

const max_depth = 64;
const extended_len = 16;
const handle_len = 4;
const count_len = 4;

/// DRAFT: Reads or writes `v`, a value of type `t`.
pub fn value(c: anytype, t: *const Type, v: *Data) @TypeOf(c.*).Error!void {
    return nested(c, t, v, 0);
}

fn nested(c: anytype, of: *const Type, v: *Data, depth: usize) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (depth == max_depth) return C.refused;
    if (!C.reads and v.kind == .object) return nested(c, of, @constCast(try heldBy(c, v.as.object)), depth + 1);
    const t = types.resolved(of);
    if (!C.reads and kindOf(t) != v.kind) return C.refused;
    switch (t.code.number()) {
        .i8 => return integer(c, i8, v),
        .i16 => return integer(c, i16, v),
        .i32 => return integer(c, i32, v),
        .i64 => return integer(c, i64, v),
        .u8 => return integer(c, u8, v),
        .u16 => return integer(c, u16, v),
        .u32 => return integer(c, u32, v),
        .u64 => return integer(c, u64, v),
        .single => return float(c, u32, &v.as.single, v, .single),
        .double => return float(c, u64, &v.as.double, v, .double),
        .complex_single => {
            if (C.reads) v.kind = .complex_single;
            for (&v.as.complex_single) |*x| try float(c, u32, x, null, .single);
            return;
        },
        .complex_double => {
            if (C.reads) v.kind = .complex_double;
            for (&v.as.complex_double) |*x| try float(c, u64, x, null, .double);
            return;
        },
        .extended => {
            if (C.reads) v.kind = .extended;
            const bytes = if (C.reads) try c.take(extended_len) else &v.as.extended;
            if (C.reads) v.as.extended = bytes[0..extended_len].* else try c.constant(bytes);
            return;
        },
        .none, .complex_extended => {},
    }
    switch (t.code) {
        .boolean => {
            var b: u8 = @intFromBool(v.as.boolean);
            try c.int(u8, &b);
            if (b > 1) return C.refused;
            if (C.reads) v.* = .{ .kind = .boolean, .as = .{ .boolean = b == 1 } };
        },
        .string, .tag => {
            if (C.reads) v.kind = .text;
            try c.text(u32, &v.as.text);
        },
        .path => {
            if (C.reads) {
                const p = try c.arena.create(Path);
                v.* = .{ .kind = .path, .as = .{ .path = p } };
            }
            try links.path(c, @constCast(v.as.path));
        },
        .array => {
            const dimensions = t.as.array.dimensions.len;
            if (C.reads) {
                const e = try c.arena.create(types.Data.Elements);
                e.* = .{ .dimensions = .empty, .numbers = .empty, .elements = .empty };
                v.* = .{ .kind = .array, .as = .{ .array = e } };
            }
            const e: *types.Data.Elements = @constCast(v.as.array);
            if (!C.reads and e.dimensions.len != dimensions) return C.refused;
            try c.many(dimensions, u32, &e.dimensions, size);
            var count: usize = 1;
            for (e.dimensions.items()) |n| count = std.math.mul(usize, count, n) catch return C.refused;
            const unit = swapUnit(t.as.array.element);
            if (unit == 0) return elements(c, t.as.array.element, count, &e.elements, depth);
            const len = std.math.mul(usize, count, fixedLen(t.as.array.element)) catch return C.refused;
            try numbers(c, len, unit, &e.numbers);
        },
        // TODO: the corpus holds no set or map of an element; the elements of one read as they would follow
        // its count, a set's in order and a map's as each key and then its value, not established.
        .set, .map => {
            if (C.reads) {
                const e = try c.arena.create(types.Data.Elements);
                e.* = .{ .dimensions = .empty, .numbers = .empty, .elements = .empty };
                v.* = .{ .kind = .array, .as = .{ .array = e } };
            }
            const e: *types.Data.Elements = @constCast(v.as.array);
            if (!C.reads and e.dimensions.len != 1) return C.refused;
            try c.many(1, u32, &e.dimensions, size);
            const count = e.dimensions.items()[0];
            if (t.code == .set) return elements(c, t.as.pointer, count, &e.elements, depth);
            return entries(c, t.as.cluster.members.items(), count, &e.elements, depth);
        },
        .cluster => {
            const members = t.as.cluster.members.items();
            if (C.reads) v.* = .{ .kind = .cluster, .as = .{ .cluster = .of(try c.arena.alloc(Data, members.len)) } };
            if (v.as.cluster.len != members.len) return C.refused;
            for (members, @constCast(v.as.cluster.items())) |m, *x| try nested(c, m, x, depth + 1);
        },
        .fixed_point => {
            if (t.as.fixed_point.flags.bit_3) return C.refused;
            if (C.reads) v.kind = .fixed_point;
            try c.int(u64, &v.as.fixed_point);
        },
        .measure_data => {
            if (t.as.measure != .time_stamp) return nested(c, measured(t.as.measure) orelse return C.refused, v, depth + 1);
            if (C.reads) v.kind = .timestamp;
            try c.int(i64, &v.as.timestamp.seconds);
            try c.int(u64, &v.as.timestamp.fraction);
        },
        .block => return block(c, t.as.block.size, v),
        .aligned_block => return block(c, t.as.block_of.count, v),
        .void, .void_block, .alignment_marker => if (C.reads) {
            v.* = .empty;
        } else if (v.as.typed.len != 0) return C.refused,
        // TODO: a pointer read as a handle of 4 bytes before LabVIEW 8.6 and as none from 8.6; what the handle
        // holds is not decoded.
        .ptr => return block(c, if (c.atLeast(8, 6, 0)) 0 else handle_len, v),
        .ptr_to => return block(c, handle_len, v),
        .picture => return picture(c, v),
        .repeated_block => {
            const n = t.as.block_of.count;
            if (C.reads) {
                if (n > c.body.len - c.at and leastLen(t.as.block_of.of) != 0) return C.refused;
                const e = try c.arena.create(types.Data.Elements);
                e.* = .{ .dimensions = .empty, .numbers = .empty, .elements = .empty };
                v.* = .{ .kind = .array, .as = .{ .array = e } };
            } else if (v.as.array.dimensions.len != 0) return C.refused;
            return elements(c, t.as.block_of.of, n, &@constCast(v.as.array).elements, depth);
        },
        .variant => {
            if (C.reads) v.* = .{ .kind = .variant, .as = .{ .variant = try c.arena.create(Variant) } };
            try variant(c, @constCast(v.as.variant), depth + 1);
        },
        .refnum => {
            if (t.as.refnum.kind == .class_instance) {
                if (C.reads) v.* = .{ .kind = .class_instance, .as = .{ .class_instance = try c.arena.create(ClassInstance) } };
                return classInstance(c, @constCast(v.as.class_instance));
            }
            if (t.as.refnum.kind == .user_defined_tag_flattened) {
                if (C.reads) v.* = .{ .kind = .flattened_tag, .as = .{ .flattened_tag = try c.arena.create(FlattenedTag) } };
                const f: *FlattenedTag = @constCast(v.as.flattened_tag);
                try c.text(u32, &f.name);
                try c.text(u32, &f.unknown_text_0);
                try c.text(u32, &f.unknown_text_1);
                try c.int(u32, &f.unknown_word);
                return c.text(u32, &f.unknown_tail);
            }
            if (named(t.as.refnum.kind)) {
                if (C.reads) v.kind = .text;
                return c.text(u32, &v.as.text);
            }
            if (!word(t.as.refnum.kind)) return C.refused;
            if (C.reads) v.kind = .refnum;
            try c.int(u32, &v.as.refnum);
        },
        else => return C.refused,
    }
}

const instruction_head_len = 6;

/// DRAFT: Reads or writes a value of a picture type: a word that counts the bytes of its instructions, then each
/// instruction, its opcode and a word that counts the bytes after it.
fn picture(c: anytype, v: *Data) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var n: u32 = 0;
    if (!C.reads) {
        for (v.as.picture.items()) |i| n = std.math.add(u32, n, std.math.cast(u32, instruction_head_len + i.bytes.len) orelse return C.refused) catch return C.refused;
    }
    try c.int(u32, &n);
    if (!C.reads) {
        for (v.as.picture.items()) |*i| try instruction(c, @constCast(i));
        return;
    }
    if (n > c.body.len - c.at) return C.refused;
    const end = c.at + n;
    var count: usize = 0;
    var at = c.at;
    while (at < end) : (count += 1) {
        if (end - at < instruction_head_len) return C.refused;
        const len = std.mem.readInt(u32, c.body[at + 2 ..][0..count_len], .big);
        if (len > end - at - instruction_head_len) return C.refused;
        at += instruction_head_len + len;
    }
    const all = try c.arena.alloc(Instruction, count);
    for (all) |*i| try instruction(c, i);
    v.* = .{ .kind = .picture, .as = .{ .picture = .of(all) } };
}

fn instruction(c: anytype, i: *Instruction) @TypeOf(c.*).Error!void {
    var op: u16 = @backingInt(i.opcode);
    try c.int(u16, &op);
    i.opcode = @fromBackingInt(op);
    try c.bytes(u32, &i.bytes);
}

fn static(code: catalog.TypeCode) Type {
    return .{ .code = code, .flags = .{}, .label = .empty, .unknown = .empty, .resolved = undefined, .as = undefined };
}

fn clusterOf(comptime members: []const *const Type) Type {
    var t = static(.cluster);
    t.as = .{ .cluster = .{ .members = .of(members) } };
    return t;
}

fn arrayOf(comptime dimensions: usize, comptime element: *const Type) Type {
    var t = static(.array);
    t.as = .{ .array = .{ .dimensions = .of(&@as([dimensions]i32, @splat(-1))), .element = element } };
    return t;
}

fn waveformOf(comptime y: *const Type) Type {
    return clusterOf(&.{ &stamp_type, &static(.dbl), y, &error_type, &static(.variant) });
}

const stamp_type: Type = stamp: {
    var t = static(.measure_data);
    t.as = .{ .measure = .time_stamp };
    break :stamp t;
};
const error_type = clusterOf(&.{ &static(.boolean), &static(.i32), &string_type });
const string_type: Type = string: {
    var t = static(.string);
    t.as = .{ .string = .{ .size = -1 } };
    break :string t;
};
const digital_type = clusterOf(&.{ &arrayOf(1, &static(.u32)), &arrayOf(2, &static(.u8)) });
const float64_waveform = waveformOf(&arrayOf(1, &static(.dbl)));

/// DRAFT: The cluster LabVIEW flattens a value of a measure of `flavor` as: a waveform its start time, the time
/// between its samples, its samples, an error and its attributes; digital data its transitions and its samples;
/// dynamic data its waveforms. Null for a flavor whose form is not decoded.
fn measured(flavor: catalog.MeasureFlavor) ?*const Type {
    return switch (flavor) {
        .int8_waveform => &comptime waveformOf(&arrayOf(1, &static(.i8))),
        .int16_waveform => &comptime waveformOf(&arrayOf(1, &static(.i16))),
        .int32_waveform => &comptime waveformOf(&arrayOf(1, &static(.i32))),
        .int64_waveform => &comptime waveformOf(&arrayOf(1, &static(.i64))),
        .uint8_waveform => &comptime waveformOf(&arrayOf(1, &static(.u8))),
        .uint16_waveform => &comptime waveformOf(&arrayOf(1, &static(.u16))),
        .uint32_waveform => &comptime waveformOf(&arrayOf(1, &static(.u32))),
        .uint64_waveform => &comptime waveformOf(&arrayOf(1, &static(.u64))),
        .float32_waveform => &comptime waveformOf(&arrayOf(1, &static(.sgl))),
        .float64_waveform => &float64_waveform,
        .float_ext_waveform => &comptime waveformOf(&arrayOf(1, &static(.ext))),
        .complex64_waveform => &comptime waveformOf(&arrayOf(1, &static(.complex_sgl))),
        .complex128_waveform => &comptime waveformOf(&arrayOf(1, &static(.complex_dbl))),
        .digital_data => &digital_type,
        .digital_waveform => &comptime waveformOf(&digital_type),
        .dynamic_data => &comptime arrayOf(1, &float64_waveform),
        // TODO: the flattened form of an old float64 waveform and of a complex extended waveform is not decoded.
        .old_float64_waveform, .complex_ext_waveform, .time_stamp, _ => null,
    };
}

/// DRAFT: The value object `o` holds of a data space entry that names it: a constant's const_value, a DCO's default_data.
fn heldBy(c: anytype, o: *const model.Object) @TypeOf(c.*).Error!*const Data {
    if (o.kind == .constant) return &o.as.constant.const_value;
    if (o.kind == .dco) return &o.as.dco.default_data;
    return @TypeOf(c.*).refused;
}

/// DRAFT: Reads or writes a flattened variant: its version, a word count of its types, the types, a packed count
/// of the types its value is of, 0 or 1, the packed place of that type among them and the value, then a word
/// count of its attributes, each a name after a word count of its bytes and a variant that has none.
pub fn variant(c: anytype, v: *Variant, depth: usize) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (depth >= max_depth) return C.refused;
    try c.int(Version, &v.version);
    if (c.named_variants) |top| {
        if (v.version.atLeast(8, 6)) return namedVariant(c, v, top, depth);
    }
    try ownTypes(c, v);
    if (v.type) |t| try heldValue(c, t, &v.value, depth);
    try c.list(u32, Variant.Attribute, &v.attributes, attribute);
}

/// DRAFT: Reads or writes a variant that stands alone, as a project file holds one, whose value is not read: as
/// `variant` reads it, but its value is the bytes before the word that counts its attributes, which are none.
pub fn heldBytes(c: anytype, v: *Variant) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    try c.int(Version, &v.version);
    try ownTypes(c, v);
    if (C.reads) {
        if (c.body.len - c.at < count_len) return C.refused;
        v.value = .{ .kind = .typed, .as = .{ .typed = .empty } };
        try c.run(c.body.len - c.at - count_len, &v.value.as.typed);
    } else {
        if (v.value.kind != .typed) return C.refused;
        try c.rest(&v.value.as.typed);
    }
    try c.list(u32, Variant.Attribute, &v.attributes, attribute);
}

/// DRAFT: Reads or writes the types a variant holds of its own: a word that counts them, the types, then a packed
/// count of the types its value is of, 0 or 1, and the packed place of that type among them.
fn ownTypes(c: anytype, v: *Variant) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var n: u32 = if (C.reads) 0 else @intCast(v.types.len);
    try c.int(u32, &n);
    if (C.reads) {
        const own, c.at = try type_list.decodeOwn(c.gpa, c.arena, c.body, c.at, n, v.version, c.texts, .list) orelse return C.refused;
        v.types = .of(own);
    } else try type_list.encodeOwn(c.gpa, &c.out, c.page, v.version, v.types.items(), .list);
    var held: u32 = if (C.reads) 0 else @intFromBool(v.type != null);
    try codec.packedWord(c, &held);
    if (held > 1) return C.refused;
    if (C.reads) v.* = .{ .version = v.version, .types = v.types, .type = null, .value = .empty, .attributes = .empty };
    if (held == 0) return;
    var place: u32 = if (C.reads) 0 else @intCast((@intFromPtr(v.type.?) - @intFromPtr(v.types.ptr)) / @sizeOf(Type));
    try codec.packedWord(c, &place);
    if (place >= v.types.len) return C.refused;
    v.type = &v.types.items()[place];
}

/// DRAFT: Reads or writes the rest of a variant flattened by LabVIEW 8.6 or later in a data space, which names the
/// type of its value among the document's top types `top`: the packed place of the entry, counted from 1, or 0
/// where it holds no value, the value, then its attributes.
fn namedVariant(c: anytype, v: *Variant, top: []const *const Type, depth: usize) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var place: u32 = 0;
    if (!C.reads) {
        if (v.types.len != 0) return C.refused;
        if (v.type) |t| place = @intCast(1 + (std.mem.findScalar(*const Type, top, t) orelse return C.refused));
    }
    try codec.packedWord(c, &place);
    if (C.reads) v.* = .{ .version = v.version, .types = .empty, .type = null, .value = .empty, .attributes = .empty };
    if (place != 0) {
        if (place > top.len) return C.refused;
        v.type = top[place - 1];
        try heldValue(c, v.type.?, &v.value, depth);
    }
    try c.list(u32, Variant.Attribute, &v.attributes, attribute);
}

fn attribute(c: anytype, a: *Variant.Attribute) @TypeOf(c.*).Error!void {
    try c.text(u32, &a.name);
    try variant(c, &a.value, 1);
    if (a.value.attributes.len != 0) return @TypeOf(c.*).refused;
}

/// DRAFT: The value a variant holds: as `value` reads it, but a string holding a control character but tab, line
/// feed and carriage return, which is held as bytes.
fn heldValue(c: anytype, t: *const Type, v: *Data, depth: usize) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (types.resolved(t).code == .string) {
        if (C.reads and c.body.len - c.at >= count_len) {
            const n = std.mem.readInt(u32, c.body[c.at..][0..count_len], .big);
            if (n <= c.body.len - c.at - count_len and text.binary(c.body[c.at + count_len ..][0..n])) v.kind = .bytes;
        }
        if (v.kind == .bytes) return c.bytes(u32, &v.as.bytes);
    }
    try nested(c, t, v, depth + 1);
}

/// DRAFT: Reads or writes a LabVIEW object: a word count of its levels, and where there are any, the name of its
/// class padded to a multiple of 4 bytes, the version of each level, and unless every version is 0.0.0.0 the data
/// of each level after a word count of its bytes.
fn classInstance(c: anytype, o: *ClassInstance) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var n: u32 = if (C.reads) 0 else @intCast(o.levels.len);
    try c.int(u32, &n);
    if (C.reads) {
        if (n > c.body.len - c.at) return C.refused;
        o.* = .{ .class = .empty, .levels = .of(try c.arena.alloc(ClassInstance.Level, n)) };
    }
    if (n == 0) {
        if (!C.reads and o.class.len != 0) return C.refused;
        return;
    }
    const start = codec.at(c);
    try className(c, &o.class);
    const over = (codec.at(c) - start) % 4;
    const zeros: [3]u8 = @splat(0);
    if (over != 0) try c.constant(zeros[0 .. 4 - over]);
    var any = false;
    for (@constCast(o.levels.items())) |*l| {
        inline for (.{ &l.version.major, &l.version.minor, &l.version.fix, &l.version.build }) |x| try c.int(u16, x);
        any = any or !std.meta.eql(l.version, std.mem.zeroes(ClassInstance.LibraryVersion));
    }
    for (@constCast(o.levels.items())) |*l| {
        if (any) try c.bytes(u32, &l.data) else if (C.reads) l.data = .empty else if (l.data.len != 0) return C.refused;
    }
}

/// DRAFT: Reads or writes the qualified name of a class: a count byte, the parts as Pascal strings, then a zero
/// byte, the count taking in itself and the parts.
fn className(c: anytype, parts: *Slice(Slice(u8))) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (C.reads) {
        const n = (try c.take(1))[0];
        if (n < 2 or n - 1 > c.body.len - c.at) return C.refused;
        const all = c.body[c.at..][0 .. n - 1];
        var count: usize = 0;
        var k: usize = 0;
        while (k < all.len) : (count += 1) {
            if (all[k] == 0) return C.refused;
            k += 1 + all[k];
        }
        if (k != all.len) return C.refused;
        parts.* = .of(try c.arena.alloc(Slice(u8), count));
        for (@constCast(parts.items())) |*p| try c.text(u8, p);
    } else {
        if (parts.len == 0) return C.refused;
        const n_at = c.out.items.len;
        try c.out.append(c.gpa, 0);
        for (parts.items()) |*p| try c.text(u8, p);
        c.out.items[n_at] = std.math.cast(u8, c.out.items.len - n_at) orelse return C.refused;
    }
    try c.constant("\x00");
}

/// DRAFT: Reads or writes the `n` bytes of a block, whose layout the type does not give.
fn block(c: anytype, n: usize, v: *Data) @TypeOf(c.*).Error!void {
    if (@TypeOf(c.*).reads) v.* = .{ .kind = .typed, .as = .{ .typed = .empty } };
    try c.run(n, &v.as.typed);
}

// TODO: the kinds of refnum read as a counted text, the name of what they refer to; no law holds the list.
fn named(kind: catalog.RefnumKind) bool {
    return kind == .visa or kind == .ivi or kind == .user_defined_tag or kind == .imaq;
}

// TODO: the kinds of refnum read as one word; no law holds the list.
fn word(kind: catalog.RefnumKind) bool {
    return switch (kind) {
        .generic, .data_log, .auto_ref, .lv_object_control, .notifier, .queue, .user_defined, .event_registration, .dot_net, .user_event, .data_value_reference, .fifo, .byte_stream, .device, .occurrence, .tcp_connection, .menu, .data_socket, .udp_connection, .irda_connection, .callback, .bluetooth_connection, .tdms_file, .python_session, .python_object => true,
        .imaq, .visa, .ivi, .user_defined_tag, .user_defined_tag_flattened, .class_instance, .matlab_session, _ => false,
    };
}

fn size(c: anytype, n: *u32) @TypeOf(c.*).Error!void {
    try c.int(u32, n);
}

/// DRAFT: Reads or writes `len` bytes of numbers each `unit` bytes wide, flattened big-endian and held in the
/// machine's byte order.
fn numbers(c: anytype, len: usize, unit: usize, all: *Bytes) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (C.reads) {
        const stored = try c.take(len);
        const own = try c.arena.dupe(u8, stored);
        swap(own, unit);
        all.* = .of(own);
        return;
    }
    if (all.len != len) return C.refused;
    const start = c.out.items.len;
    try c.out.appendSlice(c.gpa, all.items());
    swap(c.out.items[start..], unit);
}

fn swap(bytes: []u8, unit: usize) void {
    if (@import("builtin").cpu.arch.endian() == .big or unit == 1) return;
    var at: usize = 0;
    while (at < bytes.len) : (at += unit) std.mem.reverse(u8, bytes[at..][0..unit]);
}

/// DRAFT: The width of the numbers a value of `t` holds where it is a number or a boolean: the width of a
/// complex number's parts; else 0.
fn swapUnit(of: *const Type) usize {
    const t = types.resolved(of);
    return switch (t.code.number()) {
        .complex_single => 4,
        .complex_double => 8,
        .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .single, .double => fixedLen(t),
        .none, .extended, .complex_extended => if (t.code == .boolean) 1 else 0,
    };
}

/// DRAFT: How many bytes a number or boolean of `t` takes; 0 for another type.
fn fixedLen(of: *const Type) usize {
    const t = types.resolved(of);
    return switch (t.code.number()) {
        .i8, .u8 => 1,
        .i16, .u16 => 2,
        .i32, .u32, .single => 4,
        .i64, .u64, .double, .complex_single => 8,
        .complex_double => 16,
        .none, .extended, .complex_extended => if (t.code == .boolean) 1 else 0,
    };
}

fn elements(c: anytype, element: *const Type, count: usize, all: *Slice(Data), depth: usize) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (C.reads) {
        if (count > c.body.len - c.at and leastLen(element) != 0) return C.refused;
        all.* = .of(try c.arena.alloc(Data, count));
    } else if (all.len != count) return C.refused;
    for (@constCast(all.items())) |*x| try nested(c, element, x, depth + 1);
}

/// DRAFT: Reads or writes `count` entries of a map, each a cluster of the values of `members`, its key and value.
fn entries(c: anytype, members: []const *const Type, count: usize, all: *Slice(Data), depth: usize) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (C.reads) {
        if (count > c.body.len - c.at) return C.refused;
        all.* = .of(try c.arena.alloc(Data, count));
        for (@constCast(all.items())) |*x| x.* = .{ .kind = .cluster, .as = .{ .cluster = .of(try c.arena.alloc(Data, members.len)) } };
    } else if (all.len != count) return C.refused;
    for (all.items()) |x| {
        if (x.kind != .cluster or x.as.cluster.len != members.len) return C.refused;
        for (members, @constCast(x.as.cluster.items())) |m, *y| try nested(c, m, y, depth + 1);
    }
}

/// DRAFT: The fewest bytes a value of `t` takes; 1 for a type this grammar does not read.
fn leastLen(of: *const Type) usize {
    const t = types.resolved(of);
    return switch (t.code.number()) {
        .i8, .u8 => 1,
        .i16, .u16 => 2,
        .i32, .u32, .single => 4,
        .i64, .u64, .double, .complex_single => 8,
        .complex_double => 16,
        .none, .extended, .complex_extended => switch (t.code) {
            .array => 4 * t.as.array.dimensions.len,
            .cluster => cluster: {
                var n: usize = 0;
                for (t.as.cluster.members.items()) |m| n += leastLen(m);
                break :cluster n;
            },
            else => 1,
        },
    };
}

fn integer(c: anytype, T: type, v: *Data) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var x: T = if (C.reads) 0 else if (T == u64) @bitCast(v.as.integer) else std.math.cast(T, v.as.integer) orelse return C.refused;
    try c.int(T, &x);
    if (C.reads) v.* = .{ .kind = .integer, .as = .{ .integer = if (T == u64) @bitCast(x) else x } };
}

fn float(c: anytype, Bits: type, x: anytype, v: ?*Data, kind: Data.Kind) @TypeOf(c.*).Error!void {
    var bits: Bits = @bitCast(x.*);
    try c.int(Bits, &bits);
    if (@TypeOf(c.*).reads) {
        x.* = @bitCast(bits);
        if (v) |whole| whole.kind = kind;
    }
}

/// DRAFT: The value of type `t` that `bytes` hold whole, its texts in `page` and its parts allocated with
/// `arena`, working memory with `gpa`; null where they hold no value of `t` or one this grammar does not read.
pub fn read(gpa: std.mem.Allocator, arena: std.mem.Allocator, page: text.CodePage, t: *const Type, bytes: []const u8) error{OutOfMemory}!?Data {
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    defer texts.deinit(gpa);
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    defer fixups.deinit(gpa);
    var r: codec.Reader = .{ .gpa = gpa, .arena = arena, .body = bytes, .version = null, .texts = &texts, .fixups = &fixups };
    var v: Data = .empty;
    value(&r, t, &v) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else null;
    if (!r.done()) return null;
    for (texts.items) |s| s.* = .of(try text.toUtf8(arena, page, s.items()) orelse return null);
    return v;
}

/// DRAFT: The flattened bytes of `v`, a value of type `t`, its texts in `page`, allocated with `gpa`; null where
/// `v` is no value of `t` this grammar writes or holds a text `page` has no code for.
pub fn write(gpa: std.mem.Allocator, page: text.CodePage, t: *const Type, v: *const Data) error{OutOfMemory}!?[]u8 {
    var w: codec.Writer = .{ .gpa = gpa, .page = page, .version = null };
    defer w.out.deinit(gpa);
    value(&w, t, @constCast(v)) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else null;
    return try w.out.toOwnedSlice(gpa);
}

/// DRAFT: The default value of `t`, its parts allocated with `arena`: zero, false, an empty text, an array of no
/// elements, a cluster of the defaults of its members; a value of no bytes for a type whose default is not known.
pub fn default(arena: std.mem.Allocator, of: *const Type) error{OutOfMemory}!Data {
    if (!hasDefault(of)) return .empty;
    const t = types.resolved(of);
    var v: Data = .{ .kind = kindOf(t), .as = undefined };
    switch (v.kind) {
        .integer => v.as = .{ .integer = 0 },
        .single => v.as = .{ .single = 0 },
        .double => v.as = .{ .double = 0 },
        .extended => v.as = .{ .extended = @splat(0) },
        .complex_single => v.as = .{ .complex_single = @splat(0) },
        .complex_double => v.as = .{ .complex_double = @splat(0) },
        .boolean => v.as = .{ .boolean = false },
        .text => v.as = .{ .text = .empty },
        .array => {
            const e = try arena.create(types.Data.Elements);
            const zeros = try arena.alloc(u32, if (t.code == .array) t.as.array.dimensions.len else 1);
            @memset(zeros, 0);
            e.* = .{ .dimensions = .of(zeros), .numbers = .empty, .elements = .empty };
            v.as = .{ .array = e };
        },
        .cluster => {
            const members = t.as.cluster.members.items();
            const all = try arena.alloc(Data, members.len);
            for (members, all) |m, *x| x.* = try default(arena, m);
            v.as = .{ .cluster = .of(all) };
        },
        .typed, .bytes, .object, .timestamp, .path, .refnum, .variant, .class_instance, .flattened_tag, .fixed_point, .picture => return .empty,
    }
    return v;
}

/// DRAFT: Whether `v` is the default value of `t`, a value of no bytes for a type whose default is not known.
pub fn isDefault(of: *const Type, v: Data) bool {
    if (!hasDefault(of)) return v.kind == .typed and v.as.typed.len == 0;
    const t = types.resolved(of);
    if (v.kind != kindOf(t)) return false;
    return switch (v.kind) {
        .integer => v.as.integer == 0,
        .single => @as(u32, @bitCast(v.as.single)) == 0,
        .double => @as(u64, @bitCast(v.as.double)) == 0,
        .extended => std.mem.allEqual(u8, &v.as.extended, 0),
        .complex_single => @as(u64, @bitCast(v.as.complex_single)) == 0,
        .complex_double => @as(u128, @bitCast(v.as.complex_double)) == 0,
        .boolean => !v.as.boolean,
        .text => v.as.text.len == 0,
        .array => std.mem.allEqual(u32, v.as.array.dimensions.items(), 0),
        .cluster => for (t.as.cluster.members.items(), v.as.cluster.items()) |m, x| {
            if (!isDefault(m, x)) break false;
        } else true,
        .typed, .bytes, .object, .timestamp, .path, .refnum, .variant, .class_instance, .flattened_tag, .fixed_point, .picture => false,
    };
}

/// DRAFT: Whether the default value of `t` is known: of a number, a boolean, a string, an array, and a cluster of
/// members whose defaults are known.
fn hasDefault(of: *const Type) bool {
    const t = types.resolved(of);
    return switch (kindOf(t)) {
        .integer, .single, .double, .extended, .complex_single, .complex_double, .boolean => true,
        .array => t.code != .repeated_block,
        .text => t.code == .string,
        .cluster => t.code == .cluster and for (t.as.cluster.members.items()) |m| {
            if (!hasDefault(m)) break false;
        } else true,
        .typed, .bytes, .object, .timestamp, .path, .refnum, .variant, .class_instance, .flattened_tag, .fixed_point, .picture => false,
    };
}

/// DRAFT: The kind of value that stands for a value of `t`, a type after its typedefs; `typed` for a type this
/// grammar does not read.
fn kindOf(t: *const Type) Data.Kind {
    return switch (t.code.number()) {
        .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64 => .integer,
        .single => .single,
        .double => .double,
        .extended => .extended,
        .complex_single => .complex_single,
        .complex_double => .complex_double,
        .none, .complex_extended => switch (t.code) {
            .boolean => .boolean,
            .string, .tag => .text,
            .path => .path,
            .array, .repeated_block, .set, .map => .array,
            .cluster => .cluster,
            .measure_data => if (t.as.measure == .time_stamp) .timestamp else if (measured(t.as.measure)) |m| kindOf(m) else .typed,
            .refnum => if (t.as.refnum.kind == .class_instance) .class_instance else if (t.as.refnum.kind == .user_defined_tag_flattened) .flattened_tag else if (named(t.as.refnum.kind)) .text else if (word(t.as.refnum.kind)) .refnum else .typed,
            .variant => .variant,
            .fixed_point => .fixed_point,
            .picture => .picture,
            .void, .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .sgl, .dbl, .ext, .complex_sgl, .complex_dbl, .complex_ext, .enum_u8, .enum_u16, .enum_u32, .unit_sgl, .unit_dbl, .unit_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext, .boolean_u16, .c_string, .pascal_string, .sub_string, .array_data_pointer, .sub_array, .cluster_variant, .complex_fixed_point, .block, .type_block, .void_block, .aligned_block, .alignment_marker, .typed_refnum, .ptr, .ptr_to, .function, .typedef, .poly_vi, .untyped, _ => .typed,
        },
    };
}

fn testType(code: catalog.TypeCode) Type {
    return .{ .code = code, .flags = .{}, .label = .empty, .unknown = .empty, .as = undefined, .resolved = undefined };
}

test read {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const i16_type = testType(.i16);
    const string = testType(.string);
    var cluster = testType(.cluster);
    cluster.as = .{ .cluster = .{ .members = .of(&[_]*const Type{ &i16_type, &string }) } };
    var array = testType(.array);
    array.as = .{ .array = .{ .dimensions = .of(&[_]i32{-1}), .element = &cluster } };
    const bytes = "\x00\x00\x00\x02" ++ "\xff\xfe\x00\x00\x00\x02ab" ++ "\x00\x07\x00\x00\x00\x00";

    const v = (try read(a, a, .windows_1252, &array, bytes)).?;

    try std.testing.expectEqual(Data.Kind.array, v.kind);
    try std.testing.expectEqual(2, v.as.array.dimensions.items()[0]);
    const first = v.as.array.elements.items()[0].as.cluster.items();
    try std.testing.expectEqual(-2, first[0].as.integer);
    try std.testing.expectEqualStrings("ab", first[1].as.text.items());
    try std.testing.expectEqualSlices(u8, bytes, (try write(a, .windows_1252, &array, &v)).?);
    try std.testing.expect(try read(a, a, .windows_1252, &array, bytes[0 .. bytes.len - 1]) == null);
}

test write {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var stamp = testType(.measure_data);
    stamp.as = .{ .measure = .time_stamp };
    const complex = testType(.complex_sgl);
    const path = testType(.path);
    const components = [_]Slice(u8){ .of("C:"), .of("x") };
    const p: Path = .{ .kind = .absolute, .components = .of(&components) };

    const t = (try write(a, .windows_1252, &stamp, &.{ .kind = .timestamp, .as = .{ .timestamp = .{ .seconds = 1, .fraction = 1 << 63 } } })).?;
    const z = (try write(a, .windows_1252, &complex, &.{ .kind = .complex_single, .as = .{ .complex_single = .{ 1, -1 } } })).?;
    const w = (try write(a, .windows_1252, &path, &.{ .kind = .path, .as = .{ .path = &p } })).?;

    try std.testing.expectEqualSlices(u8, "\x00\x00\x00\x00\x00\x00\x00\x01\x80\x00\x00\x00\x00\x00\x00\x00", t);
    try std.testing.expectEqualSlices(u8, "\x3f\x80\x00\x00\xbf\x80\x00\x00", z);
    try std.testing.expectEqualSlices(u8, "PTH0\x00\x00\x00\x09\x00\x00\x00\x02\x02C:\x01x", w);
    try std.testing.expectEqualStrings("x", (try read(a, a, .windows_1252, &path, w)).?.as.path.components.items()[1].items());
    try std.testing.expectEqual(null, try write(a, .windows_1252, &complex, &.{ .kind = .single, .as = .{ .single = 1 } }));
}

test default {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const u16_type = testType(.u16);
    const path = testType(.path);
    var matrix = testType(.array);
    matrix.as = .{ .array = .{ .dimensions = .of(&[_]i32{ -1, -1 }), .element = &u16_type } };
    var with_path = testType(.cluster);
    with_path.as = .{ .cluster = .{ .members = .of(&[_]*const Type{ &u16_type, &path }) } };
    const bytes = "\x00\x00\x00\x01\x00\x00\x00\x02\x01\x02\xff\xfe";

    const empty = try default(a, &matrix);
    const read_back = (try read(a, a, .windows_1252, &matrix, bytes)).?;

    try std.testing.expectEqual(2, empty.as.array.dimensions.len);
    try std.testing.expect(isDefault(&matrix, empty));
    try std.testing.expect(!isDefault(&matrix, read_back));
    try std.testing.expectEqual(0xfffe, std.mem.bytesToValue(u16, read_back.as.array.numbers.items()[2..4]));
    try std.testing.expectEqualSlices(u8, bytes, (try write(a, .windows_1252, &matrix, &read_back)).?);
    try std.testing.expectEqual(Data.Kind.typed, (try default(a, &with_path)).kind);
}

fn topVariant(c: anytype, v: *Variant) @TypeOf(c.*).Error!void {
    try variant(c, v, 0);
}

test variant {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const i16_type = testType(.i16);
    const top = [_]*const Type{ &i16_type, &i16_type };
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    const bytes = "\x18\x00\x80\x00" ++ "\x00\x01" ++ "\xff\xfe" ++ "\x00\x00\x00\x00";

    const v = (try codec.decodeIn(Variant, topVariant, .{ .gpa = a, .arena = a, .body = bytes, .version = null, .texts = &texts, .fixups = &fixups, .named_variants = &top })).?;

    try std.testing.expect(v.type == &i16_type);
    try std.testing.expectEqual(0, v.types.len);
    try std.testing.expectEqual(-2, v.value.as.integer);
    try std.testing.expectEqualSlices(u8, bytes, try codec.encodeIn(topVariant, .{ .gpa = a, .page = .windows_1252, .version = null, .named_variants = &top }, v));

    const own = "\x20\x00\x80\x00" ++ "\x00\x00\x00\x01" ++ "\x00\x09\x00\x16\x00\x01\x01a\x01" ++ "\x00\x01\x00\x00" ++ "\x00\x00" ++ "\x00\x00\x00\x00";

    const e = (try codec.decodeIn(Variant, topVariant, .{ .gpa = a, .arena = a, .body = own, .version = null, .texts = &texts, .fixups = &fixups })).?;

    try std.testing.expectEqual(1, e.types.items()[0].as.enumeration.property);
    try std.testing.expectEqualSlices(u8, own, try codec.encode(topVariant, a, .windows_1252, null, e));
}

test value {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var class = testType(.refnum);
    class.as = .{ .refnum = .{ .kind = .class_instance, .clients = .empty, .as = undefined } };
    const default_object = "\x00\x00\x00\x01" ++ "\x0b\x09A.lvclass\x00" ++ "\x00\x00\x00\x00\x00\x00\x00\x00";
    const with_data = "\x00\x00\x00\x02" ++ "\x05\x03B.x\x00\x00\x00" ++ "\x00\x01\x00\x00\x00\x00\x00\x02" ++ "\x00\x01\x00\x00\x00\x00\x00\x01" ++ "\x00\x00\x00\x01\x07" ++ "\x00\x00\x00\x00";

    const d = (try read(a, a, .windows_1252, &class, default_object)).?;
    const w = (try read(a, a, .windows_1252, &class, with_data)).?;

    try std.testing.expectEqualStrings("A.lvclass", d.as.class_instance.class.items()[0].items());
    try std.testing.expectEqual(0, d.as.class_instance.levels.items()[0].data.len);
    try std.testing.expectEqual(2, w.as.class_instance.levels.items()[0].version.build);
    try std.testing.expectEqualSlices(u8, "\x07", w.as.class_instance.levels.items()[0].data.items());
    try std.testing.expectEqualSlices(u8, default_object, (try write(a, .windows_1252, &class, &d)).?);
    try std.testing.expectEqualSlices(u8, with_data, (try write(a, .windows_1252, &class, &w)).?);

    var waveform = testType(.measure_data);
    waveform.as = .{ .measure = .float64_waveform };
    const bytes = "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00" ++ "\x3f\xf0" ++ "\x00\x00\x00\x00\x00\x00" ++ "\x00\x00\x00\x01\x40\x00" ++ "\x00\x00\x00\x00\x00\x00" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00" ++ "\x20\x00\x80\x00" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00";

    const v = (try read(a, a, .windows_1252, &waveform, bytes)).?;

    const members = v.as.cluster.items();
    try std.testing.expectEqual(Data.Kind.timestamp, members[0].kind);
    try std.testing.expectEqual(1, members[1].as.double);
    try std.testing.expectEqual(2, std.mem.bytesToValue(f64, members[2].as.array.numbers.items()));
    try std.testing.expectEqualSlices(u8, bytes, (try write(a, .windows_1252, &waveform, &v)).?);

    const path = testType(.path);
    const components = [_]Slice(u8){ .of("C:"), .of("\xc3\xa9") };
    const p: Path = .{ .kind = .absolute, .components = .of(&components) };
    const utf8 = (try write(a, .windows_1252, &path, &.{ .kind = .path, .as = .{ .path = &p } })).?;

    try std.testing.expectEqualSlices(u8, "PTH2\x00\x00\x00\x0cabs \x00\x02C:\x00\x02\xc3\xa9", utf8);
    try std.testing.expectEqualStrings("\xc3\xa9", (try read(a, a, .windows_1252, &path, utf8)).?.as.path.components.items()[1].items());
}
