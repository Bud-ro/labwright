const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const cells = @import("cells");
const corpus = @import("corpus");
const Store = cells.Store;
const Cell = cells.Cell;
const edit = cells.edit;
const outline_file = cells.outline;
const Outline = outline_file.Outline;
const Node = outline_file.Node;
const container = cells.container;

const usage_exit = 2;
const file_flag = "--file=";
const failure_exit = 1;
const default_edits = 10_000;
const default_seed = 5;
const max_shift = 7;
const label_mark = '+';
const muid_tag = std.mem.readInt(u32, "MUID", .big);
const budget_bytes = 16 * 1024;
const budget_ns = 50 * std.time.ns_per_us;
const percentiles = [_]usize{ 50, 90, 99, 100 };
const percent = 100;
const half_word_bits = 16;

const Kind = enum { move, relabel, clone, delete };

const Flag = enum {
    largest,
    sample,
    edits,
    seed,
    check,
    hash,
    files,
    checked,

    fn prefix(f: Flag) []const u8 {
        return switch (f) {
            inline else => |t| "--" ++ @tagName(t) ++ "=",
        };
    }
};

const Options = struct {
    largest: bool = false,
    sample: usize = 0,
    edits: usize = default_edits,
    seed: u64 = default_seed,
    check: usize = 1,
    hash: usize = 1,
    files: usize = std.math.maxInt(usize),
};

const Target = struct { heap: u32, chain: []const u32, bounds: bool, label: bool, objects: u32 };

const Sample = struct { objects: u32 = 0, written: u32, edit_ns: u64, outline_ns: u64, edit_cpu_ns: u64, outline_cpu_ns: u64, built: u32 };

const Totals = struct {
    samples: std.EnumArray(Kind, std.ArrayList(Sample)) = .initFill(.empty),
    refused: std.EnumArray(Kind, u64) = .initFill(0),
    files: u64 = 0,
    edits: u64 = 0,
    allocated_before: u64 = 0,
    allocated_after: u64 = 0,
    outline_allocated: u64 = 0,
    outline_before: u64 = 0,
    outline_parts: [3]u64 = @splat(0),
    compacted: u64 = 0,
    versions_checked: u64 = 0,
    version_failures: u64 = 0,
    held_checks: u64 = 0,
    held_failures: u64 = 0,
    reparse_failures: u64 = 0,
    compact_failures: u64 = 0,
    rollback_failures: u64 = 0,
    largest_clone_objects: u64 = 0,
};

const Digest = struct {
    hasher: std.hash.Wyhash = .init(0),
    invalid: u64 = 0,

    fn cell(d: *Digest, s: *const Store, c: Cell) void {
        if (!s.holds(c)) {
            d.invalid += 1;
            return;
        }
        d.hasher.update(std.mem.asBytes(&[_]u32{@backingInt(c.kind) | @as(u32, c.lead) << 8 | @as(u32, c.tag) << 16}));
        switch (cells.store.storageOf(c.kind)) {
            .value => d.hasher.update(std.mem.asBytes(&[_]u32{ c.a, c.b })),
            .bytes => d.hasher.update(s.bytesOf(c)),
            .run => for (s.run(c)) |kid| d.cell(s, kid),
        }
    }

    fn of(s: *const Store, root: u32) struct { hash: u64, invalid: u64 } {
        var d: Digest = .{};
        d.cell(s, s.cell(root));
        return .{ .hash = d.hasher.final(), .invalid = d.invalid };
    }
};

const Program = struct {
    gpa: Allocator,
    words: std.ArrayList(u32) = .empty,
    bytes: std.ArrayList(u8) = .empty,

    fn reset(p: *Program) void {
        p.words.clearRetainingCapacity();
        p.bytes.clearRetainingCapacity();
    }

    fn deinit(p: *Program) void {
        p.words.deinit(p.gpa);
        p.bytes.deinit(p.gpa);
    }

    fn put(p: *Program, words: []const u32) !void {
        try p.words.appendSlice(p.gpa, words);
    }

    fn path(p: *Program, steps: []const u32, anchored: bool) !void {
        try p.put(&.{@as(u32, @intCast(steps.len)) | if (anchored) edit.anchored else 0});
        try p.put(steps);
    }

    fn cell(p: *Program, c: Cell) !void {
        const word: edit.CellWord = .{ .kind = @backingInt(c.kind), .lead = c.lead, .tag = c.tag };
        try p.put(&.{ @bitCast(word), c.a, c.b });
    }

    fn set(p: *Program, steps: []const u32, anchored: bool, c: Cell) !void {
        try p.put(&.{@backingInt(edit.Op.set)});
        try p.path(steps, anchored);
        try p.cell(c);
    }

    fn setBytes(p: *Program, steps: []const u32, c: Cell, bytes: []const u8) !void {
        var spec = c;
        spec.a = @intCast(p.bytes.items.len);
        spec.b = @intCast(bytes.len);
        try p.bytes.appendSlice(p.gpa, bytes);
        try p.set(steps, false, spec);
    }

    fn splice(p: *Program, steps: []const u32, start: u32, remove: u32) !void {
        try p.put(&.{@backingInt(edit.Op.splice)});
        try p.path(steps, false);
        try p.put(&.{ start, remove, 0 });
    }

    fn share(p: *Program, from: u32, from_steps: []const u32, steps: []const u32, at: u32) !void {
        try p.put(&.{ @backingInt(edit.Op.share), from });
        try p.path(from_steps, false);
        try p.path(steps, false);
        try p.put(&.{at});
    }
};

const Session = struct {
    gpa: Allocator,
    io: std.Io,
    store: Store,
    codec: cells.Codec = .{},
    editor: edit.Editor = undefined,
    outline: Outline,
    roots: std.ArrayList(u32) = .empty,
    hashes: std.ArrayList(struct { version: usize, hash: u64 }) = .empty,
    steps: std.ArrayList(u32) = .empty,
    other: std.ArrayList(u32) = .empty,
    label: std.ArrayList(u8) = .empty,
    ids: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    heaps: std.ArrayList(outline_file.HeapEntry) = .empty,

    fn deinit(s: *Session) void {
        s.editor.deinit();
        s.outline.deinit();
        s.roots.deinit(s.gpa);
        s.hashes.deinit(s.gpa);
        s.steps.deinit(s.gpa);
        s.other.deinit(s.gpa);
        s.label.deinit(s.gpa);
        s.ids.deinit(s.gpa);
        s.heaps.deinit(s.gpa);
        s.codec.deinit();
        s.store.deinit();
    }

    fn latest(s: *const Session) u32 {
        return s.roots.items[s.roots.items.len - 1];
    }

    fn refreshOutline(s: *Session, root: u32) !void {
        const heaps = try s.outline.version(&s.store, s.store.cell(root));
        s.heaps.clearRetainingCapacity();
        try s.heaps.appendSlice(s.gpa, heaps);
    }

    fn appendSteps(s: *Session, into: *std.ArrayList(u32), steps: []const u8) !void {
        for (steps) |step| try into.append(s.gpa, step);
    }

    fn link(s: *const Session, n: Node, k: u32) []const u32 {
        return s.outline.wordsAt(n.kids_at + k * outline_file.link_words, outline_file.link_words);
    }

    fn objectAt(s: *Session, t: Target, into: *std.ArrayList(u32)) !Node {
        into.clearRetainingCapacity();
        const h = s.heaps.items[t.heap];
        try s.appendSteps(into, s.outline.stepsAt(h.steps_at, h.steps_len));
        var n = s.outline.node(h.node);
        for (t.chain) |k| {
            const l = s.link(n, k);
            try s.appendSteps(into, s.outline.stepsAt(l[@backingInt(outline_file.Link.steps_at)], l[@backingInt(outline_file.Link.steps_len)]));
            n = s.outline.node(l[@backingInt(outline_file.Link.target)]);
        }
        return n;
    }

    fn cellAt(s: *const Session, root: u32, steps: []const u32) Cell {
        var c = s.store.cell(root);
        for (steps) |step| c = s.store.run(c)[step];
        return c;
    }

    fn muidSteps(s: *Session, into: *std.ArrayList(u32)) !?u32 {
        const image = s.store.cell(s.latest());
        if (image.kind != .image) return null;
        const blocks = s.store.run(image)[@backingInt(container.ImageChild.blocks)];
        for (s.store.run(blocks), 0..) |block, i| {
            if (block.kind != .block) continue;
            const parts = s.store.run(block);
            if (parts[@backingInt(container.BlockChild.tag)].a != muid_tag) continue;
            const sections = parts[@backingInt(container.BlockChild.sections)];
            if (sections.b == 0) return null;
            const body = s.store.run(s.store.run(sections)[0])[@backingInt(container.SectionChild.body)];
            if (body.kind != .record or body.b == 0 or s.store.run(body)[0].kind != .int) return null;
            into.clearRetainingCapacity();
            try into.appendSlice(s.gpa, &.{ @backingInt(container.ImageChild.blocks), @intCast(i), @backingInt(container.BlockChild.sections), 0, @backingInt(container.SectionChild.body), 0 });
            return s.store.run(body)[0].a;
        }
        return null;
    }

    fn collectClone(s: *Session, p: *Program, n: Node, rel: *std.ArrayList(u32), object_steps: []const u32, next: *u32) !void {
        const base = rel.items.len;
        for (0..n.open_depth) |_| try rel.append(s.gpa, 0);
        next.* += 1;
        try s.ids.put(s.gpa, n.oid, next.*);
        s.other.clearRetainingCapacity();
        try s.other.appendSlice(s.gpa, object_steps);
        try s.other.appendSlice(s.gpa, rel.items);
        const old = s.cellAt(s.latest(), s.other.items);
        try p.set(rel.items, true, .{ .kind = .open, .lead = old.lead, .tag = cells.heap.HeapTag.raw(.{ .id = cells.heap.HeapTag.of(old).id }), .a = n.class, .b = next.* });
        rel.shrinkRetainingCapacity(base);
        for (0..n.kids_len) |k| {
            const l = s.link(n, @intCast(k));
            const mark = rel.items.len;
            try s.appendSteps(rel, s.outline.stepsAt(l[@backingInt(outline_file.Link.steps_at)], l[@backingInt(outline_file.Link.steps_len)]));
            try s.collectClone(p, s.outline.node(l[@backingInt(outline_file.Link.target)]), rel, object_steps, next);
            rel.shrinkRetainingCapacity(mark);
        }
    }

    fn remapRefs(s: *Session, p: *Program, n: Node, rel: *std.ArrayList(u32), object_steps: []const u32) !void {
        const refs = s.outline.wordsAt(n.refs_at, n.refs_len * outline_file.link_words);
        var k: usize = 0;
        while (k < refs.len) : (k += outline_file.link_words) {
            const target = refs[k + @backingInt(outline_file.Link.target)];
            const fresh = s.ids.get(target) orelse continue;
            const mark = rel.items.len;
            try s.appendSteps(rel, s.outline.stepsAt(refs[k + @backingInt(outline_file.Link.steps_at)], refs[k + @backingInt(outline_file.Link.steps_len)]));
            s.other.clearRetainingCapacity();
            try s.other.appendSlice(s.gpa, object_steps);
            try s.other.appendSlice(s.gpa, rel.items);
            const old = s.cellAt(s.latest(), s.other.items);
            try p.set(rel.items, true, .{ .kind = .ref, .lead = old.lead, .tag = cells.heap.HeapTag.raw(.{ .id = cells.heap.HeapTag.of(old).id }), .a = fresh });
            rel.shrinkRetainingCapacity(mark);
        }
        for (0..n.kids_len) |kid| {
            const l = s.link(n, @intCast(kid));
            const mark = rel.items.len;
            try s.appendSteps(rel, s.outline.stepsAt(l[@backingInt(outline_file.Link.steps_at)], l[@backingInt(outline_file.Link.steps_len)]));
            try s.remapRefs(p, s.outline.node(l[@backingInt(outline_file.Link.target)]), rel, object_steps);
            rel.shrinkRetainingCapacity(mark);
        }
    }
};

fn collect(gpa: Allocator, o: *const Outline, heap: u32, n: Node, chain: *std.ArrayList(u32), out: *std.ArrayList(Target)) !u32 {
    var objects: u32 = 1;
    const at = out.items.len;
    if (chain.items.len != 0) try out.append(gpa, .{ .heap = heap, .chain = try gpa.dupe(u32, chain.items), .bounds = n.flags.bounds, .label = n.flags.label, .objects = 0 });
    for (0..n.kids_len) |k| {
        const l = o.wordsAt(n.kids_at + @as(u32, @intCast(k)) * outline_file.link_words, outline_file.link_words);
        try chain.append(gpa, @intCast(k));
        objects += try collect(gpa, o, heap, o.node(l[@backingInt(outline_file.Link.target)]), chain, out);
        chain.items.len -= 1;
    }
    if (chain.items.len != 0) out.items[at].objects = objects;
    return objects;
}

fn records(s: *const Store, c: Cell) u64 {
    var n: u64 = 0;
    for (s.run(c)) |kid| switch (kid.kind) {
        .chunk => n += records(s, kid),
        .nest => n += records(s, kid) + @intFromBool(kid.lead != cells.heap.unclosed),
        else => n += 1,
    };
    return n;
}

fn nanos(io: std.Io) i96 {
    return std.Io.Timestamp.now(io, .awake).toNanoseconds();
}

fn cpuNanos(io: std.Io) i96 {
    return std.Io.Clock.cpu_thread.now(io).toNanoseconds();
}

fn emitHash(s: *Session, root: u32) !u64 {
    const out = try cells.emit.emitAlloc(s.gpa, &s.store, s.store.cell(root), .inflated, &s.codec);
    defer s.gpa.free(out);
    return std.hash.Wyhash.hash(0, out);
}

fn runFile(gpa: Allocator, io: std.Io, file: []const u8, options: Options, only_heap: ?u32, totals: *Totals, out: *std.Io.Writer) !void {
    var s: Session = .{ .gpa = gpa, .io = io, .store = .init(gpa), .outline = .init(gpa) };
    s.editor = .init(&s.store, &s.codec);
    defer s.deinit();
    var stats: cells.parse.Stats = .{};
    try s.roots.append(gpa, cells.parse.parse(&s.store, &s.codec, file, .{}, &stats) catch return);
    try s.refreshOutline(s.latest());
    var targets: std.ArrayList(Target) = .empty;
    defer {
        for (targets.items) |t| gpa.free(t.chain);
        targets.deinit(gpa);
    }
    var chain: std.ArrayList(u32) = .empty;
    defer chain.deinit(gpa);
    for (s.heaps.items, 0..) |h, k| {
        if (only_heap != null and only_heap.? != k) continue;
        _ = try collect(gpa, &s.outline, @intCast(k), s.outline.node(h.node), &chain, &targets);
    }
    if (targets.items.len == 0) return;
    var with_bounds: std.ArrayList(usize) = .empty;
    defer with_bounds.deinit(gpa);
    var with_label: std.ArrayList(usize) = .empty;
    defer with_label.deinit(gpa);
    for (targets.items, 0..) |t, k| {
        if (t.bounds) try with_bounds.append(gpa, k);
        if (t.label) try with_label.append(gpa, k);
    }
    totals.files += 1;
    totals.allocated_before += s.store.allocatedCells() + s.store.allocatedPool();
    totals.outline_before += s.outline.nodes.allocated() + s.outline.words.allocated() + s.outline.steps.allocated();
    const held = Digest.of(&s.store, s.roots.items[0]);
    try s.hashes.append(gpa, .{ .version = 0, .hash = try emitHash(&s, s.roots.items[0]) });
    var prng: std.Random.DefaultPrng = .init(options.seed ^ file.len);
    const random = prng.random();
    var p: Program = .{ .gpa = gpa };
    defer p.deinit();
    var clone_at: ?struct { parent: []u32, index: u32 } = null;
    defer if (clone_at) |c| gpa.free(c.parent);
    var muid: std.ArrayList(u32) = .empty;
    defer muid.deinit(gpa);
    for (0..options.edits) |i| {
        const kind: Kind = @fromBackingInt(@intCast(i % std.enums.values(Kind).len));
        var cloned_objects: u32 = 0;
        p.reset();
        switch (kind) {
            .move => {
                if (with_bounds.items.len == 0) continue;
                const t = targets.items[with_bounds.items[random.uintLessThan(usize, with_bounds.items.len)]];
                const n = try s.objectAt(t, &s.steps);
                try s.appendSteps(&s.steps, s.outline.stepsAt(n.bounds_steps_at, n.bounds_steps_len));
                const old = s.cellAt(s.latest(), s.steps.items);
                const dy: i32 = random.intRangeAtMost(i32, -max_shift, max_shift);
                const dx: i32 = random.intRangeAtMost(i32, -max_shift, max_shift);
                const top: u16 = @bitCast(@as(i16, @truncate(n.top + dy)));
                const left: u16 = @bitCast(@as(i16, @truncate(n.left + dx)));
                const bottom: u16 = @bitCast(@as(i16, @truncate(n.bottom + dy)));
                const right: u16 = @bitCast(@as(i16, @truncate(n.right + dx)));
                try p.set(s.steps.items, false, .{ .kind = .rect, .lead = old.lead, .tag = old.tag, .a = @as(u32, top) << half_word_bits | left, .b = @as(u32, bottom) << half_word_bits | right });
            },
            .relabel => {
                if (with_label.items.len == 0) continue;
                const t = targets.items[with_label.items[random.uintLessThan(usize, with_label.items.len)]];
                const n = try s.objectAt(t, &s.steps);
                try s.appendSteps(&s.steps, s.outline.stepsAt(n.label_steps_at, n.label_steps_len));
                const old = s.cellAt(s.latest(), s.steps.items);
                const text = s.store.bytesOf(old);
                s.label.clearRetainingCapacity();
                if (text.len > 1 and text[text.len - 1] == label_mark) {
                    try s.label.appendSlice(gpa, text[0 .. text.len - 1]);
                } else {
                    try s.label.appendSlice(gpa, text);
                    try s.label.append(gpa, label_mark);
                }
                var tag = cells.heap.HeapTag.of(old);
                if (s.label.items.len >= cells.heap.escaped_len) tag.alternate = false;
                try p.setBytes(s.steps.items, .{ .kind = .string, .lead = old.lead, .tag = tag.raw() }, s.label.items);
            },
            .clone => {
                const uid = try s.muidSteps(&muid) orelse continue;
                const t = targets.items[random.uintLessThan(usize, targets.items.len)];
                const n = try s.objectAt(t, &s.steps);
                const parent = s.steps.items[0 .. s.steps.items.len - 1];
                const index = s.steps.items[s.steps.items.len - 1] + 1;
                try p.share(s.latest(), s.steps.items, parent, index);
                s.ids.clearRetainingCapacity();
                var rel: std.ArrayList(u32) = .empty;
                defer rel.deinit(gpa);
                var next = uid;
                const object_steps = try gpa.dupe(u32, s.steps.items);
                defer gpa.free(object_steps);
                try s.collectClone(&p, n, &rel, object_steps, &next);
                rel.clearRetainingCapacity();
                try s.remapRefs(&p, n, &rel, object_steps);
                try p.set(muid.items, false, .{ .kind = .int, .lead = @backingInt(cells.store.Word.be32), .a = next });
                totals.largest_clone_objects = @max(totals.largest_clone_objects, t.objects);
                cloned_objects = t.objects;
            },
            .delete => {
                const c = clone_at orelse continue;
                try p.splice(c.parent, c.index, 1);
                gpa.free(c.parent);
                clone_at = null;
            },
        }
        const before = s.store.mark();
        const c0 = cpuNanos(io);
        const t0 = nanos(io);
        const outcome = s.editor.apply(s.latest(), p.words.items, p.bytes.items) catch |err| switch (err) {
            error.Refused => {
                totals.refused.getPtr(kind).* += 1;
                if (!std.meta.eql(before, s.store.mark())) totals.rollback_failures += 1;
                continue;
            },
            else => |other| return other,
        };
        const t1 = nanos(io);
        const c1 = cpuNanos(io);
        if (kind == .clone) {
            const anchor = s.editor.anchor.items;
            if (clone_at) |c| gpa.free(c.parent);
            clone_at = .{ .parent = try gpa.dupe(u32, anchor[0 .. anchor.len - 1]), .index = anchor[anchor.len - 1] };
        }
        const built = s.outline.built;
        const c2 = cpuNanos(io);
        const t2_start = nanos(io);
        try s.refreshOutline(outcome.root);
        const t2 = nanos(io);
        const c3 = cpuNanos(io);
        try s.roots.append(gpa, outcome.root);
        totals.edits += 1;
        try totals.samples.getPtr(kind).append(gpa, .{
            .objects = cloned_objects,
            .written = outcome.cells * @sizeOf(Cell) + outcome.bytes,
            .edit_ns = @intCast(t1 - t0),
            .outline_ns = @intCast(t2 - t2_start),
            .edit_cpu_ns = @intCast(c1 - c0),
            .outline_cpu_ns = @intCast(c3 - c2),
            .built = @intCast(s.outline.built - built),
        });
        if (options.hash != 0 and (i + 1) % options.hash == 0) try s.hashes.append(gpa, .{ .version = s.roots.items.len - 1, .hash = try emitHash(&s, outcome.root) });
        if (options.check != 0 and (i + 1) % options.check == 0) {
            totals.held_checks += 1;
            const now = Digest.of(&s.store, s.roots.items[0]);
            if (now.hash != held.hash or now.invalid != 0) totals.held_failures += 1;
        }
    }
    for (s.hashes.items) |h| {
        totals.versions_checked += 1;
        if (try emitHash(&s, s.roots.items[h.version]) != h.hash) totals.version_failures += 1;
    }
    const final = s.latest();
    const stored = try cells.emit.emitAlloc(gpa, &s.store, s.store.cell(final), .stored, &s.codec);
    defer gpa.free(stored);
    var again: Store = .init(gpa);
    defer again.deinit();
    var again_stats: cells.parse.Stats = .{};
    const back = cells.parse.parse(&again, &s.codec, stored, .{}, &again_stats) catch null;
    if (back == null or !edit.same(&s.store, s.store.cell(final), &again, again.cell(back.?))) totals.reparse_failures += 1;
    totals.allocated_after += s.store.allocatedCells() + s.store.allocatedPool();
    totals.outline_allocated += s.outline.nodes.allocated() + s.outline.words.allocated() + s.outline.steps.allocated();
    totals.outline_parts[0] += s.outline.nodes.allocated();
    totals.outline_parts[1] += s.outline.words.allocated();
    totals.outline_parts[2] += s.outline.steps.allocated();
    var fresh: Store = .init(gpa);
    defer fresh.deinit();
    var compactor: edit.Compactor = .{ .from = &s.store, .to = &fresh };
    defer compactor.deinit();
    const kept = [_]u32{ s.roots.items[0], final };
    for (kept) |root| {
        const copied = try compactor.root(root);
        const a = try cells.emit.emitAlloc(gpa, &s.store, s.store.cell(root), .inflated, &s.codec);
        defer gpa.free(a);
        const b = try cells.emit.emitAlloc(gpa, &fresh, fresh.cell(copied), .inflated, &s.codec);
        defer gpa.free(b);
        if (!std.mem.eql(u8, a, b)) totals.compact_failures += 1;
    }
    totals.compacted += fresh.allocatedCells() + fresh.allocatedPool();
    if (options.largest) try out.print("objects={d} with_bounds={d} with_label={d} versions={d}\n", .{ targets.items.len, with_bounds.items.len, with_label.items.len, s.roots.items.len });
}

const Field = enum { objects, oid, class, parent, bounds, label, refs };

const Agreement = struct {
    counts: std.EnumArray(Field, u64) = .initFill(0),
    differ: std.EnumArray(Field, u64) = .initFill(0),
    shown: usize = 0,
};

const shown_limit = 8;

fn normalized(gpa: Allocator, text: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        if (text[i] == '\r' and i + 1 < text.len and text[i + 1] == '\n') continue;
        try out.append(gpa, if (text[i] == '\r') '\n' else text[i]);
    }
    return out.toOwnedSlice(gpa);
}

fn agree(gpa: Allocator, file: []const u8, path: []const u8, a: *Agreement, out: *std.Io.Writer) !void {
    var store: Store = .init(gpa);
    defer store.deinit();
    var codec: cells.Codec = .{};
    defer codec.deinit();
    var stats: cells.parse.Stats = .{};
    const r = cells.parse.parse(&store, &codec, file, .{ .depth = 0 }, &stats) catch return;
    var o: Outline = .init(gpa);
    defer o.deinit();
    const heaps = try gpa.dupe(outline_file.HeapEntry, try o.version(&store, store.cell(r)));
    defer gpa.free(heaps);
    var summary: cells.summary.DerivedObjectSummary = .init(gpa);
    defer summary.deinit();
    for (heaps, 0..) |h, k| {
        var c = store.cell(r);
        for (o.stepsAt(h.steps_at, h.steps_len)) |step| c = store.run(c)[step];
        const kind: cells.summary.HeapKind = if (h.tag == std.mem.readInt(u32, "BDHb", .big)) .block_diagram else .front_panel;
        try summary.heapOf(&store, c, kind, @intCast(k));
    }
    try summary.finish();
    const objects = summary.rows.object.slice();
    const bounds = summary.rows.bounds.slice();
    const details = summary.rows.detail.slice();
    const refs = summary.rows.ref.slice();
    var order: std.ArrayList(struct { node: Node, parent: ?u32 }) = .empty;
    defer order.deinit(gpa);
    const Walk = struct {
        fn walk(g: Allocator, ol: *const Outline, n: Node, parent: ?u32, into: anytype) !void {
            for (0..n.kids_len) |k| {
                const l = ol.wordsAt(n.kids_at + @as(u32, @intCast(k)) * outline_file.link_words, outline_file.link_words);
                const kid = ol.node(l[@backingInt(outline_file.Link.target)]);
                try into.append(g, .{ .node = kid, .parent = parent });
                try walk(g, ol, kid, kid.oid, into);
            }
        }
    };
    for (heaps) |h| try Walk.walk(gpa, &o, o.node(h.node), null, &order);
    a.counts.getPtr(.objects).* += order.items.len;
    if (order.items.len != summary.rows.object.len) {
        a.differ.getPtr(.objects).* += 1;
        if (a.shown < shown_limit) try out.print("objects differ in {s}: outline {d} summary {d}\n", .{ path, order.items.len, summary.rows.object.len });
        a.shown += 1;
        return;
    }
    for (order.items, 0..) |entry, row| {
        const n = entry.node;
        var bad: ?Field = null;
        if (objects.items(.oid)[row] != n.oid) bad = .oid;
        if (objects.items(.class_code)[row] != n.class) bad = .class;
        const parent_row = objects.items(.parent)[row];
        const parent: ?u32 = if (parent_row < 0) null else objects.items(.oid)[@intCast(parent_row)];
        if (!std.meta.eql(parent, entry.parent)) bad = .parent;
        const b = objects.items(.bounds)[row];
        if ((b >= 0) != n.flags.bounds) bad = .bounds else if (b >= 0) {
            const k: usize = @intCast(b);
            if (bounds.items(.top)[k] != n.top or bounds.items(.left)[k] != n.left or bounds.items(.bottom)[k] != n.bottom or bounds.items(.right)[k] != n.right) bad = .bounds;
        }
        const d = objects.items(.detail)[row];
        const has_label = d >= 0 and details.items(.present)[@intCast(d)].label_record;
        if (has_label != n.flags.label) bad = .label else if (has_label) {
            const k: usize = @intCast(d);
            const want = summary.strings.items[details.items(.label_at)[k]..][0..details.items(.label_len)[k]];
            const got = try normalized(gpa, store.bytesOf(.{ .kind = .string, .a = n.label_at, .b = n.label_len }));
            defer gpa.free(got);
            if (!std.mem.eql(u8, want, got)) bad = .label;
        }
        const first: u32 = if (row == 0) 0 else objects.items(.refs_end)[row - 1];
        const end = objects.items(.refs_end)[row];
        const mine = o.wordsAt(n.refs_at, n.refs_len * outline_file.link_words);
        if (end - first != n.refs_len) bad = .refs else for (first..end, 0..) |k, i| {
            if (refs.items(.target)[k] != mine[i * outline_file.link_words]) bad = .refs;
        }
        inline for (.{ Field.oid, Field.class, Field.parent, Field.bounds, Field.label, Field.refs }) |f| a.counts.getPtr(f).* += 1;
        if (bad) |f| {
            a.differ.getPtr(f).* += 1;
            if (a.shown < shown_limit) try out.print("{t} differs in {s} at object {d} (oid {d})\n", .{ f, path, row, n.oid });
            a.shown += 1;
        }
    }
}

fn report(gpa: Allocator, totals: *Totals, out: *std.Io.Writer) !void {
    try out.print("files={d} edits={d}\n", .{ totals.files, totals.edits });
    for (std.enums.values(Kind)) |kind| {
        const all = totals.samples.getPtr(kind).items;
        try out.print("{t}: n={d} refused={d}", .{ kind, all.len, totals.refused.get(kind) });
        if (all.len == 0) {
            try out.print("\n", .{});
            continue;
        }
        const values = try gpa.alloc(u64, all.len);
        defer gpa.free(values);
        inline for (.{ "written", "edit_ns", "edit_cpu_ns", "outline_ns", "outline_cpu_ns", "built" }) |field| {
            for (all, values) |sample, *v| v.* = @field(sample, field);
            std.mem.sort(u64, values, {}, std.sort.asc(u64));
            try out.print(" {s}[", .{field});
            for (percentiles) |q| try out.print(" p{d}={d}", .{ q, values[@min(values.len - 1, values.len * q / percent)] });
            try out.print(" ]", .{});
        }
        var over_bytes: usize = 0;
        var over_time: usize = 0;
        var over_cpu: usize = 0;
        var outline_over: usize = 0;
        for (all) |sample| {
            over_bytes += @intFromBool(sample.written > budget_bytes);
            over_time += @intFromBool(sample.edit_ns > budget_ns);
            over_cpu += @intFromBool(sample.edit_cpu_ns > budget_ns);
            outline_over += @intFromBool(sample.outline_cpu_ns > budget_ns);
        }
        try out.print(" over_16k={d} over_50us={d} over_50us_cpu={d} outline_over_50us_cpu={d}", .{ over_bytes, over_time, over_cpu, outline_over });
        if (kind == .clone) {
            var largest_within: u32 = 0;
            var smallest_over: u32 = std.math.maxInt(u32);
            var largest_fast: u32 = 0;
            var smallest_slow: u32 = std.math.maxInt(u32);
            for (all) |sample| {
                if (sample.written > budget_bytes) smallest_over = @min(smallest_over, sample.objects) else largest_within = @max(largest_within, sample.objects);
                if (sample.edit_cpu_ns > budget_ns) smallest_slow = @min(smallest_slow, sample.objects) else largest_fast = @max(largest_fast, sample.objects);
            }
            try out.print(" objects_within_16k<={d} objects_over_16k>={d} objects_within_50us<={d} objects_over_50us>={d}", .{ largest_within, smallest_over, largest_fast, smallest_slow });
        }
        try out.print("\n", .{});
    }
    try out.print("outline_allocated_before={d} ", .{totals.outline_before});
    try out.print("store_allocated_before={d} after={d} outline_allocated={d} (nodes {d} words {d} steps {d}) compacted_two_roots={d}\n", .{ totals.allocated_before, totals.allocated_after, totals.outline_allocated, totals.outline_parts[0], totals.outline_parts[1], totals.outline_parts[2], totals.compacted });
    try out.print("versions_checked={d} version_failures={d} held_checks={d} held_failures={d} reparse_failures={d} compact_failures={d} rollback_failures={d} largest_clone_objects={d}\n", .{ totals.versions_checked, totals.version_failures, totals.held_checks, totals.held_failures, totals.reparse_failures, totals.compact_failures, totals.rollback_failures, totals.largest_clone_objects });
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    var dir: ?[]const u8 = null;
    var options: Options = .{};
    var checked = false;
    var agreeing = false;
    var only: ?[]const u8 = null;
    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, "--largest")) {
            options.largest = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--checked")) {
            checked = true;
            continue;
        }
        if (std.mem.startsWith(u8, arg, file_flag)) {
            only = arg[file_flag.len..];
            options.largest = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--agree")) {
            agreeing = true;
            continue;
        }
        var matched = false;
        inline for (.{ .sample, .edits, .seed, .check, .hash, .files }) |f| {
            const prefix = comptime Flag.prefix(f);
            if (std.mem.startsWith(u8, arg, prefix)) {
                @field(options, @tagName(f)) = try std.fmt.parseInt(@TypeOf(@field(options, @tagName(f))), arg[prefix.len..], 10);
                matched = true;
            }
        }
        if (matched) continue;
        if (dir == null) {
            dir = arg;
            continue;
        }
        std.debug.print("usage: cells-edits <directory> [--largest] [--checked] [--sample=k] [--edits=n] [--seed=s] [--check=k] [--hash=k] [--files=n]\n", .{});
        std.process.exit(usage_exit);
    }
    if (dir == null) std.process.exit(usage_exit);
    var debug: std.heap.DebugAllocator(.{}) = .init;
    defer _ = debug.deinit();
    const gpa = if (checked) debug.allocator() else std.heap.c_allocator;
    var root = try std.Io.Dir.cwd().openDir(io, dir.?, .{ .iterate = true });
    defer root.close(io);
    const paths = try corpus.list(arena, io, root);
    var buffer: [1024]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    const out = &stdout.interface;
    var totals: Totals = .{};
    defer for (std.enums.values(Kind)) |kind| totals.samples.getPtr(kind).deinit(gpa);
    if (agreeing) {
        var a: Agreement = .{};
        for (paths) |path| {
            if (!corpus.hasViExtension(path) and !corpus.hasSnippetExtension(path)) continue;
            const bytes = try root.readFileAlloc(io, path, gpa, .limited(corpus.max_file_bytes));
            defer gpa.free(bytes);
            try agree(gpa, lw.snippet.viBytes(bytes), path, &a, out);
        }
        for (std.enums.values(Field)) |f| try out.print("{t} compared={d} differ={d}\n", .{ f, a.counts.get(f), a.differ.get(f) });
        try out.flush();
        var differing: u64 = 0;
        for (std.enums.values(Field)) |f| differing += a.differ.get(f);
        if (differing != 0) std.process.exit(failure_exit);
        return;
    }
    if (options.largest) {
        var best: struct { path: []const u8 = "", heap: u32 = 0, records: u64 = 0 } = .{};
        var codec: cells.Codec = .{};
        defer codec.deinit();
        for (paths) |path| {
            if (!corpus.hasViExtension(path)) continue;
            if (only != null and !std.mem.eql(u8, only.?, path)) continue;
            const bytes = try root.readFileAlloc(io, path, gpa, .limited(corpus.max_file_bytes));
            defer gpa.free(bytes);
            var store: Store = .init(gpa);
            defer store.deinit();
            var stats: cells.parse.Stats = .{};
            const r = cells.parse.parse(&store, &codec, bytes, .{}, &stats) catch continue;
            var o: Outline = .init(gpa);
            defer o.deinit();
            const heaps = try o.version(&store, store.cell(r));
            for (heaps, 0..) |h, k| {
                var c = store.cell(r);
                for (o.stepsAt(h.steps_at, h.steps_len)) |step| c = store.run(c)[step];
                const n = records(&store, c);
                if (n > best.records) best = .{ .path = path, .heap = @intCast(k), .records = n };
            }
        }
        try out.print("largest heap: {s} heap={d} records={d}\n", .{ best.path, best.heap, best.records });
        try out.flush();
        const bytes = try root.readFileAlloc(io, best.path, arena, .limited(corpus.max_file_bytes));
        try runFile(gpa, io, bytes, options, best.heap, &totals, out);
    } else {
        var k: usize = 0;
        for (paths) |path| {
            if (!corpus.hasViExtension(path) and !corpus.hasSnippetExtension(path)) continue;
            defer k += 1;
            if (options.sample != 0 and k % options.sample != 0) continue;
            if (totals.files >= options.files) break;
            const bytes = try root.readFileAlloc(io, path, gpa, .limited(corpus.max_file_bytes));
            defer gpa.free(bytes);
            try runFile(gpa, io, lw.snippet.viBytes(bytes), options, null, &totals, out);
        }
    }
    try report(gpa, &totals, out);
    try out.flush();
    const failed = totals.version_failures + totals.held_failures + totals.reparse_failures + totals.compact_failures + totals.rollback_failures != 0;
    if (failed) std.process.exit(failure_exit);
}
