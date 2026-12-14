const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const c = law.c;

const flavor_key = 1 << 32;

const Code = enum(u8) { i32 = 0x03, boolean_u16 = 0x20, boolean = 0x21, string = 0x30, cluster = 0x50 };

fn codeIs(code: ?u8, want: Code) bool {
    return code == @backingInt(want);
}

const error_cluster_members = 3;

fn heapTypesDecoded(ctx: *Ctx) void {
    for (ctx.rows(.heap_type_list), 0..) |h, i| {
        if (h.form == .other) ctx.fail(.heap_type_list, i, "{d} bytes in no known form", .{h.rest.len});
    }
}

fn filePool(pools: law.Rows(.type_pool)) ?law.types.TypePool {
    for (pools) |p| {
        if (p.grammar == .pool) return p;
    }
    return null;
}

fn heapTypesAtTail(ctx: *Ctx) void {
    const pool = filePool(ctx.rows(.type_pool)) orelse return;
    for (ctx.rows(.heap_type_list), 0..) |h, i| {
        if (h.form != .compact or pool.top_types.count == 0) continue;
        if (@as(u64, h.b) + h.a - 1 != pool.top_types.count) ctx.fail(.heap_type_list, i, "the run of {d} from position {d} ends short of the {d} top-level types", .{ h.a, h.b, pool.top_types.count });
    }
}

fn typeIndicesInPool(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    const words = ctx.rows(.word);
    for (ctx.rows(.type_pool), 0..) |p, pi| {
        const size = p.types.count;
        for (p.top_types.of(words), 0..) |w, k| {
            if (w.value >= size) ctx.fail(.type_pool, pi, "top-level entry {d} names type {d} of {d}", .{ k, w.value, size });
        }
        for (law.num(p.types.first)..p.types.end() + p.nested_count) |i| {
            const t = types[i];
            switch (t.shape) {
                .array, .pointer, .holder, .block_of => if (t.a >= size) ctx.fail(.type, i, "names type {d} of {d}", .{ t.a, size }),
                .cluster, .function, .refnum, .map => for (t.words.of(words), 0..) |w, k| {
                    if (w.value >= size) ctx.fail(.type, i, "word {d} names type {d} of {d}", .{ k, w.value, size });
                },
                else => {},
            }
        }
    }
}

fn poolOf(pools: law.Rows(.type_pool), row: usize) ?law.types.TypePool {
    for (pools) |p| {
        if (law.inRun(row, p.types.first, p.types.count + p.nested_count)) return p;
    }
    return null;
}

fn typedefBasesNested(ctx: *Ctx) void {
    const pools = ctx.rows(.type_pool);
    for (ctx.rows(.type), 0..) |t, i| {
        if (t.shape != .typedef) continue;
        const p = poolOf(pools, i) orelse {
            ctx.fail(.type, i, "a typedef in no pool", .{});
            continue;
        };
        if (!law.inRun(t.b, p.types.end(), p.nested_count)) ctx.fail(.type, i, "its base is row {d}, not a nested row of its pool", .{t.b});
    }
}

fn enumTypesHaveItems(ctx: *Ctx) void {
    for (ctx.rows(.type), 0..) |t, i| {
        if (t.shape == .@"enum" and t.texts.count == 0) ctx.fail(.type, i, "an enum type with no items", .{});
    }
}

fn typeMapPositions(ctx: *Ctx) void {
    const entries = ctx.rows(.type_map_entry);
    const pools = ctx.rows(.type_pool);
    for (ctx.rows(.type_map), 0..) |m, i| {
        if (m.pool == .none) {
            ctx.fail(.type_map, i, "names no pool", .{});
            continue;
        }
        const p = m.pool.at(pools);
        for (m.entries.of(entries), 0..) |e, k| {
            const at: u32 = law.num(m.entries.first) + @as(u32, @intCast(k));
            if (m.form == .indexed) {
                if (e.type_index != m.first_position + k) ctx.fail(.type_map_entry, at, "position {d} where {d} follows", .{ e.type_index, m.first_position + k });
                if (e.type_index == 0 or e.type_index > p.top_types.count) ctx.fail(.type_map_entry, at, "position {d} of {d} top-level types", .{ e.type_index, p.top_types.count });
            } else if (e.type_index >= p.types.count) {
                ctx.fail(.type_map_entry, at, "type {d} of {d}", .{ e.type_index, p.types.count });
            }
        }
    }
}

fn typeCodesCataloged(ctx: *Ctx) void {
    const codes = ctx.rows(.type_code);
    var shapes: [256]?law.types.TypeShape = @splat(null);
    for (ctx.rows(.type), 0..) |t, i| {
        if (shapes[t.code]) |shape| {
            if (shape != t.shape) ctx.fail(.type, i, "code 0x{x} has shape {d}, another of its rows {d}", .{ t.code, t.shape, shape });
        } else shapes[t.code] = t.shape;
        if (!cataloged(codes, t.code)) ctx.count(t.code, 1);
    }
}

fn cataloged(named: anytype, code: u32) bool {
    for (named) |n| {
        if (n.code == code) return true;
    }
    return false;
}

const FamilyException = struct { code: u8, reason: []const u8 };

const families_not_known = [_]FamilyException{
    .{ .code = 0x54, .reason = "timestamps, waveforms and digital data share the code; the flavor, a key of LW_T_MEASURE_FLAVOR, says which" },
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
    .{ .code = 0x51, .reason = "its body is not yet decoded" },
    .{ .code = 0x5e, .reason = "its body is not yet decoded" },
    .{ .code = 0x61, .reason = "its body is not yet decoded" },
    .{ .code = 0xff, .reason = "its body is not yet decoded" },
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
        if (t.family == .other and !listed) ctx.fail(.type_code, i, "code 0x{x} is of no family and is not listed", .{t.code});
        if (listed and t.family != .other) ctx.fail(.type_code, i, "code 0x{x} is listed as of no known family and has family {d}", .{ t.code, t.family });
        if (t.family == .other) ctx.count(t.code, 1);
    }
}

fn typeViewsResolve(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    const views = ctx.rows(.type_view);
    const members = ctx.rows(.type_member);
    if (views.len != types.len) ctx.fail(.type_view, law.none, "{d} views of {d} types", .{ views.len, types.len });
    var next: u32 = 0;
    for (views[0..@min(views.len, types.len)], 0..) |v, i| {
        if (!v.members.first.is(next)) ctx.fail(.type_view, i, "members start at {d}, not {d}", .{ v.members.first, next });
        next = v.members.end();
        const r = v.resolved.get(types) orelse {
            ctx.fail(.type_view, i, "resolved {d} of {d} types", .{ v.resolved, types.len });
            continue;
        };
        var row: u32 = @intCast(i);
        var hops: usize = 0;
        while (types[row].shape == .typedef and types[row].b < types.len and hops < types.len) : (hops += 1) row = types[row].b;
        if (!v.resolved.is(row)) ctx.fail(.type_view, i, "resolved {d}, the chain of bases ends at {d}", .{ v.resolved, row });
        const broken = r.shape == .typedef;
        if (broken and r.b < types.len) ctx.fail(.type_view, i, "resolved {d} is a typedef whose base {d} is a type", .{ v.resolved, r.b });
    }
    if (next != members.len) ctx.fail(.type_member, next, "{d} members after the last view's run", .{members.len - next});
}

fn typeViewRowsInPool(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    const views = ctx.rows(.type_view);
    const members = ctx.rows(.type_member);
    const words = ctx.rows(.word);
    const pools = ctx.rows(.type_pool);
    if (views.len != types.len) return;
    for (views, 0..) |v, i| {
        const r = v.resolved.at(types);
        const pool = poolOf(pools, law.num(v.resolved));
        const expect = struct {
            fn row(p: ?law.types.TypePool, index: u32) law.types.TypeRow {
                const q = p orelse return .none;
                return if (index < q.types.count) .of(law.num(q.types.first) + index) else .none;
            }
        }.row;
        if (r.shape == .array) {
            if (v.element != expect(pool, r.a)) ctx.fail(.type_view, i, "element {d} where its pool names {d}", .{ v.element, expect(pool, r.a) });
        } else if (v.element != .none) ctx.fail(.type_view, i, "element {d} of a type of shape {d}", .{ v.element, r.shape });
        const compound = r.shape == .cluster or r.shape == .function;
        const want: u32 = if (compound) r.words.count else 0;
        if (v.members.count != want) {
            ctx.fail(.type_view, i, "{d} members where its type holds {d}", .{ v.members.count, want });
            continue;
        }
        for (v.members.of(members), r.words.of(words)[0..want], 0..) |m, w, k| {
            if (m.type != expect(pool, w.value)) ctx.fail(.type_member, law.num(v.members.first) + @as(u32, @intCast(k)), "type {d} where its pool names {d}", .{ m.type, expect(pool, w.value) });
        }
    }
}

fn resolvedCode(types: law.Rows(.type), views: law.Rows(.type_view), row: law.types.TypeRow) ?u8 {
    if (row == .none) return null;
    return views[law.num(row)].resolved.at(types).code;
}

fn errorClustersFlagged(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    const views = ctx.rows(.type_view);
    const members = ctx.rows(.type_member);
    if (views.len != types.len) return;
    for (views, 0..) |v, i| {
        const m = v.members.of(members);
        const shaped = codeIs(v.resolved.at(types).code, .cluster) and m.len == error_cluster_members and
            (codeIs(resolvedCode(types, views, m[0].type), .boolean) or codeIs(resolvedCode(types, views, m[0].type), .boolean_u16)) and
            codeIs(resolvedCode(types, views, m[1].type), .i32) and
            codeIs(resolvedCode(types, views, m[2].type), .string);
        const flagged = v.flags.error_cluster;
        if (shaped != flagged) ctx.fail(.type_view, i, "flagged {} where the shape says {}", .{ flagged, shaped });
    }
}

fn typeIndexCounts(ctx: *Ctx) void {
    for (ctx.rows(.type), 0..) |t, i| {
        switch (t.shape) {
            .unit => {
                if (t.words.count % 2 != 0) ctx.fail(.type, i, "a unit type of {d} words", .{t.words.count});
            },
            else => {},
        }
    }
}

fn functionTrailers(ctx: *Ctx) void {
    for (ctx.rows(.type), 0..) |t, i| {
        if (t.shape != .function) continue;
        if (t.c == 0) ctx.fail(.type, i, "a trailer of {d} bytes not read", .{t.rest.len});
    }
}

const auto_ref_kind = 0x07;
const dot_net_kind = 0x18;
const auto_ref_bare = 3;
const auto_ref_entry_words = 5;
const auto_ref_ids = [_][]const u32{ &.{ 1, 4 }, &.{ 1, 2, 4 } };
const assembly_version = ", Version=";

fn autoRefIdsKnown(extra: []const law.types.Word, n: usize) bool {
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
        if (t.shape != .refnum or (t.a != dot_net_kind and t.a != auto_ref_kind)) continue;
        const extra = t.extra_words.of(words);
        if (t.rest.len != 0 or extra.len == 0 or extra[0].value != 1) {
            ctx.fail(.type, i, "{d} bytes left, {d} words read", .{ t.rest.len, extra.len });
            continue;
        }
        if (t.a == dot_net_kind) {
            if (extra.len != 1 or t.texts.count != 1 or std.mem.indexOf(u8, ctx.bytes(t.texts.first.at(texts).text), assembly_version) == null) ctx.fail(.type, i, "{d} words and {d} texts", .{ extra.len, t.texts.count });
            continue;
        }
        const n = (extra.len - auto_ref_bare) / auto_ref_entry_words;
        if (!autoRefIdsKnown(extra, n)) ctx.fail(.type, i, "{d} entries of other first words", .{n});
    }
}

const tag_refnum_kinds = [_]u32{ 0x0e, 0x0f, 0x14, 0x15, 0x1d };
const visa_kind = 0x0e;

fn tagVersions(ctx: *Ctx) void {
    const words = ctx.rows(.word);
    const saves = ctx.rows(.save_record);
    for (ctx.rows(.type), 0..) |t, i| {
        const refnum = t.shape == .refnum and std.mem.indexOfScalar(u32, &tag_refnum_kinds, t.a) != null;
        if (!refnum and t.shape != .tag) continue;
        const texts: u32 = if (!refnum) 0 else if (t.a == visa_kind) 1 else 2;
        if (t.extra_words.count == 0 or t.texts.count != texts or saves.len == 0) {
            ctx.fail(.type, i, "{d} words and {d} texts read", .{ t.extra_words.count, t.texts.count });
            continue;
        }
        const version = words[t.extra_words.end() - 1].value;
        if (version != saves[0].version) ctx.fail(.type, i, "version 0x{x:0>8}, the save record's 0x{x:0>8}", .{ version, saves[0].version });
    }
}

fn refnumKindsCataloged(ctx: *Ctx) void {
    const kinds = ctx.rows(.refnum_kind);
    const flavors = ctx.rows(.measure_flavor);
    for (ctx.rows(.type)) |t| {
        if (t.shape == .refnum and !cataloged(kinds, t.a)) ctx.count(t.a, 1);
        if (t.shape == .measure and !cataloged(flavors, t.a)) ctx.count(flavor_key | @as(u64, t.a), 1);
    }
}

fn typeViewsNameTheirPool(ctx: *Ctx) void {
    const pools = ctx.rows(.type_pool);
    for (ctx.rows(.type_view), 0..) |v, i| {
        if (v.pool == .none) continue;
        const p = v.pool.get(pools);
        if (p == null or !law.inRun(i, p.?.types.first, p.?.types.count + p.?.nested_count)) ctx.fail(.type_view, i, "pool {d} does not hold the type", .{v.pool});
    }
}

pub const laws = [_]law.Law{
    .{ .name = "type_views_name_their_pool", .statement = "the pool a type view names holds its type", .needs = &.{ .type_view, .type_pool }, .check = typeViewsNameTheirPool },
    .{ .name = "heap_types_decoded", .statement = "every DTHP section is in a known form", .expect = .{ .documents = 1, .violations = 1, .reason = "the DTHP of a LabVIEW 7.0 save is in a form not yet decoded" }, .needs = &.{.heap_type_list}, .check = heapTypesDecoded },
    .{ .name = "heap_types_at_tail", .statement = "the compact run of heap types ends at the last top-level type of the file's pool", .expect = .{ .documents = 13, .violations = 13, .reason = "12 GoCommando VIs and VI-File-Explorer.vi keep the heap type run away from the end of the top-level list; why is not yet decoded" }, .needs = &.{ .heap_type_list, .type_pool }, .check = heapTypesAtTail },
    .{ .name = "type_indices_in_pool", .statement = "every type index a pool's types and top-level list hold names a type of that pool", .needs = &.{ .type_pool, .type, .word }, .check = typeIndicesInPool },
    .{ .name = "typedef_bases_nested", .statement = "the base of every typedef is a nested row of its own pool", .needs = &.{ .type_pool, .type }, .check = typedefBasesNested },
    .{ .name = "enum_types_have_items", .statement = "every enum type has items", .needs = &.{.type}, .check = enumTypesHaveItems },
    .{ .name = "type_map_positions", .statement = "every type map entry names a top-level position of its pool, consecutive from the map's first", .needs = &.{ .type_map, .type_map_entry, .type_pool }, .check = typeMapPositions },
    .{ .name = "type_codes_cataloged", .statement = "every row of a type code has the same shape; the codes that occur with no catalog row equal the pinned table", .needs = &.{ .type, .type_code }, .check = typeCodesCataloged, .key = .hex, .pins = &.{} },
    .{ .name = "type_index_counts", .statement = "every unit type holds two words per unit", .needs = &.{.type}, .check = typeIndexCounts },
    .{ .name = "function_trailers", .statement = "the trailer of every function type is read: a flag half-word, a half-word, a flag word of 4 or 2 bytes per parameter and a counted list of bytes, to the end of its body", .needs = &.{.type}, .check = functionTrailers },
    .{ .name = "dot_net_auto_ref_tails", .statement = "every refnum of kind dot_net is read to its end as the word 1 and one counted text that holds ', Version='; every refnum of kind auto_ref is read to its end as the lead byte 1, a count and that many entries of five words, the first words of the entries 1 and 4, or 1, 2 and 4, and two words more", .needs = &.{ .type, .word, .text }, .check = dotNetAutoRefTails },
    .{ .name = "tag_versions", .statement = "every refnum of kind visa, ivi, user_defined, user_defined_tag or user_defined_tag_flattened is read to its name, a count and that many half-words, but for visa a library name, and a word, and every type of the tag shape to a word after its kind; that word equals the version of the save record of its document", .needs = &.{ .type, .word, .save_record }, .check = tagVersions },
    .{ .name = "refnum_kinds_cataloged", .statement = "every refnum kind and measure flavor that occurs is cataloged; the uncataloged ones equal the pinned table", .needs = &.{ .type, .refnum_kind, .measure_flavor }, .check = refnumKindsCataloged, .key = .hex, .pins = &.{
        .{ .key = "0x23", .count = 24 },
        .{ .key = "0x25", .count = 3 },
        .{ .key = "0x26", .count = 1 },
        .{ .key = "0x27", .count = 14 },
    } },
    .{ .name = "type_code_families", .statement = "no cataloged type code is of no family unless it is listed with the reason its family is not known, and no listed code has a family; the codes of no family equal the pinned table", .needs = &.{.type_code}, .finish = typeCodeFamilies, .key = .hex, .pins = &.{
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
    .{ .name = "type_views_resolve", .statement = "there is one type view per type, their members are back to back, and each resolves to the end of its chain of typedef bases, a typedef only where the chain is broken", .needs = &.{ .type, .type_view }, .reads = &.{.type_member}, .check = typeViewsResolve },
    .{ .name = "type_view_rows_in_pool", .statement = "an array's element and the members of a cluster or connector pane are the rows of the resolved type's own pool its type indices name, LW_NONE where they name none, and no other view has either", .needs = &.{ .type, .type_view }, .reads = &.{ .type_member, .word, .type_pool }, .check = typeViewRowsInPool },
    .{ .name = "error_clusters_flagged", .statement = "a view is flagged an error cluster exactly when it resolves to a cluster of three members that resolve to a boolean, a 32-bit signed integer and a string, in that order", .needs = &.{ .type, .type_view }, .reads = &.{.type_member}, .check = errorClustersFlagged },
};
