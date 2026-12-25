//! DRAFT: Runs the derivations that read the object graph and builds their tables: links, summary, texts,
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
const structures_file = @import("structures.zig");
const summary = @import("summary.zig");
const texts_file = @import("texts.zig");
const utf8_text = @import("utf8_text.zig");
const wires_file = @import("wires.zig");
const Doc = lw.Doc;

/// DRAFT: Builds the tables of `doc` that read `graph`, the object graph of `doc`.
pub fn compute(doc: *Doc, graph: *const ObjectGraph) error{OutOfMemory}!void {
    const gpa = doc.gpa;
    var attach = try attach_file.build(graph);
    defer attach.deinit();
    var structures = try structures_file.build(graph);
    defer structures.deinit(gpa);
    var constants = try constants_file.build(graph);
    defer constants.deinit(gpa);
    var controls = try controls_file.build(graph);
    defer controls.deinit(gpa);
    for (controls.rows, constants.control_defaults) |*row, v| row.default_value = .wrap(.of(v));
    var nodes = try nodes_file.build(graph, &attach, &structures, &constants);
    defer nodes.deinit(gpa);
    var derived_texts: std.ArrayList(lw.Derived.Text) = .empty;
    defer derived_texts.deinit(gpa);
    doc.derived.link_names = try paths.names(doc);
    doc.derived.link_paths = try paths.build(doc, &derived_texts);
    var summary_row = try summary.build(doc, doc.derived.objects, &derived_texts);
    const items_base: u32 = @intCast(derived_texts.items.len);
    try derived_texts.appendSlice(gpa, controls.items);
    for (controls.rows) |*row| row.items.first = .of(row.items.first.index() + items_base);
    const pool = doc.storedPool();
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
    doc.derived.object_texts = try gpa.dupe(lw.Derived.ObjectText, texts.texts);
    doc.derived.labels = try gpa.dupe(lw.Derived.Label, texts.labels);
    doc.derived.text_runs = try gpa.dupe(lw.Derived.TextRun, texts.runs);
    try controls_file.labelAll(graph, controls.rows, texts.labels);
    doc.derived.structures = try gpa.dupe(lw.Derived.Structure, structures.structures.items);
    doc.derived.frames = try gpa.dupe(lw.Derived.Frame, structures.frames.items);
    doc.derived.case_ranges = try gpa.dupe(lw.Derived.CaseRange, structures.ranges.items);
    doc.derived.constants = try gpa.dupe(lw.Derived.Constant, constants.rows);
    doc.derived.derived_words = try gpa.dupe(lw.Derived.Word, constants.dims);
    try wireUp(doc, graph, &attach, &structures, &constants, &controls, &nodes);
    doc.derived.nodes = try gpa.dupe(lw.Derived.Node, nodes.nodes.items);
    doc.derived.terminals = try gpa.dupe(lw.Derived.Terminal, nodes.terminals.items);
    doc.derived.derived_texts = try gpa.dupe(lw.Derived.Text, derived_texts.items);
    try settleEncoding(doc, &summary_row);
    doc.derived.summary = try gpa.dupe(lw.Derived.Summary, &.{summary_row});
}

fn settleEncoding(doc: *const Doc, row: *lw.Derived.Summary) error{OutOfMemory}!void {
    const gpa = doc.gpa;
    var spans: std.ArrayList(lw.Span(.text)) = .empty;
    defer spans.deinit(gpa);
    try utf8_text.textSpans(doc, &spans);
    const verdict = encoding.ofDocument(doc, spans.items);
    row.text_encoding = @fromBackingInt(@backingInt(verdict.encoding));
    row.text_encoding_basis = @fromBackingInt(@backingInt(verdict.basis));
}

fn wireUp(doc: *Doc, graph: *const ObjectGraph, attach: *const attach_file.Index, structures: *const structures_file.Built, constants: *const constants_file.Built, controls: *controls_file.Built, nodes: *nodes_file.Built) error{OutOfMemory}!void {
    const gpa = doc.gpa;
    var wires = try wires_file.build(graph, attach, structures);
    defer wires.deinit(gpa);
    for (wires.ends.items) |*e| {
        const object = (e.object.unwrap() orelse continue).index();
        e.terminal = .wrap(.of(nodes.terminal_of[object]));
        const t = (e.terminal.unwrap() orelse continue).index();
        if (nodes.terminals.items[t].wire == .none) nodes.terminals.items[t].wire = .wrap(e.wire);
    }
    for (wires.wires.items) |*wire| {
        var open: [2]u32 = .{ lw.schema.none, lw.schema.none };
        var opens: [2]u32 = .{ 0, 0 };
        for (wire.ends.slice(wires.ends.items), wire.ends.first.index()..) |e, i| {
            const object = (e.object.unwrap() orelse continue).index();
            const d: lw.Derived.Terminal.Direction = if (e.terminal.unwrap()) |t| nodes.terminals.items[t.index()].direction else nodes_file.directionOf(graph, object, false);
            if (d == .sink) continue;
            const known = @intFromBool(d == .source);
            opens[0] += 1;
            open[0] = @intCast(i);
            opens[1] += known;
            if (known == 1) open[1] = @intCast(i);
        }
        const pick: ?u32 = if (opens[0] == 1) open[0] else if (opens[1] == 1) open[1] else null;
        const at = pick orelse continue;
        wire.source = .wrap(.of(at));
        if (wires.ends.items[at].terminal.unwrap()) |t| nodes.terminals.items[t.index()].direction = .source;
    }
    const tv = carrier.Types.of(graph);
    for (wires.wires.items) |*wire| {
        const ends = wires.ends.items[wire.ends.first.index()..][0..wire.ends.count];
        const reading = carrier.wireType(graph, &tv, wire.*, ends);
        wire.type = .wrap(.of(reading.type));
        if (reading.disagree) wire.flags.ends_disagree = true;
        for (ends) |*e| e.type = .wrap(.of(carrier.endType(graph, &tv, wire.*, e.*)));
        wire.inside = .wrap(.of(nodes_file.insideOf(graph, structures, nodes.node_of, wire.object.index())));
    }
    for (nodes.nodes.items, 0..) |*node, row| {
        if (node.kind != .panel_terminal) continue;
        const r = node.object.index();
        if (graph.firstRef(r, .dcoRef)) |oid| {
            const d = graph.find(oid);
            if (d != lw.schema.none) node.what = .wrap(controls.control_of[d]);
        }
        var it = graph.refsOf(r, .dcoRef);
        while (it.next()) |oid| {
            const d = graph.find(oid);
            if (d == lw.schema.none or controls.control_of[d] == lw.schema.none) continue;
            controls.rows[controls.control_of[d]].terminal_node = .wrap(.of(row));
        }
    }
    doc.derived.draws = try draw.build(graph, attach, constants, &wires, nodes.terminals.items);
    doc.derived.wires = try gpa.dupe(lw.Derived.Wire, wires.wires.items);
    doc.derived.wire_ends = try gpa.dupe(lw.Derived.WireEnd, wires.ends.items);
    doc.derived.wire_segments = try gpa.dupe(lw.Derived.WireSegment, wires.segments.items);
    doc.derived.controls = try gpa.dupe(lw.Derived.Control, controls.rows);
}
