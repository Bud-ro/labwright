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
