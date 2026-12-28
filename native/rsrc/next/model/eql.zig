const std = @import("std");

const Doc = @import("document.zig").Doc;
const Value = @import("tree.zig").Value;

/// DRAFT: Whether `a` and `b` hold the same model: equal numbers, enums and booleans, equal fields, the
/// same member of a value, equal items of runs and of what pointers reach, however they are laid out in
/// memory, except that two references are equal when they name objects of one oid.
pub fn eql(a: anytype, b: @TypeOf(a)) bool {
    const T = @TypeOf(a);
    if (T == Value) return sameValue(a, b);
    switch (@typeInfo(T)) {
        .int, .bool, .@"enum" => return a == b,
        .optional => {
            if (a == null or b == null) return a == null and b == null;
            return eql(a.?, b.?);
        },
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

fn sameValue(a: Value, b: Value) bool {
    if (a.kind != b.kind) return false;
    switch (a.kind) {
        .reference => {
            const x = a.as.reference orelse return b.as.reference == null;
            const y = b.as.reference orelse return false;
            return x.oid == y.oid;
        },
        inline .number, .boolean, .bytes, .text, .rect, .point, .color, .object, .record, .list, .typed => |k| return eql(@field(a.as, @tagName(k)), @field(b.as, @tagName(k))),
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
