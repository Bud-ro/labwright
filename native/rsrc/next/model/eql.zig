const std = @import("std");

const Doc = @import("document.zig").Doc;

/// DRAFT: Whether `a` and `b` hold the same model: equal numbers, enums and booleans, equal fields, and
/// equal items of runs and of the documents pointers reach, however they are laid out in memory.
pub fn eql(a: anytype, b: @TypeOf(a)) bool {
    const T = @TypeOf(a);
    switch (@typeInfo(T)) {
        .int, .bool, .@"enum" => return a == b,
        .array => {
            for (a, b) |x, y| {
                if (!eql(x, y)) return false;
            }
            return true;
        },
        .pointer => |p| {
            if (p.size != .one) @compileError("the model holds no " ++ @typeName(T));
            return eql(a.*, b.*);
        },
        .@"struct" => |s| {
            if (@hasField(T, "ptr") and @hasField(T, "len")) {
                if (a.len != b.len) return false;
                for (a.items(), b.items()) |x, y| {
                    if (!eql(x, y)) return false;
                }
                return true;
            }
            inline for (s.field_names) |name| {
                if (!eql(@field(a, name), @field(b, name))) return false;
            }
            return true;
        },
        else => @compileError("the model holds no " ++ @typeName(T)),
    }
}

test eql {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const container = @import("../rsrc/container.zig");
    const file = try container.write(a, .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "a.vi", .body = "abc" }});
    const other = try container.write(a, .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "a.vi", .body = "abd" }});

    const first = try Doc.parse(a, file);
    const second = try Doc.parse(a, file);
    const third = try Doc.parse(a, other);

    try std.testing.expect(eql(first, second));
    try std.testing.expect(!eql(first, third));
}
