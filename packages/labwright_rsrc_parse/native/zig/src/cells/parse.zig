const std = @import("std");
const lw = @import("labwright_rsrc");
const store_file = @import("store.zig");
const container = @import("container.zig");
const heap = @import("heap.zig");
const emit = @import("emit.zig");
const deflate = @import("deflate.zig");
const record = @import("record.zig");
const layouts = @import("layouts.zig");
const links = @import("links.zig");
const types = @import("types.zig");
const context_file = @import("context.zig");
const summary_file = @import("summary.zig");
const Summary = summary_file.DerivedObjectSummary;
const Context = context_file.Context;
const Cell = store_file.Cell;
const Store = store_file.Store;
const Error = emit.Error;

pub const max_image_depth = lw.tables.max_instance_depth;

pub const Tag = enum(u32) {
    bdhb = fourCc("BDHb"),
    fphb = fourCc("FPHb"),
    vins = fourCc("VINS"),
    vctp = fourCc("VCTP"),
    conp = fourCc("CONP"),
    cpc2 = fourCc("CPC2"),
    fptd = fourCc("FPTD"),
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
    sections: bool = true,
    summary: ?*Summary = null,
};

pub const Family = enum { links, types, layouts };

pub const Outcomes = struct {
    sections: u64 = 0,
    decoded: u64 = 0,
    declined: u64 = 0,
    uncovered: u64 = 0,
    fallbacks: u64 = 0,
    regated: u64 = 0,
};

pub const Rung4 = struct {
    families: std.EnumArray(Family, Outcomes) = .initFill(.{}),
    links_stopped: u64 = 0,
    links_unversioned: u64 = 0,
    types: std.EnumArray(types.Frame, types.Counts) = .initFill(.{}),

    fn add(into: *Rung4, from: *const Rung4) void {
        for (std.enums.values(Family)) |f| {
            const to = into.families.getPtr(f);
            const other = from.families.get(f);
            inline for (@typeInfo(Outcomes).@"struct".field_names) |name| @field(to, name) += @field(other, name);
        }
        into.links_stopped += from.links_stopped;
        into.links_unversioned += from.links_unversioned;
        for (std.enums.values(types.Frame)) |frame| {
            const to = into.types.getPtr(frame);
            const other = from.types.get(frame);
            inline for (@typeInfo(types.Counts).@"struct".field_names) |name| @field(to, name) += @field(other, name);
        }
    }
};

pub const Stats = struct {
    images: u64 = 0,
    container_fallbacks: u64 = 0,
    opaque_images: u64 = 0,
    envelopes: u64 = 0,
    heap: heap.Counts = .{},
    rung4: Rung4 = .{},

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
        into.rung4.add(&from.rung4);
    }
};

const Section = struct { cell: Cell, flags: container.SectionFlags };

pub const Parser = struct {
    store: *Store,
    codec: *deflate.Codec,
    options: Options,
    stats: *Stats,
    heaps: heap.Decoder,
    builder: record.Builder,
    scratch: std.ArrayList(u8) = .empty,
    pixels: std.ArrayList(u8) = .empty,
    held: std.ArrayList(*Cell) = .empty,
    section_row: u32 = 0,

    pub fn init(store: *Store, codec: *deflate.Codec, options: Options, stats: *Stats) Parser {
        return .{ .store = store, .codec = codec, .options = options, .stats = stats, .heaps = .{ .store = store, .gate = options.gate, .counts = &stats.heap }, .builder = .{ .store = store } };
    }

    pub fn deinit(p: *Parser) void {
        p.heaps.deinit();
        p.builder.deinit();
        p.scratch.deinit(p.store.gpa);
        p.pixels.deinit(p.store.gpa);
        p.held.deinit(p.store.gpa);
    }

    fn holding(p: *Parser, c: Cell) Error!void {
        for (p.store.runMut(c)) |*kid| switch (store_file.storageOf(kid.kind)) {
            .bytes => if (kid.b != 0) try p.held.append(p.store.gpa, kid),
            .run => try p.holding(kid.*),
            .value => {},
        };
    }

    fn byPool(_: void, x: *Cell, y: *Cell) bool {
        return x.a < y.a;
    }

    fn keepReferenced(p: *Parser, at: u32, len: u32, decoded: Cell) Error!void {
        const s = p.store;
        if (store_file.storageOf(decoded.kind) != .run or s.byteCount() != @as(u64, at) + len) return;
        p.held.clearRetainingCapacity();
        try p.holding(decoded);
        std.mem.sort(*Cell, p.held.items, {}, byPool);
        var end: u64 = at;
        for (p.held.items) |c| {
            if (c.a < end or @as(u64, c.a) + c.b > @as(u64, at) + len) return;
            end = @as(u64, c.a) + c.b;
        }
        const region = s.region(at, len);
        var next: u32 = 0;
        for (p.held.items) |c| {
            const from = c.a - at;
            if (from != next) std.mem.copyForwards(u8, region[next..][0..c.b], region[from..][0..c.b]);
            c.a = at + next;
            next += c.b;
        }
        _ = s.trimBytes(at, len, next);
    }

    fn familyOf(p: *const Parser, tag: Tag) ?Family {
        if (!p.options.sections) return null;
        if (links.holds(@backingInt(tag))) return .links;
        if (tag == .vctp) return .types;
        if (layouts.claims(@backingInt(tag)) or tag == .conp or tag == .cpc2 or tag == .fptd) return .layouts;
        return null;
    }

    fn attempt(p: *Parser, family: Family, tag: Tag, id: u32, ctx: *const Context, gated: bool) record.DecodeError!?Cell {
        const b = &p.builder;
        const r4 = &p.stats.rung4;
        switch (family) {
            .links => {
                var d: links.Decoder = .{ .b = b };
                const decoded = try d.decode(ctx.linkVersion(id), gated);
                switch (decoded.outcome) {
                    .walked, .short => {},
                    .stopped => r4.links_stopped += 1,
                    .unversioned => r4.links_unversioned += 1,
                }
                return decoded.cell;
            },
            .types => {
                var d: types.Decoder = .{ .b = b, .frame = .pool, .counts = r4.types.getPtr(.pool) };
                return try d.decode(gated);
            },
            .layouts => {
                if (layouts.layoutOf(@backingInt(tag), b.body, ctx.layoutVersion(id))) |layout| {
                    var d: layouts.Interpreter = .{ .b = b, .inflater = &p.codec.inflater, .pixels = &p.pixels };
                    return try d.decode(layout);
                }
                if (tag != .conp and tag != .cpc2 and tag != .fptd) return null;
                const frame = ctx.typeFrame(id) orelse return error.Stop;
                var d: types.Decoder = .{ .b = b, .frame = frame, .top_level = types.inline_top_level, .counts = r4.types.getPtr(if (frame == .pool) .inline_in_pool else .inline_pool) };
                return try d.decode(gated);
            },
        }
    }

    pub fn decodeSection(p: *Parser, tag: Tag, id: u32, at: u32, len: u32, ctx: *const Context) Error!Cell {
        const s = p.store;
        const whole: Cell = .{ .kind = .@"opaque", .a = at, .b = len };
        const family = p.familyOf(tag) orelse return whole;
        const outcomes = p.stats.rung4.families.getPtr(family);
        outcomes.sections += 1;
        const bytes = s.bytesOf(whole);
        const mark = s.mark();
        const before = p.stats.rung4;
        var gated = false;
        while (true) : (gated = true) {
            p.builder.reset(at, bytes);
            const attempted = p.attempt(family, tag, id, ctx, gated) catch |err| switch (err) {
                error.Stop => {
                    s.rollback(mark);
                    p.stats.rung4 = before;
                    outcomes.declined += 1;
                    return whole;
                },
                else => |other| return other,
            };
            const decoded = attempted orelse {
                outcomes.uncovered += 1;
                return whole;
            };
            if (!p.options.gate or try record.reproduces(s, decoded, bytes, 0)) {
                outcomes.decoded += 1;
                if (gated) outcomes.regated += 1;
                try p.keepReferenced(at, len, decoded);
                return decoded;
            }
            s.rollback(mark);
            p.stats.rung4 = before;
            if (gated or family == .layouts) break;
        }
        outcomes.fallbacks += 1;
        return whole;
    }

    fn decodes(p: *const Parser, tag: Tag, depth: usize) bool {
        return switch (tag) {
            .bdhb, .fphb => true,
            .vins => depth < p.options.depth,
            else => false,
        };
    }

    fn heapBody(p: *Parser, tag: Tag, row: u32, b: []const u8) Error!Cell {
        const summary = p.options.summary orelse return p.heaps.body(b);
        summary.beginHeap(p.store, if (tag == .bdhb) .block_diagram else .front_panel, row);
        const decoded = p.heaps.visit(b, summary) catch |err| {
            summary.discard();
            return err;
        };
        try summary.endHeap();
        return decoded;
    }

    fn body(p: *Parser, tag: Tag, id: u32, row: u32, b: []const u8, depth: usize, ctx: *const Context) Error!Cell {
        switch (tag) {
            .bdhb, .fphb => if (p.options.heaps) return p.heapBody(tag, row, b),
            .vins => if (depth < p.options.depth and std.mem.startsWith(u8, b, container.magic)) {
                if (try p.image(b, depth + 1)) |nested| return nested;
            },
            else => {},
        }
        const kept = try p.store.data(.@"opaque", 0, 0, b);
        return p.decodeSection(tag, id, kept.a, kept.b, ctx);
    }

    fn section(p: *Parser, entry: container.Entry, depth: usize, ctx: *const Context) Error!Section {
        const s = p.store;
        const tag = Tag.of(entry.tag);
        const row = p.section_row;
        p.section_row += 1;
        const payload = entry.stored;
        const compressed: container.SectionFlags = .{ .compressed = true };
        if (deflate.Codec.declared(payload)) |n| {
            if (!p.decodes(tag, depth)) {
                const mark = s.mark();
                const reserved = try s.reserveBytes(n);
                if (try p.codec.inflate(payload, reserved.bytes)) {
                    p.stats.envelopes += 1;
                    return .{ .cell = try p.decodeSection(tag, entry.id, reserved.at, @intCast(n), ctx), .flags = compressed };
                }
                s.rollback(mark);
            } else if (tag == .vins) {
                const inflated = try s.gpa.alloc(u8, n);
                defer s.gpa.free(inflated);
                if (try p.codec.inflate(payload, inflated)) {
                    p.stats.envelopes += 1;
                    return .{ .cell = try p.body(tag, entry.id, row, inflated, depth, ctx), .flags = compressed };
                }
            } else {
                p.scratch.clearRetainingCapacity();
                const inflated = try p.scratch.addManyAsSlice(s.gpa, n);
                if (try p.codec.inflate(payload, inflated)) {
                    p.stats.envelopes += 1;
                    return .{ .cell = try p.body(tag, entry.id, row, inflated, depth, ctx), .flags = compressed };
                }
            }
        }
        return .{ .cell = try p.body(tag, entry.id, row, payload, depth, ctx), .flags = .{} };
    }

    pub fn image(p: *Parser, file: []const u8, depth: usize) Error!?Cell {
        const s = p.store;
        const gpa = s.gpa;
        var layout = try container.read(gpa, file) orelse return null;
        defer layout.deinit(gpa);
        const mark = s.mark();
        const before = p.stats.*;
        const rows = p.section_row;
        const summarized = if (p.options.summary) |summary| summary.mark() else null;
        var ctx = try context_file.build(gpa, &layout);
        defer ctx.deinit();
        const n = layout.entries.len;
        const bodies = try gpa.alloc(Cell, n);
        defer gpa.free(bodies);
        const flags = try gpa.alloc(container.SectionFlags, n);
        defer gpa.free(flags);
        const stored = try gpa.alloc([]const u8, n);
        defer gpa.free(stored);
        for (layout.entries, bodies, flags, stored) |entry, *b, *f, *raw| {
            const decoded = try p.section(entry, depth, &ctx);
            b.* = decoded.cell;
            f.* = decoded.flags;
            raw.* = entry.stored;
        }
        const decoded = try container.build(s, &layout, bodies, flags);
        if (p.options.gate and !try reproduces(s, decoded, stored, file)) {
            s.rollback(mark);
            p.stats.* = before;
            p.section_row = rows;
            if (summarized) |m| p.options.summary.?.rollback(m);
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
