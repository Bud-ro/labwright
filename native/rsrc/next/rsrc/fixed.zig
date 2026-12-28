//! DRAFT: Fixed big-endian layouts. A layout lists the members of a model value in the order a resource
//! stores them; `read` and `write` move them between the value and the bytes. A member is an integer, an
//! enum or a packed struct of its backing width, a byte array, or a `Version`, which the file stores as one
//! word: the major version in two decimal digits, the minor, the patch and the stage in one hex digit each,
//! and the build in three decimal digits.

const std = @import("std");

const Version = @import("../model/versions.zig").Version;

pub fn size(T: type) usize {
    if (T == Version) return 4;
    return switch (@typeInfo(T)) {
        .array => |a| a.len,
        else => @sizeOf(T),
    };
}

/// DRAFT: How many bytes the members of `T` that `layout` lists take.
pub fn len(T: type, comptime layout: []const std.meta.FieldEnum(T)) usize {
    var n: usize = 0;
    inline for (layout) |f| n += size(@FieldType(T, @tagName(f)));
    return n;
}

fn digits(v: u32, comptime count: u5) u32 {
    var out: u32 = 0;
    var scale: u32 = 1;
    inline for (0..count) |k| {
        out += (v >> (4 * k) & 0xf) * scale;
        scale *= 10;
    }
    return out;
}

fn nibbles(v: u32, comptime count: u5) u32 {
    var out: u32 = 0;
    var rest = v;
    inline for (0..count) |k| {
        out |= (rest % 10) << (4 * k);
        rest /= 10;
    }
    return out;
}

pub fn get(T: type, b: []const u8) T {
    if (T == Version) {
        const w = std.mem.readInt(u32, b[0..4], .big);
        return .{ .major = @intCast(digits(w >> 24, 2)), .minor = @intCast(w >> 20 & 0xf), .patch = @intCast(w >> 16 & 0xf), .stage = @fromBackingInt(@as(u8, @intCast(w >> 12 & 0xf))), .build = @intCast(digits(w & 0xfff, 3)) };
    }
    return switch (@typeInfo(T)) {
        .array => b[0..comptime size(T)].*,
        .int => std.mem.readInt(T, b[0..@sizeOf(T)], .big),
        .@"enum" => |e| @fromBackingInt(get(e.tag_type, b)),
        .@"struct" => |s| @bitCast(get(s.backing_integer.?, b)),
        else => @compileError("no fixed layout holds " ++ @typeName(T)),
    };
}

pub fn put(T: type, v: T, b: []u8) void {
    if (T == Version) {
        const w = nibbles(v.major, 2) << 24 | @as(u32, v.minor & 0xf) << 20 | @as(u32, v.patch & 0xf) << 16 | @as(u32, @backingInt(v.stage) & 0xf) << 12 | nibbles(v.build, 3);
        return std.mem.writeInt(u32, b[0..4], w, .big);
    }
    switch (@typeInfo(T)) {
        .array => b[0..comptime size(T)].* = v,
        .int => std.mem.writeInt(T, b[0..@sizeOf(T)], v, .big),
        .@"enum" => |e| put(e.tag_type, @backingInt(v), b),
        .@"struct" => |s| put(s.backing_integer.?, @bitCast(v), b),
        else => @compileError("no fixed layout holds " ++ @typeName(T)),
    }
}

/// DRAFT: Reads the members `layout` lists into `into` from the start of `b`, which holds at least
/// `len` bytes.
pub fn read(T: type, comptime layout: []const std.meta.FieldEnum(T), b: []const u8, into: *T) void {
    var at: usize = 0;
    inline for (layout) |f| {
        const M = @FieldType(T, @tagName(f));
        @field(into, @tagName(f)) = get(M, b[at..]);
        at += size(M);
    }
}

/// DRAFT: Writes the members `layout` lists from `from` to the start of `b`, which holds at least `len`
/// bytes.
pub fn write(T: type, comptime layout: []const std.meta.FieldEnum(T), from: *const T, b: []u8) void {
    var at: usize = 0;
    inline for (layout) |f| {
        const M = @FieldType(T, @tagName(f));
        put(M, @field(from, @tagName(f)), b[at..]);
        at += size(M);
    }
}

test read {
    const Pair = extern struct { version: Version, flag: u16 };
    const layout = [_]std.meta.FieldEnum(Pair){ .version, .flag };
    var pair: Pair = undefined;

    read(Pair, &layout, "\x23\x31\x80\x01\x00\x07", &pair);

    try std.testing.expectEqual(Version{ .major = 23, .minor = 3, .patch = 1, .stage = .release, .build = 1 }, pair.version);
    try std.testing.expectEqual(7, pair.flag);
    var out: [len(Pair, &layout)]u8 = undefined;
    write(Pair, &layout, &pair, &out);
    try std.testing.expectEqualSlices(u8, "\x23\x31\x80\x01\x00\x07", &out);
}
