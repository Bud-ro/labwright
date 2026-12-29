//! DRAFT: The laws that tie `Doc.parse`, `Doc.emit` and `lw.normalized` together.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

fn filesParse(ctx: *Ctx, file: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    if (parsed) |_| return else |e| switch (e) {
        error.NotRsrc, error.NoFileInside => ctx.skip(),
        error.OutOfMemory => law.oom(),
        error.Damaged, error.Unsupported => ctx.fail("{t} ({d} bytes)", .{ e, file.len }),
    }
}

fn emitIsNormalized(ctx: *Ctx, file: []const u8, parsed: lw.Doc.ParseError!*const lw.Doc) void {
    _ = parsed catch return ctx.skip();
    const want = lw.normalized(ctx.gpa, file) catch |e| return ctx.fail("normalized fails: {t}", .{e});
    defer ctx.gpa.free(want);
    const got = ctx.memo.?.emit();
    if (std.mem.eql(u8, want, got)) return;
    const at = std.mem.findDiff(u8, want, got) orelse @min(want.len, got.len);
    ctx.fail("emit gives {d} bytes, normalized {d}; they first differ at {d}", .{ got.len, want.len, at });
}

fn inflatedReparses(ctx: *Ctx, doc: *const lw.Doc) void {
    const again = ctx.memo.?.reparse() orelse return ctx.fail("the inflated emission does not parse", .{});
    if (!internal.eql(doc.*, again.*)) ctx.fail("the inflated emission parses to another model", .{});
}

fn storedReparses(ctx: *Ctx, doc: *const lw.Doc) void {
    var arena: std.heap.ArenaAllocator = .init(ctx.gpa);
    defer arena.deinit();
    const stored = doc.emit(arena.allocator(), .stored) catch |e| std.debug.panic("emit: {t}", .{e});
    const again = law.parse(ctx.gpa, arena.allocator(), stored) orelse return ctx.fail("the stored emission does not parse", .{});
    if (!internal.eql(doc.*, again)) ctx.fail("the stored emission parses to another model", .{});
}

fn emitStable(ctx: *Ctx, _: *const lw.Doc) void {
    const memo = ctx.memo.?;
    const first = memo.emit();
    const again = memo.reparse() orelse return ctx.fail("the emission does not parse", .{});
    const second = again.emit(ctx.gpa, .inflated) catch |e| return ctx.fail("the parsed emission does not emit: {t}", .{e});
    defer ctx.gpa.free(second);
    if (!std.mem.eql(u8, first, second)) ctx.fail("emitting the parsed emission gives other bytes", .{});
}

pub const laws = [_]law.Spec{
    .{ .name = "files_parse", .statement = "every file that begins with the RSRC magic, or is a PNG file carrying one, parses", .check = .{ .file = filesParse } },
    .{ .name = "emit_is_normalized", .statement = "the inflated emission of every file's document equals the file normalized: the documents it holds are emitted and normalized within it", .check = .{ .file = emitIsNormalized } },
    .{ .name = "inflated_reparses", .statement = "the inflated emission of every document parses to an equal model", .check = .{ .document = inflatedReparses } },
    .{ .name = "stored_reparses", .statement = "the stored emission of every document parses to an equal model", .check = .{ .document = storedReparses } },
    .{ .name = "emit_stable", .statement = "emitting the parse of a document's inflated emission gives the same bytes again", .check = .{ .document = emitStable } },
};
