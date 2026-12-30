//! DRAFT: Holds every file under a directory to the corpus laws of the library, on every core, and prints
//! one line per law, then the counts of files and documents, the time taken and the peak memory.

const std = @import("std");

const builtin = @import("builtin");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const container = internal.rsrc.container;

const all: []const law.Spec = &(@import("round_trip.zig").laws ++ @import("container.zig").laws ++ @import("code_page.zig").laws ++ @import("declared.zig").laws ++ @import("objects.zig").laws ++ @import("members.zig").laws ++ @import("types.zig").laws ++ @import("links.zig").laws ++ @import("pictures.zig").laws ++ @import("info.zig").laws ++ @import("diagram.zig").laws ++ @import("geometry.zig").laws ++ @import("paint.zig").laws ++ @import("panel.zig").laws ++ @import("selector.zig").laws ++ @import("heap_forms.zig").laws ++ @import("kinds.zig").laws ++ @import("snippets.zig").laws ++ @import("colors.zig").laws);

const max_file_bytes = 1 << 30;
const max_depth = 8;
const max_threads = 64;
const default_shown = 3;
const exit_violated = 1;
const exit_usage = 2;
const ns_per_s = 1e9;
const kib_per_mib = 1024;

/// DRAFT: The glibc `mallopt` parameter that sets the size from which `malloc` maps memory of its own, which `free`
/// returns to the system; setting it stops glibc raising it as the run frees large blocks.
const m_mmap_threshold = -3;
const mmap_threshold = 4 << 20;
extern "c" fn mallopt(param: c_int, value: c_int) c_int;

const Worker = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    states: []law.State,
    selected: []const bool,
    shown: u32,
    files: u64 = 0,
    parsed: u64 = 0,
    documents: u64 = 0,
    nested: u64 = 0,
    rsrc_files: u64 = 0,
    parse_ns: u64 = 0,

    fn now(w: *Worker) u64 {
        return @intCast(std.Io.Timestamp.now(w.io, .awake).nanoseconds);
    }

    fn ctxFor(w: *Worker, i: usize, path: []const u8, at: u32, memo: ?*law.Memo) law.Ctx {
        return .{ .gpa = w.gpa, .path = path, .source = law.sourceOf(path), .file = at, .state = &w.states[i], .shown = w.shown, .memo = memo };
    }

    fn file(w: *Worker, path: []const u8, at: u32) void {
        const bytes = std.Io.Dir.cwd().readFileAlloc(w.io, path, w.gpa, .limited(max_file_bytes)) catch return;
        defer w.gpa.free(bytes);
        w.files += 1;
        var arena: std.heap.ArenaAllocator = .init(w.gpa);
        defer arena.deinit();
        const t0 = w.now();
        const source = law.sourceOf(path);
        const result = lw.Doc.parse(w.gpa, arena.allocator(), bytes, source);
        w.parse_ns += w.now() - t0;
        const parsed: lw.Doc.ParseError!*const lw.Doc = if (result) |*d| d else |e| e;
        const doc = parsed catch null;
        var memo: ?law.Memo = if (doc) |d| .init(w.gpa, d) else null;
        defer if (memo) |*m| m.deinit();
        for (all, 0..) |spec, i| {
            if (!w.selected[i] or spec.check != .file) continue;
            var ctx = w.ctxFor(i, path, at, if (memo) |*m| m else null);
            const t1 = w.now();
            spec.check.file(&ctx, bytes, parsed);
            w.tally(&ctx, t1);
        }
        const d = doc orelse return;
        w.parsed += 1;
        w.document(d, &memo.?, path, at, 0);
        w.rsrc(switch (source) {
            .rsrc => bytes,
            .snippet => internal.rsrc.png.file(bytes) catch return,
        }, path, at, 0);
    }

    fn tally(w: *Worker, ctx: *law.Ctx, t0: u64) void {
        const s = ctx.state;
        s.nanoseconds += w.now() - t0;
        if (!ctx.applicable) {
            s.inapplicable += 1;
        } else {
            s.applicable += 1;
            if (ctx.violated) s.violating += 1;
        }
    }

    fn document(w: *Worker, doc: *const lw.Doc, memo: *law.Memo, path: []const u8, at: u32, depth: u32) void {
        w.documents += 1;
        if (depth > 0) w.nested += 1;
        for (all, 0..) |spec, i| {
            if (!w.selected[i]) continue;
            var ctx = w.ctxFor(i, path, at, memo);
            const t0 = w.now();
            switch (spec.check) {
                .document => |check| check(&ctx, doc),
                .vi => |check| if (doc.vi()) |vi| check(&ctx, doc, vi) else ctx.skip(),
                .file, .rsrc => continue,
            }
            w.tally(&ctx, t0);
        }
        switch (doc.kind) {
            .vi, .control => for (doc.as.vi.instances.items(), 1..) |*d, id| w.held(d, path, "instance", @intCast(id), at, depth),
            .llb => for (doc.as.llb.members.items()) |m| switch (m.kind) {
                .doc => w.held(m.as.doc, path, "member", m.id, at, depth),
                .file => {},
            },
            .menu => {},
        }
    }

    fn held(w: *Worker, doc: *const lw.Doc, path: []const u8, what: []const u8, id: i32, at: u32, depth: u32) void {
        const inner = w.gpa.print("{s} {s} {d}", .{ path, what, id }) catch law.oom();
        defer w.gpa.free(inner);
        var inner_memo: law.Memo = .init(w.gpa, doc);
        defer inner_memo.deinit();
        w.document(doc, &inner_memo, inner, at, depth + 1);
    }

    fn rsrc(w: *Worker, bytes: []const u8, path: []const u8, at: u32, depth: u32) void {
        w.rsrc_files += 1;
        for (all, 0..) |spec, i| {
            if (!w.selected[i] or spec.check != .rsrc) continue;
            var ctx = w.ctxFor(i, path, at, null);
            const t0 = w.now();
            spec.check.rsrc(&ctx, bytes);
            w.tally(&ctx, t0);
        }
        if (depth >= max_depth) return;
        const read = container.read(w.gpa, bytes) catch return;
        defer w.gpa.free(read.resources);
        var inflater: internal.rsrc.zlib.Inflater = .{};
        defer inflater.deinit();
        for (read.resources) |r| {
            const inflated = inflater.inflate(w.gpa, r.body) catch law.oom();
            defer if (inflated) |body| w.gpa.free(body);
            const body = inflated orelse r.body;
            if (!std.mem.startsWith(u8, body, container.magic)) continue;
            const inner = w.gpa.print("{s} {s} {d}", .{ path, &r.tag, r.id }) catch law.oom();
            defer w.gpa.free(inner);
            w.rsrc(body, inner, at, depth + 1);
        }
    }
};

const Pass = struct {
    paths: []const []const u8,
    next: std.atomic.Value(usize) = .init(0),

    fn work(pass: *Pass, w: *Worker) void {
        while (true) {
            const at = pass.next.fetchAdd(1, .monotonic);
            if (at >= pass.paths.len) break;
            w.file(pass.paths[at], @intCast(at));
        }
    }
};

fn lessPath(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

fn listFiles(arena: std.mem.Allocator, io: std.Io, root: []const u8) ![]const []const u8 {
    var dir = try std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walkSelectively(arena);
    defer walker.deinit();
    var paths: std.ArrayList([]const u8) = .empty;
    while (try walker.next(io)) |entry| {
        switch (entry.kind) {
            .directory => if (!std.mem.eql(u8, entry.basename, ".git")) try walker.enter(io, entry),
            .file => try paths.append(arena, try arena.print("{s}/{s}", .{ root, entry.path })),
            else => {},
        }
    }
    std.mem.sort([]const u8, paths.items, {}, lessPath);
    return paths.items;
}

fn lessExample(_: void, a: law.Example, b: law.Example) bool {
    return a.file < b.file;
}

fn usage() noreturn {
    std.debug.print("usage: laws [--law NAME]... [--show N] [--threads N] CORPUS_DIR | laws --list\n", .{});
    std.process.exit(exit_usage);
}

fn seconds(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) / ns_per_s;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const gpa = std.heap.c_allocator;
    if (builtin.target.isGnuLibC()) _ = mallopt(m_mmap_threshold, mmap_threshold);
    const args = try init.minimal.args.toSlice(arena);
    var buffer: [1 << 16]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    const out = &stdout.interface;
    const selected = try arena.alloc(bool, all.len);
    @memset(selected, false);
    var any = false;
    var shown: u32 = default_shown;
    var threads: usize = 0;
    var root: ?[]const u8 = null;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--list")) {
            for (all) |l| try out.print("{s} {s}\n", .{ l.name, l.statement });
            try out.flush();
            return;
        } else if (std.mem.eql(u8, arg, "--law") and i + 1 < args.len) {
            i += 1;
            const k = for (all, 0..) |l, k| {
                if (std.mem.eql(u8, l.name, args[i])) break k;
            } else usage();
            selected[k] = true;
            any = true;
        } else if (std.mem.eql(u8, arg, "--show") and i + 1 < args.len) {
            i += 1;
            shown = try std.fmt.parseInt(u32, args[i], 10);
        } else if (std.mem.eql(u8, arg, "--threads") and i + 1 < args.len) {
            i += 1;
            threads = try std.fmt.parseInt(usize, args[i], 10);
        } else if (arg.len > 0 and arg[0] != '-' and root == null) {
            root = arg;
        } else usage();
    }
    if (!any) @memset(selected, true);
    const start = std.Io.Timestamp.now(io, .awake);
    const paths = try listFiles(arena, io, root orelse usage());
    const thread_count = @max(1, @min(max_threads, if (threads != 0) threads else std.Thread.getCpuCount() catch 1, paths.len));
    const workers = try arena.alloc(Worker, thread_count);
    for (workers) |*w| {
        w.* = .{ .gpa = gpa, .io = io, .states = try arena.alloc(law.State, all.len), .selected = selected, .shown = shown };
        @memset(w.states, .{});
    }
    var pass: Pass = .{ .paths = paths };
    var handles: [max_threads]std.Thread = undefined;
    for (workers, 0..) |*w, k| handles[k] = try std.Thread.spawn(.{}, Pass.work, .{ &pass, w });
    for (handles[0..thread_count]) |h| h.join();

    var failed = false;
    var total: Worker = .{ .gpa = gpa, .io = io, .states = &.{}, .selected = selected, .shown = shown };
    for (workers) |w| {
        inline for (.{ "files", "parsed", "documents", "nested", "rsrc_files", "parse_ns" }) |field| @field(total, field) += @field(w, field);
    }
    var laws_ns: u64 = 0;
    for (all, 0..) |l, k| {
        if (!selected[k]) continue;
        var s: law.State = .{};
        for (workers) |w| {
            const from = w.states[k];
            s.applicable += from.applicable;
            s.inapplicable += from.inapplicable;
            s.violating += from.violating;
            s.violations += from.violations;
            s.nanoseconds += from.nanoseconds;
            try s.examples.appendSlice(arena, from.examples.items);
        }
        laws_ns += s.nanoseconds;
        const ok = s.violating == l.expect.documents and s.violations == l.expect.violations;
        if (!ok) failed = true;
        try out.print("{s: <5} {s} applicable {d} n/a {d} violating {d} violations {d}", .{ if (ok) "ok" else "FAIL", l.name, s.applicable, s.inapplicable, s.violating, s.violations });
        if (l.expect.reason) |reason| try out.print("  stated {d}/{d}: {s}", .{ l.expect.documents, l.expect.violations, reason });
        try out.print("\n", .{});
        std.mem.sort(law.Example, s.examples.items, {}, lessExample);
        for (s.examples.items[0..@min(s.examples.items.len, shown)]) |e| try out.print("        {s}\n", .{e.text});
    }
    const wall: u64 = @intCast(start.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds);
    const peak_kib: u64 = @intCast(std.posix.getrusage(std.posix.rusage.SELF).maxrss);
    try out.print("files {d}, parsed {d}; documents {d} (nested {d}); RSRC files {d}\n", .{ total.files, total.parsed, total.documents, total.nested, total.rsrc_files });
    try out.print("threads {d}  cpu: parse {d:.3} s  laws {d:.3} s  wall {d:.3} s  peak memory {d} MiB\n", .{ thread_count, seconds(total.parse_ns), seconds(laws_ns), seconds(wall), peak_kib / kib_per_mib });
    try out.flush();
    if (failed) std.process.exit(exit_violated);
}
