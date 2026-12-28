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

pub const laws = [_]law.Spec{
    .{ .name = "pictures_decoded", .statement = "no MNGI resource of a document stays undecoded", .check = .{ .document = mngiDecoded } },
    .{ .name = "picture_files", .statement = "every picture is a PNG or an MNG file by its signature", .check = .{ .document = imageFiles } },
    .{ .name = "compiled_code_decoded", .statement = "no VICD resource of a document stays undecoded", .check = .{ .document = codeDecoded } },
    .{ .name = "icons_decoded", .statement = "no ICON, icl4 or icl8 resource of a document stays undecoded", .check = .{ .document = iconsDecoded } },
    .{ .name = "vi_icons_unnamed", .statement = "the icons of a VI or control have id 0 and no name, at most one at each depth", .check = .{ .document = iconsByKind } },
};
