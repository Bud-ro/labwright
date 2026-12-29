//! DRAFT: The model of a LabVIEW file, which `Doc.parse` fills and `Doc.emit` writes from. Every type is
//! laid out for C.

const std = @import("std");

const Bytes = @import("slice.zig").Bytes;
const CompactHeap = @import("tree.zig").CompactHeap;
const container = @import("../rsrc/container.zig");
const DataSpace = @import("types.zig").DataSpace;
const Heap = @import("tree.zig").Heap;
const Icon = @import("pictures.zig").Icon;
const Image = @import("pictures.zig").Image;
const info = @import("info.zig");
const LinkList = @import("links.zig").Link.List;
const Metafile = @import("pictures.zig").Metafile;
const Object = @import("tree.zig").Object;
const Path = @import("links.zig").Path;
const Picture = @import("pictures.zig").Picture;
const resources = @import("../rsrc/resources.zig");
const Slice = @import("slice.zig").Slice;
const Type = @import("types.zig").Type;
const versions = @import("versions.zig");

/// DRAFT: A LabVIEW file: its kind, its name, the files it holds and the resources the library does not
/// decode yet. `settings`, `fonts`, `history` and `links.vi` are null in an LLB or a menu.
pub const Doc = extern struct {
    kind: Kind,
    /// DRAFT: in UTF-8, like every text of the model; empty when the file gives itself none
    name: Slice(u8),
    /// DRAFT: the language of the LabVIEW that saved the file
    region: versions.Region,
    /// DRAFT: the code page of the file's texts
    code_page: versions.CodePage,
    /// DRAFT: the versions the file records, ascending by id; that of id 4 saved the file
    versions: Slice(versions.Stamp),
    settings: ?*const versions.Settings,
    types: Types,
    /// DRAFT: ascending by id
    data_spaces: Slice(DataSpace),
    front_panel: ?*const Heap,
    block_diagram: ?*const Heap,
    /// DRAFT: the front panel of a file that holds it in the compact form
    compact_front_panel: ?*const CompactHeap,
    /// DRAFT: the block diagram of a file that holds it in the compact form
    compact_block_diagram: ?*const CompactHeap,
    /// DRAFT: ascending by depth, then by id
    icons: Slice(Icon),
    fonts: ?*const info.Fonts,
    history: ?*const info.History,
    /// DRAFT: the VI's description, which the Context Help window shows
    description: ?*const info.StoredText,
    /// DRAFT: the front panel's window title; null when the VI shows its name
    window_title: ?*const Slice(u8),
    help: Help,
    /// DRAFT: the file of the run-time menu of the VI
    run_time_menu: ?*const Path,
    /// DRAFT: ascending by id
    compiled_code: Slice(info.Code),
    /// DRAFT: ascending by id
    pictures: Slice(Picture),
    /// DRAFT: ascending by id
    images: Slice(Image),
    /// DRAFT: ascending by id
    metafiles: Slice(Metafile),
    /// DRAFT: the texts of the front panel and block diagram of a file of LabVIEW 8.5 or earlier, ascending by id
    text_records: Slice(info.TextRecord),
    // TODO: the digests are not decoded; the first is the MD5 digest of no bytes in most files.
    /// DRAFT: the digests of the password of the block diagram
    password_digests: Slice([16]u8),
    /// DRAFT: the conditional compilation symbols and their values when the VI was saved
    symbols: ?*const Slice(info.Symbol),
    /// DRAFT: the page setup for printing the VI
    page_setup: ?*const info.PageSetup,
    /// DRAFT: the bookmarks of the block diagram
    bookmarks: ?*const info.Bookmarks,
    /// DRAFT: the tags of objects of the front panel
    panel_tags: ?*const Slice(info.ObjectTags),
    /// DRAFT: the tags of objects of the block diagram
    diagram_tags: ?*const Slice(info.ObjectTags),
    /// DRAFT: the named values the document keeps, in the order the file stores them
    tags: ?*const Slice(info.NamedValue),
    /// DRAFT: of a polymorphic VI, the names its selector shows
    selector_names: Slice(Slice(u8)),
    /// DRAFT: of a polymorphic VI, the text its menu shows for each instance it links to
    polymorphic_menu: ?*const Slice(Slice(u8)),
    /// DRAFT: the objects of the block diagram LabVIEW folded into constants
    constant_folded: ?*const Slice(*const Object),
    /// DRAFT: the objects of the block diagram LabVIEW found invariant in their loops
    loop_invariant: ?*const Slice(*const Object),
    /// DRAFT: the LabVIEW libraries that own the document, outermost first
    libraries: Slice(Slice(u8)),
    links: Links,
    /// DRAFT: the files of an LLB, ascending by id
    members: Slice(File),
    /// DRAFT: the files of an LLB that are not RSRC files, or that the library does not read as documents, ascending
    /// by id
    other_members: Slice(OtherFile),
    /// DRAFT: the palettes of a menu file or an LLB, ascending by id
    palettes: Slice(Palette),
    /// DRAFT: the instance VIs of an Express VI, ascending by id
    instances: Slice(File),
    /// DRAFT: ascending by tag, then by id
    undecoded: Slice(Resource),

    /// DRAFT: The types of a document and the entries of its top types that the connector pane and the front panel's
    /// datalog record are of.
    pub const Types = extern struct {
        /// DRAFT: in the order of the type list resource; in a file before LabVIEW 8.6, which holds none, those its
        /// heap type resource (DTHP) holds of its own
        list: Slice(Type) = .empty,
        /// DRAFT: the types the document names by place: its data space, its heaps and its connector pane name
        /// entries of this list; two entries may name one type. In a file before LabVIEW 8.6, those its heaps name.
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
        url: ?*const info.StoredText = null,
        /// DRAFT: the help file of the VI
        path: ?*const Path = null,
    };

    /// DRAFT: What the VI as a whole, its front panel, its block diagram and its data space link to.
    pub const Links = extern struct {
        vi: ?*const LinkList = null,
        panel: ?*const LinkList = null,
        diagram: ?*const LinkList = null,
        /// DRAFT: null when the document has no data space
        data_space: ?*const LinkList = null,
    };

    /// DRAFT: A whole file that a document holds, and what an LLB keeps about it beside it.
    pub const File = extern struct {
        /// DRAFT: the id that ties the file to the other resources about it
        id: i32,
        /// DRAFT: empty when it has none
        name: Slice(u8),
        doc: Doc,
        /// DRAFT: of a member of an LLB, its description
        description: ?*const info.StoredText = null,
        /// DRAFT: of a member of an LLB, its window title
        window_title: ?*const Slice(u8) = null,
        /// DRAFT: of a member of an LLB, what the LLB's directory lists of it beside its id and name
        listing: ?*const Listing = null,
    };

    /// DRAFT: A palette of a menu file or an LLB: what the resources of one negative id and one name hold.
    pub const Palette = extern struct {
        id: i32,
        name: Slice(u8),
        /// DRAFT: the topic of the palette in its help file
        help_tag: ?*const Slice(u8) = null,
    };

    /// DRAFT: A file an LLB holds that is not an RSRC file, or that the library does not read as a document, whole.
    pub const OtherFile = extern struct {
        id: i32,
        name: Slice(u8),
        bytes: Bytes,
        /// DRAFT: what the LLB's directory lists of it beside its id and name
        listing: ?*const Listing = null,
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

    /// DRAFT: The version of LabVIEW that saved the file, or null when it records none.
    pub fn version(doc: *const Doc) ?versions.Version {
        for (doc.versions.items()) |s| {
            if (s.id == saved_by) return s.version;
        }
        return null;
    }

    pub const saved_by = 4;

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
        const vi = try container.write(arena.allocator(), .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "a.vi", .body = "abc" }});

        const doc = try parse(std.testing.allocator, arena.allocator(), vi, .rsrc);

        try std.testing.expectEqual(Kind.vi, doc.kind);
        try std.testing.expectEqualStrings("a.vi", doc.name.items());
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

        try std.testing.expectEqualStrings("member.vi", doc.members.items()[0].doc.name.items());
        try std.testing.expect(stored.len != inflated.len);
        try std.testing.expectEqualSlices(u8, inflated, try again.emit(a, .inflated));
    }
};
