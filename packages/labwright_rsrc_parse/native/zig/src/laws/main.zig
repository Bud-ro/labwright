const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const corpus = @import("corpus.zig");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;

pub const laws = struct {
    pub const accounting = @import("accounting.zig");
    pub const doc_digest = @import("doc_digest.zig");
    pub const corpus_snapshot = @import("corpus_snapshot.zig");
    pub const block_fields = @import("block_fields.zig");
    pub const blocks = @import("blocks.zig");
    pub const compiled_code = @import("compiled_code.zig");
    pub const container = @import("container.zig");
    pub const const_value = @import("const_value.zig");
    pub const data_space = @import("data_space.zig");
    pub const font_table = @import("font_table.zig");
    pub const heap_records = @import("heap_records.zig");
    pub const heap_spans = @import("heap_spans.zig");
    pub const heap_structure = @import("heap_structure.zig");
    pub const heap_tiers = @import("heap_tiers.zig");
    pub const images = @import("images.zig");
    pub const instances = @import("instances.zig");
    pub const links = @import("links.zig");
    pub const metafile = @import("metafile.zig");
    pub const object_classes = @import("object_classes.zig");
    pub const object_color = @import("object_color.zig");
    pub const paths = @import("paths.zig");
    pub const reemit = @import("reemit.zig");
    pub const save_record = @import("save_record.zig");
    pub const selector_range = @import("selector_range.zig");
    pub const signal_type = @import("signal_type.zig");
    pub const sub_vis = @import("sub_vis.zig");
    pub const tag_store = @import("tag_store.zig");
    pub const type_map = @import("type_map.zig");
    pub const type_pool = @import("type_pool.zig");
};

const law_names = @typeInfo(laws).@"struct".decl_names;
const law_count = law_names.len;
const parse_name = "parse";
const update_flag = "--update";
const counts_flag = "--counts";
const failure_exit = 1;
const usage_exit = 2;
const max_threads = 64;
const law_key_branches = 1 << 14;

fn RowOf(comptime law: []const u8) type {
    return @field(laws, law).Row;
}

const Pass = struct {
    io: std.Io,
    gpa: Allocator,
    root: std.Io.Dir,
    paths: []const []const u8,
    rows: [law_count]*anyopaque = undefined,
    enabled: [law_count]bool,
    next: std.atomic.Value(usize) = .init(0),
    parse_ns: std.atomic.Value(u64) = .init(0),
    law_ns: [law_count]std.atomic.Value(u64) = @splat(.init(0)),
    read_failed: std.atomic.Value(bool) = .init(false),

    fn rowsOf(pass: *const Pass, comptime law: []const u8, comptime index: usize) []RowOf(law) {
        const first: [*]RowOf(law) = @ptrCast(@alignCast(pass.rows[index]));
        return first[0..pass.paths.len];
    }

    fn cpuNow(pass: *Pass) std.Io.Timestamp {
        return std.Io.Clock.cpu_thread.now(pass.io);
    }

    fn work(pass: *Pass) void {
        var parse_ns: u64 = 0;
        var law_ns: [law_count]u64 = @splat(0);
        while (true) {
            const at = pass.next.fetchAdd(1, .monotonic);
            if (at >= pass.paths.len) break;
            pass.one(at, &parse_ns, &law_ns) catch |err| {
                std.debug.print("{s}: {t}\n", .{ pass.paths[at], err });
                pass.read_failed.store(true, .monotonic);
            };
        }
        _ = pass.parse_ns.fetchAdd(parse_ns, .monotonic);
        for (&pass.law_ns, law_ns) |*total, spent| _ = total.fetchAdd(spent, .monotonic);
    }

    fn one(pass: *Pass, at: usize, parse_ns: *u64, law_ns: *[law_count]u64) !void {
        var clock = pass.cpuNow();
        const file = try pass.root.readFileAlloc(pass.io, pass.paths[at], pass.gpa, .limited(corpus.max_file_bytes));
        defer pass.gpa.free(file);
        var vi: common.Vi = .{ .gpa = pass.gpa, .path = pass.paths[at], .bytes = lw.snippet.viBytes(file), .doc = null, .status = .ok, .detail = 0 };
        var diagnostic: lw.Diagnostic = .{};
        var parsed: ?lw.Doc = lw.Doc.parse(pass.gpa, vi.bytes, .{ .spans = true, .diagnostic = &diagnostic }) catch |err| refused: {
            if (err == error.OutOfMemory) return error.OutOfMemory;
            vi.status = lw.tables.statusOf(err);
            vi.detail = diagnostic.detail;
            break :refused null;
        };
        defer if (parsed) |doc| doc.deinit(pass.gpa);
        if (parsed) |*doc| vi.doc = doc;
        var now = pass.cpuNow();
        parse_ns.* += @intCast(clock.durationTo(now).toNanoseconds());
        clock = now;
        inline for (law_names, 0..) |law, index| {
            if (pass.enabled[index]) {
                try @field(laws, law).run(&vi, &pass.rowsOf(law, index)[at]);
                now = pass.cpuNow();
                law_ns[index] += @intCast(clock.durationTo(now).toNanoseconds());
                clock = now;
            }
        }
        if (parsed) |*doc| try pass.instanceFiles(at, doc, 0, parse_ns, law_ns);
    }

    fn instanceFiles(pass: *Pass, at: usize, holder: *const lw.Doc, depth: usize, parse_ns: *u64, law_ns: *[law_count]u64) Allocator.Error!void {
        if (depth >= lw.tables.max_instance_depth) return;
        for (holder.tables.instance.items(.section)) |section| {
            var clock = pass.cpuNow();
            const stored = holder.stored(section);
            const doc = lw.Doc.parse(pass.gpa, stored, .{ .spans = true }) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => continue,
            };
            defer doc.deinit(pass.gpa);
            const vi: common.Vi = .{ .gpa = pass.gpa, .path = pass.paths[at], .bytes = stored, .doc = &doc, .status = .ok, .detail = 0 };
            var now = pass.cpuNow();
            parse_ns.* += @intCast(clock.durationTo(now).toNanoseconds());
            clock = now;
            inline for (law_names, 0..) |law, index| {
                if (pass.enabled[index] and @hasDecl(@field(laws, law), "holds_instance_files")) {
                    try @field(laws, law).run(&vi, &pass.rowsOf(law, index)[at]);
                    now = pass.cpuNow();
                    law_ns[index] += @intCast(clock.durationTo(now).toNanoseconds());
                    clock = now;
                }
            }
            try pass.instanceFiles(at, &doc, depth + 1, parse_ns, law_ns);
        }
    }
};

fn seconds(nanoseconds: u64) f64 {
    return @as(f64, @floatFromInt(nanoseconds)) / std.time.ns_per_s;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    var positional: std.ArrayList([]const u8) = .empty;
    var update = false;
    var counts = false;
    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, update_flag)) update = true else if (std.mem.eql(u8, arg, counts_flag)) counts = true else try positional.append(arena, arg);
    }
    if (positional.items.len < 2 or positional.items.len > 3) {
        std.debug.print("usage: lw-laws <goldens directory> <corpus directory> [law filter] [{s}] [{s}]\nlaws:", .{ update_flag, counts_flag });
        inline for (law_names) |law| std.debug.print(" {s}", .{law});
        std.debug.print("\n", .{});
        std.process.exit(usage_exit);
    }
    const filter: []const u8 = if (positional.items.len == 3) positional.items[2] else "";

    const start = std.Io.Clock.awake.now(io);
    var root = try std.Io.Dir.cwd().openDir(io, positional.items[1], .{ .iterate = true });
    defer root.close(io);
    var goldens = try std.Io.Dir.cwd().openDir(io, positional.items[0], .{});
    defer goldens.close(io);
    const paths = try corpus.list(arena, io, root);

    var pass: Pass = .{ .io = io, .gpa = std.heap.c_allocator, .root = root, .paths = paths, .enabled = undefined };
    var ran: std.ArrayList([]const u8) = .empty;
    inline for (law_names, 0..) |law, index| {
        const rows = try arena.alloc(RowOf(law), paths.len);
        @memset(rows, @field(laws, law).empty);
        pass.rows[index] = rows.ptr;
        pass.enabled[index] = std.mem.indexOf(u8, law, filter) != null;
        if (pass.enabled[index]) try ran.append(arena, law);
    }
    if (ran.items.len == 0) {
        std.debug.print("no law matches {s}\n", .{filter});
        std.process.exit(usage_exit);
    }

    var threads: [max_threads]std.Thread = undefined;
    const thread_count = @max(1, @min(max_threads, std.Thread.getCpuCount() catch 1, paths.len));
    for (threads[0..thread_count]) |*thread| thread.* = try std.Thread.spawn(.{}, Pass.work, .{&pass});
    for (threads[0..thread_count]) |thread| thread.join();
    if (pass.read_failed.load(.monotonic)) std.process.exit(usage_exit);

    var report: Report = .{ .arena = arena, .io = io, .goldens = goldens, .update = update };
    inline for (law_names, 0..) |law, index| {
        if (pass.enabled[index]) try @field(laws, law).finish(&report, paths, pass.rowsOf(law, index));
    }
    try report.settle(ran.items);

    var buffer: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    const out = &stdout.interface;
    if (counts) {
        @setEvalBranchQuota(law_key_branches);
        inline for (law_names, 0..) |law, index| {
            if (pass.enabled[index] and @hasDecl(@field(laws, law), "Key")) {
                for (paths, pass.rowsOf(law, index)) |path, row| {
                    inline for (comptime std.enums.values(@field(laws, law).Key)) |key| {
                        if (row.get(key) != 0) try out.print("{s} {s} {d} {s}\n", .{ law, @tagName(key), row.get(key), path });
                    }
                }
            }
        }
    }
    try out.print("{s: <20} {s: >9}\n", .{ "law", "cpu s" });
    try out.print("{s: <20} {d: >9.2}\n", .{ parse_name, seconds(pass.parse_ns.load(.monotonic)) });
    inline for (law_names, 0..) |law, index| {
        if (pass.enabled[index]) try out.print("{s: <20} {d: >9.2}\n", .{ law, seconds(pass.law_ns[index].load(.monotonic)) });
    }
    const wall: u64 = @intCast(start.durationTo(std.Io.Clock.awake.now(io)).toNanoseconds());
    try out.print("{d} VIs, {d} threads, {d:.2} s wall, {d} failures\n", .{ paths.len, thread_count, seconds(wall), report.failures });
    try out.flush();
    if (report.failures != 0) std.process.exit(failure_exit);
}

test {
    _ = corpus;
    _ = common;
    _ = @import("report.zig");
    inline for (law_names) |law| _ = @field(laws, law);
}
