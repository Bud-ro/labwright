//! DRAFT: The laws of the fonts, history, texts and password digests of a document.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

fn decoded(comptime tag: []const u8) fn (*Ctx, *const lw.Doc) void {
    return struct {
        fn check(ctx: *Ctx, doc: *const lw.Doc) void {
            if (law.undecoded(ctx, doc, &.{tag}) == 0 and doc.settings == null) ctx.skip();
        }
    }.check;
}

fn decodedAll(comptime tags: []const []const u8) fn (*Ctx, *const lw.Doc) void {
    return struct {
        fn check(ctx: *Ctx, doc: *const lw.Doc) void {
            if (law.undecoded(ctx, doc, tags) == 0 and doc.settings == null) ctx.skip();
        }
    }.check;
}

fn foldedOnDiagram(ctx: *Ctx, doc: *const lw.Doc) void {
    const bd = doc.block_diagram orelse return ctx.skip();
    if (doc.constant_folded == null and doc.loop_invariant == null) return ctx.skip();
    for ([_]?*const lw.Slice(*const lw.tree.Object){ doc.constant_folded, doc.loop_invariant }) |all| {
        for ((all orelse continue).items()) |o| {
            if (!law.inHeap(bd, o)) ctx.fail("object {d} is not of the block diagram", .{o.oid});
        }
    }
}

/// DRAFT: The class of the nearest structure that holds `o` and is not itself the root's, or null.
fn nearestStructure(o: *const lw.tree.Object) ?lw.catalog.Class {
    var at = o.owner;
    while (at) |x| : (at = x.owner) {
        switch (x.kind) {
            .structure, .loop, .flat_sequence, .case_structure => if (x.owner != null) return x.class,
            else => {},
        }
    }
    return null;
}

fn foldedInWhileLoops(ctx: *Ctx, doc: *const lw.Doc) void {
    const all = doc.constant_folded orelse return ctx.skip();
    for (all.items()) |o| {
        const s = nearestStructure(o) orelse continue;
        if (s != .while_loop and s != .timed_loop_node) ctx.fail("folded object {d} lies in a structure of class {t}", .{ o.oid, s });
    }
}

fn helpPaths(ctx: *Ctx, doc: *const lw.Doc) void {
    const p = doc.help.path orelse return ctx.skip();
    const c = p.components.items();
    const in_help_dir = p.kind == .absolute and p.base == .file_system and c.len != 0 and std.mem.eql(u8, c[0].items(), "<helpdir>");
    const none = c.len == 1 and std.mem.eql(u8, c[0].items(), "<Not A Path>");
    if (!in_help_dir and !none) ctx.fail("a help path of kind {t} and {d} components", .{ p.kind, c.len });
}

fn runTimeMenus(ctx: *Ctx, doc: *const lw.Doc) void {
    const p = doc.run_time_menu orelse return ctx.skip();
    const c = p.components.items();
    if (c.len == 0 or !std.mem.endsWith(u8, c[c.len - 1].items(), ".rtm")) ctx.fail("a run-time menu path of kind {t} and {d} components", .{ p.kind, c.len });
}

fn maxOidWithHeaps(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.front_panel == null or doc.block_diagram == null) return ctx.skip();
    _ = law.undecoded(ctx, doc, &.{"MUID"});
}

fn byKind(ctx: *Ctx, doc: *const lw.Doc) void {
    const has = doc.fonts != null and doc.history != null;
    switch (doc.kind) {
        .vi, .control => if (doc.settings != null and !has) ctx.fail("a {t} without fonts or a history", .{doc.kind}),
        .llb, .menu => if (doc.fonts != null or doc.history != null or doc.description != null) ctx.fail("a {t} with fonts, history or a description", .{doc.kind}),
    }
}

fn fontsNamed(ctx: *Ctx, doc: *const lw.Doc) void {
    const f = doc.fonts orelse return ctx.skip();
    if (f.items.len < 3) ctx.fail("{d} fonts", .{f.items.len});
}

fn pageSetupWords(ctx: *Ctx, doc: *const lw.Doc) void {
    const p = doc.page_setup orelse return ctx.skip();
    if (p.unknown_116 != 0.5) ctx.fail("the float at 116 is {d}", .{p.unknown_116});
    if (p.unknown_4 != 1 and p.unknown_4 != 0x01000000) ctx.fail("the word at 4 is 0x{x}", .{p.unknown_4});
}

fn bookmarksOnDiagram(ctx: *Ctx, doc: *const lw.Doc) void {
    const b = doc.bookmarks orelse return ctx.skip();
    const bd = doc.block_diagram orelse return ctx.fail("bookmarks without a block diagram", .{});
    for (b.unknown_numbered.items()) |n| check(ctx, bd, n.bookmark);
    for (b.items.items()) |x| check(ctx, bd, x);
}

fn check(ctx: *Ctx, bd: *const lw.tree.Heap, b: lw.info.Bookmarks.Bookmark) void {
    if (b.label.kind != .label or !law.inHeap(bd, b.label)) ctx.fail("bookmark {s} names object {d}, no label of the block diagram", .{ b.name.items(), b.label.oid });
    if (std.mem.findScalar(u8, b.name.items(), '#') == null) ctx.fail("bookmark {s} holds no #", .{b.name.items()});
}

fn memberTexts(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.kind != .llb) return ctx.skip();
    _ = law.undecoded(ctx, doc, &.{ "STRG", "TITL" });
}

fn listings(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.kind != .llb) return ctx.skip();
    _ = law.undecoded(ctx, doc, &.{"ADir"});
    for (doc.members.items()) |f| {
        const l = f.listing orelse continue;
        const v = f.doc.version() orelse continue;
        if (l.version.major != v.major or l.version.stage != .release) ctx.fail("member {d} listed of version {d}.{d}.{d} stage {t}, saved by {d}.{d}.{d}", .{ f.id, l.version.major, l.version.minor, l.version.patch, l.version.stage, v.major, v.minor, v.patch });
    }
}

fn palettesDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.kind != .llb and doc.kind != .menu) return ctx.skip();
    _ = law.undecoded(ctx, doc, &.{"HLPT"});
}

fn undecodedNamed(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.undecoded.len == 0) return ctx.skip();
    for (doc.undecoded.items()) |r| {
        for (lw.catalog.tag_names) |t| {
            if (std.mem.eql(u8, &t.tag, &r.tag)) break;
        } else ctx.fail("{s} {d} of a tag the catalog does not name", .{ &r.tag, r.id });
    }
}

fn instanceDirectory(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.instances.len == 0) return ctx.skip();
    for (doc.undecoded.items()) |r| {
        if (std.mem.eql(u8, &r.tag, "VINS")) ctx.fail("VINS {d} is undecoded", .{r.id});
    }
}

fn polymorphicMenu(ctx: *Ctx, doc: *const lw.Doc) void {
    const s = doc.settings orelse return ctx.skip();
    if (s.kind != .polymorphic) return if (doc.polymorphic_menu != null) ctx.fail("a menu in a VI of kind {t}", .{s.kind}) else ctx.skip();
    const menu = doc.polymorphic_menu orelse return ctx.fail("a polymorphic VI without a menu", .{});
    var instances: usize = 0;
    if (doc.links.vi) |l| for (l.items()) |k| {
        if (k.kind == .vivi) instances += 1;
    };
    if (menu.len != instances) ctx.fail("{d} texts for {d} instances", .{ menu.len, instances });
}

fn objectTagsOwn(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.panel_tags == null and doc.diagram_tags == null) return ctx.skip();
    for ([_]?*const lw.Slice(lw.info.ObjectTags){ doc.panel_tags, doc.diagram_tags }, [_]?*const lw.tree.Heap{ doc.front_panel, doc.block_diagram }) |all, heap| {
        for ((all orelse continue).items()) |t| {
            if (heap == null or !law.inHeap(heap.?, t.object)) ctx.fail("tags of object {d}, not of its heap", .{t.object.oid});
        }
    }
}

pub const laws = [_]law.Spec{
    .{ .name = "menus_and_tags_decoded", .statement = "no FPTS or BDTS resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "FPTS", "BDTS" }) }, .expect = .{ .documents = 9, .violations = 10, .reason = "8 FPTS and BDTS resources whose first oid names no object of the document, and 2 whose first oid names an object of the block diagram, whose failure is not examined yet" } },
    .{ .name = "polymorphic_menus", .statement = "a VI holds a polymorphic menu exactly when it is polymorphic, one text per VIVI link", .check = .{ .document = polymorphicMenu } },
    .{ .name = "object_tags_own", .statement = "the objects whose tags FPTS and BDTS hold are of the front panel and the block diagram", .check = .{ .document = objectTagsOwn }, .expect = .{ .documents = 1, .violations = 1, .reason = "one FPTS of a CSM example names an object of the block diagram" } },
    .{ .name = "member_texts_decoded", .statement = "no STRG or TITL resource of an LLB stays undecoded: each is of a member, by its id and name", .check = .{ .document = memberTexts } },
    .{ .name = "palettes_decoded", .statement = "no HLPT resource of a menu or an LLB stays undecoded: one of a negative id and a name is the help tag of a palette, a text after a word that counts its bytes", .check = .{ .document = palettesDecoded } },
    .{ .name = "undecoded_tags_named", .statement = "the catalog names the tag of every resource a document leaves undecoded", .check = .{ .document = undecodedNamed }, .expect = .{ .documents = 10, .violations = 16, .reason = "6 OMId, 1 RSID and 9 VIMV resources, tags whose role is not known" } },
    .{ .name = "directory_members", .statement = "no ADir resource of an LLB stays undecoded: it lists every member, the documents and the other files, in order of id by its id and name, a document by the kind its header names, after a word 0, adir, a word 2 and two zero words, each entry with two zero words; the version it lists of a document is of the stage release and of the major version of the document's", .check = .{ .document = listings } },
    .{ .name = "instance_directory", .statement = "no VINS resource of a document with instance VIs stays undecoded: the one of id 0 lists the names of the others in order", .check = .{ .document = instanceDirectory } },
    .{ .name = "small_resources_decoded", .statement = "no HLPW resource of a document stays undecoded", .check = .{ .document = decoded("HLPW") }, .expect = .{ .documents = 78, .violations = 78, .reason = "78 HLPW resources whose text zero bytes follow up to a multiple of 32 bytes, which the model does not hold" } },
    .{ .name = "bookmarks_decoded", .statement = "no BKMK resource of a document stays undecoded", .check = .{ .document = decoded("BKMK") } },
    .{ .name = "bookmarks_on_labels", .statement = "every bookmark names a label of the block diagram, and its name holds #", .check = .{ .document = bookmarksOnDiagram } },
    .{ .name = "page_setup_decoded", .statement = "no PRT resource of a document stays undecoded", .check = .{ .document = decoded("PRT ") } },
    .{ .name = "page_setup_words", .statement = "the float at offset 116 of every page setup is one half and its word at 4 is 1 or 0x01000000", .check = .{ .document = pageSetupWords } },
    .{ .name = "fonts_decoded", .statement = "no FTAB resource of a document stays undecoded", .check = .{ .document = decoded("FTAB") } },
    .{ .name = "history_decoded", .statement = "no HIST resource of a document stays undecoded", .check = .{ .document = decoded("HIST") } },
    .{ .name = "description_decoded", .statement = "no STRG resource of a document stays undecoded", .check = .{ .document = decoded("STRG") }, .expect = .{ .documents = 67, .violations = 384, .reason = "LABORATORIOS.vi of LabVIEW 7.0 holds 318 STRG resources of many ids, whose role is not known, and 66 STRG resources hold a text zero bytes follow up to a multiple of 32 bytes, which the model does not hold" } },
    .{ .name = "window_title_decoded", .statement = "no TITL resource of a document stays undecoded", .check = .{ .document = decoded("TITL") } },
    .{ .name = "help_tag_decoded", .statement = "no HLPT resource of a document stays undecoded", .check = .{ .document = decoded("HLPT") } },
    .{ .name = "max_oid_computed", .statement = "no MUID resource of a document stays undecoded: it is the largest oid of the front panel and the block diagram", .check = .{ .document = decoded("MUID") }, .expect = .{ .documents = 79, .violations = 79, .reason = "the 79 documents whose heaps are in the compact form, which keeps uids apart in an order not decoded" } },
    .{ .name = "digests_decoded", .statement = "no BDPW resource of a document stays undecoded", .check = .{ .document = decoded("BDPW") } },
    .{ .name = "symbols_decoded", .statement = "no CCST or CPSP resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "CCST", "CPSP" }) } },
    .{ .name = "tags_decoded", .statement = "no VITS resource of a document stays undecoded", .check = .{ .document = decoded("VITS") }, .expect = .{ .documents = 1, .violations = 1, .reason = "LABORATORIOS.vi of LabVIEW 7.0 holds tags of the form before 8.0, whose types nest inline, which the library does not read" } },
    .{ .name = "icon_edits_decoded", .statement = "every tag NI_IconEditor holds an icon edit and no other tag does: an object of a LabVIEW class whose layers each frame their picture", .check = .{ .document = iconEdits }, .expect = .{ .documents = 145, .violations = 145, .reason = "strings whose leading version ends in a line feed and a byte 1 (140) or 2 (3), and 2 of version 9.0b30 in a carriage return the class follows at once, rather than a carriage return and a zero byte: forms not framed" } },
    .{ .name = "icon_layer_forms", .statement = "a picture of an icon edit's layer read as one drawing instruction holds at least (bottom - top) * (right - left) * depth / 8 bytes of pixels", .check = .{ .document = layerForms } },
    .{ .name = "folded_objects_decoded", .statement = "no CNST or LPIN resource of a document stays undecoded: each names objects of the document", .check = .{ .document = decodedAll(&.{ "CNST", "LPIN" }) } },
    .{ .name = "folded_objects_on_diagram", .statement = "the objects CNST and LPIN name are objects of the block diagram", .check = .{ .document = foldedOnDiagram } },
    .{ .name = "paths_decoded", .statement = "no HLPP or RTMP resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "HLPP", "RTMP" }) } },
    .{ .name = "max_oid_with_heaps", .statement = "every document whose front panel and block diagram are decoded keeps no MUID resource undecoded", .check = .{ .document = maxOidWithHeaps } },
    .{ .name = "info_by_kind", .statement = "every VI and control with settings has fonts and a history, and no LLB or menu has fonts, a history or a description", .check = .{ .document = byKind } },
    .{ .name = "folded_in_while_loops", .statement = "the nearest structure that holds an object CNST names, where one does, is a While Loop or a Timed Loop (class timed_loop_node)", .check = .{ .document = foldedInWhileLoops } },
    .{ .name = "help_paths_in_help_dir", .statement = "the help path of a VI is an absolute path whose first component is <helpdir>, or holds the one component <Not A Path>", .check = .{ .document = helpPaths } },
    .{ .name = "run_time_menus_rtm", .statement = "the last component of the path of the run-time menu of a VI ends in .rtm", .check = .{ .document = runTimeMenus } },
    .{ .name = "fonts_predefined", .statement = "every font table holds at least the three predefined fonts", .check = .{ .document = fontsNamed } },
};

fn eachTag(doc: *const lw.Doc, context: anytype, comptime visit: fn (@TypeOf(context), *const lw.info.NamedValue) void) void {
    if (doc.tags) |all| {
        for (all.items()) |*t| visit(context, t);
    }
    for ([_]?*const lw.Slice(lw.info.ObjectTags){ doc.panel_tags, doc.diagram_tags }) |objects| {
        for ((objects orelse continue).items()) |o| {
            for (o.tags.items()) |*t| visit(context, t);
        }
    }
}

fn iconEdits(ctx: *Ctx, doc: *const lw.Doc) void {
    var seen = false;
    eachTag(doc, .{ ctx, &seen }, struct {
        fn visit(c: struct { *Ctx, *bool }, t: *const lw.info.NamedValue) void {
            const named = std.mem.eql(u8, t.name.items(), "NI_IconEditor");
            if (named) c[1].* = true;
            if (named and t.icon_edit == null) c[0].fail("a tag NI_IconEditor holds no icon edit: {s}", .{leadOf(t.value.value)});
            if (!named and t.icon_edit != null) c[0].fail("a tag '{s}' holds an icon edit", .{t.name.items()});
        }
    }.visit);
    if (!seen) ctx.skip();
}

/// DRAFT: The line break and the byte after the text that leads the bytes of `v`.
fn leadOf(v: lw.types.Data) []const u8 {
    if (v.kind != .bytes) return "no bytes";
    const b = v.as.bytes.items();
    const k = std.mem.findAny(u8, b, "\r\n") orelse return "no line break";
    if (b.len - k < 2) return "nothing after the line break";
    if (b[k] == '\n' and b[k + 1] == 1) return "a line feed and a byte 1";
    if (b[k] == '\n' and b[k + 1] == 2) return "a line feed and a byte 2";
    return "another line break";
}

fn layerForms(ctx: *Ctx, doc: *const lw.Doc) void {
    var seen = false;
    eachTag(doc, .{ ctx, &seen }, struct {
        fn visit(c: struct { *Ctx, *bool }, t: *const lw.info.NamedValue) void {
            const edit = t.icon_edit orelse return;
            c[1].* = true;
            for (edit.layers.items()) |l| {
                const p = l.picture;
                if (p.form == .other) continue;
                const b = p.bounds;
                const area = @as(i64, b.bottom - b.top) * (b.right - b.left);
                if (area < 0 or p.pixels.len * 8 < @as(u64, @intCast(area)) * p.depth) c[0].fail("layer '{s}' of {d} bytes of pixels for {d} pixels of depth {d}", .{ l.name.items(), p.pixels.len, area, p.depth });
            }
        }
    }.visit);
    if (!seen) ctx.skip();
}
