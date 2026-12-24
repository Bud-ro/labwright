const digest = @import("digest.zig");
const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const declarations = internal.declarations;
const schema = @import("schema.zig");
const std = @import("std");
const totals = @import("totals.zig");
const Spec = law.Spec;
const Table = lw.Table;
const Doc = lw.Doc;
const Worker = law.Worker;
const Step = internal.derive.build_order.Step;
const State = law.State;

const families = .{
    @import("container.zig"),
    @import("heaps.zig"),
    @import("types.zig"),
    @import("declared.zig"),
    @import("sections.zig"),
    @import("objects.zig"),
    @import("diagrams.zig"),
    @import("panels.zig"),
    @import("selector.zig"),
    schema,
    @import("encoding.zig"),
    @import("edits.zig"),
};

const all: []const Spec = blk: {
    var list: []const Spec = &.{};
    for (families) |family| list = list ++ family.laws;
    break :blk &list[0..list.len].*;
};

const max_file_bytes = 1 << 30;
const max_depth = 8;
const max_threads = 64;
const default_shown = 3;
const exit_violated = 1;
const exit_usage = 2;
const ns_per_s = 1e9;

const Pass = struct {
    io: std.Io,
    paths: []const []const u8,
    selected: []const bool,
    digesting: bool,
    file_digests: []u64,
    next: std.atomic.Value(usize) = .init(0),
    parse_ns: std.atomic.Value(u64) = .init(0),
    workers: []Worker,

    fn work(pass: *Pass, w: *Worker) void {
        while (true) {
            const at = pass.next.fetchAdd(1, .monotonic);
            if (at >= pass.paths.len) break;
            pass.file(w, @intCast(at));
        }
    }

    fn file(pass: *Pass, w: *Worker, at: u32) void {
        const path = pass.paths[at];
        const bytes = std.Io.Dir.cwd().readFileAlloc(pass.io, path, w.gpa, .limited(max_file_bytes)) catch return;
        defer w.gpa.free(bytes);
        const parsed = pass.parse(w, path, bytes);
        const status = if (parsed) |_| .ok else |e| internal.c.status(e);
        for (all, 0..) |*l, i| {
            if (!pass.selected[i]) continue;
            const on_file = l.onFile orelse continue;
            var ctx: law.Ctx = .{ .doc = null, .path = path, .file = at, .law = l, .state = &w.states[i], .worker = w };
            on_file(&ctx, status);
            w.states[i].documents += 1;
        }
        const doc = parsed catch return;
        defer doc.deinit();
        pass.document(w, doc, bytes, path, at, 0);
    }

    fn parse(pass: *Pass, w: *Worker, path: []const u8, bytes: []const u8) Doc.ParseError!*Doc {
        const read = internal.container.parse;
        const t0 = w.now();
        const stored = if (std.ascii.endsWithIgnoreCase(path, ".png")) read.readPng(w.gpa, bytes) else read.readImage(w.gpa, bytes, .none, 0);
        _ = pass.parse_ns.fetchAdd(w.now() - t0, .monotonic);
        const doc = try stored;
        errdefer doc.deinit();
        try internal.derive.build_order.all(doc, w);
        return doc;
    }

    fn document(pass: *Pass, w: *Worker, doc: *Doc, input: ?[]const u8, path: []const u8, at: u32, depth: u32) void {
        w.queried = @splat(false);
        w.documents += 1;
        if (depth > 0) w.nested += 1;
        for (all, 0..) |*l, i| {
            if (!pass.selected[i]) continue;
            const check = l.check orelse continue;
            const s = &w.states[i];
            var ctx: law.Ctx = .{ .doc = doc, .input = input, .path = path, .file = at, .law = l, .state = s, .worker = w };
            inline for (comptime std.enums.values(Table)) |t| {
                if (law.layerOf(t) != .catalog and contains(l.needs, t)) _ = law.rowsOf(w, doc, declarations.of(t).row);
            }
            const t0 = w.now();
            check(&ctx);
            s.nanoseconds += w.now() - t0;
            s.documents += 1;
            if (ctx.violated) s.violating += 1;
        }
        if (pass.digesting) {
            const d = digest.document(&w.digests, doc);
            if (pass.file_digests.len != 0) pass.file_digests[at] +%= d;
        }
        totals.document(&w.totals, doc);
        if (depth >= max_depth) return;
        const sections = law.rowsOf(w, doc, lw.Section);
        for (sections, 0..) |section, i| {
            if (section.body_table != .file) continue;
            const inner = doc.inner(.of(i)) orelse continue;
            const tag = law.fourccText(section.tag);
            const sub = w.gpa.print("{s}#{s}:{d}", .{ path, &tag, section.id }) catch law.oom();
            defer w.gpa.free(sub);
            pass.document(w, inner, null, sub, at, depth + 1);
        }
    }
};

fn contains(tables: []const Table, t: Table) bool {
    for (tables) |x| if (x == t) return true;
    return false;
}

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

fn keyText(buffer: []u8, l: *const Spec, key: u64) []const u8 {
    return switch (l.key) {
        .fourcc => std.mem.print(buffer, "{s}", .{&law.fourccText(@as(u32, @truncate(key)))}) catch buffer[0..0],
        .hex => std.mem.print(buffer, "0x{x}", .{key}) catch buffer[0..0],
        .enumeration => if (if (l.keyEnum) |f| f(key) else null) |name| name else std.mem.print(buffer, "{d}", .{key}) catch buffer[0..0],
        .number => std.mem.print(buffer, "{d}", .{key}) catch buffer[0..0],
        .table => if (Table.of(@intCast(key))) |t| @tagName(t) else std.mem.print(buffer, "{d}", .{key}) catch buffer[0..0],
    };
}

fn lessExample(_: void, a: law.Example, b: law.Example) bool {
    return a.file < b.file or (a.file == b.file and a.seq < b.seq);
}

fn lessKey(_: void, a: u64, b: u64) bool {
    return a < b;
}

const Out = *std.Io.Writer;

fn pinsMatch(ctx: *law.Ctx, l: *const Spec) bool {
    var ok = true;
    var buffer: [64]u8 = undefined;
    var it = ctx.state.tallies.iterator();
    while (it.next()) |e| {
        const key = keyText(&buffer, l, e.key_ptr.*);
        var pinned: u64 = 0;
        for (l.pins.?) |p| {
            if (std.mem.eql(u8, p.key, key)) pinned = p.count;
        }
        if (pinned != e.value_ptr.*) {
            ctx.fail(null, lw.schema.none, "{s}: pinned {d}, measured {d}", .{ key, pinned, e.value_ptr.* });
            ok = false;
        }
    }
    for (l.pins.?) |p| {
        var seen = false;
        var keys = ctx.state.tallies.keyIterator();
        while (keys.next()) |k| {
            if (std.mem.eql(u8, keyText(&buffer, l, k.*), p.key)) seen = true;
        }
        if (!seen and p.count != 0) {
            ctx.fail(null, lw.schema.none, "{s}: pinned {d}, measured 0", .{ p.key, p.count });
            ok = false;
        }
    }
    return ok;
}

fn printMeasured(out: Out, gpa: std.mem.Allocator, l: *const Spec, s: *State) !void {
    var keys: std.ArrayList(u64) = .empty;
    defer keys.deinit(gpa);
    var it = s.tallies.keyIterator();
    while (it.next()) |k| try keys.append(gpa, k.*);
    std.mem.sort(u64, keys.items, {}, lessKey);
    var buffer: [64]u8 = undefined;
    try out.print("    .pins = &.{{", .{});
    for (keys.items, 0..) |k, i| try out.print("{s} .{{ .key = \"{s}\", .count = {d} }}", .{ if (i == 0) "" else ",", keyText(&buffer, l, k), s.tallies.get(k).? });
    try out.print(" }},\n", .{});
}

fn inapplicable(l: *const Spec, table_rows: []const u64) ?Table {
    if (l.onFile != null) return null;
    for (l.needs) |t| {
        const empty = if (law.layerOf(t) == .catalog) catalogCount(t) == 0 else table_rows[t.id()] == 0;
        if (empty) return t;
    }
    return null;
}

fn catalogCount(t: Table) usize {
    return (lw.catalog.rowBytes(t)).len;
}

fn merge(gpa: std.mem.Allocator, into: *State, from: *State, limit: u32) void {
    into.documents += from.documents;
    into.violating += from.violating;
    into.violations += from.violations;
    into.nanoseconds += from.nanoseconds;
    into.examples.appendSlice(gpa, from.examples.items) catch law.oom();
    var it = from.tallies.iterator();
    while (it.next()) |e| {
        const entry = into.tallies.getOrPut(gpa, e.key_ptr.*) catch law.oom();
        if (!entry.found_existing) entry.value_ptr.* = 0;
        entry.value_ptr.* += e.value_ptr.*;
    }
    std.mem.sort(law.Example, into.examples.items, {}, lessExample);
    if (into.examples.items.len > limit) into.examples.shrinkRetainingCapacity(limit);
}

fn printList(out: Out) !void {
    for (all) |l| {
        try out.print("{s} {s}\n", .{ l.name, l.statement });
        if (l.expect.reason) |reason| try out.print("{s} stated: {d} documents, {d} violations: {s}\n", .{ l.name, l.expect.documents, l.expect.violations, reason });
    }
}

fn usage() noreturn {
    std.debug.print("usage: laws [--law NAME]... [--measure] [--pin-digests FILE] [--digests] [--show N] [--threads N] CORPUS_DIR | laws [--digests] --file PATH | laws --list\n", .{});
    std.process.exit(exit_usage);
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const gpa = std.heap.c_allocator;
    const args = try init.minimal.args.toSlice(arena);
    var buffer: [1 << 16]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    const out = &stdout.interface;

    const selected = try arena.alloc(bool, all.len);
    @memset(selected, false);
    var any = false;
    var measure = false;
    var shown: u32 = default_shown;
    var threads: usize = 0;
    var root: ?[]const u8 = null;
    var pinned = true;
    var pin_digests: ?[]const u8 = null;
    var print_digests = false;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--list")) {
            try printList(out);
            try out.flush();
            return;
        } else if (std.mem.eql(u8, arg, "--measure")) {
            measure = true;
        } else if (std.mem.eql(u8, arg, "--law") and i + 1 < args.len) {
            i += 1;
            var found = false;
            for (all, 0..) |l, k| {
                if (std.mem.eql(u8, l.name, args[i])) {
                    selected[k] = true;
                    found = true;
                }
            }
            if (!found) {
                std.debug.print("no law {s}\n", .{args[i]});
                std.process.exit(exit_usage);
            }
            any = true;
        } else if (std.mem.eql(u8, arg, "--pin-digests") and i + 1 < args.len) {
            i += 1;
            pin_digests = args[i];
        } else if (std.mem.eql(u8, arg, "--digests")) {
            print_digests = true;
        } else if (std.mem.eql(u8, arg, "--show") and i + 1 < args.len) {
            i += 1;
            shown = try std.fmt.parseInt(u32, args[i], 10);
        } else if (std.mem.eql(u8, arg, "--threads") and i + 1 < args.len) {
            i += 1;
            threads = try std.fmt.parseInt(usize, args[i], 10);
        } else if (std.mem.eql(u8, arg, "--file") and i + 1 < args.len) {
            i += 1;
            root = args[i];
            pinned = false;
        } else if (arg.len > 0 and arg[0] != '-' and root == null) {
            root = arg;
        } else usage();
    }
    const where = root orelse usage();
    if (!any) @memset(selected, true);
    law.pinned_run = pinned;
    law.pinning = pin_digests != null;
    law.indexCatalog();
    const digesting = (pinned or print_digests) and !any;
    if (pin_digests != null and !digesting) usage();
    digest.plan();
    totals.plan();

    const start = std.Io.Timestamp.now(io, .awake);
    const paths: []const []const u8 = if (pinned) try listFiles(arena, io, where) else &.{where};
    const thread_count = @max(1, @min(max_threads, if (threads != 0) threads else std.Thread.getCpuCount() catch 1, paths.len));
    const workers = try arena.alloc(Worker, thread_count);
    for (workers) |*w| {
        w.* = .{ .gpa = gpa, .io = io, .states = try arena.alloc(State, all.len), .shown_limit = shown };
        @memset(w.states, .{});
    }
    const file_digests = try arena.alloc(u64, if (print_digests and pinned) paths.len else 0);
    @memset(file_digests, 0);
    var pass: Pass = .{ .io = io, .paths = paths, .selected = selected, .digesting = digesting, .file_digests = file_digests, .workers = workers };
    var handles: [max_threads]std.Thread = undefined;
    for (workers, 0..) |*w, k| handles[k] = try std.Thread.spawn(.{}, Pass.work, .{ &pass, w });
    for (handles[0..thread_count]) |h| h.join();

    const total = try arena.alloc(State, all.len);
    @memset(total, .{});
    var table_rows: [Table.count]u64 = @splat(0);
    var step_ns: std.EnumArray(Step, u64) = .initFill(0);
    var documents: u64 = 0;
    var nested: u64 = 0;
    var digests: digest.Measured = @splat(.{});
    var sum: totals.Bytes = .{};
    if (digesting) digest.catalog(&digests);
    for (workers) |*w| {
        documents += w.documents;
        nested += w.nested;
        sum.inflated += w.totals.inflated;
        sum.undecoded += w.totals.undecoded;
        sum.classed += w.totals.classed;
        for (total, w.states) |*into, *from| merge(gpa, into, from, shown);
        for (&table_rows, w.table_rows) |*a, b| a.* += b;
        for (std.enums.values(Step)) |step| step_ns.getPtr(step).* += w.step_nanoseconds.get(step);
        for (&digests, w.digests) |*a, b| {
            a.rows += b.rows;
            for (&a.fields, b.fields) |*x, y| x.* +%= y;
        }
    }

    var failed = false;
    var applicable: usize = 0;
    var not_applicable: usize = 0;
    var main_worker: Worker = .{ .gpa = gpa, .io = io, .states = total, .shown_limit = shown };
    for (all, 0..) |*l, k| {
        if (!selected[k]) continue;
        if (inapplicable(l, &table_rows)) |t| {
            try out.print("n/a   {s} no document of this run has a row of {s}\n", .{ l.name, @tagName(t) });
            not_applicable += 1;
            continue;
        }
        applicable += 1;
        const s = &total[k];
        var ctx: law.Ctx = .{ .doc = null, .path = "(corpus)", .file = std.math.maxInt(u32), .law = l, .state = s, .worker = &main_worker };
        if (l.finish) |finish| finish(&ctx);
        const violating = s.violating;
        const violations = s.violations;
        const ok_violations = if (pinned) violating == l.expect.documents and violations == l.expect.violations else violations == 0;
        const ok_census = l.pins == null or !pinned or pinsMatch(&ctx, l);
        const ok = ok_violations and ok_census;
        try out.print("{s: <5} {s} documents {d} violating {d} violations {d}", .{ if (ok) "ok" else "FAIL", l.name, s.documents, violating, violations });
        if (l.expect.reason) |reason| try out.print("  stated {d}/{d}: {s}", .{ l.expect.documents, l.expect.violations, reason });
        if (l.pins != null) try out.print("  census of {d} keys{s}", .{ s.tallies.count(), if (!ok_census) " differing from the pins" else if (pinned) " as pinned" else ", not compared outside a corpus run" });
        try out.print("\n", .{});
        std.mem.sort(law.Example, s.examples.items, {}, lessExample);
        for (s.examples.items[0..@min(s.examples.items.len, shown)]) |e| try out.print("        {s}\n", .{e.text});
        if (measure and l.pins != null) try printMeasured(out, gpa, l, s);
        if (!ok) failed = true;
    }
    if (pin_digests) |path| {
        const observed = for (all, 0..) |l, k| {
            if (std.mem.eql(u8, l.name, schema.observed_law)) break &total[k].tallies;
        } else unreachable;
        try digest.write(io, path, &digests, observed);
        try out.print("digests of {d} tables written to {s}\n", .{ Table.count, path });
    } else if (digesting and pinned and !try digest.check(out, &digests)) failed = true;
    if (print_digests and pinned) {
        for (paths, file_digests) |path, d| try out.print("digest 0x{x:0>16} {s}\n", .{ d, path });
    } else if (print_digests) try digest.print(out, &digests);
    try out.print("laws {d} applicable, {d} not applicable; files {d}, documents {d} (nested {d})\n", .{ applicable, not_applicable, paths.len, documents, nested });
    try out.print("section bytes {d}  undecoded {d} ({d:.2}%)  classed {d}\n", .{ sum.inflated, sum.undecoded, if (sum.inflated == 0) 0 else 100 * @as(f64, @floatFromInt(sum.undecoded)) / @as(f64, @floatFromInt(sum.inflated)), sum.classed });
    var tables_ns: u64 = 0;
    for (step_ns.values) |n| tables_ns += n;
    var laws_ns: u64 = 0;
    for (total) |s| laws_ns += s.nanoseconds;
    const wall = start.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds;
    try out.print("threads {d}  cpu: parse {d:.3} s  tables {d:.3} s  laws {d:.3} s  wall {d:.3} s\n", .{ thread_count, seconds(pass.parse_ns.load(.monotonic)), seconds(tables_ns), seconds(laws_ns), seconds(@intCast(wall)) });
    try out.print("tables:", .{});
    for (std.enums.values(Step)) |step| try out.print(" {s} {d:.3} s;", .{ @tagName(step), seconds(step_ns.get(step)) });
    try out.print("\n", .{});
    try out.flush();
    if (failed) std.process.exit(exit_violated);
}

fn seconds(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) / ns_per_s;
}
