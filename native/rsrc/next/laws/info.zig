//! DRAFT: The laws of the fonts, history, texts and signatures of a document.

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
    if (doc.unknown_fpse.len == 0) return ctx.skip();
    const want: usize = if (v.atLeast(9, 0)) 1 else 2;
    if (doc.unknown_fpse.len != want or doc.unknown_bdse.len != want) ctx.fail("{d} and {d} words in a file of {d}.{d}", .{ doc.unknown_fpse.len, doc.unknown_bdse.len, v.major, v.minor });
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
    .{ .name = "folded_objects_decoded", .statement = "no CNST or LPIN resource of a document stays undecoded: each names objects of the document", .check = .{ .document = decodedAll(&.{ "CNST", "LPIN" }) } },
    .{ .name = "folded_objects_on_diagram", .statement = "the objects CNST and LPIN name are objects of the block diagram", .check = .{ .document = foldedOnDiagram } },
    .{ .name = "paths_decoded", .statement = "no HLPP or RTMP resource of a document stays undecoded", .check = .{ .document = decodedAll(&.{ "HLPP", "RTMP" }) } },
    .{ .name = "max_oid_with_heaps", .statement = "every document whose front panel and block diagram are decoded keeps no MUID resource undecoded", .check = .{ .document = maxOidWithHeaps } },
    .{ .name = "info_by_kind", .statement = "every VI and control with settings has fonts, a history and the FPSE and BDSE words, and no LLB or menu has fonts, a history or a description", .check = .{ .document = byKind }, .expect = .{ .documents = 1, .violations = 1, .reason = "LABORATORIOS.vi of LabVIEW 7.0 holds no FPSE or BDSE" } },
    .{ .name = "section_words_by_version", .statement = "FPSE and BDSE hold two words in a file of LabVIEW 8 and one from 9.0", .check = .{ .document = sectionWords } },
    .{ .name = "fonts_predefined", .statement = "every font table holds at least the three predefined fonts", .check = .{ .document = fontsNamed } },
};
