//! DRAFT: The laws of the links and the libraries of a document.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

fn lists(doc: *const lw.Doc) [4]?*const lw.links.Link.List {
    return .{ doc.vi_links, doc.panel_links, doc.diagram_links, doc.data_space_links };
}

fn listsDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    const any = for (lists(doc)) |l| {
        if (l != null) break true;
    } else false;
    if (law.undecoded(ctx, doc, &.{ "LIvi", "LIfp", "LIbd", "LIds" }) == 0 and !any) ctx.skip();
}

fn extraDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    const held = for ([_]?*const lw.links.Link.List{ doc.panel_links, doc.diagram_links }) |l| {
        if (l != null and l.?.holds_extra) break true;
    } else false;
    if (law.undecoded(ctx, doc, &.{ "FPEx", "BDEx" }) == 0 and !held) ctx.skip();
}

fn librariesDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    if (law.undecoded(ctx, doc, &.{"LIBN"}) == 0 and doc.libraries.len == 0) ctx.skip();
}

fn byKind(ctx: *Ctx, doc: *const lw.Doc) void {
    const l = lists(doc);
    switch (doc.kind) {
        .vi, .control => if (doc.settings != null and (l[0] == null or l[1] == null or l[2] == null)) ctx.fail("a {t} without the links of the VI, its front panel or its block diagram", .{doc.kind}),
        .llb, .menu => if (l[0] != null or l[1] != null or l[2] != null or l[3] != null) ctx.fail("a {t} with links", .{doc.kind}),
    }
}

fn usersInOwnHeap(ctx: *Ctx, doc: *const lw.Doc) void {
    const heaps = [_]?*const lw.tree.Heap{ null, doc.front_panel, doc.block_diagram, null };
    var any = false;
    for (lists(doc), heaps) |l, h| {
        const list = l orelse continue;
        const heap = h orelse continue;
        any = true;
        for (list.items.items()) |link| {
            for (link.users.items()) |u| {
                if (!law.inHeap(heap, u)) ctx.fail("a {t} link names object {d} of another heap", .{ link.kind, u.oid });
            }
        }
    }
    if (!any) ctx.skip();
}

fn pathKindsNamed(ctx: *Ctx, doc: *const lw.Doc) void {
    var any = false;
    for (lists(doc)) |l| {
        const list = l orelse continue;
        any = true;
        for (list.items.items()) |link| {
            for ([_]lw.links.Path{ link.path, link.library_path, link.unknown_target.path }) |p| {
                if (std.enums.tagName(lw.links.Path.Kind, p.kind) == null) ctx.fail("a path of kind {d}", .{@backingInt(p.kind)});
            }
        }
    }
    if (!any) ctx.skip();
}

fn guids(ctx: *Ctx, doc: *const lw.Doc) void {
    const l = doc.vi_links orelse return ctx.skip();
    for (l.items.items()) |link| {
        const g = link.guid.items();
        if (g.len == 0) continue;
        for (g, 0..) |b, k| {
            const dash = k == 8 or k == 13 or k == 18 or k == 23;
            if (if (dash) b != '-' else !std.ascii.isDigit(b) and (b < 'a' or b > 'f')) {
                ctx.fail("the GUID {s} is not 36 characters of hex digits and dashes", .{g});
                break;
            }
        }
    }
}

fn clean(text: []const u8) bool {
    for (text) |b| {
        if (b < ' ' or b == 0x7f) return false;
    }
    return true;
}

fn namesClean(ctx: *Ctx, doc: *const lw.Doc) void {
    var any = false;
    for (lists(doc)) |l| {
        for ((l orelse continue).items.items()) |link| {
            any = true;
            for (link.name.items(), 0..) |part, k| {
                if (part.len == 0 or !clean(part.items())) ctx.fail("part {d} of the name of a {t} link is '{s}'", .{ k, link.kind, part.items() });
            }
        }
    }
    if (!any) ctx.skip();
}

fn pathClean(ctx: *Ctx, p: lw.links.Path) void {
    var leading = p.kind == .relative;
    for (p.components.items(), 0..) |c, k| {
        leading = leading and c.len == 0;
        if ((c.len == 0 and !leading) or !clean(c.items())) ctx.fail("component {d} of a path of kind {t} is '{s}'", .{ k, p.kind, c.items() });
    }
}

fn pathsClean(ctx: *Ctx, doc: *const lw.Doc) void {
    var any = false;
    for (lists(doc)) |l| {
        for ((l orelse continue).items.items()) |link| {
            any = true;
            pathClean(ctx, link.path);
            pathClean(ctx, link.library_path);
        }
    }
    if (!any) ctx.skip();
}

fn librariesClean(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.libraries.len == 0) return ctx.skip();
    for (doc.libraries.items()) |l| {
        if (!clean(l.items())) ctx.fail("the library name '{s}' holds a control character", .{l.items()});
    }
}

fn bracketed(ctx: *Ctx, p: lw.links.Path) void {
    for (p.components.items()) |c| {
        const t = c.items();
        if (t.len > 1 and t[0] == '<' and t[t.len - 1] == '>') ctx.fail("a path of kind {t} and base {t} holds the component {s}", .{ p.kind, p.base, t });
    }
}

fn pathBases(ctx: *Ctx, doc: *const lw.Doc) void {
    for (lists(doc)) |l| {
        for ((l orelse continue).items.items()) |k| {
            bracketed(ctx, k.path);
            bracketed(ctx, k.library_path);
        }
    }
}

pub const laws = [_]law.Spec{
    .{ .name = "extra_words_decoded", .statement = "no FPEx or BDEx resource of a document stays undecoded: each is a count and a word per link of the front panel's (block diagram's) list", .check = .{ .document = extraDecoded }, .expect = .{ .documents = 1, .violations = 1, .reason = "a snippet whose block diagram links are not decoded, which links_decoded states" } },
    .{ .name = "links_decoded", .statement = "no LIvi, LIfp, LIbd or LIds resource of a document stays undecoded", .check = .{ .document = listsDecoded }, .expect = .{ .documents = 69, .violations = 114, .reason = "66 documents of LabVIEW 8 whose front panel or block diagram is not decoded, which the users of their links name, two that store a path in the PTH2 form, and LABORATORIOS.vi of LabVIEW 7.0, whose LVSR names no VI" } },
    .{ .name = "libraries_decoded", .statement = "no LIBN resource of a document stays undecoded", .check = .{ .document = librariesDecoded } },
    .{ .name = "links_by_kind", .statement = "every VI and control with settings has the links of the VI, its front panel and its block diagram, and no LLB or menu has links", .check = .{ .document = byKind }, .expect = .{ .documents = 69, .violations = 69, .reason = "66 documents of LabVIEW 8 whose front panel or block diagram is not decoded, which the users of their links name, two that store a path in the PTH2 form, and LABORATORIOS.vi of LabVIEW 7.0, whose LVSR names no VI" } },
    .{ .name = "link_users_in_own_heap", .statement = "the users of a link of the front panel are objects of the front panel, and of the block diagram of the block diagram", .check = .{ .document = usersInOwnHeap } },
    .{ .name = "link_path_kinds_named", .statement = "every path of a link has a named kind", .check = .{ .document = pathKindsNamed } },
    .{ .name = "link_path_bases", .statement = "no component of the path of a link or of its library is a name in angle brackets: each such first component of an absolute path, as `<vilib>`, is its base", .check = .{ .document = pathBases } },
    .{ .name = "link_guids", .statement = "every GUID of a link is 36 characters: lowercase hex digits with dashes after the 8th, 12th, 16th and 20th", .check = .{ .document = guids } },
    .{ .name = "link_names_clean", .statement = "every part of the name of every link is non-empty and holds no control character", .check = .{ .document = namesClean } },
    .{ .name = "link_paths_clean", .statement = "no component of the path of a link or of its library holds a control character, and none is empty but the leading components of a relative path", .check = .{ .document = pathsClean }, .expect = .{ .documents = 7, .violations = 16, .reason = "the library of the NEXF links of PicoScope4000aLib, \\Program Files\\Pico Technology\\SDK\\lib\\ps4000a.dll, an absolute path whose first component, the volume, is empty: rooted at no named drive" } },
    .{ .name = "libraries_clean", .statement = "no name of a library that owns a document holds a control character", .check = .{ .document = librariesClean } },
};
