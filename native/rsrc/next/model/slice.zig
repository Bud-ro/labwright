const std = @import("std");

/// DRAFT: A run of `T` laid out for C: a pointer to the first item and the count of items. `items` gives
/// the run as a Zig slice.
pub fn Slice(T: type) type {
    return extern struct {
        ptr: [*]const T,
        len: usize,

        const Run = @This();

        /// DRAFT: The run of no items.
        pub const empty: Run = .{ .ptr = &[0]T{}, .len = 0 };

        /// DRAFT: The run that `all` is.
        pub fn of(all: []const T) Run {
            return .{ .ptr = all.ptr, .len = all.len };
        }

        /// DRAFT: The items of the run.
        pub fn items(run: Run) []const T {
            return run.ptr[0..run.len];
        }
    };
}

test Slice {
    const text: Slice(u8) = .of("abc");
    try std.testing.expectEqualStrings("abc", text.items());
    try std.testing.expectEqual(0, Slice(u8).empty.items().len);
}
