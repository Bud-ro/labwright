const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const store_file = @import("store.zig");
const heap = @import("heap.zig");
const emit = @import("emit.zig");
const container = @import("container.zig");
const parse = @import("parse.zig");
const context_file = @import("context.zig");
const deflate = @import("deflate.zig");
const Cell = store_file.Cell;
const Kind = store_file.Kind;
const Store = store_file.Store;
const fanout = store_file.fanout;

pub const Error = emit.Error || error{Refused};

pub const Op = enum(u32) { set, splice, share };

pub const CellWord = packed struct(u32) {
    kind: u8,
    lead: u8,
    tag: u16,
};

pub const cell_words = 3;
pub const anchored: u32 = 1 << 31;
pub const max_split = 3;
pub const max_insert = fanout;

const vers_tag = std.mem.readInt(u32, "vers", .big);
const members_tag = std.mem.readInt(u32, "UCRF", .big);
const library_type = @backingInt(lw.container.FileType.library);

pub const Outcome = struct { root: u32, cells: u32, bytes: u32 };

const Frame = struct { cell: Cell, step: u32 = 0 };

const Domain = union(enum) {
    heap: struct { section: usize, heap: usize },
    section: usize,
};

const Reader = struct {
    words: []const u32,
    at: usize = 0,

    fn next(r: *Reader) Error!u32 {
        if (r.at == r.words.len) return error.Refused;
        r.at += 1;
        return r.words[r.at - 1];
    }

    fn take(r: *Reader, n: u32) Error![]const u32 {
        if (n > r.words.len - r.at) return error.Refused;
        r.at += n;
        return r.words[r.at - n .. r.at];
    }
};

pub const Editor = struct {
    store: *Store,
    codec: *deflate.Codec,
    stack: std.ArrayList(Frame) = .empty,
    source: std.ArrayList(Frame) = .empty,
    anchor: std.ArrayList(u32) = .empty,
    path: std.ArrayList(u32) = .empty,
    target: std.ArrayList(u32) = .empty,
    members: std.ArrayList(Cell) = .empty,
    inserts: std.ArrayList(Cell) = .empty,
    scratch: std.ArrayList(u8) = .empty,
    counts: heap.Counts = .{},
    decoder: ?heap.Decoder = null,
    mark: store_file.Mark = .{ .cells = 0, .bytes = 0 },
    root: Cell = undefined,
    replaced: [max_split]Cell = undefined,
    written_cells: u32 = 0,
    written_bytes: u32 = 0,

    pub fn init(store: *Store, codec: *deflate.Codec) Editor {
        return .{ .store = store, .codec = codec };
    }

    fn unitDecoder(e: *Editor) *heap.Decoder {
        if (e.decoder == null) e.decoder = .{ .store = e.store, .gate = true, .counts = &e.counts };
        return &e.decoder.?;
    }

    pub fn deinit(e: *Editor) void {
        const gpa = e.store.gpa;
        e.stack.deinit(gpa);
        e.source.deinit(gpa);
        e.anchor.deinit(gpa);
        e.path.deinit(gpa);
        e.target.deinit(gpa);
        e.members.deinit(gpa);
        e.inserts.deinit(gpa);
        e.scratch.deinit(gpa);
        if (e.decoder) |*d| d.deinit();
    }

    pub fn apply(e: *Editor, root: u32, program: []const u32, bytes: []const u8) Error!Outcome {
        const s = e.store;
        if (root >= s.cellCount()) return error.Refused;
        e.mark = s.mark();
        e.written_cells = 0;
        e.written_bytes = 0;
        e.root = s.cell(root);
        if (e.root.kind != .image) return error.Refused;
        errdefer s.rollback(e.mark);
        e.anchor.clearRetainingCapacity();
        var r: Reader = .{ .words = program };
        while (r.at < program.len) {
            const op = std.enums.fromInt(Op, try r.next()) orelse return error.Refused;
            switch (op) {
                .set => {
                    const steps = try e.pathOf(&r);
                    const spec = try r.take(cell_words);
                    try e.set(steps, spec, bytes);
                },
                .splice => {
                    const steps = try e.pathOf(&r);
                    const start = try r.next();
                    const remove = try r.next();
                    const n = try r.next();
                    if (n > max_insert) return error.Refused;
                    e.inserts.clearRetainingCapacity();
                    for (0..n) |_| try e.inserts.append(s.gpa, try e.cellOf(try r.take(cell_words), bytes, null));
                    try e.splice(steps, start, remove, e.inserts.items, false);
                },
                .share => {
                    const from = try r.next();
                    const from_steps = try r.take(try r.next());
                    const steps = try e.pathOf(&r);
                    const at = try r.next();
                    if (from >= e.mark.cells) return error.Refused;
                    const shared = try e.resolveInto(&e.source, s.cell(from), from_steps);
                    if (shared.kind == .chunk or shared.kind == .image) return error.Refused;
                    try e.splice(steps, at, 0, &.{shared}, true);
                },
            }
        }
        const committed = try s.commit(e.root);
        return .{ .root = committed, .cells = e.written_cells + 1, .bytes = e.written_bytes };
    }

    fn pathOf(e: *Editor, r: *Reader) Error![]const u32 {
        const head = try r.next();
        const steps = try r.take(head & ~anchored);
        if (head & anchored == 0) return steps;
        e.path.clearRetainingCapacity();
        try e.path.appendSlice(e.store.gpa, e.anchor.items);
        try e.path.appendSlice(e.store.gpa, steps);
        return e.path.items;
    }

    fn leaves(e: *const Editor, c: Cell) usize {
        return if (c.kind == .chunk) e.store.count(c) else 1;
    }

    const Place = struct { owner: usize, index: usize };

    fn placeOf(e: *const Editor, depth: usize, at: u32) Place {
        const s = e.store;
        var owner = depth;
        while (owner > 0 and e.stack.items[owner].cell.kind == .chunk) owner -= 1;
        var index: usize = at;
        for (e.stack.items[owner..depth]) |f| {
            for (s.run(f.cell)[0..f.step]) |kid| index += e.leaves(kid);
        }
        return .{ .owner = owner, .index = index };
    }

    fn anchorAt(e: *Editor, steps: []const u32, place: Place) Error!void {
        const s = e.store;
        const gpa = s.gpa;
        e.anchor.clearRetainingCapacity();
        try e.anchor.appendSlice(gpa, steps[0..place.owner]);
        var c = try e.resolve(e.anchor.items);
        var index = place.index;
        descend: while (true) {
            for (s.run(c), 0..) |kid, i| {
                const n = e.leaves(kid);
                if (index >= n) {
                    index -= n;
                    continue;
                }
                try e.anchor.append(gpa, @intCast(i));
                if (kid.kind != .chunk) return;
                c = kid;
                continue :descend;
            }
            return error.Refused;
        }
    }

    fn cellOf(e: *Editor, spec: []const u32, bytes: []const u8, keep: ?Cell) Error!Cell {
        const word: CellWord = @bitCast(spec[0]);
        const kind = std.enums.fromInt(Kind, word.kind) orelse return error.Refused;
        if (kind == .chunk) return error.Refused;
        const a = spec[1];
        const b = spec[2];
        return switch (store_file.storageOf(kind)) {
            .value => .{ .kind = kind, .lead = word.lead, .tag = word.tag, .a = a, .b = b },
            .bytes => {
                if (a > bytes.len or b > bytes.len - a) return error.Refused;
                e.written_bytes += b;
                return e.store.data(kind, word.lead, word.tag, bytes[a..][0..b]);
            },
            .run => {
                const old = keep orelse return error.Refused;
                if (store_file.storageOf(old.kind) != .run) return error.Refused;
                return .{ .kind = kind, .lead = word.lead, .tag = word.tag, .a = old.a, .b = old.b };
            },
        };
    }

    fn resolveInto(e: *Editor, stack: *std.ArrayList(Frame), root: Cell, steps: []const u32) Error!Cell {
        const s = e.store;
        stack.clearRetainingCapacity();
        try stack.append(s.gpa, .{ .cell = root });
        for (steps) |step| {
            const top = &stack.items[stack.items.len - 1];
            const c = top.cell;
            if (store_file.storageOf(c.kind) != .run or !s.holds(c) or step >= c.b) return error.Refused;
            top.step = step;
            try stack.append(s.gpa, .{ .cell = s.run(c)[step] });
        }
        return stack.items[stack.items.len - 1].cell;
    }

    fn resolve(e: *Editor, steps: []const u32) Error!Cell {
        return e.resolveInto(&e.stack, e.root, steps);
    }

    fn levelsBelow(e: *const Editor, c: Cell) usize {
        var deepest: usize = 0;
        for (e.store.run(c)) |kid| {
            if (kid.kind == .chunk) deepest = @max(deepest, 1 + e.levelsBelow(kid));
        }
        return deepest;
    }

    fn put(e: *Editor, members: []const Cell) Error!u32 {
        e.written_cells += @intCast(members.len);
        return e.store.put(members);
    }

    fn fit(e: *Editor, c: Cell, members: []const Cell) Error![]const Cell {
        if (members.len == 0 and c.kind == .chunk) return e.replaced[0..0];
        if (members.len <= fanout) {
            var fitted = c;
            fitted.a = try e.put(members);
            fitted.b = @intCast(members.len);
            e.replaced[0] = fitted;
            return e.replaced[0..1];
        }
        if (!store_file.chunked(c.kind)) return error.Refused;
        const groups = (members.len + fanout - 1) / fanout;
        if (groups > max_split) return error.Refused;
        var chunks: [max_split]Cell = undefined;
        var from: usize = 0;
        for (0..groups) |g| {
            const to = members.len * (g + 1) / groups;
            chunks[g] = .{ .kind = .chunk, .a = try e.put(members[from..to]), .b = @intCast(to - from) };
            from = to;
        }
        if (c.kind == .chunk) {
            @memcpy(e.replaced[0..groups], chunks[0..groups]);
            return e.replaced[0..groups];
        }
        var pushed = c;
        pushed.b = 0;
        if (1 + e.levelsBelow(c) > store_file.max_chunk_levels) return error.Refused;
        pushed.a = try e.put(chunks[0..groups]);
        pushed.b = @intCast(groups);
        e.replaced[0] = pushed;
        return e.replaced[0..1];
    }

    fn propagate(e: *Editor, depth: usize, replacement: []const Cell) Error!void {
        const s = e.store;
        const gpa = s.gpa;
        var repl: [max_split]Cell = undefined;
        var n = replacement.len;
        @memcpy(repl[0..n], replacement);
        var k = depth;
        while (k > 0) {
            k -= 1;
            const parent = e.stack.items[k].cell;
            const pos = e.stack.items[k].step;
            if (n == 1 and parent.b != 0 and parent.a >= e.mark.cells) {
                s.runMut(parent)[pos] = repl[0];
                return;
            }
            const old = s.run(parent);
            e.members.clearRetainingCapacity();
            try e.members.ensureTotalCapacity(gpa, old.len - 1 + n);
            e.members.appendSliceAssumeCapacity(old[0..pos]);
            e.members.appendSliceAssumeCapacity(repl[0..n]);
            e.members.appendSliceAssumeCapacity(old[pos + 1 ..]);
            const fitted = try e.fit(parent, e.members.items);
            n = fitted.len;
            @memcpy(repl[0..n], fitted);
        }
        if (n != 1) return error.Refused;
        e.root = repl[0];
    }

    fn domainOf(e: *const Editor, depth: usize) Error!Domain {
        const frames = e.stack.items[0 .. depth + 1];
        var section: ?usize = null;
        for (frames[0..depth], 0..) |f, k| {
            if (f.cell.kind == .section) section = k;
        }
        const at = section orelse return error.Refused;
        if (frames[at].step != @backingInt(container.SectionChild.body)) return error.Refused;
        const body = frames[at + 1].cell;
        return switch (body.kind) {
            .heap => .{ .heap = .{ .section = at, .heap = at + 1 } },
            .image => error.Refused,
            else => .{ .section = at },
        };
    }

    fn set(e: *Editor, steps: []const u32, spec: []const u32, bytes: []const u8) Error!void {
        if (steps.len == 0) return error.Refused;
        const old = try e.resolve(steps);
        if (old.kind == .chunk) return error.Refused;
        const domain = try e.domainOf(steps.len);
        const new = try e.cellOf(spec, bytes, old);
        try e.propagate(steps.len, &.{new});
        _ = try e.resolve(steps);
        switch (domain) {
            .heap => |h| {
                if (steps.len == h.heap) return error.Refused;
                const role: heap.Role = if (e.firstOfNest(steps.len)) .open else .plain;
                if (e.firstOfHeap(h.heap, steps.len) and heap.HeapFlags.of(e.stack.items[h.heap].cell).stored_length) return error.Refused;
                if (new.kind == .nest) {
                    if (role != .plain) return error.Refused;
                    try e.gateUnit(new, e.nestDepth(h.heap, steps.len), true);
                } else {
                    if (heap.roleOf(new) != role) return error.Refused;
                    try e.gateUnit(new, 0, false);
                }
            },
            .section => |at| try e.gateSection(at),
        }
    }

    fn splice(e: *Editor, path: []const u32, start: u32, remove: u32, inserts: []const Cell, anchor: bool) Error!void {
        const gpa = e.store.gpa;
        e.target.clearRetainingCapacity();
        try e.target.appendSlice(gpa, path);
        const steps = e.target.items;
        const s = e.store;
        const target = try e.resolve(steps);
        if (store_file.storageOf(target.kind) != .run or !s.holds(target)) return error.Refused;
        if (start > target.b or remove > target.b - start) return error.Refused;
        const depth = steps.len;
        const domain = try e.domainOf(depth);
        var base: usize = 0;
        if (domain == .heap) {
            const h = domain.heap;
            if (!store_file.chunked(target.kind) or target.kind == .list) return error.Refused;
            if (start == 0 and (e.leadsNest(depth) or (e.leadsHeap(h.heap, depth) and heap.HeapFlags.of(e.stack.items[h.heap].cell).stored_length))) return error.Refused;
            if (e.previousLeaf(depth, start)) |prev| {
                if (prev.kind == .@"opaque" or (prev.kind == .nest and prev.lead == heap.unclosed)) return error.Refused;
            }
            base = e.nestDepth(h.heap, depth + 1);
        }
        if (depth == 0) return error.Refused;
        const old = s.run(target);
        e.members.clearRetainingCapacity();
        try e.members.ensureTotalCapacity(s.gpa, old.len - remove + inserts.len);
        e.members.appendSliceAssumeCapacity(old[0..start]);
        e.members.appendSliceAssumeCapacity(inserts);
        e.members.appendSliceAssumeCapacity(old[start + remove ..]);
        const place = e.placeOf(depth, start);
        const fitted = try e.fit(target, e.members.items);
        try e.propagate(depth, fitted);
        if (anchor) try e.anchorAt(steps, place);
        switch (domain) {
            .heap => for (inserts) |c| {
                if (c.kind == .nest) {
                    if (c.lead == heap.unclosed) return error.Refused;
                    try e.gateUnit(c, base, true);
                } else {
                    if (heap.roleOf(c) != .plain) return error.Refused;
                    try e.gateUnit(c, 0, false);
                }
            },
            .section => |at| {
                _ = try e.resolve(steps[0..at]);
                try e.gateSection(at);
            },
        }
    }

    fn firstOfNest(e: *const Editor, depth: usize) bool {
        var k = depth;
        while (k > 0) {
            k -= 1;
            const f = e.stack.items[k];
            if (f.step != 0) return false;
            if (f.cell.kind == .nest) return true;
            if (f.cell.kind != .chunk) return false;
        }
        return false;
    }

    fn leadsNest(e: *const Editor, depth: usize) bool {
        var k = depth;
        while (true) {
            const f = e.stack.items[k];
            if (f.cell.kind == .nest) return true;
            if (f.cell.kind != .chunk or k == 0 or e.stack.items[k - 1].step != 0) return false;
            k -= 1;
        }
    }

    fn firstOfHeap(e: *const Editor, heap_at: usize, depth: usize) bool {
        for (e.stack.items[heap_at..depth]) |f| {
            if (f.step != 0) return false;
        }
        return true;
    }

    fn leadsHeap(e: *const Editor, heap_at: usize, depth: usize) bool {
        return depth == heap_at or e.firstOfHeap(heap_at, depth);
    }

    fn nestDepth(e: *const Editor, heap_at: usize, depth: usize) usize {
        var n: usize = 0;
        for (e.stack.items[heap_at..depth]) |f| n += @intFromBool(f.cell.kind == .nest);
        return n;
    }

    fn lastLeaf(e: *const Editor, c: Cell) ?Cell {
        var at = c;
        while (at.kind == .chunk) {
            const kids = e.store.run(at);
            if (kids.len == 0) return null;
            at = kids[kids.len - 1];
        }
        return at;
    }

    fn previousLeaf(e: *const Editor, depth: usize, start: u32) ?Cell {
        const target = e.stack.items[depth].cell;
        if (start > 0) return e.lastLeaf(e.store.run(target)[start - 1]);
        if (target.kind != .chunk) return null;
        var k = depth;
        while (k > 0) {
            k -= 1;
            const f = e.stack.items[k];
            if (f.step > 0) return e.lastLeaf(e.store.run(f.cell)[f.step - 1]);
            if (f.cell.kind != .chunk) return null;
        }
        return null;
    }

    fn encodeInto(e: *Editor, c: Cell) Error![]const u8 {
        const s = e.store;
        var tally: emit.Tally = .{};
        var sizing: emit.Encoder(emit.Tally) = .{ .store = s, .sink = &tally, .mode = .inflated };
        sizing.cell(c, 0) catch |err| return refusal(err);
        e.scratch.clearRetainingCapacity();
        const out = try e.scratch.addManyAsSlice(s.gpa, tally.len);
        var buffer: emit.Buffer = .{ .out = out };
        var writing: emit.Encoder(emit.Buffer) = .{ .store = s, .sink = &buffer, .mode = .inflated };
        writing.cell(c, 0) catch |err| return refusal(err);
        return out[0..buffer.len];
    }

    fn gateUnit(e: *Editor, c: Cell, base: usize, nest: bool) Error!void {
        const s = e.store;
        const encoded = try e.encodeInto(c);
        const mark = s.mark();
        defer s.rollback(mark);
        const decoded = if (nest)
            try e.unitDecoder().unit(encoded) orelse return error.Refused
        else blk: {
            const one = try heap.record(s, &e.unitDecoder().items, encoded, 0) orelse return error.Refused;
            if (one.len != encoded.len) return error.Refused;
            break :blk heap.Decoder.Unit{ .cell = one.cell, .depth = 0 };
        };
        if (base + decoded.depth > heap.max_nesting) return error.Refused;
        if (!same(s, c, s, decoded.cell)) return error.Refused;
    }

    fn gateSection(e: *Editor, at: usize) Error!void {
        const s = e.store;
        const section = e.stack.items[at].cell;
        var block: ?Cell = null;
        var image: ?Cell = null;
        for (e.stack.items[0..at]) |f| switch (f.cell.kind) {
            .block => block = f.cell,
            .image => image = f.cell,
            else => {},
        };
        const tag = s.run(block orelse return error.Refused)[@backingInt(container.BlockChild.tag)].a;
        const parts = s.run(section);
        const id = parts[@backingInt(container.SectionChild.id)].a;
        const body = parts[@backingInt(container.SectionChild.body)];
        var ctx = try e.contextOf(image orelse return error.Refused);
        defer ctx.deinit();
        const encoded = try e.encodeInto(body);
        const mark = s.mark();
        defer s.rollback(mark);
        const kept = try s.data(.@"opaque", 0, 0, encoded);
        var stats: parse.Stats = .{};
        var p: parse.Parser = .init(s, e.codec, .{}, &stats);
        defer p.deinit();
        const decoded = try p.decodeSection(@fromBackingInt(tag), id, kept.a, kept.b, &ctx);
        if (!same(s, body, s, decoded)) return error.Refused;
    }

    fn contextOf(e: *Editor, image: Cell) Error!context_file.Context {
        const s = e.store;
        const gpa = s.gpa;
        const parts = s.run(image);
        var c: context_file.Context = .{ .gpa = gpa, .library = parts[@backingInt(container.ImageChild.file_type)].a == library_type };
        errdefer c.deinit();
        var blocks = s.elements(parts[@backingInt(container.ImageChild.blocks)]);
        while (blocks.next()) |block| {
            const fields = s.run(block);
            const tag = fields[@backingInt(container.BlockChild.tag)].a;
            if (tag != vers_tag and !(c.library and tag == members_tag)) continue;
            var sections = s.elements(fields[@backingInt(container.BlockChild.sections)]);
            while (sections.next()) |section| {
                const kids = s.run(section);
                const body = try e.encodeInto(kids[@backingInt(container.SectionChild.body)]);
                if (tag == vers_tag) {
                    if (c.own == null) c.own = lw.data_space.versionWord(body);
                    continue;
                }
                const id = kids[@backingInt(container.SectionChild.id)].a;
                var member = try container.read(gpa, body) orelse {
                    try c.members.append(gpa, .{ .id = id, .word = null });
                    continue;
                };
                defer member.deinit(gpa);
                var word: ?u32 = null;
                for (member.entries) |entry| {
                    if (entry.tag == vers_tag) {
                        word = lw.data_space.versionWord(entry.stored);
                        break;
                    }
                }
                try c.members.append(gpa, .{ .id = id, .word = word });
            }
        }
        return c;
    }
};

fn refusal(err: emit.Error) Error {
    return switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        else => error.Refused,
    };
}

pub fn same(sa: *const Store, x: Cell, sb: *const Store, y: Cell) bool {
    if (x.kind != y.kind or x.lead != y.lead or x.tag != y.tag) return false;
    switch (store_file.storageOf(x.kind)) {
        .value => return x.a == y.a and x.b == y.b,
        .bytes => return std.mem.eql(u8, sa.bytesOf(x), sb.bytesOf(y)),
        .run => {
            if (store_file.chunked(x.kind)) {
                var i = sa.elements(x);
                var j = sb.elements(y);
                while (true) {
                    const p = i.next();
                    const q = j.next();
                    if (p == null or q == null) return p == null and q == null;
                    if (!same(sa, p.?, sb, q.?)) return false;
                }
            }
            const xs = sa.run(x);
            const ys = sb.run(y);
            if (xs.len != ys.len) return false;
            for (xs, ys) |p, q| {
                if (!same(sa, p, sb, q)) return false;
            }
            return true;
        },
    }
}

pub const Compactor = struct {
    from: *const Store,
    to: *Store,
    runs: std.AutoHashMapUnmanaged(u64, u32) = .empty,
    ranges: std.AutoHashMapUnmanaged(u64, u32) = .empty,
    kids: std.ArrayList(Cell) = .empty,

    pub fn deinit(c: *Compactor) void {
        const gpa = c.to.gpa;
        c.runs.deinit(gpa);
        c.ranges.deinit(gpa);
        c.kids.deinit(gpa);
    }

    fn key(cell: Cell) u64 {
        return @as(u64, cell.a) << 32 | cell.b;
    }

    pub fn copy(c: *Compactor, cell: Cell) Error!Cell {
        const gpa = c.to.gpa;
        var out = cell;
        switch (store_file.storageOf(cell.kind)) {
            .value => return cell,
            .bytes => {
                if (cell.b == 0) return cell;
                const entry = try c.ranges.getOrPut(gpa, key(cell));
                if (!entry.found_existing) entry.value_ptr.* = (try c.to.data(cell.kind, 0, 0, c.from.bytesOf(cell))).a;
                out.a = entry.value_ptr.*;
            },
            .run => {
                if (cell.b == 0) return cell;
                if (c.runs.get(key(cell))) |at| {
                    out.a = at;
                    return out;
                }
                const base = c.kids.items.len;
                defer c.kids.shrinkRetainingCapacity(base);
                for (c.from.run(cell)) |kid| {
                    const copied = try c.copy(kid);
                    try c.kids.append(gpa, copied);
                }
                out.a = try c.to.put(c.kids.items[base..]);
                try c.runs.put(gpa, key(cell), out.a);
            },
        }
        return out;
    }

    pub fn root(c: *Compactor, at: u32) Error!u32 {
        return c.to.commit(try c.copy(c.from.cell(at)));
    }
};
