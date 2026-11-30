const std = @import("std");
const Allocator = std.mem.Allocator;
const builder = @import("builder.zig");
const bytes = @import("bytes.zig");
const catalogue = @import("catalogue.zig");
const heap = @import("heap.zig");
const t = @import("tables.zig");

pub const bytes_per_span_estimate = 6;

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
    if (lead_byte & heap.lead.ref_mask == heap.lead.ref) {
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

pub fn frameHeaps(b: *builder.Builder, file: []const u8) Allocator.Error!void {
    const gpa = b.gpa;
    const heaps = b.lists.heap.slice();
    const sections = b.lists.section.slice();
    var scopes: std.ArrayList(?u16) = .empty;
    defer scopes.deinit(gpa);
    for (0..heaps.len) |row| {
        const section = @backingInt(heaps.items(.section)[row]);
        const arena = if (sections.items(.compressed)[section] != 0) b.inflated else file;
        const body = arena[sections.items(.body_at)[section]..][0..sections.items(.body_len)[section]];
        try builder.reserve(t.Span, &b.lists.span, gpa, body.len / bytes_per_span_estimate);
        const first = b.lists.span.len;
        scopes.clearRetainingCapacity();
        var innermost: ?u16 = null;
        var semantic_bytes: u32 = 0;
        var value_kind_bytes: u32 = 0;
        var offset: usize = heap.first_record;
        while (offset < body.len) {
            const len = recordLen(body, offset) orelse break;
            if (offset + len > body.len) break;
            var graded = semantic;
            if (isObjectHeader(body, offset)) {
                try scopes.append(gpa, innermost);
                innermost = bytes.be16(body, offset + heap.header.kind_at);
            } else if (isGroupOpen(body, offset)) {
                try scopes.append(gpa, innermost);
            } else if (isGroupClose(body[offset])) {
                if (scopes.pop()) |outer| innermost = outer;
            } else {
                graded = grade(body, offset, innermost);
            }
            const span = try builder.add(t.Span, &b.lists.span, gpa);
            const spans = b.lists.span.slice();
            spans.items(.bytes_at)[span] = @intCast(offset);
            spans.items(.bytes_len)[span] = @intCast(len);
            spans.items(.tier)[span] = graded.tier;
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
