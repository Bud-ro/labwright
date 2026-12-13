const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const c = law.c;
const rows = law.rows;

const min_wire_depth = 1;
const max_wire_depth = 6;

fn nodeTerminalsOwned(ctx: *Ctx) void {
    const nodes = ctx.rows(.node);
    const t = ctx.rows(.terminal);
    var next: u32 = 0;
    for (nodes, 0..) |d, i| {
        if (d.terminals.count == 0) continue;
        if (!d.terminals.first.is(next)) ctx.fail(.node, i, "terminals start at {d}, not {d}", .{ d.terminals.first, next });
        next = d.terminals.end();
        for (d.terminals.of(t), 0..) |x, k| {
            if (!x.node.is(i) or x.index != k) ctx.fail(.terminal, d.terminals.nth(k), "node {d} index {d} in the run of node {d} at {d}", .{ x.node, x.index, i, k });
        }
    }
    if (next != t.len) ctx.fail(.terminal, next, "{d} terminals after the last node's run", .{t.len - next});
}

fn wireEndsOwned(ctx: *Ctx) void {
    const e = ctx.rows(.wire_end);
    const t = ctx.rows(.terminal);
    const o = ctx.rows(.object);
    for (ctx.rows(.wire), 0..) |w, i| {
        if (w.source != .none and !w.ends.has(w.source)) ctx.fail(.wire, i, "source {d} is not one of its ends", .{w.source});
        for (w.ends.of(e), 0..) |x, k| {
            const at = w.ends.nth(k);
            if (!x.wire.is(i)) ctx.fail(.wire_end, at, "names wire {d} in the run of wire {d}", .{ x.wire, i });
            if (x.object != .none and x.object.at(o).oid != x.oid) ctx.fail(.wire_end, at, "object {d} has oid {d}, not {d}", .{ x.object, x.object.at(o).oid, x.oid });
            if (x.terminal == .none) continue;
            if (x.terminal.at(t).node == .none) ctx.fail(.wire_end, at, "terminal {d} belongs to no node", .{x.terminal});
            if (x.terminal.at(t).object != x.object) ctx.fail(.wire_end, at, "terminal {d} is object {d}, the end names {d}", .{ x.terminal, x.terminal.at(t).object, x.object });
        }
    }
}

fn wireSegmentsPlaced(ctx: *Ctx) void {
    const e = ctx.rows(.wire_end);
    const s = ctx.rows(.wire_segment);
    for (ctx.rows(.wire), 0..) |w, i| {
        if ((w.fidelity == .none and w.segments.count != 0) or (w.fidelity == .stub and w.segments.count == 0)) ctx.fail(.wire, i, "fidelity {d} with {d} segments", .{ w.fidelity, w.segments.count });
        for (w.segments.of(s), 0..) |g, k| {
            if (g.from_x != g.to_x and g.from_y != g.to_y) ctx.fail(.wire_segment, w.segments.nth(k), "runs from {d},{d} to {d},{d}", .{ g.from_x, g.from_y, g.to_x, g.to_y });
        }
        for (w.ends.of(e), 0..) |x, k| {
            if (x.placed != .none and x.segment == .none) ctx.fail(.wire_end, w.ends.nth(k), "placed {d} with no segment", .{x.placed});
            if (x.segment == .none) continue;
            if (!w.segments.has(x.segment) or x.segment_point > 1) ctx.fail(.wire_end, w.ends.nth(k), "segment {d} point {d} outside its wire's run", .{ x.segment, x.segment_point });
        }
    }
}

fn wireFidelities(ctx: *Ctx) void {
    for (ctx.rows(.wire)) |w| ctx.count(w.fidelity, 1);
}

fn wireEndPlacements(ctx: *Ctx) void {
    for (ctx.rows(.wire_end)) |e| ctx.count(e.placed, 1);
}

const XnodeImage = enum(u64) { image, no_attribute, no_image };

fn xnodesDrawnFromImages(ctx: *Ctx) void {
    _ = ctx.rows(.class);
    _ = ctx.rows(.attribute);
    const objects = ctx.rows(.object);
    const records = ctx.rows(.record);
    const sections = ctx.rows(.section);
    const images = ctx.rows(.image);
    const nodes = ctx.rows(.node);
    for (objects, 0..) |o, i| {
        if (o.heap != .diagram or o.class_code != law.named.xnode_class) continue;
        var want: u32 = law.none;
        var state: XnodeImage = .no_attribute;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (records[k].shape != .number or !law.isAttribute(records[k], law.named.image_res_id)) continue;
            state = .no_image;
            for (images, 0..) |img, m| {
                const s = img.section.at(sections);
                if (s.tag == law.fourcc("DSIM") and s.id == @as(i32, @bitCast(records[k].value))) {
                    want = @intCast(m);
                    state = .image;
                    break;
                }
            }
            break;
        }
        ctx.count(state, 1);
        const by = ctx.doc.?.rowsBy(.node, "object", .of(i)) catch law.oom();
        if (by.len == 0) {
            ctx.fail(.object, i, "an XNode that is no node", .{});
            continue;
        }
        const n = by.ptr - nodes.ptr;
        if (nodes[n].kind != .xnode or nodes[n].what != want) ctx.fail(.node, n, "kind {d} what {d}; its image is row {d}", .{ nodes[n].kind, nodes[n].what, want });
    }
    for (nodes, 0..) |n, i| {
        if (n.kind == .xnode and (n.object.at(objects).heap != .diagram or n.object.at(objects).class_code != law.named.xnode_class)) ctx.fail(.node, i, "an XNode node on an object of class 0x{x}", .{n.object.at(objects).class_code});
    }
}

fn xnodeImageName(v: u64) []const u8 {
    return @tagName(@as(XnodeImage, @fromBackingInt(v)));
}

fn wireTypeCodes(ctx: *Ctx) void {
    for (ctx.rows(.wire)) |w| {
        if (w.known.type) ctx.count(w.type_code, 1);
    }
}

fn wireDepthInRange(ctx: *Ctx) void {
    for (ctx.rows(.wire), 0..) |w, i| {
        if (w.known.type and (w.depth < min_wire_depth or w.depth > max_wire_depth)) ctx.fail(.wire, i, "depth {d}", .{w.depth});
    }
}

const array_code = 0x40;

const TerminalTyping = enum(u64) { own_agrees, own_differs, part_agrees, part_differs };

fn terminalTypesReadWireCodes(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    const views = ctx.rows(.type_view);
    const objects = ctx.rows(.object);
    const terminals = ctx.rows(.terminal);
    const ends = ctx.rows(.wire_end);
    if (views.len != types.len) return;
    for (ctx.rows(.wire)) |w| {
        if (!w.known.type) continue;
        const want: u8 = if (w.dimensions != 0) array_code else w.type_code;
        for (w.ends.of(ends)) |e| {
            if (e.terminal == .none) continue;
            const t = e.terminal.at(terminals);
            if (t.type == .none) continue;
            const own = t.object.at(objects).type != .none;
            const agrees = views[law.num(t.type)].resolved.at(types).code == want;
            ctx.count(if (own) (if (agrees) TerminalTyping.own_agrees else .own_differs) else (if (agrees) TerminalTyping.part_agrees else .part_differs), 1);
        }
    }
}

fn terminalTypingName(v: u64) []const u8 {
    return @tagName(@as(TerminalTyping, @fromBackingInt(v)));
}

const attachment_ref = 0x28a;
const attached_object_ref = 0x289;
const attachment_arrow_class = 0x177;
const bounds_opcode = 0x2d;
const rect_bytes = 8;

fn storedBounds(ctx: *Ctx, records: law.Rows(.record), o: law.types.Object) ?[4]i32 {
    var it = law.ownRecords(records, o);
    while (it.next()) |k| {
        const r = records[k];
        if (r.shape != .bytes or !r.form.opcode or @as(u8, @truncate(r.id)) != bounds_opcode or r.extent != rect_bytes) continue;
        const b = ctx.bytes(.{ .at = r.value, .len = r.extent });
        if (b.len != rect_bytes) return null;
        var v: [4]i32 = undefined;
        for (&v, 0..) |*x, i| x.* = std.mem.readInt(i16, b[i * 2 ..][0..2], .big);
        return v;
    }
    return null;
}

fn touches(a: [4]i32, o: law.types.Object) bool {
    return a[0] <= o.right and o.left <= a[2] and a[1] <= o.bottom and o.top <= a[3];
}

fn attachmentArrowsFromLabels(ctx: *Ctx) void {
    const objects = ctx.rows(.object);
    const records = ctx.heapRecords();
    const refs = ctx.rows(.reference);
    for (refs) |r| {
        if (r.kind != attachment_ref or r.owner == .none or r.target == .none) continue;
        const label = r.owner.at(objects);
        const arrow = r.target.at(objects);
        if (label.heap != .diagram or arrow.class_code != attachment_arrow_class or !label.has_bounds.set) continue;
        const target = for (refs) |x| {
            if (x.kind == attached_object_ref and x.owner == r.target) break x.target;
        } else continue;
        if (target == .none or !target.at(objects).has_bounds.set) continue;
        const stored = storedBounds(ctx, records, arrow) orelse continue;
        const at: [4]i32 = .{ label.left + stored[1], label.top + stored[0], label.left + stored[3], label.top + stored[2] };
        if (!touches(at, label) or !touches(at, target.at(objects))) ctx.fail(.object, r.target, "at {d},{d},{d},{d} from its label {d} touches not both it and {d}", .{ at[0], at[1], at[2], at[3], r.owner, target });
        ctx.count(1, 1);
    }
}

fn indexingSplitsNets(ctx: *Ctx) void {
    const t = ctx.rows(.terminal);
    const w = ctx.rows(.wire);
    var indexing: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    defer indexing.deinit(ctx.worker.gpa);
    for (t, 0..) |a, i| {
        if (a.flags.auto_index and a.wire != .none and a.border != .none) indexing.put(ctx.worker.gpa, law.num(a.border), @intCast(i)) catch law.oom();
    }
    for (t, 0..) |b, k| {
        if (b.border == .none or b.wire == .none) continue;
        const i = indexing.get(law.num(b.border)) orelse continue;
        const a = t[i];
        if (b.wire != a.wire and a.wire.at(w).net == b.wire.at(w).net) ctx.fail(.terminal, k, "on the border of indexing terminal {d}, in the net of its wire", .{i});
    }
}

const by_name_class = 0x63;
const by_name_unbundle = 0x10000;

fn byNameDirections(ctx: *Ctx) void {
    const objects = ctx.rows(.object);
    const terminals = ctx.rows(.terminal);
    for (ctx.rows(.node)) |n| {
        const o = n.object.at(objects);
        if (o.class_code != by_name_class) continue;
        var sources: u32 = 0;
        var sinks: u32 = 0;
        for (n.terminals.of(terminals)) |t| switch (t.direction) {
            .source => sources += 1,
            .sink => sinks += 1,
            else => {},
        };
        const set = @as(u32, @bitCast(o.flags)) & by_name_unbundle != 0;
        const fits = if (set) sinks == 1 else sources == 1 and sinks + 1 == n.terminals.count;
        ctx.count(@as(u64, @intFromBool(set)) * 2 + @intFromBool(fits), 1);
    }
}

fn structureFramesOwned(ctx: *Ctx) void {
    const f = ctx.rows(.frame);
    var owned: usize = 0;
    for (ctx.rows(.structure), 0..) |s, i| {
        owned += s.frames.count;
        for (s.frames.of(f), 0..) |x, k| {
            if (!x.structure.is(i) or x.index != k) ctx.fail(.frame, s.frames.nth(k), "structure {d} index {d} in the run of structure {d} at {d}", .{ x.structure, x.index, i, k });
        }
        if (s.shown != .none and !s.frames.has(s.shown)) ctx.fail(.structure, i, "shows frame {d}, not one of its own", .{s.shown});
        if (s.default_frame != .none and !s.frames.has(s.default_frame)) ctx.fail(.structure, i, "defaults to frame {d}, not one of its own", .{s.default_frame});
    }
    var top: usize = 0;
    for (f) |x| top += @intFromBool(x.structure == .none);
    if (owned + top != f.len) ctx.fail(.frame, law.none, "{d} frames, {d} owned by structures and {d} top frames", .{ f.len, owned, top });
}

fn topFramesAreDiagrams(ctx: *Ctx) void {
    const f = ctx.rows(.frame);
    const o = ctx.rows(.object);
    var roots: usize = 0;
    var tops: usize = 0;
    for (o) |x| roots += @intFromBool(x.parent == .none and x.heap == .diagram);
    for (f, 0..) |x, i| {
        if (x.structure != .none) continue;
        tops += 1;
        const obj = x.object.at(o);
        const p = obj.parent;
        if (obj.role != .frame or p == .none or p.at(o).parent != .none or p.at(o).heap != .diagram) ctx.fail(.frame, i, "a top frame on object {d}, not a frame whose parent is a diagram root", .{x.object});
    }
    if (tops != roots) ctx.fail(.frame, law.none, "{d} top frames for {d} diagram roots", .{ tops, roots });
}

fn caseFramesReachable(ctx: *Ctx) void {
    const f = ctx.rows(.frame);
    for (ctx.rows(.structure), 0..) |s, i| {
        if (s.kind != .case) continue;
        const frames = s.frames.of(f);
        var ranged = false;
        for (frames) |x| ranged = ranged or x.ranges.count != 0;
        if (!ranged) continue;
        for (frames, 0..) |x, k| {
            const at = s.frames.nth(k);
            if (x.ranges.count == 0 and at != s.default_frame) ctx.fail(.frame, at, "frame {d} of case structure {d} has no selector value and is not the default", .{ k, i });
        }
    }
}

fn caseRangeCountsStated(ctx: *Ctx) void {
    _ = ctx.rows(.attribute);
    const f = ctx.rows(.frame);
    const o = ctx.rows(.object);
    const records = ctx.rows(.record);
    for (ctx.rows(.structure), 0..) |s, i| {
        if (s.kind != .case) continue;
        var ranges: u32 = 0;
        for (s.frames.of(f)) |x| ranges += x.ranges.count;
        if (ranges == 0) continue;
        var it = law.ownRecords(records, s.object.at(o));
        while (it.next()) |k| {
            if (!law.isAttribute(records[k], law.named.select_count)) continue;
            if (records[k].value != ranges) ctx.fail(.structure, i, "selectNRightType says {d}, its frames hold {d} ranges", .{ records[k].value, ranges });
            break;
        }
    }
}

fn nodeKindsLink(ctx: *Ctx) void {
    const nodes = ctx.rows(.node);
    const s = ctx.rows(.structure);
    const k = ctx.rows(.constant);
    const controls = ctx.rows(.control);
    const t = ctx.rows(.terminal);
    for (nodes, 0..) |d, i| {
        const at: u32 = @intCast(i);
        switch (d.whatCase()) {
            .structure => |w| if (if (w.get(s)) |x| x.object != d.object else true) ctx.fail(.node, at, "structure {d} is not its object", .{w}),
            .constant => |w| if (if (w.get(k)) |x| x.object != d.object else true) ctx.fail(.node, at, "constant {d} is not its object", .{w}),
            .panel_terminal => |w| if (w != .none and if (w.get(controls)) |x| !x.diagram_terminal.is(i) else true) ctx.fail(.node, at, "control {d} does not name it back", .{w}),
            .border => |w| if (w == .none) {
                for (t, 0..) |x, ti| if (x.border == d.object) {
                    ctx.fail(.node, at, "a border node that names no terminal, though terminal {d} lies on it", .{ti});
                    break;
                };
            } else if (if (w.get(t)) |x| x.border == .none else true) ctx.fail(.node, at, "terminal {d} is on no border", .{w}),
            else => {},
        }
    }
    for (controls, 0..) |x, i| {
        const n = x.diagram_terminal;
        if (n != .none and (n.at(nodes).kind != .panel_terminal or n.at(nodes).what != i)) ctx.fail(.control, i, "node {d} does not name it back", .{n});
    }
}

fn nodeKinds(ctx: *Ctx) void {
    for (ctx.rows(.node)) |d| ctx.count(d.kind, 1);
}

const class_static_vi_reference = 0x32;
const class_property_node = 0x8c;
const class_polymorphic_vi_call = 0xc5;
const class_strict_static_vi_reference = 0x103;
const class_method_call = 0x104;
const class_method_call_alt = 0x124;

fn calleeKind(class: u32, kind: u32) bool {
    if (kind == law.fourcc("IUVI")) return true;
    return switch (class) {
        class_polymorphic_vi_call => kind == law.fourcc("PUPV"),
        class_strict_static_vi_reference => kind == law.fourcc("SVVI"),
        class_method_call, class_method_call_alt => kind == law.fourcc("DyOM"),
        else => false,
    };
}

fn subViCallsLinkTheirKind(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    const links = ctx.rows(.link);
    const own = ctx.bytes(ctx.rows(.summary)[0].name);
    for (ctx.rows(.node), 0..) |d, i| {
        const obj = d.object.at(o);
        if (obj.heap != .diagram) continue;
        if (obj.class_code == class_property_node and d.kind != .other) ctx.fail(.node, i, "a property node of kind {d}", .{d.kind});
        const link = switch (d.whatCase()) {
            .sub_vi => |l| l.get(links) orelse continue,
            else => continue,
        };
        ctx.count(link.kind, 1);
        const label = std.mem.trim(u8, ctx.bytes(obj.label), &std.ascii.whitespace);
        if (!calleeKind(obj.class_code, link.kind)) ctx.fail(.node, i, "class {x} calls a link of kind {x}", .{ obj.class_code, link.kind });
        if ((obj.class_code == class_static_vi_reference or obj.class_code == class_strict_static_vi_reference) and std.ascii.eqlIgnoreCase(label, own)) ctx.fail(.node, i, "a static reference to its own file names link {d}", .{d.what});
    }
}

fn endHolds(e: law.types.WireEnd, p: [2]i32) bool {
    const r: [4]i32 = if (e.has.meets) .{ e.meets_left, e.meets_top, e.meets_right, e.meets_bottom } else if (e.has.anchor) .{ e.anchor_left, e.anchor_top, e.anchor_right, e.anchor_bottom } else return false;
    return p[0] >= r[0] and p[0] <= r[2] and p[1] >= r[1] and p[1] <= r[3];
}

fn points(g: law.types.WireSegment) [2][2]i32 {
    return .{ .{ g.from_x, g.from_y }, .{ g.to_x, g.to_y } };
}

fn leafEndsPlaced(ctx: *Ctx) void {
    const ends = ctx.rows(.wire_end);
    const segs = ctx.rows(.wire_segment);
    const gpa = ctx.worker.gpa;
    var leaves: std.AutoArrayHashMapUnmanaged([2]i32, u32) = .empty;
    defer leaves.deinit(gpa);
    for (ctx.rows(.wire)) |w| {
        if (w.ends.count < 3 or w.segments.count == 0) continue;
        leaves.clearRetainingCapacity();
        for (w.segments.of(segs)) |g| {
            for (points(g)) |p| {
                const entry = leaves.getOrPut(gpa, p) catch law.oom();
                entry.value_ptr.* = if (entry.found_existing) entry.value_ptr.* + 1 else 1;
            }
        }
        const own = w.ends.of(ends);
        for (own) |e| {
            if (e.segment == .none) continue;
            const g = e.segment.at(segs);
            if (leaves.getPtr(points(g)[if (e.segment_point == 0) 0 else 1])) |n| n.* = 0;
        }
        for (own, law.num(w.ends.first)..) |e, i| {
            if (e.placed != .none) continue;
            var held: u32 = 0;
            var shared = false;
            for (leaves.keys(), leaves.values()) |p, n| {
                if (n != 1 or !endHolds(e, p)) continue;
                held += 1;
                for (own) |o| shared = shared or (o.placed == .none and !std.meta.eql(o, e) and endHolds(o, p));
            }
            if (held == 1 and !shared) ctx.fail(.wire_end, i, "is placed nowhere while one free leaf of its wire lies on it alone", .{});
        }
    }
}

fn structureKinds(ctx: *Ctx) void {
    for (ctx.rows(.structure)) |s| ctx.count(s.kind, 1);
}

fn terminalRoles(ctx: *Ctx) void {
    for (ctx.rows(.terminal)) |t| ctx.count(t.role, 1);
}

const Use = struct { oid: u32, link: u32 };

fn lessUse(_: void, x: Use, y: Use) bool {
    return x.oid < y.oid;
}

fn subViLinksByUse(ctx: *Ctx) void {
    const gpa = ctx.worker.gpa;
    const sections = ctx.rows(.section);
    const links = ctx.rows(.link);
    const parts = ctx.rows(.link_part);
    const words = ctx.rows(.word);
    const objects = ctx.rows(.object);
    var uses: std.ArrayList(Use) = .empty;
    defer uses.deinit(gpa);
    for (ctx.rows(.link_list)) |l| {
        if (l.section.at(sections).tag != law.fourcc("LIbd")) continue;
        for (0..l.links.count) |k| {
            const row: u32 = @backingInt(l.links.nth(k));
            for (links[row].parts.of(parts)) |p| {
                if (p.kind != .words or (p.slot != .offsets and p.slot != .legacy_offsets and p.slot != .heap_api_offsets)) continue;
                for (words[p.value..][0..p.extent]) |w| uses.append(gpa, .{ .oid = w.value, .link = row }) catch law.oom();
            }
        }
    }
    std.mem.sort(Use, uses.items, {}, lessUse);
    for (ctx.rows(.node), 0..) |n, i| {
        if (n.kind != .sub_vi) continue;
        if (n.what == law.none) {
            ctx.count(0, 1);
            continue;
        }
        const o = n.object.index().?;
        var named = false;
        var used = false;
        for (objects[o..objects[o].end]) |d| {
            for (uses.items) |u| {
                if (u.oid != d.oid) continue;
                used = true;
                named = named or u.link == n.what;
            }
        }
        if (used and !named) ctx.fail(.node, i, "link {d} is named by its label while other links list its oids", .{n.what});
        ctx.count(@as(u32, if (named) 1 else 2), 1);
    }
}

fn nodesInsideStructures(ctx: *Ctx) void {
    const summary = ctx.rows(.summary)[0];
    if (summary.version == .none) return;
    const era: u32 = if (summary.major * 10 + summary.minor >= 86) 2 else 0;
    const objects = ctx.rows(.object);
    const frames = ctx.rows(.frame);
    const structures = ctx.rows(.structure);
    for (ctx.rows(.node)) |n| {
        const f = n.frame.get(frames) orelse continue;
        const s = (f.structure.get(structures) orelse continue).object.at(objects);
        const o = n.object.at(objects);
        if (!o.has_bounds.set or !s.has_bounds.set) continue;
        const inside = o.left >= s.left and o.top >= s.top and o.right <= s.right and o.bottom <= s.bottom;
        ctx.count(era + @intFromBool(inside), 1);
    }
}

fn terminalDirections(ctx: *Ctx) void {
    for (ctx.rows(.terminal)) |t| ctx.count(t.direction, 1);
}

fn sourcesOfWires(ctx: *Ctx) void {
    const terminals = ctx.rows(.terminal);
    const ends = ctx.rows(.wire_end);
    for (ctx.rows(.wire), 0..) |w, i| {
        var sources: u32 = 0;
        for (w.ends.of(ends)) |e| {
            const t = e.terminal.get(terminals) orelse continue;
            sources += @intFromBool(t.direction == .source);
        }
        const source = w.source.get(ends);
        if (sources > 1 or (source == null) != (sources == 0)) ctx.fail(.wire, i, "{d} source ends, source end {?d}", .{ sources, w.source.index() });
        if (source) |e| if (e.terminal.get(terminals)) |t| if (t.direction != .source) ctx.fail(.wire, i, "its source end is not a source", .{});
    }
}

fn constantKinds(ctx: *Ctx) void {
    for (ctx.rows(.constant)) |k| ctx.count(k.kind, 1);
}

const path_code = 0x32;
const path_magic = "PTH0";
const path_head = 8;

fn typedPathConstants(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    const views = ctx.rows(.type_view);
    for (ctx.rows(.constant), 0..) |k, i| {
        if (!k.by_type.set or law.num(k.type) >= views.len) continue;
        const code = views[law.num(k.type)].resolved.at(types).code;
        const is_path = code == path_code;
        if (k.kind == .path and !is_path) ctx.fail(.constant, i, "a path read by a type of code 0x{x}", .{code});
        if (!is_path) continue;
        if (k.kind != .path) {
            ctx.fail(.constant, i, "a constant of a path type read as kind {d}", .{k.kind});
            continue;
        }
        const raw = ctx.bytes(k.raw);
        if (raw.len < path_head or !std.mem.eql(u8, raw[0..path_magic.len], path_magic) or k.text.at != k.raw.at + path_head or k.text.len != k.raw.len - path_head) ctx.fail(.constant, i, "its text is not the body of its flattened path", .{});
        ctx.count(0, 1);
    }
}

fn constantBooleansBinary(ctx: *Ctx) void {
    for (ctx.rows(.constant), 0..) |k, i| {
        if (k.kind == .boolean and k.integer != 0 and k.integer != 1) ctx.fail(.constant, i, "a boolean of {d}", .{k.integer});
    }
}

fn constantElementsOwned(ctx: *Ctx) void {
    const k = ctx.rows(.constant);
    const words = ctx.rows(.derived_word);
    const views = ctx.rows(.type_view);
    const members = ctx.rows(.type_member);
    const objects = ctx.rows(.object);
    for (k, 0..) |x, i| {
        const at: u32 = @intCast(i);
        switch (x.kind) {
            .array => {
                var product: u64 = if (x.dims.count != 0) 1 else 0;
                for (x.dims.of(words)) |w| product *= w.value;
                if (x.integer < 0 or @as(u64, @intCast(x.integer)) != product) ctx.fail(.constant, at, "an element count of {d} for dimensions whose product is {d}", .{ x.integer, product });
                const rowless = product > c.LW_CONSTANT_ELEMENT_ROWS_MAX and elementSize(ctx, x.type) != null;
                if (x.elements.count != (if (rowless) 0 else product)) ctx.fail(.constant, at, "{d} elements for dimensions whose product is {d}", .{ x.elements.count, product });
                const element: law.types.TypeRow = if (law.num(x.type) < views.len) law.viewOf(views, x.type).element else .none;
                for (x.elements.of(k), 0..) |e, j| {
                    if (e.type != element) ctx.fail(.constant, x.elements.nth(j), "an element of {d} of type {d}, not its element type {d}", .{ i, e.type, element });
                }
            },
            .cluster => {
                if (x.dims.count != 0) ctx.fail(.constant, at, "a cluster with {d} dimensions", .{x.dims.count});
                if (law.num(x.type) >= views.len) {
                    ctx.fail(.constant, at, "a cluster of no type", .{});
                    continue;
                }
                const v = law.viewOf(views, x.type);
                if (v.members.count != x.elements.count) {
                    ctx.fail(.constant, at, "{d} members for a type of {d}", .{ x.elements.count, v.members.count });
                    continue;
                }
                for (x.elements.of(k), v.members.of(members), 0..) |e, m, j| {
                    if (e.type != m.type) ctx.fail(.constant, x.elements.nth(j), "member {d} of {d} of type {d}, not {d}", .{ j, i, e.type, m.type });
                    if (e.object == .none) continue;
                    if (x.object == .none or e.object.at(objects).type != e.type) ctx.fail(.constant, x.elements.nth(j), "member {d} of {d} stands for object {d}, of type {d}", .{ j, i, e.object, e.object.at(objects).type });
                    ctx.count(1, 1);
                }
            },
            else => {
                if (x.elements.count != 0 or x.dims.count != 0) ctx.fail(.constant, at, "kind {d} with {d} elements and {d} dimensions", .{ x.kind, x.elements.count, x.dims.count });
                continue;
            },
        }
        for (x.elements.of(k), 0..) |e, j| {
            if (e.object != .none and x.kind != .cluster) ctx.fail(.constant, x.elements.nth(j), "an element of {d} with object {d}", .{ i, e.object });
            if (!e.by_type.set) ctx.fail(.constant, x.elements.nth(j), "an element of {d} not read by its type", .{i});
        }
    }
}

const word_len = 4;
const timestamp_len = 16;
const boolean_len = 1;
const zero_pad = 1;

const max_depth = 64;

const NumberCode = enum(u8) { i8 = 0x01, i16 = 0x02, i32 = 0x03, i64 = 0x04, u8 = 0x05, u16 = 0x06, u32 = 0x07, u64 = 0x08, sgl = 0x09, dbl = 0x0a, ext = 0x0b, enum_u8 = 0x15, enum_u16 = 0x16, enum_u32 = 0x17, unit_sgl = 0x19, unit_dbl = 0x1a, _ };

fn numberSize(code: u8) ?u64 {
    return switch (@as(NumberCode, @fromBackingInt(@intCast(code)))) {
        .i8, .u8, .enum_u8 => 1,
        .i16, .u16, .enum_u16 => 2,
        .i32, .u32, .enum_u32, .sgl, .unit_sgl => 4,
        .i64, .u64, .dbl, .unit_dbl => 8,
        .ext => 16,
        _ => null,
    };
}

const boolean_code = 0x21;

fn elementSize(ctx: *Ctx, array_type: law.types.TypeRow) ?u64 {
    const types = ctx.rows(.type);
    const views = ctx.rows(.type_view);
    if (law.num(array_type) >= views.len) return null;
    const element = law.viewOf(views, array_type).element;
    if (law.num(element) >= views.len) return null;
    const code = law.viewOf(views, element).resolved.at(types).code;
    return if (code == boolean_code) boolean_len else numberSize(code);
}

fn valueLen(ctx: *Ctx, k: anytype, x: anytype, depth: u32) ?u64 {
    if (depth > max_depth) return null;
    const types = ctx.rows(.type);
    const views = ctx.rows(.type_view);
    switch (x.kind) {
        .integer, .float => return numberSize(law.viewOf(views, x.type).resolved.at(types).code),
        .boolean => return boolean_len,
        .text => return if (x.text.at == x.raw.at + word_len) word_len + @as(u64, x.text.len) else null,
        .path => return if (x.text.at == x.raw.at + path_head) path_head + @as(u64, x.text.len) else null,
        .timestamp => return timestamp_len,
        .refnum => return word_len,
        .array, .cluster => {
            var at: u64 = x.raw.at + @as(u64, word_len) * x.dims.count;
            if (x.kind == .array and x.elements.count == 0 and x.integer != 0) return @as(u64, word_len) * x.dims.count + @as(u64, @intCast(x.integer)) * (elementSize(ctx, x.type) orelse return null);
            for (x.elements.of(k)) |e| {
                if (e.raw.at != at) return null;
                const n = valueLen(ctx, k, e, depth + 1) orelse return null;
                if (n != e.raw.len) return null;
                at += n;
            }
            return at - x.raw.at;
        },
        else => return null,
    }
}

fn arrayElementsInRaw(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    const views = ctx.rows(.type_view);
    for (ctx.rows(.constant), 0..) |x, i| {
        if (x.kind != .array or x.elements.count != 0 or x.integer == 0) continue;
        const size = elementSize(ctx, x.type) orelse {
            ctx.fail(.constant, i, "{d} elements of no fixed size and no rows", .{x.integer});
            continue;
        };
        const n = @as(u64, word_len) * x.dims.count + @as(u64, @intCast(x.integer)) * size;
        if (x.raw.len != n) ctx.fail(.constant, i, "{d} bytes hold {d} elements of {d} bytes", .{ x.raw.len, x.integer, size });
        ctx.count(law.viewOf(views, law.viewOf(views, x.type).element).resolved.at(types).code, 1);
    }
}

fn typedConstantsNotGuessed(ctx: *Ctx) void {
    for (ctx.rows(.constant), 0..) |x, i| {
        if (x.type != .none and !x.by_type.set and x.kind != .undecoded) ctx.fail(.constant, i, "a constant of type {d} not read by it, of kind {d}", .{ x.type, x.kind });
    }
}

fn constantRawIsValue(ctx: *Ctx) void {
    const k = ctx.rows(.constant);
    for (k, 0..) |x, i| {
        if (!x.by_type.set or x.raw.len == 0 or x.kind == .undecoded or x.object == .none) continue;
        const n = valueLen(ctx, k, x, 0) orelse {
            ctx.fail(.constant, i, "its parts do not lie end to end in its {d} bytes", .{x.raw.len});
            continue;
        };
        if (n == x.raw.len) continue;
        const raw = ctx.bytes(x.raw);
        if (n + zero_pad == raw.len and std.mem.allEqual(u8, raw, 0)) {
            ctx.count(x.kind, 1);
            continue;
        }
        ctx.fail(.constant, i, "{d} bytes hold a value of {d}", .{ raw.len, n });
    }
}

const seconds_1970: i64 = 2082844800;
const seconds_2100: i64 = 6255590400;

fn constantTimestampsDated(ctx: *Ctx) void {
    for (ctx.rows(.constant), 0..) |x, i| {
        if (x.kind != .timestamp) continue;
        if (x.integer == 0 and x.fraction == 0) {
            ctx.count(0, 1);
            continue;
        }
        ctx.count(1, 1);
        if (x.integer < seconds_1970 or x.integer >= seconds_2100) ctx.fail(.constant, i, "{d} s after 1904", .{x.integer});
    }
}

const path_count_at = 2;
const path_body_head = 4;

fn constantPathParts(ctx: *Ctx) void {
    const texts = ctx.rows(.derived_text);
    for (ctx.rows(.constant), 0..) |x, i| {
        const at: u32 = @intCast(i);
        if (x.kind != .path) {
            if (x.parts.count != 0) ctx.fail(.constant, at, "kind {d} with {d} parts", .{ x.kind, x.parts.count });
            continue;
        }
        const body = ctx.bytes(x.text);
        if (body.len < path_body_head) {
            ctx.fail(.constant, at, "a path body of {d} bytes", .{body.len});
            continue;
        }
        const count = std.mem.readInt(u16, body[path_count_at..][0..2], .big);
        const base = std.mem.readInt(u16, body[0..2], .big);
        const want: u32 = if (base < c.LW_PATH_OTHER) base else c.LW_PATH_OTHER;
        if (law.num(x.path_base) != want) ctx.fail(.constant, at, "base {d}, its body says {d}", .{ x.path_base, base });
        if (x.parts.count != count) ctx.fail(.constant, at, "{d} parts, its body says {d}", .{ x.parts.count, count });
        var next: u64 = x.text.at + path_body_head;
        for (x.parts.of(texts), 0..) |t, j| {
            if (t.text.at != next + 1) ctx.fail(.constant, at, "part {d} at {d}, not {d}", .{ j, t.text.at, next + 1 });
            next = t.text.at + @as(u64, t.text.len);
        }
        if (next != x.text.at + @as(u64, x.text.len)) ctx.fail(.constant, at, "its parts end at {d}, its body at {d}", .{ next, x.text.at + x.text.len });
        ctx.count(x.path_base, 1);
    }
}

fn drawRowsGrouped(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    const done = ctx.worker.gpa.alloc(bool, o.len) catch law.oom();
    defer ctx.worker.gpa.free(done);
    @memset(done, false);
    var root: law.types.ObjectRow = .none;
    var panels = false;
    for (ctx.rows(.draw), 0..) |d, i| {
        var r = d.object;
        while (r.at(o).parent != .none) r = r.at(o).parent;
        if (r == root) continue;
        if (root != .none) done[law.num(root)] = true;
        if (done[law.num(r)]) ctx.fail(.draw, i, "the diagram or panel of root {d} resumes", .{r});
        if (r.at(o).heap == .panel) panels = true;
        if (panels and r.at(o).heap == .diagram) ctx.fail(.draw, i, "a diagram after a panel", .{});
        root = r;
    }
}

fn drawRowsSayWhat(ctx: *Ctx) void {
    const wires = ctx.rows(.wire);
    for (ctx.rows(.draw), 0..) |d, i| {
        const at: u32 = @intCast(i);
        const signal = if (d.wire.get(wires)) |w| w.object == d.object else false;
        if (signal and (d.left | d.top | d.right | d.bottom) != 0) ctx.fail(.draw, at, "the signal of wire {d} drawn with a rect", .{d.wire});
        if ((d.wire != .none) != (d.flags.wire_terminal or signal)) ctx.fail(.draw, at, "flags 0x{x} and wire {d}", .{ law.tallyKey(d.flags), d.wire });
        if (d.glyph != law.none and !d.flags.glyph) ctx.fail(.draw, at, "flags 0x{x} and glyph {d}", .{ law.tallyKey(d.flags), d.glyph });
        if (d.target != .none and d.part != .arrow) ctx.fail(.draw, at, "part {d} with a target", .{d.part});
    }
}

fn selectorStripsOnStructures(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    for (ctx.rows(.draw), 0..) |d, i| {
        if (d.part != .strip) continue;
        const p = d.object.at(o).parent;
        if (p == .none or p.at(o).role != .structure) ctx.fail(.draw, i, "a strip of object {d}, which no structure holds", .{d.object});
    }
}

fn linkPathsNameLinks(ctx: *Ctx) void {
    const links = ctx.rows(.link);
    const parts = ctx.rows(.link_part);
    const paths = ctx.rows(.link_path);
    var at: usize = 0;
    for (links, 0..) |l, k| {
        for (l.parts.of(parts), law.num(l.parts.first)..) |part, p| {
            if (part.kind != .path) continue;
            if (at >= paths.len or !paths[at].link.is(k) or !paths[at].part.is(p)) {
                ctx.fail(.link, k, "path part {d} has no link path row in its place", .{p});
                return;
            }
            at += 1;
        }
    }
    if (at != paths.len) ctx.fail(.link_path, at, "{d} rows for {d} path parts", .{ paths.len, at });
}

fn linkNamesNameLinks(ctx: *Ctx) void {
    const links = ctx.rows(.link);
    const parts = ctx.rows(.link_part);
    const names = ctx.rows(.link_name);
    if (names.len != links.len) ctx.fail(.link_name, law.none, "{d} rows for {d} links", .{ names.len, links.len });
    for (names[0..@min(names.len, links.len)], links[0..@min(names.len, links.len)], 0..) |n, l, k| {
        if (!n.link.is(k)) ctx.fail(.link_name, k, "names link {d}", .{n.link});
        var first: u32 = 0;
        var count: u32 = 0;
        for (l.parts.of(parts)) |part| {
            if (part.kind != .name) continue;
            first = part.value;
            count = part.extent;
            break;
        }
        if (n.texts.count != count or (count != 0 and !n.texts.first.is(first))) ctx.fail(.link_name, k, "texts {d}+{d}, its first name part {d}+{d}", .{ n.texts.first, n.texts.count, first, count });
    }
}

const basic_snippet = "/rcpacini__LabVIEW-VI-Snippet/Examples/Snippets/basic.png";

const Run = struct { from: [2]i32, to: [2]i32 };

const basic_segments = [_]Run{
    .{ .from = .{ 74, 9 }, .to = .{ 102, 9 } },
    .{ .from = .{ 102, 9 }, .to = .{ 102, 21 } },
    .{ .from = .{ 102, 21 }, .to = .{ 106, 21 } },
    .{ .from = .{ 74, 43 }, .to = .{ 102, 43 } },
    .{ .from = .{ 102, 43 }, .to = .{ 102, 31 } },
    .{ .from = .{ 102, 31 }, .to = .{ 106, 31 } },
    .{ .from = .{ 122, 26 }, .to = .{ 159, 26 } },
};

fn basicSnippetRoutes(ctx: *Ctx) void {
    if (!std.mem.endsWith(u8, ctx.path, basic_snippet)) return;
    ctx.count(0, 1);
    const g = ctx.rows(.wire_segment);
    if (g.len != basic_segments.len) ctx.fail(.wire_segment, law.none, "{d} segments, not {d}", .{ g.len, basic_segments.len });
    for (g[0..@min(g.len, basic_segments.len)], basic_segments[0..@min(g.len, basic_segments.len)], 0..) |have, want, i| {
        const h = points(have);
        if (!std.meta.eql(h[0], want.from) or !std.meta.eql(h[1], want.to)) ctx.fail(.wire_segment, i, "runs {d},{d} to {d},{d}, not {d},{d} to {d},{d}", .{ h[0][0], h[0][1], h[1][0], h[1][1], want.from[0], want.from[1], want.to[0], want.to[1] });
    }
}

fn basicSnippetRoutesFinish(ctx: *Ctx) void {
    if (law.pinned_run and ctx.state.tallies.count() == 0) ctx.fail(.wire_segment, law.none, "the corpus has no file ending {s}", .{basic_snippet});
    ctx.state.tallies.clearRetainingCapacity();
}

fn shownLabel(ctx: *Ctx, o: law.Rows(.object), hidden: []const bool, r: law.types.ObjectRow) ?u32 {
    var it = law.children(law.types.Object, o, law.num(r));
    while (it.next()) |k| {
        if (o[k].heap != .diagram or o[k].class_code != law.named.text_label_class) continue;
        if (std.mem.trim(u8, ctx.bytes(o[k].label), &std.ascii.whitespace).len == 0 and o[k].short_text == 0) continue;
        return if (hidden[k]) null else k;
    }
    return null;
}

fn underConstant(o: law.Rows(.object), r: law.types.ObjectRow) bool {
    var p = r.at(o).parent;
    while (p != .none) : (p = p.at(o).parent) {
        if (p.at(o).heap == .diagram and p.at(o).class_code == law.named.constant_class) return true;
    }
    return false;
}

fn bounds(x: law.types.Object) [4]i32 {
    return .{ x.left, x.top, x.right, x.bottom };
}

fn constantBodiesBesideLabels(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    const hidden = ctx.worker.gpa.alloc(bool, o.len) catch law.oom();
    defer ctx.worker.gpa.free(hidden);
    @memset(hidden, false);
    for (ctx.rows(.label)) |l| {
        if (l.flags.hidden) hidden[law.num(l.object)] = true;
    }
    for (ctx.rows(.draw), 0..) |d, i| {
        if (d.part != .whole or d.flags.shell_wrap or d.flags.glyph or d.flags.wire_terminal or !d.object.at(o).has_bounds.set or !underConstant(o, d.object)) continue;
        const b = bounds(d.object.at(o));
        const l = bounds(o[shownLabel(ctx, o, hidden, d.object) orelse continue]);
        if (l[0] < b[0] or l[1] < b[1] or l[2] > b[2] or l[3] > b[3]) continue;
        ctx.count(0, 1);
        const r = [4]i32{ d.left, d.top, d.right, d.bottom };
        const hull = [4]i32{ @min(r[0], l[0]), @min(r[1], l[1]), @max(r[2], l[2]), @max(r[3], l[3]) };
        if (!std.meta.eql(hull, b)) ctx.fail(.draw, i, "drawn at {d},{d},{d},{d} with its label at {d},{d},{d},{d}, which together span {d},{d},{d},{d}, not its bounds {d},{d},{d},{d}", .{ r[0], r[1], r[2], r[3], l[0], l[1], l[2], l[3], hull[0], hull[1], hull[2], hull[3], b[0], b[1], b[2], b[3] });
    }
}

pub const laws = [_]law.Law{
    .{ .name = "xnodes_drawn_from_images", .statement = "every XNode of a diagram is a node of kind XNode whose `what` is the image of the DSIM section its imageResID attribute names, and no other object is; the XNodes by whether that image exists equal the pinned table", .needs = &.{ .object, .node }, .reads = &.{ .record, .section, .image, .class, .attribute }, .check = xnodesDrawnFromImages, .key = .named, .key_name = xnodeImageName, .pins = &.{
        .{ .key = "image", .count = 133 },
    } },
    .{ .name = "node_terminals_owned", .statement = "the terminals are the nodes' runs back to back, each naming its node and its place", .needs = &.{ .node, .terminal }, .check = nodeTerminalsOwned },
    .{ .name = "wire_ends_owned", .statement = "every wire end names its wire, an object of its oid and a terminal of a node on that object, and a wire's source is one of its ends", .needs = &.{ .wire, .wire_end, .terminal, .object }, .check = wireEndsOwned },
    .{ .name = "wire_segments_placed", .statement = "a wire with no route has no segments and a stubbed wire has some, every segment is horizontal or vertical, and an end's drawn point is a segment of its own wire, which every placed end has", .needs = &.{ .wire, .wire_end, .wire_segment }, .check = wireSegmentsPlaced },
    .{ .name = "constant_bodies_beside_labels", .statement = "an object under a constant whose shown label lies inside its bounds is drawn at a rectangle that with that label spans exactly those bounds; the number of such objects equals the pinned count", .needs = &.{ .object, .label, .draw }, .check = constantBodiesBesideLabels, .key = .hex, .pins = &.{
        .{ .key = "0x0", .count = 5350 },
    } },
    .{ .name = "wire_fidelities", .statement = "the number of wires of each route fidelity equals the pinned table", .needs = &.{.wire}, .check = wireFidelities, .key = .enumeration, .key_enum = "lw_route_fidelity", .pins = &.{
        .{ .key = "route_none", .count = 23033 },
        .{ .key = "route_walked", .count = 176357 },
        .{ .key = "route_closed", .count = 277971 },
        .{ .key = "route_stub", .count = 3900 },
    } },
    .{ .name = "wire_end_placements", .statement = "the number of wire ends of each placement equals the pinned table", .needs = &.{.wire_end}, .check = wireEndPlacements, .key = .enumeration, .key_enum = "lw_end_placement", .pins = &.{
        .{ .key = "end_none", .count = 58061 },
        .{ .key = "end_route", .count = 768022 },
        .{ .key = "end_face", .count = 142135 },
        .{ .key = "end_centre", .count = 32445 },
        .{ .key = "end_closing", .count = 2645 },
        .{ .key = "end_stub_straight", .count = 8954 },
        .{ .key = "end_stub_bent", .count = 1624 },
    } },
    .{ .name = "wire_type_codes", .statement = "the number of wires recording each type code equals the pinned table", .needs = &.{.wire}, .check = wireTypeCodes, .key = .hex, .pins = &.{
        .{ .key = "0x0", .count = 23 },
        .{ .key = "0x1", .count = 219 },
        .{ .key = "0x2", .count = 10467 },
        .{ .key = "0x3", .count = 39714 },
        .{ .key = "0x4", .count = 592 },
        .{ .key = "0x5", .count = 4647 },
        .{ .key = "0x6", .count = 10393 },
        .{ .key = "0x7", .count = 14978 },
        .{ .key = "0x8", .count = 3643 },
        .{ .key = "0x9", .count = 493 },
        .{ .key = "0xa", .count = 12419 },
        .{ .key = "0xb", .count = 312 },
        .{ .key = "0xc", .count = 16 },
        .{ .key = "0xd", .count = 118 },
        .{ .key = "0xe", .count = 3 },
        .{ .key = "0x21", .count = 43673 },
        .{ .key = "0x30", .count = 93536 },
        .{ .key = "0x32", .count = 15390 },
        .{ .key = "0x33", .count = 931 },
        .{ .key = "0x37", .count = 1844 },
        .{ .key = "0x50", .count = 138400 },
        .{ .key = "0x51", .count = 10326 },
        .{ .key = "0x53", .count = 4350 },
        .{ .key = "0x54", .count = 1438 },
        .{ .key = "0x5f", .count = 29 },
        .{ .key = "0x70", .count = 66142 },
        .{ .key = "0x71", .count = 6119 },
        .{ .key = "0x73", .count = 59 },
        .{ .key = "0x74", .count = 262 },
        .{ .key = "0xff", .count = 703 },
    } },
    .{ .name = "wire_depth_in_range", .statement = "every wire that records its type code records a depth from 1 to 6", .expect = .{ .documents = 2, .violations = 2, .reason = "two DCAF editor VIs each carry a wire whose lastSignalKind gives depth 7" }, .needs = &.{.wire}, .check = wireDepthInRange },
    .{ .name = "terminal_types_read_wire_codes", .statement = "the ends of wires that record a type code, whose terminal has a type, by whether that type is the terminal object's own or its part's and whether it resolves to the code the wire records (an array when it records dimensions), equal the pinned table", .needs = &.{ .wire, .wire_end, .terminal, .object }, .reads = &.{ .type, .type_view }, .check = terminalTypesReadWireCodes, .key = .named, .key_name = terminalTypingName, .pins = &.{
        .{ .key = "own_agrees", .count = 296932 },
        .{ .key = "own_differs", .count = 31527 },
        .{ .key = "part_agrees", .count = 617062 },
        .{ .key = "part_differs", .count = 62415 },
    } },
    .{ .name = "attachment_arrows_from_labels", .statement = "an attachment arrow (diagram class 0x177) that a diagram label's attachment reference (0x28a) names and that names a bounded object (0x289) lies, at the bounds it records added to the label's top left, where it touches the label and that object; the arrows so linked equal the pinned count", .needs = &.{ .object, .record, .heap, .reference }, .check = attachmentArrowsFromLabels, .pins = &.{
        .{ .key = "1", .count = 1601 },
    } },
    .{ .name = "indexing_splits_nets", .statement = "the wires on the terminals of a border that has an indexing terminal (LW_TERMINAL_AUTO_INDEX) and on that terminal are in different nets", .needs = &.{ .terminal, .wire }, .check = indexingSplitsNets },
    .{ .name = "by_name_directions", .statement = "the Bundle and Unbundle By Name nodes (class 0x63) by objFlags bit 0x10000 (2 when set) and whether their terminals fit (1): where it is set, exactly one sink; where clear, exactly one source and the rest sinks; equal the pinned table", .needs = &.{ .node, .object, .terminal }, .check = byNameDirections, .pins = &.{
        .{ .key = "0", .count = 91 },
        .{ .key = "1", .count = 5425 },
        .{ .key = "2", .count = 25 },
        .{ .key = "3", .count = 10593 },
    } },
    .{ .name = "structure_frames_owned", .statement = "the frames are the structures' runs, each naming its structure and place, then the top frames; a structure shows and defaults to frames of its own", .needs = &.{ .structure, .frame }, .check = structureFramesOwned },
    .{ .name = "top_frames_are_diagrams", .statement = "every diagram root has one top frame, a frame object whose parent is that root", .needs = &.{ .frame, .object }, .check = topFramesAreDiagrams },
    .{ .name = "case_frames_reachable", .statement = "every frame of a case structure with selector values has values or is the default", .needs = &.{ .structure, .frame }, .check = caseFramesReachable },
    .{ .name = "case_range_counts_stated", .statement = "the selectNRightType of a case structure counts the selector ranges of its frames", .needs = &.{ .structure, .frame, .object, .record, .attribute }, .check = caseRangeCountsStated },
    .{ .name = "node_kinds_link", .statement = "a structure, constant or panel terminal names the row it stands for, a border node names a terminal on a border or, when no terminal lies on it, none, and a control's diagram terminal names it back", .needs = &.{ .node, .structure, .constant, .control, .terminal }, .check = nodeKindsLink },
    .{ .name = "sub_vi_calls_link_their_kind", .statement = "a call names a link of the kind its class calls, IUVI or, for a polymorphic VI PUPV, for a strict static reference SVVI, for a class method DyOM; no static reference to the file itself names a link; no property node is a call; the calls of each link kind equal the pinned table", .needs = &.{ .node, .object, .link, .summary }, .check = subViCallsLinkTheirKind, .key = .fourcc, .pins = &.{
        .{ .key = "DyOM", .count = 2592 },
        .{ .key = "IUVI", .count = 35044 },
        .{ .key = "PUPV", .count = 2227 },
        .{ .key = "SVVI", .count = 226 },
    } },
    .{ .name = "leaf_ends_placed", .statement = "an end of a wire of three or more ends is placed when one leaf of its wire that no end is drawn at lies on its terminal box, else its anchor, and on no other unplaced end's", .needs = &.{ .wire, .wire_end, .wire_segment }, .check = leafEndsPlaced },
    .{ .name = "node_kinds", .statement = "the number of nodes of each kind equals the pinned table", .needs = &.{.node}, .check = nodeKinds, .key = .enumeration, .key_enum = "lw_node_kind", .pins = &.{
        .{ .key = "node_other", .count = 53662 },
        .{ .key = "node_primitive", .count = 53515 },
        .{ .key = "node_sub_vi", .count = 42986 },
        .{ .key = "node_structure", .count = 29015 },
        .{ .key = "node_constant", .count = 62272 },
        .{ .key = "node_foreign_call", .count = 1233 },
        .{ .key = "node_panel_terminal", .count = 50505 },
        .{ .key = "node_border", .count = 2194 },
        .{ .key = "node_xnode", .count = 133 },
    } },
    .{ .name = "structure_kinds", .statement = "the number of structures of each kind equals the pinned table", .needs = &.{.structure}, .check = structureKinds, .key = .enumeration, .key_enum = "lw_structure_kind", .pins = &.{
        .{ .key = "structure_for", .count = 5986 },
        .{ .key = "structure_while", .count = 2032 },
        .{ .key = "structure_case", .count = 16725 },
        .{ .key = "structure_stacked_sequence", .count = 498 },
        .{ .key = "structure_flat_sequence", .count = 808 },
        .{ .key = "structure_disable", .count = 1467 },
        .{ .key = "structure_event", .count = 532 },
        .{ .key = "structure_timed_loop", .count = 6 },
        .{ .key = "structure_in_place", .count = 960 },
        .{ .key = "structure_math_script", .count = 1 },
    } },
    .{ .name = "sub_vi_links_by_use", .statement = "a call's link is one whose offsets words (slots offsets, legacy_offsets, heap_api_offsets) list the call's oid or a descendant's (1), or, where no link lists them, one that bears its label (2); the calls with no link (0), and of each way, equal the pinned table", .needs = &.{ .node, .object, .section, .link_list, .link, .link_part, .word }, .check = subViLinksByUse, .pins = &.{
        .{ .key = "0", .count = 2897 },
        .{ .key = "1", .count = 40089 },
    } },
    .{ .name = "nodes_inside_structures", .statement = "the bounded nodes of a frame of a bounded structure, of files saved before LabVIEW 8.6 outside (0) and inside (1) their structure's bounds, and of later files outside (2) and inside (3), equal the pinned table", .needs = &.{ .summary, .node, .object, .frame, .structure }, .check = nodesInsideStructures, .pins = &.{
        .{ .key = "0", .count = 18 },
        .{ .key = "1", .count = 998 },
        .{ .key = "2", .count = 883 },
        .{ .key = "3", .count = 153814 },
    } },
    .{ .name = "terminal_directions", .statement = "the number of terminals of each direction equals the pinned table", .needs = &.{.terminal}, .check = terminalDirections, .key = .enumeration, .key_enum = "lw_direction", .pins = &.{
        .{ .key = "direction_unknown", .count = 478160 },
        .{ .key = "source", .count = 574208 },
        .{ .key = "sink", .count = 607008 },
    } },
    .{ .name = "wire_sources_are_sources", .statement = "a wire has at most one end whose terminal is a source, and its source is that end; an end with no terminal is a source only when it is the one end that is not a sink", .needs = &.{ .wire, .wire_end, .terminal }, .check = sourcesOfWires },
    .{ .name = "terminal_roles", .statement = "the number of terminals of each role equals the pinned table", .needs = &.{.terminal}, .check = terminalRoles, .key = .enumeration, .key_enum = "lw_terminal_role", .pins = &.{
        .{ .key = "terminal_plain", .count = 1091193 },
        .{ .key = "terminal_tunnel", .count = 437255 },
        .{ .key = "terminal_shift_left", .count = 15474 },
        .{ .key = "terminal_shift_right", .count = 15362 },
        .{ .key = "terminal_iteration", .count = 8024 },
        .{ .key = "terminal_count", .count = 11972 },
        .{ .key = "terminal_loop_condition", .count = 2708 },
        .{ .key = "terminal_tunnel_condition", .count = 1392 },
        .{ .key = "terminal_selector", .count = 59529 },
        .{ .key = "terminal_sequence_tunnel", .count = 11911 },
        .{ .key = "terminal_frame_tunnel", .count = 2752 },
        .{ .key = "terminal_in_place_array", .count = 652 },
        .{ .key = "terminal_in_place_index", .count = 198 },
        .{ .key = "terminal_in_place_element", .count = 954 },
    } },
    .{ .name = "constant_kinds", .statement = "the number of constants of each kind equals the pinned table", .needs = &.{.constant}, .check = constantKinds, .key = .enumeration, .key_enum = "lw_constant_kind", .pins = &.{
        .{ .key = "constant_undecoded", .count = 2515 },
        .{ .key = "constant_integer", .count = 72236 },
        .{ .key = "constant_float", .count = 318012 },
        .{ .key = "constant_boolean", .count = 21742 },
        .{ .key = "constant_text", .count = 32004 },
        .{ .key = "constant_path", .count = 1432 },
        .{ .key = "constant_array", .count = 7337 },
        .{ .key = "constant_cluster", .count = 8612 },
        .{ .key = "constant_refnum", .count = 1995 },
        .{ .key = "constant_timestamp", .count = 138 },
    } },
    .{ .name = "typed_path_constants", .statement = "a constant whose type resolves to a path is read by that type as a path whose text is the body of the flattened path it holds, and no other typed constant is a path; the typed path constants equal the pinned count", .needs = &.{.constant}, .reads = &.{ .type, .type_view }, .check = typedPathConstants, .key = .hex, .pins = &.{
        .{ .key = "0x0", .count = 1432 },
    } },
    .{ .name = "constant_booleans_binary", .statement = "every boolean constant is 0 or 1", .needs = &.{.constant}, .check = constantBooleansBinary },
    .{ .name = "constant_elements_owned", .statement = "only an array or a cluster constant has elements: an array as many as the product of its dimensions, its element count, but none when that exceeds LW_CONSTANT_ELEMENT_ROWS_MAX and its element type is a number or a boolean, each of its element type; a cluster no dimensions and one per member of its type's view, each of that member's type; they are read by their types, and an array's elements and the members of a cluster with no object stand for no object, while a member that stands for one is of that object's type; the members that do equal the pinned count", .needs = &.{ .constant, .derived_word }, .reads = &.{ .type, .type_view, .type_member, .object }, .check = constantElementsOwned, .pins = &.{
        .{ .key = "1", .count = 16420 },
    } },
    .{ .name = "array_elements_in_raw", .statement = "an array constant given no rows for its elements holds them in its raw bytes after its dimensions, its element count times its element size; how many there are, by element type code, equals the pinned table", .needs = &.{.constant}, .reads = &.{ .type, .type_view }, .check = arrayElementsInRaw, .key = .hex, .pins = &.{
        .{ .key = "0x5", .count = 38 },
        .{ .key = "0xa", .count = 18 },
    } },
    .{ .name = "typed_constants_not_guessed", .statement = "a constant with a type that is not read by it is undecoded", .needs = &.{.constant}, .check = typedConstantsNotGuessed },
    .{ .name = "constant_raw_is_value", .statement = "the raw bytes of a constant read by its type are its flattened value, its parts end to end, or, when every byte is zero, that value and one byte more; the constants held with that byte more, by kind, equal the pinned table", .needs = &.{.constant}, .reads = &.{ .type, .type_view }, .check = constantRawIsValue, .key = .enumeration, .key_enum = "lw_constant_kind", .pins = &.{
        .{ .key = "constant_integer", .count = 3323 },
        .{ .key = "constant_float", .count = 378 },
        .{ .key = "constant_text", .count = 1998 },
        .{ .key = "constant_array", .count = 2169 },
        .{ .key = "constant_cluster", .count = 2172 },
        .{ .key = "constant_refnum", .count = 1249 },
        .{ .key = "constant_timestamp", .count = 49 },
    } },
    .{ .name = "constant_timestamps_dated", .statement = "a timestamp constant is the zero of 1904-01-01 00:00 UTC or a moment from 1970 to 2100; the zero (0) and dated (1) timestamps equal the pinned counts", .needs = &.{.constant}, .check = constantTimestampsDated, .expect = .{ .documents = 1, .violations = 1, .reason = "one timestamp of -32400 s, nine hours before the zero, in a snippet of NI XNET frame timing" }, .pins = &.{
        .{ .key = "0", .count = 122 },
        .{ .key = "1", .count = 16 },
    } },
    .{ .name = "constant_path_parts", .statement = "a path constant's parts are the components its body counts, end to end after its head, and its base is the type its body names; no other constant has parts; the path constants by base equal the pinned table", .needs = &.{ .constant, .derived_text }, .check = constantPathParts, .key = .enumeration, .key_enum = "lw_path_base", .pins = &.{
        .{ .key = "path_absolute", .count = 1172 },
        .{ .key = "path_relative", .count = 238 },
        .{ .key = "path_not_a_path", .count = 22 },
    } },
    .{ .name = "draw_rows_grouped", .statement = "the draw rows of each diagram and panel are contiguous, the diagrams first", .needs = &.{ .draw, .object }, .check = drawRowsGrouped },
    .{ .name = "draw_rows_say_what", .statement = "a draw row names a wire exactly when it is a wire terminal square or the wire's signal, which has an empty rect, a glyph only when it is a glyph, and a target only when it is an arrow", .needs = &.{ .draw, .wire }, .check = drawRowsSayWhat },
    .{ .name = "selector_strips_on_structures", .statement = "a selector label strip is drawn only for a label a structure holds", .needs = &.{ .draw, .object }, .check = selectorStripsOnStructures },
    .{ .name = "link_paths_name_links", .statement = "there is one link path per path part of a link, in link and part order", .needs = &.{ .link, .link_part, .link_path }, .check = linkPathsNameLinks },
    .{ .name = "link_names_name_links", .statement = "there is one link name per link, in link order, holding the texts of its first name part, none when it has none", .needs = &.{ .link, .link_part, .link_name }, .check = linkNamesNameLinks },
    .{ .name = "basic_snippet_routes", .statement = "the wires of the snippet basic.png run along the segments pinned for it", .needs = &.{.wire_segment}, .check = basicSnippetRoutes, .finish = basicSnippetRoutesFinish },
};
