//! DRAFT: The laws of the links and the libraries of a document.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

/// DRAFT: The links of the VI as a whole, its front panel, its block diagram and its data space.
fn lists(vi: *const lw.Vi) [4]lw.Slice(lw.links.Link) {
    return .{ vi.links, vi.front_panel.links, vi.block_diagram.links, vi.data_space_links };
}

fn listsDecoded(ctx: *Ctx, doc: *const lw.Doc, _: *const lw.Vi) void {
    _ = law.undecoded(ctx, doc, &.{ "LIvi", "LIfp", "LIbd", "LIds" });
}

fn librariesDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (law.undecoded(ctx, doc, &.{"LIBN"}) == 0 and vi.libraries.len == 0) ctx.skip();
}

fn usersInOwnHeap(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    const roots = [_]?*const lw.tree.Object{ null, vi.front_panel.root, vi.block_diagram.root, null };
    var any = false;
    for (lists(vi), roots) |l, r| {
        const list = l;
        const root = r orelse continue;
        any = true;
        for (list.items()) |link| {
            for (link.users()) |u| {
                if (!law.inHeap(root, u)) ctx.fail("a {t} link names object {d} of another heap", .{ link.kind, u.oid });
            }
        }
    }
    if (!any) ctx.skip();
}

const PathKinds = struct {
    ctx: *Ctx,

    pub fn path(v: *PathKinds, p: lw.links.Path) void {
        if (std.enums.tagName(lw.links.Path.Kind, p.kind) == null) v.ctx.fail("a path of kind {d}", .{@backingInt(p.kind)});
    }
};

fn pathKindsNamed(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var any = false;
    var v: PathKinds = .{ .ctx = ctx };
    for (lists(vi)) |l| {
        for (l.items()) |link| {
            any = true;
            law.walk(link, &v);
        }
    }
    if (!any) ctx.skip();
}

/// DRAFT: The GUID a link of `vi` records, or empty.
fn guidOf(link: *const lw.links.Link) []const u8 {
    return switch (link.kind.holds()) {
        .standard_vi => link.as.standard_vi.guid.items(),
        .generic_vi => link.as.generic_vi.guid.items(),
        .generic_call => link.as.generic_call.guid.items(),
        .none, .typed, .use, .vi_use, .static_vi, .instantiation, .xnode_vi, .instantiation_call, .data_space_use, .data_space_call, .interface, .interface_use, .type_library, .assembly, .assembly_use, .class, .class_use, .library_call, .data_space_library_call, .conditional_symbol, .conditional_symbol_use, .io_variable, .shared_variable, .resource_file => "",
    };
}

fn guids(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var any = false;
    for (lists(vi)) |l| {
        for (l.items()) |*link| {
            const g = guidOf(link);
            if (g.len == 0) continue;
            any = true;
            for (g, 0..) |b, k| {
                const dash = k == 8 or k == 13 or k == 18 or k == 23;
                if (if (dash) b != '-' else !std.ascii.isDigit(b) and (b < 'a' or b > 'f')) {
                    ctx.fail("the GUID {s} is not 36 characters of hex digits and dashes", .{g});
                    break;
                }
            }
        }
    }
    if (!any) ctx.skip();
}

fn clean(text: []const u8) bool {
    for (text) |b| {
        if (b < ' ' or b == 0x7f) return false;
    }
    return true;
}

fn namesClean(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var any = false;
    for (lists(vi)) |l| {
        for (l.items()) |link| {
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

const CleanPaths = struct {
    ctx: *Ctx,

    pub fn path(v: *CleanPaths, p: lw.links.Path) void {
        pathClean(v.ctx, p);
    }
};

fn pathsClean(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var any = false;
    var v: CleanPaths = .{ .ctx = ctx };
    for (lists(vi)) |l| {
        for (l.items()) |link| {
            any = true;
            law.walk(link, &v);
        }
    }
    if (!any) ctx.skip();
}

fn librariesClean(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.libraries.len == 0) return ctx.skip();
    for (vi.libraries.items()) |l| {
        if (!clean(l.items())) ctx.fail("the library name '{s}' holds a control character", .{l.items()});
    }
}

const Bases = struct {
    ctx: *Ctx,

    pub fn path(v: *Bases, p: lw.links.Path) void {
        for (p.components.items()) |c| {
            const t = c.items();
            if (t.len > 1 and t[0] == '<' and t[t.len - 1] == '>') v.ctx.fail("a path of kind {t} and base {t} holds the component {s}", .{ p.kind, p.base, t });
        }
    }
};

fn pathBases(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var v: Bases = .{ .ctx = ctx };
    for (lists(vi)) |l| {
        for (l.items()) |k| law.walk(k, &v);
    }
}

fn last(name: lw.Slice(lw.Slice(u8))) []const u8 {
    return if (name.len == 0) "" else name.items()[name.len - 1].items();
}

fn typesOfTargets(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var any = false;
    for (lists(vi), 0..) |l, at| {
        for (l.items()) |*link| {
            const typed = link.typed() orelse continue;
            any = true;
            const k = link.kind;
            const holds = k == .xnvi or k == .iuiv or (at == 0 and (k == .vicc or k == .vivi or k == .vipv or k == .bsvr or k == .vigv or k == .viiv));
            const t = (typed.type orelse {
                if (holds) ctx.fail("a {t} link records no type", .{k});
                continue;
            }).*;
            if (!holds) {
                ctx.fail("a {t} link of list {d} records a type", .{ k, at });
                continue;
            }
            const fits = if (k == .vicc)
                t.code.shape() == .typedef and std.mem.eql(u8, last(t.as.typedef.name), last(link.name))
            else if (k == .vipv)
                t.code == .poly_vi
            else if (k == .bsvr)
                t.code == .function or t.code == .refnum
            else if (k == .vivi)
                t.code == .function or t.code == .cluster
            else
                t.code == .function;
            if (!fits) ctx.fail("a {t} link records a type of code {t}", .{ k, t.code });
        }
    }
    if (!any) ctx.skip();
}

fn usesNameUsers(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var any = false;
    for ([_]lw.Slice(lw.links.Link){ vi.front_panel.links, vi.block_diagram.links }) |l| {
        for (l.items()) |*link| {
            if (link.kind.holds() != .vi_use) continue;
            any = true;
            if (link.users().len == 0) ctx.fail("a {t} link names no object", .{link.kind});
        }
    }
    if (!any) ctx.skip();
}

pub const laws = [_]law.Spec{
    .{ .name = "link_types", .statement = "a typed link records the type of its target exactly where it is a VI's own link to a VI or a type (VICC, VIVI, VIPV, BSVR, VIGV, VIIV) or a link of an XNode (XNVI, IUIV): of a VICC link a type definition of the name of its target, of a VIPV link the type of a polymorphic VI, of a BSVR link a connector pane or a refnum, of a VIVI link a connector pane or a cluster, of the others a connector pane", .check = .{ .vi = typesOfTargets } },
    .{ .name = "vi_uses_name_users", .statement = "every use of a VI or a type definition by objects (IUVI, TDCC, PUPV, SVVI) names an object", .check = .{ .vi = usesNameUsers } },
    .{ .name = "links_decoded", .statement = "no LIvi, LIfp, LIbd or LIds resource of a document stays undecoded", .check = .{ .vi = listsDecoded }, .expect = .{ .documents = 69, .violations = 114, .reason = "66 documents of LabVIEW 8 whose front panel or block diagram is not decoded, which the users of their links name, two that store a path in the PTH2 form, and LABORATORIOS.vi of LabVIEW 7.0, whose LVSR names no VI" } },
    .{ .name = "libraries_decoded", .statement = "no LIBN resource of a VI or a control stays undecoded", .check = .{ .vi = librariesDecoded } },
    .{ .name = "link_users_in_own_heap", .statement = "the users of a link of the front panel are objects of the front panel, and of the block diagram of the block diagram", .check = .{ .vi = usersInOwnHeap } },
    .{ .name = "link_path_kinds_named", .statement = "every path of a link has a named kind", .check = .{ .vi = pathKindsNamed } },
    .{ .name = "link_path_bases", .statement = "no component of the path of a link or of its library is a name in angle brackets: each such first component of an absolute path, as `<vilib>`, is its base", .check = .{ .vi = pathBases } },
    .{ .name = "link_guids", .statement = "every GUID of a link is 36 characters: lowercase hex digits with dashes after the 8th, 12th, 16th and 20th", .check = .{ .vi = guids } },
    .{ .name = "link_names_clean", .statement = "every part of the name of every link is non-empty and holds no control character", .check = .{ .vi = namesClean } },
    .{ .name = "link_paths_clean", .statement = "no component of the path of a link or of its library holds a control character, and none is empty but the leading components of a relative path", .check = .{ .vi = pathsClean }, .expect = .{ .documents = 7, .violations = 16, .reason = "the library of the NEXF links of PicoScope4000aLib, \\Program Files\\Pico Technology\\SDK\\lib\\ps4000a.dll, an absolute path whose first component, the volume, is empty: rooted at no named drive" } },
    .{ .name = "libraries_clean", .statement = "no name of a library that owns a document holds a control character", .check = .{ .vi = librariesClean } },
};
