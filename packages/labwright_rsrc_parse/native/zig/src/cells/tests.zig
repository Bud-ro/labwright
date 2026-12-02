const std = @import("std");
const testing = std.testing;
const store_file = @import("store.zig");
const container = @import("container.zig");
const heap = @import("heap.zig");
const emit = @import("emit.zig");
const deflate = @import("deflate.zig");
const parse = @import("parse.zig");
const ledger = @import("ledger.zig");
const record = @import("record.zig");
const lw = @import("labwright_rsrc");
const Cell = store_file.Cell;
const Store = store_file.Store;

const Section = struct {
    tag: *const [4]u8,
    id: u32,
    payload: []const u8,
    name: ?[]const u8 = null,
    word16: u32 = 0,
};

fn be32(list: *std.ArrayList(u8), v: u32) !void {
    var buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &buf, v, .big);
    try list.appendSlice(testing.allocator, &buf);
}

fn image(sections: []const Section, reserved: [3]u32) ![]u8 {
    const gpa = testing.allocator;
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendNTimes(gpa, 0, container.header_size);
    var sec_rel: [16]u32 = undefined;
    for (sections, 0..) |section, k| {
        sec_rel[k] = @intCast(out.items.len - container.header_size);
        try be32(&out, @intCast(section.payload.len));
        try out.appendSlice(gpa, section.payload);
        while (out.items.len % container.alignment != 0) try out.append(gpa, 0);
    }
    const info = out.items.len;
    try out.appendNTimes(gpa, 0, container.header_size);
    for (reserved) |r| try be32(&out, r);
    var tags: [16]*const [4]u8 = undefined;
    var counts: [16]u32 = undefined;
    var blocks: usize = 0;
    for (sections, 0..) |section, k| {
        if (k == 0 or !std.mem.eql(u8, section.tag, sections[k - 1].tag)) {
            tags[blocks] = section.tag;
            counts[blocks] = 0;
            blocks += 1;
        }
        counts[blocks - 1] += 1;
    }
    const list_rel: u32 = @intCast(out.items.len + 8 - info);
    try be32(&out, list_rel);
    try be32(&out, @intCast(list_rel + 4 + 12 * blocks + 20 * sections.len));
    try be32(&out, @intCast(blocks - 1));
    var before: u32 = 0;
    for (tags[0..blocks], counts[0..blocks]) |t, n| {
        try out.appendSlice(gpa, t);
        try be32(&out, n - 1);
        try be32(&out, @intCast(4 + 12 * blocks + 20 * before));
        before += n;
    }
    var name_at: u32 = 0;
    for (sections, 0..) |section, k| {
        try be32(&out, section.id);
        if (section.name) |name| {
            try be32(&out, name_at);
            name_at += @intCast(1 + name.len);
        } else try be32(&out, container.unnamed);
        try be32(&out, 0);
        try be32(&out, sec_rel[k]);
        try be32(&out, section.word16);
    }
    for (sections) |section| if (section.name) |name| {
        try out.append(gpa, @intCast(name.len));
        try out.appendSlice(gpa, name);
    };
    const header = out.items[0..container.header_size];
    @memcpy(header[0..container.magic.len], container.magic);
    std.mem.writeInt(u16, header[6..8], 3, .big);
    @memcpy(header[8..12], "LVIN");
    @memcpy(header[12..16], "LBVW");
    std.mem.writeInt(u32, header[16..20], @intCast(info), .big);
    std.mem.writeInt(u32, header[20..24], @intCast(out.items.len - info), .big);
    std.mem.writeInt(u32, header[24..28], container.header_size, .big);
    std.mem.writeInt(u32, header[28..32], @intCast(info - container.header_size), .big);
    @memcpy(out.items[info..][0..container.header_size], out.items[0..container.header_size]);
    return out.toOwnedSlice(gpa);
}

const Doc = struct {
    store: Store,
    codec: deflate.Codec = .{},
    stats: parse.Stats = .{},
    root: Cell = undefined,

    fn deinit(d: *Doc) void {
        d.store.deinit();
        d.codec.deinit();
    }

    fn emitted(d: *Doc, mode: emit.Mode) ![]u8 {
        return emit.emitAlloc(testing.allocator, &d.store, d.root, mode, &d.codec);
    }
};

fn parsed(file: []const u8) !Doc {
    var d: Doc = .{ .store = .init(testing.allocator) };
    errdefer d.deinit();
    const root = try parse.parse(&d.store, &d.codec, file, .{}, &d.stats);
    d.root = d.store.cell(root);
    return d;
}

fn expectRoundTrip(file: []const u8) !Doc {
    var d = try parsed(file);
    errdefer d.deinit();
    const out = try d.emitted(.stored);
    defer testing.allocator.free(out);
    try testing.expectEqualSlices(u8, file, out);
    return d;
}

test "a plain image is values, two orders and opaque bodies, and emits byte for byte" {
    const file = try image(&.{
        .{ .tag = "LVSR", .id = 0, .payload = "abcdefg", .name = "x" },
        .{ .tag = "vers", .id = 4, .payload = "12345678", .word16 = 9 },
        .{ .tag = "vers", .id = 7, .payload = "", .name = "seven" },
    }, .{ 1, 2, 3 });
    defer testing.allocator.free(file);
    var d = try expectRoundTrip(file);
    defer d.deinit();
    try testing.expectEqual(.image, d.root.kind);
    try testing.expectEqual(1, d.stats.images);
    const kids = d.store.run(d.root);
    try testing.expectEqual(2, kids[@backingInt(container.ImageChild.reserved1)].value());
    try testing.expectEqual(0, d.store.count(kids[@backingInt(container.ImageChild.data_order)]));
    try testing.expectEqual(0, d.store.count(kids[@backingInt(container.ImageChild.name_order)]));
}

test "a section stored out of descriptor order keeps that order as structure" {
    const file = try image(&.{
        .{ .tag = "LVSR", .id = 0, .payload = "first" },
        .{ .tag = "LVSR", .id = 1, .payload = "second!" },
    }, container.reserved_defaults);
    defer testing.allocator.free(file);
    const info: usize = std.mem.readInt(u32, file[16..20], .big);
    const first_desc = info + 0x34 + 4 + 12;
    const swapped = try testing.allocator.dupe(u8, file);
    defer testing.allocator.free(swapped);
    const a = file[container.header_size + 4 ..][0..5];
    const b = file[container.header_size + 12 + 4 ..][0..7];
    std.mem.writeInt(u32, swapped[32..36], 7, .big);
    @memcpy(swapped[36..43], b);
    swapped[43] = 0;
    std.mem.writeInt(u32, swapped[44..48], 5, .big);
    @memcpy(swapped[48..53], a);
    @memset(swapped[53..56], 0);
    std.mem.writeInt(u32, swapped[first_desc + 12 ..][0..4], 12, .big);
    std.mem.writeInt(u32, swapped[first_desc + 20 + 12 ..][0..4], 0, .big);
    var d = try expectRoundTrip(swapped);
    defer d.deinit();
    const order = d.store.run(d.root)[@backingInt(container.ImageChild.data_order)];
    try testing.expectEqual(2, d.store.count(order));
    try testing.expectEqual(1, d.store.nth(order, 0).?.value());
}

test "a readable container that breaks an implied rule is kept whole, and an unreadable one is refused" {
    const file = try image(&.{.{ .tag = "LVSR", .id = 0, .payload = "abc" }}, container.reserved_defaults);
    defer testing.allocator.free(file);
    const info: usize = std.mem.readInt(u32, file[16..20], .big);
    const broken = try testing.allocator.dupe(u8, file);
    defer testing.allocator.free(broken);
    broken[info + 0x34 + 4 + 12 + 8 + 3] = 1;
    var d = try expectRoundTrip(broken);
    defer d.deinit();
    try testing.expectEqual(.@"opaque", d.root.kind);
    try testing.expectEqual(1, d.stats.opaque_images);
    broken[info + 0x34 + 4 + 12 + 8 + 3] = 0;
    broken[32 + 4 + 3] = 7;
    var e = try expectRoundTrip(broken);
    defer e.deinit();
    try testing.expectEqual(.@"opaque", e.root.kind);
    var s: Store = .init(testing.allocator);
    defer s.deinit();
    var codec: deflate.Codec = .{};
    defer codec.deinit();
    var stats: parse.Stats = .{};
    try testing.expectError(error.Refused, parse.parse(&s, &codec, broken[0 .. container.header_size - 1], .{}, &stats));
}

test "a stale header copy, a missing pad before the info area and bytes after it are stored, not refused" {
    const file = try image(&.{ .{ .tag = "LVSR", .id = 0, .payload = "abcd" }, .{ .tag = "vers", .id = 1, .payload = "xyz" } }, container.reserved_defaults);
    defer testing.allocator.free(file);
    const info: usize = std.mem.readInt(u32, file[16..20], .big);
    var edited: std.ArrayList(u8) = .empty;
    defer edited.deinit(testing.allocator);
    try edited.appendSlice(testing.allocator, file[0 .. info - 1]);
    try edited.appendSlice(testing.allocator, file[info..]);
    try edited.appendSlice(testing.allocator, &.{ 0, 0, 0, 0 });
    std.mem.writeInt(u32, edited.items[16..20], @intCast(info - 1), .big);
    std.mem.writeInt(u32, edited.items[28..32], @intCast(info - 1 - container.header_size), .big);
    var d = try expectRoundTrip(edited.items);
    defer d.deinit();
    try testing.expectEqual(.image, d.root.kind);
    const kids = d.store.run(d.root);
    try testing.expectEqual(.array, kids[@backingInt(container.ImageChild.info_header)].kind);
    try testing.expectEqualSlices(u8, file[0..container.header_size], d.store.bytesOf(kids[@backingInt(container.ImageChild.info_header)]));
    try testing.expectEqual(0, kids[@backingInt(container.ImageChild.info_pad)].value());
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, d.store.bytesOf(kids[@backingInt(container.ImageChild.trailer)]));
}

fn compressed(codec: *deflate.Codec, body: []const u8) ![]u8 {
    const out = try testing.allocator.alloc(u8, deflate.declared_len + codec.bound(body.len));
    std.mem.writeInt(u32, out[0..4], @intCast(body.len), .big);
    const n = try codec.compress(body, out[4..]);
    return testing.allocator.realloc(out, 4 + n);
}

test "a compressed section holds its inflated body and round-trips through libdeflate" {
    var codec: deflate.Codec = .{};
    defer codec.deinit();
    var body: [720]u8 = undefined;
    for (&body, 0..) |*byte, i| byte.* = "the inflated body "[i % 18];
    const stored = try compressed(&codec, &body);
    defer testing.allocator.free(stored);
    const file = try image(&.{ .{ .tag = "LVSR", .id = 0, .payload = "plain" }, .{ .tag = "VCTP", .id = 0, .payload = stored } }, container.reserved_defaults);
    defer testing.allocator.free(file);
    const plain = try image(&.{ .{ .tag = "LVSR", .id = 0, .payload = "plain" }, .{ .tag = "VCTP", .id = 0, .payload = &body } }, container.reserved_defaults);
    defer testing.allocator.free(plain);
    var d = try parsed(file);
    defer d.deinit();
    try testing.expectEqual(1, d.stats.envelopes);
    const inflated = try d.emitted(.inflated);
    defer testing.allocator.free(inflated);
    try testing.expectEqualSlices(u8, plain, inflated);
    const again = try d.emitted(.stored);
    defer testing.allocator.free(again);
    var e = try parsed(again);
    defer e.deinit();
    const back = try e.emitted(.inflated);
    defer testing.allocator.free(back);
    try testing.expectEqualSlices(u8, plain, back);
}

const heap_records = [_][]const u8{
    &.{ 0x10, 0x01, 0x02, 0xfe, 0x00, 0x2a, 0xfd, 0x00, 0x05 },
    &.{ 0x24, 0x07, 0x99 },
    &.{ 0x44, 0x08, 0x12, 0x34 },
    &.{ 0x64, 0x09, 0x01, 0x02, 0x03 },
    &.{ 0x84, 0x0a, 0x01, 0x02, 0x03, 0x04 },
    &.{ 0xe4, 0x0b },
    &.{ 0xc4, 0x0c, 0x03, 'a', 'b', 'c' },
    &.{ 0xc6, 0x0d, 0xff, 0x00, 0x02, 'h', 'i' },
    &.{ 0x11, 0x0e, 0x03, 0xfe, 0x00, 0x01, 0xfe, 0x00, 0x02, 0xfd, 0x80, 0x00, 0x00, 0x01, 0x00, 0x00 },
    &.{ 0x14, 0x0f, 0x01, 0xfd, 0x80, 0x00, 0x00, 0x00, 0x00, 0x07 },
    &.{ 0x1d, 0x10, 0x02, 0xfb, 0x00, 0x01, 0x00, 0x02 },
    &.{ 0x02, 0xfe, 0x01, 0x02, 0x03, 0x04, 0x05 },
    &.{ 0x1c, 0x11 },
    &.{ 0x08, 0x0e },
    &.{ 0x09, 0x01 },
    &.{ 0x14, 0x12, 0x01, 0xfd, 0x7f, 0xff },
};

fn heapBody(records: []const []const u8, tail: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(testing.allocator);
    try out.appendNTimes(testing.allocator, 0, heap.length_word);
    for (records) |r| try out.appendSlice(testing.allocator, r);
    try out.appendSlice(testing.allocator, tail);
    std.mem.writeInt(u32, out.items[0..4], @intCast(out.items.len - 4), .big);
    return out.toOwnedSlice(testing.allocator);
}

fn heapDoc(body: []const u8) !Doc {
    const file = try image(&.{.{ .tag = "BDHb", .id = 0, .payload = body }}, container.reserved_defaults);
    defer testing.allocator.free(file);
    return expectRoundTrip(file);
}

fn heapOf(d: *const Doc) Cell {
    var blocks = d.store.elements(d.store.run(d.root)[@backingInt(container.ImageChild.blocks)]);
    const sections = d.store.run(blocks.next().?)[@backingInt(container.BlockChild.sections)];
    return d.store.run(d.store.nth(sections, 0).?)[@backingInt(container.SectionChild.body)];
}

test "every record shape of a heap re-encodes, objects nest, and non-canonical forms are kept" {
    var long: [300]u8 = undefined;
    for (&long, 0..) |*byte, i| byte.* = @truncate(i);
    var escaped: std.ArrayList(u8) = .empty;
    defer escaped.deinit(testing.allocator);
    try escaped.appendSlice(testing.allocator, &.{ 0xc4, 0x13, 0xff, 0x01, 0x2c });
    try escaped.appendSlice(testing.allocator, &long);
    var records: [heap_records.len + 1][]const u8 = undefined;
    @memcpy(records[0..heap_records.len], &heap_records);
    records[heap_records.len] = escaped.items;
    const body = try heapBody(&records, &.{ 0xff, 0x00, 0x01 });
    defer testing.allocator.free(body);
    var d = try heapDoc(body);
    defer d.deinit();
    try testing.expectEqual(1, d.stats.heap.nested);
    try testing.expectEqual(0, d.stats.heap.fallbacks);
    try testing.expectEqual(1, d.stats.heap.tails);
    try testing.expectEqual(2, d.stats.heap.deepest);
    const h = heapOf(&d);
    try testing.expectEqual(.heap, h.kind);
    var it = d.store.elements(h);
    const object = it.next().?;
    try testing.expectEqual(.nest, object.kind);
    try testing.expectEqual(0x09, object.lead);
    try testing.expectEqual(.open, d.store.nth(object, 0).?.kind);
    var kinds: std.ArrayList(store_file.Kind) = .empty;
    defer kinds.deinit(testing.allocator);
    while (it.next()) |c| try kinds.append(testing.allocator, c.kind);
    try testing.expectEqualSlices(store_file.Kind, &.{ .ref, .counted, .@"opaque" }, kinds.items);
    try testing.expectEqual(2, alternates(&d.store, object));
}

test "understood payloads are value cells and uniform typed lists are word arrays" {
    const records = [_][]const u8{
        &.{ 0x10, 0x01, 0x02, 0xfe, 0x00, 0x2a, 0xfd, 0x00, 0x05 },
        &.{ 0xc4, 0x2d, 0x08, 0x00, 0x01, 0x00, 0x02, 0x00, 0x03, 0x00, 0x04 },
        &.{ 0xc4, 0x22, 0x03, 'a', 'b', 'c' },
        &.{ 0xc6, 0x20, 0x08, 0x3f, 0xf0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
        &.{ 0xc6, 0x20, 0xff, 0x00, 0x08, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 },
        &.{ 0xc4, 0x2d, 0x03, 0x01, 0x02, 0x03 },
        &.{ 0x1d, 0x10, 0x02, 0xfb, 0x00, 0x01, 0x00, 0x02 },
        &.{ 0x1d, 0x11, 0x02, 0xfe, 0x00, 0x01, 0xfe, 0x00, 0x02 },
        &.{ 0x1d, 0x12, 0x02, 0xfd, 0x00, 0x01, 0xfe, 0x00, 0x02 },
        &.{ 0x09, 0x01 },
    };
    const body = try heapBody(&records, "");
    defer testing.allocator.free(body);
    var d = try heapDoc(body);
    defer d.deinit();
    try testing.expectEqual(0, d.stats.heap.fallbacks);
    const object = d.store.nth(heapOf(&d), 0).?;
    var kinds: std.ArrayList(store_file.Kind) = .empty;
    defer kinds.deinit(testing.allocator);
    var it = d.store.elements(object);
    while (it.next()) |c| try kinds.append(testing.allocator, c.kind);
    try testing.expectEqualSlices(store_file.Kind, &.{ .open, .rect, .string, .real, .real, .counted, .words, .words, .typed }, kinds.items);
    const rect = d.store.nth(object, 1).?;
    try testing.expectEqual(0x0001_0002, rect.a);
    try testing.expectEqual(0x0003_0004, rect.b);
    try testing.expectEqual(1.0, @as(f64, @bitCast(d.store.nth(object, 3).?.value() >> 32 | d.store.nth(object, 3).?.value() << 32)));
    try testing.expect(heap.HeapTag.of(d.store.nth(object, 4).?).alternate);
    try testing.expectEqualSlices(u8, &.{ 0, 1, 0, 2 }, d.store.bytesOf(d.store.nth(object, 6).?));
}

fn alternates(s: *const Store, c: Cell) usize {
    var n: usize = 0;
    var it = s.elements(c);
    while (it.next()) |kid| switch (kid.kind) {
        .counted, .ref => n += @intFromBool(heap.HeapTag.of(kid).alternate),
        .nest => n += alternates(s, kid),
        else => {},
    };
    return n;
}

test "a heap whose closes do not match its opens is kept flat" {
    const body = try heapBody(&.{ heap_records[1], heap_records[13], heap_records[0] }, "");
    defer testing.allocator.free(body);
    var d = try heapDoc(body);
    defer d.deinit();
    try testing.expectEqual(1, d.stats.heap.flat);
    try testing.expectEqual(3, d.store.count(heapOf(&d)));
}

test "frames still open where framing stops nest without a close, before the unframed tail" {
    const body = try heapBody(&.{ heap_records[0], heap_records[1] }, &.{ 0xff, 0x00, 0x01 });
    defer testing.allocator.free(body);
    var d = try heapDoc(body);
    defer d.deinit();
    try testing.expectEqual(1, d.stats.heap.nested);
    try testing.expectEqual(1, d.stats.heap.tails);
    const object = d.store.nth(heapOf(&d), 0).?;
    try testing.expectEqual(.nest, object.kind);
    try testing.expectEqual(heap.unclosed, object.lead);
    try testing.expectEqual(2, d.store.count(object));
}

test "a record that does not re-encode stays its own opaque bytes and the heap still nests" {
    const odd = [_]u8{ 0x14, 0x0f, 0x01, 0xfd, 0x81, 0x00, 0x00, 0x00, 0x00, 0x07 };
    const body = try heapBody(&.{ heap_records[0], &odd, heap_records[14] }, "");
    defer testing.allocator.free(body);
    var d = try heapDoc(body);
    defer d.deinit();
    try testing.expectEqual(1, d.stats.heap.fallbacks);
    try testing.expectEqual(1, d.stats.heap.nested);
    const object = d.store.nth(heapOf(&d), 0).?;
    try testing.expectEqual(.@"opaque", d.store.nth(object, 1).?.kind);
}

test "a heap whose length word disagrees with its body keeps that word and still frames its records" {
    const body = try heapBody(&.{ heap_records[0], heap_records[1], heap_records[14] }, "");
    defer testing.allocator.free(body);
    body[3] +%= 1;
    var d = try heapDoc(body);
    defer d.deinit();
    try testing.expectEqual(1, d.stats.heap.stored_lengths);
    try testing.expectEqual(1, d.stats.heap.nested);
    const h = heapOf(&d);
    try testing.expect(heap.HeapFlags.of(h).stored_length);
    try testing.expectEqual(.int, d.store.nth(h, 0).?.kind);
    try testing.expectEqual(.nest, d.store.nth(h, 1).?.kind);
}

test "a heap shorter than its length word is one opaque span" {
    var d = try heapDoc(&.{ 0, 0, 0 });
    defer d.deinit();
    try testing.expectEqual(1, d.stats.heap.whole_opaque);
    try testing.expectEqual(.@"opaque", heapOf(&d).kind);
}

test "an instance file is a child image and the ledger classifies every byte" {
    const heap_body = try heapBody(&.{ heap_records[0], heap_records[14] }, "");
    defer testing.allocator.free(heap_body);
    const inner = try image(&.{.{ .tag = "BDHb", .id = 0, .payload = heap_body }}, container.reserved_defaults);
    defer testing.allocator.free(inner);
    const outer = try image(&.{ .{ .tag = "VINS", .id = 0, .payload = "\x00\x00\x00\x01" }, .{ .tag = "VINS", .id = 1, .payload = inner, .name = "inner.vi" } }, container.reserved_defaults);
    defer testing.allocator.free(outer);
    var d = try expectRoundTrip(outer);
    defer d.deinit();
    try testing.expectEqual(2, d.stats.images);
    var l: ledger.Ledger = .{ .gpa = testing.allocator };
    defer l.deinit();
    var e: emit.Encoder(ledger.Ledger) = .{ .store = &d.store, .sink = &l, .mode = .inflated };
    try e.cell(d.root, 0);
    try testing.expectEqual(outer.len, l.len);
    const bdhb = l.rows.get(std.mem.readInt(u32, "BDHb", .big)).?;
    try testing.expectEqual(heap_records[0].len + heap_records[14].len, bdhb.get(.value) + bdhb.get(.constant));
    try testing.expectEqual(heap.length_word, bdhb.get(.length));
    try testing.expectEqual(2 * container.magic.len + 3 * container.word_size, l.rows.get(container.ledger_tag).?.get(.constant));
}

test "cells and bytes never move once written and runs never straddle a chunk" {
    var s: Store = .init(testing.allocator);
    defer s.deinit();
    var held: std.ArrayList(struct { cell: Cell, first: Cell, ptr: [*]const Cell }) = .empty;
    defer held.deinit(testing.allocator);
    var members: [store_file.fanout]Cell = undefined;
    for (&members, 0..) |*m, i| m.* = .{ .kind = .int, .a = @intCast(i) };
    for (0..200) |i| {
        const n = 1 + (i * 37) % store_file.fanout;
        const c = try s.list(.list, 0, 0, members[0..n]);
        const kids = s.run(c);
        try held.append(testing.allocator, .{ .cell = c, .first = kids[0], .ptr = kids.ptr });
        try testing.expectEqual(c.a >> store_file.cell_chunk_shift, (c.a + c.b - 1) >> store_file.cell_chunk_shift);
    }
    const big = try s.data(.@"opaque", 0, 0, &(@as([3 << store_file.byte_chunk_shift]u8, @splat(7))));
    const small = try s.data(.@"opaque", 0, 0, "after");
    for (held.items) |h| {
        try testing.expectEqual(h.ptr, s.run(h.cell).ptr);
        try testing.expectEqual(h.first, s.run(h.cell)[0]);
    }
    try testing.expect(std.mem.allEqual(u8, s.bytesOf(big), 7));
    try testing.expectEqualStrings("after", s.bytesOf(small));
    const wide = try s.list(.list, 0, 0, &(@as([3 * store_file.fanout + 5]Cell, @splat(.{ .kind = .int, .a = 3 }))));
    try testing.expectEqual(3 * store_file.fanout + 5, s.count(wide));
    try testing.expectEqual(3, s.nth(wide, 3 * store_file.fanout + 4).?.a);
}

test "rule cells write counts, lengths, pads, constants and copies from the cells alone" {
    var s: Store = .init(testing.allocator);
    defer s.deinit();
    const names = [_]Cell{ try s.data(.text, @backingInt(store_file.Prefix.pascal), 0, "ab"), try s.data(.text, @backingInt(store_file.Prefix.pascal), 0, "c") };
    const pascal_run = try s.list(.list, 0, 0, &names);
    const width: Cell = .{ .kind = .int, .lead = @backingInt(store_file.Word.le16), .a = 0x0102 };
    const kids = [_]Cell{
        .{ .kind = .count, .lead = @backingInt(store_file.Word.be16), .a = 1 },
        pascal_run,
        .{ .kind = .length, .lead = @backingInt(store_file.Word.be32), .a = 2, .b = 3 },
        try s.data(.blob, 0, 0, "xyz"),
        .{ .kind = .zeros, .lead = @backingInt(record.Origin.sibling), .a = 4, .b = 2 },
        .{ .kind = .constant, .a = @backingInt(record.Constant.png_header_type) },
        width,
        .{ .kind = .copy, .a = 6 },
    };
    const rec = try s.list(.record, 0, 0, &kids);
    var buf: [64]u8 = undefined;
    var codec: deflate.Codec = .{};
    defer codec.deinit();
    const n = try emit.emit(&s, rec, .inflated, &codec, &buf);
    const want = "\x00\x02\x02ab\x01c\x00\x00\x00\x07xyz\x00IHDR\x02\x01\x02\x01";
    try testing.expectEqualSlices(u8, want, buf[0..n]);
    try testing.expectEqual(want.len, try emit.bound(&s, rec, &codec));
    try testing.expect(try record.reproduces(&s, rec, want, 0));
    var l: ledger.Ledger = .{ .gpa = testing.allocator };
    defer l.deinit();
    var e: emit.Encoder(ledger.Ledger) = .{ .store = &s, .sink = &l, .mode = .inflated };
    try e.cell(rec, 0);
    const row = l.rows.get(0).?;
    try testing.expectEqual(2, row.get(.count));
    try testing.expectEqual(2 + 4, row.get(.length));
    try testing.expectEqual(1, row.get(.pad));
    try testing.expectEqual(4, row.get(.constant));
    try testing.expectEqual(2, row.get(.copy));
    try testing.expectEqual(3, row.get(.blob));
}

fn sectionBodies(d: *const Doc, out: *std.ArrayList(Cell)) !void {
    var blocks = d.store.elements(d.store.run(d.root)[@backingInt(container.ImageChild.blocks)]);
    while (blocks.next()) |block| {
        var sections = d.store.elements(d.store.run(block)[@backingInt(container.BlockChild.sections)]);
        while (sections.next()) |section| try out.append(testing.allocator, d.store.run(section)[@backingInt(container.SectionChild.body)]);
    }
}

const vers_21 = "\x21\x00\x80\x00\x00\x00\x0421.0\x00";

test "declared layouts decode to records whose counts, lengths and slack are rules" {
    const path = "PTH0\x00\x00\x00\x0b\x00\x01\x00\x02\x03abc\x02de";
    const fill: [27]u8 = @splat(0);
    const slack = "\x00\x00\x00\x05hello" ++ fill;
    const file = try image(&.{
        .{ .tag = "HLPP", .id = 0, .payload = path },
        .{ .tag = "STRG", .id = 1, .payload = slack },
        .{ .tag = "STRG", .id = 2, .payload = "\x00\x00\x00\x05hello" },
        .{ .tag = "vers", .id = 3, .payload = vers_21 },
    }, container.reserved_defaults);
    defer testing.allocator.free(file);
    var d = try expectRoundTrip(file);
    defer d.deinit();
    var bodies: std.ArrayList(Cell) = .empty;
    defer bodies.deinit(testing.allocator);
    try sectionBodies(&d, &bodies);
    for (bodies.items) |b| try testing.expectEqual(.record, b.kind);
    try testing.expectEqual(4, d.stats.rung4.families.get(.layouts).decoded);
    try testing.expectEqual(.zeros, d.store.nth(bodies.items[1], 2).?.kind);
    try testing.expectEqual(2, d.store.count(bodies.items[2]));
    var l: ledger.Ledger = .{ .gpa = testing.allocator };
    defer l.deinit();
    var e: emit.Encoder(ledger.Ledger) = .{ .store = &d.store, .sink = &l, .mode = .inflated };
    try e.cell(d.root, 0);
    const hlpp = l.rows.get(std.mem.readInt(u32, "HLPP", .big)).?;
    try testing.expectEqual(4, hlpp.get(.constant));
    try testing.expectEqual(4 + 2, hlpp.get(.length));
    try testing.expectEqual(2, hlpp.get(.count));
    try testing.expectEqual(fill.len, l.rows.get(std.mem.readInt(u32, "STRG", .big)).?.get(.pad));
}

test "a type pool decodes descriptor by descriptor, and a typedef keeps the stated length of its base" {
    const i32_code = @backingInt(lw.catalogue.ViTypeCode.i32);
    const cluster = @backingInt(lw.catalogue.ViTypeCode.cluster);
    const typedef = @backingInt(lw.catalogue.ViTypeCode.type_def);
    const pool = "\x00\x00\x00\x04" ++
        "\x00\x05\x00" ++ [_]u8{ i32_code, 0 } ++
        "\x00\x0a\x00" ++ [_]u8{cluster} ++ "\x00\x02\x00\x00\x00\x01" ++
        "\x00\x09\x40" ++ [_]u8{ i32_code, 0 } ++ "\x03abc" ++
        "\x00\x13\x00" ++ [_]u8{typedef} ++ "\x00\x00\x00\x00\x00\x00\x00\x01\x01x" ++ "\x00\x09\x00" ++ [_]u8{ i32_code, 0 } ++
        "\x00\x02\x00\x01\x00\x03";
    const file = try image(&.{.{ .tag = "VCTP", .id = 0, .payload = pool }}, container.reserved_defaults);
    defer testing.allocator.free(file);
    var d = try expectRoundTrip(file);
    defer d.deinit();
    var bodies: std.ArrayList(Cell) = .empty;
    defer bodies.deinit(testing.allocator);
    try sectionBodies(&d, &bodies);
    try testing.expectEqual(.record, bodies.items[0].kind);
    const counts = d.stats.rung4.types.get(.pool);
    try testing.expectEqual(5, counts.descriptors);
    try testing.expectEqual(0, counts.opaque_descriptors);
    const descriptors = d.store.nth(bodies.items[0], 1).?;
    const base = d.store.nth(d.store.nth(descriptors, 3).?, 6).?;
    try testing.expectEqual(.int, d.store.nth(base, 0).?.kind);
}

test "a link section walks its entries under the governing version, and one that does not walk stays opaque" {
    const vilb = std.mem.toBytes(std.mem.nativeToBig(u32, @backingInt(lw.catalogue.LinkKind.vilb)));
    const links_body = "\x00\x01LVIN\x00\x00\x00\x01" ++ "\x00\x02" ++ vilb ++ "\x00\x00\x00\x01\x02ab\x00" ++ "PTH0\x00\x00\x00\x04wxyz" ++ "\x00\x00\x00\x00" ++ "\x00\x03";
    const file = try image(&.{
        .{ .tag = "LIvi", .id = 0, .payload = links_body },
        .{ .tag = "LIbd", .id = 0, .payload = "\x00\x01BDHP\x00\x00\x00\x01\x00\x09zzzzzz\x00\x03" },
        .{ .tag = "vers", .id = 1, .payload = vers_21 },
    }, container.reserved_defaults);
    defer testing.allocator.free(file);
    var d = try expectRoundTrip(file);
    defer d.deinit();
    const links = d.stats.rung4.families.get(.links);
    try testing.expectEqual(1, links.decoded);
    try testing.expectEqual(1, links.declined);
    var bodies: std.ArrayList(Cell) = .empty;
    defer bodies.deinit(testing.allocator);
    try sectionBodies(&d, &bodies);
    try testing.expectEqual(.record, bodies.items[0].kind);
    try testing.expectEqual(.@"opaque", bodies.items[1].kind);
    const entry = d.store.nth(d.store.nth(bodies.items[0], 3).?, 0).?;
    try testing.expectEqual(.record, entry.kind);
    try testing.expectEqual(.constant, d.store.nth(entry, 0).?.kind);
}

const edit = @import("edit.zig");
const outline_file = @import("outline.zig");

const Versions = struct {
    store: Store,
    codec: deflate.Codec = .{},
    stats: parse.Stats = .{},
    editor: edit.Editor = undefined,
    outline: outline_file.Outline = .init(testing.allocator),
    roots: std.ArrayList(u32) = .empty,

    fn of(v: *Versions, file: []const u8) !void {
        v.* = .{ .store = .init(testing.allocator) };
        v.editor = .init(&v.store, &v.codec);
        try v.roots.append(testing.allocator, try parse.parse(&v.store, &v.codec, file, .{}, &v.stats));
    }

    fn deinit(v: *Versions) void {
        v.editor.deinit();
        v.outline.deinit();
        v.roots.deinit(testing.allocator);
        v.codec.deinit();
        v.store.deinit();
    }

    fn latest(v: *const Versions) u32 {
        return v.roots.items[v.roots.items.len - 1];
    }

    fn apply(v: *Versions, program: []const u32, bytes: []const u8) !edit.Outcome {
        const outcome = try v.editor.apply(v.latest(), program, bytes);
        try v.roots.append(testing.allocator, outcome.root);
        return outcome;
    }

    fn emitted(v: *Versions, root: u32, mode: emit.Mode) ![]u8 {
        return emit.emitAlloc(testing.allocator, &v.store, v.store.cell(root), mode, &v.codec);
    }

    fn heapNode(v: *Versions, root: u32) !outline_file.HeapEntry {
        const heaps = try v.outline.version(&v.store, v.store.cell(root));
        try testing.expectEqual(1, heaps.len);
        return heaps[0];
    }

    fn expectReparses(v: *Versions, root: u32) !void {
        const out = try v.emitted(root, .stored);
        defer testing.allocator.free(out);
        var again: Store = .init(testing.allocator);
        defer again.deinit();
        var stats: parse.Stats = .{};
        const back = try parse.parse(&again, &v.codec, out, .{}, &stats);
        try testing.expect(edit.same(&v.store, v.store.cell(root), &again, again.cell(back)));
    }
};

const Program = struct {
    words: std.ArrayList(u32) = .empty,

    fn deinit(p: *Program) void {
        p.words.deinit(testing.allocator);
    }

    fn put(p: *Program, words: []const u32) !void {
        try p.words.appendSlice(testing.allocator, words);
    }

    fn cell(p: *Program, c: Cell) !void {
        const word: edit.CellWord = .{ .kind = @backingInt(c.kind), .lead = c.lead, .tag = c.tag };
        try p.put(&.{ @bitCast(word), c.a, c.b });
    }

    fn set(p: *Program, steps: []const u32, c: Cell) !void {
        try p.put(&.{ @backingInt(edit.Op.set), @intCast(steps.len) });
        try p.put(steps);
        try p.cell(c);
    }

    fn setAnchored(p: *Program, steps: []const u32, c: Cell) !void {
        try p.put(&.{ @backingInt(edit.Op.set), @as(u32, @intCast(steps.len)) | edit.anchored });
        try p.put(steps);
        try p.cell(c);
    }

    fn splice(p: *Program, steps: []const u32, start: u32, remove: u32, inserts: []const Cell) !void {
        try p.put(&.{ @backingInt(edit.Op.splice), @intCast(steps.len) });
        try p.put(steps);
        try p.put(&.{ start, remove, @intCast(inserts.len) });
        for (inserts) |c| try p.cell(c);
    }

    fn share(p: *Program, from: u32, from_steps: []const u32, steps: []const u32, at: u32) !void {
        try p.put(&.{ @backingInt(edit.Op.share), from, @intCast(from_steps.len) });
        try p.put(from_steps);
        try p.put(&.{@intCast(steps.len)});
        try p.put(steps);
        try p.put(&.{at});
    }
};

const edit_records = [_][]const u8{
    &.{ 0x10, 0x00, 0x02, 0xfe, 0x12, 0x34, 0xfd, 0x00, 0x01 },
    &.{ 0xc4, 0x2d, 0x08, 0x00, 0x0a, 0x00, 0x14, 0x00, 0x1e, 0x00, 0x28 },
    &.{ 0xc4, 0x22, 0x05, 'o', 'u', 't', 'e', 'r' },
    &.{ 0x10, 0x00, 0x02, 0xfe, 0x12, 0x34, 0xfd, 0x00, 0x02 },
    &.{ 0xc4, 0x2d, 0x08, 0x00, 0x01, 0x00, 0x02, 0x00, 0x03, 0x00, 0x04 },
    &.{ 0x14, 0x12, 0x01, 0xfd, 0x00, 0x01 },
    &.{ 0x09, 0x00 },
    &.{ 0x09, 0x00 },
    &.{ 0x10, 0x00, 0x02, 0xfe, 0x12, 0x34, 0xfd, 0x00, 0x03 },
    &.{ 0xc4, 0x2d, 0x08, 0x00, 0x05, 0x00, 0x05, 0x00, 0x06, 0x00, 0x06 },
    &.{ 0x14, 0x12, 0x01, 0xfd, 0x00, 0x02 },
    &.{ 0x09, 0x00 },
};

fn editFile(max_uid: u32) ![]u8 {
    const body = try heapBody(&edit_records, &.{});
    defer testing.allocator.free(body);
    var muid: [4]u8 = undefined;
    std.mem.writeInt(u32, &muid, max_uid, .big);
    return image(&.{
        .{ .tag = "MUID", .id = 0, .payload = &muid },
        .{ .tag = "vers", .id = 1, .payload = vers_21 },
        .{ .tag = "BDHb", .id = 2, .payload = body },
    }, container.reserved_defaults);
}

fn cellAt(s: *const Store, root: u32, steps: []const u32) Cell {
    var c = s.cell(root);
    for (steps) |step| c = s.run(c)[step];
    return c;
}

fn appendSteps(into: *std.ArrayList(u32), steps: []const u8) !void {
    for (steps) |step| try into.append(testing.allocator, step);
}

fn objectSteps(v: *Versions, h: outline_file.HeapEntry, chain: []const u32, into: *std.ArrayList(u32)) !outline_file.Node {
    into.clearRetainingCapacity();
    try appendSteps(into, v.outline.stepsAt(h.steps_at, h.steps_len));
    var n = v.outline.node(h.node);
    for (chain) |k| {
        const link = v.outline.wordsAt(n.kids_at + k * outline_file.link_words, outline_file.link_words);
        try appendSteps(into, v.outline.stepsAt(link[@backingInt(outline_file.Link.steps_at)], link[@backingInt(outline_file.Link.steps_len)]));
        n = v.outline.node(link[@backingInt(outline_file.Link.target)]);
    }
    return n;
}

test "an edit is a new root over shared cells, and every earlier version still emits what it did" {
    const file = try editFile(3);
    defer testing.allocator.free(file);
    var v: Versions = undefined;
    try v.of(file);
    defer v.deinit();
    const h0 = try v.heapNode(v.latest());
    const root0 = v.outline.node(h0.node);
    try testing.expectEqual(2, root0.kids_len);
    var steps: std.ArrayList(u32) = .empty;
    defer steps.deinit(testing.allocator);
    const inner = try objectSteps(&v, h0, &.{ 0, 0 }, &steps);
    try testing.expectEqual(2, inner.oid);
    try testing.expectEqual(1, inner.refs_len);
    try testing.expectEqual(@as(i32, 3), inner.bottom);
    try appendSteps(&steps, v.outline.stepsAt(inner.bounds_steps_at, inner.bounds_steps_len));
    var p: Program = .{};
    defer p.deinit();
    try p.set(steps.items, .{ .kind = .rect, .lead = 0xc4, .tag = 0x2d, .a = 0x0065_0066, .b = 0x0067_0068 });
    const built_before = v.outline.built;
    const moved = try v.apply(p.words.items, &.{});
    try testing.expect(moved.cells * @sizeOf(Cell) <= 16 * 1024);
    const before = try v.emitted(v.roots.items[0], .inflated);
    defer testing.allocator.free(before);
    const original = try v.emitted(v.roots.items[0], .stored);
    defer testing.allocator.free(original);
    try testing.expectEqualSlices(u8, file, original);
    try v.expectReparses(v.latest());
    const h1 = try v.heapNode(v.latest());
    try testing.expectEqual(3, v.outline.built - built_before);
    const moved_inner = try objectSteps(&v, h1, &.{ 0, 0 }, &steps);
    try testing.expectEqual(@as(i32, 0x65), moved_inner.top);
    try testing.expectEqual(v.outline.wordsAt(root0.kids_at + outline_file.link_words, 1)[0], v.outline.wordsAt(v.outline.node(h1.node).kids_at + outline_file.link_words, 1)[0]);
    const after = try v.emitted(v.roots.items[0], .inflated);
    defer testing.allocator.free(after);
    try testing.expectEqualSlices(u8, before, after);
}

test "a clone is a shared subtree with fresh ids written over it, and deleting it gives the file back" {
    const file = try editFile(0x7ffe);
    defer testing.allocator.free(file);
    var v: Versions = undefined;
    try v.of(file);
    defer v.deinit();
    const h = try v.heapNode(v.latest());
    var outer: std.ArrayList(u32) = .empty;
    defer outer.deinit(testing.allocator);
    _ = try objectSteps(&v, h, &.{0}, &outer);
    var inner: std.ArrayList(u32) = .empty;
    defer inner.deinit(testing.allocator);
    _ = try objectSteps(&v, h, &.{ 0, 0 }, &inner);
    const heap_steps = outer.items[0 .. outer.items.len - 1];
    const at = outer.items[outer.items.len - 1] + 1;
    var p: Program = .{};
    defer p.deinit();
    try p.share(v.latest(), outer.items, heap_steps, at);
    try p.setAnchored(&.{0}, .{ .kind = .open, .lead = 0x10, .tag = 0, .a = 0x1234, .b = 0x7fff });
    const inner_rel = inner.items[outer.items.len..];
    try p.setAnchored(&.{ inner_rel[0], 0 }, .{ .kind = .open, .lead = 0x10, .tag = 0, .a = 0x1234, .b = 0x8000 });
    try p.setAnchored(&.{ inner_rel[0], 2 }, .{ .kind = .ref, .lead = 0x14, .tag = 0x12, .a = 0x7fff });
    const cloned = try v.apply(p.words.items, &.{});
    try testing.expect(cloned.cells > 0);
    try v.expectReparses(v.latest());
    const h1 = try v.heapNode(v.latest());
    const copy = v.outline.node(v.outline.wordsAt(v.outline.node(h1.node).kids_at + outline_file.link_words, 1)[0]);
    try testing.expectEqual(0x7fff, copy.oid);
    const wide = try emit.emitAlloc(testing.allocator, &v.store, cellAt(&v.store, v.latest(), heap_steps), .inflated, &v.codec);
    defer testing.allocator.free(wide);
    const plain = try emit.emitAlloc(testing.allocator, &v.store, cellAt(&v.store, v.roots.items[0], heap_steps), .inflated, &v.codec);
    defer testing.allocator.free(plain);
    const subtree = 9 + 11 + 8 + 9 + 11 + 6 + 2 + 2;
    const widened = 4;
    try testing.expectEqual(plain.len + subtree + widened, wide.len);
    var q: Program = .{};
    defer q.deinit();
    try q.splice(heap_steps, at, 1, &.{});
    _ = try v.apply(q.words.items, &.{});
    const back = try v.emitted(v.latest(), .stored);
    defer testing.allocator.free(back);
    try testing.expectEqualSlices(u8, file, back);
}

test "an edit that would not decode back to itself is refused and the store is rolled back" {
    const file = try editFile(3);
    defer testing.allocator.free(file);
    var v: Versions = undefined;
    try v.of(file);
    defer v.deinit();
    const h = try v.heapNode(v.latest());
    var steps: std.ArrayList(u32) = .empty;
    defer steps.deinit(testing.allocator);
    _ = try objectSteps(&v, h, &.{0}, &steps);
    const mark = v.store.mark();
    const object_steps = try testing.allocator.dupe(u32, steps.items);
    defer testing.allocator.free(object_steps);
    try steps.append(testing.allocator, 0);
    var p: Program = .{};
    defer p.deinit();
    try p.set(steps.items, .{ .kind = .scalar, .lead = 0x24, .tag = 0x07, .a = 0x99 });
    try testing.expectError(error.Refused, v.editor.apply(v.latest(), p.words.items, &.{}));
    try testing.expectEqual(mark, v.store.mark());
    var q: Program = .{};
    defer q.deinit();
    try q.splice(object_steps, 0, 1, &.{});
    try testing.expectError(error.Refused, v.editor.apply(v.latest(), q.words.items, &.{}));
    var r: Program = .{};
    defer r.deinit();
    try r.splice(object_steps, 1, 0, &.{.{ .kind = .scalar, .lead = 0x09, .tag = 0x00 }});
    try testing.expectError(error.Refused, v.editor.apply(v.latest(), r.words.items, &.{}));
    var t: Program = .{};
    defer t.deinit();
    try t.set(&.{@backingInt(container.ImageChild.creator)}, .{ .kind = .int, .lead = @backingInt(store_file.Word.be32), .a = 1 });
    try testing.expectError(error.Refused, v.editor.apply(v.latest(), t.words.items, &.{}));
    try testing.expectEqual(mark, v.store.mark());
}

test "a declared section takes an edit its decoder reads back and refuses one it does not" {
    const file = try editFile(3);
    defer testing.allocator.free(file);
    var v: Versions = undefined;
    try v.of(file);
    defer v.deinit();
    var bodies: std.ArrayList(Cell) = .empty;
    defer bodies.deinit(testing.allocator);
    const muid = &[_]u32{ @backingInt(container.ImageChild.blocks), 0, @backingInt(container.BlockChild.sections), 0, @backingInt(container.SectionChild.body) };
    var blocks = v.store.elements(v.store.run(v.store.cell(v.latest()))[@backingInt(container.ImageChild.blocks)]);
    const body = v.store.run(v.store.run(blocks.next().?)[@backingInt(container.BlockChild.sections)])[0];
    const record_body = v.store.run(body)[@backingInt(container.SectionChild.body)];
    try testing.expectEqual(.record, record_body.kind);
    var steps: std.ArrayList(u32) = .empty;
    defer steps.deinit(testing.allocator);
    try steps.appendSlice(testing.allocator, muid);
    try steps.append(testing.allocator, 0);
    var p: Program = .{};
    defer p.deinit();
    try p.set(steps.items, .{ .kind = .int, .lead = @backingInt(store_file.Word.be32), .a = 9 });
    _ = try v.apply(p.words.items, &.{});
    try v.expectReparses(v.latest());
    var q: Program = .{};
    defer q.deinit();
    try q.set(steps.items, .{ .kind = .int, .lead = @backingInt(store_file.Word.u8), .a = 9 });
    try testing.expectError(error.Refused, v.editor.apply(v.latest(), q.words.items, &.{}));
}

test "a run that outgrows a chunk splits, and compaction keeps what the chosen roots emit" {
    var records: [300][]const u8 = undefined;
    for (&records) |*r| r.* = &.{ 0x24, 0x07, 0x99 };
    const body = try heapBody(&records, &.{});
    defer testing.allocator.free(body);
    const file = try image(&.{.{ .tag = "BDHb", .id = 0, .payload = body }}, container.reserved_defaults);
    defer testing.allocator.free(file);
    var v: Versions = undefined;
    try v.of(file);
    defer v.deinit();
    const heap_steps = [_]u32{ @backingInt(container.ImageChild.blocks), 0, @backingInt(container.BlockChild.sections), 0, @backingInt(container.SectionChild.body) };
    var c0: Program = .{};
    defer c0.deinit();
    try c0.share(v.latest(), &(heap_steps ++ [_]u32{ 1, 0 }), &(heap_steps ++ [_]u32{0}), 255);
    try c0.setAnchored(&.{}, .{ .kind = .scalar, .lead = 0x24, .tag = 0x09, .a = 0x55 });
    _ = try v.apply(c0.words.items, &.{});
    try v.expectReparses(v.latest());
    const heap_now = cellAt(&v.store, v.latest(), &heap_steps);
    try testing.expectEqual(301, v.store.count(heap_now));
    try testing.expectEqual(3, heap_now.b);
    try testing.expectEqual(0x55, v.store.nth(heap_now, 255).?.a);
    for (0..40) |k| {
        var p: Program = .{};
        defer p.deinit();
        const added: [8]Cell = @splat(.{ .kind = .scalar, .lead = 0x24, .tag = 0x08, .a = 0x11 });
        try p.splice(&(heap_steps ++ [_]u32{0}), @intCast(k), 0, &added);
        _ = try v.apply(p.words.items, &.{});
    }
    try v.expectReparses(v.latest());
    const first = try v.emitted(v.roots.items[0], .stored);
    defer testing.allocator.free(first);
    try testing.expectEqualSlices(u8, file, first);
    const last = try v.emitted(v.latest(), .inflated);
    defer testing.allocator.free(last);
    const grown = try emit.emitAlloc(testing.allocator, &v.store, cellAt(&v.store, v.latest(), &heap_steps), .inflated, &v.codec);
    defer testing.allocator.free(grown);
    try testing.expectEqual(body.len + (40 * 8 + 1) * 3, grown.len);
    var fresh: Store = .init(testing.allocator);
    defer fresh.deinit();
    var c: edit.Compactor = .{ .from = &v.store, .to = &fresh };
    defer c.deinit();
    const kept = try c.root(v.latest());
    const again = try emit.emitAlloc(testing.allocator, &fresh, fresh.cell(kept), .inflated, &v.codec);
    defer testing.allocator.free(again);
    try testing.expectEqualSlices(u8, last, again);
    try testing.expect(fresh.cellCount() < v.store.cellCount());
}

const summary_file = @import("summary.zig");
const Summary = summary_file.DerivedObjectSummary;

test "the object summary holds objects, parents, absolute bounds, labels and references, the same fused or walked" {
    const file = try editFile(3);
    defer testing.allocator.free(file);
    var store: Store = .init(testing.allocator);
    defer store.deinit();
    var codec: deflate.Codec = .{};
    defer codec.deinit();
    var stats: parse.Stats = .{};
    var fused: Summary = .init(testing.allocator);
    defer fused.deinit();
    const root = try parse.parse(&store, &codec, file, .{ .summary = &fused }, &stats);
    try fused.finish();
    const heap_row = 2;
    const steps = [_]u32{ @backingInt(container.ImageChild.blocks), heap_row, @backingInt(container.BlockChild.sections), 0, @backingInt(container.SectionChild.body) };
    var walked: Summary = .init(testing.allocator);
    defer walked.deinit();
    try walked.heapOf(&store, cellAt(&store, root, &steps), .block_diagram, heap_row);
    try walked.finish();
    try testing.expect(Summary.same(&fused, &walked));
    const o = fused.rows.object.slice();
    try testing.expectEqualSlices(u32, &.{ 1, 2, 3 }, o.items(.oid));
    try testing.expectEqualSlices(i32, &.{ summary_file.no_row, 0, summary_file.no_row }, o.items(.parent));
    try testing.expectEqualSlices(u32, &.{ 2, 2, 3 }, o.items(.subtree_end));
    const b = fused.rows.bounds.slice();
    try testing.expectEqualSlices(i32, &.{ 10, 11, 5 }, b.items(.abs_top));
    try testing.expectEqualSlices(i32, &.{ 20, 22, 5 }, b.items(.abs_left));
    try testing.expectEqualSlices(i32, &.{ 30, 13, 6 }, b.items(.abs_bottom));
    try testing.expectEqualSlices(i32, &.{ 40, 24, 6 }, b.items(.abs_right));
    const d = fused.rows.detail.slice();
    try testing.expectEqual(1, d.len);
    try testing.expectEqualStrings("outer", fused.strings.items[d.items(.label_at)[0]..][0..d.items(.label_len)[0]]);
    try testing.expectEqualSlices(u32, &.{ 1, 2 }, fused.rows.ref.items(.owner));
    try testing.expectEqualSlices(u32, &.{ 1, 2 }, fused.rows.ref.items(.target));
    const h = fused.rows.heap.slice();
    try testing.expectEqualSlices(u32, &.{heap_row}, h.items(.section));
    try testing.expectEqualSlices(u32, &.{3}, h.items(.objects_count));
}

const Target = struct { steps: []const u32, lead: u8, tag: u16 };

fn recordSteps(v: *Versions, root: u32, chain: []const u32, which: enum { bounds, label }) ![]u32 {
    const h = try v.heapNode(root);
    var steps: std.ArrayList(u32) = .empty;
    errdefer steps.deinit(testing.allocator);
    const n = try objectSteps(v, h, chain, &steps);
    switch (which) {
        .bounds => try appendSteps(&steps, v.outline.stepsAt(n.bounds_steps_at, n.bounds_steps_len)),
        .label => try appendSteps(&steps, v.outline.stepsAt(n.label_steps_at, n.label_steps_len)),
    }
    return steps.toOwnedSlice(testing.allocator);
}

const fuzz_seed = 0x5eed_c311;
const fuzz_edits = 3000;
const fuzz_max_bytes = 12;
const fuzz_kinds = [_]store_file.Kind{ .scalar, .counted, .rect, .real, .string, .words, .ref, .open, .int, .@"opaque", .text, .blob };

test "the heap gate refuses a record that does not decode back to itself, and every edit it lets through re-parses to its cells" {
    const file = try editFile(3);
    defer testing.allocator.free(file);
    var v: Versions = undefined;
    try v.of(file);
    defer v.deinit();
    const first = v.latest();
    const bounds_steps = try recordSteps(&v, first, &.{0}, .bounds);
    defer testing.allocator.free(bounds_steps);
    const label_steps = try recordSteps(&v, first, &.{0}, .label);
    defer testing.allocator.free(label_steps);
    const inner_bounds = try recordSteps(&v, first, &.{ 0, 0 }, .bounds);
    defer testing.allocator.free(inner_bounds);
    const bounds = cellAt(&v.store, first, bounds_steps);
    const label = cellAt(&v.store, first, label_steps);
    try testing.expectEqual(.rect, bounds.kind);
    try testing.expectEqual(.string, label.kind);

    const mark = v.store.mark();
    var control: Program = .{};
    defer control.deinit();
    try control.set(label_steps, .{ .kind = .string, .lead = label.lead, .tag = label.tag, .a = 0, .b = 3 });
    try testing.expectError(error.Refused, v.editor.apply(first, control.words.items, "a\x01b"));
    var relabelled: Program = .{};
    defer relabelled.deinit();
    try relabelled.set(bounds_steps, .{ .kind = .counted, .lead = bounds.lead, .tag = bounds.tag, .a = 0, .b = heap.rect_len });
    try testing.expectError(error.Refused, v.editor.apply(first, relabelled.words.items, "\x00\x01\x00\x02\x00\x03\x00\x04"));
    try testing.expectEqual(mark, v.store.mark());

    const targets = [_]Target{
        .{ .steps = bounds_steps, .lead = bounds.lead, .tag = bounds.tag },
        .{ .steps = label_steps, .lead = label.lead, .tag = label.tag },
        .{ .steps = inner_bounds, .lead = bounds.lead, .tag = bounds.tag },
    };
    var prng: std.Random.DefaultPrng = .init(fuzz_seed);
    const random = prng.random();
    var accepted: usize = 0;
    var refused: usize = 0;
    var bytes: [fuzz_max_bytes]u8 = undefined;
    for (0..fuzz_edits) |_| {
        const t = targets[random.uintLessThan(usize, targets.len)];
        const kind = fuzz_kinds[random.uintLessThan(usize, fuzz_kinds.len)];
        const len = random.uintAtMost(usize, fuzz_max_bytes);
        random.bytes(bytes[0..len]);
        if (random.boolean()) for (bytes[0..len]) |*byte| {
            byte.* = ' ' + random.uintLessThan(u8, '~' - ' ');
        };
        const byte_cell = store_file.storageOf(kind) == .bytes;
        var c: Cell = .{
            .kind = kind,
            .lead = if (random.uintLessThan(u8, 4) == 0) random.int(u8) else t.lead,
            .tag = if (random.uintLessThan(u8, 4) == 0) random.int(u16) else t.tag ^ (@as(u16, random.int(u1)) << @bitSizeOf(u8)),
            .a = if (byte_cell) 0 else random.int(u32),
            .b = if (byte_cell) @intCast(len) else random.int(u32),
        };
        if (!byte_cell and random.boolean()) c.b = 0;
        var p: Program = .{};
        defer p.deinit();
        try p.set(t.steps, c);
        const before = v.store.mark();
        if (v.editor.apply(v.latest(), p.words.items, bytes[0..len])) |outcome| {
            try v.roots.append(testing.allocator, outcome.root);
            try v.expectReparses(outcome.root);
            accepted += 1;
        } else |err| {
            try testing.expectEqual(error.Refused, err);
            try testing.expectEqual(before, v.store.mark());
            refused += 1;
        }
    }
    try testing.expect(accepted != 0 and refused != 0);
    const original = try v.emitted(first, .stored);
    defer testing.allocator.free(original);
    try testing.expectEqualSlices(u8, file, original);
}

test "a heap inside a nested image takes an edit its gate accepts, and the outer image round-trips around it" {
    const body = try heapBody(&edit_records, &.{});
    defer testing.allocator.free(body);
    const inner = try image(&.{.{ .tag = "BDHb", .id = 0, .payload = body }}, container.reserved_defaults);
    defer testing.allocator.free(inner);
    const outer = try image(&.{ .{ .tag = "MUID", .id = 0, .payload = "\x00\x00\x00\x03" }, .{ .tag = "VINS", .id = 1, .payload = inner, .name = "inner.vi" } }, container.reserved_defaults);
    defer testing.allocator.free(outer);
    var v: Versions = undefined;
    try v.of(outer);
    defer v.deinit();
    const nested = [_]u32{ @backingInt(container.ImageChild.blocks), 1, @backingInt(container.BlockChild.sections), 0, @backingInt(container.SectionChild.body) };
    try testing.expectEqual(.image, cellAt(&v.store, v.latest(), &nested).kind);
    const bounds = nested ++ [_]u32{ @backingInt(container.ImageChild.blocks), 0, @backingInt(container.BlockChild.sections), 0, @backingInt(container.SectionChild.body), 0, 1 };
    const old = cellAt(&v.store, v.latest(), &bounds);
    try testing.expectEqual(.rect, old.kind);
    var p: Program = .{};
    defer p.deinit();
    try p.set(&bounds, .{ .kind = .rect, .lead = old.lead, .tag = old.tag, .a = 0x0011_0022, .b = 0x0033_0044 });
    _ = try v.apply(p.words.items, &.{});
    try v.expectReparses(v.latest());
    const edited = try v.emitted(v.latest(), .stored);
    defer testing.allocator.free(edited);
    try testing.expectEqual(outer.len, edited.len);
    const at = std.mem.indexOf(u8, outer, &.{ 0x00, 0x0a, 0x00, 0x14, 0x00, 0x1e, 0x00, 0x28 }).?;
    try testing.expectEqualSlices(u8, &.{ 0x00, 0x11, 0x00, 0x22, 0x00, 0x33, 0x00, 0x44 }, edited[at..][0..heap.rect_len]);
    try testing.expectEqualSlices(u8, outer[0..at], edited[0..at]);
    try testing.expectEqualSlices(u8, outer[at + heap.rect_len ..], edited[at + heap.rect_len ..]);
    var q: Program = .{};
    defer q.deinit();
    try q.set(&(nested ++ [_]u32{@backingInt(container.ImageChild.creator)}), .{ .kind = .int, .lead = @backingInt(store_file.Word.be32), .a = 1 });
    try testing.expectError(error.Refused, v.editor.apply(v.latest(), q.words.items, &.{}));
}

test "a counted run lengthened and the last font renamed in a parsed document emit with their counts and lengths following" {
    const names = "\x00\x00\x00\x02\x05a.lib\x06bb.lib";
    const fonts = "\x00\x00\x00\x00\x00\x00\x00\x02" ++
        "\x00\x00\x00\x28\x00\x01\x02\x03\x00\x04\x00\x05\x00\x06\x00\x07" ++
        "\x00\x00\x00\x2e\x00\x08\x09\x0a\x00\x0b\x00\x0c\x00\x0d\x00\x0e" ++
        "\x05Arial\x07Courier";
    const file = try image(&.{ .{ .tag = "LIBN", .id = 0, .payload = names }, .{ .tag = "FTAB", .id = 1, .payload = fonts } }, container.reserved_defaults);
    defer testing.allocator.free(file);
    var v: Versions = undefined;
    try v.of(file);
    defer v.deinit();
    const blocks = @backingInt(container.ImageChild.blocks);
    const sections = @backingInt(container.BlockChild.sections);
    const body = @backingInt(container.SectionChild.body);
    const libraries = [_]u32{ blocks, 0, sections, 0, body };
    const font_table = [_]u32{ blocks, 1, sections, 0, body };
    try testing.expectEqual(.record, cellAt(&v.store, v.latest(), &libraries).kind);
    try testing.expectEqual(.record, cellAt(&v.store, v.latest(), &font_table).kind);
    const library_list = libraries ++ [_]u32{1};
    const font_names = font_table ++ [_]u32{5};
    var p: Program = .{};
    defer p.deinit();
    try p.splice(&library_list, 2, 0, &.{.{ .kind = .text, .lead = @backingInt(store_file.Prefix.pascal), .a = 0, .b = 9 }});
    try p.set(&(font_names ++ [_]u32{1}), .{ .kind = .text, .lead = @backingInt(store_file.Prefix.pascal), .a = 9, .b = 11 });
    _ = try v.apply(p.words.items, "ccc.lvlibCourier New");
    try v.expectReparses(v.latest());
    const out = try v.emitted(v.latest(), .stored);
    defer testing.allocator.free(out);
    var again = try parsed(out);
    defer again.deinit();
    var bodies: std.ArrayList(Cell) = .empty;
    defer bodies.deinit(testing.allocator);
    try sectionBodies(&again, &bodies);
    const libs = again.store.run(bodies.items[0]);
    try testing.expectEqual(.count, libs[0].kind);
    try testing.expectEqual(3, again.store.count(libs[1]));
    try testing.expectEqualStrings("ccc.lvlib", again.store.bytesOf(again.store.nth(libs[1], 2).?));
    const font = again.store.run(bodies.items[1]);
    try testing.expectEqualStrings("Courier New", again.store.bytesOf(again.store.nth(font[5], 1).?));
    try testing.expectEqual(names.len + 1 + "ccc.lvlib".len, std.mem.readInt(u32, out[container.header_size..][0..container.word_size], .big));
    var q: Program = .{};
    defer q.deinit();
    try q.set(&(font_names ++ [_]u32{0}), .{ .kind = .text, .lead = @backingInt(store_file.Prefix.pascal), .a = 0, .b = 9 });
    try testing.expectError(error.Refused, v.editor.apply(v.latest(), q.words.items, "Helvetica"));
}

const record_constant = record.Constant;
const layouts = @import("layouts.zig");

fn tagRow(file: []const u8, tag: *const [4]u8) !ledger.Row {
    var d = try expectRoundTrip(file);
    defer d.deinit();
    var l: ledger.Ledger = .{ .gpa = testing.allocator };
    defer l.deinit();
    var e: emit.Encoder(ledger.Ledger) = .{ .store = &d.store, .sink = &l, .mode = .inflated };
    try e.cell(d.root, 0);
    return l.rows.get(std.mem.readInt(u32, tag, .big)).?;
}

fn expectRefused(accepted: ledger.Row, refused: ledger.Row, validated: usize) !void {
    try testing.expectEqual(validated, accepted.get(.blob));
    try testing.expectEqual(0, refused.get(.blob));
    try testing.expectEqual(accepted.get(.@"opaque") + validated, refused.get(.@"opaque"));
}

fn pngChunk(out: *std.ArrayList(u8), kind: *const [4]u8, data: []const u8, crc_holds: bool) !void {
    try be32(out, @intCast(data.len));
    try out.appendSlice(testing.allocator, kind);
    try out.appendSlice(testing.allocator, data);
    var crc = std.hash.Crc32.init();
    crc.update(kind);
    crc.update(data);
    try be32(out, if (crc_holds) crc.final() else ~crc.final());
}

const gray_pixel = [_]u8{ 0, 0x80 };

fn pngSection(codec: *deflate.Codec, width: u32, crc_holds: bool) !struct { file: []u8, data_len: usize } {
    const gpa = testing.allocator;
    const h = layouts.ImageHeader;
    var header: [h.header_len]u8 = @splat(0);
    std.mem.writeInt(u32, header[h.width_at..][0..@sizeOf(u32)], width, .big);
    std.mem.writeInt(u32, header[h.height_at..][0..@sizeOf(u32)], 1, .big);
    header[h.depth_at] = @bitSizeOf(u8);
    const data = try compressed(codec, &gray_pixel);
    defer gpa.free(data);
    const stream = data[deflate.declared_len..];
    var png: std.ArrayList(u8) = .empty;
    defer png.deinit(gpa);
    try png.appendSlice(gpa, record_constant.png_signature.bytes());
    try pngChunk(&png, "IHDR", &header, true);
    try pngChunk(&png, "IDAT", stream, crc_holds);
    try pngChunk(&png, "IEND", "", true);
    return .{ .file = try image(&.{.{ .tag = "MNGI", .id = 0, .payload = png.items }}, container.reserved_defaults), .data_len = stream.len };
}

test "a chunk whose CRC does not match its type and data keeps its data opaque" {
    var codec: deflate.Codec = .{};
    defer codec.deinit();
    const good = try pngSection(&codec, 1, true);
    defer testing.allocator.free(good.file);
    const bad = try pngSection(&codec, 1, false);
    defer testing.allocator.free(bad.file);
    try expectRefused(try tagRow(good.file, "MNGI"), try tagRow(bad.file, "MNGI"), good.data_len);
}

test "image data that does not inflate to the size its header states stays opaque" {
    var codec: deflate.Codec = .{};
    defer codec.deinit();
    const good = try pngSection(&codec, 1, true);
    defer testing.allocator.free(good.file);
    const wide = try pngSection(&codec, 2, true);
    defer testing.allocator.free(wide.file);
    try expectRefused(try tagRow(good.file, "MNGI"), try tagRow(wide.file, "MNGI"), good.data_len);
}

fn rasterSection(width: u16, pixels: []const u8) ![]u8 {
    const gpa = testing.allocator;
    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(gpa);
    const dims = [_]u16{ width, 2, @bitSizeOf(u8) };
    try be32(&body, 0);
    for (dims) |v| try body.appendSlice(gpa, &std.mem.toBytes(std.mem.nativeToBig(u16, v)));
    try body.appendNTimes(gpa, 0, 12);
    try be32(&body, @intCast(pixels.len));
    try be32(&body, 0);
    for (dims) |v| try body.appendSlice(gpa, &std.mem.toBytes(std.mem.nativeToBig(u16, v)));
    try be32(&body, 0);
    try body.appendNTimes(gpa, 0, 6);
    try body.appendSlice(gpa, pixels);
    return image(&.{.{ .tag = "DSIM", .id = 0, .payload = body.items }}, container.reserved_defaults);
}

test "a raster whose byte count is not width times height times depth stays opaque" {
    const pixels = "\x01\x02\x03\x04";
    const good = try rasterSection(2, pixels);
    defer testing.allocator.free(good);
    const bad = try rasterSection(3, pixels);
    defer testing.allocator.free(bad);
    try expectRefused(try tagRow(good, "DSIM"), try tagRow(bad, "DSIM"), pixels.len);
}

fn pathLinks(comptime path: []const u8) ![]u8 {
    const vilb = std.mem.toBytes(std.mem.nativeToBig(u32, @backingInt(lw.catalogue.LinkKind.vilb)));
    const held = std.mem.toBytes(std.mem.nativeToBig(u32, path.len));
    const body = "\x00\x01LVIN\x00\x00\x00\x01" ++ "\x00\x02" ++ vilb ++ "\x00\x00\x00\x01\x02ab\x00" ++ "PTH0" ++ held ++ path ++ "\x00\x00\x00\x00" ++ "\x00\x03";
    return image(&.{ .{ .tag = "LIvi", .id = 0, .payload = body }, .{ .tag = "vers", .id = 1, .payload = vers_21 } }, container.reserved_defaults);
}

test "a path body that is not exactly its counted components stays opaque" {
    const exact = "\x00\x00\x00\x01\x01a";
    const good = try pathLinks(exact);
    defer testing.allocator.free(good);
    const bad = try pathLinks("\x00\x00\x00\x02\x01a");
    defer testing.allocator.free(bad);
    try expectRefused(try tagRow(good, "LIvi"), try tagRow(bad, "LIvi"), exact.len);
}
