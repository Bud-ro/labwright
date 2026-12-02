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

const Doc = struct {
    store: cells.Store,
    codec: cells.Codec = .{},
    stats: cells.parse.Stats = .{},
    heaps: cells.heap.Decoder,

    fn create() error{OutOfMemory}!*Doc {
        const doc = try allocator.create(Doc);
        doc.* = .{ .store = .init(allocator), .heaps = undefined };
        doc.heaps = .{ .store = &doc.store, .gate = true, .counts = &doc.stats.heap };
        return doc;
    }

    fn destroy(doc: *Doc) void {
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

export fn lwc_add_heap(doc: *Doc, body: [*]const u8, len: usize, root: *u32) Status {
    const heap = doc.heaps.body(body[0..len]) catch |err| return statusOf(err);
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

export fn lwc_free(doc: ?*Doc) void {
    (doc orelse return).destroy();
}
