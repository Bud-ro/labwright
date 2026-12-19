const std = @import("std");
const rows = @import("rows.zig");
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
const Table = rows.Table;
const gpa = doc_file.gpa;
const none = rows.none;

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

fn linkBlocks(doc: *const Doc, texts: *std.ArrayList(rows.Text)) error{OutOfMemory}!Links {
    var out: Links = .{};
    errdefer out.release();
    out.blocks[0] = try Block.fromSlice(rows.LinkName, try paths.names(doc));
    out.blocks[1] = try Block.fromSlice(rows.LinkPath, try paths.build(doc, texts));
    return out;
}

pub fn links(doc: *const Doc) error{OutOfMemory}!Links {
    var texts: std.ArrayList(rows.Text) = .empty;
    defer texts.deinit(gpa);
    return linkBlocks(doc, &texts);
}

fn summaryBlocks(doc: *const Doc, texts: *std.ArrayList(rows.Text)) error{OutOfMemory}!Summary {
    var out: Summary = .{};
    out.blocks[0] = try block(rows.Summary, &.{try summary.build(doc, doc.get(.object), texts)});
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
    out.blocks[0] = try block(rows.ObjectText, t.texts);
    out.blocks[1] = try block(rows.Label, t.labels);
    out.blocks[2] = try block(rows.TextRun, t.runs);
    return out;
}

fn structureBlocks(s: *const structures.Out) error{OutOfMemory}!Structures {
    var out: Structures = .{};
    errdefer out.release();
    out.blocks[0] = try block(rows.Structure, s.structures.items);
    out.blocks[1] = try block(rows.Frame, s.frames.items);
    out.blocks[2] = try block(rows.CaseRange, s.ranges.items);
    return out;
}

fn constantBlocks(k: *const constants.Out) error{OutOfMemory}!Constants {
    var out: Constants = .{};
    errdefer out.release();
    out.blocks[0] = try block(rows.Constant, k.rows);
    out.blocks[1] = try block(rows.Word, k.dims);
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
    for (p.rows, k.control_defaults) |*row, v| row.default_value = v;
    var n = try nodes.build(ctx, &x, &s, &k);
    defer n.deinit();
    var texts: std.ArrayList(rows.Text) = .empty;
    defer texts.deinit(gpa);
    var out: Result = .{};
    errdefer out.release();
    out.links = try linkBlocks(doc, &texts);
    out.summary = try summaryBlocks(doc, &texts);
    const items_base: u32 = @intCast(texts.items.len);
    try texts.appendSlice(gpa, p.items);
    for (p.rows) |*row| row.items_first += items_base;
    const pool = doc.poolBytes();
    for (n.nodes.items) |*node| {
        if (node.path.len == 0) continue;
        node.path_components_first = @intCast(texts.items.len);
        const base = try paths.decode(pool[node.path.at..][0..node.path.len], node.path.at, &texts);
        node.path_base = @backingInt(base);
        node.path_components_count = @as(u32, @intCast(texts.items.len)) - node.path_components_first;
    }
    const parts_base: u32 = @intCast(texts.items.len);
    try texts.appendSlice(gpa, k.parts);
    for (k.rows) |*row| {
        if (row.path_components_count != 0) row.path_components_first += parts_base;
    }
    var t = try texts_file.build(ctx);
    defer t.deinit();
    out.texts = try textBlocksOf(&t);
    try controls.labelAll(ctx, p.rows, t.labels);
    out.structures = try structureBlocks(&s);
    out.constants = try constantBlocks(&k);
    if (reach == .all) try wireUp(ctx, &x, &s, &k, &p, &n, &out);
    out.graph.blocks[0] = try block(rows.Node, n.nodes.items);
    out.graph.blocks[1] = try block(rows.Terminal, n.terminals.items);
    out.graph.blocks[7] = try block(rows.Text, texts.items);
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
    var spans: std.ArrayList(rows.Span) = .empty;
    defer spans.deinit(gpa);
    try utf8.textSpans(doc, &tables, &spans);
    const verdict = encoding.ofDocument(doc, spans.items);
    const row: *rows.Summary = @ptrCast(@alignCast(out.summary.blocks[0].?.bytes.ptr));
    row.text_encoding = @backingInt(verdict.encoding);
    row.text_encoding_basis = @backingInt(verdict.basis);
}

fn wireUp(ctx: *const graph.Ctx, x: *const attach.Index, s: *const structures.Out, k: *const constants.Out, p: *controls.Out, n: *nodes.Out, out: *Result) error{OutOfMemory}!void {
    var w = try wires.build(ctx, x, s);
    defer w.deinit();
    for (w.ends.items) |*e| {
        if (e.object == none) continue;
        e.terminal = n.terminal_of[e.object];
        if (e.terminal != none and n.terminals.items[e.terminal].wire == none) n.terminals.items[e.terminal].wire = e.wire;
    }
    for (w.wires.items) |*wire| {
        var open: [2]u32 = .{ none, none };
        var opens: [2]u32 = .{ 0, 0 };
        for (w.ends.items[wire.ends_first..][0..wire.ends_count], wire.ends_first..) |e, i| {
            if (e.object == none) continue;
            const d: nodes.Direction = if (e.terminal != none) @fromBackingInt(n.terminals.items[e.terminal].direction) else nodes.directionOf(ctx, e.object, false);
            if (d == .sink) continue;
            const known = @intFromBool(d == .source);
            opens[0] += 1;
            open[0] = @intCast(i);
            opens[1] += known;
            if (known == 1) open[1] = @intCast(i);
        }
        const pick: ?u32 = if (opens[0] == 1) open[0] else if (opens[1] == 1) open[1] else null;
        const at = pick orelse continue;
        wire.source = at;
        const t = w.ends.items[at].terminal;
        if (t != none) n.terminals.items[t].direction = @backingInt(nodes.Direction.source);
    }
    const tv = carrier.Types.of(ctx);
    for (w.wires.items) |*wire| {
        const reading = carrier.wireType(ctx, &tv, wire.*, w.ends.items[wire.ends_first..][0..wire.ends_count]);
        wire.type = reading.type;
        if (reading.disagree) wire.flags |= wires.Known.ends_disagree;
        for (w.ends.items[wire.ends_first..][0..wire.ends_count]) |*e| e.type = carrier.endType(ctx, &tv, wire.*, e.*);
        wire.inside = nodes.insideOf(ctx, s, n.node_of, wire.object);
    }
    for (n.nodes.items, 0..) |*node, row| {
        if (node.kind != @backingInt(nodes.Kind.panel_terminal)) continue;
        const r = node.object;
        if (ctx.firstRef(r, graph.ref_kind.dco)) |oid| {
            const d = ctx.find(oid);
            if (d != none) node.what = p.control_of[d];
        }
        var it = ctx.refsOf(r, graph.ref_kind.dco);
        while (it.next()) |oid| {
            const d = ctx.find(oid);
            if (d == none or p.control_of[d] == none) continue;
            p.rows[p.control_of[d]].terminal_node = @intCast(row);
        }
    }
    out.graph.blocks[6] = try Block.fromSlice(rows.Draw, try draw.build(ctx, x, k, &w, n.terminals.items));
    out.graph.blocks[2] = try block(rows.Wire, w.wires.items);
    out.graph.blocks[3] = try block(rows.WireEnd, w.ends.items);
    out.graph.blocks[4] = try block(rows.WireSegment, w.segments.items);
    out.graph.blocks[5] = try block(rows.Control, p.rows);
}
