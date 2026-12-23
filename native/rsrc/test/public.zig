const lw = @import("labwright_rsrc");
const std = @import("std");
const testing = std.testing;

test "the public root alone parses, reads every layer and emits" {
    const bytes = @embedFile("minimal.syntheticvi");
    const doc = try lw.Doc.parse(bytes);
    defer doc.release();
    try testing.expectEqual(2, doc.rows(.section).len);
    const summary = (try doc.rows(.summary))[0];
    try testing.expectEqualStrings("a name", try doc.text(summary.name));
    try testing.expect(lw.catalog.rows(.primitive).len != 0);
    const out = try doc.emit(testing.allocator, .inflated);
    defer testing.allocator.free(out);
    try testing.expectEqualSlices(u8, bytes, out);
}
