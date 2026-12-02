const std = @import("std");
const lw = @import("labwright_rsrc");
const store_file = @import("store.zig");
const container = @import("container.zig");
const heap = @import("heap.zig");
const emit = @import("emit.zig");
const deflate = @import("deflate.zig");
const Cell = store_file.Cell;
const Store = store_file.Store;
const Error = emit.Error;

pub const max_image_depth = lw.tables.max_instance_depth;

pub const Tag = enum(u32) {
    bdhb = fourCc("BDHb"),
    fphb = fourCc("FPHb"),
    vins = fourCc("VINS"),
    _,

    fn of(word: u32) Tag {
        return @fromBackingInt(@intCast(word));
    }
};

fn fourCc(comptime text: *const [4]u8) u32 {
    return std.mem.readInt(u32, text, .big);
}

pub const Options = struct {
    gate: bool = true,
    depth: usize = max_image_depth,
    heaps: bool = true,
};

pub const Stats = struct {
    images: u64 = 0,
    container_fallbacks: u64 = 0,
    opaque_images: u64 = 0,
    envelopes: u64 = 0,
    heap: heap.Counts = .{},

    pub fn add(into: *Stats, from: Stats) void {
        const own = @typeInfo(Stats).@"struct";
        inline for (own.field_names, own.field_types) |name, T| {
            if (T == u64) @field(into, name) += @field(from, name);
        }
        const counts = @typeInfo(heap.Counts).@"struct";
        inline for (counts.field_names) |name| {
            if (comptime std.mem.eql(u8, name, "deepest")) {
                into.heap.deepest = @max(into.heap.deepest, from.heap.deepest);
            } else {
                @field(into.heap, name) += @field(from.heap, name);
            }
        }
    }
};

const Section = struct { cell: Cell, flags: container.SectionFlags };

pub const Parser = struct {
    store: *Store,
    codec: *deflate.Codec,
    options: Options,
    stats: *Stats,
    heaps: heap.Decoder,
    scratch: std.ArrayList(u8) = .empty,

    pub fn init(store: *Store, codec: *deflate.Codec, options: Options, stats: *Stats) Parser {
        return .{ .store = store, .codec = codec, .options = options, .stats = stats, .heaps = .{ .store = store, .gate = options.gate, .counts = &stats.heap } };
    }

    pub fn deinit(p: *Parser) void {
        p.heaps.deinit();
        p.scratch.deinit(p.store.gpa);
    }

    fn decodes(p: *const Parser, tag: Tag, depth: usize) bool {
        return switch (tag) {
            .bdhb, .fphb => true,
            .vins => depth < p.options.depth,
            _ => false,
        };
    }

    fn body(p: *Parser, tag: Tag, b: []const u8, depth: usize) Error!Cell {
        switch (tag) {
            .bdhb, .fphb => if (p.options.heaps) return p.heaps.body(b),
            .vins => if (depth < p.options.depth and std.mem.startsWith(u8, b, container.magic)) {
                if (try p.image(b, depth + 1)) |nested| return nested;
            },
            _ => {},
        }
        return p.store.data(.@"opaque", 0, 0, b);
    }

    fn section(p: *Parser, entry: container.Entry, depth: usize) Error!Section {
        const s = p.store;
        const tag = Tag.of(entry.tag);
        const payload = entry.stored;
        const compressed: container.SectionFlags = .{ .compressed = true };
        if (deflate.Codec.declared(payload)) |n| {
            if (!p.decodes(tag, depth)) {
                const mark = s.mark();
                const reserved = try s.reserveBytes(n);
                if (try p.codec.inflate(payload, reserved.bytes)) {
                    p.stats.envelopes += 1;
                    return .{ .cell = .{ .kind = .@"opaque", .a = reserved.at, .b = @intCast(n) }, .flags = compressed };
                }
                s.rollback(mark);
            } else if (tag == .vins) {
                const inflated = try s.gpa.alloc(u8, n);
                defer s.gpa.free(inflated);
                if (try p.codec.inflate(payload, inflated)) {
                    p.stats.envelopes += 1;
                    return .{ .cell = try p.body(tag, inflated, depth), .flags = compressed };
                }
            } else {
                p.scratch.clearRetainingCapacity();
                const inflated = try p.scratch.addManyAsSlice(s.gpa, n);
                if (try p.codec.inflate(payload, inflated)) {
                    p.stats.envelopes += 1;
                    return .{ .cell = try p.body(tag, inflated, depth), .flags = compressed };
                }
            }
        }
        return .{ .cell = try p.body(tag, payload, depth), .flags = .{} };
    }

    pub fn image(p: *Parser, file: []const u8, depth: usize) Error!?Cell {
        const s = p.store;
        const gpa = s.gpa;
        var layout = try container.read(gpa, file) orelse return null;
        defer layout.deinit(gpa);
        const mark = s.mark();
        const before = p.stats.*;
        const n = layout.entries.len;
        const bodies = try gpa.alloc(Cell, n);
        defer gpa.free(bodies);
        const flags = try gpa.alloc(container.SectionFlags, n);
        defer gpa.free(flags);
        const stored = try gpa.alloc([]const u8, n);
        defer gpa.free(stored);
        for (layout.entries, bodies, flags, stored) |entry, *b, *f, *raw| {
            const decoded = try p.section(entry, depth);
            b.* = decoded.cell;
            f.* = decoded.flags;
            raw.* = entry.stored;
        }
        const decoded = try container.build(s, &layout, bodies, flags);
        if (p.options.gate and !try reproduces(s, decoded, stored, file)) {
            s.rollback(mark);
            p.stats.* = before;
            p.stats.container_fallbacks += 1;
            return null;
        }
        p.stats.images += 1;
        return decoded;
    }
};

fn reproduces(s: *const Store, image: Cell, stored: []const []const u8, file: []const u8) Error!bool {
    var sink: emit.Compare = .{ .expected = file };
    var e: emit.Encoder(emit.Compare) = .{ .store = s, .sink = &sink, .mode = .inflated, .passthrough = stored };
    e.cell(image, container.ledger_tag) catch |err| switch (err) {
        error.Differs, error.Malformed, error.TooLarge => return false,
        else => |other| return other,
    };
    return sink.len == file.len;
}

fn readable(file: []const u8) bool {
    const today = lw.container;
    if (file.len > today.max_file_len or file.len < container.header_size or !today.hasMagic(file)) return false;
    const info: u64 = std.mem.readInt(u32, file[@backingInt(container.At.info_offset)..][0..container.word_size], .big);
    if (info + today.info.name_table_rel > file.len) return false;
    const count_at = info + std.mem.readInt(u32, file[@intCast(info + today.info.block_list_rel)..][0..container.word_size], .big);
    if (count_at + container.word_size > file.len) return false;
    return std.mem.readInt(u32, file[@intCast(count_at)..][0..container.word_size], .big) <= today.max_block_count;
}

pub fn parse(store: *Store, codec: *deflate.Codec, file: []const u8, options: Options, stats: *Stats) (Error || error{Refused})!u32 {
    store.expectBytes(file.len);
    var p: Parser = .init(store, codec, options, stats);
    defer p.deinit();
    const root = try p.image(file, 0) orelse whole: {
        if (!readable(file)) return error.Refused;
        stats.opaque_images += 1;
        break :whole try store.data(.@"opaque", 0, 0, file);
    };
    return store.commit(root);
}
