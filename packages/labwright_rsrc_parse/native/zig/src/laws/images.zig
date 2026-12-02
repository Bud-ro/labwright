const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const t = lw.tables;
const blocks = lw.blocks;
const images = lw.images;

pub const name = "images";
pub const holds_instance_files = true;
pub const golden = "image_accounting.txt";

pub const Key = enum {
    sections,
    accounted,
    png_streams,
    mng_streams,
    data_space_pngs,
    data_space_padded_pngs,
    rasters,
    rgb_rasters,
    header_only,
    chunks,
    crc_unverified,
    untiled,
    model_bytes,
    copied_bytes,
    compressed_content_bytes,
    inflated_content_bytes,
    images_embedded,
    image_data_not_inflated,
    ancillary_streams,
    ancillary_not_inflated,
    round_trip_differs,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const required = [_]Key{ .png_streams, .mng_streams, .data_space_pngs, .data_space_padded_pngs, .rasters, .rgb_rasters, .ancillary_streams };

const zero = [_]Key{ .crc_unverified, .untiled, .round_trip_differs, .ancillary_not_inflated };

const pinned = [_]Key{.image_data_not_inflated};

const rgb_depth = 24;

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

fn roundTrips(gpa: Allocator, content: []const u8) Allocator.Error!bool {
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try lw.inflate.deflate(gpa, &out, content);
    const back = try gpa.alloc(u8, content.len);
    defer gpa.free(back);
    return try lw.inflate.inflateInto(out.written(), back) == content.len and std.mem.eql(u8, back, content);
}

const Content = struct {
    gpa: Allocator,
    row: *Row,
    image_data: std.ArrayList(u8) = .empty,

    fn stream(content: *Content, compressed: []const u8, missing: Key) Allocator.Error!void {
        const inflated = try lw.inflate.zlibAlloc(content.gpa, compressed, lw.inflate.max_inflated) orelse return add(content.row, missing, 1);
        defer content.gpa.free(inflated);
        add(content.row, .round_trip_differs, @intFromBool(!try roundTrips(content.gpa, inflated)));
    }

    fn chunk(content: *Content, one: *const images.Chunk) Allocator.Error!void {
        const kind: images.ChunkType = @fromBackingInt(one.get("type"));
        const data = one.get("data");
        switch (kind) {
            .image_data => try content.image_data.appendSlice(content.gpa, data),
            .image_end => {
                add(content.row, .images_embedded, 1);
                try content.stream(content.image_data.items, .image_data_not_inflated);
                content.image_data.clearRetainingCapacity();
            },
            else => if (images.ancillaryStreamAt(kind, data)) |at| {
                add(content.row, .ancillary_streams, 1);
                try content.stream(data[at..], .ancillary_not_inflated);
            },
        }
    }
};

fn streamKey(layout: t.BlockLayout) ?Key {
    return switch (layout) {
        .png_stream => .png_streams,
        .mng_stream => .mng_streams,
        .data_space_png => .data_space_pngs,
        .data_space_padded_png => .data_space_padded_pngs,
        .data_space_raster => .rasters,
        .data_space_header_only => .header_only,
        else => null,
    };
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const rows = tables.block_decode;
    if (rows.len != tables.section.len) return;
    for (rows.items(.layout), 0..) |layout, section| {
        const key = streamKey(layout) orelse continue;
        add(row, .sections, 1);
        const body = doc.body(common.sectionId(section));
        const total = try images.account(vi.gpa, layout, body) orelse continue;
        if (total.fault != @backingInt(t.BlockFault.none)) continue;
        add(row, .accounted, 1);
        add(row, key, 1);
        add(row, .chunks, total.chunks);
        add(row, .crc_unverified, total.chunks - total.crc_verified);
        add(row, .untiled, @intFromBool(@as(u64, total.model_bytes) + total.copied_bytes != body.len));
        add(row, .model_bytes, total.model_bytes);
        add(row, .copied_bytes, total.copied_bytes);
        add(row, .compressed_content_bytes, total.compressed_content_bytes);
        add(row, .inflated_content_bytes, total.inflated_content_bytes);
        var content: Content = .{ .gpa = vi.gpa, .row = row };
        defer content.image_data.deinit(vi.gpa);
        switch (layout) {
            inline .png_stream, .mng_stream, .data_space_png, .data_space_padded_png => |declared| {
                const view = blocks.View(declared).init(body).?;
                var chunks = view.get("chunks");
                while (try chunks.next()) |one| try content.chunk(&one);
            },
            .data_space_raster => add(row, .rgb_rasters, @intFromBool(blocks.View(.data_space_raster).init(body).?.get("depth") == rgb_depth)),
            else => {},
        }
    }
}

fn line(buffer: []u8, key: Key, value: u64) []const u8 {
    return std.fmt.bufPrint(buffer, "{t} {d}", .{ key, value }) catch unreachable;
}

const max_line = 128;

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    const sums = common.sum(Key, rows);
    std.debug.print("{s}:", .{name});
    inline for (comptime std.enums.values(Key)) |key| std.debug.print(" {s}={d}", .{ @tagName(key), sums.get(key) });
    std.debug.print("\n", .{});
    for (required) |key| {
        if (sums.get(key) == 0) report.fail(name, null, "{s}: expected some, actual 0", .{@tagName(key)});
    }
    if (sums.get(.accounted) != sums.get(.sections)) report.fail(name, null, "accounted: expected {d}, actual {d}", .{ sums.get(.sections), sums.get(.accounted) });
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
    try common.pin(Key, report, name, paths, rows, &pinned);
    var buffer: [max_line]u8 = undefined;
    if (report.update) {
        var text: std.Io.Writer.Allocating = .init(report.arena);
        for (std.enums.values(Key)) |key| try text.writer.print("{s}\n", .{line(&buffer, key, sums.get(key))});
        return report.write(golden, text.written());
    }
    var want = std.mem.tokenizeScalar(u8, try report.read(golden), '\n');
    for (std.enums.values(Key)) |key| {
        const actual = line(&buffer, key, sums.get(key));
        const expected = want.next() orelse "";
        if (!std.mem.eql(u8, expected, actual)) report.fail(name, null, "expected {s}, actual {s}", .{ expected, actual });
    }
    if (want.next() != null) report.fail(name, null, "the accounting file names more counts than the law has", .{});
}
