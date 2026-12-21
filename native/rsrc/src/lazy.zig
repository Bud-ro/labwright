const std = @import("std");
const rows = @import("rows.zig");
const api = @import("api.zig");
const catalog = @import("catalogue.zig");
const heap_catalog = @import("heap_catalogue.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const constants_file = @import("constants.zig");
const emit = @import("emit.zig");
const derived = @import("derived.zig");
const diagram = @import("diagram.zig");
const primitives = @import("primitives.zig");
const summary = @import("summary.zig");
const utf8 = @import("utf8.zig");
const encoding = @import("encoding.zig");
const type_view = @import("type_view.zig");
const gpa = doc_file.gpa;
const Doc = doc_file.Doc;
const Once = doc_file.Once;
const Table = rows.Table;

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
        return many[0 .. @as(usize, r.count) * rows.rowSize(t)];
    }
};

fn computeObjects(d: *Doc) Error!void {
    const result = try derived.compute(d);
    errdefer gpa.free(result.packed_texts);
    const label_pool = if (result.pool) |p| doc_file.Pool.create(p) catch |e| {
        gpa.free(result.objects);
        gpa.free(result.references);
        return e;
    } else null;
    errdefer if (label_pool) |p| p.release();
    const objects = doc_file.Block.fromSlice(rows.Object, result.objects) catch |e| {
        gpa.free(result.references);
        return e;
    };
    const references = doc_file.Block.fromSlice(rows.Reference, result.references) catch |e| {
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
        d.tables[t.id()] = b.*;
        b.* = null;
    }
}

fn offer(d: *Doc, once: *Once, group: anytype) void {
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

const CtxUser = enum { texts, structures, constants, graph, summary, other };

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

    fn release(s: Shared, d: *Doc, user: CtxUser) void {
        if (s.own) return graph.destroy(s.ctx);
        if (d.ctx_users.fetchSub(1, .acq_rel) != 1) return;
        const onces = [_]struct { CtxUser, *const Once }{ .{ .texts, &d.texts_once }, .{ .structures, &d.structures_once }, .{ .constants, &d.constants_once }, .{ .graph, &d.graph_once } };
        for (onces) |o| if (o[0] != user and !o[1].isDone()) return;
        if (d.ctx_users.cmpxchgStrong(0, ctx_released, .acq_rel, .monotonic) != null) return;
        if (d.ctx) |c| graph.destroy(c);
        d.ctx = null;
    }
};

fn sharedGroup(comptime build: anytype, comptime user: CtxUser) fn (*Doc) Error!void {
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

fn computeGroups(d: *Doc, reach: diagram.Reach, user: CtxUser) Error!diagram.Result {
    const s = try Shared.acquire(d);
    defer s.release(d, user);
    var result = try diagram.compute(s.ctx, reach);
    errdefer result.release();
    offer(d, &d.links_once, &result.links);
    if (user != .summary) offer(d, &d.summary_once, &result.summary);
    offer(d, &d.texts_once, &result.texts);
    offer(d, &d.structures_once, &result.structures);
    if (user != .constants) offer(d, &d.constants_once, &result.constants);
    try d.links_once.run(d, computeLinks);
    if (user != .summary and user != .constants) try d.summary_once.run(d, computeSummary);
    try d.texts_once.run(d, computeTexts);
    try d.structures_once.run(d, computeStructures);
    if (user != .constants and user != .summary) try d.constants_once.run(d, computeConstants);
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
    if (!d.graph_once.isDone()) {
        result = try computeGroups(d, .texts, .other);
        tables = d.tables;
        for (diagram.Graph.tables, result.graph.blocks) |t, b| {
            if (tables[t.id()] == null) tables[t.id()] = b;
        }
    }
    const s = d.get(.summary);
    const e: encoding.Encoding = if (s.len == 0) .windows_1252 else @fromBackingInt(s[0].text_encoding);
    const built = try utf8.build(d, &tables, e);
    const block = doc_file.Block.fromSlice(rows.Utf8Text, built.rows) catch |err| {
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

const primitive_terminals = blk: {
    @setEvalBranchQuota(10_000_000);
    var out: [primitives.offsets.len]api.PrimitiveTerminal = undefined;
    for (primitives.offsets, &out) |o, *t| {
        const by_class = o.key < 0;
        t.* = .{ .id = @intCast(if (by_class) -o.key else o.key), .terminal_index = o.terminal, .by_class = .{ .set = by_class }, .size = .{ .width = o.width, .height = o.height }, .offset = .{ .x = o.dx, .y = o.dy } };
    }
    std.mem.sort(api.PrimitiveTerminal, &out, {}, primitiveTerminalBefore);
    break :blk out;
};

fn primitiveTerminalBefore(_: void, a: api.PrimitiveTerminal, b: api.PrimitiveTerminal) bool {
    const ka = .{ a.id, @intFromBool(a.by_class.set), a.terminal_index, a.size.width, a.size.height };
    const kb = .{ b.id, @intFromBool(b.by_class.set), b.terminal_index, b.size.width, b.size.height };
    inline for (ka, kb) |x, y| if (x != y) return x < y;
    return false;
}

fn computeExtents(d: *Doc) Error!void {
    const list = try emit.extents(d);
    d.tables[Table.extent.id()] = try doc_file.Block.fromSlice(rows.Extent, list);
}

fn computeUndecoded(d: *Doc) Error!void {
    try d.extents_once.run(d, computeExtents);
    const read = try readDefaults(d);
    defer gpa.free(read);
    const records = d.get(.record);
    const value_field = comptime rows.fieldIndex(.record, "value");
    var out: std.ArrayList(rows.UndecodedRange) = .empty;
    defer out.deinit(gpa);
    var section: u32 = rows.none;
    for (d.get(.extent)) |e| {
        if (e.table == Table.section.id() and e.field_index == rows.no_field) section = e.row;
        if (e.field_index == rows.no_field or e.len == 0) continue;
        const info = rows.lw_describe(e.table) orelse continue;
        const why: ?summary.UndecodedWhy = if (info.fields[e.field_index].type == @backingInt(rows.FieldType.undecoded))
            .field
        else if (e.table == Table.record.id() and e.field_index == value_field and e.row < records.len)
            summary.unreadWhy(records[e.row], read)
        else
            null;
        try out.append(gpa, .{ .at = e.at, .len = e.len, .section = section, .table = e.table, .why = @backingInt(why orelse continue), .row = e.row });
    }
    d.tables[Table.undecoded_range.id()] = try doc_file.Block.fromSlice(rows.UndecodedRange, try out.toOwnedSlice(gpa));
}

fn innerCoverage(doc: *const Doc, section: u32) Error!u64 {
    const s = doc.get(.section)[section];
    const inner = doc.inner(s.body) orelse return 0;
    try ensure(inner, .coverage);
    var sum: u64 = 0;
    for (inner.get(.coverage)) |c| sum += c.undecoded;
    return sum;
}

fn readDefaults(d: *Doc) Error![]u32 {
    const any = for (d.get(.record)) |r| {
        if (r.id == graph.attr.default_data and r.shape == @backingInt(rows.Shape.bytes)) break true;
    } else false;
    if (!any) return gpa.alloc(u32, 0);
    try d.objects_once.run(d, computeObjects);
    const ctx = try graph.create(d);
    defer graph.destroy(ctx);
    return constants_file.readDefaults(ctx);
}

fn computeCoverage(d: *Doc) Error!void {
    const lengths = try emit.bodyLengths(d);
    defer gpa.free(lengths);
    const read = try readDefaults(d);
    defer gpa.free(read);
    d.tables[Table.coverage.id()] = try doc_file.Block.fromSlice(rows.Coverage, try summary.coverage(d, lengths, read, innerCoverage));
}

fn mut(doc: *const Doc) *Doc {
    return @constCast(doc);
}

pub fn ensure(doc: *const Doc, t: Table) Error!void {
    const d = mut(doc);
    switch (t) {
        .object, .reference => try d.objects_once.run(d, computeObjects),
        .extent => try d.extents_once.run(d, computeExtents),
        .undecoded_range => try d.undecoded_once.run(d, computeUndecoded),
        .coverage => try d.coverage_once.run(d, computeCoverage),
        .link_name, .link_path => try d.links_once.run(d, computeLinks),
        .type_view, .type_member => try d.type_view_once.run(d, computeTypeViews),
        .summary => {
            try d.objects_once.run(d, computeObjects);
            try d.summary_once.run(d, computeSummary);
        },
        .object_text, .label, .text_run => {
            try d.objects_once.run(d, computeObjects);
            try d.texts_once.run(d, computeTexts);
        },
        .structure, .frame, .case_range => {
            try d.objects_once.run(d, computeObjects);
            try d.structures_once.run(d, computeStructures);
        },
        .constant, .derived_word => {
            try d.objects_once.run(d, computeObjects);
            try d.constants_once.run(d, computeConstants);
        },
        .node, .terminal, .wire, .wire_end, .wire_segment, .control, .draw, .derived_text => {
            try d.objects_once.run(d, computeObjects);
            try d.graph_once.run(d, computeGraph);
        },
        .utf8_text => {
            try d.objects_once.run(d, computeObjects);
            try d.utf8_once.run(d, computeUtf8);
        },
        else => {},
    }
}

fn raw(items: anytype) Raw {
    return .{ .ptr = if (items.len == 0) null else items.ptr, .count = @intCast(items.len) };
}

pub fn catalogRows(t: Table) Raw {
    return switch (t) {
        .tag => raw(&catalog.tags),
        .type_code => raw(&catalog.type_codes),
        .refnum_kind => raw(&catalog.refnum_kinds),
        .measure_flavor => raw(&catalog.measure_flavors),
        .class => raw(&heap_catalog.classes),
        .attribute => raw(&heap_catalog.attributes),
        .primitive => raw(&primitives.primitives),
        .primitive_terminal => raw(&primitive_terminals),
        else => .{ .ptr = null, .count = 0 },
    };
}

pub fn isCatalog(t: Table) bool {
    return @backingInt(t) >= @backingInt(Table.tag);
}

comptime {
    @setEvalBranchQuota(100_000);
    for (0..Table.count) |i| {
        const t: Table = @fromBackingInt(i);
        if (isCatalog(t) != (api.metaOf(t).layer == .catalog)) @compileError(@tagName(t) ++ ": the catalog tables are not tag and the tables after it");
    }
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

fn keyParts(info: *const rows.TableInfo, out: *[max_key_parts]KeyPart) usize {
    var n: usize = 0;
    for (info.fields[0..info.field_count]) |f| {
        if (f.is_key == 0 or f.is_key > max_key_parts) continue;
        out[f.is_key - 1] = .{ .offset = f.offset, .size = f.size, .span = f.type == @backingInt(rows.FieldType.span) };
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
    const info = rows.lw_describe(t.id()).?;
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
