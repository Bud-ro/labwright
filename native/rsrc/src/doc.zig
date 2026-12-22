//! DRAFT: The document: a reference-counted holder of one block of rows per table and the pools their spans
//! point into. `Doc` gives stored tables as held and derived tables through `derive/lazy.zig`;
//! `builder.zig` makes it from the rows a parse fills.

const api = @import("api.zig");
const emit_file = @import("container/emit.zig");
const keys = @import("keys.zig");
const lazy = @import("derive/lazy.zig");
const parse = @import("container/parse.zig").parseFile;
const std = @import("std");
const Table = api.Table;
const Span = api.Span;
const Refs = std.atomic.Value(u32);

/// DRAFT: The allocator of every document, block and pool.
pub const gpa = std.heap.c_allocator;
/// DRAFT: Why building a derived table fails.
pub const DeriveError = error{ OutOfMemory, TooLarge, Damaged };
pub const row_align = api.table.row_align;

/// DRAFT: How lw_emit writes compressed sections.
pub const EmitForm = enum(i32) {
    /// DRAFT: compressed sections are compressed again; the bytes may differ from those parsed
    stored,
    /// DRAFT: compressed sections, at every depth of nesting, are written inflated; the round trip and
    /// LW_T_EXTENT are stated in this form
    inflated,
    _,
};

/// DRAFT: The rows of table `t`.
pub fn Rows(comptime t: Table) type {
    return []align(row_align) const api.Row(t);
}

/// DRAFT: What `Doc.rows` gives for `t`: the rows of a stored table, or of a derived one or an error.
pub fn RowsOf(comptime t: Table) type {
    return if (t.isStored()) Rows(t) else DeriveError!Rows(t);
}

/// DRAFT: The rows of one table, reference-counted so that documents an edit relates can share them.
pub const Block = struct {
    refs: Refs,
    count: u32,
    bytes: []align(row_align) u8,

    /// DRAFT: A block that takes `items`; `items` are freed when the block cannot be made.
    pub fn fromSlice(T: type, items: []T) error{OutOfMemory}!*Block {
        const block = gpa.create(Block) catch {
            gpa.free(items);
            return error.OutOfMemory;
        };
        block.* = .{ .refs = .init(1), .count = @intCast(items.len), .bytes = std.mem.sliceAsBytes(items) };
        return block;
    }

    /// DRAFT: A block holding a copy of `bytes`, which are `count` rows.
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

/// DRAFT: The blocks of the tables that `b` builds, in table order.
pub fn Group(comptime b: api.table.Build) type {
    return struct {
        blocks: [tables.len]?*Block = @splat(null),

        pub const tables = api.table.builtBy(api, b);

        fn slot(comptime t: Table) usize {
            return std.mem.findScalar(Table, tables, t) orelse @compileError(@tagName(t) ++ " is not built by " ++ @tagName(b));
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

/// DRAFT: A reference-counted byte pool, with spare capacity past its bytes.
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

    /// DRAFT: A pool that takes `bytes`.
    pub fn create(bytes: []u8) error{OutOfMemory}!*Pool {
        return withSpare(bytes, bytes.len);
    }

    /// DRAFT: A pool that takes `allocation`, of which the first `len` bytes are its bytes and the rest spare.
    pub fn withSpare(allocation: []u8, len: usize) error{OutOfMemory}!*Pool {
        const pool = gpa.create(Pool) catch {
            gpa.free(allocation);
            return error.OutOfMemory;
        };
        pool.* = .{ .refs = .init(1), .bytes = allocation[0..len], .capacity = allocation.len };
        return pool;
    }

    /// DRAFT: The capacity past the pool's bytes.
    pub fn spare(pool: *const Pool) []u8 {
        return pool.bytes.ptr[pool.bytes.len..pool.capacity];
    }
};

/// DRAFT: The documents held in sections whose body is a file, shared by the documents an edit relates.
pub const Inners = struct {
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

/// DRAFT: A parsed or edited file: one block of rows per table, and the pools their spans point into.
pub const Doc = struct {
    /// DRAFT: The number of holds on the document.
    refs: Refs,
    /// DRAFT: The rows of each table, by table id; null for a stored table with no rows and a derived table not yet built.
    tables: [Table.count]?*Block,
    /// DRAFT: The pool of the stored rows' spans, as the parse or the edit filled it.
    stored_pool: ?*Pool,
    /// DRAFT: The documents held in sections whose body is a file, indexed by `section.body`.
    inners: ?*Inners,
    /// DRAFT: Whether the spare capacity of `stored_pool` is this document's to fill.
    owns_spare: bool = false,
    /// DRAFT: Which groups of derived tables are built, and what building them adds besides their rows.
    derived: lazy.State = .{},
    /// DRAFT: The stored length of each section's body, as the file gives it; empty for a document an edit made.
    stored_len: []const u32 = &.{},

    /// DRAFT: Holds the document once more.
    pub fn retain(doc: *const Doc) void {
        _ = @constCast(&doc.refs).fetchAdd(1, .monotonic);
    }

    /// DRAFT: Lets go of one hold; the last frees the document.
    pub fn release(doc: *const Doc) void {
        const d = @constCast(doc);
        if (d.refs.fetchSub(1, .acq_rel) != 1) return;
        for (d.tables) |table| if (table) |block| block.release();
        if (d.stored_pool) |p| p.release();
        d.derived.release();
        if (d.inners) |inners| inners.release();
        gpa.free(d.stored_len);
        gpa.destroy(d);
    }

    /// DRAFT: The document inside a section that holds a whole file, or null when the section holds none.
    /// Unlike `lw_open`, it is held by the caller, as a document `parse` gives is, who releases it;
    /// it stays valid after the outer document is released.
    pub fn open(doc: *const Doc, section: api.Ref(.section)) ?*Doc {
        const found = doc.innerOf(@backingInt(section)) orelse return null;
        found.retain();
        return found;
    }

    /// DRAFT: The rows of a stored table, which cannot fail, or of a derived table, computed on first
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

    /// DRAFT: The bytes of the rows of table `t`, stored or derived, as `lw_rows` gives them. Fails as `rows` does.
    pub fn rowBytes(doc: *const Doc, t: Table) DeriveError![]align(row_align) const u8 {
        return (try lazy.table(doc, t)).asBytes(t);
    }

    /// DRAFT: The bytes every span of this document's rows points into. Asking for a derived table may
    /// lengthen the pool; a slice given before stays valid, but a span of the new rows may lie past
    /// its end, so a later `pool` is needed for them.
    pub fn pool(doc: *const Doc) []const u8 {
        const published = @atomicLoad(?*Pool, &doc.derived.text_pool, .acquire) orelse @atomicLoad(?*Pool, &doc.derived.label_pool, .acquire) orelse {
            const base = doc.storedPool();
            return base.ptr[0 .. base.len + @atomicLoad(u32, &doc.derived.spare_len, .acquire)];
        };
        return published.bytes;
    }

    /// DRAFT: The bytes of a span of this document's rows, as the pool holds them. A span of the catalog pool
    /// is a compile error: it is read with `catalogText`.
    pub fn bytes(doc: *const Doc, span: anytype) []const u8 {
        comptime if (@hasDecl(@TypeOf(span), "span_pool") and @TypeOf(span).span_pool != .document) @compileError("Doc.bytes reads a span of a document's pool; a CatalogSpan is read with catalogText");
        return doc.pool()[span.at..][0..span.len];
    }

    /// DRAFT: A text of this document's rows in UTF-8. It fails as `rows(.utf8_text)` does, the first time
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

    /// DRAFT: The rows of `t` whose `field` holds `value`, found by bisection: `field` is one whose rows are
    /// in non-decreasing order (`api.metaOf(t).sorted`). Fails as `rows` does.
    pub fn rowsBy(doc: *const Doc, comptime t: Table, comptime field: []const u8, value: @FieldType(api.Row(t), field)) RowsOf(t) {
        comptime {
            for (api.metaOf(t).sorted) |name| {
                if (std.mem.eql(u8, name, field)) break;
            } else @compileError(@tagName(t) ++ "." ++ field ++ " is not sorted");
        }
        const all = if (comptime t.isStored()) doc.rows(t) else try doc.rows(t);
        const order = struct {
            fn below(key: u64, r: api.Row(t)) std.math.Order {
                return std.math.order(key, sortKey(@field(r, field)));
            }
            fn above(key: u64, r: api.Row(t)) std.math.Order {
                return if (sortKey(@field(r, field)) <= key) .gt else .lt;
            }
        };
        const key = sortKey(value);
        const lo = std.sort.lowerBound(api.Row(t), all, key, order.below);
        const hi = lo + std.sort.lowerBound(api.Row(t), all[lo..], key, order.above);
        return all[lo..hi];
    }

    /// DRAFT: The row of `t` whose key is `key`, or null.
    pub fn find(doc: *const Doc, comptime t: Table, key: api.table.KeyOf(api, t)) DeriveError!?api.Ref(t) {
        return if (keys.find(t, try lazy.table(doc, t), api.table.packKey(api, t, key))) |r| .of(r) else null;
    }

    /// DRAFT: The file the stored tables describe, as `lw_emit` writes it. `error.TooLarge` when it would
    /// pass 4 GiB; `error.Damaged` when the stored tables do not describe a file, which no document
    /// that `parse` or an edit gives has. The bytes are allocated with `allocator` and belong to the
    /// caller, who frees them with `allocator.free`.
    pub fn emit(doc: *const Doc, allocator: std.mem.Allocator, form: EmitForm) emit_file.Error![]u8 {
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

    /// DRAFT: The rows table `t` holds now, without building it: none for a derived table not yet built.
    pub fn held(doc: *const Doc, comptime t: Table) []const api.Row(t) {
        const block = doc.tables[t.id()] orelse return &.{};
        const ptr: [*]const api.Row(t) = @ptrCast(block.bytes.ptr);
        return ptr[0..block.count];
    }

    /// DRAFT: The number of rows table `t` holds now, without building it.
    pub fn heldCount(doc: *const Doc, t: Table) u32 {
        const block = doc.tables[t.id()] orelse return 0;
        return block.count;
    }

    /// DRAFT: The stored pool, without the texts that derived tables add.
    pub fn storedPool(doc: *const Doc) []const u8 {
        const stored = doc.stored_pool orelse return &.{};
        return stored.bytes;
    }

    /// DRAFT: The span of the text packed as `value`, or an empty span.
    pub fn packedText(doc: *const Doc, value: u32) Span {
        return packedSpan(doc.derived.packed_texts, value);
    }

    /// DRAFT: Inner document `index`, in the order the parse met them, still held by this document, or null.
    pub fn innerAt(doc: *const Doc, index: u32) ?*Doc {
        const inners = doc.inners orelse return null;
        return if (index < inners.docs.len) inners.docs[index] else null;
    }

    /// DRAFT: The inner document of section row `section`, still held by this document, or null when its body is not a file.
    pub fn innerOf(doc: *const Doc, section: u32) ?*Doc {
        const all = doc.held(.section);
        if (section >= all.len or all[section].body_table != .file) return null;
        return doc.innerAt(all[section].body.index());
    }

    /// DRAFT: The number of inner documents.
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

/// DRAFT: A text packed into a number record: the record's value, and the span of its text.
pub const PackedText = struct { value: u32, span: Span };

/// DRAFT: The span of the text packed as `value` among `all`, which ascend by value, or an empty span.
pub fn packedSpan(all: []const PackedText, value: u32) Span {
    var lo: usize = 0;
    var hi: usize = all.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (all[mid].value < value) lo = mid + 1 else hi = mid;
    }
    return if (lo < all.len and all[lo].value == value) all[lo].span else .empty;
}
