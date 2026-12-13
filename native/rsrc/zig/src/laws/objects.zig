const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const c = law.c;
const rows = law.rows;

const class_shift = 16;
const max_coordinate = 200000;
const rgb_max = 0xffffff;
const heap_shift = 8;
const slot_shift = 1;
const first_printable = 0x20;
const delete = 0x7f;

fn classesCatalogued(ctx: *Ctx) void {
    _ = ctx.rows(.class);
    for (ctx.rows(.object)) |o| {
        if (law.classOf(o) == null) ctx.count(@as(u64, o.heap) << class_shift | o.class_code, 1);
    }
}

fn classesOccur(ctx: *Ctx) void {
    for (ctx.rows(.object)) |o| ctx.count(@as(u64, o.heap) << class_shift | o.class_code, 1);
}

fn classesOccurFinish(ctx: *Ctx) void {
    if (!law.pinned_run) return;
    for (ctx.rows(.class), 0..) |k, i| {
        if (k.standing == c.LW_UNNAMED) continue;
        if (!ctx.state.tallies.contains(@as(u64, k.heap) << class_shift | k.code)) ctx.fail(.class, @intCast(i), "{s} class 0x{x} \"{s}\" occurs in no document", .{ if (k.heap == c.LW_HEAP_DIAGRAM) "diagram" else "panel", k.code, law.catalogueText(k.name) });
    }
    ctx.state.tallies.clearRetainingCapacity();
}

fn rolesFollowCatalogue(ctx: *Ctx) void {
    _ = ctx.rows(.class);
    for (ctx.rows(.object), 0..) |o, i| {
        const k = law.classOf(o) orelse continue;
        if (k.role == c.LW_ROLE_UNKNOWN or o.role == k.role) continue;
        ctx.fail(.object, @intCast(i), "a {s} with role {s}, its class's {s}", .{ law.catalogueText(k.key), law.enumName("lw_class_role", o.role) orelse "?", law.enumName("lw_class_role", k.role) orelse "?" });
    }
}

fn isCaptionText(bytes: []const u8) bool {
    if (bytes.len == 0) return false;
    for (bytes) |ch| {
        if (ch < first_printable and ch != '\t' and ch != '\n' and ch != '\r') return false;
    }
    return true;
}

fn captionsLabel(ctx: *Ctx) void {
    _ = ctx.rows(.attribute);
    const records = ctx.rows(.record);
    for (ctx.rows(.object), 0..) |o, i| {
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (!law.isOpcode(records[k], law.named.caption)) continue;
            const text = ctx.bytes(.{ .at = records[k].value, .len = records[k].extent });
            if (isCaptionText(text) and o.label.len == 0) ctx.fail(.object, @intCast(i), "a caption of {d} bytes and no label", .{text.len});
            break;
        }
    }
}

fn objectTreeNests(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    for (o, 0..) |x, i| {
        if (x.end <= i or x.end > o.len) ctx.fail(.object, @intCast(i), "end {d}", .{x.end});
        if (x.parent == law.none) {
            if (x.depth != 0) ctx.fail(.object, @intCast(i), "a root at depth {d}", .{x.depth});
            continue;
        }
        const p = o[x.parent];
        if (x.parent >= i or x.end > p.end) ctx.fail(.object, @intCast(i), "outside its parent {d}", .{x.parent});
        if (x.depth != p.depth + 1) ctx.fail(.object, @intCast(i), "depth {d} under a parent at depth {d}", .{ x.depth, p.depth });
        if (x.heap != p.heap) ctx.fail(.object, @intCast(i), "in heap {d} under a parent in heap {d}", .{ x.heap, p.heap });
    }
    for (0..o.len) |i| {
        var it = law.children(rows.Object, o, @intCast(i));
        while (it.next()) |k| {
            if (o[k].parent != i) ctx.fail(.object, k, "a child of {d} whose parent is {d}", .{ i, o[k].parent });
        }
    }
}

fn lessU32(_: void, a: u32, b: u32) bool {
    return a < b;
}

fn objectIdsUnique(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    if (o.len < 2) return;
    const ids = ctx.worker.gpa.alloc(u32, o.len) catch law.oom();
    defer ctx.worker.gpa.free(ids);
    for (ids, o) |*id, x| id.* = x.oid;
    std.mem.sort(u32, ids, {}, lessU32);
    for (1..ids.len) |i| {
        if (ids[i] == ids[i - 1] and (i == 1 or ids[i - 2] != ids[i])) ctx.fail(.object, law.none, "oid {d} is held by more than one object", .{ids[i]});
    }
}

fn objectBoundsSane(ctx: *Ctx) void {
    for (ctx.rows(.object), 0..) |o, i| {
        if (o.has_bounds == 0) continue;
        for (o.bounds) |b| {
            if (b < -max_coordinate or b > max_coordinate) {
                ctx.fail(.object, @intCast(i), "bounds {d} {d} {d} {d}", .{ o.bounds[0], o.bounds[1], o.bounds[2], o.bounds[3] });
                break;
            }
        }
    }
}

fn objectColorsRgb(ctx: *Ctx) void {
    for (ctx.rows(.object), 0..) |o, i| {
        for (o.colors, 0..) |colour, k| {
            if (colour != law.none and colour > rgb_max) ctx.fail(.object, @intCast(i), "colour {d} is 0x{x}", .{ k, colour });
        }
    }
}

fn objectColours(ctx: *Ctx) void {
    for (ctx.rows(.object)) |o| {
        for (o.colors, 0..) |colour, k| {
            if (colour != law.none) ctx.count(@as(u64, o.heap) << heap_shift | @as(u64, k) << slot_shift | @intFromBool(o.has_bounds != 0), 1);
        }
    }
}

fn objectsByHeap(ctx: *Ctx) void {
    for (ctx.rows(.object)) |o| ctx.count(o.heap, 1);
}

fn referencesResolve(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    for (ctx.rows(.reference), 0..) |r, i| {
        if (r.target == law.none) {
            ctx.count(r.kind, 1);
        } else if (o[r.target].oid != r.target_oid) {
            ctx.fail(.reference, @intCast(i), "target {d} has oid {d}, not {d}", .{ r.target, o[r.target].oid, r.target_oid });
        }
    }
}

fn boundedObjectsDrawn(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    const drawn = ctx.worker.gpa.alloc(bool, o.len) catch law.oom();
    defer ctx.worker.gpa.free(drawn);
    @memset(drawn, false);
    for (ctx.rows(.draw)) |d| drawn[d.object] = true;
    for (o, drawn) |x, seen| {
        if (x.has_bounds != 0 and !seen) ctx.count(x.role, 1);
    }
}

fn summaryNamesRoots(ctx: *Ctx) void {
    const s = ctx.rows(.summary);
    const o = ctx.rows(.object);
    if (s.len != 1) return ctx.fail(.summary, law.none, "{d} rows", .{s.len});
    if (s[0].diagram != law.none and (o[s[0].diagram].parent != law.none or o[s[0].diagram].heap != c.LW_HEAP_DIAGRAM)) ctx.fail(.summary, 0, "diagram {d} is not a diagram root", .{s[0].diagram});
    if (s[0].panel != law.none and (o[s[0].panel].parent != law.none or o[s[0].panel].heap != c.LW_HEAP_PANEL)) ctx.fail(.summary, 0, "panel {d} is not a panel root", .{s[0].panel});
}

fn librarySummariesUnnamed(ctx: *Ctx) void {
    if (ctx.rows(.file)[0].kind != law.fourcc("LVAR")) return;
    const s = ctx.rows(.summary)[0];
    if (s.name.len != 0 or s.title.len != 0) ctx.fail(.summary, 0, "a library named {d} bytes, titled {d}", .{ s.name.len, s.title.len });
}

fn labelsOwned(ctx: *Ctx) void {
    const runs = ctx.rows(.text_run);
    const o = ctx.rows(.object);
    for (ctx.rows(.label), 0..) |l, i| {
        if (l.owner != law.none and o[l.object].heap != o[l.owner].heap) ctx.fail(.label, @intCast(i), "labels object {d} of another heap", .{l.owner});
        if (l.runs_count < 2) continue;
        for (1..l.runs_count) |k| {
            const at = l.runs_first + k;
            if (runs[at].start <= runs[at - 1].start) ctx.fail(.text_run, @intCast(at), "starts at {d} after a run at {d}", .{ runs[at].start, runs[at - 1].start });
        }
    }
}

fn objectTextsContiguous(ctx: *Ctx) void {
    const t = ctx.rows(.object_text);
    const o = ctx.rows(.object);
    const seen = ctx.worker.gpa.alloc(bool, o.len) catch law.oom();
    defer ctx.worker.gpa.free(seen);
    @memset(seen, false);
    for (t, 0..) |x, i| {
        if (i > 0 and t[i - 1].object == x.object) continue;
        if (seen[x.object]) ctx.fail(.object_text, @intCast(i), "the texts of object {d} resume", .{x.object});
        seen[x.object] = true;
    }
}

fn objectTextKinds(ctx: *Ctx) void {
    const t = ctx.rows(.object_text);
    for (t, 0..) |x, i| {
        ctx.count(x.kind, 1);
        if (x.kind != c.LW_OBJECT_TEXT_HELP and x.kind != c.LW_OBJECT_TEXT_TIP) continue;
        for (t[i + 1 ..]) |y| {
            if (y.object != x.object) break;
            if (y.kind == x.kind) ctx.fail(.object_text, @intCast(i), "object {d} has two texts of kind {d}", .{ x.object, x.kind });
        }
    }
}

fn helpTextsText(ctx: *Ctx) void {
    for (ctx.rows(.object_text), 0..) |t, i| {
        if (t.kind != c.LW_OBJECT_TEXT_HELP and t.kind != c.LW_OBJECT_TEXT_TIP) continue;
        const bytes = ctx.bytes(t.text);
        for (bytes) |ch| if (ch < first_printable and ch != '\t' and ch != '\n' and ch != '\r') {
            var q: [256]u8 = undefined;
            ctx.fail(.object_text, @intCast(i), "a help or tip of {d} bytes holds a control byte: \"{s}\"", .{ bytes.len, law.quote(&q, bytes) });
            break;
        };
    }
}

fn plotNamesText(ctx: *Ctx) void {
    for (ctx.rows(.object_text), 0..) |t, i| {
        if (t.kind != c.LW_OBJECT_TEXT_PLOT_NAME) continue;
        const bytes = ctx.bytes(t.text);
        if (bytes.len == 0) ctx.fail(.object_text, @intCast(i), "an empty plot name", .{});
        for (bytes) |ch| if (ch < first_printable or ch == delete) {
            var q: [256]u8 = undefined;
            ctx.fail(.object_text, @intCast(i), "a plot name of {d} bytes holds a control byte: \"{s}\"", .{ bytes.len, law.quote(&q, bytes) });
            break;
        };
    }
}

fn nodesNameTheirDiagram(ctx: *Ctx) void {
    const objects = ctx.rows(.object);
    for (ctx.rows(.node), 0..) |n, i| {
        const g = n.diagram;
        if (g >= objects.len or objects[g].parent != law.none or n.object < g or n.object >= objects[g].end) ctx.fail(.node, @intCast(i), "diagram {d} is not the root that holds it", .{g});
    }
}

pub const laws = [_]law.Law{
    .{ .name = "nodes_name_their_diagram", .statement = "the diagram a node names is the root object that holds it", .needs = &.{ .node, .object }, .check = nodesNameTheirDiagram },
    .{ .name = "classes_catalogued", .statement = "every object class that occurs is catalogued for its heap; the uncatalogued ones equal the pinned table", .needs = &.{ .object, .class }, .check = classesCatalogued, .key = .hex, .pins = &.{
        .{ .key = "0x189", .count = 9 },
        .{ .key = "0x18a", .count = 18 },
    } },
    .{ .name = "catalogued_classes_occur", .statement = "every named class of the catalogue occurs in some document", .needs = &.{ .object, .class }, .check = classesOccur, .finish = classesOccurFinish },
    .{ .name = "object_roles_follow_catalogue", .statement = "an object of a class with a catalogued role has that role", .needs = &.{ .object, .class }, .check = rolesFollowCatalogue },
    .{ .name = "captions_label", .statement = "an object whose first caption record holds text, bytes below 0x20 aside from tab, line feed and carriage return, has a label", .needs = &.{ .object, .record, .attribute }, .check = captionsLabel },
    .{ .name = "object_tree_nests", .statement = "every object lies inside its parent, one level deeper, in the same heap, and is reached by stepping over its siblings", .needs = &.{.object}, .check = objectTreeNests },
    .{ .name = "object_ids_unique", .statement = "no two objects of a document share an oid", .needs = &.{.object}, .check = objectIdsUnique },
    .{ .name = "object_bounds_sane", .statement = "every bounded object lies within 200000 of the origin", .needs = &.{.object}, .check = objectBoundsSane },
    .{ .name = "object_colors_rgb", .statement = "every object colour is absent or a 24-bit RGB value", .needs = &.{.object}, .check = objectColorsRgb },
    .{ .name = "object_colours", .statement = "the number of colours by heap, slot and whether the object is bounded equals the pinned table", .needs = &.{.object}, .check = objectColours, .key = .hex, .pins = &.{
        .{ .key = "0x0", .count = 69571 },
        .{ .key = "0x1", .count = 452570 },
        .{ .key = "0x3", .count = 245576 },
        .{ .key = "0x4", .count = 160 },
        .{ .key = "0x5", .count = 168654 },
        .{ .key = "0x7", .count = 6017 },
        .{ .key = "0x101", .count = 636531 },
        .{ .key = "0x103", .count = 603099 },
        .{ .key = "0x105", .count = 96978 },
        .{ .key = "0x107", .count = 1402 },
    } },
    .{ .name = "objects_by_heap", .statement = "the number of objects of each heap kind equals the pinned table", .needs = &.{.object}, .check = objectsByHeap, .key = .enumeration, .key_enum = "lw_heap_kind", .pins = &.{
        .{ .key = "heap_diagram", .count = 4544421 },
        .{ .key = "heap_panel", .count = 1609305 },
    } },
    .{ .name = "references_resolve", .statement = "every resolved reference names an object of its oid; the unresolved ones, by kind, equal the pinned table", .needs = &.{ .reference, .object }, .check = referencesResolve, .key = .hex, .pins = &.{
        .{ .key = "0x19", .count = 2507 },
    } },
    .{ .name = "bounded_objects_drawn", .statement = "the bounded objects with no draw row, by role, equal the pinned table", .needs = &.{ .object, .draw }, .check = boundedObjectsDrawn, .key = .enumeration, .key_enum = "lw_class_role", .pins = &.{
        .{ .key = "role_unknown", .count = 1384 },
        .{ .key = "role_root", .count = 10067 },
        .{ .key = "role_structure", .count = 28426 },
        .{ .key = "role_node", .count = 66642 },
        .{ .key = "role_terminal", .count = 364992 },
        .{ .key = "role_terminal_cluster", .count = 143359 },
        .{ .key = "role_wire", .count = 39538 },
        .{ .key = "role_decoration", .count = 197351 },
        .{ .key = "role_pane", .count = 1 },
        .{ .key = "role_container", .count = 296 },
        .{ .key = "role_part", .count = 670961 },
    } },
    .{ .name = "summary_names_roots", .statement = "a document has one summary, whose diagram and panel are roots of their heaps", .needs = &.{ .summary, .object }, .check = summaryNamesRoots },
    .{ .name = "library_summaries_unnamed", .statement = "the summary of a library has no name and no title", .needs = &.{ .file, .summary }, .check = librarySummariesUnnamed },
    .{ .name = "labels_owned", .statement = "a label and what it labels are in one heap, and its runs start in ascending order", .needs = &.{ .label, .text_run, .object }, .check = labelsOwned },
    .{ .name = "plot_names_text", .statement = "every plot name row is non-empty and holds no control byte", .needs = &.{.object_text}, .check = plotNamesText },
    .{ .name = "help_texts_text", .statement = "no help or tip row holds a byte below 0x20 aside from tab, line feed and carriage return", .needs = &.{.object_text}, .check = helpTextsText },
    .{ .name = "object_text_kinds", .statement = "an object has at most one description and one tip, and the texts of each kind equal the pinned table", .needs = &.{.object_text}, .check = objectTextKinds, .key = .enumeration, .key_enum = "lw_object_text_kind", .pins = &.{
        .{ .key = "object_text_help", .count = 60764 },
        .{ .key = "object_text_tip", .count = 773 },
        .{ .key = "object_text_format", .count = 4442 },
        .{ .key = "object_text_plot_name", .count = 3013 },
        .{ .key = "object_text_symbol", .count = 6766 },
        .{ .key = "object_text_method", .count = 2737 },
        .{ .key = "object_text_item_label", .count = 1177 },
        .{ .key = "object_text_item", .count = 365749 },
        .{ .key = "object_text_listed", .count = 12685 },
    } },
    .{ .name = "object_texts_contiguous", .statement = "the texts of one object are contiguous rows", .needs = &.{ .object_text, .object }, .check = objectTextsContiguous },
};
