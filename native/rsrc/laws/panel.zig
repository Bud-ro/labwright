//! DRAFT: The laws of the controls of a front panel and the slots of the connector pane they stand on.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;
const heap = internal.rsrc.heap;

const max_dcos = 1 << 12;

/// DRAFT: The DCOs of a front panel and the parameters of the connector pane, which the laws of this file share.
const Front = struct {
    dcos: std.ArrayList(*const lw.tree.Object) = .empty,
    parameters: []const @FieldType(@FieldType(lw.types.Type, "as"), "function").Parameter = &.{},

    fn of(ctx: *Ctx, doc: *const lw.Doc) ?Front {
        const vi = doc.vi() orelse {
            ctx.skip();
            return null;
        };
        const fp = vi.front_panel orelse {
            ctx.skip();
            return null;
        };
        var p: Front = .{};
        if (vi.types.connector_pane) |c| {
            if (c.*.code == .function) p.parameters = c.*.as.function.parameters.items();
        }
        var collect: Collect = .{ .gpa = ctx.gpa, .into = &p.dcos };
        collect.object(fp.root);
        return p;
    }

    fn deinit(p: *Front, gpa: std.mem.Allocator) void {
        p.dcos.deinit(gpa);
    }

    /// DRAFT: The DCO whose conNum is `slot`, or null where none or several are.
    fn dcoAt(p: *const Front, slot: usize) ?*const lw.tree.Object {
        var found: ?*const lw.tree.Object = null;
        for (p.dcos.items) |d| {
            if (d.as.dco.conNum != slot) continue;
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

fn slotsNamed(ctx: *Ctx, doc: *const lw.Doc) void {
    var p = Front.of(ctx, doc) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.parameters.len == 0) return ctx.skip();
    var seen: std.bit_set.Static(max_dcos) = .empty;
    for (p.dcos.items) |d| {
        const n = d.as.dco.conNum;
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

fn slotsBound(ctx: *Ctx, doc: *const lw.Doc) void {
    var p = Front.of(ctx, doc) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.parameters.len == 0) return ctx.skip();
    for (p.parameters, 0..) |param, k| {
        if (!isVoid(param.type) and p.dcoAt(k) == null) ctx.fail("slot {d} of type {t} has no DCO", .{ k, param.type.code });
    }
}

fn outputsAreIndicators(ctx: *Ctx, doc: *const lw.Doc) void {
    var p = Front.of(ctx, doc) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.parameters.len == 0) return ctx.skip();
    for (p.parameters, 0..) |param, k| {
        const d = p.dcoAt(k) orelse continue;
        if (param.flags.output != d.objFlags.indicator) ctx.fail("slot {d} is an output {}, its DCO an indicator {}", .{ k, param.flags.output, d.objFlags.indicator });
    }
}

fn typesAgree(ctx: *Ctx, doc: *const lw.Doc) void {
    var p = Front.of(ctx, doc) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.parameters.len == 0) return ctx.skip();
    const own = if (doc.version()) |v| !v.atLeast(8, 6) else false;
    for (p.parameters, 0..) |param, k| {
        if (isVoid(param.type)) continue;
        const d = p.dcoAt(k) orelse continue;
        const t = (d.typeDescIndex orelse return ctx.fail("the DCO of slot {d} has no type", .{k})).*;
        const agree = if (own) t.code == param.type.code and std.mem.eql(u8, t.label.items(), param.type.label.items()) else t == param.type;
        if (!agree) ctx.fail("slot {d} of type {t} '{s}', its DCO of type {t} '{s}'", .{ k, param.type.code, param.type.label.items(), t.code, t.label.items() });
    }
}

fn labelsAgree(ctx: *Ctx, doc: *const lw.Doc) void {
    var p = Front.of(ctx, doc) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.parameters.len == 0) return ctx.skip();
    for (p.parameters, 0..) |param, k| {
        if (isVoid(param.type)) continue;
        const d = p.dcoAt(k) orelse continue;
        const t = (d.typeDescIndex orelse continue).*;
        if (!std.mem.eql(u8, t.label.items(), param.type.label.items())) ctx.fail("slot {d} labeled '{s}', its DCO's type '{s}'", .{ k, param.type.label.items(), t.label.items() });
    }
}

fn labelsNameTypes(ctx: *Ctx, doc: *const lw.Doc) void {
    const v = doc.version() orelse return ctx.skip();
    if (v.atLeast(8, 6)) return ctx.skip();
    var p = Front.of(ctx, doc) orelse return;
    defer p.deinit(ctx.gpa);
    for (p.dcos.items) |d| {
        const t = (d.typeDescIndex orelse continue).*;
        const shown = d.as.dco.ddoRef orelse continue;
        if (shown.kind != .control) continue;
        const label = shown.as.control.label orelse continue;
        const text = internal.rsrc.diagram.labelText(label.as.part).items();
        if (text.len == 0 or t.label.len == 0) continue;
        if (!std.mem.eql(u8, text, t.label.items())) ctx.fail("DCO {d} labeled '{s}', its type '{s}'", .{ d.oid, text, t.label.items() });
    }
}

fn tdOffset(o: *const lw.tree.Object) ?usize {
    for (o.rest.items()) |f| {
        if (f.id == .tdOffset and f.value.kind == .number and f.value.as.number >= 0) return @intCast(f.value.as.number);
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
    var p = Front.of(ctx, doc) orelse return;
    defer p.deinit(ctx.gpa);
    var arena: std.heap.ArenaAllocator = .init(ctx.gpa);
    defer arena.deinit();
    for (p.dcos.items) |d| {
        const k = tdOffset(d) orelse continue;
        _ = arena.reset(.retain_capacity);
        const field = for (law.fieldsOf(arena.allocator(), doc, d)) |f| {
            if (f.id == .defaultData) break f.value;
        } else continue;
        if (field.kind != .data) {
            ctx.fail("DCO {d} holds a default of kind {t}", .{ d.oid, field.kind });
            continue;
        }
        const held = field.as.data.*;
        if (internal.eql(held, lw.types.Data.empty)) continue;
        if (k >= space.values.len) continue;
        const entry = heldValue(space.values.items()[k], space.flags.items()[k]) orelse continue;
        const v = if (entry.kind == .object and entry.as.object == d) d.as.dco.defaultData else entry;
        if (!internal.eql(held, v)) ctx.fail("DCO {d} holds a default of kind {t}, its entry {d} of the data space one of kind {t}", .{ d.oid, held.kind, k, v.kind });
    }
}

fn controlFiles(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.kind != .control) return ctx.skip();
    var p = Front.of(ctx, doc) orelse return;
    defer p.deinit(ctx.gpa);
    if (p.dcos.items.len > 1) ctx.fail("{d} DCOs in a control", .{p.dcos.items.len});
}

pub const laws = [_]law.Spec{
    .{ .name = "pane_slots_named", .statement = "the conNum of every DCO of a VI whose connector pane is a function type is -1 or the place of one of its parameters, and no two DCOs name one place", .check = .{ .document = slotsNamed } },
    .{ .name = "pane_slots_bound", .statement = "every parameter of the connector pane of a type other than void has the DCO whose conNum is its place", .check = .{ .document = slotsBound } },
    .{ .name = "pane_outputs_are_indicators", .statement = "a parameter of the connector pane is an output exactly when the DCO of its slot is an indicator", .check = .{ .document = outputsAreIndicators } },
    .{ .name = "pane_slot_types_agree", .statement = "the DCO of a slot of the connector pane has the slot's type; in a file before LabVIEW 8.6, which holds the types of its heaps apart, a type of the same code and label", .check = .{ .document = typesAgree }, .expect = .{ .documents = 25, .violations = 31, .reason = "31 slots and their DCOs that name two types of the same code and label, 23 refnums and 8 typedefs; whether the two describe one type is not known" } },
    .{ .name = "pane_slot_labels_agree", .statement = "the type of the DCO of a slot of the connector pane has the label of the slot's type", .check = .{ .document = labelsAgree } },
    .{ .name = "pre86_labels_name_types", .statement = "in a file before LabVIEW 8.6, a DCO whose control's label has text and whose type has a label holds the same text in both", .check = .{ .document = labelsNameTypes } },
    .{ .name = "control_defaults_agree", .statement = "a DCO that stores a defaultData and whose tdOffset names an entry of the data space of id 0 that holds a value of it, whole or as the one member of a panel operation cluster that holds bytes, holds the same value in both; where the entry names the DCO, the value is the DCO's default", .check = .{ .vi = defaultsAgree } },
    .{ .name = "control_files_one_dco", .statement = "the front panel of a control holds at most one DCO", .check = .{ .document = controlFiles } },
};
