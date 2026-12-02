const std = @import("std");
const Allocator = std.mem.Allocator;
const blocks = @import("blocks.zig");
const layouts = @import("block_layouts.zig");
const inflate = @import("inflate.zig");
const t = @import("tables.zig");

pub const Accounting = t.ImageAccounting;
pub const max_inflated_content = t.max_picture_inflated_bytes;
pub const Stopped = error{ContentLimit};

comptime {
    std.debug.assert(max_inflated_content <= std.math.maxInt(@FieldType(Accounting, "inflated_content_bytes")));
}

pub const ChunkType = enum(u32) {
    image_data = blocks.fourCc("IDAT"),
    compressed_text = blocks.fourCc("zTXt"),
    colour_profile = blocks.fourCc("iCCP"),
    international_text = blocks.fourCc("iTXt"),
    image_end = blocks.fourCc("IEND"),
    _,
};

pub const Chunk = blocks.Record(&layouts.png_chunk);

pub const international_text = struct {
    pub const flag_after_keyword = 1;
    pub const method_after_keyword = 2;
    pub const language_after_keyword = 3;
    pub const compressed = 1;
};

pub const compressed_text = struct {
    pub const stream_after_keyword = 2;
};

pub fn ancillaryStreamAt(kind: ChunkType, data: []const u8) ?usize {
    switch (kind) {
        .compressed_text, .colour_profile => {
            const keyword_end = std.mem.indexOfScalar(u8, data, 0) orelse return null;
            const at = keyword_end + compressed_text.stream_after_keyword;
            return if (at > data.len) null else at;
        },
        .international_text => {
            const keyword_end = std.mem.indexOfScalar(u8, data, 0) orelse return null;
            const language = keyword_end + international_text.language_after_keyword;
            if (language > data.len or data[keyword_end + international_text.flag_after_keyword] != international_text.compressed) return null;
            const language_end = std.mem.indexOfScalarPos(u8, data, language, 0) orelse return null;
            const translated_end = std.mem.indexOfScalarPos(u8, data, language_end + 1, 0) orelse return null;
            return translated_end + 1;
        },
        else => return null,
    }
}

pub fn crcHolds(chunk: *const Chunk) bool {
    const checked = chunk.body[chunk.starts[1]..chunk.starts[3]];
    return std.hash.Crc32.hash(checked) == chunk.get("crc");
}

const Count = struct {
    gpa: Allocator,
    total: Accounting = .{},
    first_image_data: []const u8 = &.{},
    joined_image_data: std.ArrayList(u8) = .empty,

    fn inflates(count: *Count, compressed: []const u8) (Allocator.Error || Stopped)!void {
        const bound = inflate.zlibBound(compressed) orelse return;
        const left = max_inflated_content - count.total.inflated_content_bytes;
        const inflated = try inflate.zlibAlloc(count.gpa, compressed, left) orelse return if (bound > left) error.ContentLimit;
        defer count.gpa.free(inflated);
        count.total.compressed_content_bytes +|= @intCast(compressed.len);
        count.total.inflated_content_bytes += @intCast(inflated.len);
    }

    fn imageData(count: *Count, data: []const u8) Allocator.Error!void {
        if (count.first_image_data.len == 0) {
            count.first_image_data = data;
            return;
        }
        if (count.joined_image_data.items.len == 0) try count.joined_image_data.appendSlice(count.gpa, count.first_image_data);
        try count.joined_image_data.appendSlice(count.gpa, data);
    }

    fn image(count: *Count) (Allocator.Error || Stopped)!void {
        const joined = count.joined_image_data.items;
        try count.inflates(if (joined.len != 0) joined else count.first_image_data);
        count.first_image_data = &.{};
        count.joined_image_data.clearRetainingCapacity();
    }

    fn chunk(count: *Count, one: *const Chunk) (Allocator.Error || Stopped)!void {
        const total = &count.total;
        const data = one.get("data");
        total.chunks += 1;
        total.model_bytes += @intCast(one.starts[2] - one.starts[0]);
        const crc_len: u32 = @intCast(one.starts[4] - one.starts[3]);
        if (crcHolds(one)) {
            total.model_bytes += crc_len;
            total.crc_verified += 1;
        } else {
            total.copied_bytes += crc_len;
        }
        const kind: ChunkType = @fromBackingInt(one.get("type"));
        if (kind == .image_data) {
            total.copied_bytes += @intCast(data.len);
            return count.imageData(data);
        }
        const stream_at = ancillaryStreamAt(kind, data) orelse {
            total.model_bytes += @intCast(data.len);
            if (kind == .image_end) try count.image();
            return;
        };
        total.model_bytes += @intCast(stream_at);
        total.copied_bytes += @intCast(data.len - stream_at);
        try count.inflates(data[stream_at..]);
    }
};

fn hasField(comptime list: []const blocks.Field, comptime name: []const u8) bool {
    @setEvalBranchQuota(name_lookup_branches);
    for (list) |field| {
        if (std.mem.eql(u8, field.name, name)) return true;
    }
    return false;
}

const name_lookup_branches = 1 << 16;

fn stream(gpa: Allocator, comptime layout: t.BlockLayout, body: []const u8) (Allocator.Error || Stopped)!?Accounting {
    const view = blocks.View(layout).init(body) orelse return null;
    const header_at = comptime blocks.offsetOf(layout, "header_length");
    var count: Count = .{ .gpa = gpa };
    defer count.joined_image_data.deinit(gpa);
    count.total.model_bytes = header_at;
    try count.chunk(&try Chunk.at(body, header_at, null));
    var chunks = view.get("chunks");
    while (try chunks.next()) |one| try count.chunk(&one);
    try count.image();
    if (comptime hasField(layouts.fieldsOf(layout), "trailer")) count.total.copied_bytes += @intCast(view.get("trailer").len);
    return count.total;
}

pub fn account(gpa: Allocator, layout: t.BlockLayout, body: []const u8) Allocator.Error!?Accounting {
    var total: Accounting = switch (layout) {
        inline .png_stream, .mng_stream, .data_space_png, .data_space_padded_png => |declared| stream(gpa, declared, body) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.ContentLimit => return .{ .layout = @backingInt(layout), .fault = @backingInt(t.BlockFault.content_limit) },
        } orelse return null,
        .data_space_raster => raster: {
            const view = blocks.View(.data_space_raster).init(body) orelse return null;
            const trailer = view.get("trailer");
            break :raster .{ .model_bytes = @intCast(body.len - trailer.len), .copied_bytes = @intCast(trailer.len) };
        },
        .data_space_header_only => header: {
            _ = blocks.View(.data_space_header_only).init(body) orelse return null;
            break :header .{ .model_bytes = @intCast(body.len) };
        },
        else => return null,
    };
    total.layout = @backingInt(layout);
    return total;
}

const testing = std.testing;
const catalogue = @import("catalogue.zig");
const mngi = catalogue.BlockTag.mngi.word();
const dsim = catalogue.BlockTag.dsim.word();
const png_signature = "\x89PNG\r\n\x1a\n";
const mng_signature = "\x8aMNG\r\n\x1a\n";
const header_4x4 = [_]u8{ 0, 0, 0, 4, 0, 0, 0, 4, 8, 2, 0, 0, 0 };
const frame_9x7 = [_]u8{ 0, 0, 0, 9, 0, 0, 0, 7 } ++ @as([20]u8, @splat(0));
const opaque_image_data = [_]u8{ 0xde, 0xad, 0xbe, 0xef, 0x01, 0x02 };

fn appendChunk(out: *std.ArrayList(u8), kind: *const [4]u8, data: []const u8) !void {
    const gpa = testing.allocator;
    var word: [4]u8 = undefined;
    std.mem.writeInt(u32, &word, @intCast(data.len), .big);
    try out.appendSlice(gpa, &word);
    const checked = out.items.len;
    try out.appendSlice(gpa, kind);
    try out.appendSlice(gpa, data);
    std.mem.writeInt(u32, &word, std.hash.Crc32.hash(out.items[checked..]), .big);
    try out.appendSlice(gpa, &word);
}

const Part = struct { kind: *const [4]u8, data: []const u8 };

fn pngOf(parts: []const Part) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(testing.allocator);
    try out.appendSlice(testing.allocator, png_signature);
    try appendChunk(&out, "IHDR", &header_4x4);
    for (parts) |part| try appendChunk(&out, part.kind, part.data);
    try appendChunk(&out, "IEND", "");
    return out.toOwnedSlice(testing.allocator);
}

fn zlibOf(content: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try inflate.deflate(testing.allocator, &out, content);
    return testing.allocator.dupe(u8, out.written()[inflate.envelope.stream_at..]);
}

fn zlibContent(stream_bytes: []const u8) !?[]u8 {
    return inflate.zlibAlloc(testing.allocator, stream_bytes, inflate.max_inflated);
}

fn rasterHeader(comptime width: u16, comptime height: u16, comptime depth: u16, comptime pixel_bytes: i32) [46]u8 {
    var body: [46]u8 = @splat(0);
    blocks.put(.data_space_raster, "width", &body, width);
    blocks.put(.data_space_raster, "height", &body, height);
    blocks.put(.data_space_raster, "depth", &body, depth);
    blocks.put(.data_space_raster, "pixel_bytes", &body, pixel_bytes);
    blocks.put(.data_space_raster, "width2", &body, width);
    blocks.put(.data_space_raster, "height2", &body, height);
    blocks.put(.data_space_raster, "depth2", &body, depth);
    return body;
}

fn expectFault(fault: t.BlockFault, at: u32, layout: t.BlockLayout, tag: u32, body: []const u8) !void {
    try testing.expectEqual(layout, layouts.layoutOf(tag, body));
    const decoded = blocks.decode(layout, body);
    try testing.expectEqual(fault, decoded.fault);
    try testing.expectEqual(at, decoded.fault_at);
    try testing.expectEqual(null, try account(testing.allocator, layout, body));
}

fn accounted(tag: u32, body: []const u8) !Accounting {
    return (try account(testing.allocator, layouts.layoutOf(tag, body), body)).?;
}

test "a PNG stream is its header, its chunks to IEND and their checksums, and the image data is copied" {
    const png = try pngOf(&.{.{ .kind = "IDAT", .data = &opaque_image_data }});
    defer testing.allocator.free(png);
    try testing.expectEqual(t.BlockLayout.png_stream, layouts.layoutOf(mngi, png));
    const view = blocks.View(.png_stream).init(png).?;
    try testing.expectEqual(4, view.get("image_width"));
    try testing.expectEqual(4, view.get("image_height"));
    var chunks = view.get("chunks");
    const data = (try chunks.next()).?;
    try testing.expectEqual(@backingInt(ChunkType.image_data), data.get("type"));
    try testing.expectEqualSlices(u8, &opaque_image_data, data.get("data"));
    try testing.expect(crcHolds(&data));
    const end = (try chunks.next()).?;
    try testing.expectEqual(blocks.fourCc("IEND"), end.get("type"));
    try testing.expectEqual(0xae426082, end.get("crc"));
    try testing.expectEqual(null, try chunks.next());
    const total = try accounted(mngi, png);
    try testing.expectEqual(png.len, total.model_bytes + total.copied_bytes);
    try testing.expectEqual(Accounting{ .layout = @backingInt(t.BlockLayout.png_stream), .model_bytes = @intCast(png.len - opaque_image_data.len), .copied_bytes = opaque_image_data.len, .chunks = 3, .crc_verified = 3 }, total);
}

test "a checksum that does not hold is copied, and the stream still decodes" {
    const png = try pngOf(&.{.{ .kind = "IDAT", .data = &opaque_image_data }});
    defer testing.allocator.free(png);
    png[png.len - 1] ^= 0xff;
    const total = try accounted(mngi, png);
    try testing.expectEqual(2, total.crc_verified);
    try testing.expectEqual(3, total.chunks);
    try testing.expectEqual(opaque_image_data.len + 4, total.copied_bytes);
    try testing.expectEqual(png.len, total.model_bytes + total.copied_bytes);
}

test "an MNG stream is a 28-byte MHDR and chunks to MEND" {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(testing.allocator);
    try out.appendSlice(testing.allocator, mng_signature);
    try appendChunk(&out, "MHDR", &frame_9x7);
    try appendChunk(&out, "MEND", "");
    try testing.expectEqual(t.BlockLayout.mng_stream, layouts.layoutOf(mngi, out.items));
    const view = blocks.View(.mng_stream).init(out.items).?;
    try testing.expectEqual(9, view.get("frame_width"));
    try testing.expectEqual(7, view.get("frame_height"));
    const total = try accounted(mngi, out.items);
    try testing.expectEqual(2, total.chunks);
    try testing.expectEqual(out.items.len, total.model_bytes);
    out.items[11] = 12;
    try expectFault(.value, 8, .mng_stream, mngi, out.items);
}

test "a stream that does not run from its signature and header to its end chunk faults" {
    try expectFault(.value, 0, .mng_stream, mngi, "\x8aMNG\x00\x01\x02\x03");
    try expectFault(.truncated, 8, .png_stream, mngi, png_signature);
    const png = try pngOf(&.{});
    defer testing.allocator.free(png);
    const end_chunk_len = 12;
    try expectFault(.truncated, @intCast(png.len - end_chunk_len), .png_stream, mngi, png[0 .. png.len - end_chunk_len]);
    try expectFault(.truncated, @intCast(png.len - 4), .png_stream, mngi, png[0 .. png.len - 1]);
    const trailed = try std.mem.concat(testing.allocator, u8, &.{ png, &.{0} });
    defer testing.allocator.free(trailed);
    try expectFault(.tail, @intCast(png.len), .png_stream, mngi, trailed);
    const header_type_at = 12;
    png[header_type_at] = 'M';
    try expectFault(.value, header_type_at, .png_stream, mngi, png);
    png[header_type_at] = 'I';
    png[header_type_at - 1] = 14;
    try expectFault(.value, header_type_at - 4, .png_stream, mngi, png);
    png[header_type_at - 1] = 13;
    const first_chunk_at = 33;
    png[first_chunk_at] = 0x7f;
    try expectFault(.extent, first_chunk_at, .png_stream, mngi, png);
}

test "image data that is no zlib stream counts as no content" {
    const png = try pngOf(&.{.{ .kind = "IDAT", .data = &opaque_image_data }});
    defer testing.allocator.free(png);
    const total = try accounted(mngi, png);
    try testing.expectEqual(0, total.compressed_content_bytes);
    try testing.expectEqual(0, total.inflated_content_bytes);
}

test "image data inflates to the raster, in one chunk or split over three" {
    var raster: [(1 + 4 * 3) * 4]u8 = undefined;
    for (&raster, 0..) |*byte, i| byte.* = @truncate(i * 7 + 3);
    const stream_bytes = try zlibOf(&raster);
    defer testing.allocator.free(stream_bytes);
    const inflated = (try zlibContent(stream_bytes)).?;
    defer testing.allocator.free(inflated);
    try testing.expectEqualSlices(u8, &raster, inflated);
    const whole = try pngOf(&.{.{ .kind = "IDAT", .data = stream_bytes }});
    defer testing.allocator.free(whole);
    const third = stream_bytes.len / 3;
    const split = try pngOf(&.{ .{ .kind = "IDAT", .data = stream_bytes[0..third] }, .{ .kind = "IDAT", .data = stream_bytes[third .. 2 * third] }, .{ .kind = "IDAT", .data = stream_bytes[2 * third ..] } });
    defer testing.allocator.free(split);
    for ([_][]const u8{ whole, split }) |png| {
        const total = try accounted(mngi, png);
        try testing.expectEqual(raster.len, total.inflated_content_bytes);
        try testing.expectEqual(stream_bytes.len, total.compressed_content_bytes);
        try testing.expectEqual(stream_bytes.len, total.copied_bytes);
    }
}

test "each image of an MNG stream is inflated by itself" {
    var raster: [(1 + 4 * 3) * 4]u8 = undefined;
    for (&raster, 0..) |*byte, i| byte.* = @truncate(i * 11 + 1);
    const stream_bytes = try zlibOf(&raster);
    defer testing.allocator.free(stream_bytes);
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(testing.allocator);
    try out.appendSlice(testing.allocator, mng_signature);
    try appendChunk(&out, "MHDR", &frame_9x7);
    for (0..2) |_| {
        try appendChunk(&out, "IHDR", &header_4x4);
        try appendChunk(&out, "IDAT", stream_bytes);
        try appendChunk(&out, "IEND", "");
    }
    try appendChunk(&out, "MEND", "");
    const total = try accounted(mngi, out.items);
    try testing.expectEqual(8, total.chunks);
    try testing.expectEqual(2 * stream_bytes.len, total.compressed_content_bytes);
    try testing.expectEqual(2 * raster.len, total.inflated_content_bytes);
}

test "a zlib stream of any window inflates, and one with a dictionary or a wrong check does not" {
    const stored = [_]u8{ 0x01, 0x03, 0x00, 0xfc, 0xff, 'a', 'b', 'c', 0x02, 0x4d, 0x01, 0x27 };
    for ([_][2]u8{ .{ 0x78, 0x9c }, .{ 0x08, 0x1d }, .{ 0x48, 0x0d } }) |header| {
        const inflated = (try zlibContent(&header ++ stored)).?;
        defer testing.allocator.free(inflated);
        try testing.expectEqualStrings("abc", inflated);
    }
    try testing.expectEqual(null, try zlibContent(&[_]u8{ 0x78, 0x9d } ++ stored));
    try testing.expectEqual(null, try zlibContent(&[_]u8{ 0x78, 0xbb } ++ stored));
    try testing.expectEqual(null, try zlibContent(&[_]u8{ 0x88, 0x1c } ++ stored));
    try testing.expectEqual(null, try zlibContent(&[_]u8{ 0x79, 0x9b } ++ stored));
    try testing.expectEqual(null, try zlibContent(&[_]u8{ 0x78, 0x9c } ++ stored[0 .. stored.len - 1]));
    var damaged = [_]u8{ 0x78, 0x9c } ++ stored;
    damaged[damaged.len - 1] ^= 1;
    try testing.expectEqual(null, try zlibContent(&damaged));
    try testing.expectEqual(null, try zlibContent(""));
    var zeros: [70000]u8 = @splat(0);
    const long = try zlibOf(&zeros);
    defer testing.allocator.free(long);
    const expanded = (try zlibContent(long)).?;
    defer testing.allocator.free(expanded);
    try testing.expectEqualSlices(u8, &zeros, expanded);
}

test "a compressed profile is modelled to its stream, which counts as content when it inflates" {
    var profile: [200]u8 = undefined;
    for (&profile, 0..) |*byte, i| byte.* = @truncate(i * 13 + 5);
    const stream_bytes = try zlibOf(&profile);
    defer testing.allocator.free(stream_bytes);
    const data = try std.mem.concat(testing.allocator, u8, &.{ "ICC\x00\x00", stream_bytes });
    defer testing.allocator.free(data);
    const png = try pngOf(&.{ .{ .kind = "iCCP", .data = data }, .{ .kind = "IDAT", .data = opaque_image_data[0..4] } });
    defer testing.allocator.free(png);
    const total = try accounted(mngi, png);
    try testing.expectEqual(profile.len, total.inflated_content_bytes);
    try testing.expectEqual(stream_bytes.len, total.compressed_content_bytes);
    try testing.expectEqual(stream_bytes.len + 4, total.copied_bytes);
    try testing.expectEqual(5, ancillaryStreamAt(.colour_profile, data));
    try testing.expectEqual(5, ancillaryStreamAt(.compressed_text, data));
    try testing.expectEqual(null, ancillaryStreamAt(.colour_profile, "ICC"));
    try testing.expectEqual(null, ancillaryStreamAt(.colour_profile, "ICC\x00"));
    try testing.expectEqual(null, ancillaryStreamAt(.image_data, data));
}

test "international text is a stream only when its flag says compressed" {
    const plain = "Comment\x00\x00\x00\x00\x00hello world";
    const png = try pngOf(&.{ .{ .kind = "iTXt", .data = plain }, .{ .kind = "IDAT", .data = opaque_image_data[0..4] } });
    defer testing.allocator.free(png);
    try testing.expectEqual(4, (try accounted(mngi, png)).copied_bytes);
    try testing.expectEqual(null, ancillaryStreamAt(.international_text, plain));
    try testing.expectEqual(15, ancillaryStreamAt(.international_text, "Comment\x00\x01\x00en\x00x\x00stream"));
    try testing.expectEqual(null, ancillaryStreamAt(.international_text, "Comment\x00\x01\x00en\x00x"));
    try testing.expectEqual(null, ancillaryStreamAt(.international_text, "Comment\x00\x01\x00en"));
    try testing.expectEqual(null, ancillaryStreamAt(.international_text, "Comment\x00\x01"));
    try testing.expectEqual(null, ancillaryStreamAt(.international_text, "Comment"));
}

test "a raster is its header and the pixels its geometry counts, and what follows is retained" {
    const pixels: [4 * 4 * 3]u8 = @splat(0xbb);
    const body = rasterHeader(4, 4, 24, pixels.len) ++ pixels ++ [_]u8{ 1, 2, 3, 4 };
    try testing.expectEqual(t.BlockLayout.data_space_raster, layouts.layoutOf(dsim, &body));
    const view = blocks.View(.data_space_raster).init(&body).?;
    try testing.expectEqualSlices(u8, &pixels, view.get("pixels"));
    try testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4 }, view.get("trailer"));
    try testing.expectEqual(4, blocks.decode(.data_space_raster, &body).undecoded - 18);
    const total = try accounted(dsim, &body);
    try testing.expectEqual(46 + pixels.len, total.model_bytes);
    try testing.expectEqual(4, total.copied_bytes);
    try expectFault(.value, 22, .data_space_raster, dsim, &(rasterHeader(4, 4, 24, 999) ++ pixels));
    try expectFault(.value, 22, .data_space_raster, dsim, &(rasterHeader(4, 4, 24, -1) ++ pixels));
    try expectFault(.extent, 22, .data_space_raster, dsim, body[0 .. 46 + pixels.len - 1]);
    var damaged = body;
    damaged[0] = 1;
    try expectFault(.value, 0, .data_space_raster, dsim, &damaged);
    damaged = body;
    damaged[31] = 5;
    try expectFault(.value, 30, .data_space_raster, dsim, &damaged);
    damaged = body;
    damaged[33] = 5;
    try expectFault(.value, 32, .data_space_raster, dsim, &damaged);
    damaged = body;
    damaged[35] = 5;
    try expectFault(.value, 34, .data_space_raster, dsim, &damaged);
    damaged = body;
    damaged[29] = 1;
    try expectFault(.value, 26, .data_space_raster, dsim, &damaged);
    damaged = body;
    damaged[39] = 1;
    try expectFault(.value, 36, .data_space_raster, dsim, &damaged);
    try expectFault(.truncated, 10, .data_space_raster, dsim, body[0..10]);
}

test "a data-space image carries a PNG stream at 46 or at 48, then a retained trailer" {
    const png = try pngOf(&.{.{ .kind = "IDAT", .data = &opaque_image_data }});
    defer testing.allocator.free(png);
    const body = try std.mem.concat(testing.allocator, u8, &.{ &rasterHeader(4, 4, 24, -1), png, &.{ 0xaa, 0xbb } });
    defer testing.allocator.free(body);
    try testing.expectEqual(t.BlockLayout.data_space_png, layouts.layoutOf(dsim, body));
    const view = blocks.View(.data_space_png).init(body).?;
    try testing.expectEqual(4, view.get("image_width"));
    try testing.expectEqualSlices(u8, &.{ 0xaa, 0xbb }, view.get("trailer"));
    const total = try accounted(dsim, body);
    try testing.expectEqual(3, total.chunks);
    try testing.expectEqual(46 + png.len - opaque_image_data.len, total.model_bytes);
    try testing.expectEqual(opaque_image_data.len + 2, total.copied_bytes);
    const padded = try std.mem.concat(testing.allocator, u8, &.{ &rasterHeader(4, 4, 8, -1), &.{ 0, 0 }, png });
    defer testing.allocator.free(padded);
    try testing.expectEqual(t.BlockLayout.data_space_padded_png, layouts.layoutOf(dsim, padded));
    const padded_total = try accounted(dsim, padded);
    try testing.expectEqual(48 + png.len - opaque_image_data.len, padded_total.model_bytes);
    try testing.expectEqual(opaque_image_data.len, padded_total.copied_bytes);
    padded[31] = 9;
    try expectFault(.value, 30, .data_space_padded_png, dsim, padded);
}

test "a 16-byte data-space image is only its geometry" {
    const body = [_]u8{ 0, 0, 0, 0, 0, 20, 0, 20, 0, 1, 0, 0, 0, 0, 0, 0 };
    try testing.expectEqual(t.BlockLayout.data_space_header_only, layouts.layoutOf(dsim, &body));
    const view = blocks.View(.data_space_header_only).init(&body).?;
    try testing.expectEqual(20, view.get("width"));
    try testing.expectEqual(20, view.get("height"));
    try testing.expectEqual(1, view.get("depth"));
    try testing.expectEqual(Accounting{ .layout = @backingInt(t.BlockLayout.data_space_header_only), .model_bytes = 16 }, try accounted(dsim, &body));
    var damaged = body;
    damaged[3] = 1;
    try expectFault(.value, 0, .data_space_header_only, dsim, &damaged);
    try testing.expectEqual(null, try account(testing.allocator, .max_uid, &body));
}

test "the count of a picture stops at the content limit and says so" {
    var counting: testing.FailingAllocator = .init(testing.allocator, .{});
    const gpa = counting.allocator();
    const full = try testing.allocator.alloc(u8, inflate.max_inflated);
    defer testing.allocator.free(full);
    @memset(full, 0);
    const full_stream = try zlibOf(full);
    defer testing.allocator.free(full_stream);
    const small_stream = try zlibOf(full[0..1024]);
    defer testing.allocator.free(small_stream);
    const full_images = max_inflated_content / inflate.max_inflated;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(testing.allocator);
    try out.appendSlice(testing.allocator, mng_signature);
    try appendChunk(&out, "MHDR", &frame_9x7);
    for (0..full_images - 1) |_| {
        try appendChunk(&out, "IHDR", &header_4x4);
        try appendChunk(&out, "IDAT", full_stream);
        try appendChunk(&out, "IEND", "");
    }
    const shared_len = out.items.len;
    try appendChunk(&out, "IHDR", &header_4x4);
    try appendChunk(&out, "IDAT", full_stream);
    try appendChunk(&out, "IEND", "");
    try appendChunk(&out, "MEND", "");
    const at_limit = (try account(gpa, .mng_stream, out.items)).?;
    try testing.expectEqual(@backingInt(t.BlockFault.none), at_limit.fault);
    try testing.expectEqual(max_inflated_content, at_limit.inflated_content_bytes);
    try testing.expectEqual(full_images * full_stream.len, at_limit.compressed_content_bytes);
    const allocated_at_limit = counting.allocated_bytes;

    out.items.len = shared_len;
    try appendChunk(&out, "IHDR", &header_4x4);
    try appendChunk(&out, "IDAT", small_stream);
    try appendChunk(&out, "IEND", "");
    for (0..full_images) |_| {
        try appendChunk(&out, "IHDR", &header_4x4);
        try appendChunk(&out, "IDAT", full_stream);
        try appendChunk(&out, "IEND", "");
    }
    try appendChunk(&out, "MEND", "");
    try testing.expectEqual(t.BlockFault.none, blocks.decode(.mng_stream, out.items).fault);
    const past_limit = (try account(gpa, .mng_stream, out.items)).?;
    try testing.expectEqual(Accounting{ .layout = @backingInt(t.BlockLayout.mng_stream), .fault = @backingInt(t.BlockFault.content_limit) }, past_limit);
    try testing.expect(counting.allocated_bytes - allocated_at_limit < allocated_at_limit + inflate.max_inflated);
}
