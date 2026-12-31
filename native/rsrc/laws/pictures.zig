//! DRAFT: The laws of the icons and pictures of a document.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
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

fn mngiDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (law.undecoded(ctx, doc, &.{"MNGI"}) == 0 and vi.pictures.len == 0) ctx.skip();
}

fn codeDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (law.undecoded(ctx, doc, &.{"VICD"}) == 0 and vi.compiled_code.len == 0) ctx.skip();
}

const architectures = [_]*const [4]u8{ "i386", "m386", "wx64", "mx64", "AM64" };
const architecture_at = 4;

fn codeFrame(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.compiled_code.len == 0) return ctx.skip();
    for (vi.compiled_code.items()) |c| {
        const b = c.bytes.items();
        const named = b.len >= architecture_at + 4 and for (architectures) |a| {
            if (std.mem.eql(u8, b[architecture_at..][0..4], a)) break true;
        } else false;
        if (!named) ctx.fail("compiled code {d} names no architecture at byte 4", .{c.id});
        if (std.mem.find(u8, b, "CODE") == null) ctx.fail("compiled code {d} holds no CODE", .{c.id});
    }
}

fn imageFiles(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.pictures.len == 0) return ctx.skip();
    for (vi.pictures.items()) |p| {
        const f = p.file.items();
        if (!std.mem.startsWith(u8, f, "\x89PNG\r\n\x1a\n") and !std.mem.startsWith(u8, f, "\x8aMNG\r\n\x1a\n")) ctx.fail("picture {d} is neither a PNG nor an MNG file", .{p.id});
    }
}

fn dsimDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (law.undecoded(ctx, doc, &.{"DSIM"}) == 0 and vi.images.len == 0) ctx.skip();
}

const white = 0x00ffffff;

fn imagesHold(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.images.len == 0) return ctx.skip();
    for (vi.images.items()) |i| {
        const pixels = @as(u64, i.width) * i.height * i.depth / 8;
        if (i.form == .raster and i.unknown_22 != pixels) ctx.fail("raster {d} of {d} by {d} at depth {d} counts {d} bytes of pixels", .{ i.id, i.width, i.height, i.depth, i.unknown_22 });
        if (i.unknown_40 != white) ctx.fail("image {d} holds 0x{x} at 40", .{ i.id, i.unknown_40 });
        if (i.unknown_16 != 29 and i.unknown_16 != 40) ctx.fail("image {d} holds {d} at 16", .{ i.id, i.unknown_16 });
        if (i.form == .png) {
            const size = internal.rsrc.png.size(i.data.items()) orelse {
                ctx.fail("PNG image {d} has no header", .{i.id});
                continue;
            };
            if (size.width != i.width or size.height != i.height) ctx.fail("PNG image {d} of {d} by {d} has a header of {d} by {d}", .{ i.id, i.width, i.height, size.width, size.height });
        }
    }
}

fn walkImages(ctx: *Ctx, o: *const lw.tree.Object) void {
    if (o.kind == .structure and o.as.structure.image_res_id != 0 and o.as.structure.image == null) ctx.fail("{t} {d} names image {d}, which the document does not hold", .{ o.class, o.oid, o.as.structure.image_res_id });
    if (o.class == .xnode and o.as.structure.image_res_id == 0) ctx.fail("XNode {d} names no image", .{o.oid});
    internal.rsrc.heap.eachChild(o, ctx, walkImages);
    for (o.rest.items()) |f| {
        if (f.value.kind == .object) walkImages(ctx, f.value.as.object);
    }
}

fn xnodesDrawn(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    walkImages(ctx, vi.block_diagram.root orelse return ctx.skip());
}

fn metafilesDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (law.undecoded(ctx, doc, &.{"WEMF"}) == 0 and vi.metafiles.len == 0) ctx.skip();
}

const words_read = [_]u32{ 9, 10, 11, 14, 17, 18, 19, 20, 24, 25, 37, 38, 48, 49, 75 };

fn metafileRecords(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.metafiles.len == 0) return ctx.skip();
    for (vi.metafiles.items()) |m| {
        if (m.records.len == 0 or m.records.items()[m.records.len - 1].type != 14) ctx.fail("metafile {d} ends in no end record", .{m.id});
        for (m.records.items()) |x| {
            const bitmap = x.type == 76 or x.type == 81;
            if (bitmap and (x.words.len == 0 or x.rest.len != 0)) ctx.fail("bitmap record of type {d} not framed", .{x.type});
            if (bitmap and x.bitmap_info.len != 0 and (x.bitmap_info.len < 4 or std.mem.readInt(u32, x.bitmap_info.items()[0..4], .little) != 40)) ctx.fail("bitmap info not led by the word 40", .{});
            if (x.type == 70) {
                const w = x.windows_metafile.items();
                if (x.words.len != 7 or x.rest.len >= 4 or !std.mem.allEqual(u8, x.rest.items(), 0)) ctx.fail("comment of {d} words and {d} bytes left", .{ x.words.len, x.rest.len });
                if (w.len < 6 or !std.mem.eql(u8, w[0..4], "\x01\x00\x09\x00") or !std.mem.endsWith(u8, w, "\x03\x00\x00\x00\x00\x00")) ctx.fail("comment holding no Windows metafile", .{});
            }
            if (std.mem.findScalar(u32, &words_read, x.type) != null and (x.words.len == 0 or x.rest.len != 0)) ctx.fail("record of type {d} not read as words", .{x.type});
            if (x.type == 14 and x.words.len != 0 and x.words.items()[0] != m.palette_entries) ctx.fail("end record of {d} palette entries, the header's {d}", .{ x.words.items()[0], m.palette_entries });
        }
    }
}

pub const laws = [_]law.Spec{
    .{ .name = "metafiles_decoded", .statement = "no WEMF resource of a VI or a control stays undecoded: each is a Windows enhanced metafile, its header and its records to the end record", .check = .{ .vi = metafilesDecoded } },
    .{ .name = "metafile_records_framed", .statement = "every metafile ends in its end record (14); every record of type 76 or 81 is read as its fixed words, its bitmap info and its bits, with nothing left, its bitmap info led by the little-endian word 40; every record of type 70 as seven words, a Windows metafile led by the little-endian half-words 1 and 9 and ended by 03 00 00 00 00 00, and fewer than four zero bytes; every record of type 9, 10, 11, 14, 17 to 20, 24, 25, 37, 38, 48, 49 or 75 as little-endian words with nothing left, the end record counting the palette entries the header counts", .check = .{ .vi = metafileRecords } },
    .{ .name = "images_decoded", .statement = "no DSIM resource of a VI or a control stays undecoded", .check = .{ .vi = dsimDecoded } },
    .{ .name = "images_hold", .statement = "every raster counts at 22 the bytes of its pixels, width by height by depth over 8, every PNG image is as wide and as tall as the header of its PNG file says, and every image holds 0x00ffffff at 40 and 29 or 40 at 16", .check = .{ .vi = imagesHold } },
    .{ .name = "xnodes_drawn_from_images", .statement = "every XNode names an image by its image_res_id, and every structure that names one names an image the document holds", .check = .{ .vi = xnodesDrawn } },
    .{ .name = "pictures_decoded", .statement = "no MNGI resource of a VI or a control stays undecoded", .check = .{ .vi = mngiDecoded } },
    .{ .name = "picture_files", .statement = "every picture is a PNG or an MNG file by its signature", .check = .{ .vi = imageFiles } },
    .{ .name = "compiled_code_decoded", .statement = "no VICD resource of a VI or a control stays undecoded", .check = .{ .vi = codeDecoded } },
    .{ .name = "compiled_code_frame", .statement = "every compiled code names its architecture in its bytes 4 to 8, i386 or m386 or wx64 or mx64 or AM64, and holds the characters CODE", .check = .{ .vi = codeFrame } },
    .{ .name = "icons_decoded", .statement = "no ICON, icl4 or icl8 resource of a document stays undecoded", .check = .{ .document = iconsDecoded } },
    .{ .name = "vi_icons_unnamed", .statement = "the icons of a VI or control have id 0 and no name, at most one at each depth", .check = .{ .document = iconsByKind } },
};
