//! DRAFT: The laws of the fonts, history, texts and signatures of a document.

const std = @import("std");

const internal = @import("labwright_rsrc_next");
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
    for ([_]?*const lw.Slice(*const lw.Object){ doc.constant_folded, doc.loop_invariant }) |all| {
        for ((all orelse continue).items()) |o| {
            if (!law.inHeap(bd, o)) ctx.fail("object {d} is not of the block diagram", .{o.oid});
        }
    }
}

/// DRAFT: The class of the nearest structure that holds `o` and is not itself the root's, or null.
fn nearestStructure(o: *const lw.Object) ?lw.catalog.Class {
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
    const w = doc.unknown_dldr.items();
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
    const p = doc.help_path orelse return ctx.skip();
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
    const has = doc.fonts != null and doc.history != null and doc.unknown_fpse.len != 0 and doc.unknown_bdse.len != 0;
    switch (doc.kind) {
        .vi, .control => if (doc.settings != null and !has) ctx.fail("a {t} without fonts, history or FPSE and BDSE", .{doc.kind}),
        .llb, .menu => if (doc.fonts != null or doc.history != null or doc.description.len != 0) ctx.fail("a {t} with fonts, history or a description", .{doc.kind}),
    }
}

fn sectionWords(ctx: *Ctx, doc: *const lw.Doc) void {
    const v = doc.version() orelse return ctx.skip();
    if (doc.unknown_fpse.len == 0 and doc.unknown_bdse.len == 0) return ctx.skip();
    const want: usize = if (v.atLeast(9, 0)) 1 else 2;
    if (!v.atLeast(8, 0) or doc.unknown_fpse.len != want or doc.unknown_bdse.len != want) return ctx.fail("{d} and {d} words in a file of {d}.{d}", .{ doc.unknown_fpse.len, doc.unknown_bdse.len, v.major, v.minor });
    if (want == 1 and (doc.unknown_fpse.items()[0] == 0 or doc.unknown_bdse.items()[0] == 0)) ctx.fail("a word 0 in a file of {d}.{d}", .{ v.major, v.minor });
}

fn fontsNamed(ctx: *Ctx, doc: *const lw.Doc) void {
    const f = doc.fonts orelse return ctx.skip();
    if (f.items.len < 3) ctx.fail("{d} fonts", .{f.items.len});
}

pub const laws = [_]law.Spec{
    .{ .name = "fonts_decoded", .statement = "no FTAB resource of a document stays undecoded", .check = .{ .document = decoded("FTAB") } },
    .{ .name = "history_decoded", .statement = "no HIST resource of a document stays undecoded", .check = .{ .document = decoded("HIST") } },
    .{ .name = "description_decoded", .statement = "no STRG resource of a document stays undecoded", .check = .{ .document = decoded("STRG") }, .expect = .{ .documents = 86, .violations = 495, .reason = "66 descriptions end in zero bytes past the count of their text, how many is not known; 19 LLBs and one menu hold 429 named descriptions of many ids, which the model does not hold yet" } },
    .{ .name = "window_title_decoded", .statement = "no TITL resource of a document stays undecoded", .check = .{ .document = decoded("TITL") }, .expect = .{ .documents = 19, .violations = 55, .reason = "19 LLBs hold 55 named window titles of many ids, which the model does not hold yet" } },
    .{ .name = "help_tag_decoded", .statement = "no HLPT resource of a document stays undecoded", .check = .{ .document = decoded("HLPT") }, .expect = .{ .documents = 1, .violations = 1, .reason = "a menu holds a named help tag of id -1, which the model does not hold yet" } },
    .{ .name = "signatures_decoded", .statement = "no RTSG resource of a document stays undecoded", .check = .{ .document = decoded("RTSG") } },
    .{ .name = "section_words_decoded", .statement = "no FPSE or BDSE resource of a document stays undecoded", .check = .{ .document = decoded("FPSE") } },
    .{ .name = "max_oid_computed", .statement = "no MUID resource of a document stays undecoded: it is the largest oid of the front panel and the block diagram", .check = .{ .document = decoded("MUID") }, .expect = .{ .documents = 79, .violations = 79, .reason = "79 documents whose front panel and block diagram are not decoded, which max_oid_with_heaps confirms" } },
    .{ .name = "digests_decoded", .statement = "no BDPW, SCSR, CCSG or OBSG resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "BDPW", "SCSR", "CCSG", "OBSG" }) } },
    .{ .name = "words_decoded", .statement = "no VPDP or DLDR resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "VPDP", "DLDR" }) } },
    .{ .name = "symbols_decoded", .statement = "no CCST or CPSP resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "CCST", "CPSP" }) } },
    .{ .name = "tags_decoded", .statement = "no VITS resource of a document stays undecoded", .check = .{ .document = decoded("VITS") }, .expect = .{ .documents = 1, .violations = 1, .reason = "LABORATORIOS.vi of LabVIEW 7.0 holds tags of the form before 8.0, whose types nest inline, which the library does not read" } },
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
