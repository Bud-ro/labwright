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
    nanoseconds: u64 = 0,
    examples: std.ArrayList(Example) = .empty,
};

/// DRAFT: What the laws of one document share: its emissions and their parses, made on first use in
/// `arena`.
pub const Memo = struct {
    arena: std.heap.ArenaAllocator,
    doc: *const lw.Doc,
    emitted: [2]?[]u8 = @splat(null),
    reparsed: [2]?lw.Doc = @splat(null),

    pub fn init(gpa: std.mem.Allocator, doc: *const lw.Doc) Memo {
        return .{ .arena = .init(gpa), .doc = doc };
    }

    pub fn deinit(m: *Memo) void {
        m.arena.deinit();
    }

    /// DRAFT: The document emitted in `form`.
    pub fn emit(m: *Memo, form: lw.Doc.Form) []const u8 {
        const slot = &m.emitted[@backingInt(form)];
        if (slot.* == null) slot.* = m.doc.emit(m.arena.allocator(), form) catch |e| std.debug.panic("emit: {t}", .{e});
        return slot.*.?;
    }

    /// DRAFT: The document emitted in `form` and parsed again, or null when that parse fails.
    pub fn reparse(m: *Memo, form: lw.Doc.Form) ?*const lw.Doc {
        const slot = &m.reparsed[@backingInt(form)];
        if (slot.* == null) slot.* = lw.Doc.parse(m.arena.child_allocator, m.arena.allocator(), m.emit(form)) catch |e| switch (e) {
            error.OutOfMemory => oom(),
            error.NotRsrc, error.NoFileInside, error.Damaged, error.Unsupported => return null,
        };
        return &slot.*.?;
    }
};

pub const Ctx = struct {
    gpa: std.mem.Allocator,
    path: []const u8,
    file: u32,
    state: *State,
    shown: u32,
    memo: ?*Memo = null,
    violated: bool = false,
    applicable: bool = true,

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

/// DRAFT: The fields of `o` of `doc` as the file stores them, allocated with `arena`.
pub fn fieldsOf(arena: std.mem.Allocator, doc: *const lw.Doc, o: *const lw.tree.Object) []const lw.tree.Field {
    return internal.rsrc.heap.fieldsOf(arena, o, doc.version()) catch oom();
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

/// DRAFT: Whether `o` is an object of `heap`.
pub fn inHeap(heap: *const lw.tree.Heap, o: *const lw.tree.Object) bool {
    var at: ?*const lw.tree.Object = o;
    while (at) |x| : (at = x.owner) {
        if (x == heap.root) return true;
    }
    return false;
}
