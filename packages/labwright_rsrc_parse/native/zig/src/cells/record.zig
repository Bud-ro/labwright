const std = @import("std");
const store_file = @import("store.zig");
const emit = @import("emit.zig");
const Cell = store_file.Cell;
const Kind = store_file.Kind;
const Store = store_file.Store;
const Word = store_file.Word;
const Error = emit.Error;

pub const Constant = enum(u32) {
    zero16,
    zero32,
    link_entry_version,
    png_signature,
    png_header_length,
    png_header_type,
    mng_signature,
    mng_header_length,
    mng_header_type,
    code_chunk,
    code_tag,
    emf_header_type,
    emf_signature,
    path0,
    path1,
    path2,
    rsrc,

    pub fn bytes(c: Constant) []const u8 {
        return switch (c) {
            .zero16 => &.{ 0, 0 },
            .zero32 => &.{ 0, 0, 0, 0 },
            .link_entry_version => &.{ 0, 2 },
            .png_signature => "\x89PNG\x0d\x0a\x1a\x0a",
            .png_header_length => &comptime beWord(png_header_len),
            .png_header_type => "IHDR",
            .mng_signature => "\x8aMNG\x0d\x0a\x1a\x0a",
            .mng_header_length => &comptime beWord(mng_header_len),
            .mng_header_type => "MHDR",
            .code_chunk => "CODE",
            .code_tag => "code",
            .emf_header_type => &.{ 1, 0, 0, 0 },
            .emf_signature => " EMF",
            .path0 => "PTH0",
            .path1 => "PTH1",
            .path2 => "PTH2",
            .rsrc => "RSRC",
        };
    }
};

const png_header_len = 13;
const mng_header_len = 28;

fn beWord(v: u32) [@sizeOf(u32)]u8 {
    var out: [@sizeOf(u32)]u8 = undefined;
    std.mem.writeInt(u32, &out, v, .big);
    return out;
}

pub const Origin = enum(u8) { sibling, body };

pub const max_unit = 256;
pub const max_pending = 8;
const zero_run: [max_unit]u8 = @splat(0);

pub fn elementsOf(s: *const Store, c: Cell) Error!usize {
    return switch (c.kind) {
        .list, .chunk => s.count(c),
        .array => if (c.lead == 0) error.Malformed else s.bytesOf(c).len / c.lead,
        .blob, .@"opaque", .text => s.bytesOf(c).len,
        else => error.Malformed,
    };
}

fn wordOf(c: Cell) Error!Word {
    return std.enums.fromInt(Word, c.lead) orelse error.Malformed;
}

fn putWord(e: anytype, source: emit.Source, tag: u32, word: Word, v: u64) Error!void {
    var buf: [4]u8 = undefined;
    try e.put(source, tag, word.write(v, &buf) orelse return error.Malformed);
}

const Pending = struct { at: usize, word: Word, from: u32, to: u32 };

pub fn encode(e: anytype, c: Cell, tag: u32) Error!void {
    const s = e.store;
    const kids = s.run(c);
    var starts: [store_file.fanout]usize = undefined;
    var pending: [max_pending]Pending = undefined;
    var open: usize = 0;
    for (kids, 0..) |kid, i| {
        starts[i] = e.at();
        switch (kid.kind) {
            .chunk => return error.Malformed,
            .constant => try e.put(.constant, tag, (std.enums.fromInt(Constant, kid.a) orelse return error.Malformed).bytes()),
            .zeros => {
                const origin = switch (std.enums.fromInt(Origin, kid.lead) orelse return error.Malformed) {
                    .body => e.origin,
                    .sibling => if (kid.b < i) starts[kid.b] else return error.Malformed,
                };
                if (kid.a == 0 or kid.a > max_unit) return error.Malformed;
                const over = (e.at() -% origin) % kid.a;
                try e.put(.pad, tag, zero_run[0 .. (kid.a - over) % kid.a]);
            },
            .count => {
                if (kid.a >= kids.len or kid.a == i) return error.Malformed;
                try putWord(e, .count, tag, try wordOf(kid), try elementsOf(s, kids[kid.a]));
            },
            .length => {
                const word = try wordOf(kid);
                if (kid.b < kid.a or kid.b >= kids.len) return error.Malformed;
                if (kid.b < i) {
                    try putWord(e, .length, tag, word, starts[kid.b + 1] - starts[kid.a]);
                } else {
                    if (open == max_pending) return error.Malformed;
                    pending[open] = .{ .at = try e.reserve(.length, tag, word.len()), .word = word, .from = kid.a, .to = kid.b };
                    open += 1;
                }
            },
            .copy => {
                if (kid.a >= i or kids[kid.a].kind != .int) return error.Malformed;
                const copied = kids[kid.a];
                try putWord(e, .copy, tag, try wordOf(copied), copied.value());
            },
            else => try e.cell(kid, tag),
        }
        var k: usize = 0;
        while (k < open) {
            const p = pending[k];
            if (p.to != i) {
                k += 1;
                continue;
            }
            var buf: [4]u8 = undefined;
            try e.patch(p.at, p.word.write(e.at() - starts[p.from], &buf) orelse return error.Malformed);
            open -= 1;
            pending[k] = pending[open];
        }
    }
    if (open != 0) return error.Malformed;
}

pub const Stop = error{Stop};
pub const DecodeError = store_file.Error || Stop;

pub const Builder = struct {
    store: *Store,
    base: u32 = 0,
    body: []const u8 = &.{},
    kids: std.ArrayList(Cell) = .empty,
    frames: std.ArrayList(usize) = .empty,

    pub fn deinit(b: *Builder) void {
        b.kids.deinit(b.store.gpa);
        b.frames.deinit(b.store.gpa);
    }

    pub fn reset(b: *Builder, base: u32, body: []const u8) void {
        b.base = base;
        b.body = body;
        b.kids.clearRetainingCapacity();
        b.frames.clearRetainingCapacity();
    }

    pub fn open(b: *Builder) DecodeError!void {
        try b.frames.append(b.store.gpa, b.kids.items.len);
    }

    pub fn close(b: *Builder, kind: Kind) DecodeError!Cell {
        const start = b.frames.pop() orelse return error.Stop;
        const members = b.kids.items[start..];
        if (kind == .record and members.len > store_file.fanout) return error.Stop;
        const c = try b.store.list(kind, 0, 0, members);
        b.kids.shrinkRetainingCapacity(start);
        return c;
    }

    pub fn closeAdd(b: *Builder, kind: Kind) DecodeError!void {
        try b.add(try b.close(kind));
    }

    pub fn add(b: *Builder, c: Cell) DecodeError!void {
        try b.kids.append(b.store.gpa, c);
    }

    pub fn next(b: *const Builder) u32 {
        return @intCast(b.kids.items.len - b.frames.items[b.frames.items.len - 1]);
    }

    pub fn point(b: *Builder, rule: u32, target: u32) void {
        b.kids.items[b.frames.items[b.frames.items.len - 1] + rule].a = target;
    }

    pub fn span(b: *const Builder, kind: Kind, at: usize, len: usize) Cell {
        return .{ .kind = kind, .a = b.base + @as(u32, @intCast(at)), .b = @intCast(len) };
    }

    pub fn array(b: *const Builder, word: Word, at: usize, len: usize) Cell {
        var c = b.span(.array, at, len);
        c.lead = @intCast(word.len());
        c.tag = @backingInt(if (word.endian() == .little) store_file.ByteOrder.little else store_file.ByteOrder.big);
        return c;
    }

    pub fn int(b: *Builder, word: Word, at: usize) DecodeError!u32 {
        if (word.len() > b.body.len -| at or at > b.body.len) return error.Stop;
        const v = word.read(b.body[at..]);
        try b.add(.{ .kind = .int, .lead = @backingInt(word), .a = v });
        return v;
    }

    pub fn constant(b: *Builder, c: Constant, at: usize) DecodeError!void {
        const bytes = c.bytes();
        if (at > b.body.len or !std.mem.startsWith(u8, b.body[at..], bytes)) return error.Stop;
        try b.add(.{ .kind = .constant, .a = @backingInt(c) });
    }

    pub fn count(b: *Builder, word: Word, at: usize) DecodeError!struct { rule: u32, value: u32 } {
        if (at > b.body.len or word.len() > b.body.len - at) return error.Stop;
        const rule = b.next();
        try b.add(.{ .kind = .count, .lead = @backingInt(word), .a = rule });
        return .{ .rule = rule, .value = word.read(b.body[at..]) };
    }

    pub fn length(b: *Builder, word: Word, at: usize) DecodeError!struct { rule: u32, value: u32 } {
        if (at > b.body.len or word.len() > b.body.len - at) return error.Stop;
        const rule = b.next();
        try b.add(.{ .kind = .length, .lead = @backingInt(word), .a = rule, .b = rule });
        return .{ .rule = rule, .value = word.read(b.body[at..]) };
    }

    pub fn measure(b: *Builder, rule: u32, from: u32, to: u32) void {
        const c = &b.kids.items[b.frames.items[b.frames.items.len - 1] + rule];
        c.a = from;
        c.b = to;
    }

    pub fn zeros(b: *Builder, origin: Origin, unit: u32, from: u32, at: usize, origin_at: usize) DecodeError!usize {
        if (at > b.body.len or at < origin_at) return error.Stop;
        const pad = (unit - (at - origin_at) % unit) % unit;
        if (pad > b.body.len - at or std.mem.indexOfNone(u8, b.body[at..][0..pad], &.{0}) != null) return error.Stop;
        try b.add(.{ .kind = .zeros, .lead = @backingInt(origin), .a = unit, .b = from });
        return at + pad;
    }

    pub fn copy(b: *Builder, of: u32) DecodeError!void {
        try b.add(.{ .kind = .copy, .a = of });
    }
};

pub fn reproduces(s: *const Store, c: Cell, source: []const u8, origin_at: usize) error{OutOfMemory}!bool {
    var sink: emit.Compare = .{ .expected = source };
    var e: emit.Encoder(emit.Compare) = .{ .store = s, .sink = &sink, .mode = .inflated, .origin = 0 -% origin_at };
    e.cell(c, 0) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return false,
    };
    return sink.len == source.len;
}
