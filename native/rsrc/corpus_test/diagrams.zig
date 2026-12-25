const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const std = @import("std");
const Ctx = law.Ctx;

const min_wire_depth = 1;
const max_wire_depth = 6;

fn nodeTerminalsOwned(ctx: *Ctx) void {
    const nodes = ctx.rows(lw.Derived.Node);
    const t = ctx.rows(lw.Derived.Terminal);
    var next: u32 = 0;
    for (nodes, 0..) |d, i| {
        if (d.terminals.count == 0) continue;
        if (!d.terminals.first.is(next)) ctx.fail(.node, i, "terminals start at {d}, not {d}", .{ d.terminals.first, next });
        next = d.terminals.end();
        for (d.terminals.slice(t), 0..) |x, k| {
            if (!x.node.is(i) or x.index != k) ctx.fail(.terminal, d.terminals.nth(k), "node {d} index {d} in the run of node {d} at {d}", .{ x.node, x.index, i, k });
        }
    }
    if (next != t.len) ctx.fail(.terminal, next, "{d} terminals after the last node's run", .{t.len - next});
}

fn wireEndsOwned(ctx: *Ctx) void {
    const e = ctx.rows(lw.Derived.WireEnd);
    const t = ctx.rows(lw.Derived.Terminal);
    const o = ctx.rows(lw.Derived.Object);
    for (ctx.rows(lw.Derived.Wire), 0..) |w, i| {
        if (w.source.unwrap()) |source| if (!w.ends.has(source)) ctx.fail(.wire, i, "source {d} is not one of its ends", .{w.source});
        for (w.ends.slice(e), 0..) |x, k| {
            const at = w.ends.nth(k);
            if (!x.wire.is(i)) ctx.fail(.wire_end, at, "names wire {d} in the run of wire {d}", .{ x.wire, i });
            if (x.object != .none and x.object.unwrap().?.at(o).oid != x.object_oid) ctx.fail(.wire_end, at, "object {d} has oid {d}, not {d}", .{ x.object, x.object.unwrap().?.at(o).oid, x.object_oid });
            if (x.terminal == .none) continue;
            if (law.num(x.terminal.unwrap().?.at(t).node) == lw.schema.none) ctx.fail(.wire_end, at, "terminal {d} belongs to no node", .{x.terminal});
            if (law.num(x.terminal.unwrap().?.at(t).object) != law.num(x.object)) ctx.fail(.wire_end, at, "terminal {d} is object {d}, the end names {d}", .{ x.terminal, x.terminal.unwrap().?.at(t).object, x.object });
        }
    }
}

fn wireSegmentsPlaced(ctx: *Ctx) void {
    const e = ctx.rows(lw.Derived.WireEnd);
    const s = ctx.rows(lw.Derived.WireSegment);
    for (ctx.rows(lw.Derived.Wire), 0..) |w, i| {
        if ((w.route_fidelity == .none and w.segments.count != 0) or (w.route_fidelity == .stub and w.segments.count == 0)) ctx.fail(.wire, i, "fidelity {d} with {d} segments", .{ w.route_fidelity, w.segments.count });
        for (w.segments.slice(s), 0..) |g, k| {
            if (g.from.x != g.to.x and g.from.y != g.to.y) ctx.fail(.wire_segment, w.segments.nth(k), "runs from {d},{d} to {d},{d}", .{ g.from.x, g.from.y, g.to.x, g.to.y });
        }
        for (w.ends.slice(e), 0..) |x, k| {
            if (x.placement != .none and x.segment == .none) ctx.fail(.wire_end, w.ends.nth(k), "placed {d} with no segment", .{x.placement});
            if (x.segment == .none) continue;
            if (!w.segments.has(.of(law.num(x.segment))) or x.segment_point > 1) ctx.fail(.wire_end, w.ends.nth(k), "segment {d} point {d} outside its wire's run", .{ x.segment, x.segment_point });
        }
    }
}

const XnodeImage = enum(u64) { image, no_attribute, no_image };

fn xnodesDrawnFromImages(ctx: *Ctx) void {
    const objects = ctx.rows(lw.Derived.Object);
    const records = ctx.rows(lw.Stored.Record);
    const sections = ctx.rows(lw.Stored.Section);
    const images = ctx.rows(lw.Stored.Image);
    const nodes = ctx.rows(lw.Derived.Node);
    for (objects, 0..) |o, i| {
        if (o.heap != .diagram or o.class_code != law.named.xnode_class) continue;
        var want: u32 = lw.schema.none;
        var state: XnodeImage = .no_attribute;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (records[k].shape != .number or !law.isAttribute(records[k], law.named.image_res_id)) continue;
            state = .no_image;
            for (images, 0..) |img, m| {
                const s = img.section.at(sections);
                if (s.tag == law.tag("DSIM") and s.id == @as(i32, @bitCast(records[k].value))) {
                    want = @intCast(m);
                    state = .image;
                    break;
                }
            }
            break;
        }
        const n = std.sort.lowerBound(lw.Derived.Node, nodes, i, struct {
            fn order(object: usize, node: lw.Derived.Node) std.math.Order {
                return std.math.order(object, node.object.index());
            }
        }.order);
        if (n == nodes.len or !nodes[n].object.is(i)) {
            ctx.fail(.object, i, "an XNode that is no node", .{});
            continue;
        }
        if (nodes[n].kind != .xnode or law.num(nodes[n].what) != want) ctx.fail(.node, n, "kind {d} what {d}; its image is row {d}", .{ nodes[n].kind, nodes[n].what, want });
    }
    for (nodes, 0..) |n, i| {
        if (n.kind == .xnode and (n.object.at(objects).heap != .diagram or n.object.at(objects).class_code != law.named.xnode_class)) ctx.fail(.node, i, "an XNode node on an object of class 0x{x}", .{n.object.at(objects).class_code});
    }
}

fn wireDepthInRange(ctx: *Ctx) void {
    for (ctx.rows(lw.Derived.Wire), 0..) |w, i| {
        if (w.flags.has_type_code and (w.type_depth < min_wire_depth or w.type_depth > max_wire_depth)) ctx.fail(.wire, i, "depth {d}", .{w.type_depth});
    }
}

const attachment_ref = 0x28a;
const attached_object_ref = 0x289;
const attachment_arrow_class = law.class(0x177);
const bounds_opcode = 0x2d;
const rect_bytes = 8;

fn storedBounds(ctx: *Ctx, records: []const lw.Stored.Record, o: lw.Derived.Object) ?[4]i32 {
    var it = law.ownRecords(records, o);
    while (it.next()) |k| {
        const r = records[k];
        if (r.shape != .bytes or !r.flags.opcode or @as(u8, @truncate(r.id)) != bounds_opcode or r.extent != rect_bytes) continue;
        const b = ctx.bytes(.{ .at = r.value, .len = r.extent });
        if (b.len != rect_bytes) return null;
        var v: [4]i32 = undefined;
        for (&v, 0..) |*x, i| x.* = std.mem.readInt(i16, b[i * 2 ..][0..2], .big);
        return v;
    }
    return null;
}

fn touches(a: [4]i32, o: lw.Derived.Object) bool {
    return a[0] <= o.bounds.right and o.bounds.left <= a[2] and a[1] <= o.bounds.bottom and o.bounds.top <= a[3];
}

fn attachmentArrowsFromLabels(ctx: *Ctx) void {
    const objects = ctx.rows(lw.Derived.Object);
    const records = ctx.heapRecords();
    const refs = ctx.rows(lw.Derived.Reference);
    for (refs) |r| {
        if (r.record_id != attachment_ref or r.target == .none) continue;
        const label = r.owner.at(objects);
        const arrow = r.target.unwrap().?.at(objects);
        if (label.heap != .diagram or arrow.class_code != attachment_arrow_class or !label.has_bounds.set) continue;
        const target = for (refs) |x| {
            if (x.record_id == attached_object_ref and law.num(x.owner) == law.num(r.target)) break x.target;
        } else continue;
        if (target == .none or !target.unwrap().?.at(objects).has_bounds.set) continue;
        const stored = storedBounds(ctx, records, arrow) orelse continue;
        const at: [4]i32 = .{ label.bounds.left + stored[1], label.bounds.top + stored[0], label.bounds.left + stored[3], label.bounds.top + stored[2] };
        if (!touches(at, label) or !touches(at, target.unwrap().?.at(objects))) ctx.fail(.object, r.target, "at {d},{d},{d},{d} from its label {d} touches not both it and {d}", .{ at[0], at[1], at[2], at[3], r.owner, target });
    }
}

fn indexingSplitsNets(ctx: *Ctx) void {
    const t = ctx.rows(lw.Derived.Terminal);
    const w = ctx.rows(lw.Derived.Wire);
    var indexing: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    defer indexing.deinit(ctx.worker.gpa);
    for (t, 0..) |a, i| {
        if (a.flags.auto_index and a.wire != .none and a.border != .none) indexing.put(ctx.worker.gpa, law.num(a.border), @intCast(i)) catch law.oom();
    }
    for (t, 0..) |b, k| {
        if (b.border == .none or b.wire == .none) continue;
        const i = indexing.get(law.num(b.border)) orelse continue;
        const a = t[i];
        if (b.wire != a.wire and a.wire.unwrap().?.at(w).net == b.wire.unwrap().?.at(w).net) ctx.fail(.terminal, k, "on the border of indexing terminal {d}, in the net of its wire", .{i});
    }
}

const by_name_class = law.class(0x63);
const by_name_unbundle = 0x10000;

fn byNameDirections(ctx: *Ctx) void {
    const objects = ctx.rows(lw.Derived.Object);
    const terminals = ctx.rows(lw.Derived.Terminal);
    for (ctx.rows(lw.Derived.Node)) |n| {
        const o = n.object.at(objects);
        if (o.class_code != by_name_class) continue;
        var sources: u32 = 0;
        var sinks: u32 = 0;
        for (n.terminals.slice(terminals)) |t| switch (t.direction) {
            .source => sources += 1,
            .sink => sinks += 1,
            else => {},
        };
        const set = @as(u32, @bitCast(o.flags)) & by_name_unbundle != 0;
        const fits = if (set) sinks == 1 else sources == 1 and sinks + 1 == n.terminals.count;
        if (!fits) ctx.count(@intFromBool(set), 1);
    }
}

fn structureFramesOwned(ctx: *Ctx) void {
    const f = ctx.rows(lw.Derived.Frame);
    var owned: usize = 0;
    for (ctx.rows(lw.Derived.Structure), 0..) |s, i| {
        owned += s.frames.count;
        for (s.frames.slice(f), 0..) |x, k| {
            if (!x.structure.unwrap().?.is(i) or x.index != k) ctx.fail(.frame, s.frames.nth(k), "structure {d} index {d} in the run of structure {d} at {d}", .{ x.structure, x.index, i, k });
        }
        if (s.shown.unwrap()) |shown| if (!s.frames.has(shown)) ctx.fail(.structure, i, "shows frame {d}, not one of its own", .{s.shown});
        if (s.default_frame.unwrap()) |frame| if (!s.frames.has(frame)) ctx.fail(.structure, i, "defaults to frame {d}, not one of its own", .{s.default_frame});
    }
    var top: usize = 0;
    for (f) |x| top += @intFromBool(x.structure == .none);
    if (owned + top != f.len) ctx.fail(.frame, lw.schema.none, "{d} frames, {d} owned by structures and {d} top frames", .{ f.len, owned, top });
}

fn topFrames(ctx: *Ctx) void {
    const f = ctx.rows(lw.Derived.Frame);
    const o = ctx.rows(lw.Derived.Object);
    var roots: usize = 0;
    var tops: usize = 0;
    for (o) |x| roots += @intFromBool(x.parent == .none and x.heap == .diagram);
    for (f, 0..) |x, i| {
        if (x.structure != .none) continue;
        tops += 1;
        const obj = x.object.at(o);
        const p = obj.parent;
        if (obj.role != .frame or p == .none or p.unwrap().?.at(o).parent != .none or p.unwrap().?.at(o).heap != .diagram) ctx.fail(.frame, i, "a top frame on object {d}, not a frame whose parent is a diagram root", .{x.object});
    }
    if (tops != roots) ctx.fail(.frame, lw.schema.none, "{d} top frames for {d} diagram roots", .{ tops, roots });
}

fn caseFramesReachable(ctx: *Ctx) void {
    const f = ctx.rows(lw.Derived.Frame);
    for (ctx.rows(lw.Derived.Structure), 0..) |s, i| {
        if (s.kind != .case) continue;
        const frames = s.frames.slice(f);
        var ranged = false;
        for (frames) |x| ranged = ranged or x.ranges.count != 0;
        if (!ranged) continue;
        for (frames, 0..) |x, k| {
            const at = s.frames.nth(k);
            if (x.ranges.count == 0 and law.num(at) != law.num(s.default_frame)) ctx.fail(.frame, at, "frame {d} of case structure {d} has no selector value and is not the default", .{ k, i });
        }
    }
}

fn caseRangeCountsStated(ctx: *Ctx) void {
    const f = ctx.rows(lw.Derived.Frame);
    const o = ctx.rows(lw.Derived.Object);
    const records = ctx.rows(lw.Stored.Record);
    for (ctx.rows(lw.Derived.Structure), 0..) |s, i| {
        if (s.kind != .case) continue;
        var ranges: u32 = 0;
        for (s.frames.slice(f)) |x| ranges += x.ranges.count;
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
    const nodes = ctx.rows(lw.Derived.Node);
    const s = ctx.rows(lw.Derived.Structure);
    const k = ctx.rows(lw.Derived.Constant);
    const controls = ctx.rows(lw.Derived.Control);
    const t = ctx.rows(lw.Derived.Terminal);
    for (nodes, 0..) |d, i| {
        const at: u32 = @intCast(i);
        const w = law.num(d.what);
        switch (d.kind) {
            .structure => if (w >= s.len or law.num(s[w].object) != law.num(d.object)) ctx.fail(.node, at, "structure {d} is not its object", .{w}),
            .constant => if (w >= k.len or law.num(k[w].object) != law.num(d.object)) ctx.fail(.node, at, "constant {d} is not its object", .{w}),
            .panel_terminal => if (w != lw.schema.none and (w >= controls.len or !controls[w].terminal_node.unwrap().?.is(i))) ctx.fail(.node, at, "control {d} does not name it back", .{w}),
            .border => if (w == lw.schema.none) {
                for (t, 0..) |x, ti| if (law.num(x.border) == law.num(d.object)) {
                    ctx.fail(.node, at, "a border node that names no terminal, though terminal {d} lies on it", .{ti});
                    break;
                };
            } else if (w >= t.len or t[w].border == .none) ctx.fail(.node, at, "terminal {d} is on no border", .{w}),
            else => {},
        }
    }
    for (controls, 0..) |x, i| {
        const n = x.terminal_node;
        if (n != .none and (n.unwrap().?.at(nodes).kind != .panel_terminal or law.num(n.unwrap().?.at(nodes).what) != i)) ctx.fail(.control, i, "node {d} does not name it back", .{n});
    }
}

const class_variable = law.class(0x32);
const class_property_node = law.class(0x8c);
const class_polymorphic_vi_call = law.class(0xc5);
const class_strict_static_vi_reference = law.class(0x103);
const class_method_call = law.class(0x104);
const class_method_call_alt = law.class(0x124);

fn calleeKind(class: lw.catalog.Class.Code, kind: lw.Fourcc) bool {
    if (kind == law.fourcc("IUVI")) return true;
    return switch (class) {
        class_polymorphic_vi_call => kind == law.fourcc("PUPV"),
        class_strict_static_vi_reference => kind == law.fourcc("SVVI"),
        class_method_call, class_method_call_alt => kind == law.fourcc("DyOM"),
        else => false,
    };
}

fn subViCallsLinkTheirKind(ctx: *Ctx) void {
    const o = ctx.rows(lw.Derived.Object);
    const links = ctx.rows(lw.Stored.Link);
    const own = ctx.bytes(ctx.rows(lw.Derived.Summary)[0].name);
    for (ctx.rows(lw.Derived.Node), 0..) |d, i| {
        const obj = d.object.at(o);
        if (obj.heap != .diagram) continue;
        if (obj.class_code == class_property_node and d.kind != .other) ctx.fail(.node, i, "a property node of kind {d}", .{d.kind});
        if ((d.kind != .sub_vi and d.kind != .variable) or law.num(d.what) >= links.len) continue;
        const link = links[law.num(d.what)];
        const label = std.mem.trim(u8, ctx.bytes(obj.label), &std.ascii.whitespace);
        if (!calleeKind(obj.class_code, link.kind)) ctx.fail(.node, i, "class {x} calls a link of kind {x}", .{ obj.class_code, link.kind });
        if ((obj.class_code == class_variable or obj.class_code == class_strict_static_vi_reference) and std.ascii.eqlIgnoreCase(label, own)) ctx.fail(.node, i, "a variable or static reference labeled with its own file names link {d}", .{d.what});
    }
}

fn endHolds(e: lw.Derived.WireEnd, p: [2]i32) bool {
    const r: [4]i32 = if (e.flags.has_meets) .{ e.meets.left, e.meets.top, e.meets.right, e.meets.bottom } else if (e.flags.has_anchor) .{ e.anchor.left, e.anchor.top, e.anchor.right, e.anchor.bottom } else return false;
    return p[0] >= r[0] and p[0] <= r[2] and p[1] >= r[1] and p[1] <= r[3];
}

fn points(g: lw.Derived.WireSegment) [2][2]i32 {
    return .{ .{ g.from.x, g.from.y }, .{ g.to.x, g.to.y } };
}

fn leafEndsPlaced(ctx: *Ctx) void {
    const ends = ctx.rows(lw.Derived.WireEnd);
    const segs = ctx.rows(lw.Derived.WireSegment);
    const gpa = ctx.worker.gpa;
    var leaves: std.array_hash_map.Auto([2]i32, u32) = .empty;
    defer leaves.deinit(gpa);
    for (ctx.rows(lw.Derived.Wire)) |w| {
        if (w.ends.count < 3 or w.segments.count == 0) continue;
        leaves.clearRetainingCapacity();
        for (w.segments.slice(segs)) |g| {
            for (points(g)) |p| {
                const entry = leaves.getOrPut(gpa, p) catch law.oom();
                entry.value_ptr.* = if (entry.found_existing) entry.value_ptr.* + 1 else 1;
            }
        }
        const own = w.ends.slice(ends);
        for (own) |e| {
            if (e.segment == .none) continue;
            const g = e.segment.unwrap().?.at(segs);
            if (leaves.getPtr(points(g)[if (e.segment_point == 0) 0 else 1])) |n| n.* = 0;
        }
        for (own, law.num(w.ends.first)..) |e, i| {
            if (e.placement != .none) continue;
            var held: u32 = 0;
            var shared = false;
            for (leaves.keys(), leaves.values()) |p, n| {
                if (n != 1 or !endHolds(e, p)) continue;
                held += 1;
                for (own) |o| shared = shared or (o.placement == .none and !std.meta.eql(o, e) and endHolds(o, p));
            }
            if (held == 1 and !shared) ctx.fail(.wire_end, i, "is placed nowhere while one free leaf of its wire lies on it alone", .{});
        }
    }
}

const Use = struct { oid: u32, link: u32 };

fn lessUse(_: void, x: Use, y: Use) bool {
    return x.oid < y.oid;
}

fn subViLinksByUse(ctx: *Ctx) void {
    const gpa = ctx.worker.gpa;
    const sections = ctx.rows(lw.Stored.Section);
    const links = ctx.rows(lw.Stored.Link);
    const parts = ctx.rows(lw.Stored.LinkPart);
    const words = ctx.rows(lw.Stored.Word);
    const objects = ctx.rows(lw.Derived.Object);
    var uses: std.ArrayList(Use) = .empty;
    defer uses.deinit(gpa);
    for (ctx.rows(lw.Stored.LinkList)) |l| {
        if (l.section.at(sections).tag != law.tag("LIbd")) continue;
        for (0..l.links.count) |k| {
            const row: u32 = @backingInt(l.links.nth(k));
            for (links[row].parts.slice(parts)) |p| {
                if (p.kind != .words or (p.slot != .offsets and p.slot != .legacy_offsets and p.slot != .heap_api_offsets)) continue;
                for (words[p.value..][0..p.extent]) |w| uses.append(gpa, .{ .oid = w.value, .link = row }) catch law.oom();
            }
        }
    }
    std.mem.sort(Use, uses.items, {}, lessUse);
    for (ctx.rows(lw.Derived.Node), 0..) |n, i| {
        if (n.kind != .sub_vi and n.kind != .variable) continue;
        if (n.what == .none) {
            continue;
        }
        const o = n.object.index();
        var named = false;
        var used = false;
        for (objects[o..objects[o].end]) |d| {
            for (uses.items) |u| {
                if (u.oid != d.oid) continue;
                used = true;
                named = named or u.link == law.num(n.what);
            }
        }
        if (used and !named) ctx.fail(.node, i, "link {d} is named by its label while other links list its oids", .{n.what});
    }
}

fn sourcesOfWires(ctx: *Ctx) void {
    const terminals = ctx.rows(lw.Derived.Terminal);
    const ends = ctx.rows(lw.Derived.WireEnd);
    for (ctx.rows(lw.Derived.Wire), 0..) |w, i| {
        var sources: u32 = 0;
        for (w.ends.slice(ends)) |e| {
            const t = (e.terminal.unwrap() orelse continue).get(terminals) orelse continue;
            sources += @intFromBool(t.direction == .source);
        }
        const source = if (w.source.unwrap()) |r| r.get(ends) else null;
        if (sources > 1 or (source == null) != (sources == 0)) ctx.fail(.wire, i, "{d} source ends, source end {?d}", .{ sources, w.source.unwrap() });
        if (source) |e| if (e.terminal.unwrap()) |r| if (r.get(terminals)) |t| if (t.direction != .source) ctx.fail(.wire, i, "its source end is not a source", .{});
    }
}

const path_code = law.typeCode(0x32);
const path_magic = "PTH0";
const path_head = 8;

fn typedPathConstants(ctx: *Ctx) void {
    const types = ctx.rows(lw.Stored.Type);
    const views = ctx.rows(lw.Derived.TypeView);
    for (ctx.rows(lw.Derived.Constant), 0..) |k, i| {
        if (k.kind == .undecoded or law.num(k.type) >= views.len) continue;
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
    }
}

fn constantBooleansBinary(ctx: *Ctx) void {
    for (ctx.rows(lw.Derived.Constant), 0..) |k, i| {
        if (k.kind == .boolean and k.integer != 0 and k.integer != 1) ctx.fail(.constant, i, "a boolean of {d}", .{k.integer});
    }
}

fn markDefault(k: []const lw.Derived.Constant, in_default: *std.bit_set.Dynamic, row: usize) void {
    in_default.set(row);
    for (k[row].elements.slice(k), 0..) |_, j| markDefault(k, in_default, k[row].elements.nth(j).index());
}

fn controlDefaultRows(ctx: *Ctx) std.bit_set.Dynamic {
    const k = ctx.rows(lw.Derived.Constant);
    var in_default = std.bit_set.Dynamic.initEmpty(ctx.worker.gpa, k.len) catch law.oom();
    for (ctx.rows(lw.Derived.Control)) |control| if (control.default_value.unwrap()) |r| markDefault(k, &in_default, r.index());
    return in_default;
}

fn constantElementsOwned(ctx: *Ctx) void {
    const k = ctx.rows(lw.Derived.Constant);
    const words = ctx.rows(lw.Derived.Word);
    const views = ctx.rows(lw.Derived.TypeView);
    const members = ctx.rows(lw.Derived.TypeMember);
    const objects = ctx.rows(lw.Derived.Object);
    var in_default = controlDefaultRows(ctx);
    defer in_default.deinit(ctx.worker.gpa);
    for (k, 0..) |x, i| {
        const at: u32 = @intCast(i);
        switch (x.kind) {
            .array => {
                var product: u64 = if (x.dimensions.count != 0) 1 else 0;
                for (x.dimensions.slice(words)) |w| product *= w.value;
                if (x.integer < 0 or @as(u64, @intCast(x.integer)) != product) ctx.fail(.constant, at, "an element count of {d} for dimensions whose product is {d}", .{ x.integer, product });
                const rowless = in_default.isSet(i) or (product > lw.Derived.Constant.element_rows_max and elementSize(ctx, x.type) != null);
                if (x.elements.count != (if (rowless) 0 else product)) ctx.fail(.constant, at, "{d} elements for dimensions whose product is {d}", .{ x.elements.count, product });
                const element: lw.Ref(lw.Stored.Type).Optional = if (law.num(x.type) < views.len) law.viewOf(views, x.type).element else .none;
                for (x.elements.slice(k), 0..) |e, j| {
                    if (e.type != element) ctx.fail(.constant, x.elements.nth(j), "an element of {d} of type {d}, not its element type {d}", .{ i, e.type, element });
                }
            },
            .cluster => {
                if (x.dimensions.count != 0) ctx.fail(.constant, at, "a cluster with {d} dimensions", .{x.dimensions.count});
                if (law.num(x.type) >= views.len) {
                    ctx.fail(.constant, at, "a cluster of no type", .{});
                    continue;
                }
                const v = law.viewOf(views, x.type);
                if (v.members.count != x.elements.count) {
                    ctx.fail(.constant, at, "{d} members for a type of {d}", .{ x.elements.count, v.members.count });
                    continue;
                }
                for (x.elements.slice(k), v.members.slice(members), 0..) |e, m, j| {
                    if (e.type != m.type) ctx.fail(.constant, x.elements.nth(j), "member {d} of {d} of type {d}, not {d}", .{ j, i, e.type, m.type });
                    if (e.object == .none) continue;
                    if (x.object == .none or e.object.unwrap().?.at(objects).type != e.type) ctx.fail(.constant, x.elements.nth(j), "member {d} of {d} stands for object {d}, of type {d}", .{ j, i, e.object, e.object.unwrap().?.at(objects).type });
                }
            },
            .complex => {
                if (x.elements.count != 2 or x.dimensions.count != 0) ctx.fail(.constant, at, "a complex constant with {d} elements and {d} dimensions", .{ x.elements.count, x.dimensions.count });
                for (x.elements.slice(k), 0..) |e, j| {
                    if (e.kind != .float or e.type != .none or e.object != .none) ctx.fail(.constant, x.elements.nth(j), "part {d} of the complex {d} is of kind {d}, type {d}, object {d}", .{ j, i, e.kind, e.type, e.object });
                }
            },
            else => {
                if (x.elements.count != 0 or x.dimensions.count != 0) ctx.fail(.constant, at, "kind {d} with {d} elements and {d} dimensions", .{ x.kind, x.elements.count, x.dimensions.count });
                continue;
            },
        }
        for (x.elements.slice(k), 0..) |e, j| {
            if (e.object != .none and x.kind != .cluster) ctx.fail(.constant, x.elements.nth(j), "an element of {d} with object {d}", .{ i, e.object });
            if (e.kind == .undecoded) ctx.fail(.constant, x.elements.nth(j), "an element of {d} not read by its type", .{i});
        }
    }
}

const word_len = 4;
const timestamp_len = 16;
const boolean_len = 1;
const zero_pad = 1;

const max_depth = 64;

const NumberCode = enum(u8) { i8 = 0x01, i16 = 0x02, i32 = 0x03, i64 = 0x04, u8 = 0x05, u16 = 0x06, u32 = 0x07, u64 = 0x08, sgl = 0x09, dbl = 0x0a, ext = 0x0b, enum_u8 = 0x15, enum_u16 = 0x16, enum_u32 = 0x17, unit_sgl = 0x19, unit_dbl = 0x1a, _ };

const complex_sgl = 0x0c;
const complex_dbl = 0x0d;
const complex_ext = 0x0e;

fn numberSize(key: anytype) ?u64 {
    const code: u8 = @intCast(law.num(key));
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

fn elementSize(ctx: *Ctx, array_type: lw.Ref(lw.Stored.Type).Optional) ?u64 {
    const types = ctx.rows(lw.Stored.Type);
    const views = ctx.rows(lw.Derived.TypeView);
    if (law.num(array_type) >= views.len) return null;
    const element = law.viewOf(views, array_type).element;
    if (law.num(element) >= views.len) return null;
    const code = law.viewOf(views, element).resolved.at(types).code;
    return if (law.num(code) == boolean_code) boolean_len else numberSize(code);
}

fn valueLen(ctx: *Ctx, k: anytype, x: anytype, depth: u32) ?u64 {
    if (depth > max_depth) return null;
    const types = ctx.rows(lw.Stored.Type);
    const views = ctx.rows(lw.Derived.TypeView);
    switch (x.kind) {
        .integer, .float => return numberSize(law.viewOf(views, x.type).resolved.at(types).code),
        .boolean => return boolean_len,
        .text => return if (x.text.at == x.raw.at + word_len) word_len + @as(u64, x.text.len) else null,
        .path => return if (x.text.at == x.raw.at + path_head) path_head + @as(u64, x.text.len) else null,
        .timestamp => return timestamp_len,
        .refnum => return word_len,
        .complex => {
            const width = complexWidth(ctx, x) orelse return null;
            for (x.elements.slice(k), 0..) |e, j| if (e.raw.at != x.raw.at + j * width / 2 or e.raw.len != width / 2) return null;
            return width;
        },
        .array, .cluster => {
            var at: u64 = x.raw.at + @as(u64, word_len) * x.dimensions.count;
            if (x.kind == .array and x.elements.count == 0 and x.integer != 0) return @as(u64, word_len) * x.dimensions.count + @as(u64, @intCast(x.integer)) * (elementSize(ctx, x.type) orelse return null);
            for (x.elements.slice(k)) |e| {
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
    var in_default = controlDefaultRows(ctx);
    defer in_default.deinit(ctx.worker.gpa);
    for (ctx.rows(lw.Derived.Constant), 0..) |x, i| {
        if (x.kind != .array or x.elements.count != 0 or x.integer == 0) continue;
        const size = elementSize(ctx, x.type) orelse {
            if (in_default.isSet(i)) continue;
            ctx.fail(.constant, i, "{d} elements of no fixed size and no rows", .{x.integer});
            continue;
        };
        const n = @as(u64, word_len) * x.dimensions.count + @as(u64, @intCast(x.integer)) * size;
        if (x.raw.len != n) ctx.fail(.constant, i, "{d} bytes hold {d} elements of {d} bytes", .{ x.raw.len, x.integer, size });
    }
}

fn typedConstantsNotGuessed(ctx: *Ctx) void {
    const k = ctx.rows(lw.Derived.Constant);
    var part = std.bit_set.Dynamic.initEmpty(ctx.worker.gpa, k.len) catch law.oom();
    defer part.deinit(ctx.worker.gpa);
    for (k) |x| if (x.kind == .complex) for (0..x.elements.count) |j| part.set(law.num(x.elements.nth(j)));
    for (k, 0..) |x, i| {
        if (x.type == .none and x.kind != .undecoded and !part.isSet(i)) ctx.fail(.constant, i, "a constant of no type, of kind {d}", .{x.kind});
    }
}

fn complexWidth(ctx: *Ctx, x: anytype) ?u64 {
    if (law.num(x.type) >= ctx.rows(lw.Derived.TypeView).len) return null;
    return switch (@backingInt(law.viewOf(ctx.rows(lw.Derived.TypeView), x.type).resolved.at(ctx.rows(lw.Stored.Type)).code)) {
        complex_sgl => 8,
        complex_dbl => 16,
        complex_ext => 32,
        else => null,
    };
}

const const_value = 0x26c;

fn storedLen(ctx: *Ctx, records: []const lw.Stored.Record, object: lw.Derived.Object, raw_at: u32) ?u32 {
    const id: u32 = if (object.heap == .diagram) const_value else default_data;
    var offset: ?u32 = null;
    var it = law.ownRecords(records, object);
    while (it.next()) |x| {
        const r = records[x];
        if (r.id == id and r.shape == .bytes) return if (r.value == raw_at) r.extent else null;
        if (offset == null and r.id == td_offset and r.shape == .number) offset = r.value;
    }
    const maps = ctx.rows(lw.Stored.TypeMap);
    const n = offset orelse return null;
    if (maps.len != 1 or n >= maps[0].entries.count) return null;
    const entry = maps[0].entries.first.index() + n;
    for (ctx.rows(lw.Stored.DataSlot)) |slot| if (slot.entry.is(entry)) return if (slot.value.at == raw_at) slot.value.len else null;
    return null;
}

fn constantRawIsValue(ctx: *Ctx) void {
    const k = ctx.rows(lw.Derived.Constant);
    var in_default = controlDefaultRows(ctx);
    defer in_default.deinit(ctx.worker.gpa);
    const o = ctx.rows(lw.Derived.Object);
    const records = ctx.heapRecords();
    for (k, 0..) |x, i| {
        if (x.raw.len == 0 or x.kind == .undecoded or x.object == .none) continue;
        const n = valueLen(ctx, k, x, 0) orelse {
            if (in_default.isSet(i)) continue;
            ctx.fail(.constant, i, "its parts do not lie end to end in its {d} bytes", .{x.raw.len});
            continue;
        };
        if (n != x.raw.len) ctx.fail(.constant, i, "{d} bytes hold a value of {d}", .{ x.raw.len, n });
        const object = x.object.unwrap().?.at(o);
        if (object.heap == .diagram and object.class_code != law.named.constant_class) continue;
        const stored = storedLen(ctx, records, object, x.raw.at) orelse {
            ctx.fail(.constant, i, "its raw bytes lie in no record or data slot of its object", .{});
            continue;
        };
        if (stored == x.raw.len) continue;
        if (stored == x.raw.len + zero_pad and std.mem.allEqual(u8, ctx.bytes(x.raw), 0) and ctx.bytes(.{ .at = x.raw.at + x.raw.len, .len = zero_pad })[0] == 0) {
            ctx.count(x.kind, 1);
            continue;
        }
        ctx.fail(.constant, i, "{d} bytes stored for a value of {d}", .{ stored, x.raw.len });
    }
}

const seconds_1970: i64 = 2082844800;
const seconds_2100: i64 = 6255590400;

const default_data = 0x25a;
const td_offset = 0x127;
const unstored11 = 0x0800;

fn pre100UnstoredConstantsZero(ctx: *Ctx) void {
    const maps = ctx.rows(lw.Stored.TypeMap);
    if (maps.len != 1) return;
    const entries = ctx.rows(lw.Stored.TypeMapEntry);
    const slots = ctx.rows(lw.Stored.DataSlot);
    const records = ctx.heapRecords();
    const o = ctx.rows(lw.Derived.Object);
    for (ctx.rows(lw.Derived.Constant), 0..) |k, i| {
        const object = (k.object.unwrap() orelse continue).get(o) orelse continue;
        if (object.heap != .diagram) continue;
        var value: ?lw.Stored.Record = null;
        var offset: ?u32 = null;
        var it = law.ownRecords(records, object);
        while (it.next()) |x| {
            const r = records[x];
            if (value == null and r.id == default_data and (r.shape == .number or r.shape == .bytes)) value = r;
            if (offset == null and r.id == td_offset and r.shape == .number) offset = r.value;
        }
        const v = value orelse continue;
        const n = offset orelse continue;
        if (n >= maps[0].entries.count) continue;
        const entry = maps[0].entries.first.index() + n;
        if (@as(u32, @bitCast(entries[entry].flags)) & unstored11 == 0) continue;
        const slotted = for (slots) |s| {
            if (s.entry.is(entry)) break true;
        } else false;
        if (slotted) continue;
        const zero = switch (v.shape) {
            .number => v.value == 0,
            .bytes => std.mem.allEqual(u8, ctx.bytes(.{ .at = v.value, .len = v.extent }), 0),
            else => false,
        };
        ctx.count(v.shape, 1);
        if (!zero) ctx.fail(.constant, i, "a defaultData {t} that is not zero", .{v.shape});
    }
}

fn constantTimestampsDated(ctx: *Ctx) void {
    for (ctx.rows(lw.Derived.Constant), 0..) |x, i| {
        if (x.kind != .timestamp) continue;
        if (x.integer == 0 and x.fraction == 0) {
            continue;
        }
        if (x.integer < seconds_1970 or x.integer >= seconds_2100) ctx.fail(.constant, i, "{d} s after 1904", .{x.integer});
    }
}

const path_count_at = 2;
const path_body_head = 4;

fn constantPathParts(ctx: *Ctx) void {
    const texts = ctx.rows(lw.Derived.Text);
    for (ctx.rows(lw.Derived.Constant), 0..) |x, i| {
        const at: u32 = @intCast(i);
        if (x.kind != .path) {
            if (x.path_components.count != 0) ctx.fail(.constant, at, "kind {d} with {d} parts", .{ x.kind, x.path_components.count });
            continue;
        }
        const body = ctx.bytes(x.text);
        if (body.len < path_body_head) {
            ctx.fail(.constant, at, "a path body of {d} bytes", .{body.len});
            continue;
        }
        const count = std.mem.readInt(u16, body[path_count_at..][0..2], .big);
        const base = std.mem.readInt(u16, body[0..2], .big);
        const want: u32 = if (base < @backingInt(lw.Derived.LinkPath.Base.other)) base else @backingInt(lw.Derived.LinkPath.Base.other);
        if (law.num(x.path_base) != want) ctx.fail(.constant, at, "base {d}, its body says {d}", .{ x.path_base, base });
        if (x.path_components.count != count) ctx.fail(.constant, at, "{d} parts, its body says {d}", .{ x.path_components.count, count });
        var next: u64 = x.text.at + path_body_head;
        for (x.path_components.slice(texts), 0..) |t, j| {
            if (t.text.at != next + 1) ctx.fail(.constant, at, "part {d} at {d}, not {d}", .{ j, t.text.at, next + 1 });
            next = t.text.at + @as(u64, t.text.len);
        }
        if (next != x.text.at + @as(u64, x.text.len)) ctx.fail(.constant, at, "its parts end at {d}, its body at {d}", .{ next, x.text.at + x.text.len });
    }
}

fn drawRowsGrouped(ctx: *Ctx) void {
    const o = ctx.rows(lw.Derived.Object);
    const done = ctx.worker.gpa.alloc(bool, o.len) catch law.oom();
    defer ctx.worker.gpa.free(done);
    @memset(done, false);
    var root: lw.Ref(lw.Derived.Object).Optional = .none;
    var panels = false;
    for (ctx.rows(lw.Derived.Draw), 0..) |d, i| {
        var r = d.object;
        while (r.at(o).parent != .none) r = .of(law.num(r.at(o).parent));
        if (law.num(r) == law.num(root)) continue;
        if (root != .none) done[law.num(root)] = true;
        if (done[law.num(r)]) ctx.fail(.draw, i, "the diagram or panel of root {d} resumes", .{r});
        if (r.at(o).heap == .panel) panels = true;
        if (panels and r.at(o).heap == .diagram) ctx.fail(.draw, i, "a diagram after a panel", .{});
        root = .wrap(.of(law.num(r)));
    }
}

fn drawRowsSayWhat(ctx: *Ctx) void {
    const wires = ctx.rows(lw.Derived.Wire);
    for (ctx.rows(lw.Derived.Draw), 0..) |d, i| {
        const at: u32 = @intCast(i);
        const wire = if (d.wire.unwrap()) |r| r.get(wires) else null;
        const signal = if (wire) |w| w.object == d.object else false;
        if (signal and (d.rect.left | d.rect.top | d.rect.right | d.rect.bottom) != 0) ctx.fail(.draw, at, "the signal of wire {d} drawn with a rect", .{d.wire});
        if ((d.wire != .none) != (d.flags.wire_terminal or signal)) ctx.fail(.draw, at, "flags 0x{x} and wire {d}", .{ law.tallyKey(d.flags), d.wire });
        if (d.glyph != .none and !d.flags.glyph) ctx.fail(.draw, at, "flags 0x{x} and glyph {d}", .{ law.tallyKey(d.flags), d.glyph });
        if (d.target != .none and d.part != .arrow) ctx.fail(.draw, at, "part {d} with a target", .{d.part});
    }
}

fn selectorStripsOnStructures(ctx: *Ctx) void {
    const o = ctx.rows(lw.Derived.Object);
    for (ctx.rows(lw.Derived.Draw), 0..) |d, i| {
        if (d.part != .strip) continue;
        const p = d.object.at(o).parent;
        if (p == .none or p.unwrap().?.at(o).role != .structure) ctx.fail(.draw, i, "a strip of object {d}, which no structure holds", .{d.object});
    }
}

fn linkPathsNameLinks(ctx: *Ctx) void {
    const links = ctx.rows(lw.Stored.Link);
    const parts = ctx.rows(lw.Stored.LinkPart);
    const paths = ctx.rows(lw.Derived.LinkPath);
    var at: usize = 0;
    for (links, 0..) |l, k| {
        for (l.parts.slice(parts), law.num(l.parts.first)..) |part, p| {
            if (part.kind != .path) continue;
            if (at >= paths.len or !paths[at].link.is(k) or !paths[at].link_part.is(p)) {
                ctx.fail(.link, k, "path part {d} has no link path row in its place", .{p});
                return;
            }
            at += 1;
        }
    }
    if (at != paths.len) ctx.fail(.link_path, at, "{d} rows for {d} path parts", .{ paths.len, at });
}

fn linkNamesNameLinks(ctx: *Ctx) void {
    const links = ctx.rows(lw.Stored.Link);
    const parts = ctx.rows(lw.Stored.LinkPart);
    const names = ctx.rows(lw.Derived.LinkName);
    if (names.len != links.len) ctx.fail(.link_name, lw.schema.none, "{d} rows for {d} links", .{ names.len, links.len });
    for (names[0..@min(names.len, links.len)], links[0..@min(names.len, links.len)], 0..) |n, l, k| {
        var first: u32 = 0;
        var count: u32 = 0;
        for (l.parts.slice(parts)) |part| {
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
    const g = ctx.rows(lw.Derived.WireSegment);
    if (g.len != basic_segments.len) ctx.fail(.wire_segment, lw.schema.none, "{d} segments, not {d}", .{ g.len, basic_segments.len });
    for (g[0..@min(g.len, basic_segments.len)], basic_segments[0..@min(g.len, basic_segments.len)], 0..) |have, want, i| {
        const h = points(have);
        if (!std.meta.eql(h[0], want.from) or !std.meta.eql(h[1], want.to)) ctx.fail(.wire_segment, i, "runs {d},{d} to {d},{d}, not {d},{d} to {d},{d}", .{ h[0][0], h[0][1], h[1][0], h[1][1], want.from[0], want.from[1], want.to[0], want.to[1] });
    }
}

fn basicSnippetRoutesFinish(ctx: *Ctx) void {
    if (law.pinned_run and ctx.state.tallies.count() == 0) ctx.fail(.wire_segment, lw.schema.none, "the corpus has no file ending {s}", .{basic_snippet});
    ctx.state.tallies.clearRetainingCapacity();
}

fn shownLabel(ctx: *Ctx, o: []const lw.Derived.Object, hidden: []const bool, r: lw.Ref(lw.Derived.Object).Optional) ?u32 {
    var it = law.children(lw.Derived.Object, o, law.num(r));
    while (it.next()) |k| {
        if (o[k].heap != .diagram or o[k].class_code != law.named.text_label_class) continue;
        if (std.mem.trim(u8, ctx.bytes(o[k].label), &std.ascii.whitespace).len == 0) continue;
        return if (hidden[k]) null else k;
    }
    return null;
}

fn underConstant(o: []const lw.Derived.Object, r: anytype) bool {
    var p = r.at(o).parent;
    while (p != .none) : (p = p.unwrap().?.at(o).parent) {
        if (p.unwrap().?.at(o).heap == .diagram and p.unwrap().?.at(o).class_code == law.named.constant_class) return true;
    }
    return false;
}

fn bounds(x: lw.Derived.Object) [4]i32 {
    return .{ x.bounds.left, x.bounds.top, x.bounds.right, x.bounds.bottom };
}

fn constantBodiesBesideLabels(ctx: *Ctx) void {
    const o = ctx.rows(lw.Derived.Object);
    const hidden = ctx.worker.gpa.alloc(bool, o.len) catch law.oom();
    defer ctx.worker.gpa.free(hidden);
    @memset(hidden, false);
    for (ctx.rows(lw.Derived.Label)) |l| {
        if (l.flags.hidden) hidden[law.num(l.object)] = true;
    }
    for (ctx.rows(lw.Derived.Draw), 0..) |d, i| {
        if (d.part != .whole or d.flags.shell_wrap or d.flags.glyph or d.flags.wire_terminal or !d.object.at(o).has_bounds.set or !underConstant(o, d.object)) continue;
        const b = bounds(d.object.at(o));
        const l = bounds(o[shownLabel(ctx, o, hidden, .wrap(.of(law.num(d.object)))) orelse continue]);
        if (l[0] < b[0] or l[1] < b[1] or l[2] > b[2] or l[3] > b[3]) continue;
        const r = [4]i32{ d.rect.left, d.rect.top, d.rect.right, d.rect.bottom };
        const hull = [4]i32{ @min(r[0], l[0]), @min(r[1], l[1]), @max(r[2], l[2]), @max(r[3], l[3]) };
        if (!std.meta.eql(hull, b)) ctx.fail(.draw, i, "drawn at {d},{d},{d},{d} with its label at {d},{d},{d},{d}, which together span {d},{d},{d},{d}, not its bounds {d},{d},{d},{d}", .{ r[0], r[1], r[2], r[3], l[0], l[1], l[2], l[3], hull[0], hull[1], hull[2], hull[3], b[0], b[1], b[2], b[3] });
    }
}

fn inputIndicatorTerminals(ctx: *Ctx) void {
    const objects = ctx.rows(lw.Derived.Object);
    for (ctx.rows(lw.Derived.Terminal), 0..) |t, i| {
        const o = t.object.get(objects) orelse continue;
        if (!t.part_flags.indicator or !o.flags.input) continue;
        if (t.wire != .none or t.direction != .source) ctx.fail(.terminal, i, "wire {d}, direction {s}", .{ t.wire, @tagName(t.direction) });
    }
}

const refnum_code = law.typeCode(0x70);
const typed_refnum_code = law.typeCode(0x71);

fn wireEndTypesRead(ctx: *Ctx) void {
    const ends = ctx.rows(lw.Derived.WireEnd);
    for (ctx.rows(lw.Derived.Wire), 0..) |w, i| {
        for (w.ends.slice(ends), 0..) |e, k| {
            if (e.type != .none and (!w.flags.has_type_code or e.object == .none)) ctx.fail(.wire_end, w.ends.nth(k), "reads type {d}, while its wire records no type code or it names no object", .{e.type});
        }
        const source = w.source.unwrap() orelse continue;
        if (w.type_code == refnum_code or w.type_code == typed_refnum_code) continue;
        const own = source.at(ends).type;
        if (own != .none and own != w.type) ctx.fail(.wire, i, "its source reads type {d}, the wire {d}", .{ own, w.type });
    }
}

fn shiftRegistersPaired(ctx: *Ctx) void {
    const terminals = ctx.rows(lw.Derived.Terminal);
    for (terminals, 0..) |t, i| {
        const other: lw.Derived.Terminal.Role = switch (t.role) {
            .shift_left => .shift_right,
            .shift_right => .shift_left,
            else => continue,
        };
        const p = (if (t.pair.unwrap()) |r| r.get(terminals) else null) orelse {
            ctx.fail(.terminal, i, "a {t} terminal of node {d} with no pair", .{ t.role, t.node });
            continue;
        };
        if (p.role != other or law.num(p.node) != law.num(t.node)) ctx.fail(.terminal, i, "paired with a {t} terminal of node {d}", .{ p.role, p.node });
    }
}

pub const laws = [_]law.Spec{
    .{ .name = "input_indicator_terminals", .statement = "a terminal whose object's objFlags hold LW_OBJECT_FLAG_INPUT and whose part_flags hold LW_OBJECT_FLAG_INDICATOR has no wire and is a source", .needs = &.{ .terminal, .object }, .check = inputIndicatorTerminals },
    .{ .name = "xnodes_drawn_from_images", .statement = "every XNode of a diagram is a node of kind XNode whose `what` is the image of the DSIM section its imageResID attribute names, and no other object is", .needs = &.{ .object, .node }, .reads = &.{ .record, .section, .image }, .check = xnodesDrawnFromImages },
    .{ .name = "node_terminals_owned", .statement = "the terminals are the nodes' runs back to back, each naming its node and its place", .needs = &.{ .node, .terminal }, .check = nodeTerminalsOwned },
    .{ .name = "wire_ends_owned", .statement = "every wire end names its wire, an object of its oid and a terminal of a node on that object, and a wire's source is one of its ends", .needs = &.{ .wire, .wire_end, .terminal, .object }, .check = wireEndsOwned },
    .{ .name = "wire_segments_placed", .statement = "a wire with no route has no segments and a stubbed wire has some, every segment is horizontal or vertical, and an end's drawn point is a segment of its own wire, which every placed end has", .needs = &.{ .wire, .wire_end, .wire_segment }, .check = wireSegmentsPlaced },
    .{ .name = "constant_bodies_beside_labels", .statement = "an object under a constant whose shown label lies inside its bounds is drawn at a rectangle that with that label spans exactly those bounds", .needs = &.{ .object, .label, .draw }, .check = constantBodiesBesideLabels },
    .{ .name = "wire_depth_in_range", .statement = "every wire that records its type code records a depth from 1 to 6", .expect = .{ .documents = 2, .violations = 2, .reason = "two DCAF editor VIs each carry a wire whose lastSignalKind gives depth 7" }, .needs = &.{.wire}, .check = wireDepthInRange },
    .{ .name = "attachment_arrows_from_labels", .statement = "an attachment arrow (diagram class 0x177) that a diagram label's attachment reference (0x28a) names and that names a bounded object (0x289) lies, at the bounds it records added to the label's top left, where it touches the label and that object", .needs = &.{ .object, .record, .heap, .reference }, .check = attachmentArrowsFromLabels },
    .{ .name = "indexing_splits_nets", .statement = "the wires on the terminals of a border that has an indexing terminal (LW_TERMINAL_FLAG_AUTO_INDEX) and on that terminal are in different nets", .needs = &.{ .terminal, .wire }, .check = indexingSplitsNets },
    .{ .name = "by_name_directions", .statement = "a Bundle or Unbundle By Name node (class 0x63) whose objFlags bit 0x10000 is set has exactly one sink, and one whose bit is clear exactly one source and the rest sinks; the nodes that do not, by that bit (1 when set), equal the pinned table", .needs = &.{ .node, .object, .terminal }, .check = byNameDirections, .pins = &.{
        .{ .key = "0", .count = 91 },
        .{ .key = "1", .count = 20 },
    } },
    .{ .name = "wire_end_types_read", .statement = "a wire end reads a type only when its wire records a type code and the end names an object; the type the source of a wire reads, when it reads one, is the wire's, but for a refnum wire (type code 0x70 or 0x71)", .needs = &.{ .wire, .wire_end }, .check = wireEndTypesRead },
    .{ .name = "shift_registers_paired", .statement = "every shift register terminal is paired with a terminal of the other side on its node", .needs = &.{.terminal}, .check = shiftRegistersPaired },
    .{ .name = "structure_frames_owned", .statement = "the frames are the structures' runs, each naming its structure and place, then the top frames; a structure shows and defaults to frames of its own", .needs = &.{ .structure, .frame }, .check = structureFramesOwned },
    .{ .name = "top_frames_are_diagrams", .statement = "every diagram root has one top frame, a frame object whose parent is that root", .needs = &.{ .frame, .object }, .check = topFrames },
    .{ .name = "case_frames_reachable", .statement = "every frame of a case structure with selector values has values or is the default", .needs = &.{ .structure, .frame }, .check = caseFramesReachable },
    .{ .name = "case_range_counts_stated", .statement = "the selectNRightType of a case structure counts the selector ranges of its frames", .needs = &.{ .structure, .frame, .object, .record }, .check = caseRangeCountsStated },
    .{ .name = "node_kinds_link", .statement = "a structure, constant or panel terminal names the row it stands for, a border node names a terminal on a border or, when no terminal lies on it, none, and a control's diagram terminal names it back", .needs = &.{ .node, .structure, .constant, .control, .terminal }, .check = nodeKindsLink },
    .{ .name = "sub_vi_calls_link_their_kind", .statement = "a call names a link of the kind its class calls, IUVI or, for a polymorphic VI PUPV, for a strict static reference SVVI, for a class method DyOM; no static reference to the file itself names a link; no property node is a call", .needs = &.{ .node, .object, .link, .summary }, .check = subViCallsLinkTheirKind },
    .{ .name = "leaf_ends_placed", .statement = "an end of a wire of three or more ends is placed when one leaf of its wire that no end is drawn at lies on its terminal box, else its anchor, and on no other unplaced end's", .needs = &.{ .wire, .wire_end, .wire_segment }, .check = leafEndsPlaced },
    .{ .name = "sub_vi_links_by_use", .statement = "a call that some link's offsets words (slots offsets, legacy_offsets, heap_api_offsets) list the oid of, or a descendant's, names one of those links", .needs = &.{ .node, .object, .section, .link_list, .link, .link_part, .word }, .check = subViLinksByUse },
    .{ .name = "wire_sources_are_sources", .statement = "a wire has at most one end whose terminal is a source, and its source is that end; an end with no terminal is a source only when it is the one end that is not a sink", .needs = &.{ .wire, .wire_end, .terminal }, .check = sourcesOfWires },
    .{ .name = "typed_path_constants", .statement = "a constant whose type resolves to a path is read by that type as a path whose text is the body of the flattened path it holds, and no other typed constant is a path", .needs = &.{.constant}, .reads = &.{ .type, .type_view }, .check = typedPathConstants },
    .{ .name = "constant_booleans_binary", .statement = "every boolean constant is 0 or 1", .needs = &.{.constant}, .check = constantBooleansBinary },
    .{ .name = "constant_elements_owned", .statement = "only an array, a cluster or a complex constant has elements: an array as many as the product of its dimensions, its element count, but none when that exceeds LW_CONSTANT_ELEMENT_ROWS_MAX and its element type is a number or a boolean, and none within a control's default value, each of its element type; a cluster no dimensions and one per member of its type's view, each of that member's type; a complex constant two of kind float, no type and no object, its real part and then its imaginary part; they are read by their types, and an array's elements and the members of a cluster with no object stand for no object, while a member that stands for one is of that object's type", .needs = &.{ .constant, .derived_word }, .reads = &.{ .type, .type_view, .type_member, .object, .control }, .check = constantElementsOwned },
    .{ .name = "array_elements_in_raw", .statement = "an array constant given no rows for its elements holds them in its raw bytes after its dimensions, its element count times its element size where its element type is of a fixed size; only within a control's default value is such an array of an element type of no fixed size", .needs = &.{.constant}, .reads = &.{ .type, .type_view, .control }, .check = arrayElementsInRaw },
    .{ .name = "untyped_constants_undecoded", .statement = "a constant with no type is undecoded, but for the two parts of a complex constant: no value is read without a type", .needs = &.{.constant}, .check = typedConstantsNotGuessed },
    .{ .name = "constant_raw_is_value", .statement = "the raw bytes of a constant read by its type are its flattened value, its parts end to end, and the bytes the file holds for it, but one byte 0x00 the file holds after a value whose every byte is zero; the constants held with that byte more, by kind, equal the pinned table; within a control's default value, a value holding an array of elements of no fixed size has no element rows to measure it by and is not checked", .needs = &.{ .constant, .object, .record, .heap }, .reads = &.{ .type, .type_view, .type_map, .data_slot, .control }, .check = constantRawIsValue, .key = .enumeration, .keyEnum = law.namer(lw.Derived.Constant.Kind), .pins = &.{
        .{ .key = "integer", .count = 3323 },
        .{ .key = "float", .count = 378 },
        .{ .key = "text", .count = 1998 },
        .{ .key = "array", .count = 2169 },
        .{ .key = "cluster", .count = 2172 },
        .{ .key = "refnum", .count = 1249 },
        .{ .key = "timestamp", .count = 49 },
        .{ .key = "complex", .count = 11 },
    } },
    .{ .name = "pre100_unstored_constants_zero", .statement = "a diagram constant that holds a defaultData record (0x25a) and whose tdOffset (0x127) names a type-map entry with UNSTORED11 (0x800) and no data slot holds zero bytes there; the constants of each record shape equal the pinned table", .needs = &.{ .constant, .object, .record, .heap, .type_map, .type_map_entry, .data_slot }, .check = pre100UnstoredConstantsZero, .expect = .{ .documents = 1, .violations = 1, .reason = "a variant constant whose defaultData holds 20 bytes that are not all zero; whether they are the flattened empty variant is not established" }, .key = .enumeration, .keyEnum = law.namer(lw.Stored.Record.Shape), .pins = &.{ .{ .key = "number", .count = 7 }, .{ .key = "bytes", .count = 25 } } },
    .{ .name = "constant_timestamps_dated", .statement = "a timestamp constant is the zero of 1904-01-01 00:00 UTC or a moment from 1970 to 2100", .needs = &.{.constant}, .check = constantTimestampsDated, .expect = .{ .documents = 4, .violations = 7, .reason = "one timestamp of -32400 s, nine hours before the zero, in a snippet of NI XNET frame timing, two waveform t0 constants of -9582782400 s, read from the default data of a LabVIEW 9.0 snippet, and four control default values of -9593251200 s, 1600-01-01 00:00 UTC, in two VIs" } },
    .{ .name = "constant_path_parts", .statement = "a path constant's parts are the components its body counts, end to end after its head, and its base is the type its body names; no other constant has parts", .needs = &.{ .constant, .derived_text }, .check = constantPathParts },
    .{ .name = "draw_rows_grouped", .statement = "the draw rows of each diagram and panel are contiguous, the diagrams first", .needs = &.{ .draw, .object }, .check = drawRowsGrouped },
    .{ .name = "draw_rows_say_what", .statement = "a draw row names a wire exactly when it is a wire terminal square or the wire's signal, which has an empty rect, a glyph only when it is a glyph, and a target only when it is an arrow", .needs = &.{ .draw, .wire }, .check = drawRowsSayWhat },
    .{ .name = "selector_strips_on_structures", .statement = "a selector label strip is drawn only for a label a structure holds", .needs = &.{ .draw, .object }, .check = selectorStripsOnStructures },
    .{ .name = "link_paths_name_links", .statement = "there is one link path per path part of a link, in link and part order", .needs = &.{ .link, .link_part, .link_path }, .check = linkPathsNameLinks },
    .{ .name = "link_names_name_links", .statement = "there is one link name per link, in link order, holding the texts of its first name part, none when it has none", .needs = &.{ .link, .link_part, .link_name }, .check = linkNamesNameLinks },
    .{ .name = "basic_snippet_routes", .statement = "the wires of the snippet basic.png run along the segments pinned for it", .needs = &.{.wire_segment}, .check = basicSnippetRoutes, .finish = basicSnippetRoutesFinish },
};
