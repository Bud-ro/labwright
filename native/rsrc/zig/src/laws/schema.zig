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
            flag = flag or v.is_flag != 0;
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
                        if (v >= enum_limit or ef.allowed >> @intCast(v) & 1 == 0) ctx.fail(t, @intCast(k), "{s} is {d}, no value of {s}", .{ std.mem.span(f.name), v, std.mem.span(f.values.?) });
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
        if (x.section != i) ctx.fail(.coverage, @intCast(i), "names section {d}", .{x.section});
        if (@as(u64, x.undecoded) + x.classed > x.bytes) ctx.fail(.coverage, @intCast(i), "{d} undecoded and {d} classed of {d} bytes", .{ x.undecoded, x.classed, x.bytes });
    }
}

fn undecodedByTag(ctx: *Ctx) void {
    const s = ctx.rows(.section);
    for (ctx.rows(.coverage)) |x| {
        if (x.undecoded != 0 and x.section < s.len) ctx.count(s[x.section].tag, x.undecoded);
    }
}

fn classedByTag(ctx: *Ctx) void {
    const s = ctx.rows(.section);
    for (ctx.rows(.coverage)) |x| {
        if (x.classed != 0 and x.section < s.len) ctx.count(s[x.section].tag, x.classed);
    }
}

fn bytesByTag(ctx: *Ctx) void {
    const s = ctx.rows(.section);
    for (ctx.rows(.coverage)) |x| {
        if (x.section < s.len) ctx.count(s[x.section].tag, x.bytes);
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
    var pool_len: usize = 0;
    _ = law.abi.lw_pool(null, &pool_len);
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == .catalogue) {
            const info = rows.lw_describe(t.id()).?;
            const items = ctx.rows(t);
            const raw = std.mem.sliceAsBytes(items);
            for (0..items.len) |k| {
                for (info.fields[0..info.field_count]) |f| {
                    if (f.type != @backingInt(rows.FieldType.text) and f.type != @backingInt(rows.FieldType.span)) continue;
                    const span = std.mem.bytesToValue(law.Span, raw[k * info.row_size + f.offset ..][0..@sizeOf(law.Span)]);
                    if (@as(u64, span.at) + span.len > pool_len) ctx.fail(t, @intCast(k), "{s} {d}+{d} lies outside the catalogue pool of {d} bytes", .{ std.mem.span(f.name), span.at, span.len, pool_len });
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
                        if (first < end) ctx.fail(t, @intCast(k), "{s} starts at {d}, inside the run before it, which ends at {d}", .{ std.mem.span(f.name), first, end });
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

pub const laws = [_]law.Law{
    .{ .name = "rows_by_table", .statement = "the number of rows of each stored and derived table but the extents equals the pinned table", .needs = &.{.section}, .reads_layer = null, .reads = &all_tables, .check = rowsByTable, .key = .table, .pins = &.{
        .{ .key = "file", .count = 10217 },
        .{ .key = "section", .count = 392511 },
        .{ .key = "opaque", .count = 509 },
        .{ .key = "deviation", .count = 40750 },
        .{ .key = "word", .count = 5618242 },
        .{ .key = "text", .count = 486514 },
        .{ .key = "heap", .count = 20134 },
        .{ .key = "record", .count = 44892355 },
        .{ .key = "item", .count = 6336382 },
        .{ .key = "type_pool", .count = 34548 },
        .{ .key = "type", .count = 777070 },
        .{ .key = "type_map", .count = 10818 },
        .{ .key = "type_map_entry", .count = 567037 },
        .{ .key = "heap_types", .count = 10147 },
        .{ .key = "data_space", .count = 5530 },
        .{ .key = "data_slot", .count = 64432 },
        .{ .key = "link_list", .count = 35969 },
        .{ .key = "link", .count = 107371 },
        .{ .key = "link_part", .count = 1176639 },
        .{ .key = "text_block", .count = 18927 },
        .{ .key = "number_block", .count = 88421 },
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
        .{ .key = "fault", .count = 83 },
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
        .{ .key = "draw", .count = 1306706 },
        .{ .key = "derived_word", .count = 8813 },
        .{ .key = "derived_text", .count = 586312 },
        .{ .key = "link_name", .count = 107371 },
        .{ .key = "link_path", .count = 146479 },
        .{ .key = "type_view", .count = 777070 },
        .{ .key = "type_member", .count = 1552458 },
        .{ .key = "pane_slot", .count = 121925 },
        .{ .key = "summary", .count = 10217 },
        .{ .key = "utf8_text", .count = 4347 },
        .{ .key = "coverage", .count = 392511 },
        .{ .key = "object_text", .count = 457515 },
        .{ .key = "label", .count = 526525 },
        .{ .key = "text_run", .count = 168365 },
    } },
    .{ .name = "catalogue_rows", .statement = "the number of rows of each catalogue table equals the pinned table", .needs = &.{.@"enum"}, .reads = &all_tables, .finish = catalogueRows, .key = .table, .pins = &.{
        .{ .key = "tag", .count = 113 },
        .{ .key = "class", .count = 246 },
        .{ .key = "attribute", .count = 169 },
        .{ .key = "type_code", .count = 58 },
        .{ .key = "link_kind", .count = 52 },
        .{ .key = "refnum_kind", .count = 29 },
        .{ .key = "measure_flavour", .count = 19 },
        .{ .key = "primitive", .count = 228 },
        .{ .key = "primitive_terminal", .count = 1717 },
        .{ .key = "rule", .count = 26 },
        .{ .key = "enum", .count = 436 },
    } },
    .{ .name = "catalogue_spans_in_pool", .statement = "every text of a catalogue row lies in the catalogue pool", .needs = &.{.@"enum"}, .reads = &all_tables, .finish = catalogueSpansInPool },
    .{ .name = "stored_runs_ascend", .statement = "the runs one field of a stored table owns ascend and do not overlap", .needs = &.{.section}, .reads_layer = .stored, .check = storedRunsAscend },
    .{ .name = "derived_runs_ascend", .statement = "the runs one field of a derived table owns ascend and do not overlap", .needs = &.{ .object, .node }, .reads_layer = .derived, .check = derivedRunsAscend },
    .{ .name = "stored_enum_fields_named", .statement = "every stored field that holds an enumeration holds one of its values", .needs = &.{.section}, .reads_layer = .stored, .check = storedEnumFieldsNamed },
    .{ .name = "derived_enum_fields_named", .statement = "every derived field that holds an enumeration holds one of its values", .needs = &.{ .object, .node }, .reads_layer = .derived, .check = derivedEnumFieldsNamed },
    .{ .name = "coverage_per_section", .statement = "coverage has one row per section, in order, and no section has more undecoded and classed bytes than bytes", .needs = &.{ .coverage, .section }, .check = coveragePerSection },
    .{ .name = "undecoded_by_tag", .statement = "the number of undecoded bytes of each tag equals the pinned table", .needs = &.{ .coverage, .section }, .check = undecodedByTag, .key = .fourcc, .pins = &.{
        .{ .key = "ADir", .count = 22684 },
        .{ .key = "BDHP", .count = 2087604 },
        .{ .key = "BDHb", .count = 42216 },
        .{ .key = "BDTS", .count = 269 },
        .{ .key = "COUT", .count = 84 },
        .{ .key = "CPST", .count = 27 },
        .{ .key = "CPTM", .count = 14 },
        .{ .key = "DFDS", .count = 74470 },
        .{ .key = "DSIM", .count = 118424 },
        .{ .key = "DSTM", .count = 88290 },
        .{ .key = "DTHP", .count = 30744 },
        .{ .key = "FPHP", .count = 95732 },
        .{ .key = "FPHb", .count = 211393 },
        .{ .key = "FPRT", .count = 228 },
        .{ .key = "FPTD", .count = 2500 },
        .{ .key = "FPTS", .count = 3868 },
        .{ .key = "GTMI", .count = 832 },
        .{ .key = "HBIN", .count = 5136 },
        .{ .key = "LIbd", .count = 3118 },
        .{ .key = "LIds", .count = 108 },
        .{ .key = "LIvi", .count = 774 },
        .{ .key = "LST#", .count = 8 },
        .{ .key = "OMId", .count = 216 },
        .{ .key = "PATH", .count = 293 },
        .{ .key = "PLM2", .count = 12436 },
        .{ .key = "RSID", .count = 4 },
        .{ .key = "RTMP", .count = 106 },
        .{ .key = "STR ", .count = 22380 },
        .{ .key = "STR#", .count = 1181 },
        .{ .key = "UCRF", .count = 434400 },
        .{ .key = "VCTP", .count = 82349 },
        .{ .key = "VICD", .count = 429180 },
        .{ .key = "VIMS", .count = 480 },
        .{ .key = "VIMV", .count = 6906 },
        .{ .key = "VINS", .count = 35727 },
        .{ .key = "VITS", .count = 54 },
        .{ .key = "WEMF", .count = 73588 },
    } },
    .{ .name = "classed_by_tag", .statement = "the number of classed bytes of each tag equals the pinned table", .needs = &.{ .coverage, .section }, .check = classedByTag, .key = .fourcc, .pins = &.{
        .{ .key = "BDHb", .count = 253386 },
        .{ .key = "BDHc", .count = 716249 },
        .{ .key = "BDPW", .count = 442080 },
        .{ .key = "CCSG", .count = 2224 },
        .{ .key = "DSIM", .count = 11920980 },
        .{ .key = "FPHb", .count = 10418638 },
        .{ .key = "FPHc", .count = 417917 },
        .{ .key = "LVSR", .count = 299712 },
        .{ .key = "OBSG", .count = 4752 },
        .{ .key = "RTSG", .count = 162336 },
        .{ .key = "SCSR", .count = 58672 },
        .{ .key = "UCRF", .count = 1241822 },
        .{ .key = "VICD", .count = 38592031 },
        .{ .key = "VINS", .count = 6835709 },
        .{ .key = "VITS", .count = 42246037 },
        .{ .key = "WEMF", .count = 934880 },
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
