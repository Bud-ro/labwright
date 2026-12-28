//! DRAFT: What a corpus law is, and what it is handed while it checks one file, document or image.

const internal = @import("labwright_rsrc_next");
const lw = internal.lw;
const std = @import("std");

/// DRAFT: The violations a law is known to have over the corpus, with the reason.
pub const Expect = struct { documents: u64 = 0, violations: u64 = 0, reason: ?[]const u8 = null };

/// DRAFT: What a law checks.
pub const Check = union(enum) {
    /// DRAFT: each file of the run, with what parsing it gave
    file: *const fn (*Ctx, []const u8, lw.Doc.ParseError!*lw.Doc) void,
    /// DRAFT: each document, those the files hold included
    document: *const fn (*Ctx, *const lw.Doc) void,
    /// DRAFT: the RSRC file of each document as it was stored, those the files hold included
    image: *const fn (*Ctx, []const u8) void,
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

/// DRAFT: What the laws of one document share: its emissions and their parses, made on first use.
pub const Memo = struct {
    gpa: std.mem.Allocator,
    doc: *const lw.Doc,
    emitted: [2]?[]u8 = @splat(null),
    reparsed: [2]?*lw.Doc = @splat(null),

    pub fn deinit(m: *Memo) void {
        for (m.emitted) |e| if (e) |bytes| m.gpa.free(bytes);
        for (m.reparsed) |r| if (r) |doc| doc.deinit();
    }

    /// DRAFT: The document emitted in `form`.
    pub fn emit(m: *Memo, form: lw.Doc.Form) []const u8 {
        const slot = &m.emitted[@backingInt(form)];
        if (slot.* == null) slot.* = m.doc.emit(m.gpa, form) catch |e| std.debug.panic("emit: {t}", .{e});
        return slot.*.?;
    }

    /// DRAFT: The document emitted in `form` and parsed again, or null when that parse fails.
    pub fn reparse(m: *Memo, form: lw.Doc.Form) ?*lw.Doc {
        const slot = &m.reparsed[@backingInt(form)];
        if (slot.* == null) slot.* = lw.Doc.parse(m.gpa, m.emit(form)) catch |e| switch (e) {
            error.OutOfMemory => oom(),
            error.NotRsrc, error.NoFileInside, error.Damaged, error.Unsupported => return null,
        };
        return slot.*.?;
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

    /// DRAFT: Records a violation of the law by this file, document or image.
    pub fn fail(ctx: *Ctx, comptime format: []const u8, args: anytype) void {
        ctx.violated = true;
        ctx.state.violations += 1;
        if (ctx.state.examples.items.len >= ctx.shown) return;
        const text = ctx.gpa.print("{s}: " ++ format, .{ctx.path} ++ args) catch oom();
        ctx.state.examples.append(ctx.gpa, .{ .file = ctx.file, .text = text }) catch oom();
    }

    /// DRAFT: Records that the law does not apply to this file, document or image.
    pub fn skip(ctx: *Ctx) void {
        ctx.applicable = false;
    }
};

pub fn oom() noreturn {
    std.debug.panic("out of memory", .{});
}
