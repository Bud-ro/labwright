const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const c = law.c;
const rows = law.rows;

const flavour_key = 1 << 32;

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
        .{ .key = "type_empty", .count = 93893 },
        .{ .key = "type_numeric", .count = 128779 },
        .{ .key = "type_enum", .count = 17676 },
        .{ .key = "type_string", .count = 82442 },
        .{ .key = "type_array", .count = 42542 },
        .{ .key = "type_cluster", .count = 161907 },
        .{ .key = "type_function", .count = 48818 },
        .{ .key = "type_measure", .count = 1930 },
        .{ .key = "type_refnum", .count = 62845 },
        .{ .key = "type_pointer", .count = 1669 },
        .{ .key = "type_typedef", .count = 38844 },
        .{ .key = "type_poly", .count = 1164 },
        .{ .key = "type_tag", .count = 610 },
        .{ .key = "type_other", .count = 68977 },
    } },
    .{ .name = "labelled_types", .statement = "the number of labelled types of each shape equals the pinned table", .needs = &.{.type}, .check = labelledTypes, .key = .enumeration, .key_enum = "lw_type_shape", .pins = &.{
        .{ .key = "type_empty", .count = 71769 },
        .{ .key = "type_numeric", .count = 89873 },
        .{ .key = "type_enum", .count = 14441 },
        .{ .key = "type_string", .count = 76042 },
        .{ .key = "type_array", .count = 29366 },
        .{ .key = "type_cluster", .count = 73916 },
        .{ .key = "type_measure", .count = 1761 },
        .{ .key = "type_refnum", .count = 51140 },
        .{ .key = "type_pointer", .count = 1 },
        .{ .key = "type_tag", .count = 323 },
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
};
