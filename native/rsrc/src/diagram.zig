const std = @import("std");
const api = @import("api.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const attach = @import("attach.zig");
const structures = @import("structures.zig");
const constants = @import("constants.zig");
const controls = @import("controls.zig");
const nodes = @import("nodes.zig");
const wires = @import("wires.zig");
const draw = @import("draw.zig");
const carrier = @import("carrier.zig");
const paths = @import("paths.zig");
const texts_file = @import("texts.zig");
const summary = @import("summary.zig");
const utf8 = @import("utf8.zig");
const encoding = @import("encoding.zig");
const Doc = doc_file.Doc;
const Block = doc_file.Block;
const Table = api.Table;
const gpa = doc_file.gpa;

pub const link_tables = [_]Table{ .link_name, .link_path };
pub const summary_tables = [_]Table{.summary};
pub const text_tables = [_]Table{ .object_text, .label, .text_run };
pub const structure_tables = [_]Table{ .structure, .frame, .case_range };
pub const constant_tables = [_]Table{ .constant, .derived_word };
pub const graph_tables = [_]Table{ .node, .terminal, .wire, .wire_end, .wire_segment, .control, .draw, .derived_text };

pub fn Blocks(comptime group: []const Table) type {
    return struct {
        blocks: [group.len]?*Block = @splat(null),

        pub const tables = group;

        pub fn release(r: *@This()) void {
            for (r.blocks) |b| if (b) |x| x.release();
        }
    };
}

pub const Links = Blocks(&link_tables);
pub const Summary = Blocks(&summary_tables);
pub const Texts = Blocks(&text_tables);
pub const Structures = Blocks(&structure_tables);
pub const Constants = Blocks(&constant_tables);
pub const Graph = Blocks(&graph_tables);

pub const Result = struct {
    links: Links = .{},
    summary: Summary = .{},
    texts: Texts = .{},
    structures: Structures = .{},
    constants: Constants = .{},
    graph: Graph = .{},

    pub fn release(r: *Result) void {
        r.links.release();
        r.summary.release();
        r.texts.release();
        r.structures.release();
        r.constants.release();
        r.graph.release();
    }
};

fn block(comptime T: type, items: []const T) error{OutOfMemory}!*Block {
    const owned = try gpa.alloc(T, items.len);
    @memcpy(owned, items);
    return Block.fromSlice(T, owned);
}

fn linkBlocks(doc: *const Doc, texts: *std.ArrayList(api.Text)) error{OutOfMemory}!Links {
    var out: Links = .{};
    errdefer out.release();
    out.blocks[0] = try Block.fromSlice(api.LinkName, try paths.names(doc));
    out.blocks[1] = try Block.fromSlice(api.LinkPath, try paths.build(doc, texts));
    return out;
}

pub fn links(doc: *const Doc) error{OutOfMemory}!Links {
    var texts: std.ArrayList(api.Text) = .empty;
    defer texts.deinit(gpa);
    return linkBlocks(doc, &texts);
}

fn summaryBlocks(doc: *const Doc, texts: *std.ArrayList(api.Text)) error{OutOfMemory}!Summary {
    var out: Summary = .{};
    out.blocks[0] = try block(api.Summary, &.{try summary.build(doc, doc.get(.object), texts)});
    return out;
}

fn textBlocks(ctx: *const graph.Ctx) error{OutOfMemory}!Texts {
    var t = try texts_file.build(ctx);
    defer t.deinit();
    return textBlocksOf(&t);
}

fn textBlocksOf(t: *const texts_file.Out) error{OutOfMemory}!Texts {
    var out: Texts = .{};
    errdefer out.release();
    out.blocks[0] = try block(api.ObjectText, t.texts);
    out.blocks[1] = try block(api.Label, t.labels);
    out.blocks[2] = try block(api.TextRun, t.runs);
    return out;
}

fn structureBlocks(s: *const structures.Out) error{OutOfMemory}!Structures {
    var out: Structures = .{};
    errdefer out.release();
    out.blocks[0] = try block(api.Structure, s.structures.items);
    out.blocks[1] = try block(api.Frame, s.frames.items);
    out.blocks[2] = try block(api.CaseRange, s.ranges.items);
    return out;
}

fn constantBlocks(k: *const constants.Out) error{OutOfMemory}!Constants {
    var out: Constants = .{};
    errdefer out.release();
    out.blocks[0] = try block(api.Constant, k.rows);
    out.blocks[1] = try block(api.Word, k.dims);
    return out;
}

pub fn textsOf(ctx: *const graph.Ctx) error{OutOfMemory}!Texts {
    return textBlocks(ctx);
}

pub fn structuresOf(ctx: *const graph.Ctx) error{OutOfMemory}!Structures {
    var s = try structures.build(ctx);
    defer s.deinit();
    return structureBlocks(&s);
}

pub const Reach = enum { texts, all };

pub fn compute(ctx: *const graph.Ctx, reach: Reach) error{OutOfMemory}!Result {
    const doc = ctx.doc;
    var x = try attach.build(ctx);
    defer x.deinit();
    var s = try structures.build(ctx);
    defer s.deinit();
    var k = try constants.build(ctx);
    defer k.deinit();
    var p = try controls.build(ctx);
    defer p.deinit();
    for (p.rows, k.control_defaults) |*row, v| row.default_value = .of(v);
    var n = try nodes.build(ctx, &x, &s, &k);
    defer n.deinit();
    var texts: std.ArrayList(api.Text) = .empty;
    defer texts.deinit(gpa);
    var out: Result = .{};
    errdefer out.release();
    out.links = try linkBlocks(doc, &texts);
    out.summary = try summaryBlocks(doc, &texts);
    const items_base: u32 = @intCast(texts.items.len);
    try texts.appendSlice(gpa, p.items);
    for (p.rows) |*row| row.items.first = .of(row.items.first.index() + items_base);
    const pool = doc.poolBytes();
    for (n.nodes.items) |*node| {
        if (node.path.len == 0) continue;
        const first = texts.items.len;
        node.path_base = @fromBackingInt(@backingInt(try paths.decode(pool[node.path.at..][0..node.path.len], node.path.at, &texts)));
        node.path_components = .{ .first = .of(first), .count = @intCast(texts.items.len - first) };
    }
    const parts_base: u32 = @intCast(texts.items.len);
    try texts.appendSlice(gpa, k.parts);
    for (k.rows) |*row| {
        if (row.path_components.count != 0) row.path_components.first = .of(row.path_components.first.index() + parts_base);
    }
    var t = try texts_file.build(ctx);
    defer t.deinit();
    out.texts = try textBlocksOf(&t);
    try controls.labelAll(ctx, p.rows, t.labels);
    out.structures = try structureBlocks(&s);
    out.constants = try constantBlocks(&k);
    if (reach == .all) try wireUp(ctx, &x, &s, &k, &p, &n, &out);
    out.graph.blocks[0] = try block(api.Node, n.nodes.items);
    out.graph.blocks[1] = try block(api.Terminal, n.terminals.items);
    out.graph.blocks[7] = try block(api.Text, texts.items);
    try settleEncoding(doc, &out);
    return out;
}

fn settleEncoding(doc: *const Doc, out: *Result) error{OutOfMemory}!void {
    var tables = doc.tables;
    inline for (.{ &out.links, &out.texts, &out.structures, &out.constants, &out.graph }) |group| {
        for (@TypeOf(group.*).tables, group.blocks) |t, b| if (b) |x| {
            tables[t.id()] = x;
        };
    }
    var spans: std.ArrayList(api.Span) = .empty;
    defer spans.deinit(gpa);
    try utf8.textSpans(doc, &tables, &spans);
    const verdict = encoding.ofDocument(doc, spans.items);
    const row: *api.Summary = @ptrCast(@alignCast(out.summary.blocks[0].?.bytes.ptr));
    row.text_encoding = @fromBackingInt(@backingInt(verdict.encoding));
    row.text_encoding_basis = @fromBackingInt(@backingInt(verdict.basis));
}

fn wireUp(ctx: *const graph.Ctx, x: *const attach.Index, s: *const structures.Out, k: *const constants.Out, p: *controls.Out, n: *nodes.Out, out: *Result) error{OutOfMemory}!void {
    var w = try wires.build(ctx, x, s);
    defer w.deinit();
    for (w.ends.items) |*e| {
        const object = e.object.index() orelse continue;
        e.terminal = .of(n.terminal_of[object]);
        const t = e.terminal.index() orelse continue;
        if (n.terminals.items[t].wire == .none) n.terminals.items[t].wire = .from(e.wire);
    }
    for (w.wires.items) |*wire| {
        var open: [2]u32 = .{ api.none, api.none };
        var opens: [2]u32 = .{ 0, 0 };
        for (wire.ends.of(w.ends.items), wire.ends.first.index()..) |e, i| {
            const object = e.object.index() orelse continue;
            const d: api.Direction = if (e.terminal.index()) |t| n.terminals.items[t].direction else nodes.directionOf(ctx, object, false);
            if (d == .sink) continue;
            const known = @intFromBool(d == .source);
            opens[0] += 1;
            open[0] = @intCast(i);
            opens[1] += known;
            if (known == 1) open[1] = @intCast(i);
        }
        const pick: ?u32 = if (opens[0] == 1) open[0] else if (opens[1] == 1) open[1] else null;
        const at = pick orelse continue;
        wire.source = .of(at);
        if (w.ends.items[at].terminal.index()) |t| n.terminals.items[t].direction = .source;
    }
    const tv = carrier.Types.of(ctx);
    for (w.wires.items) |*wire| {
        const ends = wire.ends.of(w.ends.items);
        const reading = carrier.wireType(ctx, &tv, wire.*, ends);
        wire.type = .of(reading.type);
        if (reading.disagree) wire.flags.ends_disagree = true;
        for (ends) |*e| e.type = .of(carrier.endType(ctx, &tv, wire.*, e.*));
        wire.inside = .of(nodes.insideOf(ctx, s, n.node_of, wire.object.index()));
    }
    for (n.nodes.items, 0..) |*node, row| {
        if (node.kind != .panel_terminal) continue;
        const r = node.object.index();
        if (ctx.firstRef(r, graph.ref_kind.dco)) |oid| {
            const d = ctx.find(oid);
            if (d != api.none) node.what = .of(p.control_of[d]);
        }
        var it = ctx.refsOf(r, graph.ref_kind.dco);
        while (it.next()) |oid| {
            const d = ctx.find(oid);
            if (d == api.none or p.control_of[d] == api.none) continue;
            p.rows[p.control_of[d]].terminal_node = .of(row);
        }
    }
    out.graph.blocks[6] = try Block.fromSlice(api.Draw, try draw.build(ctx, x, k, &w, n.terminals.items));
    out.graph.blocks[2] = try block(api.Wire, w.wires.items);
    out.graph.blocks[3] = try block(api.WireEnd, w.ends.items);
    out.graph.blocks[4] = try block(api.WireSegment, w.segments.items);
    out.graph.blocks[5] = try block(api.Control, p.rows);
}
