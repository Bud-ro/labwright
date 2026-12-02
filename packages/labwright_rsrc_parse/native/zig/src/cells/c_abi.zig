const std = @import("std");
const cells = @import("cells");
const Cell = cells.Cell;

const allocator = std.heap.c_allocator;

pub const Status = enum(c_int) { ok, out_of_memory, too_large, refused, malformed };

fn statusOf(err: anyerror) Status {
    return switch (err) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
        error.Refused => .refused,
        else => .malformed,
    };
}

pub const View = extern struct {
    cell_slots: [*]const [*]const Cell,
    cell_ends: [*]const u32,
    cell_slot_count: u32,
    byte_slot_count: u32,
    byte_slots: [*]const [*]const u8,
    byte_ends: [*]const u32,
};

pub const HeapRef = extern struct { root: u32, section: u32, kind: u32 };

const Doc = struct {
    store: cells.Store,
    codec: cells.Codec = .{},
    stats: cells.parse.Stats = .{},
    heaps: cells.heap.Decoder,
    summary: ?cells.summary.DerivedObjectSummary = null,
    editor: ?cells.edit.Editor = null,
    outline: ?cells.outline.Outline = null,

    fn create() error{OutOfMemory}!*Doc {
        const doc = try allocator.create(Doc);
        doc.* = .{ .store = .init(allocator), .heaps = undefined };
        doc.heaps = .{ .store = &doc.store, .gate = true, .counts = &doc.stats.heap };
        return doc;
    }

    fn summaryOf(doc: *Doc) *cells.summary.DerivedObjectSummary {
        if (doc.summary == null) doc.summary = .init(allocator);
        return &doc.summary.?;
    }

    fn editorOf(doc: *Doc) *cells.edit.Editor {
        if (doc.editor == null) doc.editor = .init(&doc.store, &doc.codec);
        return &doc.editor.?;
    }

    fn outlineOf(doc: *Doc) *cells.outline.Outline {
        if (doc.outline == null) doc.outline = .init(allocator);
        return &doc.outline.?;
    }

    fn destroy(doc: *Doc) void {
        if (doc.editor) |*editor| editor.deinit();
        if (doc.outline) |*outline| outline.deinit();
        if (doc.summary) |*summary| summary.deinit();
        doc.heaps.deinit();
        doc.codec.deinit();
        doc.store.deinit();
        allocator.destroy(doc);
    }
};

export fn lwc_parse(file: [*]const u8, len: usize, depth: u32, out: *?*Doc, root: *u32) Status {
    out.* = null;
    const doc = Doc.create() catch return .out_of_memory;
    root.* = cells.parse.parse(&doc.store, &doc.codec, file[0..len], .{ .depth = depth }, &doc.stats) catch |err| {
        doc.destroy();
        return statusOf(err);
    };
    out.* = doc;
    return .ok;
}

export fn lwc_new(out: *?*Doc) Status {
    out.* = Doc.create() catch return .out_of_memory;
    return .ok;
}

export fn lwc_add_heap(doc: *Doc, body: [*]const u8, len: usize, section: u32, kind: u32, root: *u32) Status {
    const heap_kind = std.enums.fromInt(cells.summary.HeapKind, kind) orelse return .malformed;
    const summary = doc.summaryOf();
    summary.beginHeap(&doc.store, heap_kind, section);
    const heap = doc.heaps.visit(body[0..len], summary) catch |err| {
        summary.discard();
        return statusOf(err);
    };
    summary.endHeap() catch |err| return statusOf(err);
    root.* = doc.store.commit(heap) catch |err| return statusOf(err);
    return .ok;
}

export fn lwc_view(doc: *const Doc, out: *View) void {
    const c = &doc.store.cells;
    const b = &doc.store.bytes;
    out.* = .{
        .cell_slots = c.slots.items.ptr,
        .cell_ends = c.ends.items.ptr,
        .cell_slot_count = @intCast(c.slots.items.len),
        .byte_slot_count = @intCast(b.slots.items.len),
        .byte_slots = b.slots.items.ptr,
        .byte_ends = b.ends.items.ptr,
    };
}

export fn lwc_summarize(doc: *Doc, heaps: [*]const HeapRef, count: usize, out: *cells.summary.View) Status {
    const summary = doc.summaryOf();
    for (heaps[0..count]) |h| {
        const kind = std.enums.fromInt(cells.summary.HeapKind, h.kind) orelse return .malformed;
        if (h.root >= doc.store.cellCount()) return .malformed;
        summary.heapOf(&doc.store, doc.store.cell(h.root), kind, h.section) catch |err| return statusOf(err);
    }
    summary.finish() catch |err| return statusOf(err);
    out.* = summary.view();
    return .ok;
}

export fn lwc_summary_shape(out: *[2]usize) void {
    out.* = .{ std.enums.values(cells.summary.Table).len, cells.summary.column_count };
}

pub const EditResult = extern struct { root: u32, cells: u32, bytes: u32 };

export fn lwc_edit(doc: *Doc, root: u32, program: [*]const u32, words: usize, bytes: [*]const u8, len: usize, out: *EditResult) Status {
    const outcome = doc.editorOf().apply(root, program[0..words], bytes[0..len]) catch |err| return statusOf(err);
    out.* = .{ .root = outcome.root, .cells = outcome.cells, .bytes = outcome.bytes };
    return .ok;
}

export fn lwc_emit(doc: *Doc, root: u32, mode: u32, out: ?[*]u8, cap: usize, len: *usize) Status {
    if (root >= doc.store.cellCount()) return .malformed;
    const image = doc.store.cell(root);
    const target = out orelse {
        len.* = cells.emit.bound(&doc.store, image, &doc.codec) catch |err| return statusOf(err);
        return .ok;
    };
    const chosen = std.enums.fromInt(cells.emit.Mode, mode) orelse return .malformed;
    if (chosen == .bound) return .malformed;
    len.* = cells.emit.emit(&doc.store, image, chosen, &doc.codec, target[0..cap]) catch |err| return statusOf(err);
    return .ok;
}

pub const OutlineView = extern struct {
    heaps: [*]const cells.outline.HeapEntry,
    heap_count: u32,
    built: u32,
    nodes: cells.outline.Slots,
    words: cells.outline.Slots,
    steps: cells.outline.Slots,
};

export fn lwc_outline(doc: *Doc, root: u32, out: *OutlineView) Status {
    if (root >= doc.store.cellCount()) return .malformed;
    const outline = doc.outlineOf();
    const before = outline.built;
    const heaps = outline.version(&doc.store, doc.store.cell(root)) catch |err| return statusOf(err);
    out.* = .{
        .heaps = heaps.ptr,
        .heap_count = @intCast(heaps.len),
        .built = @intCast(outline.built - before),
        .nodes = outline.nodeSlots(),
        .words = outline.wordSlots(),
        .steps = outline.stepSlots(),
    };
    return .ok;
}

export fn lwc_compact(doc: *Doc, roots: [*]u32, count: usize, out: *?*Doc) Status {
    out.* = null;
    const fresh = Doc.create() catch return .out_of_memory;
    var compactor: cells.edit.Compactor = .{ .from = &doc.store, .to = &fresh.store };
    defer compactor.deinit();
    for (roots[0..count]) |*root| {
        if (root.* >= doc.store.cellCount()) {
            fresh.destroy();
            return .malformed;
        }
        root.* = compactor.root(root.*) catch |err| {
            fresh.destroy();
            return statusOf(err);
        };
    }
    out.* = fresh;
    return .ok;
}

export fn lwc_free(doc: ?*Doc) void {
    (doc orelse return).destroy();
}
