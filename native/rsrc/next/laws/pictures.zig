//! DRAFT: The laws of the icons and pictures of a document.

const std = @import("std");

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

fn mngiDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    if (law.undecoded(ctx, doc, &.{"MNGI"}) == 0 and doc.pictures.len == 0) ctx.skip();
}

fn codeDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    if (law.undecoded(ctx, doc, &.{"VICD"}) == 0 and doc.compiled_code.len == 0) ctx.skip();
}

fn imageFiles(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.pictures.len == 0) return ctx.skip();
    for (doc.pictures.items()) |p| {
        const f = p.file.items();
        if (!std.mem.startsWith(u8, f, "\x89PNG\r\n\x1a\n") and !std.mem.startsWith(u8, f, "\x8aMNG\r\n\x1a\n")) ctx.fail("picture {d} is neither a PNG nor an MNG file", .{p.id});
    }
}

fn piccDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    if (law.undecoded(ctx, doc, &.{"PICC"}) == 0 and doc.unknown_picc.len == 0) ctx.skip();
}

fn dsimDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    if (law.undecoded(ctx, doc, &.{"DSIM"}) == 0 and doc.images.len == 0) ctx.skip();
}

const white = 0x00ffffff;

fn imagesHold(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.images.len == 0) return ctx.skip();
    for (doc.images.items()) |i| {
        const pixels = @as(u64, i.width) * i.height * i.depth / 8;
        if (i.form == .raster and i.unknown_22 != pixels) ctx.fail("raster {d} of {d} by {d} at depth {d} counts {d} bytes of pixels", .{ i.id, i.width, i.height, i.depth, i.unknown_22 });
        if (i.unknown_40 != white) ctx.fail("image {d} holds 0x{x} at 40", .{ i.id, i.unknown_40 });
        if (i.unknown_16 != 29 and i.unknown_16 != 40) ctx.fail("image {d} holds {d} at 16", .{ i.id, i.unknown_16 });
    }
}

fn walkImages(ctx: *Ctx, o: *const lw.Object) void {
    if (o.kind == .structure and o.as.structure.imageResID != 0 and o.as.structure.image == null) ctx.fail("{t} {d} names image {d}, which the document does not hold", .{ o.class, o.oid, o.as.structure.imageResID });
    if (o.class == .xnode and o.as.structure.imageResID == 0) ctx.fail("XNode {d} names no image", .{o.oid});
    internal.rsrc.heap.eachChild(o, ctx, walkImages);
    for (o.rest.items()) |f| {
        if (f.value.kind == .object) walkImages(ctx, f.value.as.object);
    }
}

fn xnodesDrawn(ctx: *Ctx, doc: *const lw.Doc) void {
    const d = doc.block_diagram orelse return ctx.skip();
    walkImages(ctx, d.root);
}

pub const laws = [_]law.Spec{
    .{ .name = "picc_decoded", .statement = "no PICC resource of a document stays undecoded", .check = .{ .document = piccDecoded } },
    .{ .name = "images_decoded", .statement = "no DSIM resource of a document stays undecoded", .check = .{ .document = dsimDecoded } },
    .{ .name = "images_hold", .statement = "every raster counts at 22 the bytes of its pixels, width by height by depth over 8, and every image holds 0x00ffffff at 40 and 29 or 40 at 16", .check = .{ .document = imagesHold } },
    .{ .name = "xnodes_drawn_from_images", .statement = "every XNode names an image by its imageResID, and every structure that names one names an image the document holds", .check = .{ .document = xnodesDrawn } },
    .{ .name = "pictures_decoded", .statement = "no MNGI resource of a document stays undecoded", .check = .{ .document = mngiDecoded } },
    .{ .name = "picture_files", .statement = "every picture is a PNG or an MNG file by its signature", .check = .{ .document = imageFiles } },
    .{ .name = "compiled_code_decoded", .statement = "no VICD resource of a document stays undecoded", .check = .{ .document = codeDecoded } },
    .{ .name = "icons_decoded", .statement = "no ICON, icl4 or icl8 resource of a document stays undecoded", .check = .{ .document = iconsDecoded } },
    .{ .name = "vi_icons_unnamed", .statement = "the icons of a VI or control have id 0 and no name, at most one at each depth", .check = .{ .document = iconsByKind } },
};
