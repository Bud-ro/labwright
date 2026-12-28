//! DRAFT: The laws of what a block diagram and a front panel mean: the nodes, terminals, wires, structures,
//! frames and controls, and the members `Doc.parse` computes for them.

const std = @import("std");

const internal = @import("labwright_rsrc_next");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;
const heap = internal.rsrc.heap;

/// DRAFT: Calls `visit.object(o)` on every object of the heaps of `doc` that `heap`, the block diagram when
/// `diagram_only`, holds: those its members own and those of `rest`.
fn walk(doc: *const lw.Doc, diagram_only: bool, visit: anytype) void {
    for ([_]?*const lw.Heap{ doc.front_panel, doc.block_diagram }, [_]bool{ true, false }) |h, panel| {
        if (diagram_only and panel) continue;
        if (h) |present| Walk(@TypeOf(visit)).object(visit, present.root);
    }
}

fn Walk(V: type) type {
    return struct {
        fn object(visit: V, o: *const lw.Object) void {
            visit.object(o);
            for (o.rest.items()) |f| value(visit, f.value);
            heap.eachChild(o, visit, object);
        }

        fn value(visit: V, v: lw.Value) void {
            switch (v.kind) {
                .object => object(visit, v.as.object),
                .record => for (v.as.record.rest.items()) |f| value(visit, f.value),
                .list => for (v.as.list.items.items()) |item| value(visit, item.value),
                .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .typed, .type, .integer, .single, .double, .extended, .complex_single, .complex_double, .timestamp, .path, .refnum, .array, .cluster => {},
            }
        }
    };
}

fn check(T: type, comptime diagram_only: bool) fn (*Ctx, *const lw.Doc) void {
    return struct {
        fn run(ctx: *Ctx, doc: *const lw.Doc) void {
            const h = if (diagram_only) doc.block_diagram != null else doc.front_panel != null or doc.block_diagram != null;
            if (!h) return ctx.skip();
            var v: T = .{ .ctx = ctx, .doc = doc };
            walk(doc, diagram_only, &v);
        }
    }.run;
}

const node_kinds = [_]lw.catalog.Kind{ .node, .primitive, .sub_vi, .variable, .call_library, .property_node, .invoke_node, .structure, .loop, .flat_sequence, .case_structure };
const structure_kinds = [_]lw.catalog.Kind{ .structure, .loop, .flat_sequence, .case_structure };

fn isNode(o: *const lw.Object) bool {
    return std.mem.findScalar(lw.catalog.Kind, &node_kinds, o.kind) != null;
}

fn isStructure(o: *const lw.Object) bool {
    return std.mem.findScalar(lw.catalog.Kind, &structure_kinds, o.kind) != null;
}

const NodeTerminals = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *NodeTerminals, o: *const lw.Object) void {
        if (!isNode(o)) return;
        for (o.as.node.terminals.items(), 0..) |t, k| {
            const h = t.as.terminal_holder;
            if (h.node != o or h.index != k) s.ctx.fail("terminal {d} of node {d} names node {?d}, place {d}", .{ t.oid, o.oid, if (h.node) |n| n.oid else null, h.index });
        }
    }
};

const TerminalNodes = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *TerminalNodes, o: *const lw.Object) void {
        if (o.kind != .terminal_holder) return;
        const h = o.as.terminal_holder;
        const n = h.node orelse return s.ctx.fail("terminal {d} of class 0x{x} and role {t} has no node", .{ o.oid, @backingInt(o.class), h.role });
        if (n != o and !isNode(n)) s.ctx.fail("the node of terminal {d} is an object of class 0x{x}", .{ o.oid, @backingInt(n.class) });
        if (h.frame == null) s.ctx.fail("terminal {d} lies in no frame", .{o.oid});
    }
};

const WireEnds = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *WireEnds, o: *const lw.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        var source_is_end = w.source == null;
        for (w.terminals.items()) |end| {
            const t = end orelse continue;
            if (t.as.terminal_holder.wire != o) s.ctx.fail("terminal {d}, an end of wire {d}, names wire {?d}", .{ t.oid, o.oid, if (t.as.terminal_holder.wire) |x| x.oid else null });
            if (w.source == t) source_is_end = true;
        }
        if (!source_is_end) s.ctx.fail("the source of wire {d} is not one of its ends", .{o.oid});
    }
};

const OneSource = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *OneSource, o: *const lw.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        if (w.source != null) return;
        var sources: usize = 0;
        for (w.terminals.items()) |end| {
            const t = end orelse continue;
            if (t.as.terminal_holder.direction == .source) sources += 1;
        }
        s.ctx.fail("wire {d} of {d} ends has {d} sources", .{ o.oid, w.terminals.len, sources });
    }
};

const Nets = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Nets, o: *const lw.Object) void {
        if (o.kind != .wire) return;
        const w = o.as.wire;
        const n = w.net orelse {
            if (w.source != null) s.ctx.fail("wire {d} has a source and no net", .{o.oid});
            return;
        };
        if (n.as.wire.net != n) s.ctx.fail("the net of wire {d} is wire {d}, whose net is another", .{ o.oid, n.oid });
        if (w.type == null and s.doc.heap_types.len != 0) s.ctx.fail("wire {d} has a source and no type", .{o.oid});
    }
};

const Frames = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    fn own(s: *Frames, o: *const lw.Object, what: []const u8, f: ?*const lw.Object) void {
        const x = f orelse return;
        if (x.owner != o) s.ctx.fail("the {s} frame of structure {d} is not its own", .{ what, o.oid });
    }

    pub fn object(s: *Frames, o: *const lw.Object) void {
        if (!isStructure(o)) return;
        const st = o.as.structure;
        for (st.frames.items(), 0..) |f, k| {
            if (f.owner != o or f.as.frame.index != k) s.ctx.fail("frame {d} of structure {d} is not its own at place {d}", .{ f.oid, o.oid, k });
        }
        s.own(o, "shown", st.shown);
        if (o.kind == .case_structure) s.own(o, "default", o.as.case_structure.defaultFrame);
    }
};

const Shown = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Shown, o: *const lw.Object) void {
        if (!isStructure(o) or o.kind == .flat_sequence) return;
        const st = o.as.structure;
        if (st.frames.len == 0) return;
        if (st.dIdx & 0x7fffffff >= st.frames.len) s.ctx.fail("structure {d} of class 0x{x} and {d} frames shows frame {d}", .{ o.oid, @backingInt(o.class), st.frames.len, st.dIdx });
    }
};

const PanelNames = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *PanelNames, o: *const lw.Object) void {
        if (o.class != .panel_terminal) return;
        const label = o.as.terminal_holder.label orelse return;
        if (label.kind != .label) return s.ctx.fail("the label of panel terminal {d} is of class 0x{x}", .{ o.oid, @backingInt(label.class) });
        const text = internal.rsrc.diagram.labelText(label.as.label).items();
        if (text.len != 0) s.ctx.fail("the label of panel terminal {d} holds '{s}'", .{ o.oid, text });
    }
};

fn topFrames(ctx: *Ctx, doc: *const lw.Doc) void {
    const diagram = doc.block_diagram orelse return ctx.skip();
    var frames: usize = 0;
    for (diagram.root.rest.items()) |f| {
        if (f.value.kind == .object and f.value.as.object.kind == .frame) frames += 1;
    }
    if (frames != 1) ctx.fail("the root of the block diagram holds {d} frames", .{frames});
}

const CaseRanges = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *CaseRanges, o: *const lw.Object) void {
        if (o.kind != .case_structure) return;
        const c = o.as.case_structure;
        const frames = c.structure.frames.items();
        var counted: usize = 0;
        for (frames) |f| counted += f.as.frame.ranges.len;
        if (counted != c.selectRangeList.len) s.ctx.fail("case structure {d} has {d} ranges, {d} of them on its frames", .{ o.oid, c.selectRangeList.len, counted });
        for (c.selectRangeList.items()) |r| {
            if (c.selectStringList.len != 0 and (r.low < 0 or r.low >= c.selectStringList.len or r.high < 0 or r.high >= c.selectStringList.len)) s.ctx.fail("a range of case structure {d} names a string outside its {d}", .{ o.oid, c.selectStringList.len });
        }
        if (c.selectRangeList.len == 0) return;
        for (frames) |f| {
            if (f.as.frame.ranges.len == 0 and c.defaultFrame != f) s.ctx.fail("frame {d} of case structure {d} has no range and is not the default", .{ f.as.frame.index, o.oid });
        }
    }
};

const RangeCounts = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *RangeCounts, o: *const lw.Object) void {
        if (o.kind != .case_structure) return;
        const c = o.as.case_structure;
        for (o.rest.items()) |f| {
            if (f.id != .selectNRightType) continue;
            if (f.value.kind != .number or f.value.as.number != c.selectRangeList.len) s.ctx.fail("case structure {d} states {d} ranges and holds {d}", .{ o.oid, f.value.as.number, c.selectRangeList.len });
            return;
        }
        if (c.selectRangeList.len != 0) s.ctx.fail("case structure {d} holds {d} ranges and states none", .{ o.oid, c.selectRangeList.len });
    }
};

const ShiftPairs = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *ShiftPairs, o: *const lw.Object) void {
        if (o.kind != .terminal_holder) return;
        const h = o.as.terminal_holder;
        if (h.role != .shift_left and h.role != .shift_right) return;
        const p = h.pair orelse return s.ctx.fail("shift register terminal {d} has no pair", .{o.oid});
        const ph = p.as.terminal_holder;
        const want: lw.TerminalHolder.Role = if (h.role == .shift_left) .shift_right else .shift_left;
        if (ph.role != want or ph.frame != h.frame) s.ctx.fail("shift register terminal {d} pairs with {d} of role {t}", .{ o.oid, p.oid, ph.role });
        if (h.role == .shift_right and ph.pair != o) s.ctx.fail("the left side shift register terminal {d} pairs with does not pair back", .{o.oid});
    }
};

const Calls = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Calls, o: *const lw.Object) void {
        if (o.kind != .sub_vi) return;
        if (o.as.sub_vi.link == null) s.ctx.fail("call {d} of class {t} names no link", .{ o.oid, o.class });
    }
};

fn callsLink(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.diagram_links == null) return ctx.skip();
    check(Calls, true)(ctx, doc);
}

const PanelTerminals = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *PanelTerminals, o: *const lw.Object) void {
        if (o.class != .panel_terminal) return;
        const d = o.as.terminal_holder.dcoRef orelse return s.ctx.fail("panel terminal {d} names no object", .{o.oid});
        if (d.kind != .dco) return s.ctx.fail("panel terminal {d} names an object of class 0x{x}", .{ o.oid, @backingInt(d.class) });
        if (d.as.dco.terminal != o) s.ctx.fail("panel terminal {d} names a DCO another panel terminal stands for", .{o.oid});
    }
};

const ControlLabels = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *ControlLabels, o: *const lw.Object) void {
        if (o.kind != .control) return;
        var label: ?usize = null;
        var caption: ?usize = null;
        for (o.as.control.parts.items(), 0..) |p, k| {
            if (p.kind != .label) continue;
            if (p.as.label.partRole == 16) {
                if (label != null) s.ctx.fail("control {d} has two labels", .{o.oid});
                label = k;
            }
            if (p.as.label.partRole == 82 and caption == null) caption = k;
        }
        if (label != null and caption != null and caption.? > label.?) s.ctx.fail("the caption of control {d} follows its label", .{o.oid});
    }
};

const ByName = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *ByName, o: *const lw.Object) void {
        if (o.class != .bundle_by_name) return;
        var sinks: usize = 0;
        for (o.as.node.terminals.items()) |t| {
            if (t.as.terminal_holder.direction == .sink) sinks += 1;
        }
        const n = o.as.node.terminals.len;
        const ok = if (o.objFlags.concatenate) sinks == 1 else sinks + 1 == n;
        if (!ok) s.ctx.fail("bundle by name {d} with bit 16 {} has {d} sinks of {d} terminals", .{ o.oid, o.objFlags.concatenate, sinks, n });
    }
};

const Names = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Names, o: *const lw.Object) void {
        if (o.kind != .terminal_holder or s.doc.heap_types.len == 0) return;
        const d = o.as.terminal_holder.dcoRef orelse return;
        if (d.class != .by_name_terminal and d.class != .property_terminal and d.class != .xnode_terminal) return;
        if (o.as.terminal_holder.name.len == 0) s.ctx.fail("terminal {d} of a part of class {t} has no name", .{ o.oid, d.class });
    }
};

const TextRecords = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *TextRecords, o: *const lw.Object) void {
        if (o.kind != .label and o.kind != .part) return;
        const named = if (o.kind == .label) o.as.label.textRecord else o.as.part.textRecord;
        for (o.rest.items()) |f| {
            if (f.id != .textRecField or f.value.kind != .number) continue;
            if (named == null) s.ctx.fail("object {d} names text record {d}, which the document does not hold", .{ o.oid, f.value.as.number });
        }
    }
};

fn textRecordsDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    if (law.undecoded(ctx, doc, &.{"TRec"}) == 0 and doc.text_records.len == 0) ctx.skip();
}

const RunsAscend = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *RunsAscend, o: *const lw.Object) void {
        if (o.kind != .label and o.kind != .part) return;
        const t = if (o.kind == .label) o.as.label.textRecField else o.as.part.textRecField;
        const runs = t.runs.items();
        for (runs[0..runs.len -| 1], runs[@min(1, runs.len)..]) |a, b| {
            if (b.start <= a.start) s.ctx.fail("the runs of the text of object {d} start at {d}, then {d}", .{ o.oid, a.start, b.start });
        }
        if (runs.len != 0 and runs[runs.len - 1].start > t.text.len) s.ctx.fail("a run of the text of object {d} starts past its end", .{o.oid});
    }
};

const RunFonts = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *RunFonts, o: *const lw.Object) void {
        if (o.kind != .label and o.kind != .part) return;
        const t = if (o.kind == .label) o.as.label.textRecField else o.as.part.textRecField;
        const count = if (s.doc.fonts) |f| f.items.len else 0;
        for (t.runs.items()) |r| {
            if (r.font + lw.FontRun.predefined >= count) s.ctx.fail("a run of the text of object {d} names font {d} of {d}", .{ o.oid, r.font, count });
        }
    }
};

pub const laws = [_]law.Spec{
    .{ .name = "runs_name_fonts", .statement = "the font of every font run, `FontRun.predefined` added, is a place in the document's fonts", .check = .{ .document = check(RunFonts, false) } },
    .{ .name = "node_terminals_owned", .statement = "every terminal a node lists names that node and its place in the list", .check = .{ .document = check(NodeTerminals, true) } },
    .{ .name = "terminals_have_nodes", .statement = "every terminal of a block diagram has a node, which is a node or the terminal itself, and lies in a frame", .check = .{ .document = check(TerminalNodes, true) } },
    .{ .name = "wire_ends_owned", .statement = "every end of a wire names that wire, so no terminal ends two wires, and the source of a wire is one of its ends", .check = .{ .document = check(WireEnds, true) } },
    .{ .name = "wires_have_one_source", .statement = "every wire has exactly one end that is no sink: a terminal whose objFlags hold neither input nor sink and that is no panel terminal of an indicator", .check = .{ .document = check(OneSource, true) }, .expect = .{ .documents = 77, .violations = 234, .reason = "227 wires of two ends and 4 of three whose ends are all sources, among them wires of files of LabVIEW 9.0 whose primitive terminals hold no sink flag, 2 wires of no ends and 1 whose one end is a sink, in snippets" } },
    .{ .name = "nets_rooted", .statement = "every wire with a source has a net, a wire that is its own net, and, in a document whose heap types are decoded, a type", .check = .{ .document = check(Nets, true) } },
    .{ .name = "structure_frames_owned", .statement = "the frames of a structure are its own, each at its place, and the frames it shows and defaults to are its own", .check = .{ .document = check(Frames, true) } },
    .{ .name = "shown_frames_named", .statement = "the dIdx of a structure with frames, its high bit aside, names one of them", .check = .{ .document = check(Shown, true) }, .expect = .{ .documents = 7, .violations = 11, .reason = "11 structures of 7 snippets whose dIdx names a frame they do not hold" } },
    .{ .name = "top_frames_are_diagrams", .statement = "the root of every block diagram holds exactly one frame", .check = .{ .document = topFrames } },
    .{ .name = "case_frames_reachable", .statement = "every range of a case structure names one of its frames and, of a selector of strings, strings of its list; where it has ranges, every frame has some or is the default", .check = .{ .document = check(CaseRanges, true) } },
    .{ .name = "case_range_counts_stated", .statement = "the selectNRightType of a case structure counts its ranges", .check = .{ .document = check(RangeCounts, true) }, .expect = .{ .documents = 10, .violations = 10, .reason = "the 10 case structures that hold their ranges in selectRangeList2" } },
    .{ .name = "shift_registers_paired", .statement = "every terminal of a shift register pairs with a terminal of the other side in its frame, and the left one a right one pairs with pairs back", .check = .{ .document = check(ShiftPairs, true) } },
    .{ .name = "calls_link", .statement = "every call of a subVI names the link of the block diagram whose users name it or an object under it, one link of the kind its class prefers", .check = .{ .document = callsLink }, .expect = .{ .documents = 55, .violations = 204, .reason = "199 calls of subVIs of the picotech examples, of LabVIEW 8.5 and 9.0, and 5 class method calls (class 0x124) of templates of JKI and OpenGDS, that no link's users name" } },
    .{ .name = "panel_terminals_stand_for_controls", .statement = "every panel terminal names a DCO of the front panel, for which it alone stands", .check = .{ .document = check(PanelTerminals, true) } },
    .{ .name = "panel_terminals_named_by_controls", .statement = "the label of a panel terminal holds no text of its own: it shows the label of the control the terminal stands for, which names the terminal", .check = .{ .document = check(PanelNames, true) } },
    .{ .name = "label_roles", .statement = "a control has at most one label (partRole 16), and where it has a caption (partRole 82) too the caption comes first", .check = .{ .document = check(ControlLabels, false) } },
    .{ .name = "by_name_directions", .statement = "a Bundle or Unbundle By Name node (class 0x63) whose objFlags bit 16 is set has exactly one sink, and one whose bit is clear exactly one source", .check = .{ .document = check(ByName, true) }, .expect = .{ .documents = 98, .violations = 116, .reason = "91 nodes whose bit is clear and that have no source or several, and 25 whose bit is set and that have no sink or several" } },
    .{ .name = "terminals_named", .statement = "in a document whose heap types are decoded, every terminal of a by-name terminal, a property terminal or an XNode terminal has a name", .check = .{ .document = check(Names, true) }, .expect = .{ .documents = 90, .violations = 294, .reason = "217 terminals of By Name nodes for which neither the type of their part nor member i of the cluster of the node's first terminal has a label, and 77 property terminals whose first property has no name or that list none" } },
    .{ .name = "text_records_decoded", .statement = "no TRec resource of a document stays undecoded", .check = .{ .document = textRecordsDecoded } },
    .{ .name = "text_records_named", .statement = "every label or part that names a text record by number names one the document holds", .check = .{ .document = check(TextRecords, false) } },
    .{ .name = "text_runs_ascend", .statement = "the font runs of a text start in ascending order, none past the text's end", .check = .{ .document = check(RunsAscend, false) }, .expect = .{ .documents = 9, .violations = 11, .reason = "11 texts of 9 documents with a run that starts past their end" } },
};
