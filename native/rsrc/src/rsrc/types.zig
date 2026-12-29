//! DRAFT: The type list resource (VCTP): a big-endian word that counts the types, the types, then the top
//! types: a half-word count and, for each, the index of its type. A type is a half-word that counts its bytes,
//! a flag byte, the type code, what the code's shape holds, then, when the flag byte says it has one, the
//! label as a Pascal string padded to an even length. A type names another by its index, but for the base of
//! a typedef, which follows the typedef's name in full. `decode` reads the resource and `encode` writes it;
//! one function per shape serves both, handed a `Reader` or a `Writer`.

const std = @import("std");

const assert = @import("../assert.zig").assert;
const Bytes = @import("../model/slice.zig").Bytes;
const catalog = @import("../catalog.zig");
const encoding = @import("text.zig");
const fixed = @import("fixed.zig");
const model = @import("../model/types.zig");
const Slice = @import("../model/slice.zig").Slice;
pub const Type = model.Type;
const Version = @import("../model/versions.zig").Version;

const head_len = 4;
const labeled_bit = 0x40;
const root_class = "LabVIEW Object";
const max_depth = 64;

/// DRAFT: Whether the bytes of a type of `shape` end where what the shape holds ends, but for the label.
fn whole(s: Type.Shape) bool {
    return switch (s) {
        .refnum, .tag, .unknown => false,
        .none, .numeric, .unit, .enumeration, .string, .poly, .array, .cluster, .function, .measure, .pointer, .block, .block_of, .typedef, .fixed_point => true,
    };
}

/// DRAFT: Whether parameters' flags take four bytes, as from LabVIEW 10.0, else two.
fn wideFlags(version: ?Version) bool {
    const v = version orelse return true;
    return v.atLeast(10, 0);
}

pub const Read = struct { types: []Type, top: []*const Type };

const Undecodable = error{ Undecodable, OutOfMemory };

pub const Reader = struct {
    /// DRAFT: allocates `texts`
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    body: []const u8,
    at: usize = 0,
    end: usize,
    pool: []Type = &.{},
    wide: bool,
    form: Form = .list,
    depth: u32 = 0,
    /// DRAFT: where the type being read starts
    start: usize = 0,
    /// DRAFT: every text read, still in the document's code page
    texts: *std.ArrayList(*Slice(u8)),

    pub const Error = Undecodable;

    fn take(r: *Reader, n: usize) Undecodable![]const u8 {
        if (r.end - r.at < n) return error.Undecodable;
        defer r.at += n;
        return r.body[r.at..][0..n];
    }

    fn int(r: *Reader, T: type, v: *T) Undecodable!void {
        v.* = fixed.get(T, try r.take(fixed.size(T)));
    }

    fn count(r: *Reader, N: type) Undecodable!usize {
        var n: N = undefined;
        try r.int(N, &n);
        if (n > r.end - r.at) return error.Undecodable;
        return n;
    }

    fn ref(r: *Reader, v: **const Type) Undecodable!void {
        var i: u16 = undefined;
        try r.int(u16, &i);
        if (i >= r.pool.len) return error.Undecodable;
        v.* = &r.pool[i];
    }

    fn text(r: *Reader, v: *Slice(u8)) Undecodable!void {
        v.* = .of(try r.take((try r.take(1))[0]));
        try r.texts.append(r.gpa, v);
    }

    fn counted(r: *Reader, N: type, v: *Slice(u8)) Undecodable!void {
        v.* = .of(try r.take(try r.count(N)));
        try r.texts.append(r.gpa, v);
    }

    fn raw(r: *Reader, N: type, v: *Bytes) Undecodable!void {
        v.* = .of(try r.arena.dupe(u8, try r.take(try r.count(N))));
    }

    fn pad(r: *Reader, start: usize) Undecodable!void {
        if ((r.at - start) & 1 != 0 and (try r.take(1))[0] != 0) return error.Undecodable;
    }

    fn list(r: *Reader, N: type, T: type, v: *Slice(T), each: anytype) Undecodable!void {
        const items = try r.arena.alloc(T, try r.count(N));
        for (items) |*item| try each(r, item);
        v.* = .of(items);
    }

    fn mutable(_: *Reader, T: type, v: *Slice(T)) []T {
        return @constCast(v.items());
    }

    fn base(r: *Reader, v: *model.Type.Typedef) Undecodable!void {
        const t = try r.arena.create(Type);
        var stored: u16 = undefined;
        if (r.end - r.at < 2) return error.Undecodable;
        stored = fixed.get(u16, r.body[r.at..][0..2]);
        if (stored < r.end - r.at) return error.Undecodable;
        v.base_length_excess = @intCast(stored - (r.end - r.at));
        try descriptor(r, t, v.base_length_excess);
        if (r.at != r.end) return error.Undecodable;
        v.base = t;
    }
};

pub const Writer = struct {
    gpa: std.mem.Allocator,
    out: *std.ArrayList(u8),
    page: encoding.CodePage,
    pool: []const Type,
    wide: bool,
    form: Form = .list,
    /// DRAFT: where the type being written starts
    start: usize = 0,

    pub const Error = error{ OutOfMemory, NotInCodePage, TooLarge };

    fn int(w: *Writer, T: type, v: *const T) Error!void {
        var b: [fixed.size(T)]u8 = undefined;
        fixed.put(T, v.*, &b);
        try w.out.appendSlice(w.gpa, &b);
    }

    fn count(w: *Writer, N: type, n: usize) Error!void {
        const c = std.math.cast(N, n) orelse return error.TooLarge;
        try w.int(N, &c);
    }

    fn ref(w: *Writer, v: *const *const Type) Error!void {
        const i = (@intFromPtr(v.*) - @intFromPtr(w.pool.ptr)) / @sizeOf(Type);
        assert(i < w.pool.len);
        try w.count(u16, i);
    }

    fn text(w: *Writer, v: *const Slice(u8)) Error!void {
        const stored = try encoding.fromUtf8(w.gpa, w.page, v.items()) orelse return error.NotInCodePage;
        try w.count(u8, stored.len);
        try w.out.appendSlice(w.gpa, stored);
    }

    fn counted(w: *Writer, N: type, v: *const Slice(u8)) Error!void {
        const stored = try encoding.fromUtf8(w.gpa, w.page, v.items()) orelse return error.NotInCodePage;
        try w.count(N, stored.len);
        try w.out.appendSlice(w.gpa, stored);
    }

    fn raw(w: *Writer, N: type, v: *const Bytes) Error!void {
        try w.count(N, v.len);
        try w.out.appendSlice(w.gpa, v.items());
    }

    fn pad(w: *Writer, start: usize) Error!void {
        if ((w.out.items.len - start) & 1 != 0) try w.out.append(w.gpa, 0);
    }

    fn list(w: *Writer, N: type, T: type, v: *const Slice(T), each: anytype) Error!void {
        try w.count(N, v.len);
        for (v.items()) |*item| try each(w, item);
    }

    fn mutable(_: *Writer, T: type, v: *const Slice(T)) []const T {
        return v.items();
    }

    fn base(w: *Writer, v: *const model.Type.Typedef) Error!void {
        try writeDescriptor(w, v.base, v.base_length_excess);
    }
};

fn at(c: anytype) usize {
    return if (@TypeOf(c) == *Reader) c.at else c.out.items.len;
}

/// DRAFT: Pads what is written of the type so far to an even length.
fn padEven(c: anytype) @TypeOf(c.*).Error!void {
    try c.pad(c.start);
}

fn ref(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.ref(v);
}

fn label(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.text(v);
}

fn int32(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.int(i32, v);
}

fn int16(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.int(u16, v);
}

fn unitTerm(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.int(u16, &v.unknown_0);
    try c.int(u16, &v.unknown_2);
}

fn parameterRef(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.ref(&v.type);
}

fn event(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.int(u16, &v.unknown_0);
    try c.int(u32, &v.unknown_2);
    try c.int(u16, &v.unknown_6);
}

fn words(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    for (v) |*x| try c.int(u32, x);
}

fn fixedValue(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.int(u16, &v.lead);
    try c.int(u16, &v.word_length);
    try c.int(i32, &v.integer_word_length);
    try c.int(i64, &v.mantissa);
}

fn paddedText(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    const start = at(c);
    try c.text(v);
    try c.pad(start);
}

/// DRAFT: The name of a LabVIEW class: a count byte, then either the bare name "LabVIEW Object", or the
/// parts of the qualified name as Pascal strings and a zero byte, the count taking in itself and the parts.
fn className(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    if (@TypeOf(c) == *Reader) {
        const n = (try c.take(1))[0];
        const start = c.at;
        if (n == root_class.len and c.end - c.at >= n and std.mem.eql(u8, c.body[c.at..][0..n], root_class)) {
            c.at -= 1;
            const one = try c.arena.alloc(Slice(u8), 1);
            try c.text(&one[0]);
            v.* = .of(one);
            return;
        }
        if (n < 2) return error.Undecodable;
        const saved = c.end;
        c.end = start + n - 1;
        var parts: std.ArrayList(Slice(u8)) = .empty;
        defer parts.deinit(c.gpa);
        while (c.at < c.end) {
            if (c.body[c.at] == 0) return error.Undecodable;
            try parts.append(c.gpa, undefined);
            const p = &parts.items[parts.items.len - 1];
            p.* = .of(try c.take(c.body[c.at] + 1));
            p.* = .of(p.items()[1..]);
        }
        c.end = saved;
        if ((try c.take(1))[0] != 0 or parts.items.len == 0) return error.Undecodable;
        if (parts.items.len == 1 and std.mem.eql(u8, parts.items[0].items(), root_class)) return error.Undecodable;
        v.* = .of(try c.arena.dupe(Slice(u8), parts.items));
        for (@constCast(v.items())) |*p| try c.texts.append(c.gpa, p);
    } else {
        const parts = v.items();
        if (parts.len == 1 and std.mem.eql(u8, parts[0].items(), root_class)) return c.text(&parts[0]);
        const n_at = c.out.items.len;
        try c.out.append(c.gpa, 0);
        for (parts) |*p| try c.text(p);
        const n = c.out.items.len - n_at;
        if (n > std.math.maxInt(u8)) return error.TooLarge;
        c.out.items[n_at] = @intCast(n);
        try c.out.append(c.gpa, 0);
    }
}

fn refnum(c: anytype, r: anytype) @TypeOf(c.*).Error!void {
    try c.int(catalog.RefnumKind, &r.kind);
    const layout = r.kind.layout();
    if (@TypeOf(c) == *Reader) {
        r.clients = .empty;
        r.as = switch (layout.holds) {
            .control => .{ .control = .{ .flags = 0, .item = 0, .item_code = 0, .parts = .empty } },
            .tag => .{ .tag = .{ .name = .empty, .values = .empty, .library = .empty, .version = undefined } },
            .none => std.mem.zeroes(@TypeOf(r.as)),
            .class, .event_registration, .dot_net, .auto_ref => undefined,
        };
    }
    if (layout.clients) try c.list(u16, *const Type, &r.clients, ref);
    switch (layout.holds) {
        .none => {},
        .control => {
            const k = &r.as.control;
            try c.int(u16, &k.flags);
            try c.int(u16, &k.item);
            if (k.item == 0) return;
            try c.int(u32, &k.item_code);
            try c.list(u32, Slice(u8), &k.parts, label);
        },
        .class => {
            try className(c, &r.as.class.name);
            try padEven(c);
        },
        .event_registration => {
            try c.int(u16, &r.as.event_registration.unknown_lead);
            try c.list(u16, model.Type.Refnum.EventRegistration.Event, &r.as.event_registration.events, event);
        },
        .dot_net => {
            try c.int(u32, &r.as.dot_net.unknown_lead);
            try c.counted(u32, &r.as.dot_net.type_name);
        },
        .auto_ref => {
            const a = &r.as.auto_ref;
            try c.int(u8, &a.unknown_lead);
            try c.list(u8, [5]u32, &a.entries, words);
            try words(c, &a.unknown_tail);
        },
        .tag => {
            const g = &r.as.tag;
            try paddedText(c, &g.name);
            try c.list(u16, u16, &g.values, int16);
            if (layout.library) try paddedText(c, &g.library);
            try c.int(Version, &g.version);
        },
    }
}

/// DRAFT: The property byte of a number, a unit or an enumeration, which the own types of a resource of a file
/// before LabVIEW 8.6 do not hold, nor an enumeration of a flattened variant.
fn property(c: anytype, v: *u8, enumeration: bool) @TypeOf(c.*).Error!void {
    if (c.form == .list or (c.form == .variant and !enumeration)) return c.int(u8, v);
    if (@TypeOf(c) == *Reader) v.* = 0 else if (v.* != 0) return error.TooLarge;
}

fn shape(c: anytype, t: anytype) @TypeOf(c.*).Error!void {
    switch (t.code.shape()) {
        .none, .unknown => {},
        .numeric => try property(c, &t.as.numeric.property, false),
        .unit => {
            try c.list(u16, model.Type.Unit.Term, &t.as.unit.units, unitTerm);
            try property(c, &t.as.unit.property, false);
        },
        .enumeration => {
            const start = at(c);
            try c.list(u16, Slice(u8), &t.as.enumeration.items, label);
            try c.pad(start);
            try property(c, &t.as.enumeration.property, true);
        },
        .string => try c.int(i32, &t.as.string.size),
        .poly => try c.int(u32, &t.as.poly.id),
        .tag => {
            try c.int(u32, &t.as.tag.unknown_0);
            try c.int(u16, &t.as.tag.kind);
        },
        .array => {
            try c.list(u16, i32, &t.as.array.dimensions, int32);
            try c.ref(&t.as.array.element);
        },
        .cluster => try c.list(u16, *const Type, &t.as.cluster.members, ref),
        .function => {
            const f = &t.as.function;
            try c.list(u16, model.Type.Function.Parameter, &f.parameters, parameterRef);
            try c.int(u16, &f.flags);
            try c.int(model.Type.Function.Connector, &f.connector);
            for (c.mutable(model.Type.Function.Parameter, &f.parameters)) |*p| {
                if (c.wide) {
                    try c.int(model.Type.Function.Parameter.Flags, &p.flags);
                } else {
                    const all: u32 = @bitCast(p.flags);
                    var low: u16 = @truncate(all);
                    try c.int(u16, &low);
                    if (@TypeOf(c) == *Reader) p.flags = @bitCast(@as(u32, low)) else if (low != all) return error.TooLarge;
                }
            }
            try c.raw(u16, &f.unknown_list);
        },
        .measure => try c.int(catalog.MeasureFlavor, &t.as.measure),
        .refnum => try refnum(c, &t.as.refnum),
        .pointer => try c.ref(&t.as.pointer),
        .block => try c.int(u32, &t.as.block.size),
        .block_of => {
            try c.int(u32, &t.as.block_of.count);
            try c.ref(&t.as.block_of.of);
        },
        .typedef => {
            try c.int(u32, &t.as.typedef.flags);
            try c.list(u32, Slice(u8), &t.as.typedef.name, label);
            try c.base(&t.as.typedef);
        },
        .fixed_point => {
            const x = &t.as.fixed_point;
            try c.int(u8, &x.unknown_0);
            try c.int(u8, &x.encoding);
            try c.int(u16, &x.word_length);
            try c.int(i32, &x.integer_word_length);
            try fixedValue(c, &x.minimum);
            try fixedValue(c, &x.maximum);
            try fixedValue(c, &x.delta);
        },
    }
}

/// DRAFT: Whether a Pascal string padded to an even length starts at `start` and ends at `end`.
fn labelAt(b: []const u8, start: usize, end: usize) bool {
    const n: usize = b[start];
    const padded = 1 + n + ((1 + n) & 1);
    return start + padded == end and (padded == 1 + n or b[end - 1] == 0);
}

fn descriptor(r: *Reader, t: *Type, excess: u16) Undecodable!void {
    r.depth += 1;
    defer r.depth -= 1;
    if (r.depth > max_depth) return error.Undecodable;
    const start = r.at;
    var stored: u16 = undefined;
    try r.int(u16, &stored);
    const len = stored -% excess;
    if (stored < excess or len < head_len or len > r.end - start) return error.Undecodable;
    const saved = .{ r.end, r.start };
    r.end = start + len;
    r.start = start;
    defer r.end, r.start = saved;
    const flags = (try r.take(1))[0];
    t.* = .{ .code = @fromBackingInt((try r.take(1))[0]), .flags = @bitCast(flags & ~@as(u8, labeled_bit)), .label = .empty, .as = std.mem.zeroes(@FieldType(Type, "as")), .unknown = .empty, .resolved = t };
    try shape(r, t);
    if (t.code.shape() == .typedef) t.resolved = t.as.typedef.base.resolved;
    const sh = t.code.shape();
    var label_at = r.end;
    if (flags & labeled_bit != 0) {
        if (sh == .typedef) return error.Undecodable;
        if (whole(sh)) {
            if (r.at == r.end or !labelAt(r.body, r.at, r.end)) return error.Undecodable;
            label_at = r.at;
        } else {
            label_at = r.end;
            while (label_at > r.at) {
                label_at -= 1;
                if (labelAt(r.body, label_at, r.end)) break;
            } else return error.Undecodable;
        }
    }
    if (whole(sh) and label_at != r.at) return error.Undecodable;
    t.unknown = .of(try r.arena.dupe(u8, r.body[r.at..label_at]));
    r.at = label_at;
    if (flags & labeled_bit != 0) {
        try r.text(&t.label);
        if (t.label.len == 0) return error.Undecodable;
        r.at = r.end;
    }
}

fn writeDescriptor(w: *Writer, t: *const Type, excess: u16) Writer.Error!void {
    const start = w.out.items.len;
    const saved = w.start;
    w.start = start;
    defer w.start = saved;
    try w.out.appendNTimes(w.gpa, 0, 2);
    const flags: u8 = @bitCast(t.flags);
    try w.out.append(w.gpa, flags | if (t.label.len != 0) @as(u8, labeled_bit) else 0);
    try w.out.append(w.gpa, @backingInt(t.code));
    var copy = t.*;
    try shape(w, &copy);
    try w.out.appendSlice(w.gpa, t.unknown.items());
    if (t.label.len != 0) try paddedText(w, &t.label);
    const len = std.math.cast(u16, w.out.items.len - start + excess) orelse return error.TooLarge;
    std.mem.writeInt(u16, w.out.items[start..][0..2], len, .big);
}

/// DRAFT: Where a list of types lies: in the type list resource of the document; in a file before LabVIEW 8.6, in a
/// resource that holds its own, whose numbers, units and enumerations hold no property byte; or in a flattened
/// variant, whose enumerations hold none.
pub const Form = enum { list, own, variant };

/// DRAFT: The types and top types of a VCTP body, or of the own types a DTHP body of `form` own holds, allocated
/// with `arena`, their texts still in the document's code page; each text's place is appended to `texts` with
/// `gpa`. Null when the body does not read.
pub fn decode(gpa: std.mem.Allocator, arena: std.mem.Allocator, body: []const u8, version: ?Version, texts: *std.ArrayList(*Slice(u8)), form: Form) error{OutOfMemory}!?Read {
    const mark = texts.items.len;
    return decodeAll(gpa, arena, body, version, texts, form) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Undecodable => {
            texts.shrinkRetainingCapacity(mark);
            return null;
        },
    };
}

fn decodeAll(gpa: std.mem.Allocator, arena: std.mem.Allocator, body: []const u8, version: ?Version, texts: *std.ArrayList(*Slice(u8)), form: Form) Undecodable!Read {
    var r: Reader = .{ .gpa = gpa, .arena = arena, .body = body, .end = body.len, .wide = wideFlags(version), .form = form, .texts = texts };
    var n: u32 = undefined;
    try r.int(u32, &n);
    try pool(&r, n);
    var top: Slice(*const Type) = undefined;
    try r.list(u16, *const Type, &top, ref);
    if (r.at != body.len) return error.Undecodable;
    return .{ .types = r.pool, .top = @constCast(top.items()) };
}

fn pool(r: *Reader, n: usize) Undecodable!void {
    if (!spans(r.body[r.at..r.end], n)) return error.Undecodable;
    r.pool = try r.arena.alloc(Type, n);
    for (r.pool) |*t| try descriptor(r, t, 0);
    for (r.pool) |*t| {
        var x: *Type = t;
        while (true) {
            x.error_cluster = model.isErrorCluster(x);
            if (x.code.shape() != .typedef) break;
            x = @constCast(x.as.typedef.base);
        }
    }
}

/// DRAFT: Whether `bytes` begin with `n` descriptors end to end, each as long as the half-word it leads with counts,
/// at least `head_len`: what the types of a pool take before they are read.
fn spans(bytes: []const u8, n: usize) bool {
    if (n > bytes.len / head_len) return false;
    var from: usize = 0;
    for (0..n) |_| {
        if (bytes.len - from < head_len) return false;
        const len = std.mem.readInt(u16, bytes[from..][0..2], .big);
        if (len < head_len or len > bytes.len - from) return false;
        from += len;
    }
    return true;
}

/// DRAFT: The `n` types of `form`, own or variant, that `body` holds from `start`, and where they end; null when
/// they do not read.
pub fn decodeOwn(gpa: std.mem.Allocator, arena: std.mem.Allocator, body: []const u8, start: usize, n: usize, version: ?Version, texts: *std.ArrayList(*Slice(u8)), form: Form) error{OutOfMemory}!?struct { []Type, usize } {
    const mark = texts.items.len;
    var r: Reader = .{ .gpa = gpa, .arena = arena, .body = body, .at = start, .end = body.len, .wide = wideFlags(version), .form = form, .texts = texts };
    pool(&r, n) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Undecodable => {
            texts.shrinkRetainingCapacity(mark);
            return null;
        },
    };
    return .{ r.pool, r.at };
}

/// DRAFT: Appends to `out` the types `types` of `form`, own or variant, their texts in `page`.
pub fn encodeOwn(gpa: std.mem.Allocator, out: *std.ArrayList(u8), page: encoding.CodePage, version: ?Version, types: []const Type, form: Form) Writer.Error!void {
    var w: Writer = .{ .gpa = gpa, .out = out, .page = page, .pool = types, .wide = wideFlags(version), .form = form };
    for (types) |*t| try writeDescriptor(&w, t, 0);
}

/// DRAFT: The VCTP body of `types` and `top`, or the DTHP body that holds them as its own when `form` is own, its
/// texts in `page`, allocated with `gpa`.
pub fn encode(gpa: std.mem.Allocator, page: encoding.CodePage, version: ?Version, types: []const Type, top: []const *const Type, form: Form) Writer.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var w: Writer = .{ .gpa = gpa, .out = &out, .page = page, .pool = types, .wide = wideFlags(version), .form = form };
    try w.count(u32, types.len);
    for (types) |*t| try writeDescriptor(&w, t, 0);
    const list: Slice(*const Type) = .of(top);
    try w.list(u16, *const Type, &list, ref);
    return out.toOwnedSlice(gpa);
}

test decode {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    const body = "\x00\x00\x00\x03" ++
        "\x00\x05\x00\x03\x00" ++
        "\x00\x0a\x40\x30\xff\xff\xff\xff\x01s" ++
        "\x00\x0a\x00\x50\x00\x02\x00\x00\x00\x01" ++
        "\x00\x02\x00\x02\x00\x01";

    const read = (try decode(a, a, body, null, &texts, .list)).?;

    try std.testing.expectEqual(catalog.TypeCode.cluster, read.types[2].code);
    try std.testing.expectEqualStrings("s", read.types[1].label.items());
    try std.testing.expectEqual(-1, read.types[1].as.string.size);
    try std.testing.expectEqual(&read.types[1], read.types[2].as.cluster.members.items()[1]);
    try std.testing.expectEqual(&read.types[2], read.top[0]);
    try std.testing.expectEqualSlices(u8, body, try encode(a, .windows_1252, null, read.types, read.top, .list));

    const classes = "\x00\x00\x00\x02" ++
        "\x00\x14\x00\x70\x00\x1e\x00\x00\x0b\x09A.lvclass\x00" ++
        "\x00\x18\x00\x70\x00\x1e\x00\x00\x0eLabVIEW Object\x00" ++
        "\x00\x02\x00\x00\x00\x01";

    const refs = (try decode(a, a, classes, null, &texts, .list)).?;

    for (refs.types, [_][]const u8{ "A.lvclass", "LabVIEW Object" }) |t, name| {
        try std.testing.expectEqual(catalog.RefnumKind.class_instance, t.as.refnum.kind);
        try std.testing.expectEqualStrings(name, t.as.refnum.as.class.name.items()[0].items());
        try std.testing.expectEqual(0, t.unknown.len);
    }
    try std.testing.expectEqualSlices(u8, classes, try encode(a, .windows_1252, null, refs.types, refs.top, .list));
}
