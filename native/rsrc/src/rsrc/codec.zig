//! DRAFT: Big-endian layouts that a resource stores, read and written by one grammar. A grammar is a
//! function `fn (c: anytype, v: anytype) @TypeOf(c.*).Error!void` that names the members of a model value
//! in the order a resource stores them; handed a `Reader` it fills them, handed a `Writer` it writes them.
//! Counts, lengths and pad bytes are computed by the writer and checked by the reader.

const std = @import("std");

const assert = @import("../assert.zig").assert;
const Bytes = @import("../model/slice.zig").Bytes;
const encoding = @import("text.zig");
const fixed = @import("fixed.zig");
const Object = @import("../model/tree.zig").Object;
const Slice = @import("../model/slice.zig").Slice;
const Type = @import("../model/types.zig").Type;
const Version = @import("../model/versions.zig").Version;

const Undecodable = error{ Undecodable, OutOfMemory };

/// DRAFT: A member that names an object of the document by its oid, read before the objects are known.
pub const Fixup = struct { slot: **const Object, oid: u32 };

/// DRAFT: A member that names an entry of the document's top types by its place, counted from 1, read before the
/// types are known.
pub const TypeFixup = struct { slot: *?*const *const Type, index: u32 };

pub const Reader = struct {
    /// DRAFT: allocates `texts` and `fixups`
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    body: []const u8,
    at: usize = 0,
    version: ?Version,
    /// DRAFT: every text read, still in the document's code page
    texts: *std.ArrayList(*Slice(u8)),
    /// DRAFT: every object named, by oid
    fixups: *std.ArrayList(Fixup),
    /// DRAFT: whether the places a link names are places of the data space rather than objects
    data_space: bool = false,
    /// DRAFT: the document's top types, among which a variant flattened by LabVIEW 8.6 or later names its type rather
    /// than holding its own, as one in a data space does; null where variants hold their own
    named_variants: ?[]const *const Type = null,
    /// DRAFT: every top type named, by place; null where the body names none
    type_fixups: ?*std.ArrayList(TypeFixup) = null,
    /// DRAFT: whether `body` is allocated in `arena`, so that the bytes read are runs of it rather than copies
    lasting: bool = false,

    pub const Error = Undecodable;
    pub const reads = true;
    /// DRAFT: what a grammar returns for bytes or a value it does not take
    pub const refused: Error = error.Undecodable;

    pub fn atLeast(r: *const Reader, major: u8, minor: u8, patch: u8) bool {
        return reached(r.version, major, minor, patch);
    }

    pub fn take(r: *Reader, n: usize) Error![]const u8 {
        if (r.body.len - r.at < n) return error.Undecodable;
        defer r.at += n;
        return r.body[r.at..][0..n];
    }

    pub fn int(r: *Reader, T: type, v: *T) Error!void {
        v.* = fixed.get(T, try r.take(fixed.size(T)));
    }

    /// DRAFT: A little-endian integer.
    pub fn little(r: *Reader, T: type, v: *T) Error!void {
        v.* = std.mem.readInt(T, (try r.take(@sizeOf(T)))[0..@sizeOf(T)], .little);
    }

    /// DRAFT: Checks that the next bytes are `bytes`.
    pub fn constant(r: *Reader, b: []const u8) Error!void {
        if (!std.mem.eql(u8, try r.take(b.len), b)) return error.Undecodable;
    }

    fn count(r: *Reader, N: type) Error!usize {
        var n: N = undefined;
        try r.int(N, &n);
        if (n > r.body.len - r.at) return error.Undecodable;
        return n;
    }

    fn keep(r: *Reader, v: *Slice(u8)) Error!void {
        try r.texts.append(r.gpa, v);
    }

    /// DRAFT: A text after a count of type `N`.
    pub fn text(r: *Reader, N: type, v: *Slice(u8)) Error!void {
        v.* = .of(try r.take(try r.count(N)));
        try r.keep(v);
    }

    /// DRAFT: Bytes after a count of type `N`.
    pub fn bytes(r: *Reader, N: type, v: *Bytes) Error!void {
        v.* = .of(try r.copy(try r.count(N)));
    }

    /// DRAFT: Exactly `n` bytes, into `v`, a `Bytes` or a `Slice(u8)`.
    pub fn run(r: *Reader, n: usize, v: anytype) Error!void {
        v.* = .of(try r.copy(n));
    }

    /// DRAFT: The bytes to the end of the body.
    pub fn rest(r: *Reader, v: *Bytes) Error!void {
        v.* = .of(try r.copy(r.body.len - r.at));
    }

    fn copy(r: *Reader, n: usize) Error![]const u8 {
        const b = try r.take(n);
        return if (r.lasting) b else r.arena.dupe(u8, b);
    }

    /// DRAFT: Zero bytes up to a multiple of `alignment` from the start of the body.
    pub fn pad(r: *Reader, alignment: usize) Error!void {
        const over = r.at % alignment;
        if (over != 0 and !std.mem.allEqual(u8, try r.take(alignment - over), 0)) return error.Undecodable;
    }

    /// DRAFT: A zero byte when what was read since `start` has an odd length.
    pub fn padFrom(r: *Reader, start: usize) Error!void {
        if ((r.at - start) & 1 != 0 and (try r.take(1))[0] != 0) return error.Undecodable;
    }

    pub fn list(r: *Reader, N: type, T: type, v: *Slice(T), each: anytype) Error!void {
        const items = try r.arena.alloc(T, try r.count(N));
        for (items) |*item| try each(r, item);
        v.* = .of(items);
    }

    /// DRAFT: `n` items, their count not stored.
    pub fn many(r: *Reader, n: usize, T: type, v: *Slice(T), each: anytype) Error!void {
        if (n > r.body.len - r.at) return error.Undecodable;
        const items = try r.arena.alloc(T, n);
        for (items) |*item| try each(r, item);
        v.* = .of(items);
    }

    /// DRAFT: What `each` reads of `v` after a word that counts its bytes, which must be all it reads.
    pub fn sized(r: *Reader, T: type, v: *T, each: anytype) Error!void {
        var n: u32 = undefined;
        try r.int(u32, &n);
        if (n > r.body.len - r.at) return error.Undecodable;
        const whole = r.body;
        r.body = whole[0 .. r.at + n];
        defer r.body = whole;
        try each(r, v);
        if (!r.done()) return error.Undecodable;
    }

    pub fn object(r: *Reader, v: **const Object) Error!void {
        var oid: u32 = undefined;
        try r.int(u32, &oid);
        try r.fixups.append(r.gpa, .{ .slot = v, .oid = oid });
    }

    pub fn done(r: *const Reader) bool {
        return r.at == r.body.len;
    }
};

pub const Writer = struct {
    gpa: std.mem.Allocator,
    out: std.ArrayList(u8) = .empty,
    page: encoding.CodePage,
    version: ?Version,
    data_space: bool = false,
    named_variants: ?[]const *const Type = null,
    /// DRAFT: the document's top types, which a member that names one by place names
    top: []const *const Type = &.{},

    pub const Error = error{ OutOfMemory, NotInCodePage, TooLarge };
    pub const reads = false;
    pub const refused: Error = error.TooLarge;

    pub fn atLeast(w: *const Writer, major: u8, minor: u8, patch: u8) bool {
        return reached(w.version, major, minor, patch);
    }

    pub fn int(w: *Writer, T: type, v: *const T) Error!void {
        var b: [fixed.size(T)]u8 = undefined;
        fixed.put(T, v.*, &b);
        try w.out.appendSlice(w.gpa, &b);
    }

    pub fn little(w: *Writer, T: type, v: *const T) Error!void {
        var b: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &b, v.*, .little);
        try w.out.appendSlice(w.gpa, &b);
    }

    pub fn constant(w: *Writer, b: []const u8) Error!void {
        try w.out.appendSlice(w.gpa, b);
    }

    fn count(w: *Writer, N: type, n: usize) Error!void {
        const c = std.math.cast(N, n) orelse return error.TooLarge;
        try w.int(N, &c);
    }

    pub fn text(w: *Writer, N: type, v: *const Slice(u8)) Error!void {
        const stored = try encoding.fromUtf8(w.gpa, w.page, v.items()) orelse return error.NotInCodePage;
        try w.count(N, stored.len);
        try w.out.appendSlice(w.gpa, stored);
    }

    pub fn bytes(w: *Writer, N: type, v: *const Bytes) Error!void {
        try w.count(N, v.len);
        try w.out.appendSlice(w.gpa, v.items());
    }

    pub fn run(w: *Writer, n: usize, v: anytype) Error!void {
        assert(v.len == n);
        try w.out.appendSlice(w.gpa, v.items());
    }

    pub fn rest(w: *Writer, v: *const Bytes) Error!void {
        try w.out.appendSlice(w.gpa, v.items());
    }

    pub fn pad(w: *Writer, alignment: usize) Error!void {
        const over = w.out.items.len % alignment;
        if (over != 0) try w.out.appendNTimes(w.gpa, 0, alignment - over);
    }

    pub fn padFrom(w: *Writer, start: usize) Error!void {
        if ((w.out.items.len - start) & 1 != 0) try w.out.append(w.gpa, 0);
    }

    pub fn list(w: *Writer, N: type, T: type, v: *const Slice(T), each: anytype) Error!void {
        try w.count(N, v.len);
        for (@constCast(v.items())) |*item| try each(w, item);
    }

    pub fn many(w: *Writer, n: usize, T: type, v: *const Slice(T), each: anytype) Error!void {
        assert(v.len == n);
        for (@constCast(v.items())) |*item| try each(w, item);
    }

    pub fn sized(w: *Writer, T: type, v: *const T, each: anytype) Error!void {
        const at_len = w.out.items.len;
        try w.out.appendNTimes(w.gpa, 0, 4);
        try each(w, @constCast(v));
        const n = std.math.cast(u32, w.out.items.len - at_len - 4) orelse return error.TooLarge;
        std.mem.writeInt(u32, w.out.items[at_len..][0..4], n, .big);
    }

    pub fn object(w: *Writer, v: *const *const Object) Error!void {
        try w.int(u32, &v.*.oid);
    }
};

/// DRAFT: Whether `version` is `major.minor.patch` or later; a document that records no version is
/// read as the newest.
fn reached(version: ?Version, major: u8, minor: u8, patch: u8) bool {
    const v = version orelse return true;
    if (v.major != major) return v.major > major;
    if (v.minor != minor) return v.minor > minor;
    return v.patch >= patch;
}

/// DRAFT: Where the reader or writer `c` stands, counted from the start of the body.
pub fn at(c: anytype) usize {
    return if (@TypeOf(c.*).reads) c.at else c.out.items.len;
}

/// DRAFT: A text after a count byte, padded with a zero byte to an even length.
pub fn evenText(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    const start = at(c);
    try c.text(u8, v);
    try c.padFrom(start);
}

const long_bit = 0x8000;
const long_word_bit = 0x80000000;

/// DRAFT: A packed word: a big-endian half-word when it is below 0x8000, else a big-endian word with its high bit set.
pub fn packedWord(c: anytype, v: *u32) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    if (C.reads) {
        if (c.body.len - c.at < 2) return C.refused;
        if (std.mem.readInt(u16, c.body[c.at..][0..2], .big) & long_bit == 0) {
            var half: u16 = undefined;
            try c.int(u16, &half);
            v.* = half;
            return;
        }
        try c.int(u32, v);
        v.* &= ~@as(u32, long_word_bit);
        if (v.* < long_bit) return C.refused;
        return;
    }
    if (v.* < long_bit) return c.int(u16, &@as(u16, @intCast(v.*)));
    try c.int(u32, &(v.* | long_word_bit));
}

/// DRAFT: An entry of the document's top types as a packed word that gives its place counted from 1, 0 for none.
pub fn topType(c: anytype, v: *?*const *const Type) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    var place: u32 = 0;
    if (!C.reads) {
        if (v.*) |entry| {
            const k = (@intFromPtr(entry) - @intFromPtr(c.top.ptr)) / @sizeOf(*const Type);
            assert(k < c.top.len);
            place = @intCast(k + 1);
        }
    }
    try packedWord(c, &place);
    if (!C.reads) return;
    v.* = null;
    if (place == 0) return;
    const fixups = c.type_fixups orelse return C.refused;
    try fixups.append(c.gpa, .{ .slot = v, .index = place });
}

pub fn pascal(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.text(u8, v);
}

/// DRAFT: Reads `body` with `grammar` into a value of `T`, allocated with `arena`, appending to `texts` and
/// `fixups` with `gpa`; null when the body does not take the layout to its end.
pub fn decode(T: type, grammar: anytype, gpa: std.mem.Allocator, arena: std.mem.Allocator, body: []const u8, version: ?Version, texts: *std.ArrayList(*Slice(u8)), fixups: *std.ArrayList(Fixup)) error{OutOfMemory}!?*T {
    return decodeIn(T, grammar, .{ .gpa = gpa, .arena = arena, .body = body, .version = version, .texts = texts, .fixups = fixups });
}

/// DRAFT: As `decode`, with the reader `start`.
pub fn decodeIn(T: type, grammar: anytype, start: Reader) error{OutOfMemory}!?*T {
    var r = start;
    const texts = r.texts;
    const fixups = r.fixups;
    const type_fixups = r.type_fixups;
    const marks = .{ texts.items.len, fixups.items.len, if (type_fixups) |t| t.items.len else 0 };
    const arena = r.arena;
    const v = try arena.create(T);
    if (grammar(&r, v)) |_| {
        if (r.done()) return v;
    } else |e| if (e == error.OutOfMemory) return error.OutOfMemory;
    texts.shrinkRetainingCapacity(marks[0]);
    fixups.shrinkRetainingCapacity(marks[1]);
    if (type_fixups) |t| t.shrinkRetainingCapacity(marks[2]);
    return null;
}

/// DRAFT: The body `grammar` writes for `v`, its texts in `page`, allocated with `gpa`. A grammar handed a
/// writer changes nothing it is handed.
pub fn encode(grammar: anytype, gpa: std.mem.Allocator, page: encoding.CodePage, version: ?Version, v: anytype) Writer.Error![]u8 {
    return encodeIn(grammar, .{ .gpa = gpa, .page = page, .version = version }, v);
}

/// DRAFT: As `encode`, with the writer `start`.
pub fn encodeIn(grammar: anytype, start: Writer, v: anytype) Writer.Error![]u8 {
    var w = start;
    const gpa = w.gpa;
    errdefer w.out.deinit(gpa);
    try grammar(&w, @constCast(v));
    return w.out.toOwnedSlice(gpa);
}

const Example = struct { tag: u16, name: Slice(u8), words: Slice(u32) };

fn example(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.int(u16, &v.tag);
    try evenText(c, &v.name);
    try c.list(u16, u32, &v.words, struct {
        fn word(cc: anytype, x: anytype) @TypeOf(cc.*).Error!void {
            try cc.int(u32, x);
        }
    }.word);
}

test decode {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var fixups: std.ArrayList(Fixup) = .empty;
    const body = "\x00\x07\x02ab\x00\x00\x01\x00\x00\x00\x09";

    const v = (try decode(Example, example, a, a, body, null, &texts, &fixups)).?;

    try std.testing.expectEqualStrings("ab", v.name.items());
    try std.testing.expectEqual(9, v.words.items()[0]);
    try std.testing.expectEqualSlices(u8, body, try encode(example, a, .windows_1252, null, v));
    try std.testing.expectEqual(null, try decode(Example, example, a, a, body[0 .. body.len - 1], null, &texts, &fixups));
}
