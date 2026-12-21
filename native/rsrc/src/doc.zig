const std = @import("std");
const rows = @import("rows.zig");
const rules = @import("rules.zig");
const graph = @import("graph.zig");
const Table = rows.Table;
const Span = rows.Span;
const Refs = std.atomic.Value(u32);

pub const gpa = std.heap.c_allocator;
pub const DeriveError = error{ OutOfMemory, TooLarge, Damaged };
pub const row_align = 4;

comptime {
    if (@as(Table, @fromBackingInt(Table.stored_count)) != .fault) @compileError("fault is not the table that follows the stored tables");
    for (0..Table.stored_count + 1) |i| {
        const t: Table = @fromBackingInt(i);
        if (@alignOf(rows.Row(t)) != row_align) @compileError("a stored row is not 4-aligned");
    }
}

pub const Block = struct {
    refs: Refs,
    count: u32,
    bytes: []align(row_align) u8,

    pub fn fromSlice(comptime T: type, items: []T) error{OutOfMemory}!*Block {
        const block = gpa.create(Block) catch {
            gpa.free(items);
            return error.OutOfMemory;
        };
        block.* = .{ .refs = .init(1), .count = @intCast(items.len), .bytes = std.mem.sliceAsBytes(items) };
        return block;
    }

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

    pub fn create(bytes: []u8) error{OutOfMemory}!*Pool {
        return withSpare(bytes, bytes.len);
    }

    pub fn withSpare(allocation: []u8, len: usize) error{OutOfMemory}!*Pool {
        const pool = gpa.create(Pool) catch {
            gpa.free(allocation);
            return error.OutOfMemory;
        };
        pool.* = .{ .refs = .init(1), .bytes = allocation[0..len], .capacity = allocation.len };
        return pool;
    }

    pub fn spare(pool: *const Pool) []u8 {
        return pool.bytes.ptr[pool.bytes.len..pool.capacity];
    }
};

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

pub const Once = struct {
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

pub const Doc = struct {
    refs: Refs,
    tables: [Table.count]?*Block,
    pool: ?*Pool,
    inners: ?*Inners,
    owns_spare: bool = false,
    spare_len: u32 = 0,
    label_pool: ?*Pool = null,
    text_pool: ?*Pool = null,
    packed_texts: []const PackedText = &.{},
    objects_once: Once = .{},
    extents_once: Once = .{},
    undecoded_once: Once = .{},
    graph_once: Once = .{},
    coverage_once: Once = .{},
    links_once: Once = .{},
    type_view_once: Once = .{},
    summary_once: Once = .{},
    texts_once: Once = .{},
    structures_once: Once = .{},
    constants_once: Once = .{},
    utf8_once: Once = .{},
    ctx_once: Once = .{},
    ctx: ?*graph.Ctx = null,
    ctx_users: std.atomic.Value(u32) = .init(0),
    stored_len: []const u32 = &.{},

    pub fn retain(doc: *Doc) void {
        _ = doc.refs.fetchAdd(1, .monotonic);
    }

    pub fn release(doc: *Doc) void {
        if (doc.refs.fetchSub(1, .acq_rel) != 1) return;
        for (doc.tables) |table| if (table) |block| block.release();
        if (doc.pool) |pool| pool.release();
        if (doc.label_pool) |pool| pool.release();
        if (doc.text_pool) |pool| pool.release();
        gpa.free(doc.packed_texts);
        if (doc.inners) |inners| inners.release();
        if (doc.ctx) |c| graph.destroy(c);
        gpa.free(doc.stored_len);
        gpa.destroy(doc);
    }

    pub fn get(doc: *const Doc, comptime t: Table) []const rows.Row(t) {
        const block = doc.tables[t.id()] orelse return &.{};
        const ptr: [*]const rows.Row(t) = @ptrCast(block.bytes.ptr);
        return ptr[0..block.count];
    }

    pub fn count(doc: *const Doc, t: Table) u32 {
        const block = doc.tables[t.id()] orelse return 0;
        return block.count;
    }

    pub fn poolBytes(doc: *const Doc) []const u8 {
        const pool = doc.pool orelse return &.{};
        return pool.bytes;
    }

    pub fn publishedPool(doc: *const Doc) []const u8 {
        const pool = @atomicLoad(?*Pool, &doc.text_pool, .acquire) orelse @atomicLoad(?*Pool, &doc.label_pool, .acquire) orelse {
            const base = doc.poolBytes();
            return base.ptr[0 .. base.len + @atomicLoad(u32, &doc.spare_len, .acquire)];
        };
        return pool.bytes;
    }

    pub fn bytesOf(doc: *const Doc, span: Span) []const u8 {
        return doc.publishedPool()[span.at..][0..span.len];
    }

    pub fn packedText(doc: *const Doc, value: u32) Span {
        return packedSpan(doc.packed_texts, value);
    }

    pub fn inner(doc: *const Doc, index: u32) ?*Doc {
        const inners = doc.inners orelse return null;
        return if (index < inners.docs.len) inners.docs[index] else null;
    }

    pub fn openSection(doc: *const Doc, section: u32) ?*Doc {
        const all = doc.get(.section);
        if (section >= all.len or all[section].body_table != Table.file.id()) return null;
        return doc.inner(all[section].body);
    }

    pub fn innerCount(doc: *const Doc) usize {
        const inners = doc.inners orelse return 0;
        return inners.docs.len;
    }
};

pub const PackedText = struct { value: u32, span: Span };

pub fn packedSpan(all: []const PackedText, value: u32) Span {
    var lo: usize = 0;
    var hi: usize = all.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (all[mid].value < value) lo = mid + 1 else hi = mid;
    }
    return if (lo < all.len and all[lo].value == value) all[lo].span else .empty;
}

pub const Override = struct { span: Span, row: u32 };

pub const Overrides = std.AutoHashMapUnmanaged(u64, Override);

pub fn overrideKey(rule: rules.Rule, row: u32) u64 {
    return @as(u64, @backingInt(rule)) << 32 | row;
}

pub const Builder = struct {
    file: std.ArrayList(rows.File) = .empty,
    section: std.ArrayList(rows.Section) = .empty,
    @"opaque": std.ArrayList(rows.Opaque) = .empty,
    deviation: std.ArrayList(rows.Deviation) = .empty,
    heap: std.ArrayList(rows.Heap) = .empty,
    record: std.ArrayList(rows.Record) = .empty,
    item: std.ArrayList(rows.Item) = .empty,
    fault: std.ArrayList(rows.Fault) = .empty,
    word: std.ArrayList(rows.Word) = .empty,
    text: std.ArrayList(rows.Text) = .empty,
    type_pool: std.ArrayList(rows.TypePool) = .empty,
    type: std.ArrayList(rows.Type) = .empty,
    type_map: std.ArrayList(rows.TypeMap) = .empty,
    type_map_entry: std.ArrayList(rows.TypeMapEntry) = .empty,
    heap_type_list: std.ArrayList(rows.HeapTypeList) = .empty,
    data_space: std.ArrayList(rows.DataSpace) = .empty,
    data_slot: std.ArrayList(rows.DataSlot) = .empty,
    link_list: std.ArrayList(rows.LinkList) = .empty,
    link: std.ArrayList(rows.Link) = .empty,
    link_part: std.ArrayList(rows.LinkPart) = .empty,
    text_block: std.ArrayList(rows.TextBlock) = .empty,
    number_block: std.ArrayList(rows.NumberBlock) = .empty,
    number_record: std.ArrayList(rows.NumberRecord) = .empty,
    digest: std.ArrayList(rows.Digest) = .empty,
    version: std.ArrayList(rows.Version) = .empty,
    save_record: std.ArrayList(rows.SaveRecord) = .empty,
    history: std.ArrayList(rows.History) = .empty,
    font_table: std.ArrayList(rows.FontTable) = .empty,
    font: std.ArrayList(rows.Font) = .empty,
    type_ref: std.ArrayList(rows.TypeRef) = .empty,
    icon: std.ArrayList(rows.Icon) = .empty,
    image: std.ArrayList(rows.Image) = .empty,
    picture: std.ArrayList(rows.Picture) = .empty,
    picture_chunk: std.ArrayList(rows.PictureChunk) = .empty,
    code: std.ArrayList(rows.Code) = .empty,
    code_region: std.ArrayList(rows.CodeRegion) = .empty,
    code_import: std.ArrayList(rows.CodeImport) = .empty,
    code_fixup: std.ArrayList(rows.CodeFixup) = .empty,
    tag_store: std.ArrayList(rows.TagStore) = .empty,
    tag_entry: std.ArrayList(rows.TagEntry) = .empty,
    variant: std.ArrayList(rows.Variant) = .empty,
    icon_edit: std.ArrayList(rows.IconEdit) = .empty,
    icon_layer: std.ArrayList(rows.IconLayer) = .empty,
    print: std.ArrayList(rows.Print) = .empty,
    metafile: std.ArrayList(rows.Metafile) = .empty,
    metafile_record: std.ArrayList(rows.MetafileRecord) = .empty,
    text_record: std.ArrayList(rows.TextRecord) = .empty,
    c_heap: std.ArrayList(rows.CHeap) = .empty,
    directory: std.ArrayList(rows.Directory) = .empty,
    directory_entry: std.ArrayList(rows.DirectoryEntry) = .empty,
    pool: std.ArrayList(u8) = .empty,
    packed_text_bound: usize = 0,
    inners: std.ArrayList(*Doc) = .empty,
    stored_len: std.ArrayList(u32) = .empty,
    overrides: Overrides = .empty,

    pub const filled = [_]Table{ .file, .section, .@"opaque", .deviation, .heap, .record, .item, .fault, .word, .text, .type_pool, .type, .type_map, .type_map_entry, .heap_type_list, .data_space, .data_slot, .link_list, .link, .link_part, .text_block, .number_block, .number_record, .digest, .version, .save_record, .history, .font_table, .font, .type_ref, .icon, .image, .picture, .picture_chunk, .code, .code_region, .code_import, .code_fixup, .tag_store, .tag_entry, .variant, .icon_edit, .icon_layer, .print, .metafile, .metafile_record, .text_record, .c_heap, .directory, .directory_entry };

    pub const Marks = [filled.len]usize;

    pub fn mark(b: *const Builder) Marks {
        var m: Marks = undefined;
        inline for (filled, 0..) |t, i| m[i] = @field(b, @tagName(t)).items.len;
        return m;
    }

    pub fn restore(b: *Builder, m: Marks) void {
        inline for (filled, 0..) |t, i| @field(b, @tagName(t)).shrinkRetainingCapacity(m[i]);
        b.overrides.clearRetainingCapacity();
        for (b.deviation.items, 0..) |d, i| b.overrides.putAssumeCapacity(overrideKey(@fromBackingInt(d.rule), d.row), .{ .span = d.bytes, .row = @intCast(i) });
    }

    pub fn deinit(b: *Builder) void {
        inline for (filled) |t| @field(b, @tagName(t)).deinit(gpa);
        b.overrides.deinit(gpa);
        b.pool.deinit(gpa);
        for (b.inners.items) |d| d.release();
        b.inners.deinit(gpa);
        b.stored_len.deinit(gpa);
    }

    pub fn bytes(b: *Builder, data: []const u8) error{ OutOfMemory, TooLarge }!Span {
        const at = b.pool.items.len;
        if (at + data.len > std.math.maxInt(u32)) return error.TooLarge;
        try b.pool.appendSlice(gpa, data);
        return .{ .at = @intCast(at), .len = @intCast(data.len) };
    }

    pub fn deviate(b: *Builder, rule: rules.Rule, table: Table, row: u32, data: []const u8) error{ OutOfMemory, TooLarge }!void {
        const span = try b.bytes(data);
        try b.deviateSpan(rule, table, row, span);
    }

    pub fn deviateSpan(b: *Builder, rule: rules.Rule, table: Table, row: u32, span: Span) error{OutOfMemory}!void {
        const index: u32 = @intCast(b.deviation.items.len);
        try b.deviation.append(gpa, .{ .rule = @backingInt(rule), .table = table.id(), .row = row, .bytes = span });
        try b.overrides.put(gpa, overrideKey(rule, row), .{ .span = span, .row = index });
    }

    pub fn finish(b: *Builder) error{OutOfMemory}!*Doc {
        const doc = try gpa.create(Doc);
        doc.* = .{ .refs = .init(1), .tables = @splat(null), .pool = null, .inners = null };
        errdefer doc.release();
        inline for (filled) |t| {
            const list = &@field(b, @tagName(t));
            if (list.items.len != 0) {
                const items = try list.toOwnedSlice(gpa);
                doc.tables[t.id()] = try Block.fromSlice(rows.Row(t), items);
            }
        }
        if (b.pool.items.len != 0) {
            const len = b.pool.items.len;
            const allocation = try gpa.realloc(b.pool.allocatedSlice(), len + b.packed_text_bound);
            b.pool = .empty;
            doc.pool = try Pool.withSpare(allocation, len);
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
