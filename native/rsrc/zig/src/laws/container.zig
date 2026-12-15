const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;

const tag_bdhb = law.tag("BDHb");
const tag_fphb = law.tag("FPHb");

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

fn spanField(type_: law.lw.FieldType) bool {
    return type_ == .span or type_ == .text or type_ == .undecoded or type_ == .classed;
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
        if (info.layer != .stored) continue;
        const n = (doc.rowBytes(law.Table.of(@intCast(t)).?) catch law.oom()).len / info.row_size;
        placed[t] = std.DynamicBitSetUnmanaged.initEmpty(gpa, n) catch law.oom();
    }
    const pool = doc.pool();
    for (ctx.rows(.extent), 0..) |e, i| {
        const info = law.lw.describe(e.table);
        if (e.field_index == .none) {
            if (law.num(e.row) < placed[e.table.id()].bit_length) placed[e.table.id()].set(law.num(e.row));
            continue;
        }
        if (info.placed_fields == 0) ctx.fail(.extent, i, "places field {d} of {s}, whose fields are not placed", .{ e.field_index, std.mem.span(info.table) });
        const f = info.fields[law.num(e.field_index)];
        if (!spanField(f.type)) continue;
        const raw = doc.rowBytes(e.table) catch law.oom();
        const span = std.mem.bytesToValue(law.lw.BytesSpan, raw[@as(usize, law.num(e.row)) * info.row_size + f.offset ..][0..@sizeOf(law.lw.BytesSpan)]);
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
        if (e.table != .record or e.field_index != .none) continue;
        const r = records[law.num(e.row)];
        if (r.shape != .number or r.extent == 0 or r.flags.one) continue;
        if (r.extent > e.len or @as(u64, e.at) + e.len > image.len) {
            ctx.fail(.extent, i, "record {d} of {d} value bytes in {d}", .{ e.row, r.extent, e.len });
            continue;
        }
        var v: u32 = 0;
        for (image[e.at + e.len - r.extent ..][0..r.extent]) |b| v = v << 8 | b;
        if (v != r.value) ctx.fail(.record, e.row, "value {d}, while its row's last {d} bytes read {d}", .{ r.value, r.extent, v });
    }
}

fn holdersPlacedFirst(ctx: *Ctx) void {
    const extents = ctx.rows(.extent);
    var first: usize = 0;
    for (extents, 0..) |e, i| {
        if (e.field_index != .none) continue;
        const f = extents[first];
        if (f.at != e.at or f.len != e.len or f.field_index != .none) first = i;
        for (extents[first..i], first..) |x, k| {
            if (x.field_index == .none and law.holds[e.table.id()][x.table.id()]) ctx.fail(.extent, i, "a row of {s} after a row of {s}, which it holds, at extent {d}", .{ @tagName(e.table), @tagName(x.table), k });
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
        if (image.len != x.inflated_len) ctx.fail(.coverage, i, "{d} bytes, its file emits {d}", .{ x.inflated_len, image.len });
    }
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
        if (e.table != .section or e.field_index != .none) continue;
        const s = sections[law.num(e.row)];
        const cov = ctx.rows(.coverage)[law.num(e.row)];
        const body = image[e.at + 4 ..][0 .. e.len - 4];
        if (cov.stored_at < 4 or @as(u64, cov.stored_at) + cov.stored_len > input.len or std.mem.readInt(u32, input[cov.stored_at - 4 ..][0..4], .big) != cov.stored_len) {
            ctx.fail(.coverage, e.row, "stored at {d}+{d}, which the input does not frame", .{ cov.stored_at, cov.stored_len });
            continue;
        }
        const stored = input[cov.stored_at..][0..cov.stored_len];
        const same = if (s.compressed.set) blk: {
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

fn cataloged(tag: u32) law.Table {
    const row = law.lw.catalogFind(.tag, .{ .tag = @fromBackingInt(tag) }) catch law.oom();
    return if (row) |r| r.body_table else .@"opaque";
}

fn sectionsAsCataloged(ctx: *Ctx) void {
    for (ctx.rows(.section)) |s| {
        if (s.body_table != .@"opaque" and s.body_table != cataloged(law.num(s.tag))) ctx.count(s.tag, 1);
    }
}

fn opaqueFaultsPromised(ctx: *Ctx) void {
    const faults = ctx.rows(.fault);
    const opaques = ctx.rows(.@"opaque");
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.body_table != .@"opaque") continue;
        const faulted = for (faults) |f| {
            if (f.section.is(i) and f.reason != .older_form_not_derived) break true;
        } else false;
        const read = switch (cataloged(law.num(s.tag))) {
            .@"opaque", .file => false,
            else => true,
        };
        const refused = std.mem.startsWith(u8, ctx.bytes(opaques[law.num(s.body)].bytes), "RSRC\r\n");
        if (faulted != (read or refused)) ctx.fail(.section, i, "an opaque section of {s} with{s} a fault", .{ &law.fourccText(s.tag), if (faulted) "" else "out" });
    }
}

pub const laws = [_]law.Law{
    .{ .name = "extents_place_rows", .statement = "every stored row has an extent; a field extent names a table whose fields are placed, and one of a field of bytes holds exactly those bytes of the inflated emission", .needs = &.{ .extent, .file }, .reads_layer = .stored, .check = extentsPlaceRows },
    .{ .name = "holders_placed_first", .statement = "of the row extents of one range, none comes after one of a table whose rows it holds through a rows field, at any remove", .needs = &.{.extent}, .check = holdersPlacedFirst },
    .{ .name = "coverage_of_files_emitted", .statement = "the bytes of the coverage of a section that holds a file are the length of that file's inflated emission", .needs = &.{ .coverage, .section }, .check = coverageOfFilesEmitted },
    .{ .name = "number_values_end_their_rows", .statement = "the value of a number record holding bytes is the last `extent` bytes of its row's extent, big-endian", .needs = &.{ .extent, .record }, .check = numberValuesEndTheirRows },
    .{ .name = "section_ids_ascend", .statement = "the sections of one tag are listed with their ids ascending", .needs = &.{.section}, .check = sectionIdsAscend },
    .{ .name = "heap_sections_are_heaps", .statement = "every BDHb and FPHb section is read as a heap", .needs = &.{.section}, .check = heapSectionsAreHeaps },
    .{ .name = "stored_bytes_reproduce", .statement = "for every section of a document lw_parse gave, the input bytes at its stored_at, after a length word that says stored_len, are its body, or, compressed, its inflated length and a zlib stream of it, or, holding a file, that file", .needs = &.{ .section, .coverage, .extent }, .check = storedBytesReproduce },
    .{ .name = "sections_as_cataloged", .statement = "a section is held in the table its tag's row of LW_T_TAG names, or as opaque; the sections of each tag held otherwise equal the pinned table", .needs = &.{.section}, .reads = &.{.tag}, .check = sectionsAsCataloged, .key = .fourcc, .pins = &.{
        .{ .key = "STR ", .count = 54 },
        .{ .key = "VINS", .count = 340 },
    } },
    .{ .name = "opaque_faults_promised", .statement = "an opaque section has a fault exactly when its tag has a reading (its row of LW_T_TAG names a table other than LW_T_OPAQUE and LW_T_FILE) or its body is an RSRC image the library refused", .needs = &.{ .section, .fault, .@"opaque" }, .check = opaqueFaultsPromised },
};
