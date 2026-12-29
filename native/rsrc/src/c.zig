//! DRAFT: The C interface of labwright_rsrc. `lw_parse` gives a document whose model a caller reads as
//! the plain structs below, `lw_emit` writes it back as an RSRC file, and `lw_free` frees it. Every text
//! of the model is UTF-8, a pointer and a length, and no text ends with a zero byte. `lw_get_catalog`
//! gives what the library knows of the format as rows of plain structs.
//!
//! Neither this library nor its authors are affiliated with NI.

const std = @import("std");

const lw = @import("labwright_rsrc.zig");
const catalog = lw.catalog;
const Slice = lw.Slice;

/// DRAFT: The version of the C interface, which `lw_abi_version` returns and a binding checks against the
/// version it was generated for.
pub const abi_version = 1;

/// DRAFT: Whether a function did what it was asked.
pub const Status = enum(u32) {
    ok,
    /// DRAFT: the bytes are neither an RSRC file nor a PNG file
    not_rsrc,
    /// DRAFT: the bytes are a PNG file that carries no RSRC file
    no_file_inside,
    /// DRAFT: the container breaks its own lengths and offsets, or holds two resources of one tag and id
    damaged,
    /// DRAFT: the header names a kind, format or creator the library does not know
    unsupported,
    out_of_memory,
    /// DRAFT: the file would pass 4 GiB
    too_large,
    /// DRAFT: a text holds a character the document's code page has no code for
    not_in_code_page,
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
    /// DRAFT: the classes of the nodes that sit on the border of an In Place Element structure, held by its frame
    border_nodes: Slice(catalog.Class),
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
    type_codes: Slice(CatalogTypeCode),
    /// DRAFT: every refnum kind the library names
    refnum_kinds: Slice(CatalogRefnumKind),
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
};

/// DRAFT: What a type of a code holds.
pub const CatalogTypeCode = extern struct {
    code: catalog.TypeCode,
    /// DRAFT: the member of the type's `as` it holds
    shape: catalog.Shape,
    /// DRAFT: how a number of the type is held
    number: catalog.Number,
    /// DRAFT: the family of values the type holds
    family: catalog.Family,
};

/// DRAFT: What a refnum type of a kind holds.
pub const CatalogRefnumKind = extern struct {
    kind: catalog.RefnumKind,
    /// DRAFT: the member of the refnum's `as` it holds
    holds: catalog.RefnumLayout.Member,
    /// DRAFT: whether it lists the types of its clients after its kind
    clients: bool,
    /// DRAFT: whether a tag refnum of the kind names a library after its values
    library: bool,
};

/// DRAFT: The catalog's row types, which the C interface gives as `Row` of each.
pub const row_sources = [_]type{ catalog.Field, catalog.KindOf, catalog.Release, catalog.Always, catalog.Replacement, catalog.DataSpaceHeld, catalog.Placement, catalog.RecordField, catalog.Primitive, catalog.IconOffset, catalog.TagName, catalog.Produced };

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
        .@"struct" => Row(F),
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
        .@"struct" => rowOf(F, v),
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
    var codes: []const CatalogTypeCode = &.{};
    for (std.enums.values(catalog.TypeCode)) |code| codes = codes ++ .{CatalogTypeCode{ .code = code, .shape = code.shape(), .number = code.number(), .family = code.family() }};
    var kinds: []const CatalogRefnumKind = &.{};
    for (std.enums.values(catalog.RefnumKind)) |kind| {
        const l = kind.layout();
        kinds = kinds ++ .{CatalogRefnumKind{ .kind = kind, .holds = l.holds, .clients = l.clients, .library = l.library }};
    }
    const code_rows = codes[0..codes.len].*;
    const kind_rows = kinds[0..kinds.len].*;
    break :blk .{
        .fields = rows(catalog.Field, &catalog.fields),
        .kinds = rows(catalog.KindOf, &catalog.kinds),
        .always = rows(catalog.Always, &catalog.always),
        .type_defaulted = .of(&catalog.type_defaulted),
        .border_nodes = .of(&catalog.border_nodes),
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
    };
};

/// DRAFT: A member of the model that holds bytes; every other `Slice(u8)` holds UTF-8 text.
pub const BytesMember = struct { holder: type, name: []const u8 };

pub const bytes_members = [_]BytesMember{
    .{ .holder = lw.Doc.Resource, .name = "body" },
    .{ .holder = lw.Doc.OtherFile, .name = "bytes" },
    .{ .holder = lw.pictures.Metafile, .name = "header_rest" },
    .{ .holder = lw.pictures.Metafile, .name = "rest" },
    .{ .holder = lw.pictures.Metafile.Record, .name = "bitmap_info" },
    .{ .holder = lw.pictures.Metafile.Record, .name = "bits" },
    .{ .holder = lw.pictures.Metafile.Record, .name = "windows_metafile" },
    .{ .holder = lw.pictures.Metafile.Record, .name = "rest" },
    .{ .holder = lw.pictures.Picture, .name = "file" },
    .{ .holder = lw.pictures.Image, .name = "data" },
    .{ .holder = lw.pictures.Image, .name = "unknown" },
    .{ .holder = lw.info.Code, .name = "bytes" },
    .{ .holder = lw.tree.CompactNode, .name = "bytes" },
    .{ .holder = lw.info.IconEdit, .name = "composite" },
    .{ .holder = lw.info.IconPicture, .name = "pixels" },
    .{ .holder = lw.info.IconPicture, .name = "mask" },
    .{ .holder = lw.info.IconPicture, .name = "unknown" },
    .{ .holder = lw.tree.CallLibrary, .name = "path" },
    .{ .holder = lw.geometry.Route, .name = "marks" },
    .{ .holder = lw.types.Type, .name = "unknown" },
    .{ .holder = lw.types.Function, .name = "unknown_list" },
    .{ .holder = lw.links.Link, .name = "unknown" },
    .{ .holder = lw.links.Link.Api, .name = "unknown_head" },
    .{ .holder = lw.links.Link.Api, .name = "unknown_data" },
    .{ .holder = lw.types.Elements, .name = "numbers" },
    .{ .holder = @FieldType(lw.tree.Value, "as"), .name = "bytes" },
    .{ .holder = @FieldType(lw.types.Data, "as"), .name = "bytes" },
    .{ .holder = @FieldType(lw.types.Data, "as"), .name = "typed" },
};

/// DRAFT: A union member `as` of `holder`, and the member of `holder` whose value says which of its
/// members holds: `select` names that member for each value, or none.
pub const Tagged = struct { holder: type, tag: []const u8, select: fn (comptime_int) ?[]const u8 };

pub const tagged = [_]Tagged{
    .{ .holder = lw.tree.Object, .tag = "kind", .select = byName(catalog.Kind) },
    .{ .holder = lw.tree.Value, .tag = "kind", .select = byName(lw.tree.Value.Kind) },
    .{ .holder = lw.types.Data, .tag = "kind", .select = byName(lw.types.Data.Kind) },
    .{ .holder = lw.types.Type, .tag = "code", .select = typeShape },
    .{ .holder = lw.types.Refnum, .tag = "kind", .select = refnumHolds },
    .{ .holder = lw.info.Str, .tag = "kind", .select = byName(lw.info.Str.Kind) },
};

fn byName(E: type) fn (comptime_int) ?[]const u8 {
    return struct {
        fn select(v: comptime_int) ?[]const u8 {
            return @tagName(@as(E, @fromBackingInt(@intCast(v))));
        }
    }.select;
}

fn typeShape(v: comptime_int) ?[]const u8 {
    return switch (@as(catalog.TypeCode, @fromBackingInt(@intCast(v))).shape()) {
        .none, .unknown => null,
        else => |s| @tagName(s),
    };
}

fn refnumHolds(v: comptime_int) ?[]const u8 {
    return switch (@as(catalog.RefnumKind, @fromBackingInt(@intCast(v))).layout().holds) {
        .none => null,
        else => |m| @tagName(m),
    };
}

const Owned = struct { doc: lw.Doc, arena: std.heap.ArenaAllocator };

/// DRAFT: The version of the C interface this library implements.
pub export fn lw_abi_version() callconv(.c) u32 {
    return abi_version;
}

/// DRAFT: Parses an RSRC file, or the one a PNG file carries, into a document the caller frees with
/// `lw_free`. The document owns everything it reaches and keeps no reference to `bytes`, which may be null
/// when `len` is 0. On failure `*doc` is null.
pub export fn lw_parse(bytes: ?[*]const u8, len: usize, doc: *?*const lw.Doc) callconv(.c) Status {
    doc.* = null;
    var arena: std.heap.ArenaAllocator = .init(std.heap.c_allocator);
    const owned = parse(&arena, if (len == 0) &.{} else bytes.?[0..len]) catch |e| {
        arena.deinit();
        return switch (e) {
            error.NotRsrc => .not_rsrc,
            error.NoFileInside => .no_file_inside,
            error.Damaged => .damaged,
            error.Unsupported => .unsupported,
            error.OutOfMemory => .out_of_memory,
        };
    };
    doc.* = &owned.doc;
    return .ok;
}

fn parse(arena: *std.heap.ArenaAllocator, bytes: []const u8) lw.Doc.ParseError!*Owned {
    const a = arena.allocator();
    const doc = try lw.Doc.parse(a, bytes);
    const owned = try a.create(Owned);
    owned.* = .{ .doc = doc, .arena = arena.* };
    return owned;
}

/// DRAFT: Frees a document from `lw_parse` and everything it reaches. A null `doc` is ignored.
pub export fn lw_free(doc: ?*const lw.Doc) callconv(.c) void {
    const d = doc orelse return;
    var arena = @as(*const Owned, @fieldParentPtr("doc", d)).arena;
    arena.deinit();
}

/// DRAFT: Writes the RSRC file of a document from `lw_parse` into bytes the caller frees with
/// `lw_bytes_free`. On failure `*bytes` is null and `*len` 0.
pub export fn lw_emit(doc: *const lw.Doc, form: lw.Doc.Form, bytes: *?[*]u8, len: *usize) callconv(.c) Status {
    bytes.* = null;
    len.* = 0;
    const out = doc.emit(std.heap.c_allocator, form) catch |e| return switch (e) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
        error.NotInCodePage => .not_in_code_page,
    };
    bytes.* = out.ptr;
    len.* = out.len;
    return .ok;
}

/// DRAFT: Frees the bytes of `lw_emit`. A null `bytes` is ignored.
pub export fn lw_bytes_free(bytes: ?[*]u8) callconv(.c) void {
    std.c.free(bytes);
}

/// DRAFT: The catalog, static data that lives as long as the library is loaded.
pub export fn lw_get_catalog() callconv(.c) *const Catalog {
    return &the_catalog;
}

test lw_parse {
    const container = @import("rsrc/container.zig");
    const vi = try container.write(std.testing.allocator, .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "a.vi", .body = "abc" }});
    defer std.testing.allocator.free(vi);
    var doc: ?*const lw.Doc = null;

    try std.testing.expectEqual(Status.ok, lw_parse(vi.ptr, vi.len, &doc));
    defer lw_free(doc);
    var out: ?[*]u8 = null;
    var len: usize = 0;
    try std.testing.expectEqual(Status.ok, lw_emit(doc.?, .inflated, &out, &len));
    defer lw_bytes_free(out);

    var none: ?*const lw.Doc = doc;

    try std.testing.expectEqualStrings("a.vi", doc.?.name.items());
    try std.testing.expect(len > 0);
    try std.testing.expectEqual(Status.not_rsrc, lw_parse(null, 0, &none));
    try std.testing.expectEqual(null, none);
}

test lw_get_catalog {
    const c = lw_get_catalog();
    try std.testing.expectEqualStrings("Add", c.primitives.items()[2].name.items());
    try std.testing.expectEqual(catalog.kinds.len, c.kinds.len);
    try std.testing.expectEqual(catalog.Shape.cluster, c.type_codes.items()[std.mem.findScalar(catalog.TypeCode, std.enums.values(catalog.TypeCode), .cluster).?].shape);
}
