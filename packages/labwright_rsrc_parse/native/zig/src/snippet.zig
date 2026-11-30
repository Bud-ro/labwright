const std = @import("std");
const bytes = @import("bytes.zig");
const container = @import("container.zig");

pub const signature = "\x89PNG\r\n\x1a\n";
pub const vi_chunk = "niVI";
pub const end_chunk = "IEND";

pub const chunk = struct {
    pub const type_at = 4;
    pub const type_len = 4;
    pub const data_at = 8;
    pub const checksum_len = 4;
    pub const min_len = data_at + checksum_len;
};

pub fn isPng(file: []const u8) bool {
    return std.mem.startsWith(u8, file, signature);
}

pub fn embeddedVi(png: []const u8) ?[]const u8 {
    if (!isPng(png)) return null;
    var at: u64 = signature.len;
    while (at + chunk.min_len <= png.len) {
        const start: usize = @intCast(at);
        const data_at = at + chunk.data_at;
        const checksum_at = data_at + bytes.be32(png, start);
        if (checksum_at + chunk.checksum_len > png.len) return null;
        const end: usize = @intCast(checksum_at);
        const kind = png[start + chunk.type_at ..][0..chunk.type_len];
        if (std.mem.eql(u8, kind, vi_chunk)) {
            if (std.hash.Crc32.hash(png[start + chunk.type_at .. end]) != bytes.be32(png, end)) return null;
            const vi = png[start + chunk.data_at .. end];
            return if (container.hasMagic(vi)) vi else null;
        }
        at = checksum_at + chunk.checksum_len;
        if (std.mem.eql(u8, kind, end_chunk)) break;
    }
    return null;
}

pub fn viBytes(file: []const u8) []const u8 {
    return embeddedVi(file) orelse file;
}

const Chunk = struct {
    kind: *const [chunk.type_len]u8,
    data: []const u8,
    damaged: bool = false,
};

fn buildPng(gpa: std.mem.Allocator, chunks: []const Chunk) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, signature);
    for (chunks) |part| {
        var word: [4]u8 = undefined;
        bytes.putBe32(&word, 0, @intCast(part.data.len));
        try out.appendSlice(gpa, &word);
        const checked = out.items.len;
        try out.appendSlice(gpa, part.kind);
        try out.appendSlice(gpa, part.data);
        bytes.putBe32(&word, 0, std.hash.Crc32.hash(out.items[checked..]) ^ @intFromBool(part.damaged));
        try out.appendSlice(gpa, &word);
    }
    return out.toOwnedSlice(gpa);
}

test "a snippet gives up the VI in its chunk, and nothing when the chunk is absent, damaged or not a VI" {
    const gpa = std.testing.allocator;
    const vi = container.magic ++ [_]u8{ 0, 3 };
    const header: Chunk = .{ .kind = "IHDR", .data = &@as([13]u8, @splat(0)) };
    const image: Chunk = .{ .kind = "IDAT", .data = &.{ 1, 2 } };
    const end: Chunk = .{ .kind = end_chunk, .data = "" };
    const cases = [_]struct { chunks: []const Chunk, want: ?[]const u8 }{
        .{ .chunks = &.{ header, .{ .kind = vi_chunk, .data = vi }, end }, .want = vi },
        .{ .chunks = &.{ header, image, .{ .kind = vi_chunk, .data = vi }, end }, .want = vi },
        .{ .chunks = &.{ header, image, end }, .want = null },
        .{ .chunks = &.{ header, .{ .kind = vi_chunk, .data = vi, .damaged = true }, end }, .want = null },
        .{ .chunks = &.{ header, .{ .kind = vi_chunk, .data = &.{ 1, 2, 3, 4, 5, 6, 7 } }, end }, .want = null },
        .{ .chunks = &.{ header, .{ .kind = vi_chunk, .data = "R" }, end }, .want = null },
        .{ .chunks = &.{ header, end, .{ .kind = vi_chunk, .data = vi } }, .want = null },
    };
    for (cases) |case| {
        const png = try buildPng(gpa, case.chunks);
        defer gpa.free(png);
        try std.testing.expect(isPng(png));
        if (case.want) |want| {
            try std.testing.expectEqualSlices(u8, want, embeddedVi(png).?);
            try std.testing.expectEqualSlices(u8, want, viBytes(png));
        } else {
            try std.testing.expectEqual(null, embeddedVi(png));
            try std.testing.expectEqualSlices(u8, png, viBytes(png));
        }
    }
    const whole = try buildPng(gpa, cases[0].chunks);
    defer gpa.free(whole);
    for (0..whole.len) |len| {
        const cut = embeddedVi(whole[0..len]);
        if (cut) |found| try std.testing.expectEqualSlices(u8, vi, found);
        if (len < signature.len + chunk.min_len + header.data.len + chunk.min_len + vi.len) try std.testing.expectEqual(null, cut);
    }
    try std.testing.expectEqual(null, embeddedVi(vi));
    try std.testing.expectEqual(null, embeddedVi(""));
    try std.testing.expect(!isPng(vi));
    try std.testing.expect(!isPng(&@as([4]u8, @splat(0))));
}

test "a damaged snippet gives up a VI inside its bytes or nothing" {
    const gpa = std.testing.allocator;
    const vi = container.magic ++ [_]u8{ 0, 3, 1, 2, 3, 4 };
    const whole = try buildPng(gpa, &.{
        .{ .kind = "IHDR", .data = &@as([13]u8, @splat(0)) },
        .{ .kind = vi_chunk, .data = vi },
        .{ .kind = end_chunk, .data = "" },
    });
    defer gpa.free(whole);
    const damaged = try gpa.alloc(u8, whole.len);
    defer gpa.free(damaged);
    var state: std.Random.DefaultPrng = .init(7);
    const random = state.random();
    var found: usize = 0;
    for (0..20000) |_| {
        @memcpy(damaged, whole);
        for (0..1 + random.uintLessThan(usize, 3)) |_| {
            const at = signature.len + random.uintLessThan(usize, damaged.len - signature.len);
            if (random.boolean()) damaged[at] = random.int(u8) else damaged[at] ^= @as(u8, 1) << random.int(u3);
        }
        const cut = damaged[0 .. damaged.len - random.uintLessThan(usize, 4)];
        const embedded = embeddedVi(cut) orelse continue;
        found += 1;
        try std.testing.expect(container.hasMagic(embedded));
        try std.testing.expect(@intFromPtr(embedded.ptr) >= @intFromPtr(cut.ptr) and @intFromPtr(embedded.ptr) + embedded.len <= @intFromPtr(cut.ptr) + cut.len);
    }
    try std.testing.expect(found != 0);
}
