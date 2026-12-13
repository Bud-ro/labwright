const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const c = law.c;

const code_void = 0;
const text_label = 0x000a;

fn controlsOnPanels(ctx: *Ctx) void {
    const controls = ctx.rows(.control);
    const o = ctx.rows(.object);
    const p = ctx.rows(.pane_slot);
    for (controls, 0..) |k, i| {
        const at: u32 = @intCast(i);
        if (k.object.at(o).heap != .panel) ctx.fail(.control, at, "object {d} is not on a panel", .{k.object});
        if (k.display != .none and k.display.at(o).heap != .panel) ctx.fail(.control, at, "display {d} is not on a panel", .{k.display});
        if (k.pane_terminal != .none and (k.pane_terminal.get(p) == null or !k.pane_terminal.at(p).control.is(i))) ctx.fail(.control, at, "pane slot {d} does not name it back", .{k.pane_terminal});
    }
    for (p, 0..) |s, i| {
        if (s.control != .none and !s.control.at(controls).pane_terminal.is(i)) ctx.fail(.pane_slot, i, "control {d} is at pane slot {d}", .{ s.control, s.control.at(controls).pane_terminal });
    }
}

fn controlsDisplayed(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    for (ctx.rows(.control), 0..) |k, i| {
        if (k.display != .none) continue;
        var child = @backingInt(k.object) + 1;
        while (child < k.object.at(o).end) : (child = o[child].end) {
            const drawn = o[child].role == .control or o[child].role == .container;
            if (drawn and o[child].has_bounds.set) break ctx.fail(.control, i, "no display, while its object's child {d} is a bounded control or container", .{child});
        }
    }
}

fn hiddenLabelsUndrawn(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    const labels = ctx.rows(.label);
    for (labels) |l| {
        if (l.flags.hidden and l.object.at(o).class_code != text_label) ctx.fail(.label, law.none, "object {d} of class {d} is a hidden label", .{ l.object, l.object.at(o).class_code });
    }
    var hidden = std.DynamicBitSetUnmanaged.initEmpty(ctx.worker.gpa, o.len) catch law.oom();
    defer hidden.deinit(ctx.worker.gpa);
    for (labels) |l| if (l.flags.hidden) hidden.set(@backingInt(l.object));
    for (ctx.rows(.draw), 0..) |d, i| {
        if (hidden.isSet(@backingInt(d.object))) ctx.fail(.draw, i, "draws the hidden label {d}", .{d.object});
    }
}

fn paneSlotsBound(ctx: *Ctx) void {
    const types = ctx.rows(.type);
    for (ctx.rows(.pane_slot), 0..) |s, i| {
        if (s.type != .none and s.type.at(types).code != code_void and s.control == .none) ctx.fail(.pane_slot, i, "type {d} and no control", .{s.type});
    }
}

fn paneSlotTypesAgree(ctx: *Ctx) void {
    const controls = ctx.rows(.control);
    for (ctx.rows(.pane_slot), 0..) |s, i| {
        if (s.control != .none and s.type != .none and s.control.at(controls).type != s.type) ctx.fail(.pane_slot, i, "type {d}, its control {d} type {d}", .{ s.type, s.control, s.control.at(controls).type });
    }
}

fn paneSlotLabelsAgree(ctx: *Ctx) void {
    const controls = ctx.rows(.control);
    const types = ctx.rows(.type);
    for (ctx.rows(.pane_slot), 0..) |s, i| {
        if (s.control == .none or s.type == .none or s.control.at(controls).type == .none) continue;
        const a = ctx.bytes(s.type.at(types).label);
        const b = ctx.bytes(s.control.at(controls).type.at(types).label);
        var x: [64]u8 = undefined;
        var y: [64]u8 = undefined;
        if (!std.mem.eql(u8, a, b)) ctx.fail(.pane_slot, i, "labelled \"{s}\", its control's type \"{s}\"", .{ law.quote(&x, a), law.quote(&y, b) });
    }
}

const pane_class = 0x11c;
const cluster_class = 0x53;
const pane_members = 0x14e;
const pane_origin = 0xd0;
const bounds_opcode = 0x2d;

fn paneLayoutPrecedesMembers(ctx: *Ctx) void {
    const records = ctx.heapRecords();
    for (ctx.rows(.object), 0..) |o, i| {
        if (o.heap != .panel or o.class_code != pane_class) continue;
        var list: ?u32 = null;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            const r = records[k];
            if (r.shape == .list and r.id == pane_members and list == null) list = k;
            const layout = (r.shape == .bytes and r.form.opcode and r.id == bounds_opcode) or (r.shape == .number and r.id == pane_origin);
            if (layout) if (list) |l| ctx.fail(.object, i, "record {d} of its layout follows its member list at {d}", .{ k, l });
        }
    }
}

fn clusterPaneMembersInside(ctx: *Ctx) void {
    const objects = ctx.rows(.object);
    const records = ctx.heapRecords();
    for (objects, 0..) |p, i| {
        if (p.heap != .panel or p.class_code != pane_class or !p.has_bounds.set or p.parent.at(objects).class_code != cluster_class) continue;
        var it = law.ownRecords(records, p);
        var list_end: u32 = 0;
        while (it.next()) |k| {
            const r = records[k];
            if (r.shape == .list and r.id == pane_members) list_end = r.end;
            if (r.shape != .object or k >= list_end) continue;
            const m = for (objects[i + 1 .. p.end], i + 1..) |o, row| {
                if (o.record.is(k)) break row;
            } else continue;
            if (!objects[m].has_bounds.set) continue;
            const b = objects[m];
            const inside = b.left >= p.left and b.top >= p.top and b.right <= p.right and b.bottom <= p.bottom;
            ctx.count(@intFromBool(inside), 1);
        }
    }
}

const panel_root_class = 0x4c;

const RootMember = enum(u64) { other_outside, other_inside, chrome_outside, chrome_inside, label_outside, label_inside };

fn rootPaneMembersInside(ctx: *Ctx) void {
    const objects = ctx.rows(.object);
    const records = ctx.heapRecords();
    for (objects, 0..) |p, i| {
        if (p.heap != .panel or p.class_code != pane_class or !p.has_bounds.set or p.parent == .none or p.parent.at(objects).class_code != panel_root_class) continue;
        var it = law.ownRecords(records, p);
        var list_end: u32 = 0;
        while (it.next()) |k| {
            const r = records[k];
            if (r.shape == .list and r.id == pane_members) list_end = r.end;
            if (r.shape != .object or k >= list_end) continue;
            const m = for (objects[i + 1 .. p.end], i + 1..) |o, row| {
                if (o.record.is(k)) break row;
            } else continue;
            const b = objects[m];
            if (!b.has_bounds.set) continue;
            const inside = b.left >= p.left and b.top >= p.top and b.right <= p.right and b.bottom <= p.bottom;
            const kind: u64 = if (b.class_code == decoration_class) 2 else if (b.class_code == text_label) 4 else 0;
            ctx.count(kind + @intFromBool(inside), 1);
        }
    }
}

fn rootMemberName(v: u64) []const u8 {
    return @tagName(@as(RootMember, @fromBackingInt(v)));
}

const decoration_class = 0x9;
const icon_panes = [_][2]i32{ .{ 32, 32 }, .{ 16, 10 } };

fn diagramPaneMembersInside(ctx: *Ctx) void {
    const objects = ctx.rows(.object);
    const records = ctx.heapRecords();
    const drawn = ctx.worker.gpa.alloc(bool, objects.len) catch law.oom();
    defer ctx.worker.gpa.free(drawn);
    @memset(drawn, false);
    for (ctx.rows(.draw)) |d| if (d.object != .none) {
        drawn[law.num(d.object)] = true;
    };
    for (objects, 0..) |p, i| {
        if (p.heap != .diagram or p.class_code != pane_class or !p.has_bounds.set) continue;
        var icon = false;
        for (icon_panes) |size| icon = icon or (p.right - p.left == size[0] and p.bottom - p.top == size[1]);
        var it = law.ownRecords(records, p);
        var list_end: u32 = 0;
        while (it.next()) |k| {
            const r = records[k];
            if (r.shape == .list and r.id == pane_members) list_end = r.end;
            if (r.shape != .object or k >= list_end) continue;
            const m = for (objects[i + 1 .. p.end], i + 1..) |o, row| {
                if (o.record.is(k)) break row;
            } else continue;
            const b = objects[m];
            if (!b.has_bounds.set or b.class_code == decoration_class) continue;
            const inside = b.left >= p.left and b.top >= p.top and b.right <= p.right and b.bottom <= p.bottom;
            ctx.count(@as(u64, @intFromBool(inside)) + if (icon) @as(u64, 2) else 0, 1);
            if (inside) continue;
            for (drawn[m..b.end], m..) |x, row| if (x) ctx.fail(.object, row, "drawn, under member {d} that lies outside its diagram pane {d}", .{ m, i });
        }
    }
}

pub const laws = [_]law.Law{
    .{ .name = "pane_layout_precedes_members", .statement = "the bounds and the origin (attribute 0xd0) of a panel pane come before its member list (0x14e)", .needs = &.{ .object, .record, .heap }, .check = paneLayoutPrecedesMembers },
    .{ .name = "cluster_pane_members_inside", .statement = "the members of the panes of panel clusters that lie inside their pane (1) and those that do not (0) equal the pinned table", .needs = &.{ .object, .record, .heap }, .check = clusterPaneMembersInside, .pins = &.{
        .{ .key = "0", .count = 2660 },
        .{ .key = "1", .count = 94132 },
    } },
    .{ .name = "root_pane_members_inside", .statement = "the bounded members of the member list (0x14e) of the pane of a panel root, by class (chrome 0x9, label 0xa, other) and whether they lie inside the pane, equal the pinned table", .needs = &.{ .object, .record, .heap }, .check = rootPaneMembersInside, .key = .named, .key_name = rootMemberName, .pins = &.{
        .{ .key = "other_outside", .count = 149 },
        .{ .key = "other_inside", .count = 63 },
        .{ .key = "chrome_outside", .count = 72 },
        .{ .key = "chrome_inside", .count = 416 },
        .{ .key = "label_outside", .count = 61 },
        .{ .key = "label_inside", .count = 878 },
    } },
    .{ .name = "diagram_pane_members_inside", .statement = "the bounded members of the member lists (0x14e) of diagram panes, decorations (class 0x9) aside, that lie inside their pane (1) and those that do not (0), plus 2 in panes of 32 by 32 or 16 by 10, equal the pinned table; nothing under a member that does not is drawn", .needs = &.{ .object, .record, .heap, .draw }, .check = diagramPaneMembersInside, .pins = &.{
        .{ .key = "0", .count = 38 },
        .{ .key = "1", .count = 20243 },
        .{ .key = "2", .count = 5040 },
        .{ .key = "3", .count = 625 },
    } },
    .{ .name = "controls_on_panels", .statement = "every control and its display are panel objects, and a control and its pane slot name each other", .needs = &.{ .control, .object, .pane_slot }, .check = controlsOnPanels },
    .{ .name = "controls_displayed", .statement = "every control whose data object has a bounded control or container child has a display", .needs = &.{ .control, .object }, .check = controlsDisplayed },
    .{ .name = "hidden_labels_undrawn", .statement = "no draw row draws a label flagged hidden, and only text labels are", .needs = &.{ .draw, .object, .label }, .check = hiddenLabelsUndrawn },
    .{ .name = "pane_slots_bound", .statement = "every connector pane slot of a non-void type is wired to a control", .expect = .{ .documents = 111, .violations = 491, .reason = "connector pane slots of a non-void type that the library binds to no control" }, .needs = &.{ .pane_slot, .type }, .check = paneSlotsBound },
    .{ .name = "pane_slot_types_agree", .statement = "a pane slot and its control have the same type", .expect = .{ .documents = 70, .violations = 333, .reason = "a pane slot and its control name different type rows of the same label; whether the rows describe one type is not yet decided" }, .needs = &.{ .pane_slot, .control }, .check = paneSlotTypesAgree },
    .{ .name = "pane_slot_labels_agree", .statement = "a pane slot's type and its control's type have the same label", .needs = &.{ .pane_slot, .control, .type }, .check = paneSlotLabelsAgree },
};
