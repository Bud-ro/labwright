const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const declarations = internal.declarations;
const std = @import("std");
const Ctx = law.Ctx;
const rows = law.rows;
const Table = lw.Table;
const unobserved = @import("digests.zig").unobserved;

const enum_limit = 64;

pub const observed_law = "enum_values_observed";

const all_tables = std.enums.values(Table)[0..Table.count].*;

fn isEnumeration(F: type) bool {
    return declarations.formOf(F) == .enumeration;
}

fn isFlagSet(F: type) bool {
    return declarations.formOf(F) == .flags;
}

fn allowedMask(E: type) ?u64 {
    var allowed: u64 = 0;
    for (@typeInfo(E).@"enum".field_values) |v| {
        if (v < 0 or v >= enum_limit) return null;
        allowed |= @as(u64, 1) << v;
    }
    return allowed;
}

fn fieldValue(row: []const u8, f: lw.schema.Description.Field) u64 {
    return switch (f.size) {
        1 => row[f.offset],
        2 => std.mem.readInt(u16, row[f.offset..][0..2], .native),
        else => std.mem.readInt(u32, row[f.offset..][0..4], .native),
    };
}

fn enumFieldsNamed(ctx: *Ctx, comptime layer: lw.Table.Layer) void {
    @setEvalBranchQuota(1_000_000);
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == layer) {
            const R: type = declarations.of(t).row;
            const items = ctx.rows(declarations.of(t).row);
            inline for (@typeInfo(R).@"struct".field_names, @typeInfo(R).@"struct".field_types) |name, F| {
                if (comptime isEnumeration(F) and allowedMask(F) != null) {
                    const allowed = comptime allowedMask(F).?;
                    for (items, 0..) |row, k| {
                        const v: u64 = @intCast(@backingInt(@field(row, name)));
                        if (v >= enum_limit or allowed >> @intCast(v) & 1 == 0) ctx.fail(t, k, "{s} is {d}, no value of {s}", .{ name, v, @typeName(F) });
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

fn fileContent(F: type) bool {
    return (isEnumeration(F) or isFlagSet(F)) and F != lw.Deviation.Rule and F != lw.Fault.Reason;
}

const Held = struct { types: []const type, first: []const usize, count: usize };

const held: Held = blk: {
    @setEvalBranchQuota(1_000_000);
    // zlinter-disable-next-line declaration_naming - a list of types, not a type
    var list: []const type = &.{};
    for (std.enums.values(Table)) |t| {
        if (law.layerOfComptime(t) == .catalog) continue;
        for (@typeInfo(declarations.of(t).row).@"struct".field_types) |F| {
            if (!fileContent(F)) continue;
            for (list) |x| {
                if (x == F) break;
            } else list = list ++ .{F};
        }
    }
    var first: [list.len]usize = undefined;
    var n = 0;
    for (list, &first) |F, *f| {
        f.* = n;
        n += valuesOf(F).len;
    }
    const final = first;
    break :blk .{ .types = list, .first = &final, .count = n };
};

const Value = struct { name: [:0]const u8, value: u64, flag: bool };

fn valuesOf(F: type) []const Value {
    @setEvalBranchQuota(100_000);
    var out: []const Value = &.{};
    switch (@typeInfo(F)) {
        .@"enum" => |e| for (e.field_names, e.field_values) |name, v| {
            out = out ++ .{Value{ .name = name, .value = @bitCast(@as(i64, v)), .flag = false }};
        },
        .@"struct" => |s| for (s.field_names, s.field_types) |name, T| if (T == bool) {
            out = out ++ .{Value{ .name = name, .value = @as(u64, 1) << @bitOffsetOf(F, name), .flag = true }};
        },
        else => {},
    }
    return out;
}

/// DRAFT: The name of held enumeration `F` in the pins: the PascalCase of its C name, as the description names it.
fn typeName(F: type) []const u8 {
    return comptime blk: {
        const c_name = internal.c.nameOf(F) orelse @compileError("no entry of c.zig names " ++ @typeName(F));
        var out: []const u8 = "";
        var words = std.mem.splitScalar(u8, c_name["lw_".len..], '_');
        while (words.next()) |w| out = out ++ .{std.ascii.toUpper(w[0])} ++ w[1..];
        break :blk out;
    };
}

comptime {
    @setEvalBranchQuota(100_000);
    for (held.types, 0..) |F, i| for (held.types[0..i]) |G| {
        if (std.mem.eql(u8, typeName(F), typeName(G))) @compileError("two held enumerations are named " ++ typeName(F));
    };
}

fn pinnedUnobserved(type_name: []const u8, value: []const u8) bool {
    for (unobserved) |p| {
        if (p.len == type_name.len + 1 + value.len and std.mem.startsWith(u8, p, type_name) and p[type_name.len] == '.' and std.mem.endsWith(u8, p, value)) return true;
    }
    return false;
}

/// DRAFT: Writes the values of the held enumerations that occur in no row of the run whose tallies are `tallies`, one Zig string per line.
pub fn writeUnobserved(out: *std.Io.Writer, tallies: *const law.Tallies) !void {
    inline for (held.types, held.first) |F, first| {
        inline for (comptime valuesOf(F), 0..) |v, j| {
            if (!tallies.contains(first + j)) try out.print("    \"{s}.{s}\",\n", .{ typeName(F), v.name });
        }
    }
}

fn enumValuesSeen(ctx: *Ctx, comptime t: Table) void {
    const R: type = declarations.of(t).row;
    const items = ctx.rows(declarations.of(t).row);
    if (items.len == 0) return;
    inline for (@typeInfo(R).@"struct".field_names, @typeInfo(R).@"struct".field_types) |name, F| {
        if (comptime fileContent(F)) {
            const first = comptime for (held.types, held.first) |x, f| {
                if (x == F) break f;
            } else unreachable;
            const values = comptime valuesOf(F);
            const Int = @Int(.unsigned, @bitSizeOf(F));
            inline for (values, 0..) |v, j| {
                const want: u64 = v.value & std.math.maxInt(Int);
                for (items) |row| {
                    const x: u64 = @as(Int, @bitCast(@field(row, name)));
                    if (if (v.flag) x & want == want else x == want) {
                        ctx.count(first + j, 1);
                        break;
                    }
                }
            }
        }
    }
}

fn enumValuesTally(ctx: *Ctx) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) != .catalog) enumValuesSeen(ctx, t);
    }
}

fn enumValuesObserved(ctx: *Ctx) void {
    if (!law.pinned_run or law.pinning) return;
    var pinned: usize = 0;
    inline for (held.types, held.first) |F, first| {
        inline for (comptime valuesOf(F), 0..) |v, j| {
            const occurs = ctx.state.tallies.contains(first + j);
            const listed = pinnedUnobserved(typeName(F), v.name);
            if (listed) pinned += 1;
            if (occurs and listed) ctx.fail(.section, lw.schema.none, "{s}.{s} occurs, and digests.zig pins it unobserved", .{ typeName(F), v.name });
            if (!occurs and !listed) ctx.fail(.section, lw.schema.none, "{s}.{s} occurs in no row, and digests.zig does not pin it unobserved", .{ typeName(F), v.name });
        }
    }
    if (pinned != unobserved.len) ctx.fail(.section, lw.schema.none, "digests.zig pins {d} unobserved values, of which {d} name a value of a held enumeration", .{ unobserved.len, pinned });
}

fn sizedValue(row: []const u8, f: lw.schema.Description.Field) u64 {
    var v: u64 = 0;
    for (row[f.offset..][0..@min(f.size, 8)], 0..) |byte, k| v |= @as(u64, byte) << @intCast(8 * k);
    return v;
}

const zero_prefix = "zero_";

fn zeroFieldsZero(ctx: *Ctx) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == .stored) {
            const info = rows.describe(t.id());
            const raw = std.mem.sliceAsBytes(ctx.rows(declarations.of(t).row));
            for (info.fields) |f| {
                if (!std.mem.startsWith(u8, f.name, zero_prefix)) continue;
                var k: usize = 0;
                while (k < raw.len) : (k += info.row_size) {
                    const v = sizedValue(raw[k..][0..info.row_size], f);
                    if (v != 0) ctx.fail(t, k / info.row_size, "{s} is 0x{x}", .{ f.name, v });
                }
            }
        }
    }
}

fn coveragePerSection(ctx: *Ctx) void {
    const v = ctx.rows(lw.Coverage);
    const s = ctx.rows(lw.Section);
    if (v.len != s.len) ctx.fail(.coverage, lw.schema.none, "{d} rows for {d} sections", .{ v.len, s.len });
    for (v, 0..) |x, i| {
        if (!x.section.is(i)) ctx.fail(.coverage, i, "names section {d}", .{x.section});
        if (x.undecoded > x.inflated_len) ctx.fail(.coverage, i, "{d} undecoded of {d} bytes", .{ x.undecoded, x.inflated_len });
    }
}

const default_data = 0x25a;

fn readDefaults(ctx: *Ctx) std.ArrayList(u32) {
    const o = ctx.rows(lw.Object);
    var out: std.ArrayList(u32) = .empty;
    for (ctx.rows(lw.Constant)) |k| {
        const object = k.object.get(o) orelse continue;
        if (object.heap != .diagram and k.kind != .undecoded and k.raw.len != 0) out.append(ctx.worker.gpa, k.raw.at) catch law.oom();
    }
    std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
    return out;
}

fn payloadRead(read: []const u32, r: lw.Record) bool {
    const space: lw.catalog.Attribute.IdSpace = if (r.flags.opcode) .opcode else .attribute;
    if (!readPayload(space, r.id)) return false;
    if (space != .attribute or r.id != default_data) return true;
    return std.mem.findScalar(u32, read, r.value) != null;
}

fn readPayload(space: lw.catalog.Attribute.IdSpace, id: u16) bool {
    for (law.catalog(lw.catalog.Attribute)) |a| {
        if (a.id_space == space and a.id == id) return a.value_kind != .unknown and a.value_kind != .number;
    }
    return false;
}

fn sortedFieldsSorted(ctx: *Ctx) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) != .catalog and declarations.of(t).sorted.len != 0) {
            const all = ctx.rows(declarations.of(t).row);
            inline for (comptime declarations.of(t).sorted) |name| {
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
            const info = rows.describe(t.id());
            const raw = std.mem.sliceAsBytes(ctx.rows(declarations.of(t).row));
            for (info.fields) |f| {
                if (f.type != .row or f.refers >= Table.count or f.nullable or f.selector != null) continue;
                for (0..raw.len / info.row_size) |i| {
                    if (std.mem.readInt(u32, raw[i * info.row_size + f.offset ..][0..4], .native) == lw.schema.none) {
                        ctx.fail(t, i, "{s} names no row, and the description does not mark it nullable", .{f.name});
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

fn undecodedRanges(ctx: *Ctx) void {
    const sections = ctx.rows(lw.Section);
    const records = ctx.rows(lw.Record);
    const ranges = ctx.rows(lw.UndecodedRange);
    var read = readDefaults(ctx);
    defer read.deinit(ctx.worker.gpa);
    const bodies = ctx.worker.gpa.alloc(struct { start: u64 = 0, end: u64 = 0, sum: u64 = 0 }, sections.len) catch law.oom();
    defer ctx.worker.gpa.free(bodies);
    @memset(bodies, .{});
    for (ctx.rows(lw.Extent)) |e| {
        if (e.table == .section and e.field_index == .none) bodies[law.num(e.row)] = .{ .start = @as(u64, e.at) + 4, .end = @as(u64, e.at) + e.len };
    }
    var last_end: u64 = 0;
    for (ranges, 0..) |r, i| {
        const s = law.num(r.section);
        if (s >= sections.len or r.at < bodies[s].start or @as(u64, r.at) + r.len > bodies[s].end) {
            ctx.fail(.undecoded_range, i, "bytes {d} to {d} outside the body of section {d}", .{ r.at, @as(u64, r.at) + r.len, s });
            continue;
        }
        if (r.at < last_end) ctx.fail(.undecoded_range, i, "starts at {d}, before the end {d} of the range before it", .{ r.at, last_end });
        last_end = @as(u64, r.at) + r.len;
        bodies[s].sum += r.len;
        const row = law.num(r.row);
        const ok = switch (r.why) {
            .field => blk: {
                const info = lw.schema.describe(r.table);
                for (info.fields) |f| if (f.type == .undecoded) break :blk true;
                break :blk false;
            },
            .attribute_not_read, .default_not_read => r.table == .record and row < records.len and records[row].shape == .bytes and !payloadRead(read.items, records[row]) and (r.why == .default_not_read) == (!records[row].flags.opcode and records[row].id == default_data and readPayload(.attribute, default_data)),
        };
        if (!ok) ctx.fail(.undecoded_range, i, "reason {d} for a row {d} of table {d}", .{ @backingInt(r.why), row, @backingInt(r.table) });
    }
    for (ctx.rows(lw.Coverage)) |x| {
        const s = law.num(x.section);
        if (s >= sections.len or sections[s].body_table == .file) continue;
        if (bodies[s].sum != x.undecoded) ctx.fail(.coverage, s, "counts {d} undecoded bytes, its ranges hold {d}", .{ x.undecoded, bodies[s].sum });
    }
}

fn undecodedAccounted(ctx: *Ctx) void {
    const s = ctx.rows(lw.Section);
    var covered: u64 = 0;
    for (ctx.rows(lw.Coverage)) |x| {
        const sec = x.section.get(s) orelse continue;
        if (sec.body_table != .file) covered += x.undecoded;
    }
    var held_bytes: u64 = 0;
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == .stored) {
            const info = rows.describe(t.id());
            const raw = std.mem.sliceAsBytes(ctx.rows(declarations.of(t).row));
            var k: usize = 0;
            while (k < raw.len) : (k += info.row_size) {
                for (info.fields) |f| {
                    if (f.type == .undecoded) held_bytes += std.mem.bytesToValue(lw.fields.Span.Bytes, raw[k + f.offset ..][0..@sizeOf(lw.fields.Span.Bytes)]).len;
                }
            }
        }
    }
    const records = ctx.rows(lw.Record);
    var read = readDefaults(ctx);
    defer read.deinit(ctx.worker.gpa);
    for (ctx.rows(lw.Heap)) |h| {
        for (h.records.slice(records)) |r| {
            if (r.shape != .bytes) continue;
            if (!payloadRead(read.items, r)) held_bytes += r.extent;
        }
    }
    if (covered != held_bytes) ctx.fail(.coverage, lw.schema.none, "the sections count {d} undecoded bytes, the stored rows hold {d}", .{ covered, held_bytes });
}

fn undecodedByTag(ctx: *Ctx) void {
    const s = ctx.rows(lw.Section);
    for (ctx.rows(lw.Coverage)) |x| {
        if (x.undecoded != 0) if (x.section.get(s)) |sec| ctx.count(sec.tag, x.undecoded);
    }
}

fn catalogSpansInPool(ctx: *Ctx) void {
    const pool_len = (lw.catalog.pool()).len;
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == .catalog) {
            const info = rows.describe(t.id());
            const items = ctx.rows(declarations.of(t).row);
            const raw = std.mem.sliceAsBytes(items);
            for (0..items.len) |k| {
                for (info.fields) |f| {
                    if (f.type != .text and f.type != .span) continue;
                    const span = std.mem.bytesToValue(lw.fields.Span.Catalog, raw[k * info.row_size + f.offset ..][0..@sizeOf(lw.fields.Span.Catalog)]);
                    if (@as(u64, span.at) + span.len > pool_len) ctx.fail(t, k, "{s} {d}+{d} lies outside the catalog pool of {d} bytes", .{ f.name, span.at, span.len, pool_len });
                }
            }
        }
    }
}

fn ownedRunsAscend(ctx: *Ctx, comptime layer: lw.Table.Layer) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == layer) {
            const info = rows.describe(t.id());
            var has_runs = false;
            for (info.fields) |f| has_runs = has_runs or f.type == .rows;
            if (has_runs) {
                const items = ctx.rows(declarations.of(t).row);
                const raw = std.mem.sliceAsBytes(items);
                for (info.fields) |f| {
                    if (f.type != .rows) continue;
                    var end: u64 = 0;
                    for (0..items.len) |k| {
                        const row = raw[k * info.row_size ..][0..info.row_size];
                        const first = std.mem.readInt(u32, row[f.offset..][0..4], .native);
                        const n = std.mem.readInt(u32, row[f.offset + 4 ..][0..4], .native);
                        if (n == 0) continue;
                        if (first < end) ctx.fail(t, k, "{s} starts at {d}, inside the run before it, which ends at {d}", .{ f.name, first, end });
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
    if (law.layerOf(table) == .catalog) return (lw.catalog.rowBytes(table)).len / lw.schema.describe(table).row_size;
    return (ctx.doc.?.rowBytes(table) catch law.oom()).len / lw.schema.describe(table).row_size;
}

fn wordAt(row: []const u8, at: usize) u64 {
    return std.mem.readInt(u32, row[at..][0..4], .native);
}

fn holds(ctx: *Ctx, t: Table, k: usize, f: lw.schema.Description.Field, row: []const u8, ty: lw.schema.Description.Field.Type, refers: u16) void {
    const v = fieldValue(row, f);
    const pool_len = ctx.doc.?.pool().len;
    switch (ty) {
        .row => if (v != lw.schema.none and v >= countOf(ctx, refers)) ctx.fail(t, k, "{s} is {d}, past the {d} rows of table {d}", .{ f.name, v, countOf(ctx, refers), refers }),
        .rows => if (v + wordAt(row, f.offset + 4) > countOf(ctx, refers)) ctx.fail(t, k, "{s} runs past table {d}", .{ f.name, refers }),
        .span => if (v + wordAt(row, f.offset + 4) > pool_len) ctx.fail(t, k, "{s} spans past the pool", .{f.name}),
        .u8, .u16, .u32, .u64, .i16, .i32, .i64, .f32, .f64, .fourcc, .table, .table_id, .undecoded, .text, .code, .classed, .boolean => {},
    }
}

fn derivedFieldsInRange(ctx: *Ctx) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == .derived) {
            const info = rows.describe(t.id());
            const raw = std.mem.sliceAsBytes(ctx.rows(declarations.of(t).row));
            for (info.fields) |f| {
                const ty: lw.schema.Description.Field.Type = switch (f.type) {
                    .row, .rows => if (f.refers == lw.schema.no_table) continue else f.type,
                    .span, .undecoded, .text => .span,
                    .table, .table_id => .table,
                    else => continue,
                };
                for (0..raw.len / info.row_size) |k| {
                    const row = raw[k * info.row_size ..][0..info.row_size];
                    if (ty != .table) {
                        holds(ctx, t, k, f, row, ty, f.refers);
                    } else if (fieldValue(row, f) >= Table.count) ctx.fail(t, k, "{s} is {d}, no table", .{ f.name, fieldValue(row, f) });
                }
            }
        }
    }
}

fn meanings(ctx: *Ctx, t: Table, raw: []const u8) void {
    const info = rows.describe(t.id());
    for (info.fields) |f| {
        const name = f.selector orelse continue;
        const sel = for (info.fields) |g| {
            if (std.mem.eql(u8, g.name, name)) break g;
        } else {
            ctx.fail(t, lw.schema.none, "{s} names the selector {s}, which is no field", .{ f.name, name });
            continue;
        };
        const cases = f.cases;
        var k: usize = 0;
        while (k * info.row_size < raw.len) : (k += 1) {
            const row = raw[k * info.row_size ..][0..info.row_size];
            const s = fieldValue(row, sel);
            const found = for (cases) |cs| {
                if (s & cs.mask == cs.value) break cs;
            } else null;
            if (found) |cs| {
                holds(ctx, t, k, f, row, cs.type, cs.refers);
            } else if (f.type == .row and f.refers == lw.schema.no_table) {
                holds(ctx, t, k, f, row, .row, @intCast(s));
            } else if (f.type != .code) {
                const v = fieldValue(row, f);
                if (v != 0 and v != lw.schema.none) ctx.fail(t, k, "{s} is {d} where its selector {s}, {d}, gives it no meaning", .{ f.name, v, name, s });
            }
        }
    }
}

fn selectedMeaningsHold(ctx: *Ctx, comptime layer: lw.Table.Layer) void {
    inline for (comptime std.enums.values(Table)) |t| {
        if (comptime law.layerOfComptime(t) == layer) meanings(ctx, t, std.mem.sliceAsBytes(ctx.rows(declarations.of(t).row)));
    }
}

fn storedMeaningsHold(ctx: *Ctx) void {
    selectedMeaningsHold(ctx, .stored);
}

fn derivedMeaningsHold(ctx: *Ctx) void {
    selectedMeaningsHold(ctx, .derived);
}

fn unknownRolesPlaced(ctx: *Ctx) void {
    for (ctx.rows(lw.Extent)) |e| {
        if (e.field_index == .none) continue;
        const f = lw.schema.describe(e.table).fields[law.num(e.field_index)];
        if (f.role_unknown) ctx.count(e.table, e.len);
    }
}

pub const laws = [_]law.Spec{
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
    .{ .name = "catalog_spans_in_pool", .statement = "every text of a catalog row lies in the catalog pool", .needs = &.{}, .reads = &all_tables, .finish = catalogSpansInPool },
    .{ .name = "stored_runs_ascend", .statement = "the runs one field of a stored table owns ascend and do not overlap", .needs = &.{.section}, .reads_layer = .stored, .check = storedRunsAscend },
    .{ .name = "derived_runs_ascend", .statement = "the runs one field of a derived table owns ascend and do not overlap", .needs = &.{ .object, .node }, .reads_layer = .derived, .check = derivedRunsAscend },
    .{ .name = "stored_enum_fields_named", .statement = "every stored field that holds an enumeration holds one of its values", .needs = &.{.section}, .reads_layer = .stored, .check = storedEnumFieldsNamed },
    .{ .name = "derived_enum_fields_named", .statement = "every derived field that holds an enumeration holds one of its values", .needs = &.{ .object, .node }, .reads_layer = .derived, .check = derivedEnumFieldsNamed },
    .{ .name = "stored_selected_meanings_hold", .statement = "every stored field whose meaning its selector gives holds a row, run or span in range as the case that holds says, and 0 or all ones where it holds nothing", .needs = &.{.section}, .reads = &all_tables, .check = storedMeaningsHold },
    .{ .name = "derived_fields_in_range", .statement = "every row, run, span and table a field of a derived table holds lies in its document: a row or run in the table the field refers to, a span in the pool, a table among the tables", .needs = &.{ .object, .node }, .reads = &all_tables, .check = derivedFieldsInRange },
    .{ .name = "derived_selected_meanings_hold", .statement = "every derived field whose meaning its selector gives holds a row, run or span in range as the case that holds says, and 0 or all ones where it holds nothing", .needs = &.{ .object, .node }, .reads = &all_tables, .check = derivedMeaningsHold },
    .{ .name = observed_law, .statement = "a value of an enumeration that a field of a stored or derived table holds, lw_rule and lw_fault_reason aside, occurs in no row exactly when digests.zig pins it unobserved; a value of an enumeration of flags occurs where some row's field has all of its bits set, any other where some row's field equals it", .needs = &.{}, .reads = &all_tables, .check = enumValuesTally, .finish = enumValuesObserved },
    .{ .name = "zero_fields_zero", .statement = "every field of a stored table whose name begins zero_ holds 0", .needs = &.{.section}, .reads_layer = .stored, .check = zeroFieldsZero },
    .{ .name = "coverage_per_section", .statement = "coverage has one row per section, in order, and no section has more undecoded bytes than bytes", .needs = &.{ .coverage, .section }, .check = coveragePerSection },
    .{ .name = "rows_named_unless_nullable", .statement = "a row field the declarations do not make optional names a row in every row of its table", .needs = &.{}, .reads_layer = .derived, .reads = &all_tables, .check = rowsNamedUnlessNullable },
    .{ .name = "sorted_fields_sorted", .statement = "the rows of every table are in non-decreasing order of every field the declarations list as sorted", .needs = &.{}, .reads_layer = .derived, .check = sortedFieldsSorted },
    .{ .name = "undecoded_ranges", .statement = "the rows of LW_T_UNDECODED_RANGE ascend without overlapping, each inside the body of its section, each an undecoded field or the payload of a byte record no attribute reads, a defaultData payload (0x25a) being read only where a control's default value of a kind other than LW_CONSTANT_KIND_UNDECODED was read from it; the undecoded bytes of each section that holds no file are the bytes of its ranges", .needs = &.{ .coverage, .section, .record, .extent, .undecoded_range, .attribute, .constant, .object }, .check = undecodedRanges },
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
