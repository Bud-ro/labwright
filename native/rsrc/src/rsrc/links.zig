//! DRAFT: The link lists (LIvi, LIfp, LIbd, LIds): a half-word 1, the four characters of what the list
//! belongs to, before LabVIEW 14 the document's qualified name, its parts joined by colons, as an even
//! text and a half-word 0, then a word that counts the links, the links and a half-word 3. A link is a
//! half-word 2, its kind, and the layout of its kind, which the version that saved the file shapes. The
//! layouts nest: a typed link adds to the name and path of every link the type of its target and the
//! version of its library, a use adds the objects or places that use the target, and a use of a VI the
//! file of its library.

const std = @import("std");

const codec = @import("codec.zig");
const model = @import("../model/links.zig");
const Link = model.Link;
const Object = @import("../model/tree.zig").Object;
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
const path_form = "PTH0";
const utf8_path_form = "PTH2";
const absolute_tag = "abs ";
const empty_path_tail = "\x00\x00\x00\x00";
const no_users = "\x00\x00\x00\x00";
const empty_even_text = "\x00\x00";
const guid_len = 36;
const long_form = 0xff;
const word = 4;

/// DRAFT: The compact form of the version of a typed link from LabVIEW 14: `unknown_bit` in bit 0, the major version
/// in bits 1 to 5 and `unknown_word` in bits 6 and 7.
const Compact = packed struct(u8) { bit: bool, major: u5, word: u2 };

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

fn link(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    try c.constant(entry_mark);
    if (@TypeOf(c.*).reads) {
        var k: u32 = undefined;
        try c.int(u32, &k);
        l.* = .{ .kind = std.enums.fromInt(Link.Kind, k) orelse return @TypeOf(c.*).refused, .as = std.mem.zeroes(@FieldType(Link, "as")) };
    } else try c.int(Link.Kind, &l.kind);
    switch (l.kind.holds()) {
        .none => try basic(c, l),
        .typed => try typed(c, l, try member(c, l, .typed)),
        .use => try use(c, l, try member(c, l, .use)),
        .vi_use => try viUse(c, l, try member(c, l, .vi_use)),
        .standard_vi => try standardVi(c, l, try member(c, l, .standard_vi)),
        .static_vi => try staticVi(c, l, try member(c, l, .static_vi)),
        .generic_vi => try genericVi(c, l, try member(c, l, .generic_vi)),
        .instantiation => try instantiation(c, l, try member(c, l, .instantiation)),
        .xnode_vi => try xnodeVi(c, l, try member(c, l, .xnode_vi)),
        .instantiation_call => try instantiationCall(c, l, try member(c, l, .instantiation_call)),
        .generic_call => try genericCall(c, l, try member(c, l, .generic_call)),
        .data_space_use => try dataSpaceUse(c, l, try member(c, l, .data_space_use)),
        .data_space_call => try dataSpaceCall(c, l, try member(c, l, .data_space_call)),
        .interface => try interface(c, l, try member(c, l, .interface)),
        .interface_use => try interfaceUse(c, l, try member(c, l, .interface_use)),
        .type_library => try typeLibrary(c, l, try member(c, l, .type_library)),
        .assembly => try assembly(c, l, try member(c, l, .assembly)),
        .assembly_use => try assemblyUse(c, l, try member(c, l, .assembly_use)),
        .class => try class(c, l, try member(c, l, .class)),
        .class_use => try classUse(c, l, try member(c, l, .class_use)),
        .library_call => try libraryCall(c, l, try member(c, l, .library_call)),
        .data_space_library_call => try dataSpaceLibraryCall(c, l, try member(c, l, .data_space_library_call)),
        .conditional_symbol => try conditionalSymbol(c, l, try member(c, l, .conditional_symbol)),
        .conditional_symbol_use => try conditionalSymbolUse(c, l, try member(c, l, .conditional_symbol_use)),
        .io_variable => try ioVariable(c, l, try member(c, l, .io_variable)),
        .shared_variable => try sharedVariable(c, l, try member(c, l, .shared_variable)),
        .resource_file => try resourceFile(c, l, try member(c, l, .resource_file)),
    }
}

/// DRAFT: The member `holds` of `l.as`, which a reader first allocates with its defaults.
fn member(c: anytype, l: *Link, comptime holds: Link.Holds) @TypeOf(c.*).Error!@FieldType(@FieldType(Link, "as"), @tagName(holds)) {
    const name = @tagName(holds);
    if (@TypeOf(c.*).reads) {
        const p = try c.arena.create(@typeInfo(@FieldType(@FieldType(Link, "as"), name)).pointer.child);
        p.* = .{};
        l.as = @unionInit(@FieldType(Link, "as"), name, p);
    }
    return @field(l.as, name);
}

fn typed(c: anytype, l: *Link, v: *model.Typed) @TypeOf(c.*).Error!void {
    if (!c.atLeast(8, 0, 0)) return @TypeOf(c.*).refused;
    try basic(c, l);
    try codec.topType(c, &v.type);
    var compact: u8 = long_form;
    if (c.atLeast(14, 0, 0)) {
        if (!@TypeOf(c.*).reads) compact = compactOf(v) orelse long_form;
        try c.int(u8, &compact);
    }
    if (compact != long_form) {
        const f: Compact = @bitCast(compact);
        if (@TypeOf(c.*).reads) {
            v.library_version = .{ .major = f.major };
            v.unknown_word = f.word;
            v.unknown_bit = f.bit;
        }
    } else {
        if (v.unknown_bit) return @TypeOf(c.*).refused;
        try c.int(u32, &v.unknown_word);
        try version(c, &v.library_version);
        try c.int([8]u8, &v.unknown_codes);
        try c.int(u32, &v.unknown_version);
    }
    if (c.atLeast(12, 0, 0)) try c.int(u32, &v.unknown_typed_flags);
}

fn use(c: anytype, l: *Link, v: *model.Use) @TypeOf(c.*).Error!void {
    try typed(c, l, &v.typed);
    if (c.atLeast(8, 2, 0)) try objects(c, &v.users);
}

/// DRAFT: Before LabVIEW 8.6 the users follow an empty list; a call of a subVI adds an empty even text.
fn viUse(c: anytype, l: *Link, v: *model.ViUse) @TypeOf(c.*).Error!void {
    if (!c.atLeast(8, 2, 0)) return @TypeOf(c.*).refused;
    try typed(c, l, &v.use.typed);
    if (!c.atLeast(8, 6, 0)) try c.constant(no_users);
    try objects(c, &v.use.users);
    try path(c, &v.library_path);
    if (l.kind == .iuvi) try c.constant(empty_even_text);
}

fn standardVi(c: anytype, l: *Link, v: *model.StandardVi) @TypeOf(c.*).Error!void {
    try typed(c, l, &v.typed);
    if (!c.atLeast(10, 0, 0)) return;
    var has: bool = v.guid.len != 0;
    try boolean(c, &has);
    if (has) try c.run(guid_len, &v.guid);
}

fn staticVi(c: anytype, l: *Link, v: *model.StaticVi) @TypeOf(c.*).Error!void {
    try typed(c, l, &v.typed);
    try c.int(u32, &v.unknown);
}

fn genericVi(c: anytype, l: *Link, v: *model.GenericVi) @TypeOf(c.*).Error!void {
    try typed(c, l, &v.typed);
    try c.run(guid_len, &v.guid);
}

fn instantiation(c: anytype, l: *Link, v: *model.Instantiation) @TypeOf(c.*).Error!void {
    try typed(c, l, &v.typed);
    try target(c, &v.unknown_target);
    try boolean(c, &v.unknown_boolean);
}

fn xnodeVi(c: anytype, l: *Link, v: *model.XNodeVi) @TypeOf(c.*).Error!void {
    try viUse(c, l, &v.vi_use);
    try c.text(u32, &v.unknown_text);
}

fn instantiationCall(c: anytype, l: *Link, v: *model.InstantiationCall) @TypeOf(c.*).Error!void {
    try viUse(c, l, &v.vi_use);
    try c.int(u16, &v.unknown);
}

fn genericCall(c: anytype, l: *Link, v: *model.GenericCall) @TypeOf(c.*).Error!void {
    try viUse(c, l, &v.vi_use);
    try c.int(u16, &v.unknown);
    try c.run(guid_len, &v.guid);
}

fn dataSpaceUse(c: anytype, l: *Link, v: *model.DataSpaceUse) @TypeOf(c.*).Error!void {
    try typed(c, l, &v.typed);
    if (c.atLeast(8, 2, 0)) try offsets(c, &v.offsets);
}

fn dataSpaceCall(c: anytype, l: *Link, v: *model.DataSpaceCall) @TypeOf(c.*).Error!void {
    try dataSpaceUse(c, l, &v.data_space_use);
    if (c.atLeast(8, 6, 0)) try offsets(c, &v.unknown_offsets);
}

fn interface(c: anytype, l: *Link, v: *model.Interface) @TypeOf(c.*).Error!void {
    try basic(c, l);
    try interfaceOf(c, v);
}

fn interfaceUse(c: anytype, l: *Link, v: *model.InterfaceUse) @TypeOf(c.*).Error!void {
    try use(c, l, &v.use);
    if (c.atLeast(8, 6, 0)) try interfaceOf(c, &v.interface);
}

fn typeLibrary(c: anytype, l: *Link, v: *model.TypeLibrary) @TypeOf(c.*).Error!void {
    try use(c, l, &v.use);
    try c.int([16]u8, &v.guid);
    try c.int(u32, &v.major);
    try c.int(u32, &v.minor);
    try c.int([16]u8, &v.unknown);
}

fn assembly(c: anytype, l: *Link, v: *model.Assembly) @TypeOf(c.*).Error!void {
    try basic(c, l);
    try assemblyOf(c, v);
}

fn assemblyUse(c: anytype, l: *Link, v: *model.AssemblyUse) @TypeOf(c.*).Error!void {
    if (!c.atLeast(8, 5, 0)) return @TypeOf(c.*).refused;
    try use(c, l, &v.use);
    try assemblyOf(c, &v.assembly);
}

fn class(c: anytype, l: *Link, v: *model.Class) @TypeOf(c.*).Error!void {
    try memberBasic(c, l, v);
    try api(c, v);
}

fn classUse(c: anytype, l: *Link, v: *model.ClassUse) @TypeOf(c.*).Error!void {
    try memberBasic(c, l, &v.class);
    if (c.atLeast(8, 0, 3)) try api(c, &v.class);
    try c.pad(word);
    try objects(c, &v.users);
}

fn libraryCall(c: anytype, l: *Link, v: *model.LibraryCall) @TypeOf(c.*).Error!void {
    if (!c.atLeast(8, 0, 3)) return @TypeOf(c.*).refused;
    try basic(c, l);
    try objects(c, &v.users);
    try function(c, &v.function);
}

fn dataSpaceLibraryCall(c: anytype, l: *Link, v: *model.DataSpaceLibraryCall) @TypeOf(c.*).Error!void {
    if (!c.atLeast(8, 0, 3)) return @TypeOf(c.*).refused;
    try basic(c, l);
    try offsets(c, &v.offsets);
    try function(c, &v.function);
}

fn conditionalSymbol(c: anytype, l: *Link, v: *model.ConditionalSymbol) @TypeOf(c.*).Error!void {
    try basic(c, l);
    try symbolOf(c, v);
}

fn conditionalSymbolUse(c: anytype, l: *Link, v: *model.ConditionalSymbolUse) @TypeOf(c.*).Error!void {
    try use(c, l, &v.use);
    try symbolOf(c, &v.symbol);
}

fn ioVariable(c: anytype, l: *Link, v: *model.Partial) @TypeOf(c.*).Error!void {
    var p: Cursor = try .init(c, v, 3);
    try basic(c, l);
    try p.strings(c, v, 1);
    try p.skip(c, v, 4);
    try p.strings(c, v, 1);
    if (l.kind == .hper) try objects(c, &v.users);
    try p.strings(c, v, 1);
    try p.skip(c, v, 1);
}

fn sharedVariable(c: anytype, l: *Link, v: *model.Partial) @TypeOf(c.*).Error!void {
    var p: Cursor = try .init(c, v, 6);
    try basic(c, l);
    try p.strings(c, v, 3);
    if (l.kind == .hpvr) try objects(c, &v.users);
    try p.strings(c, v, 1);
    try p.skip(c, v, 4);
    try p.strings(c, v, 1);
    try p.skip(c, v, 16);
    try p.strings(c, v, 1);
    try p.skip(c, v, 4);
}

fn resourceFile(c: anytype, l: *Link, v: *model.Partial) @TypeOf(c.*).Error!void {
    var p: Cursor = try .init(c, v, 1);
    try basic(c, l);
    try p.strings(c, v, 1);
    try c.pad(word);
    try p.skip(c, v, 4);
    try objects(c, &v.users);
    try p.descriptors(c, v);
}

/// DRAFT: The compact form of the version of `v`, or null where the values do not fit it.
fn compactOf(v: *const model.Typed) ?u8 {
    const lv = v.library_version;
    if (v.unknown_word > std.math.maxInt(u2) or lv.major > std.math.maxInt(u5) or lv.minor != 0 or lv.fix != 0 or lv.build != 0) return null;
    if (!std.mem.allEqual(u8, &v.unknown_codes, 0) or v.unknown_version != 0) return null;
    return @bitCast(Compact{ .bit = v.unknown_bit, .major = @intCast(lv.major), .word = @intCast(v.unknown_word) });
}

fn version(c: anytype, v: *model.LibraryVersion) @TypeOf(c.*).Error!void {
    try c.int(u16, &v.major);
    try c.int(u16, &v.minor);
    try c.int(u16, &v.fix);
    try c.int(u16, &v.build);
}

fn interfaceOf(c: anytype, v: *model.Interface) @TypeOf(c.*).Error!void {
    try version(c, &v.library_version);
    try c.int(u32, &v.time);
}

fn assemblyOf(c: anytype, v: *model.Assembly) @TypeOf(c.*).Error!void {
    if (!c.atLeast(10, 0, 0)) return;
    try c.pad(2);
    try path(c, &v.assembly_path);
}

fn function(c: anytype, v: *model.Function) @TypeOf(c.*).Error!void {
    try codec.evenText(c, &v.name);
    try c.int([2]u8, &v.unknown);
    if (c.atLeast(11, 0, 3)) try boolean(c, &v.unknown_boolean);
}

fn symbolOf(c: anytype, v: *model.ConditionalSymbol) @TypeOf(c.*).Error!void {
    try c.text(u32, &v.symbol.name);
    try c.text(u32, &v.symbol.value);
    try boolean(c, &v.unknown_boolean);
}

/// DRAFT: Where the next of the bytes of `Partial.unknown` and the next of `Partial.texts` start.
const Cursor = struct {
    at: usize = 0,
    texts: usize = 0,

    /// DRAFT: A cursor at the start of `v`, which stores `texts` texts.
    fn init(c: anytype, v: *model.Partial, texts: usize) @TypeOf(c.*).Error!Cursor {
        if (@TypeOf(c.*).reads) v.texts = .of(try c.arena.alloc(Slice(u8), texts));
        if (v.texts.len != texts) return @TypeOf(c.*).refused;
        return .{};
    }

    /// DRAFT: `n` more of the texts of `v`, each after a word that counts its bytes.
    fn strings(f: *Cursor, c: anytype, v: *model.Partial, n: usize) @TypeOf(c.*).Error!void {
        for (@constCast(v.texts.items()[f.texts..][0..n])) |*t| try c.text(u32, t);
        f.texts += n;
    }

    fn skip(f: *Cursor, c: anytype, v: *model.Partial, n: usize) @TypeOf(c.*).Error!void {
        if (@TypeOf(c.*).reads) {
            try append(c, v, try c.take(n));
        } else try c.rest(&.of(v.unknown.items()[f.at..][0..n]));
        f.at += n;
    }

    /// DRAFT: The type descriptors a link to a resource file records, stepped over undecoded: a word that
    /// counts groups, and of each a word that counts descriptors, each a half-word that counts its bytes,
    /// then a packed word, a second when the first is not 0, and four bytes.
    fn descriptors(f: *Cursor, c: anytype, v: *model.Partial) @TypeOf(c.*).Error!void {
        if (!@TypeOf(c.*).reads) return c.rest(&.of(v.unknown.items()[f.at..]));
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
            try codec.packedWord(c, &top);
            if (top != 0) try codec.packedWord(c, &top);
            _ = try c.take(4);
        }
        try append(c, v, c.body[start..c.at]);
    }

    fn append(c: anytype, v: *model.Partial, b: []const u8) @TypeOf(c.*).Error!void {
        if (v.unknown.len == 0) {
            v.unknown = .of(try c.arena.dupe(u8, b));
            return;
        }
        v.unknown = .of(try std.mem.concat(c.arena, u8, &.{ v.unknown.items(), b }));
    }
};

fn qualified(c: anytype, v: *Slice(Slice(u8))) @TypeOf(c.*).Error!void {
    try c.list(u32, Slice(u8), v, codec.pascal);
}

/// DRAFT: A path as LabVIEW stores it: four characters, a word that counts what follows, then a
/// half-word kind, a half-word that counts the components and the components as Pascal strings; a path
/// of no bytes, followed by four zero bytes, records none. A path that holds a character outside ASCII
/// takes the form of `utf8Path`.
pub fn path(c: anytype, p: *Path) @TypeOf(c.*).Error!void {
    if (@TypeOf(c.*).reads) {
        if (c.body.len - c.at >= utf8_path_form.len and std.mem.eql(u8, c.body[c.at..][0..utf8_path_form.len], utf8_path_form)) return utf8Path(c, p);
    } else if (!ascii(p)) return utf8Path(c, p);
    try c.constant(path_form);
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
        based(p);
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

/// DRAFT: Takes the first component of an absolute path `p` as its base where it is the marker of one.
fn based(p: *Path) void {
    p.base = .file_system;
    if (p.kind != .absolute or p.components.len == 0) return;
    for (std.enums.values(Path.Base)[1..]) |b| {
        if (!std.mem.eql(u8, p.components.items()[0].items(), b.marker())) continue;
        p.base = b;
        p.components = .of(p.components.items()[1..]);
        break;
    }
}

/// DRAFT: Whether every character of the components of `p` is ASCII.
fn ascii(p: *const Path) bool {
    for (p.components.items()) |x| {
        for (x.items()) |b| if (!std.ascii.isAscii(b)) return false;
    }
    return true;
}

/// DRAFT: A path one of whose components holds a character outside ASCII, which LabVIEW stores in UTF-8: four characters, a word that counts what follows, four characters that name its
/// kind, then each component after a half-word that counts its bytes.
fn utf8Path(c: anytype, p: *Path) @TypeOf(c.*).Error!void {
    const C = @TypeOf(c.*);
    try c.constant(utf8_path_form);
    // TODO: the characters that name a kind of path but absolute are not known.
    if (C.reads) {
        var len: u32 = undefined;
        try c.int(u32, &len);
        if (len < absolute_tag.len or len > c.body.len - c.at) return C.refused;
        const all = c.body[c.at..][absolute_tag.len..len];
        try c.constant(absolute_tag);
        var count: usize = 0;
        var k: usize = 0;
        while (k < all.len) : (count += 1) {
            if (all.len - k < 2) return C.refused;
            k += 2 + std.mem.readInt(u16, all[k..][0..2], .big);
        }
        if (k != all.len) return C.refused;
        const parts = try c.arena.alloc(Slice(u8), count);
        for (parts) |*x| {
            var n: u16 = undefined;
            try c.int(u16, &n);
            try c.run(n, x);
            if (!std.unicode.utf8ValidateSlice(x.items())) return C.refused;
        }
        p.* = .{ .kind = .absolute, .components = .of(parts) };
        based(p);
        return;
    }
    if (p.kind != .absolute) return C.refused;
    const len_at = c.out.items.len;
    try c.constant(&@as([4]u8, @splat(0)));
    try c.constant(absolute_tag);
    var marker: Slice(u8) = .of(p.base.marker());
    if (p.base != .file_system) try utf8Component(c, &marker);
    for (p.components.items()) |*x| try utf8Component(c, x);
    const len = std.math.cast(u32, c.out.items.len - len_at - word) orelse return C.refused;
    std.mem.writeInt(u32, c.out.items[len_at..][0..word], len, .big);
}

fn utf8Component(c: anytype, x: *const Slice(u8)) @TypeOf(c.*).Error!void {
    const n = std.math.cast(u16, x.len) orelse return @TypeOf(c.*).refused;
    try c.int(u16, &n);
    try c.run(x.len, x);
}

fn basicPath(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    try c.pad(2);
    try path(c, &l.path);
    if (c.atLeast(8, 6, 0)) {
        try c.int(u32, &l.unknown_flags);
    } else if (c.atLeast(8, 5, 0)) {
        var b: u8 = std.math.cast(u8, l.unknown_flags) orelse return @TypeOf(c.*).refused;
        try c.int(u8, &b);
        if (@TypeOf(c.*).reads) l.unknown_flags = b;
    }
}

fn basic(c: anytype, l: *Link) @TypeOf(c.*).Error!void {
    try c.pad(word);
    try qualified(c, &l.name);
    try basicPath(c, l);
}

/// DRAFT: The owners of a member of a class, counted with the member, then the member: a byte that counts
/// the two bytes after it and the name, a byte not decoded, and the name as a Pascal string.
fn memberBasic(c: anytype, l: *Link, v: *model.Class) @TypeOf(c.*).Error!void {
    try c.pad(word);
    var n: u32 = @intCast(l.name.len + 1);
    try c.int(u32, &n);
    if (n == 0) return @TypeOf(c.*).refused;
    try c.many(n - 1, Slice(u8), &l.name, codec.pascal);
    var outer: u8 = std.math.cast(u8, v.member.len + 2) orelse return @TypeOf(c.*).refused;
    try c.int(u8, &outer);
    try c.int(u8, &v.unknown_member);
    try c.text(u8, &v.member);
    if (outer != v.member.len + 2) return @TypeOf(c.*).refused;
    try basicPath(c, l);
}

/// DRAFT: The objects that use a target, by oid, in a list of the front panel or block diagram.
fn objects(c: anytype, v: *Slice(*const Object)) @TypeOf(c.*).Error!void {
    if (c.data_space) return @TypeOf(c.*).refused;
    try c.list(u32, *const Object, v, object);
}

/// DRAFT: The places of the data space that use a target, in a list of the data space.
fn offsets(c: anytype, v: *Slice(u32)) @TypeOf(c.*).Error!void {
    if (!c.data_space) return @TypeOf(c.*).refused;
    try c.list(u32, u32, v, wordOf);
}

fn object(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.object(v);
}

fn wordOf(c: anytype, v: anytype) @TypeOf(c.*).Error!void {
    try c.int(u32, v);
}

fn boolean(c: anytype, v: *bool) @TypeOf(c.*).Error!void {
    var b: u8 = @intFromBool(v.*);
    try c.int(u8, &b);
    if (b > 1) return @TypeOf(c.*).refused;
    v.* = b == 1;
}

/// DRAFT: What a link to a LabVIEW class or a member of one records of the class's interface: the version of
/// the class, two booleans and a byte, bytes after a word that counts them, and from LabVIEW 16 the classes and ancestry.
fn api(c: anytype, v: *model.Class) @TypeOf(c.*).Error!void {
    if (!c.atLeast(8, 0, 4)) return @TypeOf(c.*).refused;
    try c.pad(word);
    try version(c, &v.library_version);
    try boolean(c, &v.is_internal);
    if (c.atLeast(8, 1, 0)) try boolean(c, &v.unknown_boolean);
    if (c.atLeast(9, 0, 0)) try c.int(u8, &v.call_parent_nodes);
    try c.bytes(u32, &v.unknown_data);
    if (!c.atLeast(16, 0, 0)) return;
    try c.list(u32, model.Class.Owner, &v.classes, owner);
    try c.int(u8, &v.unknown_end);
    if (c.atLeast(20, 0, 0)) try c.list(u32, model.Class.Ancestor, &v.ancestry, ancestor);
}

fn owner(c: anytype, v: *model.Class.Owner) @TypeOf(c.*).Error!void {
    try qualified(c, &v.name);
    try path(c, &v.path);
    try c.int(u8, &v.unknown);
}

fn ancestor(c: anytype, v: *model.Class.Ancestor) @TypeOf(c.*).Error!void {
    try qualified(c, &v.name);
    try path(c, &v.path);
    try c.list(u32, model.Target, &v.members, target);
}

/// DRAFT: A target that stands alone, as a class names its parent class: its qualified name, a zero byte where the
/// name ends at an odd length, then its path.
pub fn paddedTarget(c: anytype, v: *model.Target) @TypeOf(c.*).Error!void {
    try qualified(c, &v.name);
    try c.pad(2);
    try path(c, &v.path);
}

fn target(c: anytype, v: *model.Target) @TypeOf(c.*).Error!void {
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
    try std.testing.expectEqual(2, l.unknown_flags);
    try std.testing.expectEqualSlices(u8, body, try codec.encode(list, a, .windows_1252, null, read));

    const v14: @import("../model/versions.zig").Version = .{ .major = 14, .minor = 0, .patch = 0, .stage = .release, .build = 0 };
    const head14 = "\x00\x01LVIN\x00\x00\x00\x01" ++ "\x00\x02VICC" ++ "\x00\x00\x00\x00" ++ "PTH0\x00\x00\x00\x00\x00\x00\x00\x00" ++ "\x00\x00\x00\x00" ++ "\x00\x00";
    const body14 = head14 ++ "\x42" ++ "\x00\x00\x08\x00" ++ "\x00\x03";

    const read14 = (try codec.decode(List, list, a, a, body14, v14, &texts, &fixups)).?;

    const t = read14.links.items()[0].as.typed;
    try std.testing.expectEqual(model.LibraryVersion{ .major = 1 }, t.library_version);
    try std.testing.expectEqual(1, t.unknown_word);
    try std.testing.expectEqual(0x800, t.unknown_typed_flags);
    try std.testing.expectEqualSlices(u8, body14, try codec.encode(list, a, .windows_1252, v14, read14));
}
