const std = @import("std");
const testing = std.testing;
const rows = @import("rows.zig");
const rules = @import("rules.zig");
const doc_file = @import("doc.zig");
const abi = @import("abi.zig");
const heap = @import("heap.zig");
const parse = @import("parse.zig");
const envelope = @import("envelope.zig");
const png = @import("png.zig");
const Doc = doc_file.Doc;
const Table = rows.Table;
const gpa = testing.allocator;

pub const Section = struct { tag: *const [4]u8, id: i32 = 0, name: ?[]const u8 = null, payload: []const u8 };

pub const Image = struct {
    sections: []const Section,
    copy: ?[parse.header_len]u8 = null,
    reserved: [3]u32 = parse.info.reserved_words,
    gap: ?[]const u8 = null,
    trailing: []const u8 = "",
    word16: u32 = 0,

    pub fn build(img: Image) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(gpa);
        try out.appendNTimes(gpa, 0, parse.header_len);
        const rels = try gpa.alloc(u32, img.sections.len);
        defer gpa.free(rels);
        for (img.sections, 0..) |s, i| {
            rels[i] = @intCast(out.items.len - parse.data_offset);
            try be(&out, @intCast(s.payload.len));
            try out.appendSlice(gpa, s.payload);
            if (i == 0 and img.gap != null) try out.appendSlice(gpa, img.gap.?) else try out.appendNTimes(gpa, 0, parse.padLen(out.items.len));
        }
        const info_offset = out.items.len;
        try out.appendNTimes(gpa, 0, parse.header_len);
        for (img.reserved) |w| try be(&out, w);
        try be(&out, parse.info.block_list);
        const name_rel_at = out.items.len;
        try be(&out, 0);
        var tags: std.ArrayList([4]u8) = .empty;
        defer tags.deinit(gpa);
        for (img.sections) |s| if (tags.items.len == 0 or !std.mem.eql(u8, &tags.items[tags.items.len - 1], s.tag)) try tags.append(gpa, s.tag.*);
        try be(&out, @intCast(tags.items.len - 1));
        var desc_rel: u32 = @intCast(parse.word + tags.items.len * parse.block_entry.size);
        for (tags.items) |t| {
            var n: u32 = 0;
            for (img.sections) |s| n += @intFromBool(std.mem.eql(u8, s.tag, &t));
            try out.appendSlice(gpa, &t);
            try be(&out, n - 1);
            try be(&out, desc_rel);
            desc_rel += n * parse.descriptor.size;
        }
        var name_at: u32 = 0;
        for (img.sections, 0..) |s, i| {
            try be(&out, @bitCast(s.id));
            if (s.name) |n| {
                try be(&out, name_at);
                name_at += @intCast(1 + n.len);
            } else try be(&out, parse.unnamed);
            try be(&out, 0);
            try be(&out, rels[i]);
            try be(&out, img.word16);
        }
        std.mem.writeInt(u32, out.items[name_rel_at..][0..4], @intCast(out.items.len - info_offset), .big);
        for (img.sections) |s| if (s.name) |n| {
            try out.append(gpa, @intCast(n.len));
            try out.appendSlice(gpa, n);
        };
        const info_size = out.items.len - info_offset;
        try out.appendSlice(gpa, img.trailing);
        const h = out.items[0..parse.header_len];
        @memcpy(h[0..parse.magic.len], parse.magic);
        std.mem.writeInt(u16, h[parse.header.format..][0..2], 3, .big);
        @memcpy(h[parse.header.kind..][0..4], "LVIN");
        @memcpy(h[parse.header.creator..][0..4], "LBVW");
        std.mem.writeInt(u32, h[parse.header.info_offset..][0..4], @intCast(info_offset), .big);
        std.mem.writeInt(u32, h[parse.header.info_size..][0..4], @intCast(info_size), .big);
        std.mem.writeInt(u32, h[parse.header.data_offset..][0..4], parse.data_offset, .big);
        std.mem.writeInt(u32, h[parse.header.data_size..][0..4], @intCast(info_offset - parse.data_offset), .big);
        @memcpy(out.items[info_offset..][0..parse.header_len], &(img.copy orelse h.*));
        return out.toOwnedSlice(gpa);
    }
};

fn be(out: *std.ArrayList(u8), v: u32) !void {
    var w: [4]u8 = undefined;
    std.mem.writeInt(u32, &w, v, .big);
    try out.appendSlice(gpa, &w);
}

pub fn heapBody(records: []const u8) ![]u8 {
    const body = try gpa.alloc(u8, heap.length_word + records.len);
    std.mem.writeInt(u32, body[0..4], @intCast(records.len), .big);
    @memcpy(body[4..], records);
    return body;
}

pub fn parseBytes(bytes: []const u8) !*Doc {
    var d: *Doc = undefined;
    try testing.expectEqual(rows.Status.ok, abi.lw_parse(bytes.ptr, bytes.len, &d));
    return d;
}

fn emitted(d: *const Doc, form: @import("emit.zig").Form) ![]u8 {
    var len: usize = 0;
    try testing.expectEqual(rows.Status.buffer_too_small, abi.lw_emit(d, @backingInt(form), null, 0, &len));
    const out = try gpa.alloc(u8, len);
    errdefer gpa.free(out);
    try testing.expectEqual(rows.Status.ok, abi.lw_emit(d, @backingInt(form), out.ptr, out.len, &len));
    return out;
}

fn expectRoundTrip(bytes: []const u8) !*Doc {
    const d = try parseBytes(bytes);
    errdefer d.release();
    const back = try emitted(d, .inflated);
    defer gpa.free(back);
    try testing.expectEqualSlices(u8, bytes, back);
    return d;
}

const all_forms = [_]u8{
    0x10, 0x53, 0x02, 0xfe, 0x01, 0x23, 0xfd, 0x00, 0x05,
    0x24, 0x01, 0x7f, 0x44, 0x02, 0x12, 0x34, 0x65, 0x03,
    0x01, 0x02, 0x03, 0x86, 0x04, 0x01, 0x02, 0x03, 0x04,
    0x04, 0x05, 0xe5, 0x06, 0x05, 0x07, 0xc4, 0x2d, 0x02,
    0xaa, 0xbb, 0xc4, 0x22, 0xff, 0x00, 0x01, 0xcc, 0xc5,
    0x10, 0xff, 0x00, 0xff,
} ++ @as([255]u8, @splat(0xdd)) ++ [_]u8{
    0xc6, 0x11, 0xfe, 0x00, 0x00, 0x01, 0x00,
} ++ @as([256]u8, @splat(0xee)) ++ [_]u8{
    0x14, 0x19, 0x01,
    0xfd, 0x00, 0x07,
    0x15, 0x4f, 0x01,
    0xfd, 0x80, 0x00,
    0x00, 0x00, 0x00,
    0x09, 0x16, 0x50,
    0x01, 0xfd, 0x80,
    0x00, 0x00, 0x01,
    0x00, 0x00, 0x11,
    0x2b, 0x02, 0xfb,
    0x00, 0x01, 0x00,
    0x02, 0x12, 0x30,
    0x03, 0xfe, 0x00,
    0x01, 0xfd, 0x00,
    0x02, 0xfd, 0x80,
    0x00, 0x00, 0x02,
    0x00, 0x00, 0x10,
    0x31, 0x00, 0xfb,
    0x08, 0x31, 0x0a,
    0x30, 0x09, 0x2b,
    0x00, 0x00, 0x10,
    0x77, 0x1d, 0x01,
    0x10, 0x60, 0x02,
    0xfe, 0x00, 0x09,
    0xfd, 0x80, 0x00,
    0x00, 0x00, 0x00,
    0x0b, 0x08, 0x60,
    0x10, 0x19, 0x02,
    0xfe, 0x01, 0xf4,
    0xfa, 0x00, 0x03,
    0x08, 0x19, 0x08,
    0x53,
};

test "every row type has the size and fields its description states" {
    inline for (0..Table.count) |i| {
        const t: Table = @fromBackingInt(i);
        const info = rows.lw_describe(t.id()).?;
        try testing.expectEqualStrings(@tagName(t), std.mem.span(info.table));
        try testing.expectEqual(@sizeOf(rows.Row(t)), info.row_size);
        try testing.expectEqual(@as(u8, if (t.isStored()) 0 else if (i < Table.tag.id()) 1 else 2), info.layer);
        var last: u16 = 0;
        for (info.fields[0..info.field_count], 0..) |f, k| {
            if (k != 0) try testing.expect(f.offset > last);
            last = f.offset;
        }
    }
    try testing.expectEqual(null, rows.lw_describe(Table.count));
}

test "every record form frames into one row and is written back byte for byte" {
    const body = try heapBody(&all_forms);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{
        .{ .tag = "BDHb", .payload = body },
        .{ .tag = "XTXT", .id = 3, .name = "a name", .payload = "text" },
    } }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    try testing.expectEqual(0, d.count(.fault));
    try testing.expectEqual(0, d.count(.deviation));
    const h = d.get(.heap)[0];
    try testing.expectEqual(0, h.rest.len);
    const recs = d.get(.record);
    try testing.expectEqual(h.records_count, recs.len);
    try testing.expectEqual(recs.len, recs[0].end);
    try testing.expectEqual(5, recs[0].value);
    try testing.expectEqual(0x123, recs[0].extent);
    const shapes = [_]rows.Shape{ .object, .number, .number, .number, .number, .number, .number, .number, .bytes, .bytes, .bytes, .bytes, .reference, .reference, .reference, .list, .list, .list, .token, .token, .token, .object, .list };
    try testing.expectEqual(shapes.len, recs.len);
    for (shapes, 0..) |s, i| try testing.expectEqual(@backingInt(s), recs[i].shape);
    const form = struct {
        fn of(r: rows.Record) rows.Form {
            return @bitCast(r.flags);
        }
    };
    try testing.expect(form.of(recs[6]).flag_set);
    try testing.expectEqual(1, recs[6].value);
    try testing.expect(form.of(recs[8]).opcode);
    try testing.expect(form.of(recs[9]).long_length);
    try testing.expect(!form.of(recs[10]).long_length);
    try testing.expectEqual(255, recs[10].extent);
    try testing.expect(form.of(recs[11]).long_length);
    try testing.expectEqual(256, recs[11].extent);
    try testing.expect(form.of(recs[13]).wide_oid);
    try testing.expect(!form.of(recs[14]).wide_oid);
    try testing.expectEqual(0x10000, recs[14].value);
    try testing.expect(form.of(recs[15]).short_list);
    try testing.expectEqual(0x00, recs[18].value);
    try testing.expectEqual(0x1d, recs[20].value);
    try testing.expect(form.of(recs[21]).wide_oid);
    const items = d.get(.item);
    try testing.expectEqual(7, items.len);
    try testing.expectEqual(@backingInt(rows.ItemKind.wide_oid), items[4].kind);
    try testing.expectEqual(@backingInt(rows.ItemKind.number_fa), items[6].kind);
    try testing.expectEqual(3, items[6].value);
    try testing.expectEqual(0x20000, items[4].value);
    const s = d.get(.section)[1];
    try testing.expectEqualStrings("a name", d.bytesOf(s.name));
    try testing.expectEqual(1, abi.lw_find(d, Table.section.id(), @as(u64, rows.fourcc("XTXT")) << 32 | 3));
    try testing.expectEqual(rows.none, abi.lw_find(d, Table.section.id(), 0));
}

const inflated_text = "inflated text inflated text inflated text inflated text inflated text inflated text";

test "a compressed section is written inflated, and stored again as a stream that inflates to it" {
    const body = try heapBody(&all_forms);
    defer gpa.free(body);
    var deflater: envelope.Deflater = .{};
    defer deflater.deinit();
    const packed_heap = try deflater.envelope(gpa, body);
    defer gpa.free(packed_heap);
    const packed_text = try deflater.envelope(gpa, inflated_text);
    defer gpa.free(packed_text);
    const stored = try (Image{ .sections = &.{ .{ .tag = "BDHb", .payload = packed_heap }, .{ .tag = "XTXT", .payload = packed_text } } }).build();
    defer gpa.free(stored);
    const plain = try (Image{ .sections = &.{ .{ .tag = "BDHb", .payload = body }, .{ .tag = "XTXT", .payload = inflated_text } } }).build();
    defer gpa.free(plain);
    const d = try parseBytes(stored);
    defer d.release();
    for (d.get(.section)) |s| try testing.expectEqual(1, s.compressed);
    const inflated = try emitted(d, .inflated);
    defer gpa.free(inflated);
    try testing.expectEqualSlices(u8, plain, inflated);
    const again = try emitted(d, .stored);
    defer gpa.free(again);
    const d2 = try parseBytes(again);
    defer d2.release();
    const inflated2 = try emitted(d2, .inflated);
    defer gpa.free(inflated2);
    try testing.expectEqualSlices(u8, plain, inflated2);
    var e: *@import("edit.zig").Edit = undefined;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_begin(d, &e));
    var sections = try gpa.dupe(rows.Section, d.get(.section));
    defer gpa.free(sections);
    sections[0].compressed = 2;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_table(e, Table.section.id(), sections.ptr, @intCast(sections.len)));
    var edited: *Doc = undefined;
    var refusal: rows.Refusal = undefined;
    try testing.expectEqual(rows.Status.invalid_edit, abi.lw_edit_commit(e, &edited, &refusal));
    try testing.expectEqual(rules.Rule.boolean.id(), refusal.rule);
}

test "the container's departures from its rules are deviations and are written back" {
    var copy: [parse.header_len]u8 = @splat(0x5a);
    @memcpy(copy[0..parse.magic.len], parse.magic);
    const body = try heapBody(&.{ 0x04, 0x01 });
    defer gpa.free(body);
    std.mem.writeInt(u32, body[0..4], 0xdeadbeef, .big);
    const image = try (Image{
        .sections = &.{ .{ .tag = "BDHb", .payload = body }, .{ .tag = "XTXT", .payload = "x" } },
        .copy = copy,
        .reserved = .{ 1, 2, 3 },
        .gap = &.{ 0, 0, 0, 0, 7 },
        .trailing = &.{ 0, 0, 0, 0 },
        .word16 = 9,
    }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    var seen: [rules.Rule.count]u32 = @splat(0);
    for (d.get(.deviation)) |dev| seen[dev.rule] += 1;
    try testing.expectEqual(1, seen[rules.Rule.header_copy.id()]);
    try testing.expectEqual(1, seen[rules.Rule.reserved_words.id()]);
    try testing.expectEqual(1, seen[rules.Rule.section_gap.id()]);
    try testing.expectEqual(1, seen[rules.Rule.trailing_bytes.id()]);
    try testing.expectEqual(2, seen[rules.Rule.descriptor_word16.id()]);
    try testing.expectEqual(1, seen[rules.Rule.heap_length.id()]);
}

const c_stream = [_]u8{
    0x10, 0x01, 0x02, 0xfe, 0x00, 0x05, 0xfd,
    0x04, 0x22, 0x14, 0x07, 0x01, 0xfd, 0x14,
    0x08, 0x01, 0xf8, 0x10, 0x03, 0x02, 0xfe,
    0x00, 0x06, 0xf8, 0x08, 0x03, 0x08, 0x01,
};
const c_values = 6;

fn cHeapBody() ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try be(&out, c_stream.len + 2 * c_values + heap.length_word);
    try out.appendSlice(gpa, &c_stream);
    for (0..c_values) |i| try out.appendSlice(gpa, &.{ 0, @intCast(i + 1) });
    try be(&out, 2 * c_values);
    return out.toOwnedSlice(gpa);
}

test "a c heap's stream frames into records whose objects and references hold no oid, and is written back" {
    const body = try cHeapBody();
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{.{ .tag = "BDHc", .payload = body }} }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    try testing.expectEqual(1, d.count(.fault));
    try testing.expectEqual(@backingInt(rules.FaultReason.older_form_not_derived), d.get(.fault)[0].reason);
    const h = d.get(.c_heap)[0];
    try testing.expectEqual(0, h.rest.len);
    try testing.expectEqual(c_values, h.values_count);
    const recs = d.get(.record)[h.records_first..][0..h.records_count];
    const shapes = [_]rows.Shape{ .object, .number, .reference, .reference, .object };
    try testing.expectEqual(shapes.len, recs.len);
    for (shapes, recs) |s, r| try testing.expectEqual(@backingInt(s), r.shape);
    const bare: u8 = @bitCast(rows.Form{ .bare_oid = true });
    const empty: u8 = @bitCast(rows.Form{ .void_oid = true });
    try testing.expectEqual(bare, recs[0].flags);
    try testing.expectEqual(5, recs[0].extent);
    try testing.expectEqual(bare, recs[2].flags);
    try testing.expectEqual(empty, recs[3].flags);
    try testing.expectEqual(empty, recs[4].flags);
    try testing.expectEqual(5, recs[0].end);
    var e: *@import("edit.zig").Edit = undefined;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_begin(d, &e));
    var fewer = h;
    fewer.values_count -= 1;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_table(e, Table.c_heap.id(), &fewer, 1));
    var edited: *Doc = undefined;
    var refusal: rows.Refusal = undefined;
    try testing.expectEqual(rows.Status.invalid_edit, abi.lw_edit_commit(e, &edited, &refusal));
    try testing.expectEqual(rules.Rule.c_heap_values.id(), refusal.rule);
    try testing.expectEqual(Table.c_heap.id(), refusal.table);
}

test "framing stops where no record form fits, leaving open scopes unclosed and the rest a tail" {
    const records = [_]u8{ 0x10, 0x19, 0x02, 0xfe, 0x01, 0xf4, 0xfd, 0x00, 0x01, 0x10, 0x19, 0x02, 0xfe, 0x01, 0xf4, 0xf9, 0x00, 0x03, 0x08, 0x19 };
    const body = try heapBody(&records);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{.{ .tag = "FPHb", .payload = body }} }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    const recs = d.get(.record);
    try testing.expectEqual(1, recs.len);
    try testing.expect(@as(rows.Form, @bitCast(recs[0].flags)).unclosed);
    try testing.expectEqual(1, recs[0].end);
    try testing.expectEqual(11, d.get(.heap)[0].rest.len);
    const f = d.get(.fault)[0];
    try testing.expectEqual(@backingInt(rules.FaultReason.heap_item_tag), f.reason);
    try testing.expectEqual(heap.length_word + 9, f.at);

    const mismatch = try heapBody(&.{ 0x10, 0x53, 0x01, 0xfd, 0x00, 0x01, 0x0a, 0x43 });
    defer gpa.free(mismatch);
    const image2 = try (Image{ .sections = &.{.{ .tag = "FPHb", .payload = mismatch }} }).build();
    defer gpa.free(image2);
    const d2 = try expectRoundTrip(image2);
    defer d2.release();
    try testing.expectEqual(@backingInt(rules.FaultReason.heap_close_mismatch), d2.get(.fault)[0].reason);
}

test "a section that holds a whole image is a nested document" {
    const inner = try (Image{ .sections = &.{.{ .tag = "XTXT", .payload = "inner" }} }).build();
    defer gpa.free(inner);
    const outer = try (Image{ .sections = &.{ .{ .tag = "VINS", .payload = "\x00\x00\x00\x01" }, .{ .tag = "VINS", .id = 1, .payload = inner } } }).build();
    defer gpa.free(outer);
    const d = try expectRoundTrip(outer);
    defer d.release();
    var nested: *Doc = undefined;
    try testing.expectEqual(rows.Status.bad_argument, abi.lw_open(d, 0, &nested));
    try testing.expectEqual(rows.Status.ok, abi.lw_open(d, 1, &nested));
    try testing.expectEqualStrings("inner", nested.bytesOf(nested.get(.@"opaque")[0].bytes));
}

test "the Zig API's open gives an owned document that outlives the outer one" {
    const api = @import("lib.zig");
    const inner = try (Image{ .sections = &.{.{ .tag = "XTXT", .payload = "inner" }} }).build();
    defer gpa.free(inner);
    const outer = try (Image{ .sections = &.{ .{ .tag = "VINS", .payload = "\x00\x00\x00\x01" }, .{ .tag = "VINS", .id = 1, .payload = inner } } }).build();
    defer gpa.free(outer);
    const d = try api.parse(outer);
    const nested = d.open(.of(1)) orelse return error.TestUnexpectedResult;
    defer nested.release();
    d.release();
    try testing.expectEqualStrings("inner", nested.bytes(nested.rows(.@"opaque")[0].bytes));
}

test "a PNG carries the image in its niVI chunk" {
    const image = try (Image{ .sections = &.{.{ .tag = "XTXT", .payload = "png" }} }).build();
    defer gpa.free(image);
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try out.appendSlice(gpa, png.signature);
    const Chunk = struct { kind: *const [4]u8, data: []const u8 };
    for ([_]Chunk{ .{ .kind = "IHDR", .data = &@as([13]u8, @splat(0)) }, .{ .kind = "niVI", .data = image }, .{ .kind = "IEND", .data = "" } }) |c| {
        try be(&out, @intCast(c.data.len));
        const at = out.items.len;
        try out.appendSlice(gpa, c.kind);
        try out.appendSlice(gpa, c.data);
        try be(&out, std.hash.Crc32.hash(out.items[at..]));
    }
    const d = try parseBytes(out.items);
    defer d.release();
    try testing.expectEqual(@backingInt(rows.Wrapper.png), d.get(.file)[0].wrapper);
    const back = try emitted(d, .inflated);
    defer gpa.free(back);
    try testing.expectEqualSlices(u8, image, back);
    out.items[out.items.len - 20] ^= 1;
    var none: *Doc = undefined;
    try testing.expectEqual(rows.Status.damaged, abi.lw_parse(out.items.ptr, out.items.len, &none));
}

test "an edit shares the tables it does not replace and refuses tables that describe no file" {
    const body = try heapBody(&all_forms);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{ .{ .tag = "BDHb", .payload = body }, .{ .tag = "XTXT", .payload = "text" } } }).build();
    defer gpa.free(image);
    const base = try parseBytes(image);
    defer base.release();

    var e: *@import("edit.zig").Edit = undefined;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_begin(base, &e));
    const recs = try gpa.dupe(rows.Record, base.get(.record));
    defer gpa.free(recs);
    recs[1].value = 0x41;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_table(e, Table.record.id(), recs.ptr, @intCast(recs.len)));
    var edited: *Doc = undefined;
    var refusal: rows.Refusal = undefined;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_commit(e, &edited, &refusal));
    defer edited.release();
    var n: u32 = 0;
    try testing.expectEqual(abi.lw_rows(base, Table.section.id(), &n), abi.lw_rows(edited, Table.section.id(), &n));
    try testing.expect(abi.lw_rows(base, Table.record.id(), &n) != abi.lw_rows(edited, Table.record.id(), &n));
    try testing.expectEqual(abi.lw_pool(base, null), abi.lw_pool(edited, null));
    const out = try emitted(edited, .inflated);
    defer gpa.free(out);
    const at = std.mem.indexOf(u8, out, &.{ 0xfd, 0x00, 0x05, 0x24, 0x01 }).?;
    try testing.expectEqual(0x41, out[at + 5]);

    recs[1].value = 0x100;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_begin(base, &e));
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_table(e, Table.record.id(), recs.ptr, @intCast(recs.len)));
    try testing.expectEqual(rows.Status.invalid_edit, abi.lw_edit_commit(e, &edited, &refusal));
    try testing.expectEqual(rules.Rule.record_form.id(), refusal.rule);
    try testing.expectEqual(1, refusal.row);
    try testing.expectEqual(Table.record.id(), refusal.table);

    recs[1].value = 0x41;
    recs[1].end = 5;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_begin(base, &e));
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_table(e, Table.record.id(), recs.ptr, @intCast(recs.len)));
    try testing.expectEqual(rows.Status.invalid_edit, abi.lw_edit_commit(e, &edited, &refusal));
    try testing.expectEqual(rules.Rule.record_scope.id(), refusal.rule);

    try testing.expectEqual(rows.Status.ok, abi.lw_edit_begin(base, &e));
    const sections = try gpa.dupe(rows.Section, base.get(.section));
    defer gpa.free(sections);
    sections[1].data_order = 0;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_table(e, Table.section.id(), sections.ptr, @intCast(sections.len)));
    try testing.expectEqual(rows.Status.invalid_edit, abi.lw_edit_commit(e, &edited, &refusal));
    try testing.expectEqual(rules.Rule.data_order.id(), refusal.rule);

    try testing.expectEqual(rows.Status.ok, abi.lw_edit_begin(base, &e));
    var name: rows.Span = .{};
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_bytes(e, "renamed", 7, &name));
    sections[1].data_order = 1;
    sections[1].name = name;
    sections[1].name_order = 0;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_table(e, Table.section.id(), sections.ptr, @intCast(sections.len)));
    try testing.expectEqual(rows.Status.invalid_edit, abi.lw_edit_table(e, Table.fault.id(), null, 0));
    var renamed_doc: *Doc = undefined;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_commit(e, &renamed_doc, &refusal));
    defer renamed_doc.release();
    const renamed = try emitted(renamed_doc, .inflated);
    defer gpa.free(renamed);
    try testing.expect(std.mem.endsWith(u8, renamed, "\x07renamed"));
}

const Committed = struct { status: rows.Status, refusal: rows.Refusal, doc: ?*Doc };

fn commitHeap(base: *const Doc, recs: []const rows.Record, items: []const rows.Item) !Committed {
    var e: *@import("edit.zig").Edit = undefined;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_begin(base, &e));
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_table(e, Table.record.id(), recs.ptr, @intCast(recs.len)));
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_table(e, Table.item.id(), items.ptr, @intCast(items.len)));
    var edited: *Doc = undefined;
    var refusal: rows.Refusal = undefined;
    const status = abi.lw_edit_commit(e, &edited, &refusal);
    return .{ .status = status, .refusal = refusal, .doc = if (status == .ok) edited else null };
}

fn expectRefusedAt(base: *const Doc, recs: []const rows.Record, items: []const rows.Item, row: u32) !void {
    const c = try commitHeap(base, recs, items);
    if (c.doc) |d| d.release();
    try testing.expectEqual(rows.Status.invalid_edit, c.status);
    try testing.expectEqual(rules.Rule.record_form.id(), c.refusal.rule);
    try testing.expectEqual(Table.record.id(), c.refusal.table);
    try testing.expectEqual(row, c.refusal.row);
}

const long_list_row = 16;
const token_row = 18;
const page_two_scope_row = 16;

test "an edit is refused where the framer would read its records back as other records" {
    const body = try heapBody(&all_forms);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{.{ .tag = "BDHb", .payload = body }} }).build();
    defer gpa.free(image);
    const base = try parseBytes(image);
    defer base.release();
    const recs = try gpa.dupe(rows.Record, base.get(.record));
    defer gpa.free(recs);
    var items: std.ArrayList(rows.Item) = .empty;
    defer items.deinit(gpa);
    try items.appendSlice(gpa, base.get(.item));

    const kept = recs[long_list_row];
    recs[long_list_row].extent = 0;
    try expectRefusedAt(base, recs, items.items, long_list_row);
    recs[long_list_row] = kept;

    const first_item = items.items[kept.value];
    items.items[kept.value].kind = @backingInt(rows.ItemKind.number_fa);
    try expectRefusedAt(base, recs, items.items, long_list_row);
    items.items[kept.value] = first_item;

    const pair_at: u32 = @intCast(items.items.len);
    try items.appendSlice(gpa, &.{ .{ .value = 1, .kind = @backingInt(rows.ItemKind.number) }, .{ .value = 5, .kind = @backingInt(rows.ItemKind.oid) } });
    recs[long_list_row].value = pair_at;
    recs[long_list_row].extent = heap.object_items;
    try expectRefusedAt(base, recs, items.items, long_list_row);
    items.items[pair_at + 1].kind = @backingInt(rows.ItemKind.wide_oid);
    try expectRefusedAt(base, recs, items.items, long_list_row);
    recs[long_list_row] = kept;

    const after_token = recs[token_row + 1];
    recs[token_row + 1].id = heap.tag.number;
    try expectRefusedAt(base, recs, items.items, token_row);
    recs[token_row + 1] = after_token;

    try testing.expect(heap.pageOf(recs[page_two_scope_row].id) == heap.max_number_page);
    const enclosing = recs[page_two_scope_row - 1].id;
    recs[page_two_scope_row - 1].id = enclosing & ~@as(u16, heap.id_byte_mask) | heap.tag.oid;
    try expectRefusedAt(base, recs, items.items, page_two_scope_row);
}

fn sameRows(a: *const Doc, b: *const Doc) !void {
    const ra = a.get(.record);
    const rb = b.get(.record);
    try testing.expectEqual(ra.len, rb.len);
    for (ra, rb) |x, y| {
        try testing.expectEqual(x.end, y.end);
        try testing.expectEqual(x.id, y.id);
        try testing.expectEqual(x.shape, y.shape);
        try testing.expectEqual(x.flags, y.flags);
        try testing.expectEqual(x.extent, y.extent);
        switch (@as(rows.Shape, @fromBackingInt(x.shape))) {
            .list => for (a.get(.item)[x.value..][0..x.extent], b.get(.item)[y.value..][0..y.extent]) |p, q| {
                try testing.expectEqual(p.kind, q.kind);
                try testing.expectEqual(p.value, q.value);
            },
            .bytes => try testing.expectEqualSlices(u8, a.poolBytes()[x.value..][0..x.extent], b.poolBytes()[y.value..][0..y.extent]),
            else => try testing.expectEqual(x.value, y.value),
        }
    }
}

const fuzz_rounds = 20000;
const fuzz_value_span = 0x40000;
const fuzz_extent_span = 0x200;

test "every heap edit the validator accepts is read back as the rows it holds" {
    const body = try heapBody(&all_forms);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{.{ .tag = "BDHb", .payload = body }} }).build();
    defer gpa.free(image);
    const base = try parseBytes(image);
    defer base.release();
    const recs = try gpa.dupe(rows.Record, base.get(.record));
    defer gpa.free(recs);
    const items = try gpa.dupe(rows.Item, base.get(.item));
    defer gpa.free(items);
    var prng = std.Random.DefaultPrng.init(0x6c77);
    const random = prng.random();
    var accepted: u32 = 0;
    for (0..fuzz_rounds) |_| {
        @memcpy(recs, base.get(.record));
        @memcpy(items, base.get(.item));
        const r = &recs[random.uintLessThan(usize, recs.len)];
        switch (random.uintLessThan(u8, 6)) {
            0 => r.id = random.uintAtMost(u16, heap.max_id),
            1 => r.flags = random.int(u8),
            2 => r.value = random.uintLessThan(u32, fuzz_value_span),
            3 => r.extent = random.uintLessThan(u32, fuzz_extent_span),
            4 => r.shape = random.uintAtMost(u8, @backingInt(rows.Shape.token)),
            else => {
                const it = &items[random.uintLessThan(usize, items.len)];
                it.kind = random.uintAtMost(u32, @backingInt(rows.ItemKind.number_fa));
                it.value = random.uintLessThan(u32, fuzz_value_span);
            },
        }
        if (random.boolean()) recs[random.uintLessThan(usize, recs.len)].id = random.uintAtMost(u16, heap.max_id);
        const c = try commitHeap(base, recs, items);
        const edited = c.doc orelse continue;
        defer edited.release();
        accepted += 1;
        const out = try emitted(edited, .inflated);
        defer gpa.free(out);
        const back = try parseBytes(out);
        defer back.release();
        testing.expectEqual(0, back.count(.fault)) catch |e| {
            std.debug.print("{any}\n{any}\n", .{ recs, items });
            return e;
        };
        sameRows(edited, back) catch |e| {
            std.debug.print("{any}\n{any}\n", .{ recs, items });
            return e;
        };
    }
    try testing.expect(accepted != 0);
}

test "the rule catalog is read with no document" {
    var n: u32 = 0;
    const first: [*]const rows.RuleInfo = @ptrCast(@alignCast(abi.lw_rows(null, Table.rule_info.id(), &n).?));
    try testing.expectEqual(rules.Rule.count, n);
    try testing.expectEqualStrings("heap_length", abi.catalogText(first[rules.Rule.heap_length.id()].name));
    try testing.expectEqual(rules.Rule.section_gap.id(), abi.lw_find(null, Table.rule_info.id(), rules.Rule.section_gap.id()));
}

test "the enumerations are read with no document, and every field's enumeration is among them" {
    var n: u32 = 0;
    const all: [*]const rows.EnumValue = @ptrCast(@alignCast(abi.lw_rows(null, Table.enum_value.id(), &n).?));
    const values = all[0..n];
    var record_object = false;
    var header_copy = false;
    for (values) |v| {
        if (std.mem.eql(u8, abi.catalogText(v.type), "lw_record_shape") and std.mem.eql(u8, abi.catalogText(v.name), "object")) record_object = true;
        if (std.mem.eql(u8, abi.catalogText(v.type), "lw_rule") and std.mem.eql(u8, abi.catalogText(v.name), "header_copy")) header_copy = true;
    }
    try testing.expect(record_object and header_copy);
    for (0..Table.count) |i| {
        const info = rows.lw_describe(@intCast(i)).?;
        for (info.fields[0..info.field_count]) |f| {
            const name = std.mem.span(f.values orelse continue);
            const found = for (values) |v| {
                if (std.mem.eql(u8, abi.catalogText(v.type), name)) break true;
            } else false;
            try testing.expect(found);
        }
    }
}

test "every generated accessor compiles" {
    const types = @import("lw_types");
    inline for (comptime std.enums.values(types.Table)) |t| {
        std.testing.refAllDecls(types.Row(t));
    }
}

test "bytes that are not an image are refused" {
    var d: *Doc = undefined;
    for ([_][]const u8{ "", "RSRC\n", "not a file at all, not at all, no" }) |bytes| {
        try testing.expectEqual(rows.Status.not_rsrc, abi.lw_parse(bytes.ptr, bytes.len, &d));
    }
    try testing.expectEqual(rows.Status.not_rsrc, abi.lw_parse(null, 0, &d));
    for (1..parse.magic.len + 1) |n| try testing.expectEqual(rows.Status.truncated, abi.lw_parse(parse.magic.ptr, n, &d));
    try testing.expectEqual(rows.Status.no_file_inside, abi.lw_parse(png.signature.ptr, png.signature.len, &d));
}

test "type, map, data space and link sections become typed rows and are written back byte for byte" {
    const vctp = [_]u8{ 0, 0, 0, 4 } ++
        [_]u8{ 0, 7, 0x40, 0x03, 0x00, 1, 'x' } ++
        [_]u8{ 0, 8, 0, 0x50, 0, 1, 0, 0 } ++
        [_]u8{ 0, 25, 0, 0xf1, 0, 0, 0, 0, 0, 0, 0, 1, 4, 'N', 'a', 'm', 'e', 0, 12, 0, 0x30, 0xff, 0xff, 0xff, 0xff } ++
        [_]u8{ 0, 12, 0, 0x40, 0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0 } ++
        [_]u8{ 0, 2, 0, 0, 0, 1 };
    const tm80 = [_]u8{ 0, 2, 0, 1, 0x20, 0, 0, 8 };
    const dfds = [_]u8{ 0, 0, 0, 0x2a };
    const dthp = [_]u8{ 0, 5, 0, 1 };
    const vers = [_]u8{ 0x21, 0, 0x80, 0, 0, 0, 4, '2', '1', '.', '0', 0 };
    const livi = [_]u8{ 0, 1, 'L', 'V', 'I', 'N', 0, 0, 0, 1, 0, 2, 'V', 'I', 'L', 'B', 0, 0, 0, 1, 5, 'a', '.', 'l', 'v', 'l', 'P', 'T', 'H', '0', 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3 };
    const image = try (Image{ .sections = &.{
        .{ .tag = "vers", .payload = &vers },
        .{ .tag = "VCTP", .payload = &vctp },
        .{ .tag = "TM80", .payload = &tm80 },
        .{ .tag = "DFDS", .payload = &dfds },
        .{ .tag = "DTHP", .payload = &dthp },
        .{ .tag = "LIvi", .payload = &livi },
    } }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    try testing.expectEqual(0, d.count(.fault));
    const want = [_]Table{ .version, .type_pool, .type_map, .data_space, .heap_type_list, .link_list };
    for (d.get(.section), want) |s, t| try testing.expectEqual(t.id(), s.body_table);
    try testing.expectEqual(0, d.count(.@"opaque"));
    try testing.expectEqualStrings("21.0", d.bytesOf(d.get(.version)[0].version_text));
    const pool = d.get(.type_pool)[0];
    try testing.expectEqual(4, pool.types_count);
    try testing.expectEqual(1, pool.nested_count);
    const ts = d.get(.type);
    try testing.expectEqualStrings("x", d.bytesOf(ts[0].label));
    try testing.expectEqual(4, ts[2].b);
    try testing.expectEqualStrings("Name", d.bytesOf(d.get(.text)[ts[2].texts_first].text));
    try testing.expectEqual(0xffffffff, ts[4].a);
    const dev = d.get(.deviation)[0];
    try testing.expectEqual(rules.Rule.type_length.id(), dev.rule);
    try testing.expectEqual(4, dev.row);
    const entries = d.get(.type_map_entry);
    try testing.expectEqual(2, entries.len);
    try testing.expectEqual(1, entries[0].type_index);
    try testing.expectEqual(0x2000, entries[0].flags);
    const slot = d.get(.data_slot)[0];
    try testing.expectEqualSlices(u8, &dfds, d.bytesOf(slot.value));
    const ht = d.get(.heap_type_list)[0];
    try testing.expectEqual(5, ht.a);
    try testing.expectEqual(1, ht.b);
    const link = d.get(.link)[0];
    try testing.expectEqual(rows.fourcc("VILB"), link.kind);
    const name = @import("links.zig").firstName(d.get(.link_part), link).?;
    try testing.expectEqualStrings("a.lvl", d.bytesOf(d.get(.text)[name.first].text));
    try testing.expectEqual(3, link.parts_count);
    try testing.expectEqual(@backingInt(@import("links.zig").PartKind.path), d.get(.link_part)[link.parts_first + 1].kind);

    var e: *@import("edit.zig").Edit = undefined;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_begin(d, &e));
    const types_copy = try gpa.dupe(rows.Type, ts);
    defer gpa.free(types_copy);
    types_copy[2].b = 99;
    try testing.expectEqual(rows.Status.ok, abi.lw_edit_table(e, Table.type.id(), types_copy.ptr, @intCast(types_copy.len)));
    var edited: *Doc = undefined;
    var refusal: rows.Refusal = undefined;
    try testing.expectEqual(rows.Status.invalid_edit, abi.lw_edit_commit(e, &edited, &refusal));
    try testing.expectEqual(rules.Rule.typed_form.id(), refusal.rule);
}

test "a data space whose flattened variant stops inside its type run is faulted where the run stopped" {
    const vers = [_]u8{ 0x21, 0, 0x80, 0, 0, 0, 4, '2', '1', '.', '0', 0 };
    const vctp = [_]u8{ 0, 0, 0, 2, 0, 5, 0, 0x03, 0x00, 0, 4, 0, 0x53, 0, 2, 0, 0, 0, 1 };
    const tm80 = [_]u8{ 0, 2, 0, 1, 0x20, 0, 0x20, 0 };
    const value = [_]u8{ 0, 0, 0, 0x2a };
    const variant_head = [_]u8{ 0x08, 0, 0x80, 0, 0, 0, 0, 1 };
    const short_numeric = [_]u8{ 0, 4, 0, 0x03 };
    const dfds = value ++ variant_head ++ short_numeric ++ [_]u8{ 0, 0, 0, 0 };
    const image = try (Image{ .sections = &.{
        .{ .tag = "vers", .payload = &vers },
        .{ .tag = "VCTP", .payload = &vctp },
        .{ .tag = "TM80", .payload = &tm80 },
        .{ .tag = "DFDS", .payload = &dfds },
    } }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    try testing.expectEqual(Table.data_space.id(), d.get(.section)[3].body_table);
    const faults = d.get(.fault);
    try testing.expectEqual(1, faults.len);
    try testing.expectEqual(@backingInt(rules.FaultReason.data_space_stopped), faults[0].reason);
    try testing.expectEqual(value.len + variant_head.len + short_numeric.len, faults[0].at);
}

test "coverage gives each section's inflated body length and the bytes its rows hold undecoded" {
    const titl = [_]u8{ 3, 'a', 'b', 'c', 9 };
    const strg = [_]u8{ 0, 0, 0, 2, 'h', 'i', 0, 0 };
    const muid = [_]u8{ 0, 0, 0, 7, 0, 0, 0, 9, 1 };
    const libn = [_]u8{ 0, 0, 0, 2, 1, 'x', 2, 'y', 'z' };
    const vers = [_]u8{ 0x08, 0x60, 0x80, 0x00, 0, 0, 3, '8', '.', '6', 0 };
    const icon = [_]u8{1} ++ @as([127]u8, @splat(0));
    const image = try (Image{ .sections = &.{
        .{ .tag = "TITL", .payload = &titl },
        .{ .tag = "STRG", .payload = &strg },
        .{ .tag = "MUID", .payload = &muid },
        .{ .tag = "LIBN", .payload = &libn },
        .{ .tag = "vers", .payload = &vers },
        .{ .tag = "ICON", .payload = &icon },
    } }).build();
    defer gpa.free(image);
    const d = try parseBytes(image);
    defer d.release();
    var n: u32 = 0;
    const coverage: [*]const rows.Coverage = @ptrCast(@alignCast(abi.lw_rows(d, Table.coverage.id(), &n).?));
    const lens = [_]usize{ titl.len, strg.len, muid.len, libn.len, vers.len, icon.len };
    const undecoded = [_]u32{ 1, 0, 1, 0, 0, 0 };
    try testing.expectEqual(lens.len, n);
    for (coverage[0..n], lens, undecoded, 0..) |c, len, u, k| {
        try testing.expectEqual(k, c.section);
        try testing.expectEqual(len, c.inflated_len);
        try testing.expectEqual(u, c.undecoded);
    }
}

test "a text holding a high byte is read into UTF-8 bytes the pool gains past its stored bytes" {
    const titl = [_]u8{ 4, 'C', 'a', 'f', 0xe9 };
    const strg = [_]u8{ 0, 0, 0, 2, 'h', 'i' };
    const image = try (Image{ .sections = &.{ .{ .tag = "TITL", .payload = &titl }, .{ .tag = "STRG", .payload = &strg } } }).build();
    defer gpa.free(image);
    const d = try parseBytes(image);
    defer d.release();
    var before: usize = 0;
    _ = abi.lw_pool(d, &before);
    var n: u32 = 0;
    const texts: [*]const rows.Utf8Text = @ptrCast(@alignCast(abi.lw_rows(d, Table.utf8_text.id(), &n).?));
    var after: usize = 0;
    const pool = abi.lw_pool(d, &after).?;
    try testing.expectEqual(1, n);
    try testing.expectEqualSlices(u8, titl[1..], pool[texts[0].source.at..][0..texts[0].source.len]);
    try testing.expectEqual(before, texts[0].utf8.at);
    try testing.expectEqual(before + "Café".len, after);
    try testing.expectEqualStrings("Café", pool[texts[0].utf8.at..][0..texts[0].utf8.len]);
}

test "the tag and type code catalogs are read with no document" {
    try testing.expect(abi.lw_find(null, Table.tag.id(), rows.fourcc("VCTP")) != rows.none);
    try testing.expect(abi.lw_find(null, Table.type_code.id(), 0xf1) != rows.none);
}

test "objects, references and extents are derived on first request" {
    const body = try heapBody(&all_forms);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{ .{ .tag = "BDHb", .payload = body }, .{ .tag = "XTXT", .payload = "text" } } }).build();
    defer gpa.free(image);
    const d = try parseBytes(image);
    defer d.release();
    var n: u32 = 0;
    const objects: [*]const rows.Object = @ptrCast(@alignCast(abi.lw_rows(d, Table.object.id(), &n).?));
    try testing.expectEqual(2, n);
    try testing.expectEqual(5, objects[0].oid);
    try testing.expectEqual(0x123, objects[0].class_code);
    try testing.expectEqual(2, objects[0].end);
    try testing.expectEqual(0, objects[1].parent);
    try testing.expectEqual(1, objects[1].depth);
    try testing.expectEqual(1, abi.lw_find(d, Table.object.id(), 0xb));
    const refs: [*]const rows.Reference = @ptrCast(@alignCast(abi.lw_rows(d, Table.reference.id(), &n).?));
    try testing.expectEqual(3, n);
    try testing.expectEqual(0, refs[0].owner);
    try testing.expectEqual(rows.none, refs[0].target);
    const extents: [*]const rows.Extent = @ptrCast(@alignCast(abi.lw_rows(d, Table.extent.id(), &n).?));
    try testing.expectEqual(Table.file.id(), extents[0].table);
    try testing.expectEqual(image.len, extents[0].len);
    var records: u32 = 0;
    for (extents[0..n]) |e| records += @intFromBool(e.table == Table.record.id() and e.field_index == rows.no_field);
    try testing.expectEqual(d.count(.record), records);
}

test "the file header's fields and a declared row's written fields are marked as extents after the row, a text without its length and an empty one not at all" {
    const vers = [_]u8{ 0x08, 0x60, 0x80, 0x00, 0, 0, 3, '8', '.', '6', 0 };
    const image = try (Image{ .sections = &.{.{ .tag = "vers", .payload = &vers }} }).build();
    defer gpa.free(image);
    const d = try parseBytes(image);
    defer d.release();
    var n: u32 = 0;
    const extents: [*]const rows.Extent = @ptrCast(@alignCast(abi.lw_rows(d, Table.extent.id(), &n).?));
    const Want = struct { table: Table, field: []const u8, len: u32, skip: u32 = 0 };
    const header = [_]Want{ .{ .table = .file, .field = "format", .len = 2 }, .{ .table = .file, .field = "kind", .len = 4 }, .{ .table = .file, .field = "creator", .len = 4 } };
    for (header, 1..) |w, k| {
        try testing.expectEqual(w.table.id(), extents[k].table);
        try testing.expectEqual(rows.fieldIndex(w.table, w.field), extents[k].field_index);
        try testing.expectEqual(w.len, extents[k].len);
    }
    const fields = [_]Want{ .{ .table = .version, .field = "version", .len = 4 }, .{ .table = .version, .field = "region", .len = 2 }, .{ .table = .version, .field = "version_text", .len = 3, .skip = 1 } };
    var at: usize = 0;
    while (extents[at].table != Table.version.id()) at += 1;
    try testing.expectEqual(rows.no_field, extents[at].field_index);
    try testing.expectEqual(vers.len, extents[at].len);
    var pos = extents[at].at;
    for (fields, at + 1..) |w, k| {
        pos += w.skip;
        try testing.expectEqual(rows.fieldIndex(w.table, w.field), extents[k].field_index);
        try testing.expectEqual(pos, extents[k].at);
        try testing.expectEqual(w.len, extents[k].len);
        pos += w.len;
    }
    for (extents[at + 1 + fields.len .. n]) |e| try testing.expect(e.table != Table.version.id());
}

test "a class-instance refnum holds the qualified name of its class as texts, and is written back byte for byte" {
    const named = [_]u8{ 0, 20, 0, 0x70, 0, 0x1e, 0, 0, 0x0b, 9, 'A', '.', 'l', 'v', 'c', 'l', 'a', 's', 's', 0 };
    const root = [_]u8{ 0, 24, 0, 0x70, 0, 0x1e, 0, 0, 14 } ++ "LabVIEW Object".* ++ [_]u8{0};
    const vctp = [_]u8{ 0, 0, 0, 2 } ++ named ++ root ++ [_]u8{ 0, 2, 0, 0, 0, 1 };
    const image = try (Image{ .sections = &.{.{ .tag = "VCTP", .payload = &vctp }} }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    try testing.expectEqual(0, d.count(.@"opaque"));
    const ts = d.get(.type);
    const texts = d.get(.text);
    try testing.expectEqual(1, ts[0].texts_count);
    try testing.expectEqualStrings("A.lvclass", d.bytesOf(texts[ts[0].texts_first].text));
    try testing.expectEqual(0, ts[0].rest.len);
    try testing.expectEqual(1, ts[1].texts_count);
    try testing.expectEqualStrings("LabVIEW Object", d.bytesOf(texts[ts[1].texts_first].text));
    try testing.expectEqual(0, ts[1].rest.len);
    try testing.expectEqual(1, ts[1].extra_words_count);
}

test "a link's path is read into components, and the connector pane is the function CONP names" {
    const vctp = [_]u8{ 0, 0, 0, 3 } ++
        [_]u8{ 0, 5, 0, 0x0a, 0x00 } ++
        [_]u8{ 0, 4, 0, 0x00 } ++
        [_]u8{ 0, 12, 0, 0xf0, 0, 2, 0, 0, 0, 1, 0, 0 } ++
        [_]u8{ 0, 1, 0, 2 };
    const conp = [_]u8{ 0, 1 };
    const vers = [_]u8{ 0x21, 0, 0x80, 0, 0, 0, 4, '2', '1', '.', '0', 0 };
    const livi = [_]u8{ 0, 1, 'L', 'V', 'I', 'N', 0, 0, 0, 1, 0, 2, 'V', 'I', 'L', 'B', 0, 0, 0, 1, 5, 'a', '.', 'l', 'v', 'l', 'P', 'T', 'H', '0', 0, 0, 0, 20, 0, 1, 0, 2, 7, '<', 'v', 'i', 'l', 'i', 'b', '>', 7, 'x', '.', 'l', 'v', 'l', 'i', 'b', 0, 0, 0, 0, 0, 3 };
    const image = try (Image{ .sections = &.{
        .{ .tag = "vers", .payload = &vers },
        .{ .tag = "VCTP", .payload = &vctp },
        .{ .tag = "CONP", .payload = &conp },
        .{ .tag = "LIvi", .payload = &livi },
    } }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    try testing.expectEqual(0, d.count(.@"opaque"));
    var n: u32 = 0;
    const paths: [*]const rows.LinkPath = @ptrCast(@alignCast(abi.lw_rows(d, Table.link_path.id(), &n).?));
    try testing.expectEqual(1, n);
    try testing.expectEqual(@backingInt(@import("paths.zig").Base.relative), paths[0].path_base);
    try testing.expectEqual(2, paths[0].components_count);
    try testing.expectEqual(1, paths[0].in_vi_lib);
    const texts: [*]const rows.Text = @ptrCast(@alignCast(abi.lw_rows(d, Table.derived_text.id(), &n).?));
    try testing.expectEqualStrings("x.lvlib", d.bytesOf(texts[paths[0].components_first + 1].text));
    const summary: [*]const rows.Summary = @ptrCast(@alignCast(abi.lw_rows(d, Table.summary.id(), &n).?));
    try testing.expectEqual(2, summary[0].connector);
    const views: [*]const rows.TypeView = @ptrCast(@alignCast(abi.lw_rows(d, Table.type_view.id(), &n).?));
    const members: [*]const rows.TypeMember = @ptrCast(@alignCast(abi.lw_rows(d, Table.type_member.id(), &n).?));
    const pane = views[summary[0].connector];
    try testing.expectEqual(2, pane.members_count);
    try testing.expectEqual(0, members[pane.members_first].type);
    try testing.expectEqual(1, members[pane.members_first + 1].type);
    try testing.expectEqual(0, members[pane.members_first].flags);
}

test "the refnum kind and measure flavor catalogs, and the codes only signals record, are read with no document" {
    var n: u32 = 0;
    const kinds: [*]const rows.NamedCode = @ptrCast(@alignCast(abi.lw_rows(null, Table.refnum_kind.id(), &n).?));
    try testing.expectEqualStrings("class_instance", abi.catalogText(kinds[abi.lw_find(null, Table.refnum_kind.id(), 30)].name));
    const flavors: [*]const rows.NamedCode = @ptrCast(@alignCast(abi.lw_rows(null, Table.measure_flavor.id(), &n).?));
    try testing.expectEqualStrings("time_stamp", abi.catalogText(flavors[abi.lw_find(null, Table.measure_flavor.id(), 6)].name));
    for ([_]u64{ 0x51, 0x71, 0xff }) |code| try testing.expect(abi.lw_find(null, Table.type_code.id(), code) != rows.none);
}

test "the public module reads tables of every layer, texts in UTF-8 and the header's enumerations" {
    const api = @import("lib.zig");
    const titl = [_]u8{ 4, 'C', 'a', 'f', 0xe9 };
    const img = try (Image{ .sections = &.{.{ .tag = "TITL", .payload = &titl }} }).build();
    defer gpa.free(img);
    const d = try api.parse(img);
    defer d.release();
    try testing.expectEqual(1, d.rows(.file).len);
    const summary = (try d.rows(.summary))[0];
    try testing.expectEqualStrings("Caf\xc3\xa9", try d.text(summary.title));
    try testing.expectEqualStrings("Caf\xe9", d.bytes(summary.title));
    try testing.expectEqual(0, (try d.rows(.node)).len);
    try testing.expectEqual(1, @backingInt(api.types.NodeKind.primitive));
    try testing.expectEqual(@backingInt(rules.FaultReason.older_form_not_derived), @backingInt(api.Enum("lw_fault_reason").older_form_not_derived));
    try testing.expectEqual(0x80000000, @as(u32, @bitCast(api.types.ViStatusFlags{ .broken_polymorphic_vi = true })));
    const primitives = try api.catalog(.primitive);
    try testing.expectEqual(primitives[5].id, (try api.catalogFind(.primitive, .{ .id = primitives[5].id })).?.id);
    const objects = try d.rows(.object);
    for (objects) |o| try testing.expect((try api.catalogFind(.class, o.classKey())) != null or o.role == .unknown);
    try testing.expectEqual(null, d.open(.of(0)));
    try testing.expectEqual(api.Status.truncated, api.status(error.Truncated));
}

test "every enumeration of the header and of LW_T_ENUM_VALUE is a Zig enumeration" {
    const api = @import("lib.zig");
    const c = @import("c");
    @setEvalBranchQuota(1_000_000);
    var names: [256][]const u8 = undefined;
    var n: usize = 0;
    inline for (comptime @typeInfo(c).@"struct".decl_names) |d| {
        if (comptime std.mem.startsWith(u8, d, "enum_lw_") and !std.mem.endsWith(u8, d, "_row") and !std.mem.eql(u8, d, "enum_lw_table")) {
            _ = api.Enum(d["enum_".len..]);
            names[n] = d["enum_".len..];
            n += 1;
        }
    }
    const pool = try api.catalogPool();
    for (try api.catalog(.enum_value)) |v| {
        const t = pool[v.type.at..][0..v.type.len];
        if (std.mem.eql(u8, t, "lw_sentinel")) continue;
        for (names[0..n]) |name| {
            if (std.mem.eql(u8, name, t)) break;
        } else return error.TestUnexpectedResult;
    }
}
