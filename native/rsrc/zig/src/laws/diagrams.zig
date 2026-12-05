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
        if (d.terminals_count == 0) continue;
        if (d.terminals_first != next) ctx.fail(.node, @intCast(i), "terminals start at {d}, not {d}", .{ d.terminals_first, next });
        next = d.terminals_first + d.terminals_count;
        for (t[d.terminals_first..][0..d.terminals_count], 0..) |x, k| {
            if (x.node != i or x.index != k) ctx.fail(.terminal, @intCast(d.terminals_first + k), "node {d} index {d} in the run of node {d} at {d}", .{ x.node, x.index, i, k });
        }
    }
    if (next != t.len) ctx.fail(.terminal, next, "{d} terminals after the last node's run", .{t.len - next});
}

fn wireEndsOwned(ctx: *Ctx) void {
    const e = ctx.rows(.wire_end);
    const t = ctx.rows(.terminal);
    const o = ctx.rows(.object);
    for (ctx.rows(.wire), 0..) |w, i| {
        if (w.source != law.none and !law.inRun(w.source, w.ends_first, w.ends_count)) ctx.fail(.wire, @intCast(i), "source {d} is not one of its ends", .{w.source});
        for (e[w.ends_first..][0..w.ends_count], 0..) |x, k| {
            const at: u32 = @intCast(w.ends_first + k);
            if (x.wire != i) ctx.fail(.wire_end, at, "names wire {d} in the run of wire {d}", .{ x.wire, i });
            if (x.object != law.none and o[x.object].oid != x.oid) ctx.fail(.wire_end, at, "object {d} has oid {d}, not {d}", .{ x.object, o[x.object].oid, x.oid });
            if (x.terminal == law.none) continue;
            if (t[x.terminal].node == law.none) ctx.fail(.wire_end, at, "terminal {d} belongs to no node", .{x.terminal});
            if (t[x.terminal].object != x.object) ctx.fail(.wire_end, at, "terminal {d} is object {d}, the end names {d}", .{ x.terminal, t[x.terminal].object, x.object });
        }
    }
}

fn wireSegmentsPlaced(ctx: *Ctx) void {
    const e = ctx.rows(.wire_end);
    const s = ctx.rows(.wire_segment);
    for (ctx.rows(.wire), 0..) |w, i| {
        if ((w.fidelity == c.LW_ROUTE_NONE) != (w.segments_count == 0)) ctx.fail(.wire, @intCast(i), "fidelity {d} with {d} segments", .{ w.fidelity, w.segments_count });
        for (s[w.segments_first..][0..w.segments_count], 0..) |g, k| {
            if (g.from[0] != g.to[0] and g.from[1] != g.to[1]) ctx.fail(.wire_segment, @intCast(w.segments_first + k), "runs from {d},{d} to {d},{d}", .{ g.from[0], g.from[1], g.to[0], g.to[1] });
        }
        for (e[w.ends_first..][0..w.ends_count], 0..) |x, k| {
            if (x.segment == law.none) continue;
            if (!law.inRun(x.segment, w.segments_first, w.segments_count) or x.segment_point > 1) ctx.fail(.wire_end, @intCast(w.ends_first + k), "segment {d} point {d} outside its wire's run", .{ x.segment, x.segment_point });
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
    var node_of = std.AutoHashMapUnmanaged(u32, u32).empty;
    defer node_of.deinit(ctx.worker.gpa);
    for (nodes, 0..) |n, i| node_of.put(ctx.worker.gpa, n.object, @intCast(i)) catch law.oom();
    for (objects, 0..) |o, i| {
        if (o.heap != c.LW_HEAP_DIAGRAM or o.class_code != law.named.xnode_class) continue;
        var want: u32 = law.none;
        var state: XnodeImage = .no_attribute;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (records[k].shape != c.LW_RECORD_NUMBER or !law.isAttribute(records[k], law.named.image_res_id)) continue;
            state = .no_image;
            for (images, 0..) |img, m| {
                const s = sections[img.section];
                if (s.tag == law.fourcc("DSIM") and s.id == @as(i32, @bitCast(records[k].value))) {
                    want = @intCast(m);
                    state = .image;
                    break;
                }
            }
            break;
        }
        ctx.count(@backingInt(state), 1);
        const n = node_of.get(@intCast(i)) orelse {
            ctx.fail(.object, @intCast(i), "an XNode that is no node", .{});
            continue;
        };
        if (nodes[n].kind != c.LW_NODE_XNODE or nodes[n].what != want) ctx.fail(.node, n, "kind {d} what {d}; its image is row {d}", .{ nodes[n].kind, nodes[n].what, want });
    }
    for (nodes, 0..) |n, i| {
        if (n.kind == c.LW_NODE_XNODE and (objects[n.object].heap != c.LW_HEAP_DIAGRAM or objects[n.object].class_code != law.named.xnode_class)) ctx.fail(.node, @intCast(i), "an XNode node on an object of class 0x{x}", .{objects[n.object].class_code});
    }
}

fn xnodeImageName(v: u64) []const u8 {
    return @tagName(@as(XnodeImage, @fromBackingInt(v)));
}

fn wireTypeCodes(ctx: *Ctx) void {
    for (ctx.rows(.wire)) |w| {
        if (w.known & c.LW_WIRE_TYPE != 0) ctx.count(w.type_code, 1);
    }
}

fn wireDepthInRange(ctx: *Ctx) void {
    for (ctx.rows(.wire), 0..) |w, i| {
        if (w.known & c.LW_WIRE_TYPE != 0 and (w.depth < min_wire_depth or w.depth > max_wire_depth)) ctx.fail(.wire, @intCast(i), "depth {d}", .{w.depth});
    }
}

fn structureFramesOwned(ctx: *Ctx) void {
    const f = ctx.rows(.frame);
    var owned: usize = 0;
    for (ctx.rows(.structure), 0..) |s, i| {
        owned += s.frames_count;
        for (f[s.frames_first..][0..s.frames_count], 0..) |x, k| {
            if (x.structure != i or x.index != k) ctx.fail(.frame, @intCast(s.frames_first + k), "structure {d} index {d} in the run of structure {d} at {d}", .{ x.structure, x.index, i, k });
        }
        if (s.shown != law.none and !law.inRun(s.shown, s.frames_first, s.frames_count)) ctx.fail(.structure, @intCast(i), "shows frame {d}, not one of its own", .{s.shown});
        if (s.default_frame != law.none and !law.inRun(s.default_frame, s.frames_first, s.frames_count)) ctx.fail(.structure, @intCast(i), "defaults to frame {d}, not one of its own", .{s.default_frame});
    }
    var top: usize = 0;
    for (f) |x| top += @intFromBool(x.structure == law.none);
    if (owned + top != f.len) ctx.fail(.frame, law.none, "{d} frames, {d} owned by structures and {d} top frames", .{ f.len, owned, top });
}

fn topFramesAreDiagrams(ctx: *Ctx) void {
    const f = ctx.rows(.frame);
    const o = ctx.rows(.object);
    var roots: usize = 0;
    var tops: usize = 0;
    for (o) |x| roots += @intFromBool(x.parent == law.none and x.heap == c.LW_HEAP_DIAGRAM);
    for (f, 0..) |x, i| {
        if (x.structure != law.none) continue;
        tops += 1;
        const obj = o[x.object];
        const p = obj.parent;
        if (obj.role != c.LW_ROLE_FRAME or p == law.none or o[p].parent != law.none or o[p].heap != c.LW_HEAP_DIAGRAM) ctx.fail(.frame, @intCast(i), "a top frame on object {d}, not a frame whose parent is a diagram root", .{x.object});
    }
    if (tops != roots) ctx.fail(.frame, law.none, "{d} top frames for {d} diagram roots", .{ tops, roots });
}

fn caseFramesReachable(ctx: *Ctx) void {
    const f = ctx.rows(.frame);
    for (ctx.rows(.structure), 0..) |s, i| {
        if (s.kind != c.LW_STRUCTURE_CASE) continue;
        const frames = f[s.frames_first..][0..s.frames_count];
        var ranged = false;
        for (frames) |x| ranged = ranged or x.ranges_count != 0;
        if (!ranged) continue;
        for (frames, 0..) |x, k| {
            const at: u32 = @intCast(s.frames_first + k);
            if (x.ranges_count == 0 and at != s.default_frame) ctx.fail(.frame, at, "frame {d} of case structure {d} has no selector value and is not the default", .{ k, i });
        }
    }
}

fn caseRangeCountsStated(ctx: *Ctx) void {
    _ = ctx.rows(.attribute);
    const f = ctx.rows(.frame);
    const o = ctx.rows(.object);
    const records = ctx.rows(.record);
    for (ctx.rows(.structure), 0..) |s, i| {
        if (s.kind != c.LW_STRUCTURE_CASE) continue;
        var ranges: u32 = 0;
        for (f[s.frames_first..][0..s.frames_count]) |x| ranges += x.ranges_count;
        if (ranges == 0) continue;
        var it = law.ownRecords(records, o[s.object]);
        while (it.next()) |k| {
            if (!law.isAttribute(records[k], law.named.select_count)) continue;
            if (records[k].value != ranges) ctx.fail(.structure, @intCast(i), "selectNRightType says {d}, its frames hold {d} ranges", .{ records[k].value, ranges });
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
        const w = d.what;
        const at: u32 = @intCast(i);
        switch (d.kind) {
            c.LW_NODE_STRUCTURE => if (w >= s.len or s[w].object != d.object) ctx.fail(.node, at, "structure {d} is not its object", .{w}),
            c.LW_NODE_CONSTANT => if (w >= k.len or k[w].object != d.object) ctx.fail(.node, at, "constant {d} is not its object", .{w}),
            c.LW_NODE_PANEL_TERMINAL => if (w != law.none and (w >= controls.len or controls[w].diagram_terminal != i)) ctx.fail(.node, at, "control {d} does not name it back", .{w}),
            c.LW_NODE_BORDER => if (w == law.none) {
                for (t, 0..) |x, ti| if (x.border == d.object) {
                    ctx.fail(.node, at, "a border node that names no terminal, though terminal {d} lies on it", .{ti});
                    break;
                };
            } else if (w >= t.len or t[w].border == law.none) ctx.fail(.node, at, "terminal {d} is on no border", .{w}),
            else => {},
        }
    }
    for (controls, 0..) |x, i| {
        const n = x.diagram_terminal;
        if (n != law.none and (nodes[n].kind != c.LW_NODE_PANEL_TERMINAL or nodes[n].what != i)) ctx.fail(.control, @intCast(i), "node {d} does not name it back", .{n});
    }
}

fn nodeKinds(ctx: *Ctx) void {
    for (ctx.rows(.node)) |d| ctx.count(d.kind, 1);
}

fn structureKinds(ctx: *Ctx) void {
    for (ctx.rows(.structure)) |s| ctx.count(s.kind, 1);
}

fn terminalRoles(ctx: *Ctx) void {
    for (ctx.rows(.terminal)) |t| ctx.count(t.role, 1);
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
        if (k.by_type == 0 or k.type == law.none or k.type >= views.len) continue;
        const is_path = types[views[k.type].resolved].code == path_code;
        if (k.kind == c.LW_CONSTANT_PATH and !is_path) ctx.fail(.constant, @intCast(i), "a path read by a type of code 0x{x}", .{types[views[k.type].resolved].code});
        if (!is_path) continue;
        if (k.kind != c.LW_CONSTANT_PATH) {
            ctx.fail(.constant, @intCast(i), "a constant of a path type read as kind {d}", .{k.kind});
            continue;
        }
        const raw = ctx.bytes(k.raw);
        if (raw.len < path_head or !std.mem.eql(u8, raw[0..path_magic.len], path_magic) or k.text.at != k.raw.at + path_head or k.text.len != k.raw.len - path_head) ctx.fail(.constant, @intCast(i), "its text is not the body of its flattened path", .{});
        ctx.count(0, 1);
    }
}

fn constantBooleansBinary(ctx: *Ctx) void {
    for (ctx.rows(.constant), 0..) |k, i| {
        if (k.kind == c.LW_CONSTANT_BOOLEAN and k.integer != 0 and k.integer != 1) ctx.fail(.constant, @intCast(i), "a boolean of {d}", .{k.integer});
    }
}

fn constantElementsOwned(ctx: *Ctx) void {
    const k = ctx.rows(.constant);
    const words = ctx.rows(.derived_word);
    for (k, 0..) |x, i| {
        if (x.kind != c.LW_CONSTANT_ARRAY) {
            if (x.elements_count != 0 or x.dims_count != 0) ctx.fail(.constant, @intCast(i), "kind {d} with {d} elements and {d} dimensions", .{ x.kind, x.elements_count, x.dims_count });
            continue;
        }
        var product: u64 = if (x.dims_count != 0) 1 else 0;
        for (words[x.dims_first..][0..x.dims_count]) |w| product *= w.value;
        if (product != x.elements_count) ctx.fail(.constant, @intCast(i), "{d} elements for dimensions whose product is {d}", .{ x.elements_count, product });
        for (k[x.elements_first..][0..x.elements_count], 0..) |e, j| {
            if (e.object != law.none) ctx.fail(.constant, @intCast(x.elements_first + j), "an element of {d} with object {d}", .{ i, e.object });
        }
    }
}

fn drawRowsGrouped(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    const done = ctx.worker.gpa.alloc(bool, o.len) catch law.oom();
    defer ctx.worker.gpa.free(done);
    @memset(done, false);
    var root: u32 = law.none;
    var panels = false;
    for (ctx.rows(.draw), 0..) |d, i| {
        var r = d.object;
        while (o[r].parent != law.none) r = o[r].parent;
        if (r == root) continue;
        if (root != law.none) done[root] = true;
        if (done[r]) ctx.fail(.draw, @intCast(i), "the diagram or panel of root {d} resumes", .{r});
        if (o[r].heap == c.LW_HEAP_PANEL) panels = true;
        if (panels and o[r].heap == c.LW_HEAP_DIAGRAM) ctx.fail(.draw, @intCast(i), "a diagram after a panel", .{});
        root = r;
    }
}

fn drawRowsSayWhat(ctx: *Ctx) void {
    for (ctx.rows(.draw), 0..) |d, i| {
        const at: u32 = @intCast(i);
        if ((d.wire != law.none) != (d.flags & c.LW_DRAW_WIRE_TERMINAL != 0)) ctx.fail(.draw, at, "flags 0x{x} and wire {d}", .{ d.flags, d.wire });
        if (d.glyph != law.none and d.flags & c.LW_DRAW_GLYPH == 0) ctx.fail(.draw, at, "flags 0x{x} and glyph {d}", .{ d.flags, d.glyph });
        if (d.target != law.none and d.part != c.LW_PART_ARROW) ctx.fail(.draw, at, "part {d} with a target", .{d.part});
    }
}

fn selectorStripsOnStructures(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    for (ctx.rows(.draw), 0..) |d, i| {
        if (d.part != c.LW_PART_STRIP) continue;
        const p = o[d.object].parent;
        if (p == law.none or o[p].role != c.LW_ROLE_STRUCTURE) ctx.fail(.draw, @intCast(i), "a strip of object {d}, which no structure holds", .{d.object});
    }
}

fn linkPathsNameLinks(ctx: *Ctx) void {
    const links = ctx.rows(.link);
    const parts = ctx.rows(.link_part);
    const paths = ctx.rows(.link_path);
    var at: usize = 0;
    for (links, 0..) |l, k| {
        for (parts[l.parts_first..][0..l.parts_count], l.parts_first..) |part, p| {
            if (part.kind != c.LW_LINK_PATH) continue;
            if (at >= paths.len or paths[at].link != k or paths[at].part != p) {
                ctx.fail(.link, @intCast(k), "path part {d} has no link path row in its place", .{p});
                return;
            }
            at += 1;
        }
    }
    if (at != paths.len) ctx.fail(.link_path, @intCast(at), "{d} rows for {d} path parts", .{ paths.len, at });
}

fn linkNamesNameLinks(ctx: *Ctx) void {
    const links = ctx.rows(.link);
    const parts = ctx.rows(.link_part);
    const names = ctx.rows(.link_name);
    if (names.len != links.len) ctx.fail(.link_name, law.none, "{d} rows for {d} links", .{ names.len, links.len });
    for (names[0..@min(names.len, links.len)], links[0..@min(names.len, links.len)], 0..) |n, l, k| {
        if (n.link != k) ctx.fail(.link_name, @intCast(k), "names link {d}", .{n.link});
        var first: u32 = 0;
        var count: u32 = 0;
        for (parts[l.parts_first..][0..l.parts_count]) |part| {
            if (part.kind != c.LW_LINK_NAME) continue;
            first = part.value;
            count = part.extent;
            break;
        }
        if (n.texts_count != count or (count != 0 and n.texts_first != first)) ctx.fail(.link_name, @intCast(k), "texts {d}+{d}, its first name part {d}+{d}", .{ n.texts_first, n.texts_count, first, count });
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
        if (!std.meta.eql(have.from, want.from) or !std.meta.eql(have.to, want.to)) ctx.fail(.wire_segment, @intCast(i), "runs {d},{d} to {d},{d}, not {d},{d} to {d},{d}", .{ have.from[0], have.from[1], have.to[0], have.to[1], want.from[0], want.from[1], want.to[0], want.to[1] });
    }
}

fn basicSnippetRoutesFinish(ctx: *Ctx) void {
    if (law.pinned_run and ctx.state.tallies.count() == 0) ctx.fail(.wire_segment, law.none, "the corpus has no file ending {s}", .{basic_snippet});
    ctx.state.tallies.clearRetainingCapacity();
}

fn shownLabel(ctx: *Ctx, o: law.Rows(.object), hidden: []const bool, r: u32) ?u32 {
    var it = law.children(rows.Object, o, r);
    while (it.next()) |k| {
        if (o[k].heap != c.LW_HEAP_DIAGRAM or o[k].class_code != law.named.text_label_class) continue;
        if (std.mem.trim(u8, ctx.bytes(o[k].label), &std.ascii.whitespace).len == 0 and o[k].short_text == 0) continue;
        return if (hidden[k]) null else k;
    }
    return null;
}

fn underConstant(o: law.Rows(.object), r: u32) bool {
    var p = o[r].parent;
    while (p != law.none) : (p = o[p].parent) {
        if (o[p].heap == c.LW_HEAP_DIAGRAM and o[p].class_code == law.named.constant_class) return true;
    }
    return false;
}

fn constantBodiesBesideLabels(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    const hidden = ctx.worker.gpa.alloc(bool, o.len) catch law.oom();
    defer ctx.worker.gpa.free(hidden);
    @memset(hidden, false);
    for (ctx.rows(.label)) |l| {
        if (l.flags & c.LW_LABEL_HIDDEN != 0) hidden[l.object] = true;
    }
    for (ctx.rows(.draw), 0..) |d, i| {
        if (d.part != c.LW_PART_WHOLE or d.flags & (c.LW_DRAW_SHELL_WRAP | c.LW_DRAW_GLYPH | c.LW_DRAW_WIRE_TERMINAL) != 0 or o[d.object].has_bounds == 0 or !underConstant(o, d.object)) continue;
        const b = o[d.object].bounds;
        const l = o[(shownLabel(ctx, o, hidden, d.object) orelse continue)].bounds;
        if (l[0] < b[0] or l[1] < b[1] or l[2] > b[2] or l[3] > b[3]) continue;
        ctx.count(0, 1);
        const r = d.rect;
        const hull = [4]i32{ @min(r[0], l[0]), @min(r[1], l[1]), @max(r[2], l[2]), @max(r[3], l[3]) };
        if (!std.meta.eql(hull, b)) ctx.fail(.draw, @intCast(i), "drawn at {d},{d},{d},{d} with its label at {d},{d},{d},{d}, which together span {d},{d},{d},{d}, not its bounds {d},{d},{d},{d}", .{ r[0], r[1], r[2], r[3], l[0], l[1], l[2], l[3], hull[0], hull[1], hull[2], hull[3], b[0], b[1], b[2], b[3] });
    }
}

pub const laws = [_]law.Law{
    .{ .name = "xnodes_drawn_from_images", .statement = "every XNode of a diagram is a node of kind XNode whose `what` is the image of the DSIM section its imageResID attribute names, and no other object is; the XNodes by whether that image exists equal the pinned table", .needs = &.{ .object, .node }, .reads = &.{ .record, .section, .image, .class, .attribute }, .check = xnodesDrawnFromImages, .key = .named, .key_name = xnodeImageName, .pins = &.{
        .{ .key = "image", .count = 133 },
    } },
    .{ .name = "node_terminals_owned", .statement = "the terminals are the nodes' runs back to back, each naming its node and its place", .needs = &.{ .node, .terminal }, .check = nodeTerminalsOwned },
    .{ .name = "wire_ends_owned", .statement = "every wire end names its wire, an object of its oid and a terminal of a node on that object, and a wire's source is one of its ends", .needs = &.{ .wire, .wire_end, .terminal, .object }, .check = wireEndsOwned },
    .{ .name = "wire_segments_placed", .statement = "a wire has segments exactly when it has a route, every segment is horizontal or vertical, and an end's drawn point is a segment of its own wire", .needs = &.{ .wire, .wire_end, .wire_segment }, .check = wireSegmentsPlaced },
    .{ .name = "constant_bodies_beside_labels", .statement = "an object under a constant whose shown label lies inside its bounds is drawn at a rectangle that with that label spans exactly those bounds; the number of such objects equals the pinned count", .needs = &.{ .object, .label, .draw }, .check = constantBodiesBesideLabels, .key = .hex, .pins = &.{
        .{ .key = "0x0", .count = 4356 },
    } },
    .{ .name = "wire_fidelities", .statement = "the number of wires of each route fidelity equals the pinned table", .needs = &.{.wire}, .check = wireFidelities, .key = .enumeration, .key_enum = "lw_route_fidelity", .pins = &.{
        .{ .key = "route_none", .count = 34985 },
        .{ .key = "route_walked", .count = 163945 },
        .{ .key = "route_closed", .count = 275187 },
        .{ .key = "route_stub", .count = 5738 },
    } },
    .{ .name = "wire_end_placements", .statement = "the number of wire ends of each placement equals the pinned table", .needs = &.{.wire_end}, .check = wireEndPlacements, .key = .enumeration, .key_enum = "lw_end_placement", .pins = &.{
        .{ .key = "end_none", .count = 75842 },
        .{ .key = "end_route", .count = 842678 },
        .{ .key = "end_face", .count = 46053 },
        .{ .key = "end_centre", .count = 32309 },
        .{ .key = "end_closing", .count = 2645 },
        .{ .key = "end_stub_straight", .count = 9640 },
        .{ .key = "end_stub_bent", .count = 1836 },
    } },
    .{ .name = "wire_type_codes", .statement = "the number of wires recording each type code equals the pinned table", .needs = &.{.wire}, .check = wireTypeCodes, .key = .hex, .pins = &.{
        .{ .key = "0x0", .count = 23 },
        .{ .key = "0x1", .count = 219 },
        .{ .key = "0x2", .count = 10467 },
        .{ .key = "0x3", .count = 39676 },
        .{ .key = "0x4", .count = 592 },
        .{ .key = "0x5", .count = 4646 },
        .{ .key = "0x6", .count = 10391 },
        .{ .key = "0x7", .count = 14958 },
        .{ .key = "0x8", .count = 3641 },
        .{ .key = "0x9", .count = 493 },
        .{ .key = "0xa", .count = 12383 },
        .{ .key = "0xb", .count = 312 },
        .{ .key = "0xc", .count = 16 },
        .{ .key = "0xd", .count = 118 },
        .{ .key = "0xe", .count = 3 },
        .{ .key = "0x21", .count = 43617 },
        .{ .key = "0x30", .count = 93036 },
        .{ .key = "0x32", .count = 15284 },
        .{ .key = "0x33", .count = 886 },
        .{ .key = "0x37", .count = 1844 },
        .{ .key = "0x50", .count = 137879 },
        .{ .key = "0x51", .count = 10320 },
        .{ .key = "0x53", .count = 4345 },
        .{ .key = "0x54", .count = 1435 },
        .{ .key = "0x5f", .count = 29 },
        .{ .key = "0x70", .count = 66077 },
        .{ .key = "0x71", .count = 6119 },
        .{ .key = "0x73", .count = 59 },
        .{ .key = "0x74", .count = 262 },
        .{ .key = "0xff", .count = 703 },
    } },
    .{ .name = "wire_depth_in_range", .statement = "every wire that records its type code records a depth from 1 to 6", .expect = .{ .documents = 2, .violations = 2, .reason = "two DCAF editor VIs each carry a wire whose lastSignalKind gives depth 7" }, .needs = &.{.wire}, .check = wireDepthInRange },
    .{ .name = "structure_frames_owned", .statement = "the frames are the structures' runs, each naming its structure and place, then the top frames; a structure shows and defaults to frames of its own", .needs = &.{ .structure, .frame }, .check = structureFramesOwned },
    .{ .name = "top_frames_are_diagrams", .statement = "every diagram root has one top frame, a frame object whose parent is that root", .needs = &.{ .frame, .object }, .check = topFramesAreDiagrams },
    .{ .name = "case_frames_reachable", .statement = "every frame of a case structure with selector values has values or is the default", .needs = &.{ .structure, .frame }, .check = caseFramesReachable },
    .{ .name = "case_range_counts_stated", .statement = "the selectNRightType of a case structure counts the selector ranges of its frames", .needs = &.{ .structure, .frame, .object, .record, .attribute }, .check = caseRangeCountsStated },
    .{ .name = "node_kinds_link", .statement = "a structure, constant or panel terminal names the row it stands for, a border node names a terminal on a border or, when no terminal lies on it, none, and a control's diagram terminal names it back", .needs = &.{ .node, .structure, .constant, .control, .terminal }, .check = nodeKindsLink },
    .{ .name = "node_kinds", .statement = "the number of nodes of each kind equals the pinned table", .needs = &.{.node}, .check = nodeKinds, .key = .enumeration, .key_enum = "lw_node_kind", .pins = &.{
        .{ .key = "node_other", .count = 44322 },
        .{ .key = "node_primitive", .count = 53398 },
        .{ .key = "node_sub_vi", .count = 52023 },
        .{ .key = "node_structure", .count = 28979 },
        .{ .key = "node_constant", .count = 61872 },
        .{ .key = "node_foreign_call", .count = 1231 },
        .{ .key = "node_panel_terminal", .count = 50480 },
        .{ .key = "node_border", .count = 2194 },
        .{ .key = "node_xnode", .count = 133 },
    } },
    .{ .name = "structure_kinds", .statement = "the number of structures of each kind equals the pinned table", .needs = &.{.structure}, .check = structureKinds, .key = .enumeration, .key_enum = "lw_structure_kind", .pins = &.{
        .{ .key = "structure_for", .count = 5972 },
        .{ .key = "structure_while", .count = 2032 },
        .{ .key = "structure_case", .count = 16708 },
        .{ .key = "structure_stacked_sequence", .count = 498 },
        .{ .key = "structure_flat_sequence", .count = 805 },
        .{ .key = "structure_disable", .count = 1465 },
        .{ .key = "structure_event", .count = 532 },
        .{ .key = "structure_timed_loop", .count = 6 },
        .{ .key = "structure_in_place", .count = 960 },
        .{ .key = "structure_math_script", .count = 1 },
    } },
    .{ .name = "terminal_roles", .statement = "the number of terminals of each role equals the pinned table", .needs = &.{.terminal}, .check = terminalRoles, .key = .enumeration, .key_enum = "lw_terminal_role", .pins = &.{
        .{ .key = "terminal_plain", .count = 1088160 },
        .{ .key = "terminal_tunnel", .count = 435813 },
        .{ .key = "terminal_shift_left", .count = 15469 },
        .{ .key = "terminal_shift_right", .count = 15358 },
        .{ .key = "terminal_iteration", .count = 8006 },
        .{ .key = "terminal_count", .count = 11943 },
        .{ .key = "terminal_loop_condition", .count = 2704 },
        .{ .key = "terminal_tunnel_condition", .count = 1390 },
        .{ .key = "terminal_selector", .count = 59296 },
        .{ .key = "terminal_sequence_tunnel", .count = 11891 },
        .{ .key = "terminal_frame_tunnel", .count = 2752 },
        .{ .key = "terminal_in_place_array", .count = 652 },
        .{ .key = "terminal_in_place_index", .count = 198 },
        .{ .key = "terminal_in_place_element", .count = 954 },
    } },
    .{ .name = "constant_kinds", .statement = "the number of constants of each kind equals the pinned table", .needs = &.{.constant}, .check = constantKinds, .key = .enumeration, .key_enum = "lw_constant_kind", .pins = &.{
        .{ .key = "constant_undecoded", .count = 8675 },
        .{ .key = "constant_integer", .count = 33128 },
        .{ .key = "constant_float", .count = 2491 },
        .{ .key = "constant_boolean", .count = 8713 },
        .{ .key = "constant_text", .count = 24278 },
        .{ .key = "constant_path", .count = 599 },
        .{ .key = "constant_array", .count = 2536 },
    } },
    .{ .name = "typed_path_constants", .statement = "a constant whose type resolves to a path is read by that type as a path whose text is the body of the flattened path it holds, and no other typed constant is a path; the typed path constants equal the pinned count", .needs = &.{.constant}, .reads = &.{ .type, .type_view }, .check = typedPathConstants, .key = .hex, .pins = &.{
        .{ .key = "0x0", .count = 599 },
    } },
    .{ .name = "constant_booleans_binary", .statement = "every boolean constant is 0 or 1", .needs = &.{.constant}, .check = constantBooleansBinary },
    .{ .name = "constant_elements_owned", .statement = "only an array constant has elements, as many as the product of its dimensions, and they stand for no object", .needs = &.{ .constant, .derived_word }, .check = constantElementsOwned },
    .{ .name = "draw_rows_grouped", .statement = "the draw rows of each diagram and panel are contiguous, the diagrams first", .needs = &.{ .draw, .object }, .check = drawRowsGrouped },
    .{ .name = "draw_rows_say_what", .statement = "a draw row names a wire exactly when it is a wire terminal square, a glyph only when it is a glyph, and a target only when it is an arrow", .needs = &.{.draw}, .check = drawRowsSayWhat },
    .{ .name = "selector_strips_on_structures", .statement = "a selector label strip is drawn only for a label a structure holds", .needs = &.{ .draw, .object }, .check = selectorStripsOnStructures },
    .{ .name = "link_paths_name_links", .statement = "there is one link path per path part of a link, in link and part order", .needs = &.{ .link, .link_part, .link_path }, .check = linkPathsNameLinks },
    .{ .name = "link_names_name_links", .statement = "there is one link name per link, in link order, holding the texts of its first name part, none when it has none", .needs = &.{ .link, .link_part, .link_name }, .check = linkNamesNameLinks },
    .{ .name = "basic_snippet_routes", .statement = "the wires of the snippet basic.png run along the segments pinned for it", .needs = &.{.wire_segment}, .check = basicSnippetRoutes, .finish = basicSnippetRoutesFinish },
};
