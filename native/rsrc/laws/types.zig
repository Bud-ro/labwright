//! DRAFT: The laws of the types of a document.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

fn undecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi, tags: []const []const u8) void {
    var any = false;
    for (doc.undecoded.items()) |r| {
        for (tags) |t| {
            if (!std.mem.eql(u8, &r.tag, t)) continue;
            any = true;
            ctx.fail("{s} {d} is undecoded", .{ &r.tag, r.id });
        }
    }
    if (!any and vi.types.list.len == 0) ctx.skip();
}

fn vctpDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    undecoded(ctx, doc, vi, &.{"VCTP"});
}

fn dthpDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    undecoded(ctx, doc, vi, &.{"DTHP"});
}

fn refsDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    undecoded(ctx, doc, vi, &.{ "CONP", "FPTD" });
}

fn ownRefs(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    const v = law.savedBy(doc) orelse return ctx.skip();
    const before = !v.atLeast(8, 6);
    var any = false;
    for ([_]?*const *const lw.types.Type{ vi.types.connector_pane, vi.types.datalog }, [_]lw.Slice(lw.types.Type){ vi.types.connector_pane_types, vi.types.datalog_types }, [_][]const u8{ "CONP", "FPTD" }) |entry, own, tag| {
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
        if (f.id == .td_offset and f.value.kind == .number and f.value.as.number == k) return;
    }
    ctx.fail("entry {d} names object {d}, whose td_offset names another", .{ k, o.oid });
}

fn entriesNamed(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    var any = false;
    for (vi.data_spaces.items()) |d| {
        for (d.values.items(), 0..) |v, k| {
            any = true;
            namedBy(ctx, k, v);
        }
    }
    if (!any) ctx.skip();
}

/// DRAFT: Whether the types of `vi` are decoded; where not, the law does not apply.
fn anyDecoded(ctx: *Ctx, vi: *const lw.Vi) bool {
    if (vi.types.list.len != 0) return true;
    ctx.skip();
    return false;
}

/// DRAFT: Calls `check(ctx, t)` on every type of `vi` and every base of a typedef.
fn everyOne(ctx: *Ctx, vi: *const lw.Vi, comptime check: fn (*Ctx, *const lw.types.Type) void) void {
    if (!anyDecoded(ctx, vi)) return;
    for (vi.types.list.items()) |*t| {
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

fn tagVersions(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (!anyDecoded(ctx, vi)) return;
    const saved = vi.settings.version;
    for (vi.types.list.items()) |t| {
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

fn connectorPatterns(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (!anyDecoded(ctx, vi)) return;
    for (vi.types.list.items()) |t| {
        if (t.code.shape() != .function) continue;
        const c = t.as.function.connector;
        if (c.pattern > last_pattern) ctx.fail("pattern {d}", .{c.pattern});
        if (c.turn != 0 and c.turn != 1 and c.turn != 2 and c.turn != 3 and c.turn != 6) ctx.fail("turn {d}", .{c.turn});
    }
    const pane = vi.types.connector_pane orelse return;
    if (pane.*.code.shape() == .function and pane.*.as.function.connector.turn > 2) ctx.fail("the connector pane's turn is {d}", .{pane.*.as.function.connector.turn});
}

fn resolvesTo(ctx: *Ctx, t: *const lw.types.Type) void {
    if (t.resolved != lw.types.resolved(t)) ctx.fail("a type of code 0x{x:0>2} resolves to another type than its typedefs reach", .{@backingInt(t.code)});
    switch (t.code.shape()) {
        .typedef => resolvesTo(ctx, t.as.typedef.base),
        .array => resolvesTo(ctx, t.as.array.element),
        .cluster => for (t.as.cluster.members.items()) |m| resolvesTo(ctx, m),
        .none, .numeric, .unit, .enumeration, .string, .poly, .tag, .function, .measure, .refnum, .pointer, .block, .block_of, .fixed_point, .unknown => {},
    }
}

fn eachResolves(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.types.list.len == 0 and vi.types.connector_pane_types.len == 0) return ctx.skip();
    for (vi.types.list.items()) |*t| resolvesTo(ctx, t);
    for (vi.types.connector_pane_types.items()) |*t| resolvesTo(ctx, t);
    for (vi.types.datalog_types.items()) |*t| resolvesTo(ctx, t);
}

fn parameterFlags(ctx: *Ctx, t: *const lw.types.Type) void {
    if (t.code.shape() != .function) return;
    for (t.as.function.parameters.items()) |p| {
        if (p.flags.bit_10 and !p.flags.output) ctx.fail("bit_10 on an input", .{});
        if (!p.flags.bit_15) continue;
        const r = p.type.resolved;
        if (r.code.shape() != .refnum or r.as.refnum.kind != .class_instance) ctx.fail("bit_15 on a parameter of no class", .{});
    }
}

fn connectorByKind(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    const s = vi.settings;
    const pane = vi.types.connector_pane orelse return ctx.skip();
    const paneless = switch (s.kind) {
        .control, .global, .polymorphic => true,
        else => false,
    };
    const function = pane.*.code.shape() == .function;
    if (function == paneless) ctx.fail("a VI of kind {t} and a connector pane of code 0x{x:0>2}", .{ s.kind, @backingInt(pane.*.code) });
}

fn heapTypesAtTail(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (!anyDecoded(ctx, vi) or vi.types.heap.len == 0) return ctx.skip();
    const end = @intFromPtr(vi.types.heap.ptr + vi.types.heap.len);
    if (end != @intFromPtr(vi.types.top.ptr + vi.types.top.len)) ctx.fail("the heap types end short of the top types", .{});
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

fn visit(comptime check: fn (*Ctx, *const lw.types.Type) void) fn (*Ctx, *const lw.Doc, *const lw.Vi) void {
    return struct {
        fn run(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
            everyOne(ctx, vi, check);
        }
    }.run;
}

fn mapsDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    undecoded(ctx, doc, vi, &.{"TM80"});
}

fn valuesDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    undecoded(ctx, doc, vi, &.{"DFDS"});
}

fn dataSpaceMapped(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (!anyDecoded(ctx, vi)) return;
    var dfds = false;
    for (doc.undecoded.items()) |r| dfds = dfds or (std.mem.eql(u8, &r.tag, "DFDS") and r.id == 0);
    var mapped = false;
    for (vi.data_spaces.items()) |m| {
        mapped = mapped or m.id == 0;
        dfds = dfds or (m.id == 0 and m.values.len != 0);
    }
    if (dfds != mapped) ctx.fail("DFDS {} and the type map of id 0 {}", .{ dfds, mapped });
}

pub const laws = [_]law.Spec{
    .{ .name = "types_resolved", .statement = "every type of a VI, and every base, element and member it holds, resolves to the type the bases of its typedefs reach", .check = .{ .vi = eachResolves } },
    .{ .name = "data_spaces_decoded", .statement = "no TM80 resource of a VI or a control stays undecoded", .check = .{ .vi = mapsDecoded } },
    .{ .name = "data_space_values_decoded", .statement = "no DFDS resource of a VI or a control stays undecoded", .check = .{ .vi = valuesDecoded }, .expect = .{ .documents = 77, .violations = 77, .reason = "LABORATORIOS.vi of LabVIEW 7.0, whose types are not decoded, and 76 data spaces where the reader stops within a value it does not read: at a refnum of a kind it does not read in 36, waveform or dynamic data in 28, an array in 9, and a map, a set and a fixed-point number in one each" } },
    .{ .name = "data_space_objects", .statement = "every value of a data space that is an object is held by a constant or DCO whose td_offset names its entry", .check = .{ .vi = entriesNamed } },
    .{ .name = "data_space_mapped", .statement = "a document whose types are decoded holds DFDS of id 0 exactly when it holds the type map of id 0", .check = .{ .vi = dataSpaceMapped } },
    .{ .name = "types_decoded", .statement = "no VCTP resource of a VI or a control stays undecoded", .check = .{ .vi = vctpDecoded } },
    .{ .name = "heap_types_decoded", .statement = "no DTHP resource of a VI or a control stays undecoded", .check = .{ .vi = dthpDecoded }, .expect = .{ .documents = 1, .violations = 1, .reason = "LABORATORIOS.vi of LabVIEW 7.0, whose DTHP takes a form of its own, not decoded" } },
    .{ .name = "type_refs_decoded", .statement = "no CONP or FPTD resource of a VI or a control stays undecoded", .check = .{ .vi = refsDecoded }, .expect = .{ .documents = 1, .violations = 1, .reason = "LABORATORIOS.vi of LabVIEW 7.0 holds an FPTD resource not decoded" } },
    .{ .name = "type_refs_own_types", .statement = "the connector pane and the datalog type of a file before LabVIEW 8.6, and only of one, are the last of types their resources hold of their own", .check = .{ .vi = ownRefs } },
    .{ .name = "enum_types_have_items", .statement = "every enumeration type has items", .check = .{ .vi = visit(enumItems) } },
    .{ .name = "type_codes_named", .statement = "the code of every type, the kind of every refnum and the flavor of every measure is named in the catalog", .check = .{ .vi = visit(codesNamed) }, .expect = .{ .documents = 19, .violations = 42, .reason = "refnums of kinds 0x23, 0x25, 0x26 and 0x27, which the catalog does not name" } },
    .{ .name = "types_decoded_whole", .statement = "no type holds bytes not decoded", .check = .{ .vi = visit(unknownBytes) }, .expect = .{ .documents = 1501, .violations = 4513, .reason = "the byte after the client of a data value reference (2698), the 16 bytes after the version of a tag refnum (1160 of kinds visa, ivi, user_defined, user_defined_tag and user_defined_tag_flattened, and 3 longer), what follows the kind of a tag type (610), and 42 refnums of kinds lv_object_control, callback, 0x27, class_instance and user_event" } },
    .{ .name = "dot_net_auto_ref_tails", .statement = "every .NET refnum leads with 1 and names a type that holds ', Version='; every automation refnum leads with 1 and holds entries whose first words are 1 and 4, or 1, 2 and 4", .check = .{ .vi = visit(dotNetAutoRef) } },
    .{ .name = "tag_versions", .statement = "the version every VISA, IVI or user-defined tag refnum holds is the version the settings follow", .check = .{ .vi = tagVersions } },
    .{ .name = "connector_patterns", .statement = "the connector of every function type has a pattern of at most 35 and a turn of 0, 1, 2, 3 or 6, and that of the connector pane a turn of 0, 1 or 2", .check = .{ .vi = connectorPatterns } },
    .{ .name = "parameter_flag_bits", .statement = "of the parameters of a function type only an output has bit_10, and only one whose type resolves to a refnum of kind class_instance has bit_15", .check = .{ .vi = visit(parameterFlags) } },
    .{ .name = "connector_function_by_kind", .statement = "the connector pane of a VI is a function type exactly when the VI's kind is none of control, global and polymorphic", .check = .{ .vi = connectorByKind } },
    .{ .name = "heap_types_at_tail", .statement = "the heap types, where there are any, end where the top types end", .check = .{ .vi = heapTypesAtTail }, .expect = .{ .documents = 13, .violations = 13, .reason = "twelve GoCommando VIs and one other keep the heap types away from the end of the top types; why is not known" } },
    .{ .name = "fixed_point_ranges", .statement = "the minimum and maximum of every fixed-point type are the least and greatest integers of its word length, signed where bit 0x40 of its encoding is set, times 2^(integer word length - word length), and its delta is 2^(integer word length - word length); each value leads with 0 or 1, and with 1 where it is negative", .check = .{ .vi = visit(fixedPointRanges) } },
};
