const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const c = law.c;

const stage_shift = 8;
const byte_mask = 0xff;
const first_printable = 0x20;
const delete = 0x7f;
const tag_libn = law.fourcc("LIBN");
const tag_vins = law.fourcc("VINS");
const kind_lvin = law.fourcc("LVIN");
const tag_bfal = law.fourcc("BFAL");
const tag_gcdi = law.fourcc("GCDI");

const Stage = enum(u8) { development = 0x20, alpha = 0x40, beta = 0x60, release = 0x80, _ };

fn stageNamed(version: u32) bool {
    return switch (@as(Stage, @fromBackingInt(@as(u8, @truncate(version >> stage_shift))))) {
        .development, .alpha, .beta, .release => true,
        _ => false,
    };
}

fn saveStageNamed(ctx: *Ctx) void {
    for (ctx.rows(.save_record), 0..) |s, i| {
        if (!stageNamed(s.version)) ctx.fail(.save_record, @intCast(i), "version 0x{x:0>8} has stage byte 0x{x:0>2}", .{ s.version, (s.version >> stage_shift) & byte_mask });
    }
}

fn versionStages(ctx: *Ctx) void {
    for (ctx.rows(.version)) |v| ctx.count((v.version >> stage_shift) & byte_mask, 1);
}

fn libnClean(ctx: *Ctx) void {
    const blocks = ctx.rows(.text_block);
    const texts = ctx.rows(.text);
    for (ctx.rows(.section)) |s| {
        if (s.tag != tag_libn or s.body_table != law.Table.text_block.id()) continue;
        const b = blocks[s.body];
        for (b.texts_first..b.texts_first + b.texts_count) |k| {
            for (ctx.bytes(texts[k].text), 0..) |ch, j| {
                if (ch < first_printable or ch == delete) {
                    ctx.fail(.text, @intCast(k), "byte 0x{x:0>2} at {d} of a library name", .{ ch, j });
                    break;
                }
            }
        }
    }
}

fn vinsDirectory(ctx: *Ctx) void {
    const sections = ctx.rows(.section);
    const blocks = ctx.rows(.text_block);
    const texts = ctx.rows(.text);
    var directory: ?usize = null;
    var instances: u32 = 0;
    for (sections, 0..) |s, i| {
        if (s.tag != tag_vins) continue;
        if (s.body_table == law.Table.file.id()) instances += 1 else if (directory == null) directory = i;
    }
    const d = directory orelse {
        if (instances != 0) ctx.fail(.section, law.none, "{d} instances and no directory", .{instances});
        return;
    };
    if (sections[d].body_table != law.Table.text_block.id() or blocks[sections[d].body].form != c.LW_TEXT_SLOTS) {
        ctx.fail(.section, @intCast(d), "the directory is held in table {d}", .{sections[d].body_table});
        return;
    }
    const dir = blocks[sections[d].body];
    if (dir.texts_count != instances) ctx.fail(.text_block, sections[d].body, "{d} names for {d} instances", .{ dir.texts_count, instances });
    var k: u32 = 0;
    for (sections, 0..) |s, i| {
        if (k >= dir.texts_count) break;
        if (s.tag != tag_vins or s.body_table != law.Table.file.id()) continue;
        const inner = law.open(ctx.doc.?, @intCast(i)) orelse continue;
        const files = law.rowsUntracked(inner, .file);
        const summary = law.rowsUntracked(inner, .summary);
        const name = ctx.bytes(texts[dir.texts_first + k].text);
        if (files.len != 0 and files[0].kind != kind_lvin) ctx.fail(.section, @intCast(i), "an instance of kind {s}", .{&law.fourccText(files[0].kind)});
        if (summary.len != 0) {
            const have = law.bytesIn(inner, summary[0].name);
            var a: [64]u8 = undefined;
            var b: [64]u8 = undefined;
            if (!std.mem.eql(u8, name, have)) ctx.fail(.text, dir.texts_first + k, "the directory names \"{s}\", the instance \"{s}\"", .{ law.quote(&a, name), law.quote(&b, have) });
        }
        k += 1;
    }
}

fn linkListsWalked(ctx: *Ctx) void {
    for (ctx.rows(.link_list), 0..) |l, i| {
        if (l.rest.len != 0) ctx.fail(.link_list, @intCast(i), "the walk stops {d} bytes short after {d} links", .{ l.rest.len, l.links_count });
    }
}

fn linkKindsCatalogued(ctx: *Ctx) void {
    const kinds = ctx.rows(.link_kind);
    for (ctx.rows(.link)) |l| {
        const known = for (kinds) |k| {
            if (k.kind == l.kind) break true;
        } else false;
        if (!known) ctx.count(l.kind, 1);
    }
}

fn bfalRecordsFramed(ctx: *Ctx) void {
    const blocks = ctx.rows(.number_block);
    const records = ctx.rows(.number_record);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_bfal) continue;
        if (s.body_table != law.Table.number_block.id() or blocks[s.body].form != c.LW_NUMBERS_RECORDS) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        const b = blocks[s.body];
        if (b.rest.len != 0) ctx.fail(.number_block, s.body, "{d} bytes after {d} records", .{ b.rest.len, b.records_count });
        for (b.records_first + 1..b.records_first + b.records_count) |k| {
            if (records[k].word < records[k - 1].word) ctx.fail(.number_record, @intCast(k), "word {d} after {d}", .{ records[k].word, records[k - 1].word });
        }
    }
}

fn gcdiScopesNest(ctx: *Ctx) void {
    const blocks = ctx.rows(.number_block);
    const records = ctx.rows(.number_record);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_gcdi) continue;
        if (s.body_table != law.Table.number_block.id() or blocks[s.body].form != c.LW_NUMBERS_SCOPES) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        const b = blocks[s.body];
        if (b.rest.len != 0) ctx.fail(.number_block, s.body, "{d} bytes after {d} records", .{ b.rest.len, b.records_count });
        var depth: u32 = 0;
        for (b.records_first..b.records_first + b.records_count) |k| {
            switch (records[k].byte) {
                c.LW_SCOPE_OPEN => depth += 1,
                c.LW_SCOPE_CLOSE => {
                    if (depth == 0) {
                        ctx.fail(.number_record, @intCast(k), "a close with no scope open", .{});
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

const md5_of_nothing = [_]u8{ 0xd4, 0x1d, 0x8c, 0xd9, 0x8f, 0x00, 0xb2, 0x04, 0xe9, 0x80, 0x09, 0x98, 0xec, 0xf8, 0x42, 0x7e };

fn firstDigestsOfNothing(ctx: *Ctx) void {
    const sections = ctx.rows(.section);
    for (ctx.rows(.digest)) |d| {
        if (std.mem.eql(u8, ctx.bytes(d.digest), &md5_of_nothing)) ctx.count(sections[d.section].tag, 1);
    }
    for (ctx.rows(.save_record)) |s| {
        if (std.mem.eql(u8, ctx.bytes(s.digest96), &md5_of_nothing)) ctx.count(sections[s.section].tag, 1);
    }
}

const guid_len = 16;
const guid_variant_byte = 8;
const guid_variant_mask = 0xc0;
const guid_variant = 0x80;
const guid_little_version_byte = 7;
const guid_big_version_byte = 6;
const guid_version_shift = 4;
const guid_version_random = 4;

const GuidKind = enum(u64) { zero, little_endian_version_4, big_endian_version_4, other };

fn guidKindName(v: u64) []const u8 {
    return @tagName(@as(GuidKind, @fromBackingInt(v)));
}

fn guidKind(b: []const u8) GuidKind {
    if (std.mem.indexOfNone(u8, b, &.{0}) == null) return .zero;
    if (b[guid_variant_byte] & guid_variant_mask != guid_variant) return .other;
    if (b[guid_little_version_byte] >> guid_version_shift == guid_version_random) return .little_endian_version_4;
    if (b[guid_big_version_byte] >> guid_version_shift == guid_version_random) return .big_endian_version_4;
    return .other;
}

fn saveRecordTails(ctx: *Ctx) void {
    for (ctx.rows(.save_record)) |s| ctx.count(s.tail_form, 1);
}

fn saveRecordGuids(ctx: *Ctx) void {
    for (ctx.rows(.save_record)) |s| {
        for ([_]law.Span{ s.unknown52, s.unknown80, s.unknown120 }) |g| {
            if (g.len == guid_len) ctx.count(@backingInt(guidKind(ctx.bytes(g))), 1);
        }
    }
}

const DigestKind = enum(u64) { of_nothing, zero, other };

fn digestKindName(v: u64) []const u8 {
    return @tagName(@as(DigestKind, @fromBackingInt(v)));
}

fn saveRecordDigests(ctx: *Ctx) void {
    for (ctx.rows(.save_record)) |s| {
        if (s.digest144.len == 0) continue;
        const b = ctx.bytes(s.digest144);
        const kind: DigestKind = if (std.mem.eql(u8, b, &md5_of_nothing)) .of_nothing else if (std.mem.indexOfNone(u8, b, &.{0}) == null) .zero else .other;
        ctx.count(@backingInt(kind), 1);
    }
}

fn saveRecordTailWords(ctx: *Ctx) void {
    law.tallyFields(ctx, .save_record, &.{ "unknown112", "unknown116", "unknown136", "unknown140" });
}

fn textRecordWords(ctx: *Ctx) void {
    law.tallyFields(ctx, .text_record, &.{ "unknown0", "unknown44", "unknown52", "unknown56", "unknown60", "unknown64", "unknown68" });
}

const emr_bit_blt = 76;
const emr_stretch_dibits = 81;
const bitmap_header_len = 40;
const word = 4;

fn metafileBitmapsFramed(ctx: *Ctx) void {
    for (ctx.rows(.metafile_record), 0..) |x, i| {
        if (x.type != emr_bit_blt and x.type != emr_stretch_dibits) continue;
        if (x.words_count == 0 or x.parameters.len != 0) {
            ctx.fail(.metafile_record, @intCast(i), "type {d} not framed", .{x.type});
            continue;
        }
        ctx.count(x.type, 1);
        const info = ctx.bytes(x.bitmap_info);
        if (info.len != 0 and (info.len < word or std.mem.readInt(u32, info[0..word], .little) != bitmap_header_len)) ctx.fail(.metafile_record, @intCast(i), "bitmap info of {d} bytes not led by the word 40", .{info.len});
    }
}

const emr_comment = 70;
const comment_words = 7;
const wmf_head = [_]u8{ 0x01, 0x00, 0x09, 0x00 };
const wmf_end = [_]u8{ 0x03, 0x00, 0x00, 0x00, 0x00, 0x00 };

fn metafileCommentsFramed(ctx: *Ctx) void {
    for (ctx.rows(.metafile_record), 0..) |x, i| {
        if (x.type != emr_comment) continue;
        const pad = ctx.bytes(x.parameters);
        const zeros = for (pad) |b| {
            if (b != 0) break false;
        } else true;
        if (x.words_count != comment_words or pad.len >= word or !zeros) {
            ctx.fail(.metafile_record, @intCast(i), "type {d} not framed", .{x.type});
            continue;
        }
        ctx.count(x.type, 1);
        const m = ctx.bytes(x.windows_metafile);
        if (!std.mem.startsWith(u8, m, &wmf_head) or !std.mem.endsWith(u8, m, &wmf_end)) ctx.fail(.metafile_record, @intCast(i), "a Windows metafile of {d} bytes without its header or end record", .{m.len});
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
    if (std.mem.indexOfScalar(u32, &emr_two_words, kind) != null) return n == 2;
    if (std.mem.indexOfScalar(u32, &emr_one_word, kind) != null) return n == 1;
    return switch (kind) {
        emr_create_pen => n == 5,
        emr_create_palette => n >= 2 and @as(u16, @truncate(w[1].value)) == palette_version and n == 2 + (w[1].value >> palette_count_shift),
        emr_end => n >= 3 and w[1].value == end_entries_at and n == 3 + @as(u64, w[0].value) and w[n - 1].value == emr_record_head + n * word,
        emr_select_clip_region => n >= 2 and w[0].value == (n - 2) * word and (w[0].value == 0 or (n >= 2 + region_header / word and w[2].value == region_header and w[0].value == region_header + @as(u64, w[4].value) * region_rectangle)),
        else => null,
    };
}

fn metafileRecordsInWords(ctx: *Ctx) void {
    const records = ctx.rows(.metafile_record);
    const words = ctx.rows(.word);
    for (ctx.rows(.metafile)) |m| {
        for (records[m.records_first..][0..m.records_count], m.records_first..) |x, i| {
            const w = words[x.words_first..][0..x.words_count];
            const agree = metafileWordsAgree(x.type, w) orelse continue;
            if (!agree or x.parameters.len != 0) {
                ctx.fail(.metafile_record, @intCast(i), "type {d} not read as words", .{x.type});
                continue;
            }
            if (x.type == emr_end and w[0].value != m.palette_entries) ctx.fail(.metafile_record, @intCast(i), "an end record of {d} palette entries in a metafile of {d}", .{ w[0].value, m.palette_entries });
            ctx.count(x.type, 1);
        }
    }
}

fn printWords(ctx: *Ctx) void {
    law.tallyFields(ctx, .print, &.{ "unknown4", "unknown8", "unknown12", "unknown36", "unknown40", "unknown44", "unknown76", "unknown80", "unknown84", "unknown88", "unknown108" });
}

fn historyWords(ctx: *Ctx) void {
    law.tallyFields(ctx, .history, &.{ "unknown16", "unknown36" });
}

fn saveRecordWords(ctx: *Ctx) void {
    law.tallyFields(ctx, .save_record, &.{ "unknown40", "unknown48" });
    for (ctx.rows(.save_record), 0..) |s, i| {
        if (s.unknown44 != s.unknown40) ctx.fail(.save_record, @intCast(i), "unknown44 0x{x} after unknown40 0x{x}", .{ s.unknown44, s.unknown40 });
    }
}

const image_length12_from = 16;
const image_length18_from = 22;

fn imageLengthsFollow(ctx: *Ctx) void {
    const coverage = ctx.rows(.coverage);
    for (ctx.rows(.image), 0..) |m, i| {
        if (m.form == c.LW_IMAGE_HEADER) continue;
        const bytes = coverage[m.section].bytes;
        if (m.length12 + image_length12_from != bytes or m.length18 + image_length18_from != bytes) ctx.fail(.image, @intCast(i), "lengths {d} and {d} in a body of {d} bytes", .{ m.length12, m.length18, bytes });
    }
}

fn imageWords(ctx: *Ctx) void {
    law.tallyFields(ctx, .image, &.{ "unknown16", "unknown40", "unknown44", "unknown46" });
}

const tag_gcpr = law.fourcc("GCPR");
const tag_flag = law.fourcc("FLAG");
const tag_hlpx = law.fourcc("HLPX");
const tag_hlpu = law.fourcc("HLPU");
const tag_palm = law.fourcc("PALM");
const tag_hlpw = law.fourcc("HLPW");
const gcpr_zeros = 13;
const flag_values = [_]u32{ 0, 2 };

fn smallSections(ctx: *Ctx) void {
    const numbers = ctx.rows(.number_block);
    const texts = ctx.rows(.text_block);
    const words = ctx.rows(.word);
    for (ctx.rows(.section), 0..) |s, i| {
        const want: ?u32 = switch (s.tag) {
            tag_hlpx, tag_hlpu => 1,
            tag_palm => 0,
            tag_gcpr, tag_flag, tag_hlpw => null,
            else => continue,
        };
        ctx.count(s.tag, 1);
        const held = if (s.tag == tag_hlpw) s.body_table == law.Table.text_block.id() and texts[s.body].form == c.LW_TEXT_COUNTED and texts[s.body].rest.len == 0 else s.body_table == law.Table.number_block.id() and numbers[s.body].rest.len == 0 and switch (s.tag) {
            tag_gcpr => numbers[s.body].form == c.LW_NUMBERS_ZEROS and numbers[s.body].value == gcpr_zeros,
            tag_flag => numbers[s.body].form == c.LW_NUMBERS_BYTES and numbers[s.body].words_count == 1 and std.mem.indexOfScalar(u32, &flag_values, words[numbers[s.body].words_first].value) != null,
            else => numbers[s.body].form == c.LW_NUMBERS_LITTLE_WORDS and numbers[s.body].words_count == 1 and words[numbers[s.body].words_first].value == want.?,
        };
        if (!held) ctx.fail(.section, @intCast(i), "a {s} section in table {d} that does not hold what the law states", .{ &law.fourccText(s.tag), s.body_table });
    }
}

const tag_lpth = law.fourcc("LPTH");

const SteppedSlot = enum(u16) { path_empty_tail = 2, basic_tail = 3, vi_reference = 6, typed_tail = 7, fixed_skip = 13, api_cache_head = 19, api_cache = 20, file_tail = 22, guid = 32, _ };

fn linkWordsBySlot(ctx: *Ctx) void {
    for (ctx.rows(.link_part)) |p| {
        switch (@as(SteppedSlot, @fromBackingInt(p.slot))) {
            .path_empty_tail, .basic_tail, .vi_reference, .typed_tail, .fixed_skip, .api_cache_head, .api_cache, .file_tail => ctx.count(p.slot, 1),
            else => {},
        }
    }
}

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
    for (ctx.rows(.link_part), 0..) |p, i| {
        if (p.slot != @backingInt(SteppedSlot.guid)) continue;
        if (!isGuid(ctx.bytes(p.bytes))) ctx.fail(.link_part, @intCast(i), "a guid of {d} bytes that is not lowercase hexadecimal groups of 8, 4, 4, 4 and 12", .{p.bytes.len});
        ctx.count(p.slot, 1);
    }
}

const tag_path = law.fourcc("PATH");

fn pathSections(ctx: *Ctx) void {
    const blocks = ctx.rows(.text_block);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_path) continue;
        if (s.body_table != law.Table.text_block.id() or blocks[s.body].form != c.LW_TEXT_PATH or blocks[s.body].rest.len != 0) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        ctx.count(blocks[s.body].value, 1);
    }
}

const tag_rtmp = law.fourcc("RTMP");
const run_time_menu = ".rtm";

fn rtmpPaths(ctx: *Ctx) void {
    const blocks = ctx.rows(.text_block);
    const texts = ctx.rows(.text);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_rtmp) continue;
        if (s.body_table != law.Table.text_block.id() or blocks[s.body].form != c.LW_TEXT_PATH or blocks[s.body].rest.len != 0 or blocks[s.body].texts_count == 0) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        const b = blocks[s.body];
        const last = ctx.bytes(texts[b.texts_first + b.texts_count - 1].text);
        if (!std.mem.endsWith(u8, last, run_time_menu)) ctx.fail(.section, @intCast(i), "a path to {s}", .{last});
        ctx.count(b.value, 1);
    }
}

const tag_string_list = law.fourcc("STR#");

fn stringListSections(ctx: *Ctx) void {
    const blocks = ctx.rows(.text_block);
    const texts = ctx.rows(.text);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_string_list) continue;
        if (s.body_table != law.Table.text_block.id() or blocks[s.body].form != c.LW_TEXT_SHORT_LIST or blocks[s.body].rest.len != 0) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        const b = blocks[s.body];
        for (texts[b.texts_first..][0..b.texts_count]) |t| ctx.count(@intFromBool(t.text.len != 0), 1);
    }
}

const tag_gtmi = law.fourcc("GTMI");

fn gtmiPairs(ctx: *Ctx) void {
    const blocks = ctx.rows(.number_block);
    const words = ctx.rows(.word);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_gtmi) continue;
        if (s.body_table != law.Table.number_block.id() or blocks[s.body].rest.len != 0 or blocks[s.body].words_count == 0) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        const w = words[blocks[s.body].words_first..][0..blocks[s.body].words_count];
        if (w.len != 1 + 2 * @as(u64, w[0].value)) {
            ctx.fail(.section, @intCast(i), "a count of {d} in {d} words", .{ w[0].value, w.len });
            continue;
        }
        var k: usize = 3;
        while (k < w.len) : (k += 2) if (w[k].value <= w[k - 2].value) ctx.fail(.section, @intCast(i), "pair {d} does not rise", .{k / 2});
        ctx.count(w[0].value, 1);
    }
}

const tag_hbin = law.fourcc("HBIN");
const hbin_lead = 1;
const hbin_head = 2;
const hbin_entry = 5;

fn hbinEntries(ctx: *Ctx) void {
    const blocks = ctx.rows(.number_block);
    const words = ctx.rows(.word);
    const sections = ctx.rows(.section);
    const buffered = for (sections) |s| {
        if (s.tag == tag_hbuf) break true;
    } else false;
    for (sections, 0..) |s, i| {
        if (s.tag != tag_hbin) continue;
        if (s.body_table != law.Table.number_block.id() or blocks[s.body].rest.len != 0 or blocks[s.body].words_count < hbin_head) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        const w = words[blocks[s.body].words_first..][0..blocks[s.body].words_count];
        if (w[0].value != hbin_lead or w.len != hbin_head + hbin_entry * @as(u64, w[1].value)) ctx.fail(.section, @intCast(i), "values {d} and {d} in {d} words", .{ w[0].value, w[1].value, w.len });
        if (!buffered) ctx.fail(.section, @intCast(i), "no HBUF section beside it", .{});
        ctx.count(w[1].value, 1);
    }
}

const tag_vims = law.fourcc("VIMS");
const vims_none = 0xffff;
const vims_head = 3;

fn vimsPairs(ctx: *Ctx) void {
    const blocks = ctx.rows(.number_block);
    const words = ctx.rows(.word);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_vims) continue;
        if (s.body_table != law.Table.number_block.id() or blocks[s.body].rest.len != 0 or blocks[s.body].words_count < vims_head) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        const w = words[blocks[s.body].words_first..][0..blocks[s.body].words_count];
        if (w[0].value != vims_none or w[1].value != 0 or w.len != vims_head + 2 * @as(u64, w[2].value)) {
            ctx.fail(.section, @intCast(i), "values {d} {d} {d} in {d} halves", .{ w[0].value, w[1].value, w[2].value, w.len });
            continue;
        }
        var k: usize = vims_head;
        while (k < w.len) : (k += 2) if ((w[k].value == vims_none) == (w[k + 1].value == vims_none)) ctx.fail(.section, @intCast(i), "pair {d} of {d} and {d}", .{ (k - vims_head) / 2, w[k].value, w[k + 1].value });
        ctx.count(w[2].value, 1);
    }
}

const tag_adir = law.fourcc("ADir");
const tag_ucrf = law.fourcc("UCRF");
const directory_version = 2;

fn directoryMembers(ctx: *Ctx) void {
    const sections = ctx.rows(.section);
    const directories = ctx.rows(.directory);
    const entries = ctx.rows(.directory_entry);
    var members: u32 = 0;
    for (sections) |s| {
        if (s.tag == tag_ucrf) members += 1;
    }
    for (sections, 0..) |s, i| {
        if (s.tag != tag_adir) continue;
        if (s.body_table != law.Table.directory.id()) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        const d = directories[s.body];
        if (d.version != directory_version or d.unknown0 != 0 or d.unknown12 != 0 or d.unknown16 != 0) ctx.fail(.directory, s.body, "version {d}, words {d} {d} {d}", .{ d.version, d.unknown0, d.unknown12, d.unknown16 });
        if (d.entries_count != members) ctx.fail(.directory, s.body, "{d} entries for {d} UCRF sections", .{ d.entries_count, members });
        for (entries[d.entries_first..][0..d.entries_count], d.entries_first..) |e, k| {
            if (e.unknown16 != 0 or e.unknown20 != 0 or (e.version >> stage_shift) & byte_mask != @backingInt(Stage.release)) ctx.fail(.directory_entry, @intCast(k), "words {d} {d}, version 0x{x:0>8}", .{ e.unknown16, e.unknown20, e.version });
            const m = for (sections, 0..) |u, j| {
                if (u.tag == tag_ucrf and u.id == @as(i32, @bitCast(e.id))) break j;
            } else {
                ctx.fail(.directory_entry, @intCast(k), "no UCRF section of id {d}", .{e.id});
                continue;
            };
            if (!std.mem.eql(u8, ctx.bytes(e.name), ctx.bytes(sections[m].name))) ctx.fail(.directory_entry, @intCast(k), "a name unlike that of UCRF section {d}", .{e.id});
            ctx.count(e.kind, 1);
            if (sections[m].body_table != law.Table.file.id()) continue;
            const inner = law.open(ctx.doc.?, @intCast(m)) orelse continue;
            const files = law.rowsUntracked(inner, .file);
            const summary = law.rowsUntracked(inner, .summary);
            const versions = law.rowsUntracked(inner, .version);
            if (files.len != 0 and files[0].kind != e.kind) ctx.fail(.directory_entry, @intCast(k), "kind {s}, the member's {s}", .{ &law.fourccText(e.kind), &law.fourccText(files[0].kind) });
            if (summary.len == 0 or summary[0].version >= versions.len) {
                ctx.fail(.directory_entry, @intCast(k), "a member without a version", .{});
            } else if (versions[summary[0].version].version >> major_shift != e.version >> major_shift) {
                ctx.fail(.directory_entry, @intCast(k), "version 0x{x:0>8}, the member's 0x{x:0>8}", .{ e.version, versions[summary[0].version].version });
            }
        }
    }
}

const tag_pict = law.fourcc("PICT");
const pict_compressed_quicktime = 0x8200;

fn pictsFramed(ctx: *Ctx) void {
    const picts = ctx.rows(.pict);
    const opcodes = ctx.rows(.pict_opcode);
    const images = ctx.rows(.quicktime_image);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_pict) continue;
        if (s.body_table != law.Table.pict.id()) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        const p = picts[s.body];
        if (p.rest.len != 0) ctx.fail(.pict, s.body, "{d} bytes after OpEndPic", .{p.rest.len});
        for (opcodes[p.opcodes_first..][0..p.opcodes_count], p.opcodes_first..) |x, k| {
            if (x.padding != 0) ctx.fail(.pict_opcode, @intCast(k), "padding byte 0x{x:0>2}", .{x.padding});
            if (x.opcode != pict_compressed_quicktime) continue;
            if (x.quicktime_count != 1) {
                ctx.fail(.pict_opcode, @intCast(k), "a CompressedQuickTime opcode of {d} bytes not read as an uncompressed image", .{x.data.len});
                continue;
            }
            const q = images[x.quicktime_first];
            const rest = ctx.bytes(q.rest);
            const even = q.pixels.len % 2 == 0;
            if (q.section != i or rest.len != @intFromBool(!even) or (rest.len != 0 and rest[0] != 0)) ctx.fail(.quicktime_image, x.quicktime_first, "section {d}, {d} pixel bytes and {d} after them", .{ q.section, q.pixels.len, rest.len });
            ctx.count(q.depth, 1);
        }
    }
}

const tag_fprt = law.fourcc("FPRT");
const fprt_values = 6;
const fprt_lead = 0x800;

fn fprtRectangles(ctx: *Ctx) void {
    const blocks = ctx.rows(.number_block);
    const words = ctx.rows(.word);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_fprt) continue;
        if (s.body_table != law.Table.number_block.id() or blocks[s.body].rest.len != 0 or blocks[s.body].words_count != fprt_values) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        const w = words[blocks[s.body].words_first..][0..fprt_values];
        const top: i16 = @bitCast(@as(u16, @truncate(w[2].value)));
        const left: i16 = @bitCast(@as(u16, @truncate(w[3].value)));
        const bottom: i16 = @bitCast(@as(u16, @truncate(w[4].value)));
        const right: i16 = @bitCast(@as(u16, @truncate(w[5].value)));
        if (w[1].value != 0 or top > bottom or left > right) ctx.fail(.section, @intCast(i), "values {d} {d} {d} {d} {d} {d}", .{ w[0].value, w[1].value, w[2].value, w[3].value, w[4].value, w[5].value });
        ctx.count(w[0].value, 1);
    }
}

fn lpthPaths(ctx: *Ctx) void {
    const blocks = ctx.rows(.text_block);
    const words = ctx.rows(.word);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_lpth) continue;
        if (s.body_table != law.Table.text_block.id() or blocks[s.body].form != c.LW_TEXT_PATHS) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
            continue;
        }
        const b = blocks[s.body];
        if (b.rest.len != 0) ctx.fail(.text_block, s.body, "{d} bytes after {d} paths", .{ b.rest.len, b.words_count / 2 });
        var k = b.words_first;
        while (k < b.words_first + b.words_count) : (k += 2) ctx.count(words[k].value, 1);
    }
}

fn tagValuesFramed(ctx: *Ctx) void {
    const stores = ctx.rows(.tag_store);
    const entries = ctx.rows(.tag_entry);
    for (stores) |s| {
        if (s.form != c.LW_TAGS_VI) continue;
        for (entries[s.entries_first..][0..s.entries_count], s.entries_first..) |e, i| {
            if (e.variant_count > 1) ctx.fail(.tag_entry, @intCast(i), "{d} variants", .{e.variant_count});
            if (e.variant_count == 0) ctx.count(s.framing, 1);
        }
    }
}

const VariantVersion = enum(u64) { other_major, saving_major };

fn variantVersionName(v: u64) []const u8 {
    return @tagName(@as(VariantVersion, @fromBackingInt(v)));
}

const major_shift = 24;

fn variantVersions(ctx: *Ctx) void {
    const saves = ctx.rows(.save_record);
    const major: ?u32 = if (saves.len != 0) saves[0].version >> major_shift else null;
    for (ctx.rows(.variant)) |v| ctx.count(@backingInt(if (major == v.version >> major_shift) VariantVersion.saving_major else VariantVersion.other_major), 1);
}

const VariantString = enum(u64) { text, classed, framed };

fn variantStringName(v: u64) []const u8 {
    return @tagName(@as(VariantString, @fromBackingInt(v)));
}

const string_code = 0x30;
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
    const pools = ctx.rows(.type_pool);
    const words = ctx.rows(.word);
    const types = ctx.rows(.type);
    for (ctx.rows(.variant), 0..) |v, i| {
        const string = v.pool_count == 1 and pools[v.pool_first].top_count == 1 and
            types[pools[v.pool_first].types_first + words[pools[v.pool_first].top_first].value].code == string_code;
        const data = ctx.bytes(v.data);
        if (v.edits_count != 0) {
            if (!string or data.len != string_length_bytes) ctx.fail(.variant, @intCast(i), "an icon edit of a value that is not a string's length word", .{}) else ctx.count(@backingInt(VariantString.framed), 1);
            continue;
        }
        if (v.classed.len == 0) {
            if (string and data.len >= string_length_bytes and !isText(data[string_length_bytes..])) ctx.fail(.variant, @intCast(i), "a string that is not text is not classed", .{});
            if (string) ctx.count(@backingInt(VariantString.text), 1);
            continue;
        }
        if (!string) {
            ctx.fail(.variant, @intCast(i), "classed bytes of a value that is not a string", .{});
        } else if (data.len != string_length_bytes or std.mem.readInt(u32, data[0..string_length_bytes], .big) != v.classed.len or v.classed.at != v.data.at + string_length_bytes or isText(ctx.bytes(v.classed))) {
            ctx.fail(.variant, @intCast(i), "classed bytes that are not a string's after its length word, or are text", .{});
        } else ctx.count(@backingInt(VariantString.classed), 1);
    }
}

const IconValue = enum(u64) { framed, classed };

fn iconValueName(v: u64) []const u8 {
    return @tagName(@as(IconValue, @fromBackingInt(v)));
}

const icon_tag = "NI_IconEditor";

fn iconEditsFramed(ctx: *Ctx) void {
    const stores = ctx.rows(.tag_store);
    const entries = ctx.rows(.tag_entry);
    const variants = ctx.rows(.variant);
    for (variants, 0..) |v, i| {
        if (v.edits_count > 1) ctx.fail(.variant, @intCast(i), "{d} icon edits", .{v.edits_count});
        if (v.edits_count != 0 and v.classed.len != 0) ctx.fail(.variant, @intCast(i), "an icon edit and classed bytes", .{});
    }
    var framed: u64 = 0;
    for (stores) |s| {
        if (s.form != c.LW_TAGS_VI) continue;
        for (entries[s.entries_first..][0..s.entries_count], s.entries_first..) |e, i| {
            const icon = std.mem.eql(u8, ctx.bytes(e.name), icon_tag);
            if (e.variant_count == 0) {
                if (icon) ctx.fail(.tag_entry, @intCast(i), "an icon editor value that is not a variant", .{});
                continue;
            }
            const v = variants[e.variant_first];
            if (!icon) {
                if (v.edits_count != 0) ctx.fail(.tag_entry, @intCast(i), "an icon edit under another tag", .{});
                continue;
            }
            if (v.edits_count == 1) {
                framed += 1;
                ctx.count(@backingInt(IconValue.framed), 1);
            } else if (v.classed.len != 0) {
                ctx.count(@backingInt(IconValue.classed), 1);
            } else ctx.fail(.tag_entry, @intCast(i), "an icon editor value neither framed nor classed", .{});
        }
    }
    if (framed != ctx.rows(.icon_edit).len) ctx.fail(.icon_edit, law.none, "{d} rows for {d} framed values", .{ ctx.rows(.icon_edit).len, framed });
}

const bits_per_byte = 8;

fn iconLayerForms(ctx: *Ctx) void {
    for (ctx.rows(.icon_layer), 0..) |l, i| {
        ctx.count(l.form, 1);
        if (l.form == c.LW_ICON_PICTURE_OTHER) continue;
        const rows_in: i64 = @as(i64, l.bottom) - l.top;
        const columns: i64 = @as(i64, l.right) - l.left;
        if (rows_in < 0 or columns < 0 or @as(i64, l.pixels.len) * bits_per_byte < rows_in * columns * l.depth)
            ctx.fail(.icon_layer, @intCast(i), "{d} pixel bytes for {d} by {d} at depth {d}", .{ l.pixels.len, rows_in, columns, l.depth });
        if (l.form == c.LW_ICON_PICTURE_PIXMAP and l.mask.len != 0) ctx.fail(.icon_layer, @intCast(i), "a mask without opcode 0x28", .{});
    }
}

fn iconEditLayerCounts(ctx: *Ctx) void {
    for (ctx.rows(.icon_edit)) |e| ctx.count(e.layers_count, 1);
}

fn variantTypeCounts(ctx: *Ctx) void {
    const pools = ctx.rows(.type_pool);
    for (ctx.rows(.variant), 0..) |v, i| {
        if (v.pool_count != 1) {
            ctx.fail(.variant, @intCast(i), "{d} pools", .{v.pool_count});
            continue;
        }
        const p = pools[v.pool_first];
        if (p.grammar != c.LW_GRAMMAR_VARIANT or p.top_count > 1) ctx.fail(.variant, @intCast(i), "grammar {d}, {d} top-level types", .{ p.grammar, p.top_count });
        ctx.count(p.types_count, 1);
    }
}

fn variantAttributeCounts(ctx: *Ctx) void {
    const variants = ctx.rows(.variant);
    for (variants, 0..) |v, i| {
        for (variants[v.attributes_first..][0..v.attributes_count]) |a| {
            if (a.attributes_count != 0) ctx.fail(.variant, @intCast(i), "an attribute with {d} attributes", .{a.attributes_count});
        }
        ctx.count(v.attributes_count, 1);
    }
}

const tag_str = law.fourcc("STR ");

fn strSectionsFramed(ctx: *Ctx) void {
    for (ctx.rows(.section)) |s| {
        if (s.tag == tag_str) ctx.count(s.body_table, 1);
    }
}

fn strPascalStrings(ctx: *Ctx) void {
    const blocks = ctx.rows(.text_block);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_str or s.body_table != law.Table.text_block.id()) continue;
        if (blocks[s.body].form != c.LW_TEXT_PASCAL) ctx.fail(.section, @intCast(i), "text block of form {d}", .{blocks[s.body].form});
        ctx.count(@as(u32, @bitCast(s.id)), 1);
    }
}

const arch_i386 = law.fourcc("i386");
const call_kind = 2;
const call_opcode = 0xe8;

fn codeForms(ctx: *Ctx) void {
    for (ctx.rows(.code)) |k| ctx.count(k.form, 1);
}

fn codeImageWords(ctx: *Ctx) void {
    for (ctx.rows(.code)) |k| {
        if (k.form == c.LW_CODE_IMAGE) ctx.count(k.unknown16, 1);
    }
}

const arch_m386 = law.fourcc("m386");
const narrow_width = 4;
const wide_width = 8;
const entry_len = 8;
const half = 2;
const list_close = 1;
const page_bytes = 0x10000;

fn addressWidth(architecture: u32) usize {
    return if (architecture == arch_i386 or architecture == arch_m386) narrow_width else wide_width;
}

fn le(bytes: []const u8) u64 {
    var v: u64 = 0;
    for (bytes, 0..) |b, i| v |= @as(u64, b) << @intCast(8 * i);
    return v;
}

fn codeListEntries(ctx: *Ctx, k: law.rows.Code, i: usize, start: u32) void {
    const entries = ctx.bytes(k.entries);
    var at: usize = 0;
    while (at + entry_len <= entries.len) : (at += entry_len) {
        const offset: u32 = @intCast(le(entries[at..][0..word]));
        const last = at + entry_len == entries.len;
        if (last != (offset == list_close)) {
            ctx.fail(.code, @intCast(i), "entry {d} has offset word {d}", .{ at / entry_len, offset });
        } else if (!last and (offset < start or offset + word > k.table_at)) {
            ctx.fail(.code, @intCast(i), "entry {d} at {d} outside the region from {d} to {d}", .{ at / entry_len, offset, start, k.table_at });
        }
    }
}

fn codeListPages(ctx: *Ctx, k: law.rows.Code, i: usize, start: u32, region: []const u8) void {
    const pages = ctx.bytes(k.pages);
    const width = addressWidth(k.architecture);
    const n: usize = @intCast(le(pages[0..half]));
    var at: usize = half;
    for (0..n) |page| {
        const count: usize = @intCast(le(pages[at..][0..half]));
        at += half;
        for (0..count) |_| {
            const place = page * page_bytes + @as(usize, @intCast(le(pages[at..][0..half])));
            at += half;
            if (place < start or place + width > k.table_at) {
                ctx.fail(.code, @intCast(i), "page place {d} outside the region from {d} to {d}", .{ place, start, k.table_at });
                continue;
            }
            const value = le(region[place - start ..][0..width]);
            if (value < start or value >= k.table_at) ctx.fail(.code, @intCast(i), "address {d} at {d} outside the region from {d} to {d}", .{ value, place, start, k.table_at });
        }
    }
}

fn codeListsFramed(ctx: *Ctx) void {
    const all = ctx.rows(.code_region);
    for (ctx.rows(.code), 0..) |k, i| {
        if (k.form != c.LW_CODE_LISTS) continue;
        const region = all[k.regions_first];
        if (k.unknown0 < region.offset or k.unknown0 >= k.table_at) ctx.fail(.code, @intCast(i), "unknown0 {d} outside the region from {d} to {d}", .{ k.unknown0, region.offset, k.table_at });
        codeListEntries(ctx, k, i, region.offset);
        codeListPages(ctx, k, i, region.offset, ctx.bytes(region.bytes));
    }
}

fn codeListHeads(ctx: *Ctx) void {
    for (ctx.rows(.code)) |k| {
        if (k.form == c.LW_CODE_LISTS) ctx.count(k.unknown12, 1);
    }
}

fn codeListClosings(ctx: *Ctx) void {
    for (ctx.rows(.code)) |k| {
        if (k.form != c.LW_CODE_LISTS) continue;
        const entries = ctx.bytes(k.entries);
        ctx.count(le(entries[entries.len - word ..]), 1);
    }
}

fn codeListTrailers(ctx: *Ctx) void {
    for (ctx.rows(.code)) |k| {
        if (k.form == c.LW_CODE_LISTS) ctx.count(@as(u64, k.trailer_fill) * 2 + k.counted, 1);
    }
}

fn fixupsInRegions(ctx: *Ctx, regions: []const law.rows.CodeRegion, first: u32, count: u32, bound: ?u32) void {
    const fixups = ctx.rows(.code_fixup);
    for (first..first + count) |j| {
        const f = fixups[j];
        if (f.region >= regions.len) {
            ctx.fail(.code_fixup, @intCast(j), "region {d} of {d}", .{ f.region, regions.len });
        } else if (f.offset >= regions[f.region].bytes.len) {
            ctx.fail(.code_fixup, @intCast(j), "offset {d} past a region of {d} bytes", .{ f.offset, regions[f.region].bytes.len });
        }
        if (bound) |b| {
            if (f.addend > b) ctx.fail(.code_fixup, @intCast(j), "addend {d} past a bound of {d} bytes", .{ f.addend, b });
        }
    }
}

fn codeFixupsInTheirRegion(ctx: *Ctx) void {
    const all = ctx.rows(.code_region);
    for (ctx.rows(.code)) |k| {
        if (k.form != c.LW_CODE_REGIONS) continue;
        const regions = all[k.regions_first..][0..k.regions_count];
        for (regions) |x| fixupsInRegions(ctx, regions, x.fixups_first, x.fixups_count, @intCast(x.bytes.len));
    }
}

fn codeRegionsFramed(ctx: *Ctx) void {
    const all = ctx.rows(.code_region);
    const imports = ctx.rows(.code_import);
    const texts = ctx.rows(.text);
    for (ctx.rows(.code), 0..) |k, i| {
        if (k.form != c.LW_CODE_REGIONS) continue;
        const regions = all[k.regions_first..][0..k.regions_count];
        if (k.unknown0 < regions[0].offset or k.unknown0 >= k.table_at) ctx.fail(.code, @intCast(i), "unknown0 {d} outside the regions from {d} to {d}", .{ k.unknown0, regions[0].offset, k.table_at });
        for (imports[k.imports_first..][0..k.imports_count]) |x| fixupsInRegions(ctx, regions, x.fixups_first, x.fixups_count, null);
        for (regions) |x| fixupsInRegions(ctx, regions, x.fixups_first, x.fixups_count, k.table_at - x.offset);
        for (k.texts_first..k.texts_first + k.texts_count) |j| {
            for (ctx.bytes(texts[j].text)) |ch| {
                if (ch < first_printable or ch >= delete) {
                    ctx.fail(.text, @intCast(j), "byte {d}", .{ch});
                    break;
                }
            }
        }
    }
}

fn callsFollowOpcode(ctx: *Ctx, regions: []const law.rows.CodeRegion, first: u32, count: u32) void {
    for (ctx.rows(.code_fixup)[first..][0..count], first..) |f, j| {
        if (f.kind != call_kind or f.region >= regions.len) continue;
        const bytes = ctx.bytes(regions[f.region].bytes);
        if (f.offset == 0 or f.offset > bytes.len or bytes[f.offset - 1] != call_opcode) ctx.fail(.code_fixup, @intCast(j), "kind {d} at offset {d} not after byte 0xe8", .{ f.kind, f.offset });
    }
}

fn codeCallFixups(ctx: *Ctx) void {
    const all = ctx.rows(.code_region);
    const imports = ctx.rows(.code_import);
    for (ctx.rows(.code)) |k| {
        if (k.form != c.LW_CODE_REGIONS or k.architecture != arch_i386) continue;
        const regions = all[k.regions_first..][0..k.regions_count];
        for (imports[k.imports_first..][0..k.imports_count]) |x| callsFollowOpcode(ctx, regions, x.fixups_first, x.fixups_count);
        for (regions) |x| callsFollowOpcode(ctx, regions, x.fixups_first, x.fixups_count);
    }
}

fn codeFixupKinds(ctx: *Ctx) void {
    for (ctx.rows(.code_fixup)) |f| ctx.count(f.kind, 1);
}

const tag_hbuf = law.fourcc("HBUF");
const tag_fpts = law.fourcc("FPTS");

fn hbufTexts(ctx: *Ctx) void {
    const blocks = ctx.rows(.text_block);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_hbuf) continue;
        if (s.body_table != law.Table.text_block.id() or blocks[s.body].form != c.LW_TEXT_COUNTED_LIST) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
        } else if (blocks[s.body].rest.len != 0) {
            ctx.fail(.text_block, s.body, "{d} bytes after the texts", .{blocks[s.body].rest.len});
        }
    }
}

fn fptsTagStores(ctx: *Ctx) void {
    const stores = ctx.rows(.tag_store);
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.tag != tag_fpts) continue;
        if (s.body_table != law.Table.tag_store.id() or stores[s.body].form != c.LW_TAGS_DIAGRAM) {
            ctx.fail(.section, @intCast(i), "held in table {d}", .{s.body_table});
        } else if (stores[s.body].rest.len != 0) {
            ctx.fail(.tag_store, s.body, "{d} bytes after the tags", .{stores[s.body].rest.len});
        }
    }
}

fn opaqueByTag(ctx: *Ctx) void {
    _ = ctx.rows(.tag);
    for (ctx.rows(.section)) |s| {
        if (s.body_table == law.Table.@"opaque".id()) ctx.count(s.tag, 1);
    }
}

pub const laws = [_]law.Law{
    .{ .name = "save_stage_named", .statement = "the version of every save record has a named release stage", .needs = &.{.save_record}, .check = saveStageNamed },
    .{ .name = "version_stages", .statement = "the number of version records of each stage byte equals the pinned table", .needs = &.{.version}, .check = versionStages, .key = .hex, .pins = &.{
        .{ .key = "0x20", .count = 22 },
        .{ .key = "0x21", .count = 9 },
        .{ .key = "0x23", .count = 3 },
        .{ .key = "0x60", .count = 6 },
        .{ .key = "0x80", .count = 31941 },
        .{ .key = "0x82", .count = 48 },
    } },
    .{ .name = "libn_clean", .statement = "no library name in a LIBN section holds a control character", .needs = &.{ .section, .text_block, .text }, .check = libnClean },
    .{ .name = "vins_directory", .statement = "the first VINS section lists, in order, the names of the LVIN files the others hold", .needs = &.{ .section, .text_block, .text }, .check = vinsDirectory },
    .{ .name = "link_lists_walked", .statement = "every link list is walked to its end", .needs = &.{.link_list}, .check = linkListsWalked },
    .{ .name = "link_kinds_catalogued", .statement = "every link kind that occurs is catalogued; the uncatalogued kinds equal the pinned table", .needs = &.{ .link, .link_kind }, .check = linkKindsCatalogued, .key = .fourcc, .pins = &.{} },
    .{ .name = "bfal_records_framed", .statement = "every BFAL section is a count and that many records of two words and a byte, to its end, and the first word of each record is no less than the one before", .needs = &.{ .section, .number_block, .number_record }, .check = bfalRecordsFramed },
    .{ .name = "hbuf_texts", .statement = "every HBUF section is a list of texts, each a u32 length and the text, to its end", .needs = &.{ .section, .text_block }, .check = hbufTexts },
    .{ .name = "fpts_tag_stores", .statement = "every FPTS section is a diagram tag store, an oid and a tag count per object and their tags, read to its end", .needs = &.{ .section, .tag_store }, .check = fptsTagStores },
    .{ .name = "code_forms", .statement = "the number of code sections of each form equals the pinned table", .needs = &.{.code}, .check = codeForms, .key = .enumeration, .key_enum = "lw_code_form", .pins = &.{ .{ .key = "code_image", .count = 1 }, .{ .key = "code_regions", .count = 9781 }, .{ .key = "code_lists", .count = 559 } } },
    .{ .name = "code_image_words", .statement = "the number of code sections left in the image form, by the word at offset 16, equals the pinned table", .needs = &.{.code}, .check = codeImageWords, .key = .hex, .pins = &.{.{ .key = "0x0", .count = 1 }} },
    .{ .name = "code_regions_framed", .statement = "in every code section of the regions form, the word at offset 0 lies in the regions, every fixup lies in the region it names, every fixup listed after a region's offset has an addend that, added to that offset, does not pass the fixup table, and every trailer text is printable ASCII", .needs = &.{ .code, .code_region, .code_import, .code_fixup, .text }, .check = codeRegionsFramed },
    .{ .name = "code_fixups_in_their_region", .statement = "every fixup listed after a region's offset has an addend no more than that region's length", .needs = &.{ .code, .code_region, .code_fixup }, .check = codeFixupsInTheirRegion, .expect = .{ .documents = 1, .violations = 1, .reason = "one mx64 section of 78188602_kYili.png lists after a region of 1024 bytes a fixup whose addend, 1030, reaches 6 bytes into the next region" } },
    .{ .name = "code_call_fixups", .statement = "in every i386 code section of the regions form, every fixup of kind 2 follows a byte 0xE8", .needs = &.{ .code, .code_region, .code_import, .code_fixup }, .check = codeCallFixups },
    .{ .name = "code_fixup_kinds", .statement = "the number of code fixups of each kind equals the pinned table", .needs = &.{.code_fixup}, .check = codeFixupKinds, .key = .hex, .pins = &.{ .{ .key = "0x1", .count = 250004 }, .{ .key = "0x2", .count = 278866 }, .{ .key = "0x101", .count = 1485 }, .{ .key = "0x108", .count = 1190 }, .{ .key = "0x10a", .count = 1190 }, .{ .key = "0x10c", .count = 1190 }, .{ .key = "0x10d", .count = 1190 } } },
    .{ .name = "code_lists_framed", .statement = "in every code section of the lists form, the word at offset 0 lies in the region; every entry but the last has an offset word that, with the word after it, lies in the region, and the last has offset word 1; and every page offset is the place in the region of an address word whose value lies in the region", .needs = &.{ .code, .code_region }, .check = codeListsFramed },
    .{ .name = "code_list_heads", .statement = "the number of code sections of the lists form, by the word at offset 12, equals the pinned table", .needs = &.{.code}, .check = codeListHeads, .key = .hex, .pins = &.{ .{ .key = "0x0", .count = 133 }, .{ .key = "0x3", .count = 82 }, .{ .key = "0x103", .count = 344 } } },
    .{ .name = "code_list_closings", .statement = "the number of code sections of the lists form, by the word after the offset word 1 that closes the entries, equals the pinned table", .needs = &.{.code}, .check = codeListClosings, .key = .hex, .pins = &.{ .{ .key = "0x20000", .count = 2 }, .{ .key = "0x20007", .count = 427 }, .{ .key = "0xffffffff", .count = 130 } } },
    .{ .name = "code_list_trailers", .statement = "the number of code sections of the lists form, by trailer_fill times two plus counted, equals the pinned table", .needs = &.{.code}, .check = codeListTrailers, .key = .hex, .pins = &.{ .{ .key = "0x10", .count = 242 }, .{ .key = "0x11", .count = 289 }, .{ .key = "0x21", .count = 3 }, .{ .key = "0x30", .count = 25 } } },
    .{ .name = "gcdi_scopes_nest", .statement = "every GCDI section is a count and that many records, each a lead byte of 1, 2 or 3 and, unless the lead is 3, a word, to its end; the records led by 2 and 3 nest as opening and closing brackets", .needs = &.{ .section, .number_block, .number_record }, .check = gcdiScopesNest },
    .{ .name = "first_digests_of_nothing", .statement = "the number of digest sections and save records of each tag whose first digest is the MD5 digest of no bytes equals the pinned table", .needs = &.{ .section, .digest, .save_record }, .check = firstDigestsOfNothing, .key = .fourcc, .pins = &.{
        .{ .key = "BDPW", .count = 9200 },
        .{ .key = "LVSR", .count = 10146 },
    } },
    .{ .name = "print_words", .statement = "the values of the words of the print record whose roles are not known, by field, equal the pinned table", .needs = &.{.print}, .check = printWords, .key = .field, .pins = &.{
        .{ .key = "unknown108=0x0", .count = 4121 },
        .{ .key = "unknown108=0x100", .count = 1 },
        .{ .key = "unknown12=0x0", .count = 4094 },
        .{ .key = "unknown12=0x1", .count = 1 },
        .{ .key = "unknown12=0x1000000", .count = 2 },
        .{ .key = "unknown12=0x2", .count = 15 },
        .{ .key = "unknown12=0x4", .count = 7 },
        .{ .key = "unknown12=0x6", .count = 3 },
        .{ .key = "unknown36=0x0", .count = 1 },
        .{ .key = "unknown36=0x2000", .count = 1 },
        .{ .key = "unknown36=0x8000000", .count = 1 },
        .{ .key = "unknown36=0x8004e00", .count = 2190 },
        .{ .key = "unknown36=0x9004e00", .count = 558 },
        .{ .key = "unknown36=0x90c4e00", .count = 10 },
        .{ .key = "unknown36=0xb044e00", .count = 1 },
        .{ .key = "unknown36=0xc60d6e00", .count = 3 },
        .{ .key = "unknown36=0xcf096e00", .count = 96 },
        .{ .key = "unknown36=0xcf0d2000", .count = 364 },
        .{ .key = "unknown36=0xcf0d6e00", .count = 728 },
        .{ .key = "unknown36=0xcf0dee00", .count = 169 },
        .{ .key = "unknown40=0x10", .count = 1 },
        .{ .key = "unknown40=0x2", .count = 4121 },
        .{ .key = "unknown44=0x0", .count = 4115 },
        .{ .key = "unknown44=0x1", .count = 7 },
        .{ .key = "unknown4=0x1", .count = 4048 },
        .{ .key = "unknown4=0x1000000", .count = 74 },
        .{ .key = "unknown76=0x0", .count = 4102 },
        .{ .key = "unknown76=0x40000000", .count = 18 },
        .{ .key = "unknown76=0x4800", .count = 1 },
        .{ .key = "unknown76=0xebebebeb", .count = 1 },
        .{ .key = "unknown80=0x0", .count = 4102 },
        .{ .key = "unknown80=0x3f800000", .count = 18 },
        .{ .key = "unknown80=0xda020000", .count = 1 },
        .{ .key = "unknown80=0xebebebeb", .count = 1 },
        .{ .key = "unknown84=0x0", .count = 4102 },
        .{ .key = "unknown84=0x1002802", .count = 1 },
        .{ .key = "unknown84=0x3f800000", .count = 18 },
        .{ .key = "unknown84=0xebebebeb", .count = 1 },
        .{ .key = "unknown88=0x0", .count = 4102 },
        .{ .key = "unknown88=0x3f800000", .count = 18 },
        .{ .key = "unknown88=0x64000000", .count = 1 },
        .{ .key = "unknown88=0xebebebeb", .count = 1 },
        .{ .key = "unknown8=0x0", .count = 4094 },
        .{ .key = "unknown8=0x1", .count = 26 },
        .{ .key = "unknown8=0x1000000", .count = 2 },
    } },
    .{ .name = "history_words", .statement = "the values of the words of the history record whose roles are not known, by field, equal the pinned table", .needs = &.{.history}, .check = historyWords, .key = .field, .pins = &.{
        .{ .key = "unknown16=0x0", .count = 9920 },
        .{ .key = "unknown16=0x3", .count = 12 },
        .{ .key = "unknown16=0x4", .count = 212 },
        .{ .key = "unknown16=0x5", .count = 3 },
        .{ .key = "unknown36=0x0", .count = 9920 },
        .{ .key = "unknown36=0x2", .count = 3 },
        .{ .key = "unknown36=0x4", .count = 8 },
        .{ .key = "unknown36=0x5", .count = 82 },
        .{ .key = "unknown36=0x6", .count = 132 },
        .{ .key = "unknown36=0x7", .count = 1 },
        .{ .key = "unknown36=0xe", .count = 1 },
    } },
    .{ .name = "save_record_words", .statement = "the word at offset 44 of every save record repeats the word at offset 40; the values of those at 40 and 48, by field, equal the pinned table", .needs = &.{.save_record}, .check = saveRecordWords, .key = .field, .pins = &.{
        .{ .key = "unknown40=0x0", .count = 10098 },
        .{ .key = "unknown40=0x41475046", .count = 4 },
        .{ .key = "unknown40=0x424f5942", .count = 34 },
        .{ .key = "unknown40=0x54434950", .count = 3 },
        .{ .key = "unknown40=0x54505341", .count = 2 },
        .{ .key = "unknown40=0x78514144", .count = 6 },
        .{ .key = "unknown48=0x0", .count = 10100 },
        .{ .key = "unknown48=0x1", .count = 2 },
        .{ .key = "unknown48=0x11008000", .count = 2 },
        .{ .key = "unknown48=0x1250c001", .count = 2 },
        .{ .key = "unknown48=0x140c000", .count = 1 },
        .{ .key = "unknown48=0x1881c008", .count = 1 },
        .{ .key = "unknown48=0x1931c000", .count = 1 },
        .{ .key = "unknown48=0x1950c126", .count = 1 },
        .{ .key = "unknown48=0x2", .count = 3 },
        .{ .key = "unknown48=0xf6181", .count = 34 },
    } },
    .{ .name = "metafile_bitmaps_framed", .statement = "every metafile record of type 76 or 81 is read as its fixed words, its bitmap info and its bits, with nothing left, and every bitmap info begins with the little-endian word 40; such records, by type, number as the pinned table", .needs = &.{.metafile_record}, .check = metafileBitmapsFramed, .pins = &.{ .{ .key = "76", .count = 18 }, .{ .key = "81", .count = 5 } } },
    .{ .name = "metafile_comments_framed", .statement = "every metafile record of type 70 is read as seven words, a Windows metafile and fewer than four zero bytes, and every such metafile begins with the little-endian u16 values 1 and 9 and ends with the bytes 03 00 00 00 00 00; such records number as the pinned table", .needs = &.{.metafile_record}, .check = metafileCommentsFramed, .pins = &.{.{ .key = "70", .count = 5 }} },
    .{ .name = "metafile_records_in_words", .statement = "every metafile record of type 9, 10, 11, 17 to 20, 24, 25, 37, 38, 48, 49, 14 or 75 is read as little-endian words with nothing left: two for types 9 to 11, five for 38, one for the others of fixed size; for 49 a handle, a word of the version 0x300 in its low half and an entry count in its high half, then that many entries; for 14 an entry count, the offset 16, that many entries and the record's size, the count that of its metafile's header; for 75 a region size, a mode and a region of that size, empty or a 32-byte header and that many 16-byte rectangles as the header counts; such records, by type, number as the pinned table", .needs = &.{ .metafile, .metafile_record, .word }, .check = metafileRecordsInWords, .pins = &.{
        .{ .key = "9", .count = 10 },
        .{ .key = "10", .count = 5 },
        .{ .key = "11", .count = 5 },
        .{ .key = "14", .count = 11 },
        .{ .key = "17", .count = 5 },
        .{ .key = "18", .count = 6 },
        .{ .key = "19", .count = 6 },
        .{ .key = "20", .count = 6 },
        .{ .key = "24", .count = 12 },
        .{ .key = "25", .count = 12 },
        .{ .key = "37", .count = 52 },
        .{ .key = "38", .count = 6 },
        .{ .key = "48", .count = 11 },
        .{ .key = "49", .count = 6 },
        .{ .key = "75", .count = 41 },
    } },
    .{ .name = "text_record_words", .statement = "the values of the words at offsets 0, 44 and 52 to 68 of the text records, by field, equal the pinned table", .needs = &.{.text_record}, .check = textRecordWords, .key = .field, .pins = &.{ .{ .key = "unknown0=0x0", .count = 3831 }, .{ .key = "unknown0=0x200", .count = 916 }, .{ .key = "unknown0=0x400", .count = 248 }, .{ .key = "unknown0=0x600", .count = 756 }, .{ .key = "unknown0=0x8000", .count = 175 }, .{ .key = "unknown0=0x8200", .count = 139 }, .{ .key = "unknown0=0x8400", .count = 28 }, .{ .key = "unknown0=0x8600", .count = 244 }, .{ .key = "unknown0=0x20000", .count = 1 }, .{ .key = "unknown44=0x0", .count = 5844 }, .{ .key = "unknown44=0x1", .count = 179 }, .{ .key = "unknown44=0x2", .count = 205 }, .{ .key = "unknown44=0x3", .count = 18 }, .{ .key = "unknown44=0x4", .count = 6 }, .{ .key = "unknown44=0x5", .count = 24 }, .{ .key = "unknown44=0x6", .count = 11 }, .{ .key = "unknown44=0x7", .count = 8 }, .{ .key = "unknown44=0x8", .count = 23 }, .{ .key = "unknown44=0x9", .count = 4 }, .{ .key = "unknown44=0xa", .count = 2 }, .{ .key = "unknown44=0xb", .count = 4 }, .{ .key = "unknown44=0xc", .count = 1 }, .{ .key = "unknown44=0xd", .count = 3 }, .{ .key = "unknown44=0xf", .count = 1 }, .{ .key = "unknown44=0x13", .count = 1 }, .{ .key = "unknown44=0x17", .count = 1 }, .{ .key = "unknown44=0x1e", .count = 1 }, .{ .key = "unknown44=0x40", .count = 2 }, .{ .key = "unknown52=0x0", .count = 6338 }, .{ .key = "unknown56=0x0", .count = 6338 }, .{ .key = "unknown60=0x0", .count = 6338 }, .{ .key = "unknown64=0x0", .count = 5821 }, .{ .key = "unknown64=0x1", .count = 272 }, .{ .key = "unknown64=0x2", .count = 201 }, .{ .key = "unknown64=0x3", .count = 27 }, .{ .key = "unknown64=0x7", .count = 13 }, .{ .key = "unknown64=0x8", .count = 4 }, .{ .key = "unknown68=0x0", .count = 6128 }, .{ .key = "unknown68=0x5eff12", .count = 1 }, .{ .key = "unknown68=0xff0000", .count = 14 }, .{ .key = "unknown68=0x1000006", .count = 3 }, .{ .key = "unknown68=0x100000c", .count = 192 } } },
    .{ .name = "save_record_tails", .statement = "the number of save records of each tail form equals the pinned table", .needs = &.{.save_record}, .check = saveRecordTails, .key = .enumeration, .key_enum = "lw_save_tail", .pins = &.{ .{ .key = "save_tail_none", .count = 1 }, .{ .key = "save_tail_words", .count = 130 }, .{ .key = "save_tail_guid", .count = 1052 }, .{ .key = "save_tail_guid_byte", .count = 60 }, .{ .key = "save_tail_guid_words", .count = 318 }, .{ .key = "save_tail_digest", .count = 8586 } } },
    .{ .name = "save_record_guids", .statement = "the 16 bytes at offsets 52, 80 and 120 of the save records, each a version-4 GUID in Microsoft's byte order or in the big-endian order, 16 zero bytes, or other, number as the pinned table", .needs = &.{.save_record}, .check = saveRecordGuids, .key = .named, .key_name = guidKindName, .pins = &.{ .{ .key = "zero", .count = 553 }, .{ .key = "little_endian_version_4", .count = 29534 }, .{ .key = "big_endian_version_4", .count = 212 }, .{ .key = "other", .count = 11 } } },
    .{ .name = "save_record_digests", .statement = "the 16 bytes at offset 144 of the save records, the MD5 digest of no bytes, 16 zero bytes or other, number as the pinned table", .needs = &.{.save_record}, .check = saveRecordDigests, .key = .named, .key_name = digestKindName, .pins = &.{ .{ .key = "of_nothing", .count = 7408 }, .{ .key = "zero", .count = 416 }, .{ .key = "other", .count = 762 } } },
    .{ .name = "save_record_tail_words", .statement = "the values of the words of the save record's tail, by field, with 0 for a word its tail form leaves out, equal the pinned table", .needs = &.{.save_record}, .check = saveRecordTailWords, .key = .field, .pins = &.{ .{ .key = "unknown112=0x0", .count = 4580 }, .{ .key = "unknown112=0x1000", .count = 5385 }, .{ .key = "unknown112=0x4000", .count = 182 }, .{ .key = "unknown116=0x0", .count = 10121 }, .{ .key = "unknown116=0x1", .count = 9 }, .{ .key = "unknown116=0x2", .count = 3 }, .{ .key = "unknown116=0x4", .count = 3 }, .{ .key = "unknown116=0xffffffe3", .count = 2 }, .{ .key = "unknown116=0xfffffffd", .count = 1 }, .{ .key = "unknown116=0xfffffffe", .count = 1 }, .{ .key = "unknown116=0xffffffff", .count = 7 }, .{ .key = "unknown136=0x0", .count = 2153 }, .{ .key = "unknown136=0x1", .count = 56 }, .{ .key = "unknown136=0x1000000", .count = 6948 }, .{ .key = "unknown136=0x2000000", .count = 990 }, .{ .key = "unknown140=0x0", .count = 1634 }, .{ .key = "unknown140=0xfcfcfcfc", .count = 1 }, .{ .key = "unknown140=0xffffffff", .count = 8512 } } },
    .{ .name = "image_lengths_follow", .statement = "in every image but the header form, the word at offset 12 is the number of bytes of the body after offset 16 and the word at offset 18 the number after offset 22", .needs = &.{ .image, .coverage }, .check = imageLengthsFollow },
    .{ .name = "image_words", .statement = "the values of the half-words and words of the image head whose roles are not known, by field, equal the pinned table", .needs = &.{.image}, .check = imageWords, .key = .field, .pins = &.{
        .{ .key = "unknown16=0x1d", .count = 18980 },
        .{ .key = "unknown16=0x28", .count = 23 },
        .{ .key = "unknown40=0xffffff", .count = 19003 },
        .{ .key = "unknown44=0x0", .count = 18593 },
        .{ .key = "unknown44=0xff", .count = 410 },
        .{ .key = "unknown46=0x0", .count = 18999 },
        .{ .key = "unknown46=0x8000", .count = 4 },
    } },
    .{ .name = "small_sections_hold", .statement = "every HLPX and HLPU section is one little-endian word 1 and every PALM one such word 0, every GCPR section 13 zero bytes, every FLAG section one byte, 0 or 2, and every HLPW section a counted text and zero fill; the sections of each of those tags equal the pinned table", .needs = &.{ .section, .number_block, .text_block, .word }, .check = smallSections, .key = .fourcc, .pins = &.{
        .{ .key = "FLAG", .count = 46 },
        .{ .key = "GCPR", .count = 4971 },
        .{ .key = "HLPU", .count = 100 },
        .{ .key = "HLPW", .count = 98 },
        .{ .key = "HLPX", .count = 159 },
        .{ .key = "PALM", .count = 54 },
    } },
    .{ .name = "link_words_by_slot", .statement = "the number parts of each link slot read as big-endian words, half-words and bytes, by slot, equal the pinned table", .needs = &.{.link_part}, .check = linkWordsBySlot, .key = .enumeration, .key_enum = "lw_link_slot", .pins = &.{
        .{ .key = "path_empty_tail", .count = 34239 },
        .{ .key = "basic_tail", .count = 107371 },
        .{ .key = "vi_reference", .count = 208194 },
        .{ .key = "typed_tail", .count = 76329 },
        .{ .key = "fixed_skip", .count = 2236 },
        .{ .key = "api_cache_head", .count = 38644 },
        .{ .key = "api_cache", .count = 75069 },
        .{ .key = "file_tail", .count = 57 },
    } },
    .{ .name = "link_guids", .statement = "every guid part of a link is 36 characters, lowercase hexadecimal digits in groups of 8, 4, 4, 4 and 12 joined by hyphens; the guid parts equal the pinned count", .needs = &.{.link_part}, .check = linkGuids, .key = .enumeration, .key_enum = "lw_link_slot", .pins = &.{
        .{ .key = "guid", .count = 4962 },
    } },
    .{ .name = "lpth_paths", .statement = "every LPTH section is a count and that many PTH0 paths, to its end; the paths of each path type equal the pinned table", .needs = &.{ .section, .text_block, .word }, .check = lpthPaths, .pins = &.{
        .{ .key = "0", .count = 9 },
        .{ .key = "1", .count = 87 },
    } },
    .{ .name = "path_sections", .statement = "every PATH section is one PTH0 path, read to its end; the paths of each path type equal the pinned table", .needs = &.{ .section, .text_block }, .check = pathSections, .pins = &.{
        .{ .key = "0", .count = 3 },
        .{ .key = "1", .count = 14 },
    } },
    .{ .name = "rtmp_paths", .statement = "every RTMP section is one PTH0 path, read to its end, whose last component ends in .rtm; the paths of each path type equal the pinned table", .needs = &.{ .section, .text_block, .text }, .check = rtmpPaths, .pins = &.{
        .{ .key = "1", .count = 3 },
    } },
    .{ .name = "string_list_sections", .statement = "every STR# section is a u16 count and that many Pascal strings, to its end; its texts, empty (0) and not (1), equal the pinned table", .needs = &.{ .section, .text_block, .text }, .check = stringListSections, .pins = &.{
        .{ .key = "0", .count = 355 },
        .{ .key = "1", .count = 27 },
    } },
    .{ .name = "fprt_rectangles", .statement = "every FPRT section is six big-endian u16 values, the second 0 and the last four a rectangle, top, left, bottom and right as signed values, with top <= bottom and left <= right; the sections by their first value equal the pinned table", .needs = &.{ .section, .number_block, .word }, .check = fprtRectangles, .key = .hex, .pins = &.{
        .{ .key = "0x800", .count = 19 },
    } },
    .{ .name = "gtmi_pairs", .statement = "every GTMI section is big-endian u32 values to its end: a count and that many pairs, the first value of each pair greater than that of the pair before; the sections by their count equal the pinned table", .needs = &.{ .section, .number_block, .word }, .check = gtmiPairs, .pins = &.{
        .{ .key = "1", .count = 38 },
        .{ .key = "2", .count = 6 },
        .{ .key = "3", .count = 1 },
        .{ .key = "5", .count = 1 },
        .{ .key = "9", .count = 1 },
        .{ .key = "13", .count = 1 },
    } },
    .{ .name = "hbin_entries", .statement = "every HBIN section is big-endian u32 values to its end: 1, a count and that many entries of five values, in a document that also holds an HBUF section; the sections by their count equal the pinned table", .needs = &.{ .section, .number_block, .word }, .check = hbinEntries, .pins = &.{
        .{ .key = "1", .count = 13 },
        .{ .key = "2", .count = 4 },
        .{ .key = "41", .count = 1 },
        .{ .key = "42", .count = 1 },
        .{ .key = "44", .count = 1 },
        .{ .key = "50", .count = 2 },
    } },
    .{ .name = "vims_pairs", .statement = "every VIMS section is big-endian u16 values to its end: 0xffff, 0, a count and that many pairs, exactly one value of each pair 0xffff; the sections by their count equal the pinned table", .needs = &.{ .section, .number_block, .word }, .check = vimsPairs, .pins = &.{
        .{ .key = "0", .count = 9 },
        .{ .key = "1", .count = 17 },
        .{ .key = "2", .count = 9 },
        .{ .key = "3", .count = 6 },
        .{ .key = "4", .count = 1 },
    } },
    .{ .name = "directory_members", .statement = "every ADir section is a directory of version 2 whose words at offsets 0, 12 and 16 are zero, with one entry per UCRF section of its document; each entry names a UCRF section by its id and by its name, its words at offsets 16 and 20 are zero and the stage byte of its version is 0x80; where that section holds a file, the entry's kind is the file's kind and the major byte of its version that of the file's; the entries by kind equal the pinned table", .needs = &.{ .section, .directory, .directory_entry }, .check = directoryMembers, .key = .fourcc, .pins = &.{
        .{ .key = "CLIB", .count = 2 },
        .{ .key = "LIBR", .count = 19 },
        .{ .key = "LVCC", .count = 64 },
        .{ .key = "LVIN", .count = 304 },
        .{ .key = "LVXC", .count = 14 },
    } },
    .{ .name = "picts_framed", .statement = "every PICT section is a picture of version 2 with nothing after OpEndPic and every padding byte of its opcodes zero; every CompressedQuickTime opcode is read as an uncompressed image of its own section, followed by one zero byte when its pixel bytes are odd in number and by nothing otherwise; such images, by depth, number as the pinned table", .needs = &.{ .section, .pict, .pict_opcode }, .reads = &.{.quicktime_image}, .check = pictsFramed, .pins = &.{} },
    .{ .name = "tag_values_framed", .statement = "every value of a VI tag store is one flattened variant or none; the values that are none, by the store's framing, equal the pinned table", .needs = &.{ .tag_store, .tag_entry }, .check = tagValuesFramed, .key = .enumeration, .key_enum = "lw_tag_value_framing", .pins = &.{
        .{ .key = "tag_value_self_length", .count = 2 },
    } },
    .{ .name = "variant_versions", .statement = "the number of flattened variants whose version word has the major version of the file's save record, and of those whose has another, equals the pinned table", .needs = &.{ .variant, .save_record }, .check = variantVersions, .key = .named, .key_name = variantVersionName, .pins = &.{
        .{ .key = "saving_major", .count = 23440 },
    } },
    .{ .name = "icon_edits_framed", .statement = "every value of the tag NI_IconEditor in a VI tag store is a flattened variant whose string bytes are either framed into one icon edit or classed; no other value and no attribute has an icon edit, and a variant with one has no classed bytes; the values of each kind equal the pinned table", .needs = &.{ .tag_store, .tag_entry, .variant, .icon_edit }, .check = iconEditsFramed, .key = .named, .key_name = iconValueName, .pins = &.{ .{ .key = "classed", .count = 145 }, .{ .key = "framed", .count = 4540 } } },
    .{ .name = "icon_layer_forms", .statement = "the layers of icon edits whose picture takes each form equal the pinned table; a picture read as one drawing instruction holds at least (bottom - top) * (right - left) * depth / 8 bytes of pixels, and has a mask only for opcode 0x28", .needs = &.{.icon_layer}, .check = iconLayerForms, .key = .enumeration, .key_enum = "lw_icon_picture_form", .pins = &.{ .{ .key = "icon_picture_masked", .count = 11687 }, .{ .key = "icon_picture_pixmap", .count = 868 }, .{ .key = "icon_picture_other", .count = 90 } } },
    .{ .name = "icon_edit_layer_counts", .statement = "the icon edits of each layer count equal the pinned table", .needs = &.{.icon_edit}, .check = iconEditLayerCounts, .pins = &.{
        .{ .key = "0", .count = 19 },
        .{ .key = "1", .count = 449 },
        .{ .key = "2", .count = 1872 },
        .{ .key = "3", .count = 1069 },
        .{ .key = "4", .count = 680 },
        .{ .key = "5", .count = 297 },
        .{ .key = "6", .count = 91 },
        .{ .key = "7", .count = 36 },
        .{ .key = "8", .count = 15 },
        .{ .key = "9", .count = 2 },
        .{ .key = "10", .count = 6 },
        .{ .key = "11", .count = 4 },
    } },
    .{ .name = "variant_strings_classed", .statement = "the value of a flattened variant is classed exactly when its top-level type is a string, code 0x30, holding a byte below 0x20 but tab, line feed and carriage return; then data holds the string's length word alone and the classed bytes follow it, or an icon edit frames them; the string variants of each kind equal the pinned table", .needs = &.{ .variant, .type_pool, .type, .word }, .check = variantStringsClassed, .key = .named, .key_name = variantStringName, .pins = &.{ .{ .key = "classed", .count = 4258 }, .{ .key = "text", .count = 4818 }, .{ .key = "framed", .count = 4540 } } },
    .{ .name = "variant_type_counts", .statement = "every flattened variant owns one type pool, of grammar LW_GRAMMAR_VARIANT, whose top-level list holds at most one type; the variants of each type count equal the pinned table", .needs = &.{ .variant, .type_pool }, .check = variantTypeCounts, .pins = &.{
        .{ .key = "1", .count = 21927 },
        .{ .key = "2", .count = 1510 },
        .{ .key = "8", .count = 2 },
        .{ .key = "9", .count = 1 },
    } },
    .{ .name = "variant_attribute_counts", .statement = "no attribute of a flattened variant has attributes; the variants of each attribute count equal the pinned table", .needs = &.{.variant}, .check = variantAttributeCounts, .pins = &.{
        .{ .key = "0", .count = 22981 },
        .{ .key = "1", .count = 201 },
        .{ .key = "2", .count = 112 },
        .{ .key = "3", .count = 116 },
        .{ .key = "4", .count = 27 },
        .{ .key = "11", .count = 3 },
    } },
    .{ .name = "str_sections_framed", .statement = "the STR sections held by each table equal the pinned table: a flattened variant, a text block, or opaque", .needs = &.{.section}, .check = strSectionsFramed, .key = .table, .pins = &.{
        .{ .key = "opaque", .count = 25 },
        .{ .key = "text_block", .count = 54 },
        .{ .key = "variant", .count = 459 },
    } },
    .{ .name = "str_pascal_strings", .statement = "every STR section held as a text block is one Pascal string filling the section; those of each section id equal the pinned table", .needs = &.{ .section, .text_block }, .check = strPascalStrings, .pins = &.{
        .{ .key = "1", .count = 27 },
        .{ .key = "2", .count = 27 },
    } },
    .{ .name = "opaque_by_tag", .statement = "the number of sections of each tag left opaque equals the pinned table", .needs = &.{ .section, .tag }, .check = opaqueByTag, .key = .fourcc, .pins = &.{
        .{ .key = "BDHP", .count = 1 },
        .{ .key = "CPTM", .count = 1 },
        .{ .key = "DFDS", .count = 1 },
        .{ .key = "DSTM", .count = 1 },
        .{ .key = "FPHP", .count = 1 },
        .{ .key = "LIbd", .count = 1 },
        .{ .key = "LIds", .count = 1 },
        .{ .key = "LIvi", .count = 1 },
        .{ .key = "LST#", .count = 1 },
        .{ .key = "OMId", .count = 6 },
        .{ .key = "PLM2", .count = 114 },
        .{ .key = "RSID", .count = 1 },
        .{ .key = "STR ", .count = 25 },
        .{ .key = "UCRF", .count = 35 },
        .{ .key = "VIMV", .count = 9 },
    } },
};
