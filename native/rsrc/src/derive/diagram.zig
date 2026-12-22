//! DRAFT: Runs the derivations that read the object graph and returns their groups: links, summary, texts,
//! structures and constants, and with `Reach.all` also nodes, terminals, wires, controls and `draw`. It
//! joins their results, such as wire ends to terminals and panel terminals to controls, and settles
//! the document's text encoding into `summary`.

const api = @import("../api.zig");
const attach_file = @import("attach.zig");
const carrier = @import("wire/carrier.zig");
const constants_file = @import("constants.zig");
const controls_file = @import("controls.zig");
const doc_file = @import("../doc.zig");
const draw = @import("draw.zig");
const encoding = @import("../text/encoding.zig");
const lw = @import("../labwright_rsrc.zig");
const nodes_file = @import("nodes.zig");
const ObjectGraph = @import("graph.zig").ObjectGraph;
const paths = @import("paths.zig");
const std = @import("std");
const structures_file = @import("structures.zig");
const summary = @import("summary.zig");
const texts_file = @import("texts.zig");
const utf8_text = @import("utf8_text.zig");
const wires_file = @import("wire/wires.zig");
const Doc = doc_file.Doc;
const Block = doc_file.Block;
const gpa = doc_file.gpa;

const LinkGroup = doc_file.Group(.links);
const SummaryGroup = doc_file.Group(.summary);
const TextGroup = doc_file.Group(.texts);
const StructureGroup = doc_file.Group(.structures);
const ConstantGroup = doc_file.Group(.constants);
pub const GraphGroup = doc_file.Group(.graph);

pub const Result = struct {
    links: LinkGroup = .{},
    summary: SummaryGroup = .{},
    texts: TextGroup = .{},
    structures: StructureGroup = .{},
    constants: ConstantGroup = .{},
    graph: GraphGroup = .{},

    pub fn release(r: *Result) void {
        r.links.release();
        r.summary.release();
        r.texts.release();
        r.structures.release();
        r.constants.release();
        r.graph.release();
    }
};

fn block(T: type, items: []const T) error{OutOfMemory}!*Block {
    const owned = try gpa.alloc(T, items.len);
    @memcpy(owned, items);
    return Block.fromSlice(T, owned);
}

fn linkBlocks(doc: *const Doc, texts: *std.ArrayList(lw.container.Text)) error{OutOfMemory}!LinkGroup {
    var out: LinkGroup = .{};
    errdefer out.release();
    out.put(.link_name, try Block.fromSlice(lw.links.Name, try paths.names(doc)));
    out.put(.link_path, try Block.fromSlice(lw.links.Path, try paths.build(doc, texts)));
    return out;
}

pub fn links(doc: *const Doc) error{OutOfMemory}!LinkGroup {
    var texts: std.ArrayList(lw.container.Text) = .empty;
    defer texts.deinit(gpa);
    return linkBlocks(doc, &texts);
}

fn summaryBlocks(doc: *const Doc, texts: *std.ArrayList(lw.container.Text)) error{OutOfMemory}!SummaryGroup {
    var out: SummaryGroup = .{};
    out.put(.summary, try block(lw.container.Summary, &.{try summary.build(doc, doc.held(.object), texts)}));
    return out;
}

fn textBlocks(graph: *const ObjectGraph) error{OutOfMemory}!TextGroup {
    var t = try texts_file.build(graph);
    defer t.deinit();
    return textBlocksOf(&t);
}

fn textBlocksOf(t: *const texts_file.Texts) error{OutOfMemory}!TextGroup {
    var out: TextGroup = .{};
    errdefer out.release();
    out.put(.object_text, try block(lw.objects.Text, t.texts));
    out.put(.label, try block(lw.objects.Label, t.labels));
    out.put(.text_run, try block(lw.objects.TextRun, t.runs));
    return out;
}

fn structureBlocks(s: *const structures_file.Structures) error{OutOfMemory}!StructureGroup {
    var out: StructureGroup = .{};
    errdefer out.release();
    out.put(.structure, try block(lw.diagram.Structure, s.structures.items));
    out.put(.frame, try block(lw.diagram.Frame, s.frames.items));
    out.put(.case_range, try block(lw.diagram.CaseRange, s.ranges.items));
    return out;
}

fn constantBlocks(k: *const constants_file.Constants) error{OutOfMemory}!ConstantGroup {
    var out: ConstantGroup = .{};
    errdefer out.release();
    out.put(.constant, try block(lw.diagram.Constant, k.rows));
    out.put(.derived_word, try block(lw.container.Word, k.dims));
    return out;
}

pub fn textsOf(graph: *const ObjectGraph) error{OutOfMemory}!TextGroup {
    return textBlocks(graph);
}

pub fn structuresOf(graph: *const ObjectGraph) error{OutOfMemory}!StructureGroup {
    var s = try structures_file.build(graph);
    defer s.deinit();
    return structureBlocks(&s);
}

pub const Reach = enum { texts, all };

pub fn compute(graph: *const ObjectGraph, reach: Reach) error{OutOfMemory}!Result {
    const doc = graph.doc;
    var attach = try attach_file.build(graph);
    defer attach.deinit();
    var structures = try structures_file.build(graph);
    defer structures.deinit();
    var constants = try constants_file.build(graph);
    defer constants.deinit();
    var controls = try controls_file.build(graph);
    defer controls.deinit();
    for (controls.rows, constants.control_defaults) |*row, v| row.default_value = .of(v);
    var nodes = try nodes_file.build(graph, &attach, &structures, &constants);
    defer nodes.deinit();
    var derived_texts: std.ArrayList(lw.container.Text) = .empty;
    defer derived_texts.deinit(gpa);
    var out: Result = .{};
    errdefer out.release();
    out.links = try linkBlocks(doc, &derived_texts);
    out.summary = try summaryBlocks(doc, &derived_texts);
    const items_base: u32 = @intCast(derived_texts.items.len);
    try derived_texts.appendSlice(gpa, controls.items);
    for (controls.rows) |*row| row.items.first = .of(row.items.first.index() + items_base);
    const pool = doc.storedPool();
    for (nodes.nodes.items) |*node| {
        if (node.path.len == 0) continue;
        const first = derived_texts.items.len;
        node.path_base = @fromBackingInt(@backingInt(try paths.decode(pool[node.path.at..][0..node.path.len], node.path.at, &derived_texts)));
        node.path_components = .{ .first = .of(first), .count = @intCast(derived_texts.items.len - first) };
    }
    const parts_base: u32 = @intCast(derived_texts.items.len);
    try derived_texts.appendSlice(gpa, constants.parts);
    for (constants.rows) |*row| {
        if (row.path_components.count != 0) row.path_components.first = .of(row.path_components.first.index() + parts_base);
    }
    var texts = try texts_file.build(graph);
    defer texts.deinit();
    out.texts = try textBlocksOf(&texts);
    try controls_file.labelAll(graph, controls.rows, texts.labels);
    out.structures = try structureBlocks(&structures);
    out.constants = try constantBlocks(&constants);
    if (reach == .all) try wireUp(graph, &attach, &structures, &constants, &controls, &nodes, &out);
    out.graph.put(.node, try block(lw.diagram.Node, nodes.nodes.items));
    out.graph.put(.terminal, try block(lw.diagram.Terminal, nodes.terminals.items));
    out.graph.put(.derived_text, try block(lw.container.Text, derived_texts.items));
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
    try utf8_text.textSpans(doc, &tables, &spans);
    const verdict = encoding.ofDocument(doc, spans.items);
    const row: *lw.container.Summary = @ptrCast(@alignCast(out.summary.get(.summary).?.bytes.ptr));
    row.text_encoding = @fromBackingInt(@backingInt(verdict.encoding));
    row.text_encoding_basis = @fromBackingInt(@backingInt(verdict.basis));
}

fn wireUp(graph: *const ObjectGraph, attach: *const attach_file.Index, structures: *const structures_file.Structures, constants: *const constants_file.Constants, controls: *controls_file.Controls, nodes: *nodes_file.Nodes, out: *Result) error{OutOfMemory}!void {
    var wires = try wires_file.build(graph, attach, structures);
    defer wires.deinit();
    for (wires.ends.items) |*e| {
        const object = e.object.index() orelse continue;
        e.terminal = .of(nodes.terminal_of[object]);
        const t = e.terminal.index() orelse continue;
        if (nodes.terminals.items[t].wire == .none) nodes.terminals.items[t].wire = .from(e.wire);
    }
    for (wires.wires.items) |*wire| {
        var open: [2]u32 = .{ api.none, api.none };
        var opens: [2]u32 = .{ 0, 0 };
        for (wire.ends.of(wires.ends.items), wire.ends.first.index()..) |e, i| {
            const object = e.object.index() orelse continue;
            const d: lw.diagram.Terminal.Direction = if (e.terminal.index()) |t| nodes.terminals.items[t].direction else nodes_file.directionOf(graph, object, false);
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
        if (wires.ends.items[at].terminal.index()) |t| nodes.terminals.items[t].direction = .source;
    }
    const tv = carrier.Types.of(graph);
    for (wires.wires.items) |*wire| {
        const ends = wire.ends.of(wires.ends.items);
        const reading = carrier.wireType(graph, &tv, wire.*, ends);
        wire.type = .of(reading.type);
        if (reading.disagree) wire.flags.ends_disagree = true;
        for (ends) |*e| e.type = .of(carrier.endType(graph, &tv, wire.*, e.*));
        wire.inside = .of(nodes_file.insideOf(graph, structures, nodes.node_of, wire.object.index()));
    }
    for (nodes.nodes.items, 0..) |*node, row| {
        if (node.kind != .panel_terminal) continue;
        const r = node.object.index();
        if (graph.firstRef(r, .dcoRef)) |oid| {
            const d = graph.find(oid);
            if (d != api.none) node.what = .of(controls.control_of[d]);
        }
        var it = graph.refsOf(r, .dcoRef);
        while (it.next()) |oid| {
            const d = graph.find(oid);
            if (d == api.none or controls.control_of[d] == api.none) continue;
            controls.rows[controls.control_of[d]].terminal_node = .of(row);
        }
    }
    out.graph.put(.draw, try Block.fromSlice(lw.objects.Draw, try draw.build(graph, attach, constants, &wires, nodes.terminals.items)));
    out.graph.put(.wire, try block(lw.diagram.Wire, wires.wires.items));
    out.graph.put(.wire_end, try block(lw.diagram.WireEnd, wires.ends.items));
    out.graph.put(.wire_segment, try block(lw.diagram.WireSegment, wires.segments.items));
    out.graph.put(.control, try block(lw.objects.Control, controls.rows));
}
