const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const cells = @import("cells");
const corpus = @import("corpus");
const Store = cells.Store;

const bench_extensions = [_][]const u8{ ".vi", ".ctl", ".vim", ".vit", ".ctt" };
const all_flag = "--all";
const only_flag = "--only=";
const default_runs = 3;
const usage_exit = 2;

const Builder = std.meta.Child(@typeInfo(@TypeOf(lw.heap.walkHeaps)).@"fn".param_types[0].?);

const Variant = enum { today_inflate, no_heaps, today_full, today_layers, cells_gated, cells_ungated, cells_gated_top, cells_ungated_top, cells_heaps_top, emit_inflated, emit_stored, summary, traverse, today_walk, heaps_ungated, heaps_gated, heaps_descent, heaps_fused };

const HeapStage = enum { ungated, gated, descent, fused };

const Sizes = struct { file: u64 = 0, allocated: u64 = 0 };

fn isBenchFile(path: []const u8) bool {
    for (bench_extensions) |extension| {
        if (path.len >= extension.len and std.ascii.eqlIgnoreCase(path[path.len - extension.len ..], extension)) return true;
    }
    return false;
}

fn todayLayers(gpa: Allocator, file: []const u8, heaps: bool) !void {
    var b: Builder = .{ .gpa = gpa };
    defer b.deinit();
    var diagnostic: lw.Diagnostic = .{};
    try lw.container.parse(&b, file, &diagnostic);
    try lw.inflate.inflateSections(&b, file);
    if (heaps) try lw.heap.walkHeaps(&b, file);
}

fn cellsParse(gpa: Allocator, codec: *cells.Codec, file: []const u8, options: cells.parse.Options, sizes: ?*Sizes) !void {
    var store: Store = .init(gpa);
    defer store.deinit();
    var stats: cells.parse.Stats = .{};
    _ = try cells.parse.parse(&store, codec, file, options, &stats);
    if (sizes) |s| {
        s.file += file.len;
        s.allocated += store.allocatedCells() + store.allocatedPool();
    }
}

const HeapBody = struct { bytes: []const u8, kind: cells.summary.HeapKind, row: u32 };

fn heapBodies(arena: Allocator, gpa: Allocator, file: []const u8) ![]HeapBody {
    var b: Builder = .{ .gpa = gpa };
    defer b.deinit();
    var diagnostic: lw.Diagnostic = .{};
    lw.container.parse(&b, file, &diagnostic) catch return &.{};
    lw.inflate.inflateSections(&b, file) catch return &.{};
    const sections = b.lists.section.slice();
    var out: std.ArrayList(HeapBody) = .empty;
    for ([_]cells.summary.HeapKind{ .block_diagram, .front_panel }) |kind| {
        for (0..sections.len) |row| {
            const len = sections.items(.body_len)[row];
            if (sections.items(.tag)[row] != lw.heap.tagWord(kind) or len < lw.heap.min_body_len) continue;
            const from = if (sections.items(.compressed)[row] != 0) b.inflated else file;
            try out.append(arena, .{ .bytes = try arena.dupe(u8, from[sections.items(.body_at)[row]..][0..len]), .kind = kind, .row = @intCast(row) });
        }
    }
    return out.items;
}

fn todayWalk(io: std.Io, gpa: Allocator, file: []const u8, cpu: *i96, wall: *i96) !void {
    var b: Builder = .{ .gpa = gpa };
    defer b.deinit();
    var diagnostic: lw.Diagnostic = .{};
    try lw.container.parse(&b, file, &diagnostic);
    try lw.inflate.inflateSections(&b, file);
    const start = Clocks.now(io);
    try lw.heap.walkHeaps(&b, file);
    start.add(io, cpu, wall);
}

fn cellsHeaps(gpa: Allocator, bodies: []const HeapBody, stage: HeapStage) !void {
    var store: Store = .init(gpa);
    defer store.deinit();
    var counts: cells.heap.Counts = .{};
    var decoder: cells.heap.Decoder = .{ .store = &store, .gate = stage != .ungated, .counts = &counts };
    defer decoder.deinit();
    var summary: cells.summary.DerivedObjectSummary = .init(gpa);
    defer summary.deinit();
    for (bodies) |body| {
        switch (stage) {
            .ungated, .gated => _ = try decoder.body(body.bytes),
            .descent => try summary.heapOf(&store, try decoder.body(body.bytes), body.kind, body.row),
            .fused => {
                summary.beginHeap(&store, body.kind, body.row);
                _ = try decoder.visit(body.bytes, &summary);
                try summary.endHeap();
            },
        }
    }
    if (stage == .descent or stage == .fused) try summary.finish();
}

var sink: usize = 0;
fn traverse(s: *const Store, c: cells.Cell) usize {
    var n: usize = 1;
    switch (c.kind) {
        .image, .block, .section, .list, .heap, .nest, .chunk => {
            for (s.run(c)) |kid| n += traverse(s, kid);
        },
        else => {},
    }
    return n;
}

fn summarize(gpa: Allocator, store: *const Store, image: cells.Cell) !void {
    var summary: cells.summary.DerivedObjectSummary = .init(gpa);
    defer summary.deinit();
    const container = cells.container;
    if (image.kind != .image) return;
    for ([_]cells.parse.Tag{ .bdhb, .fphb }, [_]cells.summary.HeapKind{ .block_diagram, .front_panel }) |want, kind| {
        var row: u32 = 0;
        var blocks = store.elements(store.run(image)[@backingInt(container.ImageChild.blocks)]);
        while (blocks.next()) |block| {
            const parts = store.run(block);
            const tag: cells.parse.Tag = @fromBackingInt(@intCast(parts[@backingInt(container.BlockChild.tag)].a));
            var sections = store.elements(parts[@backingInt(container.BlockChild.sections)]);
            while (sections.next()) |section| : (row += 1) {
                if (tag == want) try summary.heapOf(store, store.run(section)[@backingInt(container.SectionChild.body)], kind, row);
            }
        }
    }
    try summary.finish();
}

const Clocks = struct {
    cpu: std.Io.Timestamp,
    wall: std.Io.Timestamp,

    fn now(io: std.Io) Clocks {
        return .{ .cpu = std.Io.Clock.cpu_thread.now(io), .wall = std.Io.Timestamp.now(io, .awake) };
    }

    fn add(from: Clocks, io: std.Io, cpu: *i96, wall: *i96) void {
        const to = now(io);
        cpu.* += from.cpu.durationTo(to.cpu).toNanoseconds();
        wall.* += from.wall.durationTo(to.wall).toNanoseconds();
    }
};

fn seconds(ns: i96) f64 {
    return @as(f64, @floatFromInt(ns)) / std.time.ns_per_s;
}

fn run(io: std.Io, gpa: Allocator, files: []const []const u8, heaps: []const []const HeapBody, variant: Variant, sizes: ?*Sizes) !struct { seconds: f64, wall: f64, failures: usize } {
    var codec: cells.Codec = .{};
    defer codec.deinit();
    var failures: usize = 0;
    var spent: i96 = 0;
    var spent_wall: i96 = 0;
    for (files, 0..) |file, k| {
        const start = Clocks.now(io);
        const outcome: anyerror!void = switch (variant) {
            .today_walk => {
                todayWalk(io, gpa, file, &spent, &spent_wall) catch {
                    failures += 1;
                };
                continue;
            },
            .heaps_ungated => cellsHeaps(gpa, heaps[k], .ungated),
            .heaps_gated => cellsHeaps(gpa, heaps[k], .gated),
            .heaps_descent => cellsHeaps(gpa, heaps[k], .descent),
            .heaps_fused => cellsHeaps(gpa, heaps[k], .fused),
            .no_heaps => cellsParse(gpa, &codec, file, .{ .depth = 0, .heaps = false }, null),
            .today_full => if (lw.Doc.parse(gpa, file, .{})) |doc| doc.deinit(gpa) else |err| err,
            .today_inflate => todayLayers(gpa, file, false),
            .today_layers => todayLayers(gpa, file, true),
            .cells_gated => cellsParse(gpa, &codec, file, .{}, sizes),
            .cells_ungated => cellsParse(gpa, &codec, file, .{ .gate = false }, null),
            .cells_gated_top => cellsParse(gpa, &codec, file, .{ .depth = 0 }, null),
            .cells_ungated_top => cellsParse(gpa, &codec, file, .{ .gate = false, .depth = 0 }, null),
            .cells_heaps_top => cellsParse(gpa, &codec, file, .{ .depth = 0, .sections = false }, null),
            .summary, .traverse => {
                var store: Store = .init(gpa);
                defer store.deinit();
                var stats: cells.parse.Stats = .{};
                const root = cells.parse.parse(&store, &codec, file, .{ .depth = 0 }, &stats) catch {
                    failures += 1;
                    continue;
                };
                const summarized_at = Clocks.now(io);
                if (variant == .traverse) {
                    sink +%= traverse(&store, store.cell(root));
                } else try summarize(gpa, &store, store.cell(root));
                summarized_at.add(io, &spent, &spent_wall);
                continue;
            },
            .emit_inflated, .emit_stored => {
                var store: Store = .init(gpa);
                defer store.deinit();
                var stats: cells.parse.Stats = .{};
                const root = cells.parse.parse(&store, &codec, file, .{}, &stats) catch {
                    failures += 1;
                    continue;
                };
                const emitted_at = Clocks.now(io);
                const out = try cells.emit.emitAlloc(gpa, &store, store.cell(root), if (variant == .emit_stored) .stored else .inflated, &codec);
                gpa.free(out);
                emitted_at.add(io, &spent, &spent_wall);
                continue;
            },
        };
        start.add(io, &spent, &spent_wall);
        outcome catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => failures += 1,
        };
    }
    return .{ .seconds = seconds(spent), .wall = seconds(spent_wall), .failures = failures };
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const gpa = std.heap.c_allocator;
    const args = try init.minimal.args.toSlice(arena);
    var dir: ?[]const u8 = null;
    var all = false;
    var runs: usize = default_runs;
    var only: ?Variant = null;
    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, all_flag)) {
            all = true;
        } else if (std.mem.startsWith(u8, arg, only_flag)) {
            only = std.meta.stringToEnum(Variant, arg[only_flag.len..]) orelse {
                std.debug.print("unknown variant {s}\n", .{arg});
                std.process.exit(usage_exit);
            };
        } else if (dir == null) {
            dir = arg;
        } else runs = try std.fmt.parseInt(usize, arg, 10);
    }
    if (dir == null) {
        std.debug.print("usage: cells-bench <directory> [{s}] [{s}<variant>] [runs]\n", .{ all_flag, only_flag });
        std.process.exit(usage_exit);
    }
    var root = try std.Io.Dir.cwd().openDir(io, dir.?, .{ .iterate = true });
    defer root.close(io);
    const paths = try corpus.list(arena, io, root);
    var files: std.ArrayList([]const u8) = .empty;
    var heaps: std.ArrayList([]const HeapBody) = .empty;
    var total: usize = 0;
    const heap_stages = only == null or switch (only.?) {
        .heaps_ungated, .heaps_gated, .heaps_descent, .heaps_fused => true,
        else => false,
    };
    for (paths) |path| {
        if (!all and !isBenchFile(path)) continue;
        const bytes = try root.readFileAlloc(io, path, arena, .limited(corpus.max_file_bytes));
        const image = lw.snippet.viBytes(bytes);
        try files.append(arena, image);
        try heaps.append(arena, if (heap_stages) try heapBodies(arena, gpa, image) else &.{});
        total += image.len;
    }

    var buffer: [1024]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    const out = &stdout.interface;
    try out.print("files={d} bytes={d} runs={d}\n", .{ files.items.len, total, runs });
    try out.flush();
    var sizes: Sizes = .{};
    for (0..runs) |r| {
        for (std.enums.values(Variant)) |variant| {
            if (only != null and only != variant) continue;
            const result = try run(io, gpa, files.items, heaps.items, variant, if (r == 0 and variant == .cells_gated) &sizes else null);
            try out.print("run={d} {t} cpu_seconds={d:.3} wall_seconds={d:.3} failures={d}\n", .{ r, variant, result.seconds, result.wall, result.failures });
            try out.flush();
        }
    }
    if (sizes.file != 0) try out.print("document allocated={d} file={d} allocated_per_file_byte={d:.3}\n", .{ sizes.allocated, sizes.file, @as(f64, @floatFromInt(sizes.allocated)) / @as(f64, @floatFromInt(sizes.file)) });
    try out.flush();
}
