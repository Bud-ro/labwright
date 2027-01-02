const std = @import("std");

/// DRAFT: A run of `T` laid out for C: a pointer to the first item and the count of items. `items` gives
/// the run as a Zig slice. A `Slice(u8)` holds UTF-8 text.
pub fn Slice(T: type) type {
    return Run(T, .items);
}

/// DRAFT: Bytes that are not text, laid out as `Slice(u8)`.
pub const Bytes = Run(u8, .bytes);

fn Run(T: type, comptime holds: enum { items, bytes }) type {
    return extern struct {
        ptr: [*]const T,
        len: usize,

        const Self = @This();

        /// DRAFT: whether the run holds bytes that are not text
        pub const of_bytes = holds == .bytes;

        pub const empty: Self = .{ .ptr = &[0]T{}, .len = 0 };

        pub fn of(all: []const T) Self {
            return .{ .ptr = all.ptr, .len = all.len };
        }

        pub fn items(run: Self) []const T {
            return run.ptr[0..run.len];
        }
    };
}

test Slice {
    const text: Slice(u8) = .of("abc");
    try std.testing.expectEqualStrings("abc", text.items());
    try std.testing.expectEqual(0, Slice(u8).empty.items().len);
    try std.testing.expect(Slice(u8) != Bytes);
}
