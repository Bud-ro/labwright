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

fn emitted(ctx: *Ctx, doc: *const law.Doc, form: law.lw.EmitForm) ?[]u8 {
    return doc.emit(ctx.worker.gpa, form) catch |e| switch (e) {
        error.OutOfMemory => law.oom(),
        error.TooLarge, error.Damaged => {
            ctx.fail(.file, 0, "the document does not emit {t}", .{form});
            return null;
        },
    };
}

fn reparses(ctx: *Ctx, form: law.lw.EmitForm) void {
    const gpa = ctx.worker.gpa;
    const image = emitted(ctx, ctx.doc.?, .inflated) orelse return;
    defer gpa.free(image);
    const written = emitted(ctx, ctx.doc.?, form) orelse return;
    defer gpa.free(written);
    const again = law.lw.parse(written) catch |e| return ctx.fail(.file, 0, "its {t} emission does not parse: {t}", .{ form, e });
    defer again.release();
    const back = emitted(ctx, again, .inflated) orelse return;
    defer gpa.free(back);
    if (!std.mem.eql(u8, image, back)) ctx.fail(.file, 0, "its {t} emission, parsed, emits {d} inflated bytes differing from its own {d} at {d}", .{ form, back.len, image.len, std.mem.indexOfDiff(u8, image, back).? });
}

fn inflatedEmitReparses(ctx: *Ctx) void {
    reparses(ctx, .inflated);
}

fn storedEmitReparses(ctx: *Ctx) void {
    reparses(ctx, .stored);
}

const Fidelity = enum { held, compressed };

fn holdsCompressed(doc: *const law.Doc, depth: u32) bool {
    for (law.rowsUntracked(doc, .section), 0..) |s, i| {
        if (s.compressed.set) return true;
        if (s.body_table != .file or depth >= max_depth) continue;
        const inner = law.open(doc, .of(i)) orelse continue;
        defer inner.release();
        if (holdsCompressed(inner, depth + 1)) return true;
    }
    return false;
}

const max_depth = 8;
const png_length_back = 8;

fn inflatedEmitIsInput(ctx: *Ctx) void {
    const input = ctx.input orelse return;
    const doc = ctx.doc.?;
    if (holdsCompressed(doc, 0)) return ctx.count(Fidelity.compressed, 1);
    ctx.count(Fidelity.held, 1);
    const file = ctx.rows(.file)[0];
    const image = switch (file.wrapper) {
        .none => input,
        .png => input[file.image_at..][0..std.mem.readInt(u32, input[file.image_at - png_length_back ..][0..4], .big)],
    };
    const out = emitted(ctx, doc, .inflated) orelse return;
    defer ctx.worker.gpa.free(out);
    if (!std.mem.eql(u8, image, out)) ctx.fail(.file, 0, "the inflated emission of {d} bytes differs from the image of {d} bytes at {d}", .{ out.len, image.len, std.mem.indexOfDiff(u8, image, out).? });
}

fn filesOpen(ctx: *Ctx) void {
    for (ctx.rows(.section), 0..) |s, i| {
        if (s.body_table != .file) continue;
        const inner = law.open(ctx.doc.?, .of(i)) orelse {
            ctx.fail(.section, i, "holds a file that does not open", .{});
            continue;
        };
        inner.release();
    }
}

const Place = struct { at: u64 = 0, end: u64 = 0, fields_end: u64 = 0 };

fn extentsNest(ctx: *Ctx) void {
    const doc = ctx.doc.?;
    const gpa = ctx.worker.gpa;
    const image = emitted(ctx, doc, .inflated) orelse return;
    defer gpa.free(image);
    var places: [law.Table.count][]Place = @splat(&.{});
    defer for (places) |p| gpa.free(p);
    var open: std.ArrayList(u64) = .empty;
    defer open.deinit(gpa);
    const extents = ctx.rows(.extent);
    for (extents, 0..) |e, i| {
        const info = law.lw.describe(e.table);
        const end = @as(u64, e.at) + e.len;
        const row = law.num(e.row);
        if (info.layer != .stored) return ctx.fail(.extent, i, "places a row of {t}, which is not stored", .{e.table});
        const p = &places[e.table.id()];
        if (p.len == 0) p.* = gpa.alloc(Place, (doc.rowBytes(e.table) catch law.oom()).len / info.row_size) catch law.oom();
        if (end > image.len or row >= p.len) return ctx.fail(.extent, i, "{t} row {d} at {d}+{d}, past its {d} rows or the {d} bytes of the image", .{ e.table, row, e.at, e.len, p.len, image.len });
        const place = &p.*[row];
        if (e.field_index.value()) |field| {
            const outside = if (e.table == .section) e.at < place.end else e.at < place.at or end > place.end;
            if (field >= info.field_count or outside or e.at < place.fields_end or e.len == 0)
                ctx.fail(.extent, i, "field {d} of {t} row {d} at {d}+{d}, outside its row at {d}+{d} or before the end {d} of the field before it", .{ field, e.table, row, e.at, e.len, place.at, place.end - place.at, place.fields_end });
            place.fields_end = end;
            continue;
        }
        if (i > 0 and (extents[i - 1].at > e.at or (extents[i - 1].at == e.at and extents[i - 1].len < e.len))) ctx.fail(.extent, i, "at {d}+{d} after {d}+{d}", .{ e.at, e.len, extents[i - 1].at, extents[i - 1].len });
        while (open.items.len > 0) {
            const top = open.items[open.items.len - 1];
            if (top > e.at or (top == e.at and e.len == 0)) break;
            _ = open.pop();
        }
        if (open.items.len > 0 and end > open.items[open.items.len - 1]) ctx.fail(.extent, i, "at {d}+{d} overlaps the range ending at {d} without nesting in it", .{ e.at, e.len, open.items[open.items.len - 1] });
        open.append(gpa, end) catch law.oom();
        place.* = .{ .at = e.at, .end = end, .fields_end = e.at };
    }
}

fn cataloged(tag: u32) law.Table {
    const row = law.lw.catalogFind(.tag, .{ .tag = @fromBackingInt(tag) });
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
    .{ .name = "inflated_emit_reparses", .statement = "the inflated emission of a document, parsed, emits the same inflated bytes", .needs = &.{.file}, .check = inflatedEmitReparses },
    .{ .name = "stored_emit_reparses", .statement = "the stored emission of a document, parsed, emits the inflated bytes the document emits", .needs = &.{.file}, .check = storedEmitReparses },
    .{ .name = "inflated_emit_is_input", .statement = "the inflated emission of a document lw_parse gave from a file that holds no compressed section, at any depth, is the RSRC image of the file, byte for byte; the files held and those skipped for a compressed section equal the pinned table", .needs = &.{.file}, .reads = &.{.section}, .check = inflatedEmitIsInput, .key = .enumeration, .key_enum = law.namer(Fidelity), .pins = &.{
        .{ .key = "held", .count = 37 },
        .{ .key = "compressed", .count = 9214 },
    } },
    .{ .name = "files_open", .statement = "every section that holds a file opens as a document", .needs = &.{.section}, .check = filesOpen },
    .{ .name = "extents_nest", .statement = "the extents lie in the inflated emission and place stored rows that exist; the extents of rows ascend by start, the longer first at one start, and each lies inside every earlier one it overlaps; a field's extent is not empty, follows the field before it of its row, and lies inside its row's extent, or for a section after it", .needs = &.{ .extent, .file }, .reads_layer = .stored, .check = extentsNest },
};
