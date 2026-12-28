//! DRAFT: The laws of the icons and pictures of a document.

const internal = @import("labwright_rsrc_next");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

fn iconsDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    if (law.undecoded(ctx, doc, &.{ "ICON", "icl4", "icl8" }) == 0 and doc.icons.len == 0) ctx.skip();
}

fn iconsByKind(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.kind != .vi and doc.kind != .control) return ctx.skip();
    var seen: [3]bool = @splat(false);
    for (doc.icons.items()) |i| {
        if (i.id != 0 or i.name.len != 0) ctx.fail("an icon of id {d} named {s}", .{ i.id, i.name.items() });
        const k: usize = switch (i.depth) {
            .one => 0,
            .four => 1,
            .eight => 2,
        };
        if (seen[k]) ctx.fail("two icons of depth {t}", .{i.depth});
        seen[k] = true;
    }
}

pub const laws = [_]law.Spec{
    .{ .name = "icons_decoded", .statement = "no ICON, icl4 or icl8 resource of a document stays undecoded", .check = .{ .document = iconsDecoded } },
    .{ .name = "vi_icons_unnamed", .statement = "the icons of a VI or control have id 0 and no name, at most one at each depth", .check = .{ .document = iconsByKind } },
};
