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
const Doc = doc_file.Doc;
const Block = doc_file.Block;
const Table = rows.Table;
const gpa = doc_file.gpa;
const none = rows.none;

const tags = struct {
    const vctp = rows.fourcc("VCTP");
};

pub const tables = [_]Table{ .node, .terminal, .wire, .wire_end, .wire_segment, .structure, .frame, .case_range, .constant, .control, .draw, .derived_word, .derived_text, .link_name, .link_path, .pane_slot, .summary, .object_text, .label, .text_run };

pub const Result = struct {
    blocks: [tables.len]?*Block = @splat(null),

    pub fn release(r: *Result) void {
        for (r.blocks) |b| if (b) |x| x.release();
    }
};

fn viPool(doc: *const Doc) ?rows.TypePool {
    for (doc.get(.section)) |s| {
        if (s.tag != tags.vctp) continue;
        if (s.body_table != Table.type_pool.id()) return null;
        return doc.get(.type_pool)[s.body];
    }
    return null;
}

fn block(comptime T: type, items: []const T) error{OutOfMemory}!*Block {
    const owned = try gpa.alloc(T, items.len);
    @memcpy(owned, items);
    return Block.fromSlice(T, owned);
}

pub fn compute(doc: *const Doc) error{OutOfMemory}!Result {
    var ctx = try graph.init(doc, doc.get(.object), doc.get(.reference));
    defer ctx.deinit();
    var x = try attach.build(&ctx);
    defer x.deinit();
    var s = try structures.build(&ctx);
    defer s.deinit();
    var k = try constants.build(&ctx, viPool(doc));
    defer k.deinit();
    var p = try controls.build(&ctx);
    defer p.deinit();
    var n = try nodes.build(&ctx, &x, &s, &k);
    defer n.deinit();
    var w = try wires.build(&ctx, &x, &s);
    defer w.deinit();
    for (w.ends.items) |*e| {
        if (e.object == none) continue;
        e.terminal = n.terminal_of[e.object];
        if (e.terminal != none and n.terminals.items[e.terminal].wire == none) n.terminals.items[e.terminal].wire = e.wire;
    }
    for (w.wires.items) |*wire| {
        var source: u32 = none;
        var sources: u32 = 0;
        for (w.ends.items[wire.ends_first..][0..wire.ends_count], 0..) |e, i| {
            if (e.object == none) continue;
            if (!nodes.isSink(&ctx, e.object)) {
                sources += 1;
                source = wire.ends_first + @as(u32, @intCast(i));
            }
        }
        if (sources == 1) wire.source = source;
    }
    const tv = carrier.Types.of(&ctx);
    for (w.wires.items) |*wire| {
        const reading = carrier.wireType(&ctx, &tv, wire.*, w.ends.items[wire.ends_first..][0..wire.ends_count]);
        wire.type = reading.type;
        if (reading.disagree) wire.known |= wires.Known.ends_disagree;
        for (w.ends.items[wire.ends_first..][0..wire.ends_count]) |*e| e.type = carrier.endType(&ctx, &tv, wire.*, e.*);
        wire.inside = nodes.insideOf(&ctx, &s, n.node_of, wire.object);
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
            p.rows[p.control_of[d]].diagram_terminal = @intCast(row);
        }
    }
    var texts: std.ArrayList(rows.Text) = .empty;
    defer texts.deinit(gpa);
    try texts.appendSlice(gpa, p.items);
    const pool = doc.poolBytes();
    for (n.nodes.items) |*node| {
        if (node.path.len == 0) continue;
        node.path_parts_first = @intCast(texts.items.len);
        const base = try paths.decode(pool[node.path.at..][0..node.path.len], node.path.at, &texts) orelse paths.Base.other;
        node.path_base = @backingInt(base);
        node.path_parts_count = @as(u32, @intCast(texts.items.len)) - node.path_parts_first;
    }
    const head = try summary.build(&ctx, &texts);
    var t = try texts_file.build(&ctx);
    defer t.deinit();
    var out: Result = .{};
    errdefer out.release();
    out.blocks[10] = try Block.fromSlice(rows.Draw, try draw.build(&ctx, &x, &k, &w));
    out.blocks[0] = try block(rows.Node, n.nodes.items);
    out.blocks[1] = try block(rows.Terminal, n.terminals.items);
    out.blocks[2] = try block(rows.Wire, w.wires.items);
    out.blocks[3] = try block(rows.WireEnd, w.ends.items);
    out.blocks[4] = try block(rows.WireSegment, w.segments.items);
    out.blocks[5] = try block(rows.Structure, s.structures.items);
    out.blocks[6] = try block(rows.Frame, s.frames.items);
    out.blocks[7] = try block(rows.CaseRange, s.ranges.items);
    out.blocks[8] = try block(rows.Constant, k.rows);
    out.blocks[9] = try block(rows.Control, p.rows);
    out.blocks[11] = try block(rows.Word, k.dims);
    const link_paths = try paths.build(doc, &texts);
    defer gpa.free(link_paths);
    out.blocks[12] = try block(rows.Text, texts.items);
    out.blocks[13] = try Block.fromSlice(rows.LinkName, try paths.names(doc));
    out.blocks[14] = try block(rows.LinkPath, link_paths);
    const slots = try paths.paneSlots(doc, p.rows);
    defer gpa.free(slots);
    out.blocks[15] = try block(rows.PaneSlot, slots);
    out.blocks[16] = try block(rows.Summary, &.{head});
    out.blocks[17] = try block(rows.ObjectText, t.texts);
    out.blocks[18] = try block(rows.Label, t.labels);
    out.blocks[19] = try block(rows.TextRun, t.runs);
    return out;
}

pub fn isDiagramTable(t: Table) bool {
    for (tables) |x| if (x == t) return true;
    return false;
}
