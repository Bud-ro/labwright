const std = @import("std");
const Allocator = std.mem.Allocator;
const store_file = @import("store.zig");
const container = @import("container.zig");
const heap = @import("heap.zig");
const deflate = @import("deflate.zig");
const record = @import("record.zig");
const Cell = store_file.Cell;
const Store = store_file.Store;

pub const Error = store_file.Error || error{ Malformed, NoSpace, Differs, Codec };

pub const Source = enum {
    value,
    blob,
    @"opaque",
    constant,
    offset,
    length,
    count,
    pad,
    copy,
    deflate,
};

pub const Mode = enum { stored, inflated, bound };

pub const max_fixed = 16;
pub const max_pieces = 6;

pub fn FixedOf(comptime classified: bool) type {
    return struct {
        const F = @This();

        buf: [max_fixed]u8 = undefined,
        len: u8 = 0,
        sources: if (classified) [max_pieces]Source else void = undefined,
        ends: if (classified) [max_pieces]u8 else void = undefined,
        count: u8 = 0,

        pub inline fn add(f: *F, source: Source, bytes: []const u8) void {
            @memcpy(f.buf[f.len..][0..bytes.len], bytes);
            f.len += @intCast(bytes.len);
            if (!classified) return;
            f.sources[f.count] = source;
            f.ends[f.count] = f.len;
            f.count += 1;
        }

        pub inline fn word(f: *F, source: Source, comptime T: type, v: T) void {
            var buf: [@sizeOf(T)]u8 = undefined;
            std.mem.writeInt(T, &buf, v, .big);
            f.add(source, &buf);
        }
    };
}

pub const packed_len = @sizeOf(u64);
const byte_bits = 8;

fn packedBytes(word: u64) [packed_len]u8 {
    var buf: [packed_len]u8 = undefined;
    std.mem.writeInt(u64, &buf, word, .big);
    return buf;
}

pub const Buffer = struct {
    out: []u8,
    len: usize = 0,

    pub inline fn putPacked(b: *Buffer, word: u64, n: usize) Error!void {
        if (b.out.len - b.len < packed_len) {
            const bytes = packedBytes(word);
            return b.put(.value, 0, bytes[0..n]);
        }
        std.mem.writeInt(u64, b.out[b.len..][0..packed_len], word, .big);
        b.len += n;
    }

    pub inline fn put(b: *Buffer, _: Source, _: u32, bytes: []const u8) Error!void {
        if (bytes.len > b.out.len - b.len) return error.NoSpace;
        @memcpy(b.out[b.len..][0..bytes.len], bytes);
        b.len += bytes.len;
    }

    pub fn reserve(b: *Buffer, _: Source, _: u32, n: usize) Error!usize {
        if (n > b.out.len - b.len) return error.NoSpace;
        const at = b.len;
        b.len += n;
        return at;
    }

    pub fn patch(b: *Buffer, at: usize, bytes: []const u8) Error!void {
        @memcpy(b.out[at..][0..bytes.len], bytes);
    }
};

const small_compare = 8;

pub const Compare = struct {
    expected: []const u8,
    len: usize = 0,

    pub inline fn putPacked(c: *Compare, word: u64, n: usize) Error!void {
        const left = c.expected.len - c.len;
        if (n > left) return error.Differs;
        if (left < packed_len) {
            const bytes = packedBytes(word);
            return c.put(.value, 0, bytes[0..n]);
        }
        const found = std.mem.readInt(u64, c.expected[c.len..][0..packed_len], .big);
        const mask = ~@as(u64, 0) << @intCast(byte_bits * (packed_len - n));
        if ((found ^ word) & mask != 0) return error.Differs;
        c.len += n;
    }

    pub inline fn put(c: *Compare, _: Source, _: u32, bytes: []const u8) Error!void {
        if (bytes.len > c.expected.len - c.len) return error.Differs;
        const here = c.expected[c.len..][0..bytes.len];
        if (here.ptr != bytes.ptr) {
            if (bytes.len <= small_compare) {
                for (here, bytes) |x, y| if (x != y) return error.Differs;
            } else if (!std.mem.eql(u8, here, bytes)) return error.Differs;
        }
        c.len += bytes.len;
    }

    pub fn reserve(c: *Compare, _: Source, _: u32, n: usize) Error!usize {
        if (n > c.expected.len - c.len) return error.Differs;
        const at = c.len;
        c.len += n;
        return at;
    }

    pub fn patch(c: *Compare, at: usize, bytes: []const u8) Error!void {
        if (!std.mem.eql(u8, c.expected[at..][0..bytes.len], bytes)) return error.Differs;
    }
};

pub const Tally = struct {
    len: usize = 0,

    pub fn put(t: *Tally, _: Source, _: u32, bytes: []const u8) Error!void {
        t.len += bytes.len;
    }

    pub fn reserve(t: *Tally, _: Source, _: u32, n: usize) Error!usize {
        const at = t.len;
        t.len += n;
        return at;
    }

    pub fn patch(_: *Tally, _: usize, _: []const u8) Error!void {}
};

pub fn Encoder(comptime Sink: type) type {
    return struct {
        const E = @This();

        store: *const Store,
        sink: *Sink,
        mode: Mode,
        passthrough: ?[]const []const u8 = null,
        codec: ?*deflate.Codec = null,
        origin: usize = 0,

        pub fn at(e: *const E) usize {
            return e.sink.len;
        }

        pub inline fn put(e: *E, source: Source, tag: u32, bytes: []const u8) Error!void {
            return e.sink.put(source, tag, bytes);
        }

        pub inline fn word(e: *E, source: Source, tag: u32, comptime T: type, v: T) Error!void {
            var buf: [@sizeOf(T)]u8 = undefined;
            std.mem.writeInt(T, &buf, v, .big);
            return e.sink.put(source, tag, &buf);
        }

        pub const Fixed = FixedOf(@hasDecl(Sink, "classifies"));

        pub inline fn putPacked(e: *E, tag: u32, packed_word: u64, n: usize) Error!void {
            if (@hasDecl(Sink, "putPacked")) return e.sink.putPacked(packed_word, n);
            const bytes = packedBytes(packed_word);
            return e.sink.put(.value, tag, bytes[0..n]);
        }

        pub inline fn flush(e: *E, tag: u32, f: *const Fixed) Error!void {
            if (!@hasDecl(Sink, "classifies")) return e.sink.put(.value, tag, f.buf[0..f.len]);
            var from: u8 = 0;
            for (f.sources[0..f.count], f.ends[0..f.count]) |source, end| {
                try e.sink.put(source, tag, f.buf[from..end]);
                from = end;
            }
        }

        pub fn reserve(e: *E, source: Source, tag: u32, n: usize) Error!usize {
            return e.sink.reserve(source, tag, n);
        }

        pub fn patch(e: *E, where: usize, bytes: []const u8) Error!void {
            return e.sink.patch(where, bytes);
        }

        pub fn patchWord(e: *E, where: usize, v: usize) Error!void {
            if (v > std.math.maxInt(u32)) return error.TooLarge;
            var buf: [@sizeOf(u32)]u8 = undefined;
            std.mem.writeInt(u32, &buf, @intCast(v), .big);
            return e.sink.patch(where, &buf);
        }

        pub fn cell(e: *E, c: Cell, tag: u32) Error!void {
            const s = e.store;
            switch (c.kind) {
                .@"opaque" => try e.put(.@"opaque", tag, s.bytesOf(c)),
                .text => {
                    const text = s.bytesOf(c);
                    if (text.len > std.math.maxInt(u8)) return error.Malformed;
                    try e.put(.length, tag, &.{@intCast(text.len)});
                    try e.put(.value, tag, text);
                },
                .int => {
                    var buf: [4]u8 = undefined;
                    const width = std.enums.fromInt(store_file.Word, c.lead) orelse return error.Malformed;
                    try e.put(.value, tag, width.write(c.value(), &buf) orelse return error.Malformed);
                },
                .blob => try e.put(.blob, tag, s.bytesOf(c)),
                .record => try record.encode(e, c, tag),
                .list => {
                    var it = s.elements(c);
                    while (it.next()) |kid| try e.cell(kid, tag);
                },
                .array => {
                    const raw = s.bytesOf(c);
                    if (c.lead == 0 or raw.len % c.lead != 0 or std.enums.fromInt(store_file.ByteOrder, c.tag) == null) return error.Malformed;
                    try e.put(.value, tag, raw);
                },
                .image => try container.encode(E, e, c),
                .heap, .nest, .scalar, .counted, .ref, .open, .typed, .rect, .real, .string, .words => try heap.encode(e, c, tag),
                .chunk, .block, .section, .item, .constant, .zeros, .count, .length, .copy => return error.Malformed,
            }
        }

        pub fn body(e: *E, section: Cell, k: usize, b: Cell, tag: u32) Error!void {
            if (e.passthrough) |stored| return e.put(.@"opaque", tag, stored[k]);
            if (!container.SectionFlags.of(section).compressed or e.mode == .inflated) {
                const was = e.origin;
                e.origin = e.at();
                defer e.origin = was;
                return e.cell(b, tag);
            }
            const codec = e.codec orelse return error.Codec;
            var sizer: Tally = .{};
            var size: Encoder(Tally) = .{ .store = e.store, .sink = &sizer, .mode = .bound, .codec = codec };
            try size.cell(b, tag);
            switch (e.mode) {
                .inflated => unreachable,
                .bound => {
                    _ = try e.reserve(.deflate, tag, deflate.declared_len + codec.bound(sizer.len));
                },
                .stored => if (Sink != Buffer) return error.Malformed else {
                    const scratch = try e.store.gpa.alloc(u8, sizer.len);
                    defer e.store.gpa.free(scratch);
                    var inner: Buffer = .{ .out = scratch };
                    var nested: Encoder(Buffer) = .{ .store = e.store, .sink = &inner, .mode = .stored, .codec = codec };
                    try nested.cell(b, tag);
                    if (inner.len > std.math.maxInt(u32)) return error.TooLarge;
                    try e.word(.length, tag, u32, @intCast(inner.len));
                    // Stock zlib 1.3 at level 6 with default parameters reproduces every stored stream of the corpus byte for byte; libdeflate is used instead, deliberately, so a compressed section round-trips by its inflated body only.
                    const written = try codec.compress(scratch[0..inner.len], e.sink.out[e.sink.len..]);
                    e.sink.len += written;
                },
            }
        }
    };
}

pub fn bound(store: *const Store, root: Cell, codec: *deflate.Codec) Error!usize {
    var sink: Tally = .{};
    var e: Encoder(Tally) = .{ .store = store, .sink = &sink, .mode = .bound, .codec = codec };
    try e.cell(root, 0);
    return sink.len;
}

pub fn emit(store: *const Store, root: Cell, mode: Mode, codec: *deflate.Codec, out: []u8) Error!usize {
    var sink: Buffer = .{ .out = out };
    var e: Encoder(Buffer) = .{ .store = store, .sink = &sink, .mode = mode, .codec = codec };
    try e.cell(root, 0);
    return sink.len;
}

pub fn emitAlloc(gpa: Allocator, store: *const Store, root: Cell, mode: Mode, codec: *deflate.Codec) Error![]u8 {
    const out = try gpa.alloc(u8, try bound(store, root, codec));
    errdefer gpa.free(out);
    const len = try emit(store, root, mode, codec, out);
    return gpa.realloc(out, len);
}
