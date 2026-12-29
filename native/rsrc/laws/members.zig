//! DRAFT: The laws of the members of the objects of a document's heaps: which fields they hold, the order
//! LabVIEW writes the fields of an object in, and what the members name.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const objects = @import("objects.zig");
const Ctx = law.Ctx;
const heap = internal.rsrc.heap;

fn anyHeap(ctx: *Ctx, doc: *const lw.Doc) bool {
    if (doc.front_panel != null or doc.block_diagram != null) return true;
    ctx.skip();
    return false;
}

fn visitWith(T: type) fn (*Ctx, *const lw.Doc) void {
    return struct {
        fn check(ctx: *Ctx, doc: *const lw.Doc) void {
            if (!anyHeap(ctx, doc)) return;
            var v: T = .{ .ctx = ctx, .doc = doc };
            for ([_]?*const lw.tree.Heap{ doc.front_panel, doc.block_diagram }) |h| {
                if (h) |present| Walk(T).object(&v, present.root, null);
            }
            if (@hasDecl(T, "deinit")) v.deinit();
        }
    }.check;
}

/// DRAFT: Visits every object under a root, reading the model alone: the objects of `rest` and those its
/// members hold as their own.
fn Walk(T: type) type {
    return struct {
        const Child = struct { visit: *T, holder: *const lw.tree.Object };

        fn object(visit: *T, o: *const lw.tree.Object, holder: ?*const lw.tree.Object) void {
            visit.object(.{ .object = o, .fields = &.{}, .holder = holder });
            for (o.rest.items()) |f| value(visit, f.value, o);
            heap.eachChild(o, Child{ .visit = visit, .holder = o }, child);
        }

        fn child(c: Child, o: *const lw.tree.Object) void {
            object(c.visit, o, c.holder);
        }

        fn value(visit: *T, v: lw.tree.Value, holder: *const lw.tree.Object) void {
            switch (v.kind) {
                .object => object(visit, v.as.object, holder),
                .record => for (v.as.record.rest.items()) |f| value(visit, f.value, holder),
                .list => for (v.as.list.items.items()) |item| value(visit, item.value, holder),
                .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .typed, .type, .integer, .single, .double, .extended, .complex_single, .complex_double, .timestamp, .path, .refnum, .array, .cluster, .variant => {},
            }
        }
    };
}

const Lifted = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Lifted, held: objects.Held) void {
        for (held.object.rest.items()) |f| {
            if (!heap.lifts(held.object.kind, f.id)) continue;
            if (f.id == .typeDescIndex and f.value.kind == .number and s.doc.heap_types.len == 0) {
                s.ctx.fail("typeDescIndex {d} of a document whose heap types are not decoded stays in rest", .{f.value.as.number});
            } else if (f.id == .textRecField and f.value.kind == .number) {
                s.ctx.fail("textRecField {d} of a file of {d}.{d} stays in rest", .{ f.value.as.number, s.doc.version().?.major, s.doc.version().?.minor });
            } else s.ctx.fail("field {t} of an object of class 0x{x} stays in rest, holding {t}", .{ f.id, @backingInt(held.object.class), f.value.kind });
        }
    }
};

const Ordered = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,
    depths: ?law.Depths = null,

    fn deinit(s: *Ordered) void {
        if (s.depths) |*d| d.deinit();
    }

    pub fn object(s: *Ordered, held: objects.Held) void {
        if (s.depths == null) s.depths = .{ .gpa = s.ctx.gpa, .doc = s.doc };
        const all = s.depths.?.fields(0, held.object);
        if (all.len < 2) return;
        for (all[0 .. all.len - 1], all[1..]) |a, b| {
            if (a.id != b.id and !heap.precedes(held.object.class, a.id, b.id)) s.ctx.fail("an object of class 0x{x} writes field 0x{x} before 0x{x}", .{ @backingInt(held.object.class), @backingInt(a.id), @backingInt(b.id) });
        }
    }
};

const named_flags: u32 = @bitCast(lw.tree.Flags{ .indicator = true, .label_hidden = true, .label_no_backing = true, .input = true, .sink = true, .concatenate = true, .convert_legacy = true, .glyph_hidden = true, .tunnel_hollow = true, .read_lines = true });

const FlagBits = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,
    seen: u32 = 0,

    pub fn object(s: *FlagBits, held: objects.Held) void {
        const fresh = @as(u32, @bitCast(held.object.objFlags)) & ~named_flags & ~s.seen;
        s.seen |= fresh;
        for (0..32) |bit| {
            if (fresh >> @intCast(bit) & 1 != 0) s.ctx.fail("flag bit {d}, which lw.tree.Flags does not name, is set on an object of class 0x{x}", .{ bit, @backingInt(held.object.class) });
        }
    }
};

const Owners = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Owners, held: objects.Held) void {
        if (held.object.owner != held.holder) s.ctx.fail("object {d} names an owner other than the object that holds it", .{held.object.oid});
    }
};

fn classOf(p: ?*const lw.tree.Object) u16 {
    return if (p) |o| @backingInt(o.class) else 0;
}

const Kinds = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    fn each(s: *Kinds, o: *const lw.tree.Object, comptime what: []const u8, all: anytype, want: lw.catalog.Class) void {
        for (all) |item| {
            const p: ?*const lw.tree.Object = item;
            if (p == null or p.?.class != want) s.ctx.fail("{s} of an object of class 0x{x} names class 0x{x}", .{ what, @backingInt(o.class), classOf(p) });
        }
    }

    fn one(s: *Kinds, o: *const lw.tree.Object, comptime what: []const u8, p: ?*const lw.tree.Object, want: lw.catalog.Kind) void {
        const x = p orelse return;
        if (x.kind != want) s.ctx.fail("{s} of an object of class 0x{x} names one of class 0x{x}", .{ what, @backingInt(o.class), @backingInt(x.class) });
    }

    fn label(s: *Kinds, o: *const lw.tree.Object, p: ?*const lw.tree.Object) void {
        const x = p orelse return;
        if (x.class != .text_label or x.owner != o) s.ctx.fail("the label of an object of class 0x{x} is an object of class 0x{x}", .{ @backingInt(o.class), @backingInt(x.class) });
    }

    fn node(s: *Kinds, o: *const lw.tree.Object, n: lw.tree.Node) void {
        for (n.terminals.items()) |t| s.one(o, "a terminal", t, .terminal_holder);
        s.one(o, "the frame", n.frame, .frame);
        s.label(o, n.label);
    }

    pub fn object(s: *Kinds, held: objects.Held) void {
        const o = held.object;
        switch (o.kind) {
            .other => {},
            .frame => s.each(o, "a signal", o.as.frame.signals.items(), .signal),
            .wire => {
                for (o.as.wire.terminals.items()) |t| {
                    if (t == null) s.ctx.fail("an end of a wire names no object", .{});
                    s.one(o, "an end", t, .terminal_holder);
                }
                s.label(o, o.as.wire.label);
            },
            .node, .sub_vi, .variable, .call_library, .property_node, .invoke_node => s.node(o, o.as.node.*),
            .primitive => s.node(o, o.as.primitive.node),
            .structure, .loop, .flat_sequence, .case_structure => {
                s.node(o, o.as.structure.node);
                s.each(o, "a frame", o.as.structure.frames.items(), .frame);
            },
            .terminal_holder => {
                if (o.as.terminal_holder.dcoRef) |d| {
                    if (d.owner == o and d.kind != .terminal and d.kind != .tunnel and d.kind != .shift_register and d.kind != .constant) s.ctx.fail("the part of a terminal holder is an object of class 0x{x}", .{@backingInt(d.class)});
                }
                s.label(o, o.as.terminal_holder.label);
            },
            .constant => s.one(o, "the control", o.as.constant.ddoRef, .control),
            .dco => s.one(o, "the control", o.as.dco.ddoRef, .control),
            .terminal, .tunnel, .shift_register => for (o.as.terminal.terminals.items()) |t| s.one(o, "a terminal", t, .terminal_holder),
            .property_item, .label, .part, .control, .pane, .arrow, .tip_strip => {},
        }
    }
};

const Constants = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,

    pub fn object(s: *Constants, held: objects.Held) void {
        const o = held.object;
        if (o.class != .constant) return;
        if (!std.meta.eql(o.bounds, lw.tree.Rect{})) s.ctx.fail("constant {d} has bounds", .{o.oid});
        const shown = o.as.constant.ddoRef orelse return s.ctx.fail("constant {d} shows no control", .{o.oid});
        if (std.meta.eql(shown.bounds, lw.tree.Rect{})) s.ctx.fail("the control of constant {d} has no bounds", .{o.oid});
        for (o.children.items()) |c| {
            if (c != shown and !std.meta.eql(c.bounds, lw.tree.Rect{})) s.ctx.fail("constant {d} holds object {d} of class 0x{x}, bounded beside its control", .{ o.oid, c.oid, @backingInt(c.class) });
        }
    }
};

pub const laws = [_]law.Spec{
    .{ .name = "members_hold_their_fields", .statement = "every field that a member of an object's kind holds is in the member, not in rest: LabVIEW writes it exactly when its value differs from the member's default, or where catalog.always says it writes it whatever its value", .check = .{ .document = visitWith(Lifted) }, .expect = .{ .documents = 240, .violations = 5386, .reason = "63 documents of LabVIEW 8.0 and 8.5 keep in rest 4839 textRecField fields, as the numbers they store; 148 documents of LabVIEW 8.5 to 11.0 keep 450 empty tunnelConditions lists of loops in rest, which those versions write in some files and not in others; 3 documents keep 9 propertyItems lists that are no run of objects; 1 snippet keeps the 2 compressedWireTable fields of its broken wires, which store no route `rsrc/route.zig` reads; 13 documents keep the stdNumMin, stdNumMax and stdNumInc of 23 numerics, which store a record, not decoded; 3 documents keep the selectRangeList2 of 3 case structures whose first two fields are bytes, not decoded; 7 documents before LabVIEW 10.0 keep the defaultData of 14 DCOs, a value the data space holds, with which control_defaults_agree confirms it agrees" } },
    .{ .name = "fields_in_order", .statement = "the fields of every object follow catalog.order, but where catalog.placements moves one for the object's class", .check = .{ .document = visitWith(Ordered) } },
    .{ .name = "flag_bits_named", .statement = "every object sets only flag bits that lw.tree.Flags names", .check = .{ .document = visitWith(FlagBits) }, .expect = .{ .documents = 10067, .violations = 164699, .reason = "a document violates it once per bit: bits 1, 4, 5, 6, 8, 10, 17, 18, 20 and 21 are set in all 10067 documents, bit 2 in 10047, 12 in 9907, 9 in 8942, 19 in 8314, 7 in 8147, 13 in 5191, 28 in 4834, 25 in 4239, 30 in 2028, 27 in 1043, 29 in 797 and 31 in 540" } },
    .{ .name = "owners_hold", .statement = "the owner of every object is the object whose field holds it, and a root has none", .check = .{ .document = visitWith(Owners) } },
    .{ .name = "members_name_kinds", .statement = "the terminals of a node, structure or terminal are terminal holders it owns and its label a text label it owns; the frames of a structure are frames; the signals of a frame are signals; the ends of a wire are terminal holders; the part a terminal holder owns is a terminal or a constant; the control of a constant or a DCO is a control", .check = .{ .document = visitWith(Kinds) } },
    .{ .name = "constants_unbounded", .statement = "a constant of a block diagram has no bounds, and the control that shows its value has, alone of the objects it holds", .check = .{ .document = visitWith(Constants) } },
};
