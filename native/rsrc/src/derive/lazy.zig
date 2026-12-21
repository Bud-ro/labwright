//! Builds a document's derived tables on first request. Each table belongs to a group (`Build`), and a
//! group is built once per document, from any thread, after the groups it reads. Also gives the rows
//! of the catalog tables, and finds a row by its key.

const std = @import("std");
const api = @import("../api.zig");
const schema = @import("../schema.zig");
const catalog_pool = @import("../catalog/pool.zig");
const doc_file = @import("../doc.zig");
const graph = @import("graph.zig");
const cat = @import("../catalog/classes.zig");
const constants_file = @import("constants.zig");
const extents = @import("../container/extents.zig");
const objects_file = @import("objects.zig");
const diagram = @import("diagram.zig");
const coverage = @import("coverage.zig");
const utf8_text = @import("utf8_text.zig");
const encoding = @import("../text/encoding.zig");
const type_view = @import("type_view.zig");
const gpa = doc_file.gpa;
const Doc = doc_file.Doc;
const Once = doc_file.Once;
const Table = api.Table;
const Build = api.table.Build;

pub const Error = doc_file.DeriveError;

pub const Raw = struct {
    ptr: ?*const anyopaque,
    count: u32,

    pub fn asRows(r: Raw, comptime t: Table) []align(doc_file.row_align) const api.Row(t) {
        const p = r.ptr orelse return &.{};
        const many: [*]align(doc_file.row_align) const api.Row(t) = @ptrCast(@alignCast(p));
        return many[0..r.count];
    }

    pub fn asBytes(r: Raw, t: Table) []align(doc_file.row_align) const u8 {
        const p = r.ptr orelse return &.{};
        const many: [*]align(doc_file.row_align) const u8 = @ptrCast(@alignCast(p));
        return many[0 .. @as(usize, r.count) * schema.rowSize(t)];
    }
};

fn computeObjects(d: *Doc) Error!void {
    const result = try objects_file.compute(d);
    errdefer gpa.free(result.packed_texts);
    const label_pool = if (result.pool) |p| doc_file.Pool.create(p) catch |e| {
        gpa.free(result.objects);
        gpa.free(result.references);
        return e;
    } else null;
    errdefer if (label_pool) |p| p.release();
    const objects = doc_file.Block.fromSlice(api.Object, result.objects) catch |e| {
        gpa.free(result.references);
        return e;
    };
    const references = doc_file.Block.fromSlice(api.Reference, result.references) catch |e| {
        objects.release();
        return e;
    };
    d.packed_texts = result.packed_texts;
    @atomicStore(u32, &d.spare_len, result.spare_len, .release);
    @atomicStore(?*doc_file.Pool, &d.label_pool, label_pool, .release);
    d.tables[Table.object.id()] = objects;
    d.tables[Table.reference.id()] = references;
}

fn store(d: *Doc, group: anytype) void {
    const G = @TypeOf(group.*);
    for (G.tables, &group.blocks) |t, *b| {
        std.debug.assert(b.* != null);
        d.tables[t.id()] = b.*;
        b.* = null;
    }
}

fn offer(d: *Doc, comptime b: Build, group: anytype) void {
    const once = d.built.getPtr(b);
    if (!once.claim()) return;
    store(d, group);
    once.finish();
}

fn stored(comptime build: anytype) fn (*Doc) Error!void {
    return struct {
        fn run(d: *Doc) Error!void {
            var group = try build(d);
            store(d, &group);
        }
    }.run;
}

const computeLinks = stored(diagram.links);
const computeTypeViews = stored(type_view.build);
const ctx_released = std.math.maxInt(u32);

fn buildCtx(d: *Doc) Error!void {
    d.ctx = try graph.create(d);
}

const Shared = struct {
    ctx: *graph.Ctx,
    own: bool,

    fn acquire(d: *Doc) Error!Shared {
        while (true) {
            const n = d.ctx_users.load(.acquire);
            if (n == ctx_released) return .{ .ctx = try graph.create(d), .own = true };
            if (d.ctx_users.cmpxchgWeak(n, n + 1, .acq_rel, .monotonic) == null) break;
        }
        d.ctx_once.run(d, buildCtx) catch |e| {
            _ = d.ctx_users.fetchSub(1, .acq_rel);
            return e;
        };
        return .{ .ctx = d.ctx.?, .own = false };
    }

    fn release(s: Shared, d: *Doc, user: Build) void {
        if (s.own) return graph.destroy(s.ctx);
        if (d.ctx_users.fetchSub(1, .acq_rel) != 1) return;
        for ([_]Build{ .texts, .structures, .constants, .graph }) |b| if (b != user and !d.built.getPtrConst(b).isDone()) return;
        if (d.ctx_users.cmpxchgStrong(0, ctx_released, .acq_rel, .monotonic) != null) return;
        if (d.ctx) |c| graph.destroy(c);
        d.ctx = null;
    }
};

fn sharedGroup(comptime build: anytype, comptime user: Build) fn (*Doc) Error!void {
    return struct {
        fn run(d: *Doc) Error!void {
            const s = try Shared.acquire(d);
            defer s.release(d, user);
            var group = try build(s.ctx);
            store(d, &group);
        }
    }.run;
}

const computeTexts = sharedGroup(diagram.textsOf, .texts);
const computeStructures = sharedGroup(diagram.structuresOf, .structures);

fn computeGroups(d: *Doc, reach: diagram.Reach, user: Build) Error!diagram.Result {
    const s = try Shared.acquire(d);
    defer s.release(d, user);
    var result = try diagram.compute(s.ctx, reach);
    errdefer result.release();
    offer(d, .links, &result.links);
    if (user != .summary) offer(d, .summary, &result.summary);
    offer(d, .texts, &result.texts);
    offer(d, .structures, &result.structures);
    if (user != .constants) offer(d, .constants, &result.constants);
    try run(d, .links);
    if (user != .summary and user != .constants) try run(d, .summary);
    try run(d, .texts);
    try run(d, .structures);
    if (user != .constants and user != .summary) try run(d, .constants);
    return result;
}

fn computeSummary(d: *Doc) Error!void {
    var result = try computeGroups(d, .texts, .summary);
    defer result.release();
    store(d, &result.summary);
}

fn computeConstants(d: *Doc) Error!void {
    var result = try computeGroups(d, .texts, .constants);
    defer result.release();
    store(d, &result.constants);
}

fn computeGraph(d: *Doc) Error!void {
    var result = try computeGroups(d, .all, .graph);
    defer result.release();
    store(d, &result.graph);
}

fn computeUtf8(d: *Doc) Error!void {
    var tables = d.tables;
    var result: diagram.Result = .{};
    defer result.release();
    if (!d.built.getPtrConst(.graph).isDone()) {
        result = try computeGroups(d, .texts, .utf8);
        tables = d.tables;
        for (diagram.Graph.tables, result.graph.blocks) |t, b| {
            if (tables[t.id()] == null) tables[t.id()] = b;
        }
    }
    const s = d.get(.summary);
    const e: api.TextEncoding = if (s.len == 0) .windows_1252 else s[0].text_encoding;
    const built = try utf8_text.build(d, &tables, e);
    const block = doc_file.Block.fromSlice(api.Utf8Text, built.rows) catch |err| {
        if (built.pool) |p| gpa.free(p);
        return err;
    };
    if (built.pool) |p| {
        const pool = doc_file.Pool.create(p) catch |err| {
            block.release();
            return err;
        };
        @atomicStore(?*doc_file.Pool, &d.text_pool, pool, .release);
    }
    d.tables[Table.utf8_text.id()] = block;
}

fn computeExtents(d: *Doc) Error!void {
    const list = try extents.extents(d);
    d.tables[Table.extent.id()] = try doc_file.Block.fromSlice(api.Extent, list);
}

fn computeUndecoded(d: *Doc) Error!void {
    try run(d, .extents);
    const read = try readDefaults(d);
    defer gpa.free(read);
    const records = d.get(.record);
    const value_field = comptime schema.fieldIndex(.record, "value").?;
    var out: std.ArrayList(api.UndecodedRange) = .empty;
    defer out.deinit(gpa);
    var section: ?api.Ref(.section) = null;
    for (d.get(.extent)) |e| {
        if (e.table == .section and e.field_index == .none) section = .of(e.row.index());
        const field = e.field_index.value() orelse continue;
        if (e.len == 0) continue;
        const why: api.UndecodedWhy = if (schema.describe(e.table).fields[field].type == .undecoded)
            .field
        else if (e.table == .record and field == value_field and e.row.index() < records.len)
            coverage.unreadWhy(e.row.at(records), read) orelse continue
        else
            continue;
        try out.append(gpa, .{ .at = e.at, .len = e.len, .section = section.?, .table = e.table, .why = why, .row = e.row });
    }
    d.tables[Table.undecoded_range.id()] = try doc_file.Block.fromSlice(api.UndecodedRange, try out.toOwnedSlice(gpa));
}

fn innerCoverage(doc: *const Doc, section: u32) Error!u64 {
    const s = doc.get(.section)[section];
    const inner = doc.inner(s.body.index()) orelse return 0;
    try ensure(inner, .coverage);
    var sum: u64 = 0;
    for (inner.get(.coverage)) |c| sum += c.undecoded;
    return sum;
}

fn readDefaults(d: *Doc) Error![]u32 {
    const any = for (d.get(.record)) |r| {
        if (cat.attributeId(r.id) == .defaultData and r.shape == .bytes) break true;
    } else false;
    if (!any) return gpa.alloc(u32, 0);
    try run(d, .objects);
    const ctx = try graph.create(d);
    defer graph.destroy(ctx);
    return constants_file.readDefaults(ctx);
}

fn computeCoverage(d: *Doc) Error!void {
    const lengths = try extents.bodyLengths(d);
    defer gpa.free(lengths);
    const read = try readDefaults(d);
    defer gpa.free(read);
    d.tables[Table.coverage.id()] = try doc_file.Block.fromSlice(api.Coverage, try coverage.build(d, lengths, read, innerCoverage));
}

fn mut(doc: *const Doc) *Doc {
    return @constCast(doc);
}

fn computeOf(comptime b: Build) fn (*Doc) Error!void {
    return switch (b) {
        .parse => @compileError("the parse builds its tables with the stored tables"),
        .objects => computeObjects,
        .summary => computeSummary,
        .texts => computeTexts,
        .structures => computeStructures,
        .constants => computeConstants,
        .graph => computeGraph,
        .links => computeLinks,
        .type_views => computeTypeViews,
        .utf8 => computeUtf8,
        .coverage => computeCoverage,
        .extents => computeExtents,
        .undecoded => computeUndecoded,
    };
}

fn readsObjects(comptime b: Build) bool {
    return switch (b) {
        .summary, .texts, .structures, .constants, .graph, .utf8 => true,
        .parse, .objects, .links, .type_views, .coverage, .extents, .undecoded => false,
    };
}

fn run(d: *Doc, comptime b: Build) Error!void {
    try d.built.getPtr(b).run(d, computeOf(b));
}

const builds = blk: {
    var out: [Table.count]?Build = undefined;
    for (api.table.tableMetas(api), &out) |m, *o| o.* = m.build;
    break :blk out;
};

fn ensure(doc: *const Doc, t: Table) Error!void {
    const d = mut(doc);
    switch (builds[t.id()] orelse return) {
        .parse => {},
        inline else => |b| {
            if (comptime readsObjects(b)) try run(d, .objects);
            try run(d, b);
        },
    }
}

fn raw(items: anytype) Raw {
    return .{ .ptr = if (items.len == 0) null else items.ptr, .count = @intCast(items.len) };
}

const catalog_rows = blk: {
    var out: [Table.count]Raw = @splat(.{ .ptr = null, .count = 0 });
    for (catalog_pool.sources) |source| out[source[0].id()] = raw(catalog_pool.rows(source[0]));
    break :blk out;
};

pub fn catalogRows(t: Table) Raw {
    return catalog_rows[t.id()];
}

pub fn isCatalog(t: Table) bool {
    return schema.describe(t).layer == .catalog;
}

pub fn table(doc: *const Doc, t: Table) Error!Raw {
    if (isCatalog(t)) return catalogRows(t);
    try ensure(doc, t);
    return held(doc, t);
}

pub fn held(doc: *const Doc, t: Table) Raw {
    const block = doc.tables[t.id()] orelse return .{ .ptr = null, .count = 0 };
    return .{ .ptr = if (block.count == 0) null else block.bytes.ptr, .count = block.count };
}

const max_key_parts = 4;
const word_bits = 32;

const KeyPart = struct { offset: u16, size: u16, span: bool };

fn keyParts(info: *const schema.TableInfo, out: *[max_key_parts]KeyPart) usize {
    var n: usize = 0;
    for (info.fields[0..info.field_count]) |f| {
        if (f.is_key == 0 or f.is_key > max_key_parts) continue;
        out[f.is_key - 1] = .{ .offset = f.offset, .size = f.size, .span = f.type == .span };
        n = @max(n, f.is_key);
    }
    return n;
}

fn partValue(row: [*]const u8, p: KeyPart) u64 {
    const endian = @import("builtin").cpu.arch.endian();
    const at = row + p.offset;
    if (p.span) return @as(u64, std.mem.readInt(u32, at[0..4], endian)) << word_bits | std.mem.readInt(u32, at[4..8], endian);
    return switch (p.size) {
        1 => at[0],
        2 => std.mem.readInt(u16, at[0..2], endian),
        4 => std.mem.readInt(u32, at[0..4], endian),
        else => std.mem.readInt(u64, at[0..8], endian),
    };
}

fn findIn(t: Table, r: Raw, key: u64) ?u32 {
    const p = r.ptr orelse return null;
    const base: [*]const u8 = @ptrCast(p);
    const info = schema.describe(t);
    var parts: [max_key_parts]KeyPart = undefined;
    const n = keyParts(info, &parts);
    if (n == 0) return null;
    for (0..r.count) |k| {
        const row = base + k * info.row_size;
        var v: u64 = 0;
        var shift: u32 = 0;
        for (parts[0..n]) |part| {
            if (shift < @bitSizeOf(u64)) v |= partValue(row, part) << @intCast(shift);
            shift += @as(u32, part.size) * @bitSizeOf(u8);
        }
        if (v == key) return @intCast(k);
    }
    return null;
}

pub fn catalogFind(t: Table, key: u64) ?u32 {
    return findIn(t, catalogRows(t), key);
}

pub fn find(doc: *const Doc, t: Table, key: u64) Error!?u32 {
    return findIn(t, try table(doc, t), key);
}
