//! DRAFT: The laws of the forms a file holds its front panel and block diagram in.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const objects = @import("objects.zig");
const container = internal.rsrc.container;
const Ctx = law.Ctx;

/// DRAFT: The tags of the front panel and the block diagram in each form: that of FPHb and BDHb, that of FPHc and BDHc,
/// and that of LabVIEW 7.0.
const forms = [_][2][]const u8{ .{ "FPHb", "BDHb" }, .{ "FPHc", "BDHc" }, .{ "FPHP", "BDHP" } };

fn oneForm(ctx: *Ctx, bytes: []const u8) void {
    const read = container.read(ctx.gpa, bytes) catch return ctx.skip();
    defer ctx.gpa.free(read.resources);
    var held: [forms.len][2]bool = @splat(.{ false, false });
    for (read.resources) |r| {
        for (forms, &held) |f, *h| {
            for (f, h) |tag, *seen| {
                if (std.mem.eql(u8, &r.tag, tag)) seen.* = true;
            }
        }
    }
    var whole: usize = 0;
    for (forms, held) |f, h| {
        if (h[0] != h[1]) ctx.fail("holds {s} without {s}", .{ if (h[0]) f[0] else f[1], if (h[0]) f[1] else f[0] });
        if (h[0] and h[1]) whole += 1;
    }
    const want: usize = switch (read.kind) {
        .vi, .control => 1,
        .llb, .menu => 0,
    };
    if (whole != want) ctx.fail("a file of kind {t} holds its heaps in {d} forms", .{ read.kind, whole });
}

fn splitOf86(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.heap_form != .split) return ctx.skip();
    const v = law.savedBy(doc) orelse return ctx.fail("records no version", .{});
    if (v.major != 8 or v.minor != 6 or v.patch != 0) ctx.fail("saved by LabVIEW {d}.{d}.{d}", .{ v.major, v.minor, v.patch });
}

const Typed = struct {
    ctx: *Ctx,

    pub fn object(s: *Typed, held: objects.Held) void {
        const o = held.object;
        if (o.type_desc_index != null) s.ctx.fail("{t} {d} names a type", .{ o.class, o.oid });
    }
};

fn splitUntyped(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.heap_form != .split or !law.anyHeap(vi)) return ctx.skip();
    var v: Typed = .{ .ctx = ctx };
    objects.walk(ctx.gpa, doc, vi, &v);
}

pub const laws = [_]law.Spec{
    .{ .name = "heaps_in_one_form", .statement = "every VI and control holds its front panel and block diagram in one form, both in it: FPHb and BDHb, FPHc and BDHc, or FPHP and BDHP; an LLB or a menu holds neither", .check = .{ .rsrc = oneForm } },
    .{ .name = "split_heaps_of_8_6", .statement = "every document whose heaps are in the split form was saved by LabVIEW 8.6.0", .check = .{ .vi = splitOf86 } },
    .{ .name = "split_heaps_name_no_type", .statement = "no object of heaps in the split form names a type", .check = .{ .vi = splitUntyped }, .expect = .{ .documents = 73, .violations = 73, .reason = "one terminal in each of 73 documents names one: 23 case selector terminals, 21 terminals of built-in functions, 12 of subVIs and 17 others; why that one is not established" } },
};
