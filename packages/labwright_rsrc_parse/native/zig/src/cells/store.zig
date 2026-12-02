const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Kind = enum(u8) {
    @"opaque",
    text,
    int,
    list,
    chunk,
    image,
    block,
    section,
    heap,
    nest,
    scalar,
    counted,
    ref,
    open,
    typed,
    item,
    array,
    rect,
    real,
    string,
    words,
    record,
    blob,
    constant,
    zeros,
    count,
    length,
    copy,
};

pub const Cell = extern struct {
    kind: Kind,
    lead: u8 = 0,
    tag: u16 = 0,
    a: u32 = 0,
    b: u32 = 0,

    pub fn value(c: Cell) u64 {
        return @as(u64, c.b) << 32 | c.a;
    }
};

comptime {
    std.debug.assert(@sizeOf(Cell) == 12);
}

pub const Word = enum(u8) {
    be16,
    be32,
    u8,
    le16,
    le32,

    pub fn len(word: Word) usize {
        return switch (word) {
            .u8 => 1,
            .be16, .le16 => 2,
            .be32, .le32 => 4,
        };
    }

    pub fn endian(word: Word) std.builtin.Endian {
        return switch (word) {
            .u8, .be16, .be32 => .big,
            .le16, .le32 => .little,
        };
    }

    pub fn read(word: Word, bytes: []const u8) u32 {
        return switch (word) {
            .u8 => bytes[0],
            .be16, .le16 => std.mem.readInt(u16, bytes[0..2], word.endian()),
            .be32, .le32 => std.mem.readInt(u32, bytes[0..4], word.endian()),
        };
    }

    pub fn write(word: Word, v: u64, out: *[4]u8) ?[]const u8 {
        switch (word) {
            .u8 => out[0] = std.math.cast(u8, v) orelse return null,
            .be16, .le16 => std.mem.writeInt(u16, out[0..2], std.math.cast(u16, v) orelse return null, word.endian()),
            .be32, .le32 => std.mem.writeInt(u32, out[0..4], std.math.cast(u32, v) orelse return null, word.endian()),
        }
        return out[0..word.len()];
    }
};

pub const Prefix = enum(u8) { pascal };

pub const Storage = enum { value, bytes, run };

pub fn storageOf(kind: Kind) Storage {
    return switch (kind) {
        .@"opaque", .text, .counted, .array, .string, .words, .blob => .bytes,
        .list, .chunk, .image, .block, .section, .heap, .nest, .typed, .record => .run,
        .int, .scalar, .ref, .open, .item, .rect, .real, .constant, .zeros, .count, .length, .copy => .value,
    };
}

pub fn chunked(kind: Kind) bool {
    return switch (kind) {
        .list, .chunk, .heap, .nest => true,
        else => false,
    };
}

pub const ByteOrder = enum(u16) { big, little };

pub const fanout = 256;
pub const cell_chunk_shift = 12;
pub const byte_chunk_shift = 16;
pub const first_cell_chunk_shift = 6;
pub const first_byte_chunk_shift = 10;
pub const max_chunk_levels = 4;

pub const Error = Allocator.Error || error{TooLarge};

pub const Mark = struct { cells: u32, bytes: u32, pool: u64 = 0 };

pub fn Chunks(comptime T: type, comptime shift: u5, comptime first_shift: u5) type {
    return struct {
        const Self = @This();
        pub const per_chunk: usize = 1 << shift;
        const mask: usize = per_chunk - 1;
        const max_slots: usize = (@as(usize, std.math.maxInt(u32)) + 1) >> shift;
        const growth_steps = shift - first_shift;

        slots: std.ArrayList([*]T) = .empty,
        ends: std.ArrayList(u32) = .empty,
        blocks: std.ArrayList([]T) = .empty,
        len: u32 = 0,
        used: u64 = 0,
        hint: usize = 0,

        pub fn deinit(c: *Self, gpa: Allocator) void {
            for (c.blocks.items) |block| gpa.free(block);
            c.slots.deinit(gpa);
            c.ends.deinit(gpa);
            c.blocks.deinit(gpa);
        }

        pub fn ptr(c: *const Self, at: u32) [*]T {
            return c.slots.items[at >> shift] + (at & mask);
        }

        pub inline fn alloc(c: *Self, gpa: Allocator, n: usize) Error!u32 {
            const slot = c.len >> shift;
            if (slot < c.slots.items.len and n <= c.ends.items[slot] - c.len) {
                const at = c.len;
                c.len += @intCast(n);
                c.used += n;
                return at;
            }
            return c.grow(gpa, n);
        }

        fn grow(c: *Self, gpa: Allocator, n: usize) Error!u32 {
            const first = c.slots.items.len;
            const grown = @as(usize, 1) << @intCast(first_shift + @min(growth_steps, c.blocks.items.len));
            const capacity = @max(n, grown, c.hint);
            c.hint = 0;
            const count = (capacity + mask) >> shift;
            if (first + count > max_slots or (first << shift) + capacity > std.math.maxInt(u32)) return error.TooLarge;
            try c.slots.ensureUnusedCapacity(gpa, count);
            try c.ends.ensureUnusedCapacity(gpa, count);
            try c.blocks.ensureUnusedCapacity(gpa, 1);
            const block = try gpa.alloc(T, capacity);
            c.blocks.appendAssumeCapacity(block);
            const start: u32 = @intCast(first << shift);
            for (0..count) |k| {
                c.slots.appendAssumeCapacity(block.ptr + (k << shift));
                c.ends.appendAssumeCapacity(start + @as(u32, @intCast(capacity)));
            }
            c.len = start + @as(u32, @intCast(n));
            c.used += n;
            return start;
        }

        pub fn allocated(c: *const Self) usize {
            var total: usize = 0;
            for (c.blocks.items) |block| total += block.len * @sizeOf(T);
            return total;
        }

        pub fn holds(c: *const Self, at: u32, n: u32) bool {
            if (n == 0) return true;
            const slot = at >> shift;
            return @as(u64, at) + n <= c.len and slot < c.slots.items.len and @as(u64, at) + n <= c.ends.items[slot];
        }

        pub fn put(c: *Self, gpa: Allocator, items: []const T) Error!u32 {
            const at = try c.alloc(gpa, items.len);
            if (items.len != 0) @memcpy(c.ptr(at)[0..items.len], items);
            return at;
        }
    };
}

pub const Store = struct {
    gpa: Allocator,
    cells: Chunks(Cell, cell_chunk_shift, first_cell_chunk_shift) = .{},
    bytes: Chunks(u8, byte_chunk_shift, first_byte_chunk_shift) = .{},

    pub fn init(gpa: Allocator) Store {
        return .{ .gpa = gpa };
    }

    pub fn deinit(s: *Store) void {
        s.cells.deinit(s.gpa);
        s.bytes.deinit(s.gpa);
        s.* = undefined;
    }

    pub fn mark(s: *const Store) Mark {
        return .{ .cells = s.cells.len, .bytes = s.bytes.len, .pool = s.bytes.used };
    }

    pub fn rollback(s: *Store, to: Mark) void {
        s.cells.len = to.cells;
        s.bytes.len = to.bytes;
        s.bytes.used = to.pool;
    }

    pub fn poolUsed(s: *const Store) u64 {
        return s.bytes.used;
    }

    pub fn region(s: *Store, at: u32, n: u32) []u8 {
        return if (n == 0) &.{} else s.bytes.ptr(at)[0..n];
    }

    pub fn trimBytes(s: *Store, at: u32, n: u32, kept: u32) bool {
        if (s.bytes.len != @as(u64, at) + n or kept > n) return false;
        s.bytes.len = at + kept;
        s.bytes.used -= n - kept;
        return true;
    }

    pub fn cellCount(s: *const Store) u32 {
        return s.cells.len;
    }

    pub fn byteCount(s: *const Store) u32 {
        return s.bytes.len;
    }

    pub fn expectBytes(s: *Store, n: usize) void {
        s.bytes.hint = n;
    }

    pub fn allocatedCells(s: *const Store) usize {
        return s.cells.allocated();
    }

    pub fn allocatedPool(s: *const Store) usize {
        return s.bytes.allocated();
    }

    pub fn cell(s: *const Store, at: u32) Cell {
        return s.cells.ptr(at)[0];
    }

    pub fn run(s: *const Store, c: Cell) []const Cell {
        if (c.b == 0) return &.{};
        return s.cells.ptr(c.a)[0..c.b];
    }

    pub fn runMut(s: *Store, c: Cell) []Cell {
        if (c.b == 0) return &.{};
        return s.cells.ptr(c.a)[0..c.b];
    }

    pub fn holds(s: *const Store, c: Cell) bool {
        return switch (storageOf(c.kind)) {
            .value => true,
            .run => s.cells.holds(c.a, c.b),
            .bytes => s.bytes.holds(c.a, c.b),
        };
    }

    pub fn bytesOf(s: *const Store, c: Cell) []const u8 {
        if (c.b == 0) return &.{};
        return s.bytes.ptr(c.a)[0..c.b];
    }

    pub fn reserveBytes(s: *Store, n: usize) Error!struct { at: u32, bytes: []u8 } {
        if (n > std.math.maxInt(u32)) return error.TooLarge;
        const at = try s.bytes.alloc(s.gpa, n);
        return .{ .at = at, .bytes = if (n == 0) &.{} else s.bytes.ptr(at)[0..n] };
    }

    pub fn data(s: *Store, kind: Kind, lead: u8, tag: u16, raw: []const u8) Error!Cell {
        const reserved = try s.reserveBytes(raw.len);
        @memcpy(reserved.bytes, raw);
        return .{ .kind = kind, .lead = lead, .tag = tag, .a = reserved.at, .b = @intCast(raw.len) };
    }

    pub fn put(s: *Store, members: []const Cell) Error!u32 {
        return s.cells.put(s.gpa, members);
    }

    pub fn list(s: *Store, kind: Kind, lead: u8, tag: u16, members: []const Cell) Error!Cell {
        if (members.len <= fanout) {
            const at = try s.put(members);
            return .{ .kind = kind, .lead = lead, .tag = tag, .a = at, .b = @intCast(members.len) };
        }
        var level = try s.gpa.dupe(Cell, members);
        defer s.gpa.free(level);
        var len = level.len;
        while (len > fanout) {
            const groups = (len + fanout - 1) / fanout;
            for (0..groups) |g| {
                const group = level[g * fanout .. @min(len, (g + 1) * fanout)];
                const at = try s.put(group);
                level[g] = .{ .kind = .chunk, .a = at, .b = @intCast(group.len) };
            }
            len = groups;
        }
        const at = try s.put(level[0..len]);
        return .{ .kind = kind, .lead = lead, .tag = tag, .a = at, .b = @intCast(len) };
    }

    pub fn commit(s: *Store, root: Cell) Error!u32 {
        return s.put(&.{root});
    }

    pub fn count(s: *const Store, c: Cell) usize {
        var n: usize = 0;
        for (s.run(c)) |kid| n += if (kid.kind == .chunk) s.count(kid) else 1;
        return n;
    }

    pub fn elements(s: *const Store, c: Cell) Elements {
        var it: Elements = .{ .store = s };
        it.stack[0] = s.run(c);
        return it;
    }

    pub fn nth(s: *const Store, c: Cell, index: usize) ?Cell {
        var it = s.elements(c);
        var k: usize = 0;
        while (it.next()) |kid| : (k += 1) {
            if (k == index) return kid;
        }
        return null;
    }

    pub fn replace(s: *Store, root: Cell, path: []const u32, new: Cell) Error!Cell {
        if (path.len == 0) return new;
        const old = s.run(root);
        if (path[0] >= old.len) return error.TooLarge;
        var copy: [fanout]Cell = undefined;
        @memcpy(copy[0..old.len], old);
        const replaced = try s.replace(old[path[0]], path[1..], new);
        copy[path[0]] = replaced;
        const at = try s.put(copy[0..old.len]);
        var result = root;
        result.a = at;
        return result;
    }
};

pub const Elements = struct {
    store: *const Store,
    stack: [max_chunk_levels + 1][]const Cell = undefined,
    depth: usize = 0,

    pub fn next(it: *Elements) ?Cell {
        while (true) {
            if (it.stack[it.depth].len == 0) {
                if (it.depth == 0) return null;
                it.depth -= 1;
                continue;
            }
            const c = it.stack[it.depth][0];
            it.stack[it.depth] = it.stack[it.depth][1..];
            if (c.kind != .chunk) return c;
            it.depth += 1;
            it.stack[it.depth] = it.store.run(c);
        }
    }
};
