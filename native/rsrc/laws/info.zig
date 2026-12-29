//! DRAFT: The laws of the fonts, history, texts and signatures of a document.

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

const dldr_words = 7;

fn holdsDataSpaceValues(doc: *const lw.Doc) bool {
    for (doc.data_spaces.items()) |d| {
        if (d.values.len != 0) return true;
    }
    for (doc.undecoded.items()) |r| {
        if (std.mem.eql(u8, &r.tag, "DFDS")) return true;
    }
    return false;
}

fn dldrByKind(ctx: *Ctx, doc: *const lw.Doc) void {
    const s = doc.settings orelse return ctx.skip();
    const want = holdsDataSpaceValues(doc) and (s.kind == .standard or s.kind == .facade);
    const w = doc.unknown.dldr.items();
    if (want != (w.len != 0)) ctx.fail("DLDR {s} in a VI of kind {t}", .{ if (w.len != 0) "held" else "absent", s.kind });
    if (w.len == 0) return;
    if (w.len != dldr_words) return ctx.fail("DLDR holds {d} words", .{w.len});
    const v = doc.version() orelse return;
    if (!v.atLeast(8, 0)) return;
    for (w, 0..) |x, k| {
        if (x != @intFromBool(k == 0)) ctx.fail("word {d} of DLDR is {d}", .{ k, x });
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
    const has = doc.fonts != null and doc.history != null and doc.unknown.fpse.len != 0 and doc.unknown.bdse.len != 0;
    switch (doc.kind) {
        .vi, .control => if (doc.settings != null and !has) ctx.fail("a {t} without fonts, history or FPSE and BDSE", .{doc.kind}),
        .llb, .menu => if (doc.fonts != null or doc.history != null or doc.description != null) ctx.fail("a {t} with fonts, history or a description", .{doc.kind}),
    }
}

fn sectionWords(ctx: *Ctx, doc: *const lw.Doc) void {
    const v = doc.version() orelse return ctx.skip();
    if (doc.unknown.fpse.len == 0 and doc.unknown.bdse.len == 0) return ctx.skip();
    const want: usize = if (v.atLeast(9, 0)) 1 else 2;
    if (!v.atLeast(8, 0) or doc.unknown.fpse.len != want or doc.unknown.bdse.len != want) return ctx.fail("{d} and {d} words in a file of {d}.{d}", .{ doc.unknown.fpse.len, doc.unknown.bdse.len, v.major, v.minor });
    if (want == 1 and (doc.unknown.fpse.items()[0] == 0 or doc.unknown.bdse.items()[0] == 0)) ctx.fail("a word 0 in a file of {d}.{d}", .{ v.major, v.minor });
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

fn paneNumbers(ctx: *Ctx, doc: *const lw.Doc) void {
    const numbers = doc.unknown.cpmp orelse return ctx.skip();
    const pane = doc.types.connector_pane orelse return ctx.skip();
    if (pane.*.code != .function) return ctx.fail("the connector pane is of code {t}", .{pane.*.code});
    const n = pane.*.as.function.parameters.len;
    if (numbers.len != n) ctx.fail("{d} numbers for {d} parameters", .{ numbers.len, n });
}

fn gcprZero(ctx: *Ctx, doc: *const lw.Doc) void {
    const b = doc.unknown.gcpr orelse return ctx.skip();
    if (!std.mem.allEqual(u8, b, 0)) ctx.fail("GCPR holds a byte not zero", .{});
}

fn uidLists(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.unknown.nuid == null and doc.unknown.suid == null and doc.unknown.bnid == null) return ctx.skip();
    const bd = doc.block_diagram orelse return ctx.fail("lists without a block diagram", .{});
    if (doc.unknown.nuid) |l| for (l.items()) |o| {
        if (!law.inHeap(bd, o)) ctx.fail("NUID names object {d}, not of the block diagram", .{o.oid});
    };
    for ([_]?*const lw.Slice(lw.info.NumberedObject){ doc.unknown.suid, doc.unknown.bnid }) |list| {
        for ((list orelse continue).items()) |p| {
            if (!law.inHeap(bd, p.object)) ctx.fail("object {d} is not of the block diagram", .{p.object.oid});
        }
    }
}

fn uidsTogether(ctx: *Ctx, doc: *const lw.Doc) void {
    const suid = doc.unknown.suid != null or holds(doc, "SUID");
    const bnid = doc.unknown.bnid != null or holds(doc, "BNID");
    if (!suid and !bnid) return ctx.skip();
    if (suid != bnid) ctx.fail("SUID and BNID apart", .{});
}

fn holds(doc: *const lw.Doc, tag: []const u8) bool {
    for (doc.undecoded.items()) |r| {
        if (std.mem.eql(u8, &r.tag, tag)) return true;
    }
    return false;
}

fn bfalRising(ctx: *Ctx, doc: *const lw.Doc) void {
    const records = (doc.unknown.bfal orelse return ctx.skip()).items();
    for (records[@min(1, records.len)..], 0..) |r, k| {
        if (r.unknown_0 < records[k].unknown_0) return ctx.fail("record {d} falls from {d} to {d}", .{ k + 1, records[k].unknown_0, r.unknown_0 });
    }
}

fn gcdiNests(ctx: *Ctx, doc: *const lw.Doc) void {
    const records = (doc.unknown.gcdi orelse return ctx.skip()).items();
    var depth: usize = 0;
    for (records, 0..) |r, k| switch (r.kind) {
        .open => depth += 1,
        .close => {
            if (depth == 0) return ctx.fail("record {d} closes no scope", .{k});
            depth -= 1;
        },
        .item, _ => {},
    };
    if (depth != 0) ctx.fail("{d} scopes left open", .{depth});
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

fn strDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    if (law.undecoded(ctx, doc, &.{"STR "}) == 0 and doc.unknown.str.len == 0) ctx.skip();
}

fn smallWords(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.help.unknown_hlpx == null and doc.help.unknown_hlpu == null and doc.unknown.cout == null) return ctx.skip();
    for ([_]?*const u32{ doc.help.unknown_hlpx, doc.help.unknown_hlpu }, [_][]const u8{ "HLPX", "HLPU" }) |w, tag| {
        if (w != null and w.?.* != 1) ctx.fail("{s} holds {d}", .{ tag, w.?.* });
    }
}

fn ipsrRising(ctx: *Ctx, doc: *const lw.Doc) void {
    const w = (doc.unknown.ipsr orelse return ctx.skip()).items();
    var code_len: usize = 0;
    for (doc.compiled_code.items()) |c| code_len = @max(code_len, c.bytes.len);
    for (w, 0..) |x, k| {
        if (k > 0 and x <= w[k - 1]) ctx.fail("word {d} does not rise", .{k});
        if (x >= code_len) ctx.fail("word {d} is {d}, past {d} bytes of compiled code", .{ k, x, code_len });
    }
}

fn pairsHold(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.unknown.gtmi == null and doc.unknown.vims == null) return ctx.skip();
    if (doc.unknown.gtmi) |g| for (g.items(), 0..) |p, k| {
        if (k > 0 and p.unknown_0 <= g.items()[k - 1].unknown_0) ctx.fail("GTMI pair {d} does not rise", .{k});
    };
    if (doc.unknown.vims) |v| for (v.items(), 0..) |p, k| {
        if ((p.unknown_0 == 0xffff) == (p.unknown_2 == 0xffff)) ctx.fail("VIMS pair {d} is {x} {x}", .{ k, p.unknown_0, p.unknown_2 });
    };
}

fn facadeRects(ctx: *Ctx, doc: *const lw.Doc) void {
    const r = doc.unknown.fprt orelse return ctx.skip();
    if (doc.settings == null or doc.settings.?.kind != .facade) ctx.fail("FPRT in a VI not a facade", .{});
    if (r.unknown_0 != 0x0800) ctx.fail("FPRT leads with 0x{x}", .{r.unknown_0});
    if (r.bounds.top > r.bounds.bottom or r.bounds.left > r.bounds.right) ctx.fail("FPRT holds no rect", .{});
}

fn memberTexts(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.kind != .llb) return ctx.skip();
    _ = law.undecoded(ctx, doc, &.{ "STRG", "TITL", "STR#" });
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
    _ = law.undecoded(ctx, doc, &.{ "CPST", "FLAG", "LPTH", "PATH", "STR#", "HLPT", "PALM" });
}

fn paletteWords(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.palettes.len == 0) return ctx.skip();
    for (doc.palettes.items()) |p| {
        if (p.unknown_palm) |w| {
            if (w.* != 0) ctx.fail("palette {d} of PALM {d}", .{ p.id, w.* });
        }
        if (p.unknown_flag) |f| {
            if (f.* != 0 and f.* != 2) ctx.fail("palette {d} of FLAG {d}", .{ p.id, f.* });
        }
        if (p.unknown_palm != null and doc.kind != .llb) ctx.fail("palette {d} of PALM in a document of kind {t}", .{ p.id, doc.kind });
    }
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

fn memberNames(ctx: *Ctx, doc: *const lw.Doc) void {
    var any = false;
    for (doc.members.items()) |f| {
        const t = f.unknown_texts orelse continue;
        any = true;
        if (t.len != 1 or !std.mem.eql(u8, t.items()[0].items(), f.name.items())) ctx.fail("the texts of member {d} are not its name alone", .{f.id});
    }
    if (!any) ctx.skip();
}

fn polymorphicMenu(ctx: *Ctx, doc: *const lw.Doc) void {
    const s = doc.settings orelse return ctx.skip();
    if (s.kind != .polymorphic) return if (doc.polymorphic_menu != null) ctx.fail("a menu in a VI of kind {t}", .{s.kind}) else ctx.skip();
    const menu = doc.polymorphic_menu orelse return ctx.fail("a polymorphic VI without a menu", .{});
    var instances: usize = 0;
    if (doc.links.vi) |l| for (l.items.items()) |k| {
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

fn hbinBesideHbuf(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.unknown.hbin == null and doc.unknown.hbuf == null) return ctx.skip();
    if ((doc.unknown.hbin == null) != (doc.unknown.hbuf == null)) ctx.fail("HBIN and HBUF apart", .{});
}

pub const laws = [_]law.Spec{
    .{ .name = "menus_and_tags_decoded", .statement = "no FPTS, BDTS, HBUF or HBIN resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "FPTS", "BDTS", "HBUF", "HBIN" }) }, .expect = .{ .documents = 9, .violations = 10, .reason = "8 FPTS and BDTS resources whose first oid names no object of the document, and 2 whose first oid names an object of the block diagram, whose failure is not examined yet" } },
    .{ .name = "polymorphic_menus", .statement = "a VI holds a polymorphic menu exactly when it is polymorphic, one text per VIVI link", .check = .{ .document = polymorphicMenu } },
    .{ .name = "object_tags_own", .statement = "the objects whose tags FPTS and BDTS hold are of the front panel and the block diagram", .check = .{ .document = objectTagsOwn }, .expect = .{ .documents = 1, .violations = 1, .reason = "one FPTS of a CSM example names an object of the block diagram" } },
    .{ .name = "hbin_beside_hbuf", .statement = "a document holds HBIN exactly when it holds HBUF", .check = .{ .document = hbinBesideHbuf } },
    .{ .name = "member_texts_decoded", .statement = "no STRG, TITL or STR# resource of an LLB stays undecoded: each is of a member, by its id and name", .check = .{ .document = memberTexts } },
    .{ .name = "member_texts_name_members", .statement = "the texts an LLB keeps in STR# of a member are its name alone", .check = .{ .document = memberNames } },
    .{ .name = "palettes_decoded", .statement = "no CPST, FLAG, LPTH, PATH, STR#, HLPT or PALM resource of a menu or an LLB stays undecoded: those of a negative id, or for PALM of an id k the id -1 - k, and of one name are a palette's; CPST holds Pascal strings after a word that counts them, FLAG one byte, LPTH paths after a word that counts them, PATH one path, STR# Pascal strings after a half-word that counts them and HLPT a text after a word that counts its bytes", .check = .{ .document = palettesDecoded } },
    .{ .name = "palette_words", .statement = "PALM, only in an LLB, is the little-endian word 0, and FLAG the byte 0 or 2", .check = .{ .document = paletteWords } },
    .{ .name = "undecoded_tags_named", .statement = "the catalog names the tag of every resource a document leaves undecoded", .check = .{ .document = undecodedNamed }, .expect = .{ .documents = 10, .violations = 16, .reason = "6 OMId, 1 RSID and 9 VIMV resources, tags whose role is not known" } },
    .{ .name = "directory_members", .statement = "no ADir resource of an LLB stays undecoded: it lists every member, the documents and the other files, in order of id by its id and name, a document by the kind its header names, after a word 0, adir, a word 2 and two zero words, each entry with two zero words; the version it lists of a document is of the stage release and of the major version of the document's", .check = .{ .document = listings } },
    .{ .name = "instance_directory", .statement = "no VINS resource of a document with instance VIs stays undecoded: the one of id 0 lists the names of the others in order", .check = .{ .document = instanceDirectory } },
    .{ .name = "small_resources_decoded", .statement = "no HLPW, HLPX, HLPU, IPSR, COUT, GTMI, VIMS, FPRT or DLLP resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "HLPW", "HLPX", "HLPU", "IPSR", "COUT", "GTMI", "VIMS", "FPRT", "DLLP" }) } },
    .{ .name = "small_words", .statement = "HLPX and HLPU hold the little-endian word 1", .check = .{ .document = smallWords } },
    .{ .name = "ipsr_rising", .statement = "the words of IPSR strictly rise and are less than the length of the compiled code", .check = .{ .document = ipsrRising } },
    .{ .name = "word_pairs_hold", .statement = "the first words of the GTMI pairs rise, and exactly one half-word of each VIMS pair is 0xffff", .check = .{ .document = pairsHold } },
    .{ .name = "facade_rects", .statement = "FPRT is held only by a facade VI, leads with 0x0800 and holds a rect", .check = .{ .document = facadeRects } },
    .{ .name = "str_decoded", .statement = "no STR resource of a document stays undecoded: it holds one Pascal string filling it, else a flattened variant", .check = .{ .document = strDecoded }, .expect = .{ .documents = 19, .violations = 25, .reason = "24 STR resources of snippets that hold an image display, led by the bytes 74 03, hold no flattened variant, nor does one of LABORATORIOS.vi of LabVIEW 7.0" } },
    .{ .name = "bookmarks_decoded", .statement = "no BKMK resource of a document stays undecoded", .check = .{ .document = decoded("BKMK") } },
    .{ .name = "bookmarks_on_labels", .statement = "every bookmark names a label of the block diagram, and its name holds #", .check = .{ .document = bookmarksOnDiagram } },
    .{ .name = "uid_lists_decoded", .statement = "no NUID, SUID, BNID, BFAL or GCDI resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "NUID", "SUID", "BNID", "BFAL", "GCDI" }) }, .expect = .{ .documents = 102, .violations = 126, .reason = "96 NUID, 24 SUID and 6 BNID resources name an oid that is no object of the document" } },
    .{ .name = "uid_lists_on_diagram", .statement = "every object NUID, SUID and BNID name is of the block diagram", .check = .{ .document = uidLists } },
    .{ .name = "uid_lists_together", .statement = "a document holds SUID exactly when it holds BNID", .check = .{ .document = uidsTogether } },
    .{ .name = "bfal_rising", .statement = "the first word of every BFAL record is no less than that of the record before", .check = .{ .document = bfalRising } },
    .{ .name = "gcdi_scopes_nest", .statement = "the GCDI records that open and close scopes nest as brackets", .check = .{ .document = gcdiNests } },
    .{ .name = "page_setup_decoded", .statement = "no PRT resource of a document stays undecoded", .check = .{ .document = decoded("PRT ") } },
    .{ .name = "page_setup_words", .statement = "the float at offset 116 of every page setup is one half and its word at 4 is 1 or 0x01000000", .check = .{ .document = pageSetupWords } },
    .{ .name = "pane_numbers_decoded", .statement = "no CPMp or GCPR resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "CPMp", "GCPR" }) } },
    .{ .name = "pane_numbers_per_parameter", .statement = "a document with a connector pane holds, where it holds CPMp, one number per parameter of the pane", .check = .{ .document = paneNumbers } },
    .{ .name = "gcpr_zero", .statement = "every GCPR resource is thirteen zero bytes", .check = .{ .document = gcprZero } },
    .{ .name = "fonts_decoded", .statement = "no FTAB resource of a document stays undecoded", .check = .{ .document = decoded("FTAB") } },
    .{ .name = "history_decoded", .statement = "no HIST resource of a document stays undecoded", .check = .{ .document = decoded("HIST") } },
    .{ .name = "description_decoded", .statement = "no STRG resource of a document stays undecoded", .check = .{ .document = decoded("STRG") }, .expect = .{ .documents = 1, .violations = 318, .reason = "LABORATORIOS.vi of LabVIEW 7.0 holds 318 STRG resources of many ids, whose role is not known" } },
    .{ .name = "window_title_decoded", .statement = "no TITL resource of a document stays undecoded", .check = .{ .document = decoded("TITL") } },
    .{ .name = "help_tag_decoded", .statement = "no HLPT resource of a document stays undecoded", .check = .{ .document = decoded("HLPT") } },
    .{ .name = "signatures_decoded", .statement = "no RTSG resource of a document stays undecoded", .check = .{ .document = decoded("RTSG") } },
    .{ .name = "section_words_decoded", .statement = "no FPSE or BDSE resource of a document stays undecoded", .check = .{ .document = decoded("FPSE") } },
    .{ .name = "max_oid_computed", .statement = "no MUID resource of a document stays undecoded: it is the largest oid of the front panel and the block diagram", .check = .{ .document = decoded("MUID") }, .expect = .{ .documents = 79, .violations = 79, .reason = "the 79 documents whose heaps are in the compact form, which keeps uids apart in an order not decoded" } },
    .{ .name = "digests_decoded", .statement = "no BDPW, SCSR, CCSG or OBSG resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "BDPW", "SCSR", "CCSG", "OBSG" }) } },
    .{ .name = "words_decoded", .statement = "no VPDP or DLDR resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "VPDP", "DLDR" }) } },
    .{ .name = "symbols_decoded", .statement = "no CCST or CPSP resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "CCST", "CPSP" }) } },
    .{ .name = "tags_decoded", .statement = "no VITS resource of a document stays undecoded", .check = .{ .document = decoded("VITS") }, .expect = .{ .documents = 1, .violations = 1, .reason = "LABORATORIOS.vi of LabVIEW 7.0 holds tags of the form before 8.0, whose types nest inline, which the library does not read" } },
    .{ .name = "icon_edits_decoded", .statement = "every tag NI_IconEditor holds an icon edit and no other tag does: an object of a LabVIEW class whose layers each frame their picture", .check = .{ .document = iconEdits }, .expect = .{ .documents = 145, .violations = 145, .reason = "strings whose leading version ends in a line feed and a byte 1 (140) or 2 (3), and 2 of version 9.0b30 in a carriage return the class follows at once, rather than a carriage return and a zero byte: forms not framed" } },
    .{ .name = "icon_layer_forms", .statement = "a picture of an icon edit's layer read as one drawing instruction holds at least (bottom - top) * (right - left) * depth / 8 bytes of pixels", .check = .{ .document = layerForms } },
    .{ .name = "folded_objects_decoded", .statement = "no CNST or LPIN resource of a document stays undecoded: each names objects of the document", .check = .{ .document = decodedAll(&.{ "CNST", "LPIN" }) } },
    .{ .name = "folded_objects_on_diagram", .statement = "the objects CNST and LPIN name are objects of the block diagram", .check = .{ .document = foldedOnDiagram } },
    .{ .name = "paths_decoded", .statement = "no HLPP or RTMP resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "HLPP", "RTMP" }) } },
    .{ .name = "max_oid_with_heaps", .statement = "every document whose front panel and block diagram are decoded keeps no MUID resource undecoded", .check = .{ .document = maxOidWithHeaps } },
    .{ .name = "info_by_kind", .statement = "every VI and control with settings has fonts, a history and the FPSE and BDSE words, and no LLB or menu has fonts, a history or a description", .check = .{ .document = byKind }, .expect = .{ .documents = 1, .violations = 1, .reason = "LABORATORIOS.vi of LabVIEW 7.0 holds no FPSE or BDSE" } },
    .{ .name = "section_words_by_version", .statement = "FPSE and BDSE hold two words in a file of LabVIEW 8 and one, never 0, from 9.0; no earlier file holds them", .check = .{ .document = sectionWords } },
    .{ .name = "folded_in_while_loops", .statement = "the nearest structure that holds an object CNST names, where one does, is a While Loop or a Timed Loop (class timed_loop_node)", .check = .{ .document = foldedInWhileLoops } },
    .{ .name = "dldr_by_kind", .statement = "a VI holds DLDR exactly when it is a standard or facade VI that holds the values of a data space (DFDS); it is seven words, in a file of LabVIEW 8.0 or later 1 and six zeros", .check = .{ .document = dldrByKind } },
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
