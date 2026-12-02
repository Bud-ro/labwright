const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const store_file = @import("store.zig");
const heap = @import("heap.zig");
const container = @import("container.zig");
const Cell = store_file.Cell;
const Store = store_file.Store;
const Chunks = store_file.Chunks;
const Error = store_file.Error;

const bounds_id = lw.catalogue.HeapOpcode.bounds.byte();
const caption_id = lw.catalogue.HeapOpcode.caption.byte();
const ref_lead_mask = 0xfc;
const half_word_bits = 16;

pub const NodeFlags = packed struct(u32) {
    bounds: bool = false,
    label: bool = false,
    reserved: u30 = 0,
};

pub const Node = extern struct {
    oid: u32 = 0,
    class: u32 = 0,
    flags: NodeFlags = .{},
    top: i32 = 0,
    left: i32 = 0,
    bottom: i32 = 0,
    right: i32 = 0,
    label_at: u32 = 0,
    label_len: u32 = 0,
    refs_at: u32 = 0,
    refs_len: u32 = 0,
    kids_at: u32 = 0,
    kids_len: u32 = 0,
    bounds_steps_at: u32 = 0,
    bounds_steps_len: u32 = 0,
    label_steps_at: u32 = 0,
    label_steps_len: u32 = 0,
    open_depth: u32 = 0,
};

pub const Link = enum(u32) { target, steps_at, steps_len };
pub const link_words: u32 = std.enums.values(Link).len;

pub const HeapEntry = extern struct {
    tag: u32,
    index: u32,
    node: u32,
    steps_at: u32,
    steps_len: u32,
};

pub const Slots = extern struct {
    slots: [*]const usize,
    count: u32,
    shift: u32,
};

fn slotsOf(c: anytype) Slots {
    const C = @TypeOf(c.*);
    return .{ .slots = @ptrCast(c.slots.items.ptr), .count = @intCast(c.slots.items.len), .shift = @ctz(C.per_chunk) };
}

fn isObject(s: *const Store, nest: Cell) bool {
    const first = firstLeaf(s, nest) orelse return false;
    return first.cell.kind == .open and first.cell.lead <= lw.heap.lead.header_last;
}

const Leaf = struct { cell: Cell, depth: u32 };

fn firstLeaf(s: *const Store, c: Cell) ?Leaf {
    var at = c;
    var depth: u32 = 0;
    while (true) {
        const kids = s.run(at);
        if (kids.len == 0) return null;
        at = kids[0];
        depth += 1;
        if (at.kind != .chunk) return .{ .cell = at, .depth = depth };
    }
}

fn printable(text: []const u8) bool {
    if (text.len == 0) return false;
    for (text) |byte| {
        if ((byte < lw.bytes.printable_first and byte != '\t' and byte != '\n' and byte != '\r') or byte >= lw.bytes.printable_end) return false;
    }
    return true;
}

pub const Outline = struct {
    gpa: Allocator,
    nodes: Chunks(Node, store_file.cell_chunk_shift, store_file.first_cell_chunk_shift) = .{},
    words: Chunks(u32, store_file.cell_chunk_shift, store_file.first_cell_chunk_shift) = .{},
    steps: Chunks(u8, store_file.byte_chunk_shift, store_file.first_byte_chunk_shift) = .{},
    memo: std.AutoHashMapUnmanaged(u64, u32) = .empty,
    path: std.ArrayList(u8) = .empty,
    kids: std.ArrayList(u32) = .empty,
    refs: std.ArrayList(u32) = .empty,
    heaps: std.ArrayList(HeapEntry) = .empty,
    store: *const Store = undefined,
    built: u64 = 0,

    pub fn init(gpa: Allocator) Outline {
        return .{ .gpa = gpa };
    }

    pub fn deinit(o: *Outline) void {
        o.nodes.deinit(o.gpa);
        o.words.deinit(o.gpa);
        o.steps.deinit(o.gpa);
        o.memo.deinit(o.gpa);
        o.path.deinit(o.gpa);
        o.kids.deinit(o.gpa);
        o.refs.deinit(o.gpa);
        o.heaps.deinit(o.gpa);
    }

    pub fn node(o: *const Outline, at: u32) Node {
        return o.nodes.ptr(at)[0];
    }

    pub fn wordsAt(o: *const Outline, at: u32, n: u32) []const u32 {
        if (n == 0) return &.{};
        return o.words.ptr(at)[0..n];
    }

    pub fn stepsAt(o: *const Outline, at: u32, n: u32) []const u8 {
        if (n == 0) return &.{};
        return o.steps.ptr(at)[0..n];
    }

    pub fn nodeSlots(o: *const Outline) Slots {
        return slotsOf(&o.nodes);
    }

    pub fn wordSlots(o: *const Outline) Slots {
        return slotsOf(&o.words);
    }

    pub fn stepSlots(o: *const Outline) Slots {
        return slotsOf(&o.steps);
    }

    fn key(c: Cell) u64 {
        return @as(u64, c.a) << 32 | c.b;
    }

    fn persist(o: *Outline, steps: []const u8) Error!u32 {
        return o.steps.put(o.gpa, steps);
    }

    pub fn nodeOf(o: *Outline, s: *const Store, c: Cell) Error!u32 {
        o.store = s;
        return o.build(c, c.kind == .nest);
    }

    fn build(o: *Outline, c: Cell, object: bool) Error!u32 {
        if (o.memo.get(key(c))) |hit| return hit;
        const gpa = o.gpa;
        var n: Node = .{};
        if (object) {
            const open = firstLeaf(o.store, c).?;
            n.oid = open.cell.b;
            n.class = open.cell.a;
            n.open_depth = open.depth;
        }
        const kids_base = o.kids.items.len;
        const refs_base = o.refs.items.len;
        const path_base = o.path.items.len;
        defer {
            o.kids.shrinkRetainingCapacity(kids_base);
            o.refs.shrinkRetainingCapacity(refs_base);
        }
        try o.scan(c, &n, object, path_base);
        n.kids_len = @intCast((o.kids.items.len - kids_base) / link_words);
        n.kids_at = try o.words.put(gpa, o.kids.items[kids_base..]);
        n.refs_len = @intCast((o.refs.items.len - refs_base) / link_words);
        n.refs_at = try o.words.put(gpa, o.refs.items[refs_base..]);
        const at = try o.nodes.put(gpa, &.{n});
        try o.memo.put(gpa, key(c), at);
        o.built += 1;
        return at;
    }

    fn scan(o: *Outline, c: Cell, n: *Node, skip_first: bool, base: usize) Error!void {
        const gpa = o.gpa;
        var skip = skip_first;
        for (o.store.run(c), 0..) |kid, i| {
            try o.path.append(gpa, @intCast(i));
            defer o.path.items.len -= 1;
            if (kid.kind == .chunk) {
                try o.scan(kid, n, skip, base);
                skip = false;
                continue;
            }
            if (skip) {
                skip = false;
                continue;
            }
            const id = heap.HeapTag.of(kid).id;
            switch (kid.kind) {
                .nest => if (isObject(o.store, kid)) {
                    const steps = o.path.items[base..];
                    const at = try o.persist(steps);
                    const len: u32 = @intCast(steps.len);
                    const child = try o.build(kid, true);
                    try o.kids.appendSlice(gpa, &.{ child, at, len });
                } else try o.scan(kid, n, true, base),
                .rect => if (!n.flags.bounds and kid.lead == @backingInt(heap.Lead.counted) and id == bounds_id) {
                    n.flags.bounds = true;
                    n.top = @as(i16, @bitCast(@as(u16, @truncate(kid.a >> half_word_bits))));
                    n.left = @as(i16, @bitCast(@as(u16, @truncate(kid.a))));
                    n.bottom = @as(i16, @bitCast(@as(u16, @truncate(kid.b >> half_word_bits))));
                    n.right = @as(i16, @bitCast(@as(u16, @truncate(kid.b))));
                    n.bounds_steps_at = try o.persist(o.path.items[base..]);
                    n.bounds_steps_len = @intCast(o.path.items.len - base);
                },
                .string => if (!n.flags.label and kid.lead == @backingInt(heap.Lead.counted) and id == caption_id and printable(o.store.bytesOf(kid))) {
                    n.flags.label = true;
                    n.label_at = kid.a;
                    n.label_len = kid.b;
                    n.label_steps_at = try o.persist(o.path.items[base..]);
                    n.label_steps_len = @intCast(o.path.items.len - base);
                },
                .ref => if (kid.lead & ref_lead_mask == @backingInt(heap.Lead.ref)) {
                    const steps = o.path.items[base..];
                    try o.refs.appendSlice(gpa, &.{ kid.a, try o.persist(steps), @intCast(steps.len) });
                },
                else => {},
            }
        }
    }

    pub fn version(o: *Outline, s: *const Store, image: Cell) Error![]const HeapEntry {
        o.store = s;
        o.heaps.clearRetainingCapacity();
        if (image.kind != .image) return o.heaps.items;
        o.path.clearRetainingCapacity();
        try o.path.append(o.gpa, @backingInt(container.ImageChild.blocks));
        try o.blocks(s.run(image)[@backingInt(container.ImageChild.blocks)]);
        return o.heaps.items;
    }

    fn blocks(o: *Outline, list: Cell) Error!void {
        for (o.store.run(list), 0..) |block, i| {
            try o.path.append(o.gpa, @intCast(i));
            defer o.path.items.len -= 1;
            if (block.kind == .chunk) {
                try o.blocks(block);
                continue;
            }
            const parts = o.store.run(block);
            try o.path.append(o.gpa, @backingInt(container.BlockChild.sections));
            defer o.path.items.len -= 1;
            var index: u32 = 0;
            try o.sections(parts[@backingInt(container.BlockChild.tag)].a, parts[@backingInt(container.BlockChild.sections)], &index);
        }
    }

    fn sections(o: *Outline, tag: u32, list: Cell, index: *u32) Error!void {
        for (o.store.run(list), 0..) |section, i| {
            try o.path.append(o.gpa, @intCast(i));
            defer o.path.items.len -= 1;
            if (section.kind == .chunk) {
                try o.sections(tag, section, index);
                continue;
            }
            defer index.* += 1;
            const body = o.store.run(section)[@backingInt(container.SectionChild.body)];
            if (body.kind != .heap) continue;
            try o.path.append(o.gpa, @backingInt(container.SectionChild.body));
            defer o.path.items.len -= 1;
            const steps = try o.persist(o.path.items);
            const len: u32 = @intCast(o.path.items.len);
            const saved = o.path.items.len;
            const root = try o.build(body, false);
            std.debug.assert(o.path.items.len == saved);
            try o.heaps.append(o.gpa, .{ .tag = tag, .index = index.*, .node = root, .steps_at = steps, .steps_len = len });
        }
    }
};
