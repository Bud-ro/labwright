//! DRAFT: The model of a LabVIEW file, which `Doc.parse` fills and `Doc.emit` writes from. Every type is
//! laid out for C.

const container = @import("../rsrc/container.zig");
const resources = @import("../rsrc/resources.zig");
const Slice = @import("slice.zig").Slice;
const std = @import("std");

/// DRAFT: A LabVIEW file: what kind of file it is, its name, the files it holds and the resources the
/// library does not decode yet. A `Doc` that `parse` gives lives, with everything it reaches, until
/// `deinit`; nothing in it moves or changes before then.
pub const Doc = extern struct {
    /// DRAFT: what kind of file it is
    kind: Kind,
    // TODO: UTF-8 once the file's code page is decoded; until then the bytes the file stores.
    /// DRAFT: the name the file gives itself; empty when it gives none
    name: Slice(u8),
    /// DRAFT: the files of an LLB, ascending by id
    members: Slice(File),
    /// DRAFT: the instance VIs of an Express VI, ascending by id
    instances: Slice(File),
    /// DRAFT: the resources the library does not decode yet, ascending by tag, then by id
    undecoded: Slice(Resource),

    /// DRAFT: What kind of file a document is.
    pub const Kind = enum(u32) {
        /// DRAFT: a VI (.vi, .vit, .vim)
        vi,
        /// DRAFT: a custom control (.ctl, .ctt)
        control,
        /// DRAFT: an LLB, a file of files (.llb)
        llb,
        /// DRAFT: a menu (.mnu)
        menu,
    };

    /// DRAFT: How `emit` writes the resources LabVIEW stores compressed.
    pub const Form = enum(u32) {
        /// DRAFT: inflated, as `lw.normalized` writes them
        inflated,
        /// DRAFT: compressed, as LabVIEW stores them
        stored,
    };

    /// DRAFT: Why `parse` fails: `error.NotRsrc` for bytes that are neither an RSRC file nor a PNG image,
    /// `error.NoFileInside` for a PNG image that carries no file, `error.Damaged` for a file whose
    /// container breaks its own lengths and offsets or holds two resources of one tag and id, and
    /// `error.Unsupported` for a header that names a kind, format or creator the library does not know.
    pub const ParseError = error{ NotRsrc, NoFileInside, Damaged, Unsupported, OutOfMemory };

    /// DRAFT: Why `emit` fails: `error.TooLarge` when the file would pass 4 GiB.
    pub const EmitError = error{ OutOfMemory, TooLarge };

    const Owner = struct { arena: std.heap.ArenaAllocator, doc: Doc };

    /// DRAFT: Parses an RSRC file, or the one a PNG image carries, into a new document that keeps no
    /// reference to `bytes`. Everything the document reaches is allocated with `gpa` in one arena, which
    /// `deinit` frees whole.
    pub fn parse(gpa: std.mem.Allocator, bytes: []const u8) ParseError!*Doc {
        var arena: std.heap.ArenaAllocator = .init(gpa);
        errdefer arena.deinit();
        const owner = try arena.allocator().create(Owner);
        owner.doc = try resources.parse(arena.allocator(), bytes);
        owner.arena = arena;
        return &owner.doc;
    }

    test parse {
        const gpa = std.testing.allocator;
        const vi = try container.write(gpa, .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "a.vi", .body = "abc" }});
        defer gpa.free(vi);
        const doc = try parse(gpa, vi);
        defer doc.deinit();
        try std.testing.expectEqual(Kind.vi, doc.kind);
        try std.testing.expectEqualStrings("a.vi", doc.name.items());
        try std.testing.expectEqualStrings("LVSR", &doc.undecoded.items()[0].tag);
        try std.testing.expectEqualStrings("", doc.undecoded.items()[0].name.items());
        try std.testing.expectEqualStrings("abc", doc.undecoded.items()[0].body.items());
    }

    /// DRAFT: Frees a document that `parse` gave, with everything it reaches. Nothing may use the document
    /// during or after the call, and a document reached through another is freed only with that one.
    pub fn deinit(doc: *Doc) void {
        const owner: *Owner = @alignCast(@fieldParentPtr("doc", doc));
        owner.arena.deinit();
    }

    /// DRAFT: The RSRC file of the document, allocated with `gpa`, which the caller frees. Every length,
    /// count, offset and pad byte is computed, the resources are in ascending order of tag, then id, and
    /// the documents it holds are written the same way.
    pub fn emit(doc: *const Doc, gpa: std.mem.Allocator, form: Form) EmitError![]u8 {
        return resources.emit(gpa, doc, form);
    }

    test emit {
        const gpa = std.testing.allocator;
        const member = try container.write(gpa, .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "member.vi", .body = "" }});
        defer gpa.free(member);
        const llb = try container.write(gpa, .llb, &.{
            .{ .tag = "UCRF".*, .id = 2, .name = "member.vi", .body = member },
            .{ .tag = "BDHb".*, .id = 0, .name = "", .body = "a block diagram" },
        });
        defer gpa.free(llb);
        const doc = try parse(gpa, llb);
        defer doc.deinit();
        try std.testing.expectEqualStrings("member.vi", doc.members.items()[0].doc.name.items());
        const inflated = try doc.emit(gpa, .inflated);
        defer gpa.free(inflated);
        const stored = try doc.emit(gpa, .stored);
        defer gpa.free(stored);
        try std.testing.expect(stored.len != inflated.len);
        const again = try parse(gpa, stored);
        defer again.deinit();
        const inflated_again = try again.emit(gpa, .inflated);
        defer gpa.free(inflated_again);
        try std.testing.expectEqualSlices(u8, inflated, inflated_again);
    }
};

/// DRAFT: A whole file that a document holds.
pub const File = extern struct {
    /// DRAFT: the id that ties the file to the other resources about it
    id: i32,
    // TODO: UTF-8 once the file's code page is decoded; until then the bytes the file stores.
    /// DRAFT: its name; empty when it has none
    name: Slice(u8),
    doc: Doc,
};

/// DRAFT: A resource the library does not decode yet, whole: its tag, its id, its name and its body,
/// inflated when the file stored it compressed.
pub const Resource = extern struct {
    tag: [4]u8,
    id: i32,
    /// DRAFT: the bytes the file stores; empty when it has no name
    name: Slice(u8),
    body: Slice(u8),
};
