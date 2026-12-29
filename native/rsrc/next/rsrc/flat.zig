//! DRAFT: Values in LabVIEW's flattened form, read and written by one grammar of `codec.zig`: each value of a
//! type after its typedefs, numbers big-endian in the bytes of their width, a boolean in one byte, a string after
//! its count of bytes, a path as a link stores one, an array after the size of each dimension, and a cluster as
//! its members end to end.

const std = @import("std");

const catalog = @import("../catalog.zig");
const codec = @import("codec.zig");
const links = @import("links.zig");
const model = @import("../model/tree.zig");
const Path = @import("../model/deps.zig").Path;
const Slice = @import("../model/slice.zig").Slice;
const text = @import("text.zig");
const type_list = @import("types.zig");
const types = @import("../model/types.zig");
const Type = types.Type;
const Value = model.Value;
const Variant = model.Variant;
const Version = @import("../model/versions.zig").Version;

const max_depth = 64;
const extended_len = 16;
const handle_len = 4;
const count_len = 4;

/// DRAFT: Reads or writes `v`, a value of type `t`.
pub fn value(c: anytype, t: *const Type, v: *Value) @TypeOf(c.*).Error!void {
    return nested(c, t, v, 0);
}

fn nested(c: anytype, of: *const Type, v: *Value, depth: usize) @TypeOf(c.*).Error!void {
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
                const e = try c.arena.create(model.Elements);
                e.* = .{ .dimensions = .empty, .numbers = .empty, .elements = .empty };
                v.* = .{ .kind = .array, .as = .{ .array = e } };
            }
            const e: *model.Elements = @constCast(v.as.array);
            if (!C.reads and e.dimensions.len != dimensions) return C.refused;
            try c.many(dimensions, u32, &e.dimensions, size);
            var count: usize = 1;
            for (e.dimensions.items()) |n| count = std.math.mul(usize, count, n) catch return C.refused;
            const unit = swapUnit(t.as.array.element);
            if (unit == 0) return elements(c, t.as.array.element, count, &e.elements, depth);
            const len = std.math.mul(usize, count, fixedLen(t.as.array.element)) catch return C.refused;
            try numbers(c, len, unit, &e.numbers);
        },
        .cluster => {
            const members = t.as.cluster.members.items();
            if (C.reads) v.* = .{ .kind = .cluster, .as = .{ .cluster = .of(try c.arena.alloc(Value, members.len)) } };
            if (v.as.cluster.len != members.len) return C.refused;
            for (members, @constCast(v.as.cluster.items())) |m, *x| try nested(c, m, x, depth + 1);
        },
        .measure_data => {
            if (t.as.measure != .time_stamp) return C.refused;
            if (C.reads) v.kind = .timestamp;
            try c.int(i64, &v.as.timestamp.seconds);
            try c.int(u64, &v.as.timestamp.fraction);
        },
        .block => return block(c, t.as.block.size, v),
        .aligned_block => return block(c, t.as.block_of.count, v),
        .void, .void_block, .alignment_marker => if (C.reads) {
            v.* = .empty;
        } else if (v.as.typed.len != 0) return C.refused,
        // TODO: a pointer held as a handle of 4 bytes before LabVIEW 8.6 and as none from 8.6, as the old reader
        // read it; what the handle holds is not decoded.
        .ptr => return block(c, if (c.atLeast(8, 6, 0)) 0 else handle_len, v),
        .ptr_to => return block(c, handle_len, v),
        // TODO: a picture held as a count of bytes and the bytes, kept whole; the drawing they hold is not decoded.
        .picture => {
            if (!C.reads) return c.run(v.as.typed.len, &v.as.typed);
            const start = c.at;
            var n: u32 = undefined;
            try c.int(u32, &n);
            c.at = start;
            v.* = .{ .kind = .typed, .as = .{ .typed = .empty } };
            try c.run(@as(usize, n) + count_len, &v.as.typed);
        },
        .repeated_block => {
            const n = t.as.block_of.count;
            if (C.reads) {
                if (n > c.body.len - c.at and leastLen(t.as.block_of.of) != 0) return C.refused;
                const e = try c.arena.create(model.Elements);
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

/// DRAFT: The value object `o` holds of a data space entry that names it: a constant's constValue, a DCO's defaultData.
fn heldBy(c: anytype, o: *const model.Object) @TypeOf(c.*).Error!*const Value {
    if (o.kind == .constant) return &o.as.constant.constValue;
    if (o.kind == .dco) return &o.as.dco.defaultData;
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
    var n: u32 = if (C.reads) 0 else @intCast(v.types.len);
    try c.int(u32, &n);
    if (C.reads) {
        const own, c.at = try type_list.decodeOwn(c.arena, c.body, c.at, n, v.version, c.texts, .variant) orelse return C.refused;
        v.types = .of(own);
    } else try type_list.encodeOwn(c.gpa, &c.out, c.page, v.version, v.types.items(), .variant);
    var held: u32 = if (C.reads) 0 else @intFromBool(v.type != null);
    try codec.packedWord(c, &held);
    if (held > 1) return C.refused;
    if (C.reads) v.* = .{ .version = v.version, .types = v.types, .type = null, .value = .empty, .attributes = .empty };
    if (held == 1) {
        var place: u32 = if (C.reads) 0 else @intCast((@intFromPtr(v.type.?) - @intFromPtr(v.types.ptr)) / @sizeOf(Type));
        try codec.packedWord(c, &place);
        if (place >= v.types.len) return C.refused;
        v.type = &v.types.items()[place];
        try heldValue(c, v.type.?, &v.value, depth);
    }
    try c.list(u32, Variant.Attribute, &v.attributes, attribute);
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
fn heldValue(c: anytype, t: *const Type, v: *Value, depth: usize) @TypeOf(c.*).Error!void {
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

/// DRAFT: Reads or writes the `n` bytes of a block, whose layout the type does not give.
fn block(c: anytype, n: usize, v: *Value) @TypeOf(c.*).Error!void {
    if (@TypeOf(c.*).reads) v.* = .{ .kind = .typed, .as = .{ .typed = .empty } };
    try c.run(n, &v.as.typed);
}

// TODO: the kinds of refnum the old reader read as a counted text, the name of what they refer to; no law holds
// the list.
fn named(kind: catalog.RefnumKind) bool {
    return kind == .visa or kind == .ivi or kind == .user_defined_tag or kind == .imaq;
}

// TODO: the kinds of refnum the old reader read as one word; no law holds the list.
fn word(kind: catalog.RefnumKind) bool {
    return switch (kind) {
        .generic, .data_log, .auto_ref, .lv_object_control, .notifier, .queue, .user_defined, .event_registration, .dot_net, .user_event, .data_value_reference, .fifo, .byte_stream, .device, .occurrence, .tcp_connection, .menu, .data_socket, .udp_connection, .irda_connection, .callback, .bluetooth_connection, .tdms_file => true,
        .imaq, .visa, .ivi, .user_defined_tag, .user_defined_tag_flattened, .class_instance, _ => false,
    };
}

fn size(c: anytype, n: *u32) @TypeOf(c.*).Error!void {
    try c.int(u32, n);
}

/// DRAFT: Reads or writes `len` bytes of numbers each `unit` bytes wide, flattened big-endian and held in the
/// machine's byte order.
fn numbers(c: anytype, len: usize, unit: usize, all: *Slice(u8)) @TypeOf(c.*).Error!void {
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

fn elements(c: anytype, element: *const Type, count: usize, all: *Slice(Value), depth: usize) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (C.reads) {
        if (count > c.body.len - c.at and leastLen(element) != 0) return C.refused;
        all.* = .of(try c.arena.alloc(Value, count));
    } else if (all.len != count) return C.refused;
    for (@constCast(all.items())) |*x| try nested(c, element, x, depth + 1);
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

fn integer(c: anytype, T: type, v: *Value) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var x: T = if (C.reads) 0 else if (T == u64) @bitCast(v.as.integer) else std.math.cast(T, v.as.integer) orelse return C.refused;
    try c.int(T, &x);
    if (C.reads) v.* = .{ .kind = .integer, .as = .{ .integer = if (T == u64) @bitCast(x) else x } };
}

fn float(c: anytype, Bits: type, x: anytype, v: ?*Value, kind: Value.Kind) @TypeOf(c.*).Error!void {
    var bits: Bits = @bitCast(x.*);
    try c.int(Bits, &bits);
    if (@TypeOf(c.*).reads) {
        x.* = @bitCast(bits);
        if (v) |whole| whole.kind = kind;
    }
}

/// DRAFT: The value of type `t` that `bytes` hold whole, its texts in `page` and its parts allocated with
/// `arena`; null where they hold no value of `t` or one this grammar does not read.
pub fn read(arena: std.mem.Allocator, page: text.CodePage, t: *const Type, bytes: []const u8) error{OutOfMemory}!?Value {
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    var r: codec.Reader = .{ .arena = arena, .body = bytes, .version = null, .texts = &texts, .fixups = &fixups };
    var v: Value = .empty;
    value(&r, t, &v) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else null;
    if (!r.done()) return null;
    for (texts.items) |s| s.* = .of(try text.toUtf8(arena, page, s.items()) orelse return null);
    return v;
}

/// DRAFT: The flattened bytes of `v`, a value of type `t`, its texts in `page`, allocated with `gpa`; null where
/// `v` is no value of `t` this grammar writes or holds a text `page` has no code for.
pub fn write(gpa: std.mem.Allocator, page: text.CodePage, t: *const Type, v: *const Value) error{OutOfMemory}!?[]u8 {
    var w: codec.Writer = .{ .gpa = gpa, .page = page, .version = null };
    defer w.out.deinit(gpa);
    value(&w, t, @constCast(v)) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else null;
    return try w.out.toOwnedSlice(gpa);
}

/// DRAFT: The default value of `t`, its parts allocated with `arena`: zero, false, an empty text, an array of no
/// elements, a cluster of the defaults of its members; a value of no bytes for a type whose default is not known.
pub fn default(arena: std.mem.Allocator, of: *const Type) error{OutOfMemory}!Value {
    if (!hasDefault(of)) return .empty;
    const t = types.resolved(of);
    var v: Value = .{ .kind = kindOf(t), .as = undefined };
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
            const e = try arena.create(model.Elements);
            const zeros = try arena.alloc(u32, t.as.array.dimensions.len);
            @memset(zeros, 0);
            e.* = .{ .dimensions = .of(zeros), .numbers = .empty, .elements = .empty };
            v.as = .{ .array = e };
        },
        .cluster => {
            const members = t.as.cluster.members.items();
            const all = try arena.alloc(Value, members.len);
            for (members, all) |m, *x| x.* = try default(arena, m);
            v.as = .{ .cluster = .of(all) };
        },
        .number, .bytes, .texts, .rect, .point, .color, .object, .record, .list, .reference, .typed, .type, .timestamp, .path, .refnum, .variant => return .empty,
    }
    return v;
}

/// DRAFT: Whether `v` is the default value of `t`, a value of no bytes for a type whose default is not known.
pub fn isDefault(of: *const Type, v: Value) bool {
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
        .number, .bytes, .texts, .rect, .point, .color, .object, .record, .list, .reference, .typed, .type, .timestamp, .path, .refnum, .variant => false,
    };
}

/// DRAFT: Whether the default value of `t` is known: of a number, a boolean, a string, an array, and a cluster of
/// members whose defaults are known.
fn hasDefault(of: *const Type) bool {
    const t = types.resolved(of);
    return switch (kindOf(t)) {
        .integer, .single, .double, .extended, .complex_single, .complex_double, .boolean => true,
        .array => t.code == .array,
        .text => t.code == .string,
        .cluster => for (t.as.cluster.members.items()) |m| {
            if (!hasDefault(m)) break false;
        } else true,
        .number, .bytes, .texts, .rect, .point, .color, .object, .record, .list, .reference, .typed, .type, .timestamp, .path, .refnum, .variant => false,
    };
}

/// DRAFT: The kind of value that stands for a value of `t`, a type after its typedefs; `typed` for a type this
/// grammar does not read.
fn kindOf(t: *const Type) Value.Kind {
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
            .array, .repeated_block => .array,
            .cluster => .cluster,
            .measure_data => if (t.as.measure == .time_stamp) .timestamp else .typed,
            .refnum => if (named(t.as.refnum.kind)) .text else if (word(t.as.refnum.kind)) .refnum else .typed,
            .variant => .variant,
            .void, .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .sgl, .dbl, .ext, .complex_sgl, .complex_dbl, .complex_ext, .enum_u8, .enum_u16, .enum_u32, .unit_sgl, .unit_dbl, .unit_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext, .boolean_u16, .picture, .c_string, .pascal_string, .sub_string, .array_data_pointer, .sub_array, .cluster_variant, .complex_fixed_point, .fixed_point, .block, .type_block, .void_block, .aligned_block, .alignment_marker, .typed_refnum, .set, .map, .ptr, .ptr_to, .function, .typedef, .poly_vi, .untyped, _ => .typed,
        },
    };
}

fn testType(code: catalog.TypeCode) Type {
    return .{ .code = code, .flags = .{}, .label = .empty, .unknown = .empty, .as = undefined };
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

    const v = (try read(a, .windows_1252, &array, bytes)).?;

    try std.testing.expectEqual(Value.Kind.array, v.kind);
    try std.testing.expectEqual(2, v.as.array.dimensions.items()[0]);
    const first = v.as.array.elements.items()[0].as.cluster.items();
    try std.testing.expectEqual(-2, first[0].as.integer);
    try std.testing.expectEqualStrings("ab", first[1].as.text.items());
    try std.testing.expectEqualSlices(u8, bytes, (try write(a, .windows_1252, &array, &v)).?);
    try std.testing.expect(try read(a, .windows_1252, &array, bytes[0 .. bytes.len - 1]) == null);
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
    try std.testing.expectEqualStrings("x", (try read(a, .windows_1252, &path, w)).?.as.path.components.items()[1].items());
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
    const read_back = (try read(a, .windows_1252, &matrix, bytes)).?;

    try std.testing.expectEqual(2, empty.as.array.dimensions.len);
    try std.testing.expect(isDefault(&matrix, empty));
    try std.testing.expect(!isDefault(&matrix, read_back));
    try std.testing.expectEqual(0xfffe, std.mem.bytesToValue(u16, read_back.as.array.numbers.items()[2..4]));
    try std.testing.expectEqualSlices(u8, bytes, (try write(a, .windows_1252, &matrix, &read_back)).?);
    try std.testing.expectEqual(Value.Kind.typed, (try default(a, &with_path)).kind);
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

    const v = (try codec.decodeIn(Variant, topVariant, .{ .arena = a, .body = bytes, .version = null, .texts = &texts, .fixups = &fixups, .named_variants = &top })).?;

    try std.testing.expect(v.type == &i16_type);
    try std.testing.expectEqual(0, v.types.len);
    try std.testing.expectEqual(-2, v.value.as.integer);
    try std.testing.expectEqualSlices(u8, bytes, try codec.encodeIn(topVariant, .{ .gpa = a, .page = .windows_1252, .version = null, .named_variants = &top }, v));
}
