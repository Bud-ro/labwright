const lw = @import("labwright_rsrc");
const std = @import("std");
const testing = std.testing;

test "the public root alone parses, reads every layer and emits" {
    const bytes = @embedFile("minimal.syntheticvi");
    const doc = try lw.Doc.parse(testing.allocator, bytes);
    defer doc.deinit();
    try testing.expectEqual(2, doc.stored.sections.len);
    const summary = doc.derived.summary[0];
    try testing.expectEqualStrings("a name", doc.text(summary.name));
    try testing.expect(lw.catalog.primitives.len != 0);
    const out = try doc.emit(testing.allocator, .inflated);
    defer testing.allocator.free(out);
    try testing.expectEqualSlices(u8, bytes, out);
}
