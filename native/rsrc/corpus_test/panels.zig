const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const std = @import("std");
const Ctx = law.Ctx;

const code_void = law.typeCode(0);
const kind_library = law.fourcc("LVAR");
const kind_control = law.fourcc("LVCC");
const text_label = law.class(0x000a);

fn paneMembers(ctx: *Ctx) []const lw.Derived.TypeMember {
    const connector = ctx.rows(lw.Derived.Summary)[0].connector;
    if (connector == .none or connector.unwrap().?.at(ctx.rows(lw.Stored.Type)).shape != .function) return &.{};
    return law.viewOf(ctx.rows(lw.Derived.TypeView), connector).members.slice(ctx.rows(lw.Derived.TypeMember));
}

fn controlsArePanelObjects(ctx: *Ctx) void {
    const controls = ctx.rows(lw.Derived.Control);
    const o = ctx.rows(lw.Derived.Object);
    const members = paneMembers(ctx);
    for (controls, 0..) |k, i| {
        const at: u32 = @intCast(i);
        if (k.object.at(o).heap != .panel) ctx.fail(.control, at, "object {d} is not on a panel", .{k.object});
        if (k.display != .none and k.display.unwrap().?.at(o).heap != .panel) ctx.fail(.control, at, "display {d} is not on a panel", .{k.display});
        if (k.pane_index == .none) continue;
        if (law.num(k.pane_index) >= members.len) ctx.fail(.control, at, "pane index {d} of {d} members", .{ k.pane_index, members.len });
        for (controls[0..i]) |other| if (other.pane_index == k.pane_index) ctx.fail(.control, at, "pane index {d} shared", .{k.pane_index});
    }
}

fn containersPaneless(ctx: *Ctx) void {
    if (ctx.rows(lw.Stored.File)[0].kind == kind_library and ctx.rows(lw.Derived.Summary)[0].connector != .none) ctx.fail(.summary, 0, "a library has a connector", .{});
}

fn controlAt(controls: []const lw.Derived.Control, index: usize) ?lw.Derived.Control {
    for (controls) |k| if (law.num(k.pane_index) == index) return k;
    return null;
}

fn controlsDisplayed(ctx: *Ctx) void {
    const o = ctx.rows(lw.Derived.Object);
    for (ctx.rows(lw.Derived.Control), 0..) |k, i| {
        if (k.display != .none) continue;
        var child = @backingInt(k.object) + 1;
        while (child < k.object.at(o).end) : (child = o[child].end) {
            const drawn = o[child].role == .control or o[child].role == .container;
            if (drawn and o[child].has_bounds.set) break ctx.fail(.control, i, "no display, while its object's child {d} is a bounded control or container", .{child});
        }
    }
}

fn hiddenLabelsUndrawn(ctx: *Ctx) void {
    const o = ctx.rows(lw.Derived.Object);
    const labels = ctx.rows(lw.Derived.Label);
    for (labels) |l| {
        if (l.flags.hidden and l.object.at(o).class_code != text_label) ctx.fail(.label, lw.schema.none, "object {d} of class {d} is a hidden label", .{ l.object, l.object.at(o).class_code });
    }
    var hidden = std.bit_set.Dynamic.initEmpty(ctx.worker.gpa, o.len) catch law.oom();
    defer hidden.deinit(ctx.worker.gpa);
    for (labels) |l| if (l.flags.hidden) hidden.set(@backingInt(l.object));
    for (ctx.rows(lw.Derived.Draw), 0..) |d, i| {
        if (hidden.isSet(@backingInt(d.object))) ctx.fail(.draw, i, "draws the hidden label {d}", .{d.object});
    }
}

fn paneSlotsBound(ctx: *Ctx) void {
    const types = ctx.rows(lw.Stored.Type);
    const controls = ctx.rows(lw.Derived.Control);
    for (paneMembers(ctx), 0..) |m, i| {
        if (m.type != .none and m.type.unwrap().?.at(types).code != code_void and controlAt(controls, i) == null) ctx.fail(.type_member, lw.schema.none, "slot {d} of type {d} and no control", .{ i, m.type });
    }
}

fn paneOutputsAreIndicators(ctx: *Ctx) void {
    const controls = ctx.rows(lw.Derived.Control);
    for (paneMembers(ctx), 0..) |m, i| {
        const k = controlAt(controls, i) orelse continue;
        if (m.flags.output != k.indicator) ctx.fail(.type_member, lw.schema.none, "slot {d}: output {}, its control an indicator {}", .{ i, m.flags.output, k.indicator });
    }
}

fn pre86InlineTypes(ctx: *Ctx) bool {
    for (ctx.rows(lw.Stored.HeapTypeList)) |h| if (h.form == .@"inline") return true;
    return false;
}

fn pre86PaneSlotTypesAlike(ctx: *Ctx) void {
    if (!pre86InlineTypes(ctx)) return;
    const controls = ctx.rows(lw.Derived.Control);
    const types = ctx.rows(lw.Stored.Type);
    for (paneMembers(ctx), 0..) |m, i| {
        if (m.type == .none or m.type.unwrap().?.at(types).code == code_void) continue;
        const k = controlAt(controls, i) orelse continue;
        if (k.type == .none) {
            ctx.fail(.type_member, lw.schema.none, "slot {d}: its control has no type", .{i});
            continue;
        }
        const a = m.type.unwrap().?.at(types);
        const b = k.type.unwrap().?.at(types);
        if (a.code != b.code or !std.mem.eql(u8, ctx.bytes(a.label), ctx.bytes(b.label))) ctx.fail(.type_member, lw.schema.none, "slot {d}: type {d} of code {d}, its control's {d} of code {d}", .{ i, m.type, a.code, k.type, b.code });
    }
}

fn pre86LabelsNameTypes(ctx: *Ctx) void {
    if (!pre86InlineTypes(ctx)) return;
    const types = ctx.rows(lw.Stored.Type);
    const objects = ctx.rows(lw.Derived.Object);
    const labels = ctx.rows(lw.Derived.Label);
    for (ctx.rows(lw.Derived.Control), 0..) |k, i| {
        if (k.label_row == .none or k.type == .none or !k.type.unwrap().?.at(types).has_label) continue;
        const text = ctx.bytes(k.label_row.unwrap().?.at(labels).object.at(objects).label);
        const name = ctx.bytes(k.type.unwrap().?.at(types).label);
        var x: [64]u8 = undefined;
        var y: [64]u8 = undefined;
        if (text.len != 0 and !std.mem.eql(u8, text, name)) ctx.fail(.control, i, "labeled \"{s}\", its type \"{s}\"", .{ law.quote(&x, text), law.quote(&y, name) });
    }
}

fn paneSlotTypesAgree(ctx: *Ctx) void {
    if (pre86InlineTypes(ctx)) return;
    const controls = ctx.rows(lw.Derived.Control);
    const types = ctx.rows(lw.Stored.Type);
    for (paneMembers(ctx), 0..) |m, i| {
        if (m.type == .none or m.type.unwrap().?.at(types).code == code_void) continue;
        const k = controlAt(controls, i) orelse continue;
        if (k.type != m.type) ctx.fail(.type_member, lw.schema.none, "slot {d}: type {d}, its control's type {d}", .{ i, m.type, k.type });
    }
}

fn paneSlotLabelsAgree(ctx: *Ctx) void {
    const controls = ctx.rows(lw.Derived.Control);
    const types = ctx.rows(lw.Stored.Type);
    for (paneMembers(ctx), 0..) |m, i| {
        if (m.type == .none or m.type.unwrap().?.at(types).code == code_void) continue;
        const k = controlAt(controls, i) orelse continue;
        if (k.type == .none) continue;
        const a = ctx.bytes(m.type.unwrap().?.at(types).label);
        const b = ctx.bytes(k.type.unwrap().?.at(types).label);
        var x: [64]u8 = undefined;
        var y: [64]u8 = undefined;
        if (!std.mem.eql(u8, a, b)) ctx.fail(.type_member, lw.schema.none, "slot {d} labeled \"{s}\", its control's type \"{s}\"", .{ i, law.quote(&x, a), law.quote(&y, b) });
    }
}

const default_data = 0x25a;
const td_offset = 0x127;

fn storedValue(ctx: *Ctx, r: lw.Stored.Record, buf: *[4]u8) []const u8 {
    if (r.shape == .bytes) return ctx.bytes(.{ .at = r.value, .len = r.extent });
    std.mem.writeInt(u32, buf, r.value, .big);
    return buf[4 - @min(r.extent, 4) ..];
}

fn slotValue(ctx: *Ctx, entry: u32) ?[]const u8 {
    for (ctx.rows(lw.Stored.DataSlot)) |s| if (s.entry.is(entry)) return ctx.bytes(s.value);
    return null;
}

fn sameValue(a: []const u8, b: []const u8) bool {
    if (std.mem.eql(u8, a, b)) return true;
    const short = if (a.len < b.len) a else b;
    const long = if (a.len < b.len) b else a;
    return long.len <= 4 and std.mem.allEqual(u8, long[0 .. long.len - short.len], 0) and std.mem.eql(u8, long[long.len - short.len ..], short);
}

fn controlDefaultsOwned(ctx: *Ctx) void {
    const constants = ctx.rows(lw.Derived.Constant);
    for (ctx.rows(lw.Derived.Control), 0..) |k, i| {
        const v = (k.default_value.unwrap() orelse continue).get(constants) orelse continue;
        if (law.num(v.object) != law.num(k.object) or v.type != k.type) ctx.fail(.control, i, "default value {d} of object {d} and type {d}", .{ k.default_value, v.object, v.type });
    }
}

fn controlDefaultsAgree(ctx: *Ctx) void {
    const maps = ctx.rows(lw.Stored.TypeMap);
    if (maps.len != 1) return;
    const records = ctx.heapRecords();
    const o = ctx.rows(lw.Derived.Object);
    for (ctx.rows(lw.Derived.Control), 0..) |k, i| {
        var stored: ?lw.Stored.Record = null;
        var offset: ?u32 = null;
        var it = law.ownRecords(records, k.object.at(o));
        while (it.next()) |x| {
            const r = records[x];
            if (stored == null and r.id == default_data and (r.shape == .number or r.shape == .bytes)) stored = r;
            if (offset == null and r.id == td_offset and r.shape == .number) offset = r.value;
        }
        const s = stored orelse continue;
        const n = offset orelse continue;
        if (n >= maps[0].entries.count) continue;
        const slot = slotValue(ctx, maps[0].entries.first.index() + n) orelse continue;
        var buf: [4]u8 = undefined;
        const value = storedValue(ctx, s, &buf);
        if (!sameValue(value, slot)) ctx.fail(.control, i, "defaultData of {d} bytes, its slot of {d}", .{ value.len, slot.len });
    }
}

const pane_class = law.class(0x11c);
const pane_members = 0x14e;
const pane_origin = 0xd0;
const bounds_opcode = 0x2d;

fn paneLayoutPrecedesMembers(ctx: *Ctx) void {
    const records = ctx.heapRecords();
    for (ctx.rows(lw.Derived.Object), 0..) |o, i| {
        if (o.heap != .panel or o.class_code != pane_class) continue;
        var list: ?u32 = null;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            const r = records[k];
            if (r.shape == .list and r.id == pane_members and list == null) list = k;
            const layout = (r.shape == .bytes and r.flags.opcode and r.id == bounds_opcode) or (r.shape == .number and r.id == pane_origin);
            if (layout) if (list) |l| ctx.fail(.object, i, "record {d} of its layout follows its member list at {d}", .{ k, l });
        }
    }
}

const decoration_class = law.class(0x9);
const icon_panes = [_][2]i32{ .{ 32, 32 }, .{ 16, 10 } };

fn diagramPaneMembersInside(ctx: *Ctx) void {
    const objects = ctx.rows(lw.Derived.Object);
    const records = ctx.heapRecords();
    const drawn = ctx.worker.gpa.alloc(bool, objects.len) catch law.oom();
    defer ctx.worker.gpa.free(drawn);
    @memset(drawn, false);
    for (ctx.rows(lw.Derived.Draw)) |d| drawn[law.num(d.object)] = true;
    for (objects, 0..) |p, i| {
        if (p.heap != .diagram or p.class_code != pane_class or !p.has_bounds.set) continue;
        var icon = false;
        for (icon_panes) |size| icon = icon or (p.bounds.right - p.bounds.left == size[0] and p.bounds.bottom - p.bounds.top == size[1]);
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
            const inside = b.bounds.left >= p.bounds.left and b.bounds.top >= p.bounds.top and b.bounds.right <= p.bounds.right and b.bounds.bottom <= p.bounds.bottom;
            if (inside) continue;
            for (drawn[m..b.end], m..) |x, row| if (x) ctx.fail(.object, row, "drawn, under member {d} that lies outside its diagram pane {d}", .{ m, i });
        }
    }
}

fn controlFileOneControl(ctx: *Ctx) void {
    if (ctx.rows(lw.Stored.File)[0].kind != kind_control) return;
    const n = ctx.rows(lw.Derived.Control).len;
    if (n > 1) ctx.fail(.control, lw.schema.none, "{d} controls in a control file", .{n});
}

pub const laws = [_]law.Spec{
    .{ .name = "control_file_one_control", .statement = "a control file (lw_file.kind LVCC) has at most one row of LW_T_CONTROL", .needs = &.{.file}, .reads = &.{.control}, .check = controlFileOneControl },
    .{ .name = "pane_layout_precedes_members", .statement = "the bounds and the origin (attribute 0xd0) of a panel pane come before its member list (0x14e)", .needs = &.{ .object, .record, .heap }, .check = paneLayoutPrecedesMembers },
    .{ .name = "diagram_pane_members_inside", .statement = "nothing under a bounded member of the member list (0x14e) of a diagram pane, decorations (class 0x9) aside, that does not lie inside its pane is drawn", .needs = &.{ .object, .record, .heap, .draw }, .check = diagramPaneMembersInside },
    .{ .name = "controls_on_panels", .statement = "every control and its display are panel objects, and the pane index of a control names a member of the connector's view that no other control names", .needs = &.{ .control, .object, .summary, .type, .type_view, .type_member }, .check = controlsArePanelObjects },
    .{ .name = "control_defaults_owned", .statement = "a control's default value is a constant of the control's data container and type", .needs = &.{ .control, .constant }, .check = controlDefaultsOwned },
    .{ .name = "control_defaults_agree", .statement = "a control whose data container holds both a defaultData record (0x25a) and a tdOffset (0x127) naming a type-map entry with a data slot holds the same value in both", .needs = &.{ .control, .object, .record, .heap, .type_map, .data_slot }, .check = controlDefaultsAgree },
    .{ .name = "containers_paneless", .statement = "a library container (kind LVAR) has no connector", .needs = &.{ .file, .summary }, .check = containersPaneless },
    .{ .name = "controls_displayed", .statement = "every control whose data object has a bounded control or container child has a display", .needs = &.{ .control, .object }, .check = controlsDisplayed },
    .{ .name = "hidden_labels_undrawn", .statement = "no draw row draws a label flagged hidden, and only text labels are", .needs = &.{ .draw, .object, .label }, .check = hiddenLabelsUndrawn },
    .{ .name = "pane_slots_bound", .statement = "every connector pane slot, a member of the connector's view, of a non-void type has a control", .expect = .{ .documents = 65, .violations = 364, .reason = "connector pane slots of a non-void type in documents with an FPHc panel and no control row" }, .needs = &.{ .control, .summary, .type, .type_view, .type_member }, .check = paneSlotsBound },
    .{ .name = "pane_outputs_are_indicators", .statement = "a connector pane slot with a control is an output (LW_PARAMETER_FLAG_OUTPUT) exactly when its control is an indicator", .needs = &.{ .control, .summary, .type, .type_view, .type_member }, .check = paneOutputsAreIndicators },
    .{ .name = "pane_slot_types_agree", .statement = "a pane slot and its control have the same type", .expect = .{ .documents = 25, .violations = 31, .reason = "a pane slot and its control name different type rows of the same label; whether the rows describe one type is not yet decided" }, .needs = &.{ .control, .summary, .type, .type_view, .type_member, .heap_type_list }, .check = paneSlotTypesAgree },
    .{ .name = "pre86_pane_slot_types_alike", .statement = "in a document whose heap types are in the inline form of LabVIEW 8.0 and 8.5, a pane slot's type and its control's type have the same code and label", .needs = &.{ .control, .summary, .type, .type_view, .type_member, .heap_type_list }, .check = pre86PaneSlotTypesAlike },
    .{ .name = "pre86_labels_name_types", .statement = "in a document whose heap types are in the inline form of LabVIEW 8.0 and 8.5, a control whose label has text and whose type has a label has the same text in both", .needs = &.{ .control, .type, .label, .object, .heap_type_list }, .check = pre86LabelsNameTypes },
    .{ .name = "pane_slot_labels_agree", .statement = "a pane slot's type and its control's type have the same label", .needs = &.{ .control, .summary, .type, .type_view, .type_member }, .check = paneSlotLabelsAgree },
};
