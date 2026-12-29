//! DRAFT: What each resource of a file is to a `Doc`, by its tag, and the moves between files and
//! documents: `parse`, `emit` and `normalized`. This is the one file that names tags.

const std = @import("std");

const assert = @import("../assert.zig").assert;
const codec = @import("codec.zig");
const computed = @import("diagram.zig");
const container = @import("container.zig");
const declared = @import("declared.zig");
const heap = @import("heap.zig");
const icons = @import("icons.zig");
const layouts = @import("layouts.zig");
const links = @import("links.zig");
const maps = @import("maps.zig");
const model = @import("../model/document.zig");
const png = @import("png.zig");
const text = @import("text.zig");
const types = @import("types.zig");
const versions = @import("../model/versions.zig");
const zlib = @import("zlib.zig");
const CodePage = text.CodePage;
const Doc = model.Doc;
const Data = @import("../model/types.zig").Data;
const DataSpace = @import("../model/types.zig").DataSpace;
const Heap = @import("../model/tree.zig").Heap;
const Icon = @import("../model/pictures.zig").Icon;
const Link = @import("../model/links.zig").Link;
const Llb = @import("../model/document.zig").Llb;
const Slice = @import("../model/slice.zig").Slice;
const Vi = @import("../model/document.zig").Vi;
const Region = versions.Region;
const Settings = versions.Settings;
const Stamp = versions.Stamp;
const Version = versions.Version;

const Tag = [4]u8;

const named_by: Tag = "LVSR".*;
const version_tag: Tag = "vers".*;
const member: Tag = "UCRF".*;
const instance: Tag = "VINS".*;
const heaps = [_]Tag{ "FPHb".*, "BDHb".* };
const type_list: Tag = "VCTP".*;
const heap_type_run: Tag = "DTHP".*;
/// DRAFT: A resource that names an entry of the top types by its place, counted from 1, as a half-word; in a file
/// before LabVIEW 8.6 it holds, where `own` names the member of `Doc` that keeps them, types of its own, the one it
/// names last.
const TypeRef = struct { tag: Tag, field: []const u8, own: ?[]const u8 = null };
const type_refs = [_]TypeRef{
    .{ .tag = "CONP".*, .field = "types.connector_pane", .own = "types.connector_pane_types" },
    .{ .tag = "FPTD".*, .field = "types.datalog", .own = "types.datalog_types" },
};
const position_len = 2;
const type_map: Tag = "TM80".*;
const data_space_values: Tag = "DFDS".*;
const libraries: Tag = "LIBN".*;
/// DRAFT: A link list resource, the member of `Doc` that holds it, and the four characters it belongs to;
/// null for those of the kind of file.
const ListTag = struct { tag: Tag, field: []const u8, root: ?Tag };
const link_lists = [_]ListTag{
    .{ .tag = "LIvi".*, .field = "links.vi", .root = null },
    .{ .tag = "LIfp".*, .field = "links.panel", .root = "FPHP".* },
    .{ .tag = "LIbd".*, .field = "links.diagram", .root = "BDHP".* },
    .{ .tag = "LIds".*, .field = "links.data_space", .root = data_space_root },
};
const data_space_root: Tag = "VIDS".*;
const qualifier = ":";
const max_oid: Tag = "MUID".*;

/// DRAFT: The type of the member of `T` at `path`, the names of a member and of one of its own joined by a dot.
fn MemberType(T: type, comptime path: []const u8) type {
    const dot = std.mem.findScalar(u8, path, '.') orelse return @FieldType(T, path);
    return @FieldType(@FieldType(T, path[0..dot]), path[dot + 1 ..]);
}

/// DRAFT: The member of `vi` at `path`, as `MemberType` names it.
fn memberOf(vi: anytype, comptime path: []const u8) if (@TypeOf(vi) == *Vi) *MemberType(Vi, path) else *const MemberType(Vi, path) {
    const dot = comptime std.mem.findScalar(u8, path, '.');
    return if (dot) |d| &@field(@field(vi, path[0..d]), path[d + 1 ..]) else &@field(vi, path);
}

/// DRAFT: The resource of `tag` and `id` that the member `field` of `Vi` holds whole through `grammar`: a
/// member that is null, or a run that is empty, when the VI has no such resource.
fn Single(comptime tag: *const [4]u8, comptime id: i32, comptime field: []const u8, comptime grammar: anytype) type {
    return Named(tag, id, "", field, grammar);
}

/// DRAFT: As `Single`, for a resource of the name `label`.
fn Named(comptime tag: *const [4]u8, comptime id: i32, comptime label: []const u8, comptime field: []const u8, comptime grammar: anytype) type {
    return struct {
        const t: Tag = tag.*;
        const at = id;
        const stored_name = label;
        const name = field;
        const g = grammar;
        const Member = MemberType(Vi, field);
        const optional = @typeInfo(Member) == .optional;
        const T = if (optional) @typeInfo(@typeInfo(Member).optional.child).pointer.child else Member;

        fn set(vi: *const Vi) ?*const T {
            if (optional) return memberOf(vi, name).*;
            return if (memberOf(vi, name).len != 0) memberOf(vi, name) else null;
        }

        fn keep(vi: *Vi, v: *const T) void {
            if (optional) memberOf(vi, name).* = v else memberOf(vi, name).* = v.*;
        }

        fn present(v: *const T) bool {
            return optional or v.len != 0;
        }
    };
}

/// DRAFT: The resources of `tag` that the member `field` of `Vi`, a run ascending by id, holds through
/// `grammar`, each item with the id of its resource.
fn Many(comptime tag: *const [4]u8, comptime field: []const u8, comptime grammar: anytype) type {
    return struct {
        const t: Tag = tag.*;
        const name = field;
        const g = grammar;
        const T = @typeInfo(@FieldType(MemberType(Vi, field), "ptr")).pointer.child;
    };
}

/// DRAFT: A resource an LLB keeps about one of its members, of the member's id and, where `named`, its name, that
/// the member `field` of `Llb.Member` holds through `grammar`.
fn MemberRes(comptime tag: *const [4]u8, comptime field: []const u8, comptime named: bool, comptime grammar: anytype) type {
    return struct {
        const t: Tag = tag.*;
        const name = field;
        const by_name = named;
        const g = grammar;
        const T = @typeInfo(@typeInfo(@FieldType(Llb.Member, field)).optional.child).pointer.child;
    };
}

const about_members = .{
    MemberRes("STRG", "description", true, layouts.countedText),
    MemberRes("TITL", "window_title", true, layouts.pascalText),
};
const directory_id = 0;
const llb_directory: Tag = "ADir".*;
const slot_len = 256;

const manys = .{
    Many("VICD", "compiled_code", layouts.whole),
    Many("MNGI", "pictures", layouts.whole),
    Many("DSIM", "images", layouts.image),
    Many("WEMF", "metafiles", layouts.metafile),
    Many("TRec", "text_records", layouts.textRecord),
};

const singles = .{
    Single("FTAB", 128, "fonts", layouts.fonts),
    Single("HIST", 0, "history", layouts.history),
    Single("STRG", 0, "description", layouts.countedText),
    Single("HLPW", 0, "help.url", layouts.countedText),
    Single("TITL", 0, "window_title", layouts.pascalText),
    Single("HLPT", 0, "help.tag", layouts.countedText),
    Single("BDPW", 0, "password_digests", layouts.digests),
    Single("CCST", 0, "symbols", layouts.symbols),
    Single("VITS", 0, "tags", layouts.tags),
    Single("PRT ", 0, "page_setup", layouts.pageSetup),
    Single("BKMK", 0, "bookmarks", layouts.bookmarks),
    Single("CPSP", 0, "selector_names", layouts.pascalTexts),
    Single("CPST", 0, "polymorphic_menu", layouts.pascalTexts),
    Single("FPTS", 0, "panel_tags", layouts.objectTags),
    Single("BDTS", 0, "diagram_tags", layouts.objectTags),
    Single("CNST", 0, "constant_folded", layouts.objects),
    Single("LPIN", 0, "loop_invariant", layouts.objects),
    Single("HLPP", 0, "help.path", links.path),
    Single("RTMP", 0, "run_time_menu", links.path),
};
// TODO: no decoder yet for PLM2 of an LLB or menu, LST# of a menu, VIMV of an instance VI, nor CPTM, DSTM, OMId, RSID,
// FPHP and BDHP, which one file of LabVIEW 7.0 holds.
/// DRAFT: A tag whose resources LabVIEW stores compressed from version `from` on.
const Compressed = struct { tag: Tag, from: struct { u8, u8 } = .{ 0, 0 } };

const compressed = [_]Compressed{
    .{ .tag = "BDHb".* },
    .{ .tag = "BDHc".* },
    .{ .tag = "DFDS".*, .from = .{ 8, 0 } },
    .{ .tag = "FPHb".* },
    .{ .tag = "FPHc".* },
    .{ .tag = "GCDI".* },
    .{ .tag = "TM80".*, .from = .{ 10, 0 } },
    .{ .tag = "VCTP".* },
    .{ .tag = "VICD".*, .from = .{ 8, 0 } },
};
const max_depth = 8;

/// DRAFT: Whether the stored form of `emit` compresses the resources of `tag` in a file that `version`
/// saved, or that records no version when it is null.
pub fn compresses(tag: Tag, version: ?Version) bool {
    for (compressed) |c| {
        if (std.mem.eql(u8, &c.tag, &tag)) return if (version) |v| v.atLeast(c.from[0], c.from[1]) else true;
    }
    return false;
}

fn holdsFile(tag: Tag) bool {
    return std.mem.eql(u8, &tag, &member) or std.mem.eql(u8, &tag, &instance);
}

/// DRAFT: The document of `body`, the bytes of a file another holds at `depth`, or null where they are no RSRC file
/// the library reads or lie too deep.
fn heldDoc(gpa: std.mem.Allocator, arena: std.mem.Allocator, inflater: *zlib.Inflater, body: []const u8, depth: u32) error{OutOfMemory}!?Doc {
    if (depth >= max_depth) return null;
    return parseFile(gpa, arena, inflater, body, depth + 1) catch |e| switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        error.NotRsrc, error.Damaged, error.Unsupported => null,
    };
}

fn rsrcFile(bytes: []const u8, source: Doc.Source) Doc.ParseError![]const u8 {
    return switch (source) {
        .rsrc => bytes,
        .snippet => png.file(bytes),
    };
}

fn before(_: void, a: container.Resource, b: container.Resource) bool {
    return switch (std.mem.order(u8, &a.tag, &b.tag)) {
        .lt => true,
        .gt => false,
        .eq => a.id < b.id,
    };
}

/// DRAFT: Puts `resources` in ascending order of tag, then id, and tells whether no two share both.
fn order(resources: []container.Resource) bool {
    std.mem.sort(container.Resource, resources, {}, before);
    for (resources[1..], resources[0 .. resources.len - 1]) |r, previous| {
        if (!before({}, previous, r)) return false;
    }
    return true;
}

pub fn parse(gpa: std.mem.Allocator, arena: std.mem.Allocator, bytes: []const u8, source: Doc.Source) Doc.ParseError!Doc {
    var inflater: zlib.Inflater = .{};
    defer inflater.deinit();
    return parseFile(gpa, arena, &inflater, try rsrcFile(bytes, source), 0);
}

fn is(tag: Tag, name: []const u8) bool {
    return std.mem.eql(u8, &tag, name);
}

fn parseFile(gpa: std.mem.Allocator, arena: std.mem.Allocator, inflater: *zlib.Inflater, file: []const u8, depth: u32) container.Error!Doc {
    var scratch_state: std.heap.ArenaAllocator = .init(gpa);
    defer scratch_state.deinit();
    const scratch = scratch_state.allocator();
    const contents = try container.read(scratch, file);
    if (!order(contents.resources)) return error.Damaged;
    const of_vi = contents.kind == .vi or contents.kind == .control;
    var undecoded: std.ArrayList(Doc.Resource) = try .initCapacity(scratch, contents.resources.len);
    var members: std.ArrayList(Llb.Member) = .empty;
    var instances: std.ArrayList(struct { i32, []const u8, ?Doc }) = .empty;
    var stamps: std.ArrayList(Candidate(declared.Stamped)) = .empty;
    var read_settings: ?Candidate(declared.Read) = null;
    var name: Slice(u8) = .empty;
    var heap_bodies: [heaps.len]?[]const u8 = @splat(null);
    var types_body: ?[]const u8 = null;
    var heap_types_body: ?[]const u8 = null;
    var ref_bodies: [type_refs.len]?[]const u8 = @splat(null);
    var map_bodies: std.ArrayList(struct { i32, []const u8 }) = .empty;
    var value_bodies: std.ArrayList(struct { i32, []const u8 }) = .empty;
    var library_body: ?[]const u8 = null;
    var read_icons: std.ArrayList(Icon) = .empty;
    var list_bodies: [link_lists.len]?[]const u8 = @splat(null);
    var single_bodies: [singles.len]?[]const u8 = @splat(null);
    var max_oid_body: ?[]const u8 = null;
    var many_bodies: [manys.len]std.ArrayList(struct { i32, []const u8 }) = @splat(.empty);
    const region = regionOf(contents.resources);
    for (contents.resources) |r| {
        const inflated = try inflater.inflate(scratch, r.body);
        const body = inflated orelse r.body;
        if (contents.kind == .llb and is(r.tag, &member)) {
            const m = try members.addOne(scratch);
            m.* = .{ .id = r.id, .name = .of(r.name), .kind = .file, .as = .{ .file = .empty } };
            if (try heldDoc(gpa, arena, inflater, body, depth)) |d| {
                m.as = .{ .doc = try create(arena, Doc, d) };
                m.kind = .doc;
            } else m.as = .{ .file = .of(try arena.dupe(u8, body)) };
            continue;
        }
        if (icons.depthOf(r.tag)) |d| {
            if (icons.decode(d, body)) |pixels| try read_icons.append(scratch, .{ .id = r.id, .name = .of(r.name), .depth = d, .pixels = pixels });
        }
        if (!of_vi) {
            undecoded.appendAssumeCapacity(.{ .tag = r.tag, .id = r.id, .name = .of(r.name), .body = .of(body) });
            continue;
        }
        if (is(r.tag, &instance) and r.id != directory_id) try instances.append(scratch, .{ r.id, r.name, try heldDoc(gpa, arena, inflater, body, depth) });
        const names_doc = is(r.tag, &named_by);
        if (names_doc) name = .of(r.name);
        if (r.name.len == 0 and is(r.tag, &version_tag)) {
            if (declared.readStamp(r.id, body)) |s| try stamps.append(scratch, .{ .read = s, .body = body });
        }
        if (names_doc and r.id == 0) {
            if (declared.readSettings(body)) |s| read_settings = .{ .read = s, .body = body };
        }
        for (heaps, &heap_bodies) |t, *b| {
            if (is(r.tag, &t) and r.id == 0 and r.name.len == 0) b.* = body;
        }
        if (r.name.len == 0 and is(r.tag, &type_map)) try map_bodies.append(scratch, .{ r.id, body });
        if (r.name.len == 0 and is(r.tag, &data_space_values)) try value_bodies.append(scratch, .{ r.id, body });
        if (r.id == 0 and r.name.len == 0) {
            if (is(r.tag, &type_list)) types_body = body;
            if (is(r.tag, &heap_type_run)) heap_types_body = body;
            for (type_refs, &ref_bodies) |t, *b| {
                if (is(r.tag, &t.tag)) b.* = body;
            }
            for (link_lists, &list_bodies) |t, *b| {
                if (is(r.tag, &t.tag)) b.* = body;
            }
            if (is(r.tag, &libraries)) library_body = body;
            if (is(r.tag, &max_oid)) max_oid_body = body;
        }
        inline for (manys, &many_bodies) |M, *b| {
            if (is(r.tag, &M.t) and r.name.len == 0) try b.append(scratch, .{ r.id, body });
        }
        inline for (singles, &single_bodies) |S, *b| {
            if (is(r.tag, &S.t) and r.id == S.at and std.mem.eql(u8, r.name, S.stored_name)) b.* = body;
        }
        undecoded.appendAssumeCapacity(.{ .tag = r.tag, .id = r.id, .name = .of(if (names_doc) "" else r.name), .body = .of(body) });
    }
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var saved_by: ?Version = null;
    for (stamps.items) |s| {
        if (s.read.stamp.id == Vi.saved_by) saved_by = s.read.stamp.version;
    }
    const types_form: types.Form = if (ownTypes(saved_by)) .own else .list;
    const types_from = if (types_form == .own) heap_types_body else types_body;
    const read_types = if (types_from) |b| try types.decode(scratch, arena, b, saved_by, &texts, types_form) else null;
    var read_heaps = try heap.decode(heaps.len, scratch, arena, heap_bodies, saved_by, provisional(read_types, heap_types_body, types_form));
    var no_fixups: std.ArrayList(codec.Fixup) = .empty;
    const read_libraries = if (library_body) |b| try codec.decode(Slice(Slice(u8)), libraryNames, scratch, arena, b, saved_by, &texts, &no_fixups) else null;
    var single_reads: [singles.len]?*anyopaque = @splat(null);
    var single_fixups: [singles.len]std.ArrayList(codec.Fixup) = @splat(.empty);
    inline for (singles, single_bodies, &single_reads, &single_fixups) |S, body, *read, *f| {
        if (body) |b| read.* = try codec.decode(S.T, S.g, scratch, arena, b, saved_by, &texts, f);
    }
    var many_reads: [manys.len][]?*anyopaque = undefined;
    inline for (manys, many_bodies, &many_reads) |M, bodies, *reads| {
        reads.* = try scratch.alloc(?*anyopaque, bodies.items.len);
        for (bodies.items, reads.*) |b, *read| {
            const v = try codec.decode(M.T, M.g, scratch, arena, b[1], saved_by, &texts, &no_fixups);
            if (v) |x| x.id = b[0];
            read.* = v;
        }
    }
    var list_fixups: [link_lists.len]std.ArrayList(codec.Fixup) = @splat(.empty);
    var read_lists: [link_lists.len]?*links.List = @splat(null);
    for (link_lists, list_bodies, &read_lists, &list_fixups) |t, body, *l, *f| {
        if (body) |b| l.* = try codec.decodeIn(links.List, links.list, .{ .gpa = scratch, .arena = arena, .body = b, .version = saved_by, .texts = &texts, .fixups = f, .data_space = t.root != null and std.mem.eql(u8, &t.root.?, &data_space_root) });
    }
    try texts.ensureUnusedCapacity(scratch, 1 + read_icons.items.len + undecoded.items.len + members.items.len + stamps.items.len + read_heaps.texts.len);
    texts.appendAssumeCapacity(&name);
    for (undecoded.items) |*r| texts.appendAssumeCapacity(&r.name);
    for (read_icons.items) |*i| texts.appendAssumeCapacity(&i.name);
    for (members.items) |*m| texts.appendAssumeCapacity(&m.name);
    for (stamps.items) |*s| texts.appendAssumeCapacity(&s.read.stamp.note);
    texts.appendSliceAssumeCapacity(read_heaps.texts);
    const page = try text.choose(region, texts.items);
    for (texts.items) |t| t.* = .of((try text.toUtf8(arena, page, t.items())).?);
    var kept_stamps: std.ArrayList(Stamp) = try .initCapacity(scratch, stamps.items.len);
    for (stamps.items) |s| {
        if (s.read.region == region and try reverses(scratch, declared.writeStamp(scratch, &s.read.stamp, region, page), s.body)) kept_stamps.appendAssumeCapacity(s.read.stamp);
    }
    var kept_settings: ?*const Settings = null;
    if (read_settings) |s| {
        if (s.read.region == region and try reverses(scratch, declared.writeSettings(scratch, &s.read.settings, region), s.body)) {
            const own = try arena.create(Settings);
            own.* = s.read.settings;
            kept_settings = own;
        }
    }
    var kept_types: types.Read = .{ .types = &.{}, .top = &.{} };
    var heap_types: Slice(*const types.Type) = .empty;
    if (read_types) |t| {
        const types_version = for (kept_stamps.items) |s| {
            if (s.id == Vi.saved_by) break s.version;
        } else null;
        if (t.types.len != 0 and heap_types_body != null and ownTypes(types_version) == (types_form == .own) and try reverses(scratch, types.encode(scratch, page, types_version, t.types, t.top, types_form), types_from.?)) {
            if (if (types_form == .own) Slice(*const types.Type).of(t.top) else heapTypes(t.top, heap_types_body.?)) |run| {
                kept_types = t;
                heap_types = run;
            }
        }
    }
    const version = for (kept_stamps.items) |s| {
        if (s.id == Vi.saved_by) break s.version;
    } else null;
    if (heap_types.len != read_heaps.run.len or (heap_types.len != 0 and heap_types.ptr != read_heaps.run.ptr) or !std.meta.eql(version, read_heaps.version)) {
        read_heaps = try heap.decode(heaps.len, scratch, arena, heap_bodies, version, heap_types);
        for (read_heaps.texts) |t| t.* = .of((try text.toUtf8(arena, page, t.items())).?);
    }
    for (read_heaps.typed) |t| {
        const bytes = t.data.as.typed.items();
        const value = if (heap.typeOf(t.owner)) |of| try heap.typedValue(scratch, arena, page, t.form, of, bytes) else null;
        t.data.* = value orelse .{ .kind = .typed, .as = .{ .typed = .of(try arena.dupe(u8, bytes)) } };
    }
    try heap.fillTypeDefaults(arena, read_heaps.entries, version);
    const decoded = try read_heaps.check(scratch, page, heap_bodies);
    var vi: Vi = .{
        .name = name,
        .region = region,
        .versions = .of(kept_stamps.items),
        .settings = kept_settings,
        .types = .{ .list = .of(kept_types.types), .top = .of(kept_types.top), .heap = heap_types },
        .front_panel = decoded[0],
        .block_diagram = decoded[1],
    };
    if (kept_types.types.len != 0) {
        var spaces: std.ArrayList(DataSpace) = try .initCapacity(scratch, map_bodies.items.len);
        for (map_bodies.items) |m| {
            var space = (if (types_form == .own) try ownDataSpace(scratch, arena, page, version, m[0], m[1]) else try maps.decode(arena, m[0], kept_types.top, m[1])) orelse continue;
            for (value_bodies.items) |b| {
                if (b[0] == space.id) space.values = try dataSpaceValues(scratch, arena, page, version, kept_types.top, space, b[1]);
            }
            spaces.appendAssumeCapacity(space);
        }
        for (spaces.items) |*space| {
            if (space.id == 0 and space.values.len != 0) try heap.fillDataSpaceValues(arena, read_heaps.entries, space, version);
        }
        vi.data_spaces = .of(try arena.dupe(DataSpace, spaces.items));
    }
    inline for (type_refs, ref_bodies) |t, body| {
        if (body) |b| {
            const p = if (b.len == position_len) std.mem.readInt(u16, b[0..position_len], .big) else 0;
            if (p != 0 and p <= kept_types.top.len) memberOf(&vi, t.field).* = &kept_types.top[p - 1];
            if (t.own) |own| {
                if (b.len != position_len and ownTypes(version)) {
                    if (try ownTypeList(scratch, arena, page, version, b)) |read| {
                        memberOf(&vi, t.field).* = &read.top[0];
                        memberOf(&vi, own).* = .of(read.types);
                    }
                }
            }
        }
    }
    if (read_libraries) |l| {
        if (l.len != 0 and try reverses(scratch, codec.encode(libraryNames, scratch, page, vi.version(), l), library_body.?)) vi.libraries = l.*;
    }
    inline for (singles, single_reads, single_bodies, single_fixups) |S, read, body, fixups| {
        if (read) |p| {
            const v: *const S.T = @ptrCast(@alignCast(p));
            if (S.present(v) and resolve(fixups.items, read_heaps.entries, decoded) and try reverses(scratch, codec.encode(S.g, scratch, page, vi.version(), v), body.?)) S.keep(&vi, v);
        }
    }
    inline for (manys, many_bodies, many_reads) |M, bodies, reads| {
        var kept_items: std.ArrayList(M.T) = try .initCapacity(scratch, bodies.items.len);
        for (bodies.items, reads) |b, read| {
            const v: *const M.T = @ptrCast(@alignCast(read orelse continue));
            if (try reverses(scratch, codec.encode(M.g, scratch, page, vi.version(), v), b[1])) kept_items.appendAssumeCapacity(v.*);
        }
        memberOf(&vi, M.name).* = .of(try arena.dupe(M.T, kept_items.items));
    }
    const max_oid_kept = if (max_oid_body) |b| vi.front_panel != null and vi.block_diagram != null and try reverses(scratch, writeMaxOid(scratch, &vi), b) else false;
    const qualified = try qualifiedName(scratch, &vi);
    inline for (link_lists, read_lists, list_fixups, list_bodies) |t, read, fixups, body| {
        if (read) |l| {
            if (std.mem.eql(u8, &l.root, &rootOf(t, contents.kind)) and (vi.version() == null or vi.version().?.major >= 14 or std.mem.eql(u8, l.qualified.items(), qualified)) and resolve(fixups.items, read_heaps.entries, decoded)) {
                if (try reverses(scratch, writeList(scratch, &vi, contents.kind, page, t, l.links), body.?)) memberOf(&vi, t.field).* = try create(arena, Slice(Link), l.links);
            }
        }
    }
    for (undecoded.items) |*r| {
        inline for (about_members) |M| {
            if (is(r.tag, &M.t)) {
                for (members.items) |*f| {
                    if (f.kind != .doc or f.id != r.id or !std.mem.eql(u8, r.name.items(), if (M.by_name) f.name.items() else "")) continue;
                    if (try decodeWhole(M.T, M.g, scratch, arena, page, null, r.body.items())) |v| @field(f, M.name) = v;
                }
            }
        }
    }
    const listings_kept = for (undecoded.items) |r| {
        if (contents.kind == .llb and is(r.tag, &llb_directory) and r.id == directory_id and r.name.len == 0) break try readListings(scratch, arena, page, members.items, r.body.items());
    } else false;
    vi.instances = try instancesOf(arena, instances.items);
    const directory_kept = for (undecoded.items) |r| {
        if (is(r.tag, &instance) and r.id == directory_id and r.name.len == 0) break vi.instances.len != 0 and try reverses(scratch, writeDirectory(scratch, &vi, page), r.body.items());
    } else false;
    const llb: Llb = .{ .members = .of(try arena.dupe(Llb.Member, members.items)) };
    var doc: Doc = .{ .kind = contents.kind, .code_page = page, .icons = .of(try arena.dupe(Icon, read_icons.items)), .as = undefined, .undecoded = .empty };
    switch (contents.kind) {
        .vi, .control => doc.as = .{ .vi = &vi },
        .llb => doc.as = .{ .llb = &llb },
        .menu => {},
    }
    var kept: usize = 0;
    for (undecoded.items) |r| {
        if (max_oid_kept and is(r.tag, &max_oid) and r.id == 0) continue;
        if (directory_kept and is(r.tag, &instance) and r.id == directory_id) continue;
        if (listings_kept and is(r.tag, &llb_directory) and r.id == directory_id) continue;
        if (holds(&doc, r.tag, r.id, r.name.items())) continue;
        undecoded.items[kept] = r;
        kept += 1;
    }
    for (undecoded.items[0..kept]) |*r| r.body = .of(try arena.dupe(u8, r.body.items()));
    doc.undecoded = .of(try arena.dupe(Doc.Resource, undecoded.items[0..kept]));
    switch (contents.kind) {
        .vi, .control => {
            const paints = try computed.compute(arena, scratch, .{ vi.front_panel, vi.block_diagram }, read_heaps.order, vi.version(), page, vi.links.diagram, vi.text_records.items(), vi.images.items());
            for ([_]*?*const Heap{ &vi.front_panel, &vi.block_diagram }, paints) |slot, p| {
                if (slot.*) |h| slot.* = try create(arena, Heap, .{ .root = h.root, .paint = p });
            }
            vi.versions = .of(try arena.dupe(Stamp, kept_stamps.items));
            doc.as = .{ .vi = try create(arena, Vi, vi) };
        },
        .llb => doc.as = .{ .llb = try create(arena, Llb, llb) },
        .menu => {},
    }
    return doc;
}

/// DRAFT: The region the vers resource of id 4 records, else the one the LVSR resource of id 0 records.
fn regionOf(resources: []const container.Resource) Region {
    var region: Region = .us;
    for (resources) |r| {
        if (is(r.tag, &version_tag) and r.id == Vi.saved_by) return if (declared.readStamp(r.id, r.body)) |s| s.region else region;
        if (is(r.tag, &named_by) and r.id == 0) {
            if (declared.readSettings(r.body)) |s| region = s.region;
        }
    }
    return region;
}

fn libraryNames(c: anytype, v: *Slice(Slice(u8))) @TypeOf(c.*).Error!void {
    try c.list(u32, Slice(u8), v, codec.pascal);
}

fn create(arena: std.mem.Allocator, T: type, v: T) error{OutOfMemory}!*const T {
    const p = try arena.create(T);
    p.* = v;
    return p;
}

fn rootOf(t: ListTag, kind: Doc.Kind) Tag {
    return t.root orelse container.fourcc(kind).*;
}

/// DRAFT: The qualified name of `doc`: the libraries that own it, outermost first, then its name, joined
/// by colons.
fn qualifiedName(scratch: std.mem.Allocator, vi: *const Vi) error{OutOfMemory}![]const u8 {
    var parts: std.ArrayList([]const u8) = try .initCapacity(scratch, vi.libraries.len + 1);
    for (vi.libraries.items()) |l| parts.appendAssumeCapacity(l.items());
    parts.appendAssumeCapacity(vi.name.items());
    return std.mem.join(scratch, qualifier, parts.items);
}

/// DRAFT: Points every fixup at the object of its oid, and tells whether each names an object of a heap
/// that is decoded.
fn resolve(fixups: []const codec.Fixup, entries: []const heap.Entry, heaps_kept: [heaps.len]?*const Heap) bool {
    for (fixups) |f| {
        const e = heap.find(entries, f.oid) orelse return false;
        if (heaps_kept[e.heap] == null) return false;
        f.slot.* = e.object;
    }
    return true;
}

fn writeList(scratch: std.mem.Allocator, vi: *const Vi, kind: Doc.Kind, page: CodePage, t: ListTag, items: Slice(Link)) Doc.EmitError![]u8 {
    var l: links.List = .{ .root = rootOf(t, kind), .qualified = .of(try qualifiedName(scratch, vi)), .links = items };
    return codec.encodeIn(links.list, .{ .gpa = scratch, .page = page, .version = vi.version(), .data_space = std.mem.eql(u8, &l.root, &data_space_root) }, &l);
}

/// DRAFT: Whether `undecoded` holds a resource of `tag` and `id`.
fn keeps(undecoded: []const Doc.Resource, tag: Tag, id: i32) bool {
    for (undecoded) |r| {
        if (is(r.tag, &tag) and r.id == id) return true;
    }
    return false;
}

/// DRAFT: Whether `emit` writes the largest oid of `vi`: when it has a front panel and a block diagram and
/// `undecoded` holds no MUID resource.
fn writesMaxOid(vi: *const Vi, undecoded: []const Doc.Resource) bool {
    if (vi.front_panel == null or vi.block_diagram == null) return false;
    for (undecoded) |r| {
        if (is(r.tag, &max_oid)) return false;
    }
    return true;
}

/// DRAFT: The MUID body of `doc`: the largest oid of its front panel and block diagram as a word.
fn writeMaxOid(scratch: std.mem.Allocator, vi: *const Vi) error{OutOfMemory}![]u8 {
    const out = try scratch.alloc(u8, 4);
    std.mem.writeInt(u32, out[0..4], @max(heap.maxOid(vi.front_panel.?.root), heap.maxOid(vi.block_diagram.?.root)), .big);
    return out;
}

/// DRAFT: `utf8`, a text in UTF-8, in `page`, allocated with `scratch`.
fn stored(scratch: std.mem.Allocator, page: CodePage, utf8_text: []const u8) Doc.EmitError![]const u8 {
    return try text.fromUtf8(scratch, page, utf8_text) orelse error.NotInCodePage;
}

fn Candidate(T: type) type {
    return struct { read: T, body: []const u8 };
}

/// DRAFT: The values `body`, a DFDS resource, holds of `space`, their texts in `page`; empty where it does not
/// hold them in the form `maps.values` reads and writes.
fn dataSpaceValues(scratch: std.mem.Allocator, arena: std.mem.Allocator, page: CodePage, version: ?Version, top: []const *const types.Type, space: DataSpace, body: []const u8) error{OutOfMemory}!Slice(Data) {
    if (space.types.len == 0) return .empty;
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var no_fixups: std.ArrayList(codec.Fixup) = .empty;
    var own = space;
    var r: codec.Reader = .{ .gpa = scratch, .arena = arena, .body = body, .version = version, .texts = &texts, .fixups = &no_fixups, .named_variants = top };
    maps.values(&r, &own) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else .empty;
    if (!r.done()) return .empty;
    for (texts.items) |t| t.* = .of(try text.toUtf8(arena, page, t.items()) orelse return .empty);
    if (!try reverses(scratch, codec.encodeIn(maps.values, .{ .gpa = scratch, .page = page, .version = version, .named_variants = top }, &own), body)) return .empty;
    return own.values;
}

/// DRAFT: The type map of `id` that `body` holds with types of its own, its texts in `page`; null where it does not
/// encode back to `body`.
fn ownDataSpace(scratch: std.mem.Allocator, arena: std.mem.Allocator, page: CodePage, version: ?Version, id: i32, body: []const u8) error{OutOfMemory}!?DataSpace {
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    const space = try maps.decodeOwn(scratch, arena, id, body, version, &texts) orelse return null;
    for (texts.items) |t| t.* = .of(try text.toUtf8(arena, page, t.items()) orelse return null);
    return if (try reverses(scratch, maps.encode(scratch, page, version, &.{}, &space), body)) space else null;
}

/// DRAFT: The types `body`, a resource that names a type, holds of its own, its texts in `page`; null where it does not
/// hold them with the one it names last and alone in its list, or does not encode back to `body`.
fn ownTypeList(scratch: std.mem.Allocator, arena: std.mem.Allocator, page: CodePage, version: ?Version, body: []const u8) error{OutOfMemory}!?types.Read {
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    const read = try types.decode(scratch, arena, body, version, &texts, .own) orelse return null;
    if (read.types.len == 0 or read.top.len != 1 or read.top[0] != &read.types[read.types.len - 1]) return null;
    for (texts.items) |t| t.* = .of(try text.toUtf8(arena, page, t.items()) orelse return null);
    return if (try reverses(scratch, types.encode(scratch, page, version, read.types, read.top, .own), body)) read else null;
}

/// DRAFT: What `grammar` reads of `body` whole, its texts in `page`; null where it does not encode back to `body`.
fn decodeWhole(T: type, grammar: anytype, scratch: std.mem.Allocator, arena: std.mem.Allocator, page: CodePage, version: ?Version, body: []const u8) error{OutOfMemory}!?*const T {
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    var no_fixups: std.ArrayList(codec.Fixup) = .empty;
    const v = try codec.decode(T, grammar, scratch, arena, body, version, &texts, &no_fixups) orelse return null;
    if (no_fixups.items.len != 0) return null;
    for (texts.items) |t| t.* = .of(try text.toUtf8(arena, page, t.items()) orelse return null);
    return if (try reverses(scratch, codec.encode(grammar, scratch, page, version, v), body)) v else null;
}

/// DRAFT: The instance VIs of `held`, the VINS resources of an Express VI but its directory, by id: none unless their
/// ids count from 1, none has a name and each is a document.
fn instancesOf(arena: std.mem.Allocator, held: []const struct { i32, []const u8, ?Doc }) error{OutOfMemory}!Slice(Doc) {
    const all = try arena.alloc(Doc, held.len);
    for (held, all, 1..) |h, *d, id| {
        if (h[0] != id or h[1].len != 0) return .empty;
        d.* = h[2] orelse return .empty;
    }
    return .of(all);
}

/// DRAFT: Whether `emit` writes the directory of the instance VIs of `vi`: when it has any and `undecoded` holds no
/// VINS resource of the directory's id.
fn writesDirectory(vi: *const Vi, undecoded: []const Doc.Resource) bool {
    return vi.instances.len != 0 and !keeps(undecoded, instance, directory_id);
}

/// DRAFT: The VINS body of the directory of the instance VIs of `vi`: a word that counts them, then the name of each
/// in order of id, a Pascal string in a slot of 256 bytes filled with zeros.
fn writeDirectory(scratch: std.mem.Allocator, vi: *const Vi, page: CodePage) Doc.EmitError![]u8 {
    const out = try scratch.alloc(u8, 4 + slot_len * vi.instances.len);
    @memset(out, 0);
    std.mem.writeInt(u32, out[0..4], @intCast(vi.instances.len), .big);
    for (vi.instances.items(), 0..) |*d, k| {
        const name = try stored(scratch, page, if (d.vi()) |v| v.name.items() else "");
        if (name.len >= slot_len) return error.TooLarge;
        const slot = out[4 + slot_len * k ..][0..slot_len];
        slot[0] = @intCast(name.len);
        @memcpy(slot[1..][0..name.len], name);
    }
    return out;
}

/// DRAFT: Whether `body`, the directory of an LLB, lists `members` in order of id, each by its id and name and a
/// document by its kind, and sets what it lists of each.
fn readListings(scratch: std.mem.Allocator, arena: std.mem.Allocator, page: CodePage, members: []Llb.Member, body: []const u8) error{OutOfMemory}!bool {
    const all = try decodeWhole(Slice(layouts.Listed), layouts.directory, scratch, arena, page, null, body) orelse return false;
    if (all.len != members.len) return false;
    for (all.items(), members) |e, m| {
        if (e.id != m.id or !std.mem.eql(u8, e.name.items(), m.name.items())) return false;
        if (m.kind == .doc and !std.mem.eql(u8, &e.listing.kind, container.fourcc(m.as.doc.kind))) return false;
    }
    for (all.items(), members) |*e, *m| m.listing = &e.listing;
    return true;
}

/// DRAFT: The kind an LLB's directory lists of a file it holds that is not read as a document: what follows the file's
/// name after its last dot, as LabVIEW lists it.
// TODO: the kinds of the files that are not RSRC files are kept with them, not derived.

/// DRAFT: Whether `emit` writes the directory of the members of `llb`: when every member has a listing and
/// `undecoded` holds no ADir resource.
fn writesListings(llb: *const Llb, undecoded: []const Doc.Resource) bool {
    if (llb.members.len == 0) return false;
    for (llb.members.items()) |f| {
        if (f.listing == null) return false;
    }
    for (undecoded) |r| {
        if (is(r.tag, &llb_directory)) return false;
    }
    return true;
}

fn writeListings(scratch: std.mem.Allocator, llb: *const Llb, page: CodePage) Doc.EmitError![]u8 {
    const all = try scratch.alloc(layouts.Listed, llb.members.len);
    for (all, llb.members.items()) |*e, m| e.* = .{ .id = m.id, .name = m.name, .listing = m.listing.?.* };
    return codec.encode(layouts.directory, scratch, page, null, &Slice(layouts.Listed).of(all));
}

/// DRAFT: Whether the encoding `encoded` gives back `body` exactly.
fn reverses(scratch: std.mem.Allocator, encoded: Doc.EmitError![]u8, body: []const u8) error{OutOfMemory}!bool {
    const bytes = encoded catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else false;
    defer scratch.free(bytes);
    return std.mem.eql(u8, bytes, body);
}

/// DRAFT: The run of `top` that a DTHP body names: a half-word count, then, when it is not 0, the place of
/// the first of the run in `top`, counted from 1. Null when the body does not take that form.
/// DRAFT: The heap types that `read`, the types as read, and `body`, the DTHP resource, give before the code
/// page is known; empty when either is missing.
fn provisional(read: ?types.Read, body: ?[]const u8, form: types.Form) Slice(*const types.Type) {
    const t = read orelse return .empty;
    if (t.types.len == 0) return .empty;
    if (form == .own) return .of(t.top);
    return heapTypes(t.top, body orelse return .empty) orelse .empty;
}

/// DRAFT: Whether a file that `version` saved holds no type list resource and its heap type resource holds types
/// of its own: one of LabVIEW before 8.6.
fn ownTypes(version: ?Version) bool {
    const v = version orelse return false;
    return !v.atLeast(8, 6);
}

fn heapTypes(top: []const *const types.Type, body: []const u8) ?Slice(*const types.Type) {
    if (body.len == position_len) return if (std.mem.readInt(u16, body[0..2], .big) == 0) .of(top[0..0]) else null;
    if (body.len != 2 * position_len) return null;
    const n = std.mem.readInt(u16, body[0..2], .big);
    const first = std.mem.readInt(u16, body[2..4], .big);
    if (n == 0 or first == 0 or first - 1 + @as(usize, n) > top.len) return null;
    return .of(top[first - 1 ..][0..n]);
}

fn writeHeapTypes(scratch: std.mem.Allocator, vi: *const Vi) error{OutOfMemory}![]u8 {
    const run = vi.types.heap;
    const out = try scratch.alloc(u8, if (run.len == 0) position_len else 2 * position_len);
    std.mem.writeInt(u16, out[0..2], @intCast(run.len), .big);
    if (run.len != 0) std.mem.writeInt(u16, out[2..4], @intCast(place(vi, &run.items()[0]) + 1), .big);
    return out;
}

/// DRAFT: The place in the top types of `vi` of `entry`, one of them.
fn place(vi: *const Vi, entry: *const *const types.Type) usize {
    const at = (@intFromPtr(entry) - @intFromPtr(vi.types.top.ptr)) / @sizeOf(*const types.Type);
    assert(at < vi.types.top.len);
    return at;
}

/// DRAFT: Whether the decoded parts of `doc` hold the resource of `tag`, `id` and `name`.
fn holds(doc: *const Doc, tag: Tag, id: i32, name: []const u8) bool {
    if (icons.depthOf(tag)) |depth| {
        for (doc.icons.items()) |i| {
            if (i.depth == depth and i.id == id) return true;
        }
        return false;
    }
    return switch (doc.kind) {
        .vi, .control => viHolds(doc.as.vi, tag, id, name),
        .llb => llbHolds(doc.as.llb, tag, id, name),
        .menu => false,
    };
}

fn llbHolds(llb: *const Llb, tag: Tag, id: i32, name: []const u8) bool {
    inline for (about_members) |M| {
        if (is(tag, &M.t)) {
            for (llb.members.items()) |f| {
                if (f.id == id and @field(f, M.name) != null and std.mem.eql(u8, name, if (M.by_name) f.name.items() else "")) return true;
            }
        }
    }
    return false;
}

fn viHolds(vi: *const Vi, tag: Tag, id: i32, name: []const u8) bool {
    inline for (singles) |S| {
        if (is(tag, &S.t)) return S.set(vi) != null and id == S.at and std.mem.eql(u8, name, S.stored_name);
    }
    if (name.len != 0) return false;
    if (is(tag, &instance)) return id > 0 and id <= vi.instances.len;
    if (is(tag, &version_tag)) {
        for (vi.versions.items()) |s| {
            if (s.id == id) return true;
        }
        return false;
    }
    if (is(tag, &named_by)) return vi.settings != null and id == 0;
    if (is(tag, &type_list)) return vi.types.list.len != 0 and !ownTypes(vi.version()) and id == 0;
    if (is(tag, &heap_type_run)) return vi.types.list.len != 0 and id == 0;
    if (is(tag, &type_map) or is(tag, &data_space_values)) {
        for (vi.data_spaces.items()) |m| {
            if (m.id == id) return is(tag, &type_map) or m.values.len != 0;
        }
        return false;
    }
    inline for (type_refs) |t| {
        if (is(tag, &t.tag)) return memberOf(vi, t.field).* != null and id == 0;
    }
    inline for (link_lists) |t| {
        if (is(tag, &t.tag)) return memberOf(vi, t.field).* != null and id == 0;
    }
    if (is(tag, &libraries)) return vi.libraries.len != 0 and id == 0;
    inline for (manys) |M| {
        if (is(tag, &M.t)) {
            for (memberOf(vi, M.name).items()) |x| {
                if (x.id == id) return true;
            }
            return false;
        }
    }
    for (heaps, [_]?*const Heap{ vi.front_panel, vi.block_diagram }) |t, h| {
        if (is(tag, &t)) return h != null and id == 0;
    }
    return false;
}

pub fn emit(gpa: std.mem.Allocator, doc: *const Doc, form: Doc.Form) Doc.EmitError![]u8 {
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    var deflater: zlib.Deflater = .{};
    defer deflater.deinit();
    return emitFile(gpa, scratch.allocator(), &deflater, doc, form);
}

fn manyCount(vi: *const Vi) usize {
    var n: usize = 0;
    inline for (manys) |M| n += memberOf(vi, M.name).len;
    return n;
}

fn emitFile(gpa: std.mem.Allocator, scratch: std.mem.Allocator, deflater: *zlib.Deflater, doc: *const Doc, form: Doc.Form) Doc.EmitError![]u8 {
    const page = doc.code_page;
    var list: std.ArrayList(container.Resource) = try .initCapacity(scratch, doc.undecoded.len + doc.icons.len);
    for (doc.icons.items()) |*i| list.appendAssumeCapacity(.{ .tag = icons.tagOf(i.depth), .id = i.id, .name = try stored(scratch, page, i.name.items()), .body = try icons.encode(scratch, i) });
    var name: []const u8 = "";
    switch (doc.kind) {
        .vi, .control => {
            name = try stored(scratch, page, doc.as.vi.name.items());
            try emitVi(scratch, deflater, doc, page, name, form, &list);
        },
        .llb => try emitLlb(scratch, deflater, doc, page, form, &list),
        .menu => {},
    }
    try list.ensureUnusedCapacity(scratch, doc.undecoded.len);
    for (doc.undecoded.items()) |r| {
        const names_doc = doc.vi() != null and std.mem.eql(u8, &r.tag, &named_by);
        list.appendAssumeCapacity(.{ .tag = r.tag, .id = r.id, .name = if (names_doc) name else try stored(scratch, page, r.name.items()), .body = r.body.items() });
    }
    if (form == .stored) {
        const saved = doc.version();
        for (list.items) |*r| {
            if (compresses(r.tag, saved)) r.body = try deflater.deflate(scratch, r.body);
        }
    }
    assert(order(list.items));
    return container.write(gpa, doc.kind, list.items);
}

fn emitLlb(scratch: std.mem.Allocator, deflater: *zlib.Deflater, doc: *const Doc, page: CodePage, form: Doc.Form, list: *std.ArrayList(container.Resource)) Doc.EmitError!void {
    const llb = doc.as.llb;
    try list.ensureUnusedCapacity(scratch, 1 + (1 + about_members.len) * llb.members.len);
    if (writesListings(llb, doc.undecoded.items())) list.appendAssumeCapacity(.{ .tag = llb_directory, .id = directory_id, .name = "", .body = try writeListings(scratch, llb, page) });
    for (llb.members.items()) |*f| {
        const name = try stored(scratch, page, f.name.items());
        inline for (about_members) |M| {
            if (@field(f, M.name)) |v| list.appendAssumeCapacity(.{ .tag = M.t, .id = f.id, .name = if (M.by_name) name else "", .body = try codec.encode(M.g, scratch, page, null, v) });
        }
        list.appendAssumeCapacity(.{ .tag = member, .id = f.id, .name = name, .body = switch (f.kind) {
            .doc => try emitFile(scratch, scratch, deflater, f.as.doc, form),
            .file => f.as.file.items(),
        } });
    }
}

fn emitVi(scratch: std.mem.Allocator, deflater: *zlib.Deflater, doc: *const Doc, page: CodePage, name: []const u8, form: Doc.Form, list: *std.ArrayList(container.Resource)) Doc.EmitError!void {
    const vi = doc.as.vi;
    const version = vi.version();
    try list.ensureUnusedCapacity(scratch, vi.instances.len + vi.versions.len + 2 * vi.data_spaces.len + heaps.len + type_refs.len + link_lists.len + manyCount(vi) + singles.len + 7);
    if (vi.types.list.len != 0 and ownTypes(version)) {
        list.appendAssumeCapacity(.{ .tag = heap_type_run, .id = 0, .name = "", .body = try types.encode(scratch, page, version, vi.types.list.items(), vi.types.top.items(), .own) });
    } else if (vi.types.list.len != 0) {
        list.appendAssumeCapacity(.{ .tag = type_list, .id = 0, .name = "", .body = try types.encode(scratch, page, version, vi.types.list.items(), vi.types.top.items(), .list) });
        list.appendAssumeCapacity(.{ .tag = heap_type_run, .id = 0, .name = "", .body = try writeHeapTypes(scratch, vi) });
    }
    for (vi.data_spaces.items()) |*m| {
        list.appendAssumeCapacity(.{ .tag = type_map, .id = m.id, .name = "", .body = try maps.encode(scratch, page, version, vi.types.top.items(), m) });
        if (m.values.len != 0) list.appendAssumeCapacity(.{ .tag = data_space_values, .id = m.id, .name = "", .body = try codec.encodeIn(maps.values, .{ .gpa = scratch, .page = page, .version = version, .named_variants = vi.types.top.items() }, m) });
    }
    inline for (type_refs) |t| {
        if (memberOf(vi, t.field).*) |entry| {
            const own: Slice(types.Type) = if (t.own) |o| memberOf(vi, o).* else .empty;
            const b = if (own.len != 0) try types.encode(scratch, page, version, own.items(), &.{entry.*}, .own) else try scratch.alloc(u8, position_len);
            if (own.len == 0) std.mem.writeInt(u16, b[0..position_len], @intCast(place(vi, entry) + 1), .big);
            list.appendAssumeCapacity(.{ .tag = t.tag, .id = 0, .name = "", .body = b });
        }
    }
    inline for (link_lists) |t| {
        if (memberOf(vi, t.field).*) |l| {
            list.appendAssumeCapacity(.{ .tag = t.tag, .id = 0, .name = "", .body = try writeList(scratch, vi, doc.kind, page, t, l.*) });
        }
    }
    inline for (manys) |M| {
        for (memberOf(vi, M.name).items()) |*x| list.appendAssumeCapacity(.{ .tag = M.t, .id = x.id, .name = "", .body = try codec.encode(M.g, scratch, page, version, x) });
    }
    inline for (singles) |S| {
        if (S.set(vi)) |v| list.appendAssumeCapacity(.{ .tag = S.t, .id = S.at, .name = S.stored_name, .body = try codec.encode(S.g, scratch, page, version, v) });
    }
    if (writesMaxOid(vi, doc.undecoded.items())) list.appendAssumeCapacity(.{ .tag = max_oid, .id = 0, .name = "", .body = try writeMaxOid(scratch, vi) });
    if (writesDirectory(vi, doc.undecoded.items())) list.appendAssumeCapacity(.{ .tag = instance, .id = directory_id, .name = "", .body = try writeDirectory(scratch, vi, page) });
    if (vi.libraries.len != 0) list.appendAssumeCapacity(.{ .tag = libraries, .id = 0, .name = "", .body = try codec.encode(libraryNames, scratch, page, version, &vi.libraries) });
    for (heaps, [_]?*const Heap{ vi.front_panel, vi.block_diagram }) |t, h| {
        if (h) |present| list.appendAssumeCapacity(.{ .tag = t, .id = 0, .name = "", .body = try heap.encode(scratch, page, vi.types.heap, version, present) });
    }
    for (vi.versions.items()) |*v| list.appendAssumeCapacity(.{ .tag = version_tag, .id = v.id, .name = "", .body = try declared.writeStamp(scratch, v, vi.region, page) });
    if (vi.settings) |s| list.appendAssumeCapacity(.{ .tag = named_by, .id = 0, .name = name, .body = try declared.writeSettings(scratch, s, vi.region) });
    for (vi.instances.items(), 1..) |*d, id| list.appendAssumeCapacity(.{ .tag = instance, .id = @intCast(id), .name = "", .body = try emitFile(scratch, scratch, deflater, d, form) });
}

/// DRAFT: What `emit` writes in the inflated form for the document of `bytes`, read as `source` says, computed without decoding
/// a body: the file with its resources in ascending order of tag, then id, every compressed body
/// inflated, and every file it holds normalized the same way.
pub fn normalized(gpa: std.mem.Allocator, bytes: []const u8, source: Doc.Source) (Doc.ParseError || error{TooLarge})![]u8 {
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    var inflater: zlib.Inflater = .{};
    defer inflater.deinit();
    return normalizedFile(gpa, scratch.allocator(), &inflater, try rsrcFile(bytes, source), 0);
}

fn normalizedFile(gpa: std.mem.Allocator, scratch: std.mem.Allocator, inflater: *zlib.Inflater, file: []const u8, depth: u32) (container.Error || error{TooLarge})![]u8 {
    const contents = try container.read(scratch, file);
    if (!order(contents.resources)) return error.Damaged;
    for (contents.resources) |*r| {
        r.body = try inflater.inflate(scratch, r.body) orelse r.body;
        if (holdsFile(r.tag) and depth < max_depth) r.body = normalizedFile(scratch, scratch, inflater, r.body, depth + 1) catch |e| switch (e) {
            error.OutOfMemory, error.TooLarge => return e,
            error.NotRsrc, error.Damaged, error.Unsupported => r.body,
        };
    }
    return container.write(gpa, contents.kind, contents.resources);
}

test normalized {
    const gpa = std.testing.allocator;
    var deflater: zlib.Deflater = .{};
    defer deflater.deinit();
    const diagram = try deflater.deflate(gpa, "a block diagram");
    defer gpa.free(diagram);
    const file = try container.write(gpa, .vi, &.{
        .{ .tag = "LVSR".*, .id = 0, .name = "a.vi", .body = "" },
        .{ .tag = "BDHb".*, .id = 0, .name = "", .body = diagram },
    });
    defer gpa.free(file);
    const want = try container.write(gpa, .vi, &.{
        .{ .tag = "BDHb".*, .id = 0, .name = "", .body = "a block diagram" },
        .{ .tag = "LVSR".*, .id = 0, .name = "a.vi", .body = "" },
    });
    defer gpa.free(want);

    const got = try normalized(gpa, file, .rsrc);
    defer gpa.free(got);

    try std.testing.expectEqualSlices(u8, want, got);

    const twice = try container.write(gpa, .vi, &.{
        .{ .tag = "LVSR".*, .id = 0, .name = "", .body = "" },
        .{ .tag = "LVSR".*, .id = 0, .name = "", .body = "" },
    });
    defer gpa.free(twice);

    try std.testing.expectError(error.Damaged, normalized(gpa, twice, .rsrc));
}
