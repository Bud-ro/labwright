const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const Table = lw.Table;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const expectRoundTrip = rsrc.expectRoundTrip;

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
    try testing.expectEqual(Table.data_space, internal.storage.held(d, lw.Section)[3].body_table);
    const faults = internal.storage.held(d, lw.Fault);
    try testing.expectEqual(1, faults.len);
    try testing.expectEqual(lw.Fault.Reason.data_space_stopped, faults[0].reason);
    try testing.expectEqual(value.len + variant_head.len + short_numeric.len, faults[0].at);
}
