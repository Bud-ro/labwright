//! DRAFT: The values LabVIEW flattens outside an RSRC file, as the properties of a project file hold them: a
//! variant, a type pool and a target, each read by the grammar that reads it inside a file. Their texts convert
//! from the code page they establish, as those of a file saved by LabVIEW in English do, and a value parses only
//! where it writes back to the same bytes.

const std = @import("std");

const codec = @import("codec.zig");
const flat = @import("flat.zig");
const Flattened = @import("../model/types.zig").Flattened;
const links = @import("links.zig");
const Slice = @import("../model/slice.zig").Slice;
const Target = @import("../model/links.zig").Target;
const text = @import("text.zig");
const type_list = @import("types.zig");
const Variant = @import("../model/types.zig").Variant;
const Version = @import("../model/versions.zig").Version;

/// DRAFT: The value of `kind` that `bytes` hold whole, a type pool in the layout of `version` or, where it is null,
/// of the newest, allocated with `arena`, working memory with `gpa`. A variant whose value does not read whole or
/// does not write back holds the bytes of its value where it has no attributes.
pub fn parse(gpa: std.mem.Allocator, arena: std.mem.Allocator, bytes: []const u8, kind: Flattened.Kind, version: ?Version) Flattened.ParseError!Flattened {
    var texts: std.ArrayList(*Slice(u8)) = .empty;
    defer texts.deinit(gpa);
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    defer fixups.deinit(gpa);
    const reader: codec.Reader = .{ .gpa = gpa, .arena = arena, .body = bytes, .version = null, .texts = &texts, .fixups = &fixups };
    switch (kind) {
        .variant => inline for (.{ wholeVariant, flat.heldBytes }) |grammar| {
            texts.clearRetainingCapacity();
            if (try codec.decodeIn(Variant, grammar, reader)) |v| {
                const page = try settle(arena, texts.items);
                if (try backTo(gpa, bytes, .{ .kind = .variant, .code_page = page, .as = .{ .variant = v.* } })) |f| return f;
            }
        },
        .type_pool => if (try type_list.decode(gpa, arena, bytes, version, &texts, .list)) |read| {
            const page = try settle(arena, texts.items);
            var kept: ?*const Version = null;
            if (version) |v| kept = &(try arena.dupe(Version, &.{v}))[0];
            const pool: Flattened.TypePool = .{ .version = kept, .types = .of(read.types), .top = .of(read.top) };
            if (try backTo(gpa, bytes, .{ .kind = .type_pool, .code_page = page, .as = .{ .type_pool = pool } })) |f| return f;
        },
        .target => if (try codec.decodeIn(Target, links.paddedTarget, reader)) |t| {
            const page = try settle(arena, texts.items);
            if (try backTo(gpa, bytes, .{ .kind = .target, .code_page = page, .as = .{ .target = t.* } })) |f| return f;
        },
    }
    return error.NotFlattened;
}

/// DRAFT: The bytes of `f`, allocated with `gpa`.
pub fn emit(gpa: std.mem.Allocator, f: *const Flattened) Flattened.EmitError![]u8 {
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    const s = scratch.allocator();
    const writer: codec.Writer = .{ .gpa = s, .page = f.code_page, .version = null };
    return gpa.dupe(u8, try switch (f.kind) {
        .variant => if (f.as.variant.value.kind == .typed) codec.encodeIn(flat.heldBytes, writer, &f.as.variant) else codec.encodeIn(wholeVariant, writer, &f.as.variant),
        .type_pool => type_list.encode(s, f.code_page, if (f.as.type_pool.version) |v| v.* else null, f.as.type_pool.types.items(), f.as.type_pool.top.items(), .list),
        .target => codec.encodeIn(links.paddedTarget, writer, &f.as.target),
    });
}

fn wholeVariant(c: anytype, v: *Variant) @TypeOf(c.*).Error!void {
    try flat.variant(c, v, 0);
}

/// DRAFT: The code page `texts` establish, each text converted to UTF-8 in place, allocated with `arena`.
fn settle(arena: std.mem.Allocator, texts: []const *Slice(u8)) error{OutOfMemory}!text.CodePage {
    const page = try text.choose(.us, texts);
    for (texts) |t| t.* = .of((try text.toUtf8(arena, page, t.items())).?);
    return page;
}

/// DRAFT: `f` where it writes back to `bytes`, else null.
fn backTo(gpa: std.mem.Allocator, bytes: []const u8, f: Flattened) error{OutOfMemory}!?Flattened {
    const back = emit(gpa, &f) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else null;
    defer gpa.free(back);
    return if (std.mem.eql(u8, back, bytes)) f else null;
}

const v20: Version = .{ .major = 20, .minor = 0, .patch = 0, .stage = .release, .build = 0 };

test parse {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const head = "\x20\x00\x80\x00" ++ "\x00\x00\x00\x02" ++ "\x00\x05\x00\x05\x00" ++ "\x00\x0c\x00\x40\x00\x01\xff\xff\xff\xff\x00\x00" ++ "\x00\x01\x00\x01";
    const bytes = head ++ "\x00\x00\x00\x04RSRC" ++ "\x00\x00\x00\x00";
    const short = head ++ "\x00\x00\x00\x03RSRC" ++ "\x00\x00\x00\x00";

    const array = try parse(std.testing.allocator, a, bytes, .variant, v20);
    const held = try parse(std.testing.allocator, a, short, .variant, v20);

    const v = array.as.variant;
    try std.testing.expectEqual(20, v.version.major);
    try std.testing.expectEqual(&v.types.items()[1], v.type.?);
    try std.testing.expectEqualStrings("RSRC", v.value.as.array.numbers.items());
    try std.testing.expectEqualSlices(u8, bytes, try array.emit(a));
    try std.testing.expectEqualSlices(u8, "\x00\x00\x00\x03RSRC", held.as.variant.value.as.typed.items());
    try std.testing.expectEqualSlices(u8, short, try held.emit(a));
    try std.testing.expectError(error.NotFlattened, parse(std.testing.allocator, a, bytes[0..20], .variant, v20));
    try std.testing.expectError(error.NotFlattened, parse(std.testing.allocator, a, head ++ "\x00\x00\x00\x03RSRC" ++ "\x00\x00\x00\x01", .variant, v20));

    const pool = "\x00\x00\x00\x01" ++ "\x00\x0a\x40\x30\xff\xff\xff\xff\x01s" ++ "\x00\x01\x00\x00";
    const types = try parse(std.testing.allocator, a, pool, .type_pool, v20);

    try std.testing.expectEqualStrings("s", types.as.type_pool.types.items()[0].label.items());
    try std.testing.expectEqual(&types.as.type_pool.types.items()[0], types.as.type_pool.top.items()[0]);
    try std.testing.expectEqualSlices(u8, pool, try types.emit(a));
    try std.testing.expectEqual(20, types.as.type_pool.version.?.major);
    try std.testing.expectEqual(null, (try parse(std.testing.allocator, a, pool, .type_pool, null)).as.type_pool.version);
    try std.testing.expectError(error.NotFlattened, parse(std.testing.allocator, a, pool ++ "\x00", .type_pool, v20));

    const link = "\x00\x00\x00\x01\x0aB\xe9.lvclass\x00" ++ "PTH0\x00\x00\x00\x10\x00\x01\x00\x02\x01B\x09B.lvclass";
    const target = try parse(std.testing.allocator, a, link, .target, v20);

    try std.testing.expectEqualStrings("B\xc3\xa9.lvclass", target.as.target.name.items()[0].items());
    try std.testing.expectEqual(.windows_1252, target.code_page);
    try std.testing.expectEqual(2, target.as.target.path.components.len);
    try std.testing.expectEqualSlices(u8, link, try target.emit(a));
}
