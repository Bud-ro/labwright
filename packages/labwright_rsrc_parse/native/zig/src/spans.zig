const std = @import("std");
const Allocator = std.mem.Allocator;
const builder = @import("builder.zig");
const bytes = @import("bytes.zig");
const catalogue = @import("catalogue.zig");
const heap = @import("heap.zig");
const t = @import("tables.zig");

pub const bytes_per_span_estimate = 6;
pub const bits_per_byte = 8;

pub const Grade = struct {
    tier: t.HeapDecodeTier,
    kind_only_bytes: u32 = 0,
};

const semantic: Grade = .{ .tier = .semantic };
const value_kind_known: Grade = .{ .tier = .value_kind_known };
const framed: Grade = .{ .tier = .framed };

noinline fn recordLen(body: []const u8, offset: usize) ?usize {
    return @call(.always_inline, heap.recordLen, .{ body, offset });
}

noinline fn headerLen(body: []const u8, offset: usize) usize {
    return @call(.always_inline, heap.headerLen, .{ body, offset });
}

noinline fn typedListLen(body: []const u8, offset: usize) ?usize {
    return @call(.always_inline, heap.typedListLen, .{ body, offset });
}

noinline fn decodeAttr(body: []const u8, offset: usize) ?heap.Attr {
    return @call(.always_inline, heap.decodeAttr, .{ body, offset });
}

noinline fn textInto(strings: *std.ArrayList(u8), gpa: Allocator, text: []const u8) Allocator.Error!?heap.Span {
    return @call(.always_inline, heap.textInto, .{ strings, gpa, text });
}

noinline fn descriptionInto(strings: *std.ArrayList(u8), gpa: Allocator, payload: []const u8) Allocator.Error!?heap.Span {
    return @call(.always_inline, heap.descriptionInto, .{ strings, gpa, payload });
}

noinline fn pathInto(strings: *std.ArrayList(u8), gpa: Allocator, payload: []const u8) Allocator.Error!?heap.Span {
    return @call(.always_inline, heap.pathInto, .{ strings, gpa, payload });
}

noinline fn printableInto(strings: *std.ArrayList(u8), gpa: Allocator, text: []const u8) Allocator.Error!heap.Span {
    return @call(.always_inline, heap.printableInto, .{ strings, gpa, text });
}

pub fn isObjectHeader(body: []const u8, offset: usize) bool {
    return body[offset] >= heap.lead.open_first and body[offset] <= heap.lead.header_last and headerLen(body, offset) != 0;
}

pub fn isGroupOpen(body: []const u8, offset: usize) bool {
    return body[offset] >= heap.lead.open_first and body[offset] <= heap.lead.open_last and hasTypeTag(body, offset);
}

pub fn isGroupClose(lead_byte: u8) bool {
    return lead_byte >= heap.lead.close_first and lead_byte <= heap.lead.close_last;
}

fn hasTypeTag(body: []const u8, offset: usize) bool {
    return offset + heap.typed_list.items_at <= body.len and heap.isTypeTag(body[offset + heap.typed_list.tag_at]);
}

fn isReferenceLead(lead_byte: u8) bool {
    return lead_byte & heap.lead.ref_mask == heap.lead.ref;
}

fn isReference(body: []const u8, offset: usize) bool {
    const ref = heap.reference;
    if (offset + ref.len > body.len) return false;
    if (body[offset + ref.item_count_at] != ref.item_count or body[offset + ref.tag_at] != heap.type_tag.oid) return false;
    return body[offset + ref.oid_at] & heap.wide_bit == 0 or offset + ref.wide_len <= body.len;
}

fn recordOpcode(body: []const u8, offset: usize) ?heap.Opcode {
    if (offset + heap.counted_header_len > body.len) return null;
    var header_len: usize = heap.counted_header_len;
    var len: usize = body[offset + 2];
    if (len == heap.escaped_len) {
        if (offset + heap.escaped_header_len > body.len) return null;
        header_len = heap.escaped_header_len;
        len = bytes.be16(body, offset + 3);
    }
    if (offset + header_len + len > body.len) return null;
    return @fromBackingInt(body[offset + 1]);
}

fn propertyToken(body: []const u8, offset: usize) ?catalogue.HeapPropertyToken {
    if (offset + heap.pair_len > body.len or isObjectHeader(body, offset)) return null;
    const token: catalogue.HeapPropertyToken = @fromBackingInt(@as(u16, body[offset]) << 8 | body[offset + 1]);
    const form = token.form() orelse return null;
    if (form == .selector) return token;
    if (!hasTypeTag(body, offset) or typedListLen(body, offset) == null) return null;
    return token;
}

fn isCosmClass(class: ?u16) bool {
    return switch (@as(heap.BdClass, @fromBackingInt(class orelse return false))) {
        .chrome, .control_part, .terminal_cluster => true,
        else => false,
    };
}

pub fn grade(body: []const u8, offset: usize, enclosing_class: ?u16) Grade {
    const lead_byte = body[offset];
    if (isObjectHeader(body, offset) or isGroupClose(lead_byte) or isGroupOpen(body, offset)) return semantic;
    if (isReferenceLead(lead_byte)) {
        if (isReference(body, offset)) return semantic;
        if (hasTypeTag(body, offset)) return value_kind_known;
    }
    if (lead_byte == heap.lead.record) {
        const opcode = recordOpcode(body, offset) orelse return framed;
        return if (opcode.isDecoded()) semantic else value_kind_known;
    }
    if (decodeAttr(body, offset)) |attr| {
        const id: heap.RawId = @fromBackingInt(attr.raw);
        if (id.confidence() == .kind_only) return value_kind_known;
        if (attr.width == .container) return .{ .tier = .semantic, .kind_only_bytes = attr.flat.?.len };
        if (id.kind() == .color) {
            if (attr.width != .rgb and attr.width != .f64) return value_kind_known;
            if ((id == .cosm_fg_color or id == .cosm_color_b) and !isCosmClass(enclosing_class)) return value_kind_known;
        }
        return semantic;
    }
    if (propertyToken(body, offset)) |token| return if (token.confidence().? == .kind_only) value_kind_known else semantic;
    if (lead_byte >> 4 == 1 and recordLen(body, offset) == heap.pair_len) return value_kind_known;
    return framed;
}

pub const Described = struct {
    kind: t.HeapSpanKind,
    width: t.HeapValueWidth = .none,
    header_len: usize = heap.pair_len,
    id: u16,
    value: u32 = 0,
    text: ?heap.Span = null,
};

pub const Texts = struct {
    strings: *std.ArrayList(u8),
    gpa: Allocator,
};

fn widthOf(width: heap.Width) t.HeapValueWidth {
    return switch (width) {
        .u8 => .u8,
        .u16 => .u16,
        .u24 => .u24,
        .rgb => .u32,
        .flag => .flag,
        .f64 => .f64,
        .blob => .text,
        .rect => .rect,
        .container => .counted,
    };
}

pub fn isScalar(width: t.HeapValueWidth) bool {
    return switch (width) {
        .u8, .u16, .u24, .u32, .flag => true,
        .none, .f64, .text, .rect, .counted => false,
    };
}

pub fn holdsAscii(id: heap.RawId) bool {
    return id == .short_text or id == .node_name;
}

fn asciiInto(texts: Texts, value: u32) Allocator.Error!?heap.Span {
    if (value == 0) return null;
    var word: [@sizeOf(u32)]u8 = undefined;
    std.mem.writeInt(u32, &word, value, .big);
    const text = word[@clz(value) / bits_per_byte ..];
    if (!bytes.allPrintable(text)) return null;
    const at = texts.strings.items.len;
    try texts.strings.appendSlice(texts.gpa, text);
    return .{ .at = @intCast(at), .len = @intCast(text.len) };
}

pub fn describe(texts: Texts, body: []const u8, offset: usize, len: usize) Allocator.Error!Described {
    const lead_byte = body[offset];
    const second = body[offset + 1];
    if (isObjectHeader(body, offset)) {
        const wide = headerLen(body, offset) == heap.header.wide_len;
        return .{
            .kind = .object_open,
            .width = if (wide) .u32 else .u16,
            .header_len = len,
            .id = bytes.be16(body, offset + heap.header.kind_at),
            .value = if (wide) bytes.be32(body, offset + heap.header.wide_oid_at) else bytes.be16(body, offset + heap.header.oid_at),
        };
    }
    if (isReferenceLead(lead_byte) and isReference(body, offset)) {
        const wide = body[offset + heap.reference.oid_at] & heap.wide_bit != 0;
        return .{
            .kind = .reference,
            .width = if (wide) .u32 else .u16,
            .header_len = len,
            .id = heap.rawId(lead_byte, second),
            .value = if (wide) bytes.be32(body, offset + heap.reference.wide_oid_at) else bytes.be16(body, offset + heap.reference.oid_at),
        };
    }
    if (propertyToken(body, offset)) |token| {
        if (token.form().? == .selector) return .{ .kind = .property, .id = token.key() };
        const list = heap.typed_list;
        var described: Described = .{ .kind = .property, .header_len = list.tag_at, .id = token.key() };
        if (body[offset + list.count_at] == 0) return described;
        if (body[offset + list.tag_at] == heap.type_tag.oid and body[offset + list.items_at] & heap.wide_bit != 0) {
            described.width = .u32;
            described.value = bytes.be32(body, offset + list.tag_at + list.wide_item_len - @sizeOf(u32));
        } else {
            described.width = .u16;
            described.value = bytes.be16(body, offset + list.items_at);
        }
        return described;
    }
    if (isGroupOpen(body, offset)) return .{ .kind = .group_open, .header_len = heap.typed_list.tag_at, .id = second };
    if (isGroupClose(lead_byte)) return .{ .kind = .group_close, .id = second };
    if (lead_byte == heap.lead.record) {
        const opcode: heap.Opcode = @fromBackingInt(second);
        const header_len: usize = if (body[offset + 2] == heap.escaped_len) heap.escaped_header_len else heap.counted_header_len;
        const payload = body[offset + header_len .. offset + len];
        var described: Described = .{ .kind = .record, .header_len = header_len, .id = second };
        const text: ?heap.Span = switch (opcode.shape()) {
            .rectangle => {
                if (payload.len == heap.rect_payload_len) described.width = .rect;
                return described;
            },
            .string => try textInto(texts.strings, texts.gpa, payload),
            .help_text => try descriptionInto(texts.strings, texts.gpa, payload),
            .path => try pathInto(texts.strings, texts.gpa, payload),
            .string_table, .container, .none => null,
        };
        if (text) |found| {
            if (found.len != 0) {
                described.width = .text;
                described.text = found;
            }
        }
        return described;
    }
    if (decodeAttr(body, offset)) |attr| {
        var described: Described = .{ .kind = .attribute, .width = widthOf(attr.width), .id = attr.raw, .value = attr.int orelse 0 };
        if (attr.flat) |flat| described.header_len = flat.at - offset;
        switch (attr.width) {
            .rect => described.header_len = heap.counted_header_len,
            .blob => {
                const source = attr.text.?;
                described.text = try printableInto(texts.strings, texts.gpa, body[source.at..][0..source.len]);
            },
            .u8, .u16, .u24, .rgb, .flag => {
                const id: heap.RawId = @fromBackingInt(attr.raw);
                if (holdsAscii(id)) described.text = try asciiInto(texts, described.value);
            },
            .f64, .container => {},
        }
        return described;
    }
    return .{ .kind = .other, .id = second };
}

const Scope = struct {
    class: ?u16 = null,
    object: t.OptionalObjectId = .none,
};

pub fn frameHeaps(b: *builder.Builder, file: []const u8) Allocator.Error!void {
    const gpa = b.gpa;
    const heaps = b.lists.heap.slice();
    const sections = b.lists.section.slice();
    var scopes: std.ArrayList(Scope) = .empty;
    defer scopes.deinit(gpa);
    const texts: Texts = .{ .strings = &b.span_strings, .gpa = gpa };
    for (0..heaps.len) |row| {
        const section = @backingInt(heaps.items(.section)[row]);
        const arena = if (sections.items(.compressed)[section] != 0) b.inflated else file;
        const body = arena[sections.items(.body_at)[section]..][0..sections.items(.body_len)[section]];
        try builder.reserve(t.Span, &b.lists.span, gpa, body.len / bytes_per_span_estimate);
        const first = b.lists.span.len;
        scopes.clearRetainingCapacity();
        var innermost: Scope = .{};
        var next_object: u32 = heaps.items(.objects_first)[row];
        var semantic_bytes: u32 = 0;
        var value_kind_bytes: u32 = 0;
        var offset: usize = heap.first_record;
        while (offset < body.len) {
            const len = recordLen(body, offset) orelse break;
            if (offset + len > body.len) break;
            var graded = semantic;
            var owner = innermost.object;
            if (isObjectHeader(body, offset)) {
                try scopes.append(gpa, innermost);
                innermost = .{ .class = bytes.be16(body, offset + heap.header.kind_at), .object = @fromBackingInt(@intCast(next_object)) };
                owner = innermost.object;
                next_object += 1;
            } else if (isGroupOpen(body, offset)) {
                try scopes.append(gpa, innermost);
            } else if (isGroupClose(body[offset])) {
                if (scopes.pop()) |outer| innermost = outer;
            } else {
                graded = grade(body, offset, innermost.class);
            }
            const described = try describe(texts, body, offset, len);
            const span = try builder.add(t.Span, &b.lists.span, gpa);
            const spans = b.lists.span.slice();
            spans.items(.bytes_at)[span] = @intCast(offset);
            spans.items(.bytes_len)[span] = @intCast(len);
            spans.items(.tier)[span] = graded.tier;
            spans.items(.kind)[span] = described.kind;
            spans.items(.width)[span] = described.width;
            spans.items(.header_len)[span] = @intCast(described.header_len);
            spans.items(.id)[span] = described.id;
            spans.items(.object)[span] = owner;
            spans.items(.value)[span] = described.value;
            if (described.text) |text| {
                const at = try builder.add(t.SpanText, &b.lists.span_text, gpa);
                const span_texts = b.lists.span_text.slice();
                span_texts.items(.span)[at] = @fromBackingInt(@intCast(span));
                span_texts.items(.text_at)[at] = text.at;
                span_texts.items(.text_len)[at] = text.len;
            }
            const span_len: u32 = @intCast(len);
            switch (graded.tier) {
                .semantic => {
                    semantic_bytes += span_len - graded.kind_only_bytes;
                    value_kind_bytes += graded.kind_only_bytes;
                },
                .value_kind_known => value_kind_bytes += span_len,
                .framed => {},
            }
            offset += len;
        }
        heaps.items(.spans_first)[row] = @intCast(first);
        heaps.items(.spans_count)[row] = @intCast(b.lists.span.len - first);
        heaps.items(.framed_end)[row] = @intCast(offset);
        heaps.items(.semantic_bytes)[row] = semantic_bytes;
        heaps.items(.value_kind_bytes)[row] = value_kind_bytes;
    }
}

const GradeCase = struct {
    name: []const u8,
    hex: []const u8,
    tier: t.HeapDecodeTier,
    kind_only_bytes: u32 = 0,
    enclosing: ?u16 = null,
};

const grade_cases = [_]GradeCase{
    .{ .name = "object header", .hex = "101902fe0050fd002a", .tier = .semantic },
    .{ .name = "group close", .hex = "0855", .tier = .semantic },
    .{ .name = "group open (type tag)", .hex = "10e101fb0007", .tier = .semantic },
    .{ .name = "childRef", .hex = "141901fd0009", .tier = .semantic },
    .{ .name = "C4 bounds (isDecoded)", .hex = "c42d0800000000000a0014", .tier = .semantic },
    .{ .name = "backgroundColor (confirmed)", .hex = "8428ff123456", .tier = .semantic },
    .{ .name = "plotColor (inferred)", .hex = "842affff4242", .tier = .semantic },
    .{ .name = "borderColor (inferred)", .hex = "842bffbcbcbc", .tier = .semantic },
    .{ .name = "raw 0x0CB objFlags (inferred)", .hex = "64cb100000", .tier = .semantic },
    .{ .name = "raw 0x0AF masterPart (inferred)", .hex = "24af09", .tier = .semantic },
    .{ .name = "raw 0x1E7 wire table, small scalar form", .hex = "45e70208", .tier = .semantic },
    .{ .name = "raw 0x1E7 wire table, container: 3-byte header known, 6 payload bytes not decoded", .hex = "c5e706030000000000", .tier = .semantic, .kind_only_bytes = 6 },
    .{ .name = "raw 0x09F lastSignalKind (inferred)", .hex = "449f8350", .tier = .semantic },
    .{ .name = "ddoRef (cross-heap, 100%)", .hex = "145301fd0007", .tier = .semantic },
    .{ .name = "srcDCORef (15-lead leaf ref)", .hex = "151301fd0007", .tier = .semantic },
    .{ .name = "attachmentRef (16-lead leaf ref)", .hex = "168a01fd0007", .tier = .semantic },
    .{ .name = "C4 5F docBounds (decoded rect role)", .hex = "c45f0800000000000a0014", .tier = .semantic },
    .{ .name = "raw 0x26C constValue container: role catalogued, 4 payload bytes not", .hex = "c66cff0004ffffffff", .tier = .semantic, .kind_only_bytes = 4 },
    .{ .name = "empty catalogued container: no interior bytes", .hex = "c5e700", .tier = .semantic },
    .{ .name = "uncatalogued raw 0x199 container: extent known, role/content not", .hex = "c59902aabb", .tier = .value_kind_known },
    .{ .name = "C4 44 container44: known shape, contents not decoded", .hex = "c44400", .tier = .value_kind_known },
    .{ .name = "C4 26 rect26: structural rect, role undetermined", .hex = "c4260800000000000a0014", .tier = .value_kind_known },
    .{ .name = "uncatalogued tag with grammar-known width", .hex = "249905", .tier = .value_kind_known },
    .{ .name = "raw 0x023 field23 stays kindOnly", .hex = "242301", .tier = .value_kind_known },
    .{ .name = "leaf with an fe (class) attribute", .hex = "145301fe0034", .tier = .value_kind_known },
    .{ .name = "fd-escape ref (32-bit oid form) decodes as a semantic typed reference", .hex = "157701fd800000000100", .tier = .semantic },
    .{ .name = "uncatalogued bare 2-byte selector", .hex = "159924df", .tier = .value_kind_known },
    .{ .name = "raw 0x231 inline property-item-name string", .hex = "c631055363616c65", .tier = .semantic },
    .{ .name = "raw 0x26C constant-value text blob", .hex = "c66cff000a00000006526f626f7421", .tier = .semantic },
    .{ .name = "raw 0x220 stdNumMin f64", .hex = "c62008bff0000000000000", .tier = .semantic },
    .{ .name = "raw 0x222 stdNumInc f64", .hex = "c622080000000000000000", .tier = .semantic },
    .{ .name = "partRole u8 (66 = annex part role)", .hex = "24df42", .tier = .semantic },
    .{ .name = "partRole u16 (8002 = numeric-control role)", .hex = "44df1f42", .tier = .semantic },
    .{ .name = "raw 0x020 u32 inside bigMultiCosm = colour", .hex = "8420ff101010", .tier = .semantic, .enclosing = 0x0c },
    .{ .name = "raw 0x020 u32 inside a label class: text-style word, not colour", .hex = "8420ff101010", .tier = .value_kind_known, .enclosing = 0x0a },
    .{ .name = "raw 0x021 u32 with no known enclosing class", .hex = "842100814404", .tier = .value_kind_known },
    .{ .name = "45 20 is raw 0x120 tableFlags, a different tag", .hex = "45200200", .tier = .semantic },
    .{ .name = "raw 0x021 as u16: text-mode word, not colour", .hex = "44211234", .tier = .value_kind_known },
    .{ .name = "raw 0x020 as u8: small index, not colour", .hex = "242005", .tier = .value_kind_known },
    .{ .name = "raw 0x028 bgColor at u8 width: narrow colour-ness not established", .hex = "242801", .tier = .value_kind_known },
    .{ .name = "uncatalogued C4 opcode: framed payload extent known", .hex = "c49900", .tier = .value_kind_known },
    .{ .name = "unknown lead byte", .hex = "9900", .tier = .framed },
};

test grade {
    for (grade_cases) |case| {
        var buffer: [32]u8 = undefined;
        const record = try std.fmt.hexToBytes(&buffer, case.hex);
        const graded = grade(record, 0, case.enclosing);
        std.testing.expectEqual(case.tier, graded.tier) catch |err| {
            std.debug.print("{s}\n", .{case.name});
            return err;
        };
        std.testing.expectEqual(case.kind_only_bytes, graded.kind_only_bytes) catch |err| {
            std.debug.print("{s}\n", .{case.name});
            return err;
        };
    }
}

const DescribeCase = struct {
    hex: []const u8,
    kind: t.HeapSpanKind,
    id: u16,
    width: t.HeapValueWidth = .none,
    value: u32 = 0,
    header_len: usize = heap.pair_len,
    text: ?[]const u8 = null,
    len: ?usize = null,
};

fn rawOf(id: heap.RawId) u16 {
    return id.raw();
}

const describe_cases = [_]DescribeCase{
    .{ .hex = "101902fe002afd1234", .kind = .object_open, .id = 0x2a, .width = .u16, .value = 0x1234, .header_len = 9 },
    .{ .hex = "111902fe002afd800000010002", .kind = .object_open, .id = 0x2a, .width = .u32, .value = 0x00010002, .header_len = 13 },
    .{ .hex = "101902fe0050fd002a", .kind = .object_open, .id = 0x50, .width = .u16, .value = 0x2a, .header_len = 9 },
    .{ .hex = "144f01fd002a", .kind = .reference, .id = catalogue.HeapRefKind.dco_ref.raw(), .width = .u16, .value = 0x2a, .header_len = 6 },
    .{ .hex = "145301fd0009", .kind = .reference, .id = catalogue.HeapRefKind.ddo_ref.raw(), .width = .u16, .value = 9, .header_len = 6 },
    .{ .hex = "168a01fd0007", .kind = .reference, .id = catalogue.HeapRefKind.attachment_ref.raw(), .width = .u16, .value = 7, .header_len = 6 },
    .{ .hex = "157701fd800000000100", .kind = .reference, .id = 0x177, .width = .u32, .value = 0x100, .header_len = 10 },
    .{ .hex = "154b01fd0007", .kind = .reference, .id = 0x14b, .width = .u16, .value = 7, .header_len = 6 },
    .{ .hex = "145301fe0009", .kind = .other, .id = 0x53 },
    .{ .hex = "101901fe0258", .kind = .property, .id = catalogue.HeapPropertyToken.small_value_property.key(), .width = .u16, .value = 0x0258, .header_len = 3 },
    .{ .hex = "101901fd8000000136de", .kind = .property, .id = catalogue.HeapPropertyToken.small_value_property.key(), .width = .u32, .value = 0x000136de, .header_len = 3 },
    .{ .hex = "10e101fb0007", .kind = .property, .id = catalogue.HeapPropertyToken.control_style_count.key(), .width = .u16, .value = 7, .header_len = 3 },
    .{ .hex = "105500fb", .kind = .property, .id = catalogue.HeapPropertyToken.structure_child_reflist.key(), .header_len = 3 },
    .{ .hex = "11104489", .kind = .property, .id = catalogue.HeapPropertyToken.viewport_slot1.key(), .len = 2 },
    .{ .hex = "154b24df", .kind = .property, .id = catalogue.HeapPropertyToken.wiz_id_marker.key(), .len = 2 },
    .{ .hex = "107701fe0000", .kind = .group_open, .id = 0x77, .header_len = 3 },
    .{ .hex = "0855", .kind = .group_close, .id = 0x55 },
    .{ .hex = "c42d08fffeffff000a0014", .kind = .record, .id = @backingInt(heap.Opcode.bounds), .width = .rect, .header_len = 3 },
    .{ .hex = "c41f080000000000c0000c", .kind = .record, .id = @backingInt(heap.Opcode.size), .width = .rect, .header_len = 3 },
    .{ .hex = "c44c08ffdfff8e01d102ad", .kind = .record, .id = @backingInt(heap.Opcode.d_bounds), .width = .rect, .header_len = 3 },
    .{ .hex = "c42d020000", .kind = .record, .id = @backingInt(heap.Opcode.bounds), .header_len = 3 },
    .{ .hex = "c422034b6e6f", .kind = .record, .id = @backingInt(heap.Opcode.caption), .width = .text, .header_len = 3, .text = "Kno" },
    .{ .hex = "c42204610d0a62", .kind = .record, .id = @backingInt(heap.Opcode.caption), .width = .text, .header_len = 3, .text = "a\nb" },
    .{ .hex = "c42203410042", .kind = .record, .id = @backingInt(heap.Opcode.caption), .header_len = 3 },
    .{ .hex = "c42200", .kind = .record, .id = @backingInt(heap.Opcode.caption), .header_len = 3 },
    .{ .hex = "c4b60746502e4f70656e", .kind = .record, .id = @backingInt(heap.Opcode.method_name), .width = .text, .header_len = 3, .text = "FP.Open" },
    .{ .hex = "c4190820546865203c423e", .kind = .record, .id = @backingInt(heap.Opcode.description), .width = .text, .header_len = 3, .text = "The <B>" },
    .{ .hex = "c4a417505448300000000000000001" ++ "0a707335303030" ++ "2e646c6c", .kind = .record, .id = @backingInt(heap.Opcode.path), .width = .text, .header_len = 3, .text = "ps5000.dll" },
    .{ .hex = "c44403c42200", .kind = .record, .id = @backingInt(heap.Opcode.container44), .header_len = 3 },
    .{ .hex = "c49900", .kind = .record, .id = 0x99, .header_len = 3 },
    .{ .hex = "24df05", .kind = .attribute, .id = rawOf(.part_role), .width = .u8, .value = 5 },
    .{ .hex = "44df1f42", .kind = .attribute, .id = rawOf(.part_role), .width = .u16, .value = 8002 },
    .{ .hex = "44e70208", .kind = .attribute, .id = 0x0e7, .width = .u16, .value = 0x0208 },
    .{ .hex = "45e70208", .kind = .attribute, .id = rawOf(.compressed_wire_table), .width = .u16, .value = 0x0208 },
    .{ .hex = "85e701000100", .kind = .attribute, .id = rawOf(.compressed_wire_table), .width = .u32, .value = 0x01000100 },
    .{ .hex = "64cb100000", .kind = .attribute, .id = rawOf(.obj_flags), .width = .u24, .value = 0x100000 },
    .{ .hex = "64cb268420", .kind = .attribute, .id = rawOf(.obj_flags), .width = .u24, .value = 0x268420 },
    .{ .hex = "e459", .kind = .attribute, .id = rawOf(.reserved_flag), .width = .flag, .value = 1 },
    .{ .hex = "0459", .kind = .attribute, .id = rawOf(.reserved_flag), .width = .flag, .value = 0 },
    .{ .hex = "057124df", .kind = .attribute, .id = 0x171, .width = .flag, .value = 0, .len = 2 },
    .{ .hex = "057101fd0007", .kind = .other, .id = 0x71 },
    .{ .hex = "8428ff123456", .kind = .attribute, .id = rawOf(.background_color), .width = .u32, .value = 0xff123456 },
    .{ .hex = "842801000000", .kind = .attribute, .id = rawOf(.background_color), .width = .u32, .value = 0x01000000 },
    .{ .hex = "84d0fffcfffc", .kind = .attribute, .id = rawOf(.origin), .width = .u32, .value = 0xfffcfffc },
    .{ .hex = "8429ff00000c", .kind = .attribute, .id = rawOf(.color29), .width = .u32, .value = 0xff00000c },
    .{ .hex = "8514db3d1175", .kind = .attribute, .id = rawOf(.stamp), .width = .u32, .value = 0xdb3d1175 },
    .{ .hex = "255802", .kind = .attribute, .id = rawOf(.term_list_length), .width = .u8, .value = 2 },
    .{ .hex = "449f8350", .kind = .attribute, .id = rawOf(.last_signal_kind), .width = .u16, .value = 0x8350 },
    .{ .hex = "2444ff", .kind = .attribute, .id = rawOf(.con_num), .width = .u8, .value = 255 },
    .{ .hex = "44f800ff", .kind = .attribute, .id = rawOf(.size_extent), .width = .u16, .value = 255 },
    .{ .hex = "c5f508bff0000000000000", .kind = .attribute, .id = rawOf(.scale_dmin), .width = .f64, .header_len = 3 },
    .{ .hex = "c5f8083fc999999999999a", .kind = .attribute, .id = rawOf(.scale_dincr), .width = .f64, .header_len = 3 },
    .{ .hex = "c620083ff0000000000000", .kind = .attribute, .id = rawOf(.std_num_min), .width = .f64, .header_len = 3 },
    .{ .hex = "c52008bff0000000000000", .kind = .attribute, .id = rawOf(.table_flags), .width = .counted, .value = 0xbf, .header_len = 3 },
    .{ .hex = "c529080008000000100008", .kind = .attribute, .id = rawOf(.term_bounds), .width = .rect, .header_len = 3 },
    .{ .hex = "c56308000000000 04b004b", .kind = .attribute, .id = rawOf(.total_bounds), .width = .rect, .header_len = 3 },
    .{ .hex = "c675080000000001000200", .kind = .attribute, .id = rawOf(.saved_size), .width = .rect, .header_len = 3 },
    .{ .hex = "c5e7080410002000300040", .kind = .attribute, .id = rawOf(.compressed_wire_table), .width = .counted, .value = 4, .header_len = 3 },
    .{ .hex = "c5e700", .kind = .attribute, .id = rawOf(.compressed_wire_table), .width = .counted, .header_len = 3 },
    .{ .hex = "c631055363616c65", .kind = .attribute, .id = rawOf(.prop_item_name), .width = .text, .header_len = 3, .text = "Scale" },
    .{ .hex = "c66c0a00000006526f626f7421", .kind = .attribute, .id = rawOf(.const_value), .width = .text, .header_len = 3, .text = "Robot!" },
    .{ .hex = "c66cff000a00000006526f626f7421", .kind = .attribute, .id = rawOf(.const_value), .width = .text, .header_len = 5, .text = "Robot!" },
    .{ .hex = "c65aff000c000000085553423a54455354", .kind = .attribute, .id = rawOf(.default_data), .width = .text, .header_len = 5, .text = "USB:TEST" },
    .{ .hex = "c66c06000000404142", .kind = .attribute, .id = rawOf(.const_value), .width = .counted, .header_len = 3 },
    .{ .hex = "c66cff000a00000006010203040541", .kind = .attribute, .id = rawOf(.const_value), .width = .counted, .header_len = 5 },
    .{ .hex = "842250616765", .kind = .attribute, .id = rawOf(.short_text), .width = .u32, .value = 0x50616765, .text = "Page" },
    .{ .hex = "242279", .kind = .attribute, .id = rawOf(.short_text), .width = .u8, .value = 0x79, .text = "y" },
    .{ .hex = "44c45649", .kind = .attribute, .id = rawOf(.node_name), .width = .u16, .value = 0x5649, .text = "VI" },
    .{ .hex = "44220102", .kind = .attribute, .id = rawOf(.short_text), .width = .u16, .value = 0x0102 },
    .{ .hex = "84220000 4142", .kind = .attribute, .id = rawOf(.short_text), .width = .u32, .value = 0x4142, .text = "AB" },
    .{ .hex = "8422410042 43", .kind = .attribute, .id = rawOf(.short_text), .width = .u32, .value = 0x41004243 },
    .{ .hex = "02fe0000000000", .kind = .other, .id = 0xfe },
};

fn hexBytes(buffer: []u8, hex: []const u8) []u8 {
    var len: usize = 0;
    var high: ?u8 = null;
    for (hex) |char| {
        if (char == ' ') continue;
        const digit = std.fmt.charToDigit(char, 16) catch unreachable;
        if (high) |nibble| {
            buffer[len] = nibble << 4 | digit;
            len += 1;
            high = null;
        } else {
            high = digit;
        }
    }
    return buffer[0..len];
}

test describe {
    const gpa = std.testing.allocator;
    var strings: std.ArrayList(u8) = .empty;
    defer strings.deinit(gpa);
    for (describe_cases) |case| {
        errdefer std.debug.print("{s}\n", .{case.hex});
        var buffer: [64]u8 = undefined;
        const record = hexBytes(&buffer, case.hex);
        const len = heap.recordLen(record, 0).?;
        try std.testing.expectEqual(case.len orelse record.len, len);
        const described = try describe(.{ .strings = &strings, .gpa = gpa }, record, 0, len);
        try std.testing.expectEqual(case.kind, described.kind);
        try std.testing.expectEqual(case.id, described.id);
        try std.testing.expectEqual(case.width, described.width);
        try std.testing.expectEqual(case.value, described.value);
        try std.testing.expectEqual(case.header_len, described.header_len);
        if (case.text) |text| {
            const found = described.text.?;
            try std.testing.expectEqualStrings(text, strings.items[found.at..][0..found.len]);
        } else {
            try std.testing.expectEqual(null, described.text);
        }
    }
}

test "a record that is no attribute decodes as none" {
    try std.testing.expectEqual(null, heap.decodeAttr(&.{ 0xc4, 0x2d, 0x08 }, 0));
    try std.testing.expectEqual(null, heap.decodeAttr(&.{ 0x10, 0x19 }, 0));
    try std.testing.expectEqual(null, heap.decodeAttr(&.{ 0x05, 0x71, 0x01, 0xfd, 0x00, 0x07 }, 0));
    try std.testing.expectEqual(0, heap.decodeAttr(&.{ 0x05, 0x71, 0x24, 0xdf }, 0).?.int);
    const rect = heap.decodeAttr(&.{ 0xc5, 0x29, 0x08, 0, 8, 0, 0, 0, 16, 0, 8 }, 0).?;
    try std.testing.expectEqual([4]i16{ 8, 0, 16, 8 }, rect.rect);
    const float = heap.decodeAttr(&.{ 0xc5, 0xf5, 0x08, 0xbf, 0xf0, 0, 0, 0, 0, 0, 0 }, 0).?;
    try std.testing.expectEqual(-1.0, float.float);
}
