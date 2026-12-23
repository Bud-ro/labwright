//! DRAFT: Runs the derivations that read the object graph and returns their groups: links, summary, texts,
//! structures and constants, and with `Reach.all` also nodes, terminals, wires, controls and `draw`. It
//! joins their results, such as wire ends to terminals and panel terminals to controls, and settles
//! the document's text encoding into `summary`.

const attach_file = @import("attach.zig");
const carrier = @import("wire/carrier.zig");
const constants_file = @import("constants.zig");
const controls_file = @import("controls.zig");
const draw = @import("draw.zig");
const encoding = @import("../text/encoding.zig");
const lw = @import("../labwright_rsrc.zig");
const nodes_file = @import("nodes.zig");
const ObjectGraph = @import("ObjectGraph.zig");
const paths = @import("paths.zig");
const std = @import("std");
const storage = @import("../storage.zig");
const structures_file = @import("structures.zig");
const summary = @import("summary.zig");
const texts_file = @import("texts.zig");
const utf8_text = @import("utf8_text.zig");
const wires_file = @import("wires.zig");
const Doc = lw.Doc;
const Block = storage.Block;

const LinkGroup = storage.Group(.links);
const SummaryGroup = storage.Group(.summary);
const TextGroup = storage.Group(.texts);
const StructureGroup = storage.Group(.structures);
const ConstantGroup = storage.Group(.constants);
pub const GraphGroup = storage.Group(.graph);

pub const Result = struct {
    links: LinkGroup = .{},
    summary: SummaryGroup = .{},
    texts: TextGroup = .{},
    structures: StructureGroup = .{},
    constants: ConstantGroup = .{},
    graph: GraphGroup = .{},

    pub fn deinit(r: *Result, gpa: std.mem.Allocator) void {
        r.links.deinit(gpa);
        r.summary.deinit(gpa);
        r.texts.deinit(gpa);
        r.structures.deinit(gpa);
        r.constants.deinit(gpa);
        r.graph.deinit(gpa);
    }
};

fn block(gpa: std.mem.Allocator, T: type, items: []const T) error{OutOfMemory}!Block {
    const owned = try gpa.alloc(T, items.len);
    @memcpy(owned, items);
    return storage.block(T, owned);
}

fn linkBlocks(doc: *const Doc, texts: *std.ArrayList(lw.DerivedText)) error{OutOfMemory}!LinkGroup {
    const gpa = doc.gpa;
    var out: LinkGroup = .{};
    errdefer out.deinit(gpa);
    out.put(.link_name, storage.block(lw.LinkName, try paths.names(doc)));
    out.put(.link_path, storage.block(lw.LinkPath, try paths.build(doc, texts)));
    return out;
}

pub fn links(doc: *const Doc) error{OutOfMemory}!LinkGroup {
    const gpa = doc.gpa;
    var texts: std.ArrayList(lw.DerivedText) = .empty;
    defer texts.deinit(gpa);
    return linkBlocks(doc, &texts);
}

fn summaryBlocks(doc: *const Doc, texts: *std.ArrayList(lw.DerivedText)) error{OutOfMemory}!SummaryGroup {
    const gpa = doc.gpa;
    var out: SummaryGroup = .{};
    out.put(.summary, try block(gpa, lw.Summary, &.{try summary.build(doc, storage.held(doc, lw.Object), texts)}));
    return out;
}

fn textBlocks(graph: *const ObjectGraph) error{OutOfMemory}!TextGroup {
    const gpa = graph.doc.gpa;
    var t = try texts_file.build(graph);
    defer t.deinit(gpa);
    return textBlocksOf(graph.doc.gpa, &t);
}

fn textBlocksOf(gpa: std.mem.Allocator, t: *const texts_file.Built) error{OutOfMemory}!TextGroup {
    var out: TextGroup = .{};
    errdefer out.deinit(gpa);
    out.put(.object_text, try block(gpa, lw.ObjectText, t.texts));
    out.put(.label, try block(gpa, lw.Label, t.labels));
    out.put(.text_run, try block(gpa, lw.TextRun, t.runs));
    return out;
}

fn structureBlocks(gpa: std.mem.Allocator, s: *const structures_file.Built) error{OutOfMemory}!StructureGroup {
    var out: StructureGroup = .{};
    errdefer out.deinit(gpa);
    out.put(.structure, try block(gpa, lw.Structure, s.structures.items));
    out.put(.frame, try block(gpa, lw.Frame, s.frames.items));
    out.put(.case_range, try block(gpa, lw.CaseRange, s.ranges.items));
    return out;
}

fn constantBlocks(gpa: std.mem.Allocator, k: *const constants_file.Built) error{OutOfMemory}!ConstantGroup {
    var out: ConstantGroup = .{};
    errdefer out.deinit(gpa);
    out.put(.constant, try block(gpa, lw.Constant, k.rows));
    out.put(.derived_word, try block(gpa, lw.DerivedWord, k.dims));
    return out;
}

pub fn textsOf(graph: *const ObjectGraph) error{OutOfMemory}!TextGroup {
    return textBlocks(graph);
}

pub fn structuresOf(graph: *const ObjectGraph) error{OutOfMemory}!StructureGroup {
    const gpa = graph.doc.gpa;
    var s = try structures_file.build(graph);
    defer s.deinit(gpa);
    return structureBlocks(graph.doc.gpa, &s);
}

pub const Reach = enum { texts, all };

pub fn compute(graph: *const ObjectGraph, reach: Reach) error{OutOfMemory}!Result {
    const doc = graph.doc;
    const gpa = doc.gpa;
    var attach = try attach_file.build(graph);
    defer attach.deinit();
    var structures = try structures_file.build(graph);
    defer structures.deinit(gpa);
    var constants = try constants_file.build(graph);
    defer constants.deinit(gpa);
    var controls = try controls_file.build(graph);
    defer controls.deinit(gpa);
    for (controls.rows, constants.control_defaults) |*row, v| row.default_value = .of(v);
    var nodes = try nodes_file.build(graph, &attach, &structures, &constants);
    defer nodes.deinit(gpa);
    var derived_texts: std.ArrayList(lw.DerivedText) = .empty;
    defer derived_texts.deinit(gpa);
    var out: Result = .{};
    errdefer out.deinit(gpa);
    out.links = try linkBlocks(doc, &derived_texts);
    out.summary = try summaryBlocks(doc, &derived_texts);
    const items_base: u32 = @intCast(derived_texts.items.len);
    try derived_texts.appendSlice(gpa, controls.items);
    for (controls.rows) |*row| row.items.first = .of(row.items.first.index() + items_base);
    const pool = storage.storedPool(doc);
    for (nodes.nodes.items) |*node| {
        if (node.path.len == 0) continue;
        const first = derived_texts.items.len;
        node.path_base = @fromBackingInt(@backingInt(try paths.decode(gpa, pool[node.path.at..][0..node.path.len], node.path.at, &derived_texts)));
        node.path_components = .{ .first = .of(first), .count = @intCast(derived_texts.items.len - first) };
    }
    const parts_base: u32 = @intCast(derived_texts.items.len);
    try derived_texts.appendSlice(gpa, constants.parts);
    for (constants.rows) |*row| {
        if (row.path_components.count != 0) row.path_components.first = .of(row.path_components.first.index() + parts_base);
    }
    var texts = try texts_file.build(graph);
    defer texts.deinit(gpa);
    out.texts = try textBlocksOf(gpa, &texts);
    try controls_file.labelAll(graph, controls.rows, texts.labels);
    out.structures = try structureBlocks(gpa, &structures);
    out.constants = try constantBlocks(gpa, &constants);
    if (reach == .all) try wireUp(graph, &attach, &structures, &constants, &controls, &nodes, &out);
    out.graph.put(.node, try block(gpa, lw.Node, nodes.nodes.items));
    out.graph.put(.terminal, try block(gpa, lw.Terminal, nodes.terminals.items));
    out.graph.put(.derived_text, try block(gpa, lw.DerivedText, derived_texts.items));
    try settleEncoding(doc, &out);
    return out;
}

fn settleEncoding(doc: *const Doc, out: *Result) error{OutOfMemory}!void {
    const gpa = doc.gpa;
    var tables = doc.tables;
    inline for (.{ &out.links, &out.texts, &out.structures, &out.constants, &out.graph }) |group| {
        for (@TypeOf(group.*).tables, group.blocks) |t, b| if (b) |x| {
            tables[t.id()] = x;
        };
    }
    var spans: std.ArrayList(lw.fields.Span) = .empty;
    defer spans.deinit(gpa);
    try utf8_text.textSpans(doc, &tables, &spans);
    const verdict = encoding.ofDocument(doc, spans.items);
    const row: *lw.Summary = @ptrCast(@alignCast(out.summary.get(.summary).?.ptr));
    row.text_encoding = @fromBackingInt(@backingInt(verdict.encoding));
    row.text_encoding_basis = @fromBackingInt(@backingInt(verdict.basis));
}

fn wireUp(graph: *const ObjectGraph, attach: *const attach_file.Index, structures: *const structures_file.Built, constants: *const constants_file.Built, controls: *controls_file.Built, nodes: *nodes_file.Built, out: *Result) error{OutOfMemory}!void {
    const gpa = graph.doc.gpa;
    var wires = try wires_file.build(graph, attach, structures);
    defer wires.deinit(gpa);
    for (wires.ends.items) |*e| {
        const object = e.object.index() orelse continue;
        e.terminal = .of(nodes.terminal_of[object]);
        const t = e.terminal.index() orelse continue;
        if (nodes.terminals.items[t].wire == .none) nodes.terminals.items[t].wire = .from(e.wire);
    }
    for (wires.wires.items) |*wire| {
        var open: [2]u32 = .{ lw.schema.none, lw.schema.none };
        var opens: [2]u32 = .{ 0, 0 };
        for (wire.ends.slice(wires.ends.items), wire.ends.first.index()..) |e, i| {
            const object = e.object.index() orelse continue;
            const d: lw.Terminal.Direction = if (e.terminal.index()) |t| nodes.terminals.items[t].direction else nodes_file.directionOf(graph, object, false);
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
        const ends = wires.ends.items[wire.ends.first.index()..][0..wire.ends.count];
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
            if (d != lw.schema.none) node.what = .of(controls.control_of[d]);
        }
        var it = graph.refsOf(r, .dcoRef);
        while (it.next()) |oid| {
            const d = graph.find(oid);
            if (d == lw.schema.none or controls.control_of[d] == lw.schema.none) continue;
            controls.rows[controls.control_of[d]].terminal_node = .of(row);
        }
    }
    out.graph.put(.draw, storage.block(lw.Draw, try draw.build(graph, attach, constants, &wires, nodes.terminals.items)));
    out.graph.put(.wire, try block(gpa, lw.Wire, wires.wires.items));
    out.graph.put(.wire_end, try block(gpa, lw.WireEnd, wires.ends.items));
    out.graph.put(.wire_segment, try block(gpa, lw.WireSegment, wires.segments.items));
    out.graph.put(.control, try block(gpa, lw.Control, controls.rows));
}
