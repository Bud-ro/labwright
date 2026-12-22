const internal = @import("labwright_rsrc_internal");
const std = @import("std");
const testing = std.testing;
const ObjectGraph = internal.derive.ObjectGraph;

test "a path record of exactly the fixed length names no path" {
    const fixed = "PTH0" ++ [_]u8{ 0, 0, 0, 0, 0, 0, 0, 1 };
    try testing.expect(!ObjectGraph.recordPath(fixed));
    try testing.expect(ObjectGraph.recordPath(fixed ++ [_]u8{0}));
}
