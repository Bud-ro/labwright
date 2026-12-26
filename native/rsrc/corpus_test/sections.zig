const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const std = @import("std");
const Ctx = law.Ctx;

const tag_fpex = law.tag("FPEx");
const tag_bdex = law.tag("BDEx");
const tag_lifp = law.tag("LIfp");
const tag_libd = law.tag("LIbd");
const tag_cout = law.tag("COUT");
const tag_dldr = law.tag("DLDR");
const tag_dfds = law.tag("DFDS");
const tag_fpse = law.tag("FPSE");
const tag_bdse = law.tag("BDSE");
const tag_ipsr = law.tag("IPSR");
const tag_vicd = law.tag("VICD");
const tag_muid = law.tag("MUID");
const tag_nuid = law.tag("NUID");
const tag_suid = law.tag("SUID");
const tag_bnid = law.tag("BNID");
const tag_cnst = law.tag("CNST");
const tag_lpin = law.tag("LPIN");
const tag_cpmp = law.tag("CPMp");
const tag_hlpp = law.tag("HLPP");
const tag_fprt = law.tag("FPRT");
const tag_cpc2 = law.tag("CPC2");
const tag_cpd2 = law.tag("CPD2");

const cout_words = 2;
const cout_rest = 4;
const cout_first = 1;
const dldr_words = 7;
const dldr_first = 1;
const two_word_major = 8;
const help_dir = "<helpdir>";
const not_a_path = "<Not A Path>";
const fprt_first = 0x0800;
const while_loop = 0x21;

fn numbers(ctx: *Ctx, s: lw.Stored.Section) ?struct { block: lw.Stored.NumberBlock, words: []const lw.Stored.Word } {
    if (s.body_table != .number_block) return null;
    const b = ctx.rows(lw.Stored.NumberBlock)[law.num(s.body)];
    return .{ .block = b, .words = b.words.slice(ctx.rows(lw.Stored.Word)) };
}

fn savedMajor(ctx: *Ctx) ?u8 {
    const s = ctx.rows(lw.Derived.Summary);
    if (s.len == 0) return null;
    const v = (s[0].version_row.unwrap() orelse return null).get(ctx.rows(lw.Stored.Version)) orelse return null;
    return v.version.major();
}

fn viKind(ctx: *Ctx) ?lw.Stored.SaveRecord.Kind {
    for (ctx.rows(lw.Stored.SaveRecord)) |r| return r.kind;
    return null;
}

const Oids = std.AutoHashMapUnmanaged(u32, u32);

fn oidMap(ctx: *Ctx) Oids {
    var map: Oids = .empty;
    const objects = ctx.rows(lw.Derived.Object);
    map.ensureTotalCapacity(ctx.worker.gpa, @intCast(objects.len)) catch law.oom();
    for (objects, 0..) |o, k| map.putAssumeCapacity(o.oid, @intCast(k));
    return map;
}

fn linkWordsPerLink(ctx: *Ctx) void {
    const sections = ctx.rows(lw.Stored.Section);
    for (sections, 0..) |s, i| {
        const want_list = if (s.tag == tag_fpex) tag_lifp else if (s.tag == tag_bdex) tag_libd else continue;
        const n = numbers(ctx, s) orelse {
            ctx.fail(.section, i, "not a number block", .{});
            continue;
        };
        const links: ?u32 = for (ctx.rows(lw.Stored.LinkList)) |l| {
            if (sections[law.num(l.section)].tag == want_list) break l.links.count;
        } else null;
        if (n.block.form != .counted or n.block.rest.len != 0 or links == null or links.? != n.words.len) ctx.fail(.section, i, "{d} words for {?d} links", .{ n.words.len, links });
    }
}

fn coutWords(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_cout) continue;
        const n = numbers(ctx, s) orelse continue;
        if (n.words.len != cout_words or n.block.rest.len != cout_rest or n.words[0].value != cout_first) ctx.fail(.section, i, "{d} words and {d} bytes after them", .{ n.words.len, n.block.rest.len });
    }
}

fn dldrWords(ctx: *Ctx) void {
    var dfds = false;
    var dldr: ?usize = null;
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag == tag_dfds) dfds = true;
        if (s.tag == tag_dldr) dldr = i;
    }
    const kind = viKind(ctx);
    const expected = dfds and (kind == .standard or kind == .facade);
    if (expected != (dldr != null)) ctx.fail(.section, dldr orelse lw.schema.none, "DLDR {s} in a VI of kind {?} that {s} DFDS", .{ if (dldr == null) "absent" else "present", kind, if (dfds) "holds" else "lacks" });
    const i = dldr orelse return;
    const n = numbers(ctx, ctx.rows(lw.Stored.Section)[i]) orelse return;
    if (n.words.len != dldr_words or n.block.rest.len != 0) {
        ctx.fail(.section, i, "{d} words", .{n.words.len});
        return;
    }
    if ((savedMajor(ctx) orelse 0) < two_word_major) return;
    for (n.words, 0..) |w, k| if (w.value != @as(u32, if (k == 0) dldr_first else 0)) {
        ctx.fail(.section, i, "word {d} is {d}", .{ k, w.value });
        return;
    };
}

fn entryWords(ctx: *Ctx) void {
    const major = savedMajor(ctx);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_fpse and s.tag != tag_bdse) continue;
        const n = numbers(ctx, s) orelse continue;
        const m = major orelse {
            ctx.fail(.section, i, "in a document without a saving version", .{});
            continue;
        };
        const want: usize = if (m == two_word_major) 2 else 1;
        if (m < two_word_major or n.words.len != want or n.block.rest.len != 0 or (want == 1 and n.words[0].value == 0)) ctx.fail(.section, i, "{d} words in a file of LabVIEW {d}", .{ n.words.len, m });
    }
}

fn ipsrOffsets(ctx: *Ctx) void {
    const sections = ctx.rows(lw.Stored.Section);
    const coverage = ctx.rows(lw.Derived.Coverage);
    const code: ?u32 = for (sections, 0..) |s, i| {
        if (s.tag == tag_vicd) break coverage[i].inflated_len;
    } else null;
    for (sections, 0..) |s, i| {
        if (s.tag != tag_ipsr) continue;
        const n = numbers(ctx, s) orelse continue;
        const limit = code orelse {
            ctx.fail(.section, i, "no VICD section", .{});
            continue;
        };
        for (n.words, 0..) |w, k| if (w.value >= limit or (k > 0 and w.value <= n.words[k - 1].value)) {
            ctx.fail(.section, i, "offset {d} is {d}, the code {d} bytes", .{ k, w.value, limit });
            break;
        };
    }
}

fn muidHighest(ctx: *Ctx) void {
    const objects = ctx.rows(lw.Derived.Object);
    if (objects.len == 0) return;
    var highest: u32 = 0;
    for (objects) |o| highest = @max(highest, o.oid);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_muid) continue;
        const n = numbers(ctx, s) orelse continue;
        if (n.words.len != 1 or n.words[0].value != highest) ctx.fail(.section, i, "{d} words, the highest oid {d}", .{ n.words.len, highest });
    }
}

fn uidLists(ctx: *Ctx) void {
    var oids = oidMap(ctx);
    defer oids.deinit(ctx.worker.gpa);
    const objects = ctx.rows(lw.Derived.Object);
    var suid: ?usize = null;
    var bnid: ?usize = null;
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_nuid and s.tag != tag_suid and s.tag != tag_bnid) continue;
        const n = numbers(ctx, s) orelse continue;
        const w = n.words;
        if (s.tag == tag_nuid) {
            const wire = w.len >= 2 and if (oids.get(w[1].value)) |o| objects[o].role == .wire else false;
            if (!wire or w[0].value != 0) ctx.fail(.section, i, "does not begin 0 and a wire", .{});
            continue;
        }
        if (s.tag == tag_suid) suid = i else bnid = i;
        if (w.len < 2 or w.len % 2 != 0 or w[0].value != 0 or w[1].value != 0) {
            ctx.fail(.section, i, "{d} words, not pairs led by (0, 0)", .{w.len});
            continue;
        }
        if (s.tag != tag_bnid) continue;
        var k: usize = 2;
        while (k < w.len) : (k += 2) if (oids.get(w[k].value)) |o| if (objects[o].role != .wire) {
            ctx.fail(.section, i, "uid {d} names an object of class 0x{x}", .{ w[k].value, @backingInt(objects[o].class_code) });
            break;
        };
    }
    if ((suid == null) != (bnid == null)) ctx.fail(.section, suid orelse bnid.?, "SUID and BNID apart", .{});
}

fn nearestStructure(objects: []const lw.Derived.Object, o: lw.Derived.Object) ?u16 {
    var p = o.parent;
    while (p.unwrap()) |r| {
        const x = r.get(objects) orelse break;
        if (x.role == .structure and x.parent != .none) return @backingInt(x.class_code);
        p = x.parent;
    }
    return null;
}

fn foldedObjects(ctx: *Ctx) void {
    var oids = oidMap(ctx);
    defer oids.deinit(ctx.worker.gpa);
    const objects = ctx.rows(lw.Derived.Object);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_cnst and s.tag != tag_lpin) continue;
        const n = numbers(ctx, s) orelse continue;
        for (n.words) |w| {
            const o = oids.get(w.value) orelse {
                ctx.fail(.section, i, "oid {d} names no object", .{w.value});
                break;
            };
            if (s.tag != tag_cnst) continue;
            const at = nearestStructure(objects, objects[o]);
            if (at != null and at.? != while_loop) {
                ctx.fail(.section, i, "oid {d} lies in a structure of class 0x{x}", .{ w.value, at.? });
                break;
            }
        }
    }
}

fn cpmpParameters(ctx: *Ctx) void {
    const summary = ctx.rows(lw.Derived.Summary);
    if (summary.len == 0) return;
    const connector = (summary[0].connector.unwrap() orelse return).get(ctx.rows(lw.Stored.Type)) orelse return;
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_cpmp) continue;
        const n = numbers(ctx, s) orelse continue;
        if (n.words.len != connector.words.count or n.block.rest.len != 0) ctx.fail(.section, i, "{d} numbers for {d} parameters", .{ n.words.len, connector.words.count });
    }
}

fn helpPaths(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.TextBlock);
    const texts = ctx.rows(lw.Stored.Text);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_hlpp) continue;
        if (s.body_table != .text_block) {
            ctx.fail(.section, i, "not a text block", .{});
            continue;
        }
        const parts = blocks[law.num(s.body)].texts.slice(texts);
        const first = if (parts.len == 0) "" else ctx.bytes(parts[0].text);
        if (!std.mem.eql(u8, first, help_dir) and !(parts.len == 1 and std.mem.eql(u8, first, not_a_path))) ctx.fail(.section, i, "first part {s} of {d}", .{ first, parts.len });
    }
}

fn fprtFacades(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_fprt) continue;
        const n = numbers(ctx, s) orelse continue;
        if (viKind(ctx) != .facade or n.words.len == 0 or n.words[0].value != fprt_first) ctx.fail(.section, i, "in a VI of kind {?}", .{viKind(ctx)});
    }
}

fn cpd2RepeatsCpc2(ctx: *Ctx) void {
    const refs = ctx.rows(lw.Stored.TypeRef);
    var cpc2: ?lw.Stored.TypeRef = null;
    var cpd2: ?usize = null;
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag == tag_cpc2 and s.body_table == .type_ref) cpc2 = refs[law.num(s.body)];
        if (s.tag == tag_cpd2) cpd2 = i;
    }
    const i = cpd2 orelse return;
    const s = ctx.rows(lw.Stored.Section)[i];
    if (s.body_table != .type_ref) return ctx.fail(.section, i, "not a type reference", .{});
    const d = refs[law.num(s.body)];
    if (d.form != .index) return ctx.fail(.section, i, "form {s}", .{@tagName(d.form)});
    const c = cpc2 orelse return;
    if (c.form != .index or d.index != c.index) ctx.fail(.section, i, "index {d}, CPC2's {d}", .{ @backingInt(d.index), @backingInt(c.index) });
}

pub const laws = [_]law.Spec{
    .{ .name = "cpd2_repeats_cpc2", .statement = "every CPD2 section is a type reference by index, the index of the document's CPC2 section where it holds one", .needs = &.{ .section, .type_ref }, .check = cpd2RepeatsCpc2 },
    .{ .name = "link_words_per_link", .statement = "every FPEx and BDEx section is a count and one word per link of the document's LIfp list (LIbd for BDEx), to its end", .needs = &.{ .section, .number_block, .word, .link_list }, .check = linkWordsPerLink },
    .{ .name = "cout_words", .statement = "every COUT section is three big-endian u32 words, the first 1", .needs = &.{ .section, .number_block, .word }, .check = coutWords },
    .{ .name = "dldr_words", .statement = "a document holds a DLDR section exactly when it is a standard or facade VI that holds a DFDS section; the section is seven words, in a file of LabVIEW 8 or later 1 and six zeros", .needs = &.{ .section, .number_block, .word, .save_record, .summary, .version }, .check = dldrWords },
    .{ .name = "section_entry_words", .statement = "every FPSE and BDSE section is two words in a file of LabVIEW 8 and one word, never 0, in a file of LabVIEW 9 or later; no earlier file holds one", .needs = &.{ .section, .number_block, .word, .summary, .version }, .check = entryWords },
    .{ .name = "ipsr_offsets", .statement = "the words of every IPSR section strictly rise and are less than the length of the body of the document's VICD section", .needs = &.{ .section, .number_block, .word, .coverage }, .check = ipsrOffsets },
    .{ .name = "muid_highest_oid", .statement = "every MUID section of a document with objects is one word, the highest oid of its objects", .needs = &.{ .section, .number_block, .word, .object }, .check = muidHighest },
    .{ .name = "uid_lists", .statement = "every NUID section begins with 0 and a wire's oid; every SUID and BNID section is pairs led by (0, 0), a document holds SUID exactly when it holds BNID, and every BNID uid that names an object names a wire", .needs = &.{ .section, .number_block, .word, .object }, .check = uidLists },
    .{ .name = "folded_objects", .statement = "every oid of a CNST or LPIN section names an object, and the nearest structure enclosing a CNST object, if any, is a While Loop", .needs = &.{ .section, .number_block, .word, .object }, .check = foldedObjects },
    .{ .name = "cpmp_parameters", .statement = "every CPMp section of a document with a connector pane type holds one number per parameter of that type, to its end", .needs = &.{ .section, .number_block, .word, .summary, .type }, .check = cpmpParameters },
    .{ .name = "help_paths", .statement = "every HLPP section is a path whose first part is <helpdir>, or the one part <Not A Path>", .needs = &.{ .section, .text_block, .text }, .check = helpPaths },
    .{ .name = "fprt_facades", .statement = "every FPRT section belongs to a facade VI, and its first value is 0x0800", .needs = &.{ .section, .number_block, .word, .save_record }, .check = fprtFacades },
};
