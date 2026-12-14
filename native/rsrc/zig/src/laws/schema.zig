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
        for (law.catalog(.enum_value)) |v| {
            if (!std.mem.eql(u8, law.catalogText(v.type), std.mem.span(values))) continue;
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

const not_file_content = [_][]const u8{ "lw_rule", "lw_fault_reason" };
const not_observed = "not observed";

fn observedEnumeration(f: rows.Field) ?[]const u8 {
    const values = std.mem.span(f.values orelse return null);
    for (not_file_content) |n| {
        if (std.mem.eql(u8, n, values)) return null;
    }
    return values;
}

fn sizedValue(row: []const u8, f: rows.Field) u64 {
    var v: u64 = 0;
    for (row[f.offset..][0..@min(f.size, 8)], 0..) |byte, k| v |= @as(u64, byte) << @intCast(8 * k);
    return v;
}

fn sizedMask(size: u16) u64 {
    return if (size >= 8) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(8 * size)) - 1;
}

fn enumValuesSeen(ctx: *Ctx, comptime t: Table, seen: []bool, candidates: []u32) void {
    const info = rows.lw_describe(t.id()).?;
    const raw = std.mem.sliceAsBytes(ctx.rows(t));
    if (raw.len == 0) return;
    const values = law.catalog(.enum_value);
    for (info.fields[0..info.field_count]) |f| {
        const name = observedEnumeration(f) orelse continue;
        var n: usize = 0;
        for (values, 0..) |v, i| {
            if (std.mem.eql(u8, law.catalogText(v.type), name) and !seen[i]) {
                candidates[n] = @intCast(i);
                n += 1;
            }
        }
        var k: usize = 0;
        while (k < raw.len and n != 0) : (k += info.row_size) {
            const x = sizedValue(raw[k..][0..info.row_size], f);
            var j: usize = 0;
            while (j < n) {
                const v = values[candidates[j]];
                const want = v.value & sizedMask(f.size);
                if (if (v.is_flag.set) x & want == want else x == want) {
                    seen[candidates[j]] = true;
                    n -= 1;
                    candidates[j] = candidates[n];
                } else j += 1;
            }
        }
    }
}

fn enumValuesTally(ctx: *Ctx) void {
    const gpa = ctx.worker.gpa;
    const count = law.catalog(.enum_value).len;
    const seen = gpa.alloc(bool, count) catch law.oom();
    defer gpa.free(seen);
    const candidates = gpa.alloc(u32, count) catch law.oom();
    defer gpa.free(candidates);
    @memset(seen, false);
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) != .catalog) enumValuesSeen(ctx, t, seen, candidates);
    }
    for (seen, 0..) |s, i| {
        if (s) ctx.count(i, 1);
    }
}

fn heldByField(name: []const u8) bool {
    for (0..Table.count) |t| {
        const table = Table.of(@intCast(t)) orelse continue;
        if (law.layerOf(table) == .catalog) continue;
        const info = rows.lw_describe(@intCast(t)) orelse continue;
        for (info.fields[0..info.field_count]) |f| {
            const held = observedEnumeration(f) orelse continue;
            if (std.mem.eql(u8, held, name)) return true;
        }
    }
    return false;
}

fn enumValuesObserved(ctx: *Ctx) void {
    if (!law.pinned_run) return;
    var last: []const u8 = "";
    var held = false;
    for (ctx.rows(.enum_value), 0..) |v, i| {
        const name = law.catalogText(v.type);
        if (!std.mem.eql(u8, name, last)) held = heldByField(name);
        last = name;
        if (!held) continue;
        const occurs = ctx.state.tallies.contains(i);
        const marked = std.mem.indexOf(u8, law.catalogText(v.doc), not_observed) != null;
        if (occurs and marked) ctx.fail(.enum_value, i, "{s} {s} occurs, and its doc says it is not observed", .{ name, law.catalogText(v.name) });
        if (!occurs and !marked) ctx.fail(.enum_value, i, "{s} {s} occurs in no row, and its doc does not say it is not observed", .{ name, law.catalogText(v.name) });
    }
}

const zero_prefix = "zero_";

fn zeroFieldsZero(ctx: *Ctx) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == .stored) {
            const info = rows.lw_describe(t.id()).?;
            const raw = std.mem.sliceAsBytes(ctx.rows(t));
            for (info.fields[0..info.field_count]) |f| {
                if (!std.mem.startsWith(u8, std.mem.span(f.name), zero_prefix)) continue;
                var k: usize = 0;
                while (k < raw.len) : (k += info.row_size) {
                    const v = sizedValue(raw[k..][0..info.row_size], f);
                    if (v != 0) ctx.fail(t, k / info.row_size, "{s} is 0x{x}", .{ std.mem.span(f.name), v });
                }
            }
        }
    }
}

fn coveragePerSection(ctx: *Ctx) void {
    const v = ctx.rows(.coverage);
    const s = ctx.rows(.section);
    if (v.len != s.len) ctx.fail(.coverage, law.none, "{d} rows for {d} sections", .{ v.len, s.len });
    for (v, 0..) |x, i| {
        if (!x.section.is(i)) ctx.fail(.coverage, i, "names section {d}", .{x.section});
        if (x.undecoded > x.inflated_len) ctx.fail(.coverage, i, "{d} undecoded of {d} bytes", .{ x.undecoded, x.inflated_len });
    }
}

const default_data = 0x25a;

fn readDefaults(ctx: *Ctx) std.ArrayList(u32) {
    const o = ctx.rows(.object);
    var out: std.ArrayList(u32) = .empty;
    for (ctx.rows(.constant)) |k| {
        const object = k.object.get(o) orelse continue;
        if (object.heap != .diagram and k.kind != .undecoded and k.raw.len != 0) out.append(ctx.worker.gpa, k.raw.at) catch law.oom();
    }
    std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
    return out;
}

fn payloadRead(read: []const u32, r: law.types.Record) bool {
    const space: law.types.IdSpace = if (r.flags.opcode) .opcode else .attribute;
    if (!readPayload(space, r.id)) return false;
    if (space != .attribute or r.id != default_data) return true;
    return std.mem.indexOfScalar(u32, read, r.value) != null;
}

fn readPayload(space: law.types.IdSpace, id: u16) bool {
    for (law.catalog(.attribute)) |a| {
        if (a.id_space == space and a.id == id) return a.value_kind != .unknown and a.value_kind != .number;
    }
    return false;
}

fn sortedFieldsSorted(ctx: *Ctx) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) != .catalog and law.lw.Row(t).sorted.len != 0) {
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

fn rowsNamedUnlessNullable(ctx: *Ctx) void {
    @setEvalBranchQuota(10_000);
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) != .catalog) {
            const info = rows.lw_describe(t.id()).?;
            const raw = std.mem.sliceAsBytes(ctx.rows(t));
            for (info.fields[0..info.field_count]) |f| {
                if (f.type != .row or @backingInt(f.refers) >= Table.count or f.flags.nullable or f.selector != null) continue;
                for (0..raw.len / info.row_size) |i| {
                    if (std.mem.readInt(u32, raw[i * info.row_size + f.offset ..][0..4], .native) == law.none) {
                        ctx.fail(t, i, "{s} names no row, and the description does not mark it nullable", .{std.mem.span(f.name)});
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
        .@"struct" => @as(u64, v.at) << 32 | v.len,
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
    var read = readDefaults(ctx);
    defer read.deinit(ctx.worker.gpa);
    const value_field = law.internal.rows.fieldIndex(.record, "value");
    var placed: u64 = 0;
    for (ctx.rows(.extent)) |e| {
        if (e.field_index == law.lw.no_field) continue;
        if (law.lw.describe(e.table).fields[e.field_index].type == .undecoded) {
            placed += e.len;
        } else if (e.table == .record and e.field_index == value_field) {
            const r = records[e.row];
            if (r.shape == .bytes and !payloadRead(read.items, r)) placed += e.len;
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
                    if (f.type == .undecoded) held += std.mem.bytesToValue(law.lw.BytesSpan, raw[k + f.offset ..][0..@sizeOf(law.lw.BytesSpan)]).len;
                }
            }
        }
    }
    const records = ctx.rows(.record);
    var read = readDefaults(ctx);
    defer read.deinit(ctx.worker.gpa);
    for (ctx.rows(.heap)) |h| {
        for (h.records.of(records)) |r| {
            if (r.shape != .bytes) continue;
            if (!payloadRead(read.items, r)) held += r.extent;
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

fn storedClassed(doc: *const law.Doc, reach: *const Reach, table: u16, row: u32, depth: u32) u64 {
    if (table >= Table.count or !reach[table] or table == Table.file.id() or depth > Table.count) return 0;
    const info = rows.lw_describe(table) orelse return 0;
    const all = doc.rowBytes(Table.of(table).?) catch law.oom();
    if (row >= all.len / info.row_size) return 0;
    const base = all.ptr;
    const at = base[@as(usize, row) * info.row_size ..][0..info.row_size];
    var sum: u64 = 0;
    for (info.fields[0..info.field_count]) |f| {
        if (f.type == law.c.LW_FIELD_TYPE_ROW and f.refers != Table.section.id()) {
            const r = std.mem.readInt(u32, at[f.offset..][0..4], .native);
            if (r != law.none) sum += storedClassed(doc, reach, f.refers, r, depth + 1);
            continue;
        }
        if (f.type != law.c.LW_FIELD_TYPE_CLASSED and f.type != law.c.LW_FIELD_TYPE_ROWS) continue;
        const pair = std.mem.bytesToValue(law.lw.BytesSpan, at[f.offset..][0..@sizeOf(law.lw.BytesSpan)]);
        if (f.type == law.c.LW_FIELD_TYPE_CLASSED) {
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

fn catalogSpansInPool(ctx: *Ctx) void {
    const pool_len = (law.lw.catalogPool() catch law.oom()).len;
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == .catalog) {
            const info = rows.lw_describe(t.id()).?;
            const items = ctx.rows(t);
            const raw = std.mem.sliceAsBytes(items);
            for (0..items.len) |k| {
                for (info.fields[0..info.field_count]) |f| {
                    if (f.type != .text and f.type != .span) continue;
                    const span = std.mem.bytesToValue(law.lw.CatalogSpan, raw[k * info.row_size + f.offset ..][0..@sizeOf(law.lw.CatalogSpan)]);
                    if (@as(u64, span.at) + span.len > pool_len) ctx.fail(t, k, "{s} {d}+{d} lies outside the catalog pool of {d} bytes", .{ std.mem.span(f.name), span.at, span.len, pool_len });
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
            for (info.fields[0..info.field_count]) |f| has_runs = has_runs or f.type == .rows;
            if (has_runs) {
                const items = ctx.rows(t);
                const raw = std.mem.sliceAsBytes(items);
                for (info.fields[0..info.field_count]) |f| {
                    if (f.type != .rows) continue;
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
    if (law.layerOf(table) == .catalog) return (law.lw.catalogRowBytes(table) catch law.oom()).len / law.lw.describe(table).row_size;
    return (ctx.doc.?.rowBytes(table) catch law.oom()).len / law.lw.describe(table).row_size;
}

fn wordAt(row: []const u8, at: usize) u64 {
    return std.mem.readInt(u32, row[at..][0..4], .native);
}

fn holds(ctx: *Ctx, t: Table, k: usize, f: rows.Field, row: []const u8, ty: rows.FieldType, refers: u16) void {
    const v = fieldValue(row, f);
    const pool_len = ctx.doc.?.pool().len;
    switch (ty) {
        .row => if (v != law.none and v >= countOf(ctx, refers)) ctx.fail(t, k, "{s} is {d}, past the {d} rows of table {d}", .{ std.mem.span(f.name), v, countOf(ctx, refers), refers }),
        .rows => if (v + wordAt(row, f.offset + 4) > countOf(ctx, refers)) ctx.fail(t, k, "{s} runs past table {d}", .{ std.mem.span(f.name), refers }),
        .span => if (v + wordAt(row, f.offset + 4) > pool_len) ctx.fail(t, k, "{s} spans past the pool", .{std.mem.span(f.name)}),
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
                holds(ctx, t, k, f, row, cs.type, @backingInt(cs.refers));
            } else if (f.type == .row and @backingInt(f.refers) == law.lw.no_table) {
                holds(ctx, t, k, f, row, .row, @intCast(s));
            } else if (f.type != .code) {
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
        if (e.field_index == law.lw.no_field) continue;
        const f = law.lw.describe(e.table).fields[e.field_index];
        if (@as(law.types.FieldFlags, @bitCast(f.flags)).role_unknown) ctx.count(e.table, e.len);
    }
}

pub const laws = [_]law.Law{
    .{ .name = "unknown_roles_placed", .statement = "the bytes placed under fields whose role is not known (LW_FIELD_FLAG_ROLE_UNKNOWN), by table, equal the pinned table", .needs = &.{.extent}, .check = unknownRolesPlaced, .key = .table, .pins = &.{
        .{ .key = "number_record", .count = 935255 },
        .{ .key = "save_record", .count = 820066 },
        .{ .key = "history", .count = 284116 },
        .{ .key = "font", .count = 260055 },
        .{ .key = "image", .count = 152828 },
        .{ .key = "code", .count = 439212 },
        .{ .key = "code_import", .count = 366068 },
        .{ .key = "code_fixup", .count = 3210690 },
        .{ .key = "print", .count = 247320 },
        .{ .key = "text_record", .count = 380280 },
        .{ .key = "directory", .count = 408 },
        .{ .key = "directory_entry", .count = 8060 },
    } },
    .{ .name = "catalog_spans_in_pool", .statement = "every text of a catalog row lies in the catalog pool", .needs = &.{.enum_value}, .reads = &all_tables, .finish = catalogSpansInPool },
    .{ .name = "stored_runs_ascend", .statement = "the runs one field of a stored table owns ascend and do not overlap", .needs = &.{.section}, .reads_layer = .stored, .check = storedRunsAscend },
    .{ .name = "derived_runs_ascend", .statement = "the runs one field of a derived table owns ascend and do not overlap", .needs = &.{ .object, .node }, .reads_layer = .derived, .check = derivedRunsAscend },
    .{ .name = "stored_enum_fields_named", .statement = "every stored field that holds an enumeration holds one of its values", .needs = &.{.section}, .reads_layer = .stored, .check = storedEnumFieldsNamed },
    .{ .name = "derived_enum_fields_named", .statement = "every derived field that holds an enumeration holds one of its values", .needs = &.{ .object, .node }, .reads_layer = .derived, .check = derivedEnumFieldsNamed },
    .{ .name = "stored_selected_meanings_hold", .statement = "every stored field whose meaning its selector gives holds a row, run or span in range as the case that holds says, and 0 or all ones where it holds nothing", .needs = &.{.section}, .reads = &all_tables, .check = storedMeaningsHold },
    .{ .name = "derived_selected_meanings_hold", .statement = "every derived field whose meaning its selector gives holds a row, run or span in range as the case that holds says, and 0 or all ones where it holds nothing", .needs = &.{ .object, .node }, .reads = &all_tables, .check = derivedMeaningsHold },
    .{ .name = "enum_values_observed", .statement = "a value of an enumeration that a field of a stored or derived table holds, lw_rule and lw_fault_reason aside, occurs in no row exactly when its doc says it is \"not observed\"; a value of an enumeration of flags occurs where some row's field has all of its bits set, any other where some row's field equals it", .needs = &.{.enum_value}, .reads = &all_tables, .check = enumValuesTally, .finish = enumValuesObserved },
    .{ .name = "zero_fields_zero", .statement = "every field of a stored table whose name begins zero_ holds 0", .needs = &.{.section}, .reads_layer = .stored, .check = zeroFieldsZero },
    .{ .name = "coverage_per_section", .statement = "coverage has one row per section, in order, and no section has more undecoded bytes than bytes", .needs = &.{ .coverage, .section }, .check = coveragePerSection },
    .{ .name = "rows_named_unless_nullable", .statement = "a row field the description does not mark LW_FIELD_FLAG_NULLABLE names a row in every row of its table", .needs = &.{}, .reads_layer = .derived, .reads = &all_tables, .check = rowsNamedUnlessNullable },
    .{ .name = "sorted_fields_sorted", .statement = "the rows of every table are in non-decreasing order of every field the description marks LW_FIELD_FLAG_SORTED", .needs = &.{}, .reads_layer = .derived, .check = sortedFieldsSorted },
    .{ .name = "undecoded_placed", .statement = "the undecoded bytes of the sections that hold no file are the bytes the field extents of undecoded fields and of the payloads of the byte records no attribute reads place, a defaultData payload (0x25a) being read only where a control's default value of a kind other than LW_CONSTANT_KIND_UNDECODED was read from it", .needs = &.{ .coverage, .section, .record, .extent, .attribute, .constant, .object }, .check = undecodedPlaced },
    .{ .name = "undecoded_accounted", .statement = "the undecoded bytes of the sections that hold no file sum to the lengths of every undecoded field of every stored row and the payloads of the byte records no attribute reads, a defaultData payload (0x25a) being read only where a control's default value of a kind other than LW_CONSTANT_KIND_UNDECODED was read from it", .needs = &.{ .coverage, .section, .heap, .record, .attribute, .constant, .object }, .reads_layer = .stored, .check = undecodedAccounted },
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
        .{ .key = "FPHb", .count = 2861734 },
        .{ .key = "FPTD", .count = 2500 },
        .{ .key = "FPTS", .count = 3868 },
        .{ .key = "LIbd", .count = 84408 },
        .{ .key = "LIds", .count = 108 },
        .{ .key = "LIfp", .count = 22778 },
        .{ .key = "LIvi", .count = 69362 },
        .{ .key = "LST#", .count = 8 },
        .{ .key = "OMId", .count = 216 },
        .{ .key = "PLM2", .count = 12436 },
        .{ .key = "RSID", .count = 4 },
        .{ .key = "STR ", .count = 21600 },
        .{ .key = "UCRF", .count = 435243 },
        .{ .key = "VCTP", .count = 36305 },
        .{ .key = "VICD", .count = 429180 },
        .{ .key = "VIMV", .count = 6906 },
        .{ .key = "VINS", .count = 1414324 },
        .{ .key = "VITS", .count = 54 },
        .{ .key = "WEMF", .count = 446 },
    } },
};
