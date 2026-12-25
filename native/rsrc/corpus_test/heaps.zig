const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const std = @import("std");
const Ctx = law.Ctx;

const u16_limit = 0xffff;
const signal_reserved_bits = 0x3000;
const rgb_max = 0xffffff;
const space_shift = 16;
const byte_bits = 8;
const high_byte_shift = 24;
const ring_value_list = 0x1ea;
const std_num_min_list = 0x220;
const std_num_inc_list = 0x222;
const f64_bytes = 8;
const enum_ring_class = law.class(0x57);

fn framedToEnd(ctx: *Ctx) void {
    for (ctx.rows(lw.Stored.Heap), 0..) |h, i| {
        if (h.rest.len != 0) ctx.fail(.heap, i, "{d} bytes after the last framed record", .{h.rest.len});
    }
}

fn uncataloged(r: lw.Stored.Record) ?lw.catalog.Attribute.IdSpace {
    if (r.shape == .object) return null;
    const space = law.idSpace(r);
    if (law.attributeRow(space, r.id) != law.no_row) return null;
    if (space == .list and law.attributeRow(.token, r.id) != law.no_row) return null;
    return space;
}

fn uncatalogedRecordIds(ctx: *Ctx) void {
    for (ctx.heapRecords()) |r| {
        if (uncataloged(r)) |space| ctx.count(law.tallyKey(space) << space_shift | r.id, 1);
    }
}

fn uncatalogedRecordIdsFinish(ctx: *Ctx) void {
    var spaces: [law.id_spaces]u64 = @splat(0);
    var keys = ctx.state.tallies.keyIterator();
    while (keys.next()) |k| spaces[@intCast(k.* >> space_shift)] += 1;
    ctx.state.tallies.clearRetainingCapacity();
    for (spaces, 0..) |n, space| {
        if (n != 0) ctx.count(space, n);
    }
}

fn signalKinds(ctx: *Ctx, comptime bad: fn (u32) bool, comptime what: []const u8) void {
    const records = ctx.rows(lw.Stored.Record);
    for (ctx.rows(lw.Derived.Object), 0..) |o, i| {
        if (o.role != .wire) continue;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (law.isAttribute(records[k], law.named.last_signal_kind) and bad(records[k].value)) ctx.fail(.record, k, "lastSignalKind 0x{x} of object {d} " ++ what, .{ records[k].value, i });
        }
    }
}

fn wide(v: u32) bool {
    return v > u16_limit;
}

fn reserved(v: u32) bool {
    return v & signal_reserved_bits != 0;
}

fn signalKindsU16(ctx: *Ctx) void {
    signalKinds(ctx, wide, "is wider than 16 bits");
}

fn signalKindBitsClear(ctx: *Ctx) void {
    signalKinds(ctx, reserved, "sets bit 12 or 13");
}

fn constValuesOnConstants(ctx: *Ctx) void {
    const records = ctx.rows(lw.Stored.Record);
    for (ctx.rows(lw.Derived.Object), 0..) |o, i| {
        if (o.heap != .diagram) continue;
        var held: u32 = 0;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (law.isAttribute(records[k], law.named.const_value)) held += 1;
        }
        if (held != 0 and o.class_code != law.named.constant_class) ctx.fail(.object, i, "a constValue record on class 0x{x}", .{o.class_code});
        if (held > 1) ctx.fail(.object, i, "{d} constValue records", .{held});
    }
}

fn colorRecordsRgb(ctx: *Ctx) void {
    const attributes = lw.catalog.attributes;
    for (ctx.heapRecords()) |r| {
        if (r.shape != .number) continue;
        const row = law.attributeRow(.attribute, r.id);
        if (row != law.no_row and attributes[row].value_kind == .color and r.value > rgb_max) ctx.count(@as(u64, r.id) << byte_bits | r.value >> high_byte_shift, 1);
    }
}

fn eightByteListEntries(ctx: *Ctx) void {
    const records = ctx.heapRecords();
    for (records, 0..) |r, k| {
        if (r.shape != .list or !(r.id == ring_value_list or (r.id >= std_num_min_list and r.id <= std_num_inc_list))) continue;
        var it = law.children(lw.Stored.Record, records, @intCast(k));
        while (it.next()) |j| {
            if (records[j].shape == .bytes and records[j].extent != f64_bytes) ctx.fail(.record, j, "a bytes record of {d} bytes in list 0x{x}", .{ records[j].extent, r.id });
        }
    }
}

fn ringValueListsInRings(ctx: *Ctx) void {
    const records = ctx.heapRecords();
    var lists: u32 = 0;
    for (records) |r| {
        if (r.shape == .list and r.id == ring_value_list) lists += 1;
    }
    var owned: u32 = 0;
    for (ctx.rows(lw.Derived.Object)) |o| {
        if (o.class_code != enum_ring_class) continue;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (records[k].shape == .list and records[k].id == ring_value_list) owned += 1;
        }
    }
    if (owned != lists) ctx.fail(.record, lw.schema.none, "{d} of {d} lists 0x1ea lie in an enum or ring", .{ owned, lists });
}

const item_list_class = law.class(0x0d);
const string_table_opcode = 0x2e;
const shown_item = 0x90;
const const_value = 0x26c;
const dbl_code = 0x0a;

const RingItems = struct { count: u32, shown: ?u32 };

fn ringItems(ctx: *Ctx, records: []const lw.Stored.Record, objects: []const lw.Derived.Object, ring: u32) RingItems {
    var out: RingItems = .{ .count = 0, .shown = null };
    for (ring + 1..objects[ring].end) |d| {
        if (objects[d].class_code != item_list_class) continue;
        var it = law.ownRecords(records, objects[d]);
        while (it.next()) |k| {
            const r = records[k];
            if (r.shape == .bytes and r.flags.opcode and r.id & 0xff == string_table_opcode and out.count == 0) {
                const b = ctx.bytes(.{ .at = r.value, .len = r.extent });
                var i: usize = 0;
                while (i < b.len) : (i += 1 + @as(usize, b[i])) out.count += 1;
            }
            if (r.shape == .number and r.id == shown_item and out.shown == null) out.shown = r.value;
        }
        break;
    }
    return out;
}

fn ringValuesMatchItems(ctx: *Ctx) void {
    const records = ctx.heapRecords();
    const objects = ctx.rows(lw.Derived.Object);
    const types = ctx.rows(lw.Stored.Type);
    const views = ctx.rows(lw.Derived.TypeView);
    for (objects, 0..) |o, i| {
        if (o.class_code != enum_ring_class) continue;
        var list: ?u32 = null;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| if (records[k].shape == .list and records[k].id == ring_value_list) {
            list = k;
            break;
        };
        const items = ringItems(ctx, records, objects, @intCast(i));
        const code: ?u8 = if (o.type == .none) null else @backingInt(law.viewOf(views, o.type).resolved.at(types).code);
        var values: u32 = 0;
        var value_at_shown: ?i64 = null;
        if (list) |l| {
            var k = l + 1;
            while (k < records[l].end) : (k = records[k].end) {
                const r = records[k];
                const value: i64 = switch (r.shape) {
                    .number => if (code == dbl_code) break ctx.fail(.object, i, "a number in the list of a DBL ring", .{}) else r.value,
                    .bytes => if (r.extent == f64_bytes and code == dbl_code) @intFromFloat(@as(f64, @bitCast(std.mem.readInt(u64, ctx.bytes(.{ .at = r.value, .len = r.extent })[0..f64_bytes], .big)))) else break ctx.fail(.object, i, "a value of {d} bytes for a ring of code 0x{x}", .{ r.extent, code orelse 0 }),
                    else => continue,
                };
                if (items.shown == values) value_at_shown = value;
                values += 1;
            }
            if (values != items.count) ctx.fail(.object, i, "{d} values for {d} items", .{ values, items.count });
        }
        if (o.heap != .diagram or o.parent == .none or o.parent.unwrap().?.at(objects).class_code != law.named.constant_class) continue;
        const shown = items.shown orelse continue;
        var p = law.ownRecords(records, o.parent.unwrap().?.at(objects));
        while (p.next()) |k| {
            const r = records[k];
            if (r.id != const_value or r.shape != .number) continue;
            const want: i64 = value_at_shown orelse shown;
            if (r.value != want) ctx.fail(.object, i, "holds {d}, its shown item {d} has value {d}", .{ r.value, shown, want });
            break;
        }
    }
}

fn isBytesAttribute(r: lw.Stored.Record, id: u32) bool {
    return r.shape == .bytes and law.isAttribute(r, id);
}

fn ownedBytesAttributes(ctx: *Ctx, heap: lw.Stored.Heap.Kind, class: lw.catalog.Class.Code, id: u32) u32 {
    const records = ctx.rows(lw.Stored.Record);
    var owned: u32 = 0;
    for (ctx.rows(lw.Derived.Object)) |o| {
        if (o.heap != heap or o.class_code != class) continue;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (isBytesAttribute(records[k], id)) owned += 1;
        }
    }
    return owned;
}

const ole_compound_file = 0x117;
const ole_signature = [_]u8{ 0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1 };
const ole_sector = 512;
const automation_refnum_class = law.class(0xaf);

fn oleCompoundFiles(ctx: *Ctx) void {
    var files: u32 = 0;
    for (ctx.heapRecords(), 0..) |r, k| {
        if (!isBytesAttribute(r, ole_compound_file)) continue;
        files += 1;
        const b = ctx.bytes(.{ .at = r.value, .len = r.extent });
        if (b.len % ole_sector != 0 or !std.mem.startsWith(u8, b, &ole_signature)) ctx.fail(.record, k, "{d} bytes that are no compound file", .{r.extent});
    }
    const owned = ownedBytesAttributes(ctx, .panel, automation_refnum_class, ole_compound_file);
    if (owned != files) ctx.fail(.record, lw.schema.none, "{d} of {d} records 0x117 lie in a panel object of class 0xaf", .{ owned, files });
}

const xcontrol_variant = 0x17c;
const xcontrol_class = law.class(0x102);
const variant_head = 8;
const type_head_min = 4;

fn variantTypeCount(b: []const u8) ?u32 {
    if (b.len < variant_head) return null;
    const count = std.mem.readInt(u32, b[4..8], .big);
    var at: usize = variant_head;
    for (0..count) |_| {
        if (b.len - at < 2) return null;
        const len = std.mem.readInt(u16, b[at..][0..2], .big);
        if (len < type_head_min or len > b.len - at) return null;
        at += len;
    }
    if (count == 0 or b.len - at < 4) return null;
    if (std.mem.readInt(u16, b[at..][0..2], .big) != 1 or std.mem.readInt(u16, b[at + 2 ..][0..2], .big) != count - 1) return null;
    return count;
}

fn xcontrolVariants(ctx: *Ctx) void {
    var variants: u32 = 0;
    for (ctx.heapRecords(), 0..) |r, k| {
        if (!isBytesAttribute(r, xcontrol_variant)) continue;
        variants += 1;
        if (variantTypeCount(ctx.bytes(.{ .at = r.value, .len = r.extent })) == null) ctx.fail(.record, k, "{d} bytes that do not frame as a variant's types and top-level list", .{r.extent});
    }
    const owned = ownedBytesAttributes(ctx, .panel, xcontrol_class, xcontrol_variant);
    if (owned != variants) ctx.fail(.record, lw.schema.none, "{d} of {d} records 0x17c lie in a panel object of class 0x102", .{ owned, variants });
}

const dotnet_type_name = 0x23a;
const invoke_parameter_class = law.class(0x112);
const printable_first = 0x20;
const printable_last = 0x7e;
const assembly_version = ", Version=";

fn dotnetTypeNames(ctx: *Ctx) void {
    var names: u32 = 0;
    for (ctx.heapRecords(), 0..) |r, k| {
        if (!isBytesAttribute(r, dotnet_type_name)) continue;
        names += 1;
        const b = ctx.bytes(.{ .at = r.value, .len = r.extent });
        const text = b.len >= 2 and b[b.len - 1] == 0 and for (b[0 .. b.len - 1]) |ch| {
            if (ch < printable_first or ch > printable_last) break false;
        } else true;
        if (!text or std.mem.find(u8, b, assembly_version) == null) ctx.fail(.record, k, "{d} bytes that are no assembly-qualified type name ended by one zero byte", .{r.extent});
    }
    const owned = ownedBytesAttributes(ctx, .diagram, invoke_parameter_class, dotnet_type_name);
    if (owned != names) ctx.fail(.record, lw.schema.none, "{d} of {d} records 0x23a lie in a diagram object of class 0x112", .{ owned, names });
}

const xnode_terminal_text = 0x8c;
const xnode_terminal_class = law.class(0x106);
const menu = 0xfa;
const menu_owner_class = law.class(0x68);
const menu_root_at = 24;
const menu_root = "\x00\x00\x00\x08Menu Bar";

fn ownedOpcodes(ctx: *Ctx, heap: lw.Stored.Heap.Kind, class: lw.catalog.Class.Code, id: u32) u32 {
    const records = ctx.rows(lw.Stored.Record);
    var owned: u32 = 0;
    for (ctx.rows(lw.Derived.Object)) |o| {
        if (o.heap != heap or o.class_code != class) continue;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (law.isOpcode(records[k], id)) owned += 1;
        }
    }
    return owned;
}

fn xnodeTextsAndMenus(ctx: *Ctx) void {
    var texts: u32 = 0;
    var menus: u32 = 0;
    for (ctx.heapRecords(), 0..) |r, k| {
        if (law.isOpcode(r, xnode_terminal_text)) {
            texts += 1;
            const printable = for (ctx.bytes(.{ .at = r.value, .len = r.extent })) |ch| {
                if (ch < printable_first or ch > printable_last) break false;
            } else true;
            if (!printable) ctx.fail(.record, k, "{d} bytes that are not printable ASCII", .{r.extent});
        } else if (law.isOpcode(r, menu)) {
            menus += 1;
            const b = ctx.bytes(.{ .at = r.value, .len = r.extent });
            if (b.len < menu_root_at + menu_root.len or !std.mem.eql(u8, b[menu_root_at..][0..menu_root.len], menu_root)) ctx.fail(.record, k, "{d} bytes without the root item at offset 24", .{r.extent});
        }
    }
    const owned_texts = ownedOpcodes(ctx, .diagram, xnode_terminal_class, xnode_terminal_text);
    if (owned_texts != texts) ctx.fail(.record, lw.schema.none, "{d} of {d} records 0x8c lie in a diagram object of class 0x106", .{ owned_texts, texts });
    const owned_menus = ownedOpcodes(ctx, .panel, menu_owner_class, menu);
    if (owned_menus != menus) ctx.fail(.record, lw.schema.none, "{d} of {d} records 0xfa lie in a panel object of class 0x68", .{ owned_menus, menus });
}

const plot_image_list = 0x242;
const entry_group = 0x19;
const graph_class = law.class(0x5e);
const plot_image_slots = [_]u16{ 0x1f, 0x20, 0x21 };

fn plotImageSlotsHold(ctx: *Ctx, records: []const lw.Stored.Record, entry: u32) bool {
    var it = law.children(lw.Stored.Record, records, entry);
    var n: usize = 0;
    while (it.next()) |k| : (n += 1) {
        const r = records[k];
        if (n >= plot_image_slots.len or r.id != plot_image_slots[n]) return false;
        const opcode = r.flags.opcode;
        if (r.shape == .bytes and opcode) {
            for (ctx.rows(lw.Derived.ObjectText)) |t| {
                if (t.text.len != 0 and t.text.at == r.value) return false;
            }
        } else if (r.shape != .number or opcode) return false;
    }
    return n == plot_image_slots.len;
}

fn plotImageLists(ctx: *Ctx) void {
    const records = ctx.heapRecords();
    var lists: u32 = 0;
    for (records, 0..) |r, k| {
        if (r.shape != .list or r.id != plot_image_list) continue;
        lists += 1;
        var it = law.children(lw.Stored.Record, records, @intCast(k));
        while (it.next()) |e| {
            if (records[e].shape != .list or records[e].id != entry_group or !plotImageSlotsHold(ctx, records, e)) ctx.fail(.record, e, "an entry of list 0x242 that does not hold the slots 0x1f, 0x20 and 0x21", .{});
        }
    }
    var owned: u32 = 0;
    for (ctx.rows(lw.Derived.Object)) |o| {
        if (o.heap != .panel or o.class_code != graph_class) continue;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (records[k].shape == .list and records[k].id == plot_image_list) owned += 1;
        }
    }
    if (owned != lists) ctx.fail(.record, lw.schema.none, "{d} of {d} lists 0x242 lie in a panel object of class 0x5e", .{ owned, lists });
}

const four_value_ids = [_]u16{ 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163, 0x164 };

fn cHeapStreamsFrame(ctx: *Ctx) void {
    const records = ctx.rows(lw.Stored.Record);
    const faults = ctx.rows(lw.Derived.Fault);
    for (ctx.rows(lw.Stored.CHeap), 0..) |h, i| {
        if (h.rest.len != 0) ctx.fail(.c_heap, i, "{d} bytes after the last framed record", .{h.rest.len});
        for (faults) |f| {
            if (f.section == h.section and f.reason != .older_form_not_derived) ctx.fail(.c_heap, i, "a fault of reason {d} at {d}", .{ f.reason, f.at });
        }
        for (h.records.slice(records), @backingInt(h.records.first)..) |r, k| {
            if (r.flags.unclosed) ctx.fail(.record, k, "a scope left open", .{});
            const holds = r.shape == .object or r.shape == .reference;
            if (holds and r.flags.bare_oid == r.flags.void_oid) ctx.fail(.record, k, "an object or reference of form {d}", .{law.tallyKey(r.flags)});
        }
    }
}

fn cHeapValuesCounted(ctx: *Ctx) void {
    const records = ctx.rows(lw.Stored.Record);
    for (ctx.rows(lw.Stored.CHeap), 0..) |h, i| {
        var wanted: u64 = 0;
        for (h.records.slice(records)) |r| {
            if (r.flags.bare_oid) wanted += 1;
            const blank = r.shape == .number and r.extent == 0 and !r.flags.one;
            if (blank and std.mem.findScalar(u16, &four_value_ids, r.id) != null) wanted += 4;
        }
        if (wanted != h.values.count) ctx.fail(.c_heap, i, "{d} values where its records call for {d}", .{ h.values.count, wanted });
    }
}

fn typeIndicesInRun(ctx: *Ctx) void {
    var run: ?u32 = null;
    for (ctx.rows(lw.Stored.HeapTypeList)) |h| {
        if (h.form == .compact) run = h.a;
    }
    const count = run orelse return;
    const records = ctx.rows(lw.Stored.Record);
    var lowest: u32 = lw.schema.none;
    for (ctx.rows(lw.Derived.Object), 0..) |o, i| {
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (!law.isAttribute(records[k], law.named.type_desc_index)) continue;
            const v = records[k].value;
            lowest = @min(lowest, v);
            if (v == 0 or v > count) ctx.fail(.record, k, "object {d} names heap type {d} of {d}", .{ i, v, count });
        }
    }
    if (lowest != lw.schema.none and lowest != 1) ctx.fail(.object, lw.schema.none, "the lowest heap type index is {d}, not 1", .{lowest});
}

const older_forms = [_]@TypeOf(law.tag("BDHc")){ law.tag("BDHc"), law.tag("FPHc"), law.tag("BDHP"), law.tag("FPHP") };

fn olderFormsFaulted(ctx: *Ctx) void {
    const sections = ctx.rows(lw.Stored.Section);
    const faults = ctx.rows(lw.Derived.Fault);
    var heaps: u32 = 0;
    var faulted: u32 = 0;
    for (sections, 0..) |s, i| {
        const older = std.mem.findScalar(@TypeOf(law.tag("BDHc")), &older_forms, s.tag) != null;
        var n: u32 = 0;
        for (faults) |f| n += @intFromBool(@backingInt(f.section) == i and f.reason == .older_form_not_derived);
        if (n != @intFromBool(older)) ctx.fail(.section, i, "{d} faults of reason older_form_not_derived", .{n});
        const t = law.fourccText(s.tag);
        heaps += @intFromBool(std.mem.eql(u8, t[0..3], "BDH") or std.mem.eql(u8, t[0..3], "FPH"));
        faulted += n;
    }
    if (heaps != 0 and ctx.rows(lw.Derived.Object).len == 0 and faulted == 0) ctx.fail(.section, lw.schema.none, "{d} heap sections, no object and no fault of reason older_form_not_derived", .{heaps});
}

pub const laws = [_]law.Spec{
    .{ .name = "eight_byte_list_entries", .statement = "every bytes record directly inside a list 0x1ea, 0x220, 0x221 or 0x222 holds eight bytes", .needs = &.{ .record, .heap }, .check = eightByteListEntries },
    .{ .name = "ring_values_match_items", .statement = "the list 0x1ea of a ring holds one value per item, numbers but for a ring of type DBL (0x0a), whose values are eight-byte doubles; an enum or ring constant held as a number holds the value of the item it shows (attribute 0x90 of its item list), its index where it has no list", .needs = &.{ .object, .record, .heap, .type, .type_view }, .check = ringValuesMatchItems },
    .{ .name = "ring_value_lists_in_rings", .statement = "every list 0x1ea is a record of an enum or ring object of its own", .needs = &.{ .record, .heap, .object }, .check = ringValueListsInRings },
    .{ .name = "ole_compound_files", .statement = "every bytes record of attribute 0x117 is a compound file, its signature D0 CF 11 E0 A1 B1 1A E1 and a whole number of 512-byte sectors, and a record of a panel object of class 0xaf of its own", .needs = &.{ .record, .heap, .object }, .check = oleCompoundFiles },
    .{ .name = "xcontrol_variants", .statement = "every bytes record of attribute 0x17c is a record of a panel object of class 0x102 of its own and begins as a flattened variant: a version word, a u32 count of types, that many types each led by a u16 length of at least 4, and a top-level list of one type, the last, as a u16 1 and a u16 count - 1", .needs = &.{ .record, .heap, .object }, .check = xcontrolVariants },
    .{ .name = "dotnet_type_names", .statement = "every bytes record of attribute 0x23a is a record of a diagram object of class 0x112 of its own and is printable ASCII ended by one zero byte that holds ', Version=': an assembly-qualified .NET type name", .needs = &.{ .record, .heap, .object }, .check = dotnetTypeNames },
    .{ .name = "xnode_texts_and_menus", .statement = "every bytes record of opcode 0x8c is a record of a diagram object of class 0x106 of its own and is printable ASCII; every bytes record of opcode 0xfa is a record of a panel object of class 0x68 of its own and holds at offset 24 the big-endian length 8 and the text 'Menu Bar'", .needs = &.{ .record, .heap, .object }, .check = xnodeTextsAndMenus },
    .{ .name = "plot_image_lists", .statement = "every list 0x242 is a record of a panel object of class 0x5e of its own, and each of its entries holds three records, 0x1f, 0x20 and 0x21 in that order, each a number or a bytes record under an opcode, none of them an object text", .needs = &.{ .record, .heap, .object, .object_text }, .check = plotImageLists },
    .{ .name = "c_heap_streams_frame", .statement = "the stream of every c heap reads to its end as heap records, with no fault but the one that says no object is derived from it, and each scope it opens closed in it, and every object and reference in it holds no oid: its tag is 0xfd or 0xf8 alone", .needs = &.{ .c_heap, .record, .fault }, .check = cHeapStreamsFrame },
    .{ .name = "older_forms_faulted", .statement = "a section has one fault of reason older_form_not_derived when its tag is BDHc, FPHc, BDHP or FPHP and none otherwise, and a document that holds a heap section (tag BDH* or FPH*) and derives no object has such a fault", .needs = &.{ .section, .fault, .object }, .check = olderFormsFaulted },
    .{ .name = "c_heap_values_counted", .statement = "a c heap holds one value per object or reference whose tag 0xfd stands alone and four per number of no bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163 or 0x164", .needs = &.{ .c_heap, .record }, .check = cHeapValuesCounted },
    .{ .name = "heaps_framed_to_end", .statement = "every heap is framed into records to its last byte", .needs = &.{.heap}, .check = framedToEnd },
    .{ .name = "uncataloged_record_ids", .statement = "the number of distinct ids the catalog lacks, by id space, equals the pinned table", .needs = &.{ .record, .heap }, .check = uncatalogedRecordIds, .finish = uncatalogedRecordIdsFinish, .key = .enumeration, .keyEnum = law.namer(lw.catalog.Attribute.IdSpace), .pins = &.{
        .{ .key = "attribute", .count = 175 },
        .{ .key = "opcode", .count = 13 },
        .{ .key = "reference", .count = 37 },
        .{ .key = "list", .count = 90 },
    } },
    .{ .name = "signal_kinds_u16", .statement = "the lastSignalKind of every wire fits 16 bits", .needs = &.{ .object, .record }, .check = signalKindsU16 },
    .{ .name = "signal_kind_bits_clear", .statement = "the lastSignalKind of every wire has bits 12 and 13 clear", .needs = &.{ .object, .record }, .check = signalKindBitsClear },
    .{ .name = "const_values_on_constants", .statement = "a diagram object holds a constValue record only if it is a constant, and at most one", .needs = &.{ .object, .record }, .check = constValuesOnConstants },
    .{ .name = "heap_type_indices_in_run", .statement = "the heap type indices objects hold run from 1 to at most the count the compact DTHP gives", .needs = &.{ .object, .record, .heap_type_list }, .check = typeIndicesInRun },
    .{ .name = "color_records_rgb", .statement = "the color records that are not 24-bit RGB values, by attribute id and high byte, equal the pinned table", .needs = &.{ .record, .heap }, .check = colorRecordsRgb, .key = .hex, .pins = &.{
        .{ .key = "0x2001", .count = 4969 },
        .{ .key = "0x202a", .count = 5 },
        .{ .key = "0x2045", .count = 2 },
        .{ .key = "0x2046", .count = 2 },
        .{ .key = "0x204e", .count = 2 },
        .{ .key = "0x2053", .count = 2 },
        .{ .key = "0x2054", .count = 4 },
        .{ .key = "0x207f", .count = 761 },
        .{ .key = "0x2080", .count = 583 },
        .{ .key = "0x2101", .count = 13401 },
        .{ .key = "0x2102", .count = 2 },
        .{ .key = "0x2103", .count = 85 },
        .{ .key = "0x2105", .count = 8 },
        .{ .key = "0x2106", .count = 2 },
        .{ .key = "0x2107", .count = 2030 },
        .{ .key = "0x2145", .count = 2 },
        .{ .key = "0x2146", .count = 2 },
        .{ .key = "0x214e", .count = 2 },
        .{ .key = "0x2153", .count = 2 },
        .{ .key = "0x2154", .count = 4 },
        .{ .key = "0x2180", .count = 446 },
        .{ .key = "0x2401", .count = 393703 },
        .{ .key = "0x2801", .count = 518424 },
        .{ .key = "0x2a01", .count = 1 },
        .{ .key = "0x2b01", .count = 121 },
        .{ .key = "0x6f01", .count = 477513 },
        .{ .key = "0x11901", .count = 1 },
    } },
};
