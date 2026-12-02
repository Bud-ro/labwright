const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const cells = @import("cells");
const corpus = @import("corpus");
const Cell = cells.Cell;
const Store = cells.Store;
const store_file = cells.store;
const container = cells.container;
const heap = cells.heap;
const Ledger = cells.ledger.Ledger;
const Summary = cells.summary.DerivedObjectSummary;

const golden_file = "cells_ledger.txt";
const update_flag = "--update";
const plant_flag = "--plant=";
const max_threads = 64;
const max_reported = 20;
const failure_exit = 1;
const usage_exit = 2;
const max_golden_bytes = 1 << 20;

const Plant = enum { none, reserved, order, form, links, types, layouts };

const Law = enum { unreadable, inflated_identity, codec_round_trip, compressed_bits, uncompressed_identity, ledger_total, kept_whole, summary_fused, pool_referenced };

const Input = enum { corpus, deviated, class_control };

const Seen = struct {
    inputs: u64 = 0,
    accepted: u64 = 0,
    whole: u64 = 0,
    stale_copy: u64 = 0,
    dropped_pad: u64 = 0,
    trailer: u64 = 0,
    stale_heap_length: u64 = 0,
};

const class_extension = ".lvclass";
const private_data_open = "<Property Name=\"NI.LVClass.FlattenedPrivateDataCTL\" Type=\"Bin\">";
const private_data_close = "</Property>";
const flattened_first = 0x21;
const flattened_last = 0x60;
const flattened_bits = 6;
const flattened_window = 0x3fff;
const deviated_trailer = [_]u8{ 0, 0, 0, 0 };
const deviated_copy_shift = 4;
const byte_bits = @bitSizeOf(u8);
const law_word = @sizeOf(u32);

const Totals = struct {
    paths: u64 = 0,
    accepted: u64 = 0,
    refused: u64 = 0,
    file_bytes: u64 = 0,
    cell_bytes: u64 = 0,
    pool_bytes: u64 = 0,
    allocated_cells: u64 = 0,
    allocated_pool: u64 = 0,
    pool_used: u64 = 0,
    planted: u64 = 0,
    uncompressed: u64 = 0,
    summary_heaps: u64 = 0,
    summary_objects: u64 = 0,
    stats: cells.parse.Stats = .{},
    failures: std.EnumArray(Law, u64) = .initFill(0),
    seen: std.EnumArray(Input, Seen) = .initFill(.{}),

    fn add(into: *Totals, from: *const Totals) void {
        inline for (.{ "paths", "accepted", "refused", "file_bytes", "cell_bytes", "pool_bytes", "allocated_cells", "allocated_pool", "pool_used", "planted", "uncompressed", "summary_heaps", "summary_objects" }) |name| @field(into, name) += @field(from, name);
        into.stats.add(from.stats);
        for (std.enums.values(Law)) |law| into.failures.getPtr(law).* += from.failures.get(law);
        for (std.enums.values(Input)) |input| {
            const to = into.seen.getPtr(input);
            const other = from.seen.get(input);
            inline for (@typeInfo(Seen).@"struct".field_names) |name| @field(to, name) += @field(other, name);
        }
    }
};

const Worker = struct {
    pass: *Pass,
    totals: Totals = .{},
    ledger: Ledger,
    flags_x: std.ArrayList(bool) = .empty,
    flags_e: std.ArrayList(bool) = .empty,
    ranges: std.ArrayList(Range) = .empty,
    gaps: Gaps = .{},

    fn fail(w: *Worker, law: Law, path: []const u8) void {
        const seen = w.totals.failures.get(law);
        w.totals.failures.getPtr(law).* += 1;
        if (seen < max_reported) std.debug.print("FAIL {t}: {s}\n", .{ law, path });
    }

    fn referencedOnce(w: *Worker, s: *const Store, root: Cell) !bool {
        w.ranges.clearRetainingCapacity();
        try byteRanges(s, root, &w.ranges, w.pass.gpa);
        std.mem.sort(Range, w.ranges.items, {}, Range.less);
        var end: u64 = 0;
        var total: u64 = 0;
        for (w.ranges.items) |r| {
            if (r.at < end) return false;
            end = r.at + r.len;
            total += r.len;
        }
        return total == s.poolUsed();
    }

    fn run(w: *Worker) void {
        const pass = w.pass;
        while (true) {
            const at = pass.next.fetchAdd(1, .monotonic);
            if (at >= pass.paths.len) break;
            w.one(pass.paths[at]) catch |err| {
                std.debug.print("{s}: {t}\n", .{ pass.paths[at], err });
                pass.broken.store(true, .monotonic);
            };
        }
    }

    fn one(w: *Worker, path: []const u8) !void {
        const pass = w.pass;
        const gpa = pass.gpa;
        const file = try pass.root.readFileAlloc(pass.io, path, gpa, .limited(corpus.max_file_bytes));
        defer gpa.free(file);
        if (corpus.hasViExtension(path) or corpus.hasSnippetExtension(path)) {
            const image = lw.snippet.viBytes(file);
            w.totals.paths += 1;
            const reference = try w.check(image, path, .corpus) orelse return;
            defer gpa.free(reference);
            if (try deviated(gpa, reference)) |variant| {
                defer gpa.free(variant);
                if (try w.check(variant, path, .deviated)) |again| gpa.free(again);
            }
        } else if (try privateDataControl(gpa, file)) |control| {
            defer gpa.free(control);
            if (try w.check(control, path, .class_control)) |again| gpa.free(again);
        }
    }

    fn check(w: *Worker, image: []const u8, path: []const u8, input: Input) !?[]u8 {
        const pass = w.pass;
        const gpa = pass.gpa;
        const corpus_input = input == .corpus;
        const seen = w.totals.seen.getPtr(input);
        seen.inputs += 1;
        var store: Store = .init(gpa);
        defer store.deinit();
        var codec: cells.Codec = .{};
        defer codec.deinit();
        var stats: cells.parse.Stats = .{};
        var fused: Summary = .init(gpa);
        defer fused.deinit();
        const root_at = cells.parse.parse(&store, &codec, image, .{ .summary = &fused }, &stats) catch |err| switch (err) {
            error.Refused => {
                if (corpus_input) w.totals.refused += 1;
                std.debug.print("refused {t}: {s}\n", .{ input, path });
                if (!corpus_input) w.fail(.kept_whole, path);
                return null;
            },
            else => |other| return other,
        };
        seen.accepted += 1;
        if (corpus_input) {
            w.totals.accepted += 1;
            w.totals.stats.add(stats);
            w.totals.file_bytes += image.len;
            const held = footprint(&store, store.cell(root_at));
            w.totals.cell_bytes += (held.cells + 1) * @sizeOf(Cell);
            w.totals.pool_bytes += held.bytes;
            w.totals.allocated_cells += store.allocatedCells();
            w.totals.allocated_pool += store.allocatedPool();
            w.totals.pool_used += store.poolUsed();
        }

        var root = store.cell(root_at);
        if (!try w.referencedOnce(&store, root)) w.fail(.pool_referenced, path);
        var walked: Summary = .init(gpa);
        defer walked.deinit();
        var row: u32 = 0;
        try summarizeImage(&walked, &store, root, &row);
        try fused.finish();
        try walked.finish();
        if (!Summary.same(&fused, &walked)) w.fail(.summary_fused, path);
        if (corpus_input) {
            w.totals.summary_heaps += fused.heaps();
            w.totals.summary_objects += fused.objects();
        }
        if (stats.heap.stored_lengths != 0) seen.stale_heap_length += 1;
        if (root.kind == .image) {
            const kids = store.run(root);
            if (kids[@backingInt(container.ImageChild.info_header)].kind != .list) seen.stale_copy += 1;
            if (kids[@backingInt(container.ImageChild.info_pad)].kind != .list) seen.dropped_pad += 1;
            if (kids[@backingInt(container.ImageChild.trailer)].kind != .list) seen.trailer += 1;
        }
        if (root.kind == .@"opaque") {
            seen.whole += 1;
            if (!corpus_input) w.fail(.kept_whole, path);
            for ([_]cells.emit.Mode{ .inflated, .stored }) |mode| {
                const out = try cells.emit.emitAlloc(gpa, &store, root, mode, &codec);
                defer gpa.free(out);
                if (!std.mem.eql(u8, out, image)) w.fail(.uncompressed_identity, path);
            }
            return null;
        }

        w.flags_x.clearRetainingCapacity();
        w.gaps.start(false);
        const reference = inflatedImage(gpa, &codec.inflater, image, 0, &w.flags_x, &w.gaps) catch |err| switch (err) {
            error.Unreadable => {
                w.fail(.unreadable, path);
                return null;
            },
            else => |other| return other,
        };
        errdefer gpa.free(reference);

        if (corpus_input and pass.plant != .none) {
            if (try plant(&store, root, pass.plant)) |planted| {
                root = planted;
                w.totals.planted += 1;
            }
        }

        const inflated = cells.emit.emitAlloc(gpa, &store, root, .inflated, &codec) catch |err| switch (err) {
            error.OutOfMemory => return err,
            else => {
                w.fail(.inflated_identity, path);
                return reference;
            },
        };
        defer gpa.free(inflated);
        if (!std.mem.eql(u8, inflated, reference)) w.fail(.inflated_identity, path);

        const stored = cells.emit.emitAlloc(gpa, &store, root, .stored, &codec) catch |err| switch (err) {
            error.OutOfMemory => return err,
            else => {
                w.fail(.codec_round_trip, path);
                return reference;
            },
        };
        defer gpa.free(stored);
        w.flags_e.clearRetainingCapacity();
        w.gaps.start(true);
        const again = inflatedImage(gpa, &codec.inflater, stored, 0, &w.flags_e, &w.gaps) catch |err| switch (err) {
            error.Unreadable => {
                w.fail(.codec_round_trip, path);
                return reference;
            },
            else => |other| return other,
        };
        defer gpa.free(again);
        if (!std.mem.eql(u8, again, reference)) w.fail(.codec_round_trip, path);
        if (!std.mem.eql(bool, w.flags_x.items, w.flags_e.items)) w.fail(.compressed_bits, path);
        if (std.mem.indexOfScalar(bool, w.flags_x.items, true) == null) {
            if (corpus_input) w.totals.uncompressed += 1;
            if (!std.mem.eql(u8, stored, image)) w.fail(.uncompressed_identity, path);
        }

        if (!corpus_input) return reference;
        const before = w.ledger.len;
        var e: cells.emit.Encoder(Ledger) = .{ .store = &store, .sink = &w.ledger, .mode = .inflated };
        try e.cell(root, 0);
        if (w.ledger.len - before != reference.len) w.fail(.ledger_total, path);
        return reference;
    }
};

fn summarizeImage(summary: *Summary, s: *const Store, image: Cell, row: *u32) !void {
    if (image.kind != .image) return;
    var blocks = s.elements(s.run(image)[@backingInt(container.ImageChild.blocks)]);
    while (blocks.next()) |block| {
        const parts = s.run(block);
        const tag: cells.parse.Tag = @fromBackingInt(@intCast(parts[@backingInt(container.BlockChild.tag)].a));
        var sections = s.elements(parts[@backingInt(container.BlockChild.sections)]);
        while (sections.next()) |section| {
            const at = row.*;
            row.* += 1;
            const body = s.run(section)[@backingInt(container.SectionChild.body)];
            switch (tag) {
                .bdhb => try summary.heapOf(s, body, .block_diagram, at),
                .fphb => try summary.heapOf(s, body, .front_panel, at),
                else => try summarizeImage(summary, s, body, row),
            }
        }
    }
}

fn withClassFiles(arena: Allocator, io: std.Io, root: std.Io.Dir, vis: []const []const u8) ![]const []const u8 {
    var paths: std.ArrayList([]const u8) = .empty;
    try paths.appendSlice(arena, vis);
    const first = paths.items.len;
    var walker = try root.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind == .file and std.ascii.endsWithIgnoreCase(entry.path, class_extension)) try paths.append(arena, try arena.dupe(u8, entry.path));
    }
    std.mem.sort([]const u8, paths.items[first..], {}, corpus.utf16Less);
    return paths.items;
}

fn deviated(gpa: Allocator, image: []const u8) !?[]u8 {
    var layout = try container.read(gpa, image) orelse return null;
    defer layout.deinit(gpa);
    if (layout.info_header != null or layout.info_pad != null or layout.trailer.len != 0) return null;
    const info: usize = std.mem.readInt(u32, image[@backingInt(container.At.info_offset)..][0..container.word_size], .big);
    var data_end: usize = container.header_size;
    var heap_at: ?usize = null;
    for (layout.entries) |entry| {
        data_end = @max(data_end, container.header_size + entry.sec_rel + container.word_size + entry.stored.len);
        const tag: cells.parse.Tag = @fromBackingInt(@intCast(entry.tag));
        if (heap_at == null and (tag == .bdhb or tag == .fphb) and entry.stored.len >= heap.length_word) heap_at = @intFromPtr(entry.stored.ptr) - @intFromPtr(image.ptr);
    }
    const out = try gpa.alloc(u8, data_end + image.len - info + deviated_trailer.len);
    @memcpy(out[0..data_end], image[0..data_end]);
    @memcpy(out[data_end..][0 .. image.len - info], image[info..]);
    @memcpy(out[out.len - deviated_trailer.len ..], &deviated_trailer);
    std.mem.writeInt(u32, out[@backingInt(container.At.info_offset)..][0..container.word_size], @intCast(data_end), .big);
    std.mem.writeInt(u32, out[@backingInt(container.At.data_size)..][0..container.word_size], @intCast(data_end - container.header_size), .big);
    if (info == data_end) {
        const at = out[data_end + @backingInt(container.At.creator) ..][0..container.word_size];
        std.mem.writeInt(u32, at, std.mem.readInt(u32, at, .big) +% deviated_copy_shift, .big);
    }
    if (heap_at) |at| {
        const word = out[at..][0..heap.length_word];
        std.mem.writeInt(u32, word, std.mem.readInt(u32, word, .big) +% deviated_copy_shift, .big);
    }
    return out;
}

fn privateDataControl(gpa: Allocator, xml: []const u8) !?[]u8 {
    const open = std.mem.indexOf(u8, xml, private_data_open) orelse return null;
    const from = open + private_data_open.len;
    const to = std.mem.indexOfPos(u8, xml, from, private_data_close) orelse return null;
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var acc: u32 = 0;
    var bits: u5 = 0;
    var i = from;
    while (i < to) : (i += 1) {
        var unit: u32 = xml[i];
        if (unit == '&') {
            const end = std.mem.indexOfScalarPos(u8, xml, i, ';') orelse return null;
            unit = entity(xml[i + 1 .. end]) orelse return null;
            i = end;
        }
        if (unit < flattened_first or unit > flattened_last) continue;
        acc = ((acc << flattened_bits) | (unit - flattened_first)) & flattened_window;
        bits += flattened_bits;
        if (bits >= byte_bits) {
            bits -= byte_bits;
            try out.append(gpa, @truncate(acc >> bits));
        }
    }
    const at = std.mem.indexOf(u8, out.items, container.magic[0..4]) orelse {
        out.deinit(gpa);
        return null;
    };
    const control = try gpa.dupe(u8, out.items[at..]);
    out.deinit(gpa);
    return control;
}

fn entity(name: []const u8) ?u32 {
    const named = [_]struct { []const u8, u8 }{ .{ "amp", '&' }, .{ "lt", '<' }, .{ "gt", '>' }, .{ "quot", '"' }, .{ "apos", '\'' } };
    for (named) |n| if (std.mem.eql(u8, name, n[0])) return n[1];
    if (name.len < 2 or name[0] != '#') return null;
    if (name[1] == 'x' or name[1] == 'X') return std.fmt.parseInt(u32, name[2..], 16) catch null;
    return std.fmt.parseInt(u32, name[1..], 10) catch null;
}

const Pass = struct {
    io: std.Io,
    gpa: Allocator,
    root: std.Io.Dir,
    paths: []const []const u8,
    plant: Plant,
    next: std.atomic.Value(usize) = .init(0),
    broken: std.atomic.Value(bool) = .init(false),
};

fn plant(s: *Store, root: Cell, which: Plant) !?Cell {
    const kids = s.run(root);
    switch (which) {
        .none => return null,
        .reserved => {
            for (container.reserved_defaults, 0..) |default, i| {
                const at: u32 = @intCast(@backingInt(container.ImageChild.reserved0) + i);
                if (kids[at].value() != default) return try s.replace(root, &.{at}, container.int(.be32, default));
            }
            return null;
        },
        .order => {
            const at = @backingInt(container.ImageChild.data_order);
            var sections: usize = 0;
            var blocks = s.elements(kids[@backingInt(container.ImageChild.blocks)]);
            while (blocks.next()) |block| sections += s.count(s.run(block)[@backingInt(container.BlockChild.sections)]);
            if (sections < 2) return null;
            const order = try s.gpa.alloc(Cell, sections);
            defer s.gpa.free(order);
            const stored = kids[at];
            for (order, 0..) |*o, k| o.* = if (s.count(stored) == 0) container.int(.be32, @intCast(k)) else s.nth(stored, k).?;
            std.mem.swap(Cell, &order[0], &order[1]);
            return try s.replace(root, &.{at}, try s.list(.list, 0, 0, order));
        },
        .form => {
            var path: std.ArrayList(u32) = .empty;
            defer path.deinit(s.gpa);
            const found = try formSite(s, root, &path) orelse return null;
            var flipped = found;
            var tag = heap.HeapTag.of(found);
            tag.alternate = !tag.alternate;
            flipped.tag = tag.raw();
            return try s.replace(root, path.items, flipped);
        },
        .links, .types, .layouts => {
            var path: std.ArrayList(u32) = .empty;
            defer path.deinit(s.gpa);
            const family: cells.parse.Family = switch (which) {
                .links => .links,
                .types => .types,
                else => .layouts,
            };
            const found = try familySite(s, root, family, &path) orelse return null;
            var flipped = found;
            flipped.a ^= 1;
            return try s.replace(root, path.items, flipped);
        },
    }
}

fn familyOf(tag: u32) ?cells.parse.Family {
    if (cells.links.holds(tag)) return .links;
    if (tag == @backingInt(cells.parse.Tag.vctp)) return .types;
    if (cells.layouts.claims(tag)) return .layouts;
    return null;
}

fn familySite(s: *const Store, root: Cell, family: cells.parse.Family, path: *std.ArrayList(u32)) !?Cell {
    const blocks_at = @backingInt(container.ImageChild.blocks);
    const sections_at = @backingInt(container.BlockChild.sections);
    const body_at = @backingInt(container.SectionChild.body);
    const blocks = s.run(root)[blocks_at];
    for (0..s.count(blocks)) |b| {
        const block = s.nth(blocks, b).?;
        const parts = s.run(block);
        if (familyOf(@intCast(parts[@backingInt(container.BlockChild.tag)].a)) != family) continue;
        const sections = parts[sections_at];
        for (0..s.count(sections)) |k| {
            const body = s.run(s.nth(sections, k).?)[body_at];
            if (body.kind != .record) continue;
            path.clearRetainingCapacity();
            try path.appendSlice(s.gpa, &.{ blocks_at, @intCast(b), sections_at, @intCast(k), body_at });
            if (try firstInt(s, body, path)) |found| {
                if (s.count(blocks) > store_file.fanout or s.count(sections) > store_file.fanout) return null;
                return found;
            }
        }
    }
    return null;
}

fn firstInt(s: *const Store, c: Cell, path: *std.ArrayList(u32)) !?Cell {
    for (s.run(c), 0..) |kid, i| {
        switch (kid.kind) {
            .int => {
                try path.append(s.gpa, @intCast(i));
                return kid;
            },
            .record, .list => {
                try path.append(s.gpa, @intCast(i));
                if (try firstInt(s, kid, path)) |found| return found;
                _ = path.pop();
            },
            else => {},
        }
    }
    return null;
}

fn hasFormChoice(s: *const Store, c: Cell) bool {
    return switch (c.kind) {
        .counted, .string => (c.lead == @backingInt(heap.Lead.counted) or c.lead == @backingInt(heap.Lead.counted_wide)) and s.bytesOf(c).len < heap.escaped_len,
        .rect, .real => c.lead == @backingInt(heap.Lead.counted) or c.lead == @backingInt(heap.Lead.counted_wide),
        .ref => c.a < heap.narrow_limit,
        .open => c.b < heap.narrow_limit,
        else => false,
    };
}

fn formSite(s: *const Store, c: Cell, path: *std.ArrayList(u32)) !?Cell {
    switch (c.kind) {
        .image, .block, .section, .list, .chunk, .heap, .nest => {},
        else => return if (hasFormChoice(s, c)) c else null,
    }
    for (s.run(c), 0..) |kid, i| {
        try path.append(s.gpa, @intCast(i));
        if (try formSite(s, kid, path)) |found| return found;
        _ = path.pop();
    }
    return null;
}

const Range = struct {
    at: u64,
    len: u64,

    fn less(_: void, x: Range, y: Range) bool {
        return x.at < y.at;
    }
};

fn byteRanges(s: *const Store, c: Cell, into: *std.ArrayList(Range), gpa: Allocator) !void {
    switch (store_file.storageOf(c.kind)) {
        .bytes => if (c.b != 0) try into.append(gpa, .{ .at = c.a, .len = c.b }),
        .run => for (s.run(c)) |kid| try byteRanges(s, kid, into, gpa),
        .value => {},
    }
}

const Footprint = struct { cells: u64 = 0, bytes: u64 = 0 };

fn footprint(s: *const Store, c: Cell) Footprint {
    var held: Footprint = .{};
    switch (c.kind) {
        .@"opaque", .text, .counted, .array, .string, .words, .blob => held.bytes += c.b,
        .list, .chunk, .image, .block, .section, .heap, .nest, .typed, .record => for (s.run(c)) |kid| {
            const inner = footprint(s, kid);
            held.cells += 1 + inner.cells;
            held.bytes += inner.bytes;
        },
        .int, .scalar, .ref, .open, .item, .rect, .real, .constant, .zeros, .count, .length, .copy => {},
    }
    return held;
}

const law_side = struct {
    const magic = "RSRC\r\n";
    const header_len = 32;
    const unit = 4;
    const max_depth = lw.tables.max_instance_depth;
    const vins = std.mem.readInt(u32, "VINS", .big);
    const info_offset_at = 16;
    const info_size_at = 20;
    const data_offset_at = 24;
    const data_size_at = 28;
    const list_rel_at = 0x2c;
    const entry_len = 12;
    const descriptor_len = 20;
    const sec_rel_at = 12;
    const max_inflated = lw.tables.max_inflated_bytes;
    const max_expansion = lw.inflate.max_expansion;
    const zlib_first = 0x78;
};

const Placed = struct { descriptor: usize, sec_rel: u32, tag: u32 };

fn placedLess(_: void, a: Placed, b: Placed) bool {
    return a.sec_rel < b.sec_rel;
}

fn be32(b: []const u8, at: usize) error{Unreadable}!u32 {
    if (at > b.len or b.len - at < law_word) return error.Unreadable;
    return std.mem.readInt(u32, b[at..][0..law_word], .big);
}

const Gaps = struct {
    kept: std.ArrayList(?usize) = .empty,
    copies: std.ArrayList(bool) = .empty,
    replay: bool = false,
    at: usize = 0,
    copy_at: usize = 0,

    fn copied(g: *Gaps, gpa: Allocator, equal: bool) error{ OutOfMemory, Unreadable }!bool {
        if (!g.replay) {
            try g.copies.append(gpa, equal);
            return equal;
        }
        if (g.copy_at >= g.copies.items.len) return error.Unreadable;
        const was = g.copies.items[g.copy_at];
        g.copy_at += 1;
        if (was and !equal) return error.Unreadable;
        return was;
    }

    fn decide(g: *Gaps, gpa: Allocator, actual: usize, canonical: usize) error{ OutOfMemory, Unreadable }!?usize {
        if (!g.replay) {
            const kept: ?usize = if (actual == canonical) null else actual;
            try g.kept.append(gpa, kept);
            return kept;
        }
        if (g.at >= g.kept.items.len) return error.Unreadable;
        const kept = g.kept.items[g.at];
        g.at += 1;
        if ((kept orelse canonical) != actual) return error.Unreadable;
        return kept;
    }

    fn start(g: *Gaps, replay: bool) void {
        if (!replay) {
            g.kept.clearRetainingCapacity();
            g.copies.clearRetainingCapacity();
        }
        g.replay = replay;
        g.at = 0;
        g.copy_at = 0;
    }
};

fn inflatedImage(gpa: Allocator, inflater: *lw.inflate.Inflater, file: []const u8, depth: usize, flags: *std.ArrayList(bool), gaps: *Gaps) error{ OutOfMemory, Unreadable }![]u8 {
    const L = law_side;
    if (file.len < L.header_len or !std.mem.startsWith(u8, file, L.magic)) return error.Unreadable;
    const info = try be32(file, L.info_offset_at);
    if (try be32(file, L.data_offset_at) != L.header_len or try be32(file, L.data_size_at) != info - L.header_len) return error.Unreadable;
    const info_end = @as(u64, info) + try be32(file, L.info_size_at);
    if (info_end > file.len or info < L.header_len) return error.Unreadable;
    if (file.len - info < L.header_len) return error.Unreadable;
    const copied = try gaps.copied(gpa, std.mem.eql(u8, file[info..][0..L.header_len], file[0..L.header_len]));
    const list_at = info + @as(usize, try be32(file, info + L.list_rel_at));
    const blocks = @as(usize, try be32(file, list_at)) + 1;
    var placed: std.ArrayList(Placed) = .empty;
    defer placed.deinit(gpa);
    for (0..blocks) |b| {
        const entry = list_at + 4 + b * L.entry_len;
        const tag = try be32(file, entry);
        const n = @as(usize, try be32(file, entry + 4)) + 1;
        const first = list_at + @as(usize, try be32(file, entry + 8));
        if (n > file.len / L.descriptor_len) return error.Unreadable;
        for (0..n) |i| {
            const d = first + i * L.descriptor_len;
            try placed.append(gpa, .{ .descriptor = d, .sec_rel = try be32(file, d + L.sec_rel_at), .tag = tag });
        }
    }
    std.mem.sort(Placed, placed.items, {}, placedLess);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, file[0..L.header_len]);
    const new_rel = try gpa.alloc(u32, placed.items.len);
    defer gpa.free(new_rel);
    var pos: usize = L.header_len;
    for (placed.items, new_rel, 0..) |p, *rel, i| {
        if (p.sec_rel + @as(usize, L.header_len) != pos) return error.Unreadable;
        const len = try be32(file, pos);
        if (len > info - pos - 4) return error.Unreadable;
        const payload = file[pos + 4 ..][0..len];
        pos += 4 + len;
        const last = i + 1 == placed.items.len;
        const end = if (last) info else std.mem.alignForward(usize, pos, L.unit);
        if (end > info or end - pos >= L.unit or !std.mem.allEqual(u8, file[pos..end], 0)) return error.Unreadable;
        const kept_gap: ?usize = if (last) try gaps.decide(gpa, end - pos, std.mem.alignForward(usize, pos, L.unit) - pos) else null;
        pos = end;
        rel.* = @intCast(out.items.len - L.header_len);
        const inflated = try inflateExactly(gpa, inflater, payload);
        defer if (inflated) |body| gpa.free(body);
        try flags.append(gpa, inflated != null);
        var body = inflated orelse payload;
        var nested: ?[]u8 = null;
        defer if (nested) |n| gpa.free(n);
        if (p.tag == L.vins and depth < L.max_depth and std.mem.startsWith(u8, body, L.magic)) {
            const mark = flags.items.len;
            const gap_mark = .{ gaps.kept.items.len, gaps.at, gaps.copies.items.len, gaps.copy_at };
            nested = inflatedImage(gpa, inflater, body, depth + 1, flags, gaps) catch |err| switch (err) {
                error.Unreadable => null,
                else => |other| return other,
            };
            if (nested) |n| body = n else {
                flags.shrinkRetainingCapacity(mark);
                if (!gaps.replay) {
                    gaps.kept.shrinkRetainingCapacity(gap_mark[0]);
                    gaps.copies.shrinkRetainingCapacity(gap_mark[2]);
                }
                gaps.at = gap_mark[1];
                gaps.copy_at = gap_mark[3];
            }
        }
        var word: [4]u8 = undefined;
        std.mem.writeInt(u32, &word, @intCast(body.len), .big);
        try out.appendSlice(gpa, &word);
        try out.appendSlice(gpa, body);
        try out.appendNTimes(gpa, 0, kept_gap orelse std.mem.alignForward(usize, out.items.len, L.unit) - out.items.len);
    }
    if (pos != info) return error.Unreadable;
    const new_info = out.items.len;
    try out.appendSlice(gpa, file[info..]);
    const header = out.items[0..L.header_len];
    std.mem.writeInt(u32, header[L.info_offset_at..][0..4], @intCast(new_info), .big);
    std.mem.writeInt(u32, header[L.data_size_at..][0..4], @intCast(new_info - L.header_len), .big);
    if (copied) @memcpy(out.items[new_info..][0..L.header_len], header);
    for (placed.items, new_rel) |p, rel| std.mem.writeInt(u32, out.items[new_info + (p.descriptor - info) + L.sec_rel_at ..][0..4], rel, .big);
    return out.toOwnedSlice(gpa);
}

fn inflateExactly(gpa: Allocator, inflater: *lw.inflate.Inflater, payload: []const u8) error{OutOfMemory}!?[]u8 {
    const L = law_side;
    if (payload.len <= 4 or payload[4] != L.zlib_first) return null;
    const declared: usize = std.mem.readInt(u32, payload[0..4], .big);
    if (declared > L.max_inflated or declared / L.max_expansion > payload.len - 4) return null;
    const out = try gpa.alloc(u8, declared);
    const result = try inflater.inflate(payload[4..], out);
    if (result) |r| if (r.len == declared and r.read == payload.len - 4) return out;
    gpa.free(out);
    return null;
}

fn writeGolden(w: *std.Io.Writer, totals: *const Totals, ledger: *Ledger) !void {
    const st = totals.stats;
    try w.print("paths {d}\naccepted {d}\nrefused {d}\nimages {d}\ncontainer_fallbacks {d}\nopaque_images {d}\nenvelopes {d}\n", .{ totals.paths, totals.accepted, totals.refused, st.images, st.container_fallbacks, st.opaque_images, st.envelopes });
    const counts = @typeInfo(heap.Counts).@"struct";
    inline for (counts.field_names) |name| try w.print("heap_{s} {d}\n", .{ name, @field(st.heap, name) });
    for (std.enums.values(cells.parse.Family)) |family| {
        const o = st.rung4.families.get(family);
        try w.print("{t}", .{family});
        inline for (@typeInfo(cells.parse.Outcomes).@"struct".field_names) |name| try w.print(" {s}={d}", .{ name, @field(o, name) });
        try w.writeByte('\n');
    }
    try w.print("summary_heaps {d}\nsummary_objects {d}\n", .{ totals.summary_heaps, totals.summary_objects });
    try w.print("links_stopped {d}\nlinks_unversioned {d}\n", .{ st.rung4.links_stopped, st.rung4.links_unversioned });
    for (std.enums.values(cells.types.Frame)) |frame| {
        const tally = st.rung4.types.get(frame);
        try w.print("types_{t}", .{frame});
        inline for (@typeInfo(cells.types.Counts).@"struct".field_names) |name| try w.print(" {s}={d}", .{ name, @field(tally, name) });
        try w.writeByte('\n');
    }
    for (std.enums.values(Input)) |input| {
        const seen = totals.seen.get(input);
        try w.print("{t}", .{input});
        inline for (@typeInfo(Seen).@"struct".field_names) |name| try w.print(" {s}={d}", .{ name, @field(seen, name) });
        try w.writeByte('\n');
    }
    try ledger.write(w);
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    var positional: std.ArrayList([]const u8) = .empty;
    var update = false;
    var which: Plant = .none;
    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, update_flag)) {
            update = true;
        } else if (std.mem.startsWith(u8, arg, plant_flag)) {
            which = std.meta.stringToEnum(Plant, arg[plant_flag.len..]) orelse {
                std.debug.print("unknown defect {s}\n", .{arg});
                std.process.exit(usage_exit);
            };
        } else try positional.append(arena, arg);
    }
    if (positional.items.len != 2) {
        std.debug.print("usage: cells-laws <goldens directory> <corpus directory> [{s}] [{s}reserved|order|form|links|types|layouts]\n", .{ update_flag, plant_flag });
        std.process.exit(usage_exit);
    }
    const start = std.Io.Clock.awake.now(io);
    var root = try std.Io.Dir.cwd().openDir(io, positional.items[1], .{ .iterate = true });
    defer root.close(io);
    var goldens = try std.Io.Dir.cwd().openDir(io, positional.items[0], .{});
    defer goldens.close(io);
    const paths = try withClassFiles(arena, io, root, try corpus.list(arena, io, root));
    const gpa = std.heap.c_allocator;
    var pass: Pass = .{ .io = io, .gpa = gpa, .root = root, .paths = paths, .plant = which };

    const thread_count = @max(1, @min(max_threads, std.Thread.getCpuCount() catch 1, paths.len));
    const workers = try arena.alloc(Worker, thread_count);
    for (workers) |*w| w.* = .{ .pass = &pass, .ledger = .{ .gpa = gpa } };
    var threads: [max_threads]std.Thread = undefined;
    for (threads[0..thread_count], workers) |*thread, *w| thread.* = try std.Thread.spawn(.{}, Worker.run, .{w});
    for (threads[0..thread_count]) |thread| thread.join();
    if (pass.broken.load(.monotonic)) std.process.exit(usage_exit);

    var totals: Totals = .{};
    var ledger: Ledger = .{ .gpa = gpa };
    for (workers) |*w| {
        totals.add(&w.totals);
        try ledger.merge(&w.ledger);
    }
    var text: std.Io.Writer.Allocating = .init(arena);
    try writeGolden(&text.writer, &totals, &ledger);

    var buffer: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    const out = &stdout.interface;
    try out.writeAll(text.written());
    const st = totals.stats;
    const heap_tags = [_]u32{ std.mem.readInt(u32, "BDHb", .big), std.mem.readInt(u32, "FPHb", .big) };
    var heap_opaque: u64 = 0;
    for (heap_tags) |t| if (ledger.rows.get(t)) |row| {
        heap_opaque += row.get(.@"opaque");
    };
    try out.print("planted {t} in {d} images\nimages without a compressed section {d}\n", .{ which, totals.planted, totals.uncompressed });
    try out.print("heaps {d} nested {d} flat {d} whole_opaque {d} opaque_heap_bytes {d}\n", .{ st.heap.heaps, st.heap.nested, st.heap.flat, st.heap.whole_opaque, heap_opaque });
    const file_bytes: f64 = @floatFromInt(totals.file_bytes);
    const held: f64 = @floatFromInt(totals.cell_bytes + totals.pool_bytes);
    const allocated: f64 = @floatFromInt(totals.allocated_cells + totals.allocated_pool);
    try out.print("file_bytes {d} cell_bytes {d} pool_bytes {d} pool_used {d} allocated_cells {d} allocated_pool {d} document_per_file_byte {d:.3} allocated_per_file_byte {d:.3}\n", .{ totals.file_bytes, totals.cell_bytes, totals.pool_bytes, totals.pool_used, totals.allocated_cells, totals.allocated_pool, held / file_bytes, allocated / file_bytes });
    var failures: u64 = 0;
    for (std.enums.values(Law)) |law| {
        try out.print("law {t} failures {d}\n", .{ law, totals.failures.get(law) });
        failures += totals.failures.get(law);
    }
    const wall: u64 = @intCast(start.durationTo(std.Io.Clock.awake.now(io)).toNanoseconds());
    try out.print("{d} paths, {d} threads, {d:.2} s wall\n", .{ paths.len, thread_count, @as(f64, @floatFromInt(wall)) / std.time.ns_per_s });
    try out.flush();

    if (which != .none) std.process.exit(if (failures == 0) 0 else failure_exit);
    if (update) {
        try goldens.writeFile(io, .{ .sub_path = golden_file, .data = text.written() });
        std.debug.print("wrote {s}\n", .{golden_file});
    } else {
        const want = goldens.readFileAlloc(io, golden_file, arena, .limited(max_golden_bytes)) catch |err| switch (err) {
            error.FileNotFound => "",
            else => return err,
        };
        if (!std.mem.eql(u8, want, text.written())) {
            std.debug.print("FAIL golden: {s} differs from this run (rerun with {s} after review)\n", .{ golden_file, update_flag });
            failures += 1;
        }
    }
    if (failures != 0) std.process.exit(failure_exit);
}
