const std = @import("std");

pub const row_align = 4;

pub fn Rows(comptime R: type) type {
    return []align(row_align) const R;
}

pub fn Ref(comptime t: anytype, comptime R: type) type {
    return enum(u32) {
        none = std.math.maxInt(u32),
        _,

        const Self = @This();
        pub const table = t;

        pub fn of(i: usize) Self {
            return @fromBackingInt(@as(u32, @intCast(i)));
        }

        pub fn is(r: Self, i: usize) bool {
            return @backingInt(r) == i;
        }

        pub fn index(r: Self) ?u32 {
            return if (r == .none) null else @backingInt(r);
        }

        pub fn at(r: Self, rows: Rows(R)) R {
            std.debug.assert(r != .none);
            return rows[@backingInt(r)];
        }

        pub fn get(r: Self, rows: Rows(R)) ?R {
            return if (@backingInt(r) < rows.len) rows[@backingInt(r)] else null;
        }
    };
}

pub fn Run(comptime t: anytype, comptime R: type) type {
    return extern struct {
        first: Ref(t, R),
        count: u32,

        const Self = @This();

        pub fn of(run: Self, rows: Rows(R)) Rows(R) {
            return rows[@backingInt(run.first)..][0..run.count];
        }

        pub fn nth(run: Self, k: usize) Ref(t, R) {
            return .of(@backingInt(run.first) + k);
        }

        pub fn end(run: Self) u32 {
            return @backingInt(run.first) + run.count;
        }

        pub fn has(run: Self, r: Ref(t, R)) bool {
            return @backingInt(r) -% @backingInt(run.first) < run.count;
        }
    };
}

pub fn Flag(comptime T: type) type {
    return packed struct(T) { set: bool, _: @Int(.unsigned, @bitSizeOf(T) - 1) = 0 };
}

pub fn Wide(comptime T: type, comptime E: type) type {
    return packed struct(T) { value: E, _: @Int(.unsigned, @bitSizeOf(T) - @bitSizeOf(E)) = 0 };
}

pub const TextSpan = extern struct { at: u32, len: u32 };
pub const BytesSpan = extern struct { at: u32, len: u32 };
pub const CatalogueSpan = extern struct { at: u32, len: u32 };
