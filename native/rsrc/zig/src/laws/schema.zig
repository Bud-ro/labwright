const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const rows = law.rows;
const Table = law.Table;

const enum_limit = 64;

const all_tables = std.enums.values(Table)[0..Table.count].*;

const EnumField = struct { field: u16, allowed: u64 };

fn enumFieldsOf(t: Table, out: []EnumField) usize {
    const info = rows.lw_describe(t.id()) orelse return 0;
    var n: usize = 0;
    for (info.fields[0..info.field_count], 0..) |f, fi| {
        const values = f.values orelse continue;
        var allowed: u64 = 0;
        var flag = false;
        var fits = true;
        for (law.catalogue(.@"enum")) |v| {
            if (!std.mem.eql(u8, law.catalogueText(v.type), std.mem.span(values))) continue;
            flag = flag or v.is_flag.set;
            if (v.value >= enum_limit) fits = false else allowed |= @as(u64, 1) << @intCast(v.value);
        }
        if (flag or !fits or n == out.len) continue;
        out[n] = .{ .field = @intCast(fi), .allowed = allowed };
        n += 1;
    }
    return n;
}

fn fieldValue(row: []const u8, f: rows.Field) u64 {
    return switch (f.size) {
        1 => row[f.offset],
        2 => std.mem.readInt(u16, row[f.offset..][0..2], .native),
        else => std.mem.readInt(u32, row[f.offset..][0..4], .native),
    };
}

fn enumFieldsNamed(ctx: *Ctx, comptime layer: rows.Layer) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == layer) {
            var fields: [16]EnumField = undefined;
            const n = enumFieldsOf(t, &fields);
            if (n != 0) {
                const info = rows.lw_describe(t.id()).?;
                const items = ctx.rows(t);
                const raw = std.mem.sliceAsBytes(items);
                for (0..items.len) |k| {
                    const row = raw[k * info.row_size ..][0..info.row_size];
                    for (fields[0..n]) |ef| {
                        const f = info.fields[ef.field];
                        const v = fieldValue(row, f);
                        if (v >= enum_limit or ef.allowed >> @intCast(v) & 1 == 0) ctx.fail(t, k, "{s} is {d}, no value of {s}", .{ std.mem.span(f.name), v, std.mem.span(f.values.?) });
                    }
                }
            }
        }
    }
}

fn storedEnumFieldsNamed(ctx: *Ctx) void {
    enumFieldsNamed(ctx, .stored);
}

fn derivedEnumFieldsNamed(ctx: *Ctx) void {
    enumFieldsNamed(ctx, .derived);
}

fn coveragePerSection(ctx: *Ctx) void {
    const v = ctx.rows(.coverage);
    const s = ctx.rows(.section);
    if (v.len != s.len) ctx.fail(.coverage, law.none, "{d} rows for {d} sections", .{ v.len, s.len });
    for (v, 0..) |x, i| {
        if (!x.section.is(i)) ctx.fail(.coverage, i, "names section {d}", .{x.section});
        if (x.undecoded > x.bytes) ctx.fail(.coverage, i, "{d} undecoded of {d} bytes", .{ x.undecoded, x.bytes });
    }
}

fn readPayload(space: law.types.IdSpace, id: u16) bool {
    for (law.catalogue(.attribute)) |a| {
        if (a.space == space and a.id == id) return a.value != .unknown and a.value != .number;
    }
    return false;
}

fn sortedFieldsSorted(ctx: *Ctx) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) != .catalogue and law.lw.Row(t).sorted.len != 0) {
            const all = ctx.rows(t);
            inline for (law.lw.Row(t).sorted) |name| {
                for (1..@max(all.len, 1)) |i| {
                    if (sortValue(@field(all[i], name)) < sortValue(@field(all[i - 1], name))) {
                        ctx.fail(t, i, "{s} {d} follows {d}", .{ name, sortValue(@field(all[i], name)), sortValue(@field(all[i - 1], name)) });
                        break;
                    }
                }
            }
        }
    }
}

fn sortValue(v: anytype) u64 {
    return switch (@typeInfo(@TypeOf(v))) {
        .@"enum" => @backingInt(v),
        else => v,
    };
}

fn undecodedPlaced(ctx: *Ctx) void {
    const s = ctx.rows(.section);
    var covered: u64 = 0;
    for (ctx.rows(.coverage)) |x| {
        const sec = x.section.get(s) orelse continue;
        if (sec.body_table != .file) covered += x.undecoded;
    }
    const records = ctx.rows(.record);
    const value_field = law.internal.rows.fieldIndex(.record, "value");
    var placed: u64 = 0;
    for (ctx.rows(.extent)) |e| {
        if (e.field == law.lw.no_field) continue;
        if (law.lw.describe(e.table).fields[e.field].type == law.c.LW_UNDECODED) {
            placed += e.len;
        } else if (e.table == .record and e.field == value_field) {
            const r = records[e.row];
            const space: law.types.IdSpace = if (r.form.opcode) .opcode else .attribute;
            if (r.shape == .bytes and !readPayload(space, r.id)) placed += e.len;
        }
    }
    if (covered != placed) ctx.fail(.coverage, law.none, "the sections count {d} undecoded bytes, field extents place {d}", .{ covered, placed });
}

fn undecodedAccounted(ctx: *Ctx) void {
    const s = ctx.rows(.section);
    var covered: u64 = 0;
    for (ctx.rows(.coverage)) |x| {
        const sec = x.section.get(s) orelse continue;
        if (sec.body_table != .file) covered += x.undecoded;
    }
    var held: u64 = 0;
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == .stored) {
            const info = rows.lw_describe(t.id()).?;
            const raw = std.mem.sliceAsBytes(ctx.rows(t));
            var k: usize = 0;
            while (k < raw.len) : (k += info.row_size) {
                for (info.fields[0..info.field_count]) |f| {
                    if (f.type == law.c.LW_UNDECODED) held += std.mem.bytesToValue(law.lw.BytesSpan, raw[k + f.offset ..][0..@sizeOf(law.lw.BytesSpan)]).len;
                }
            }
        }
    }
    const records = ctx.rows(.record);
    for (ctx.rows(.heap)) |h| {
        for (h.records.of(records)) |r| {
            if (r.shape != .bytes) continue;
            const space: law.types.IdSpace = if (r.form.opcode) .opcode else .attribute;
            if (!readPayload(space, r.id)) held += r.extent;
        }
    }
    if (covered != held) ctx.fail(.coverage, law.none, "the sections count {d} undecoded bytes, the stored rows hold {d}", .{ covered, held });
}

fn undecodedByTag(ctx: *Ctx) void {
    const s = ctx.rows(.section);
    for (ctx.rows(.coverage)) |x| {
        if (x.undecoded != 0) if (x.section.get(s)) |sec| ctx.count(sec.tag, x.undecoded);
    }
}

const Reach = [Table.count]bool;

fn reachesClassed() Reach {
    var reach: Reach = @splat(false);
    var changed = true;
    while (changed) {
        changed = false;
        for (0..Table.count) |t| {
            if (reach[t]) continue;
            const info = rows.lw_describe(@intCast(t)) orelse continue;
            for (info.fields[0..info.field_count]) |f| {
                if (f.type == law.c.LW_CLASSED or (f.type == law.c.LW_ROWS and f.refers < Table.count and reach[f.refers])) {
                    reach[t] = true;
                    changed = true;
                    break;
                }
            }
        }
    }
    return reach;
}

fn storedClassed(doc: *const law.Doc, reach: *const Reach, table: u16, row: u32, depth: u32) u64 {
    if (table >= Table.count or !reach[table] or table == Table.file.id() or depth > Table.count) return 0;
    const info = rows.lw_describe(table) orelse return 0;
    const all = doc.rowBytes(Table.of(table).?) catch law.oom();
    if (row >= all.len / info.row_size) return 0;
    const base = all.ptr;
    const at = base[@as(usize, row) * info.row_size ..][0..info.row_size];
    var sum: u64 = 0;
    for (info.fields[0..info.field_count]) |f| {
        if (f.type != law.c.LW_CLASSED and f.type != law.c.LW_ROWS) continue;
        const pair = std.mem.bytesToValue(law.lw.BytesSpan, at[f.offset..][0..@sizeOf(law.lw.BytesSpan)]);
        if (f.type == law.c.LW_CLASSED) {
            sum += pair.len;
        } else for (0..pair.len) |k| sum += storedClassed(doc, reach, f.refers, pair.at + @as(u32, @intCast(k)), depth + 1);
    }
    return sum;
}

fn sectionClassed(doc: *const law.Doc, reach: *const Reach, i: law.types.SectionRow, s: law.types.Section, x: law.types.Coverage) u64 {
    const found = if (s.body_table == .file)
        innerClassed(doc, reach, i)
    else
        storedClassed(doc, reach, s.body_table.id(), s.body, 0);
    return @min(found, x.bytes - x.undecoded);
}

fn innerClassed(doc: *const law.Doc, reach: *const Reach, section: law.types.SectionRow) u64 {
    const inner = law.open(doc, section) orelse return 0;
    defer inner.release();
    const s = law.rowsUntracked(inner, .section);
    var sum: u64 = 0;
    for (law.rowsUntracked(inner, .coverage)) |x| {
        if (x.section.get(s)) |sec| sum += sectionClassed(inner, reach, x.section, sec, x);
    }
    return sum;
}

fn classedByTag(ctx: *Ctx) void {
    const reach = reachesClassed();
    const s = ctx.rows(.section);
    for (ctx.rows(.coverage)) |x| {
        const sec = x.section.get(s) orelse continue;
        const classed = sectionClassed(ctx.doc.?, &reach, x.section, sec, x);
        if (classed != 0) ctx.count(sec.tag, classed);
    }
}

fn bytesByTag(ctx: *Ctx) void {
    const s = ctx.rows(.section);
    for (ctx.rows(.coverage)) |x| {
        if (x.section.get(s)) |sec| ctx.count(sec.tag, x.bytes);
    }
}

fn rowsByTable(ctx: *Ctx) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) != .catalogue and t != .extent) ctx.count(t.id(), ctx.rows(t).len);
    }
}

fn catalogueRows(ctx: *Ctx) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == .catalogue) ctx.count(t.id(), ctx.rows(t).len);
    }
}

fn catalogueSpansInPool(ctx: *Ctx) void {
    const pool_len = (law.lw.cataloguePool() catch law.oom()).len;
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == .catalogue) {
            const info = rows.lw_describe(t.id()).?;
            const items = ctx.rows(t);
            const raw = std.mem.sliceAsBytes(items);
            for (0..items.len) |k| {
                for (info.fields[0..info.field_count]) |f| {
                    if (f.type != @backingInt(rows.FieldType.text) and f.type != @backingInt(rows.FieldType.span)) continue;
                    const span = std.mem.bytesToValue(law.lw.CatalogueSpan, raw[k * info.row_size + f.offset ..][0..@sizeOf(law.lw.CatalogueSpan)]);
                    if (@as(u64, span.at) + span.len > pool_len) ctx.fail(t, k, "{s} {d}+{d} lies outside the catalogue pool of {d} bytes", .{ std.mem.span(f.name), span.at, span.len, pool_len });
                }
            }
        }
    }
}

fn ownedRunsAscend(ctx: *Ctx, comptime layer: rows.Layer) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == layer) {
            const info = rows.lw_describe(t.id()).?;
            var has_runs = false;
            for (info.fields[0..info.field_count]) |f| has_runs = has_runs or f.type == @backingInt(rows.FieldType.rows);
            if (has_runs) {
                const items = ctx.rows(t);
                const raw = std.mem.sliceAsBytes(items);
                for (info.fields[0..info.field_count]) |f| {
                    if (f.type != @backingInt(rows.FieldType.rows)) continue;
                    var end: u64 = 0;
                    for (0..items.len) |k| {
                        const row = raw[k * info.row_size ..][0..info.row_size];
                        const first = std.mem.readInt(u32, row[f.offset..][0..4], .native);
                        const n = std.mem.readInt(u32, row[f.offset + 4 ..][0..4], .native);
                        if (n == 0) continue;
                        if (first < end) ctx.fail(t, k, "{s} starts at {d}, inside the run before it, which ends at {d}", .{ std.mem.span(f.name), first, end });
                        end = @as(u64, first) + n;
                    }
                }
            }
        }
    }
}

fn storedRunsAscend(ctx: *Ctx) void {
    ownedRunsAscend(ctx, .stored);
}

fn derivedRunsAscend(ctx: *Ctx) void {
    ownedRunsAscend(ctx, .derived);
}

fn countOf(ctx: *Ctx, t: u16) u64 {
    const table = Table.of(t) orelse return 0;
    if (law.layerOf(table) == .catalogue) return (law.lw.catalogueRowBytes(table) catch law.oom()).len / law.lw.describe(table).row_size;
    return (ctx.doc.?.rowBytes(table) catch law.oom()).len / law.lw.describe(table).row_size;
}

fn wordAt(row: []const u8, at: usize) u64 {
    return std.mem.readInt(u32, row[at..][0..4], .native);
}

fn holds(ctx: *Ctx, t: Table, k: usize, f: rows.Field, row: []const u8, ty: u8, refers: u16) void {
    const v = fieldValue(row, f);
    const pool_len = ctx.doc.?.pool().len;
    switch (ty) {
        law.c.LW_ROW => if (v != law.none and v >= countOf(ctx, refers)) ctx.fail(t, k, "{s} is {d}, past the {d} rows of table {d}", .{ std.mem.span(f.name), v, countOf(ctx, refers), refers }),
        law.c.LW_ROWS => if (v + wordAt(row, f.offset + 4) > countOf(ctx, refers)) ctx.fail(t, k, "{s} runs past table {d}", .{ std.mem.span(f.name), refers }),
        law.c.LW_SPAN => if (v + wordAt(row, f.offset + 4) > pool_len) ctx.fail(t, k, "{s} spans past the pool", .{std.mem.span(f.name)}),
        else => {},
    }
}

fn meanings(ctx: *Ctx, t: Table, raw: []const u8) void {
    const info = rows.lw_describe(t.id()).?;
    for (info.fields[0..info.field_count]) |f| {
        const name = f.selector orelse continue;
        const sel = for (info.fields[0..info.field_count]) |g| {
            if (std.mem.eql(u8, std.mem.span(g.name), std.mem.span(name))) break g;
        } else {
            ctx.fail(t, law.none, "{s} names the selector {s}, which is no field", .{ std.mem.span(f.name), std.mem.span(name) });
            continue;
        };
        const cases = if (f.cases) |cs| cs[0..f.case_count] else &.{};
        var k: usize = 0;
        while (k * info.row_size < raw.len) : (k += 1) {
            const row = raw[k * info.row_size ..][0..info.row_size];
            const s = fieldValue(row, sel);
            const found = for (cases) |cs| {
                if (s & cs.mask == cs.value) break cs;
            } else null;
            if (found) |cs| {
                holds(ctx, t, k, f, row, cs.type, cs.refers);
            } else if (f.type == law.c.LW_ROW and f.refers == law.lw.no_table) {
                holds(ctx, t, k, f, row, law.c.LW_ROW, @intCast(s));
            } else if (f.type != law.c.LW_CODE) {
                const v = fieldValue(row, f);
                if (v != 0 and v != law.none) ctx.fail(t, k, "{s} is {d} where its selector {s}, {d}, gives it no meaning", .{ std.mem.span(f.name), v, std.mem.span(name), s });
            }
        }
    }
}

fn selectedMeaningsHold(ctx: *Ctx, comptime layer: rows.Layer) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == layer) meanings(ctx, t, std.mem.sliceAsBytes(ctx.rows(t)));
    }
}

fn storedMeaningsHold(ctx: *Ctx) void {
    selectedMeaningsHold(ctx, .stored);
}

fn derivedMeaningsHold(ctx: *Ctx) void {
    selectedMeaningsHold(ctx, .derived);
}

fn unknownRolesPlaced(ctx: *Ctx) void {
    for (ctx.rows(.extent)) |e| {
        if (e.field == law.lw.no_field) continue;
        const f = law.lw.describe(e.table).fields[e.field];
        if (@as(law.types.FieldFlags, @bitCast(f.flags)).role_unknown) ctx.count(e.table, e.len);
    }
}

pub const laws = [_]law.Law{
    .{ .name = "unknown_roles_placed", .statement = "the bytes placed under fields whose role is not known (LW_FIELD_ROLE_UNKNOWN), by table, equal the pinned table", .needs = &.{.extent}, .check = unknownRolesPlaced, .key = .table, .pins = &.{
        .{ .key = "number_record", .count = 748204 },
        .{ .key = "save_record", .count = 820066 },
        .{ .key = "history", .count = 284116 },
        .{ .key = "font", .count = 260055 },
        .{ .key = "image", .count = 152828 },
        .{ .key = "code", .count = 163724 },
        .{ .key = "code_import", .count = 366068 },
        .{ .key = "code_fixup", .count = 3210690 },
        .{ .key = "print", .count = 181368 },
        .{ .key = "text_record", .count = 354928 },
        .{ .key = "directory", .count = 408 },
        .{ .key = "directory_entry", .count = 8060 },
    } },
    .{ .name = "rows_by_table", .statement = "the number of rows of each stored and derived table but the extents equals the pinned table", .needs = &.{.section}, .reads_layer = null, .reads = &all_tables, .check = rowsByTable, .key = .table, .pins = &.{
        .{ .key = "file", .count = 10217 },
        .{ .key = "section", .count = 392511 },
        .{ .key = "opaque", .count = 199 },
        .{ .key = "deviation", .count = 40750 },
        .{ .key = "word", .count = 5628280 },
        .{ .key = "text", .count = 489184 },
        .{ .key = "heap", .count = 20134 },
        .{ .key = "record", .count = 45087276 },
        .{ .key = "item", .count = 6363150 },
        .{ .key = "type_pool", .count = 34548 },
        .{ .key = "type", .count = 777070 },
        .{ .key = "type_map", .count = 10818 },
        .{ .key = "type_map_entry", .count = 567037 },
        .{ .key = "heap_types", .count = 10147 },
        .{ .key = "data_space", .count = 5530 },
        .{ .key = "data_slot", .count = 67136 },
        .{ .key = "link_list", .count = 35969 },
        .{ .key = "link", .count = 107371 },
        .{ .key = "link_part", .count = 1176639 },
        .{ .key = "text_block", .count = 19072 },
        .{ .key = "number_block", .count = 88552 },
        .{ .key = "number_record", .count = 432175 },
        .{ .key = "digest", .count = 23460 },
        .{ .key = "version", .count = 32029 },
        .{ .key = "save_record", .count = 10147 },
        .{ .key = "history", .count = 10147 },
        .{ .key = "font_table", .count = 10147 },
        .{ .key = "font", .count = 52011 },
        .{ .key = "type_ref", .count = 25215 },
        .{ .key = "icon", .count = 26561 },
        .{ .key = "image", .count = 19003 },
        .{ .key = "picture", .count = 19903 },
        .{ .key = "picture_chunk", .count = 55201 },
        .{ .key = "code", .count = 10341 },
        .{ .key = "code_region", .count = 31659 },
        .{ .key = "code_import", .count = 91517 },
        .{ .key = "code_fixup", .count = 535115 },
        .{ .key = "tag_store", .count = 9308 },
        .{ .key = "tag_entry", .count = 22141 },
        .{ .key = "variant", .count = 23440 },
        .{ .key = "icon_edit", .count = 4540 },
        .{ .key = "icon_layer", .count = 12645 },
        .{ .key = "print", .count = 4122 },
        .{ .key = "metafile", .count = 11 },
        .{ .key = "metafile_record", .count = 228 },
        .{ .key = "text_record", .count = 6338 },
        .{ .key = "c_heap", .count = 158 },
        .{ .key = "directory", .count = 34 },
        .{ .key = "directory_entry", .count = 403 },
        .{ .key = "fault", .count = 187 },
        .{ .key = "object", .count = 6153726 },
        .{ .key = "reference", .count = 3128221 },
        .{ .key = "node", .count = 295515 },
        .{ .key = "terminal", .count = 1659376 },
        .{ .key = "wire", .count = 481261 },
        .{ .key = "wire_end", .count = 1013886 },
        .{ .key = "wire_segment", .count = 943016 },
        .{ .key = "structure", .count = 29015 },
        .{ .key = "frame", .count = 69413 },
        .{ .key = "case_range", .count = 41797 },
        .{ .key = "constant", .count = 465764 },
        .{ .key = "control", .count = 51506 },
        .{ .key = "draw", .count = 1143871 },
        .{ .key = "derived_word", .count = 8813 },
        .{ .key = "derived_text", .count = 586312 },
        .{ .key = "link_name", .count = 107371 },
        .{ .key = "link_path", .count = 146479 },
        .{ .key = "type_view", .count = 777070 },
        .{ .key = "type_member", .count = 1552458 },
        .{ .key = "pane_slot", .count = 121925 },
        .{ .key = "summary", .count = 10217 },
        .{ .key = "utf8_text", .count = 4912 },
        .{ .key = "coverage", .count = 392511 },
        .{ .key = "object_text", .count = 468671 },
        .{ .key = "label", .count = 526525 },
        .{ .key = "text_run", .count = 168365 },
    } },
    .{ .name = "catalogue_rows", .statement = "the number of rows of each catalogue table equals the pinned table", .needs = &.{.@"enum"}, .reads = &all_tables, .finish = catalogueRows, .key = .table, .pins = &.{
        .{ .key = "tag", .count = 120 },
        .{ .key = "class", .count = 247 },
        .{ .key = "attribute", .count = 174 },
        .{ .key = "type_code", .count = 58 },
        .{ .key = "link_kind", .count = 52 },
        .{ .key = "refnum_kind", .count = 29 },
        .{ .key = "measure_flavour", .count = 19 },
        .{ .key = "primitive", .count = 257 },
        .{ .key = "primitive_terminal", .count = 1717 },
        .{ .key = "rule", .count = 27 },
        .{ .key = "enum", .count = 574 },
    } },
    .{ .name = "catalogue_spans_in_pool", .statement = "every text of a catalogue row lies in the catalogue pool", .needs = &.{.@"enum"}, .reads = &all_tables, .finish = catalogueSpansInPool },
    .{ .name = "stored_runs_ascend", .statement = "the runs one field of a stored table owns ascend and do not overlap", .needs = &.{.section}, .reads_layer = .stored, .check = storedRunsAscend },
    .{ .name = "derived_runs_ascend", .statement = "the runs one field of a derived table owns ascend and do not overlap", .needs = &.{ .object, .node }, .reads_layer = .derived, .check = derivedRunsAscend },
    .{ .name = "stored_enum_fields_named", .statement = "every stored field that holds an enumeration holds one of its values", .needs = &.{.section}, .reads_layer = .stored, .check = storedEnumFieldsNamed },
    .{ .name = "derived_enum_fields_named", .statement = "every derived field that holds an enumeration holds one of its values", .needs = &.{ .object, .node }, .reads_layer = .derived, .check = derivedEnumFieldsNamed },
    .{ .name = "stored_selected_meanings_hold", .statement = "every stored field whose meaning its selector gives holds a row, run or span in range as the case that holds says, and 0 or all ones where it holds nothing", .needs = &.{.section}, .reads = &all_tables, .check = storedMeaningsHold },
    .{ .name = "derived_selected_meanings_hold", .statement = "every derived field whose meaning its selector gives holds a row, run or span in range as the case that holds says, and 0 or all ones where it holds nothing", .needs = &.{ .object, .node }, .reads = &all_tables, .check = derivedMeaningsHold },
    .{ .name = "coverage_per_section", .statement = "coverage has one row per section, in order, and no section has more undecoded bytes than bytes", .needs = &.{ .coverage, .section }, .check = coveragePerSection },
    .{ .name = "sorted_fields_sorted", .statement = "the rows of every table are in non-decreasing order of every field the description marks LW_FIELD_SORTED", .needs = &.{}, .reads_layer = .derived, .check = sortedFieldsSorted },
    .{ .name = "undecoded_placed", .statement = "the undecoded bytes of the sections that hold no file are the bytes the field extents of undecoded fields and of the payloads of the byte records no attribute reads place", .needs = &.{ .coverage, .section, .record, .extent, .attribute }, .check = undecodedPlaced },
    .{ .name = "undecoded_accounted", .statement = "the undecoded bytes of the sections that hold no file sum to the lengths of every undecoded field of every stored row and the payloads of the byte records no attribute reads", .needs = &.{ .coverage, .section, .heap, .record, .attribute }, .reads_layer = .stored, .check = undecodedAccounted },
    .{ .name = "undecoded_by_tag", .statement = "the number of undecoded bytes of each tag equals the pinned table", .needs = &.{ .coverage, .section }, .check = undecodedByTag, .key = .fourcc, .pins = &.{
        .{ .key = "BDHP", .count = 2087604 },
        .{ .key = "BDHb", .count = 284665 },
        .{ .key = "BDTS", .count = 269 },
        .{ .key = "CONP", .count = 24 },
        .{ .key = "COUT", .count = 84 },
        .{ .key = "CPC2", .count = 24 },
        .{ .key = "CPST", .count = 27 },
        .{ .key = "CPTM", .count = 14 },
        .{ .key = "DFDS", .count = 47056 },
        .{ .key = "DSIM", .count = 118424 },
        .{ .key = "DSTM", .count = 88290 },
        .{ .key = "DTHP", .count = 31416 },
        .{ .key = "FPHP", .count = 95732 },
        .{ .key = "FPHb", .count = 10630031 },
        .{ .key = "FPTD", .count = 2500 },
        .{ .key = "FPTS", .count = 3868 },
        .{ .key = "LIbd", .count = 3118 },
        .{ .key = "LIds", .count = 108 },
        .{ .key = "LIvi", .count = 774 },
        .{ .key = "LST#", .count = 8 },
        .{ .key = "OMId", .count = 216 },
        .{ .key = "PLM2", .count = 12436 },
        .{ .key = "RSID", .count = 4 },
        .{ .key = "STR ", .count = 21600 },
        .{ .key = "UCRF", .count = 439205 },
        .{ .key = "VCTP", .count = 36305 },
        .{ .key = "VICD", .count = 429180 },
        .{ .key = "VIMV", .count = 6906 },
        .{ .key = "VINS", .count = 1415764 },
        .{ .key = "VITS", .count = 54 },
        .{ .key = "WEMF", .count = 446 },
    } },
    .{ .name = "classed_by_tag", .statement = "the number of classed bytes of each tag equals the pinned table", .needs = &.{ .coverage, .section }, .reads_layer = .stored, .check = classedByTag, .key = .fourcc, .pins = &.{
        .{ .key = "BDPW", .count = 442080 },
        .{ .key = "CCSG", .count = 2224 },
        .{ .key = "DSIM", .count = 11920980 },
        .{ .key = "LVSR", .count = 299712 },
        .{ .key = "OBSG", .count = 4752 },
        .{ .key = "RTSG", .count = 162336 },
        .{ .key = "SCSR", .count = 58672 },
        .{ .key = "UCRF", .count = 1235644 },
        .{ .key = "VICD", .count = 38592031 },
        .{ .key = "VINS", .count = 5415178 },
        .{ .key = "VITS", .count = 42246037 },
        .{ .key = "WEMF", .count = 994318 },
    } },
    .{ .name = "bytes_by_tag", .statement = "the number of inflated body bytes of each tag equals the pinned table", .needs = &.{ .coverage, .section }, .check = bytesByTag, .key = .fourcc, .pins = &.{
        .{ .key = "ADir", .count = 22684 },
        .{ .key = "BDEx", .count = 115452 },
        .{ .key = "BDHP", .count = 2087604 },
        .{ .key = "BDHb", .count = 210536755 },
        .{ .key = "BDHc", .count = 868829 },
        .{ .key = "BDPW", .count = 442080 },
        .{ .key = "BDSE", .count = 41208 },
        .{ .key = "BDTS", .count = 541 },
        .{ .key = "BFAL", .count = 1696351 },
        .{ .key = "BKMK", .count = 483990 },
        .{ .key = "BNID", .count = 214036 },
        .{ .key = "CCSG", .count = 2224 },
        .{ .key = "CCST", .count = 20517 },
        .{ .key = "CNST", .count = 34488 },
        .{ .key = "CONP", .count = 193522 },
        .{ .key = "COUT", .count = 252 },
        .{ .key = "CPC2", .count = 184667 },
        .{ .key = "CPD2", .count = 132 },
        .{ .key = "CPMp", .count = 136790 },
        .{ .key = "CPSP", .count = 2054 },
        .{ .key = "CPST", .count = 25513 },
        .{ .key = "CPTM", .count = 14 },
        .{ .key = "DFDS", .count = 18017909 },
        .{ .key = "DLDR", .count = 127988 },
        .{ .key = "DLLP", .count = 46 },
        .{ .key = "DSIM", .count = 29444074 },
        .{ .key = "DSTM", .count = 88290 },
        .{ .key = "DTHP", .count = 141018 },
        .{ .key = "FLAG", .count = 46 },
        .{ .key = "FPEx", .count = 68564 },
        .{ .key = "FPHP", .count = 95732 },
        .{ .key = "FPHb", .count = 139053449 },
        .{ .key = "FPHc", .count = 481823 },
        .{ .key = "FPRT", .count = 228 },
        .{ .key = "FPSE", .count = 41208 },
        .{ .key = "FPTD", .count = 35828 },
        .{ .key = "FPTS", .count = 5780 },
        .{ .key = "FTAB", .count = 1296841 },
        .{ .key = "GCDI", .count = 778876 },
        .{ .key = "GCPR", .count = 64623 },
        .{ .key = "GTMI", .count = 832 },
        .{ .key = "HBIN", .count = 5136 },
        .{ .key = "HBUF", .count = 6362 },
        .{ .key = "HIST", .count = 405880 },
        .{ .key = "HLPP", .count = 10679 },
        .{ .key = "HLPT", .count = 13657 },
        .{ .key = "HLPU", .count = 400 },
        .{ .key = "HLPW", .count = 6632 },
        .{ .key = "HLPX", .count = 636 },
        .{ .key = "ICON", .count = 1268224 },
        .{ .key = "IPSR", .count = 19312 },
        .{ .key = "LIBN", .count = 227270 },
        .{ .key = "LIbd", .count = 6710535 },
        .{ .key = "LIds", .count = 829172 },
        .{ .key = "LIfp", .count = 2424342 },
        .{ .key = "LIvi", .count = 6423284 },
        .{ .key = "LPIN", .count = 30788 },
        .{ .key = "LPTH", .count = 4226 },
        .{ .key = "LST#", .count = 8 },
        .{ .key = "LVSR", .count = 1586540 },
        .{ .key = "MNGI", .count = 18557976 },
        .{ .key = "MUID", .count = 40584 },
        .{ .key = "NUID", .count = 448228 },
        .{ .key = "OBSG", .count = 4752 },
        .{ .key = "OMId", .count = 216 },
        .{ .key = "PALM", .count = 216 },
        .{ .key = "PATH", .count = 293 },
        .{ .key = "PICC", .count = 59412 },
        .{ .key = "PLM2", .count = 12436 },
        .{ .key = "PRT ", .count = 527624 },
        .{ .key = "RSID", .count = 4 },
        .{ .key = "RTMP", .count = 106 },
        .{ .key = "RTSG", .count = 162336 },
        .{ .key = "SCSR", .count = 73340 },
        .{ .key = "STR ", .count = 73836 },
        .{ .key = "STR#", .count = 1181 },
        .{ .key = "STRG", .count = 943547 },
        .{ .key = "SUID", .count = 1381140 },
        .{ .key = "TITL", .count = 34492 },
        .{ .key = "TM80", .count = 2207796 },
        .{ .key = "TRec", .count = 517887 },
        .{ .key = "UCRF", .count = 16365470 },
        .{ .key = "VCTP", .count = 25267120 },
        .{ .key = "VICD", .count = 48433828 },
        .{ .key = "VIMS", .count = 480 },
        .{ .key = "VIMV", .count = 6906 },
        .{ .key = "VINS", .count = 25910894 },
        .{ .key = "VITS", .count = 45385548 },
        .{ .key = "VPDP", .count = 34276 },
        .{ .key = "WEMF", .count = 1013276 },
        .{ .key = "icl4", .count = 3085312 },
        .{ .key = "icl8", .count = 10882048 },
        .{ .key = "vers", .count = 395270 },
    } },
};
