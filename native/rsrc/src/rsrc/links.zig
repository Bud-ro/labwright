//! DRAFT: The link lists (LIvi, LIfp, LIbd, LIds): a half-word 1, the four characters of what the list
//! belongs to, before LabVIEW 14 the document's qualified name, its parts joined by colons, as an even
//! text and a half-word 0, then a word that counts the links, the links and a half-word 3. A link is a
//! half-word 2, its kind, and the layout of its kind, which the version that saved the file shapes.

const std = @import("std");

const codec = @import("codec.zig");
const model = @import("../model/links.zig");
const Link = model.Link;
const Path = model.Path;
const Slice = @import("../model/slice.zig").Slice;

/// DRAFT: A link list as the resource stores it, before its head is checked against the document.
pub const List = struct {
    root: [4]u8 = undefined,
    /// DRAFT: before LabVIEW 14
    qualified: Slice(u8) = .empty,
    links: Slice(Link) = .empty,
};

const list_mark = "\x00\x01";
const entry_mark = "\x00\x02";
const no_words = "\x00\x00";
const end_mark = "\x00\x03";
const path_forms = [_]*const [4]u8{"PTH0"};
const empty_path_tail = "\x00\x00\x00\x00";
const guid_len = 36;
const no_references = 0xff;
const long_bit = 0x8000;
const long_word_bit = 0x80000000;
const word = 4;

pub fn list(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.constant(list_mark);
    try c.int([4]u8, &v.root);
    if (!c.atLeast(14, 0, 0)) {
        try codec.evenText(c, &v.qualified);
        try c.constant(no_words);
    }
    try c.list(u32, Link, &v.links, link);
    try c.constant(end_mark);
}

/// DRAFT: FPEx and BDEx: the count of the links of the list, then the extra word of each.
pub fn extra(c: anytype, v: *Slice(Link)) @TypeOf(c.*).Error!void {
    var n: u32 = @intCast(v.len);
    try c.int(u32, &n);
    if (n != v.len) return @TypeOf(c.*).refused;
    for (@constCast(v.items())) |*l| try c.int(u32, &l.unknown_extra);
}

fn link(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    try c.constant(entry_mark);
    if (@TypeOf(c.*).reads) {
        var k: u32 = undefined;
        try c.int(u32, &k);
        l.* = .{ .kind = std.enums.fromInt(Link.Kind, k) orelse return @TypeOf(c.*).refused };
    } else try c.int(Link.Kind, &l.kind);
    var fixed: Cursor = .{};
    switch (l.kind) {
        .vilb, .ivov => try basic(c, l),
        .iuvi => {
            if (c.atLeast(8, 2, 0)) try heapToVi(c, l) else try offsetSave(c, l);
            if (c.atLeast(8, 0, 0)) try codec.evenText(c, &l.entry);
        },
        .vivi => {
            try typed(c, l);
            if (c.atLeast(10, 0, 0)) {
                var has: u8 = @intFromBool(l.guid.len != 0);
                try c.int(u8, &has);
                if (has > 1) return @TypeOf(c.*).refused;
                if (has == 1) try c.run(guid_len, &l.guid);
            }
        },
        .vicc, .vipv, .vipr, .viav => try typed(c, l),
        .bsvr => {
            try typed(c, l);
            try fixed.skip(c, l, 4);
        },
        .tdcc, .pupv, .svvi => try heapToVi(c, l),
        .xnvi => {
            try heapToVi(c, l);
            try fixed.strings(c, l, 1);
        },
        .viiv => {
            try typed(c, l);
            try named(c, &l.unknown_target);
            try boolean(c, l);
        },
        .iuiv => {
            try heapToVi(c, l);
            try fixed.skip(c, l, 2);
        },
        .v2cc => {
            try basic(c, l);
            try fixed.strings(c, l, 2);
            try boolean(c, l);
        },
        .h2cc => {
            try offsetSave(c, l);
            try fixed.strings(c, l, 2);
            try boolean(c, l);
        },
        .dssv, .dsvr, .dssc, .nscr => try offsetSave(c, l),
        .dsds => {
            try offsetSave(c, l);
            if (c.atLeast(8, 6, 0)) try words(c, &l.unknown_words);
        },
        .dsef, .nexf => if (!c.atLeast(8, 0, 3)) try offsetSave(c, l) else {
            try basic(c, l);
            try users(c, l);
            try codec.evenText(c, &l.entry);
            try fixed.skip(c, l, 2);
            if (c.atLeast(11, 0, 3)) try boolean(c, l);
        },
        .xnxi, .xcxi, .hxci => {
            try offsetSave(c, l);
            if (c.atLeast(8, 6, 0)) try fixed.skip(c, l, 12);
        },
        .vixn, .vixc => {
            if (!c.atLeast(8, 0, 0)) try offsetSave(c, l) else try basic(c, l);
            try fixed.skip(c, l, 12);
        },
        .vigv => {
            try typed(c, l);
            try fixed.skip(c, l, 36);
        },
        .gugv => {
            try heapToVi(c, l);
            try fixed.skip(c, l, 38);
        },
        .eivr, .hper => {
            try basic(c, l);
            try fixed.strings(c, l, 1);
            try fixed.skip(c, l, 4);
            try fixed.strings(c, l, 1);
            if (l.kind == .hper) try users(c, l);
            try fixed.strings(c, l, 1);
            try boolean(c, l);
        },
        .fppi, .ddpi, .vrpi, .tcpi, .dyom, .pnom, .drpi, .dopi => {
            try memberBasic(c, l);
            if (c.atLeast(8, 0, 3)) try api(c, &l.api);
            try c.pad(word);
            try users(c, l);
        },
        .vipi, .rvpi => {
            try memberBasic(c, l);
            try api(c, &l.api);
        },
        .rcfl => {
            try basic(c, l);
            try fixed.strings(c, l, 1);
            try c.pad(word);
            try fixed.skip(c, l, 4);
            try users(c, l);
            try fixed.resourceFile(c, l);
        },
        .axvt, .axdt => {
            try offsetSave(c, l);
            try fixed.skip(c, l, 40);
        },
        .dnda, .dncl => {
            try offsetSave(c, l);
            if (c.atLeast(8, 5, 0)) return assemblyPath(c, l);
            try fixed.skip(c, l, 4);
            try c.many(4, Slice(u8), &l.texts, codec.pascal);
            try fixed.skip(c, l, 4);
        },
        .dnva, .dnvc => {
            try basic(c, l);
            try assemblyPath(c, l);
        },
        .vivr, .hpvr => {
            try basic(c, l);
            try fixed.strings(c, l, 3);
            if (l.kind == .hpvr) try users(c, l);
            try fixed.strings(c, l, 1);
            try fixed.skip(c, l, 4);
            try fixed.strings(c, l, 1);
            try fixed.skip(c, l, 16);
            try fixed.strings(c, l, 1);
            try fixed.skip(c, l, 4);
        },
    }
}

/// DRAFT: How many texts after a word that counts their bytes a link of `kind` stores.
fn textCount(kind: Link.Kind) usize {
    const counts = [_]struct { Link.Kind, usize }{ .{ .xnvi, 1 }, .{ .rcfl, 1 }, .{ .v2cc, 2 }, .{ .h2cc, 2 }, .{ .eivr, 3 }, .{ .hper, 3 }, .{ .vivr, 6 }, .{ .hpvr, 6 } };
    for (counts) |k| {
        if (k[0] == kind) return k[1];
    }
    return 0;
}

/// DRAFT: Where the next of the bytes of `Link.unknown` and the next of `Link.texts` start.
const Cursor = struct {
    at: usize = 0,
    texts: usize = 0,

    /// DRAFT: `n` more of the texts of `l`, each after a word that counts its bytes.
    fn strings(f: *Cursor, c: anytype, l: *Link, n: usize) @TypeOf(c.*).Error!void {
        if (@TypeOf(c.*).reads and l.texts.len == 0) l.texts = .of(try c.arena.alloc(Slice(u8), textCount(l.kind)));
        for (@constCast(l.texts.items()[f.texts..][0..n])) |*t| try c.text(u32, t);
        f.texts += n;
    }

    fn skip(f: *Cursor, c: anytype, l: *Link, n: usize) @TypeOf(c.*).Error!void {
        if (@TypeOf(c.*).reads) {
            try append(c, l, try c.take(n));
        } else try c.rest(&.of(l.unknown.items()[f.at..][0..n]));
        f.at += n;
    }

    /// DRAFT: The type descriptors a link to a resource file records, stepped over undecoded: a word that
    /// counts groups, and of each a word that counts descriptors, each a half-word that counts its bytes,
    /// then a packed word, a second when the first is not 0, and four bytes.
    fn resourceFile(f: *Cursor, c: anytype, l: *Link) @TypeOf(c.*).Error!void {
        if (!@TypeOf(c.*).reads) return c.rest(&.of(l.unknown.items()[f.at..]));
        const start = c.at;
        var groups: u32 = undefined;
        try c.int(u32, &groups);
        for (0..groups) |_| {
            var n: u32 = undefined;
            try c.int(u32, &n);
            for (0..n) |_| {
                var len: u16 = undefined;
                try c.int(u16, &len);
                if (len < 4) return @TypeOf(c.*).refused;
                _ = try c.take(len - 2);
            }
            var top: u32 = undefined;
            try packedWord(c, &top);
            if (top != 0) try packedWord(c, &top);
            _ = try c.take(4);
        }
        try append(c, l, c.body[start..c.at]);
    }

    fn append(c: anytype, l: *Link, b: []const u8) @TypeOf(c.*).Error!void {
        if (l.unknown.len == 0) {
            l.unknown = .of(try c.arena.dupe(u8, b));
            return;
        }
        l.unknown = .of(try std.mem.concat(c.arena, u8, &.{ l.unknown.items(), b }));
    }
};

fn qualified(c: anytype, v: *Slice(Slice(u8))) @TypeOf(c.*).Error!void {
    try c.list(u32, Slice(u8), v, codec.pascal);
}

/// DRAFT: A path as LabVIEW stores it: four characters, a word that counts what follows, then a
/// half-word kind, a half-word that counts the components and the components as Pascal strings; a path
/// of no bytes, followed by four zero bytes, records none.
pub fn path(c: anytype, p: *Path) @TypeOf(c.*).Error!void {
    try c.constant(path_forms[0]);
    if (@TypeOf(c.*).reads) {
        var len: u32 = undefined;
        try c.int(u32, &len);
        if (len == 0) {
            p.* = .{};
            return c.constant(empty_path_tail);
        }
        const end = c.at + len;
        var kind: u16 = undefined;
        try c.int(u16, &kind);
        p.kind = @fromBackingInt(@intCast(kind));
        try c.list(u16, Slice(u8), &p.components, codec.pascal);
        if (c.at != end or p.kind == .none) return @TypeOf(c.*).refused;
        p.base = .file_system;
        if (p.kind != .absolute or p.components.len == 0) return;
        for (std.enums.values(Path.Base)[1..]) |b| {
            if (!std.mem.eql(u8, p.components.items()[0].items(), b.marker())) continue;
            p.base = b;
            p.components = .of(p.components.items()[1..]);
            break;
        }
    } else {
        const len_at = c.out.items.len;
        try c.constant(&@as([4]u8, @splat(0)));
        if (p.kind == .none) return c.constant(empty_path_tail);
        const kind = std.math.cast(u16, @backingInt(p.kind)) orelse return @TypeOf(c.*).refused;
        try c.int(u16, &kind);
        if (p.base == .file_system) {
            try c.list(u16, Slice(u8), &p.components, codec.pascal);
        } else {
            if (p.kind != .absolute) return @TypeOf(c.*).refused;
            const n = std.math.cast(u16, p.components.len + 1) orelse return @TypeOf(c.*).refused;
            try c.int(u16, &n);
            var marker: Slice(u8) = .of(p.base.marker());
            try codec.pascal(c, &marker);
            for (p.components.items()) |*x| try codec.pascal(c, x);
        }
        const len = std.math.cast(u32, c.out.items.len - len_at - word) orelse return @TypeOf(c.*).refused;
        std.mem.writeInt(u32, c.out.items[len_at..][0..word], len, .big);
    }
}

fn basicPath(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    try c.pad(2);
    try path(c, &l.path);
    if (c.atLeast(8, 6, 0)) {
        try c.int(u32, &l.unknown_path_tail);
    } else if (c.atLeast(8, 5, 0)) {
        var b: u8 = std.math.cast(u8, l.unknown_path_tail) orelse return @TypeOf(c.*).refused;
        try c.int(u8, &b);
        if (@TypeOf(c.*).reads) l.unknown_path_tail = b;
    }
}

fn basic(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    try c.pad(word);
    try qualified(c, &l.name);
    try basicPath(c, l);
}

/// DRAFT: The owners of a member of a class, counted with the member, then the member: a byte that counts
/// the two bytes after it and the name, a byte not decoded, and the name as a Pascal string.
fn memberBasic(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    try c.pad(word);
    var n: u32 = @intCast(l.name.len + 1);
    try c.int(u32, &n);
    if (n == 0) return @TypeOf(c.*).refused;
    try c.many(n - 1, Slice(u8), &l.name, codec.pascal);
    var outer: u8 = std.math.cast(u8, l.member.len + 2) orelse return @TypeOf(c.*).refused;
    try c.int(u8, &outer);
    try c.int(u8, &l.unknown_member);
    try c.text(u8, &l.member);
    if (outer != l.member.len + 2) return @TypeOf(c.*).refused;
    try basicPath(c, l);
}

fn packedWord(c: anytype, v: *u32) @TypeOf(c.*).Error!void {
    if (@TypeOf(c.*).reads) {
        const half = std.mem.readInt(u16, (try c.take(2))[0..2], .big);
        if (half & long_bit == 0) {
            v.* = half;
            return;
        }
        c.at -= 2;
        var w: u32 = undefined;
        try c.int(u32, &w);
        v.* = w & ~@as(u32, long_word_bit);
        if (v.* < long_bit) return @TypeOf(c.*).refused;
    } else if (v.* < long_bit) {
        const half: u16 = @intCast(v.*);
        try c.int(u16, &half);
    } else {
        if (v.* & long_word_bit != 0) return @TypeOf(c.*).refused;
        const w = v.* | long_word_bit;
        try c.int(u32, &w);
    }
}

fn typed(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    if (!c.atLeast(8, 0, 0)) return @TypeOf(c.*).refused;
    try basic(c, l);
    try packedWord(c, &l.unknown_type);
    if (c.atLeast(14, 0, 0)) try c.int(u8, &l.unknown_reference_flags);
    if (l.unknown_reference_flags == no_references) {
        try c.int([12]u8, &l.unknown_reference);
        try c.int([12]u8, &l.unknown_reference_2);
    }
    if (c.atLeast(12, 0, 0)) try c.int(u32, &l.unknown_typed_tail);
}

fn offsetSave(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    try typed(c, l);
    if (c.atLeast(8, 2, 0)) try users(c, l);
}

fn heapToVi(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    try offsetSave(c, l);
    if (!c.atLeast(8, 6, 0)) try words(c, &l.unknown_words);
    if (c.atLeast(8, 2, 0)) try path(c, &l.library_path);
}

fn assemblyPath(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    if (!c.atLeast(10, 0, 0)) return;
    try c.pad(2);
    try path(c, &l.library_path);
}

fn users(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    if (c.data_space) return words(c, &l.data_offsets);
    try c.list(u32, *const @import("../model/tree.zig").Object, &l.users, object);
}

fn object(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.object(v);
}

fn wordOf(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.int(u32, v);
}

fn words(c: anytype, v: *Slice(u32)) @TypeOf(c.*).Error!void {
    try c.list(u32, u32, v, wordOf);
}

fn boolean(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    if (c.atLeast(4, 5, 0)) {
        var b: u8 = std.math.cast(u8, l.unknown_boolean) orelse return @TypeOf(c.*).refused;
        try c.int(u8, &b);
        if (@TypeOf(c.*).reads) l.unknown_boolean = b;
    } else try c.int(u16, &l.unknown_boolean);
}

fn api(c: anytype, a: *Link.Api) @TypeOf(c.*).Error!void {
    try c.pad(word);
    var head_len: usize = if (c.atLeast(8, 0, 0)) 8 else 4;
    if (!c.atLeast(8, 0, 4)) head_len += 4;
    head_len += 1;
    if (c.atLeast(8, 1, 0)) head_len += 1;
    if (c.atLeast(9, 0, 0)) head_len += 1;
    try c.run(head_len, &a.unknown_head);
    try c.bytes(u32, &a.unknown_data);
    if (!c.atLeast(16, 0, 0)) return;
    try c.list(u32, Link.Api.Class, &a.classes, class);
    try c.int(u8, &a.unknown_end);
    if (c.atLeast(20, 0, 0)) try c.list(u32, Link.Api.Ancestor, &a.ancestry, ancestor);
}

fn class(c: anytype, v: *Link.Api.Class) @TypeOf(c.*).Error!void {
    try qualified(c, &v.name);
    try path(c, &v.path);
    try c.int(u8, &v.unknown);
}

fn ancestor(c: anytype, v: *Link.Api.Ancestor) @TypeOf(c.*).Error!void {
    try qualified(c, &v.name);
    try path(c, &v.path);
    try c.list(u32, model.Named, &v.members, named);
}

fn named(c: anytype, v: *model.Named) @TypeOf(c.*).Error!void {
    try qualified(c, &v.name);
    try path(c, &v.path);
}

test list {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    const body = "\x00\x01LVIN\x00\x00\x00\x01" ++ "\x00\x02VILB" ++ "\x00\x00\x00\x01\x07a.lvlib" ++ "PTH0\x00\x00\x00\x00\x00\x00\x00\x00" ++ "\x00\x00\x00\x02" ++ "\x00\x03";

    const read = (try codec.decode(List, list, a, a, body, null, &texts, &fixups)).?;

    const l = read.links.items()[0];
    try std.testing.expectEqual(Link.Kind.vilb, l.kind);
    try std.testing.expectEqualStrings("a.lvlib", l.name.items()[0].items());
    try std.testing.expectEqual(Path.Kind.none, l.path.kind);
    try std.testing.expectEqual(2, l.unknown_path_tail);
    try std.testing.expectEqualSlices(u8, body, try codec.encode(list, a, .windows_1252, null, read));
}
