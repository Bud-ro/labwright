//! DRAFT: Runs the derivations that read the object graph and returns their tables: links, summary, texts,
//! structures, constants, nodes, terminals, wires, controls and `draw`. It joins their results, such as
//! wire ends to terminals and panel terminals to controls, and settles the document's text encoding into
//! `summary`.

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
const Table = lw.Table;

/// DRAFT: The tables `compute` builds, by table id; null for every other table.
pub const Result = struct {
    tables: [Table.count]?Block = @splat(null),

    fn put(r: *Result, comptime t: Table, rows: Block) void {
        r.tables[t.id()] = rows;
    }

    pub fn deinit(r: *Result, gpa: std.mem.Allocator) void {
        for (r.tables) |x| if (x) |rows| gpa.free(rows);
    }
};

fn block(gpa: std.mem.Allocator, T: type, items: []const T) error{OutOfMemory}!Block {
    const owned = try gpa.alloc(T, items.len);
    @memcpy(owned, items);
    return storage.block(T, owned);
}

fn putLinks(doc: *const Doc, texts: *std.ArrayList(lw.DerivedText), out: *Result) error{OutOfMemory}!void {
    out.put(.link_name, storage.block(lw.LinkName, try paths.names(doc)));
    out.put(.link_path, storage.block(lw.LinkPath, try paths.build(doc, texts)));
}

fn putSummary(doc: *const Doc, texts: *std.ArrayList(lw.DerivedText), out: *Result) error{OutOfMemory}!void {
    out.put(.summary, try block(doc.gpa, lw.Summary, &.{try summary.build(doc, storage.held(doc, lw.Object), texts)}));
}

pub fn compute(graph: *const ObjectGraph) error{OutOfMemory}!Result {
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
    try putLinks(doc, &derived_texts, &out);
    try putSummary(doc, &derived_texts, &out);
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
    out.put(.object_text, try block(gpa, lw.ObjectText, texts.texts));
    out.put(.label, try block(gpa, lw.Label, texts.labels));
    out.put(.text_run, try block(gpa, lw.TextRun, texts.runs));
    try controls_file.labelAll(graph, controls.rows, texts.labels);
    out.put(.structure, try block(gpa, lw.Structure, structures.structures.items));
    out.put(.frame, try block(gpa, lw.Frame, structures.frames.items));
    out.put(.case_range, try block(gpa, lw.CaseRange, structures.ranges.items));
    out.put(.constant, try block(gpa, lw.Constant, constants.rows));
    out.put(.derived_word, try block(gpa, lw.DerivedWord, constants.dims));
    try wireUp(graph, &attach, &structures, &constants, &controls, &nodes, &out);
    out.put(.node, try block(gpa, lw.Node, nodes.nodes.items));
    out.put(.terminal, try block(gpa, lw.Terminal, nodes.terminals.items));
    out.put(.derived_text, try block(gpa, lw.DerivedText, derived_texts.items));
    try settleEncoding(doc, &out);
    return out;
}

fn settleEncoding(doc: *const Doc, out: *Result) error{OutOfMemory}!void {
    const gpa = doc.gpa;
    var tables = doc.tables;
    for (&tables, out.tables, 0..) |*t, b, i| if (b) |x| {
        if (i != Table.summary.id()) t.* = x;
    };
    var spans: std.ArrayList(lw.fields.Span) = .empty;
    defer spans.deinit(gpa);
    try utf8_text.textSpans(doc, &tables, &spans);
    const verdict = encoding.ofDocument(doc, spans.items);
    const row: *lw.Summary = @ptrCast(@alignCast(out.tables[Table.summary.id()].?.ptr));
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
    out.put(.draw, storage.block(lw.Draw, try draw.build(graph, attach, constants, &wires, nodes.terminals.items)));
    out.put(.wire, try block(gpa, lw.Wire, wires.wires.items));
    out.put(.wire_end, try block(gpa, lw.WireEnd, wires.ends.items));
    out.put(.wire_segment, try block(gpa, lw.WireSegment, wires.segments.items));
    out.put(.control, try block(gpa, lw.Control, controls.rows));
}
