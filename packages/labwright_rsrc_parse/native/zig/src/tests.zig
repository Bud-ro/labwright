const std = @import("std");
const testing = std.testing;
const bytes = @import("bytes.zig");
const container = @import("container.zig");
const raw_inflate = @import("raw_inflate.zig");
const codec = @import("codec.zig");
const heap = @import("heap.zig");
const inflate = @import("inflate.zig");
const lw = @import("root.zig");
const t = @import("tables.zig");

const gpa = testing.allocator;

const Block = struct {
    tag: *const [4]u8,
    sections: []const []const u8,
    first_id: i32 = 0,
    last_name: ?[]const u8 = null,
    word16: u32 = 0,
};

const fixture_name = "fixture.vi";
const block_list_rel = container.info.min_block_list_rel;

fn appendBe32(list: *std.ArrayList(u8), value: usize) !void {
    var word: [4]u8 = undefined;
    std.mem.writeInt(u32, &word, @intCast(value), .big);
    try list.appendSlice(gpa, &word);
}

fn appendHeader(list: *std.ArrayList(u8), data_len: usize, info_len: usize) !void {
    try list.appendSlice(gpa, container.magic);
    try list.appendSlice(gpa, &.{ 0, 3 });
    try list.appendSlice(gpa, "LVINLBVW");
    try appendBe32(list, container.header_size + data_len);
    try appendBe32(list, info_len);
    try appendBe32(list, container.header_size);
    try appendBe32(list, data_len);
}

fn buildRsrc(blocks: []const Block) ![]u8 {
    var data: std.ArrayList(u8) = .empty;
    defer data.deinit(gpa);
    var sec_rels: std.ArrayList(usize) = .empty;
    defer sec_rels.deinit(gpa);
    var names: std.ArrayList(u8) = .empty;
    defer names.deinit(gpa);
    try names.append(gpa, fixture_name.len);
    try names.appendSlice(gpa, fixture_name);
    for (blocks) |block| {
        for (block.sections) |section| {
            while (data.items.len % 4 != 0) try data.append(gpa, 0);
            try sec_rels.append(gpa, data.items.len);
            try appendBe32(&data, section.len);
            try data.appendSlice(gpa, section);
        }
    }
    const descriptors_at = block_list_rel + container.word_size + blocks.len * container.block_entry.size;
    const name_table_at = descriptors_at + sec_rels.items.len * container.descriptor.size;

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendNTimes(gpa, 0, 2 * container.header_size + data.items.len);
    try appendBe32(&out, 0);
    try appendBe32(&out, 0);
    try appendBe32(&out, container.header_size);
    try appendBe32(&out, block_list_rel);
    try appendBe32(&out, name_table_at);
    try appendBe32(&out, blocks.len - 1);
    var desc_rel = descriptors_at - block_list_rel;
    for (blocks) |block| {
        try out.appendSlice(gpa, block.tag);
        try appendBe32(&out, block.sections.len - 1);
        try appendBe32(&out, desc_rel);
        desc_rel += block.sections.len * container.descriptor.size;
    }
    var section: usize = 0;
    for (blocks) |block| {
        for (0..block.sections.len) |index| {
            const named = index + 1 == block.sections.len and block.last_name != null;
            try appendBe32(&out, @as(u32, @bitCast(block.first_id)) + index);
            try appendBe32(&out, if (section == 0) 0 else if (named) names.items.len else container.unnamed);
            try appendBe32(&out, 0);
            try appendBe32(&out, sec_rels.items[section]);
            try appendBe32(&out, block.word16);
            if (named and section != 0) {
                try names.append(gpa, @intCast(block.last_name.?.len));
                try names.appendSlice(gpa, block.last_name.?);
            }
            section += 1;
        }
    }
    try out.appendSlice(gpa, names.items);

    var head: std.ArrayList(u8) = .empty;
    defer head.deinit(gpa);
    try appendHeader(&head, data.items.len, out.items.len - 2 * container.header_size - data.items.len);
    @memcpy(out.items[0..container.header_size], head.items);
    @memcpy(out.items[container.header_size..][0..data.items.len], data.items);
    @memcpy(out.items[container.header_size + data.items.len ..][0..container.header_size], head.items);
    return out.toOwnedSlice(gpa);
}

fn fixture() ![]u8 {
    return buildRsrc(&.{
        .{ .tag = "LVSR", .sections = &.{ &.{ 1, 2, 3, 4 }, &.{ 5, 6 } } },
        .{ .tag = "LIBN", .sections = &.{"My.lvlib"}, .first_id = 7, .last_name = "library", .word16 = 9 },
        .{ .tag = "FTAB", .sections = &.{&.{ 9, 9, 9 }} },
    });
}

fn tagWord(tag: *const [4]u8) u32 {
    return std.mem.readInt(u32, tag, .big);
}

test "a container parses into its header, blocks and sections, and re-emits itself" {
    const file = try fixture();
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    const rows = doc.tables.container;
    try testing.expectEqual(1, rows.len);
    try testing.expectEqual(3, rows.items(.format_version)[0]);
    try testing.expectEqual(tagWord("LVIN"), rows.items(.file_type)[0]);
    try testing.expectEqual(tagWord("LBVW"), rows.items(.creator)[0]);
    try testing.expectEqual(container.header_size, rows.items(.data_offset)[0]);
    try testing.expectEqual(rows.items(.info_offset)[0], rows.items(.data_offset)[0] + rows.items(.data_size)[0]);
    try testing.expectEqualStrings(fixture_name, doc.name().?);

    const blocks = doc.tables.block;
    try testing.expectEqualSlices(u32, &.{ tagWord("LVSR"), tagWord("LIBN"), tagWord("FTAB") }, blocks.items(.tag));
    try testing.expectEqualSlices(u32, &.{ 1, 0, 0 }, blocks.items(.section_count_minus1));
    try testing.expectEqualSlices(u32, &.{ 0x28, 0x28 + 40, 0x28 + 60 }, blocks.items(.desc_rel));

    const sections = doc.tables.section;
    try testing.expectEqualSlices(u32, &.{ tagWord("LVSR"), tagWord("LVSR"), tagWord("LIBN"), tagWord("FTAB") }, sections.items(.tag));
    try testing.expectEqualSlices(u32, &.{ 0, 8, 16, 28 }, sections.items(.sec_rel));
    try testing.expectEqualSlices(u32, &.{ 0, 1, 0, 0 }, sections.items(.index));
    try testing.expectEqualSlices(i32, &.{ 0, 1, 7, 0 }, sections.items(.section_id));
    try testing.expectEqualSlices(u32, &.{ 0, container.unnamed, 1 + fixture_name.len, container.unnamed }, sections.items(.name_offset));
    try testing.expectEqualSlices(u32, &.{ 0, 0, 9, 0 }, sections.items(.word16));
    const names = [_][]const u8{ fixture_name, "", "library", "" };
    for (names, 0..) |name, row| try testing.expectEqualStrings(name, doc.sectionName(@fromBackingInt(@intCast(row))));
    try testing.expectEqualStrings("My.lvlib", doc.stored(@fromBackingInt(@intCast(2))));
    try testing.expectEqualSlices(u8, &.{ 9, 9, 9 }, doc.body(@fromBackingInt(@intCast(3))));
    try testing.expectEqual(0, doc.tables.heap.len);

    const emitted = try doc.emit(gpa, &.{}, .{});
    defer gpa.free(emitted);
    try testing.expectEqualSlices(u8, file, emitted);
}

test "a name offset with no string of the file at it, or a name table placed inside the subheader, leaves no name" {
    const file = try fixture();
    defer gpa.free(file);
    var diagnostic: lw.Diagnostic = .{};
    const layout = try container.InfoLayout.parse(file, &diagnostic);
    const info_at = bytes.be32(file, container.header.info_offset);
    const descriptors = info_at + layout.descriptorsAt();
    bytes.putBe32(file, descriptors + container.descriptor.name_offset, @intCast(layout.names().len));
    bytes.putBe32(file, descriptors + container.descriptor.size + container.descriptor.name_offset, @intCast(layout.names().len - 1));
    file[file.len - 1] = 1;
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    try testing.expectEqualSlices(u32, &.{ 0, 0, "library".len, 0 }, doc.tables.section.items(.name_len));
    try testing.expectEqualStrings(fixture_name, doc.name().?);

    bytes.putBe32(file, info_at + container.info.name_table_rel, container.info.min_block_list_rel - 1);
    const unplaced = try lw.Doc.parse(gpa, file, .{});
    defer unplaced.deinit(gpa);
    try testing.expectEqualSlices(u32, &.{ 0, 0, 0, 0 }, unplaced.tables.section.items(.name_len));
    try testing.expectEqual(null, unplaced.name());
}

test "a file that is not a container is refused with what is wrong" {
    var diagnostic: lw.Diagnostic = .{};
    try testing.expectError(error.TooSmall, lw.Doc.parse(gpa, &@as([10]u8, @splat(0)), .{}));
    try testing.expectError(error.BadMagic, lw.Doc.parse(gpa, &@as([64]u8, @splat(0)), .{}));

    const file = try fixture();
    defer gpa.free(file);
    const info_offset = bytes.be32(file, container.header.info_offset);

    const far = try gpa.dupe(u8, file);
    defer gpa.free(far);
    bytes.putBe32(far, container.header.info_offset, @intCast(file.len));
    try testing.expectError(error.InfoOffsetOutOfRange, lw.Doc.parse(gpa, far, .{ .diagnostic = &diagnostic }));
    try testing.expectEqual(file.len, diagnostic.detail);

    const counted = try gpa.dupe(u8, file);
    defer gpa.free(counted);
    bytes.putBe32(counted, info_offset + block_list_rel, container.max_block_count + 1);
    try testing.expectError(error.ImplausibleBlockCount, lw.Doc.parse(gpa, counted, .{ .diagnostic = &diagnostic }));
    try testing.expectEqual(container.max_block_count + 1, diagnostic.detail);

    const listed = try gpa.dupe(u8, file);
    defer gpa.free(listed);
    bytes.putBe32(listed, info_offset + container.info.block_list_rel, @intCast(file.len));
    try testing.expectError(error.TruncatedWord, lw.Doc.parse(gpa, listed, .{}));

    const swapped = try gpa.dupe(u8, file);
    defer gpa.free(swapped);
    bytes.putBe32(swapped, container.header.info_offset, 8);
    try testing.expectError(error.TruncatedWord, lw.Doc.parse(gpa, swapped, .{}));
    try testing.expectError(error.RegionOrder, container.InfoLayout.parse(swapped, &diagnostic));
    try testing.expectError(error.TooSmall, container.InfoLayout.parse(file[0..10], &diagnostic));

    const unstamped = try gpa.dupe(u8, file);
    defer gpa.free(unstamped);
    unstamped[info_offset] = 0;
    try testing.expectError(error.BadMagic, container.InfoLayout.parse(unstamped, &diagnostic));
    bytes.putBe32(unstamped, info_offset + container.info.block_list_rel, 0x99999);
    try testing.expectError(error.ImplausibleBlockListRel, container.InfoLayout.parse(unstamped, &diagnostic));
    try testing.expectEqual(0x99999, diagnostic.detail);
}

test "an edit moves the sections after it and rebinds their descriptors" {
    const file = try fixture();
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);

    const grown = try doc.emit(gpa, &.{.{ .sec_rel = 0, .payload = &@as([8]u8, @splat(7)) }}, .{ .realign = false });
    defer gpa.free(grown);
    const moved = try lw.Doc.parse(gpa, grown, .{});
    defer moved.deinit(gpa);
    try testing.expectEqualSlices(u32, &.{ 0, 12, 20, 32 }, moved.tables.section.items(.sec_rel));
    try testing.expectEqualSlices(u8, &@as([8]u8, @splat(7)), moved.stored(@fromBackingInt(@intCast(0))));
    try testing.expectEqualSlices(u8, &.{ 5, 6 }, moved.stored(@fromBackingInt(@intCast(1))));
    try testing.expectEqualStrings("My.lvlib", moved.stored(@fromBackingInt(@intCast(2))));
    try testing.expectEqualSlices(u8, &.{ 9, 9, 9 }, moved.stored(@fromBackingInt(@intCast(3))));
    try testing.expectEqualSlices(u32, doc.tables.section.items(.tag), moved.tables.section.items(.tag));
    try testing.expectEqualSlices(u32, doc.tables.section.items(.index), moved.tables.section.items(.index));
    try testing.expectEqual(doc.tables.container.items(.data_size)[0] + 4, moved.tables.container.items(.data_size)[0]);
    try testing.expectEqual(doc.tables.container.items(.info_offset)[0] + 4, moved.tables.container.items(.info_offset)[0]);
    try testing.expectEqualSlices(u32, doc.tables.section.items(.name_offset), moved.tables.section.items(.name_offset));
    try testing.expectEqualStrings("library", moved.sectionName(@fromBackingInt(@intCast(2))));

    const shrunk = try doc.emit(gpa, &.{.{ .sec_rel = 0, .payload = &.{7} }}, .{});
    defer gpa.free(shrunk);
    const realigned = try lw.Doc.parse(gpa, shrunk, .{});
    defer realigned.deinit(gpa);
    try testing.expectEqualSlices(u32, &.{ 0, 8, 16, 28 }, realigned.tables.section.items(.sec_rel));
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 1, 7, 0, 0, 0 }, shrunk[container.header_size..][0..8]);

    const same = try doc.emit(gpa, &.{.{ .sec_rel = 0, .payload = &.{ 1, 2, 3, 4 } }}, .{});
    defer gpa.free(same);
    try testing.expectEqualSlices(u8, file, same);
}

test "an edit that names no section, or one twice, is refused" {
    const file = try fixture();
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    var diagnostic: lw.Diagnostic = .{};
    try testing.expectError(error.NoSectionToEdit, doc.emit(gpa, &.{.{ .sec_rel = 4, .payload = &.{9} }}, .{ .diagnostic = &diagnostic }));
    try testing.expectEqual(4, diagnostic.detail);
    const twice = [_]lw.Edit{ .{ .sec_rel = 8, .payload = &.{9} }, .{ .sec_rel = 8, .payload = &.{8} } };
    try testing.expectError(error.DuplicateEdit, doc.emit(gpa, &twice, .{ .diagnostic = &diagnostic }));
    try testing.expectEqual(8, diagnostic.detail);
}

test "edits that outgrow the offsets of a container are refused" {
    const file = try fixture();
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    const unread: [*]const u8 = file.ptr;
    const huge = unread[0 .. container.max_file_len / 2];
    const edits = [_]lw.Edit{ .{ .sec_rel = 0, .payload = huge }, .{ .sec_rel = 8, .payload = huge }, .{ .sec_rel = 16, .payload = huge } };
    try testing.expectError(error.TooLarge, doc.emit(gpa, &edits, .{}));
    try testing.expectError(error.TooLarge, doc.emit(gpa, &.{.{ .sec_rel = 0, .payload = unread[0 .. container.max_file_len + 1] }}, .{}));
}

test "a section cannot move when the descriptors do not run from the block list to the name table" {
    const whole = try fixture();
    defer gpa.free(whole);
    const info_at = bytes.be32(whole, container.header.info_offset);
    const entries = info_at + block_list_rel + container.word_size;
    var diagnostic: lw.Diagnostic = .{};
    const names_at = (try container.InfoLayout.parse(whole, &diagnostic)).name_table_at;
    const Damage = struct { at: usize, value: u32 };
    const damages = [_]Damage{
        .{ .at = info_at + container.info.name_table_rel, .value = @intCast(names_at + 1) },
        .{ .at = entries + container.block_entry.size + container.block_entry.desc_rel, .value = 0x28 + 60 },
        .{ .at = entries + 2 * container.block_entry.size + container.block_entry.section_count_minus1, .value = 1 },
    };
    for (damages) |damage| {
        const file = try gpa.dupe(u8, whole);
        defer gpa.free(file);
        bytes.putBe32(file, damage.at, damage.value);
        try testing.expectEqual(0, (try container.InfoLayout.parse(file, &diagnostic)).descriptor_count);
        const doc = try lw.Doc.parse(gpa, file, .{});
        defer doc.deinit(gpa);
        const unchanged = try doc.emit(gpa, &.{}, .{});
        defer gpa.free(unchanged);
        try testing.expectEqualSlices(u8, file, unchanged);
        try testing.expectError(error.UnaccountedMove, doc.emit(gpa, &.{.{ .sec_rel = 0, .payload = &@as([8]u8, @splat(7)) }}, .{ .realign = false }));
    }
    const short = try gpa.dupe(u8, whole);
    defer gpa.free(short);
    bytes.putBe32(short, entries - container.word_size, 3);
    try testing.expectEqual(0, (try container.InfoLayout.parse(short, &diagnostic)).descriptor_count);
    bytes.putBe32(short, entries - container.word_size, @intCast(whole.len));
    try testing.expectError(error.BlockEntriesOutOfRange, container.InfoLayout.parse(short, &diagnostic));
}

test "a compressed section inflates into the arena and an edit deflates back into an envelope" {
    var body: [2000]u8 = undefined;
    for (&body, 0..) |*byte, i| byte.* = @truncate(i * 7 % 251);
    var envelope: std.Io.Writer.Allocating = .init(gpa);
    defer envelope.deinit();
    try inflate.deflate(gpa, &envelope, &body);
    const corrupt = [_]u8{ 0, 0, 0, 99, 0x78, 0x9c, 1, 2, 3, 4 };
    const file = try buildRsrc(&.{
        .{ .tag = "BDEx", .sections = &.{ envelope.written(), &corrupt } },
        .{ .tag = "CONP", .sections = &.{&.{ 1, 2, 3, 4, 5 }} },
    });
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 1, 0, 0 }, doc.tables.section.items(.compressed));
    try testing.expectEqualSlices(u8, &body, doc.body(@fromBackingInt(@intCast(0))));
    try testing.expectEqualSlices(u8, &body, doc.tables.inflated);
    try testing.expectEqualSlices(u8, &corrupt, doc.body(@fromBackingInt(@intCast(1))));

    const misdeclared = try gpa.dupe(u8, envelope.written());
    defer gpa.free(misdeclared);
    bytes.putBe32(misdeclared, 0, body.len - 1);
    const unopened = try buildRsrc(&.{.{ .tag = "BDEx", .sections = &.{misdeclared} }});
    defer gpa.free(unopened);
    const stored = try lw.Doc.parse(gpa, unopened, .{});
    defer stored.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{0}, stored.tables.section.items(.compressed));
    try testing.expectEqualSlices(u8, misdeclared, stored.body(@fromBackingInt(@intCast(0))));
    try testing.expectEqualSlices(u8, misdeclared, stored.stored(@fromBackingInt(@intCast(0))));
    try testing.expectEqual(0, stored.tables.inflated.len);

    var edited = body;
    edited[0] ^= 0xff;
    const emitted = try doc.emit(gpa, &.{.{ .sec_rel = 0, .payload = &edited, .deflate = true }}, .{});
    defer gpa.free(emitted);
    const again = try lw.Doc.parse(gpa, emitted, .{});
    defer again.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 1, 0, 0 }, again.tables.section.items(.compressed));
    try testing.expectEqualSlices(u8, &edited, again.body(@fromBackingInt(@intCast(0))));
    try testing.expectEqualSlices(u8, &corrupt, again.body(@fromBackingInt(@intCast(1))));
}

const Records = struct {
    list: std.ArrayList(u8) = .empty,

    fn deinit(r: *Records) void {
        r.list.deinit(gpa);
    }

    fn add(r: *Records, raw: []const u8) !void {
        try r.list.appendSlice(gpa, raw);
    }

    fn open(r: *Records, class: u16, oid: u16) !void {
        try r.add(&.{ 0x10, heap.GroupTag.entry.byte(), 0x02, 0xfe, @intCast(class >> 8), @truncate(class), 0xfd, @intCast(oid >> 8), @truncate(oid) });
    }

    fn close(r: *Records) !void {
        try r.add(&.{ heap.lead.close_first, heap.GroupTag.entry.byte() });
    }

    fn group(r: *Records, tag: u8) !void {
        try r.add(&.{ heap.lead.open_first, tag, 0, heap.type_tag.short });
    }

    fn record(r: *Records, opcode: heap.Opcode, payload: []const u8) !void {
        try r.add(&.{ heap.lead.record, @backingInt(opcode), @intCast(payload.len) });
        try r.add(payload);
    }

    fn bounds(r: *Records, top: i16, left: i16, bottom: i16, right: i16) !void {
        var payload: [8]u8 = undefined;
        for ([_]i16{ top, left, bottom, right }, 0..) |edge, i| std.mem.writeInt(i16, payload[2 * i ..][0..2], edge, .big);
        try r.record(.bounds, &payload);
    }

    fn childRef(r: *Records, oid: u16) !void {
        try r.add(&.{ heap.lead.ref, 0x19, 0x01, heap.type_tag.oid, @intCast(oid >> 8), @truncate(oid) });
    }

    fn attr8(r: *Records, raw: u16, value: u8) !void {
        try r.add(&.{ 0x24 | @as(u8, @intCast(raw >> 8)), @truncate(raw), value });
    }

    fn attr16(r: *Records, raw: u16, value: u16) !void {
        try r.add(&.{ 0x44 | @as(u8, @intCast(raw >> 8)), @truncate(raw), @intCast(value >> 8), @truncate(value) });
    }

    fn attr32(r: *Records, raw: u16, value: u32) !void {
        var word: [4]u8 = undefined;
        std.mem.writeInt(u32, &word, value, .big);
        try r.add(&.{ 0x84 | @as(u8, @intCast(raw >> 8)), @truncate(raw) });
        try r.add(&word);
    }

    fn body(r: *Records) ![]u8 {
        const out = try gpa.alloc(u8, heap.first_record + r.list.items.len);
        std.mem.writeInt(u32, out[0..4], @intCast(r.list.items.len), .big);
        @memcpy(out[heap.first_record..], r.list.items);
        return out;
    }
};

fn parseHeap(kind: *const [4]u8, body: []const u8) !lw.Doc {
    return parseHeapWith(kind, body, .{});
}

fn parseHeapWith(kind: *const [4]u8, body: []const u8, options: lw.ParseOptions) !lw.Doc {
    const section = [_]lw.LooseSection{.{
        .tag = tagWord(kind),
        .index = 0,
        .sec_rel = 0,
        .stored_at = 0,
        .stored_len = @intCast(body.len),
        .body_at = 0,
        .body_len = @intCast(body.len),
        .compressed = 0,
    }};
    return lw.Doc.fromSections(gpa, body, &.{}, &section, options);
}

test "a block diagram heap walks into objects, bounds, labels and grouped references" {
    var r: Records = .{};
    defer r.deinit();
    try r.open(0x00a8, 1);
    try r.bounds(10, 20, 110, 220);
    try r.childRef(3);
    try r.open(heap.BdClass.primitive.code(), 2);
    try r.bounds(5, 6, 25, 46);
    try r.attr16(heap.RawId.prim_res_id.raw(), 0x1234);
    try r.attr8(heap.RawId.type_desc_index.raw(), 7);
    try r.childRef(9);
    try r.open(heap.BdClass.text_label.code(), 3);
    try r.record(.caption, "line\r\nnext\rlast");
    try r.attr32(heap.RawId.cosm_color_b.raw(), 0x00800020);
    try r.close();
    try r.close();
    try r.record(.size, &@as([8]u8, @splat(0)));
    try r.childRef(2);
    try r.attr32(heap.RawId.background_color.raw(), 0x00112233);
    try r.attr32(heap.RawId.fg_color.raw(), 0x01000000);
    try r.close();
    const body = try r.body();
    defer gpa.free(body);
    const doc = try parseHeap("BDHb", body);
    defer doc.deinit(gpa);

    const heaps = doc.tables.heap;
    try testing.expectEqual(1, heaps.len);
    try testing.expectEqual(t.HeapKind.block_diagram, heaps.items(.kind)[0]);
    try testing.expectEqual(3, heaps.items(.objects_count)[0]);
    const o = doc.tables.object;
    try testing.expectEqualSlices(u32, &.{ 1, 2, 3 }, o.items(.oid));
    try testing.expectEqualSlices(u16, &.{ 0x00a8, heap.BdClass.primitive.code(), heap.BdClass.text_label.code() }, o.items(.class_code));
    try testing.expectEqualSlices(t.OptionalObjectId, &.{ .none, @fromBackingInt(@intCast(0)), @fromBackingInt(@intCast(1)) }, o.items(.parent));
    try testing.expectEqualSlices(i32, &.{ -1, 0, -1 }, o.items(.payload));
    const placed = doc.tables.object_bounds;
    try testing.expectEqualSlices(t.OptionalObjectBoundsId, &.{ @fromBackingInt(@intCast(0)), @fromBackingInt(@intCast(1)), .none }, o.items(.bounds));
    try testing.expectEqualSlices(i32, &.{ 10, 15 }, placed.items(.abs_bounds_top));
    try testing.expectEqualSlices(i32, &.{ 20, 26 }, placed.items(.abs_bounds_left));
    try testing.expectEqualSlices(i32, &.{ 110, 35 }, placed.items(.abs_bounds_bottom));
    try testing.expectEqualSlices(i32, &.{ 220, 66 }, placed.items(.abs_bounds_right));
    try testing.expectEqual(heap.first_record, o.items(.offset)[0]);
    try testing.expectEqual(body.len, o.items(.end)[0]);
    try testing.expectEqual(1, o.items(.term_count)[0]);
    const colors = doc.tables.object_color;
    try testing.expectEqualSlices(t.OptionalObjectColorId, &.{ @fromBackingInt(@intCast(0)), .none, .none }, o.items(.color));
    try testing.expectEqual(0x112233, colors.items(.bg_rgb)[0]);
    try testing.expect(colors.items(.present)[0].bg_rgb and !colors.items(.present)[0].fg_rgb);
    try testing.expectEqual(7, o.items(.type_desc_idx)[1]);
    try testing.expectEqual(0x1234, doc.tables.bd_primitive.items(.prim_res_id)[0]);
    const details = doc.tables.object_detail;
    try testing.expectEqualSlices(t.OptionalObjectDetailId, &.{ .none, .none, @fromBackingInt(@intCast(0)) }, o.items(.detail));
    try testing.expectEqualStrings("line\nnext\nlast", doc.text(details.items(.label_at)[0], details.items(.label_len)[0]));
    try testing.expectEqual(0x00800020, details.items(.label_mode_word)[0]);

    try testing.expectEqualSlices(u32, &.{ 2, 3, 3 }, o.items(.refs_end));
    const refs = doc.tables.ref;
    try testing.expectEqualSlices(t.ObjectId, &.{ @fromBackingInt(@intCast(0)), @fromBackingInt(@intCast(0)), @fromBackingInt(@intCast(1)) }, refs.items(.owner));
    try testing.expectEqualSlices(u32, &.{ 3, 2, 9 }, refs.items(.target));
    try testing.expectEqualSlices(u16, &.{ 0x019, 0x019, 0x019 }, refs.items(.kind));
}

test "font runs, selector ranges and string pools are captured for their owner" {
    var r: Records = .{};
    defer r.deinit();
    try r.open(heap.BdClass.case_structure.code(), 1);
    try r.attr8(heap.RawId.d_idx.raw(), 2);
    try r.add(&.{ 0x26, @truncate(heap.RawId.select_default_case.raw()), 1 });
    try r.group(heap.GroupTag.selector_range_list.byte());
    try r.group(heap.GroupTag.entry.byte());
    try r.attr8(heap.SelectorRangeField.low.raw(), 0xfe);
    try r.attr16(heap.SelectorRangeField.high.raw(), 300);
    try r.attr8(heap.SelectorRangeField.low_bound.raw(), 1);
    try r.attr8(heap.SelectorRangeField.high_bound.raw(), 1);
    try r.attr8(heap.SelectorRangeField.frame.raw(), 1);
    try r.close();
    try r.close();
    try r.group(heap.GroupTag.selector_string_pool.byte());
    try r.record(@fromBackingInt(@intCast(0x00)), "alpha");
    try r.attr16(0x000, 0x0062);
    try r.close();
    try r.group(heap.GroupTag.font_run_list.byte());
    try r.group(heap.GroupTag.entry.byte());
    try r.attr8(heap.FontRunField.start.raw(), 4);
    try r.attr8(heap.FontRunField.font_id.raw(), 2);
    try r.close();
    try r.close();
    try r.group(heap.GroupTag.font_run_list.byte());
    try r.close();
    try r.close();
    const body = try r.body();
    defer gpa.free(body);
    const doc = try parseHeap("BDHb", body);
    defer doc.deinit(gpa);

    const frames = doc.tables.bd_frames;
    try testing.expectEqual(1, frames.len);
    try testing.expectEqual(2, frames.items(.d_idx)[0]);
    try testing.expectEqual(1, frames.items(.default_frame)[0]);
    try testing.expectEqual(1, frames.items(.selector_ranges_count)[0]);
    const ranges = doc.tables.selector_range;
    try testing.expectEqual(-2, ranges.items(.low)[0]);
    try testing.expectEqual(300, ranges.items(.high)[0]);
    try testing.expectEqual(1, ranges.items(.frame)[0]);
    try testing.expectEqual(2, frames.items(.selector_strings_count)[0]);
    const pool = doc.tables.selector_string;
    try testing.expectEqualStrings("alpha", doc.text(pool.items(.text_at)[0], pool.items(.text_len)[0]));
    try testing.expectEqualStrings("b", doc.text(pool.items(.text_at)[1], pool.items(.text_len)[1]));
    try testing.expectEqual(1, doc.tables.object_detail.items(.text_runs_count)[0]);
    try testing.expectEqualSlices(u32, &.{4}, doc.tables.text_run.items(.start));
    try testing.expectEqualSlices(u32, &.{2}, doc.tables.text_run.items(.font_id));
}

test "a front panel heap reads items, help text, numeric ranges and plots" {
    var r: Records = .{};
    defer r.deinit();
    try r.open(heap.FpClass.enum_ring.code(), 1);
    try r.record(.string_table, &.{ 3, 'O', 'n', 'e', 0, 3, 'T', 'w', 'o' });
    try r.record(.description, "  help me \n");
    try r.record(.format_string, "%5.2d");
    try r.add(&.{ heap.lead.counted_wide, @truncate(heap.RawId.std_num_min.raw()), 8, 0x40, 0x09, 0x21, 0xfb, 0x54, 0x44, 0x2d, 0x18 });
    try r.close();
    try r.open(heap.FpClass.graph.code(), 2);
    try r.record(.plot_name, "Plot 0");
    try r.attr32(heap.RawId.plot_color.raw(), 0x00ff0000);
    try r.record(.plot_name, "Plot 1");
    try r.close();
    try r.open(heap.FpClass.dco.code(), 3);
    try r.attr8(heap.RawId.con_num.raw(), 5);
    try r.attr32(heap.RawId.short_text.raw(), 0x41424344);
    try r.attr8(heap.RawId.format_style.raw(), '%');
    try r.close();
    const body = try r.body();
    defer gpa.free(body);
    const doc = try parseHeap("FPHb", body);
    defer doc.deinit(gpa);

    const o = doc.tables.object;
    try testing.expectEqual(t.HeapKind.front_panel, doc.tables.heap.items(.kind)[0]);
    const details = doc.tables.object_detail;
    try testing.expectEqualSlices(t.OptionalObjectDetailId, &.{ @fromBackingInt(@intCast(0)), .none, @fromBackingInt(@intCast(1)) }, o.items(.detail));
    try testing.expectEqual(2, details.items(.items_count)[0]);
    const items = doc.tables.item;
    try testing.expectEqualStrings("One", doc.text(items.items(.text_at)[0], items.items(.text_len)[0]));
    try testing.expectEqualStrings("Two", doc.text(items.items(.text_at)[1], items.items(.text_len)[1]));
    try testing.expectEqualStrings("help me", doc.text(details.items(.help_text_at)[0], details.items(.help_text_len)[0]));
    try testing.expectEqual(t.TypeEvidence{ .enum_ring = true, .numeric = true, .integer_format = true }, o.items(.type_evidence)[0]);
    const range = doc.tables.fp_numeric_range;
    try testing.expect(range.items(.present)[0].min and !range.items(.present)[0].max);
    try testing.expectEqual(std.math.pi, range.items(.min)[0]);
    const graph = doc.tables.fp_graph;
    try testing.expectEqual(2, graph.items(.plot_names_count)[0]);
    try testing.expectEqual(1, graph.items(.plot_colors_count)[0]);
    const names = doc.tables.plot_name;
    try testing.expectEqualStrings("Plot 1", doc.text(names.items(.text_at)[1], names.items(.text_len)[1]));
    try testing.expectEqualSlices(u32, &.{0xff0000}, doc.tables.plot_color.items(.rgb));
    try testing.expectEqual(5, details.items(.con_num)[1]);
    try testing.expectEqualStrings("ABCD", doc.text(details.items(.label_at)[1], details.items(.label_len)[1]));
    try testing.expect(details.items(.present)[1].label and !details.items(.present)[1].label_record);
    try testing.expectEqualStrings("%", doc.text(details.items(.display_format_at)[1], details.items(.display_format_len)[1]));
}

test "a diagram heap reads wide ids, an array index, a signal, terminals, a frame colour and a foreign call" {
    var r: Records = .{};
    defer r.deinit();
    try r.add(&.{ heap.lead.open_first, heap.GroupTag.entry.byte(), heap.header.item_count, heap.type_tag.long, 0, @truncate(heap.BdClass.array.code()), heap.type_tag.oid, heap.wide_bit, 0, 0x00, 0x01, 0x86, 0xa0 });
    try r.add(&.{ heap.lead.ref, 0x19, heap.reference.item_count, heap.type_tag.oid, heap.wide_bit, 0, 0x00, 0x01, 0x86, 0xa1 });
    try r.group(heap.GroupTag.array_index.byte());
    try r.attr8(heap.RawId.array_elem_value.raw(), 7);
    try r.close();
    try r.attr8(heap.RawId.array_elem_value.raw(), 9);
    try r.close();
    try r.open(heap.BdClass.signal.code(), 2);
    try r.attr16(heap.RawId.last_signal_kind.raw(), 0x1234);
    try r.add(&.{ heap.lead.counted, @truncate(heap.RawId.compressed_wire_table.raw()), 3, 0xaa, 0xbb, 0xcc });
    try r.add(&.{ heap.lead.counted, @truncate(heap.RawId.term_bounds.raw()), heap.rect_payload_len, 0xff, 0xfe, 0, 3, 0, 14, 0, 19 });
    try r.attr16(heap.RawId.term_bmps.raw(), 0x0102);
    try r.close();
    try r.open(heap.BdClass.case_structure.code(), 3);
    try r.attr32(heap.RawId.struct_color.raw(), 0x00a1b2c3);
    try r.add(&.{ heap.lead.record, @backingInt(heap.Opcode.caption), heap.escaped_len, 0, 4, 'w', 'i', 'd', 'e' });
    try r.close();
    try r.open(heap.BdClass.call_library.code(), 4);
    try r.record(.path, heap.path_magic ++ [_]u8{ 0, 0, 0, 0, 0, 0, 0, 2, 3, 'l', 'i', 'b', 5, 'a', '.', 'd', 'l', 'l' });
    try r.record(.symbol_name, "entry");
    try r.close();
    const body = try r.body();
    defer gpa.free(body);
    const doc = try parseHeap("BDHb", body);
    defer doc.deinit(gpa);

    const o = doc.tables.object;
    try testing.expectEqualSlices(u32, &.{ 100000, 2, 3, 4 }, o.items(.oid));
    try testing.expectEqualSlices(u32, &.{100001}, doc.tables.ref.items(.target));
    const details = doc.tables.object_detail;
    try testing.expectEqualSlices(t.OptionalObjectDetailId, &.{ @fromBackingInt(@intCast(0)), @fromBackingInt(@intCast(1)), @fromBackingInt(@intCast(2)), .none }, o.items(.detail));
    try testing.expect(details.items(.present)[0].array_index);
    try testing.expectEqual(7, details.items(.array_index)[0]);

    const signal = doc.tables.bd_signal;
    try testing.expectEqual(0x1234, signal.items(.last_signal_kind)[0]);
    try testing.expectEqualSlices(u8, &.{ 0xaa, 0xbb, 0xcc }, doc.heapBody(@fromBackingInt(@intCast(0)))[signal.items(.wire_table_at)[0]..][0..signal.items(.wire_table_len)[0]]);
    try testing.expect(o.items(.present)[1].term_bounds and details.items(.present)[1].term_bmp);
    try testing.expectEqual(-2, o.items(.term_bounds_top)[1]);
    try testing.expectEqual(3, o.items(.term_bounds_left)[1]);
    try testing.expectEqual(14, o.items(.term_bounds_bottom)[1]);
    try testing.expectEqual(19, o.items(.term_bounds_right)[1]);
    try testing.expectEqual(0x0102, details.items(.term_bmp)[1]);

    try testing.expectEqual(0xa1b2c3, doc.tables.object_color.items(.chrome_rgb)[0]);
    try testing.expectEqualStrings("wide", doc.text(details.items(.label_at)[2], details.items(.label_len)[2]));
    try testing.expectEqual(heap.escaped_header_len + 4, details.items(.label_length)[2]);
    try testing.expectEqualStrings("wide", body[details.items(.label_offset)[2] + heap.escaped_header_len ..][0..4]);

    const call = doc.tables.bd_foreign_call;
    try testing.expectEqualStrings("lib/a.dll", doc.text(call.items(.library_path_at)[0], call.items(.library_path_len)[0]));
    try testing.expectEqualStrings("entry", doc.text(call.items(.entry_point_at)[0], call.items(.entry_point_len)[0]));
    try testing.expect(o.items(.type_evidence)[3].path and o.items(.type_evidence)[3].cln_node);
}

test "a constant keeps the flat bytes and the text of its value" {
    var r: Records = .{};
    defer r.deinit();
    try r.open(heap.BdClass.constant.code(), 1);
    try r.add(&.{ heap.lead.counted_wide, @truncate(heap.RawId.const_value.raw()), 9, 0, 0, 0, 5, 'h', 'e', 'l', 'l', 'o' });
    try r.close();
    try r.open(heap.BdClass.constant.code(), 2);
    try r.add(&.{ 0x46, @truncate(heap.RawId.const_value.raw()), 0x12, 0x34 });
    try r.close();
    const body = try r.body();
    defer gpa.free(body);
    const doc = try parseHeap("BDHb", body);
    defer doc.deinit(gpa);
    const constant = doc.tables.bd_constant;
    try testing.expectEqualSlices(u8, &.{ 0, 1 }, constant.items(.scalar));
    try testing.expectEqualStrings("hello", doc.text(constant.items(.text_at)[0], constant.items(.text_len)[0]));
    try testing.expectEqual(9, constant.items(.raw_len)[0]);
    try testing.expect(constant.items(.present)[1].raw and !constant.items(.present)[1].text);
    try testing.expectEqualSlices(u8, &.{ 0x12, 0x34 }, body[constant.items(.raw_at)[1]..][0..constant.items(.raw_len)[1]]);
}

test "a format string is a number, an integer by its conversion character" {
    const integer: t.TypeEvidence = .{ .numeric = true, .integer_format = true };
    const float: t.TypeEvidence = .{ .numeric = true };
    try testing.expectEqual(integer, heap.formatEvidence("%d"));
    try testing.expectEqual(integer, heap.formatEvidence("%x"));
    try testing.expectEqual(integer, heap.formatEvidence("%#04X"));
    try testing.expectEqual(float, heap.formatEvidence("%.3f"));
    try testing.expectEqual(float, heap.formatEvidence("%e"));
    try testing.expectEqual(float, heap.formatEvidence("abc"));
    try testing.expectEqual(float, heap.formatEvidence(""));
}

test "every record family is sized and an unknown lead stops the walk" {
    try testing.expectEqual(9, heap.recordLen(&.{ 0x10, 0x19, 0x02, 0xfe, 0, 0x2f, 0xfd, 0, 1 }, 0));
    try testing.expectEqual(13, heap.recordLen(&.{ 0x10, 0x19, 0x02, 0xfe, 0, 0x2f, 0xfd, 0x80, 0, 0, 0, 0, 1 }, 0));
    try testing.expectEqual(6, heap.recordLen(&.{ 0x10, 0x25, 1, 0xfb, 0, 1 }, 0));
    try testing.expectEqual(2, heap.recordLen(&.{ 0x08, 0x19 }, 0));
    try testing.expectEqual(5, heap.recordLen(&.{ 0xc4, 0x22, 2, 'a', 'b' }, 0));
    try testing.expectEqual(5 + 0x0102, heap.recordLen(&.{ 0xc4, 0x22, 0xff, 1, 2 }, 0));
    try testing.expectEqual(6, heap.recordLen(&.{ 0x14, 0x19, 1, 0xfd, 0, 1 }, 0));
    try testing.expectEqual(10, heap.recordLen(&.{ 0x14, 0x19, 1, 0xfd, 0x80, 0, 0, 0, 0, 1 }, 0));
    try testing.expectEqual(null, heap.recordLen(&.{ 0x14, 0x19, 2, 0xfd, 0, 1 }, 0));
    try testing.expectEqual(3, heap.recordLen(&.{ 0x24, 1, 2 }, 0));
    try testing.expectEqual(6, heap.recordLen(&.{ 0x85, 1, 2, 3, 4, 5 }, 0));
    try testing.expectEqual(2, heap.recordLen(&.{ 0xe4, 1 }, 0));
    try testing.expectEqual(7, heap.recordLen(&.{ 0x02, 0xfe }, 0));
    try testing.expectEqual(null, heap.recordLen(&.{ 0x02, 0x00 }, 0));
    try testing.expectEqual(null, heap.recordLen(&.{ 0x34, 0 }, 0));
    try testing.expectEqual(null, heap.recordLen(&.{0xc4}, 0));
    try testing.expectEqual(null, heap.recordLen(&.{}, 0));
    try testing.expectEqual(9, heap.recordLen(&.{ 0x10, 0x18, 0x02, 0xfe, 0, 0, 0, 0, 0 }, 0));
    try testing.expectEqual(10, heap.recordLen(&.{ 0x10, 0x19, 1, 0xfd, 0x80, 0, 0, 1, 0x36, 0xde }, 0));
    try testing.expectEqual(4, heap.recordLen(&.{ 0x45, 0xe7, 2, 8 }, 0));
    try testing.expectEqual(5, heap.recordLen(&.{ 0x64, 0xcb, 0x26, 0x84, 0x20 }, 0));
    try testing.expectEqual(6, heap.recordLen(&.{ 0x86, 0x20, 0, 0, 0, 0 }, 0));
    try testing.expectEqual(2, heap.recordLen(&.{ 0x04, 0x59 }, 0));
    try testing.expectEqual(null, heap.recordLen(&.{ 0x99, 0, 0 }, 0));
    try testing.expectEqual(3, heap.recordLen(&.{ 0x25, 0x2d, 3, 8, 0x19 }, 0));
    try testing.expectEqual(9, heap.recordLen(&.{ 0xc6, 0x5a, 0xff, 0, 4, 1, 2, 3, 4 }, 0));
    try testing.expectEqual(8, heap.recordLen(&.{ 0xc6, 0x31, 5, 'S', 'c', 'a', 'l', 'e' }, 0));
    try testing.expectEqual(6, heap.recordLen(&.{ 0x05, 0x71, 1, 0xfd, 0, 7 }, 0));
    try testing.expectEqual(2, heap.recordLen(&.{ 0x05, 0x71, 0x24, 0xdf }, 0));
}

test "spans frame every record, grade it under its enclosing class and stop at a record that overruns" {
    var r: Records = .{};
    defer r.deinit();
    const cosm = heap.RawId.cosm_fg_color.raw();
    try r.open(heap.BdClass.terminal_cluster.code(), 1);
    try r.attr32(cosm, 0x00101010);
    try r.group(heap.GroupTag.entry.byte());
    try r.attr32(cosm, 0x00101010);
    try r.close();
    try r.open(heap.BdClass.text_label.code(), 2);
    try r.attr32(cosm, 0x00101010);
    try r.close();
    try r.attr32(cosm, 0x00101010);
    try r.close();
    try r.attr32(cosm, 0x00101010);
    try r.add(&.{ heap.lead.counted, @truncate(heap.RawId.compressed_wire_table.raw()), 2, 0xaa, 0xbb });
    try r.add(&.{ heap.lead.marker, heap.marker_tag, 0, 0, 0, 0, 0 });
    try r.add(&.{ heap.lead.record, @backingInt(heap.Opcode.caption), 9, 'a' });
    const body = try r.body();
    defer gpa.free(body);

    const doc = try parseHeapWith("BDHb", body, .{ .spans = true });
    defer doc.deinit(gpa);
    const heaps = doc.tables.heap;
    const spans = doc.tables.span;
    try testing.expectEqualSlices(u32, &.{0}, heaps.items(.spans_first));
    try testing.expectEqualSlices(u32, &.{13}, heaps.items(.spans_count));
    try testing.expectEqualSlices(u32, &.{ 4, 13, 19, 23, 29, 31, 40, 46, 48, 54, 56, 62, 67 }, spans.items(.bytes_at));
    try testing.expectEqualSlices(u32, &.{ 9, 6, 4, 6, 2, 9, 6, 2, 6, 2, 6, 5, 7 }, spans.items(.bytes_len));
    const s: t.HeapDecodeTier = .semantic;
    const k: t.HeapDecodeTier = .value_kind_known;
    try testing.expectEqualSlices(t.HeapDecodeTier, &.{ s, s, s, s, s, s, k, s, s, s, k, s, .framed }, spans.items(.tier));
    try testing.expectEqualSlices(u32, &.{74}, heaps.items(.framed_end));
    try testing.expectEqualSlices(u32, &.{49}, heaps.items(.semantic_bytes));
    try testing.expectEqualSlices(u32, &.{14}, heaps.items(.value_kind_bytes));

    const plain = try parseHeap("BDHb", body);
    defer plain.deinit(gpa);
    try testing.expectEqual(0, plain.tables.span.len);
    try testing.expectEqualSlices(u32, &.{0}, plain.tables.heap.items(.spans_count));
    try testing.expectEqualSlices(u32, &.{0}, plain.tables.heap.items(.framed_end));
    try testing.expectEqualSlices(t.ObjectId, doc.tables.ref.items(.owner), plain.tables.ref.items(.owner));
    try testing.expectEqualSlices(u32, doc.tables.object.items(.oid), plain.tables.object.items(.oid));
}

test "spans thread the innermost object through groups and carry what each record decodes to" {
    var r: Records = .{};
    defer r.deinit();
    try r.open(0x7e, 1);
    try r.add(&.{ 0x10, 0x55, 0x01, 0xfb, 0x00, 0x02 });
    try r.childRef(9);
    try r.add(&.{ 0x10, 0x1a, 0x02, 0xfe, 0x00, 0x50, 0xfd, 0x00, 0x02 });
    try r.attr8(heap.RawId.obj_flags.raw(), 1);
    try r.add(&.{ heap.lead.close_first, 0x1a });
    try r.add(&.{ heap.lead.close_first, 0x55 });
    try r.close();
    try r.record(.caption, "Knob");
    try r.close();
    try r.add(&.{0x99});
    const body = try r.body();
    defer gpa.free(body);

    const doc = try parseHeapWith("BDHb", body, .{ .spans = true });
    defer doc.deinit(gpa);
    const spans = doc.tables.span;
    const K = t.HeapSpanKind;
    const W = t.HeapValueWidth;
    try testing.expectEqualSlices(K, &.{ .object_open, .property, .reference, .object_open, .attribute, .group_close, .group_close, .group_close, .record, .group_close }, spans.items(.kind));
    try testing.expectEqualSlices(W, &.{ .u16, .u16, .u16, .u16, .u8, .none, .none, .none, .text, .none }, spans.items(.width));
    try testing.expectEqualSlices(u16, &.{ 0x7e, 0x1055, 0x019, 0x50, heap.RawId.obj_flags.raw(), 0x1a, 0x55, 0x19, @backingInt(heap.Opcode.caption), 0x19 }, spans.items(.id));
    try testing.expectEqualSlices(u32, &.{ 1, 2, 9, 2, 1, 0, 0, 0, 0, 0 }, spans.items(.value));
    try testing.expectEqualSlices(u8, &.{ 9, 3, 6, 9, 2, 2, 2, 2, 3, 2 }, spans.items(.header_len));
    const objects: []const i32 = @ptrCast(spans.items(.object));
    try testing.expectEqualSlices(i32, &.{ 0, 0, 0, 1, 1, 1, 0, 0, -1, -1 }, objects);
    try testing.expectEqualSlices(u32, &.{@intCast(body.len - 1)}, doc.tables.heap.items(.framed_end));
    const texts = doc.tables.span_text;
    try testing.expectEqualSlices(u32, &.{8}, @as([]const u32, @ptrCast(texts.items(.span))));
    try testing.expectEqualStrings("Knob", doc.tables.span_strings[texts.items(.text_at)[0]..][0..texts.items(.text_len)[0]]);
    try testing.expectEqual(4, doc.tables.span_strings.len);

    const plain = try parseHeap("BDHb", body);
    defer plain.deinit(gpa);
    try testing.expectEqual(0, plain.tables.span_text.len);
    try testing.expectEqual(0, plain.tables.span_strings.len);
    try testing.expectEqualStrings(doc.tables.strings, plain.tables.strings);
}

fn checkedParse(file: []const u8) !void {
    const doc = lw.Doc.parse(gpa, file, .{}) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => return,
    };
    defer doc.deinit(gpa);
    const tables = doc.tables;
    for (0..tables.section.len) |row| _ = doc.body(@fromBackingInt(@intCast(row)));
    for (tables.object_detail.items(.label_at), tables.object_detail.items(.label_len)) |at, len| _ = doc.text(at, len);
    const emitted = doc.emit(gpa, &.{}, .{}) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => return,
    };
    gpa.free(emitted);
}

fn heapFixture() ![]u8 {
    var r: Records = .{};
    defer r.deinit();
    try r.open(heap.BdClass.case_structure.code(), 1);
    try r.bounds(1, 2, 3, 4);
    try r.record(.caption, "Case");
    try r.group(heap.GroupTag.selector_range_list.byte());
    try r.group(heap.GroupTag.entry.byte());
    try r.attr8(heap.SelectorRangeField.low.raw(), 1);
    try r.close();
    try r.close();
    try r.open(heap.BdClass.constant.code(), 2);
    try r.add(&.{ heap.lead.counted_wide, @truncate(heap.RawId.const_value.raw()), 9, 0, 0, 0, 5, 'h', 'e', 'l', 'l', 'o' });
    try r.childRef(1);
    try r.close();
    try r.close();
    const body = try r.body();
    defer gpa.free(body);
    var envelope: std.Io.Writer.Allocating = .init(gpa);
    defer envelope.deinit();
    try inflate.deflate(gpa, &envelope, body);
    return buildRsrc(&.{
        .{ .tag = "BDHb", .sections = &.{ body, envelope.written() } },
        .{ .tag = "FPHb", .sections = &.{body} },
        .{ .tag = "vers", .sections = &.{&.{ 1, 2 }} },
    });
}

test "a file cut at every length, or with any byte damaged, parses or is refused" {
    const file = try heapFixture();
    defer gpa.free(file);
    {
        const doc = try lw.Doc.parse(gpa, file, .{});
        defer doc.deinit(gpa);
        try testing.expectEqual(3, doc.tables.heap.len);
        try testing.expectEqual(6, doc.tables.object.len);
    }
    for (0..file.len + 1) |len| try checkedParse(file[0..len]);
    const damaged = try gpa.dupe(u8, file);
    defer gpa.free(damaged);
    for (0..file.len) |at| {
        for ([_]u8{ 0x01, 0x80, 0xff }) |flip| {
            damaged[at] ^= flip;
            try checkedParse(damaged);
            damaged[at] ^= flip;
        }
    }
}

test "random bytes behind the magic, and random heap bodies, parse or are refused" {
    var random: std.Random.DefaultPrng = .init(4);
    var buffer: [container.header_size + 512]u8 = undefined;
    for (0..2000) |_| {
        const file = buffer[0 .. container.header_size + random.random().uintLessThan(usize, 512)];
        random.random().bytes(file);
        @memcpy(file[0..container.magic.len], container.magic);
        try checkedParse(file);
    }
    const leads = [_]u8{ 0xc4, 0xc5, 0xc6, 0xff, 0xfd, 0xfe, 0xfb, 0x10, 0x11, 0x08, 0x14, 0x00, 0x80, 0x25, 0x19, 0x58, 0x56, 0x24, 0x84 };
    for (0..2000) |_| {
        const body = buffer[0..random.random().uintLessThan(usize, 300)];
        for (body) |*byte| {
            byte.* = if (random.random().boolean()) leads[random.random().uintLessThan(usize, leads.len)] else random.random().int(u8);
        }
        for ([_]*const [4]u8{ "BDHb", "FPHb" }) |kind| {
            const doc = try parseHeap(kind, body);
            doc.deinit(gpa);
        }
    }
}

test "random bytes, and a container with words overwritten at random or with extremes, parse or are refused" {
    var state: std.Random.DefaultPrng = .init(99);
    const random = state.random();
    var buffer: [4096]u8 = undefined;
    for (0..4000) |round| {
        const junk = buffer[0..random.uintLessThan(usize, if (round < 200) 40 else buffer.len)];
        random.bytes(junk);
        try checkedParse(junk);
    }
    const file = try heapFixture();
    defer gpa.free(file);
    const damaged = try gpa.alloc(u8, file.len);
    defer gpa.free(damaged);
    const extremes = [_]u32{ 0, 1, 2, 0x20, 0x7f, 0x80, 0xffff, 0x7fffffff, 0xfffffffe, 0xffffffff };
    for (0..4000) |_| {
        @memcpy(damaged, file);
        for (0..1 + random.uintLessThan(usize, 6)) |_| {
            if (random.boolean()) {
                bytes.putBe32(damaged, random.uintLessThan(usize, damaged.len - 3), random.int(u32));
            } else {
                damaged[random.uintLessThan(usize, damaged.len)] = random.int(u8);
            }
        }
        try checkedParse(damaged);
        @memcpy(damaged, file);
        bytes.putBe32(damaged, container.header.info_offset, extremes[random.uintLessThan(usize, extremes.len)]);
        for (0..3) |_| {
            const at = container.word_size * random.uintLessThan(usize, damaged.len / container.word_size);
            bytes.putBe32(damaged, at, extremes[random.uintLessThan(usize, extremes.len)]);
        }
        try checkedParse(damaged);
    }
}

test "thousands of blocks ahead of megabytes of trailing bytes parse into every block" {
    const block_count = 5000;
    const trailing = 2 * 1024 * 1024;
    var tags: [100][4]u8 = undefined;
    for (&tags, 0..) |*tag, i| _ = try std.fmt.bufPrint(tag, "B{d:0>3}", .{i});
    const blocks = try gpa.alloc(Block, block_count);
    defer gpa.free(blocks);
    for (blocks, 0..) |*block, i| block.* = .{ .tag = &tags[i % tags.len], .sections = &.{""} };
    const file = try buildRsrc(blocks);
    defer gpa.free(file);
    const grown = try gpa.alloc(u8, file.len + trailing);
    defer gpa.free(grown);
    @memcpy(grown[0..file.len], file);
    var state: std.Random.DefaultPrng = .init(13);
    state.random().bytes(grown[file.len..]);
    const doc = try lw.Doc.parse(gpa, grown, .{});
    defer doc.deinit(gpa);
    try testing.expectEqual(block_count, doc.tables.block.len);
    try testing.expectEqual(block_count, doc.tables.section.len);
    try checkedParse(grown);
}

fn aliasedSections(tag: *const [4]u8, shared: []const u8, comptime copies: usize) ![]u8 {
    const sections = [_][]const u8{shared} ++ @as([copies - 1][]const u8, @splat(&.{0}));
    const file = try buildRsrc(&.{
        .{ .tag = tag, .sections = &sections },
        .{ .tag = "vers", .sections = &.{&.{ 1, 2 }} },
    });
    var diagnostic: lw.Diagnostic = .{};
    const layout = try container.InfoLayout.parse(file, &diagnostic);
    const descriptors = bytes.be32(file, container.header.info_offset) + layout.descriptorsAt();
    for (1..copies) |copy| bytes.putBe32(file, descriptors + copy * container.descriptor.size + container.descriptor.sec_rel, 0);
    return file;
}

test "a block list that reads more descriptors than the file holds is refused" {
    const file = try fixture();
    defer gpa.free(file);
    const entries = bytes.be32(file, container.header.info_offset) + block_list_rel + container.word_size;
    for (0..3) |block| {
        const entry = entries + block * container.block_entry.size;
        bytes.putBe32(file, entry + container.block_entry.section_count_minus1, std.math.maxInt(u32));
        bytes.putBe32(file, entry + container.block_entry.desc_rel, 0);
    }
    var diagnostic: lw.Diagnostic = .{};
    try testing.expectError(error.TooManyDescriptors, lw.Doc.parse(gpa, file, .{ .diagnostic = &diagnostic }));
    try testing.expectEqual(file.len / container.descriptor.size + 2, diagnostic.detail);
}

test "sections that share one envelope inflate no more of it than the file holds" {
    var body: [3000]u8 = undefined;
    for (&body, 0..) |*byte, i| byte.* = @truncate(i * 7 % 251);
    var envelope: std.Io.Writer.Allocating = .init(gpa);
    defer envelope.deinit();
    try inflate.deflate(gpa, &envelope, &body);
    const copies = 24;
    const file = try aliasedSections("BDEx", envelope.written(), copies);
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    const stored_len = doc.tables.section.items(.stored_len)[0..copies];
    try testing.expectEqualSlices(u32, &@as([copies]u32, @splat(@intCast(envelope.written().len))), stored_len);
    const inflated = file.len / envelope.written().len;
    try testing.expect(inflated >= 1 and inflated < copies);
    try testing.expectEqual(inflated * body.len, doc.tables.inflated.len);
    for (doc.tables.section.items(.compressed)[0..copies], 0..) |compressed, row| {
        try testing.expectEqual(@intFromBool(row < inflated), compressed);
        const want: []const u8 = if (row < inflated) &body else envelope.written();
        try testing.expectEqualSlices(u8, want, doc.body(@fromBackingInt(@intCast(row))));
    }
}

test "heap sections that share one body are walked no further than the file holds" {
    var r: Records = .{};
    defer r.deinit();
    try r.open(heap.BdClass.primitive.code(), 1);
    for (0..8) |_| try r.record(.description, &@as([200]u8, @splat('d')));
    try r.close();
    const body = try r.body();
    defer gpa.free(body);
    const copies = 24;
    const file = try aliasedSections("BDHb", body, copies);
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    try testing.expectEqual(copies + 1, doc.tables.section.len);
    const walked = file.len / body.len;
    try testing.expect(walked >= 1 and walked < copies);
    try testing.expectEqual(walked, doc.tables.heap.len);
    try testing.expectEqual(walked, doc.tables.object.len);
}

test "a loose section must lie inside the bytes it names" {
    var diagnostic: lw.Diagnostic = .{};
    const section = [_]lw.LooseSection{.{ .tag = tagWord("vers"), .index = 0, .sec_rel = 0, .stored_at = 0, .stored_len = 3, .body_at = 0, .body_len = 3, .compressed = 0 }};
    try testing.expectError(error.BadSectionSpan, lw.Doc.fromSections(gpa, &.{ 1, 2 }, &.{}, &section, .{ .diagnostic = &diagnostic }));
    const doc = try lw.Doc.fromSections(gpa, &.{ 1, 2, 3 }, &.{}, &section, .{});
    defer doc.deinit(gpa);
    try testing.expectEqual(0, doc.tables.container.len);
    try testing.expectEqualSlices(u8, &.{ 1, 2, 3 }, doc.stored(@fromBackingInt(@intCast(0))));
    try testing.expectError(error.NoContainer, doc.emit(gpa, &.{}, .{}));
}

test "the header places every column inside the block, aligned to its scalar" {
    const file = try heapFixture();
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    const header: *const t.Header = @ptrCast(doc.block.ptr);
    try testing.expectEqual(doc.block.len, header.size);
    for (header.column_offset, header.column_len, t.column_scalars) |offset, len, scalar| {
        const size: u64 = switch (scalar) {
            .u8 => 1,
            .u16, .i16 => 2,
            .u32, .i32 => 4,
            .f64 => 8,
        };
        try testing.expect(offset % size == 0);
        try testing.expect(offset >= @sizeOf(t.Header) and offset + len * size <= header.size);
    }
    const oid = @backingInt(t.ColumnId.object_oid);
    try testing.expectEqual(doc.tables.object.len, header.column_len[oid]);
    try testing.expectEqual(@intFromPtr(doc.tables.object.items(.oid).ptr), @intFromPtr(doc.block.ptr) + header.column_offset[oid]);
    try testing.expectEqualSlices(u8, file, doc.tables.file);
    try testing.expect(doc.tables.file.ptr != file.ptr);
    const again: lw.Doc = .fromBlock(doc.block);
    try testing.expectEqualSlices(u32, doc.tables.object.items(.oid), again.tables.object.items(.oid));
    try testing.expectEqualSlices(u8, doc.tables.inflated, again.tables.inflated);
}

fn fillCompressible(random: std.Random, data: []u8) void {
    var at: usize = 0;
    while (at < data.len) {
        const run = @min(data.len - at, 1 + random.uintLessThan(usize, 300));
        switch (random.uintLessThan(u8, 4)) {
            0 => random.bytes(data[at..][0..run]),
            1 => @memset(data[at..][0..run], random.int(u8)),
            2 => for (data[at..][0..run], 0..) |*byte, i| {
                byte.* = "the quick brown fox "[i % 20];
            },
            else => {
                const back = if (at == 0) 0 else 1 + random.uintLessThan(usize, @min(at, 40000));
                for (data[at..][0..run], 0..) |*byte, i| byte.* = if (back == 0) 0 else data[at + i - back];
            },
        }
        at += run;
    }
}

fn referenceInflate(deflated: []const u8, out: []u8) ?usize {
    var in: std.Io.Reader = .fixed(deflated);
    var decompress: std.compress.flate.Decompress = .init(&in, .raw, &.{});
    var writer: std.Io.Writer = .fixed(out);
    return decompress.reader.streamRemaining(&writer) catch null;
}

test "the inflater agrees with the reference decoder on whole and damaged streams" {
    const flate = std.compress.flate;
    var random_state: std.Random.DefaultPrng = .init(11);
    const random = random_state.random();
    const window = try gpa.alloc(u8, flate.max_window_len);
    defer gpa.free(window);
    const compress = try gpa.create(flate.Compress);
    defer gpa.destroy(compress);
    const data = try gpa.alloc(u8, 70000);
    defer gpa.free(data);
    const fast = try gpa.alloc(u8, data.len);
    defer gpa.free(fast);
    const slow = try gpa.alloc(u8, data.len);
    defer gpa.free(slow);
    const levels = [_]flate.Compress.Options{ .level_1, .level_4, .level_6, .level_9 };
    var accepted_damaged: usize = 0;
    for (0..36) |round| {
        const len = if (round < 6) round else random.uintLessThan(usize, if (round % 3 == 0) data.len else 3000);
        const body = data[0..len];
        fillCompressible(random, body);
        var out: std.Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try out.ensureUnusedCapacity(flate.history_len);
        switch (round % 6) {
            4 => {
                var huffman: flate.Compress.Huffman = try .init(&out.writer, window, .zlib);
                try huffman.writer.writeAll(body);
                try huffman.finish();
            },
            5 => {
                var stored: flate.Compress.Raw = try .init(&out.writer, window, .zlib);
                try stored.writer.writeAll(body);
                try stored.finish();
            },
            else => |level| {
                compress.* = try .init(&out.writer, window, .zlib, levels[level]);
                try compress.writer.writeAll(body);
                try compress.finish();
            },
        }
        const stream = out.written();
        const deflated = stream[inflate.envelope.header_len..];
        const whole = raw_inflate.inflate(deflated, fast[0..len]).?;
        try testing.expectEqual(len, whole.len);
        try testing.expectEqual(deflated.len - inflate.checksum_len, whole.consumed);
        try testing.expectEqualSlices(u8, body, fast[0..len]);
        if (len != 0) try testing.expectEqual(null, raw_inflate.inflate(deflated, fast[0 .. len - 1]));

        const damaged = try gpa.dupe(u8, deflated);
        defer gpa.free(damaged);
        for (0..150) |_| {
            const at = random.uintLessThan(usize, damaged.len);
            const flip = @as(u8, 1) << random.int(u3);
            damaged[at] ^= flip;
            const cut = if (random.boolean()) damaged.len else at + random.uintLessThan(usize, damaged.len - at);
            const reference = referenceInflate(damaged[0..cut], slow);
            if (raw_inflate.inflate(damaged[0..cut], fast)) |inflated| {
                accepted_damaged += 1;
                try testing.expectEqual(reference, inflated.len);
                try testing.expectEqualSlices(u8, slow[0..inflated.len], fast[0..inflated.len]);
            } else {
                try testing.expectEqual(null, reference);
            }
            damaged[at] ^= flip;
        }
    }
    try testing.expect(accepted_damaged != 0);
}

const end_only = [_]u8{ 0x05, 0xc0, 0x81, 0x08, 0x00, 0x00, 0x00, 0x00, 0x20, 0x7f, 0xeb, 0x03 };
const unused_codeword = end_only[0 .. end_only.len - 1] ++ [_]u8{0x0b};
const fixed_length_286 = [_]u8{ 0x63, 0x18, 0x03, 0x00 };
const eight_longest_matches = [_]u8{ 0x05, 0xa3, 0x60, 0x14, 0x8c, 0x82, 0x51, 0x30, 0x0a, 0x46, 0xc1, 0x28, 0x18 };
const fixed_distance_30 = [_]u8{ 0x63, 0x18 } ++ repeated(&eight_longest_matches, 11) ++ eight_longest_matches[0..12].* ++ [_]u8{ 0x00, 0x3e, 0x00, 0x00, 0x00 };

fn repeated(comptime unit: []const u8, comptime times: usize) [unit.len * times]u8 {
    var out: [unit.len * times]u8 = undefined;
    for (0..times) |i| @memcpy(out[i * unit.len ..][0..unit.len], unit);
    return out;
}
const match_without_distance_code = [_]u8{ 0x0d, 0xc0, 0x01, 0x09, 0x00, 0x00, 0x00, 0x80, 0xa0, 0xfe, 0xaf, 0x4e, 0x62 };

const Verdict = enum { refused, inflated };

fn verdict(inflater: anytype, deflated: []const u8) !Verdict {
    var out: [1 << 15]u8 = undefined;
    return if (try inflater.inflate(.raw, deflated, &out) == null) .refused else .inflated;
}

test "each codec is pinned on the streams the codecs do not agree on" {
    var hand: codec.Zig = .init;
    var linked: codec.Inflater = .init;
    defer linked.deinit();
    const lenient: Verdict = switch (codec.selected) {
        .zig, .zlib => .refused,
        .libdeflate => .inflated,
    };
    try testing.expectEqual(Verdict.inflated, try verdict(&hand, &end_only));
    try testing.expectEqual(Verdict.inflated, try verdict(&linked, &end_only));
    for ([_][]const u8{ unused_codeword, &fixed_length_286, &fixed_distance_30, &match_without_distance_code }) |deflated| {
        try testing.expectEqual(Verdict.refused, try verdict(&hand, deflated));
        try testing.expectEqual(lenient, try verdict(&linked, deflated));
    }
}

test "the linked codec inflates what the Zig decoder inflates, in either framing" {
    var body: [5000]u8 = undefined;
    for (&body, 0..) |*byte, i| byte.* = @truncate(i * i >> 5);
    var stream: std.Io.Writer.Allocating = .init(gpa);
    defer stream.deinit();
    try inflate.deflate(gpa, &stream, &body);
    const zlib_stream = stream.written()[inflate.envelope.stream_at..];
    const deflated = zlib_stream[codec.header_len..];
    var hand: codec.Zig = .init;
    var linked: codec.Inflater = .init;
    defer linked.deinit();
    var out: [body.len]u8 = undefined;
    for (0..2) |_| {
        const raw = (try linked.inflate(.raw, deflated, &out)).?;
        try testing.expectEqual(try hand.inflate(.raw, deflated, &out), raw);
        try testing.expectEqualSlices(u8, &body, &out);
        const framed = (try linked.inflate(.zlib, zlib_stream, &out)).?;
        try testing.expectEqual(raw, framed);
        try testing.expectEqual(deflated.len - codec.checksum_len, framed.consumed);
        try testing.expectEqualSlices(u8, &body, &out);
        try testing.expectEqual(null, try linked.inflate(.zlib, zlib_stream, out[0 .. body.len - 1]));
    }
}

test "a block whose only code ends it decodes, and the code it leaves unused is refused" {
    var out: [1]u8 = undefined;
    const inflated = raw_inflate.inflate(&end_only, &out).?;
    try testing.expectEqual(0, inflated.len);
    try testing.expectEqual(end_only.len, inflated.consumed);
    try testing.expectEqual(0, referenceInflate(&end_only, &out));
    try testing.expectEqual(null, raw_inflate.inflate(unused_codeword, &out));
    try testing.expectEqual(null, referenceInflate(unused_codeword, &out));
}

const types = @import("types.zig");
const Code = types.Code;

fn pascal(comptime text: []const u8) [1 + text.len + ((1 + text.len) & 1)]u8 {
    var out: [1 + text.len + ((1 + text.len) & 1)]u8 = @splat(0);
    out[0] = text.len;
    @memcpy(out[1..][0..text.len], text);
    return out;
}

fn descriptor(comptime code: u8, comptime flags: u8, comptime rest: []const u8) [types.head.len + rest.len]u8 {
    const len = types.head.len + rest.len;
    return [_]u8{ len >> 8, len & 0xff, flags, code } ++ rest[0..rest.len].*;
}

fn bare(comptime code: Code, comptime rest: []const u8) [types.head.len + rest.len]u8 {
    return descriptor(code.byte(), 0, rest);
}

fn labelled(comptime code: Code, comptime rest: []const u8, comptime label: []const u8) [types.head.len + rest.len + pascal(label).len]u8 {
    return descriptor(code.byte(), types.flag.label, rest ++ pascal(label));
}

fn poolOf(comptime count: u8, comptime descriptors: []const u8, comptime top_level: []const u8) []const u8 {
    comptime var list: [types.pool.index_len * top_level.len]u8 = @splat(0);
    inline for (top_level, 0..) |index, i| list[types.pool.index_len * i + 1] = index;
    const tail = list;
    return &([_]u8{ 0, 0, 0, count } ++ descriptors[0..descriptors.len].* ++ [_]u8{ 0, top_level.len } ++ tail);
}

const unbounded = [_]u8{ 0xff, 0xff, 0xff, 0xff };

const TypeView = struct {
    doc: lw.Doc,

    fn decode(data: []const u8, run: lw.TypeRun) !TypeView {
        return .{ .doc = try lw.Doc.fromTypes(gpa, data, run) };
    }

    fn pool(data: []const u8) !TypeView {
        return decode(data, .{ .frame = .pool });
    }

    fn deinit(view: TypeView) void {
        view.doc.deinit(gpa);
    }

    fn column(view: TypeView, comptime field: std.meta.FieldEnum(t.Type)) []const @FieldType(t.Type, @tagName(field)) {
        return view.doc.tables.type.items(field);
    }

    fn payload(view: TypeView) []const u8 {
        return view.doc.tables.file;
    }

    fn label(view: TypeView, row: usize) ?[]const u8 {
        if (view.column(.flags)[row] & types.flag.label == 0) return null;
        return view.payload()[view.column(.label_at)[row]..][0..view.column(.label_len)[row]];
    }

    fn undecoded(view: TypeView, row: usize) []const u8 {
        const end = if (view.label(row) == null) view.column(.bytes_at)[row] + view.column(.bytes_len)[row] else view.column(.label_at)[row] - 1;
        return view.payload()[view.column(.body_end)[row]..end];
    }

    fn words(view: TypeView, row: usize) []const u32 {
        return view.doc.tables.type_word.items(.value)[view.column(.words_first)[row]..][0..view.column(.words_count)[row]];
    }

    fn text(view: TypeView, row: usize, index: usize) []const u8 {
        const texts = view.doc.tables.type_text;
        const at = view.column(.texts_first)[row] + index;
        return view.payload()[texts.items(.text_at)[at]..][0..texts.items(.text_len)[at]];
    }

    fn fault(view: TypeView) t.TypeFault {
        return view.doc.tables.type_pool.items(.fault)[0];
    }

    fn topLevel(view: TypeView) []const u32 {
        const pools = view.doc.tables.type_pool;
        return view.doc.tables.type_word.items(.value)[pools.items(.top_level_first)[0]..][0..pools.items(.top_level_count)[0]];
    }
};

fn expectFault(expected: t.TypeFault, at: u32, data: []const u8, run: lw.TypeRun) !void {
    const view: TypeView = try .decode(data, run);
    defer view.deinit();
    const tables = &view.doc.tables;
    try testing.expectEqual(expected, view.fault());
    try testing.expectEqual(at, tables.type_pool.items(.fault_at)[0]);
    try testing.expectEqual(0, tables.type.len + tables.type_word.len + tables.type_text.len);
    try testing.expectEqual(0, tables.type_pool.items(.types_count)[0] + tables.type_pool.items(.bases_count)[0] + tables.type_pool.items(.top_level_count)[0]);
}

test "every type code selects its shape and names its kind; an unlisted code is unknown and its body retained" {
    const view: TypeView = try .pool(poolOf(9, &(bare(.boolean, &.{}) ++ bare(.i32, &.{0}) ++ bare(.u32, &.{0}) ++ bare(.dbl, &.{0}) ++
        bare(.string, &unbounded) ++ bare(.path, &unbounded) ++ bare(.variant, &.{}) ++ bare(.ptr, &.{}) ++ descriptor(0x31, 0, &.{ 1, 2, 3 })), &.{}));
    defer view.deinit();
    try testing.expectEqual(t.TypeFault.none, view.fault());
    try testing.expectEqualSlices(t.TypeShape, &.{ .empty, .numeric, .numeric, .numeric, .string, .string, .empty, .empty, .unknown }, view.column(.shape));
    const kinds = [_]lw.catalogue.ViDataType{ .boolean, .i32, .u32, .dbl, .string, .path, .variant, .ptr, .unknown };
    for (kinds, view.column(.code)) |kind, code| try testing.expectEqual(kind, @as(Code, @fromBackingInt(code)).kind());
    try testing.expectEqual(null, view.label(0));
    try testing.expectEqual(0, view.undecoded(0).len);
    try testing.expectEqual(0x31, view.column(.code)[8]);
    try testing.expectEqualSlices(u8, &.{ 1, 2, 3 }, view.undecoded(8));
    try testing.expectEqualSlices(u32, &.{ types.unbounded_length, types.unbounded_length }, view.column(.value)[4..6]);
    for ([_]Code{ .unit_sgl, .unit_complex_ext }) |code| try testing.expectEqual(t.TypeShape.unit, types.shapeOf(code));
    for ([_]Code{ .boolean_u16, .c_string, .void_type }) |code| try testing.expectEqual(t.TypeShape.empty, types.shapeOf(code));
    for ([_]Code{ .fixed_point, .block, .repeated_block, .pascal_string }) |code| try testing.expectEqual(t.TypeShape.unknown, types.shapeOf(code));
}

test "flag 0x40 marks a Pascal label after the body, padded to an even length, which must end the descriptor" {
    const view: TypeView = try .pool(poolOf(5, &(labelled(.i16, &.{0}, "y") ++ labelled(.u32, &.{7}, "Time") ++ labelled(.boolean, &.{}, "status") ++
        labelled(.variant, &.{}, "X") ++ bare(.i8, &.{0})), &.{}));
    defer view.deinit();
    for ([_]?[]const u8{ "y", "Time", "status", "X" }, 0..) |label, row| try testing.expectEqualStrings(label.?, view.label(row).?);
    try testing.expectEqual(null, view.label(4));
    try testing.expectEqual(7, view.column(.value)[1]);
    try testing.expect(view.column(.present)[1].property);
    try testing.expectEqual(view.column(.bytes_at)[4] + view.column(.bytes_len)[4], view.column(.label_at)[4]);
    try expectFault(.label, 9, poolOf(1, &descriptor(Code.i16.byte(), types.flag.label, &.{ 0, 9 }), &.{}), .{ .frame = .pool });
    try expectFault(.label, 9, poolOf(1, &descriptor(Code.i16.byte(), types.flag.label, &.{0}), &.{}), .{ .frame = .pool });
    try expectFault(.body_tail, 9, poolOf(1, &bare(.i16, &.{ 0, 0 }), &.{}), .{ .frame = .pool });
    try expectFault(.body, 8, poolOf(1, &bare(.i16, &.{}), &.{}), .{ .frame = .pool });
}

test "a label is searched from the end of a descriptor whose body is not decoded to its end" {
    const view: TypeView = try .pool(poolOf(3, &(labelled(.refnum, &.{ 0, 4, 1, 'x' }, "ab") ++ labelled(.unit_dbl, &.{ 9, 9 }, "") ++
        descriptor(0x31, types.flag.label, &.{ 2, 'a', 0, 0 })), &.{}));
    defer view.deinit();
    try testing.expectEqualStrings("ab", view.label(0).?);
    try testing.expectEqualSlices(u8, &.{ 1, 'x' }, view.undecoded(0));
    try testing.expectEqualStrings("", view.label(1).?);
    try testing.expectEqualSlices(u8, &.{ 9, 9 }, view.undecoded(1));
    try testing.expectEqualStrings("", view.label(2).?);
    try testing.expectEqualSlices(u8, &.{ 2, 'a' }, view.undecoded(2));
    try expectFault(.label, 8, poolOf(1, &descriptor(0x31, types.flag.label, &.{ 9, 9, 9 }), &.{}), .{ .frame = .pool });
}

test "the byte that pads a label is zero, so a label is not taken to start at a space inside it" {
    const name = "RPC Messages Folder (ProjectItem) out";
    const view: TypeView = try .pool(poolOf(1, &labelled(.refnum, &.{ 0, 0 }, name), &.{}));
    defer view.deinit();
    try testing.expectEqualStrings(name, view.label(0).?);
    try testing.expectEqualSlices(u8, &.{}, view.undecoded(0));
    try expectFault(.label, 9, poolOf(1, &descriptor(Code.i16.byte(), types.flag.label, &.{ 0, 2, 'a', 'b', 7 }), &.{}), .{ .frame = .pool });
    try expectFault(.label, 10, poolOf(1, &descriptor(Code.refnum.byte(), types.flag.label, &.{ 0, 0, 2, 'a', 'b', 7 }), &.{}), .{ .frame = .pool });
}

test "clusters and functions list pool indices; arrays their dimension sizes and element" {
    const view: TypeView = try .pool(poolOf(6, &(bare(.boolean, &.{}) ++ labelled(.i32, &.{0}, "handle") ++ labelled(.cluster, &.{ 0, 2, 0, 0, 0, 1 }, "pair") ++
        bare(.array, &([_]u8{ 0, 1 } ++ unbounded ++ [_]u8{ 0, 0 })) ++ labelled(.array, &.{ 0, 2, 0, 0, 0, 3, 0, 0, 0, 4, 0, 1 }, "grid") ++
        bare(.function, &.{ 0, 2, 0, 1, 0, 0, 9, 9, 9, 9 })), &.{}));
    defer view.deinit();
    try testing.expectEqualSlices(u32, &.{ 0, 1 }, view.words(2));
    try testing.expectEqualStrings("pair", view.label(2).?);
    try testing.expectEqualSlices(u32, &.{types.unbounded_length}, view.words(3));
    try testing.expectEqual(0, view.column(.value)[3]);
    try testing.expectEqualSlices(u32, &.{ 3, 4 }, view.words(4));
    try testing.expectEqual(1, view.column(.value)[4]);
    try testing.expectEqualStrings("grid", view.label(4).?);
    try testing.expectEqualSlices(u32, &.{ 1, 0 }, view.words(5));
    try testing.expectEqualSlices(u8, &.{ 9, 9, 9, 9 }, view.undecoded(5));
    try expectFault(.body, 8, poolOf(1, &bare(.cluster, &.{ 3, 0xe7 }), &.{}), .{ .frame = .pool });
    try expectFault(.body, 8, poolOf(1, &bare(.cluster, &.{0}), &.{}), .{ .frame = .pool });
    try expectFault(.body, 8, poolOf(1, &bare(.array, &.{ 0, 2, 0, 0, 0, 3, 0, 1 }), &.{}), .{ .frame = .pool });
    try expectFault(.body_tail, 12, poolOf(1, &bare(.cluster, &.{ 0, 1, 0, 0, 0 }), &.{}), .{ .frame = .pool });
}

test "enumerations list Pascal items padded to an even length, then a property byte the inline grammar omits" {
    const items = comptime [_]u8{ 0, 2, 6 } ++ "Rising".* ++ [_]u8{7} ++ "Falling".*;
    const view: TypeView = try .pool(poolOf(2, &(labelled(.enum_u16, &(items ++ [_]u8{ 0, 5 }), "Edge") ++ bare(.enum_u8, &.{ 0, 2, 2, 'F', 'P', 2, 'B', 'D', 3 })), &.{}));
    defer view.deinit();
    try testing.expectEqual(2, view.column(.texts_count)[0]);
    try testing.expectEqualStrings("Rising", view.text(0, 0));
    try testing.expectEqualStrings("Falling", view.text(0, 1));
    try testing.expectEqualStrings("Edge", view.label(0).?);
    try testing.expectEqual(5, view.column(.value)[0]);
    try testing.expectEqualStrings("BD", view.text(1, 1));
    try testing.expectEqual(3, view.column(.value)[1]);
    const legacy: TypeView = try .decode(poolOf(2, &(labelled(.enum_u16, &(items ++ [_]u8{0}), "Edge") ++ bare(.u8, &.{})), &.{}), .{ .frame = .inline_pool });
    defer legacy.deinit();
    try testing.expectEqualStrings("Falling", legacy.text(0, 1));
    try testing.expectEqualStrings("Edge", legacy.label(0).?);
    try testing.expectEqualSlices(t.TypeFields, &.{ .{}, .{} }, legacy.column(.present));
    try expectFault(.body, 8, poolOf(1, &bare(.enum_u8, &.{ 0, 9, 1, 'a' }), &.{}), .{ .frame = .pool });
    try expectFault(.body, 12, poolOf(1, &bare(.enum_u8, &.{ 0, 2, 1, 'a' }), &.{}), .{ .frame = .pool });
    try expectFault(.body, 12, poolOf(1, &bare(.enum_u8, &.{ 0, 1, 1, 'a' }), &.{}), .{ .frame = .pool });
    try expectFault(.body, 8, poolOf(1, &bare(.enum_u8, &.{0}), &.{}), .{ .frame = .pool });
}

test "a typedef holds an id, path components and its base inline to the end; bases follow the indexable rows" {
    const base = comptime descriptor(Code.cluster.byte(), types.flag.label, &([_]u8{ 0, 2, 0, 0, 0, 1 } ++ pascal("Pair")));
    const shorter = comptime shortened: {
        var copy = base;
        copy[types.head.length + 1] -= 4;
        break :shortened copy;
    };
    const inner = comptime bare(.type_def, &([_]u8{ 0, 0, 0, 9, 0, 0, 0, 0 } ++ bare(.boolean, &.{})));
    const view: TypeView = try .pool(poolOf(4, &(bare(.boolean, &.{}) ++ bare(.i32, &.{0}) ++
        bare(.type_def, &([_]u8{ 0, 0, 0, 7, 0, 0, 0, 2, 3 } ++ "Lib".* ++ [_]u8{5} ++ "Y.ctl".* ++ shorter)) ++
        bare(.type_def, &([_]u8{ 0, 0, 0, 8, 0, 0, 0, 0 } ++ inner))), &.{ 0, 2 }));
    defer view.deinit();
    const pools = view.doc.tables.type_pool;
    try testing.expectEqual(4, pools.items(.types_count)[0]);
    try testing.expectEqual(4, pools.items(.bases_first)[0]);
    try testing.expectEqual(3, pools.items(.bases_count)[0]);
    try testing.expectEqualSlices(t.OptionalTypeId, &.{ .none, .none, @fromBackingInt(4), @fromBackingInt(5), .none, @fromBackingInt(6), .none }, view.column(.base));
    try testing.expectEqualSlices(t.TypeShape, &.{ .empty, .numeric, .typedef, .typedef, .cluster, .typedef, .empty }, view.column(.shape));
    try testing.expectEqualSlices(u32, &.{ 7, 8 }, view.column(.value)[2..4]);
    try testing.expectEqualStrings("Lib", view.text(2, 0));
    try testing.expectEqualStrings("Y.ctl", view.text(2, 1));
    try testing.expectEqual(null, view.label(2));
    try testing.expectEqualStrings("Pair", view.label(4).?);
    try testing.expectEqualSlices(u32, &.{ 0, 1 }, view.words(4));
    try testing.expectEqual(base.len, view.column(.bytes_len)[4]);
    try testing.expectEqual(base.len - 4, bytes.be16(view.payload(), view.column(.bytes_at)[4]));
    try testing.expectEqual(view.column(.bytes_at)[2] + view.column(.bytes_len)[2], view.column(.bytes_at)[4] + view.column(.bytes_len)[4]);
    try testing.expectEqual(9, view.column(.value)[5]);
    try testing.expectEqualSlices(u32, &.{ 0, 2 }, view.topLevel());
    try expectFault(.typedef_components, 8, &.{ 0, 0x10, 0, 0xf1, 0, 0, 0, 1, 0x40, 0, 0, 0, 0, 0, 0, 0 }, .{ .frame = .inline_run, .count = 1 });
    try expectFault(.body, 8, poolOf(1, &bare(.type_def, &.{ 0, 0, 0, 7, 0, 0, 0 }), &.{}), .{ .frame = .pool });
    try expectFault(.body, 16, poolOf(1, &bare(.type_def, &.{ 0, 0, 0, 7, 0, 0, 0, 0, 0, 4, 0 }), &.{}), .{ .frame = .pool });
    try expectFault(.body, 23, poolOf(1, &bare(.type_def, &([_]u8{ 0, 0, 0, 7, 0, 0, 0, 2, 6 } ++ "Rising".*)), &.{}), .{ .frame = .pool });
    try expectFault(.label, 4, poolOf(1, &descriptor(Code.type_def.byte(), types.flag.label, &([_]u8{ 0, 0, 0, 7, 0, 0, 0, 0 } ++ bare(.boolean, &.{}))), &.{}), .{ .frame = .pool });
    try expectFault(.body_tail, 20, poolOf(1, &bare(.type_def, &([_]u8{ 0, 0, 0, 7, 0, 0, 0, 0 } ++ bare(.boolean, &.{ 1, 2 }))), &.{}), .{ .frame = .pool });
}

test "a refnum of a kind with a client list gives its clients; a class gives its qualified name; other bodies are retained" {
    const class = comptime [_]u8{ 0, 30, 0, 0, 16, 5 } ++ "A.lib".* ++ [_]u8{7} ++ "B.class".* ++ [_]u8{ 0, 0 };
    const root = comptime [_]u8{ 0, 30, 0, 0, 14 } ++ "LabVIEW Object".* ++ [_]u8{0};
    const view: TypeView = try .pool(poolOf(8, &(bare(.cluster, &.{ 0, 0 }) ++ labelled(.refnum, &.{ 0, 8, 0, 0, 0, 2, 0, 0 }, "This VI") ++
        bare(.refnum, &.{ 0, 1, 0, 1, 0, 0 }) ++ labelled(.refnum, &.{ 0, 4 }, "occurrence") ++ bare(.refnum, &([_]u8{ 0, 14, 5 } ++ "Instr".*)) ++
        bare(.refnum, &class) ++ bare(.refnum, &root) ++ bare(.refnum, &.{ 0, 1, 0, 9, 0, 0 })), &.{}));
    defer view.deinit();
    try testing.expectEqual(lw.types.RefnumKind.lv_object_control.code(), view.column(.value)[1]);
    try testing.expectEqualStrings("This VI", view.label(1).?);
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 2, 0, 0 }, view.undecoded(1));
    try testing.expect(view.column(.present)[1].clients);
    try testing.expectEqual(0, view.words(1).len);
    try testing.expectEqualSlices(u32, &.{0}, view.words(2));
    try testing.expect(view.column(.present)[2].clients);
    try testing.expect(!view.column(.present)[3].clients);
    try testing.expectEqualStrings("occurrence", view.label(3).?);
    try testing.expect(!view.column(.present)[4].clients);
    try testing.expectEqual(0, view.words(4).len);
    try testing.expectEqual(2, view.column(.texts_count)[5]);
    try testing.expectEqualStrings("A.lib", view.text(5, 0));
    try testing.expectEqualStrings("B.class", view.text(5, 1));
    try testing.expectEqual(1, view.column(.texts_count)[6]);
    try testing.expectEqualStrings("LabVIEW Object", view.text(6, 0));
    try testing.expect(!view.column(.present)[7].clients);
    try testing.expectEqual(0, view.words(7).len);
    try expectFault(.body, 8, poolOf(1, &bare(.refnum, &.{0}), &.{}), .{ .frame = .pool });
}

test "tags, measurement data, pointers and polymorphic VIs give their word" {
    const view: TypeView = try .pool(poolOf(5, &(bare(.tag, &(unbounded ++ [_]u8{ 0, 4, 5, 6 })) ++ bare(.measure_data, &.{ 0, 3 }) ++ bare(.ptr_to, &.{ 0, 1 }) ++
        bare(.poly_vi, &.{ 0, 0, 1, 2 }) ++ bare(.c_string, &.{})), &.{}));
    defer view.deinit();
    try testing.expectEqualSlices(u32, &.{ 4, 3, 1, 0x102, 0 }, view.column(.value));
    try testing.expectEqualSlices(u8, &.{ 5, 6 }, view.undecoded(0));
    try expectFault(.body, 8, poolOf(1, &bare(.tag, &unbounded), &.{}), .{ .frame = .pool });
    try expectFault(.body, 8, poolOf(1, &bare(.measure_data, &.{0}), &.{}), .{ .frame = .pool });
    try expectFault(.body, 8, poolOf(1, &bare(.ptr_to, &.{}), &.{}), .{ .frame = .pool });
    try expectFault(.body, 8, poolOf(1, &bare(.poly_vi, &.{ 0, 0, 1 }), &.{}), .{ .frame = .pool });
    try expectFault(.body, 8, poolOf(1, &bare(.string, &.{ 0, 1 }), &.{}), .{ .frame = .pool });
}

test "the top-level list follows the descriptors and must end the pool; the count and each length word must fit" {
    const view: TypeView = try .pool(poolOf(2, &(bare(.string, &unbounded) ++ bare(.boolean, &.{})), &.{ 1, 0, 1 }));
    defer view.deinit();
    const pools = view.doc.tables.type_pool;
    try testing.expectEqualSlices(u32, &.{ 1, 0, 1 }, view.topLevel());
    try testing.expectEqual(types.pool.descriptors, pools.items(.descriptors_at)[0]);
    try testing.expectEqual(12, pools.items(.descriptors_len)[0]);
    try testing.expectEqual(t.TypeFrame.pool, pools.items(.frame)[0]);
    try expectFault(.top_level_list, 8, &.{ 0, 0, 0, 1, 0, 4, 0, 0x21, 0, 1 }, .{ .frame = .pool });
    try expectFault(.top_level_list, 8, &.{ 0, 0, 0, 1, 0, 4, 0, 0x21, 0 }, .{ .frame = .pool });
    try expectFault(.top_level_list, 8, &.{ 0, 0, 0, 1, 0, 4, 0, 0x21, 0, 0, 0 }, .{ .frame = .pool });
    try expectFault(.truncated, 4, &.{ 0, 0, 0, 5 }, .{ .frame = .pool });
    try expectFault(.truncated, 0, &.{}, .{ .frame = .inline_pool });
    try expectFault(.descriptor_count, 4, &.{ 0x40, 0, 0, 0x10, 0, 0 }, .{ .frame = .pool });
    try expectFault(.descriptor_count, 4, &.{ 0, 0, 0, 2, 0, 4, 0, 0 }, .{ .frame = .pool });
    try expectFault(.descriptor_extent, 4, &.{ 0, 0, 0, 1, 0, 3, 0, 0, 0, 0 }, .{ .frame = .pool });
    try expectFault(.descriptor_extent, 4, &.{ 0, 0, 0, 1, 0, 9, 0, 0, 0, 0 }, .{ .frame = .pool });
    try expectFault(.descriptor_extent, 8, &.{ 0, 0, 0, 2, 0, 4, 0, 0x21, 0, 0, 0, 0 }, .{ .frame = .pool });
}

test "an inline run is counted descriptors from an offset in the inline grammar, and what follows is not read" {
    const data = [_]u8{ 0xaa, 0xbb } ++ labelled(.boolean, &.{}, "Auto Stop") ++ bare(.u32, &.{}) ++ [_]u8{ 0xcc, 0xdd, 0xee };
    const view: TypeView = try .decode(&data, .{ .frame = .inline_run, .at = 2, .count = 2 });
    defer view.deinit();
    const pools = view.doc.tables.type_pool;
    try testing.expectEqual(t.TypeFault.none, view.fault());
    try testing.expectEqual(2, pools.items(.descriptors_at)[0]);
    try testing.expectEqual(data.len - 5, pools.items(.descriptors_len)[0]);
    try testing.expectEqual(0, pools.items(.top_level_count)[0]);
    try testing.expectEqualStrings("Auto Stop", view.label(0).?);
    try testing.expect(!view.column(.present)[1].property);
    const none: TypeView = try .decode(&data, .{ .frame = .inline_run, .at = data.len, .count = 0 });
    defer none.deinit();
    try testing.expectEqual(t.TypeFault.none, none.fault());
    try testing.expectEqual(data.len, none.doc.tables.type_pool.items(.descriptors_at)[0]);
    try expectFault(.truncated, data.len, &data, .{ .frame = .inline_run, .at = data.len + 1, .count = 0 });
    try expectFault(.descriptor_count, 2, &data, .{ .frame = .inline_run, .at = 2, .count = 9 });
    try expectFault(.body_tail, 8, poolOf(1, &bare(.u32, &.{0}), &.{}), .{ .frame = .inline_pool });
}

test "a parse decodes every VCTP section, and a faulted pool leaves the rows of the others as they were" {
    const good = comptime poolOf(2, &(labelled(.i32, &.{0}, "n") ++ bare(.cluster, &.{ 0, 1, 0, 0 })), &.{ 0, 1 });
    const bad = comptime poolOf(2, &(labelled(.enum_u8, &.{ 0, 1, 1, 'a', 0 }, "e") ++ bare(.cluster, &.{ 0, 1, 0, 0, 0 })), &.{});
    const file = try buildRsrc(&.{ .{ .tag = "VCTP", .sections = &.{ good, bad, good } }, .{ .tag = "LVSR", .sections = &.{good} } });
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    const pools = doc.tables.type_pool;
    try testing.expectEqualSlices(t.TypeFault, &.{ .none, .body_tail, .none }, pools.items(.fault));
    try testing.expectEqualSlices(u32, &.{ 0, 2, 2 }, pools.items(.types_first));
    try testing.expectEqualSlices(u32, &.{ 2, 0, 2 }, pools.items(.types_count));
    try testing.expectEqualSlices(u32, &.{ 1, 3, 4 }, pools.items(.top_level_first));
    try testing.expectEqual(4, doc.tables.type.len);
    try testing.expectEqual(6, doc.tables.type_word.len);
    try testing.expectEqual(0, doc.tables.type_text.len);
    for (pools.items(.section)) |section| try testing.expectEqual(lw.catalogue.BlockTag.vctp.word(), doc.tables.section.items(.tag)[@backingInt(section)]);
}

fn expectEncoded(expected: []const u8, given: types.Descriptor) !void {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try out.append(gpa, 0xee);
    try types.encode(gpa, &out, given);
    try testing.expectEqualSlices(u8, expected, out.items[1..]);
    try testing.expectEqual(expected.len, types.encodedLen(given));
}

test "a descriptor is encoded as its length word, flags, code, body and padded label" {
    try expectEncoded(&bare(.void_type, &.{}), .{ .code = .void_type });
    try expectEncoded(&labelled(.boolean, &.{}, "status"), .{ .code = .boolean, .label = "status" });
    try expectEncoded(&descriptor(Code.i32.byte(), 0x41, &([_]u8{7} ++ pascal("x"))), .{ .code = .i32, .flags = 1, .label = "x", .body = .{ .numeric = 7 } });
    try expectEncoded(&bare(.string, &unbounded), .{ .code = .string, .body = .{ .string = types.unbounded_length } });
    try expectEncoded(&bare(.enum_u16, &([_]u8{ 0, 2, 6 } ++ "Rising".* ++ [_]u8{7} ++ "Falling".* ++ [_]u8{ 0, 5 })), .{ .code = .enum_u16, .body = .{ .enumeration = .{ .items = &.{ "Rising", "Falling" }, .property = 5 } } });
    try expectEncoded(&bare(.enum_u8, &.{ 0, 1, 2, 'F', 'P', 0, 3 }), .{ .code = .enum_u8, .body = .{ .enumeration = .{ .items = &.{"FP"}, .property = 3 } } });
    try expectEncoded(&labelled(.array, &.{ 0, 2, 0, 0, 0, 3, 0, 0, 0, 4, 0, 1 }, "grid"), .{ .code = .array, .label = "grid", .body = .{ .array = .{ .dimensions = &.{ 3, 4 }, .element = 1 } } });
    try expectEncoded(&labelled(.cluster, &.{ 0, 2, 0, 0, 0, 1 }, "pair"), .{ .code = .cluster, .label = "pair", .body = .{ .cluster = &.{ 0, 1 } } });
    try expectEncoded(&bare(.function, &.{ 0, 2, 0, 1, 0, 0, 9, 9 }), .{ .code = .function, .body = .{ .function = .{ .parameters = &.{ 1, 0 }, .trailer = &.{ 9, 9 } } } });
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    const long: [bytes.max_pascal_len + 1]u8 = @splat('a');
    try testing.expectError(error.TooLong, types.encode(gpa, &out, .{ .code = .boolean, .label = &long }));
    try testing.expectError(error.TooLong, types.encode(gpa, &out, .{ .code = .enum_u8, .body = .{ .enumeration = .{ .items = &.{&long} } } }));
    const many: [std.math.maxInt(u16) / 2]u16 = @splat(0);
    try testing.expectError(error.TooLong, types.encode(gpa, &out, .{ .code = .cluster, .body = .{ .cluster = &many } }));
    try testing.expectEqual(0, out.items.len);
}

fn expectSpec(expected: types.SpecError![]const u8, spec: t.TypeSpec, words: []const u32, blob: []const u8) !void {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    const result = types.encodeSpec(gpa, &out, spec, words, blob);
    if (expected) |encoded| {
        try result;
        try testing.expectEqualSlices(u8, encoded, out.items);
    } else |err| {
        try testing.expectError(err, result);
        try testing.expectEqual(0, out.items.len);
    }
}

fn specOf(code: Code) t.TypeSpec {
    return .{ .code = code.byte(), .flags = 0, .value = 0, .words = 0, .texts = 0, .labelled = 0, .trailer_len = 0 };
}

test "a flat spec encodes the descriptor of its code, and one its code cannot take is refused" {
    var spec = specOf(.i32);
    spec.value = 7;
    spec.labelled = 1;
    spec.flags = 1;
    try expectSpec(&descriptor(Code.i32.byte(), 0x41, &([_]u8{7} ++ pascal("x"))), spec, &.{}, &.{ 1, 'x' });
    try expectSpec(error.BadTypeSpec, spec, &.{}, &.{ 2, 'x' });
    try expectSpec(error.BadTypeSpec, spec, &.{}, &.{ 1, 'x', 0 });
    try expectSpec(error.BadTypeSpec, spec, &.{}, &.{});
    spec.flags = types.flag.label;
    try expectSpec(error.BadTypeSpec, spec, &.{}, &.{ 1, 'x' });
    spec = specOf(.i32);
    spec.value = 0x100;
    try expectSpec(error.BadTypeSpec, spec, &.{}, &.{});
    spec = specOf(.i32);
    spec.words = 1;
    try expectSpec(error.BadTypeSpec, spec, &.{0}, &.{});
    try expectSpec(&bare(.boolean, &.{}), specOf(.boolean), &.{}, &.{});
    spec = specOf(.boolean);
    spec.value = 1;
    try expectSpec(error.BadTypeSpec, spec, &.{}, &.{});
    spec = specOf(.string);
    spec.value = types.unbounded_length;
    try expectSpec(&bare(.string, &unbounded), spec, &.{}, &.{});
    spec = specOf(.enum_u16);
    spec.texts = 2;
    spec.value = 5;
    spec.labelled = 1;
    try expectSpec(&labelled(.enum_u16, &([_]u8{ 0, 2, 6 } ++ "Rising".* ++ [_]u8{7} ++ "Falling".* ++ [_]u8{ 0, 5 }), "Edge"), spec, &.{}, &([_]u8{6} ++ "Rising".* ++ [_]u8{7} ++ "Falling".* ++ [_]u8{4} ++ "Edge".*));
    spec = specOf(.array);
    spec.words = 2;
    spec.value = 1;
    try expectSpec(&bare(.array, &([_]u8{ 0, 2 } ++ unbounded ++ [_]u8{ 0, 0, 0, 3, 0, 1 })), spec, &.{ types.unbounded_length, 3 }, &.{});
    spec.value = 0x10000;
    try expectSpec(error.BadTypeSpec, spec, &.{ 1, 3 }, &.{});
    spec = specOf(.cluster);
    spec.words = 2;
    try expectSpec(&bare(.cluster, &.{ 0, 2, 0, 0, 0, 1 }), spec, &.{ 0, 1 }, &.{});
    try expectSpec(error.BadTypeSpec, spec, &.{ 0, 0x10000 }, &.{});
    try expectSpec(error.BadTypeSpec, spec, &.{0}, &.{});
    spec = specOf(.function);
    spec.words = 2;
    spec.trailer_len = 2;
    try expectSpec(&bare(.function, &.{ 0, 2, 0, 1, 0, 0, 9, 8 }), spec, &.{ 1, 0 }, &.{ 9, 8 });
    spec = specOf(.cluster);
    spec.trailer_len = 1;
    try expectSpec(error.BadTypeSpec, spec, &.{}, &.{9});
    for ([_]Code{ .refnum, .type_def, .tag, .unit_dbl, .measure_data, .ptr_to, .poly_vi, .fixed_point }) |code| try expectSpec(error.BadTypeSpec, specOf(code), &.{}, &.{});
    spec = specOf(.cluster);
    spec.words = std.math.maxInt(u16) / 2;
    const many: [std.math.maxInt(u16) / 2]u32 = @splat(0);
    try expectSpec(error.TypeTooLong, spec, &many, &.{});
    spec = specOf(.cluster);
    spec.code = 0x150;
    try expectSpec(error.BadTypeSpec, spec, &.{}, &.{});
    spec = specOf(.enum_u16);
    spec.texts = std.math.maxInt(u32);
    var none: testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    var unwritten: std.ArrayList(u8) = .empty;
    try testing.expectError(error.BadTypeSpec, types.encodeSpec(none.allocator(), &unwritten, spec, &.{}, &.{ 1, 'a' }));
}

fn expectEdit(expected: types.EditError![]const u8, data: []const u8, edit: types.PoolEdit) !void {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    const result = types.editPool(gpa, &out, data, edit);
    if (expected) |edited| {
        try result;
        try testing.expectEqualSlices(u8, edited, out.items);
    } else |err| {
        try testing.expectError(err, result);
        try testing.expectEqual(0, out.items.len);
    }
}

test "a pool edit appends or replaces a descriptor or rewrites the top-level list, and refuses what does not fit" {
    const one = comptime bare(.boolean, &.{});
    const two = comptime labelled(.i32, &.{0}, "n");
    const three = comptime bare(.cluster, &.{ 0, 1, 0, 0 });
    const before = comptime poolOf(2, &(one ++ two), &.{ 1, 0 });
    try expectEdit(poolOf(3, &(one ++ two ++ three), &.{ 1, 0 }), before, .{ .append = &three });
    try expectEdit(poolOf(2, &(three ++ two), &.{ 1, 0 }), before, .{ .replace = .{ .index = 0, .descriptor = &three } });
    try expectEdit(poolOf(2, &(one ++ one), &.{ 1, 0 }), before, .{ .replace = .{ .index = 1, .descriptor = &one } });
    try expectEdit(poolOf(2, &(one ++ two), &.{ 0, 1, 1 }), before, .{ .top_level = &.{ 0, 1, 1 } });
    try expectEdit(poolOf(2, &(one ++ two), &.{}), before, .{ .top_level = &.{} });
    try expectEdit(poolOf(1, &three, &.{}), poolOf(0, &.{}, &.{}), .{ .append = &three });
    try expectEdit(error.BadTypeEdit, before, .{ .replace = .{ .index = 2, .descriptor = &three } });
    try expectEdit(error.BadTypeEdit, before, .{ .append = three[0 .. three.len - 1] });
    try expectEdit(error.BadTypeEdit, before, .{ .append = &.{ 0, 3, 0 } });
    try expectEdit(error.BadTypeEdit, before, .{ .top_level = &.{std.math.maxInt(u16) + 1} });
    try expectEdit(error.BadTypeEdit, before[0 .. before.len - 1], .{ .append = &three });
    try expectEdit(error.BadTypeEdit, &.{ 0, 0, 0, 9, 0, 0 }, .{ .top_level = &.{} });
    try expectEdit(error.BadTypeEdit, &.{ 0, 0, 0, 1, 0, 3, 0, 0, 0, 0 }, .{ .top_level = &.{} });
    try expectEdit(error.BadTypeEdit, &.{ 0, 0, 0 }, .{ .top_level = &.{} });
}

test "every encoder writes the descriptor the decoder reads back from a pool it was appended to" {
    const given = [_]types.Descriptor{
        .{ .code = .boolean, .label = "status" },
        .{ .code = .i32, .label = "code", .body = .{ .numeric = 0 } },
        .{ .code = .string, .label = "source", .body = .{ .string = types.unbounded_length } },
        .{ .code = .cluster, .label = "error out", .body = .{ .cluster = &.{ 0, 1, 2 } } },
        .{ .code = .enum_u32, .label = "location", .body = .{ .enumeration = .{ .items = &.{ "both", "start", "end" } } } },
        .{ .code = .array, .body = .{ .array = .{ .dimensions = &.{ types.unbounded_length, 3 }, .element = 1 } } },
        .{ .code = .void_type },
        .{ .code = .function, .body = .{ .function = .{ .parameters = &.{ 3, 4, 5, 6 }, .trailer = &.{ 3, 0, 0, 0x78 } } } },
        .{ .code = .variant },
        .{ .code = .path, .label = "where", .body = .{ .string = types.unbounded_length } },
        .{ .code = .c_string },
        .{ .code = .u8, .flags = 0x80, .body = .{ .numeric = 1 } },
    };
    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(gpa);
    try body.appendSlice(gpa, poolOf(0, &.{}, &.{}));
    var one: std.ArrayList(u8) = .empty;
    defer one.deinit(gpa);
    var next: std.ArrayList(u8) = .empty;
    defer next.deinit(gpa);
    for (given) |each| {
        one.clearRetainingCapacity();
        next.clearRetainingCapacity();
        try types.encode(gpa, &one, each);
        try types.editPool(gpa, &next, body.items, .{ .append = one.items });
        std.mem.swap(std.ArrayList(u8), &body, &next);
    }
    next.clearRetainingCapacity();
    try types.editPool(gpa, &next, body.items, .{ .top_level = &.{7} });
    const view: TypeView = try .pool(next.items);
    defer view.deinit();
    try testing.expectEqual(t.TypeFault.none, view.fault());
    try testing.expectEqualSlices(u32, &.{7}, view.topLevel());
    try testing.expectEqual(given.len, view.doc.tables.type.len);
    for (given, 0..) |each, row| {
        try testing.expectEqual(each.code.byte(), view.column(.code)[row]);
        try testing.expectEqual(each.flags | if (each.label == null) @as(u8, 0) else types.flag.label, view.column(.flags)[row]);
        if (each.label) |label| try testing.expectEqualStrings(label, view.label(row).?) else try testing.expectEqual(null, view.label(row));
    }
    try testing.expectEqualSlices(u32, &.{ 0, 1, 2 }, view.words(3));
    try testing.expectEqualStrings("start", view.text(4, 1));
    try testing.expectEqualSlices(u32, &.{ types.unbounded_length, 3 }, view.words(5));
    try testing.expectEqual(1, view.column(.value)[5]);
    try testing.expectEqualSlices(u32, &.{ 3, 4, 5, 6 }, view.words(7));
    try testing.expectEqualSlices(u8, &.{ 3, 0, 0, 0x78 }, view.undecoded(7));
    try testing.expectEqual(1, view.column(.value)[11]);
    for (0..given.len) |row| {
        if (row != 7) try testing.expectEqual(0, view.undecoded(row).len);
    }
}

const type_map = @import("type_map.zig");

fn parseSection(tag: *const [4]u8, body: []const u8) !lw.Doc {
    return parseHeapWith(tag, body, .{ .heaps = false });
}

fn expectMapFault(expected: t.TypeMapFault, at: u32, body: []const u8) !void {
    const doc = try parseSection("TM80", body);
    defer doc.deinit(gpa);
    const maps = doc.tables.type_map;
    try testing.expectEqualSlices(t.TypeMapFault, &.{expected}, maps.items(.fault));
    try testing.expectEqual(at, maps.items(.fault_at)[0]);
    try testing.expectEqual(0, maps.items(.entries_count)[0] + maps.items(.index_shift)[0] + doc.tables.type_map_entry.len);
}

fn expectHeap(form: t.TypeHeapForm, fault: t.TypeHeapFault, at: u32, body: []const u8) !void {
    const doc = try parseSection("DTHP", body);
    defer doc.deinit(gpa);
    const heaps = doc.tables.type_heap;
    try testing.expectEqualSlices(t.TypeHeapForm, &.{form}, heaps.items(.form));
    try testing.expectEqualSlices(t.TypeHeapFault, &.{fault}, heaps.items(.fault));
    try testing.expectEqual(at, heaps.items(.fault_at)[0]);
}

test "a packed word is two bytes, or four with the high bit set and the value in the low 31 bits" {
    try testing.expectEqual(type_map.Word{ .value = 0x7fff, .end = 3 }, type_map.packedWord(&.{ 9, 0x7f, 0xff }, 1).?);
    try testing.expectEqual(type_map.Word{ .value = 0xd001, .end = 4 }, type_map.packedWord(&.{ 0x80, 0, 0xd0, 1 }, 0).?);
    try testing.expectEqual(type_map.Word{ .value = 0x7fffffff, .end = 4 }, type_map.packedWord(&.{ 0xff, 0xff, 0xff, 0xff }, 0).?);
    try testing.expectEqual(null, type_map.packedWord(&.{ 0x80, 0, 0xd0 }, 0));
    try testing.expectEqual(null, type_map.packedWord(&.{ 0, 1, 2 }, 2));
    try testing.expectEqual(null, type_map.packedWord(&.{}, 0));
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    for ([_]u32{ 0, 0x7fff, 0x8000, 0x7fffffff }) |value| try type_map.putPackedWord(gpa, &out, value);
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0x7f, 0xff, 0x80, 0, 0x80, 0, 0xff, 0xff, 0xff, 0xff }, out.items);
}

test "an indexed type map is a count, an index shift and one flag word per entry, and must tile its body" {
    const doc = try parseSection("TM80", &.{ 0, 3, 0, 4, 0x80, 0, 0xd0, 0, 0x20, 0, 0x80, 0, 0xd0, 1 });
    defer doc.deinit(gpa);
    const maps = doc.tables.type_map;
    try testing.expectEqualSlices(t.TypeMapForm, &.{.indexed}, maps.items(.form));
    try testing.expectEqualSlices(t.TypeMapFault, &.{.none}, maps.items(.fault));
    try testing.expectEqualSlices(u32, &.{4}, maps.items(.index_shift));
    try testing.expectEqualSlices(t.OptionalTypePoolId, &.{.none}, maps.items(.pool));
    try testing.expectEqualSlices(u32, &.{ 0xd000, 0x2000, 0xd001 }, doc.tables.type_map_entry.items(.flags));
    try testing.expectEqualSlices(u32, &.{ 0, 0, 0 }, doc.tables.type_map_entry.items(.type_index));
    try testing.expectEqual(0, doc.tables.type_pool.len);
    try expectMapFault(.word, 4, &.{ 0, 3, 0, 4, 0x80, 0 });
    try expectMapFault(.word, 2, &.{ 0, 0 });
    try expectMapFault(.word, 6, &.{ 0, 2, 0, 4, 0x20, 0 });
    try expectMapFault(.count, 0, &.{ 0x80, 0, 0 });
    try expectMapFault(.count, 0, &.{ 0, 3, 0, 4 });
    try expectMapFault(.tail, 6, &.{ 0, 1, 0, 4, 0x20, 0, 9 });
    try expectMapFault(.truncated, 1, &.{0});
    try expectMapFault(.truncated, 0, &.{});
    const empty = try parseSection("TM80", &.{ 0, 0, 0 });
    defer empty.deinit(gpa);
    try testing.expectEqualSlices(t.TypeMapFault, &.{.word}, empty.tables.type_map.items(.fault));
}

test "an inline type map holds its descriptors behind a zero word, then entries that each name one" {
    const descriptors = comptime labelled(.boolean, &.{}, "Boolean") ++ labelled(.u32, &.{}, "flg");
    const body = [_]u8{ 0, 0, 0, 2 } ++ descriptors ++ [_]u8{ 0, 3, 0, 0, 0x10, 0, 0, 1, 0x20, 0, 0, 1, 0x80, 8, 0, 0 };
    const doc = try parseSection("TM80", &body);
    defer doc.deinit(gpa);
    const maps = doc.tables.type_map;
    const pools = doc.tables.type_pool;
    try testing.expectEqualSlices(t.TypeMapForm, &.{.inlined}, maps.items(.form));
    try testing.expectEqualSlices(t.TypeMapFault, &.{.none}, maps.items(.fault));
    try testing.expectEqualSlices(t.OptionalTypePoolId, &.{@fromBackingInt(0)}, maps.items(.pool));
    try testing.expectEqualSlices(t.TypeFrame, &.{.inline_run}, pools.items(.frame));
    try testing.expectEqualSlices(u32, &.{ type_map.inline_form.descriptors, descriptors.len }, &.{ pools.items(.descriptors_at)[0], pools.items(.descriptors_len)[0] });
    const types_rows = doc.tables.type;
    try testing.expectEqualStrings("Boolean", body[types_rows.items(.label_at)[0]..][0..types_rows.items(.label_len)[0]]);
    try testing.expectEqualStrings("flg", body[types_rows.items(.label_at)[1]..][0..types_rows.items(.label_len)[1]]);
    try testing.expectEqualSlices(u32, &.{ 0, 1, 1 }, doc.tables.type_map_entry.items(.type_index));
    try testing.expectEqualSlices(u32, &.{ 0x1000, 0x2000, 0x80000 }, doc.tables.type_map_entry.items(.flags));
    const one = comptime [_]u8{ 0, 0, 0, 1 } ++ bare(.boolean, &.{});
    try expectMapFault(.entry_index, 10, &(one ++ [_]u8{ 0, 1, 0, 2, 0, 0 }));
    try expectMapFault(.entry_index, 14, &(one ++ [_]u8{ 0, 2, 0, 0, 0, 0, 0, 1, 0, 0 }));
    try expectMapFault(.count, 8, &one);
    try expectMapFault(.count, 8, &(one ++ [_]u8{ 0, 2, 0, 0, 0, 0 }));
    try expectMapFault(.word, 12, &(one ++ [_]u8{ 0, 1, 0, 0, 0x80, 0 }));
    try expectMapFault(.tail, 14, &(one ++ [_]u8{ 0, 1, 0, 0, 0, 0, 7, 7, 7, 7 }));
    try expectMapFault(.descriptors, 4, &.{ 0, 0, 0, 1, 0, 3, 0, 0x21 });
    try expectMapFault(.descriptors, 4, &.{ 0, 0, 0, 9, 0, 4, 0, 0x21 });
    const faulted = try parseSection("TM80", &.{ 0, 0, 0, 1, 0, 3, 0, 0x21 });
    defer faulted.deinit(gpa);
    try testing.expectEqualSlices(t.TypeFault, &.{.descriptor_extent}, faulted.tables.type_pool.items(.fault));
    try testing.expectEqualSlices(t.OptionalTypePoolId, &.{@fromBackingInt(0)}, faulted.tables.type_map.items(.pool));
}

test "a data-type heap table is one word, two words, an inline pool whose top-level list is its entries, or retained" {
    const compact = try parseSection("DTHP", &.{ 0, 0x17, 0, 4 });
    defer compact.deinit(gpa);
    try testing.expectEqualSlices(t.TypeHeapForm, &.{.compact}, compact.tables.type_heap.items(.form));
    try testing.expectEqualSlices(u32, &.{ 0x17, 4 }, &.{ compact.tables.type_heap.items(.heap_type_count)[0], compact.tables.type_heap.items(.first_top_level_index)[0] });
    const word = try parseSection("DTHP", &.{ 0x12, 0x34 });
    defer word.deinit(gpa);
    try testing.expectEqualSlices(t.TypeHeapForm, &.{.word}, word.tables.type_heap.items(.form));
    try testing.expectEqualSlices(u32, &.{ 0x1234, 0 }, &.{ word.tables.type_heap.items(.heap_type_count)[0], word.tables.type_heap.items(.first_top_level_index)[0] });
    const body = [_]u8{ 0, 0, 0, 1 } ++ labelled(.boolean, &.{}, "Auto Stop") ++ [_]u8{ 0, 2, 0, 0, 0, 0 };
    const inlined = try parseSection("DTHP", &body);
    defer inlined.deinit(gpa);
    const pools = inlined.tables.type_pool;
    try testing.expectEqualSlices(t.TypeHeapForm, &.{.inlined}, inlined.tables.type_heap.items(.form));
    try testing.expectEqualSlices(t.TypeHeapFault, &.{.none}, inlined.tables.type_heap.items(.fault));
    try testing.expectEqualSlices(t.OptionalTypePoolId, &.{@fromBackingInt(0)}, inlined.tables.type_heap.items(.pool));
    try testing.expectEqualSlices(t.TypeFrame, &.{.inline_pool}, pools.items(.frame));
    try testing.expectEqualStrings("Auto Stop", body[inlined.tables.type.items(.label_at)[0]..][0..inlined.tables.type.items(.label_len)[0]]);
    try testing.expectEqualSlices(u32, &.{ 0, 0 }, inlined.tables.type_word.items(.value)[pools.items(.top_level_first)[0]..][0..pools.items(.top_level_count)[0]]);
    try expectHeap(.retained, .none, 0, &([_]u8{ 0, 0, 0, 1 } ++ bare(.boolean, &.{})));
    try expectHeap(.retained, .none, 0, &([_]u8{ 0, 0, 0, 0 } ++ "DTHP".* ++ [_]u8{ 0, 0, 0, 0x44 }));
    try expectHeap(.retained, .none, 0, &([_]u8{ 0, 1, 0, 1 } ++ bare(.boolean, &.{}) ++ [_]u8{ 0, 0 }));
    try expectHeap(.retained, .none, 0, &.{ 0, 0, 0 });
    try expectHeap(.retained, .truncated, 1, &.{0});
    try expectHeap(.inlined, .entry_index, 12, &([_]u8{ 0, 0, 0, 1 } ++ bare(.boolean, &.{}) ++ [_]u8{ 0, 2, 0, 0, 0, 1 }));
    try expectHeap(.inlined, .descriptors, 8, &([_]u8{ 0, 0, 0, 1 } ++ bare(.u32, &.{0}) ++ [_]u8{ 0, 0 }));
    try expectHeap(.inlined, .none, 0, &.{ 0, 0, 0, 0, 0, 0 });
}

test "a parse decodes the pools, then the type maps, then the data-type heap tables, each in section order" {
    const pool = comptime poolOf(1, &bare(.boolean, &.{}), &.{ 0, 0 });
    const inline_map = comptime [_]u8{ 0, 0, 0, 1 } ++ bare(.i32, &.{}) ++ [_]u8{ 0, 1, 0, 0, 0x20, 0 };
    const inline_heap = comptime [_]u8{ 0, 0, 0, 1 } ++ bare(.dbl, &.{}) ++ [_]u8{ 0, 1, 0, 0 };
    const file = try buildRsrc(&.{
        .{ .tag = "DTHP", .sections = &.{ &inline_heap, &.{ 0, 1, 0, 2 } } },
        .{ .tag = "TM80", .sections = &.{ &.{ 0, 1, 0, 1, 0x20, 0 }, &inline_map, &.{0} } },
        .{ .tag = "VCTP", .sections = &.{pool} },
    });
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    const tables = &doc.tables;
    try testing.expectEqualSlices(t.TypeFrame, &.{ .pool, .inline_run, .inline_pool }, tables.type_pool.items(.frame));
    try testing.expectEqualSlices(u8, &.{ Code.boolean.byte(), Code.i32.byte(), Code.dbl.byte() }, tables.type.items(.code));
    try testing.expectEqualSlices(t.TypeMapForm, &.{ .indexed, .inlined, .indexed }, tables.type_map.items(.form));
    try testing.expectEqualSlices(t.TypeMapFault, &.{ .none, .none, .truncated }, tables.type_map.items(.fault));
    try testing.expectEqualSlices(u32, &.{ 0, 1, 2 }, tables.type_map.items(.entries_first));
    try testing.expectEqualSlices(u32, &.{ 1, 1, 0 }, tables.type_map.items(.entries_count));
    try testing.expectEqualSlices(t.OptionalTypePoolId, &.{ .none, @fromBackingInt(1), .none }, tables.type_map.items(.pool));
    try testing.expectEqualSlices(t.TypeHeapForm, &.{ .inlined, .compact }, tables.type_heap.items(.form));
    try testing.expectEqualSlices(t.OptionalTypePoolId, &.{ @fromBackingInt(2), .none }, tables.type_heap.items(.pool));
    for (tables.type_map.items(.section)) |section| try testing.expectEqual(lw.catalogue.BlockTag.tm80.word(), tables.section.items(.tag)[@backingInt(section)]);
    for (tables.type_heap.items(.section)) |section| try testing.expectEqual(lw.catalogue.BlockTag.dthp.word(), tables.section.items(.tag)[@backingInt(section)]);
}

test "type map sections that share one body are decoded no further than the file holds" {
    var body: [2 * 600 + 4]u8 = @splat(0);
    body[0] = 600 >> 8;
    body[1] = 600 & 0xff;
    body[3] = 1;
    const copies = 24;
    const file = try aliasedSections("TM80", &body, copies);
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    const decoded = file.len / body.len;
    try testing.expect(decoded >= 1 and decoded < copies);
    try testing.expectEqual(decoded, doc.tables.type_map.len);
    try testing.expectEqual(decoded * 600, doc.tables.type_map_entry.len);
}

const data_space = @import("data_space.zig");
const builder = @import("builder.zig");

const Part = struct {
    tag: *const [4]u8,
    body: []const u8,
    index: u32 = 0,
};

fn looseDoc(parts: []const Part) !lw.Doc {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    var sections: std.ArrayList(lw.LooseSection) = .empty;
    defer sections.deinit(gpa);
    for (parts) |part| {
        try sections.append(gpa, .{ .tag = tagWord(part.tag), .index = part.index, .sec_rel = 0, .stored_at = @intCast(file.items.len), .stored_len = @intCast(part.body.len), .body_at = @intCast(file.items.len), .body_len = @intCast(part.body.len), .compressed = 0 });
        try file.appendSlice(gpa, part.body);
    }
    return lw.Doc.fromSections(gpa, file.items, &.{}, sections.items, .{ .heaps = false });
}

fn word32(comptime value: u32) [4]u8 {
    return .{ @truncate(value >> 24), @truncate(value >> 16), @truncate(value >> 8), @truncate(value) };
}

fn countedText(comptime text: []const u8) [4 + text.len]u8 {
    return word32(text.len) ++ text[0..text.len].*;
}

fn indexedMap(comptime flags: []const u16) [4 + 2 * flags.len]u8 {
    var body: [4 + 2 * flags.len]u8 = undefined;
    body[0..4].* = .{ 0, @intCast(flags.len), 0, 1 };
    for (flags, 0..) |flag, i| body[4 + 2 * i ..][0..2].* = .{ @truncate(flag >> 8), @truncate(flag) };
    return body;
}

const lv20 = [_]u8{ 0x20, 0x00, 0x80, 0x00 };
const lv8_5 = [_]u8{ 0x08, 0x50, 0x80, 0x00 };

fn variantOf(comptime top_level: u16, comptime value: []const u8, comptime attributes: u32, comptime rest: []const u8) [4 + 2 + value.len + 4 + rest.len]u8 {
    return lv20 ++ [_]u8{ @truncate(top_level >> 8), @truncate(top_level) } ++ value[0..value.len].* ++ word32(attributes) ++ rest[0..rest.len].*;
}

const space_pool = poolOf(10, &(labelled(.i32, &.{0}, "n") ++ labelled(.string, &unbounded, "s") ++ labelled(.cluster, &.{ 0, 2, 0, 0, 0, 1 }, "c") ++
    labelled(.array, &.{ 0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0 }, "a") ++ labelled(.variant, &.{}, "v") ++ labelled(.boolean, &.{}, "b") ++
    labelled(.cluster, &.{ 0, 4, 0, 0, 0, 1, 0, 0, 0, 5 }, "history") ++ labelled(.measure_data, &.{ 0, 6 }, "t0") ++
    labelled(.refnum, &.{ 0, 14 }, "visa") ++ labelled(.path, &unbounded, "p")), &.{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9 });

const SlotRow = struct { u32, u32, u32 };

fn spaceOf(version: []const u8, map: []const u8, body: []const u8) !lw.Doc {
    return looseDoc(&.{ .{ .tag = "vers", .body = version }, .{ .tag = "VCTP", .body = space_pool }, .{ .tag = "TM80", .body = map }, .{ .tag = "DFDS", .body = body } });
}

fn expectSlots(expected: []const SlotRow, version: []const u8, comptime flags: []const u16, body: []const u8) !void {
    const doc = try spaceOf(version, &indexedMap(flags), body);
    defer doc.deinit(gpa);
    const spaces = doc.tables.data_space;
    const slots = doc.tables.data_space_slot;
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.none}, spaces.items(.fault));
    try testing.expectEqual(expected.len, slots.len);
    for (expected, slots.items(.entry), slots.items(.top_level), slots.items(.bytes_at), slots.items(.bytes_len)) |want, entry, top_level, at, len| {
        try testing.expectEqual(want, SlotRow{ entry, at, len });
        try testing.expectEqual(entry, top_level);
    }
}

fn expectSpaceFault(expected: t.DataSpaceFault, at: u32, comptime flags: []const u16, body: []const u8) !void {
    const doc = try spaceOf(&lv20, &indexedMap(flags), body);
    defer doc.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{expected}, doc.tables.data_space.items(.fault));
    try testing.expectEqual(at, doc.tables.data_space.items(.fault_at)[0]);
    try testing.expectEqual(0, doc.tables.data_space_slot.len);
}

test "a version word is a decimal major byte and a minor nibble" {
    const version: data_space.Version = .of(0x20508000);
    try testing.expectEqual(data_space.Version{ .major = 20, .minor = 5 }, version);
    try testing.expect(version.isAtLeast(.{ .major = 20, .minor = 5 }) and version.isAtLeast(.{ .major = 8, .minor = 6 }));
    try testing.expect(!version.isAtLeast(.{ .major = 20, .minor = 6 }) and !version.isAtLeast(.{ .major = 21, .minor = 0 }));
}

test "each stored entry of a data space is one slot laid out by its type; unstored and special entries take none" {
    try expectSlots(&.{ .{ 0, 0, 4 }, .{ 1, 4, 7 } }, &lv20, &.{ 0x2000, 0x2000 }, &(word32(7) ++ countedText("abc")));
    try expectSlots(&.{ .{ 1, 0, 4 }, .{ 3, 4, 8 } }, &lv20, &.{ 0x0008, 0x2000, 0x0400, 0x2000, 0x0800 }, &(countedText("") ++ word32(1) ++ word32(5)));
    try expectSlots(&.{.{ 0, 0, 4 }}, &lv20, &.{0x0001}, &word32(9));
    try expectSlots(&.{.{ 2, 0, 10 }}, &lv20, &.{ 0, 0, 0x2000 }, &(word32(1) ++ countedText("xy")));
    try expectSlots(&.{.{ 3, 0, 12 }}, &lv20, &.{ 0, 0, 0, 0x2000 }, &(word32(2) ++ word32(5) ++ word32(6)));
    const attribute = comptime countedText("key") ++ variantOf(0, &.{}, 0, &.{});
    try expectSlots(&.{.{ 4, 0, 6 + 6 + 4 + 7 + 10 }}, &lv20, &.{ 0, 0, 0, 0, 0x2000 }, &variantOf(2, &countedText("hi"), 1, &attribute));
    try expectSlots(&.{.{ 4, 0, 10 }}, &lv20, &.{ 0, 0, 0, 0, 0x2000 }, &variantOf(0, &.{}, 0, &.{}));
    try expectSlots(&.{.{ 5, 0, 1 }}, &lv20, &.{ 0, 0, 0, 0, 0, 0x2000 }, &.{1});
    try expectSlots(&.{.{ 7, 11, 16 }}, &lv20, &.{ 0, 0, 0, 0, 0, 0, 0x0010, 0x2000 }, &(countedText("m1") ++ word32(3) ++ [_]u8{1} ++ @as([16]u8, @splat(0))));
    try expectSlots(&.{.{ 7, 0, 16 }}, &lv20, &.{ 0, 0, 0, 0, 0, 0, 0x0204, 0x2000 }, &@as([16]u8, @splat(0)));
    try expectSlots(&.{.{ 7, 0, 16 }}, &lv20, &.{ 0, 0, 0, 0, 0, 0, 0, 0x2000 }, &@as([16]u8, @splat(0)));
    try expectSlots(&.{.{ 8, 0, 9 }}, &lv20, &.{ 0, 0, 0, 0, 0, 0, 0, 0, 0x2000 }, &countedText("GPIB0"));
    try expectSlots(&.{.{ 9, 0, 10 }}, &lv20, &.{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x2000 }, &("PTH0".* ++ word32(2) ++ [_]u8{ 0, 0 }));
    try expectSlots(&.{.{ 7, 4, 16 }}, &lv8_5, &.{ 0, 0, 0, 0, 0, 0, 0x0004, 0x2000 }, &(word32(1) ++ @as([16]u8, @splat(0))));
    try expectSlots(&.{ .{ 0, 0, 4 }, .{ 7, 8, 16 } }, &lv8_5, &.{ 0x2000, 0, 0, 0, 0, 0, 0x0004, 0x2000 }, &(word32(7) ++ word32(1) ++ @as([16]u8, @splat(0))));
}

test "a data space that does not tile its body names the fault and where it lies" {
    try expectSpaceFault(.value, 0, &.{0x2000}, &.{ 0, 0 });
    try expectSpaceFault(.value, 4, &.{ 0, 0x2000 }, &(word32(4) ++ [_]u8{0x61}));
    try expectSpaceFault(.tail, 4, &.{0x2000}, &(word32(1) ++ [_]u8{0}));
    try expectSpaceFault(.entry_type, 6, &.{ 0, 0, 0, 0, 0x2000 }, &variantOf(11, &.{}, 0, &.{}));
    try expectSpaceFault(.entry_type, 0, &.{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x2000 }, &.{});
    try expectSpaceFault(.value, 0, &.{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x2000 }, &("PTH3".* ++ word32(0)));
    try expectSpaceFault(.value, 0, &.{ 0, 0, 0, 0, 0x2000 }, &.{ 0x07, 0x10, 0x80, 0, 0, 0, 0, 0, 0, 0 });
    try expectSpaceFault(.value, 4, &.{ 0, 0, 0, 0x2000 }, &word32(9));
}

test "a data space under an inline map is laid out by the descriptors of the map" {
    const map = comptime [_]u8{ 0, 0, 0, 2 } ++ bare(.u16, &.{}) ++ bare(.cluster, &.{ 0, 2, 0, 0, 0, 0 }) ++ [_]u8{ 0, 2, 0, 0, 0x20, 0, 0, 1, 0x20, 0 };
    const doc = try looseDoc(&.{ .{ .tag = "vers", .body = &lv8_5 }, .{ .tag = "TM80", .body = &map }, .{ .tag = "DFDS", .body = &.{ 1, 2, 3, 4, 5, 6 } } });
    defer doc.deinit(gpa);
    const slots = doc.tables.data_space_slot;
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.none}, doc.tables.data_space.items(.fault));
    try testing.expectEqualSlices(u32, &.{ 0, 1 }, slots.items(.top_level));
    try testing.expectEqualSlices(u32, &.{ 0, 2 }, slots.items(.bytes_at));
    try testing.expectEqualSlices(u32, &.{ 2, 4 }, slots.items(.bytes_len));
    try testing.expectEqualSlices(t.OptionalTypePoolId, &.{@fromBackingInt(0)}, doc.tables.data_space.items(.pool));
}

test "a variant saved before LabVIEW 8.6 carries its descriptors, which leave no rows behind" {
    const map = comptime [_]u8{ 0, 0, 0, 1 } ++ bare(.variant, &.{}) ++ [_]u8{ 0, 1, 0, 0, 0x20, 0 };
    const value = comptime lv8_5 ++ word32(2) ++ bare(.u16, &.{0}) ++ bare(.cluster, &.{ 0, 2, 0, 0, 0, 0 }) ++ [_]u8{ 0, 1, 0, 1, 9, 9, 9, 9 } ++ word32(0);
    const doc = try looseDoc(&.{ .{ .tag = "vers", .body = &lv8_5 }, .{ .tag = "TM80", .body = &map }, .{ .tag = "DFDS", .body = &value } });
    defer doc.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.none}, doc.tables.data_space.items(.fault));
    try testing.expectEqualSlices(u32, &.{value.len}, doc.tables.data_space_slot.items(.bytes_len));
    try testing.expectEqual(1, doc.tables.type_pool.len);
    try testing.expectEqual(1, doc.tables.type.len);
    const empty = comptime lv8_5 ++ word32(0) ++ [_]u8{ 0, 0 } ++ word32(0);
    const none = try looseDoc(&.{ .{ .tag = "vers", .body = &lv8_5 }, .{ .tag = "TM80", .body = &map }, .{ .tag = "DFDS", .body = &empty } });
    defer none.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.none}, none.tables.data_space.items(.fault));
    const stray = comptime lv8_5 ++ word32(1) ++ bare(.u16, &.{0}) ++ [_]u8{ 0, 1, 0, 1 } ++ word32(0);
    const bad = try looseDoc(&.{ .{ .tag = "vers", .body = &lv8_5 }, .{ .tag = "TM80", .body = &map }, .{ .tag = "DFDS", .body = &stray } });
    defer bad.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.entry_type}, bad.tables.data_space.items(.fault));
    try testing.expectEqual(1, bad.tables.type.len);
}

test "values that nest without end, and repeats of a value of no bytes, stop" {
    const looped = comptime poolOf(2, &(bare(.cluster, &.{ 0, 1, 0, 0 }) ++ bare(.repeated_block, &.{ 0xff, 0xff, 0xff, 0xff, 0, 0 })), &.{ 0, 1 });
    const doc = try looseDoc(&.{ .{ .tag = "vers", .body = &lv20 }, .{ .tag = "VCTP", .body = looped }, .{ .tag = "TM80", .body = &indexedMap(&.{0x2000}) }, .{ .tag = "DFDS", .body = &.{} } });
    defer doc.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.depth}, doc.tables.data_space.items(.fault));
    const voids = comptime poolOf(2, &(bare(.void_type, &.{}) ++ bare(.repeated_block, &.{ 0xff, 0xff, 0xff, 0xff, 0, 0 })), &.{ 1, 0 });
    const spun = try looseDoc(&.{ .{ .tag = "vers", .body = &lv20 }, .{ .tag = "VCTP", .body = voids }, .{ .tag = "TM80", .body = &indexedMap(&.{0x2000}) }, .{ .tag = "DFDS", .body = &.{} } });
    defer spun.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.none}, spun.tables.data_space.items(.fault));
    try testing.expectEqualSlices(u32, &.{0}, spun.tables.data_space_slot.items(.bytes_len));
}

test "a data space is paired with the map of its index, else the first, and needs a version, a map and a pool" {
    const map = comptime indexedMap(&.{0x2000});
    const other = comptime indexedMap(&.{ 0x2000, 0x2000 });
    const doc = try looseDoc(&.{
        .{ .tag = "vers", .body = &lv20 },
        .{ .tag = "VCTP", .body = space_pool },
        .{ .tag = "TM80", .body = &map },
        .{ .tag = "TM80", .body = &other, .index = 2 },
        .{ .tag = "DFDS", .body = &word32(1) },
        .{ .tag = "DFDS", .body = &(word32(1) ++ countedText("")), .index = 2 },
        .{ .tag = "DFDS", .body = &word32(1), .index = 5 },
    });
    defer doc.deinit(gpa);
    const spaces = doc.tables.data_space;
    try testing.expectEqualSlices(t.DataSpaceFault, &.{ .none, .none, .none }, spaces.items(.fault));
    try testing.expectEqualSlices(t.OptionalTypeMapId, &.{ @fromBackingInt(0), @fromBackingInt(1), @fromBackingInt(0) }, spaces.items(.map));
    try testing.expectEqualSlices(u32, &.{ 0, 1, 3 }, spaces.items(.slots_first));
    try testing.expectEqualSlices(u32, &.{ 0x20008000, 0x20008000, 0x20008000 }, spaces.items(.version));
    const unversioned = try looseDoc(&.{ .{ .tag = "VCTP", .body = space_pool }, .{ .tag = "TM80", .body = &map }, .{ .tag = "DFDS", .body = &.{} } });
    defer unversioned.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.no_version}, unversioned.tables.data_space.items(.fault));
    const short = try looseDoc(&.{ .{ .tag = "vers", .body = &.{ 0x20, 0 } }, .{ .tag = "VCTP", .body = space_pool }, .{ .tag = "TM80", .body = &map }, .{ .tag = "DFDS", .body = &.{} } });
    defer short.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.no_version}, short.tables.data_space.items(.fault));
    const poolless = try looseDoc(&.{ .{ .tag = "vers", .body = &lv20 }, .{ .tag = "TM80", .body = &map }, .{ .tag = "DFDS", .body = &.{} } });
    defer poolless.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.no_pool}, poolless.tables.data_space.items(.fault));
    const mapless = try looseDoc(&.{ .{ .tag = "vers", .body = &lv20 }, .{ .tag = "VCTP", .body = space_pool }, .{ .tag = "DFDS", .body = &.{} } });
    defer mapless.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.no_map}, mapless.tables.data_space.items(.fault));
    const broken = try looseDoc(&.{ .{ .tag = "vers", .body = &lv20 }, .{ .tag = "VCTP", .body = space_pool }, .{ .tag = "TM80", .body = &.{0} }, .{ .tag = "DFDS", .body = &.{} } });
    defer broken.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.context}, broken.tables.data_space.items(.fault));
}

fn expectBlock(expected: t.BlockFault, at: u32, comptime tag: *const [4]u8, body: []const u8) !void {
    const doc = try parseSection(tag, body);
    defer doc.deinit(gpa);
    const rows = doc.tables.block_decode;
    const layout = lw.block_layouts.layoutOf(tagWord(tag), body);
    try testing.expect(layout != .none);
    try testing.expectEqualSlices(t.BlockLayout, &.{layout}, rows.items(.layout));
    try testing.expectEqualSlices(t.BlockFault, &.{expected}, rows.items(.fault));
    try testing.expectEqual(at, rows.items(.fault_at)[0]);
    try testing.expectEqual(if (expected == .none) body.len else at, rows.items(.end)[0]);
    try testing.expectEqual(lw.blocks.decode(layout, body).fault, expected);
}

test "a fixed layout tiles a body of its size and no other" {
    try expectBlock(.none, 0, "MUID", &.{ 0x12, 0x34, 0x56, 0x78 });
    try expectBlock(.truncated, 0, "MUID", &.{ 0x12, 0x34, 0x56 });
    try expectBlock(.tail, 4, "MUID", &.{ 0, 0, 0, 1, 0 });
    try expectBlock(.truncated, 0, "MUID", &.{});
    try expectBlock(.none, 0, "CPD2", &.{ 0, 7 });
    try expectBlock(.tail, 2, "CPD2", &.{ 0, 7, 0 });
    const digest = [_]u8{ 0, 11, 22, 33, 44, 55, 66, 77, 88, 99, 110, 121, 132, 143, 154, 165 };
    inline for (.{ "RTSG", "OBSG", "CCSG" }) |tag| {
        try expectBlock(.none, 0, tag, &digest);
        try expectBlock(.truncated, 0, tag, &.{ 1, 2, 3 });
    }
    try expectBlock(.none, 0, "SCSR", &([_]u8{ 9, 0, 0, 0 } ++ digest));
    try expectBlock(.truncated, 4, "SCSR", &([_]u8{ 9, 0, 0, 0 } ++ digest[0..15].*));
    try expectBlock(.none, 0, "DLDR", &(word32(1) ++ @as([24]u8, @splat(0))));
    try expectBlock(.truncated, 0, "DLDR", &word32(1));
    try expectBlock(.tail, 28, "DLDR", &@as([29]u8, @splat(0)));
}

test "a Pascal string ends where its length byte says, inside the body" {
    try expectBlock(.none, 0, "TITL", &.{ 3, 0xff, 0x00, 0x41 });
    try expectBlock(.none, 0, "TITL", &.{0});
    try expectBlock(.extent, 0, "TITL", &.{ 5, 1, 2 });
    try expectBlock(.truncated, 0, "TITL", &.{});
    try expectBlock(.tail, 2, "TITL", &.{ 1, 0x61, 0x62 });
}

test "a view reads each field in its width and byte order, and put writes a scalar in place" {
    var muid = [_]u8{ 0x12, 0x34, 0x56, 0x78 };
    try testing.expectEqual(0x12345678, lw.blocks.View(.max_uid).init(&muid).?.get("max_uid"));
    lw.blocks.put(.max_uid, "max_uid", &muid, 0x01020304);
    try testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4 }, &muid);
    try testing.expectEqual(null, lw.blocks.View(.max_uid).init(muid[0..3]));
    try testing.expectEqual(7, lw.blocks.View(.connector_pane_data).init(&.{ 0, 7 }).?.get("type_index"));
    try testing.expectEqualStrings("Hi", lw.blocks.View(.title).init(&.{ 2, 0x48, 0x69 }).?.get("title"));
    const scsr = [_]u8{ 9, 0, 0, 0 } ++ @as([16]u8, @splat(0xab));
    const signature = lw.blocks.View(.source_signature).init(&scsr).?;
    try testing.expectEqual(9, signature.get("version"));
    try testing.expectEqualSlices(u8, scsr[4..], signature.get("digest"));
    try testing.expectEqual(4, lw.blocks.offsetOf(.source_signature, "digest"));
    const dldr = word32(1) ++ @as([20]u8, @splat(0)) ++ word32(0x0153b4e8);
    const slots = lw.blocks.View(.dldr_record).init(&dldr).?.get("slots");
    try testing.expectEqual(7, slots.len());
    try testing.expectEqual(1, slots.at(0));
    try testing.expectEqual(0x0153b4e8, slots.at(6));
}

test "a parse gives every section a row of block_decode, and only a declared tag a layout" {
    const doc = try looseDoc(&.{ .{ .tag = "MUID", .body = &word32(5) }, .{ .tag = "ZZZZ", .body = &.{ 1, 2, 3 } }, .{ .tag = "TITL", .body = &.{ 9, 1 } }, .{ .tag = "CPD2", .body = &.{ 0, 1 } } });
    defer doc.deinit(gpa);
    const rows = doc.tables.block_decode;
    try testing.expectEqualSlices(t.BlockLayout, &.{ .max_uid, .none, .title, .connector_pane_data }, rows.items(.layout));
    try testing.expectEqualSlices(t.BlockFault, &.{ .none, .none, .extent, .none }, rows.items(.fault));
    try testing.expectEqualSlices(u32, &.{ 4, 0, 0, 2 }, rows.items(.end));
    try testing.expectEqualSlices(u32, &.{ 0, 0, 0, 0 }, rows.items(.undecoded));
    try testing.expectEqual(0, doc.tables.block_item.len);
}

test "block sections that share one body are read no further than the file holds" {
    const body: [600]u8 = @splat(0);
    const copies = 24;
    const file = try aliasedSections("RTSG", &body, copies);
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    const rows = doc.tables.block_decode;
    try testing.expectEqual(doc.tables.section.len, rows.len);
    const read = file.len / body.len;
    try testing.expect(read >= 1 and read < copies);
    try testing.expectEqual(read, std.mem.count(t.BlockFault, rows.items(.fault), &.{.tail}));
    try testing.expectEqual(copies - read, std.mem.count(t.BlockFault, rows.items(.fault), &.{.unread}));
}

fn idWords(comptime ids: []const u32) [4 * ids.len]u8 {
    return if (ids.len == 0) .{} else word32(ids[0]) ++ idWords(ids[1..]);
}

fn idTable(comptime ids: []const u32) [4 * (ids.len + 1)]u8 {
    return word32(ids.len) ++ idWords(ids);
}

fn expectUndecoded(expected: u32, comptime tag: *const [4]u8, body: []const u8) !void {
    try expectBlock(.none, 0, tag, body);
    try testing.expectEqual(expected, lw.blocks.decode(lw.block_layouts.layoutOf(tagWord(tag), body), body).undecoded);
}

test "a counted run holds as many elements as its count says, and the count fits the body" {
    inline for (.{ "STRG", "HLPT" }) |tag| {
        try expectBlock(.none, 0, tag, &countedText("This VI does X"));
        try expectBlock(.none, 0, tag, &countedText(""));
        try expectBlock(.none, 0, tag, &.{ 0, 0, 0, 1, 0xff });
        try expectBlock(.extent, 0, tag, &.{ 0, 0, 0, 6, 0x41, 0x42, 0x43 });
        try expectBlock(.truncated, 0, tag, &.{ 0, 0, 0 });
        try expectBlock(.value, 4, tag, &.{ 0, 0, 0, 0, 1 });
    }
    try testing.expectEqualStrings("x", lw.blocks.View(.string_block).init(&countedText("x")).?.get("text"));
    const ids = comptime idTable(&.{ 0x1234, 0, 7 });
    try expectBlock(.none, 0, "NUID", &ids);
    const table = lw.blocks.View(.id_table).init(&ids).?;
    try testing.expectEqual(3, table.get("count"));
    try testing.expectEqual(0x1234, table.get("ids").at(0));
    try testing.expectEqual(7, table.get("ids").at(2));
    try expectBlock(.none, 0, "NUID", &idTable(&.{}));
    try expectBlock(.extent, 0, "NUID", &(word32(9999) ++ @as([8]u8, @splat(0))));
    try expectBlock(.truncated, 0, "NUID", &.{ 0, 1 });
    try expectBlock(.tail, 8, "NUID", &(idTable(&.{5}) ++ [_]u8{ 0xff, 0xff }));
    inline for (.{ "FPEx", "BDEx" }) |tag| {
        try expectBlock(.none, 0, tag, &idTable(&.{ 0, 0 }));
        try expectBlock(.extent, 0, tag, &idTable(&.{ 0, 0 })[0..11].*);
    }
    inline for (.{ "SUID", "BNID" }) |tag| {
        try expectBlock(.none, 0, tag, &idTable(&.{ 0, 0, 7, 8 }));
        try expectBlock(.value, 4, tag, &idTable(&.{ 1, 2, 3 }));
    }
    const pane = [_]u8{ 3, 0, 2, 0, 0xff, 0xff, 0, 0 };
    try expectBlock(.none, 0, "CPMp", &pane);
    const terminals = lw.blocks.View(.connector_pane_map).init(&pane).?.get("terminals");
    try testing.expectEqual(3, terminals.len());
    try testing.expectEqual(2, terminals.at(0));
    try testing.expectEqual(0xffff, terminals.at(1));
    try expectBlock(.extent, 0, "CPMp", &.{ 2, 0, 0, 0 });
}

test "a counted run of records gives each record its fields" {
    const body = word32(2) ++ [_]u8{ 0, 0, 0, 0x41, 0, 0, 0, 9, 1 } ++ [_]u8{ 0, 0, 1, 0x18, 0, 0, 0, 0x10, 3 };
    try expectUndecoded(18, "BFAL", &body);
    var entries = lw.blocks.View(.align_table).init(&body).?.get("entries");
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0x41 }, (try entries.next()).?.get("unknown0"));
    const second = (try entries.next()).?;
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0x10 }, second.get("unknown4"));
    try testing.expectEqualSlices(u8, &.{3}, second.get("unknown8"));
    try testing.expectEqual(null, try entries.next());
    var lying: [13]u8 = @splat(0);
    lying[3] = 99;
    try expectBlock(.extent, 0, "BFAL", &lying);
    try expectBlock(.truncated, 0, "BFAL", &.{ 0, 1 });
    try expectBlock(.tail, 13, "BFAL", &(word32(1) ++ @as([10]u8, @splat(0))));
}

test "a run to the end of the body is whole words, and a rising run rises" {
    const offsets = word32(1) ++ word32(2) ++ word32(9);
    try expectBlock(.none, 0, "IPSR", &offsets);
    try testing.expectEqual(9, lw.blocks.View(.offset_table).init(&offsets).?.get("offsets").at(2));
    try expectBlock(.order, 4, "IPSR", &(word32(2) ++ word32(2)));
    try expectBlock(.order, 8, "IPSR", &(word32(2) ++ word32(3) ++ word32(1)));
    inline for (.{ "CNST", "LPIN" }) |tag| {
        try expectBlock(.none, 0, tag, &(word32(0x3ae) ++ word32(0x3c4) ++ word32(0x509)));
        try expectBlock(.none, 0, tag, &.{});
        try expectBlock(.tail, 0, tag, &.{ 1, 2, 3 });
        try expectBlock(.tail, 4, tag, &.{ 0, 0, 0, 1, 2 });
        try expectBlock(.order, 4, tag, &(word32(7) ++ word32(6)));
    }
    const page: [136]u8 = @splat(0);
    try expectUndecoded(76, "PRT ", page[0..128]);
    try expectUndecoded(76, "PRT ", &page);
    try expectBlock(.tail, 128, "PRT ", page[0..130]);
    try expectBlock(.truncated, 120, "PRT ", page[0..124]);
}

test "an optional field ends the body or is whole" {
    inline for (.{ "FPSE", "BDSE" }) |tag| {
        try expectBlock(.none, 0, tag, &word32(5));
        try expectBlock(.none, 0, tag, &(word32(5) ++ word32(7)));
        try expectBlock(.truncated, 4, tag, &(word32(5) ++ [_]u8{ 0, 0 }));
        try expectBlock(.tail, 8, tag, &(word32(5) ++ word32(7) ++ [_]u8{0}));
    }
    try testing.expectEqual(null, lw.blocks.View(.section_entry).init(&word32(5)).?.get("extra"));
    try testing.expectEqual(7, lw.blocks.View(.section_entry).init(&(word32(5) ++ word32(7))).?.get("extra"));
    var digests: [48]u8 = undefined;
    for (&digests, 0..) |*byte, index| byte.* = @intCast(index);
    try expectBlock(.none, 0, "BDPW", &digests);
    try expectBlock(.none, 0, "BDPW", digests[0..32]);
    try expectBlock(.truncated, 0, "BDPW", digests[0..4]);
    try expectBlock(.truncated, 32, "BDPW", digests[0..40]);
    const three = lw.blocks.View(.password_record).init(&digests).?;
    try testing.expectEqual(16, three.get("digest2")[0]);
    try testing.expectEqual(32, three.get("digest3").?[0]);
    try testing.expectEqual(null, lw.blocks.View(.password_record).init(digests[0..32]).?.get("digest3"));
}

test "the bytes of an undecoded range are counted, and one that names its lead byte holds it" {
    const debug = [_]u8{ 0, 0, 0, 3, 1, 0xaa, 0xbb };
    try expectUndecoded(3, "GCDI", &debug);
    const record = lw.blocks.View(.gcdi_record).init(&debug).?;
    try testing.expectEqual(3, record.get("record_count"));
    try testing.expectEqualSlices(u8, &.{ 1, 0xaa, 0xbb }, record.get("records"));
    try expectBlock(.value, 4, "GCDI", &.{ 0, 0, 0, 3, 2 });
    try expectBlock(.value, 4, "GCDI", &.{ 0, 0, 0, 3 });
    try expectUndecoded(4, "COUT", &.{ 0, 0, 0, 1, 0xe2, 0x4d, 0x4e, 0x32, 0xb4, 0x55, 0xad, 0xf7 });
    try expectBlock(.truncated, 4, "COUT", &word32(1));
    try expectUndecoded(13, "GCPR", &@as([13]u8, @splat(0)));
    try expectUndecoded(4, "VPDP", &word32(1));
    try expectBlock(.tail, 4, "VPDP", &(word32(1) ++ [_]u8{0}));
    const history = word32(2) ++ word32(0x400) ++ word32(11) ++ @as([28]u8, @splat(0));
    try expectUndecoded(8, "HIST", &history);
    const revisions = lw.blocks.View(.history).init(&history).?;
    try testing.expectEqual(2, revisions.get("format_version"));
    try testing.expectEqual(0x400, revisions.get("flags"));
    try testing.expectEqual(11, revisions.get("revision_number"));
    try testing.expectEqual(0, revisions.get("reserved12"));
    try expectBlock(.truncated, 20, "HIST", history[0..20]);
    const placed = [_]u8{ 0, 0x92, 0x09, 0x02, 0, 0x2a, 0, 0x47, 0, 0xaa, 0xff, 0xa6 };
    try expectBlock(.none, 0, "PICC", &placed);
    const placement = lw.blocks.View(.picc_record).init(&placed).?;
    try testing.expectEqual(0x92, placement.get("kind"));
    try testing.expectEqual(0x2a, placement.get("top"));
    try testing.expectEqual(0x47, placement.get("left"));
    try testing.expectEqual(0xaa, placement.get("bottom"));
    try testing.expectEqual(-90, placement.get("right"));
}

test "a float field is read in its byte order" {
    var page: [128]u8 = @splat(0);
    page[32..36].* = .{ 0x55, 0x55, 0x05, 0x41 };
    page[92..96].* = .{ 0, 0, 0x80, 0x3e };
    const settings = lw.blocks.View(.print_record).init(&page).?;
    try testing.expectApproxEqAbs(8.3333, settings.get("pixels_per_point"), 0.0001);
    try testing.expectEqual(0.25, settings.get("margin_top"));
    try testing.expectEqual(0, settings.get("extra").len());
}

fn expectItems(expected: []const u32, comptime tag: *const [4]u8, body: []const u8) !void {
    try expectBlock(.none, 0, tag, body);
    const doc = try parseSection(tag, body);
    defer doc.deinit(gpa);
    try testing.expectEqual(0, doc.tables.block_decode.items(.items_first)[0]);
    try testing.expectEqual(expected.len, doc.tables.block_decode.items(.items_count)[0]);
    try testing.expectEqualSlices(u32, expected, doc.tables.block_item.items(.at));
}

fn expectNoItems(expected: t.BlockFault, at: u32, comptime tag: *const [4]u8, body: []const u8) !void {
    try expectBlock(expected, at, tag, body);
    const doc = try parseSection(tag, body);
    defer doc.deinit(gpa);
    try testing.expectEqual(0, doc.tables.block_item.len);
}

test "the text of a string block may be followed by the zeros that bring it to a multiple of 32 bytes" {
    const slack: [32 - 3]u8 = @splat(0);
    const padded = countedText("abc") ++ slack;
    try expectBlock(.none, 0, "STRG", &padded);
    const view = lw.blocks.View(.string_block).init(&padded).?;
    try testing.expectEqualStrings("abc", view.get("text"));
    try testing.expectEqual(slack.len, view.get("slack").len);
    try expectBlock(.extent, 7, "STRG", padded[0 .. padded.len - 1]);
    try expectBlock(.extent, 7, "STRG", &(padded ++ [_]u8{0}));
    var filled = padded;
    filled[padded.len - 2] = 1;
    try expectBlock(.value, padded.len - 2, "STRG", &filled);
    try expectBlock(.none, 0, "STRG", &(countedText("") ++ @as([32]u8, @splat(0))));
}

test "a counted run of Pascal strings places each string, and the strings tile the body" {
    const names = word32(2) ++ [_]u8{ 1, 0x41, 2, 0x42, 0x43 };
    try expectItems(&.{ 4, 6 }, "LIBN", &names);
    var strings = lw.blocks.View(.library_names).init(&names).?.get("names");
    try testing.expectEqualStrings("A", strings.next().?);
    try testing.expectEqualStrings("BC", strings.next().?);
    try testing.expectEqual(null, strings.next());
    try expectNoItems(.extent, 4, "LIBN", &(word32(1) ++ [_]u8{ 9, 0x41 }));
    try expectNoItems(.extent, 0, "LIBN", &(word32(3) ++ [_]u8{ 0, 0 }));
    try expectNoItems(.tail, 6, "LIBN", &(word32(1) ++ [_]u8{ 1, 0x41, 0 }));
    try expectItems(&.{}, "LIBN", &word32(0));
    inline for (.{ "CPST", "CPSP" }) |tag| {
        try expectItems(&.{ 4, 7 }, tag, &(word32(2) ++ [_]u8{ 2, 0x4f, 0x6e, 3, 0x4f, 0x66, 0x66 }));
        try expectNoItems(.extent, 4, tag, &(word32(1) ++ [_]u8{ 5, 0x41 }));
    }
}

test "a field after one the data sizes is placed, then each element of a run of records" {
    const symbols = word32(2) ++ countedText("A") ++ countedText("BC") ++ countedText("") ++ countedText("D");
    try expectItems(&.{ 15, 4, 9, 15, 19 }, "CCST", &symbols);
    const view = lw.blocks.View(.conditional_symbols).init(&symbols).?;
    var names = view.get("names");
    try testing.expectEqualStrings("A", (try names.next()).?.get("text"));
    try testing.expectEqualStrings("BC", (try names.next()).?.get("text"));
    try testing.expectEqual(null, try names.next());
    var values = view.get("values");
    try testing.expectEqualStrings("", (try values.next()).?.get("text"));
    const last = (try values.next()).?;
    try testing.expectEqual(1, last.get("length"));
    try testing.expectEqualStrings("D", last.get("text"));
    try expectNoItems(.extent, 4, "CCST", &(word32(1) ++ word32(9)));
    try expectNoItems(.extent, 0, "CCST", &(word32(2) ++ word32(0)));
    try expectNoItems(.extent, 0, "CCST", &(word32(1) ++ countedText("A")));
    const marks = word32(1) ++ word32(7) ++ word32(9) ++ countedText("AB") ++ word32(1) ++ word32(5) ++ countedText("C");
    try expectItems(&.{ 18, 22, 4, 22 }, "BKMK", &marks);
    const list = lw.blocks.View(.bookmark_list).init(&marks).?;
    var table_a = list.get("table_a");
    const first = (try table_a.next()).?;
    try testing.expectEqual(7, first.get("word_a"));
    try testing.expectEqual(9, first.get("word_b"));
    try testing.expectEqualStrings("AB", first.get("text"));
    try testing.expectEqual(1, list.get("count_b"));
    var table_b = list.get("table_b");
    const other = (try table_b.next()).?;
    try testing.expectEqual(5, other.get("word_b"));
    try testing.expectEqualStrings("C", other.get("text"));
    try expectItems(&.{ 4, 8 }, "BKMK", &(word32(0) ++ word32(0)));
    try expectNoItems(.extent, 0, "BKMK", &(word32(1) ++ word32(7)));
    try expectNoItems(.truncated, 4, "BKMK", &word32(0));
}

test "a run of records to the end of the body places each record" {
    const header: [72]u8 = @splat(0);
    const text = header ++ countedText("XY") ++ countedText("");
    try expectItems(&.{ 72, 78 }, "TRec", &text);
    var runs = lw.blocks.View(.text_record).init(&text).?.get("runs");
    try testing.expectEqualStrings("XY", (try runs.next()).?.get("text"));
    try testing.expectEqualStrings("", (try runs.next()).?.get("text"));
    try testing.expectEqual(null, try runs.next());
    try expectItems(&.{}, "TRec", &header);
    try expectNoItems(.truncated, 44, "TRec", header[0..70]);
    try expectNoItems(.truncated, 72, "TRec", &(header ++ [_]u8{ 0, 0 }));
    try expectNoItems(.extent, 72, "TRec", &(header ++ word32(3) ++ [_]u8{0x58}));
    try testing.expectEqual(52, lw.blocks.decode(.text_record, &text).undecoded);
}

test "two Pascal strings after a version word and a region code end the body" {
    const body = [_]u8{ 0x20, 0x00, 0x80, 0x00, 0, 14, 4, 0x32, 0x30, 0x2e, 0x30, 2, 0x68, 0x69 };
    try expectItems(&.{11}, "vers", &body);
    const view = lw.blocks.View(.vers_block).init(&body).?;
    try testing.expectEqual(lw.blocks.VersionWord{ .major = 20, .minor = 0, .patch = 0, .stage = .release, .build = 0 }, view.get("version_word"));
    try testing.expectEqual(14, view.get("region_code"));
    try testing.expectEqualStrings("20.0", view.get("version_text"));
    try testing.expectEqualStrings("hi", view.get("info_text"));
    try expectNoItems(.extent, 6, "vers", &.{ 0x20, 0, 0x80, 0, 0, 0, 9, 0x41 });
    try expectNoItems(.truncated, 6, "vers", &.{ 0x20, 0, 0x80, 0, 0, 0 });
    try expectNoItems(.truncated, 8, "vers", &.{ 0x20, 0, 0x80, 0, 0, 0, 1, 0x41 });
    try expectNoItems(.tail, 9, "vers", &.{ 0x20, 0, 0x80, 0, 0, 0, 1, 0x41, 0, 0 });
}

const pane_pool = poolOf(2, &(labelled(.i32, &.{0}, "n") ++ bare(.function, &.{ 0, 1, 0, 0 })), &.{1});
const pane_inline = poolOf(2, &(labelled(.i32, &.{}, "n") ++ bare(.function, &.{ 0, 1, 0, 0 })), &.{1});

fn expectPane(layout: t.BlockLayout, fault: t.BlockFault, at: u32, frame: ?t.TypeFrame, version: ?[]const u8, comptime tag: *const [4]u8, body: []const u8) !void {
    const doc = if (version) |word| try looseDoc(&.{ .{ .tag = tag, .body = body }, .{ .tag = "vers", .body = word } }) else try looseDoc(&.{.{ .tag = tag, .body = body }});
    defer doc.deinit(gpa);
    const rows = doc.tables.block_decode;
    try testing.expectEqual(layout, rows.items(.layout)[0]);
    try testing.expectEqual(fault, rows.items(.fault)[0]);
    try testing.expectEqual(at, rows.items(.fault_at)[0]);
    try testing.expectEqual(if (fault == .none) body.len else at, rows.items(.end)[0]);
    const pools = doc.tables.type_pool;
    if (frame) |expected| {
        try testing.expectEqualSlices(t.TypeFrame, &.{expected}, pools.items(.frame));
        try testing.expectEqual(0, @backingInt(pools.items(.section)[0]));
        try testing.expectEqual(fault == .types, pools.items(.fault)[0] != .none);
    } else try testing.expectEqual(0, pools.len);
    const checked = try lw.blocks.check(gpa, layout, body, if (data_space.versionWord(version orelse &.{})) |word| .of(word) else null);
    try testing.expectEqual(fault, checked.fault);
    try testing.expectEqual(at, checked.fault_at);
    try testing.expectEqual(lw.block_layouts.layoutOf(tagWord(tag), body), layout);
}

test "a pane of two bytes is an index and any other body a pool in the grammar its version selects" {
    inline for (.{ "CONP", "CPC2" }) |tag| {
        try expectPane(.connector_pane_index, .none, 0, null, null, tag, &.{ 0, 3 });
        try expectPane(.connector_pane_index, .none, 0, null, &lv8_5, tag, &.{ 0, 3 });
        try expectPane(.connector_pane_inline, .none, 0, .pool, &lv20, tag, pane_pool);
        try expectPane(.connector_pane_inline, .none, 0, .pool, &.{ 0x08, 0x60, 0x80, 0x00 }, tag, pane_pool);
        try expectPane(.connector_pane_inline, .none, 0, .inline_pool, &lv8_5, tag, pane_inline);
        try expectPane(.connector_pane_inline, .version, 0, null, null, tag, pane_pool);
        try expectPane(.connector_pane_inline, .version, 0, null, &.{ 0x20, 0x00, 0x80 }, tag, pane_pool);
        try expectPane(.connector_pane_inline, .types, 0, .pool, &lv20, tag, &.{});
        try expectPane(.connector_pane_inline, .types, 3, .pool, &lv20, tag, &.{ 0, 3, 9 });
    }
    try testing.expectEqual(3, lw.blocks.View(.connector_pane_index).init(&.{ 0, 3 }).?.get("type_index"));
    try testing.expectEqualStrings(pane_pool, lw.blocks.View(.connector_pane_inline).init(pane_pool).?.get("pool"));
}

test "a pool read in the other grammar, or with more than one top-level type, faults where it breaks" {
    try expectPane(.connector_pane_inline, .types, 8, .inline_pool, &lv8_5, "CONP", pane_pool);
    try expectPane(.connector_pane_inline, .types, 9, .pool, &lv20, "CONP", pane_inline);
    const two = poolOf(1, &bare(.void_type, &.{}), &.{ 0, 0 });
    try expectPane(.connector_pane_inline, .value, 8, .pool, &lv20, "CONP", two);
    const none = poolOf(1, &bare(.void_type, &.{}), &.{});
    try expectPane(.front_panel_type_inline, .value, 8, .inline_pool, &lv8_5, "FPTD", none);
}

test "a front-panel type is an index, a body that states its own length, or a pool" {
    try expectPane(.front_panel_type_index, .none, 0, null, null, "FPTD", &.{ 0, 1 });
    try expectPane(.front_panel_type_labview7, .none, 0, null, null, "FPTD", &.{ 0, 5, 7, 8, 9 });
    try expectUndecoded(3, "FPTD", &.{ 0, 5, 7, 8, 9 });
    try expectPane(.front_panel_type_labview7, .none, 0, null, null, "FPTD", &.{ 0, 3, 7 });
    try expectPane(.front_panel_type_inline, .version, 0, null, null, "FPTD", &.{ 0, 4, 7 });
    try expectPane(.front_panel_type_inline, .none, 0, .inline_pool, &lv8_5, "FPTD", pane_inline);
    try expectPane(.front_panel_type_inline, .none, 0, .pool, &lv20, "FPTD", pane_pool);
    try expectPane(.front_panel_type_inline, .types, 1, .pool, &lv20, "FPTD", &.{0});
}

fn asLibrary(file: []u8) void {
    const info_offset = bytes.be32(file, container.header.info_offset);
    for ([_]usize{ 0, info_offset }) |copy| std.mem.writeInt(u32, file[copy + container.header.file_type ..][0..4], @backingInt(container.FileType.library), .big);
}

test "a pane of a library is read by the version of the member with its section id" {
    const old = try buildRsrc(&.{.{ .tag = "vers", .sections = &.{&lv8_5} }});
    defer gpa.free(old);
    const new = try buildRsrc(&.{ .{ .tag = "LVSR", .sections = &.{&.{1}} }, .{ .tag = "vers", .sections = &.{ &lv20, &lv8_5 } } });
    defer gpa.free(new);
    const bare_member = try buildRsrc(&.{.{ .tag = "LVSR", .sections = &.{&.{1}} }});
    defer gpa.free(bare_member);
    const blocks = [_]Block{
        .{ .tag = "vers", .sections = &.{&lv20} },
        .{ .tag = "CONP", .sections = &.{ pane_pool, pane_pool, pane_inline, pane_pool, &.{ 0, 1 } }, .first_id = 1 },
        .{ .tag = "UCRF", .sections = &.{ new, old, bare_member, new }, .first_id = 2 },
    };
    const file = try buildRsrc(&blocks);
    defer gpa.free(file);
    const plain = try lw.Doc.parse(gpa, file, .{});
    defer plain.deinit(gpa);
    try testing.expectEqualSlices(t.BlockFault, &.{ .none, .none, .types, .none, .none }, plain.tables.block_decode.items(.fault)[1..6]);
    asLibrary(file);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    try testing.expectEqualSlices(t.BlockFault, &.{ .version, .none, .none, .version, .none }, doc.tables.block_decode.items(.fault)[1..6]);
    try testing.expectEqualSlices(t.TypeFrame, &.{ .pool, .inline_pool }, doc.tables.type_pool.items(.frame));
    try testing.expectEqual(2, @backingInt(doc.tables.type_pool.items(.section)[0]));
    try testing.expectEqual(3, @backingInt(doc.tables.type_pool.items(.section)[1]));
}

test "an icon is the bytes of its depth and no other count" {
    inline for (.{ .{ "icl8", t.BlockLayout.icon8, 1024 }, .{ "icl4", t.BlockLayout.icon4, 512 }, .{ "ICON", t.BlockLayout.icon1, 128 } }) |icon| {
        var grown: [icon[2] + 1]u8 = @splat(0);
        grown[icon[2] - 1] = 0xa5;
        try expectBlock(.none, 0, icon[0], grown[0..icon[2]]);
        try expectBlock(.truncated, 0, icon[0], grown[0 .. icon[2] - 1]);
        try expectBlock(.truncated, 0, icon[0], &.{});
        try expectBlock(.tail, icon[2], icon[0], &grown);
        try testing.expectEqual(icon[1], lw.block_layouts.layoutOf(tagWord(icon[0]), &grown));
        const pixels = lw.blocks.View(icon[1]).init(grown[0..icon[2]]).?.get("pixels");
        try testing.expectEqual(icon[2], pixels.len);
        try testing.expectEqual(0xa5, pixels[icon[2] - 1]);
    }
}

test "a pane that shares the body of a type pool is not decoded past the bytes the file holds" {
    const voids = 500;
    var pool: [types.pool.descriptors + voids * types.head.len + types.pool.top_level_count_len + types.pool.index_len]u8 = @splat(0);
    bytes.putBe32(&pool, types.pool.count, voids);
    for (0..voids) |index| pool[types.pool.descriptors + index * types.head.len + 1] = types.head.len;
    pool[pool.len - types.pool.index_len - 1] = 1;
    const file = try buildRsrc(&.{
        .{ .tag = "VCTP", .sections = &.{&pool} },
        .{ .tag = "CONP", .sections = &.{&.{0}} },
        .{ .tag = "vers", .sections = &.{&lv20} },
    });
    defer gpa.free(file);
    try testing.expect(file.len < 2 * pool.len);
    var diagnostic: lw.Diagnostic = .{};
    const layout = try container.InfoLayout.parse(file, &diagnostic);
    const descriptors = bytes.be32(file, container.header.info_offset) + layout.descriptorsAt();
    bytes.putBe32(file, descriptors + container.descriptor.size + container.descriptor.sec_rel, 0);
    const doc = try lw.Doc.parse(gpa, file, .{});
    defer doc.deinit(gpa);
    try testing.expectEqualSlices(t.BlockFault, &.{ .none, .unread }, doc.tables.block_decode.items(.fault)[0..2]);
    try testing.expectEqualSlices(t.TypeFault, &.{.none}, doc.tables.type_pool.items(.fault));
}

const SaveRecord = lw.blocks.View(.save_record);

fn saveRecord(comptime len: usize) [len]u8 {
    var body: [len]u8 = @splat(0);
    body[0..lv20.len].* = lv20;
    lw.blocks.put(.save_record, "priority", &body, @intCast(lw.catalogue.ViPriority.normal.code()));
    lw.blocks.put(.save_record, "vi_type", &body, @intCast(lw.catalogue.ViKind.standard.code()));
    lw.blocks.put(.save_record, "execution_system", &body, lw.catalogue.ViExecutionSystem.same_as_caller.code());
    return body;
}

test "a version word is a decimal major byte, minor and patch nibbles, a stage byte and a build byte" {
    const Word = lw.blocks.VersionWord;
    try testing.expectEqual(Word{ .major = 8, .minor = 5, .patch = 0, .stage = .release, .build = 2 }, Word.of(0x08508002));
    try testing.expectEqual(Word{ .major = 21, .minor = 1, .patch = 3, .stage = .release, .build = 5 }, Word.of(0x21138005));
    try testing.expectEqual(Word{ .major = 9, .minor = 0, .patch = 0, .stage = .beta, .build = 0 }, Word.of(0x09006000));
    try testing.expectEqual(null, std.enums.tagName(lw.catalogue.ViVersionStage, Word.of(0x20008200).stage));
    try testing.expectEqual(lw.blocks.Version{ .major = 10, .minor = 0 }, Word.of(0x10008000).version());
    var body = saveRecord(160);
    try testing.expectEqual(Word{ .major = 20, .minor = 0, .patch = 0, .stage = .release, .build = 0 }, SaveRecord.init(&body).?.get("version_word"));
    body[0] = 0x08;
    body[1] = 0x50;
    try testing.expectEqual(lw.blocks.Version{ .major = 8, .minor = 5 }, SaveRecord.init(&body).?.get("version_word").version());
}

test "a save record holds its first 96 bytes and ends at any optional field after them" {
    const whole = saveRecord(161);
    inline for (.{ 96, 112, 116, 120, 136, 137, 140, 144, 160 }) |len| try expectBlock(.none, 0, "LVSR", whole[0..len]);
    try expectBlock(.truncated, 80, "LVSR", whole[0..95]);
    try expectBlock(.truncated, 96, "LVSR", whole[0..97]);
    try expectBlock(.truncated, 137, "LVSR", whole[0..139]);
    try expectBlock(.truncated, 144, "LVSR", whole[0..159]);
    try expectBlock(.tail, 160, "LVSR", &whole);
    try expectBlock(.truncated, 0, "LVSR", &.{});
    try expectUndecoded(44, "LVSR", whole[0..96]);
    try expectUndecoded(95, "LVSR", whole[0..160]);
    const short = SaveRecord.init(whole[0..96]).?;
    try testing.expectEqual(null, short.get("unknown96"));
    try testing.expectEqual(null, short.get("unknown140"));
    try testing.expectEqual(16, SaveRecord.init(whole[0..160]).?.get("unknown144").?.len);
}

test "a save record names its priority, kind, execution system and control style, and one with another code faults" {
    var body = saveRecord(160);
    lw.blocks.put(.save_record, "vi_type", &body, @intCast(lw.catalogue.ViKind.polymorphic.code()));
    lw.blocks.put(.save_record, "priority", &body, @intCast(lw.catalogue.ViPriority.subroutine.code()));
    const view = SaveRecord.init(&body).?;
    try testing.expectEqual(.polymorphic, view.named("vi_type", lw.catalogue.ViKind));
    try testing.expectEqual(.subroutine, view.named("priority", lw.catalogue.ViPriority));
    try testing.expectEqual(.same_as_caller, view.named("execution_system", lw.catalogue.ViExecutionSystem));
    try testing.expectEqual(.modern, view.named("control_style", lw.catalogue.ViControlStyle));
    try expectBlock(.none, 0, "LVSR", &body);
    const fields = [_]struct { []const u8, i32, i32 }{ .{ "priority", 5, 6 }, .{ "vi_type", 13, 14 }, .{ "execution_system", 5, 6 }, .{ "execution_system", -1, -2 }, .{ "control_style", 4, 5 } };
    inline for (fields) |field| {
        var other = saveRecord(160);
        const at = lw.blocks.offsetOf(.save_record, field[0]);
        lw.blocks.put(.save_record, field[0], &other, @intCast(field[1]));
        try expectBlock(.none, 0, "LVSR", &other);
        lw.blocks.put(.save_record, field[0], &other, @intCast(field[2]));
        try expectBlock(.value, @intCast(at), "LVSR", &other);
        try testing.expectEqual(null, SaveRecord.init(&other));
    }
}

test "the words of a save record are bit sets whose members name their masks" {
    const Status = lw.catalogue.ViStatusFlag;
    var body = saveRecord(160);
    lw.blocks.put(.save_record, "status_flags", &body, Status.reentrant.mask() | Status.subroutine.mask());
    lw.blocks.put(.save_record, "front_panel_flags", &body, @intCast(lw.catalogue.ViFrontPanelFlag.scale_proportionally.mask()));
    const view = SaveRecord.init(&body).?;
    try testing.expectEqual((1 << 5) | (1 << 17), view.get("status_flags"));
    try testing.expectEqual(1 << 27, Status.evaluation_watermark.mask());
    try testing.expectEqual(28, Status.student_watermark.bit());
    try testing.expectEqual(1 << 10, view.get("front_panel_flags"));
    try testing.expectEqual(0, view.get("status_flags") & Status.typedef.mask());
    try testing.expectEqual(1 << 9, lw.catalogue.ViStateFlag.debug_capable.mask());
    try testing.expectEqual(1 << 7, lw.catalogue.ViToolbarButton.abort.mask());
    try testing.expectEqual(1 << 9, lw.catalogue.ViWindowFlag.floating9.mask());
    try testing.expectEqual(1 << 31, lw.catalogue.ViOptionFlag.suppress_instance_halo.mask());
}

const lv7_1 = [_]u8{ 0x07, 0x10, 0x80, 0x00 };
const lv12 = [_]u8{ 0x12, 0x00, 0x80, 0x04 };
const flag_variant = lv20 ++ word32(1) ++ bare(.boolean, &.{}) ++ [_]u8{ 0, 1, 0, 0, 1 } ++ word32(0);
const names_variant = lv12 ++ word32(2) ++ bare(.string, &unbounded) ++ bare(.array, &([_]u8{ 0, 1 } ++ unbounded ++ [_]u8{ 0, 0 })) ++
    [_]u8{ 0, 1, 0, 1 } ++ word32(2) ++ countedText("Dflt") ++ countedText("Mac") ++ word32(0);
const legacy_variant = bare(.boolean, &.{}) ++ [_]u8{1} ++ word32(0);

fn tagEntry(comptime text: []const u8, comptime framed: []const u8) [4 + text.len + framed.len]u8 {
    return countedText(text) ++ framed[0..framed.len].*;
}

fn expectStore(fault: t.BlockFault, at: u32, items: []const u32, version: ?[]const u8, comptime tag: *const [4]u8, body: []const u8) !void {
    const doc = if (version) |word| try looseDoc(&.{ .{ .tag = tag, .body = body }, .{ .tag = "vers", .body = word } }) else try looseDoc(&.{.{ .tag = tag, .body = body }});
    defer doc.deinit(gpa);
    const rows = doc.tables.block_decode;
    const layout = lw.block_layouts.layoutOf(tagWord(tag), body);
    try testing.expectEqual(layout, rows.items(.layout)[0]);
    try testing.expectEqual(fault, rows.items(.fault)[0]);
    try testing.expectEqual(at, rows.items(.fault_at)[0]);
    try testing.expectEqual(if (fault == .none) body.len else at, rows.items(.end)[0]);
    try testing.expectEqualSlices(u32, items, doc.tables.block_item.items(.at)[0..rows.items(.items_count)[0]]);
    try testing.expectEqual(0, doc.tables.type_pool.len);
    try testing.expectEqual(0, doc.tables.type.len);
    const saved: ?lw.blocks.Version = if (data_space.versionWord(version orelse &.{})) |word| .of(word) else null;
    const checked = try lw.blocks.check(gpa, layout, body, saved);
    try testing.expectEqual(fault, checked.fault);
    try testing.expectEqual(at, checked.fault_at);
}

test "the framing of a tag value follows the version: an inclusive length, bare, then a length" {
    const framings = lw.block_layouts.tag_entry[2].kind.variant;
    try testing.expectEqual(.inclusive, framings.of(.of(0x07108000)));
    try testing.expectEqual(.bare, framings.of(.of(0x08008000)));
    try testing.expectEqual(.bare, framings.of(.of(0x14008000)));
    try testing.expectEqual(.length_prefixed, framings.of(.of(0x15008000)));
    try testing.expectEqual(.length_prefixed, framings.of(.of(0x26308000)));
}

test "a tag store of LabVIEW 15 or later prefixes each value with its length" {
    const body = word32(1) ++ tagEntry("NI.LV.All.SourceOnly", &(word32(flag_variant.len) ++ flag_variant));
    try expectStore(.none, 0, &.{ 4, 32 }, &lv20, "VITS", &body);
    const view = (try lw.blocks.View(.tag_store).initIn(.{ .gpa = gpa, .version = .of(0x20008000) }, &body)).?;
    try testing.expectEqual(1, view.get("count"));
    var entries = view.get("entries");
    const only = (try entries.next()).?;
    try testing.expectEqualStrings("NI.LV.All.SourceOnly", only.get("name"));
    try testing.expectEqualSlices(u8, &flag_variant, only.get("value"));
    try testing.expectEqual(null, try entries.next());
    try expectStore(.none, 0, &.{}, &lv20, "VITS", &word32(0));
    try expectStore(.extent, 9, &.{}, &lv20, "VITS", &(word32(1) ++ tagEntry("A", &word32(9))));
    try expectStore(.extent, 0, &.{}, &lv20, "VITS", &(word32(1) ++ tagEntry("A", &.{ 0, 0 })));
    try expectStore(.truncated, 10, &.{}, &lv20, "VITS", &(word32(1) ++ tagEntry("AB", &.{ 0, 0 })));
    try expectStore(.extent, 0, &.{}, &lv20, "VITS", &(word32(2) ++ tagEntry("A", &word32(0))));
    try expectStore(.tail, 13, &.{}, &lv20, "VITS", &(word32(1) ++ tagEntry("A", &word32(0)) ++ [_]u8{7}));
    try expectStore(.extent, 4, &.{}, &lv20, "VITS", &(word32(1) ++ word32(9) ++ [_]u8{0x41} ++ word32(0)));
    try expectStore(.truncated, 0, &.{}, &lv20, "VITS", &.{ 0, 0 });
}

test "a tag store with no version to go by is not decoded" {
    const body = word32(1) ++ tagEntry("A", &(word32(flag_variant.len) ++ flag_variant));
    try expectStore(.version, 9, &.{}, null, "VITS", &body);
    try expectStore(.version, 9, &.{}, &.{ 0x20, 0x00 }, "VITS", &body);
    try expectStore(.none, 0, &.{}, null, "VITS", &word32(0));
    try testing.expectEqual(.version, lw.blocks.decode(.tag_store, &body).fault);
    try testing.expectEqual(null, lw.blocks.View(.tag_store).init(&body));
}

test "a tag store of LabVIEW 8 to 14 holds each value bare, and a flattened variant carries its descriptors at any version" {
    const body = word32(2) ++ tagEntry("NI.LV.ALL.goodSyntaxTargets", &names_variant) ++ tagEntry("B", &flag_variant);
    const second = 4 + 4 + 27 + names_variant.len;
    try expectStore(.none, 0, &.{ 4, 35, second, second + 5 }, &lv12, "VITS", &body);
    const view = (try lw.blocks.View(.tag_store).initIn(.{ .gpa = gpa, .version = .of(0x12008004) }, &body)).?;
    var entries = view.get("entries");
    try testing.expectEqualSlices(u8, &names_variant, (try entries.next()).?.get("value"));
    const last = (try entries.next()).?;
    try testing.expectEqualStrings("B", last.get("name"));
    try testing.expectEqualSlices(u8, &flag_variant, last.get("value"));
    try expectStore(.variant, body.len - 4, &.{}, &lv12, "VITS", body[0 .. body.len - 2]);
    try expectStore(.tail, body.len, &.{}, &lv12, "VITS", &(body ++ [_]u8{0}));
    const unknown_type = word32(1) ++ tagEntry("A", &(lv12 ++ word32(1) ++ bare(.function, &.{ 0, 0, 0, 0 }) ++ [_]u8{ 0, 1, 0, 0 } ++ word32(0)));
    try expectStore(.variant, 29, &.{}, &lv12, "VITS", &unknown_type);
    const before_variants = word32(1) ++ tagEntry("A", &(lv7_1 ++ word32(0) ++ [_]u8{ 0, 0 } ++ word32(0)));
    try expectStore(.variant, 9, &.{}, &lv12, "VITS", &before_variants);
}

test "a tag store of LabVIEW 7 prefixes each value with a length that counts itself" {
    const body = word32(1) ++ tagEntry("NI.VI.HiddenNSLibOutOfDate", &(word32(legacy_variant.len + 4) ++ legacy_variant));
    try expectStore(.none, 0, &.{ 4, 38 }, &lv7_1, "VITS", &body);
    const view = (try lw.blocks.View(.tag_store).initIn(.{ .gpa = gpa, .version = .of(0x07108000) }, &body)).?;
    var entries = view.get("entries");
    try testing.expectEqualSlices(u8, &legacy_variant, (try entries.next()).?.get("value"));
    try expectStore(.extent, 9, &.{}, &lv7_1, "VITS", &(word32(1) ++ tagEntry("A", &word32(3))));
    try expectStore(.none, 0, &.{ 4, 13 }, &lv7_1, "VITS", &(word32(1) ++ tagEntry("A", &word32(4))));
    try expectStore(.extent, 9, &.{}, &lv7_1, "VITS", &(word32(1) ++ tagEntry("A", &word32(5))));
}

test "a diagram tag store lists objects, each with its tags framed as in a tag store" {
    const tag = tagEntry("SIM", &(word32(flag_variant.len) ++ flag_variant));
    const body = word32(2) ++ word32(0x42) ++ word32(1) ++ tag ++ word32(0x559) ++ word32(0);
    try expectStore(.none, 0, &.{ 4, 12, 23, 12 + tag.len }, &lv20, "BDTS", &body);
    const view = (try lw.blocks.View(.diagram_tag_store).initIn(.{ .gpa = gpa, .version = .of(0x20008000) }, &body)).?;
    var objects = view.get("objects");
    const first = (try objects.next()).?;
    try testing.expectEqual(0x42, first.get("oid"));
    var tags = first.get("tags");
    const only = (try tags.next()).?;
    try testing.expectEqualStrings("SIM", only.get("name"));
    try testing.expectEqualSlices(u8, &flag_variant, only.get("value"));
    try testing.expectEqual(null, try tags.next());
    const second = (try objects.next()).?;
    try testing.expectEqual(0x559, second.get("oid"));
    var none = second.get("tags");
    try testing.expectEqual(null, try none.next());
    try testing.expectEqual(null, try objects.next());
    try expectStore(.extent, 0, &.{}, &lv20, "BDTS", &(word32(1) ++ word32(0x42)));
    try expectStore(.extent, 8, &.{}, &lv20, "BDTS", &(word32(1) ++ word32(0x42) ++ word32(1)));
    try expectStore(.version, 19, &.{}, null, "BDTS", &body);
    try expectStore(.none, 0, &.{4}, null, "BDTS", &(word32(1) ++ word32(0x559) ++ word32(0)));
}

fn fontRecord(comptime name_offset: u32) [16]u8 {
    return word32(name_offset) ++ [_]u8{ 0, 15, 4, 2, 3, 232, 0, 15, 0, 216, 0, 213 };
}

fn fontHeader(comptime fonts: u16) [8]u8 {
    return .{ 0, 1, 0, 2, 0, 3, @truncate(fonts >> 8), @truncate(fonts) };
}

fn packedName(comptime text: []const u8) [1 + text.len]u8 {
    return [_]u8{text.len} ++ text[0..text.len].*;
}

test "a font table is a header, one record per font and the names its records locate" {
    const one = fontHeader(1) ++ fontRecord(24) ++ packedName("Segoe UI");
    try expectItems(&.{ 24, 24 }, "FTAB", &one);
    const view = lw.blocks.View(.font_table).init(&one).?;
    try testing.expectEqual(1, view.get("version"));
    try testing.expectEqual(2, view.get("platform"));
    try testing.expectEqual(3, view.get("predefined_slots"));
    try testing.expectEqual(1, view.get("font_count"));
    var records = view.get("records");
    const record = (try records.next()).?;
    try testing.expectEqual(24, record.get("name_offset"));
    try testing.expectEqual(15, record.get("size"));
    try testing.expectEqual(4, record.get("flags_byte"));
    try testing.expectEqual(2, record.get("style_flags"));
    try testing.expectEqual(1000, record.get("weight"));
    try testing.expectEqual(15, record.get("resolved_size"));
    try testing.expectEqual(216, record.get("metric_a"));
    try testing.expectEqual(213, record.get("metric_b"));
    try testing.expectEqual(null, try records.next());
    var names = view.get("names");
    try testing.expectEqualStrings("Segoe UI", names.next().?);
    try testing.expectEqual(null, names.next());
    try expectItems(&.{8}, "FTAB", &fontHeader(0));
}

test "a record whose offset is zero has no name, and every other offset is where the next name lies" {
    const two = fontHeader(2) ++ fontRecord(40) ++ fontRecord(42) ++ packedName("1") ++ packedName("Tahoma");
    try expectItems(&.{ 40, 40, 42 }, "FTAB", &two);
    const sparse = fontHeader(3) ++ fontRecord(56) ++ @as([16]u8, @splat(0)) ++ fontRecord(58) ++ packedName("0") ++ packedName("Tahoma");
    try expectItems(&.{ 56, 56, 58 }, "FTAB", &sparse);
    var names = lw.blocks.View(.font_table).init(&sparse).?.get("names");
    try testing.expectEqualStrings("0", names.next().?);
    try testing.expectEqualStrings("Tahoma", names.next().?);
    try testing.expectEqual(null, names.next());
    const nameless = fontHeader(1) ++ @as([16]u8, @splat(0));
    try expectItems(&.{24}, "FTAB", &nameless);
    try expectNoItems(.tail, 24, "FTAB", &(nameless ++ packedName("x")));
    try expectNoItems(.value, 8, "FTAB", &(fontHeader(1) ++ fontRecord(9999) ++ packedName("x")));
    try expectNoItems(.value, 8, "FTAB", &(fontHeader(1) ++ fontRecord(25) ++ packedName("x")));
    try expectNoItems(.value, 24, "FTAB", &(fontHeader(2) ++ fontRecord(40) ++ fontRecord(40) ++ packedName("1") ++ packedName("Tahoma")));
    try expectNoItems(.value, 24, "FTAB", &(fontHeader(2) ++ fontRecord(40) ++ fontRecord(43) ++ packedName("1") ++ packedName("Tahoma")));
    try expectNoItems(.truncated, 24, "FTAB", &(fontHeader(1) ++ fontRecord(24)));
    try expectNoItems(.extent, 24, "FTAB", &(fontHeader(1) ++ fontRecord(24) ++ [_]u8{ 9, 'S', 'e' }));
    try expectNoItems(.tail, 26, "FTAB", &(fontHeader(1) ++ fontRecord(24) ++ packedName("x") ++ [_]u8{0}));
    try expectNoItems(.extent, 6, "FTAB", &(fontHeader(2) ++ fontRecord(24)));
    try expectNoItems(.truncated, 6, "FTAB", &.{ 0, 1, 0, 2, 0, 3 });
}

test "clusters that share a member down a chain of no bytes are walked within the steps their bytes allow" {
    const levels = 48;
    comptime var chain: []const u8 = &.{};
    inline for (0..levels) |level| chain = chain ++ comptime bare(.cluster, &.{ 0, 2, 0, level + 1, 0, level + 1 });
    const descriptors = comptime chain ++ bare(.void_type, &.{});
    const shared = comptime poolOf(levels + 1, descriptors, &.{0});
    const doc = try looseDoc(&.{ .{ .tag = "vers", .body = &lv20 }, .{ .tag = "VCTP", .body = shared }, .{ .tag = "TM80", .body = &indexedMap(&.{0x2000}) }, .{ .tag = "DFDS", .body = &.{} } });
    defer doc.deinit(gpa);
    try testing.expectEqualSlices(t.DataSpaceFault, &.{.work}, doc.tables.data_space.items(.fault));
    const value = comptime lv12 ++ word32(levels + 1) ++ descriptors ++ [_]u8{ 0, 1, 0, 0 } ++ word32(0);
    const store = comptime word32(1) ++ tagEntry("A", value);
    try expectStore(.variant, store.len - 4, &.{}, &lv12, "VITS", &store);
    const view = try lw.blocks.View(.tag_store).initIn(.{ .gpa = gpa, .version = .of(0x12008000) }, &store);
    try testing.expectEqual(null, view);
    const shallow = comptime word32(1) ++ tagEntry("A", &(lv12 ++ word32(2) ++ bare(.cluster, &.{ 0, 2, 0, 1, 0, 1 }) ++ bare(.void_type, &.{}) ++ [_]u8{ 0, 1, 0, 0 } ++ word32(0)));
    try expectStore(.none, 0, &.{ 4, 9 }, &lv12, "VITS", &shallow);
}

test "a body whose values need more steps than its own bytes allow faults in a parse of any file as it does alone" {
    const levels = 12;
    comptime var chain: []const u8 = &.{};
    inline for (0..levels) |level| chain = chain ++ comptime bare(.cluster, &.{ 0, 2, 0, level + 1, 0, level + 1 });
    const descriptors = comptime chain ++ bare(.void_type, &.{});
    const value = comptime lv12 ++ word32(levels + 1) ++ descriptors ++ [_]u8{ 0, 1, 0, 0 } ++ word32(0);
    const store = comptime word32(1) ++ tagEntry("A", value);
    const walked_steps = (1 << (levels + 1)) - 1;
    const filler: [walked_steps]u8 = @splat(0);
    try testing.expect(walked_steps > builder.valueSteps(store.len));
    try testing.expect(walked_steps < builder.valueSteps(store.len + filler.len));
    const alone = try lw.blocks.check(gpa, .tag_store, &store, .of(0x12008004));
    try testing.expectEqual(t.BlockFault.variant, alone.fault);
    const doc = try looseDoc(&.{ .{ .tag = "VITS", .body = &store }, .{ .tag = "vers", .body = &lv12 }, .{ .tag = "ZZZZ", .body = &filler } });
    defer doc.deinit(gpa);
    try testing.expectEqual(alone.fault, doc.tables.block_decode.items(.fault)[0]);
    try testing.expectEqual(alone.fault_at, doc.tables.block_decode.items(.fault_at)[0]);
    try testing.expectEqual(null, try lw.blocks.View(.tag_store).initIn(.{ .gpa = gpa, .version = .of(0x12008004) }, &store));
    const shallow = comptime word32(1) ++ tagEntry("A", &(lv12 ++ word32(2) ++ bare(.cluster, &.{ 0, 2, 0, 1, 0, 1 }) ++ bare(.void_type, &.{}) ++ [_]u8{ 0, 1, 0, 0 } ++ word32(0)));
    const spent = try looseDoc(&.{ .{ .tag = "VITS", .body = &shallow }, .{ .tag = "VITS", .body = &shallow }, .{ .tag = "VITS", .body = &shallow }, .{ .tag = "vers", .body = &lv12 } });
    defer spent.deinit(gpa);
    try testing.expectEqualSlices(t.BlockFault, &.{ .none, .none, .none }, spent.tables.block_decode.items(.fault)[0..3]);
}

test "a numeric descriptor of a variant carries its property byte and may end on an odd offset" {
    const value = comptime lv12 ++ word32(1) ++ [_]u8{ 0, 5, 0, Code.i32.byte(), 0 } ++ [_]u8{ 0, 1, 0, 0 } ++ word32(6) ++ word32(0);
    const labelled_value = comptime lv12 ++ word32(1) ++ [_]u8{ 0, 9, types.flag.label, Code.i32.byte(), 0 } ++ pascal("In") ++ [_]u8{ 0, 1, 0, 0 } ++ word32(6) ++ word32(0);
    const body = comptime word32(2) ++ tagEntry("Data Type", &value) ++ tagEntry("B", &labelled_value);
    const second = 4 + 4 + 9 + value.len;
    try expectStore(.none, 0, &.{ 4, 17, second, second + 5 }, &lv12, "VITS", &body);
    const without = comptime lv12 ++ word32(1) ++ bare(.i32, &.{}) ++ [_]u8{ 0, 1, 0, 0 } ++ word32(6) ++ word32(0);
    try expectStore(.variant, 4 + 4 + 1 + 8 + 4, &.{}, &lv12, "VITS", &(word32(1) ++ tagEntry("A", &without)));
}

test "every data space of a file of thousands of maps is paired with the map of its index" {
    const count = 20000;
    const empties = try gpa.alloc([]const u8, count);
    defer gpa.free(empties);
    @memset(empties, &.{});
    const file = try buildRsrc(&.{ .{ .tag = "TM80", .sections = empties }, .{ .tag = "DFDS", .sections = empties } });
    defer gpa.free(file);
    const doc = try lw.Doc.parse(gpa, file, .{ .heaps = false });
    defer doc.deinit(gpa);
    const maps = doc.tables.data_space.items(.map);
    try testing.expectEqual(count, maps.len);
    for (maps, 0..) |map, space| try testing.expectEqual(@as(i64, @intCast(space)), @backingInt(map));
}

test "the members of a library that share one body are listed no further than the file holds" {
    const strays = 20000;
    const stray_blocks = try gpa.alloc(Block, strays + 1);
    defer gpa.free(stray_blocks);
    @memset(stray_blocks, .{ .tag = "\x01\x01\x01\x01", .sections = &.{&.{}} });
    stray_blocks[0] = .{ .tag = "vers", .sections = &.{&lv20} };
    const member = try buildRsrc(stray_blocks);
    defer gpa.free(member);
    const copies = 20000;
    const members = try gpa.alloc([]const u8, copies);
    defer gpa.free(members);
    @memset(members, &.{});
    members[0] = member;
    const file = try buildRsrc(&.{
        .{ .tag = "UCRF", .sections = members },
        .{ .tag = "CONP", .sections = &.{pane_pool}, .first_id = 0 },
        .{ .tag = "CPC2", .sections = &.{pane_pool}, .first_id = copies - 1 },
    });
    defer gpa.free(file);
    asLibrary(file);
    var diagnostic: lw.Diagnostic = .{};
    const layout = try container.InfoLayout.parse(file, &diagnostic);
    const descriptors = bytes.be32(file, container.header.info_offset) + layout.descriptorsAt();
    for (1..copies) |copy| bytes.putBe32(file, descriptors + copy * container.descriptor.size + container.descriptor.sec_rel, 0);
    const doc = try lw.Doc.parse(gpa, file, .{ .heaps = false });
    defer doc.deinit(gpa);
    try testing.expectEqualSlices(t.BlockFault, &.{ .none, .unread }, doc.tables.block_decode.items(.fault)[copies..]);
}

fn pathOf(comptime kind: u16, comptime components: []const []const u8) []const u8 {
    comptime var packed_components: []const u8 = &.{};
    inline for (components) |component| packed_components = packed_components ++ [_]u8{component.len} ++ component;
    const framed = [_]u8{ 0, @intCast(kind), 0, @intCast(components.len) } ++ packed_components;
    return "PTH0" ++ word32(framed.len) ++ framed;
}

test "a path is its magic, the length of what follows, a known type and its counted components" {
    const body = comptime pathOf(0, &.{ "<helpdir>", "JKI", "README.html" });
    try expectBlock(.none, 0, "HLPP", body);
    try expectBlock(.none, 0, "DLLP", comptime pathOf(1, &.{ "", "", "user32.dll" }));
    try expectBlock(.none, 0, "HLPP", comptime pathOf(3, &.{}));
    const view = lw.blocks.View(.path).init(body).?;
    try testing.expectEqual(lw.catalogue.ViPathType.absolute, view.named("path_type", lw.catalogue.ViPathType));
    try testing.expectEqual(3, view.get("component_count"));
    var components = view.get("components");
    try testing.expectEqualStrings("<helpdir>", components.next().?);
    try testing.expectEqualStrings("JKI", components.next().?);
    try testing.expectEqualStrings("README.html", components.next().?);
    try testing.expectEqual(null, components.next());
    try expectItems(&.{ 12, 22, 26 }, "HLPP", body);
    try expectBlock(.value, 8, "HLPP", comptime pathOf(7, &.{"a"}));
    try expectBlock(.value, 0, "HLPP", &@as([16]u8, @splat(0x41)));
    try expectBlock(.value, 0, "HLPP", &@as([8]u8, @splat(0)));
    try expectBlock(.truncated, 8, "HLPP", "PTH0\x00\x00\x00\x04");
    try expectBlock(.truncated, 0, "HLPP", "PT");
    var lying: [body.len]u8 = body[0..body.len].*;
    lying[10] = 0x27;
    try expectBlock(.extent, 10, "HLPP", &lying);
    lying = body[0..body.len].*;
    lying[7] += 1;
    try expectBlock(.extent, 4, "HLPP", &lying);
    try expectBlock(.tail, body.len, "HLPP", body ++ [_]u8{0});
    try expectBlock(.extent, 26, "HLPP", body[0 .. body.len - 1]);
    lying = body[0..body.len].*;
    lying[11] = 2;
    lying[7] -= 12;
    try expectBlock(.tail, 26, "HLPP", &lying);
}

const links = lw.links;
const lv13 = [_]u8{ 0x13, 0, 0x80, 0 };
const lv8_2 = [_]u8{ 0x08, 0x20, 0x80, 0 };
const zero4 = [_]u8{ 0, 0, 0, 0 };
const empty_path = "PTH0" ++ zero4;
const basic_link = zero4 ++ empty_path ++ zero4 ++ zero4;

fn linkInfo(comptime count: u32, comptime entries: []const u8) []const u8 {
    return [_]u8{ 0, 1 } ++ "BDHP" ++ word32(count) ++ entries ++ [_]u8{ 0, 3 };
}

fn linkEntry(comptime kind: *const [4]u8, comptime body: []const u8) []const u8 {
    return [_]u8{ 0, 2 } ++ kind ++ body;
}

fn expectLinks(walk: t.LinkWalk, start: t.LinkStart, entries_at: u32, undecoded_at: u32, kinds: []const u32, version: ?[]const u8, body: []const u8) !void {
    const doc = if (version) |word| try looseDoc(&.{ .{ .tag = "LIbd", .body = body }, .{ .tag = "vers", .body = word } }) else try looseDoc(&.{.{ .tag = "LIbd", .body = body }});
    defer doc.deinit(gpa);
    const rows = doc.tables.link_info;
    try testing.expectEqualSlices(t.LinkWalk, &.{walk}, rows.items(.walk));
    try testing.expectEqualSlices(t.LinkStart, &.{start}, rows.items(.start));
    try testing.expectEqual(entries_at, rows.items(.entries_at)[0]);
    try testing.expectEqual(undecoded_at, rows.items(.undecoded_at)[0]);
    try testing.expectEqualSlices(u32, kinds, doc.tables.link_entry.items(.kind));
    try testing.expectEqual(kinds.len, rows.items(.entries_count)[0]);
}

test "a link info is its header, its count and its terminator, walked by a version and not without one" {
    const none = comptime linkInfo(0, "");
    try expectLinks(.walked, .plain, 10, 10, &.{}, &lv20, none);
    try expectLinks(.walked, .plain, 10, 10, &.{}, null, none);
    const unknown = comptime linkInfo(1, linkEntry("ZZZZ", &.{ 1, 2, 3, 4 }));
    try expectLinks(.stopped, .plain, 10, 10, &.{}, &lv20, unknown);
    try expectLinks(.unversioned, .plain, 10, 10, &.{}, null, unknown);
    try expectLinks(.short, .plain, 0, 0, &.{}, &lv20, &.{ 0, 1, 2, 3 });
    try expectLinks(.stopped, .plain, 10, 10, &.{}, &lv20, comptime linkInfo(0, &.{9}));
    try expectLinks(.stopped, .plain, 10, 10, &.{}, &lv20, comptime linkInfo(links.limit.entries + 1, linkEntry("VILB", basic_link)));
    try expectLinks(.stopped, .plain, 10, 10, &.{}, &lv20, comptime linkInfo(1, [_]u8{ 0, 1 } ++ "VILB" ++ basic_link));
}

test "each kind of link entry is walked to the terminator by the version that saved it" {
    const api_cache = zero4 ++ zero4 ++ [_]u8{ 0, 0, 0 } ++ zero4;
    const class_chain = [_]u8{ 0, 0, 0, 1, 1, 'A' } ++ empty_path ++ zero4 ++ [_]u8{ 0, 0, 0, 1, 0, 0, 0, 1, 1, 'B' } ++ empty_path ++ zero4;
    const typed = basic_link ++ [_]u8{ 0, 0, 0x42 } ++ zero4 ++ zero4;
    const Case = struct { version: []const u8, kind: *const [4]u8, body: []const u8 };
    const cases = comptime [_]Case{
        .{ .version = &lv20, .kind = "TCPI", .body = basic_link ++ api_cache ++ zero4 ++ [_]u8{ 0, 0, 0, 0, 1 } ++ class_chain ++ zero4 },
        .{ .version = &lv20, .kind = "AXVT", .body = basic_link ++ [_]u8{ 0, 0, 0 } ++ zero4 ++ zero4 ++ @as([40]u8, @splat(0)) },
        .{ .version = &lv13, .kind = "RCFL", .body = basic_link ++ zero4 ++ zero4 ++ zero4 ++ [_]u8{ 0, 0, 0, 1, 0, 0, 0, 1, 0, 4, 0, 0x20, 0, 1, 0, 0 } ++ zero4 },
        .{ .version = &lv13, .kind = "RVPI", .body = basic_link ++ api_cache },
        .{ .version = &lv20, .kind = "DNVA", .body = basic_link ++ empty_path ++ zero4 },
        .{ .version = &lv20, .kind = "DSVr", .body = typed },
        .{ .version = &lv20, .kind = "XNVI", .body = typed ++ empty_path ++ zero4 ++ [_]u8{ 0, 0, 0, 1, 'A' } },
        .{ .version = &lv20, .kind = "VIGV", .body = basic_link ++ [_]u8{ 0, 0, 0x42 } ++ zero4 ++ @as([36]u8, @splat('0')) },
        .{ .version = &lv20, .kind = "EiVr", .body = basic_link ++ [_]u8{ 0, 0, 0, 1, '0' } ++ zero4 ++ zero4 ++ zero4 ++ [_]u8{0} },
        .{ .version = &lv8_2, .kind = "DNDA", .body = zero4 ++ empty_path ++ zero4 ++ [_]u8{ 0, 0 } ++ @as([24]u8, @splat(0)) ++ zero4 ++ zero4 ++ [_]u8{ 1, 'a', 1, 'b', 1, 'c', 1, 'd' } ++ zero4 },
    };
    inline for (cases) |case| {
        const body = comptime linkInfo(1, linkEntry(case.kind, case.body));
        try expectLinks(.walked, .plain, 10, body.len - 2, &.{lw.blocks.fourCc(case.kind)}, case.version, body);
    }
    inline for ([_][]const u8{ &.{ 2, 'a', 'b', 0 }, &.{ 3, 'a', 'b', 'c' } }) |name| {
        const sub_vi = comptime linkInfo(1, linkEntry("IUVI", typed ++ empty_path ++ zero4 ++ name));
        try expectLinks(.walked, .plain, 10, sub_vi.len - 2, &.{lw.blocks.fourCc("IUVI")}, &lv20, sub_vi);
    }
    try expectLinks(.stopped, .plain, 10, 10, &.{}, &lv20, comptime linkInfo(1, linkEntry("IUVI", typed ++ empty_path ++ zero4 ++ [_]u8{ 2, 'a', 'b' })));
    try expectLinks(.stopped, .plain, 10, 10, &.{}, &lv20, comptime linkInfo(2, linkEntry("VILB", basic_link[0 .. basic_link.len - 2])));
    const two = comptime linkInfo(2, linkEntry("VILB", basic_link) ++ linkEntry("DSVr", [_]u8{ 0, 0 } ++ typed));
    try expectLinks(.walked, .plain, 10, two.len - 2, &.{ lw.blocks.fourCc("VILB"), lw.blocks.fourCc("DSVr") }, &lv20, two);
    const second_at = 10 + 6 + basic_link.len;
    try expectLinks(.stopped, .plain, 10, second_at, &.{lw.blocks.fourCc("VILB")}, &lv20, comptime linkInfo(2, linkEntry("VILB", basic_link) ++ linkEntry("ZZZZ", typed)));
    try expectLinks(.stopped, .plain, 10, second_at, &.{lw.blocks.fourCc("VILB")}, &lv20, comptime linkInfo(2, linkEntry("VILB", basic_link) ++ linkEntry("DSVr", [_]u8{ 0, 0 } ++ typed) ++ [_]u8{7}));
    try expectLinks(.stopped, .plain, 10, second_at, &.{lw.blocks.fourCc("VILB")}, &lv20, comptime linkInfo(3, linkEntry("VILB", basic_link)));
    try expectLinks(.stopped, .plain, 10, 10, &.{}, &lv20, comptime linkInfo(1, linkEntry("VILB", basic_link) ++ [_]u8{7}));
}

test "a walked entry places the name and the path of what it links" {
    const linked_path = comptime pathOf(1, &.{ "", "Parent", "Child.ctl" });
    const names = [_]u8{ 0, 0, 0, 2, 9 } ++ "Lib.lvlib" ++ [_]u8{9} ++ "Child.ctl";
    const body = comptime linkInfo(1, linkEntry("VILB", names ++ linked_path ++ zero4));
    const doc = try looseDoc(&.{ .{ .tag = "LIvi", .body = body }, .{ .tag = "vers", .body = &lv20 } });
    defer doc.deinit(gpa);
    const entries = doc.tables.link_entry;
    try testing.expectEqualSlices(t.LinkWalk, &.{.walked}, doc.tables.link_info.items(.walk));
    try testing.expectEqualSlices(u32, &.{10}, entries.items(.at));
    try testing.expectEqualSlices(u32, &.{@intCast(body.len - 2)}, entries.items(.end));
    try testing.expectEqualSlices(u32, &.{16}, entries.items(.qualified_name_at));
    try testing.expectEqualSlices(u32, &.{16 + names.len}, entries.items(.path_at));
    try testing.expectEqualSlices(u32, &.{linked_path.len}, entries.items(.path_len));
    try testing.expectEqual(linked_path.len, links.pathLen(body, 16 + names.len));
    try testing.expectEqual(0, links.pathLen(comptime linkInfo(1, linkEntry("VILB", basic_link)), 20));
    try testing.expectEqual(0, links.pathLen("PTH0", 0));
}

test "a file saved before LabVIEW 14 may name itself before the count" {
    const named = [_]u8{ 0, 1 } ++ "LVIN" ++ [_]u8{5} ++ "A.lvl" ++ [_]u8{ 0, 1, 0, 9 } ++ word32(1) ++ comptime linkEntry("VILB", [_]u8{ 0, 0 } ++ basic_link) ++ [_]u8{ 0, 3 };
    try expectLinks(.walked, .library, 20, named.len - 2, &.{lw.blocks.fourCc("VILB")}, &lv13, named);
    try expectLinks(.stopped, .plain, 10, 10, &.{}, &lv20, named);
    const past = [_]u8{ 0, 1 } ++ "LVIN" ++ [_]u8{1} ++ "A" ++ [_]u8{ 0xff, 0xff, 0, 0, 0, 0, 0, 3 };
    try expectLinks(.stopped, .plain, 10, 10, &.{}, &lv13, past);
}

const emf_header_len = 88;

fn le32(comptime value: u32) [4]u8 {
    var word: [4]u8 = undefined;
    std.mem.writeInt(u32, &word, value, .little);
    return word;
}

fn emfHeader(comptime size: u32, comptime rest: []const u8) []const u8 {
    var header: [emf_header_len]u8 = @splat(0);
    lw.blocks.put(.emf_metafile, "header_size", &header, size);
    lw.blocks.put(.emf_metafile, "bounds_right", &header, 640);
    lw.blocks.put(.emf_metafile, "bounds_bottom", &header, -480);
    const whole = le32(1) ++ header[4..40] ++ " EMF" ++ header[44..] ++ rest;
    return whole;
}

fn emfRecord(comptime kind: lw.catalogue.EmfRecordType, comptime parameters: []const u8) []const u8 {
    return le32(@intCast(kind.code())) ++ le32(@intCast(8 + parameters.len)) ++ parameters;
}

test "a metafile is a header record that states its size, then records that state theirs, to the end record" {
    const select = comptime emfRecord(.select_object, &le32(7));
    const end = comptime emfRecord(.eof, &(le32(0) ++ le32(16) ++ le32(20)));
    const body = comptime emfHeader(96, &@as([8]u8, @splat(0xee))) ++ select ++ end;
    try expectBlock(.none, 0, "WEMF", body);
    try expectItems(&.{ 96, 96, 108 }, "WEMF", body);
    try expectUndecoded(8, "WEMF", body);
    const view = lw.blocks.View(.emf_metafile).init(body).?;
    try testing.expectEqual(640, view.get("bounds_right"));
    try testing.expectEqual(-480, view.get("bounds_bottom"));
    try testing.expectEqualSlices(u8, &@as([8]u8, @splat(0xee)), view.get("header_rest"));
    var records = view.get("records");
    const first = (try records.next()).?;
    try testing.expectEqual(lw.catalogue.EmfRecordType.select_object, first.named("type", lw.catalogue.EmfRecordType));
    try testing.expectEqualSlices(u8, &le32(7), first.get("parameters"));
    const last = (try records.next()).?;
    try testing.expectEqual(20, last.get("size"));
    try testing.expectEqual(12, last.get("parameters").len);
    try testing.expectEqual(null, try records.next());
    try expectBlock(.none, 0, "WEMF", comptime emfHeader(88, "") ++ end);
}

test "a metafile whose signature, sizes or end do not hold faults where it breaks" {
    const end = comptime emfRecord(.eof, &@as([12]u8, @splat(0)));
    const body = comptime emfHeader(88, "") ++ emfRecord(.set_map_mode, &le32(8)) ++ end;
    var damaged: [body.len]u8 = body[0..body.len].*;
    damaged[40] = 0;
    try expectBlock(.value, 40, "WEMF", &damaged);
    damaged = body[0..body.len].*;
    damaged[0] = 2;
    try expectBlock(.value, 0, "WEMF", &damaged);
    damaged = body[0..body.len].*;
    damaged[58] = 1;
    try expectBlock(.value, 58, "WEMF", &damaged);
    damaged = body[0..body.len].*;
    damaged[4] = 90;
    try expectBlock(.value, 4, "WEMF", &damaged);
    damaged[4] = 84;
    try expectBlock(.extent, 4, "WEMF", &damaged);
    damaged = body[0..body.len].*;
    damaged[5] = 0x7f;
    try expectBlock(.extent, 4, "WEMF", &damaged);
    damaged = body[0..body.len].*;
    damaged[88 + 4] = 13;
    try expectBlock(.value, 88 + 4, "WEMF", &damaged);
    damaged[88 + 4] = 4;
    try expectBlock(.extent, 88 + 4, "WEMF", &damaged);
    damaged[88 + 4] = 40;
    try expectBlock(.extent, 88 + 4, "WEMF", &damaged);
    damaged = body[0..body.len].*;
    damaged[100 + 4] = 21;
    try expectBlock(.value, 100 + 4, "WEMF", &damaged);
    try expectBlock(.tail, body.len, "WEMF", body ++ [_]u8{ 0, 0, 0, 0 });
    try expectBlock(.truncated, 100, "WEMF", body[0..100]);
    try expectBlock(.truncated, 104, "WEMF", body[0..104]);
    try expectBlock(.truncated, 44, "WEMF", body[0..47]);
    try expectBlock(.truncated, 0, "WEMF", "");
}

const instance_file = "RSRC\r\n\x00\x03LVINLBVW";

fn instanceSlot(comptime text: []const u8) [lw.instances.slot_len]u8 {
    var slot: [lw.instances.slot_len]u8 = @splat(0);
    slot[0] = text.len;
    @memcpy(slot[1..][0..text.len], text);
    return slot;
}

test "an instance directory is a count and that many slots, each a name and zeros" {
    const body = word32(2) ++ instanceSlot("one.vi") ++ instanceSlot("two.vi");
    try expectBlock(.none, 0, "VINS", &body);
    const view = lw.blocks.View(.instance_directory).init(&body).?;
    try testing.expectEqual(2, view.get("count"));
    var slots = view.get("slots");
    try testing.expectEqualStrings("one.vi", (try slots.next()).?.get("name"));
    try testing.expectEqualStrings("two.vi", (try slots.next()).?.get("name"));
    try testing.expectEqual(null, try slots.next());
    try testing.expectEqualStrings("two.vi", lw.instances.name(&body, lw.instances.slotAt(2, 1)));
    try testing.expectEqual(lw.instances.unlisted, lw.instances.slotAt(2, 2));
    try expectBlock(.none, 0, "VINS", &word32(0));
    try expectBlock(.none, 0, "VINS", &(word32(1) ++ instanceSlot(&@as([255]u8, @splat(0x78)))));
    try expectBlock(.extent, 0, "VINS", &(word32(3) ++ instanceSlot("one.vi") ++ instanceSlot("two.vi")));
    try expectBlock(.tail, 4 + lw.instances.slot_len, "VINS", &(word32(1) ++ instanceSlot("one.vi") ++ instanceSlot("two.vi")));
    try expectBlock(.extent, 0, "VINS", body[0 .. body.len - 1]);
    try expectBlock(.truncated, 0, "VINS", &.{ 0, 0 });
    var filled = body;
    filled[4 + 1 + "one.vi".len + 3] = 1;
    try expectBlock(.value, 4 + 1 + "one.vi".len + 3, "VINS", &filled);
    filled = body;
    filled[body.len - 1] = 0x20;
    try expectBlock(.value, body.len - 1, "VINS", &filled);
}

test "a section that begins with the container signature is an instance file, and any other a directory" {
    try testing.expectEqual(t.BlockLayout.instance_file, lw.block_layouts.layoutOf(tagWord("VINS"), instance_file));
    try testing.expectEqual(t.BlockLayout.instance_directory, lw.block_layouts.layoutOf(tagWord("VINS"), "RSR"));
    try expectBlock(.none, 0, "VINS", instance_file);
    try expectBlock(.none, 0, "VINS", "RSRC");
}

fn expectInstances(sections: []const u32, directories: []const u32, slots: []const u32, parts: []const Part) !void {
    const doc = try looseDoc(parts);
    defer doc.deinit(gpa);
    const rows = doc.tables.instance;
    try testing.expectEqualSlices(u32, sections, @ptrCast(rows.items(.section)));
    try testing.expectEqualSlices(u32, directories, @ptrCast(rows.items(.directory)));
    try testing.expectEqualSlices(u32, slots, rows.items(.slot_at));
}

test "each instance file of a block takes the slot of its position in the directory before it" {
    const directory = word32(2) ++ instanceSlot("one.vi") ++ instanceSlot("two.vi");
    const second = 4 + lw.instances.slot_len;
    try expectInstances(&.{ 2, 3 }, &.{ 1, 1 }, &.{ 4, second }, &.{ .{ .tag = "MUID", .body = &word32(1) }, .{ .tag = "VINS", .body = &directory }, .{ .tag = "VINS", .index = 1, .body = instance_file }, .{ .tag = "VINS", .index = 2, .body = instance_file } });
    try expectInstances(&.{ 1, 2, 3 }, &.{ 0, 0, 0 }, &.{ 4, second, 0 }, &.{ .{ .tag = "VINS", .body = &directory }, .{ .tag = "VINS", .index = 1, .body = instance_file }, .{ .tag = "VINS", .index = 2, .body = instance_file }, .{ .tag = "VINS", .index = 3, .body = instance_file } });
    try expectInstances(&.{ 0, 1 }, &.{ 0, 0 }, &.{ 0, 0 }, &.{ .{ .tag = "VINS", .body = instance_file }, .{ .tag = "VINS", .index = 1, .body = instance_file } });
    try expectInstances(&.{1}, &.{0}, &.{0}, &.{ .{ .tag = "VINS", .body = directory[0 .. directory.len - 1] }, .{ .tag = "VINS", .index = 1, .body = instance_file } });
    try expectInstances(&.{ 1, 3 }, &.{ 0, 0 }, &.{ 4, 0 }, &.{ .{ .tag = "VINS", .body = &directory }, .{ .tag = "VINS", .index = 1, .body = instance_file }, .{ .tag = "VINS", .body = &word32(0) }, .{ .tag = "VINS", .index = 1, .body = instance_file } });
    try expectInstances(&.{}, &.{}, &.{}, &.{ .{ .tag = "VINS", .body = &directory }, .{ .tag = "VINS", .index = 1, .body = &.{ 1, 2 } } });
    try expectInstances(&.{}, &.{}, &.{}, &.{.{ .tag = "LVSR", .body = instance_file }});
}

const compiled = lw.compiled_code;

fn codeHeader(comptime architecture: *const [4]u8, comptime layout_word: u32, comptime chunk_at: u32) [chunk_at]u8 {
    var head: [chunk_at]u8 = @splat(0);
    lw.blocks.put(.compiled_code, "code_start", &head, 24);
    lw.blocks.put(.compiled_code, "architecture", &head, tagWord(architecture));
    lw.blocks.put(.compiled_code, "code_size", &head, 8);
    lw.blocks.put(.compiled_code, "layout_word", &head, layout_word);
    @memcpy(head[20..24], "code");
    const wide = lw.catalogue.CodeArchitecture.is64Bit(@fromBackingInt(tagWord(architecture))).?;
    compiled.pointer.put(&head, compiled.pointerAt(layout_word, wide), chunk_at);
    return head;
}

fn codeName(comptime text: []const u8) [4 + text.len + (4 - text.len % 4) % 4]u8 {
    const padding: [(4 - text.len % 4) % 4]u8 = @splat(0);
    return le32(text.len) ++ text[0..text.len].* ++ padding;
}

fn expectCode(fault: t.CodeFault, at: u32, chunk: t.CodeChunk, symbols: []const u32, body: []const u8) !void {
    const doc = try parseSection("VICD", body);
    defer doc.deinit(gpa);
    const rows = doc.tables.compiled_code;
    try testing.expectEqualSlices(t.CodeFault, &.{fault}, rows.items(.fault));
    try testing.expectEqual(at, rows.items(.fault_at)[0]);
    if (fault == .none) try testing.expectEqual(chunk, rows.items(.chunk)[0]);
    try testing.expectEqualSlices(u32, symbols, doc.tables.code_symbol.items(.at));
    try testing.expectEqual(symbols.len, rows.items(.symbols_count)[0]);
    const located = compiled.locate(body);
    if (fault != .names) try testing.expectEqual(fault, located.fault);
}

test "compiled code points to a bare chunk that states its own offset, from 28 or from 36 by its layout word" {
    const zeros12: [12]u8 = @splat(0);
    const modern = codeHeader("i386", 0x103, 48) ++ "CODE".* ++ zeros12 ++ le32(48);
    try expectCode(.none, 0, .bare32, &.{}, &modern);
    try testing.expectEqualSlices(u32, &.{ 36, 48 }, &.{ compiled.locate(&modern).pointer_at, compiled.locate(&modern).chunk_at });
    const header = compiled.Header.init(&modern).?;
    try testing.expectEqual(24, header.get("code_start"));
    try testing.expectEqual(8, header.get("code_size"));
    try testing.expectEqual(lw.catalogue.CodeArchitecture.i386, header.named("architecture", lw.catalogue.CodeArchitecture));
    const legacy = codeHeader("i386", 0, 44) ++ "CODE".* ++ zeros12 ++ le32(44);
    try expectCode(.none, 0, .bare32, &.{}, &legacy);
    try testing.expectEqual(28, compiled.locate(&legacy).pointer_at);
    const zeros28: [28]u8 = @splat(0);
    const wide = codeHeader("wx64", 0x103, 48) ++ "CODE".* ++ zeros28 ++ le32(48) ++ le32(0);
    try expectCode(.none, 0, .bare64, &.{}, &wide);
    try testing.expectEqual(40, compiled.locate(&wide).pointer_at);
    try testing.expectEqual(32, compiled.pointerAt(3, true));
    try expectCode(.head, 48, .table64, &.{}, &(codeHeader("mx64", 0x103, 48) ++ "CODE".* ++ zeros12 ++ le32(48)));
    try expectCode(.self_offset, 48 + 16, .bare32, &.{}, &(codeHeader("i386", 0x103, 48) ++ "CODE".* ++ zeros12 ++ le32(44)));
    try expectCode(.tag, 48, .bare32, &.{}, &(codeHeader("i386", 0x103, 48) ++ "CODF".* ++ zeros12 ++ le32(48)));
    try expectCode(.architecture, 4, .bare32, &.{}, &(codeHeader("i386", 0x103, 48)[0..4].* ++ "i387".* ++ modern[8..].*));
    var damaged = modern;
    damaged[22] = 0x41;
    try expectCode(.header, 0, .bare32, &.{}, &damaged);
    try expectCode(.header, 0, .bare32, &.{}, modern[0..20]);
    try expectCode(.pointer, 36, .bare32, &.{}, modern[0..38]);
    try expectCode(.outside, 36, .bare32, &.{}, modern[0 .. modern.len - 1]);
    damaged = modern;
    damaged[36] = 39;
    try expectCode(.outside, 36, .bare32, &.{}, &damaged);
}

test "a symbol table is a head, a count and that many names padded to four bytes, which end the body" {
    const zeros12: [12]u8 = @splat(0);
    const head = codeHeader("i386", 0x103, 48) ++ "CODE".* ++ zeros12 ++ le32(48);
    const body = head ++ le32(2) ++ codeName("abc") ++ codeName("defgh");
    try expectCode(.none, 0, .table32, &.{ 72, 80 }, &body);
    try testing.expectEqual(80, compiled.nameEnd(&body, 72));
    try testing.expectEqual(null, compiled.nameEnd(&body, body.len - 3));
    try expectCode(.none, 0, .table32, &.{}, &(head ++ le32(0)));
    try expectCode(.names, body.len, .table32, &.{}, &(head ++ le32(3) ++ codeName("abc") ++ codeName("defgh")));
    try expectCode(.names, 80, .table32, &.{}, &(head ++ le32(1) ++ codeName("abc") ++ codeName("defgh")));
    try expectCode(.count, 68, .table32, &.{}, &(head ++ le32(9) ++ codeName("abc")));
    try expectCode(.names, 80, .table32, &.{}, body[0 .. body.len - 4]);
    const zeros16: [16]u8 = @splat(0);
    const wide = codeHeader("AM64", 0x100, 48) ++ "CODE".* ++ le32(0x1234) ++ zeros16 ++ le32(48) ++ le32(0) ++ le32(1) ++ codeName("main");
    try expectCode(.none, 0, .table64, &.{84}, &wide);
    try testing.expectEqual(0x1234, compiled.Form(.table64).init(wide[48..84]).?.get("code_image_size"));
    var lying = wide;
    lying[48 + 24] = 47;
    try expectCode(.self_offset, 48 + 24, .table64, &.{}, &lying);
}

const accounting = lw.accounting;

fn accountOf(file: []const u8) !accounting.Totals {
    var diagnostic: lw.Diagnostic = .{};
    return accounting.account(gpa, file, &diagnostic);
}

fn expectTiled(totals: *const accounting.Totals, file_len: usize) !void {
    var parts: u64 = 0;
    for (accounting.file_parts) |key| parts += totals.get(key);
    try testing.expectEqual(file_len, totals.get(.file));
    try testing.expectEqual(file_len, parts);
    try testing.expectEqual(totals.get(.inflated), totals.get(.inflated_decoded) + totals.get(.inflated_undecoded));
}

test "a file is counted by its container, its section lengths, its padding and what its payloads decode to" {
    const title = [_]u8{ 2, 'H', 'i' };
    const cout = word32(1) ++ word32(2) ++ word32(3);
    const file = try buildRsrc(&.{ .{ .tag = "TITL", .sections = &.{&title} }, .{ .tag = "MUID", .sections = &.{&word32(7)} }, .{ .tag = "ZZZZ", .sections = &.{&.{ 1, 2, 3, 4, 5 }} }, .{ .tag = "OBSG", .sections = &.{&.{ 1, 2, 3 }} }, .{ .tag = "COUT", .sections = &.{&cout} } });
    defer gpa.free(file);
    const totals = try accountOf(file);
    try expectTiled(&totals, file.len);
    try testing.expectEqual(container.header_size, totals.get(.header));
    try testing.expectEqual(5, totals.get(.sections));
    try testing.expectEqual(5 * container.word_size, totals.get(.section_lengths));
    try testing.expectEqual(1 + 3 + 1, totals.get(.alignment));
    try testing.expectEqual(0, totals.get(.gaps));
    const cout_undecoded = lw.blocks.decode(.cout_record, &cout).undecoded;
    try testing.expect(cout_undecoded != 0);
    try testing.expectEqual(title.len + 4 + cout.len - cout_undecoded, totals.get(.decoded));
    try testing.expectEqual(5 + 3 + cout_undecoded, totals.get(.undecoded));
    try testing.expectEqual(container.info.block_list_rel - container.header_size + container.info.min_block_list_rel - container.info.name_table_rel, totals.get(.info_retained));
    try testing.expectEqual(0, totals.get(.compressed) + totals.get(.inflated) + totals.get(.instance_files));
}

test "a file whose data area does not lie between its header and its info area is counted as a gap" {
    const file = try buildRsrc(&.{.{ .tag = "MUID", .sections = &.{&word32(7)} }});
    defer gpa.free(file);
    const whole = try accountOf(file);
    try expectTiled(&whole, file.len);
    try testing.expectEqual(4, whole.get(.decoded));
    std.mem.writeInt(u32, file[container.header.data_offset..][0..4], 8, .big);
    if (accountOf(file)) |damaged| {
        try expectTiled(&damaged, file.len);
        try testing.expectEqual(0, damaged.get(.decoded) + damaged.get(.section_lengths));
        try testing.expectEqual(8, damaged.get(.gaps));
    } else |err| try testing.expect(err != error.OutOfMemory);
}

test "an instance file is counted by its own parts in place of its payload, and one that does not parse is not decoded" {
    const inner = try buildRsrc(&.{.{ .tag = "MUID", .sections = &.{&word32(7)} }});
    defer gpa.free(inner);
    const directory = word32(1) ++ instanceSlot("inner.vi");
    const file = try buildRsrc(&.{.{ .tag = "VINS", .sections = &.{ &directory, inner, "RSRC\r\n" } }});
    defer gpa.free(file);
    const totals = try accountOf(file);
    try expectTiled(&totals, file.len);
    try testing.expectEqual(1, totals.get(.instance_files));
    try testing.expectEqual(1, totals.get(.instance_files_refused));
    try testing.expectEqual(2 * container.header_size, totals.get(.header));
    try testing.expectEqual(directory.len + 4, totals.get(.decoded));
    try testing.expectEqual(6, totals.get(.undecoded));
    try testing.expectEqual(4, totals.get(.sections));
}

test "every section of a file of many empty link infos is counted once, by the reader of its own row" {
    const many = 1 << 15;
    const empty: [many][]const u8 = @splat("");
    const file = try buildRsrc(&.{ .{ .tag = "LIvi", .sections = &empty }, .{ .tag = "MUID", .sections = &.{&word32(7)} } });
    defer gpa.free(file);
    const totals = try accountOf(file);
    try expectTiled(&totals, file.len);
    try testing.expectEqual(many + 1, totals.get(.sections));
    try testing.expectEqual((many + 1) * container.word_size, totals.get(.section_lengths));
    try testing.expectEqual(4, totals.get(.decoded));
    try testing.expectEqual(0, totals.get(.undecoded) + totals.get(.gaps) + totals.get(.alignment));
}

test "two descriptors of one place are one segment, read as the later section" {
    const file = try buildRsrc(&.{ .{ .tag = "ZZZZ", .sections = &.{&word32(7)} }, .{ .tag = "MUID", .sections = &.{&word32(7)} } });
    defer gpa.free(file);
    const first = try accountOf(file);
    try testing.expectEqual(4, first.get(.decoded));
    try testing.expectEqual(4, first.get(.undecoded));
    const descriptors_at = file.len - fixture_name.len - 1 - 2 * container.descriptor.size;
    const shared = file[descriptors_at + container.descriptor.sec_rel ..][0..4].*;
    @memcpy(file[descriptors_at + container.descriptor.size + container.descriptor.sec_rel ..][0..4], &shared);
    const aliased = try accountOf(file);
    try expectTiled(&aliased, file.len);
    try testing.expectEqual(1, aliased.get(.sections));
    try testing.expectEqual(4, aliased.get(.decoded));
    try testing.expectEqual(0, aliased.get(.undecoded));
    try testing.expectEqual(8, aliased.get(.gaps));
}

test "a gap is alignment when it is the zero bytes that reach a multiple of four before a section" {
    try testing.expect(accounting.isAlignment(&.{ 0, 0, 0 }, 5, true));
    try testing.expect(!accounting.isAlignment(&.{ 0, 0, 0 }, 5, false));
    try testing.expect(!accounting.isAlignment(&.{ 0, 1, 0 }, 5, true));
    try testing.expect(!accounting.isAlignment(&.{ 0, 0 }, 5, true));
    try testing.expect(!accounting.isAlignment(&.{}, 8, true));
    try testing.expect(!accounting.isAlignment(&.{ 0, 0, 0, 0 }, 8, true));
}
