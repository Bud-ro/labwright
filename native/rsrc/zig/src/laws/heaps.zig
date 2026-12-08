const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const c = law.c;

const u16_limit = 0xffff;
const signal_reserved_bits = 0x3000;
const rgb_max = 0xffffff;
const space_shift = 16;
const width_shift = 16;
const byte_bits = 8;
const high_byte_shift = 24;
const ring_value_list = 0x1ea;
const std_num_min_list = 0x220;
const std_num_inc_list = 0x222;
const f64_bytes = 8;
const enum_ring_class = 0x57;

fn heapsFramedToEnd(ctx: *Ctx) void {
    for (ctx.rows(.heap), 0..) |h, i| {
        if (h.tail.len != 0) ctx.fail(.heap, @intCast(i), "{d} bytes after the last framed record", .{h.tail.len});
    }
}

fn recordsByShape(ctx: *Ctx) void {
    for (ctx.rows(.record)) |r| ctx.count(r.shape, 1);
}

fn recordForms(ctx: *Ctx) void {
    for (ctx.rows(.record)) |r| {
        var bits: u8 = r.form;
        while (bits != 0) : (bits &= bits - 1) ctx.count(@as(u64, 1) << @intCast(@ctz(bits)), 1);
    }
}

fn countedLengthWidths(ctx: *Ctx) void {
    for (ctx.rows(.record)) |r| {
        if (r.shape != c.LW_RECORD_BYTES) continue;
        const width = law.lw.heap.LengthWidth.written(r.extent, r.form & c.LW_FORM_LONG_LENGTH != 0);
        if (width != .byte) ctx.count(@as(u64, @backingInt(width)) << width_shift | r.id, 1);
    }
}

fn itemsByKind(ctx: *Ctx) void {
    for (ctx.rows(.item)) |item| ctx.count(item.kind, 1);
}

fn uncatalogued(r: law.rows.Record) ?u16 {
    if (r.shape == c.LW_RECORD_OBJECT) return null;
    const space = law.idSpace(r);
    if (law.attribute_row[space][r.id] != law.no_row) return null;
    if (space == c.LW_IDS_LIST and law.attribute_row[c.LW_IDS_TOKEN][r.id] != law.no_row) return null;
    return space;
}

fn uncataloguedRecords(ctx: *Ctx) void {
    _ = ctx.rows(.attribute);
    for (ctx.rows(.record)) |r| {
        if (uncatalogued(r)) |space| ctx.count(space, 1);
    }
}

fn uncataloguedRecordIds(ctx: *Ctx) void {
    _ = ctx.rows(.attribute);
    for (ctx.rows(.record)) |r| {
        if (uncatalogued(r)) |space| ctx.count(@as(u64, space) << space_shift | r.id, 1);
    }
}

fn uncataloguedRecordIdsFinish(ctx: *Ctx) void {
    var spaces: [law.id_spaces]u64 = @splat(0);
    var keys = ctx.state.tallies.keyIterator();
    while (keys.next()) |k| spaces[@intCast(k.* >> space_shift)] += 1;
    ctx.state.tallies.clearRetainingCapacity();
    for (spaces, 0..) |n, space| {
        if (n != 0) ctx.count(space, n);
    }
}

fn signalKinds(ctx: *Ctx, comptime bad: fn (u32) bool, comptime what: []const u8) void {
    _ = ctx.rows(.attribute);
    const records = ctx.rows(.record);
    for (ctx.rows(.object), 0..) |o, i| {
        if (o.role != c.LW_ROLE_WIRE) continue;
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
    _ = ctx.rows(.attribute);
    _ = ctx.rows(.class);
    const records = ctx.rows(.record);
    for (ctx.rows(.object), 0..) |o, i| {
        if (o.heap != c.LW_HEAP_DIAGRAM) continue;
        var held: u32 = 0;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (law.isAttribute(records[k], law.named.const_value)) held += 1;
        }
        if (held != 0 and o.class_code != law.named.constant_class) ctx.fail(.object, @intCast(i), "a constValue record on class 0x{x}", .{o.class_code});
        if (held > 1) ctx.fail(.object, @intCast(i), "{d} constValue records", .{held});
    }
}

fn colourRecordsRgb(ctx: *Ctx) void {
    const attributes = ctx.rows(.attribute);
    for (ctx.rows(.record)) |r| {
        if (r.shape != c.LW_RECORD_NUMBER) continue;
        const row = law.attribute_row[c.LW_IDS_ATTRIBUTE][r.id];
        if (row != law.no_row and attributes[row].value == c.LW_VALUE_COLOR and r.value > rgb_max) ctx.count(@as(u64, r.id) << byte_bits | r.value >> high_byte_shift, 1);
    }
}

fn eightByteListEntries(ctx: *Ctx) void {
    const records = ctx.rows(.record);
    for (records, 0..) |r, k| {
        if (r.shape != c.LW_RECORD_LIST or !(r.id == ring_value_list or (r.id >= std_num_min_list and r.id <= std_num_inc_list))) continue;
        var it = law.children(law.rows.Record, records, @intCast(k));
        while (it.next()) |j| {
            if (records[j].shape == c.LW_RECORD_BYTES and records[j].extent != f64_bytes) ctx.fail(.record, j, "a bytes record of {d} bytes in list 0x{x}", .{ records[j].extent, r.id });
        }
    }
}

fn ringValueListsInRings(ctx: *Ctx) void {
    const records = ctx.rows(.record);
    var lists: u32 = 0;
    for (records) |r| {
        if (r.shape == c.LW_RECORD_LIST and r.id == ring_value_list) lists += 1;
    }
    var owned: u32 = 0;
    for (ctx.rows(.object)) |o| {
        if (o.class_code != enum_ring_class) continue;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (records[k].shape == c.LW_RECORD_LIST and records[k].id == ring_value_list) owned += 1;
        }
    }
    if (owned != lists) ctx.fail(.record, law.none, "{d} of {d} lists 0x1ea lie in an enum or ring", .{ owned, lists });
}

fn isBytesAttribute(r: law.rows.Record, id: u32) bool {
    return r.shape == c.LW_RECORD_BYTES and law.isAttribute(r, id);
}

fn ownedBytesAttributes(ctx: *Ctx, heap: u8, class: u16, id: u32) u32 {
    const records = ctx.rows(.record);
    var owned: u32 = 0;
    for (ctx.rows(.object)) |o| {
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
const automation_refnum_class = 0xaf;

fn oleCompoundFiles(ctx: *Ctx) void {
    var files: u32 = 0;
    for (ctx.rows(.record), 0..) |r, k| {
        if (!isBytesAttribute(r, ole_compound_file)) continue;
        files += 1;
        const b = ctx.bytes(.{ .at = r.value, .len = r.extent });
        if (b.len % ole_sector != 0 or !std.mem.startsWith(u8, b, &ole_signature)) ctx.fail(.record, @intCast(k), "{d} bytes that are no compound file", .{r.extent});
        ctx.count(r.extent, 1);
    }
    const owned = ownedBytesAttributes(ctx, c.LW_HEAP_PANEL, automation_refnum_class, ole_compound_file);
    if (owned != files) ctx.fail(.record, law.none, "{d} of {d} records 0x117 lie in a panel object of class 0xaf", .{ owned, files });
}

const xcontrol_variant = 0x17c;
const xcontrol_class = 0x102;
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
    for (ctx.rows(.record), 0..) |r, k| {
        if (!isBytesAttribute(r, xcontrol_variant)) continue;
        variants += 1;
        const count = variantTypeCount(ctx.bytes(.{ .at = r.value, .len = r.extent })) orelse {
            ctx.fail(.record, @intCast(k), "{d} bytes that do not frame as a variant's types and top-level list", .{r.extent});
            continue;
        };
        ctx.count(count, 1);
    }
    const owned = ownedBytesAttributes(ctx, c.LW_HEAP_PANEL, xcontrol_class, xcontrol_variant);
    if (owned != variants) ctx.fail(.record, law.none, "{d} of {d} records 0x17c lie in a panel object of class 0x102", .{ owned, variants });
}

const dotnet_type_name = 0x23a;
const invoke_parameter_class = 0x112;
const printable_first = 0x20;
const printable_last = 0x7e;
const assembly_version = ", Version=";

fn dotnetTypeNames(ctx: *Ctx) void {
    var names: u32 = 0;
    for (ctx.rows(.record), 0..) |r, k| {
        if (!isBytesAttribute(r, dotnet_type_name)) continue;
        names += 1;
        const b = ctx.bytes(.{ .at = r.value, .len = r.extent });
        const text = b.len >= 2 and b[b.len - 1] == 0 and for (b[0 .. b.len - 1]) |ch| {
            if (ch < printable_first or ch > printable_last) break false;
        } else true;
        if (!text or std.mem.indexOf(u8, b, assembly_version) == null) ctx.fail(.record, @intCast(k), "{d} bytes that are no assembly-qualified type name ended by one zero byte", .{r.extent});
        ctx.count(dotnet_type_name, 1);
    }
    const owned = ownedBytesAttributes(ctx, c.LW_HEAP_DIAGRAM, invoke_parameter_class, dotnet_type_name);
    if (owned != names) ctx.fail(.record, law.none, "{d} of {d} records 0x23a lie in a diagram object of class 0x112", .{ owned, names });
}

const xnode_terminal_text = 0x8c;
const xnode_terminal_class = 0x106;
const menu = 0xfa;
const menu_owner_class = 0x68;
const menu_root_at = 24;
const menu_root = "\x00\x00\x00\x08Menu Bar";

fn ownedOpcodes(ctx: *Ctx, heap: u8, class: u16, id: u32) u32 {
    const records = ctx.rows(.record);
    var owned: u32 = 0;
    for (ctx.rows(.object)) |o| {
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
    for (ctx.rows(.record), 0..) |r, k| {
        if (law.isOpcode(r, xnode_terminal_text)) {
            texts += 1;
            const printable = for (ctx.bytes(.{ .at = r.value, .len = r.extent })) |ch| {
                if (ch < printable_first or ch > printable_last) break false;
            } else true;
            if (!printable) ctx.fail(.record, @intCast(k), "{d} bytes that are not printable ASCII", .{r.extent});
            ctx.count(xnode_terminal_text, 1);
        } else if (law.isOpcode(r, menu)) {
            menus += 1;
            const b = ctx.bytes(.{ .at = r.value, .len = r.extent });
            if (b.len < menu_root_at + menu_root.len or !std.mem.eql(u8, b[menu_root_at..][0..menu_root.len], menu_root)) ctx.fail(.record, @intCast(k), "{d} bytes without the root item at offset 24", .{r.extent});
            ctx.count(menu, 1);
        }
    }
    const owned_texts = ownedOpcodes(ctx, c.LW_HEAP_DIAGRAM, xnode_terminal_class, xnode_terminal_text);
    if (owned_texts != texts) ctx.fail(.record, law.none, "{d} of {d} records 0x8c lie in a diagram object of class 0x106", .{ owned_texts, texts });
    const owned_menus = ownedOpcodes(ctx, c.LW_HEAP_PANEL, menu_owner_class, menu);
    if (owned_menus != menus) ctx.fail(.record, law.none, "{d} of {d} records 0xfa lie in a panel object of class 0x68", .{ owned_menus, menus });
}

const plot_image_list = 0x242;
const entry_group = 0x19;
const graph_class = 0x5e;
const plot_image_slots = [_]u16{ 0x1f, 0x20, 0x21 };

fn plotImageSlotsHold(ctx: *Ctx, records: law.Rows(.record), entry: u32) bool {
    var it = law.children(law.rows.Record, records, entry);
    var n: usize = 0;
    while (it.next()) |k| : (n += 1) {
        const r = records[k];
        if (n >= plot_image_slots.len or r.id != plot_image_slots[n]) return false;
        const form: law.rows.Form = @bitCast(r.form);
        if (r.shape == c.LW_RECORD_BYTES and form.opcode) {
            ctx.count(r.id, 1);
            for (ctx.rows(.object_text)) |t| {
                if (t.text.len != 0 and t.text.at == r.value) return false;
            }
        } else if (r.shape != c.LW_RECORD_NUMBER or form.opcode) return false;
    }
    return n == plot_image_slots.len;
}

fn plotImageLists(ctx: *Ctx) void {
    const records = ctx.rows(.record);
    var lists: u32 = 0;
    for (records, 0..) |r, k| {
        if (r.shape != c.LW_RECORD_LIST or r.id != plot_image_list) continue;
        lists += 1;
        var it = law.children(law.rows.Record, records, @intCast(k));
        while (it.next()) |e| {
            if (records[e].shape != c.LW_RECORD_LIST or records[e].id != entry_group or !plotImageSlotsHold(ctx, records, e)) ctx.fail(.record, e, "an entry of list 0x242 that does not hold the slots 0x1f, 0x20 and 0x21", .{});
        }
    }
    var owned: u32 = 0;
    for (ctx.rows(.object)) |o| {
        if (o.heap != c.LW_HEAP_PANEL or o.class_code != graph_class) continue;
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (records[k].shape == c.LW_RECORD_LIST and records[k].id == plot_image_list) owned += 1;
        }
    }
    if (owned != lists) ctx.fail(.record, law.none, "{d} of {d} lists 0x242 lie in a panel object of class 0x5e", .{ owned, lists });
}

const c_stream = struct {
    const number_first = 0x04;
    const number_last = 0x06;
    const close_first = 0x08;
    const close_last = 0x0b;
    const open_first = 0x10;
    const open_last = 0x13;
    const listed_last = 0x17;
    const plain_last = 0x1f;
    const page_mask = 0x03;
    const counted_high = 0xc;
    const half_marker = 0xff;
    const word_marker = 0xfe;
    const tag_short = 0xfb;
    const tag_oid = 0xfd;
    const tag_number = 0xfe;
    const tag_number_fa = 0xfa;
    const tag_empty = 0xf8;
    const max_depth = 1024;
    const eight_byte_ids = [_]u16{ 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163, 0x164 };
};

const CStream = struct { framed: bool, oids: u32 = 0, eights: u32 = 0 };

fn widthOf(high: u8) ?usize {
    return switch (high) {
        0x0, 0xe => 0,
        0x2 => 1,
        0x4 => 2,
        0x6 => 3,
        0x8 => 4,
        else => null,
    };
}

fn cStream(s: []const u8) CStream {
    var out: CStream = .{ .framed = false };
    var stack: [c_stream.max_depth]u16 = undefined;
    var depth: usize = 0;
    var p: usize = 0;
    while (p < s.len) {
        if (s.len - p < 2) return out;
        const l = s[p];
        const id: u16 = @as(u16, l & c_stream.page_mask) << 8 | s[p + 1];
        if (l <= c_stream.plain_last) {
            const listed = s.len - p >= 4 and switch (s[p + 3]) {
                c_stream.tag_short, c_stream.tag_oid, c_stream.tag_number, c_stream.tag_number_fa, c_stream.tag_empty => true,
                else => false,
            };
            if (l >= c_stream.close_first and l <= c_stream.close_last) {
                if (depth == 0 or stack[depth - 1] != id) return out;
                depth -= 1;
                p += 2;
            } else if (l >= c_stream.number_first and l <= c_stream.number_last) {
                if (std.mem.indexOfScalar(u16, &c_stream.eight_byte_ids, id) != null) out.eights += 1;
                p += 2;
            } else if (l >= c_stream.open_first and l <= c_stream.listed_last and listed) {
                const n = s[p + 2];
                var q = p + 3;
                for (0..n) |_| {
                    if (q >= s.len) return out;
                    switch (s[q]) {
                        c_stream.tag_short => {
                            q += 1 + 2 * @as(usize, n);
                            break;
                        },
                        c_stream.tag_number, c_stream.tag_number_fa => q += 3,
                        c_stream.tag_oid => {
                            out.oids += 1;
                            q += 1;
                        },
                        c_stream.tag_empty => q += 1,
                        else => return out,
                    }
                }
                if (q > s.len) return out;
                if (l <= c_stream.open_last) {
                    if (depth == c_stream.max_depth) return out;
                    stack[depth] = id;
                    depth += 1;
                }
                p = q;
            } else {
                p += 2;
            }
        } else {
            const low = l & 0x0f;
            if (low < c_stream.number_first or low > c_stream.number_last) return out;
            const high = l >> 4;
            if (high == c_stream.counted_high) {
                if (s.len - p < 3) return out;
                const marker = s[p + 2];
                var head: usize = 3;
                var len: usize = marker;
                if (marker == c_stream.half_marker) {
                    if (s.len - p < 5) return out;
                    len = std.mem.readInt(u16, s[p + 3 ..][0..2], .big);
                    head = 5;
                } else if (marker == c_stream.word_marker) {
                    if (s.len - p < 7) return out;
                    len = std.mem.readInt(u32, s[p + 3 ..][0..4], .big);
                    head = 7;
                }
                if (s.len - p < head or s.len - p - head < len) return out;
                p += head + len;
            } else {
                const w = widthOf(high) orelse return out;
                if (s.len - p < 2 + w) return out;
                p += 2 + w;
            }
        }
    }
    out.framed = depth == 0;
    return out;
}

fn cHeapStreamsFrame(ctx: *Ctx) void {
    for (ctx.rows(.c_heap), 0..) |h, i| {
        if (!cStream(ctx.bytes(h.stream)).framed) ctx.fail(.c_heap, @intCast(i), "a stream of {d} bytes that does not read as records to its end", .{h.stream.len});
    }
}

fn cHeapValuesCounted(ctx: *Ctx) void {
    for (ctx.rows(.c_heap), 0..) |h, i| {
        const s = cStream(ctx.bytes(h.stream));
        if (!s.framed) continue;
        const wanted = @as(u64, s.oids) + 4 * @as(u64, s.eights);
        if (wanted != h.values_count) ctx.fail(.c_heap, @intCast(i), "{d} values where its items tagged 0xfd and eight-byte ids call for {d}", .{ h.values_count, wanted });
    }
}

fn heapTypeIndicesInRun(ctx: *Ctx) void {
    _ = ctx.rows(.attribute);
    var run: ?u32 = null;
    for (ctx.rows(.heap_types)) |h| {
        if (h.form == c.LW_HEAP_TYPES_COMPACT) run = h.a;
    }
    const count = run orelse return;
    const records = ctx.rows(.record);
    var lowest: u32 = law.none;
    for (ctx.rows(.object), 0..) |o, i| {
        var it = law.ownRecords(records, o);
        while (it.next()) |k| {
            if (!law.isAttribute(records[k], law.named.type_desc_index)) continue;
            const v = records[k].value;
            ctx.count(o.heap, 1);
            lowest = @min(lowest, v);
            if (v == 0 or v > count) ctx.fail(.record, k, "object {d} names heap type {d} of {d}", .{ i, v, count });
        }
    }
    if (lowest != law.none and lowest != 1) ctx.fail(.object, law.none, "the lowest heap type index is {d}, not 1", .{lowest});
}

pub const laws = [_]law.Law{
    .{ .name = "eight_byte_list_entries", .statement = "every bytes record directly inside a list 0x1ea, 0x220, 0x221 or 0x222 holds eight bytes", .needs = &.{.record}, .check = eightByteListEntries },
    .{ .name = "ring_value_lists_in_rings", .statement = "every list 0x1ea is a record of an enum or ring object of its own", .needs = &.{ .record, .object }, .check = ringValueListsInRings },
    .{ .name = "ole_compound_files", .statement = "every bytes record of attribute 0x117 is a compound file, its signature D0 CF 11 E0 A1 B1 1A E1 and a whole number of 512-byte sectors, and a record of a panel object of class 0xaf of its own; those of each length equal the pinned table", .needs = &.{ .record, .object }, .check = oleCompoundFiles, .pins = &.{
        .{ .key = "2560", .count = 2 },
        .{ .key = "3584", .count = 2 },
    } },
    .{ .name = "xcontrol_variants", .statement = "every bytes record of attribute 0x17c is a record of a panel object of class 0x102 of its own and begins as a flattened variant: a version word, a u32 count of types, that many types each led by a u16 length of at least 4, and a top-level list of one type, the last, as a u16 1 and a u16 count - 1; those of each type count equal the pinned table", .needs = &.{ .record, .object }, .check = xcontrolVariants, .pins = &.{
        .{ .key = "4", .count = 1 },
        .{ .key = "5", .count = 2 },
        .{ .key = "6", .count = 2 },
        .{ .key = "7", .count = 2 },
        .{ .key = "8", .count = 1 },
        .{ .key = "10", .count = 2 },
        .{ .key = "11", .count = 1 },
        .{ .key = "15", .count = 2 },
        .{ .key = "22", .count = 2 },
        .{ .key = "35", .count = 3 },
        .{ .key = "45", .count = 1 },
    } },
    .{ .name = "dotnet_type_names", .statement = "every bytes record of attribute 0x23a is a record of a diagram object of class 0x112 of its own and is printable ASCII ended by one zero byte that holds ', Version=': an assembly-qualified .NET type name; their number equals the pinned table", .needs = &.{ .record, .object }, .check = dotnetTypeNames, .key = .hex, .pins = &.{
        .{ .key = "0x23a", .count = 195 },
    } },
    .{ .name = "xnode_texts_and_menus", .statement = "every bytes record of opcode 0x8c is a record of a diagram object of class 0x106 of its own and is printable ASCII; every bytes record of opcode 0xfa is a record of a panel object of class 0x68 of its own and holds at offset 24 the big-endian length 8 and the text 'Menu Bar'; their number by opcode equals the pinned table", .needs = &.{ .record, .object }, .check = xnodeTextsAndMenus, .key = .hex, .pins = &.{
        .{ .key = "0x8c", .count = 985 },
        .{ .key = "0xfa", .count = 31 },
    } },
    .{ .name = "plot_image_lists", .statement = "every list 0x242 is a record of a panel object of class 0x5e of its own, and each of its entries holds three records, 0x1f, 0x20 and 0x21 in that order, each a number or a bytes record under an opcode, none of them an object text; the bytes records of each id equal the pinned table", .needs = &.{ .record, .object, .object_text }, .check = plotImageLists, .key = .hex, .pins = &.{
        .{ .key = "0x1f", .count = 4 },
        .{ .key = "0x20", .count = 2 },
        .{ .key = "0x21", .count = 2 },
    } },
    .{ .name = "c_heap_streams_frame", .statement = "the stream of every c heap reads to its end as heap records whose items tagged 0xfd hold no oid and whose items tagged 0xf8 hold nothing, each scope it opens closed in it", .needs = &.{.c_heap}, .check = cHeapStreamsFrame },
    .{ .name = "c_heap_values_counted", .statement = "a c heap holds one value per item tagged 0xfd and four per record of no value bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163 or 0x164", .needs = &.{.c_heap}, .check = cHeapValuesCounted },
    .{ .name = "heaps_framed_to_end", .statement = "every heap is framed into records to its last byte", .needs = &.{.heap}, .check = heapsFramedToEnd },
    .{ .name = "records_by_shape", .statement = "the number of heap records of each shape equals the pinned table", .needs = &.{.record}, .check = recordsByShape, .key = .enumeration, .key_enum = "lw_record_shape", .pins = &.{
        .{ .key = "record_object", .count = 6153726 },
        .{ .key = "record_list", .count = 6316996 },
        .{ .key = "record_number", .count = 24691192 },
        .{ .key = "record_bytes", .count = 4602220 },
        .{ .key = "record_reference", .count = 3128221 },
    } },
    .{ .name = "record_forms", .statement = "the number of heap records carrying each form bit equals the pinned table", .needs = &.{.record}, .check = recordForms, .key = .enumeration, .key_enum = "lw_record_form", .pins = &.{
        .{ .key = "form_wide_oid", .count = 4 },
        .{ .key = "form_opcode", .count = 3177299 },
        .{ .key = "form_flag_set", .count = 25853 },
        .{ .key = "form_short_list", .count = 2549640 },
    } },
    .{ .name = "counted_length_widths", .statement = "the number of bytes records whose length follows a marker in two or four bytes, by width and id, equals the pinned table", .needs = &.{.record}, .check = countedLengthWidths, .key = .hex, .pins = &.{
        .{ .key = "0x10019", .count = 15536 },
        .{ .key = "0x10020", .count = 2 },
        .{ .key = "0x10022", .count = 915 },
        .{ .key = "0x1002e", .count = 2093 },
        .{ .key = "0x100fa", .count = 23 },
        .{ .key = "0x10117", .count = 4 },
        .{ .key = "0x1017c", .count = 12 },
        .{ .key = "0x1025a", .count = 168 },
        .{ .key = "0x1025d", .count = 51 },
        .{ .key = "0x1026c", .count = 436 },
        .{ .key = "0x2001f", .count = 4 },
        .{ .key = "0x2025a", .count = 15 },
        .{ .key = "0x2026c", .count = 40 },
    } },
    .{ .name = "items_by_kind", .statement = "the number of list items of each kind equals the pinned table", .needs = &.{.item}, .check = itemsByKind, .key = .enumeration, .key_enum = "lw_item_kind", .pins = &.{
        .{ .key = "item_number", .count = 6316996 },
        .{ .key = "item_number_fa", .count = 19386 },
    } },
    .{ .name = "uncatalogued_records", .statement = "the number of records whose id the catalogue lacks for its id space equals the pinned table", .needs = &.{ .record, .attribute }, .check = uncataloguedRecords, .key = .enumeration, .key_enum = "lw_id_space", .pins = &.{
        .{ .key = "ids_attribute", .count = 108817 },
        .{ .key = "ids_opcode", .count = 1055 },
        .{ .key = "ids_reference", .count = 59977 },
        .{ .key = "ids_list", .count = 4693575 },
    } },
    .{ .name = "uncatalogued_record_ids", .statement = "the number of distinct ids the catalogue lacks, by id space, equals the pinned table", .needs = &.{ .record, .attribute }, .check = uncataloguedRecordIds, .finish = uncataloguedRecordIdsFinish, .key = .enumeration, .key_enum = "lw_id_space", .pins = &.{
        .{ .key = "ids_attribute", .count = 176 },
        .{ .key = "ids_opcode", .count = 13 },
        .{ .key = "ids_reference", .count = 37 },
        .{ .key = "ids_list", .count = 97 },
    } },
    .{ .name = "signal_kinds_u16", .statement = "the lastSignalKind of every wire fits 16 bits", .needs = &.{ .object, .record, .attribute }, .check = signalKindsU16 },
    .{ .name = "signal_kind_bits_clear", .statement = "the lastSignalKind of every wire has bits 12 and 13 clear", .needs = &.{ .object, .record, .attribute }, .check = signalKindBitsClear },
    .{ .name = "const_values_on_constants", .statement = "a diagram object holds a constValue record only if it is a constant, and at most one", .needs = &.{ .object, .record, .attribute, .class }, .check = constValuesOnConstants },
    .{ .name = "heap_type_indices_in_run", .statement = "the heap type indices objects hold run from 1 to at most the count the compact DTHP gives; how many objects of each heap hold one equals the pinned table", .needs = &.{ .object, .record, .attribute, .heap_types }, .check = heapTypeIndicesInRun, .key = .enumeration, .key_enum = "lw_heap_kind", .pins = &.{
        .{ .key = "heap_diagram", .count = 1310741 },
        .{ .key = "heap_panel", .count = 241116 },
    } },
    .{ .name = "colour_records_rgb", .statement = "the colour records that are not 24-bit RGB values, by attribute id and high byte, equal the pinned table", .needs = &.{ .record, .attribute }, .check = colourRecordsRgb, .key = .hex, .pins = &.{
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
