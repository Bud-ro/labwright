const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const std = @import("std");
const Ctx = law.Ctx;

const tag_bdhb = law.tag("BDHb");
const tag_fphb = law.tag("FPHb");

fn sectionIdsAscend(ctx: *Ctx) void {
    const s = ctx.rows(lw.Stored.Section);
    for (1..s.len) |i| {
        if (s[i].tag == s[i - 1].tag and s[i].id <= s[i - 1].id) ctx.fail(.section, i, "id {d} follows id {d}", .{ s[i].id, s[i - 1].id });
    }
}

fn sectionsUnique(ctx: *Ctx) void {
    const s = ctx.rows(lw.Stored.Section);
    if (s.len < 2) return;
    const keys = ctx.worker.gpa.alloc(u64, s.len) catch law.oom();
    defer ctx.worker.gpa.free(keys);
    for (keys, s) |*k, x| k.* = @as(u64, @backingInt(x.tag)) << 32 | @as(u32, @bitCast(x.id));
    std.mem.sort(u64, keys, {}, std.sort.asc(u64));
    for (1..keys.len) |i| {
        if (keys[i] == keys[i - 1]) ctx.fail(.section, lw.schema.none, "two sections share tag 0x{x:0>8} and id {d}", .{ keys[i] >> 32, @as(i32, @bitCast(@as(u32, @truncate(keys[i])))) });
    }
}

fn heapSectionsAreHeaps(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if ((s.tag == tag_bdhb or s.tag == tag_fphb) and s.body_table != .heap) ctx.fail(.section, i, "a heap section held in table {t}", .{s.body_table});
    }
}

fn spanField(type_: lw.schema.Description.Field.Type) bool {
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
    var placed: std.EnumArray(lw.Table, std.bit_set.Dynamic) = .initFill(.{});
    defer for (&placed.values) |*p| p.deinit(gpa);
    for (std.enums.values(lw.Table)) |t| {
        const info = lw.schema.describe(t);
        if (!info.stored) continue;
        placed.set(t, std.bit_set.Dynamic.initEmpty(gpa, doc.rowBytes(t).len / info.row_size) catch law.oom());
    }
    const pool = doc.pool();
    for (ctx.rows(lw.Derived.Extent), 0..) |e, i| {
        const info = lw.schema.describe(e.table);
        if (e.field_index == .none) {
            const p = placed.getPtr(e.table);
            if (law.num(e.row) < p.bit_length) p.set(law.num(e.row));
            continue;
        }
        if (!info.placed_fields) ctx.fail(.extent, i, "places field {d} of {s}, whose fields are not placed", .{ e.field_index, info.table });
        const f = info.fields[law.num(e.field_index)];
        if (!spanField(f.type)) continue;
        const raw = doc.rowBytes(e.table);
        const span = std.mem.bytesToValue(lw.Span(.bytes), raw[@as(usize, law.num(e.row)) * info.row_size + f.offset ..][0..@sizeOf(lw.Span(.bytes))]);
        if (span.len != e.len or @as(u64, e.at) + e.len > image.len or !std.mem.eql(u8, pool[span.at..][0..span.len], image[e.at..][0..e.len])) {
            ctx.fail(.extent, i, "{s}.{s} of row {d} is placed at {d}+{d}, which is not its {d} bytes", .{ info.table, f.name, e.row, e.at, e.len, span.len });
        }
    }
    for (std.enums.values(lw.Table)) |t| {
        const p = placed.get(t);
        if (p.bit_length != 0 and p.count() != p.bit_length) ctx.fail(.extent, lw.schema.none, "{d} rows of {s} are placed nowhere", .{ p.bit_length - p.count(), @tagName(t) });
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
    const records = ctx.rows(lw.Stored.Record);
    for (ctx.rows(lw.Derived.Extent), 0..) |e, i| {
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
    const extents = ctx.rows(lw.Derived.Extent);
    var first: usize = 0;
    for (extents, 0..) |e, i| {
        if (e.field_index != .none) continue;
        const f = extents[first];
        if (f.at != e.at or f.len != e.len or f.field_index != .none) first = i;
        for (extents[first..i], first..) |x, k| {
            if (x.field_index == .none and law.holds.get(e.table).contains(x.table)) ctx.fail(.extent, i, "a row of {s} after a row of {s}, which it holds, at extent {d}", .{ @tagName(e.table), @tagName(x.table), k });
        }
    }
}

fn coverageOfFilesEmitted(ctx: *Ctx) void {
    const sections = ctx.rows(lw.Stored.Section);
    for (ctx.rows(lw.Derived.Coverage), 0..) |x, i| {
        const s = x.section.get(sections) orelse continue;
        if (s.body_table != .file) continue;
        const inner = law.open(ctx.doc.?, x.section) orelse continue;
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
    const sections = ctx.rows(lw.Stored.Section);
    var inflater: internal.container.zlib.Inflater = .{};
    defer inflater.deinit();
    for (ctx.rows(lw.Derived.Extent)) |e| {
        if (e.table != .section or e.field_index != .none) continue;
        const s = sections[law.num(e.row)];
        const cov = ctx.rows(lw.Derived.Coverage)[law.num(e.row)];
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
            const inner = lw.Doc.parse(gpa, stored) catch break :blk false;
            defer inner.deinit();
            const again = inner.emit(gpa, .inflated) catch law.oom();
            defer gpa.free(again);
            break :blk std.mem.eql(u8, again, body);
        } else std.mem.eql(u8, stored, body);
        if (!same) ctx.fail(.coverage, e.row, "the stored bytes at {d}+{d} do not give the body", .{ cov.stored_at, cov.stored_len });
    }
}

fn emitted(ctx: *Ctx, doc: *lw.Doc, form: lw.Doc.EmitForm) ?[]u8 {
    return doc.emit(ctx.worker.gpa, form) catch |e| switch (e) {
        error.OutOfMemory => law.oom(),
        error.TooLarge, error.Damaged => {
            ctx.fail(.file, 0, "the document does not emit {t}", .{form});
            return null;
        },
    };
}

const parse = internal.container.parse;
const be32 = internal.section.bytes.be32;
const max_depth = 8;
const png_length_back = 8;
const Framed = struct { in: u32, in_end: u32, out: u32, out_end: u32 };

fn lessIn(_: void, a: Framed, b: Framed) bool {
    return a.in < b.in;
}

fn sameExcept(a: []const u8, b: []const u8, words: []const u32) bool {
    if (a.len != b.len) return false;
    var at: usize = 0;
    for (words) |w| {
        if (!std.mem.eql(u8, a[at..w], b[at..w])) return false;
        at = w + parse.word;
    }
    return std.mem.eql(u8, a[at..], b[at..]);
}

fn gapHolds(in: []const u8, in_end: usize, out: []const u8, out_end: usize) bool {
    const padded = in.len == parse.padLen(in_end) and std.mem.findNone(u8, in, &.{0}) == null;
    return if (padded) out.len == parse.padLen(out_end) and std.mem.findNone(u8, out, &.{0}) == null else std.mem.eql(u8, in, out);
}

fn outsideBodies(ctx: *Ctx, doc: *lw.Doc, in: []const u8, image_at: u32, out: []const u8, depth: u32) void {
    const gpa = ctx.worker.gpa;
    const sections = doc.stored.sections;
    const coverage = doc.derived.coverages;
    const f = gpa.alloc(Framed, sections.len) catch law.oom();
    defer gpa.free(f);
    for (doc.derived.extents) |e| {
        if (e.table != .section or e.field_index != .none) continue;
        const c = coverage[law.num(e.row)];
        f[law.num(e.row)] = .{ .in = c.stored_at - parse.word - image_at, .in_end = c.stored_at - image_at + c.stored_len, .out = e.at, .out_end = e.at + e.len };
    }
    for (sections, f, 0..) |s, x, i| {
        if (s.body_table != .file or s.compressed.set or depth >= max_depth) continue;
        const inner = law.open(doc, .of(i)) orelse continue;
        outsideBodies(ctx, inner, in[x.in + parse.word .. x.in_end], 0, out[x.out + parse.word .. x.out_end], depth + 1);
    }
    std.mem.sort(Framed, f, {}, lessIn);
    const in_info = be32(in, parse.header.info_offset);
    const out_info = be32(out, parse.header.info_offset);
    const first: Framed = if (f.len > 0) f[0] else .{ .in = in_info, .in_end = 0, .out = out_info, .out_end = 0 };
    if (!sameExcept(in[0..first.in], out[0..first.out], &.{ parse.header.info_offset, parse.header.data_size })) ctx.fail(.file, 0, "the bytes before the first section differ", .{});
    const data_size_held = be32(in, parse.header.data_size) == in_info - parse.data_offset;
    if (if (data_size_held) be32(out, parse.header.data_size) != out_info - parse.data_offset else be32(in, parse.header.data_size) != be32(out, parse.header.data_size)) ctx.fail(.file, 0, "the data size is not carried over", .{});
    for (f, 0..) |x, k| {
        const next: Framed = if (k + 1 < f.len) f[k + 1] else .{ .in = in_info, .in_end = 0, .out = out_info, .out_end = 0 };
        if (!gapHolds(in[x.in_end..next.in], x.in_end, out[x.out_end..next.out], x.out_end)) ctx.fail(.file, 0, "the bytes after the section at {d} differ", .{x.in});
    }
    const in_area = in[in_info..];
    const out_area = out[out_info..];
    const copy_held = std.mem.eql(u8, in_area[0..parse.header_len], in[0..parse.header_len]);
    if (!std.mem.eql(u8, out_area[0..parse.header_len], if (copy_held) out[0..parse.header_len] else in_area[0..parse.header_len])) ctx.fail(.file, 0, "the copy of the header is not carried over", .{});
    var words: std.ArrayList(u32) = .empty;
    defer words.deinit(gpa);
    const list = be32(in_area, parse.info.block_list_rel);
    for (0..be32(in_area, list) + 1) |b| {
        const entry = list + parse.word + b * parse.block_entry.size;
        const descs = list + be32(in_area, entry + parse.block_entry.desc_rel);
        for (0..be32(in_area, entry + parse.block_entry.count_minus1) + 1) |d| words.append(gpa, @intCast(descs + d * parse.descriptor.size + parse.descriptor.sec_rel)) catch law.oom();
    }
    std.mem.sort(u32, words.items, {}, std.sort.asc(u32));
    for (words.items) |*w| {
        const target = parse.data_offset + be32(in_area, w.*);
        const at = for (f) |x| {
            if (x.in == target) break x.out;
        } else std.math.maxInt(u32);
        if (at != parse.data_offset + be32(out_area, w.*)) ctx.fail(.file, 0, "a descriptor at {d} names {d}, which is not where its section is written", .{ w.*, be32(out_area, w.*) });
        w.* -= parse.header_len;
    }
    if (!sameExcept(in_area[parse.header_len..], out_area[parse.header_len..], words.items)) ctx.fail(.file, 0, "the info block differs", .{});
}

fn bytesOutsideBodiesReproduce(ctx: *Ctx) void {
    const input = ctx.input orelse return;
    const file = ctx.rows(lw.Stored.File)[0];
    const image = switch (file.wrapper) {
        .none => input,
        .png => input[file.image_at..][0..std.mem.readInt(u32, input[file.image_at - png_length_back ..][0..4], .big)],
    };
    const out = emitted(ctx, ctx.doc.?, .inflated) orelse return;
    defer ctx.worker.gpa.free(out);
    outsideBodies(ctx, ctx.doc.?, image, file.image_at, out, 0);
}

fn filesOpen(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.body_table != .file) continue;
        if (law.open(ctx.doc.?, .of(i)) == null) ctx.fail(.section, i, "holds a file that does not open", .{});
    }
}

const Place = struct { at: u64 = 0, end: u64 = 0, fields_end: u64 = 0 };

fn extentsNest(ctx: *Ctx) void {
    const doc = ctx.doc.?;
    const gpa = ctx.worker.gpa;
    const image = emitted(ctx, doc, .inflated) orelse return;
    defer gpa.free(image);
    var places: std.EnumArray(lw.Table, []Place) = .initFill(&.{});
    defer for (places.values) |p| gpa.free(p);
    var open: std.ArrayList(u64) = .empty;
    defer open.deinit(gpa);
    const extents = ctx.rows(lw.Derived.Extent);
    for (extents, 0..) |e, i| {
        const info = lw.schema.describe(e.table);
        const end = @as(u64, e.at) + e.len;
        const row = law.num(e.row);
        if (!info.stored) return ctx.fail(.extent, i, "places a row of {t}, which is not stored", .{e.table});
        const p = places.getPtr(e.table);
        if (p.len == 0) p.* = gpa.alloc(Place, doc.rowBytes(e.table).len / info.row_size) catch law.oom();
        if (end > image.len or row >= p.len) return ctx.fail(.extent, i, "{t} row {d} at {d}+{d}, past its {d} rows or the {d} bytes of the image", .{ e.table, row, e.at, e.len, p.len, image.len });
        const place = &p.*[row];
        if (e.field_index.unwrap()) |field| {
            const outside = if (e.table == .section) e.at < place.end else e.at < place.at or end > place.end;
            if (field >= info.fields.len or outside or e.at < place.fields_end or e.len == 0) {
                ctx.fail(.extent, i, "field {d} of {t} row {d} at {d}+{d}, outside its row at {d}+{d} or before the end {d} of the field before it", .{ field, e.table, row, e.at, e.len, place.at, place.end - place.at, place.fields_end });
            }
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

fn cataloged(tag: u32) lw.Table {
    for (lw.catalog.tags) |t| if (@backingInt(t.tag) == tag) return t.body_table;
    return .@"opaque";
}

fn sectionsAsCataloged(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.Section)) |s| {
        if (s.body_table != .@"opaque" and s.body_table != cataloged(law.num(s.tag))) ctx.count(s.tag, 1);
    }
}

fn opaqueFaultsPromised(ctx: *Ctx) void {
    const faults = ctx.rows(lw.Derived.Fault);
    const opaques = ctx.rows(lw.Stored.Opaque);
    for (ctx.rows(lw.Stored.Section), 0..) |s, i| {
        if (s.body_table != .@"opaque") continue;
        const faulted = for (faults) |f| {
            if (f.section.is(i) and f.reason != .older_form_not_derived) break true;
        } else false;
        const read = switch (cataloged(law.num(s.tag))) {
            .@"opaque", .file => false,
            // zlinter-disable-next-line require_exhaustive_enum_switch - every other cataloged table is read
            else => true,
        };
        const refused = std.mem.startsWith(u8, ctx.bytes(opaques[law.num(s.body)].bytes), "RSRC\r\n");
        if (faulted != (read or refused)) ctx.fail(.section, i, "an opaque section of {s} with{s} a fault", .{ &law.fourccText(s.tag), if (faulted) "" else "out" });
    }
}

pub const laws = [_]law.Spec{
    .{ .name = "extents_place_rows", .statement = "every stored row has an extent; a field extent names a table whose fields are placed, and one of a field of bytes holds exactly those bytes of the inflated emission", .needs = &.{ .extent, .file }, .reads_layer = .stored, .check = extentsPlaceRows },
    .{ .name = "holders_placed_first", .statement = "of the row extents of one range, none comes after one of a table whose rows it holds through a rows field, at any remove", .needs = &.{.extent}, .check = holdersPlacedFirst },
    .{ .name = "coverage_of_files_emitted", .statement = "the bytes of the coverage of a section that holds a file are the length of that file's inflated emission", .needs = &.{ .coverage, .section }, .check = coverageOfFilesEmitted },
    .{ .name = "number_values_end_their_rows", .statement = "the value of a number record holding bytes is the last `extent` bytes of its row's extent, big-endian", .needs = &.{ .extent, .record }, .check = numberValuesEndTheirRows },
    .{ .name = "section_ids_ascend", .statement = "the sections of one tag are listed with their ids ascending", .needs = &.{.section}, .check = sectionIdsAscend },
    .{ .name = "sections_unique", .statement = "no two sections of a document share both a tag and an id", .needs = &.{.section}, .check = sectionsUnique },
    .{ .name = "heap_sections_are_heaps", .statement = "every BDHb and FPHb section is read as a heap", .needs = &.{.section}, .check = heapSectionsAreHeaps },
    .{ .name = "stored_bytes_reproduce", .statement = "for every section of a document lw_parse or lw_parse_png gave, the input bytes at its stored_at, after a length word that says stored_len, are its body, or, compressed, its inflated length and a zlib stream of it, or, holding a file, that file", .needs = &.{ .section, .coverage, .extent }, .check = storedBytesReproduce },
    .{ .name = "sections_as_cataloged", .statement = "a section is held in the table its tag's row of the catalog's tags names, or as opaque; the sections of each tag held otherwise equal the pinned table", .needs = &.{.section}, .check = sectionsAsCataloged, .key = .fourcc, .pins = &.{
        .{ .key = "STR ", .count = 54 },
        .{ .key = "VINS", .count = 340 },
    } },
    .{ .name = "opaque_faults_promised", .statement = "an opaque section has a fault exactly when its tag has a reading (its row of the catalog's tags names a table other than LW_T_OPAQUE and LW_T_FILE) or its body is an RSRC image the library refused", .needs = &.{ .section, .fault, .@"opaque" }, .check = opaqueFaultsPromised },
    .{ .name = "bytes_outside_bodies_reproduce", .statement = "the inflated emission of a document lw_parse or lw_parse_png gave, and of each file an uncompressed section of it holds, at any depth, holds the bytes of the RSRC image outside the sections' length words and bodies: the same bytes before the first section; after each section the zero padding to 4 bytes where the image has it, else the image's bytes; the same info block, but that each descriptor's offset names where its section is written; the info offset and data size of the emission's own layout where the image's were its own, else the image's; and the header copy as the emission's header where the image's copy was its header, else the image's copy", .needs = &.{ .file, .section, .coverage, .extent }, .check = bytesOutsideBodiesReproduce },
    .{ .name = "files_open", .statement = "every section that holds a file opens as a document", .needs = &.{.section}, .check = filesOpen },
    .{ .name = "extents_nest", .statement = "the extents lie in the inflated emission and place stored rows that exist; the extents of rows ascend by start, the longer first at one start, and each lies inside every earlier one it overlaps; a field's extent is not empty, follows the field before it of its row, and lies inside its row's extent, or for a section after it", .needs = &.{ .extent, .file }, .reads_layer = .stored, .check = extentsNest },
};
