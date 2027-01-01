//! DRAFT: The C interface of labwright_rsrc. `lw_parse` gives a document whose model a caller reads as
//! the plain structs below, `lw_emit` writes it back as an RSRC file, and `lw_free` frees it; `lw_parse_flattened`
//! and `lw_emit_flattened` do the same for a value flattened outside an RSRC file. Every text of the model is
//! UTF-8, a pointer and a length, and no text ends with a zero byte. `lw_get_catalog` gives what the library knows
//! of the format as rows of plain structs.
//!
//! Neither this library nor its authors are affiliated with NI.

const std = @import("std");

const fixed = @import("rsrc/fixed.zig");
const lw = @import("labwright_rsrc.zig");
const catalog = lw.catalog;
const Slice = lw.Slice;

/// DRAFT: Whether a function did what it was asked.
pub const Status = enum(u32) {
    ok,
    /// DRAFT: the bytes hold no RSRC file where their source says
    not_rsrc,
    /// DRAFT: the container breaks its own lengths and offsets or holds two resources of one tag and id, or a
    /// snippet's chunk breaks its length or its CRC
    damaged,
    /// DRAFT: the header names a kind, format or creator the library does not know
    unsupported,
    out_of_memory,
    /// DRAFT: the file would pass 4 GiB
    too_large,
    /// DRAFT: a text holds a character the document's code page has no code for
    not_in_code_page,
    /// DRAFT: the bytes hold no value of the kind asked for, or one the library does not read whole and write back
    /// to the same bytes, a library's icon to the same inflated images
    not_flattened,
};

/// DRAFT: The catalog's rows, each a struct with the members of the catalog's row type.
pub const Catalog = extern struct {
    /// DRAFT: the fields of objects that hold other than numbers written in the fewest bytes
    fields: Slice(Row(catalog.Field)),
    /// DRAFT: the kind of the objects of each class; an object of a class not named is of kind other
    kinds: Slice(Row(catalog.KindOf)),
    /// DRAFT: the fields LabVIEW writes whatever their value
    always: Slice(Row(catalog.Always)),
    /// DRAFT: the fields LabVIEW writes only where their value differs from the default value of the object's type
    type_defaulted: Slice(catalog.FieldId),
    /// DRAFT: the fields LabVIEW writes on some classes in place of others
    replacements: Slice(Row(catalog.Replacement)),
    /// DRAFT: the fields LabVIEW holds in the data space in files of early releases
    data_space_held: Slice(Row(catalog.DataSpaceHeld)),
    /// DRAFT: the order LabVIEW writes the fields of an object in, but where a placement moves one
    order: Slice(catalog.FieldId),
    /// DRAFT: the fields that some classes write just before or just after another
    placements: Slice(Row(catalog.Placement)),
    /// DRAFT: the fields of records that hold other than numbers written in the fewest bytes
    record_fields: Slice(Row(catalog.RecordField)),
    /// DRAFT: every type code the library names
    type_codes: Slice(TypeCode),
    /// DRAFT: every refnum kind the library names
    refnum_kinds: Slice(RefnumKind),
    /// DRAFT: the built-in functions, ascending by id
    primitives: Slice(Row(catalog.Primitive)),
    /// DRAFT: the side of the square node of a built-in function, in pixels
    primitive_side: u32,
    /// DRAFT: where the terminals of a built-in function count from in its node, for the functions whose
    /// terminals do not span their icon
    icon_offsets: Slice(Row(catalog.IconOffset)),
    /// DRAFT: what the resources of each tag hold, ascending by tag
    tag_names: Slice(Row(catalog.TagName)),
    /// DRAFT: what an output terminal of a built-in function carries where the terminal names no type
    produced: Slice(Row(catalog.Produced)),
    /// DRAFT: the colors of the pixels of an icon at each depth
    icon_palettes: Slice(Row(catalog.IconPalette)),
    /// DRAFT: the color LabVIEW draws for each system color whose color is established
    system_colors: Slice(Row(catalog.SystemColor)),
    /// DRAFT: the colors LabVIEW draws a wire, a terminal and a constant of each kind of value in
    type_colors: Slice(Row(catalog.TypeColor)),
    /// DRAFT: the frames LabVIEW draws panel terminals in, by how they are shown and their direction
    terminal_frames: Slice(Row(catalog.TerminalFrame)),
    /// DRAFT: the glyphs LabVIEW draws in the boxes of panel terminals, by type, `terminal_glyph_width` letters to a row
    terminal_glyphs: Slice(Row(catalog.TerminalGlyph)),
    terminal_glyph_width: u32,
    /// DRAFT: how many tenths of the way to white the letters `M` and `L` of a frame take the color of its terminal
    terminal_mid_tenths: u32,
    terminal_light_tenths: u32,
    /// DRAFT: the pictures LabVIEW draws for built-in functions, by the facts of their nodes
    function_icons: Slice(Row(catalog.FunctionIcon)),
    /// DRAFT: the pieces of the pictures LabVIEW composes for nodes that grow
    grow_pieces: Slice(Row(catalog.GrowPiece)),
    /// DRAFT: the color of the letter `g` of the pictures of the pieces
    grow_gray: u32,
    /// DRAFT: the pictures LabVIEW draws in the rows of the inputs of nodes that grow, by their types
    type_glyphs: Slice(Row(catalog.TypeGlyph)),
    /// DRAFT: the count of the columns of the letters of each picture of `type_glyphs`
    glyph_width: u32,
    /// DRAFT: the pictures LabVIEW draws inside panel terminals shown as the icons of their controls
    control_icons: Slice(Row(catalog.ControlIcon)),
    /// DRAFT: how LabVIEW draws the nodes that show a glyph and a name in a box: local and global variables and VI
    /// Server References
    glyph_nodes: Slice(Row(catalog.GlyphNode)),
    /// DRAFT: the pictures LabVIEW repeats over areas, such as the parts of the border of a sequence
    patterns: Slice(Row(catalog.Pattern)),
    /// DRAFT: the rows across its route each look of wire draws in
    wire_bands: Slice(Row(catalog.WireBand)),
    /// DRAFT: the pens LabVIEW draws the wires of a LabVIEW class with where the class's file is not at hand
    default_pens: Row(catalog.ClassPens),

    /// DRAFT: What a type of a code holds.
    pub const TypeCode = extern struct {
        code: catalog.TypeCode,
        /// DRAFT: the member of the type's `as` it holds
        shape: lw.types.Type.Shape,
        /// DRAFT: how a number of the type is held
        number: lw.types.Type.Number,
        /// DRAFT: the family of values the type holds
        family: lw.types.Type.Family,
        /// DRAFT: the text LabVIEW writes on a block diagram terminal of the type; empty where it writes none
        terminal_text: Slice(u8),
    };

    /// DRAFT: What a refnum type of a kind holds.
    pub const RefnumKind = extern struct {
        kind: catalog.RefnumKind,
        /// DRAFT: the member of the refnum's `as` it holds
        holds: catalog.RefnumLayout.Member,
        /// DRAFT: whether it lists the types of its clients after its kind
        clients: bool,
        /// DRAFT: whether a tag refnum of the kind names a library after its values
        library: bool,
    };
};

/// DRAFT: The catalog's row types, which the C interface gives as `Row` of each.
pub const row_sources = [_]type{ catalog.Field, catalog.KindOf, catalog.Release, catalog.Always, catalog.Replacement, catalog.DataSpaceHeld, catalog.Placement, catalog.RecordField, catalog.Primitive, catalog.IconOffset, catalog.TagName, catalog.Produced, catalog.IconPalette, catalog.SystemColor, catalog.TypeColor, catalog.TerminalFrame, catalog.TerminalGlyph, catalog.FunctionIcon, catalog.GrowPiece, catalog.TypeGlyph, catalog.ControlIcon, catalog.GlyphNode, catalog.Pattern, catalog.WireBand, catalog.Pen, catalog.ClassPens };

/// DRAFT: `T` laid out for C: each slice a `Slice`, each struct of `row_sources` its `Row`.
pub fn Row(T: type) type {
    const s = @typeInfo(T).@"struct";
    var types: [s.field_types.len]type = undefined;
    for (s.field_types, &types) |F, *t| t.* = Crossing(F);
    return @Struct(.@"extern", null, s.field_names, &types, &@splat(.{}));
}

fn Crossing(F: type) type {
    return switch (@typeInfo(F)) {
        .pointer => |p| Slice(Crossing(p.child)),
        .@"struct" => |st| if (F == lw.Bytes or st.layout == .@"packed") F else Row(F),
        else => F,
    };
}

fn rowOf(T: type, comptime v: T) Row(T) {
    var r: Row(T) = undefined;
    for (@typeInfo(T).@"struct".field_names) |name| @field(r, name) = crossed(@FieldType(T, name), @field(v, name));
    return r;
}

fn crossed(F: type, comptime v: F) Crossing(F) {
    return switch (@typeInfo(F)) {
        .pointer => |p| rows(p.child, v),
        .@"struct" => |st| if (F == lw.Bytes or st.layout == .@"packed") v else rowOf(F, v),
        else => v,
    };
}

fn rows(T: type, comptime all: []const T) Slice(Crossing(T)) {
    const out = comptime blk: {
        var r: [all.len]Crossing(T) = undefined;
        for (all, &r) |v, *o| o.* = crossed(T, v);
        break :blk r;
    };
    return .of(&out);
}

const the_catalog: Catalog = blk: {
    @setEvalBranchQuota(1 << 20);
    var codes: []const Catalog.TypeCode = &.{};
    for (std.enums.values(catalog.TypeCode)) |code| codes = codes ++ .{Catalog.TypeCode{ .code = code, .shape = code.shape(), .number = code.number(), .family = code.family(), .terminal_text = .of(code.terminalText()) }};
    var kinds: []const Catalog.RefnumKind = &.{};
    for (std.enums.values(catalog.RefnumKind)) |kind| {
        const l = kind.layout();
        kinds = kinds ++ .{Catalog.RefnumKind{ .kind = kind, .holds = l.holds, .clients = l.clients, .library = l.library }};
    }
    const code_rows = codes[0..codes.len].*;
    const kind_rows = kinds[0..kinds.len].*;
    break :blk .{
        .fields = rows(catalog.Field, &catalog.fields),
        .kinds = rows(catalog.KindOf, &catalog.kinds),
        .always = rows(catalog.Always, &catalog.always),
        .type_defaulted = .of(&catalog.type_defaulted),
        .replacements = rows(catalog.Replacement, &catalog.replacements),
        .data_space_held = rows(catalog.DataSpaceHeld, &catalog.data_space_held),
        .order = .of(&catalog.order),
        .placements = rows(catalog.Placement, &catalog.placements),
        .record_fields = rows(catalog.RecordField, &catalog.record_fields),
        .type_codes = .of(&code_rows),
        .refnum_kinds = .of(&kind_rows),
        .primitives = rows(catalog.Primitive, &catalog.primitives),
        .primitive_side = catalog.primitive_side,
        .icon_offsets = rows(catalog.IconOffset, &catalog.icon_offsets),
        .tag_names = rows(catalog.TagName, &catalog.tag_names),
        .produced = rows(catalog.Produced, &catalog.produced),
        .icon_palettes = rows(catalog.IconPalette, &catalog.icon_palettes),
        .system_colors = rows(catalog.SystemColor, &catalog.system_colors),
        .type_colors = rows(catalog.TypeColor, &catalog.type_colors),
        .terminal_frames = rows(catalog.TerminalFrame, &catalog.terminal_frames),
        .terminal_glyphs = rows(catalog.TerminalGlyph, &catalog.terminal_glyphs),
        .terminal_glyph_width = catalog.terminal_glyph_width,
        .terminal_mid_tenths = catalog.terminal_mid_tenths,
        .terminal_light_tenths = catalog.terminal_light_tenths,
        .function_icons = rows(catalog.FunctionIcon, &catalog.function_icons),
        .grow_pieces = rows(catalog.GrowPiece, &catalog.grow_pieces),
        .grow_gray = catalog.grow_gray,
        .type_glyphs = rows(catalog.TypeGlyph, &catalog.type_glyphs),
        .glyph_width = catalog.glyph_width,
        .control_icons = rows(catalog.ControlIcon, &catalog.control_icons),
        .glyph_nodes = rows(catalog.GlyphNode, &catalog.glyph_nodes),
        .patterns = rows(catalog.Pattern, &catalog.patterns),
        .wire_bands = rows(catalog.WireBand, &catalog.wire_bands),
        .default_pens = rowOf(catalog.ClassPens, catalog.default_pens),
    };
};

/// DRAFT: A union member `member` of `holder`, and the member of `holder` whose value says which of its
/// members holds: `select` names that member for each value, or none.
pub const Tagged = struct { holder: type, member: []const u8 = "as", tag: []const u8, select: fn (comptime_int) ?[]const u8 };

pub const tagged = [_]Tagged{
    .{ .holder = lw.Doc, .tag = "kind", .select = docHolds },
    .{ .holder = lw.Llb.Member, .tag = "kind", .select = byName(lw.Llb.Member.Kind) },
    .{ .holder = lw.tree.Object, .tag = "kind", .select = byName(lw.tree.Object.Kind) },
    .{ .holder = lw.tree.Object, .member = "obj_flags", .tag = "kind", .select = objectFlags },
    .{ .holder = lw.tree.Value, .tag = "kind", .select = byName(lw.tree.Value.Kind) },
    .{ .holder = lw.types.Data, .tag = "kind", .select = byName(lw.types.Data.Kind) },
    .{ .holder = lw.types.Type, .tag = "code", .select = typeShape },
    .{ .holder = lw.types.Type.Refnum, .tag = "kind", .select = refnumHolds },
    .{ .holder = lw.links.Link, .tag = "kind", .select = linkHolds },
    .{ .holder = lw.types.Flattened, .tag = "kind", .select = byName(lw.types.Flattened.Kind) },
};

fn byName(E: type) fn (comptime_int) ?[]const u8 {
    return struct {
        fn select(v: comptime_int) ?[]const u8 {
            return @tagName(@as(E, @fromBackingInt(@intCast(v))));
        }
    }.select;
}

fn objectFlags(v: comptime_int) ?[]const u8 {
    return lw.tree.Object.Flags.member(@fromBackingInt(@intCast(v)));
}

fn docHolds(v: comptime_int) ?[]const u8 {
    return switch (@as(lw.Doc.Kind, @fromBackingInt(@intCast(v)))) {
        .vi, .control => "vi",
        .llb => "llb",
        .menu => null,
    };
}

fn typeShape(v: comptime_int) ?[]const u8 {
    return switch (@as(catalog.TypeCode, @fromBackingInt(@intCast(v))).shape()) {
        .none, .unknown => null,
        else => |s| @tagName(s),
    };
}

fn linkHolds(v: comptime_int) ?[]const u8 {
    return switch (@as(lw.links.Link.Kind, @fromBackingInt(@intCast(v))).holds()) {
        .none => null,
        else => |h| @tagName(h),
    };
}

fn refnumHolds(v: comptime_int) ?[]const u8 {
    return switch (@as(catalog.RefnumKind, @fromBackingInt(@intCast(v))).layout().holds) {
        .none => null,
        else => |m| @tagName(m),
    };
}

/// DRAFT: What a parse gives the caller, after the arena that holds everything it reaches.
const Owned = struct { arena: std.heap.ArenaAllocator, value: extern union { doc: lw.Doc, flattened: lw.types.Flattened } };

/// DRAFT: Parses the RSRC file `bytes` are or carry, as `source` says, into a document the caller frees with
/// `lw_free`. The document owns everything it reaches and keeps no reference to `bytes`, which may be null
/// when `len` is 0. On failure `*doc` is null.
pub export fn lw_parse(bytes: ?[*]const u8, len: usize, source: lw.Doc.Source, doc: *?*const lw.Doc) callconv(.c) Status {
    doc.* = null;
    var arena: std.heap.ArenaAllocator = .init(std.heap.c_allocator);
    const owned = parse(&arena, if (len == 0) &.{} else bytes.?[0..len], source) catch |e| {
        arena.deinit();
        return switch (e) {
            error.NotRsrc => .not_rsrc,
            error.Damaged => .damaged,
            error.Unsupported => .unsupported,
            error.OutOfMemory => .out_of_memory,
        };
    };
    doc.* = &owned.value.doc;
    return .ok;
}

fn parse(arena: *std.heap.ArenaAllocator, bytes: []const u8, source: lw.Doc.Source) lw.Doc.ParseError!*Owned {
    const a = arena.allocator();
    const doc = try lw.Doc.parse(std.heap.c_allocator, a, bytes, source);
    const owned = try a.create(Owned);
    owned.* = .{ .arena = arena.*, .value = .{ .doc = doc } };
    return owned;
}

/// DRAFT: Frees a document from `lw_parse` or a value from `lw_parse_flattened` and everything it reaches. A null
/// `owned` is ignored.
pub export fn lw_free(owned: ?*const anyopaque) callconv(.c) void {
    const value: *const @FieldType(Owned, "value") = @ptrCast(@alignCast(owned orelse return));
    var arena = @as(*const Owned, @fieldParentPtr("value", value)).arena;
    arena.deinit();
}

/// DRAFT: Writes the RSRC file of a document from `lw_parse` into bytes the caller frees with
/// `lw_bytes_free`. On failure `*bytes` is null and `*len` 0.
pub export fn lw_emit(doc: *const lw.Doc, form: lw.Doc.Form, bytes: *?[*]u8, len: *usize) callconv(.c) Status {
    return handOver(doc.emit(std.heap.c_allocator, form), bytes, len);
}

fn handOver(emitted: lw.Doc.EmitError![]u8, bytes: *?[*]u8, len: *usize) Status {
    bytes.* = null;
    len.* = 0;
    const out = emitted catch |e| return switch (e) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
        error.NotInCodePage => .not_in_code_page,
    };
    bytes.* = out.ptr;
    len.* = out.len;
    return .ok;
}

/// DRAFT: Frees the bytes of `lw_emit` or `lw_emit_flattened`. A null `bytes` is ignored.
pub export fn lw_bytes_free(bytes: ?[*]u8) callconv(.c) void {
    std.c.free(bytes);
}

/// DRAFT: The catalog, static data that lives as long as the library is loaded.
pub export fn lw_get_catalog() callconv(.c) *const Catalog {
    return &the_catalog;
}

/// DRAFT: Parses `bytes`, a value of `kind` flattened outside an RSRC file, into a value the caller frees with
/// `lw_free`; a type pool follows the layout of the LabVIEW of `version`, the word a project file's LVVersion
/// spells in hex, or of the newest where `version` is 0. The value owns everything it reaches and keeps no
/// reference to `bytes`, which may be null when `len` is 0. On failure `*flattened` is null.
pub export fn lw_parse_flattened(bytes: ?[*]const u8, len: usize, kind: lw.types.Flattened.Kind, version: u32, flattened: *?*const lw.types.Flattened) callconv(.c) Status {
    flattened.* = null;
    var arena: std.heap.ArenaAllocator = .init(std.heap.c_allocator);
    const owned = parseFlattened(&arena, if (len == 0) &.{} else bytes.?[0..len], kind, version) catch |e| {
        arena.deinit();
        return switch (e) {
            error.NotFlattened => .not_flattened,
            error.OutOfMemory => .out_of_memory,
        };
    };
    flattened.* = &owned.value.flattened;
    return .ok;
}

fn parseFlattened(arena: *std.heap.ArenaAllocator, bytes: []const u8, kind: lw.types.Flattened.Kind, version: u32) lw.types.Flattened.ParseError!*Owned {
    const a = arena.allocator();
    const value = try lw.types.Flattened.parse(std.heap.c_allocator, a, bytes, kind, versionOf(version));
    const owned = try a.create(Owned);
    owned.* = .{ .arena = arena.*, .value = .{ .flattened = value } };
    return owned;
}

/// DRAFT: Writes the bytes of a value from `lw_parse_flattened` into bytes the caller frees with `lw_bytes_free`;
/// a type pool follows the layout of `version`, as `lw_parse_flattened` reads it. On failure `*bytes` is null and
/// `*len` 0.
pub export fn lw_emit_flattened(flattened: *const lw.types.Flattened, version: u32, bytes: *?[*]u8, len: *usize) callconv(.c) Status {
    return handOver(flattened.emit(std.heap.c_allocator, versionOf(version)), bytes, len);
}

/// DRAFT: The version of LabVIEW whose word a project file's LVVersion spells in hex, null for 0.
fn versionOf(word: u32) ?lw.versions.Version {
    if (word == 0) return null;
    var bytes: [4]u8 = undefined;
    std.mem.writeInt(u32, &bytes, word, .big);
    return fixed.get(lw.versions.Version, &bytes);
}

test lw_parse {
    const container = @import("rsrc/container.zig");
    const vi = try container.write(std.testing.allocator, .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "a.vi", .body = "abc" }});
    defer std.testing.allocator.free(vi);
    var doc: ?*const lw.Doc = null;

    try std.testing.expectEqual(Status.ok, lw_parse(vi.ptr, vi.len, .rsrc, &doc));
    defer lw_free(doc);
    var out: ?[*]u8 = null;
    var len: usize = 0;
    try std.testing.expectEqual(Status.ok, lw_emit(doc.?, .inflated, &out, &len));
    defer lw_bytes_free(out);

    var none: ?*const lw.Doc = doc;

    try std.testing.expectEqualStrings("a.vi", doc.?.vi().?.name.items());
    try std.testing.expect(len > 0);
    try std.testing.expectEqual(Status.not_rsrc, lw_parse(null, 0, .rsrc, &none));
    try std.testing.expectEqual(null, none);
}

test lw_parse_flattened {
    const pool = "\x00\x00\x00\x01" ++ "\x00\x04\x00\x00" ++ "\x00\x01\x00\x00";
    var value: ?*const lw.types.Flattened = null;

    try std.testing.expectEqual(Status.ok, lw_parse_flattened(pool.ptr, pool.len, .type_pool, 0x20008000, &value));
    defer lw_free(value);
    var out: ?[*]u8 = null;
    var len: usize = 0;
    try std.testing.expectEqual(Status.ok, lw_emit_flattened(value.?, 0x20008000, &out, &len));
    defer lw_bytes_free(out);

    var none: ?*const lw.types.Flattened = value;

    try std.testing.expectEqual(1, value.?.as.type_pool.types.len);
    try std.testing.expectEqualSlices(u8, pool, out.?[0..len]);
    try std.testing.expectEqual(Status.not_flattened, lw_parse_flattened(null, 0, .variant, 0, &none));
    try std.testing.expectEqual(null, none);
}

test lw_get_catalog {
    const c = lw_get_catalog();
    try std.testing.expectEqualStrings("Add", c.primitives.items()[3].name.items());
    try std.testing.expectEqual(catalog.kinds.len, c.kinds.len);
    try std.testing.expectEqual(lw.types.Type.Shape.cluster, c.type_codes.items()[std.mem.findScalar(catalog.TypeCode, std.enums.values(catalog.TypeCode), .cluster).?].shape);
}
