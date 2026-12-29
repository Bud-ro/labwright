//! DRAFT: The laws of the forms a file holds its front panel and block diagram in.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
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

pub const laws = [_]law.Spec{
    .{ .name = "heaps_in_one_form", .statement = "every VI and control holds its front panel and block diagram in one form, both in it: FPHb and BDHb, FPHc and BDHc, or FPHP and BDHP; an LLB or a menu holds neither", .check = .{ .rsrc = oneForm } },
};
