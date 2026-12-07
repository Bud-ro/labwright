const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const c = law.c;
const rows = law.rows;

const flavour_key = 1 << 32;

const Code = enum(u8) { i32 = 0x03, boolean_u16 = 0x20, boolean = 0x21, string = 0x30, cluster = 0x50 };

fn codeIs(code: ?u8, want: Code) bool {
    return code == @backingInt(want);
}

const error_cluster_members = 3;

fn heapTypesDecoded(ctx: *Ctx) void {
    for (ctx.rows(.heap_types), 0..) |h, i| {
        if (h.form == c.LW_HEAP_TYPES_OTHER) ctx.fail(.heap_types, @intCast(i), "{d} bytes in no known form", .{h.rest.len});
    }
}

fn filePool(pools: law.Rows(.type_pool)) ?rows.TypePool {
    for (pools) |p| {
        if (p.grammar == c.LW_GRAMMAR_POOL) return p;
    }
    return null;
}

fn heapTypesAtTail(ctx: *Ctx) void {
    const pool = filePool(ctx.rows(.type_pool)) orelse return;
    for (ctx.rows(.heap_types), 0..) |h, i| {
        if (h.form != c.LW_HEAP_TYPES_COMPACT or pool.top_count == 0) continue;
        if (@as(u64, h.b) + h.a - 1 != pool.top_count) ctx.fail(.heap_types, @intCast(i), "the run of {d} from position {d} ends short of the {d} top-level types", .{ h.a, h.b, pool.top_count });
    }
}

fn typeIndicesInPool(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    const words = ctx.rows(.word);
    for (ctx.rows(.type_pool), 0..) |p, pi| {
        const size = p.types_count;
        for (words[p.top_first..][0..p.top_count], 0..) |w, k| {
            if (w.value >= size) ctx.fail(.type_pool, @intCast(pi), "top-level entry {d} names type {d} of {d}", .{ k, w.value, size });
        }
        for (p.types_first..p.types_first + size + p.nested_count) |i| {
            const t = types[i];
            switch (t.shape) {
                c.LW_TYPE_ARRAY, c.LW_TYPE_POINTER => if (t.a >= size) ctx.fail(.type, @intCast(i), "names type {d} of {d}", .{ t.a, size }),
                c.LW_TYPE_CLUSTER, c.LW_TYPE_FUNCTION, c.LW_TYPE_REFNUM => for (words[t.words_first..][0..t.words_count], 0..) |w, k| {
                    if (w.value >= size) ctx.fail(.type, @intCast(i), "word {d} names type {d} of {d}", .{ k, w.value, size });
                },
                else => {},
            }
        }
    }
}

fn poolOf(pools: law.Rows(.type_pool), row: usize) ?rows.TypePool {
    for (pools) |p| {
        if (law.inRun(@intCast(row), p.types_first, p.types_count + p.nested_count)) return p;
    }
    return null;
}

fn typedefBasesNested(ctx: *Ctx) void {
    const pools = ctx.rows(.type_pool);
    for (ctx.rows(.type), 0..) |t, i| {
        if (t.shape != c.LW_TYPE_TYPEDEF) continue;
        const p = poolOf(pools, i) orelse {
            ctx.fail(.type, @intCast(i), "a typedef in no pool", .{});
            continue;
        };
        if (!law.inRun(t.b, p.types_first + p.types_count, p.nested_count)) ctx.fail(.type, @intCast(i), "its base is row {d}, not a nested row of its pool", .{t.b});
    }
}

fn typeShapes(ctx: *Ctx) void {
    for (ctx.rows(.type)) |t| ctx.count(t.shape, 1);
}

fn labelledTypes(ctx: *Ctx) void {
    for (ctx.rows(.type)) |t| {
        if (t.has_label != 0) ctx.count(t.shape, 1);
    }
}

fn enumTypesHaveItems(ctx: *Ctx) void {
    for (ctx.rows(.type), 0..) |t, i| {
        if (t.shape == c.LW_TYPE_ENUM and t.texts_count == 0) ctx.fail(.type, @intCast(i), "an enum type with no items", .{});
    }
}

fn emptyCompoundTypes(ctx: *Ctx) void {
    for (ctx.rows(.type)) |t| {
        const empty = switch (t.shape) {
            c.LW_TYPE_CLUSTER, c.LW_TYPE_FUNCTION => t.words_count == 0,
            c.LW_TYPE_ENUM => t.texts_count == 0,
            c.LW_TYPE_ARRAY => t.words_count == 0,
            else => false,
        };
        if (empty) ctx.count(t.shape, 1);
    }
}

fn typeMapPositions(ctx: *Ctx) void {
    const entries = ctx.rows(.type_map_entry);
    const pools = ctx.rows(.type_pool);
    for (ctx.rows(.type_map), 0..) |m, i| {
        if (m.pool == law.none) {
            ctx.fail(.type_map, @intCast(i), "names no pool", .{});
            continue;
        }
        const p = pools[m.pool];
        for (entries[m.entries_first..][0..m.entries_count], 0..) |e, k| {
            const at: u32 = @intCast(m.entries_first + k);
            if (m.form == c.LW_TYPE_MAP_INDEXED) {
                if (e.type != m.first + k) ctx.fail(.type_map_entry, at, "position {d} where {d} follows", .{ e.type, m.first + k });
                if (e.type == 0 or e.type > p.top_count) ctx.fail(.type_map_entry, at, "position {d} of {d} top-level types", .{ e.type, p.top_count });
            } else if (e.type >= p.types_count) {
                ctx.fail(.type_map_entry, at, "type {d} of {d}", .{ e.type, p.types_count });
            }
        }
    }
}

fn typeCodesCatalogued(ctx: *Ctx) void {
    const codes = ctx.rows(.type_code);
    for (ctx.rows(.type), 0..) |t, i| {
        const found = for (codes) |code| {
            if (code.code == t.code) break code;
        } else null;
        const code = found orelse {
            ctx.count(t.code, 1);
            continue;
        };
        if (code.shape != t.shape) ctx.fail(.type, @intCast(i), "code 0x{x} has shape {d}, its catalogue row {d}", .{ t.code, t.shape, code.shape });
    }
}

fn catalogued(named: law.Rows(.refnum_kind), code: u32) bool {
    for (named) |n| {
        if (n.code == code) return true;
    }
    return false;
}

const FamilyException = struct { code: u8, reason: []const u8 };

const families_not_known = [_]FamilyException{
    .{ .code = 0x54, .reason = "timestamps, waveforms and digital data share the code; the flavour, a key of LW_T_MEASURE_FLAVOUR, says which" },
    .{ .code = 0x80, .reason = "a pointer of no stated target; what data it stands for is not yet decoded" },
    .{ .code = 0x83, .reason = "a pointer to a type of the pool; what data it stands for is not yet decoded" },
    .{ .code = 0xf2, .reason = "a polymorphic VI's selector; what data it stands for is not yet decoded" },
};

fn familyException(code: u8) ?FamilyException {
    for (families_not_known) |e| {
        if (e.code == code) return e;
    }
    return null;
}

fn typeCodeFamilies(ctx: *Ctx) void {
    for (ctx.rows(.type_code), 0..) |t, i| {
        const listed = familyException(t.code) != null;
        if (t.family == c.LW_FAMILY_OTHER and t.shape != c.LW_TYPE_OTHER and !listed) ctx.fail(.type_code, @intCast(i), "code 0x{x} of shape {d} is of no family and is not listed", .{ t.code, t.shape });
        if (listed and t.family != c.LW_FAMILY_OTHER) ctx.fail(.type_code, @intCast(i), "code 0x{x} is listed as of no known family and has family {d}", .{ t.code, t.family });
        if (t.family == c.LW_FAMILY_OTHER) ctx.count(t.code, 1);
    }
}

const ViewState = enum(u64) { own, through_typedef, broken_chain };

fn viewStateName(v: u64) []const u8 {
    return @tagName(@as(ViewState, @fromBackingInt(v)));
}

fn typeViewsResolve(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    const views = ctx.rows(.type_view);
    const members = ctx.rows(.type_member);
    if (views.len != types.len) ctx.fail(.type_view, law.none, "{d} views of {d} types", .{ views.len, types.len });
    var next: u32 = 0;
    for (views[0..@min(views.len, types.len)], 0..) |v, i| {
        if (v.members_first != next) ctx.fail(.type_view, @intCast(i), "members start at {d}, not {d}", .{ v.members_first, next });
        next = v.members_first + v.members_count;
        if (v.resolved >= types.len) {
            ctx.fail(.type_view, @intCast(i), "resolved {d} of {d} types", .{ v.resolved, types.len });
            continue;
        }
        var row: u32 = @intCast(i);
        var hops: usize = 0;
        while (types[row].shape == c.LW_TYPE_TYPEDEF and types[row].b < types.len and hops < types.len) : (hops += 1) row = types[row].b;
        if (row != v.resolved) ctx.fail(.type_view, @intCast(i), "resolved {d}, the chain of bases ends at {d}", .{ v.resolved, row });
        const r = types[v.resolved];
        const broken = r.shape == c.LW_TYPE_TYPEDEF;
        if (broken and r.b < types.len) ctx.fail(.type_view, @intCast(i), "resolved {d} is a typedef whose base {d} is a type", .{ v.resolved, r.b });
        ctx.count(@backingInt(if (broken) ViewState.broken_chain else if (v.resolved == i) ViewState.own else ViewState.through_typedef), 1);
    }
    if (next != members.len) ctx.fail(.type_member, next, "{d} members after the last view's run", .{members.len - next});
}

const ViewRow = enum(u64) { element, element_none, member, member_none };

fn viewRowName(v: u64) []const u8 {
    return @tagName(@as(ViewRow, @fromBackingInt(v)));
}

fn typeViewRowsInPool(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    const views = ctx.rows(.type_view);
    const members = ctx.rows(.type_member);
    const words = ctx.rows(.word);
    const pools = ctx.rows(.type_pool);
    if (views.len != types.len) return;
    for (views, 0..) |v, i| {
        const r = types[v.resolved];
        const pool = poolOf(pools, v.resolved);
        const expect = struct {
            fn row(p: ?rows.TypePool, index: u32) u32 {
                const q = p orelse return law.none;
                return if (index < q.types_count) q.types_first + index else law.none;
            }
        }.row;
        if (r.shape == c.LW_TYPE_ARRAY) {
            if (v.element != expect(pool, r.a)) ctx.fail(.type_view, @intCast(i), "element {d} where its pool names {d}", .{ v.element, expect(pool, r.a) });
            ctx.count(@backingInt(if (v.element == law.none) ViewRow.element_none else ViewRow.element), 1);
        } else if (v.element != law.none) ctx.fail(.type_view, @intCast(i), "element {d} of a type of shape {d}", .{ v.element, r.shape });
        const compound = r.shape == c.LW_TYPE_CLUSTER or r.shape == c.LW_TYPE_FUNCTION;
        const want: u32 = if (compound) r.words_count else 0;
        if (v.members_count != want) {
            ctx.fail(.type_view, @intCast(i), "{d} members where its type holds {d}", .{ v.members_count, want });
            continue;
        }
        for (members[v.members_first..][0..v.members_count], words[r.words_first..][0..want], 0..) |m, w, k| {
            if (m.type != expect(pool, w.value)) ctx.fail(.type_member, @intCast(v.members_first + k), "type {d} where its pool names {d}", .{ m.type, expect(pool, w.value) });
            ctx.count(@backingInt(if (m.type == law.none) ViewRow.member_none else ViewRow.member), 1);
        }
    }
}

fn resolvedCode(types: law.Rows(.type), views: law.Rows(.type_view), row: u32) ?u8 {
    if (row == law.none) return null;
    return types[views[row].resolved].code;
}

fn errorClustersFlagged(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    const views = ctx.rows(.type_view);
    const members = ctx.rows(.type_member);
    if (views.len != types.len) return;
    for (views, 0..) |v, i| {
        const m = members[v.members_first..][0..v.members_count];
        const shaped = codeIs(types[v.resolved].code, .cluster) and m.len == error_cluster_members and
            (codeIs(resolvedCode(types, views, m[0].type), .boolean) or codeIs(resolvedCode(types, views, m[0].type), .boolean_u16)) and
            codeIs(resolvedCode(types, views, m[1].type), .i32) and
            codeIs(resolvedCode(types, views, m[2].type), .string);
        const flagged = v.flags & c.LW_TYPE_VIEW_ERROR_CLUSTER != 0;
        if (shaped != flagged) ctx.fail(.type_view, @intCast(i), "flagged {} where the shape says {}", .{ flagged, shaped });
        if (flagged) ctx.count(0, 1);
    }
}

fn refnumKindsCatalogued(ctx: *Ctx) void {
    const kinds = ctx.rows(.refnum_kind);
    const flavours = ctx.rows(.measure_flavour);
    for (ctx.rows(.type)) |t| {
        if (t.shape == c.LW_TYPE_REFNUM and !catalogued(kinds, t.a)) ctx.count(t.a, 1);
        if (t.shape == c.LW_TYPE_MEASURE and !catalogued(flavours, t.a)) ctx.count(flavour_key | @as(u64, t.a), 1);
    }
}

pub const laws = [_]law.Law{
    .{ .name = "heap_types_decoded", .statement = "every DTHP section is in a known form", .expect = .{ .documents = 1, .violations = 1, .reason = "the DTHP of a LabVIEW 7.0 save is in a form not yet decoded" }, .needs = &.{.heap_types}, .check = heapTypesDecoded },
    .{ .name = "heap_types_at_tail", .statement = "the compact run of heap types ends at the last top-level type of the file's pool", .expect = .{ .documents = 13, .violations = 13, .reason = "12 GoCommando VIs and VI-File-Explorer.vi keep the heap type run away from the end of the top-level list; why is not yet decoded" }, .needs = &.{ .heap_types, .type_pool }, .check = heapTypesAtTail },
    .{ .name = "type_indices_in_pool", .statement = "every type index a pool's types and top-level list hold names a type of that pool", .needs = &.{ .type_pool, .type, .word }, .check = typeIndicesInPool },
    .{ .name = "typedef_bases_nested", .statement = "the base of every typedef is a nested row of its own pool", .needs = &.{ .type_pool, .type }, .check = typedefBasesNested },
    .{ .name = "type_shapes", .statement = "the number of types of each shape equals the pinned table", .needs = &.{.type}, .check = typeShapes, .key = .enumeration, .key_enum = "lw_type_shape", .pins = &.{
        .{ .key = "type_empty", .count = 100962 },
        .{ .key = "type_numeric", .count = 129362 },
        .{ .key = "type_enum", .count = 17676 },
        .{ .key = "type_string", .count = 98232 },
        .{ .key = "type_array", .count = 44060 },
        .{ .key = "type_cluster", .count = 161913 },
        .{ .key = "type_function", .count = 48818 },
        .{ .key = "type_measure", .count = 1930 },
        .{ .key = "type_refnum", .count = 62845 },
        .{ .key = "type_pointer", .count = 1669 },
        .{ .key = "type_typedef", .count = 38846 },
        .{ .key = "type_poly", .count = 1164 },
        .{ .key = "type_tag", .count = 616 },
        .{ .key = "type_other", .count = 68977 },
    } },
    .{ .name = "labelled_types", .statement = "the number of labelled types of each shape equals the pinned table", .needs = &.{.type}, .check = labelledTypes, .key = .enumeration, .key_enum = "lw_type_shape", .pins = &.{
        .{ .key = "type_empty", .count = 72224 },
        .{ .key = "type_numeric", .count = 89902 },
        .{ .key = "type_enum", .count = 14441 },
        .{ .key = "type_string", .count = 81516 },
        .{ .key = "type_array", .count = 29385 },
        .{ .key = "type_cluster", .count = 73922 },
        .{ .key = "type_measure", .count = 1761 },
        .{ .key = "type_refnum", .count = 51140 },
        .{ .key = "type_pointer", .count = 1 },
        .{ .key = "type_tag", .count = 329 },
        .{ .key = "type_other", .count = 692 },
    } },
    .{ .name = "enum_types_have_items", .statement = "every enum type has items", .needs = &.{.type}, .check = enumTypesHaveItems },
    .{ .name = "empty_compound_types", .statement = "the number of clusters and functions without members, enums without items and arrays without dimensions, by shape, equals the pinned table", .needs = &.{.type}, .check = emptyCompoundTypes, .key = .enumeration, .key_enum = "lw_type_shape", .pins = &.{
        .{ .key = "type_cluster", .count = 281 },
    } },
    .{ .name = "type_map_positions", .statement = "every type map entry names a top-level position of its pool, consecutive from the map's first", .needs = &.{ .type_map, .type_map_entry, .type_pool }, .check = typeMapPositions },
    .{ .name = "type_codes_catalogued", .statement = "every type code that occurs has a catalogue row of the same shape; the uncatalogued codes equal the pinned table", .needs = &.{ .type, .type_code }, .check = typeCodesCatalogued, .key = .hex, .pins = &.{
        .{ .key = "0x73", .count = 25 },
        .{ .key = "0x74", .count = 141 },
    } },
    .{ .name = "refnum_kinds_catalogued", .statement = "every refnum kind and measure flavour that occurs is catalogued; the uncatalogued ones equal the pinned table", .needs = &.{ .type, .refnum_kind, .measure_flavour }, .check = refnumKindsCatalogued, .key = .hex, .pins = &.{
        .{ .key = "0x23", .count = 24 },
        .{ .key = "0x25", .count = 3 },
        .{ .key = "0x26", .count = 1 },
        .{ .key = "0x27", .count = 14 },
    } },
    .{ .name = "type_code_families", .statement = "no catalogued type code of a known shape is of no family unless it is listed with the reason its family is not known, and no listed code has a family; the codes of no family equal the pinned table", .needs = &.{.type_code}, .finish = typeCodeFamilies, .key = .hex, .pins = &.{
        .{ .key = "0x51", .count = 1 },
        .{ .key = "0x54", .count = 1 },
        .{ .key = "0x5e", .count = 1 },
        .{ .key = "0x60", .count = 1 },
        .{ .key = "0x61", .count = 1 },
        .{ .key = "0x62", .count = 1 },
        .{ .key = "0x63", .count = 1 },
        .{ .key = "0x64", .count = 1 },
        .{ .key = "0x65", .count = 1 },
        .{ .key = "0x80", .count = 1 },
        .{ .key = "0x83", .count = 1 },
        .{ .key = "0xf2", .count = 1 },
        .{ .key = "0xff", .count = 1 },
    } },
    .{ .name = "type_views_resolve", .statement = "there is one type view per type, their members are back to back, and each resolves to the end of its chain of typedef bases, a typedef only where the chain is broken; the views by how they resolve equal the pinned table", .needs = &.{ .type, .type_view }, .reads = &.{.type_member}, .check = typeViewsResolve, .key = .named, .key_name = viewStateName, .pins = &.{
        .{ .key = "own", .count = 738224 },
        .{ .key = "through_typedef", .count = 38846 },
    } },
    .{ .name = "type_view_rows_in_pool", .statement = "an array's element and the members of a cluster or connector pane are the rows of the resolved type's own pool its type indices name, LW_NONE where they name none, and no other view has either; the elements and members by whether they name a row equal the pinned table", .needs = &.{ .type, .type_view }, .reads = &.{ .type_member, .word, .type_pool }, .check = typeViewRowsInPool, .key = .named, .key_name = viewRowName, .pins = &.{
        .{ .key = "element", .count = 44296 },
        .{ .key = "member", .count = 1552458 },
    } },
    .{ .name = "error_clusters_flagged", .statement = "a view is flagged an error cluster exactly when it resolves to a cluster of three members that resolve to a boolean, a 32-bit signed integer and a string, in that order; the flagged views equal the pinned count", .needs = &.{ .type, .type_view }, .reads = &.{.type_member}, .check = errorClustersFlagged, .key = .hex, .pins = &.{
        .{ .key = "0x0", .count = 28623 },
    } },
};
