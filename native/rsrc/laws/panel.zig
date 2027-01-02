//! DRAFT: The laws of the controls of a front panel and the slots of the connector pane they stand on.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;
const heap = internal.rsrc.heap;
const catalog = lw.catalog;
const objects = @import("objects.zig");

const max_dcos = 1 << 12;

/// DRAFT: The DCOs of a front panel and the parameters of the connector pane, which the laws of this file share.
const Front = struct {
    dcos: std.ArrayList(*const lw.tree.Object) = .empty,
    parameters: []const @FieldType(@FieldType(lw.types.Type, "as"), "function").Parameter = &.{},

    fn of(ctx: *Ctx, vi: *const lw.Vi) ?Front {
        const root = vi.front_panel.root orelse {
            ctx.skip();
            return null;
        };
        var p: Front = .{};
        if (vi.types.connector_pane) |c| {
            if (c.*.code == .function) p.parameters = c.*.as.function.parameters.items();
        }
        var collect: Collect = .{ .gpa = ctx.gpa, .into = &p.dcos };
        collect.object(root);
        return p;
    }

    fn deinit(p: *Front, gpa: std.mem.Allocator) void {
        p.dcos.deinit(gpa);
    }

    /// DRAFT: The DCO whose con_num is `slot`, or null where none or several are.
    fn dcoAt(p: *const Front, slot: usize) ?*const lw.tree.Object {
        var found: ?*const lw.tree.Object = null;
        for (p.dcos.items) |d| {
            if (d.as.dco.con_num != slot) continue;
            if (found != null) return null;
            found = d;
        }
        return found;
    }
};

const Collect = struct {
    gpa: std.mem.Allocator,
    into: *std.ArrayList(*const lw.tree.Object),

    fn object(c: *Collect, o: *const lw.tree.Object) void {
        if (o.kind == .dco) c.into.append(c.gpa, o) catch law.oom();
        for (o.rest.items()) |f| c.value(f.value);
        heap.eachChild(o, c, object);
    }

    fn value(c: *Collect, v: lw.tree.Value) void {
        switch (v.kind) {
            .object => c.object(v.as.object),
            .record => for (v.as.record.rest.items()) |f| c.value(f.value),
            .list => for (v.as.list.items.items()) |item| c.value(item.value),
            .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .type, .data => {},
        }
    }
};

fn isVoid(t: *const lw.types.Type) bool {
    return t.code == .void;
}

fn slotsNamed(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var p = Front.of(ctx, vi) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.parameters.len == 0) return ctx.skip();
    var seen: std.bit_set.Static(max_dcos) = .empty;
    for (p.dcos.items) |d| {
        const n = d.as.dco.con_num;
        if (n == -1) continue;
        if (n < 0 or n >= p.parameters.len) {
            ctx.fail("DCO {d} names slot {d} of {d}", .{ d.oid, n, p.parameters.len });
            continue;
        }
        const k: usize = @intCast(n);
        if (k < max_dcos and seen.isSet(k)) ctx.fail("two DCOs name slot {d}", .{k});
        if (k < max_dcos) seen.set(k);
    }
}

fn slotsBound(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var p = Front.of(ctx, vi) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.parameters.len == 0) return ctx.skip();
    for (p.parameters, 0..) |param, k| {
        if (!isVoid(param.type) and p.dcoAt(k) == null) ctx.fail("slot {d} of type {t} has no DCO", .{ k, param.type.code });
    }
}

fn terminalsOf(vi: *const lw.Vi) ?[]const lw.tree.ConnectorTerminal {
    const root = vi.front_panel.root orelse return null;
    for (root.children.items()) |c| {
        if (c.kind != .panel_root) continue;
        const pane = c.as.panel_root.connector_pane orelse return null;
        return pane.as.connector_pane.con_terminals.items();
    }
    return null;
}

fn terminalsNameDcos(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var p = Front.of(ctx, vi) orelse return;
    defer p.deinit(ctx.gpa);
    const terminals = terminalsOf(vi) orelse return ctx.skip();
    for (terminals, 0..) |t, k| {
        const d = t.dco orelse continue;
        if (d.kind != .dco or d.as.dco.con_num != k) ctx.fail("terminal {d} names {t} {d}", .{ k, d.class, d.oid });
    }
    for (p.dcos.items) |d| {
        const n = d.as.dco.con_num;
        if (n == -1) continue;
        if (n < 0 or n >= terminals.len or terminals[@intCast(n)].dco != d) ctx.fail("DCO {d} of con_num {d} is named by no terminal of that place", .{ d.oid, n });
    }
}

fn terminalsPerParameter(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    const root = vi.front_panel.root orelse return ctx.skip();
    _ = root;
    const c = vi.types.connector_pane orelse return ctx.skip();
    if (c.*.code != .function) return ctx.skip();
    const terminals = terminalsOf(vi) orelse return ctx.skip();
    const f = c.*.as.function;
    if (terminals.len != f.parameters.len) ctx.fail("{d} terminals, {d} parameters", .{ terminals.len, f.parameters.len });
}

const pane_side = 32;

fn terminalsTile(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    const terminals = terminalsOf(vi) orelse return ctx.skip();
    const v = law.savedBy(doc) orelse return ctx.skip();
    const zero: lw.tree.Rect = .{};
    if (v.atLeast(9, 0)) {
        for (terminals, 0..) |t, k| {
            if (!std.meta.eql(t.bounds, zero)) ctx.fail("terminal {d} of a file of {d}.{d} stores bounds", .{ k, v.major, v.minor });
        }
        return;
    }
    var area: i32 = 0;
    for (terminals, 0..) |t, k| {
        const b = t.bounds;
        if (b.top < 0 or b.left < 0 or b.bottom > pane_side or b.right > pane_side or b.top >= b.bottom or b.left >= b.right) {
            ctx.fail("terminal {d} has bounds {d},{d},{d},{d}", .{ k, b.top, b.left, b.bottom, b.right });
            continue;
        }
        area += (@as(i32, b.bottom) - b.top) * (@as(i32, b.right) - b.left);
        for (terminals[0..k], 0..) |u, j| {
            const c = u.bounds;
            if (b.top < c.bottom and c.top < b.bottom and b.left < c.right and c.left < b.right) ctx.fail("terminals {d} and {d} overlap", .{ j, k });
        }
    }
    if (area != pane_side * pane_side) ctx.fail("the terminals cover {d} pixels", .{area});
}

fn controlIndicators(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var p = Front.of(ctx, vi) orelse return;
    defer p.deinit(ctx.gpa);
    for (p.dcos.items) |d| {
        const c = d.as.dco.ddo_ref orelse continue;
        if (c.kind != .control) {
            ctx.fail("the control of DCO {d} is of kind {t}", .{ d.oid, c.kind });
            continue;
        }
        if (c.obj_flags.control.indicator != d.obj_flags.dco.indicator) ctx.fail("DCO {d} is an indicator {}, its control {}", .{ d.oid, d.obj_flags.dco.indicator, c.obj_flags.control.indicator });
    }
}

fn outputsAreIndicators(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var p = Front.of(ctx, vi) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.parameters.len == 0) return ctx.skip();
    for (p.parameters, 0..) |param, k| {
        const d = p.dcoAt(k) orelse continue;
        if (param.flags.output != d.obj_flags.dco.indicator) ctx.fail("slot {d} is an output {}, its DCO an indicator {}", .{ k, param.flags.output, d.obj_flags.dco.indicator });
    }
}

fn typesAgree(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    var p = Front.of(ctx, vi) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.parameters.len == 0 or vi.heap_form == .split) return ctx.skip();
    const own = if (law.savedBy(doc)) |v| !v.atLeast(8, 6) else false;
    for (p.parameters, 0..) |param, k| {
        if (isVoid(param.type)) continue;
        const d = p.dcoAt(k) orelse continue;
        const t = (d.type_desc_index orelse return ctx.fail("the DCO of slot {d} has no type", .{k})).*;
        const agree = if (own) t.code == param.type.code and std.mem.eql(u8, t.label.items(), param.type.label.items()) else t == param.type;
        if (!agree) ctx.fail("slot {d} of type {t} '{s}', its DCO of type {t} '{s}'", .{ k, param.type.code, param.type.label.items(), t.code, t.label.items() });
    }
}

fn labelsAgree(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var p = Front.of(ctx, vi) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.parameters.len == 0) return ctx.skip();
    for (p.parameters, 0..) |param, k| {
        if (isVoid(param.type)) continue;
        const d = p.dcoAt(k) orelse continue;
        const t = (d.type_desc_index orelse continue).*;
        if (!std.mem.eql(u8, t.label.items(), param.type.label.items())) ctx.fail("slot {d} labeled '{s}', its DCO's type '{s}'", .{ k, param.type.label.items(), t.label.items() });
    }
}

fn labelsNameTypes(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    const v = law.savedBy(doc) orelse return ctx.skip();
    if (v.atLeast(8, 6)) return ctx.skip();
    var p = Front.of(ctx, vi) orelse return;
    defer p.deinit(ctx.gpa);
    for (p.dcos.items) |d| {
        const t = (d.type_desc_index orelse continue).*;
        const shown = d.as.dco.ddo_ref orelse continue;
        if (shown.kind != .control) continue;
        const label = shown.as.control.label orelse continue;
        const text = internal.rsrc.diagram.labelText(label.as.part).items();
        if (text.len == 0 or t.label.len == 0) continue;
        if (!std.mem.eql(u8, text, t.label.items())) ctx.fail("DCO {d} labeled '{s}', its type '{s}'", .{ d.oid, text, t.label.items() });
    }
}

fn tdOffset(o: *const lw.tree.Object) ?usize {
    for (o.rest.items()) |f| {
        if (f.id == .td_offset and f.value.kind == .number and f.value.as.number >= 0) return @intCast(f.value.as.number);
    }
    return null;
}

/// DRAFT: The value a data space entry of a DCO holds of its control: the entry's value, or of a panel operation
/// cluster the one member that holds bytes.
fn heldValue(v: lw.types.Data, flags: lw.types.DataSpace.Flags) ?lw.types.Data {
    if (!flags.panel_operation) return v;
    if (v.kind != .cluster) return null;
    var found: ?lw.types.Data = null;
    for (v.as.cluster.items()) |m| {
        if (internal.eql(m, lw.types.Data.empty)) continue;
        if (found != null) return null;
        found = m;
    }
    return found;
}

fn defaultsAgree(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    const space = for (vi.data_spaces.items()) |d| {
        if (d.id == 0 and d.values.len != 0) break d;
    } else return ctx.skip();
    var p = Front.of(ctx, vi) orelse return;
    defer p.deinit(ctx.gpa);
    var arena: std.heap.ArenaAllocator = .init(ctx.gpa);
    defer arena.deinit();
    for (p.dcos.items) |d| {
        const k = tdOffset(d) orelse continue;
        _ = arena.reset(.retain_capacity);
        const field = for (law.fieldsOf(arena.allocator(), doc, d)) |f| {
            if (f.id == .default_data) break f.value;
        } else continue;
        if (field.kind != .data) {
            ctx.fail("DCO {d} holds a default of kind {t}", .{ d.oid, field.kind });
            continue;
        }
        const held = field.as.data.*;
        if (internal.eql(held, lw.types.Data.empty)) continue;
        if (k >= space.values.len) continue;
        const entry = heldValue(space.values.items()[k], space.flags.items()[k]) orelse continue;
        const v = if (entry.kind == .object and entry.as.object == d) d.as.dco.default_data else entry;
        if (!internal.eql(held, v)) ctx.fail("DCO {d} holds a default of kind {t}, its entry {d} of the data space one of kind {t}", .{ d.oid, held.kind, k, v.kind });
    }
}

fn controlFiles(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (doc.kind != .control) return ctx.skip();
    var p = Front.of(ctx, vi) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.dcos.items.len > 1) ctx.fail("{d} DCOs in a control", .{p.dcos.items.len});
}

/// DRAFT: The class and refnum kind of the controls of one document whose annexes name each rsrc_id.
const Templates = struct {
    ctx: *Ctx,
    seen: std.ArrayList(Seen) = .empty,

    const Seen = struct { rsrc_id: i32, class: lw.tree.Object.Class, refnum: ?lw.catalog.RefnumKind };

    pub fn object(s: *Templates, held: objects.Held) void {
        const o = held.object;
        if (o.kind != .annex or o.as.annex.rsrc_id == 0) return;
        const c = o.owner orelse return;
        if (c.kind != .control) return;
        const id = o.as.annex.rsrc_id;
        const refnum = if (c.class == .refnum) refnumKind(c) else null;
        for (catalog.control_icons) |x| {
            if (std.mem.findScalar(i32, x.rsrc_ids, id) != null and x.class != c.class) s.ctx.fail("{t} {d} names rsrc_id {d}, which `catalog.control_icons` gives to a {t}", .{ c.class, c.oid, id, x.class });
        }
        for (s.seen.items) |x| {
            if (x.rsrc_id != id) continue;
            if (x.class != c.class or x.refnum != refnum) s.ctx.fail("{t} {d} names rsrc_id {d}, which a {t} of the document names", .{ c.class, c.oid, id, x.class });
            return;
        }
        s.seen.append(s.ctx.gpa, .{ .rsrc_id = id, .class = c.class, .refnum = refnum }) catch law.oom();
    }

    fn refnumKind(c: *const lw.tree.Object) ?lw.catalog.RefnumKind {
        const at = c.type_desc_index orelse (if (c.owner) |d| d.type_desc_index else null) orelse return null;
        const t = at.*.resolved;
        return if (t.code.family() == .refnum) t.as.refnum.kind else null;
    }
};

fn controlTemplates(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    var s: Templates = .{ .ctx = ctx };
    defer s.seen.deinit(ctx.gpa);
    objects.walk(ctx.gpa, doc, vi, &s);
    if (s.seen.items.len == 0) ctx.skip();
    ctx.judged = s.seen.items.len;
}

pub const laws = [_]law.Spec{
    .{ .name = "pane_slots_named", .statement = "the con_num of every DCO of a VI whose connector pane is a function type is -1 or the place of one of its parameters, and no two DCOs name one place", .check = .{ .vi = slotsNamed } },
    .{ .name = "pane_slots_bound", .statement = "every parameter of the connector pane of a type other than void has the DCO whose con_num is its place", .check = .{ .vi = slotsBound } },
    .{ .name = "pane_terminals_name_dcos", .statement = "each terminal of the connector pane that names an object names the DCO whose con_num is its place, and every DCO whose con_num is not -1 is named by the terminal of that place", .check = .{ .vi = terminalsNameDcos } },
    .{ .name = "pane_terminals_per_parameter", .statement = "where the connector pane is a function type, the connector pane of the front panel holds one terminal for each of its parameters", .check = .{ .vi = terminalsPerParameter } },
    .{ .name = "pane_terminals_tile", .statement = "in a file before LabVIEW 9.0 every terminal of the connector pane stores bounds, which tile the 32 by 32 picture of the connector pane; in a file of 9.0 or later none stores bounds", .check = .{ .vi = terminalsTile } },
    .{ .name = "controls_indicate_as_their_dcos", .statement = "the control of every DCO is of kind control, whose obj_flags hold indicator exactly where the DCO's do", .check = .{ .vi = controlIndicators } },
    .{ .name = "pane_outputs_are_indicators", .statement = "a parameter of the connector pane is an output exactly when the DCO of its slot is an indicator", .check = .{ .vi = outputsAreIndicators } },
    .{ .name = "pane_slot_types_agree", .statement = "in heaps of the whole form, the DCO of a slot of the connector pane has the slot's type; in a file before LabVIEW 8.6, which holds the types of its heaps apart, a type of the same code and label", .check = .{ .vi = typesAgree }, .expect = .{ .documents = 25, .violations = 31, .reason = "slots and their DCOs that name two types of the same code and label, refnums and typedefs; whether the two describe one type is not known" } },
    .{ .name = "pane_slot_labels_agree", .statement = "the type of the DCO of a slot of the connector pane has the label of the slot's type", .check = .{ .vi = labelsAgree } },
    .{ .name = "pre86_labels_name_types", .statement = "in a file before LabVIEW 8.6, a DCO whose control's label has text and whose type has a label holds the same text in both", .check = .{ .vi = labelsNameTypes } },
    .{ .name = "control_defaults_agree", .statement = "a DCO that stores a default_data and whose td_offset names an entry of the data space of id 0 that holds a value of it, whole or as the one member of a panel operation cluster that holds bytes, holds the same value in both; where the entry names the DCO, the value is the DCO's default", .check = .{ .vi = defaultsAgree } },
    .{ .name = "control_templates", .statement = "the controls of a document whose annexes name one rsrc_id other than 0 are of one class, and where they are refnums, of one refnum kind; a control whose annex names an rsrc_id a row of `catalog.control_icons` lists is of the class of that row", .check = .{ .vi = controlTemplates } },
    .{ .name = "control_files_one_dco", .statement = "the front panel of a control holds at most one DCO", .check = .{ .vi = controlFiles } },
};
