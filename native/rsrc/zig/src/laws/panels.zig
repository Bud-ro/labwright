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
        if (k.pane_terminal != law.none and (k.pane_terminal >= p.len or !p[k.pane_terminal].control.is(i))) ctx.fail(.control, at, "pane slot {d} does not name it back", .{k.pane_terminal});
    }
    for (p, 0..) |s, i| {
        if (s.control != .none and s.control.at(controls).pane_terminal != i) ctx.fail(.pane_slot, i, "control {d} is at pane slot {d}", .{ s.control, s.control.at(controls).pane_terminal });
    }
}

fn controlsDisplayed(ctx: *Ctx) void {
    const o = ctx.rows(.object);
    for (ctx.rows(.control), 0..) |k, i| {
        if (k.display != .none) continue;
        var child = @backingInt(k.object) + 1;
        while (child < k.object.at(o).end) : (child = o[child].end) {
            const drawn = o[child].role == .control or o[child].role == .container;
            if (drawn and o[child].has_bounds != 0) break ctx.fail(.control, i, "no display, while its object's child {d} is a bounded control or container", .{child});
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

pub const laws = [_]law.Law{
    .{ .name = "controls_on_panels", .statement = "every control and its display are panel objects, and a control and its pane slot name each other", .needs = &.{ .control, .object, .pane_slot }, .check = controlsOnPanels },
    .{ .name = "controls_displayed", .statement = "every control whose data object has a bounded control or container child has a display", .needs = &.{ .control, .object }, .check = controlsDisplayed },
    .{ .name = "hidden_labels_undrawn", .statement = "no draw row draws a label flagged hidden, and only text labels are", .needs = &.{ .draw, .object, .label }, .check = hiddenLabelsUndrawn },
    .{ .name = "pane_slots_bound", .statement = "every connector pane slot of a non-void type is wired to a control", .expect = .{ .documents = 111, .violations = 491, .reason = "connector pane slots of a non-void type that the library binds to no control" }, .needs = &.{ .pane_slot, .type }, .check = paneSlotsBound },
    .{ .name = "pane_slot_types_agree", .statement = "a pane slot and its control have the same type", .expect = .{ .documents = 70, .violations = 333, .reason = "a pane slot and its control name different type rows of the same label; whether the rows describe one type is not yet decided" }, .needs = &.{ .pane_slot, .control }, .check = paneSlotTypesAgree },
    .{ .name = "pane_slot_labels_agree", .statement = "a pane slot's type and its control's type have the same label", .needs = &.{ .pane_slot, .control, .type }, .check = paneSlotLabelsAgree },
};
