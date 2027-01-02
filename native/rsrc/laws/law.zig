//! DRAFT: What a corpus law is, and what it is handed while it checks one file, document or RSRC file.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;

/// DRAFT: The violations a law is known to have over the corpus, with the reason.
pub const Expect = struct { documents: u64 = 0, violations: u64 = 0, reason: ?[]const u8 = null };

pub const Check = union(enum) {
    /// DRAFT: each file of the run, with what parsing it gave
    file: *const fn (*Ctx, []const u8, lw.Doc.ParseError!*const lw.Doc) void,
    /// DRAFT: each document, those the files hold included
    document: *const fn (*Ctx, *const lw.Doc) void,
    /// DRAFT: each document that is a VI or a control, with its VI
    vi: *const fn (*Ctx, *const lw.Doc, *const lw.Vi) void,
    /// DRAFT: the RSRC file of each document as it was stored, those the files hold included
    rsrc: *const fn (*Ctx, []const u8) void,
};

pub const Spec = struct {
    name: []const u8,
    statement: []const u8,
    check: Check,
    expect: Expect = .{},
};

pub const Example = struct { file: u32, text: []const u8 };

pub const State = struct {
    applicable: u64 = 0,
    inapplicable: u64 = 0,
    violating: u64 = 0,
    violations: u64 = 0,
    judged: u64 = 0,
    nanoseconds: u64 = 0,
    examples: std.ArrayList(Example) = .empty,
};

/// DRAFT: What the laws of one document share: its inflated emission and the parse of it, and of a snippet its
/// picture decoded and its paint list as the picture draws it, made on first use in `arena`.
pub const Memo = struct {
    arena: std.heap.ArenaAllocator,
    doc: *const lw.Doc,
    emitted: ?[]u8 = null,
    reparsed: ?lw.Doc = null,
    decoded: ?PictureError!internal.rsrc.png.Picture = null,
    /// DRAFT: the block diagram's paint list with each row in the form the snippet's picture shows it in
    drawn: ?[]const lw.geometry.Paint = null,

    pub const PictureError = error{ NotPng, Damaged, Unsupported };

    /// DRAFT: The picture of the snippet `bytes`, which this document was parsed from.
    pub fn picture(m: *Memo, bytes: []const u8) PictureError!internal.rsrc.png.Picture {
        if (m.decoded == null) {
            var inflater: internal.rsrc.zlib.Inflater = .{};
            defer inflater.deinit();
            m.decoded = internal.rsrc.png.picture(m.arena.allocator(), &inflater, bytes, internal.rsrc.snippet.white) catch |e| switch (e) {
                error.OutOfMemory => oom(),
                error.NotPng, error.Damaged, error.Unsupported => |x| x,
            };
        }
        return m.decoded.?;
    }

    pub fn init(gpa: std.mem.Allocator, doc: *const lw.Doc) Memo {
        return .{ .arena = .init(gpa), .doc = doc };
    }

    pub fn deinit(m: *Memo) void {
        m.arena.deinit();
    }

    /// DRAFT: The document emitted inflated.
    pub fn emit(m: *Memo) []const u8 {
        if (m.emitted == null) m.emitted = m.doc.emit(m.arena.allocator(), .inflated) catch |e| std.debug.panic("emit: {t}", .{e});
        return m.emitted.?;
    }

    /// DRAFT: The document emitted inflated and parsed again, or null when that parse fails.
    pub fn reparse(m: *Memo) ?*const lw.Doc {
        if (m.reparsed == null) m.reparsed = parse(m.arena.child_allocator, m.arena.allocator(), m.emit()) orelse return null;
        return &m.reparsed.?;
    }
};

pub const Ctx = struct {
    gpa: std.mem.Allocator,
    path: []const u8,
    source: lw.Doc.Source = .rsrc,
    file: u32,
    state: *State,
    shown: u32,
    memo: ?*Memo = null,
    violated: bool = false,
    applicable: bool = true,
    /// DRAFT: how many items of this file, document or RSRC file the law judged, where it judges items within it
    judged: u64 = 0,

    /// DRAFT: Records a violation of the law by this file, document or RSRC file.
    pub fn fail(ctx: *Ctx, comptime format: []const u8, args: anytype) void {
        ctx.violated = true;
        ctx.state.violations += 1;
        if (ctx.state.examples.items.len >= ctx.shown) return;
        const text = ctx.gpa.print("{s}: " ++ format, .{ctx.path} ++ args) catch oom();
        ctx.state.examples.append(ctx.gpa, .{ .file = ctx.file, .text = text }) catch oom();
    }

    /// DRAFT: Records that the law does not apply to this file, document or RSRC file.
    pub fn skip(ctx: *Ctx) void {
        ctx.applicable = false;
    }
};

/// DRAFT: What a file of the corpus is, by its extension.
pub fn sourceOf(path: []const u8) lw.Doc.Source {
    return if (std.ascii.endsWithIgnoreCase(path, ".png")) .snippet else .rsrc;
}

/// DRAFT: The document the RSRC file `bytes` parses to, or null when it does not parse.
pub fn parse(gpa: std.mem.Allocator, arena: std.mem.Allocator, bytes: []const u8) ?lw.Doc {
    return lw.Doc.parse(gpa, arena, bytes, .rsrc) catch |e| switch (e) {
        error.OutOfMemory => oom(),
        error.NotRsrc, error.Damaged, error.Unsupported => null,
    };
}

/// DRAFT: Whether a picture's pixel `drawn` shows `color`, as the paint list paints it or in another way
/// `catalog.known_colors` gives.
pub fn shows(drawn: u32, color: u32) bool {
    if (drawn == color) return true;
    for (lw.catalog.known_colors) |k| {
        if (k.color == color and std.mem.findScalar(u32, k.drawn, drawn) != null) return true;
    }
    return false;
}

pub fn oom() noreturn {
    std.debug.panic("out of memory", .{});
}

/// DRAFT: Records a violation for every resource of `doc` of one of `tags` that stays undecoded, and gives
/// how many there are.
pub fn undecoded(ctx: *Ctx, doc: *const lw.Doc, tags: []const []const u8) usize {
    var n: usize = 0;
    for (doc.undecoded.items()) |r| {
        for (tags) |t| {
            if (!std.mem.eql(u8, &r.tag, t)) continue;
            n += 1;
            ctx.fail("{s} {d} is undecoded", .{ &r.tag, r.id });
        }
    }
    return n;
}

/// DRAFT: Whether `doc` holds a resource of `tag` undecoded.
pub fn keeps(doc: *const lw.Doc, tag: []const u8) bool {
    for (doc.undecoded.items()) |r| {
        if (std.mem.eql(u8, &r.tag, tag)) return true;
    }
    return false;
}

/// DRAFT: The fields of `o` of `doc` as the file stores them, allocated with `arena`.
/// DRAFT: The version of LabVIEW that saved `doc`, or null when it records none.
pub fn savedBy(doc: *const lw.Doc) ?lw.versions.Version {
    const vi = doc.vi() orelse return null;
    return (vi.version orelse return null).*;
}

pub fn fieldsOf(arena: std.mem.Allocator, doc: *const lw.Doc, o: *const lw.tree.Object) []const lw.tree.Field {
    return internal.rsrc.heap.fieldsOf(arena, doc.code_page, o, doc.as.vi.heap_form, .{ .version = savedBy(doc), .by_10_or_later = doc.as.vi.written_by_10_or_later }) catch oom();
}

/// DRAFT: The fields of the objects along one path of a walk down a heap: those of the object at each depth
/// in an arena of their own, which the next object at that depth takes over.
pub const Depths = struct {
    gpa: std.mem.Allocator,
    doc: *const lw.Doc,
    arenas: std.ArrayList(std.heap.ArenaAllocator) = .empty,

    pub fn fields(d: *Depths, depth: usize, o: *const lw.tree.Object) []const lw.tree.Field {
        while (d.arenas.items.len <= depth) d.arenas.append(d.gpa, .init(d.gpa)) catch oom();
        const arena = &d.arenas.items[depth];
        _ = arena.reset(.retain_capacity);
        return fieldsOf(arena.allocator(), d.doc, o);
    }

    pub fn deinit(d: *Depths) void {
        for (d.arenas.items) |*a| a.deinit();
        d.arenas.deinit(d.gpa);
    }
};

/// DRAFT: The roots of the front panel and the block diagram of `vi`, each null where it is not decoded.
pub fn roots(vi: *const lw.Vi) [2]?*const lw.tree.Object {
    return .{ vi.front_panel.root, vi.block_diagram.root };
}

/// DRAFT: Whether `vi` holds its front panel or its block diagram decoded.
/// DRAFT: Whether the heaps of `vi` name the types of their objects: its heap types are decoded and its heaps are in
/// the whole form.
pub fn namesTypes(vi: *const lw.Vi) bool {
    return vi.types.heap.len != 0 and vi.heap_form == .whole;
}

pub fn anyHeap(vi: *const lw.Vi) bool {
    return vi.front_panel.root != null or vi.block_diagram.root != null;
}

/// DRAFT: Whether `o` is an object of the heap under `root`.
pub fn inHeap(root: *const lw.tree.Object, o: *const lw.tree.Object) bool {
    var at: ?*const lw.tree.Object = o;
    while (at) |x| : (at = x.owner) {
        if (x == root) return true;
    }
    return false;
}

/// DRAFT: Calls `visitor.path` on every path of `v`, a link or a member of one, and `visitor.text` on every text of
/// it, its paths' components included.
pub fn walk(v: anytype, visitor: anytype) void {
    const T = @TypeOf(v);
    if (T == lw.links.Path) {
        if (@hasDecl(@TypeOf(visitor.*), "path")) visitor.path(v);
        return walk(v.components, visitor);
    }
    if (T == lw.Slice(u8)) {
        if (@hasDecl(@TypeOf(visitor.*), "text")) visitor.text(v.items());
        return;
    }
    if (T == lw.links.Link) {
        walk(v.name, visitor);
        walk(v.path, visitor);
        switch (v.kind.holds()) {
            inline else => |h| if (h != .none) walk(@field(v.as, @tagName(h)).*, visitor),
        }
        return;
    }
    switch (@typeInfo(T)) {
        .@"struct" => |s| {
            if (@hasField(T, "ptr") and @hasField(T, "len")) {
                if (@typeInfo(@TypeOf(v.ptr[0])) == .@"struct") {
                    for (v.items()) |x| walk(x, visitor);
                }
                return;
            }
            inline for (s.field_names) |name| walk(@field(v, name), visitor);
        },
        else => {},
    }
}
