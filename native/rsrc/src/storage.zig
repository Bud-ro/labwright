//! DRAFT: The storage a document holds its rows and pools in, and the readers of what it holds now.

const declarations = @import("declarations.zig");
const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Doc = lw.Doc;
const Span = lw.fields.Span;
const Table = lw.Table;
const row_align = Table.row_align;

/// DRAFT: The rows of one table, as bytes.
pub const Block = []align(row_align) u8;

/// DRAFT: The rows `items` as a block, which takes them.
pub fn block(T: type, items: []T) Block {
    return std.mem.sliceAsBytes(items);
}

/// DRAFT: A block allocated with `gpa` holding a copy of `bytes`.
pub fn copyBlock(gpa: std.mem.Allocator, bytes: []const u8) error{OutOfMemory}!Block {
    const owned = try gpa.alignedAlloc(u8, .fromByteUnits(row_align), bytes.len);
    @memcpy(owned, bytes);
    return owned;
}

/// DRAFT: The blocks of the tables that `b` builds, in table order.
pub fn Group(comptime b: schema.Build) type {
    return struct {
        blocks: [tables.len]?Block = @splat(null),

        pub const tables = declarations.builtBy(b);

        fn slot(comptime t: Table) usize {
            return std.mem.findScalar(Table, tables, t) orelse @compileError(@tagName(t) ++ " is not built by " ++ @tagName(b));
        }

        pub fn put(g: *@This(), comptime t: Table, rows: Block) void {
            g.blocks[comptime slot(t)] = rows;
        }

        pub fn get(g: *const @This(), comptime t: Table) ?Block {
            return g.blocks[comptime slot(t)];
        }

        pub fn deinit(g: *@This(), gpa: std.mem.Allocator) void {
            for (g.blocks) |x| if (x) |rows| gpa.free(rows);
        }
    };
}

/// DRAFT: A byte pool, with spare capacity past its bytes.
pub const Pool = struct {
    bytes: []u8,
    capacity: usize,

    /// DRAFT: A pool that takes `bytes`.
    pub fn create(gpa: std.mem.Allocator, bytes: []u8) error{OutOfMemory}!*Pool {
        return withSpare(gpa, bytes, bytes.len);
    }

    /// DRAFT: A pool that takes `allocation`, of which the first `len` bytes are its bytes and the rest spare.
    pub fn withSpare(gpa: std.mem.Allocator, allocation: []u8, len: usize) error{OutOfMemory}!*Pool {
        const pool = gpa.create(Pool) catch {
            gpa.free(allocation);
            return error.OutOfMemory;
        };
        pool.* = .{ .bytes = allocation[0..len], .capacity = allocation.len };
        return pool;
    }

    /// DRAFT: Frees the pool and its bytes.
    pub fn destroy(pool: *Pool, gpa: std.mem.Allocator) void {
        gpa.free(pool.bytes.ptr[0..pool.capacity]);
        gpa.destroy(pool);
    }

    /// DRAFT: The capacity past the pool's bytes.
    pub fn spare(pool: *const Pool) []u8 {
        return pool.bytes.ptr[pool.bytes.len..pool.capacity];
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
    const rows = doc.tables[comptime R.meta.table.id()] orelse return &.{};
    return std.mem.bytesAsSlice(R, rows);
}

/// DRAFT: The number of rows table `t` holds now in `doc`, without building it.
pub fn heldCount(doc: *const Doc, t: Table) u32 {
    const rows = doc.tables[t.id()] orelse return 0;
    return @intCast(rows.len / schema.describe(t).row_size);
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

/// DRAFT: Inner document `index` of `doc`, in the order the parse met them, or null.
pub fn innerAt(doc: *const Doc, index: u32) ?*Doc {
    return if (index < doc.inners.len) doc.inners[index] else null;
}

/// DRAFT: The inner document of section row `section` of `doc`, or null when its body is not a file.
pub fn innerOf(doc: *const Doc, section: u32) ?*Doc {
    const all = held(doc, lw.Section);
    if (section >= all.len or all[section].body_table != .file) return null;
    return innerAt(doc, all[section].body.index());
}

/// DRAFT: The number of inner documents of `doc`.
pub fn innerCount(doc: *const Doc) usize {
    return doc.inners.len;
}
