const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const cells = @import("cells");
const corpus = @import("corpus");
const Cell = cells.Cell;
const Store = cells.Store;
const container = cells.container;
const heap = cells.heap;
const Ledger = cells.ledger.Ledger;

const golden_file = "cells_ledger.txt";
const update_flag = "--update";
const plant_flag = "--plant=";
const max_threads = 64;
const max_reported = 20;
const failure_exit = 1;
const usage_exit = 2;
const max_golden_bytes = 1 << 20;

const Plant = enum { none, reserved, order, form };

const Law = enum { unreadable, inflated_identity, codec_round_trip, compressed_bits, uncompressed_identity, ledger_total };

const Totals = struct {
    paths: u64 = 0,
    accepted: u64 = 0,
    refused: u64 = 0,
    file_bytes: u64 = 0,
    cell_bytes: u64 = 0,
    pool_bytes: u64 = 0,
    allocated_cells: u64 = 0,
    allocated_pool: u64 = 0,
    planted: u64 = 0,
    uncompressed: u64 = 0,
    stats: cells.parse.Stats = .{},
    failures: std.EnumArray(Law, u64) = .initFill(0),

    fn add(into: *Totals, from: *const Totals) void {
        inline for (.{ "paths", "accepted", "refused", "file_bytes", "cell_bytes", "pool_bytes", "allocated_cells", "allocated_pool", "planted", "uncompressed" }) |name| @field(into, name) += @field(from, name);
        into.stats.add(from.stats);
        for (std.enums.values(Law)) |law| into.failures.getPtr(law).* += from.failures.get(law);
    }
};

const Worker = struct {
    pass: *Pass,
    totals: Totals = .{},
    ledger: Ledger,
    flags_x: std.ArrayList(bool) = .empty,
    flags_e: std.ArrayList(bool) = .empty,

    fn fail(w: *Worker, law: Law, path: []const u8) void {
        const seen = w.totals.failures.get(law);
        w.totals.failures.getPtr(law).* += 1;
        if (seen < max_reported) std.debug.print("FAIL {t}: {s}\n", .{ law, path });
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
        const image = lw.snippet.viBytes(file);
        w.totals.paths += 1;
        var store: Store = .init(gpa);
        defer store.deinit();
        var codec: cells.Codec = .{};
        defer codec.deinit();
        var stats: cells.parse.Stats = .{};
        const root_at = cells.parse.parse(&store, &codec, image, .{}, &stats) catch |err| switch (err) {
            error.Refused => {
                w.totals.refused += 1;
                std.debug.print("refused: {s}\n", .{path});
                return;
            },
            else => |other| return other,
        };
        w.totals.accepted += 1;
        w.totals.stats.add(stats);
        w.totals.file_bytes += image.len;
        const held = footprint(&store, store.cell(root_at));
        w.totals.cell_bytes += (held.cells + 1) * @sizeOf(Cell);
        w.totals.pool_bytes += held.bytes;
        w.totals.allocated_cells += store.allocatedCells();
        w.totals.allocated_pool += store.allocatedPool();

        w.flags_x.clearRetainingCapacity();
        const reference = inflatedImage(gpa, &codec.inflater, image, 0, &w.flags_x) catch |err| switch (err) {
            error.Unreadable => return w.fail(.unreadable, path),
            else => |other| return other,
        };
        defer gpa.free(reference);

        var root = store.cell(root_at);
        if (pass.plant != .none) {
            if (try plant(&store, root, pass.plant)) |planted| {
                root = planted;
                w.totals.planted += 1;
            }
        }

        const inflated = cells.emit.emitAlloc(gpa, &store, root, .inflated, &codec) catch |err| switch (err) {
            error.OutOfMemory => return err,
            else => return w.fail(.inflated_identity, path),
        };
        defer gpa.free(inflated);
        if (!std.mem.eql(u8, inflated, reference)) w.fail(.inflated_identity, path);

        const stored = cells.emit.emitAlloc(gpa, &store, root, .stored, &codec) catch |err| switch (err) {
            error.OutOfMemory => return err,
            else => return w.fail(.codec_round_trip, path),
        };
        defer gpa.free(stored);
        w.flags_e.clearRetainingCapacity();
        const again = inflatedImage(gpa, &codec.inflater, stored, 0, &w.flags_e) catch |err| switch (err) {
            error.Unreadable => return w.fail(.codec_round_trip, path),
            else => |other| return other,
        };
        defer gpa.free(again);
        if (!std.mem.eql(u8, again, reference)) w.fail(.codec_round_trip, path);
        if (!std.mem.eql(bool, w.flags_x.items, w.flags_e.items)) w.fail(.compressed_bits, path);
        if (std.mem.indexOfScalar(bool, w.flags_x.items, true) == null) {
            w.totals.uncompressed += 1;
            if (!std.mem.eql(u8, stored, image)) w.fail(.uncompressed_identity, path);
        }

        const before = w.ledger.len;
        var e: cells.emit.Encoder(Ledger) = .{ .store = &store, .sink = &w.ledger, .mode = .inflated };
        try e.cell(root, 0);
        if (w.ledger.len - before != reference.len) w.fail(.ledger_total, path);
    }
};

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
    }
}

fn hasFormChoice(s: *const Store, c: Cell) bool {
    return switch (c.kind) {
        .counted => (c.lead == @backingInt(heap.Lead.counted) or c.lead == @backingInt(heap.Lead.counted_wide)) and s.bytesOf(c).len < heap.escaped_len,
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

const Footprint = struct { cells: u64 = 0, bytes: u64 = 0 };

fn footprint(s: *const Store, c: Cell) Footprint {
    var held: Footprint = .{};
    switch (c.kind) {
        .@"opaque", .text, .counted => held.bytes += c.b,
        .list, .chunk, .image, .block, .section, .heap, .nest, .typed => for (s.run(c)) |kid| {
            const inner = footprint(s, kid);
            held.cells += 1 + inner.cells;
            held.bytes += inner.bytes;
        },
        .int, .scalar, .ref, .open, .item => {},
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
    if (at > b.len or b.len - at < 4) return error.Unreadable;
    return std.mem.readInt(u32, b[at..][0..4], .big);
}

fn inflatedImage(gpa: Allocator, inflater: *lw.inflate.Inflater, file: []const u8, depth: usize, flags: *std.ArrayList(bool)) error{ OutOfMemory, Unreadable }![]u8 {
    const L = law_side;
    if (file.len < L.header_len or !std.mem.startsWith(u8, file, L.magic)) return error.Unreadable;
    const info = try be32(file, L.info_offset_at);
    if (try be32(file, L.data_offset_at) != L.header_len or try be32(file, L.data_size_at) != info - L.header_len) return error.Unreadable;
    if (@as(u64, info) + try be32(file, L.info_size_at) != file.len or info < L.header_len) return error.Unreadable;
    if (file.len - info < L.header_len or !std.mem.eql(u8, file[info..][0..L.header_len], file[0..L.header_len])) return error.Unreadable;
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
    for (placed.items, new_rel) |p, *rel| {
        if (p.sec_rel + @as(usize, L.header_len) != pos) return error.Unreadable;
        const len = try be32(file, pos);
        if (len > info - pos - 4) return error.Unreadable;
        const payload = file[pos + 4 ..][0..len];
        pos += 4 + len;
        const end = std.mem.alignForward(usize, pos, L.unit);
        if (end > info or !std.mem.allEqual(u8, file[pos..end], 0)) return error.Unreadable;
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
            nested = inflatedImage(gpa, inflater, body, depth + 1, flags) catch |err| switch (err) {
                error.Unreadable => null,
                else => |other| return other,
            };
            if (nested) |n| body = n else flags.shrinkRetainingCapacity(mark);
        }
        var word: [4]u8 = undefined;
        std.mem.writeInt(u32, &word, @intCast(body.len), .big);
        try out.appendSlice(gpa, &word);
        try out.appendSlice(gpa, body);
        try out.appendNTimes(gpa, 0, std.mem.alignForward(usize, out.items.len, L.unit) - out.items.len);
    }
    if (pos != info) return error.Unreadable;
    const new_info = out.items.len;
    try out.appendSlice(gpa, file[info..]);
    const header = out.items[0..L.header_len];
    std.mem.writeInt(u32, header[L.info_offset_at..][0..4], @intCast(new_info), .big);
    std.mem.writeInt(u32, header[L.data_size_at..][0..4], @intCast(new_info - L.header_len), .big);
    @memcpy(out.items[new_info..][0..L.header_len], header);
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
    try w.print("paths {d}\naccepted {d}\nrefused {d}\nimages {d}\ncontainer_fallbacks {d}\nenvelopes {d}\n", .{ totals.paths, totals.accepted, totals.refused, st.images, st.container_fallbacks, st.envelopes });
    const counts = @typeInfo(heap.Counts).@"struct";
    inline for (counts.field_names) |name| try w.print("heap_{s} {d}\n", .{ name, @field(st.heap, name) });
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
        std.debug.print("usage: cells-laws <goldens directory> <corpus directory> [{s}] [{s}reserved|order|form]\n", .{ update_flag, plant_flag });
        std.process.exit(usage_exit);
    }
    const start = std.Io.Clock.awake.now(io);
    var root = try std.Io.Dir.cwd().openDir(io, positional.items[1], .{ .iterate = true });
    defer root.close(io);
    var goldens = try std.Io.Dir.cwd().openDir(io, positional.items[0], .{});
    defer goldens.close(io);
    const paths = try corpus.list(arena, io, root);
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
    try out.print("file_bytes {d} cell_bytes {d} pool_bytes {d} allocated_cells {d} allocated_pool {d} document_per_file_byte {d:.3} allocated_per_file_byte {d:.3}\n", .{ totals.file_bytes, totals.cell_bytes, totals.pool_bytes, totals.allocated_cells, totals.allocated_pool, held / file_bytes, allocated / file_bytes });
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
