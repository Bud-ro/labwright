const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const c = law.c;
const types = law.types;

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
        if (law.classOf(o) == null) ctx.count(law.tallyKey(o.heap) << class_shift | o.class_code, 1);
    }
}

fn classesOccur(ctx: *Ctx) void {
    for (ctx.rows(.object)) |o| ctx.count(law.tallyKey(o.heap) << class_shift | o.class_code, 1);
}

fn classesOccurFinish(ctx: *Ctx) void {
    if (!law.pinned_run) return;
    for (ctx.rows(.class), 0..) |k, i| {
        if (k.standing == .unnamed) continue;
        if (!ctx.state.tallies.contains(law.tallyKey(k.heap.value) << class_shift | k.code)) ctx.fail(.class, i, "{s} class 0x{x} \"{s}\" occurs in no document", .{ @tagName(k.heap.value), k.code, law.catalogueText(k.name) });
    }
    ctx.state.tallies.clearRetainingCapacity();
}

fn rolesFollowCatalogue(ctx: *Ctx) void {
    _ = ctx.rows(.class);
    for (ctx.rows(.object), 0..) |o, i| {
        const k = law.classOf(o) orelse continue;
        if (k.role.value == .unknown or o.role == k.role.value) continue;
        ctx.fail(.object, i, "a {s} with role {t}, its class's {t}", .{ law.catalogueText(k.key), o.role, k.role.value });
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
            if (isCaptionText(text) and o.label.len == 0) ctx.fail(.object, i, "a caption of {d} bytes and no label", .{text.len});
            break;
        }
    }
}

fn objectTreeNests(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    for (o, 0..) |x, i| {
        if (x.end <= i or x.end > o.len) ctx.fail(.object, i, "end {d}", .{x.end});
        if (x.parent == .none) {
            if (x.depth != 0) ctx.fail(.object, i, "a root at depth {d}", .{x.depth});
            continue;
        }
        const p = x.parent.at(o);
        if (@backingInt(x.parent) >= i or x.end > p.end) ctx.fail(.object, i, "outside its parent {d}", .{x.parent});
        if (x.depth != p.depth + 1) ctx.fail(.object, i, "depth {d} under a parent at depth {d}", .{ x.depth, p.depth });
        if (x.heap != p.heap) ctx.fail(.object, i, "in heap {d} under a parent in heap {d}", .{ x.heap, p.heap });
    }
    for (0..o.len) |i| {
        var it = law.children(types.Object, o, @intCast(i));
        while (it.next()) |k| {
            if (!o[k].parent.is(i)) ctx.fail(.object, k, "a child of {d} whose parent is {d}", .{ i, o[k].parent });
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
        if (!o.has_bounds.set) continue;
        for ([_]i32{ o.left, o.top, o.right, o.bottom }) |b| {
            if (b < -max_coordinate or b > max_coordinate) {
                ctx.fail(.object, i, "bounds {d} {d} {d} {d}", .{ o.left, o.top, o.right, o.bottom });
                break;
            }
        }
    }
}

fn objectColorsRgb(ctx: *Ctx) void {
    for (ctx.rows(.object), 0..) |o, i| {
        for (colours(o), 0..) |colour, k| {
            if (colour != law.none and colour > rgb_max) ctx.fail(.object, i, "colour {d} is 0x{x}", .{ k, colour });
        }
    }
}

fn objectColours(ctx: *Ctx) void {
    for (ctx.rows(.object)) |o| {
        for (colours(o), 0..) |colour, k| {
            if (colour != law.none) ctx.count(law.tallyKey(o.heap) << heap_shift | @as(u64, k) << slot_shift | @intFromBool(o.has_bounds.set), 1);
        }
    }
}

fn colours(o: types.Object) [4]u32 {
    return .{ o.background, o.foreground, o.content, o.chrome };
}

fn objectsByHeap(ctx: *Ctx) void {
    for (ctx.rows(.object)) |o| ctx.count(o.heap, 1);
}

fn referencesResolve(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    for (ctx.rows(.reference), 0..) |r, i| {
        if (r.target == .none) {
            ctx.count(r.kind, 1);
        } else if (r.target.at(o).oid != r.target_oid) {
            ctx.fail(.reference, i, "target {d} has oid {d}, not {d}", .{ r.target, r.target.at(o).oid, r.target_oid });
        }
    }
}

fn boundedObjectsDrawn(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    const drawn = ctx.worker.gpa.alloc(bool, o.len) catch law.oom();
    defer ctx.worker.gpa.free(drawn);
    @memset(drawn, false);
    for (ctx.rows(.draw)) |d| drawn[@backingInt(d.object)] = true;
    for (o, drawn) |x, seen| {
        if (x.has_bounds.set and !seen) ctx.count(x.role, 1);
    }
}

const color_form_shift = 24;

fn textRunColors(ctx: *Ctx) void {
    for (ctx.rows(.text_run)) |r| ctx.count(if (r.color == law.none) 0x100 else r.color >> color_form_shift, 1);
}

const role_label = 16;
const role_caption = 82;

fn labelRoles(ctx: *Ctx) void {
    const labels = ctx.rows(.label);
    const objects = ctx.rows(.object);
    for (labels, 0..) |l, i| {
        ctx.count(l.role, 1);
        if (l.owner != objects[law.num(l.object)].parent) ctx.fail(.label, i, "owner {d}, not its object's parent", .{l.owner});
        if (l.role != role_label) continue;
        for (labels[0..i]) |x| {
            if (x.owner == l.owner and x.role == role_caption) ctx.count(@as(u64, 1) << 32, 1);
        }
        for (labels[i + 1 ..], i + 1..) |x, k| {
            if (x.owner == l.owner and x.role == role_caption) ctx.fail(.label, k, "a caption after the label {d} of the same owner", .{i});
        }
    }
}

fn summaryNamesRoots(ctx: *Ctx) void {
    const s = ctx.rows(.summary);
    const o = ctx.rows(.object);
    if (s.len != 1) return ctx.fail(.summary, law.none, "{d} rows", .{s.len});
    if (s[0].diagram.get(o)) |d| if (d.parent != .none or d.heap != .diagram) ctx.fail(.summary, 0, "diagram {d} is not a diagram root", .{s[0].diagram});
    if (s[0].panel.get(o)) |p| if (p.parent != .none or p.heap != .panel) ctx.fail(.summary, 0, "panel {d} is not a panel root", .{s[0].panel});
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
        if (l.owner != .none and l.object.at(o).heap != l.owner.at(o).heap) ctx.fail(.label, i, "labels object {d} of another heap", .{l.owner});
        const own = l.runs.of(runs);
        for (1..@max(own.len, 1)) |k| {
            if (own[k].start <= own[k - 1].start) ctx.fail(.text_run, @backingInt(l.runs.first) + @as(u32, @intCast(k)), "starts at {d} after a run at {d}", .{ own[k].start, own[k - 1].start });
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
        if (seen[@backingInt(x.object)]) ctx.fail(.object_text, i, "the texts of object {d} resume", .{x.object});
        seen[@backingInt(x.object)] = true;
    }
}

fn objectTextKinds(ctx: *Ctx) void {
    const t = ctx.rows(.object_text);
    for (t, 0..) |x, i| {
        ctx.count(x.kind, 1);
        if (x.kind != .help and x.kind != .tip) continue;
        for (t[i + 1 ..]) |y| {
            if (y.object != x.object) break;
            if (y.kind == x.kind) ctx.fail(.object_text, i, "object {d} has two texts of kind {d}", .{ x.object, x.kind });
        }
    }
}

fn helpTextsText(ctx: *Ctx) void {
    for (ctx.rows(.object_text), 0..) |t, i| {
        if (t.kind != .help and t.kind != .tip) continue;
        const bytes = ctx.bytes(t.text);
        for (bytes) |ch| if (ch < first_printable and ch != '\t' and ch != '\n' and ch != '\r') {
            var q: [256]u8 = undefined;
            ctx.fail(.object_text, i, "a help or tip of {d} bytes holds a control byte: \"{s}\"", .{ bytes.len, law.quote(&q, bytes) });
            break;
        };
    }
}

fn plotNamesText(ctx: *Ctx) void {
    for (ctx.rows(.object_text), 0..) |t, i| {
        if (t.kind != .plot_name) continue;
        const bytes = ctx.bytes(t.text);
        if (bytes.len == 0) ctx.fail(.object_text, i, "an empty plot name", .{});
        for (bytes) |ch| if (ch < first_printable or ch == delete) {
            var q: [256]u8 = undefined;
            ctx.fail(.object_text, i, "a plot name of {d} bytes holds a control byte: \"{s}\"", .{ bytes.len, law.quote(&q, bytes) });
            break;
        };
    }
}

fn nodesNameTheirDiagram(ctx: *Ctx) void {
    const objects = ctx.rows(.object);
    for (ctx.rows(.node), 0..) |n, i| {
        const g = n.diagram.get(objects);
        if (g == null or g.?.parent != .none or @backingInt(n.object) < @backingInt(n.diagram) or @backingInt(n.object) >= g.?.end) ctx.fail(.node, i, "diagram {d} is not the root that holds it", .{n.diagram});
    }
}

fn recordsAscendByHeap(ctx: *Ctx) void {
    const objects = ctx.rows(.object);
    var last: [2]?u32 = @splat(null);
    for (objects, 0..) |o, i| {
        const h = &last[@min(@backingInt(o.heap), 1)];
        const r = o.record.index().?;
        if (h.*) |before| if (r <= before) ctx.fail(.object, i, "record {d} after record {d} of its heap", .{ r, before });
        h.* = r;
    }
}

fn constantObjectsUnbounded(ctx: *Ctx) void {
    const objects = ctx.rows(.object);
    const constants = ctx.rows(.constant);
    const member = ctx.worker.gpa.alloc(bool, constants.len) catch law.oom();
    defer ctx.worker.gpa.free(member);
    @memset(member, false);
    for (constants) |k| @memset(member[law.num(k.elements.first)..][0..k.elements.count], true);
    for (constants, member, 0..) |k, nested, i| {
        if (nested) continue;
        const o = k.object.index() orelse continue;
        var bounded: u32 = 0;
        var ch = o + 1;
        while (ch < objects[o].end) : (ch = objects[ch].end) bounded += @intFromBool(objects[ch].has_bounds.set);
        if (objects[o].has_bounds.set or bounded != 1) ctx.fail(.constant, i, "its object has bounds {} and {d} bounded children", .{ objects[o].has_bounds.set, bounded });
    }
}

fn unversionedSummariesHaveNoMajor(ctx: *Ctx) void {
    for (ctx.rows(.summary), 0..) |s, i| {
        if (s.version == .none and s.major != 0) ctx.fail(.summary, i, "major {d} with no version", .{s.major});
    }
}

pub const laws = [_]law.Law{
    .{ .name = "records_ascend_by_heap", .statement = "the objects of one heap ascend by the record that opens them", .needs = &.{.object}, .check = recordsAscendByHeap },
    .{ .name = "constant_objects_unbounded", .statement = "the object of a constant that is no element of another has no bounds, and exactly one of its children has", .needs = &.{ .object, .constant }, .check = constantObjectsUnbounded },
    .{ .name = "unversioned_summaries_have_no_major", .statement = "a summary with no version has major 0", .needs = &.{.summary}, .check = unversionedSummariesHaveNoMajor },
    .{ .name = "nodes_name_their_diagram", .statement = "the diagram a node names is the root object that holds it", .needs = &.{ .node, .object }, .check = nodesNameTheirDiagram },
    .{ .name = "classes_catalogued", .statement = "every object class that occurs is catalogued for its heap; the uncatalogued ones equal the pinned table", .needs = &.{ .object, .class }, .check = classesCatalogued, .key = .hex, .pins = &.{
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
        .{ .key = "role_structure", .count = 25681 },
        .{ .key = "role_node", .count = 66338 },
        .{ .key = "role_terminal", .count = 356884 },
        .{ .key = "role_terminal_cluster", .count = 143359 },
        .{ .key = "role_wire", .count = 69571 },
        .{ .key = "role_decoration", .count = 201076 },
        .{ .key = "role_pane", .count = 1 },
        .{ .key = "role_container", .count = 296 },
        .{ .key = "role_part", .count = 670956 },
    } },
    .{ .name = "text_run_colors", .statement = "the font runs by the high byte of their colour (0x100 for none) equal the pinned table", .needs = &.{.text_run}, .check = textRunColors, .key = .hex, .pins = &.{
        .{ .key = "0x0", .count = 5224 },
        .{ .key = "0x1", .count = 8743 },
        .{ .key = "0x100", .count = 154398 },
    } },
    .{ .name = "label_roles", .statement = "a label's owner is its object's parent; the labels by partRole (0xffffffff when absent) equal the pinned table, and of an owner with a label of role 16 and one of role 82, the 82 comes first, the owners so counted under 0x100000000 equal the pinned count", .needs = &.{ .label, .object }, .check = labelRoles, .key = .hex, .pins = &.{
        .{ .key = "0x1", .count = 2 },
        .{ .key = "0xb", .count = 70646 },
        .{ .key = "0x10", .count = 403254 },
        .{ .key = "0x19", .count = 313 },
        .{ .key = "0x1b", .count = 1275 },
        .{ .key = "0x41", .count = 198 },
        .{ .key = "0x50", .count = 18724 },
        .{ .key = "0x52", .count = 5500 },
        .{ .key = "0x54", .count = 1671 },
        .{ .key = "0x5c", .count = 124 },
        .{ .key = "0x5e", .count = 1121 },
        .{ .key = "0x1f45", .count = 108 },
        .{ .key = "0x1f58", .count = 1290 },
        .{ .key = "0x1f5c", .count = 82 },
        .{ .key = "0xffffffff", .count = 22217 },
        .{ .key = "0x100000000", .count = 5500 },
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
        .{ .key = "object_text_property_item", .count = 10565 },
    } },
    .{ .name = "object_texts_contiguous", .statement = "the texts of one object are contiguous rows", .needs = &.{ .object_text, .object }, .check = objectTextsContiguous },
};
