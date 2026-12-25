const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const std = @import("std");
const Ctx = law.Ctx;

const first_printable = 0x20;
const delete = 0x7f;
const tag_libn = law.tag("LIBN");
const tag_vins = law.tag("VINS");
const kind_lvin = law.fourcc("LVIN");
const tag_bfal = law.tag("BFAL");
const tag_gcdi = law.tag("GCDI");

const Stage = lw.VersionWord.Stage;

fn stageNamed(version: lw.VersionWord) bool {
    return switch (@as(Stage, @fromBackingInt(version.stage()))) {
        .development, .alpha, .beta, .release => true,
        _ => false,
    };
}

fn saveStageNamed(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.SaveRecord), 0..) |s, i| {
        if (!stageNamed(s.version)) ctx.fail(.save_record, i, "version 0x{x:0>8} has stage byte 0x{x:0>2}", .{ @backingInt(s.version), s.version.stage() });
    }
}

fn libnClean(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.TextBlock);
    const texts = ctx.rows(lw.Stored.Text);
    for (ctx.rows(lw.Stored.Section)) |s| {
        if (s.tag != tag_libn or s.body_table != .text_block) continue;
        const b = blocks[law.num(s.body)];
        for (law.num(b.texts.first)..b.texts.end()) |k| {
            for (ctx.bytes(texts[k].text), 0..) |ch, j| {
                if (ch < first_printable or ch == delete) {
                    ctx.fail(.text, k, "byte 0x{x:0>2} at {d} of a library name", .{ ch, j });
                    break;
                }
            }
        }
    }
}

fn vinsDirectory(ctx: *Ctx) void {
    const sections = ctx.rows(lw.Stored.Section);
    const blocks = ctx.rows(lw.Stored.TextBlock);
    const texts = ctx.rows(lw.Stored.Text);
    var directory: ?usize = null;
    var instances: u32 = 0;
    for (sections, 0..) |s, i| {
        if (s.tag != tag_vins) continue;
        if (s.body_table == .file) instances += 1 else if (directory == null) directory = i;
    }
    const d = directory orelse {
        if (instances != 0) ctx.fail(.section, lw.schema.none, "{d} instances and no directory", .{instances});
        return;
    };
    if (sections[d].body_table != .text_block or blocks[law.num(sections[d].body)].form != .slots) {
        ctx.fail(.section, d, "the directory is held in table {d}", .{sections[d].body_table});
        return;
    }
    const dir = blocks[law.num(sections[d].body)];
    if (dir.texts.count != instances) ctx.fail(.text_block, sections[d].body, "{d} names for {d} instances", .{ dir.texts.count, instances });
    var k: u32 = 0;
    for (sections, 0..) |s, i| {
        if (k >= dir.texts.count) break;
        if (s.tag != tag_vins or s.body_table != .file) continue;
        const inner = law.open(ctx.doc.?, .of(i)) orelse continue;
        const files = inner.stored.file;
        const summary = inner.derived.summary;
        const name = ctx.bytes(dir.texts.slice(texts)[k].text);
        if (files.len != 0 and files[0].kind != kind_lvin) ctx.fail(.section, i, "an instance of kind {s}", .{&law.fourccText(files[0].kind)});
        if (summary.len != 0) {
            const have = law.bytesIn(inner, summary[0].name);
            var a: [64]u8 = undefined;
            var b: [64]u8 = undefined;
            if (!std.mem.eql(u8, name, have)) ctx.fail(.text, dir.texts.nth(k), "the directory names \"{s}\", the instance \"{s}\"", .{ law.quote(&a, name), law.quote(&b, have) });
        }
        k += 1;
    }
}

fn linkListsWalked(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.LinkList), 0..) |l, i| {
        if (l.rest.len != 0) ctx.fail(.link_list, i, "the walk stops {d} bytes short after {d} links", .{ l.rest.len, l.links.count });
    }
}

fn bfalRecordsFramed(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.NumberBlock);
    const records = ctx.rows(lw.Stored.NumberRecord);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_bfal) continue;
        if (s.body_table != .number_block or blocks[law.num(s.body)].form != .records) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
            continue;
        }
        const b = blocks[law.num(s.body)];
        if (b.rest.len != 0) ctx.fail(.number_block, s.body, "{d} bytes after {d} records", .{ b.rest.len, b.records.count });
        for (law.num(b.records.first) + 1..b.records.end()) |k| {
            if (records[k].word < records[k - 1].word) ctx.fail(.number_record, k, "word {d} after {d}", .{ records[k].word, records[k - 1].word });
        }
    }
}

fn gcdiScopesNest(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.NumberBlock);
    const records = ctx.rows(lw.Stored.NumberRecord);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_gcdi) continue;
        if (s.body_table != .number_block or blocks[law.num(s.body)].form != .scopes) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
            continue;
        }
        const b = blocks[law.num(s.body)];
        if (b.rest.len != 0) ctx.fail(.number_block, s.body, "{d} bytes after {d} records", .{ b.rest.len, b.records.count });
        var depth: u32 = 0;
        for (law.num(b.records.first)..b.records.end()) |k| {
            switch (records[k].unknown_8) {
                @backingInt(lw.Stored.NumberRecord.Scope.open) => depth += 1,
                @backingInt(lw.Stored.NumberRecord.Scope.close) => {
                    if (depth == 0) {
                        ctx.fail(.number_record, k, "a close with no scope open", .{});
                        break;
                    }
                    depth -= 1;
                },
                else => {},
            }
        }
        if (depth != 0) ctx.fail(.number_block, s.body, "{d} scopes left open", .{depth});
    }
}

const emr_bit_blt = 76;
const emr_stretch_dibits = 81;
const bitmap_header_len = 40;
const word = 4;

fn metafileBitmapsFramed(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.MetafileRecord), 0..) |x, i| {
        if (x.type != emr_bit_blt and x.type != emr_stretch_dibits) continue;
        if (x.words.count == 0 or x.rest.len != 0) {
            ctx.fail(.metafile_record, i, "type {d} not framed", .{x.type});
            continue;
        }
        const info = ctx.bytes(x.bitmap_info);
        if (info.len != 0 and (info.len < word or std.mem.readInt(u32, info[0..word], .little) != bitmap_header_len)) ctx.fail(.metafile_record, i, "bitmap info of {d} bytes not led by the word 40", .{info.len});
    }
}

const emr_comment = 70;
const comment_words = 7;
const wmf_head = [_]u8{ 0x01, 0x00, 0x09, 0x00 };
const wmf_end = [_]u8{ 0x03, 0x00, 0x00, 0x00, 0x00, 0x00 };

fn metafileCommentsFramed(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.MetafileRecord), 0..) |x, i| {
        if (x.type != emr_comment) continue;
        const pad = ctx.bytes(x.rest);
        const zeros = for (pad) |b| {
            if (b != 0) break false;
        } else true;
        if (x.words.count != comment_words or pad.len >= word or !zeros) {
            ctx.fail(.metafile_record, i, "type {d} not framed", .{x.type});
            continue;
        }
        const m = ctx.bytes(x.windows_metafile);
        if (!std.mem.startsWith(u8, m, &wmf_head) or !std.mem.endsWith(u8, m, &wmf_end)) ctx.fail(.metafile_record, i, "a Windows metafile of {d} bytes without its header or end record", .{m.len});
    }
}

const emr_end = 14;
const emr_create_pen = 38;
const emr_create_palette = 49;
const emr_select_clip_region = 75;
const emr_two_words = [_]u32{ 9, 10, 11 };
const emr_one_word = [_]u32{ 17, 18, 19, 20, 24, 25, 37, 48 };
const emr_record_head = 8;
const palette_version = 0x300;
const palette_count_shift = 16;
const end_entries_at = 16;
const region_header = 32;
const region_rectangle = 16;

fn metafileWordsAgree(kind: u32, w: anytype) ?bool {
    const n: u64 = w.len;
    if (std.mem.findScalar(u32, &emr_two_words, kind) != null) return n == 2;
    if (std.mem.findScalar(u32, &emr_one_word, kind) != null) return n == 1;
    return switch (kind) {
        emr_create_pen => n == 5,
        emr_create_palette => n >= 2 and @as(u16, @truncate(w[1].value)) == palette_version and n == 2 + (w[1].value >> palette_count_shift),
        emr_end => n >= 3 and w[1].value == end_entries_at and n == 3 + @as(u64, w[0].value) and w[n - 1].value == emr_record_head + n * word,
        emr_select_clip_region => n >= 2 and w[0].value == (n - 2) * word and (w[0].value == 0 or (n >= 2 + region_header / word and w[2].value == region_header and w[0].value == region_header + @as(u64, w[4].value) * region_rectangle)),
        else => null,
    };
}

fn metafileRecordsInWords(ctx: *Ctx) void {
    const records = ctx.rows(lw.Stored.MetafileRecord);
    const words = ctx.rows(lw.Stored.Word);
    for (ctx.rows(lw.Stored.Metafile)) |m| {
        for (m.records.slice(records), law.num(m.records.first)..) |x, i| {
            const w = x.words.slice(words);
            const agree = metafileWordsAgree(x.type, w) orelse continue;
            if (!agree or x.rest.len != 0) {
                ctx.fail(.metafile_record, i, "type {d} not read as words", .{x.type});
                continue;
            }
            if (x.type == emr_end and w[0].value != m.palette_entries) ctx.fail(.metafile_record, i, "an end record of {d} palette entries in a metafile of {d}", .{ w[0].value, m.palette_entries });
        }
    }
}

fn saveRecordWords(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.SaveRecord), 0..) |s, i| {
        if (s.unknown_44 != s.unknown_40) ctx.fail(.save_record, i, "unknown_44 0x{x} after unknown_40 0x{x}", .{ s.unknown_44, s.unknown_40 });
    }
}

const image_length12_from = 16;
const image_length18_from = 22;

fn imageLengthsFollow(ctx: *Ctx) void {
    const coverage = ctx.rows(lw.Derived.Coverage);
    for (ctx.rows(lw.Stored.Image), 0..) |m, i| {
        if (m.form == .header) continue;
        const bytes = coverage[law.num(m.section)].inflated_len;
        if (m.length_12 + image_length12_from != bytes or m.length_18 + image_length18_from != bytes) ctx.fail(.image, i, "lengths {d} and {d} in a body of {d} bytes", .{ m.length_12, m.length_18, bytes });
    }
}

const tag_gcpr = law.tag("GCPR");
const tag_flag = law.tag("FLAG");
const tag_hlpx = law.tag("HLPX");
const tag_hlpu = law.tag("HLPU");
const tag_palm = law.tag("PALM");
const tag_hlpw = law.tag("HLPW");
const gcpr_zeros = 13;
const flag_values = [_]u32{ 0, 2 };

fn smallSections(ctx: *Ctx) void {
    const numbers = ctx.rows(lw.Stored.NumberBlock);
    const texts = ctx.rows(lw.Stored.TextBlock);
    const words = ctx.rows(lw.Stored.Word);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        const want: ?u32 = switch (s.tag) {
            tag_hlpx, tag_hlpu => 1,
            tag_palm => 0,
            tag_gcpr, tag_flag, tag_hlpw => null,
            else => continue,
        };
        const held = if (s.tag == tag_hlpw) s.body_table == .text_block and texts[law.num(s.body)].form == .counted and texts[law.num(s.body)].rest.len == 0 else s.body_table == .number_block and numbers[law.num(s.body)].rest.len == 0 and switch (s.tag) {
            tag_gcpr => numbers[law.num(s.body)].form == .zeros and numbers[law.num(s.body)].value == gcpr_zeros,
            tag_flag => numbers[law.num(s.body)].form == .bytes and numbers[law.num(s.body)].words.count == 1 and std.mem.findScalar(u32, &flag_values, numbers[law.num(s.body)].words.first.at(words).value) != null,
            else => numbers[law.num(s.body)].form == .little_words and numbers[law.num(s.body)].words.count == 1 and numbers[law.num(s.body)].words.first.at(words).value == want.?,
        };
        if (!held) ctx.fail(.section, i, "a {s} section in table {d} that does not hold what the law states", .{ &law.fourccText(s.tag), s.body_table });
    }
}

const tag_lpth = law.tag("LPTH");

const guid_groups = [_]usize{ 8, 4, 4, 4, 12 };
const guid_hyphen = '-';

fn isGuid(text: []const u8) bool {
    var at: usize = 0;
    for (guid_groups, 0..) |n, g| {
        if (g != 0) {
            if (at >= text.len or text[at] != guid_hyphen) return false;
            at += 1;
        }
        if (at + n > text.len) return false;
        for (text[at..][0..n]) |ch| {
            if (!std.ascii.isDigit(ch) and !(ch >= 'a' and ch <= 'f')) return false;
        }
        at += n;
    }
    return at == text.len;
}

fn linkGuids(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.LinkPart), 0..) |p, i| {
        if (p.slot != .guid) continue;
        if (!isGuid(ctx.bytes(p.bytes))) ctx.fail(.link_part, i, "a guid of {d} bytes that is not lowercase hexadecimal groups of 8, 4, 4, 4 and 12", .{p.bytes.len});
    }
}

const tag_path = law.tag("PATH");

fn pathSections(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.TextBlock);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_path) continue;
        if (s.body_table != .text_block or blocks[law.num(s.body)].form != .path or blocks[law.num(s.body)].rest.len != 0) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
            continue;
        }
    }
}

const tag_rtmp = law.tag("RTMP");
const run_time_menu = ".rtm";

fn rtmpPaths(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.TextBlock);
    const texts = ctx.rows(lw.Stored.Text);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_rtmp) continue;
        if (s.body_table != .text_block or blocks[law.num(s.body)].form != .path or blocks[law.num(s.body)].rest.len != 0 or blocks[law.num(s.body)].texts.count == 0) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
            continue;
        }
        const b = blocks[law.num(s.body)];
        const last = ctx.bytes(texts[b.texts.end() - 1].text);
        if (!std.mem.endsWith(u8, last, run_time_menu)) ctx.fail(.section, i, "a path to {s}", .{last});
    }
}

const tag_string_list = law.tag("STR#");

fn stringListSections(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.TextBlock);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_string_list) continue;
        if (s.body_table != .text_block or blocks[law.num(s.body)].form != .short_list or blocks[law.num(s.body)].rest.len != 0) ctx.fail(.section, i, "held in table {d}", .{s.body_table});
    }
}

const tag_gtmi = law.tag("GTMI");

fn gtmiPairs(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.NumberBlock);
    const words = ctx.rows(lw.Stored.Word);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_gtmi) continue;
        if (s.body_table != .number_block or blocks[law.num(s.body)].rest.len != 0 or blocks[law.num(s.body)].words.count == 0) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
            continue;
        }
        const w = blocks[law.num(s.body)].words.slice(words);
        if (w.len != 1 + 2 * @as(u64, w[0].value)) {
            ctx.fail(.section, i, "a count of {d} in {d} words", .{ w[0].value, w.len });
            continue;
        }
        var k: usize = 3;
        while (k < w.len) : (k += 2) if (w[k].value <= w[k - 2].value) ctx.fail(.section, i, "pair {d} does not rise", .{k / 2});
    }
}

const tag_hbin = law.tag("HBIN");
const hbin_lead = 1;
const hbin_head = 2;
const hbin_entry = 5;

fn hbinEntries(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.NumberBlock);
    const words = ctx.rows(lw.Stored.Word);
    const sections = ctx.rows(lw.Stored.Section);
    const buffered = for (sections) |s| {
        if (s.tag == tag_hbuf) break true;
    } else false;
    for (sections, 0..) |s, i| {
        if (s.tag != tag_hbin) continue;
        if (s.body_table != .number_block or blocks[law.num(s.body)].rest.len != 0 or blocks[law.num(s.body)].words.count < hbin_head) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
            continue;
        }
        const w = blocks[law.num(s.body)].words.slice(words);
        if (w[0].value != hbin_lead or w.len != hbin_head + hbin_entry * @as(u64, w[1].value)) ctx.fail(.section, i, "values {d} and {d} in {d} words", .{ w[0].value, w[1].value, w.len });
        if (!buffered) ctx.fail(.section, i, "no HBUF section beside it", .{});
    }
}

const tag_vims = law.tag("VIMS");
const vims_none = 0xffff;
const vims_head = 3;

fn vimsPairs(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.NumberBlock);
    const words = ctx.rows(lw.Stored.Word);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_vims) continue;
        if (s.body_table != .number_block or blocks[law.num(s.body)].rest.len != 0 or blocks[law.num(s.body)].words.count < vims_head) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
            continue;
        }
        const w = blocks[law.num(s.body)].words.slice(words);
        if (w[0].value != vims_none or w[1].value != 0 or w.len != vims_head + 2 * @as(u64, w[2].value)) {
            ctx.fail(.section, i, "values {d} {d} {d} in {d} halves", .{ w[0].value, w[1].value, w[2].value, w.len });
            continue;
        }
        var k: usize = vims_head;
        while (k < w.len) : (k += 2) if ((w[k].value == vims_none) == (w[k + 1].value == vims_none)) ctx.fail(.section, i, "pair {d} of {d} and {d}", .{ (k - vims_head) / 2, w[k].value, w[k + 1].value });
    }
}

const tag_adir = law.tag("ADir");
const tag_ucrf = law.tag("UCRF");
const directory_version = 2;

fn directoryMembers(ctx: *Ctx) void {
    const sections = ctx.rows(lw.Stored.Section);
    const directories = ctx.rows(lw.Stored.Directory);
    const entries = ctx.rows(lw.Stored.DirectoryEntry);
    var members: u32 = 0;
    for (sections) |s| {
        if (s.tag == tag_ucrf) members += 1;
    }
    for (sections, 0..) |s, i| {
        if (s.tag != tag_adir) continue;
        if (s.body_table != .directory) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
            continue;
        }
        const d = directories[law.num(s.body)];
        if (d.version != directory_version or d.unknown_0 != 0 or d.unknown_12 != 0 or d.unknown_16 != 0) ctx.fail(.directory, s.body, "version {d}, words {d} {d} {d}", .{ d.version, d.unknown_0, d.unknown_12, d.unknown_16 });
        if (d.entries.count != members) ctx.fail(.directory, s.body, "{d} entries for {d} UCRF sections", .{ d.entries.count, members });
        for (d.entries.slice(entries), law.num(d.entries.first)..) |e, k| {
            if (e.unknown_16 != 0 or e.unknown_20 != 0 or e.version.stage() != @backingInt(Stage.release)) ctx.fail(.directory_entry, k, "words {d} {d}, version 0x{x:0>8}", .{ e.unknown_16, e.unknown_20, @backingInt(e.version) });
            const m = for (sections, 0..) |u, j| {
                if (u.tag == tag_ucrf and u.id == @as(i32, @bitCast(e.id))) break j;
            } else {
                ctx.fail(.directory_entry, k, "no UCRF section of id {d}", .{e.id});
                continue;
            };
            if (!std.mem.eql(u8, ctx.bytes(e.name), ctx.bytes(sections[m].name))) ctx.fail(.directory_entry, k, "a name unlike that of UCRF section {d}", .{e.id});
            if (sections[m].body_table != .file) continue;
            const inner = law.open(ctx.doc.?, .of(m)) orelse continue;
            const files = inner.stored.file;
            const summary = inner.derived.summary;
            const versions = inner.stored.versions;
            if (files.len != 0 and files[0].kind != e.kind) ctx.fail(.directory_entry, k, "kind {s}, the member's {s}", .{ &law.fourccText(e.kind), &law.fourccText(files[0].kind) });
            const version = if (summary.len == 0) null else if (summary[0].version_row.unwrap()) |r| r.get(versions) else null;
            if (version == null) {
                ctx.fail(.directory_entry, k, "a member without a version", .{});
            } else if (version.?.version.major() != e.version.major()) {
                ctx.fail(.directory_entry, k, "version 0x{x:0>8}, the member's 0x{x:0>8}", .{ @backingInt(e.version), @backingInt(version.?.version) });
            }
        }
    }
}

const tag_fprt = law.tag("FPRT");
const fprt_values = 6;

fn fprtRectangles(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.NumberBlock);
    const words = ctx.rows(lw.Stored.Word);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_fprt) continue;
        if (s.body_table != .number_block or blocks[law.num(s.body)].rest.len != 0 or blocks[law.num(s.body)].words.count != fprt_values) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
            continue;
        }
        const w = blocks[law.num(s.body)].words.slice(words)[0..fprt_values];
        const top: i16 = @bitCast(@as(u16, @truncate(w[2].value)));
        const left: i16 = @bitCast(@as(u16, @truncate(w[3].value)));
        const bottom: i16 = @bitCast(@as(u16, @truncate(w[4].value)));
        const right: i16 = @bitCast(@as(u16, @truncate(w[5].value)));
        if (w[1].value != 0 or top > bottom or left > right) ctx.fail(.section, i, "values {d} {d} {d} {d} {d} {d}", .{ w[0].value, w[1].value, w[2].value, w[3].value, w[4].value, w[5].value });
    }
}

fn lpthPaths(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.TextBlock);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_lpth) continue;
        if (s.body_table != .text_block or blocks[law.num(s.body)].form != .paths) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
            continue;
        }
        const b = blocks[law.num(s.body)];
        if (b.rest.len != 0) ctx.fail(.text_block, s.body, "{d} bytes after {d} paths", .{ b.rest.len, b.words.count / 2 });
    }
}

fn tagValuesFramed(ctx: *Ctx) void {
    const stores = ctx.rows(lw.Stored.TagStore);
    const entries = ctx.rows(lw.Stored.TagEntry);
    for (stores) |s| {
        if (s.form != .vi) continue;
        for (s.entries.slice(entries), law.num(s.entries.first)..) |e, i| {
            if (e.variant != .none and e.value.len != 0) ctx.fail(.tag_entry, i, "a variant and unframed bytes", .{});
        }
    }
}

const string_code = law.typeCode(0x30);
const string_length_bytes = 4;
const tab = 0x09;
const line_feed = 0x0a;
const carriage_return = 0x0d;

fn isText(bytes: []const u8) bool {
    for (bytes) |b| {
        if (b < first_printable and b != tab and b != line_feed and b != carriage_return) return false;
    }
    return true;
}

fn variantStringsClassed(ctx: *Ctx) void {
    const pools = ctx.rows(lw.Stored.TypePool);
    const words = ctx.rows(lw.Stored.Word);
    const types = ctx.rows(lw.Stored.Type);
    for (ctx.rows(lw.Stored.Variant), 0..) |v, i| {
        const string = v.pool.at(pools).top_types.count == 1 and
            types[law.num(v.pool.at(pools).types.first) + v.pool.at(pools).top_types.first.at(words).value].code == string_code;
        const data = ctx.bytes(v.data);
        if (v.icon_edit != .none) {
            if (!string or data.len != string_length_bytes) ctx.fail(.variant, i, "an icon edit of a value that is not a string's length word", .{});
            continue;
        }
        if (v.classed.len == 0) {
            if (string and data.len >= string_length_bytes and !isText(data[string_length_bytes..])) ctx.fail(.variant, i, "a string that is not text is not classed", .{});
            continue;
        }
        if (!string) {
            ctx.fail(.variant, i, "classed bytes of a value that is not a string", .{});
        } else if (data.len != string_length_bytes or std.mem.readInt(u32, data[0..string_length_bytes], .big) != v.classed.len or v.classed.at != v.data.at + string_length_bytes or isText(ctx.bytes(v.classed))) {
            ctx.fail(.variant, i, "classed bytes that are not a string's after its length word, or are text", .{});
        }
    }
}

const icon_tag = "NI_IconEditor";

fn iconEditsFramed(ctx: *Ctx) void {
    const stores = ctx.rows(lw.Stored.TagStore);
    const entries = ctx.rows(lw.Stored.TagEntry);
    const variants = ctx.rows(lw.Stored.Variant);
    for (variants, 0..) |v, i| {
        if (v.icon_edit != .none and v.classed.len != 0) ctx.fail(.variant, i, "an icon edit and classed bytes", .{});
    }
    var framed: u64 = 0;
    for (stores) |s| {
        if (s.form != .vi) continue;
        for (s.entries.slice(entries), law.num(s.entries.first)..) |e, i| {
            const icon = std.mem.eql(u8, ctx.bytes(e.name), icon_tag);
            if (e.variant == .none) {
                if (icon) ctx.fail(.tag_entry, i, "an icon editor value that is not a variant", .{});
                continue;
            }
            const v = e.variant.unwrap().?.at(variants);
            if (!icon) {
                if (v.icon_edit != .none) ctx.fail(.tag_entry, i, "an icon edit under another tag", .{});
                continue;
            }
            if (v.icon_edit != .none) {
                framed += 1;
            } else if (v.classed.len == 0) ctx.fail(.tag_entry, i, "an icon editor value neither framed nor classed", .{});
        }
    }
    if (framed != ctx.rows(lw.Stored.IconEdit).len) ctx.fail(.icon_edit, lw.schema.none, "{d} rows for {d} framed values", .{ ctx.rows(lw.Stored.IconEdit).len, framed });
}

const bits_per_byte = 8;

fn iconLayerForms(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.IconLayer), 0..) |l, i| {
        if (l.picture_form == .other) continue;
        const rows_in: i64 = @as(i64, l.rect_bottom) - l.rect_top;
        const columns: i64 = @as(i64, l.rect_right) - l.rect_left;
        if (rows_in < 0 or columns < 0 or @as(i64, l.pixels.len) * bits_per_byte < rows_in * columns * l.depth) {
            ctx.fail(.icon_layer, i, "{d} pixel bytes for {d} by {d} at depth {d}", .{ l.pixels.len, rows_in, columns, l.depth });
        }
        if (l.picture_form == .pixmap and l.mask.len != 0) ctx.fail(.icon_layer, i, "a mask without opcode 0x28", .{});
    }
}

fn variantTypeCounts(ctx: *Ctx) void {
    const pools = ctx.rows(lw.Stored.TypePool);
    for (ctx.rows(lw.Stored.Variant), 0..) |v, i| {
        const p = v.pool.get(pools) orelse {
            ctx.fail(.variant, i, "pool {d} out of range", .{v.pool});
            continue;
        };
        if (p.grammar != .variant or p.top_types.count > 1) ctx.fail(.variant, i, "grammar {d}, {d} top-level types", .{ p.grammar, p.top_types.count });
    }
}

fn variantAttributeCounts(ctx: *Ctx) void {
    const variants = ctx.rows(lw.Stored.Variant);
    for (variants, 0..) |v, i| {
        for (v.attributes.slice(variants)) |a| {
            if (a.attributes.count != 0) ctx.fail(.variant, i, "an attribute with {d} attributes", .{a.attributes.count});
        }
    }
}

const tag_str = law.tag("STR ");

fn strPascalStrings(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.TextBlock);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_str or s.body_table != .text_block) continue;
        if (blocks[law.num(s.body)].form != .pascal) ctx.fail(.section, i, "text block of form {d}", .{blocks[law.num(s.body)].form});
    }
}

const arch_i386 = law.fourcc("i386");
const call_kind = 2;
const call_opcode = 0xe8;

const arch_m386 = law.fourcc("m386");
const narrow_width = 4;
const wide_width = 8;
const entry_len = 8;
const half = 2;
const list_close = 1;
const page_bytes = 0x10000;

fn addressWidth(architecture: u32) usize {
    return if (architecture == law.num(arch_i386) or architecture == law.num(arch_m386)) narrow_width else wide_width;
}

fn le(bytes: []const u8) u64 {
    var v: u64 = 0;
    for (bytes, 0..) |b, i| v |= @as(u64, b) << @intCast(8 * i);
    return v;
}

fn codeListEntries(ctx: *Ctx, k: lw.Stored.Code, i: usize, start: u32) void {
    const entries = ctx.bytes(k.entries);
    var at: usize = 0;
    while (at + entry_len <= entries.len) : (at += entry_len) {
        const offset: u32 = @intCast(le(entries[at..][0..word]));
        const last = at + entry_len == entries.len;
        if (last != (offset == list_close)) {
            ctx.fail(.code, i, "entry {d} has offset word {d}", .{ at / entry_len, offset });
        } else if (!last and (offset < start or offset + word > k.table_at)) {
            ctx.fail(.code, i, "entry {d} at {d} outside the region from {d} to {d}", .{ at / entry_len, offset, start, k.table_at });
        }
    }
}

fn codeListPages(ctx: *Ctx, k: lw.Stored.Code, i: usize, start: u32, region: []const u8) void {
    const pages = ctx.bytes(k.pages);
    const width = addressWidth(law.num(k.architecture));
    const n: usize = @intCast(le(pages[0..half]));
    var at: usize = half;
    for (0..n) |page| {
        const count: usize = @intCast(le(pages[at..][0..half]));
        at += half;
        for (0..count) |_| {
            const place = page * page_bytes + @as(usize, @intCast(le(pages[at..][0..half])));
            at += half;
            if (place < start or place + width > k.table_at) {
                ctx.fail(.code, i, "page place {d} outside the region from {d} to {d}", .{ place, start, k.table_at });
                continue;
            }
            const value = le(region[place - start ..][0..width]);
            if (value < start or value >= k.table_at) ctx.fail(.code, i, "address {d} at {d} outside the region from {d} to {d}", .{ value, place, start, k.table_at });
        }
    }
}

fn codeListsFramed(ctx: *Ctx) void {
    const all = ctx.rows(lw.Stored.CodeRegion);
    for (ctx.rows(lw.Stored.Code), 0..) |k, i| {
        if (k.form != .lists) continue;
        const region = k.regions.first.at(all);
        if (k.unknown_0 < region.offset or k.unknown_0 >= k.table_at) ctx.fail(.code, i, "unknown_0 {d} outside the region from {d} to {d}", .{ k.unknown_0, region.offset, k.table_at });
        codeListEntries(ctx, k, i, region.offset);
        codeListPages(ctx, k, i, region.offset, ctx.bytes(region.bytes));
    }
}

fn fixupsInRegions(ctx: *Ctx, regions: []const lw.Stored.CodeRegion, run: lw.Run(lw.Stored.CodeFixup), bound: ?u32) void {
    for (run.slice(ctx.rows(lw.Stored.CodeFixup)), law.num(run.first)..) |f, j| {
        if (f.region >= regions.len) {
            ctx.fail(.code_fixup, j, "region {d} of {d}", .{ f.region, regions.len });
        } else if (f.offset >= regions[f.region].bytes.len) {
            ctx.fail(.code_fixup, j, "offset {d} past a region of {d} bytes", .{ f.offset, regions[f.region].bytes.len });
        }
        if (bound) |b| {
            if (f.unknown_8 > b) ctx.fail(.code_fixup, j, "addend {d} past a bound of {d} bytes", .{ f.unknown_8, b });
        }
    }
}

fn codeFixupsInTheirRegion(ctx: *Ctx) void {
    const all = ctx.rows(lw.Stored.CodeRegion);
    for (ctx.rows(lw.Stored.Code)) |k| {
        if (k.form != .regions) continue;
        const regions = k.regions.slice(all);
        for (regions) |x| fixupsInRegions(ctx, regions, x.fixups, @intCast(x.bytes.len));
    }
}

fn codeRegionsFramed(ctx: *Ctx) void {
    const all = ctx.rows(lw.Stored.CodeRegion);
    const imports = ctx.rows(lw.Stored.CodeImport);
    const texts = ctx.rows(lw.Stored.Text);
    for (ctx.rows(lw.Stored.Code), 0..) |k, i| {
        if (k.form != .regions) continue;
        const regions = k.regions.slice(all);
        if (k.unknown_0 < regions[0].offset or k.unknown_0 >= k.table_at) ctx.fail(.code, i, "unknown_0 {d} outside the regions from {d} to {d}", .{ k.unknown_0, regions[0].offset, k.table_at });
        for (k.imports.slice(imports)) |x| fixupsInRegions(ctx, regions, x.fixups, null);
        for (regions) |x| fixupsInRegions(ctx, regions, x.fixups, k.table_at - x.offset);
        for (law.num(k.texts.first)..k.texts.end()) |j| {
            for (ctx.bytes(texts[j].text)) |ch| {
                if (ch < first_printable or ch >= delete) {
                    ctx.fail(.text, j, "byte {d}", .{ch});
                    break;
                }
            }
        }
    }
}

fn callsFollowOpcode(ctx: *Ctx, regions: []const lw.Stored.CodeRegion, run: lw.Run(lw.Stored.CodeFixup)) void {
    for (run.slice(ctx.rows(lw.Stored.CodeFixup)), law.num(run.first)..) |f, j| {
        if (f.unknown_0 != call_kind or f.region >= regions.len) continue;
        const bytes = ctx.bytes(regions[f.region].bytes);
        if (f.offset == 0 or f.offset > bytes.len or bytes[f.offset - 1] != call_opcode) ctx.fail(.code_fixup, j, "kind {d} at offset {d} not after byte 0xe8", .{ f.unknown_0, f.offset });
    }
}

fn codeCallFixups(ctx: *Ctx) void {
    const all = ctx.rows(lw.Stored.CodeRegion);
    const imports = ctx.rows(lw.Stored.CodeImport);
    for (ctx.rows(lw.Stored.Code)) |k| {
        if (k.form != .regions or k.architecture != arch_i386) continue;
        const regions = k.regions.slice(all);
        for (k.imports.slice(imports)) |x| callsFollowOpcode(ctx, regions, x.fixups);
        for (regions) |x| callsFollowOpcode(ctx, regions, x.fixups);
    }
}

const tag_hbuf = law.tag("HBUF");
const tag_fpts = law.tag("FPTS");

fn hbufTexts(ctx: *Ctx) void {
    const blocks = ctx.rows(lw.Stored.TextBlock);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_hbuf) continue;
        if (s.body_table != .text_block or blocks[law.num(s.body)].form != .counted_list) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
        } else if (blocks[law.num(s.body)].rest.len != 0) {
            ctx.fail(.text_block, s.body, "{d} bytes after the texts", .{blocks[law.num(s.body)].rest.len});
        }
    }
}

fn fptsTagStores(ctx: *Ctx) void {
    const stores = ctx.rows(lw.Stored.TagStore);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_fpts) continue;
        if (s.body_table != .tag_store or stores[law.num(s.body)].form != .diagram) {
            ctx.fail(.section, i, "held in table {d}", .{s.body_table});
        } else if (stores[law.num(s.body)].rest.len != 0) {
            ctx.fail(.tag_store, s.body, "{d} bytes after the tags", .{stores[law.num(s.body)].rest.len});
        }
    }
}

fn dataSpacesStopOnlyAtFaults(ctx: *Ctx) void {
    const faults = ctx.rows(lw.Derived.Fault);
    const slots = ctx.rows(lw.Stored.DataSlot);
    for (ctx.rows(lw.Stored.DataSpace), 0..) |d, i| {
        var stopped = false;
        for (faults) |f| stopped = stopped or (f.section == d.section and f.reason == .data_space_stopped);
        if ((d.rest.len != 0) != stopped) ctx.fail(.data_space, i, "{d} bytes of rest, stopped {}", .{ d.rest.len, stopped });
        for (d.slots.slice(slots), 0..) |s, k| if (s.rest.len != 0) ctx.fail(.data_slot, d.slots.nth(k), "{d} bytes before its value", .{s.rest.len});
    }
}

fn savePatchZero(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.SaveRecord), 0..) |s, i| {
        if (s.version.patch() != 0) ctx.fail(.save_record, i, "version 0x{x:0>8}", .{@backingInt(s.version)});
    }
}

const one_half: u32 = @bitCast(@as(f32, 0.5));
const print_unknown_4 = [_]u32{ 1, 0x01000000 };

fn printHalf(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.Print), 0..) |p, i| {
        const bits: u32 = @bitCast(p.unknown_116);
        if (bits != one_half) ctx.fail(.print, i, "unknown_116 is 0x{x:0>8}", .{bits});
    }
}

fn printUnknown4(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.Print), 0..) |p, i| {
        if (std.mem.findScalar(u32, &print_unknown_4, p.unknown_4) == null) ctx.fail(.print, i, "unknown_4 is 0x{x:0>8}", .{p.unknown_4});
    }
}

const tag_cpst = law.tag("CPST");
const link_vivi = law.fourcc("VIVI");

fn polymorphicMenuTexts(ctx: *Ctx) void {
    const saves = ctx.rows(lw.Stored.SaveRecord);
    if (saves.len == 0 or saves[0].kind != .polymorphic) return;
    var instances: u32 = 0;
    for (ctx.rows(lw.Stored.Link)) |l| instances += @intFromBool(l.kind == link_vivi);
    var menus: u32 = 0;
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.tag != tag_cpst) continue;
        menus += 1;
        if (s.body_table != .text_block) {
            ctx.fail(.section, i, "a CPST section held in {s}", .{@tagName(s.body_table)});
            continue;
        }
        const b = ctx.rows(lw.Stored.TextBlock)[law.num(s.body)];
        if (b.texts.count != instances) ctx.fail(.text_block, s.body, "{d} texts for {d} VIVI links", .{ b.texts.count, instances });
    }
    if (menus != 1) ctx.fail(.section, lw.schema.none, "{d} CPST sections", .{menus});
}

const guid = struct {
    const len = 16;
    const version = 4;
    const ms_version_byte = 7;
    const big_endian_version_byte = 6;
    const variant_byte = 8;
    const variant_mask = 0xc0;
    const variant = 0x80;
    const version_shift = 4;
};

fn guidOrZero(b: []const u8) bool {
    if (b.len != guid.len) return false;
    if (std.mem.allEqual(u8, b, 0)) return true;
    if (b[guid.variant_byte] & guid.variant_mask != guid.variant) return false;
    return b[guid.ms_version_byte] >> guid.version_shift == guid.version or b[guid.big_endian_version_byte] >> guid.version_shift == guid.version;
}

fn saveRecordGuids(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.SaveRecord), 0..) |s, i| {
        const spans = [_]lw.Span(.bytes){ s.unknown_52, s.unknown_80, s.unknown_120 };
        const names = [_][]const u8{ "unknown_52", "unknown_80", "unknown_120" };
        for (spans, names) |span, name| {
            if (span.len != 0 and !guidOrZero(ctx.bytes(span))) ctx.fail(.save_record, i, "{s} is {x}", .{ name, ctx.bytes(span) });
        }
    }
}

pub const laws = [_]law.Spec{
    .{ .name = "save_patch_zero", .statement = "the patch digit of the version of every save record, bits 16 to 19, is 0", .needs = &.{.save_record}, .check = savePatchZero },
    .{ .name = "print_unknown_116_half", .statement = "the float unknown_116 of every print record is one half, 0x3f000000", .needs = &.{.print}, .check = printHalf },
    .{ .name = "print_unknown_4", .statement = "the word unknown_4 of every print record is 1 or 0x01000000", .needs = &.{.print}, .check = printUnknown4 },
    .{ .name = "polymorphic_menu_texts", .statement = "a document whose save record is of kind LW_VI_KIND_POLYMORPHIC has one CPST section, a text block holding one text per link of kind VIVI", .needs = &.{ .save_record, .section }, .reads = &.{ .link, .text_block }, .check = polymorphicMenuTexts },
    .{ .name = "save_record_guids", .statement = "each of unknown_52, unknown_80 and unknown_120 of a save record, where it is not empty, is 16 zero bytes or a version-4 GUID of variant bits 10 in byte 8, in Microsoft's byte order (the version in the high nibble of byte 7) or the big-endian order (in that of byte 6)", .needs = &.{.save_record}, .check = saveRecordGuids, .expect = .{ .documents = 4, .violations = 11, .reason = "_LaunchHelp.vi holds a version-1 GUID in Microsoft's byte order in unknown_52 and unknown_80, and three files of the lvctl tooling of one repository hold in all three fields 16 bytes that read as two little-endian doubles between 0 and 1" } },
    .{ .name = "data_spaces_stop_only_at_faults", .statement = "a data space has bytes after its last value exactly when its walk stopped (a fault of reason data_space_stopped on its section), and no slot has bytes before its value", .needs = &.{ .data_space, .data_slot, .fault }, .check = dataSpacesStopOnlyAtFaults },
    .{ .name = "save_stage_named", .statement = "the version of every save record has a named release stage", .needs = &.{.save_record}, .check = saveStageNamed },
    .{ .name = "libn_clean", .statement = "no library name in a LIBN section holds a control character", .needs = &.{ .section, .text_block, .text }, .check = libnClean },
    .{ .name = "vins_directory", .statement = "the first VINS section lists, in order, the names of the LVIN files the others hold", .needs = &.{ .section, .text_block, .text }, .check = vinsDirectory },
    .{ .name = "link_lists_walked", .statement = "every link list is walked to its end", .needs = &.{.link_list}, .check = linkListsWalked },
    .{ .name = "bfal_records_framed", .statement = "every BFAL section is a count and that many records of two words and a byte, to its end, and the first word of each record is no less than the one before", .needs = &.{ .section, .number_block, .number_record }, .check = bfalRecordsFramed },
    .{ .name = "hbuf_texts", .statement = "every HBUF section is a list of texts, each a u32 length and the text, to its end", .needs = &.{ .section, .text_block }, .check = hbufTexts },
    .{ .name = "fpts_tag_stores", .statement = "every FPTS section is a diagram tag store, an oid and a tag count per object and their tags, read to its end", .needs = &.{ .section, .tag_store }, .check = fptsTagStores },
    .{ .name = "code_regions_framed", .statement = "in every code section of the regions form, the word at offset 0 lies in the regions, every fixup lies in the region it names, every fixup listed after a region's offset has an addend that, added to that offset, does not pass the fixup table, and every trailer text is printable ASCII", .needs = &.{ .code, .code_region, .code_import, .code_fixup, .text }, .check = codeRegionsFramed },
    .{ .name = "code_fixups_in_their_region", .statement = "every fixup listed after a region's offset has an addend no more than that region's length", .needs = &.{ .code, .code_region, .code_fixup }, .check = codeFixupsInTheirRegion, .expect = .{ .documents = 1, .violations = 1, .reason = "one mx64 section of 78188602_kYili.png lists after a region of 1024 bytes a fixup whose addend, 1030, reaches 6 bytes into the next region" } },
    .{ .name = "code_call_fixups", .statement = "in every i386 code section of the regions form, every fixup of kind 2 follows a byte 0xE8", .needs = &.{ .code, .code_region, .code_import, .code_fixup }, .check = codeCallFixups },
    .{ .name = "code_lists_framed", .statement = "in every code section of the lists form, the word at offset 0 lies in the region; every entry but the last has an offset word that, with the word after it, lies in the region, and the last has offset word 1; and every page offset is the place in the region of an address word whose value lies in the region", .needs = &.{ .code, .code_region }, .check = codeListsFramed },
    .{ .name = "gcdi_scopes_nest", .statement = "every GCDI section is a count and that many records, each a lead byte of 1, 2 or 3 and, unless the lead is 3, a word, to its end; the records led by 2 and 3 nest as opening and closing brackets", .needs = &.{ .section, .number_block, .number_record }, .check = gcdiScopesNest },
    .{ .name = "save_record_words", .statement = "the word at offset 44 of every save record repeats the word at offset 40", .needs = &.{.save_record}, .check = saveRecordWords },
    .{ .name = "metafile_bitmaps_framed", .statement = "every metafile record of type 76 or 81 is read as its fixed words, its bitmap info and its bits, with nothing left, and every bitmap info begins with the little-endian word 40", .needs = &.{.metafile_record}, .check = metafileBitmapsFramed },
    .{ .name = "metafile_comments_framed", .statement = "every metafile record of type 70 is read as seven words, a Windows metafile and fewer than four zero bytes, and every such metafile begins with the little-endian u16 values 1 and 9 and ends with the bytes 03 00 00 00 00 00", .needs = &.{.metafile_record}, .check = metafileCommentsFramed },
    .{ .name = "metafile_records_in_words", .statement = "every metafile record of type 9, 10, 11, 17 to 20, 24, 25, 37, 38, 48, 49, 14 or 75 is read as little-endian words with nothing left: two for types 9 to 11, five for 38, one for the others of fixed size; for 49 a handle, a word of the version 0x300 in its low half and an entry count in its high half, then that many entries; for 14 an entry count, the offset 16, that many entries and the record's size, the count that of its metafile's header; for 75 a region size, a mode and a region of that size, empty or a 32-byte header and that many 16-byte rectangles as the header counts", .needs = &.{ .metafile, .metafile_record, .word }, .check = metafileRecordsInWords },
    .{ .name = "image_lengths_follow", .statement = "in every image but the header form, the word at offset 12 is the number of bytes of the body after offset 16 and the word at offset 18 the number after offset 22", .needs = &.{ .image, .coverage }, .check = imageLengthsFollow },
    .{ .name = "small_sections_hold", .statement = "every HLPX and HLPU section is one little-endian word 1 and every PALM one such word 0, every GCPR section 13 zero bytes, every FLAG section one byte, 0 or 2, and every HLPW section a counted text and zero fill", .needs = &.{ .section, .number_block, .text_block, .word }, .check = smallSections },
    .{ .name = "link_guids", .statement = "every guid part of a link is 36 characters, lowercase hexadecimal digits in groups of 8, 4, 4, 4 and 12 joined by hyphens", .needs = &.{.link_part}, .check = linkGuids },
    .{ .name = "lpth_paths", .statement = "every LPTH section is a count and that many PTH0 paths, to its end", .needs = &.{ .section, .text_block, .word }, .check = lpthPaths },
    .{ .name = "path_sections", .statement = "every PATH section is one PTH0 path, read to its end", .needs = &.{ .section, .text_block }, .check = pathSections },
    .{ .name = "rtmp_paths", .statement = "every RTMP section is one PTH0 path, read to its end, whose last component ends in .rtm", .needs = &.{ .section, .text_block, .text }, .check = rtmpPaths },
    .{ .name = "string_list_sections", .statement = "every STR# section is a u16 count and that many Pascal strings, to its end", .needs = &.{ .section, .text_block, .text }, .check = stringListSections },
    .{ .name = "fprt_rectangles", .statement = "every FPRT section is six big-endian u16 values, the second 0 and the last four a rectangle, top, left, bottom and right as signed values, with top <= bottom and left <= right", .needs = &.{ .section, .number_block, .word }, .check = fprtRectangles },
    .{ .name = "gtmi_pairs", .statement = "every GTMI section is big-endian u32 values to its end: a count and that many pairs, the first value of each pair greater than that of the pair before", .needs = &.{ .section, .number_block, .word }, .check = gtmiPairs },
    .{ .name = "hbin_entries", .statement = "every HBIN section is big-endian u32 values to its end: 1, a count and that many entries of five values, in a document that also holds an HBUF section", .needs = &.{ .section, .number_block, .word }, .check = hbinEntries },
    .{ .name = "vims_pairs", .statement = "every VIMS section is big-endian u16 values to its end: 0xffff, 0, a count and that many pairs, exactly one value of each pair 0xffff", .needs = &.{ .section, .number_block, .word }, .check = vimsPairs },
    .{ .name = "directory_members", .statement = "every ADir section is a directory of version 2 whose words at offsets 0, 12 and 16 are zero, with one entry per UCRF section of its document; each entry names a UCRF section by its id and by its name, its words at offsets 16 and 20 are zero and the stage byte of its version is 0x80; where that section holds a file, the entry's kind is the file's kind and the major byte of its version that of the file's", .needs = &.{ .section, .directory, .directory_entry }, .check = directoryMembers },
    .{ .name = "tag_values_framed", .statement = "every value of a VI tag store is a flattened variant or bytes the library does not frame, never both", .needs = &.{ .tag_store, .tag_entry }, .check = tagValuesFramed },
    .{ .name = "icon_edits_framed", .statement = "every value of the tag NI_IconEditor in a VI tag store is a flattened variant whose string bytes are either framed into one icon edit or classed; no other value and no attribute has an icon edit, and a variant with one has no classed bytes", .needs = &.{ .tag_store, .tag_entry, .variant, .icon_edit }, .check = iconEditsFramed },
    .{ .name = "icon_layer_forms", .statement = "a picture of an icon edit's layer read as one drawing instruction holds at least (bottom - top) * (right - left) * depth / 8 bytes of pixels, and has a mask only for opcode 0x28", .needs = &.{.icon_layer}, .check = iconLayerForms },
    .{ .name = "variant_strings_classed", .statement = "the value of a flattened variant is classed exactly when its top-level type is a string, code 0x30, holding a byte below 0x20 but tab, line feed and carriage return; then data holds the string's length word alone and the classed bytes follow it, or an icon edit frames them", .needs = &.{ .variant, .type_pool, .type, .word }, .check = variantStringsClassed },
    .{ .name = "variant_type_counts", .statement = "every flattened variant owns one type pool, of grammar LW_TYPE_GRAMMAR_VARIANT, whose top-level list holds at most one type", .needs = &.{ .variant, .type_pool }, .check = variantTypeCounts },
    .{ .name = "variant_attribute_counts", .statement = "no attribute of a flattened variant has attributes", .needs = &.{.variant}, .check = variantAttributeCounts },
    .{ .name = "str_pascal_strings", .statement = "every STR section held as a text block is one Pascal string filling the section", .needs = &.{ .section, .text_block }, .check = strPascalStrings },
};
