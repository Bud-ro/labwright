//! DRAFT: The laws of the members of the objects of a document's heaps: which fields they hold, the order
//! LabVIEW writes the fields of an object in, and what the members name.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const objects = @import("objects.zig");
const Ctx = law.Ctx;
const heap = internal.rsrc.heap;

fn visitWith(T: type) fn (*Ctx, *const lw.Doc, *const lw.Vi) void {
    return struct {
        fn check(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
            if (!law.anyHeap(vi)) return ctx.skip();
            var v: T = .{ .ctx = ctx, .doc = doc, .vi = vi };
            for (law.roots(vi)) |root| {
                if (root) |r| Walk(T).object(&v, r, null);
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
                .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .type, .data => {},
            }
        }
    };
}

const Lifted = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,
    vi: *const lw.Vi,

    pub fn object(s: *Lifted, held: objects.Held) void {
        for (held.object.rest.items()) |f| {
            if (!heap.lifts(held.object.kind, f.id)) continue;
            if ((f.id == .type_desc_index or f.id == .data_type_desc) and f.value.kind == .number and s.vi.types.heap.len == 0) {
                s.ctx.fail("{t} {d} of a document whose heap types are not decoded stays in rest", .{ f.id, f.value.as.number });
            } else if (f.id == .text_rec_field and f.value.kind == .number) {
                s.ctx.fail("text_rec_field {d} of a file of {d}.{d} stays in rest", .{ f.value.as.number, law.savedBy(s.doc).?.major, law.savedBy(s.doc).?.minor });
            } else s.ctx.fail("field {t} of an object of class 0x{x} stays in rest, holding {t}", .{ f.id, @backingInt(held.object.class), f.value.kind });
        }
    }
};

const Ordered = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,
    vi: *const lw.Vi,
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

/// DRAFT: The bits of a packed struct of flags `F` that a member of a name other than unknown_N holds.
fn namedBits(F: type) u32 {
    var mask: u32 = 0;
    var at: u5 = 0;
    for (@typeInfo(F).@"struct".field_names, @typeInfo(F).@"struct".field_types) |name, T| {
        if (!std.mem.startsWith(u8, name, "unknown_")) mask |= ((1 << @bitSizeOf(T)) - 1) << at;
        at +%= @bitSizeOf(T);
    }
    return mask;
}

/// DRAFT: The bits of the obj_flags of an object of `kind` that the model names: those of the member of
/// `Object.Flags` its kind selects.
fn namedFlags(kind: lw.tree.Object.Kind) u32 {
    const Flags = lw.tree.Object.Flags;
    switch (kind) {
        inline else => |k| {
            const name = comptime Flags.member(k);
            return if (comptime std.mem.eql(u8, name, "word")) 0 else comptime namedBits(@FieldType(Flags, name));
        },
    }
}

const FlagBits = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,
    vi: *const lw.Vi,
    seen: std.EnumArray(lw.tree.Object.Kind, u32) = .initFill(0),

    pub fn object(s: *FlagBits, held: objects.Held) void {
        const kind = held.object.kind;
        const fresh = held.object.obj_flags.word & ~namedFlags(kind) & ~s.seen.get(kind);
        s.seen.getPtr(kind).* |= fresh;
        for (0..32) |bit| {
            if (fresh >> @intCast(bit) & 1 != 0) s.ctx.fail("flag bit {d}, which the model does not name for kind {t}, is set on an object of class 0x{x}", .{ bit, kind, @backingInt(held.object.class) });
        }
    }
};

const Owners = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,
    vi: *const lw.Vi,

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
    vi: *const lw.Vi,

    fn each(s: *Kinds, o: *const lw.tree.Object, comptime what: []const u8, all: anytype, want: lw.tree.Object.Class) void {
        for (all) |item| {
            const p: ?*const lw.tree.Object = item;
            if (p == null or p.?.class != want) s.ctx.fail("{s} of an object of class 0x{x} names class 0x{x}", .{ what, @backingInt(o.class), classOf(p) });
        }
    }

    fn one(s: *Kinds, o: *const lw.tree.Object, comptime what: []const u8, p: ?*const lw.tree.Object, want: lw.tree.Object.Kind) void {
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
            .node, .sub_vi, .variable, .call_library, .property_node, .invoke_node, .compound_arithmetic, .bundle_by_name, .border_node => s.node(o, o.as.node.*),
            .primitive => s.node(o, o.as.primitive.node),
            .structure, .loop, .flat_sequence, .case_structure, .in_place_element_structure => {
                s.node(o, o.as.structure.node);
                s.each(o, "a frame", o.as.structure.frames.items(), .frame);
            },
            .terminal_holder => {
                if (o.as.terminal_holder.dco_ref) |d| {
                    if (d.owner == o and !d.kind.is(lw.tree.Terminal) and d.kind != .constant) s.ctx.fail("the part of a terminal holder is an object of class 0x{x}", .{@backingInt(d.class)});
                }
                s.label(o, o.as.terminal_holder.label);
            },
            .constant => s.one(o, "the control", o.as.constant.ddo_ref, .control),
            .dco => s.one(o, "the control", o.as.dco.ddo_ref, .control),
            .terminal, .tunnel, .shift_register, .compound_arithmetic_terminal, .build_array_terminal, .conditional_terminal => for (o.as.terminal.terminals.items()) |t| s.one(o, "a terminal", t, .terminal_holder),
            .property_item, .label, .part, .picture_item_part, .scale, .control, .pane, .arrow, .tip_strip, .border_node_pair, .root, .panel_root, .connector_pane, .annex, .tab_page, .control_group => {},
            .list_item => s.label(o, o.as.list_item.label),
        }
    }
};

const BrowseModes = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,
    vi: *const lw.Vi,

    pub fn object(s: *BrowseModes, held: objects.Held) void {
        const o = held.object;
        for (o.rest.items()) |f| {
            if (f.id == .browse_options) s.ctx.fail("an object of class 0x{x} keeps browse_options in rest", .{@backingInt(o.class)});
        }
        if (o.class != .path) return;
        const saved: lw.versions.Saved = .{ .version = law.savedBy(s.doc), .by_10_or_later = s.vi.written_by_10_or_later };
        if (!internal.rsrc.heap.always(o.class, .browse_options, saved)) return;
        const m = o.as.control.browse_options.selection_mode;
        const unnamed = m.unknown_0 != 0 or m.unknown_19 != 0 or m.unknown_27 != 0;
        if (unnamed or !(m.select_files or m.select_folders) or !(m.select_existing or m.select_new)) s.ctx.fail("path control {d} has the selection mode 0x{x}", .{ o.oid, @as(u32, @bitCast(m)) });
    }
};

const Constants = struct {
    ctx: *Ctx,
    doc: *const lw.Doc,
    vi: *const lw.Vi,

    pub fn object(s: *Constants, held: objects.Held) void {
        const o = held.object;
        if (o.class != .constant) return;
        if (!std.meta.eql(o.bounds, lw.tree.Rect{})) s.ctx.fail("constant {d} has bounds", .{o.oid});
        const shown = o.as.constant.ddo_ref orelse return s.ctx.fail("constant {d} shows no control", .{o.oid});
        if (std.meta.eql(shown.bounds, lw.tree.Rect{})) s.ctx.fail("the control of constant {d} has no bounds", .{o.oid});
        for (o.children.items()) |c| {
            if (c != shown and !std.meta.eql(c.bounds, lw.tree.Rect{})) s.ctx.fail("constant {d} holds object {d} of class 0x{x}, bounded beside its control", .{ o.oid, c.oid, @backingInt(c.class) });
        }
    }
};

pub const laws = [_]law.Spec{
    .{ .name = "members_hold_their_fields", .statement = "every field that a member of an object's kind holds is in the member, not in rest: LabVIEW writes it exactly when its value differs from the member's default, or where catalog.always says it writes it whatever its value", .check = .{ .vi = visitWith(Lifted) }, .expect = .{ .documents = 1438, .violations = 7211, .reason = "1281 documents keep the empty dco_list of 1750 while loops and 6 timed loops in rest, which LabVIEW writes on some loops and not on others; 6 documents of LabVIEW 9.0 keep in rest the scale_d_min and scale_d_start of 6 scales, both 0, which 9.0 writes on some scales and not on others; 63 documents of LabVIEW 8.0 and 8.5 keep in rest 4839 text_rec_field fields, as the numbers they store; 148 documents of LabVIEW 8.5 to 11.0 keep 450 empty tunnel_conditions lists of loops in rest, which those versions write in some files and not in others; 3 documents keep 9 property_items lists that are no run of objects; 1 snippet keeps the 2 compressed_wire_table fields of its broken wires, which store no route `rsrc/route.zig` reads; 13 documents keep the std_num_min, std_num_max and std_num_inc of 23 numerics, which store a record, not decoded; 3 documents keep the select_range_list_2 of 3 case structures whose first two fields are bytes, not decoded; 7 documents before LabVIEW 10.0 keep the default_data of 14 DCOs, a value the data space holds, with which control_defaults_agree confirms it agrees; 2 roots keep in rest an origin of zero, which every other root leaves out; 19 documents whose heaps are in the split form keep in rest the connector_tm of 55 variables, 0 on each, which that form writes on some variables and not on others" } },
    .{ .name = "fields_in_order", .statement = "the fields of every object follow catalog.order, but where catalog.placements moves one for the object's class", .check = .{ .vi = visitWith(Ordered) } },
    .{ .name = "flag_bits_named", .statement = "every object sets only flag bits that the model names for its kind: those of the member of lw.tree.Object.Flags its kind selects", .check = .{ .vi = visitWith(FlagBits) }, .expect = .{ .documents = 10146, .violations = 825249, .reason = "a document violates it once per kind and bit where an object of the kind sets the bit and the model does not name it for the kind: 400 bits of 40 kinds, by kind the count of bits and of violations part 21 (140,417), label 20 (131,416), control 29 (107,052), pane 9 (79,456), picture_item_part 12 (72,644), terminal_holder 18 (39,364), frame 14 (36,364), terminal 18 (33,530), dco 8 (22,089), case_structure 17 (21,322), arrow 7 (18,870), node 15 (17,810), tunnel 11 (13,866), sub_vi 14 (13,020), loop 12 (11,837), primitive 15 (11,002), structure 16 (8,643), property_node 14 (6,723), bundle_by_name 5 (6,354), scale 21 (4,659), list_item 7 (3,682), shift_register 9 (3,200), panel_root 4 (3,135), invoke_node 11 (3,076), call_library 7 (2,288), in_place_element_structure 9 (2,234), wire 8 (2,044), border_node 8 (1,675), property_item 1 (1,351), compound_arithmetic_terminal 3 (1,236), build_array_terminal 4 (1,007), compound_arithmetic 2 (824), variable 6 (761), other 7 (741), control_group 8 (677), flat_sequence 3 (665), border_node_pair 1 (95), constant 3 (65), annex 2 (43) and conditional_terminal 1 (12)" } },
    .{ .name = "owners_hold", .statement = "the owner of every object is the object whose field holds it, and a root has none", .check = .{ .vi = visitWith(Owners) } },
    .{ .name = "members_name_kinds", .statement = "the terminals of a node, structure or terminal are terminal holders it owns and its label a text label it owns; the frames of a structure are frames; the signals of a frame are signals; the ends of a wire are terminal holders; the part a terminal holder owns is a terminal or a constant; the control of a constant or a DCO is a control", .check = .{ .vi = visitWith(Kinds) } },
    .{ .name = "path_browse_modes", .statement = "every path control of a file of LabVIEW 9.0 that a LabVIEW before 10.0 saved, or of a file of 10.0 or later, holds browse_options, whose selection mode selects files, folders or either, existing paths, new ones or either, and sets no other bit; no object keeps browse_options in rest", .check = .{ .vi = visitWith(BrowseModes) } },
    .{ .name = "constants_unbounded", .statement = "a constant of a block diagram has no bounds, and the control that shows its value has, alone of the objects it holds", .check = .{ .vi = visitWith(Constants) } },
};
