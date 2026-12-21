const std = @import("std");
const row_types = @import("rows.zig");
const rules = @import("rules.zig");
const graph = @import("graph.zig");
const lazy = @import("lazy.zig");
const emit_file = @import("emit.zig");
const lib = @import("labwright_rsrc.zig");
const Table = row_types.Table;
const Span = row_types.Span;
const Refs = std.atomic.Value(u32);

pub const gpa = std.heap.c_allocator;
pub const DeriveError = error{ OutOfMemory, TooLarge, Damaged };
pub const row_align = 4;

comptime {
    if (@as(Table, @fromBackingInt(Table.stored_count)) != .fault) @compileError("fault is not the table that follows the stored tables");
    for (0..Table.stored_count + 1) |i| {
        const t: Table = @fromBackingInt(i);
        if (@alignOf(row_types.Row(t)) != row_align) @compileError("a stored row is not 4-aligned");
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
    stored_pool: ?*Pool,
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
    pub fn open(doc: *const Doc, section: lib.Ref(.section)) ?*Doc {
        const found = doc.openSection(@backingInt(section)) orelse return null;
        found.retain();
        return found;
    }

    /// The rows of a stored table, which cannot fail, or of a derived table, computed on first
    /// request; `error.OutOfMemory`, or `error.TooLarge` when a derived table or the pool would pass
    /// 4 GiB. A catalog table is read with `catalog`.
    pub fn rows(doc: *const Doc, comptime t: Table) lib.RowsOf(t) {
        if (comptime lib.layerOf(t) == .catalog) @compileError(@tagName(t) ++ " is a catalog table: read it with catalog(." ++ @tagName(t) ++ ")");
        if (comptime t.isStored()) return lazy.held(doc, t).asRows(t);
        return (try lazy.table(doc, t)).asRows(t);
    }

    /// The bytes of the rows of table `t`, stored or derived, as `lw_rows` gives them. Fails as `rows` does.
    pub fn rowBytes(doc: *const Doc, t: Table) lib.Error![]align(row_align) const u8 {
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
    pub fn text(doc: *const Doc, span: lib.TextSpan) lib.Error![]const u8 {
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
    /// in non-decreasing order (`types.metaOf(t).sorted`). Fails as `rows` does.
    pub fn rowsBy(doc: *const Doc, comptime t: Table, comptime field: []const u8, value: @FieldType(lib.Row(t), field)) lib.RowsOf(t) {
        comptime {
            for (lib.api.metaOf(t).sorted) |name| {
                if (std.mem.eql(u8, name, field)) break;
            } else @compileError(@tagName(t) ++ "." ++ field ++ " is not sorted");
        }
        const all = if (comptime t.isStored()) doc.rows(t) else try doc.rows(t);
        const Order = struct {
            fn below(key: u64, r: lib.Row(t)) std.math.Order {
                return std.math.order(key, sortKey(@field(r, field)));
            }
            fn above(key: u64, r: lib.Row(t)) std.math.Order {
                return if (sortKey(@field(r, field)) <= key) .gt else .lt;
            }
        };
        const key = sortKey(value);
        const lo = std.sort.lowerBound(lib.Row(t), all, key, Order.below);
        const hi = lo + std.sort.lowerBound(lib.Row(t), all[lo..], key, Order.above);
        return all[lo..hi];
    }

    /// The row of `t` whose key is `key`, or null.
    pub fn find(doc: *const Doc, comptime t: Table, key: lib.Key(t)) lib.Error!?lib.Ref(t) {
        return if (try lazy.find(doc, t, lib.api.table.packKey(lib.api, t, key))) |r| .of(r) else null;
    }

    /// The file the stored tables describe, as `lw_emit` writes it. `error.TooLarge` when it would
    /// pass 4 GiB; `error.Damaged` when the stored tables do not describe a file, which no document
    /// that `parse` or an edit gives has. The bytes are allocated with `allocator` and belong to the
    /// caller, who frees them with `allocator.free`.
    pub fn emit(doc: *const Doc, allocator: std.mem.Allocator, form: lib.EmitForm) lib.EmitError![]u8 {
        var p = try emit_file.plan(doc, form);
        defer p.deinit();
        const out = try allocator.alloc(u8, @intCast(p.total));
        errdefer allocator.free(out);
        try emit_file.write(&p, out);
        return out;
    }

    pub fn get(doc: *const Doc, comptime t: Table) []const row_types.Row(t) {
        const block = doc.tables[t.id()] orelse return &.{};
        const ptr: [*]const row_types.Row(t) = @ptrCast(block.bytes.ptr);
        return ptr[0..block.count];
    }

    pub fn count(doc: *const Doc, t: Table) u32 {
        const block = doc.tables[t.id()] orelse return 0;
        return block.count;
    }

    pub fn poolBytes(doc: *const Doc) []const u8 {
        const stored = doc.stored_pool orelse return &.{};
        return stored.bytes;
    }

    pub fn bytesOf(doc: *const Doc, span: Span) []const u8 {
        return doc.pool()[span.at..][0..span.len];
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

fn sortKey(v: anytype) u64 {
    return switch (@typeInfo(@TypeOf(v))) {
        .@"enum" => @backingInt(v),
        else => v,
    };
}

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
    file: std.ArrayList(row_types.File) = .empty,
    section: std.ArrayList(row_types.Section) = .empty,
    @"opaque": std.ArrayList(row_types.Opaque) = .empty,
    deviation: std.ArrayList(row_types.Deviation) = .empty,
    heap: std.ArrayList(row_types.Heap) = .empty,
    record: std.ArrayList(row_types.Record) = .empty,
    item: std.ArrayList(row_types.Item) = .empty,
    fault: std.ArrayList(row_types.Fault) = .empty,
    word: std.ArrayList(row_types.Word) = .empty,
    text: std.ArrayList(row_types.Text) = .empty,
    type_pool: std.ArrayList(row_types.TypePool) = .empty,
    type: std.ArrayList(row_types.Type) = .empty,
    type_map: std.ArrayList(row_types.TypeMap) = .empty,
    type_map_entry: std.ArrayList(row_types.TypeMapEntry) = .empty,
    heap_type_list: std.ArrayList(row_types.HeapTypeList) = .empty,
    data_space: std.ArrayList(row_types.DataSpace) = .empty,
    data_slot: std.ArrayList(row_types.DataSlot) = .empty,
    link_list: std.ArrayList(row_types.LinkList) = .empty,
    link: std.ArrayList(row_types.Link) = .empty,
    link_part: std.ArrayList(row_types.LinkPart) = .empty,
    text_block: std.ArrayList(row_types.TextBlock) = .empty,
    number_block: std.ArrayList(row_types.NumberBlock) = .empty,
    number_record: std.ArrayList(row_types.NumberRecord) = .empty,
    digest: std.ArrayList(row_types.Digest) = .empty,
    version: std.ArrayList(row_types.Version) = .empty,
    save_record: std.ArrayList(row_types.SaveRecord) = .empty,
    history: std.ArrayList(row_types.History) = .empty,
    font_table: std.ArrayList(row_types.FontTable) = .empty,
    font: std.ArrayList(row_types.Font) = .empty,
    type_ref: std.ArrayList(row_types.TypeRef) = .empty,
    icon: std.ArrayList(row_types.Icon) = .empty,
    image: std.ArrayList(row_types.Image) = .empty,
    picture: std.ArrayList(row_types.Picture) = .empty,
    picture_chunk: std.ArrayList(row_types.PictureChunk) = .empty,
    code: std.ArrayList(row_types.Code) = .empty,
    code_region: std.ArrayList(row_types.CodeRegion) = .empty,
    code_import: std.ArrayList(row_types.CodeImport) = .empty,
    code_fixup: std.ArrayList(row_types.CodeFixup) = .empty,
    tag_store: std.ArrayList(row_types.TagStore) = .empty,
    tag_entry: std.ArrayList(row_types.TagEntry) = .empty,
    variant: std.ArrayList(row_types.Variant) = .empty,
    icon_edit: std.ArrayList(row_types.IconEdit) = .empty,
    icon_layer: std.ArrayList(row_types.IconLayer) = .empty,
    print: std.ArrayList(row_types.Print) = .empty,
    metafile: std.ArrayList(row_types.Metafile) = .empty,
    metafile_record: std.ArrayList(row_types.MetafileRecord) = .empty,
    text_record: std.ArrayList(row_types.TextRecord) = .empty,
    c_heap: std.ArrayList(row_types.CHeap) = .empty,
    directory: std.ArrayList(row_types.Directory) = .empty,
    directory_entry: std.ArrayList(row_types.DirectoryEntry) = .empty,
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
        doc.* = .{ .refs = .init(1), .tables = @splat(null), .stored_pool = null, .inners = null };
        errdefer doc.release();
        inline for (filled) |t| {
            const list = &@field(b, @tagName(t));
            if (list.items.len != 0) {
                const items = try list.toOwnedSlice(gpa);
                doc.tables[t.id()] = try Block.fromSlice(row_types.Row(t), items);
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
