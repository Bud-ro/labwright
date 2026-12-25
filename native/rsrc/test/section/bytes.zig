const internal = @import("labwright_rsrc_internal");
const bytes = internal.section.bytes;
const std = @import("std");
const testing = std.testing;

test "a cursor reads integers in their byte order and spans at the pool offset, and faults past the end" {
    const body = [_]u8{ 0x01, 0x02, 0x03, 0x04, 0x05, 0x02, 'h', 'i', 0xff };
    var r: bytes.Cursor = .{ .d = &body, .base = 100 };
    try testing.expectEqual(0x0102, try r.int(.be16));
    try testing.expectEqual(0x0403, try r.int(.le16));
    try testing.expectEqual(0x05, try r.int(.u8));
    try testing.expectEqual(span(106, 2), try r.pascal());
    try testing.expectEqual(1, r.left());
    try testing.expectError(error.Fault, r.int(.be16));
    try testing.expectEqual(span(108, 1), r.rest());
    try testing.expectEqual(0x0203, bytes.be16(&body, 1));
    try testing.expectEqual(0x02030405, bytes.be32(&body, 1));
}

fn span(at: u32, len: u32) internal.lw.fields.Span(.bytes) {
    return .{ .at = at, .len = len };
}
