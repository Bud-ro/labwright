//! DRAFT: The model of a LabVIEW file, which `Doc.parse` fills and `Doc.emit` writes from: the file, and what a VI
//! or a control and an LLB hold. Every type is laid out for C.

const std = @import("std");

const Bytes = @import("slice.zig").Bytes;
const container = @import("../rsrc/container.zig");
const DataSpace = @import("types.zig").DataSpace;
const Icon = @import("pictures.zig").Icon;
const Image = @import("pictures.zig").Image;
const info = @import("info.zig");
const Link = @import("links.zig").Link;
const Metafile = @import("pictures.zig").Metafile;
const Object = @import("tree.zig").Object;
const Paint = @import("geometry.zig").Paint;
const Path = @import("links.zig").Path;
const Picture = @import("pictures.zig").Picture;
const resources = @import("../rsrc/resources.zig");
const Slice = @import("slice.zig").Slice;
const Snippet = @import("pictures.zig").Snippet;
const Type = @import("types.zig").Type;
const versions = @import("versions.zig");

/// DRAFT: A LabVIEW file: its kind, its icons, what a file of its kind holds and the resources the library does
/// not decode yet.
pub const Doc = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Doc){.snippet};

    kind: Kind,
    /// DRAFT: the code page of the file's texts
    code_page: versions.CodePage,
    /// DRAFT: ascending by depth, then by id
    icons: Slice(Icon),
    /// DRAFT: the member `kind` names: `vi` of a VI or a control, `llb` of an LLB; of a menu, of which the library
    /// decodes nothing but the icons, a null pointer
    as: extern union {
        vi: *const Vi,
        llb: *const Llb,
    },
    /// DRAFT: ascending by tag, then by id
    undecoded: Slice(Resource),
    /// DRAFT: of a document read from a VI snippet, its picture; null for one read from an RSRC file
    snippet: ?*const Snippet = null,

    /// DRAFT: A resource the library does not decode yet, whole, its body inflated when the file stored it
    /// compressed.
    pub const Resource = extern struct {
        tag: [4]u8,
        id: i32,
        /// DRAFT: empty when it has none
        name: Slice(u8),
        body: Bytes,
    };

    pub const Kind = enum(u32) {
        /// DRAFT: .vi, .vit, .vim
        vi,
        /// DRAFT: .ctl, .ctt
        control,
        llb,
        /// DRAFT: .mnu
        menu,
    };

    /// DRAFT: The VI of a VI or a control, else null.
    pub fn vi(doc: *const Doc) ?*const Vi {
        return switch (doc.kind) {
            .vi, .control => doc.as.vi,
            .llb, .menu => null,
        };
    }

    /// DRAFT: How `emit` writes the resources LabVIEW stores compressed.
    pub const Form = enum(u32) {
        /// DRAFT: as `lw.normalized` writes them
        inflated,
        /// DRAFT: compressed, as LabVIEW stores them
        stored,
    };

    /// DRAFT: What the bytes `parse` reads are.
    pub const Source = enum(u32) {
        /// DRAFT: an RSRC file
        rsrc,
        /// DRAFT: a VI snippet: a PNG file that carries an RSRC file in its niVI chunk
        snippet,
    };

    /// DRAFT: Why `parse` fails: `error.NotRsrc` for bytes that hold no RSRC file where their `Source` says,
    /// `error.Damaged` for a file whose container breaks its own lengths and offsets or holds two resources of
    /// one tag and id, or a snippet whose chunk breaks its length or its CRC, and `error.Unsupported` for a header
    /// that names a kind, format or creator the library does not know.
    pub const ParseError = error{ NotRsrc, Damaged, Unsupported, OutOfMemory };

    /// DRAFT: Why `emit` fails: `error.TooLarge` when the file would pass 4 GiB, `error.NotInCodePage` when a
    /// text holds a character the document's code page has no code for.
    pub const EmitError = error{ OutOfMemory, TooLarge, NotInCodePage };

    /// DRAFT: Parses the RSRC file `bytes` are or carry, as `source` says. Everything the document reaches is
    /// allocated in `arena`, which the caller frees whole, and nothing refers to `bytes`. What the parse
    /// works with is allocated with `gpa` and freed before it returns.
    pub fn parse(gpa: std.mem.Allocator, arena: std.mem.Allocator, bytes: []const u8, source: Source) ParseError!Doc {
        return resources.parse(gpa, arena, bytes, source);
    }

    test parse {
        var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
        defer arena.deinit();
        const file = try container.write(arena.allocator(), .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "a.vi", .body = "abc" }});

        const doc = try parse(std.testing.allocator, arena.allocator(), file, .rsrc);

        try std.testing.expectEqual(Kind.vi, doc.kind);
        try std.testing.expectEqualStrings("a.vi", doc.vi().?.name.items());
        try std.testing.expectEqualStrings("LVSR", &doc.undecoded.items()[0].tag);
        try std.testing.expectEqualStrings("", doc.undecoded.items()[0].name.items());
        try std.testing.expectEqualStrings("abc", doc.undecoded.items()[0].body.items());
    }

    /// DRAFT: The RSRC file of the document, allocated with `gpa`, which the caller frees. Every length,
    /// count, offset and pad byte is computed, the resources are in ascending order of tag, then id, and
    /// the documents it holds are written the same way.
    pub fn emit(doc: *const Doc, gpa: std.mem.Allocator, form: Form) EmitError![]u8 {
        return resources.emit(gpa, doc, form);
    }

    test emit {
        var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const member = try container.write(a, .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "member.vi", .body = "" }});
        const llb = try container.write(a, .llb, &.{
            .{ .tag = "UCRF".*, .id = 2, .name = "member.vi", .body = member },
            .{ .tag = "BDHb".*, .id = 0, .name = "", .body = "a block diagram" },
        });
        const doc = try parse(std.testing.allocator, a, llb, .rsrc);

        const inflated = try doc.emit(a, .inflated);
        const stored = try doc.emit(a, .stored);
        const again = try parse(std.testing.allocator, a, stored, .rsrc);

        try std.testing.expectEqualStrings("member.vi", doc.as.llb.members.items()[0].as.doc.vi().?.name.items());
        try std.testing.expect(stored.len != inflated.len);
        try std.testing.expectEqualSlices(u8, inflated, try again.emit(a, .inflated));
    }
};

/// DRAFT: A VI or a control: its name, the versions that saved it, its types, front panel, block diagram and data
/// space, and what LabVIEW keeps beside them.
pub const Vi = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Vi){ .version, .written_by_10_or_later };

    /// DRAFT: the name the settings resource (LVSR) carries, in UTF-8 like every text of the model; empty when it
    /// carries none
    name: Slice(u8) = .empty,
    /// DRAFT: the language of the LabVIEW that saved the file
    region: versions.Region = .us,
    /// DRAFT: the versions the file records, ascending by id; that of id 4 saved the file
    versions: Slice(versions.Stamp) = .empty,
    /// DRAFT: the version of LabVIEW that saved the file, that of the stamp of id `saved_by`; null when the file
    /// records none
    version: ?*const versions.Version = null,
    /// DRAFT: whether LabVIEW 10.0 or later wrote the file: one of 10.0 or later, or one of an earlier version that
    /// records the stamp of id `written_by_10_stamp`, which LabVIEW 10.0 or later saved for that version
    written_by_10_or_later: bool = false,
    settings: versions.Settings = std.mem.zeroes(versions.Settings),
    types: Types = .{},
    /// DRAFT: ascending by id
    data_spaces: Slice(DataSpace) = .empty,
    heap_form: HeapForm = .whole,
    front_panel: Panel = .{},
    block_diagram: Diagram = .{},
    fonts: info.Fonts = std.mem.zeroes(info.Fonts),
    history: info.History = std.mem.zeroes(info.History),
    /// DRAFT: the VI's description, which the Context Help window shows
    description: Slice(u8) = .empty,
    help: Help = .{},
    /// DRAFT: the file of the VI's own run-time menu; null when it has none
    run_time_menu: ?*const Path = null,
    /// DRAFT: ascending by id
    compiled_code: Slice(info.Code) = .empty,
    /// DRAFT: ascending by id
    pictures: Slice(Picture) = .empty,
    /// DRAFT: ascending by id
    images: Slice(Image) = .empty,
    /// DRAFT: ascending by id
    metafiles: Slice(Metafile) = .empty,
    // TODO: the digests are not decoded; the first is the MD5 digest of no bytes in most files.
    /// DRAFT: the digests of the password of the block diagram
    password_digests: Slice([16]u8) = .empty,
    // TODO: a file of one version may store an empty list or none; what tells them apart is not known.
    /// DRAFT: the conditional compilation symbols and their values when the VI was saved; null when the file stores
    /// no list of them
    symbols: ?*const Slice(info.Symbol) = null,
    /// DRAFT: the page setup for printing the VI; null when the VI keeps none of its own
    page_setup: ?*const info.PageSetup = null,
    /// DRAFT: the named values the VI keeps, in the order the file stores them
    tags: Slice(info.NamedValue) = .empty,
    /// DRAFT: of a polymorphic VI, its instances in the order its selector and menu list them
    polymorphic_instances: Slice(info.PolymorphicInstance) = .empty,
    /// DRAFT: the LabVIEW libraries that own the VI, outermost first
    libraries: Slice(Slice(u8)) = .empty,
    /// DRAFT: what the VI as a whole links to
    links: Slice(Link) = .empty,
    /// DRAFT: what the data space links to, which the file stores exactly when it stores the values of the data
    /// space (DFDS)
    data_space_links: Slice(Link) = .empty,
    /// DRAFT: of an Express VI, the instance VIs it holds, in the order of the ids of their resources, which count
    /// from 1
    instances: Slice(Doc) = .empty,

    /// DRAFT: The types of a VI and the entries of its top types that the connector pane and the front panel's
    /// datalog record are of.
    pub const Types = extern struct {
        /// DRAFT: in the order of the type list resource; in a file before LabVIEW 8.6, which holds none, those its
        /// heap type resource (DTHP) holds of its own
        list: Slice(Type) = .empty,
        /// DRAFT: the types the VI names by place: its data space, its heaps and its connector pane name entries of
        /// this list; two entries may name one type. In a file before LabVIEW 8.6, those its heaps name.
        top: Slice(*const Type) = .empty,
        /// DRAFT: the run of `top` that the heaps name types from
        heap: Slice(*const Type) = .empty,
        /// DRAFT: the entry of `top` that is the type of the connector pane; in a file before LabVIEW 8.6, the type
        /// last of `connector_pane_types`
        connector_pane: ?*const *const Type = null,
        /// DRAFT: in a file before LabVIEW 8.6, the types the connector pane is built of, itself last; else empty
        connector_pane_types: Slice(Type) = .empty,
        /// DRAFT: the entry of `top` that is the type of the front panel's datalog record; held as the connector
        /// pane is
        datalog: ?*const *const Type = null,
        datalog_types: Slice(Type) = .empty,
    };

    /// DRAFT: Where the help of the VI lies.
    pub const Help = extern struct {
        /// DRAFT: the topic of the VI in its help file
        tag: Slice(u8) = .empty,
        /// DRAFT: the address of the VI's help on the web
        url: Slice(u8) = .empty,
        /// DRAFT: the help file of the VI; null when it names none
        path: ?*const Path = null,
    };

    /// DRAFT: The id of the stamp of `versions` that the version that saved the file holds.
    pub const saved_by = 4;

    /// DRAFT: The id of a stamp that a file of a version before 10.0 records exactly where LabVIEW 10.0 or later
    /// wrote it.
    pub const written_by_10_stamp = 7;

    /// DRAFT: How the file stores the objects of its front panel and block diagram: each heap a tree of nodes.
    pub const HeapForm = enum(u32) {
        /// DRAFT: every value in its node (FPHb, BDHb)
        whole,
        /// DRAFT: the uids and the rects kept apart from the nodes, in a table after them (FPHc, BDHc)
        split,
    };
};

/// DRAFT: The front panel of a VI: its objects under one root, and what LabVIEW keeps beside them.
pub const Panel = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Panel){.paint};

    /// DRAFT: null when the file holds the front panel in a form the library does not decode, which `undecoded`
    /// then holds
    root: ?*const Object = null,
    /// DRAFT: what a viewer paints of the front panel, in the order to paint it
    paint: Slice(Paint) = .empty,
    /// DRAFT: the title of the front panel's window; empty when the window shows the VI's name
    window_title: Slice(u8) = .empty,
    /// DRAFT: what the front panel links to
    links: Slice(Link) = .empty,
    /// DRAFT: of a file of LabVIEW 8.5 or earlier, the texts its labels and parts name by number, ascending by id
    text_records: Slice(info.TextRecord) = .empty,
    // TODO: a file may store a resource of tags of objects that holds none or no such resource; what tells them
    // apart is not known.
    /// DRAFT: the tags of objects of the front panel; null when the file stores no such resource
    tags: ?*const Slice(info.ObjectTags) = null,
};

/// DRAFT: The block diagram of a VI: its objects under one root, and what LabVIEW keeps beside them.
pub const Diagram = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Diagram){.paint};

    /// DRAFT: null when the file holds the block diagram in a form the library does not decode, which `undecoded`
    /// then holds
    root: ?*const Object = null,
    /// DRAFT: what a viewer paints of the block diagram, in the order to paint it
    paint: Slice(Paint) = .empty,
    /// DRAFT: what the block diagram links to
    links: Slice(Link) = .empty,
    /// DRAFT: of a file of LabVIEW 8.5 or earlier, the texts its labels and parts name by number, ascending by id
    text_records: Slice(info.TextRecord) = .empty,
    // TODO: a file may store a resource of tags of objects that holds none or no such resource; what tells them
    // apart is not known.
    /// DRAFT: the tags of objects of the block diagram; null when the file stores no such resource
    tags: ?*const Slice(info.ObjectTags) = null,
    // TODO: a file may store a bookmark resource that holds none or no bookmark resource; what tells them apart is
    // not known.
    /// DRAFT: null when the file stores no bookmark resource
    bookmarks: ?*const info.Bookmarks = null,
    /// DRAFT: the objects LabVIEW folded into constants
    constant_folded: Slice(*const Object) = .empty,
    /// DRAFT: the objects LabVIEW found invariant in their loops
    loop_invariant: Slice(*const Object) = .empty,
};

/// DRAFT: An LLB: a file that holds other files, which its directory (ADir) lists.
pub const Llb = extern struct {
    /// DRAFT: ascending by id, as the directory lists them
    members: Slice(Member) = .empty,

    /// DRAFT: A file an LLB holds, and what the LLB keeps about it beside it.
    pub const Member = extern struct {
        /// DRAFT: the id that ties the file to the other resources about it
        id: i32,
        /// DRAFT: empty when it has none
        name: Slice(u8),
        /// DRAFT: what the directory lists of it beside its id and name
        listing: Listing = std.mem.zeroes(Listing),
        /// DRAFT: of a VI or a control, its description
        description: Slice(u8) = .empty,
        /// DRAFT: of a VI or a control, its window title
        window_title: Slice(u8) = .empty,
        kind: Kind,
        /// DRAFT: the member `kind` names
        as: extern union {
            doc: *const Doc,
            file: Bytes,
        },

        pub const Kind = enum(u32) {
            /// DRAFT: an RSRC file the library reads as a document
            doc,
            /// DRAFT: any other file, whole
            file,
        };
    };

    /// DRAFT: What the directory of an LLB (ADir) lists of a member beside its id and its name.
    pub const Listing = extern struct {
        /// DRAFT: the kind of file: of an RSRC file the four characters its header names, such as LVIN for a VI
        kind: [4]u8,
        /// DRAFT: a version of the major version of LabVIEW that saved the member
        version: versions.Version,
        // TODO: 0 or 0x10; not decoded.
        unknown_12: u32,
        // TODO: two words not decoded.
        unknown_24: u32,
        unknown_28: u32,
    };
};
