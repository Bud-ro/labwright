//! The document: a reference-counted holder of one block of rows per table and the pools their spans
//! point into. `Doc` gives stored tables as held and derived tables through `derive/lazy.zig`;
//! `Builder` collects the rows a parse fills and makes the document.

const std = @import("std");
const api = @import("api.zig");
const rules = @import("rules.zig");
const graph = @import("derive/graph.zig");
const lazy = @import("derive/lazy.zig");
const emit_file = @import("container/emit.zig");
const parse = @import("container/parse.zig").parseFile;
const Table = api.Table;
const Span = api.Span;
const Refs = std.atomic.Value(u32);

/// The allocator of every document, block and pool.
pub const gpa = std.heap.c_allocator;
/// Why building a derived table fails.
pub const DeriveError = error{ OutOfMemory, TooLarge, Damaged };
/// The alignment of every row a document holds.
pub const row_align = 4;

comptime {
    for (parsed) |t| if (@alignOf(api.Row(t)) != row_align) @compileError("a row the parse fills is not 4-aligned");
}

/// The rows of table `t`.
pub fn Rows(comptime t: Table) type {
    return []align(row_align) const api.Row(t);
}

/// What `Doc.rows` gives for `t`: the rows of a stored table, or of a derived one or an error.
pub fn RowsOf(comptime t: Table) type {
    return if (t.isStored()) Rows(t) else DeriveError!Rows(t);
}

/// The rows of one table, reference-counted so that documents an edit relates can share them.
pub const Block = struct {
    refs: Refs,
    count: u32,
    bytes: []align(row_align) u8,

    /// A block that takes `items`; `items` are freed when the block cannot be made.
    pub fn fromSlice(comptime T: type, items: []T) error{OutOfMemory}!*Block {
        const block = gpa.create(Block) catch {
            gpa.free(items);
            return error.OutOfMemory;
        };
        block.* = .{ .refs = .init(1), .count = @intCast(items.len), .bytes = std.mem.sliceAsBytes(items) };
        return block;
    }

    /// A block holding a copy of `bytes`, which are `count` rows.
    pub fn copy(bytes: []const u8, count: u32) error{OutOfMemory}!*Block {
        const owned = try gpa.alignedAlloc(u8, .fromByteUnits(row_align), bytes.len);
        @memcpy(owned, bytes);
        const block = gpa.create(Block) catch {
            gpa.free(owned);
            return error.OutOfMemory;
        };
        block.* = .{ .refs = .init(1), .count = count, .bytes = owned };
        return block;
    }

    pub fn retain(block: *Block) *Block {
        _ = block.refs.fetchAdd(1, .monotonic);
        return block;
    }

    pub fn release(block: *Block) void {
        if (block.refs.fetchSub(1, .acq_rel) != 1) return;
        gpa.free(block.bytes);
        gpa.destroy(block);
    }
};

/// The blocks of the tables that `b` builds, in table order.
pub fn Group(comptime b: api.table.Build) type {
    return struct {
        blocks: [tables.len]?*Block = @splat(null),

        pub const tables = api.table.builtBy(api, b);

        fn slot(comptime t: Table) usize {
            return std.mem.indexOfScalar(Table, tables, t) orelse @compileError(@tagName(t) ++ " is not built by " ++ @tagName(b));
        }

        pub fn put(g: *@This(), comptime t: Table, block: *Block) void {
            g.blocks[comptime slot(t)] = block;
        }

        pub fn get(g: *const @This(), comptime t: Table) ?*Block {
            return g.blocks[comptime slot(t)];
        }

        pub fn release(g: *@This()) void {
            for (g.blocks) |x| if (x) |block| block.release();
        }
    };
}

/// A reference-counted byte pool, with spare capacity past its bytes.
pub const Pool = struct {
    refs: Refs,
    bytes: []u8,
    capacity: usize,

    pub fn retain(pool: *Pool) *Pool {
        _ = pool.refs.fetchAdd(1, .monotonic);
        return pool;
    }

    pub fn release(pool: *Pool) void {
        if (pool.refs.fetchSub(1, .acq_rel) != 1) return;
        gpa.free(pool.bytes.ptr[0..pool.capacity]);
        gpa.destroy(pool);
    }

    /// A pool that takes `bytes`.
    pub fn create(bytes: []u8) error{OutOfMemory}!*Pool {
        return withSpare(bytes, bytes.len);
    }

    fn withSpare(allocation: []u8, len: usize) error{OutOfMemory}!*Pool {
        const pool = gpa.create(Pool) catch {
            gpa.free(allocation);
            return error.OutOfMemory;
        };
        pool.* = .{ .refs = .init(1), .bytes = allocation[0..len], .capacity = allocation.len };
        return pool;
    }

    /// The capacity past the pool's bytes.
    pub fn spare(pool: *const Pool) []u8 {
        return pool.bytes.ptr[pool.bytes.len..pool.capacity];
    }
};

const Inners = struct {
    refs: Refs,
    docs: []*Doc,

    pub fn retain(inners: *Inners) *Inners {
        _ = inners.refs.fetchAdd(1, .monotonic);
        return inners;
    }

    fn release(inners: *Inners) void {
        if (inners.refs.fetchSub(1, .acq_rel) != 1) return;
        for (inners.docs) |inner| inner.release();
        gpa.free(inners.docs);
        gpa.destroy(inners);
    }
};

const Once = struct {
    state: std.atomic.Value(u8) = .init(idle),

    const idle = 0;
    const busy = 1;
    const done = 2;

    pub fn run(o: *Once, doc: *Doc, comptime f: fn (*Doc) DeriveError!void) DeriveError!void {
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

/// A parsed or edited file: one block of rows per table, and the pools their spans point into.
pub const Doc = struct {
    /// The number of holds on the document.
    refs: Refs,
    /// The rows of each table, by table id; null for a stored table with no rows and a derived table not yet built.
    tables: [Table.count]?*Block,
    /// The pool of the stored rows' spans, as the parse or the edit filled it.
    stored_pool: ?*Pool,
    /// The documents held in sections whose body is a file, indexed by `section.body`.
    inners: ?*Inners,
    /// Whether the spare capacity of `stored_pool` is this document's to fill.
    owns_spare: bool = false,
    /// How many bytes of that spare capacity the packed texts fill; `pool` includes them.
    spare_len: u32 = 0,
    /// The stored pool followed by the packed texts, when they are not written into its spare capacity.
    label_pool: ?*Pool = null,
    /// The pool followed by the texts of `utf8_text`, when any of them had to be converted.
    text_pool: ?*Pool = null,
    /// The span of each text packed into a number record, ascending by packed value.
    packed_texts: []const PackedText = &.{},
    /// The state of each group of derived tables: not built, being built, or built.
    built: std.EnumArray(api.table.Build, Once) = .initFill(.{}),
    /// Builds `ctx` once.
    ctx_once: Once = .{},
    /// The object graph that the diagram groups share, until the last of them is built.
    ctx: ?*graph.Ctx = null,
    /// The number of groups reading `ctx`, or all ones once it is freed.
    ctx_users: std.atomic.Value(u32) = .init(0),
    /// The stored length of each section's body, as the file gives it; empty for a document an edit made.
    stored_len: []const u32 = &.{},

    /// Holds the document once more.
    pub fn retain(doc: *const Doc) void {
        _ = @constCast(&doc.refs).fetchAdd(1, .monotonic);
    }

    /// Lets go of one hold; the last frees the document.
    pub fn release(doc: *const Doc) void {
        const d = @constCast(doc);
        if (d.refs.fetchSub(1, .acq_rel) != 1) return;
        for (d.tables) |table| if (table) |block| block.release();
        if (d.stored_pool) |p| p.release();
        if (d.label_pool) |p| p.release();
        if (d.text_pool) |p| p.release();
        gpa.free(d.packed_texts);
        if (d.inners) |inners| inners.release();
        if (d.ctx) |c| graph.destroy(c);
        gpa.free(d.stored_len);
        gpa.destroy(d);
    }

    /// The document inside a section that holds a whole file, or null when the section holds none.
    /// Unlike `lw_open`, it is held by the caller, as a document `parse` gives is, who releases it;
    /// it stays valid after the outer document is released.
    pub fn open(doc: *const Doc, section: api.Ref(.section)) ?*Doc {
        const found = doc.openSection(@backingInt(section)) orelse return null;
        found.retain();
        return found;
    }

    /// The rows of a stored table, which cannot fail, or of a derived table, computed on first
    /// request; `error.OutOfMemory`, `error.TooLarge` when a derived table or the pool would pass
    /// 4 GiB, or `error.Damaged` when the stored tables do not describe a file. A catalog table is
    /// read with `catalog`.
    pub fn rows(doc: *const Doc, comptime t: Table) RowsOf(t) {
        if (comptime api.metaOf(t).layer == .catalog) @compileError(@tagName(t) ++ " is a catalog table: read it with catalog(." ++ @tagName(t) ++ ")");
        if (comptime t.isStored()) return lazy.held(doc, t).asRows(t);
        return (try lazy.table(doc, t)).asRows(t);
    }

    test rows {
        const doc = try parse(@embedFile("minimal.syntheticvi"));
        defer doc.release();
        const sections = doc.rows(.section);
        const summaries = try doc.rows(.summary);
        try std.testing.expectEqual(2, sections.len);
        try std.testing.expectEqual(1, summaries.len);
    }

    /// The bytes of the rows of table `t`, stored or derived, as `lw_rows` gives them. Fails as `rows` does.
    pub fn rowBytes(doc: *const Doc, t: Table) DeriveError![]align(row_align) const u8 {
        return (try lazy.table(doc, t)).asBytes(t);
    }

    /// The bytes every span of this document's rows points into. Asking for a derived table may
    /// lengthen the pool; a slice given before stays valid, but a span of the new rows may lie past
    /// its end, so a later `pool` is needed for them.
    pub fn pool(doc: *const Doc) []const u8 {
        const published = @atomicLoad(?*Pool, &doc.text_pool, .acquire) orelse @atomicLoad(?*Pool, &doc.label_pool, .acquire) orelse {
            const base = doc.poolBytes();
            return base.ptr[0 .. base.len + @atomicLoad(u32, &doc.spare_len, .acquire)];
        };
        return published.bytes;
    }

    /// The bytes of a span of this document's rows, as the pool holds them.
    pub fn bytes(doc: *const Doc, span: anytype) []const u8 {
        comptime if (!@hasDecl(@TypeOf(span), "span_pool") or @TypeOf(span).span_pool != .document) @compileError("Doc.bytes reads a span of a document's pool; a CatalogSpan is read with catalogText");
        return doc.pool()[span.at..][0..span.len];
    }

    /// A text of this document's rows in UTF-8. It fails as `rows(.utf8_text)` does, the first time
    /// that table is computed.
    pub fn text(doc: *const Doc, span: api.table.TextSpan) DeriveError![]const u8 {
        const all = try doc.rows(.utf8_text);
        var lo: usize = 0;
        var hi: usize = all.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const s = all[mid].source;
            if (s.at < span.at or (s.at == span.at and s.len < span.len)) lo = mid + 1 else hi = mid;
        }
        if (lo < all.len and all[lo].source.at == span.at and all[lo].source.len == span.len) return doc.bytes(all[lo].utf8);
        return doc.bytes(span);
    }

    /// The rows of `t` whose `field` holds `value`, found by bisection: `field` is one whose rows are
    /// in non-decreasing order (`api.metaOf(t).sorted`). Fails as `rows` does.
    pub fn rowsBy(doc: *const Doc, comptime t: Table, comptime field: []const u8, value: @FieldType(api.Row(t), field)) RowsOf(t) {
        comptime {
            for (api.metaOf(t).sorted) |name| {
                if (std.mem.eql(u8, name, field)) break;
            } else @compileError(@tagName(t) ++ "." ++ field ++ " is not sorted");
        }
        const all = if (comptime t.isStored()) doc.rows(t) else try doc.rows(t);
        const Order = struct {
            fn below(key: u64, r: api.Row(t)) std.math.Order {
                return std.math.order(key, sortKey(@field(r, field)));
            }
            fn above(key: u64, r: api.Row(t)) std.math.Order {
                return if (sortKey(@field(r, field)) <= key) .gt else .lt;
            }
        };
        const key = sortKey(value);
        const lo = std.sort.lowerBound(api.Row(t), all, key, Order.below);
        const hi = lo + std.sort.lowerBound(api.Row(t), all[lo..], key, Order.above);
        return all[lo..hi];
    }

    /// The row of `t` whose key is `key`, or null.
    pub fn find(doc: *const Doc, comptime t: Table, key: api.table.KeyOf(api, t)) DeriveError!?api.Ref(t) {
        return if (try lazy.find(doc, t, api.table.packKey(api, t, key))) |r| .of(r) else null;
    }

    /// The file the stored tables describe, as `lw_emit` writes it. `error.TooLarge` when it would
    /// pass 4 GiB; `error.Damaged` when the stored tables do not describe a file, which no document
    /// that `parse` or an edit gives has. The bytes are allocated with `allocator` and belong to the
    /// caller, who frees them with `allocator.free`.
    pub fn emit(doc: *const Doc, allocator: std.mem.Allocator, form: api.EmitForm) emit_file.Error![]u8 {
        var p = try emit_file.plan(doc, form);
        defer p.deinit();
        const out = try allocator.alloc(u8, @intCast(p.total));
        errdefer allocator.free(out);
        try emit_file.write(&p, out);
        return out;
    }

    test emit {
        const file = @embedFile("minimal.syntheticvi");
        const doc = try parse(file);
        defer doc.release();
        const out = try doc.emit(std.testing.allocator, .inflated);
        defer std.testing.allocator.free(out);
        try std.testing.expectEqualSlices(u8, file, out);
    }

    /// The rows table `t` holds now, without building it.
    pub fn get(doc: *const Doc, comptime t: Table) []const api.Row(t) {
        const block = doc.tables[t.id()] orelse return &.{};
        const ptr: [*]const api.Row(t) = @ptrCast(block.bytes.ptr);
        return ptr[0..block.count];
    }

    /// The number of rows table `t` holds now, without building it.
    pub fn count(doc: *const Doc, t: Table) u32 {
        const block = doc.tables[t.id()] orelse return 0;
        return block.count;
    }

    /// The stored pool, without the texts that derived tables add.
    pub fn poolBytes(doc: *const Doc) []const u8 {
        const stored = doc.stored_pool orelse return &.{};
        return stored.bytes;
    }

    /// The bytes of a span of any kind into the document's pool.
    pub fn bytesOf(doc: *const Doc, span: anytype) []const u8 {
        return doc.pool()[span.at..][0..span.len];
    }

    /// The span of the text packed as `value`, or an empty span.
    pub fn packedText(doc: *const Doc, value: u32) Span {
        return packedSpan(doc.packed_texts, value);
    }

    /// Inner document `index`, still held by this document, or null.
    pub fn inner(doc: *const Doc, index: u32) ?*Doc {
        const inners = doc.inners orelse return null;
        return if (index < inners.docs.len) inners.docs[index] else null;
    }

    /// The inner document of section row `section`, still held by this document, or null when its body is not a file.
    pub fn openSection(doc: *const Doc, section: u32) ?*Doc {
        const all = doc.get(.section);
        if (section >= all.len or all[section].body_table != .file) return null;
        return doc.inner(all[section].body.index());
    }

    /// The number of inner documents.
    pub fn innerCount(doc: *const Doc) usize {
        const inners = doc.inners orelse return 0;
        return inners.docs.len;
    }
};

fn sortKey(v: anytype) u64 {
    return switch (@typeInfo(@TypeOf(v))) {
        .@"enum" => @backingInt(v),
        else => v,
    };
}

/// A text packed into a number record: the record's value, and the span of its text.
pub const PackedText = struct { value: u32, span: Span };

/// The span of the text packed as `value` among `all`, which ascend by value, or an empty span.
pub fn packedSpan(all: []const PackedText, value: u32) Span {
    var lo: usize = 0;
    var hi: usize = all.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (all[mid].value < value) lo = mid + 1 else hi = mid;
    }
    return if (lo < all.len and all[lo].value == value) all[lo].span else .empty;
}

const Override = struct { span: Span, row: u32 };

/// The bytes of each deviation, by `overrideKey`, for the encoders of section bodies.
pub const Overrides = std.AutoHashMapUnmanaged(u64, Override);

/// The key of the deviation of `rule` at row `row`.
pub fn overrideKey(rule: rules.Rule, row: u32) u64 {
    return @as(u64, @backingInt(rule)) << 32 | row;
}

/// The tables the parse fills: the stored tables and the derived tables it builds with them.
pub const parsed = blk: {
    var out: [Table.count]Table = undefined;
    var n = 0;
    for (api.table.tableMetas(api)) |m| {
        if (m.layer != .stored and m.build != .parse) continue;
        out[n] = m.table;
        n += 1;
    }
    break :blk out[0..n].*;
};

/// A list of rows for each table the parse fills, named as the table.
const Lists = blk: {
    var names: [parsed.len][]const u8 = undefined;
    var types: [parsed.len]type = undefined;
    var attrs: [parsed.len]std.builtin.Type.Struct.FieldAttributes = undefined;
    for (parsed, &names, &types, &attrs) |t, *n, *T, *a| {
        n.* = @tagName(t);
        T.* = std.ArrayList(api.Row(t));
        a.* = .{ .default_value_ptr = &@as(T.*, .empty) };
    }
    break :blk @Struct(.auto, null, &names, &types, &attrs);
};

/// Collects the rows and pool bytes that a parse fills, then makes the document with `finish`.
pub const Builder = struct {
    tables: Lists = .{},
    pool: std.ArrayList(u8) = .empty,
    packed_text_bound: usize = 0,
    inners: std.ArrayList(*Doc) = .empty,
    stored_len: std.ArrayList(u32) = .empty,
    overrides: Overrides = .empty,

    /// The row count of each table the parse fills.
    pub const Marks = [parsed.len]usize;

    /// The row counts now, to return to with `restore`.
    pub fn mark(b: *const Builder) Marks {
        var m: Marks = undefined;
        inline for (parsed, 0..) |t, i| m[i] = @field(b.tables, @tagName(t)).items.len;
        return m;
    }

    /// Drops the rows added since `m`, and rebuilds the overrides from the deviations kept.
    pub fn restore(b: *Builder, m: Marks) void {
        inline for (parsed, 0..) |t, i| @field(b.tables, @tagName(t)).shrinkRetainingCapacity(m[i]);
        b.overrides.clearRetainingCapacity();
        for (b.tables.deviation.items, 0..) |d, i| b.overrides.putAssumeCapacity(overrideKey(d.rule, d.row.index()), .{ .span = .of(d.bytes), .row = @intCast(i) });
    }

    pub fn deinit(b: *Builder) void {
        inline for (parsed) |t| @field(b.tables, @tagName(t)).deinit(gpa);
        b.overrides.deinit(gpa);
        b.pool.deinit(gpa);
        for (b.inners.items) |d| d.release();
        b.inners.deinit(gpa);
        b.stored_len.deinit(gpa);
    }

    /// The run of table `t` that starts at its present row count, closed by `end`.
    pub fn begin(b: *const Builder, comptime t: Table) OpenRun(t) {
        return .{ .first = @intCast(@field(b.tables, @tagName(t)).items.len) };
    }
    /// A run of table `t` begun at row `first`, which `end` gives with the rows added since.
    pub fn OpenRun(comptime t: Table) type {
        return struct {
            first: u32,
            pub fn end(o: @This(), b: *const Builder) api.Run(t) {
                return .{ .first = .of(o.first), .count = @intCast(@field(b.tables, @tagName(t)).items.len - o.first) };
            }
        };
    }

    /// Adds `data` to the pool, and gives its span.
    pub fn bytes(b: *Builder, data: []const u8) error{ OutOfMemory, TooLarge }!Span {
        const at = b.pool.items.len;
        if (at + data.len > std.math.maxInt(u32)) return error.TooLarge;
        try b.pool.appendSlice(gpa, data);
        return .{ .at = @intCast(at), .len = @intCast(data.len) };
    }

    /// Adds `data` to the pool as the bytes of a deviation of `rule` at row `row` of `table`.
    pub fn deviate(b: *Builder, rule: rules.Rule, table: Table, row: u32, data: []const u8) error{ OutOfMemory, TooLarge }!void {
        const span = try b.bytes(data);
        try b.deviateSpan(rule, table, row, span);
    }

    /// Records bytes already in the pool as a deviation of `rule` at row `row` of `table`.
    pub fn deviateSpan(b: *Builder, rule: rules.Rule, table: Table, row: u32, span: Span) error{OutOfMemory}!void {
        const index: u32 = @intCast(b.tables.deviation.items.len);
        try b.tables.deviation.append(gpa, .{ .rule = rule, .table = table, .row = .of(row), .bytes = .of(span) });
        try b.overrides.put(gpa, overrideKey(rule, row), .{ .span = span, .row = index });
    }

    /// Makes the document, taking the collected rows and pool.
    pub fn finish(b: *Builder) error{OutOfMemory}!*Doc {
        const doc = try gpa.create(Doc);
        doc.* = .{ .refs = .init(1), .tables = @splat(null), .stored_pool = null, .inners = null };
        errdefer doc.release();
        inline for (parsed) |t| {
            const list = &@field(b.tables, @tagName(t));
            if (list.items.len != 0) {
                const items = try list.toOwnedSlice(gpa);
                doc.tables[t.id()] = try Block.fromSlice(api.Row(t), items);
            }
        }
        if (b.pool.items.len != 0) {
            const len = b.pool.items.len;
            const allocation = try gpa.realloc(b.pool.allocatedSlice(), len + b.packed_text_bound);
            b.pool = .empty;
            doc.stored_pool = try Pool.withSpare(allocation, len);
            doc.owns_spare = true;
        }
        doc.stored_len = try b.stored_len.toOwnedSlice(gpa);
        if (b.inners.items.len != 0) {
            const inners = try gpa.create(Inners);
            inners.* = .{ .refs = .init(1), .docs = b.inners.toOwnedSlice(gpa) catch |e| {
                gpa.destroy(inners);
                return e;
            } };
            doc.inners = inners;
        }
        return doc;
    }
};
