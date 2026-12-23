//! DRAFT: The reference-counted storage a document holds its rows and pools in, shared by the documents
//! an edit relates, and the allocator of all of it.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Doc = lw.Doc;
const Span = lw.fields.Span;
const Table = lw.Table;
const Refs = std.atomic.Value(u32);
const row_align = Table.row_align;

/// DRAFT: The allocator of every document, block and pool.
pub const gpa = std.heap.c_allocator;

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
pub fn Group(comptime b: schema.Build) type {
    return struct {
        blocks: [tables.len]?*Block = @splat(null),

        pub const tables = schema.builtBy(b);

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

    pub fn release(inners: *Inners) void {
        if (inners.refs.fetchSub(1, .acq_rel) != 1) return;
        for (inners.docs) |inner| inner.release();
        gpa.free(inners.docs);
        gpa.destroy(inners);
    }
};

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

/// DRAFT: The rows the table whose row struct is `R` holds now in `doc`, without building it: none for a
/// derived table not yet built.
pub fn held(doc: *const Doc, R: type) []const R {
    const block = doc.tables[comptime R.meta.table.id()] orelse return &.{};
    const ptr: [*]const R = @ptrCast(block.bytes.ptr);
    return ptr[0..block.count];
}

/// DRAFT: The number of rows table `t` holds now in `doc`, without building it.
pub fn heldCount(doc: *const Doc, t: Table) u32 {
    const block = doc.tables[t.id()] orelse return 0;
    return block.count;
}

/// DRAFT: The stored pool of `doc`, without the texts that derived tables add.
pub fn storedPool(doc: *const Doc) []const u8 {
    const stored = doc.stored_pool orelse return &.{};
    return stored.bytes;
}

/// DRAFT: The span of the text of `doc` packed as `value`, or an empty span.
pub fn packedText(doc: *const Doc, value: u32) Span {
    return packedSpan(doc.derived.packed_texts, value);
}

/// DRAFT: Inner document `index` of `doc`, in the order the parse met them, still held by `doc`, or null.
pub fn innerAt(doc: *const Doc, index: u32) ?*Doc {
    const inners = doc.inners orelse return null;
    return if (index < inners.docs.len) inners.docs[index] else null;
}

/// DRAFT: The inner document of section row `section` of `doc`, still held by `doc`, or null when its body
/// is not a file.
pub fn innerOf(doc: *const Doc, section: u32) ?*Doc {
    const all = held(doc, lw.Section);
    if (section >= all.len or all[section].body_table != .file) return null;
    return innerAt(doc, all[section].body.index());
}

/// DRAFT: The number of inner documents of `doc`.
pub fn innerCount(doc: *const Doc) usize {
    const inners = doc.inners orelse return 0;
    return inners.docs.len;
}
