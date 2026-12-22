//! DRAFT: Builds a document's derived tables on first request. Each table belongs to a group (`Build`), and a
//! group is built once per document, from any thread, after the groups it reads. A document keeps what
//! building adds besides the rows in one `State`.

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
const Table = api.Table;
const Build = api.table.Build;

pub const Error = doc_file.DeriveError;
const ErasedRows = schema.ErasedRows;

const Once = struct {
    state: std.atomic.Value(u8) = .init(idle),

    const idle = 0;
    const busy = 1;
    const done = 2;

    pub fn run(o: *Once, doc: *Doc, comptime f: fn (*Doc) Error!void) Error!void {
        while (true) {
            const s = o.state.load(.acquire);
            if (s == done) return;
            if (s == idle and o.state.cmpxchgStrong(idle, busy, .acquire, .monotonic) == null) {
                f(doc) catch |e| {
                    o.state.store(idle, .release);
                    return e;
                };
                o.state.store(done, .release);
                return;
            }
            std.atomic.spinLoopHint();
        }
    }

    pub fn isDone(o: *const Once) bool {
        return o.state.load(.acquire) == done;
    }

    pub fn claim(o: *Once) bool {
        return o.state.cmpxchgStrong(idle, busy, .acquire, .monotonic) == null;
    }

    pub fn finish(o: *Once) void {
        o.state.store(done, .release);
    }
};

/// DRAFT: What a document holds of its derived tables besides their rows: which groups are built, the object
/// graph the diagram groups share, and the pools and packed texts that building adds.
pub const State = struct {
    /// DRAFT: How many bytes of the stored pool's spare capacity the packed texts fill; `Doc.pool` includes them.
    spare_len: u32 = 0,
    /// DRAFT: The stored pool followed by the packed texts, when they are not written into its spare capacity.
    label_pool: ?*doc_file.Pool = null,
    /// DRAFT: The pool followed by the texts of `utf8_text`, when any of them had to be converted.
    text_pool: ?*doc_file.Pool = null,
    /// DRAFT: The span of each text packed into a number record, ascending by packed value.
    packed_texts: []const doc_file.PackedText = &.{},
    /// DRAFT: The state of each group of derived tables: not built, being built, or built.
    built: std.EnumArray(Build, Once) = .initFill(.{}),
    /// DRAFT: Builds `graph` once.
    graph_once: Once = .{},
    /// DRAFT: The object graph that the diagram groups share, until the last of them is built.
    graph: ?*graph.ObjectGraph = null,
    /// DRAFT: The number of groups reading `graph`, or all ones once it is freed.
    graph_users: std.atomic.Value(u32) = .init(0),

    /// DRAFT: Frees what building added.
    pub fn release(s: *State) void {
        if (s.label_pool) |p| p.release();
        if (s.text_pool) |p| p.release();
        gpa.free(s.packed_texts);
        if (s.graph) |g| graph.destroy(g);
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
    d.derived.packed_texts = result.packed_texts;
    @atomicStore(u32, &d.derived.spare_len, result.spare_len, .release);
    @atomicStore(?*doc_file.Pool, &d.derived.label_pool, label_pool, .release);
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
    const once = d.derived.built.getPtr(b);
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
const graph_released = std.math.maxInt(u32);

fn buildGraph(d: *Doc) Error!void {
    d.derived.graph = try graph.create(d);
}

const Shared = struct {
    graph: *graph.ObjectGraph,
    own: bool,

    fn acquire(d: *Doc) Error!Shared {
        while (true) {
            const n = d.derived.graph_users.load(.acquire);
            if (n == graph_released) return .{ .graph = try graph.create(d), .own = true };
            if (d.derived.graph_users.cmpxchgWeak(n, n + 1, .acq_rel, .monotonic) == null) break;
        }
        d.derived.graph_once.run(d, buildGraph) catch |e| {
            _ = d.derived.graph_users.fetchSub(1, .acq_rel);
            return e;
        };
        return .{ .graph = d.derived.graph.?, .own = false };
    }

    fn release(s: Shared, d: *Doc, user: Build) void {
        if (s.own) return graph.destroy(s.graph);
        if (d.derived.graph_users.fetchSub(1, .acq_rel) != 1) return;
        for ([_]Build{ .texts, .structures, .constants, .graph }) |b| if (b != user and !d.derived.built.getPtrConst(b).isDone()) return;
        if (d.derived.graph_users.cmpxchgStrong(0, graph_released, .acq_rel, .monotonic) != null) return;
        if (d.derived.graph) |g| graph.destroy(g);
        d.derived.graph = null;
    }
};

fn sharedGroup(comptime build: anytype, comptime user: Build) fn (*Doc) Error!void {
    return struct {
        fn run(d: *Doc) Error!void {
            const s = try Shared.acquire(d);
            defer s.release(d, user);
            var group = try build(s.graph);
            store(d, &group);
        }
    }.run;
}

const computeTexts = sharedGroup(diagram.textsOf, .texts);
const computeStructures = sharedGroup(diagram.structuresOf, .structures);

fn computeGroups(d: *Doc, reach: diagram.Reach, user: Build) Error!diagram.Result {
    const s = try Shared.acquire(d);
    defer s.release(d, user);
    var result = try diagram.compute(s.graph, reach);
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
    if (!d.derived.built.getPtrConst(.graph).isDone()) {
        result = try computeGroups(d, .texts, .utf8);
        tables = d.tables;
        for (diagram.GraphGroup.tables, result.graph.blocks) |t, b| {
            if (tables[t.id()] == null) tables[t.id()] = b;
        }
    }
    const s = d.held(.summary);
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
        @atomicStore(?*doc_file.Pool, &d.derived.text_pool, pool, .release);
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
    const records = d.held(.record);
    const value_field = schema.field(.record, .value);
    var out: std.ArrayList(api.UndecodedRange) = .empty;
    defer out.deinit(gpa);
    var section: ?api.Ref(.section) = null;
    for (d.held(.extent)) |e| {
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
    const s = doc.held(.section)[section];
    const inner = doc.innerAt(s.body.index()) orelse return 0;
    try ensure(inner, .coverage);
    var sum: u64 = 0;
    for (inner.held(.coverage)) |c| sum += c.undecoded;
    return sum;
}

fn readDefaults(d: *Doc) Error![]u32 {
    const any = for (d.held(.record)) |r| {
        if (cat.attributeId(r.id) == .defaultData and r.shape == .bytes) break true;
    } else false;
    if (!any) return gpa.alloc(u32, 0);
    try run(d, .objects);
    const object_graph = try graph.create(d);
    defer graph.destroy(object_graph);
    return constants_file.readDefaults(object_graph);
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
    try d.derived.built.getPtr(b).run(d, computeOf(b));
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

pub fn table(doc: *const Doc, t: Table) Error!ErasedRows {
    if (schema.describe(t).layer == .catalog) return catalog_pool.erasedRows(t);
    try ensure(doc, t);
    return held(doc, t);
}

pub fn held(doc: *const Doc, t: Table) ErasedRows {
    const block = doc.tables[t.id()] orelse return .{ .ptr = null, .count = 0 };
    return .{ .ptr = if (block.count == 0) null else block.bytes.ptr, .count = block.count };
}
