const std = @import("std");
const lw = @import("labwright_rsrc");
const testing = std.testing;
const graph = lw.internal.derive.graph;

test "a path record of exactly the fixed length names no path" {
    const fixed = "PTH0" ++ [_]u8{ 0, 0, 0, 0, 0, 0, 0, 1 };
    try testing.expect(!graph.recordPath(fixed));
    try testing.expect(graph.recordPath(fixed ++ [_]u8{0}));
}
