//! DRAFT: The laws of the types of a document.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

fn undecoded(ctx: *Ctx, doc: *const lw.Doc, tags: []const []const u8) void {
    var any = false;
    for (doc.undecoded.items()) |r| {
        for (tags) |t| {
            if (!std.mem.eql(u8, &r.tag, t)) continue;
            any = true;
            ctx.fail("{s} {d} is undecoded", .{ &r.tag, r.id });
        }
    }
    if (!any and doc.types.list.len == 0) ctx.skip();
}

fn vctpDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    undecoded(ctx, doc, &.{"VCTP"});
}

fn dthpDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    undecoded(ctx, doc, &.{"DTHP"});
}

fn refsDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    undecoded(ctx, doc, &.{ "CONP", "CPC2", "CPD2", "FPTD" });
}

fn ownRefs(ctx: *Ctx, doc: *const lw.Doc) void {
    const v = doc.version() orelse return ctx.skip();
    const before = !v.atLeast(8, 6);
    var any = false;
    for ([_]?*const *const lw.types.Type{ doc.types.connector_pane, doc.types.unknown_cpc2, doc.types.datalog }, [_]lw.Slice(lw.types.Type){ doc.types.connector_pane_types, doc.types.unknown_cpc2_types, doc.types.datalog_types }, [_][]const u8{ "CONP", "CPC2", "FPTD" }) |entry, own, tag| {
        const e = entry orelse continue;
        any = true;
        if (before != (own.len != 0)) ctx.fail("{s} holds {d} types of its own in a file of LabVIEW {d}.{d}", .{ tag, own.len, v.major, v.minor });
        if (own.len != 0 and e.* != &own.items()[own.len - 1]) ctx.fail("{s} names a type not last of its own", .{tag});
    }
    if (!any) ctx.skip();
}

fn namedBy(ctx: *Ctx, k: usize, v: lw.types.Data) void {
    if (v.kind == .cluster) {
        for (v.as.cluster.items()) |m| namedBy(ctx, k, m);
        return;
    }
    if (v.kind != .object) return;
    const o = v.as.object;
    if (o.kind != .constant and o.kind != .dco) return ctx.fail("entry {d} names an object of kind {t}", .{ k, o.kind });
    for (o.rest.items()) |f| {
        if (f.id == .tdOffset and f.value.kind == .number and f.value.as.number == k) return;
    }
    ctx.fail("entry {d} names object {d}, whose tdOffset names another", .{ k, o.oid });
}

fn entriesNamed(ctx: *Ctx, doc: *const lw.Doc) void {
    var any = false;
    for (doc.data_spaces.items()) |d| {
        for (d.values.items(), 0..) |v, k| {
            any = true;
            namedBy(ctx, k, v);
        }
    }
    if (!any) ctx.skip();
}

fn anyDecoded(ctx: *Ctx, doc: *const lw.Doc) bool {
    if (doc.types.list.len != 0) return true;
    ctx.skip();
    return false;
}

/// DRAFT: Calls `check(ctx, t)` on every type of `doc` and every base of a typedef.
fn everyOne(ctx: *Ctx, doc: *const lw.Doc, comptime check: fn (*Ctx, *const lw.types.Type) void) void {
    if (!anyDecoded(ctx, doc)) return;
    for (doc.types.list.items()) |*t| {
        var at: *const lw.types.Type = t;
        check(ctx, at);
        while (at.code.shape() == .typedef) {
            at = at.as.typedef.base;
            check(ctx, at);
        }
    }
}

fn enumItems(ctx: *Ctx, t: *const lw.types.Type) void {
    if (t.code.shape() == .enumeration and t.as.enumeration.items.len == 0) ctx.fail("an enumeration with no items", .{});
}

fn codesNamed(ctx: *Ctx, t: *const lw.types.Type) void {
    if (std.enums.tagName(lw.catalog.TypeCode, t.code) == null) ctx.fail("type code 0x{x:0>2} is not named", .{@backingInt(t.code)});
    if (t.code.shape() == .refnum and std.enums.tagName(lw.catalog.RefnumKind, t.as.refnum.kind) == null) ctx.fail("refnum kind 0x{x:0>2} is not named", .{@backingInt(t.as.refnum.kind)});
    if (t.code.shape() == .measure and std.enums.tagName(lw.catalog.MeasureFlavor, t.as.measure) == null) ctx.fail("measure flavor 0x{x:0>2} is not named", .{@backingInt(t.as.measure)});
}

fn unknownBytes(ctx: *Ctx, t: *const lw.types.Type) void {
    if (t.unknown.len == 0) return;
    if (t.code.shape() == .refnum) return ctx.fail("a refnum of kind 0x{x:0>2} holds {d} bytes not decoded", .{ @backingInt(t.as.refnum.kind), t.unknown.len });
    ctx.fail("a type of code 0x{x:0>2} holds {d} bytes not decoded", .{ @backingInt(t.code), t.unknown.len });
}

const assembly_version = ", Version=";
const auto_ref_ids = [_][]const u32{ &.{ 1, 4 }, &.{ 1, 2, 4 } };

fn dotNetAutoRef(ctx: *Ctx, t: *const lw.types.Type) void {
    if (t.code.shape() != .refnum) return;
    const r = t.as.refnum;
    switch (r.kind) {
        .dot_net => if (r.as.dot_net.unknown_lead != 1 or std.mem.find(u8, r.as.dot_net.type_name.items(), assembly_version) == null) ctx.fail("a .NET refnum of lead {d}", .{r.as.dot_net.unknown_lead}),
        .auto_ref => {
            const a = r.as.auto_ref;
            const known = for (auto_ref_ids) |ids| {
                if (ids.len != a.entries.len) continue;
                for (ids, a.entries.items()) |id, e| {
                    if (e[0] != id) break;
                } else break true;
            } else false;
            if (a.unknown_lead != 1 or !known) ctx.fail("an automation refnum of lead {d} and {d} entries of other first words", .{ a.unknown_lead, a.entries.len });
        },
        else => {},
    }
}

fn tagVersions(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyDecoded(ctx, doc)) return;
    const saved = (doc.settings orelse return ctx.skip()).version;
    for (doc.types.list.items()) |t| {
        if (t.code.shape() != .refnum) continue;
        switch (t.as.refnum.kind) {
            .visa, .ivi, .user_defined, .user_defined_tag, .user_defined_tag_flattened => {
                const v = t.as.refnum.as.tag.version;
                if (!internal.eql(v, saved)) ctx.fail("a tag refnum of version {d}.{d}, saved by {d}.{d}", .{ v.major, v.minor, saved.major, saved.minor });
            },
            else => {},
        }
    }
}

const last_pattern = 35;

fn connectorPatterns(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyDecoded(ctx, doc)) return;
    for (doc.types.list.items()) |t| {
        if (t.code.shape() != .function) continue;
        const c = t.as.function.connector;
        if (c.pattern > last_pattern) ctx.fail("pattern {d}", .{c.pattern});
        if (c.turn != 0 and c.turn != 1 and c.turn != 2 and c.turn != 3 and c.turn != 6) ctx.fail("turn {d}", .{c.turn});
    }
    const pane = doc.types.connector_pane orelse return;
    if (pane.*.code.shape() == .function and pane.*.as.function.connector.turn > 2) ctx.fail("the connector pane's turn is {d}", .{pane.*.as.function.connector.turn});
}

fn resolved(t: *const lw.types.Type) *const lw.types.Type {
    var at = t;
    while (at.code.shape() == .typedef) at = at.as.typedef.base;
    return at;
}

fn parameterFlags(ctx: *Ctx, t: *const lw.types.Type) void {
    if (t.code.shape() != .function) return;
    for (t.as.function.parameters.items()) |p| {
        if (p.flags.bit_10 and !p.flags.output) ctx.fail("bit_10 on an input", .{});
        if (!p.flags.bit_15) continue;
        const r = resolved(p.type);
        if (r.code.shape() != .refnum or r.as.refnum.kind != .class_instance) ctx.fail("bit_15 on a parameter of no class", .{});
    }
}

fn connectorByKind(ctx: *Ctx, doc: *const lw.Doc) void {
    const s = doc.settings orelse return ctx.skip();
    const pane = doc.types.connector_pane orelse return ctx.skip();
    const paneless = switch (s.kind) {
        .control, .global, .polymorphic => true,
        else => false,
    };
    const function = pane.*.code.shape() == .function;
    if (function == paneless) ctx.fail("a VI of kind {t} and a connector pane of code 0x{x:0>2}", .{ s.kind, @backingInt(pane.*.code) });
}

fn heapTypesAtTail(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyDecoded(ctx, doc) or doc.types.heap.len == 0) return ctx.skip();
    const end = @intFromPtr(doc.types.heap.ptr + doc.types.heap.len);
    if (end != @intFromPtr(doc.types.top.ptr + doc.types.top.len)) ctx.fail("the heap types end short of the top types", .{});
}

fn cpd2(ctx: *Ctx, doc: *const lw.Doc) void {
    const d = doc.types.unknown_cpd2 orelse return ctx.skip();
    if (doc.types.unknown_cpc2 != d) ctx.fail("unknown_cpd2 is entry {d}, unknown_cpc2 {d}", .{ (@intFromPtr(d) - @intFromPtr(doc.types.top.ptr)) / 8, if (doc.types.unknown_cpc2) |c| (@intFromPtr(c) - @intFromPtr(doc.types.top.ptr)) / 8 else 0 });
}

const Scaled = struct {
    m: i128,
    e: i32,

    fn reduced(x: Scaled) Scaled {
        if (x.m == 0) return .{ .m = 0, .e = 0 };
        const shift: u7 = @intCast(@ctz(x.m));
        return .{ .m = x.m >> shift, .e = x.e + shift };
    }

    fn of(v: lw.types.Type.FixedPoint.Value) Scaled {
        return .{ .m = v.mantissa, .e = v.integer_word_length - @as(i32, v.word_length) };
    }
};

const signed_bit = 0x40;
const max_word_length = 64;

fn fixedPointRanges(ctx: *Ctx, t: *const lw.types.Type) void {
    if (t.code.shape() != .fixed_point) return;
    const x = t.as.fixed_point;
    const signed = x.encoding & signed_bit != 0;
    if (x.word_length == 0 or x.word_length > max_word_length) return ctx.fail("word length {d}", .{x.word_length});
    const e = x.integer_word_length - @as(i32, x.word_length);
    const top: u7 = @intCast(x.word_length - @intFromBool(signed));
    const want = [_]Scaled{ .{ .m = if (signed) -(@as(i128, 1) << top) else 0, .e = e }, .{ .m = (@as(i128, 1) << top) - 1, .e = e }, .{ .m = 1, .e = e } };
    for (want, [_]lw.types.Type.FixedPoint.Value{ x.minimum, x.maximum, x.delta }, [_][]const u8{ "minimum", "maximum", "delta" }) |w, v, name| {
        const got = Scaled.of(v).reduced();
        const r = w.reduced();
        if (got.m != r.m or got.e != r.e) ctx.fail("the {s} is {d} * 2^{d}, not {d} * 2^{d}", .{ name, got.m, got.e, r.m, r.e });
        if (v.lead > 1 or (v.mantissa < 0 and v.lead != 1)) ctx.fail("the {s} leads with {d}", .{ name, v.lead });
    }
}

fn visit(comptime check: fn (*Ctx, *const lw.types.Type) void) fn (*Ctx, *const lw.Doc) void {
    return struct {
        fn run(ctx: *Ctx, doc: *const lw.Doc) void {
            everyOne(ctx, doc, check);
        }
    }.run;
}

fn mapsDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    undecoded(ctx, doc, &.{"TM80"});
}

fn valuesDecoded(ctx: *Ctx, doc: *const lw.Doc) void {
    undecoded(ctx, doc, &.{"DFDS"});
}

fn dataSpaceMapped(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyDecoded(ctx, doc)) return;
    var dfds = false;
    for (doc.undecoded.items()) |r| dfds = dfds or (std.mem.eql(u8, &r.tag, "DFDS") and r.id == 0);
    var mapped = false;
    for (doc.data_spaces.items()) |m| {
        mapped = mapped or m.id == 0;
        dfds = dfds or (m.id == 0 and m.values.len != 0);
    }
    if (dfds != mapped) ctx.fail("DFDS {} and the type map of id 0 {}", .{ dfds, mapped });
}

pub const laws = [_]law.Spec{
    .{ .name = "data_spaces_decoded", .statement = "no TM80 resource of a document stays undecoded", .check = .{ .document = mapsDecoded } },
    .{ .name = "data_space_values_decoded", .statement = "no DFDS resource of a document stays undecoded", .check = .{ .document = valuesDecoded }, .expect = .{ .documents = 77, .violations = 77, .reason = "LABORATORIOS.vi of LabVIEW 7.0, whose types are not decoded, and 76 data spaces where the reader stops within a value it does not read: at a refnum of a kind it does not read in 36, waveform or dynamic data in 28, an array in 9, and a map, a set and a fixed-point number in one each" } },
    .{ .name = "data_space_objects", .statement = "every value of a data space that is an object is held by a constant or DCO whose tdOffset names its entry", .check = .{ .document = entriesNamed } },
    .{ .name = "data_space_mapped", .statement = "a document whose types are decoded holds DFDS of id 0 exactly when it holds the type map of id 0", .check = .{ .document = dataSpaceMapped } },
    .{ .name = "types_decoded", .statement = "no VCTP resource of a document stays undecoded", .check = .{ .document = vctpDecoded } },
    .{ .name = "heap_types_decoded", .statement = "no DTHP resource of a document stays undecoded", .check = .{ .document = dthpDecoded }, .expect = .{ .documents = 1, .violations = 1, .reason = "LABORATORIOS.vi of LabVIEW 7.0, whose DTHP takes a form of its own, not decoded" } },
    .{ .name = "type_refs_decoded", .statement = "no CONP, CPC2, CPD2 or FPTD resource of a document stays undecoded", .check = .{ .document = refsDecoded }, .expect = .{ .documents = 35, .violations = 714, .reason = "35 libraries hold a CONP and a CPC2 resource for each member, which name types of their own in a file that records no version" } },
    .{ .name = "type_refs_own_types", .statement = "the connector pane, unknown_cpc2 and the datalog type of a file before LabVIEW 8.6, and only of one, are the last of types their resources hold of their own", .check = .{ .document = ownRefs } },
    .{ .name = "enum_types_have_items", .statement = "every enumeration type has items", .check = .{ .document = visit(enumItems) } },
    .{ .name = "type_codes_named", .statement = "the code of every type, the kind of every refnum and the flavor of every measure is named in the catalog", .check = .{ .document = visit(codesNamed) }, .expect = .{ .documents = 19, .violations = 42, .reason = "refnums of kinds 0x23, 0x25, 0x26 and 0x27, which the catalog does not name" } },
    .{ .name = "types_decoded_whole", .statement = "no type holds bytes not decoded", .check = .{ .document = visit(unknownBytes) }, .expect = .{ .documents = 1501, .violations = 4513, .reason = "the byte after the client of a data value reference (2698), the 16 bytes after the version of a tag refnum (1160 of kinds visa, ivi, user_defined, user_defined_tag and user_defined_tag_flattened, and 3 longer), what follows the kind of a tag type (610), and 42 refnums of kinds lv_object_control, callback, 0x27, class_instance and user_event" } },
    .{ .name = "dot_net_auto_ref_tails", .statement = "every .NET refnum leads with 1 and names a type that holds ', Version='; every automation refnum leads with 1 and holds entries whose first words are 1 and 4, or 1, 2 and 4", .check = .{ .document = visit(dotNetAutoRef) } },
    .{ .name = "tag_versions", .statement = "the version every VISA, IVI or user-defined tag refnum holds is the version the settings follow", .check = .{ .document = tagVersions } },
    .{ .name = "connector_patterns", .statement = "the connector of every function type has a pattern of at most 35 and a turn of 0, 1, 2, 3 or 6, and that of the connector pane a turn of 0, 1 or 2", .check = .{ .document = connectorPatterns } },
    .{ .name = "parameter_flag_bits", .statement = "of the parameters of a function type only an output has bit_10, and only one whose type resolves to a refnum of kind class_instance has bit_15", .check = .{ .document = visit(parameterFlags) } },
    .{ .name = "connector_function_by_kind", .statement = "the connector pane of a VI is a function type exactly when the VI's kind is none of control, global and polymorphic", .check = .{ .document = connectorByKind } },
    .{ .name = "heap_types_at_tail", .statement = "the heap types, where there are any, end where the top types end", .check = .{ .document = heapTypesAtTail }, .expect = .{ .documents = 13, .violations = 13, .reason = "twelve GoCommando VIs and one other keep the heap types away from the end of the top types; why is not known" } },
    .{ .name = "cpd2_repeats_cpc2", .statement = "where a document holds unknown_cpd2 it is the entry unknown_cpc2 names", .check = .{ .document = cpd2 }, .expect = .{ .documents = 4, .violations = 4, .reason = "four documents hold CPD2 and no CPC2" } },
    .{ .name = "fixed_point_ranges", .statement = "the minimum and maximum of every fixed-point type are the least and greatest integers of its word length, signed where bit 0x40 of its encoding is set, times 2^(integer word length - word length), and its delta is 2^(integer word length - word length); each value leads with 0 or 1, and with 1 where it is negative", .check = .{ .document = visit(fixedPointRanges) } },
};
