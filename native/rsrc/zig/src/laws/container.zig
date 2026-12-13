const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const c = law.c;

const tag_bdhb = law.fourcc("BDHb");
const tag_fphb = law.fourcc("FPHb");

fn parseStatuses(ctx: *Ctx, status: law.Status) void {
    ctx.count(@as(u32, @bitCast(@backingInt(status))), 1);
}

fn sectionsByTag(ctx: *Ctx) void {
    for (ctx.rows(.section)) |s| ctx.count(s.tag, 1);
}

fn compressedByTag(ctx: *Ctx) void {
    for (ctx.rows(.section)) |s| {
        if (s.compressed != 0) ctx.count(s.tag, 1);
    }
}

fn deviationsByRule(ctx: *Ctx) void {
    for (ctx.rows(.deviation)) |d| ctx.count(d.rule, 1);
}

fn sectionIdsAscend(ctx: *Ctx) void {
    const s = ctx.rows(.section);
    for (1..s.len) |i| {
        if (s[i].tag == s[i - 1].tag and s[i].id <= s[i - 1].id) ctx.fail(.section, i, "id {d} follows id {d}", .{ s[i].id, s[i - 1].id });
    }
}

fn heapSectionsAreHeaps(ctx: *Ctx) void {
    for (ctx.rows(.section), 0..) |s, i| {
        if ((s.tag == tag_bdhb or s.tag == tag_fphb) and s.body_table != .heap) ctx.fail(.section, i, "a heap section held in table {t}", .{s.body_table});
    }
}

fn spanField(type_: u8) bool {
    return type_ == c.LW_SPAN or type_ == c.LW_TEXT or type_ == c.LW_UNDECODED or type_ == c.LW_CLASSED;
}

fn extentsPlaceRows(ctx: *Ctx) void {
    const doc = ctx.doc.?;
    const gpa = ctx.worker.gpa;
    const image = doc.emit(gpa, .inflated) catch |e| switch (e) {
        error.OutOfMemory => law.oom(),
        error.TooLarge, error.Damaged => return ctx.fail(.file, 0, "the document does not emit", .{}),
    };
    defer gpa.free(image);
    var placed: [law.Table.count]std.DynamicBitSetUnmanaged = @splat(.{});
    defer for (&placed) |*p| p.deinit(gpa);
    for (0..law.Table.count) |t| {
        const info = law.rows.lw_describe(@intCast(t)) orelse continue;
        if (info.layer != c.LW_STORED) continue;
        const n = (doc.rowBytes(law.Table.of(@intCast(t)).?) catch law.oom()).len / info.row_size;
        placed[t] = std.DynamicBitSetUnmanaged.initEmpty(gpa, n) catch law.oom();
    }
    const pool = doc.pool();
    for (ctx.rows(.extent), 0..) |e, i| {
        const info = law.lw.describe(e.table);
        if (e.field == law.lw.no_field) {
            if (e.row < placed[e.table.id()].bit_length) placed[e.table.id()].set(e.row);
            continue;
        }
        if (info.placed_fields == 0) ctx.fail(.extent, i, "places field {d} of {s}, whose fields are not placed", .{ e.field, std.mem.span(info.table) });
        const f = info.fields[e.field];
        if (!spanField(f.type)) continue;
        const raw = doc.rowBytes(e.table) catch law.oom();
        const span = std.mem.bytesToValue(law.lw.BytesSpan, raw[@as(usize, e.row) * info.row_size + f.offset ..][0..@sizeOf(law.lw.BytesSpan)]);
        if (span.len != e.len or @as(u64, e.at) + e.len > image.len or !std.mem.eql(u8, pool[span.at..][0..span.len], image[e.at..][0..e.len]))
            ctx.fail(.extent, i, "{s}.{s} of row {d} is placed at {d}+{d}, which is not its {d} bytes", .{ std.mem.span(info.table), std.mem.span(f.name), e.row, e.at, e.len, span.len });
    }
    for (placed, 0..) |p, t| {
        if (p.bit_length != 0 and p.count() != p.bit_length) ctx.fail(.extent, law.none, "{d} rows of {s} are placed nowhere", .{ p.bit_length - p.count(), std.mem.span(law.rows.lw_describe(@intCast(t)).?.table) });
    }
}

fn numberValuesEndTheirRows(ctx: *Ctx) void {
    const doc = ctx.doc.?;
    const gpa = ctx.worker.gpa;
    const image = doc.emit(gpa, .inflated) catch |e| switch (e) {
        error.OutOfMemory => law.oom(),
        error.TooLarge, error.Damaged => return ctx.fail(.file, 0, "the document does not emit", .{}),
    };
    defer gpa.free(image);
    const records = ctx.rows(.record);
    for (ctx.rows(.extent), 0..) |e, i| {
        if (e.table != .record or e.field != law.lw.no_field) continue;
        const r = records[e.row];
        if (r.shape != .number or r.extent == 0 or r.form.flag_set) continue;
        if (r.extent > e.len or @as(u64, e.at) + e.len > image.len) {
            ctx.fail(.extent, i, "record {d} of {d} value bytes in {d}", .{ e.row, r.extent, e.len });
            continue;
        }
        var v: u32 = 0;
        for (image[e.at + e.len - r.extent ..][0..r.extent]) |b| v = v << 8 | b;
        if (v != r.value) ctx.fail(.record, e.row, "value {d}, while its row's last {d} bytes read {d}", .{ r.value, r.extent, v });
        ctx.count(1, 1);
    }
}

fn holdersPlacedFirst(ctx: *Ctx) void {
    const extents = ctx.rows(.extent);
    var first: usize = 0;
    for (extents, 0..) |e, i| {
        if (e.field != law.lw.no_field) continue;
        const f = extents[first];
        if (f.at != e.at or f.len != e.len or f.field != law.lw.no_field) first = i;
        for (extents[first..i], first..) |x, k| {
            if (x.field == law.lw.no_field and law.holds[e.table.id()][x.table.id()]) ctx.fail(.extent, i, "a row of {s} after a row of {s}, which it holds, at extent {d}", .{ @tagName(e.table), @tagName(x.table), k });
        }
    }
}

fn coverageOfFilesEmitted(ctx: *Ctx) void {
    const sections = ctx.rows(.section);
    for (ctx.rows(.coverage), 0..) |x, i| {
        const s = x.section.get(sections) orelse continue;
        if (s.body_table != .file) continue;
        const inner = law.open(ctx.doc.?, x.section) orelse continue;
        defer inner.release();
        const image = inner.emit(ctx.worker.gpa, .inflated) catch |e| switch (e) {
            error.OutOfMemory => law.oom(),
            error.TooLarge, error.Damaged => continue,
        };
        defer ctx.worker.gpa.free(image);
        if (image.len != x.bytes) ctx.fail(.coverage, i, "{d} bytes, its file emits {d}", .{ x.bytes, image.len });
    }
}

fn faultsByReason(ctx: *Ctx) void {
    for (ctx.rows(.fault)) |f| ctx.count(f.reason, 1);
}

fn storedBytesReproduce(ctx: *Ctx) void {
    const input = ctx.input orelse return;
    const doc = ctx.doc.?;
    const gpa = ctx.worker.gpa;
    const image = doc.emit(gpa, .inflated) catch law.oom();
    defer gpa.free(image);
    const sections = ctx.rows(.section);
    var inflater: law.internal.envelope.Inflater = .{};
    defer inflater.deinit();
    for (ctx.rows(.extent)) |e| {
        if (e.table != .section or e.field != law.lw.no_field) continue;
        const s = sections[e.row];
        const cov = ctx.rows(.coverage)[e.row];
        const body = image[e.at + 4 ..][0 .. e.len - 4];
        if (cov.stored_at < 4 or @as(u64, cov.stored_at) + cov.stored_len > input.len or std.mem.readInt(u32, input[cov.stored_at - 4 ..][0..4], .big) != cov.stored_len) {
            ctx.fail(.coverage, e.row, "stored at {d}+{d}, which the input does not frame", .{ cov.stored_at, cov.stored_len });
            continue;
        }
        const stored = input[cov.stored_at..][0..cov.stored_len];
        const same = if (s.compressed != 0) blk: {
            if (stored.len < 4 or std.mem.readInt(u32, stored[0..4], .big) != body.len) break :blk false;
            const out = gpa.alloc(u8, body.len) catch law.oom();
            defer gpa.free(out);
            break :blk (inflater.inflate(stored, out) catch law.oom()) and std.mem.eql(u8, out, body);
        } else if (s.body_table == .file) blk: {
            const inner = law.lw.parse(stored) catch break :blk false;
            defer inner.release();
            const again = inner.emit(gpa, .inflated) catch law.oom();
            defer gpa.free(again);
            break :blk std.mem.eql(u8, again, body);
        } else std.mem.eql(u8, stored, body);
        if (!same) ctx.fail(.coverage, e.row, "the stored bytes at {d}+{d} do not give the body", .{ cov.stored_at, cov.stored_len });
    }
}

fn catalogued(tag: u32) law.Table {
    const row = law.lw.catalogueFind(.tag, .{ .tag = tag }) catch law.oom();
    return if (row) |r| r.body_table else .@"opaque";
}

fn sectionsAsCatalogued(ctx: *Ctx) void {
    for (ctx.rows(.section)) |s| {
        if (s.body_table != .@"opaque" and s.body_table != catalogued(s.tag)) ctx.count(s.tag, 1);
    }
}

fn opaqueFaultsPromised(ctx: *Ctx) void {
    const faults = ctx.rows(.fault);
    const opaques = ctx.rows(.@"opaque");
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.body_table != .@"opaque") continue;
        const faulted = for (faults) |f| {
            if (f.section.is(i)) break true;
        } else false;
        const read = switch (catalogued(s.tag)) {
            .@"opaque", .file => false,
            else => true,
        };
        const refused = std.mem.startsWith(u8, ctx.bytes(opaques[s.body].bytes), "RSRC\r\n");
        if (faulted != (read or refused)) ctx.fail(.section, i, "an opaque section of {s} with{s} a fault", .{ &law.fourccText(s.tag), if (faulted) "" else "out" });
    }
}

pub const laws = [_]law.Law{
    .{ .name = "parse_statuses", .statement = "how many files lw_parse accepts and refuses, by status, equals the pinned table", .needs = &.{.file}, .on_file = parseStatuses, .key = .enumeration, .key_enum = "lw_status", .pins = &.{
        .{ .key = "ok", .count = 9251 },
        .{ .key = "not_rsrc", .count = 2201 },
        .{ .key = "no_file_inside", .count = 358 },
    } },
    .{ .name = "sections_by_tag", .statement = "the number of sections of each tag equals the pinned table", .needs = &.{.section}, .check = sectionsByTag, .key = .fourcc, .pins = &.{
        .{ .key = "ADir", .count = 34 },
        .{ .key = "BDEx", .count = 6606 },
        .{ .key = "BDHP", .count = 1 },
        .{ .key = "BDHb", .count = 10067 },
        .{ .key = "BDHc", .count = 79 },
        .{ .key = "BDPW", .count = 9211 },
        .{ .key = "BDSE", .count = 10146 },
        .{ .key = "BDTS", .count = 34 },
        .{ .key = "BFAL", .count = 3223 },
        .{ .key = "BKMK", .count = 954 },
        .{ .key = "BNID", .count = 3047 },
        .{ .key = "CCSG", .count = 139 },
        .{ .key = "CCST", .count = 4836 },
        .{ .key = "CNST", .count = 1274 },
        .{ .key = "CONP", .count = 10514 },
        .{ .key = "COUT", .count = 21 },
        .{ .key = "CPC2", .count = 10064 },
        .{ .key = "CPD2", .count = 66 },
        .{ .key = "CPMp", .count = 4571 },
        .{ .key = "CPSP", .count = 66 },
        .{ .key = "CPST", .count = 220 },
        .{ .key = "CPTM", .count = 1 },
        .{ .key = "DFDS", .count = 5531 },
        .{ .key = "DLDR", .count = 4571 },
        .{ .key = "DLLP", .count = 1 },
        .{ .key = "DSIM", .count = 19003 },
        .{ .key = "DSTM", .count = 1 },
        .{ .key = "DTHP", .count = 10147 },
        .{ .key = "FLAG", .count = 46 },
        .{ .key = "FPEx", .count = 6606 },
        .{ .key = "FPHP", .count = 1 },
        .{ .key = "FPHb", .count = 10067 },
        .{ .key = "FPHc", .count = 79 },
        .{ .key = "FPRT", .count = 19 },
        .{ .key = "FPSE", .count = 10146 },
        .{ .key = "FPTD", .count = 4571 },
        .{ .key = "FPTS", .count = 34 },
        .{ .key = "FTAB", .count = 10147 },
        .{ .key = "GCDI", .count = 1511 },
        .{ .key = "GCPR", .count = 4971 },
        .{ .key = "GTMI", .count = 48 },
        .{ .key = "HBIN", .count = 22 },
        .{ .key = "HBUF", .count = 22 },
        .{ .key = "HIST", .count = 10147 },
        .{ .key = "HLPP", .count = 312 },
        .{ .key = "HLPT", .count = 439 },
        .{ .key = "HLPU", .count = 100 },
        .{ .key = "HLPW", .count = 98 },
        .{ .key = "HLPX", .count = 159 },
        .{ .key = "ICON", .count = 9908 },
        .{ .key = "IPSR", .count = 208 },
        .{ .key = "LIBN", .count = 6675 },
        .{ .key = "LIbd", .count = 10147 },
        .{ .key = "LIds", .count = 5531 },
        .{ .key = "LIfp", .count = 10147 },
        .{ .key = "LIvi", .count = 10147 },
        .{ .key = "LPIN", .count = 921 },
        .{ .key = "LPTH", .count = 46 },
        .{ .key = "LST#", .count = 1 },
        .{ .key = "LVSR", .count = 10147 },
        .{ .key = "MNGI", .count = 3561 },
        .{ .key = "MUID", .count = 10146 },
        .{ .key = "NUID", .count = 3527 },
        .{ .key = "OBSG", .count = 297 },
        .{ .key = "OMId", .count = 6 },
        .{ .key = "PALM", .count = 54 },
        .{ .key = "PATH", .count = 17 },
        .{ .key = "PICC", .count = 4951 },
        .{ .key = "PLM2", .count = 114 },
        .{ .key = "PRT ", .count = 4122 },
        .{ .key = "RSID", .count = 1 },
        .{ .key = "RTMP", .count = 3 },
        .{ .key = "RTSG", .count = 10146 },
        .{ .key = "SCSR", .count = 3667 },
        .{ .key = "STR ", .count = 538 },
        .{ .key = "STR#", .count = 71 },
        .{ .key = "STRG", .count = 3655 },
        .{ .key = "SUID", .count = 3047 },
        .{ .key = "TITL", .count = 1263 },
        .{ .key = "TM80", .count = 10818 },
        .{ .key = "TRec", .count = 6338 },
        .{ .key = "UCRF", .count = 403 },
        .{ .key = "VCTP", .count = 10083 },
        .{ .key = "VICD", .count = 10341 },
        .{ .key = "VIMS", .count = 42 },
        .{ .key = "VIMV", .count = 9 },
        .{ .key = "VINS", .count = 938 },
        .{ .key = "VITS", .count = 9240 },
        .{ .key = "VPDP", .count = 8569 },
        .{ .key = "WEMF", .count = 11 },
        .{ .key = "icl4", .count = 6026 },
        .{ .key = "icl8", .count = 10627 },
        .{ .key = "vers", .count = 32029 },
    } },
    .{ .name = "compressed_by_tag", .statement = "the number of compressed sections of each tag equals the pinned table", .needs = &.{.section}, .check = compressedByTag, .key = .fourcc, .pins = &.{
        .{ .key = "BDHb", .count = 10067 },
        .{ .key = "BDHc", .count = 79 },
        .{ .key = "DFDS", .count = 5530 },
        .{ .key = "FPHb", .count = 10067 },
        .{ .key = "FPHc", .count = 79 },
        .{ .key = "GCDI", .count = 1511 },
        .{ .key = "TM80", .count = 10511 },
        .{ .key = "VCTP", .count = 10083 },
        .{ .key = "VICD", .count = 10340 },
    } },
    .{ .name = "deviations_by_rule", .statement = "the number of deviations from each rule equals the pinned table", .needs = &.{.section}, .reads = &.{.deviation}, .check = deviationsByRule, .key = .enumeration, .key_enum = "lw_rule", .pins = &.{
        .{ .key = "rule_reserved_words", .count = 28 },
        .{ .key = "rule_descriptor_word16", .count = 1876 },
        .{ .key = "rule_type_length", .count = 38846 },
    } },
    .{ .name = "extents_place_rows", .statement = "every stored row has an extent; a field extent names a table whose fields are placed, and one of a field of bytes holds exactly those bytes of the inflated emission", .needs = &.{ .extent, .file }, .reads_layer = .stored, .check = extentsPlaceRows },
    .{ .name = "holders_placed_first", .statement = "of the row extents of one range, none comes after one of a table whose rows it holds through a rows field, at any remove", .needs = &.{.extent}, .check = holdersPlacedFirst },
    .{ .name = "coverage_of_files_emitted", .statement = "the bytes of the coverage of a section that holds a file are the length of that file's inflated emission", .needs = &.{ .coverage, .section }, .check = coverageOfFilesEmitted },
    .{ .name = "number_values_end_their_rows", .statement = "the value of a number record holding bytes is the last `extent` bytes of its row's extent, big-endian; the records so held equal the pinned count", .needs = &.{ .extent, .record }, .check = numberValuesEndTheirRows, .pins = &.{
        .{ .key = "1", .count = 24692558 },
    } },
    .{ .name = "section_ids_ascend", .statement = "the sections of one tag are listed with their ids ascending", .needs = &.{.section}, .check = sectionIdsAscend },
    .{ .name = "heap_sections_are_heaps", .statement = "every BDHb and FPHb section is read as a heap", .needs = &.{.section}, .check = heapSectionsAreHeaps },
    .{ .name = "stored_bytes_reproduce", .statement = "for every section of a document lw_parse gave, the input bytes at its stored_at, after a length word that says stored_len, are its body, or, compressed, its inflated length and a zlib stream of it, or, holding a file, that file", .needs = &.{ .section, .coverage, .extent }, .check = storedBytesReproduce },
    .{ .name = "sections_as_catalogued", .statement = "a section is held in the table its tag's row of LW_T_TAG names, or as opaque; the sections of each tag held otherwise equal the pinned table", .needs = &.{.section}, .reads = &.{.tag}, .check = sectionsAsCatalogued, .key = .fourcc, .pins = &.{
        .{ .key = "STR ", .count = 54 },
        .{ .key = "VINS", .count = 340 },
    } },
    .{ .name = "opaque_faults_promised", .statement = "an opaque section has a fault exactly when its tag has a reading (its row of LW_T_TAG names a table other than LW_T_OPAQUE and LW_T_FILE) or its body is an RSRC image the library refused", .needs = &.{ .section, .fault, .@"opaque" }, .check = opaqueFaultsPromised },
    .{ .name = "faults_by_reason", .statement = "the number of faults of each reason equals the pinned table", .needs = &.{.section}, .reads = &.{.fault}, .check = faultsByReason, .key = .enumeration, .key_enum = "lw_fault_reason", .pins = &.{
        .{ .key = "fault_link_undecoded", .count = 3 },
        .{ .key = "fault_data_space_no_context", .count = 1 },
        .{ .key = "fault_declared_undecoded", .count = 25 },
        .{ .key = "fault_c_heap_not_derived", .count = 158 },
    } },
};
