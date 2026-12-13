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
const held_shift = 8;
const pattern_shift = 16;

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
                c.LW_TYPE_ARRAY, c.LW_TYPE_POINTER, c.LW_TYPE_HOLDER, c.LW_TYPE_BLOCK_OF => if (t.a >= size) ctx.fail(.type, @intCast(i), "names type {d} of {d}", .{ t.a, size }),
                c.LW_TYPE_CLUSTER, c.LW_TYPE_FUNCTION, c.LW_TYPE_REFNUM, c.LW_TYPE_MAP => for (words[t.words_first..][0..t.words_count], 0..) |w, k| {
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
    .{ .code = 0x60, .reason = "a block of bytes; what data it stands for is not yet decoded" },
    .{ .code = 0x62, .reason = "a void block that holds a refnum type; what data it stands for is not yet decoded" },
    .{ .code = 0x63, .reason = "an aligned block that holds another type; what data it stands for is not yet decoded" },
    .{ .code = 0x64, .reason = "a repeated block that holds another type; what data it stands for is not yet decoded" },
    .{ .code = 0x65, .reason = "an alignment marker that holds a pointer type; what data it stands for is not yet decoded" },
    .{ .code = 0x73, .reason = "a set of the one type it holds; its values are not yet decoded" },
    .{ .code = 0x74, .reason = "a map of the two types it holds; its values are not yet decoded" },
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

fn heldTypeCodes(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    for (ctx.rows(.type_pool)) |p| {
        for (types[p.types_first..][0 .. p.types_count + p.nested_count]) |t| {
            if (t.shape != c.LW_TYPE_HOLDER and t.shape != c.LW_TYPE_BLOCK_OF) continue;
            if (t.a >= p.types_count) continue;
            ctx.count(@as(u64, t.code) << held_shift | types[p.types_first + t.a].code, 1);
        }
    }
}

fn typeIndexCounts(ctx: *Ctx) void {
    for (ctx.rows(.type), 0..) |t, i| {
        switch (t.shape) {
            c.LW_TYPE_MAP => ctx.count(@as(u64, t.code) << held_shift | t.words_count, 1),
            c.LW_TYPE_UNIT => {
                if (t.words_count % 2 != 0) ctx.fail(.type, @intCast(i), "a unit type of {d} words", .{t.words_count});
                ctx.count(@as(u64, t.code) << held_shift | t.words_count / 2, 1);
            },
            else => {},
        }
    }
}

fn functionTrailers(ctx: *Ctx) void {
    for (ctx.rows(.type), 0..) |t, i| {
        if (t.shape != c.LW_TYPE_FUNCTION) continue;
        if (t.c == 0) ctx.fail(.type, @intCast(i), "a trailer of {d} bytes not read", .{t.rest.len});
        ctx.count(t.c, 1);
    }
}

fn functionPatterns(ctx: *Ctx) void {
    for (ctx.rows(.type)) |t| {
        if (t.shape == c.LW_TYPE_FUNCTION and t.c != 0) ctx.count(@as(u64, t.b) << pattern_shift | t.words_count, 1);
    }
}

const ListLength = enum(u64) { empty, one_more_than_parameters, other };

fn listLengthName(v: u64) []const u8 {
    return @tagName(@as(ListLength, @fromBackingInt(v)));
}

fn functionTrailerLists(ctx: *Ctx) void {
    for (ctx.rows(.type)) |t| {
        if (t.shape != c.LW_TYPE_FUNCTION or t.c == 0) continue;
        const bytes = t.extra_count - t.words_count;
        const length: ListLength = if (bytes == 0) .empty else if (bytes == t.words_count + 1) .one_more_than_parameters else .other;
        ctx.count(@backingInt(length), 1);
    }
}

const TailState = enum(u64) { none, read, left };

const refnum_kind_shift = 8;
const control_kind = 0x08;
const value_shift = 32;
const item_ident_at = 2;

fn refnumTails(ctx: *Ctx) void {
    for (ctx.rows(.type)) |t| {
        if (t.shape != c.LW_TYPE_REFNUM) continue;
        const state: TailState = if (t.extra_count != 0) .read else if (t.rest.len == 0) .none else .left;
        ctx.count(@as(u64, t.a) << refnum_kind_shift | @backingInt(state), 1);
    }
}

fn refnumTailValues(ctx: *Ctx) void {
    const words = ctx.rows(.word);
    for (ctx.rows(.type)) |t| {
        if (t.shape != c.LW_TYPE_REFNUM or t.extra_count == 0) continue;
        const extra = words[t.extra_first..][0..t.extra_count];
        const value: u64 = if (std.mem.indexOfScalar(u32, &tag_refnum_kinds, t.a) != null) 0 else if (t.a != control_kind) extra[0].value else if (extra.len > item_ident_at) extra[item_ident_at].value else 0;
        ctx.count(@as(u64, t.a) << value_shift | value, 1);
    }
}

const auto_ref_kind = 0x07;
const dot_net_kind = 0x18;
const auto_ref_bare = 3;
const auto_ref_entry_words = 5;
const auto_ref_ids = [_][]const u32{ &.{ 1, 4 }, &.{ 1, 2, 4 } };
const assembly_version = ", Version=";

fn autoRefIdsKnown(extra: []const rows.Word, n: usize) bool {
    for (auto_ref_ids) |ids| {
        if (ids.len != n) continue;
        for (ids, 0..) |id, k| {
            if (extra[1 + auto_ref_entry_words * k].value != id) break;
        } else return true;
    }
    return false;
}

fn dotNetAutoRefTails(ctx: *Ctx) void {
    const words = ctx.rows(.word);
    const texts = ctx.rows(.text);
    for (ctx.rows(.type), 0..) |t, i| {
        if (t.shape != c.LW_TYPE_REFNUM or (t.a != dot_net_kind and t.a != auto_ref_kind)) continue;
        const extra = words[t.extra_first..][0..t.extra_count];
        if (t.rest.len != 0 or extra.len == 0 or extra[0].value != 1) {
            ctx.fail(.type, @intCast(i), "{d} bytes left, {d} words read", .{ t.rest.len, extra.len });
            continue;
        }
        if (t.a == dot_net_kind) {
            if (extra.len != 1 or t.texts_count != 1 or std.mem.indexOf(u8, ctx.bytes(texts[t.texts_first].text), assembly_version) == null) ctx.fail(.type, @intCast(i), "{d} words and {d} texts", .{ extra.len, t.texts_count });
            ctx.count(@as(u64, t.a) << refnum_kind_shift | t.texts_count, 1);
            continue;
        }
        const n = (extra.len - auto_ref_bare) / auto_ref_entry_words;
        if (!autoRefIdsKnown(extra, n)) ctx.fail(.type, @intCast(i), "{d} entries of other first words", .{n});
        ctx.count(@as(u64, t.a) << refnum_kind_shift | n, 1);
    }
}

const tag_refnum_kinds = [_]u32{ 0x0e, 0x0f, 0x14, 0x15, 0x1d };
const visa_kind = 0x0e;
const code_shift = 16;
const tag_code = 0x37;
const refnum_code = 0x70;

fn tagVersions(ctx: *Ctx) void {
    const words = ctx.rows(.word);
    const saves = ctx.rows(.save_record);
    for (ctx.rows(.type), 0..) |t, i| {
        const refnum = t.shape == c.LW_TYPE_REFNUM and std.mem.indexOfScalar(u32, &tag_refnum_kinds, t.a) != null;
        if (!refnum and t.shape != c.LW_TYPE_TAG) continue;
        const texts: u32 = if (!refnum) 0 else if (t.a == visa_kind) 1 else 2;
        if (t.extra_count == 0 or t.texts_count != texts or saves.len == 0) {
            ctx.fail(.type, @intCast(i), "{d} words and {d} texts read", .{ t.extra_count, t.texts_count });
            continue;
        }
        const version = words[t.extra_first + t.extra_count - 1].value;
        if (version != saves[0].version) ctx.fail(.type, @intCast(i), "version 0x{x:0>8}, the save record's 0x{x:0>8}", .{ version, saves[0].version });
        if (refnum) ctx.count(refnum_code << code_shift | @as(u64, t.a) << refnum_kind_shift | (t.extra_count - 1), 1) else ctx.count(tag_code << code_shift, 1);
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

fn typeViewsNameTheirPool(ctx: *Ctx) void {
    const pools = ctx.rows(.type_pool);
    for (ctx.rows(.type_view), 0..) |v, i| {
        if (v.pool == law.none) continue;
        if (v.pool >= pools.len or !law.inRun(@intCast(i), pools[v.pool].types_first, pools[v.pool].types_count + pools[v.pool].nested_count)) ctx.fail(.type_view, @intCast(i), "pool {d} does not hold the type", .{v.pool});
    }
}

pub const laws = [_]law.Law{
    .{ .name = "type_views_name_their_pool", .statement = "the pool a type view names holds its type", .needs = &.{ .type_view, .type_pool }, .check = typeViewsNameTheirPool },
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
        .{ .key = "type_other", .count = 65 },
        .{ .key = "type_block", .count = 6100 },
        .{ .key = "type_block_of", .count = 57869 },
        .{ .key = "type_holder", .count = 4769 },
        .{ .key = "type_map", .count = 141 },
        .{ .key = "type_unit", .count = 33 },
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
        .{ .key = "type_other", .count = 22 },
        .{ .key = "type_block", .count = 114 },
        .{ .key = "type_block_of", .count = 379 },
        .{ .key = "type_holder", .count = 23 },
        .{ .key = "type_map", .count = 128 },
        .{ .key = "type_unit", .count = 26 },
    } },
    .{ .name = "enum_types_have_items", .statement = "every enum type has items", .needs = &.{.type}, .check = enumTypesHaveItems },
    .{ .name = "empty_compound_types", .statement = "the number of clusters and functions without members, enums without items and arrays without dimensions, by shape, equals the pinned table", .needs = &.{.type}, .check = emptyCompoundTypes, .key = .enumeration, .key_enum = "lw_type_shape", .pins = &.{
        .{ .key = "type_cluster", .count = 281 },
    } },
    .{ .name = "type_map_positions", .statement = "every type map entry names a top-level position of its pool, consecutive from the map's first", .needs = &.{ .type_map, .type_map_entry, .type_pool }, .check = typeMapPositions },
    .{ .name = "type_codes_catalogued", .statement = "every type code that occurs has a catalogue row of the same shape; the uncatalogued codes equal the pinned table", .needs = &.{ .type, .type_code }, .check = typeCodesCatalogued, .key = .hex, .pins = &.{} },
    .{ .name = "held_type_codes", .statement = "the types of shape LW_TYPE_HOLDER or LW_TYPE_BLOCK_OF whose index names a type of their pool, by their code and the code of that type, equal the pinned table", .needs = &.{ .type_pool, .type }, .check = heldTypeCodes, .key = .hex, .pins = &.{
        .{ .key = "0x6270", .count = 4413 },
        .{ .key = "0x6300", .count = 1808 },
        .{ .key = "0x6302", .count = 541 },
        .{ .key = "0x6303", .count = 5353 },
        .{ .key = "0x6304", .count = 27 },
        .{ .key = "0x6305", .count = 108 },
        .{ .key = "0x6306", .count = 87 },
        .{ .key = "0x6307", .count = 1035 },
        .{ .key = "0x6308", .count = 48 },
        .{ .key = "0x6309", .count = 35 },
        .{ .key = "0x630a", .count = 2209 },
        .{ .key = "0x630b", .count = 16 },
        .{ .key = "0x630d", .count = 12 },
        .{ .key = "0x6315", .count = 1 },
        .{ .key = "0x6316", .count = 152 },
        .{ .key = "0x6317", .count = 20 },
        .{ .key = "0x631a", .count = 17 },
        .{ .key = "0x6321", .count = 2882 },
        .{ .key = "0x6330", .count = 3571 },
        .{ .key = "0x6332", .count = 945 },
        .{ .key = "0x6333", .count = 121 },
        .{ .key = "0x6337", .count = 492 },
        .{ .key = "0x6340", .count = 555 },
        .{ .key = "0x6350", .count = 435 },
        .{ .key = "0x6353", .count = 466 },
        .{ .key = "0x6354", .count = 97 },
        .{ .key = "0x6360", .count = 7 },
        .{ .key = "0x6363", .count = 3 },
        .{ .key = "0x6364", .count = 21 },
        .{ .key = "0x6370", .count = 1769 },
        .{ .key = "0x6374", .count = 1 },
        .{ .key = "0x6380", .count = 17 },
        .{ .key = "0x63f0", .count = 1597 },
        .{ .key = "0x63f1", .count = 3453 },
        .{ .key = "0x63f2", .count = 239 },
        .{ .key = "0x6403", .count = 14765 },
        .{ .key = "0x6405", .count = 6215 },
        .{ .key = "0x6450", .count = 7290 },
        .{ .key = "0x6463", .count = 835 },
        .{ .key = "0x6480", .count = 596 },
        .{ .key = "0x6483", .count = 28 },
        .{ .key = "0x6580", .count = 331 },
        .{ .key = "0x7303", .count = 3 },
        .{ .key = "0x7308", .count = 1 },
        .{ .key = "0x7330", .count = 8 },
        .{ .key = "0x7332", .count = 11 },
        .{ .key = "0x7370", .count = 2 },
    } },
    .{ .name = "type_index_counts", .statement = "every unit type holds two words per unit; the maps by code and number of type indices, and the unit types by code and number of units, equal the pinned table", .needs = &.{.type}, .check = typeIndexCounts, .key = .hex, .pins = &.{
        .{ .key = "0x1a01", .count = 13 },
        .{ .key = "0x1a02", .count = 1 },
        .{ .key = "0x1a03", .count = 3 },
        .{ .key = "0x1a04", .count = 15 },
        .{ .key = "0x1b02", .count = 1 },
        .{ .key = "0x7402", .count = 141 },
    } },
    .{ .name = "function_trailers", .statement = "the trailer of every function type is read: a flag half-word, a half-word, a flag word of 4 or 2 bytes per parameter and a counted list of bytes, to the end of its body; the functions by the bytes of their flag words equal the pinned table", .needs = &.{.type}, .check = functionTrailers, .pins = &.{
        .{ .key = "2", .count = 974 },
        .{ .key = "4", .count = 47844 },
    } },
    .{ .name = "function_patterns", .statement = "the functions by the half-word after their trailer's flag half-word and their number of parameters, that half-word in the upper 16 bits, equal the pinned table", .needs = &.{.type}, .check = functionPatterns, .key = .hex, .pins = &.{
        .{ .key = "0x1", .count = 914 },
        .{ .key = "0x80002", .count = 525 },
        .{ .key = "0x100003", .count = 151 },
        .{ .key = "0x120003", .count = 70 },
        .{ .key = "0x180003", .count = 6 },
        .{ .key = "0x190003", .count = 199 },
        .{ .key = "0x200004", .count = 117 },
        .{ .key = "0x220004", .count = 1 },
        .{ .key = "0x280004", .count = 461 },
        .{ .key = "0x300004", .count = 3 },
        .{ .key = "0x310004", .count = 441 },
        .{ .key = "0x380005", .count = 20 },
        .{ .key = "0x3a0005", .count = 29 },
        .{ .key = "0x400005", .count = 12 },
        .{ .key = "0x420005", .count = 18 },
        .{ .key = "0x480006", .count = 5 },
        .{ .key = "0x500006", .count = 422 },
        .{ .key = "0x510006", .count = 1 },
        .{ .key = "0x580007", .count = 113 },
        .{ .key = "0x5a0007", .count = 6 },
        .{ .key = "0x5b0007", .count = 45 },
        .{ .key = "0x600008", .count = 940 },
        .{ .key = "0x610008", .count = 24 },
        .{ .key = "0x680009", .count = 48 },
        .{ .key = "0x6e0009", .count = 1 },
        .{ .key = "0x70000a", .count = 70 },
        .{ .key = "0x78000c", .count = 29534 },
        .{ .key = "0x800006", .count = 2 },
        .{ .key = "0x820006", .count = 3 },
        .{ .key = "0x880007", .count = 3 },
        .{ .key = "0x8a0007", .count = 3 },
        .{ .key = "0x900008", .count = 3 },
        .{ .key = "0x980009", .count = 9 },
        .{ .key = "0x9a0009", .count = 2 },
        .{ .key = "0xa0000a", .count = 463 },
        .{ .key = "0xa1000a", .count = 168 },
        .{ .key = "0xa8000b", .count = 66 },
        .{ .key = "0xb00009", .count = 69 },
        .{ .key = "0xb30009", .count = 3 },
        .{ .key = "0xc00007", .count = 32 },
        .{ .key = "0xc80008", .count = 14 },
        .{ .key = "0xd0000a", .count = 712 },
        .{ .key = "0xe00008", .count = 3 },
        .{ .key = "0xe20008", .count = 1 },
        .{ .key = "0xe8000b", .count = 308 },
        .{ .key = "0xea000b", .count = 87 },
        .{ .key = "0xf00004", .count = 3 },
        .{ .key = "0xf80005", .count = 18 },
        .{ .key = "0xf90005", .count = 53 },
        .{ .key = "0x1000006", .count = 3 },
        .{ .key = "0x1020006", .count = 8 },
        .{ .key = "0x1080010", .count = 3496 },
        .{ .key = "0x1100014", .count = 8693 },
        .{ .key = "0x118001c", .count = 417 },
    } },
    .{ .name = "function_trailer_lists", .statement = "the functions by the length of the byte list that ends their trailer, against their number of parameters, equal the pinned table", .needs = &.{.type}, .check = functionTrailerLists, .key = .named, .key_name = listLengthName, .pins = &.{
        .{ .key = "empty", .count = 40902 },
        .{ .key = "one_more_than_parameters", .count = 7870 },
        .{ .key = "other", .count = 46 },
    } },
    .{ .name = "refnum_tails", .statement = "the refnums by kind, in the upper bits, and by whether nothing follows their client list or class name (0), what follows is read (1) or it is left undecoded (2), equal the pinned table", .needs = &.{.type}, .check = refnumTails, .key = .hex, .pins = &.{
        .{ .key = "0x0", .count = 35 },
        .{ .key = "0x100", .count = 5723 },
        .{ .key = "0x200", .count = 189 },
        .{ .key = "0x400", .count = 1173 },
        .{ .key = "0x500", .count = 108 },
        .{ .key = "0x701", .count = 140 },
        .{ .key = "0x801", .count = 22179 },
        .{ .key = "0x802", .count = 15 },
        .{ .key = "0x900", .count = 163 },
        .{ .key = "0xe01", .count = 241 },
        .{ .key = "0xf01", .count = 200 },
        .{ .key = "0x1000", .count = 5 },
        .{ .key = "0x1100", .count = 604 },
        .{ .key = "0x1200", .count = 1687 },
        .{ .key = "0x1401", .count = 67 },
        .{ .key = "0x1501", .count = 443 },
        .{ .key = "0x1701", .count = 1141 },
        .{ .key = "0x1801", .count = 175 },
        .{ .key = "0x1900", .count = 5094 },
        .{ .key = "0x1902", .count = 2 },
        .{ .key = "0x1b02", .count = 10 },
        .{ .key = "0x1d01", .count = 212 },
        .{ .key = "0x1e00", .count = 10094 },
        .{ .key = "0x1e01", .count = 10174 },
        .{ .key = "0x1e02", .count = 3 },
        .{ .key = "0x2000", .count = 14 },
        .{ .key = "0x2001", .count = 2698 },
        .{ .key = "0x2100", .count = 61 },
        .{ .key = "0x2200", .count = 153 },
        .{ .key = "0x2300", .count = 24 },
        .{ .key = "0x2500", .count = 3 },
        .{ .key = "0x2600", .count = 1 },
        .{ .key = "0x2702", .count = 14 },
    } },
    .{ .name = "refnum_tail_values", .statement = "the refnums whose tail is read, by kind, in the upper 32 bits, and by the first word read for a class instance, data value reference, event registration, dot_net or auto_ref refnum, or for a control the four characters that name its item, 0 for none and for a tag refnum, equal the pinned table", .needs = &.{ .type, .word }, .check = refnumTailValues, .key = .hex, .pins = &.{
        .{ .key = "0x700000001", .count = 140 },
        .{ .key = "0x800000000", .count = 22160 },
        .{ .key = "0x84c565843", .count = 19 },
        .{ .key = "0xe00000000", .count = 241 },
        .{ .key = "0xf00000000", .count = 200 },
        .{ .key = "0x1400000000", .count = 67 },
        .{ .key = "0x1500000000", .count = 443 },
        .{ .key = "0x1700000000", .count = 1141 },
        .{ .key = "0x1800000001", .count = 175 },
        .{ .key = "0x1d00000000", .count = 212 },
        .{ .key = "0x1e00000000", .count = 10174 },
        .{ .key = "0x2000000000", .count = 2697 },
        .{ .key = "0x2000000001", .count = 1 },
    } },
    .{ .name = "dot_net_auto_ref_tails", .statement = "every refnum of kind dot_net is read to its end as the word 1 and one counted text that holds ', Version='; every refnum of kind auto_ref is read to its end as the lead byte 1, a count and that many entries of five words, the first words of the entries 1 and 4, or 1, 2 and 4, and two words more; those refnums by kind, in the upper bits, and by their number of texts or entries equal the pinned table", .needs = &.{ .type, .word, .text }, .check = dotNetAutoRefTails, .key = .hex, .pins = &.{
        .{ .key = "0x702", .count = 81 },
        .{ .key = "0x703", .count = 59 },
        .{ .key = "0x1801", .count = 175 },
    } },
    .{ .name = "tag_versions", .statement = "every refnum of kind visa, ivi, user_defined, user_defined_tag or user_defined_tag_flattened is read to its name, a count and that many half-words, but for visa a library name, and a word, and every type of the tag shape to a word after its kind; that word equals the version of the save record of its document; the refnums by code, kind and number of half-words, and the tag types by code, equal the pinned table", .needs = &.{ .type, .word, .save_record }, .check = tagVersions, .key = .hex, .pins = &.{
        .{ .key = "0x370000", .count = 616 },
        .{ .key = "0x700e00", .count = 107 },
        .{ .key = "0x700e01", .count = 134 },
        .{ .key = "0x700f00", .count = 108 },
        .{ .key = "0x700f01", .count = 92 },
        .{ .key = "0x701400", .count = 67 },
        .{ .key = "0x701500", .count = 129 },
        .{ .key = "0x701501", .count = 314 },
        .{ .key = "0x701d00", .count = 55 },
        .{ .key = "0x701d01", .count = 157 },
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
        .{ .key = "0x73", .count = 1 },
        .{ .key = "0x74", .count = 1 },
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
