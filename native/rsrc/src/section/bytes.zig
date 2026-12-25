//! DRAFT: Reads the integers of a body: one at an offset with `be16` and `be32`, or one after another with a
//! `Cursor`, which fails with `Fault` where the body ends first.

const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const Span = lw.fields.Span(.bytes);

pub fn be16(b: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, b[at..][0..2], .big);
}

pub fn be32(b: []const u8, at: usize) u32 {
    return std.mem.readInt(u32, b[at..][0..4], .big);
}

/// DRAFT: The width and byte order of an integer a body holds.
pub const Int = enum {
    u8,
    be16,
    be32,
    le16,
    le32,

    pub fn Type(comptime i: Int) type {
        return switch (i) {
            .u8 => u8,
            .be16, .le16 => u16,
            .be32, .le32 => u32,
        };
    }

    pub fn endian(i: Int) std.lang.Endian {
        return switch (i) {
            .le16, .le32 => .little,
            .u8, .be16, .be32 => .big,
        };
    }
};

pub const Fault = error{Fault};

/// DRAFT: A position in body `d`, whose first byte lies at `base` in the pool, so that what it reads can be
/// named as a span.
pub const Cursor = struct {
    d: []const u8,
    base: u32,
    at: usize = 0,

    pub fn need(r: *Cursor, n: usize) Fault!void {
        if (n > r.d.len - r.at) return error.Fault;
    }
    pub fn int(r: *Cursor, comptime i: Int) Fault!i.Type() {
        const T = i.Type();
        try r.need(@sizeOf(T));
        r.at += @sizeOf(T);
        return std.mem.readInt(T, r.d[r.at - @sizeOf(T) ..][0..@sizeOf(T)], i.endian());
    }
    pub fn span(r: *Cursor, n: usize) Fault!Span {
        try r.need(n);
        const s: Span = .{ .at = r.base + @as(u32, @intCast(r.at)), .len = @intCast(n) };
        r.at += n;
        return s;
    }
    pub fn rest(r: *Cursor) Span {
        const s: Span = .{ .at = r.base + @as(u32, @intCast(r.at)), .len = @intCast(r.d.len - r.at) };
        r.at = r.d.len;
        return s;
    }
    pub fn constant(r: *Cursor, b: []const u8) Fault!void {
        try r.need(b.len);
        if (!std.mem.eql(u8, r.d[r.at..][0..b.len], b)) return error.Fault;
        r.at += b.len;
    }
    pub fn zeros(r: *Cursor, n: usize) Fault!void {
        try r.need(n);
        if (std.mem.findNone(u8, r.d[r.at..][0..n], &.{0}) != null) return error.Fault;
        r.at += n;
    }
    pub fn pascal(r: *Cursor) Fault!Span {
        return r.span(try r.int(.u8));
    }
    pub fn counted(r: *Cursor) Fault!Span {
        return r.span(try r.int(.be32));
    }
    pub fn left(r: *const Cursor) usize {
        return r.d.len - r.at;
    }
};
