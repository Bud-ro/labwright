//! DRAFT: What each resource of a file is to a `Doc`, by its tag, and the moves between files and
//! documents: `parse`, `emit` and `normalized`. This is the one file that names tags.

const std = @import("std");

const assert = @import("../assert.zig").assert;
const container = @import("container.zig");
const heap = @import("heap.zig");
const model = @import("../model/document.zig");
const png = @import("png.zig");
const zlib = @import("zlib.zig");
const Doc = model.Doc;
const Heap = @import("../model/tree.zig").Heap;

const Tag = [4]u8;

const named_by: Tag = "LVSR".*;
const member: Tag = "UCRF".*;
const instance: Tag = "VINS".*;
const heaps = [_]Tag{ "FPHb".*, "BDHb".* };
// TODO: LabVIEW stores TM80 compressed only from 10.0 on, and DFDS and VICD uncompressed in 7.0; telling
// those apart needs the version the vers resource holds.
const compressed = [_]Tag{ "BDHb".*, "BDHc".*, "DFDS".*, "FPHb".*, "FPHc".*, "GCDI".*, "TM80".*, "VCTP".*, "VICD".* };
const max_depth = 8;

/// DRAFT: Whether the stored form of `emit` compresses the resources of `tag`.
pub fn compresses(tag: Tag) bool {
    for (compressed) |t| {
        if (std.mem.eql(u8, &t, &tag)) return true;
    }
    return false;
}

fn holdsFile(tag: Tag) bool {
    return std.mem.eql(u8, &tag, &member) or std.mem.eql(u8, &tag, &instance);
}

fn rsrcFile(bytes: []const u8) Doc.ParseError![]const u8 {
    return if (std.mem.startsWith(u8, bytes, png.signature)) png.file(bytes) else bytes;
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

pub fn parse(arena: std.mem.Allocator, bytes: []const u8) Doc.ParseError!Doc {
    var inflater: zlib.Inflater = .{};
    defer inflater.deinit();
    return parseFile(arena, &inflater, try rsrcFile(bytes), 0);
}

fn parseFile(arena: std.mem.Allocator, inflater: *zlib.Inflater, file: []const u8, depth: u32) container.Error!Doc {
    const contents = try container.read(arena, file);
    if (!order(contents.resources)) return error.Damaged;
    var undecoded: std.ArrayList(model.Resource) = try .initCapacity(arena, contents.resources.len);
    var members: std.ArrayList(model.File) = .empty;
    var instances: std.ArrayList(model.File) = .empty;
    var name: []const u8 = "";
    var heap_bodies: [heaps.len]?[]const u8 = @splat(null);
    for (contents.resources) |r| {
        const inflated = try inflater.inflate(arena, r.body);
        const body = inflated orelse r.body;
        const held: ?Doc = if (holdsFile(r.tag) and depth < max_depth) parseFile(arena, inflater, body, depth + 1) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.NotRsrc, error.Damaged, error.Unsupported => null,
        } else null;
        if (held) |doc| {
            const files = if (std.mem.eql(u8, &r.tag, &member)) &members else &instances;
            try files.append(arena, .{ .id = r.id, .name = .of(try arena.dupe(u8, r.name)), .doc = doc });
            continue;
        }
        const names_doc = std.mem.eql(u8, &r.tag, &named_by);
        if (names_doc) name = try arena.dupe(u8, r.name);
        const owned = inflated orelse try arena.dupe(u8, r.body);
        for (heaps, &heap_bodies) |t, *b| {
            if (std.mem.eql(u8, &r.tag, &t) and r.id == 0 and r.name.len == 0) b.* = owned;
        }
        undecoded.appendAssumeCapacity(.{ .tag = r.tag, .id = r.id, .name = .of(if (names_doc) "" else try arena.dupe(u8, r.name)), .body = .of(owned) });
    }
    const decoded = try heap.decode(heaps.len, arena, heap_bodies);
    var kept: usize = 0;
    for (undecoded.items) |r| {
        const k = for (heaps, 0..) |t, k| {
            if (std.mem.eql(u8, &r.tag, &t) and r.id == 0 and r.name.len == 0) break k;
        } else null;
        if (k != null and decoded[k.?] != null) continue;
        undecoded.items[kept] = r;
        kept += 1;
    }
    undecoded.shrinkRetainingCapacity(kept);
    return .{
        .kind = contents.kind,
        .name = .of(name),
        .front_panel = decoded[0],
        .block_diagram = decoded[1],
        .members = .of(members.items),
        .instances = .of(instances.items),
        .undecoded = .of(undecoded.items),
    };
}

pub fn emit(gpa: std.mem.Allocator, doc: *const Doc, form: Doc.Form) Doc.EmitError![]u8 {
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    var deflater: zlib.Deflater = .{};
    defer deflater.deinit();
    return emitFile(gpa, scratch.allocator(), &deflater, doc, form);
}

fn emitFile(gpa: std.mem.Allocator, scratch: std.mem.Allocator, deflater: *zlib.Deflater, doc: *const Doc, form: Doc.Form) Doc.EmitError![]u8 {
    var list: std.ArrayList(container.Resource) = try .initCapacity(scratch, doc.undecoded.len + doc.members.len + doc.instances.len + heaps.len);
    for (heaps, [_]?*const Heap{ doc.front_panel, doc.block_diagram }) |t, h| {
        if (h) |present| list.appendAssumeCapacity(.{ .tag = t, .id = 0, .name = "", .body = try heap.encode(scratch, present) });
    }
    var named = doc.name.len == 0;
    for (doc.undecoded.items()) |r| {
        const names_doc = std.mem.eql(u8, &r.tag, &named_by);
        named = named or names_doc;
        list.appendAssumeCapacity(.{ .tag = r.tag, .id = r.id, .name = if (names_doc) doc.name.items() else r.name.items(), .body = r.body.items() });
    }
    assert(named);
    for ([_]struct { Tag, []const model.File }{ .{ member, doc.members.items() }, .{ instance, doc.instances.items() } }) |held| {
        for (held[1]) |*f| list.appendAssumeCapacity(.{ .tag = held[0], .id = f.id, .name = f.name.items(), .body = try emitFile(scratch, scratch, deflater, &f.doc, form) });
    }
    if (form == .stored) {
        for (list.items) |*r| {
            if (compresses(r.tag)) r.body = try deflater.deflate(scratch, r.body);
        }
    }
    assert(order(list.items));
    return container.write(gpa, doc.kind, list.items);
}

/// DRAFT: What `emit` writes in the inflated form for the document of `bytes`, computed without decoding
/// a body: the file with its resources in ascending order of tag, then id, every compressed body
/// inflated, and every file it holds normalized the same way.
pub fn normalized(gpa: std.mem.Allocator, bytes: []const u8) (Doc.ParseError || error{TooLarge})![]u8 {
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    var inflater: zlib.Inflater = .{};
    defer inflater.deinit();
    return normalizedFile(gpa, scratch.allocator(), &inflater, try rsrcFile(bytes), 0);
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

    const got = try normalized(gpa, file);
    defer gpa.free(got);

    try std.testing.expectEqualSlices(u8, want, got);

    const twice = try container.write(gpa, .vi, &.{
        .{ .tag = "LVSR".*, .id = 0, .name = "", .body = "" },
        .{ .tag = "LVSR".*, .id = 0, .name = "", .body = "" },
    });
    defer gpa.free(twice);

    try std.testing.expectError(error.Damaged, normalized(gpa, twice));
}
