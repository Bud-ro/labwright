const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const Report = @import("report.zig").Report;
const Vi = @import("vi.zig").Vi;
const t = lw.tables;

pub const name = "doc_digest";
pub const golden = "doc_digests.txt";
pub const refused = "refused";
pub const digest_hex_len = 16;

pub const Row = struct { digest: ?u64 = null };

pub const empty: Row = .{};

pub fn scalarBytes(scalar: t.Scalar) u64 {
    return switch (scalar) {
        .u8 => 1,
        .u16, .i16 => 2,
        .u32, .i32 => 4,
        .f64 => 8,
    };
}

pub fn digestOf(doc: *const lw.Doc) u64 {
    const header: *const t.Header = @ptrCast(doc.block.ptr);
    var hash: std.hash.Fnv1a_64 = .init();
    for (header.column_offset, header.column_len, t.column_scalars) |offset, len, scalar| {
        const size: u64 = len * scalarBytes(scalar);
        hash.update(std.mem.asBytes(&size));
        hash.update(doc.block[@intCast(offset)..][0..@intCast(size)]);
    }
    return hash.final();
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    if (vi.doc) |doc| row.digest = digestOf(doc);
}

fn line(buffer: *[digest_hex_len]u8, row: Row) []const u8 {
    const digest = row.digest orelse return refused;
    return std.fmt.bufPrint(buffer, "{x:0>16}", .{digest}) catch unreachable;
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    var buffer: [digest_hex_len]u8 = undefined;
    if (report.update) {
        var text: std.Io.Writer.Allocating = .init(report.arena);
        for (rows) |row| try text.writer.print("{s}\n", .{line(&buffer, row)});
        return report.write(golden, text.written());
    }
    var want = std.mem.tokenizeScalar(u8, try report.read(golden), '\n');
    var listed: usize = 0;
    while (want.next()) |expected| : (listed += 1) {
        if (listed >= rows.len) continue;
        const actual = line(&buffer, rows[listed]);
        if (!std.mem.eql(u8, expected, actual)) report.fail(name, paths[listed], "expected {s}, actual {s}", .{ expected, actual });
    }
    if (listed != rows.len) report.fail(name, null, "the digest file names {d} VIs, the corpus has {d}", .{ listed, rows.len });
}

test digestOf {
    const gpa = std.testing.allocator;
    const loose = [_]lw.LooseSection{.{ .tag = 1, .index = 0, .sec_rel = 0, .stored_at = 0, .stored_len = 2, .body_at = 0, .body_len = 2, .compressed = 0 }};
    const one = try lw.Doc.fromSections(gpa, "ab", "", &loose, .{});
    defer one.deinit(gpa);
    const same = try lw.Doc.fromSections(gpa, "ab", "", &loose, .{});
    defer same.deinit(gpa);
    const other = try lw.Doc.fromSections(gpa, "ac", "", &loose, .{});
    defer other.deinit(gpa);
    try std.testing.expectEqual(digestOf(&one), digestOf(&same));
    try std.testing.expect(digestOf(&one) != digestOf(&other));
    var buffer: [digest_hex_len]u8 = undefined;
    try std.testing.expectEqualStrings("00000000000000ff", line(&buffer, .{ .digest = 0xff }));
    try std.testing.expectEqualStrings(refused, line(&buffer, .{}));
}
