const std = @import("std");

const max_code_len = 15;
const literal_count = 256;
const end_of_block = 256;
const first_length_symbol = 257;
const length_symbol_count = 29;
const distance_symbol_count = 30;
const max_litlen_symbols = 288;
const max_distance_symbols = 32;
const code_length_symbols = 19;
const code_length_order = [code_length_symbols]u8{ 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };
const wide_copy = 8;

const litlen_bits = 9;
const distance_bits = 6;
const code_length_bits = 7;
const litlen_table_len = 852;
const distance_table_len = 592;

const BlockType = enum(u2) { stored, fixed, dynamic, reserved };

const Kind = enum(u2) { literal, base, end, subtable };

const Entry = packed struct(u32) {
    len: u4 = 0,
    extra: u4 = 0,
    kind: Kind = .literal,
    _: u6 = 0,
    value: u16 = 0,
};

const Base = struct { base: u16, extra: u4 };

const length_bases: [length_symbol_count]Base = bases: {
    var out: [length_symbol_count]Base = undefined;
    var next: u16 = 3;
    for (&out, 0..) |*entry, i| {
        const extra: u4 = if (i < 8 or i == length_symbol_count - 1) 0 else @intCast((i - 4) >> 2);
        entry.* = .{ .base = if (i == length_symbol_count - 1) 258 else next, .extra = extra };
        next += @as(u16, 1) << extra;
    }
    break :bases out;
};

const distance_bases: [distance_symbol_count]Base = bases: {
    var out: [distance_symbol_count]Base = undefined;
    var next: u16 = 1;
    for (&out, 0..) |*entry, i| {
        const extra: u4 = if (i < 2) 0 else @intCast((i - 2) >> 1);
        entry.* = .{ .base = next, .extra = extra };
        next +%= @as(u16, 1) << extra;
    }
    break :bases out;
};

fn litlenEntry(symbol: usize) Entry {
    if (symbol < literal_count) return .{ .kind = .literal, .value = @intCast(symbol) };
    if (symbol == end_of_block) return .{ .kind = .end };
    const base = length_bases[symbol - first_length_symbol];
    return .{ .kind = .base, .extra = base.extra, .value = base.base };
}

fn distanceEntry(symbol: usize) Entry {
    const base = distance_bases[symbol];
    return .{ .kind = .base, .extra = base.extra, .value = base.base };
}

fn codeLengthEntry(symbol: usize) Entry {
    return .{ .kind = .literal, .value = @intCast(symbol) };
}

const Shape = enum { complete, single, empty };

fn build(comptime root_bits: u4, comptime entryOf: fn (usize) Entry, comptime valid_symbols: usize, table: []Entry, lens: []const u8) ?Shape {
    var count: [max_code_len + 1]u16 = @splat(0);
    for (lens) |len| count[len] += 1;
    if (count[0] == lens.len) return .empty;
    var left: u32 = 1;
    for (count[1..]) |n| {
        left <<= 1;
        if (n > left) return null;
        left -= n;
    }
    const single = left != 0;
    if (single and !(count[1] == 1 and count[0] + 1 == lens.len)) return null;

    var next: [max_code_len + 1]u16 = undefined;
    var code: u16 = 0;
    for (1..max_code_len + 1) |len| {
        code = (code + count[len - 1] * @intFromBool(len > 1)) << 1;
        next[len] = code;
    }
    const root_len: usize = 1 << root_bits;
    if (single) @memset(table[0..root_len], .{});
    var longest: [1 << root_bits]u8 = undefined;
    const has_long = std.mem.max(u8, lens) > root_bits;
    if (has_long) @memset(&longest, 0);
    var codes: [max_litlen_symbols]u16 = undefined;
    for (lens, 0..) |len, symbol| {
        if (len == 0) continue;
        const reversed = @bitReverse(next[len]) >> @intCast(@bitSizeOf(u16) - @as(u32, len));
        next[len] += 1;
        codes[symbol] = reversed;
        if (len > root_bits) {
            const prefix = reversed & (root_len - 1);
            longest[prefix] = @max(longest[prefix], len);
            continue;
        }
        var entry: Entry = if (symbol < valid_symbols) entryOf(symbol) else .{};
        entry.len = if (symbol < valid_symbols) @intCast(len) else 0;
        var at: usize = reversed;
        while (at < root_len) : (at += @as(usize, 1) << @intCast(len)) table[at] = entry;
    }
    if (!has_long) return if (single) .single else .complete;

    var free = root_len;
    for (longest, 0..) |len, prefix| {
        if (len == 0) continue;
        const bits: u4 = @intCast(len - root_bits);
        const size = @as(usize, 1) << bits;
        if (size > table.len - free) return null;
        table[prefix] = .{ .kind = .subtable, .extra = bits, .value = @intCast(free) };
        @memset(table[free..][0..size], .{});
        free += size;
    }
    for (lens, 0..) |len, symbol| {
        if (len <= root_bits) continue;
        const reversed = codes[symbol];
        const pointer = table[reversed & (root_len - 1)];
        var entry: Entry = if (symbol < valid_symbols) entryOf(symbol) else .{};
        entry.len = if (symbol < valid_symbols) @intCast(len - root_bits) else 0;
        const size = @as(usize, 1) << pointer.extra;
        var at: usize = reversed >> root_bits;
        while (at < size) : (at += @as(usize, 1) << @intCast(len - root_bits)) table[pointer.value + at] = entry;
    }
    return if (single) .single else .complete;
}

const Bits = struct {
    in: []const u8,
    pos: usize = 0,
    buffer: u64 = 0,
    count: u32 = 0,

    const refilled = 56;

    inline fn refill(b: *Bits) void {
        if (b.in.len - b.pos >= @sizeOf(u64)) {
            b.buffer |= std.mem.readInt(u64, b.in[b.pos..][0..@sizeOf(u64)], .little) << @intCast(b.count);
            b.pos += (@bitSizeOf(u64) - 1 - b.count) >> 3;
            b.count |= refilled;
        } else while (b.count <= refilled and b.pos < b.in.len) {
            b.buffer |= @as(u64, b.in[b.pos]) << @intCast(b.count);
            b.pos += 1;
            b.count += 8;
        }
    }

    inline fn peek(b: *const Bits, n: u32) u32 {
        return @intCast(b.buffer & ((@as(u64, 1) << @intCast(n)) - 1));
    }

    inline fn consume(b: *Bits, n: u32) void {
        b.buffer >>= @intCast(n);
        b.count -= n;
    }

    inline fn take(b: *Bits, n: u32) ?u32 {
        if (n > b.count) return null;
        const value = b.peek(n);
        b.consume(n);
        return value;
    }

    inline fn lookup(b: *Bits, comptime root_bits: u4, table: []const Entry) ?Entry {
        var entry = table[b.peek(root_bits)];
        if (entry.kind == .subtable) {
            if (root_bits > b.count) return null;
            b.consume(root_bits);
            entry = table[entry.value + b.peek(entry.extra)];
        }
        if (entry.len == 0 or entry.len > b.count) return null;
        b.consume(entry.len);
        return entry;
    }

    fn alignToByte(b: *Bits) void {
        b.consume(b.count & 7);
        b.pos -= b.count >> 3;
        b.buffer = 0;
        b.count = 0;
    }
};

const Tables = struct {
    litlen: [litlen_table_len]Entry = undefined,
    distance: [distance_table_len]Entry = undefined,
    distance_shape: Shape = .empty,

    const fixed: Tables = tables: {
        @setEvalBranchQuota(1 << 20);
        var tables: Tables = .{ .litlen = @splat(.{}), .distance = @splat(.{}) };
        var lens: [max_litlen_symbols]u8 = undefined;
        @memset(lens[0..144], 8);
        @memset(lens[144..256], 9);
        @memset(lens[256..280], 7);
        @memset(lens[280..], 8);
        _ = build(litlen_bits, litlenEntry, first_length_symbol + length_symbol_count, &tables.litlen, &lens);
        const distance_lens: [max_distance_symbols]u8 = @splat(5);
        tables.distance_shape = build(distance_bits, distanceEntry, distance_symbol_count, &tables.distance, &distance_lens).?;
        break :tables tables;
    };

    fn dynamic(tables: *Tables, b: *Bits) ?void {
        b.refill();
        const litlen_count = (b.take(5) orelse return null) + first_length_symbol;
        const distance_count = (b.take(5) orelse return null) + 1;
        const code_length_count = (b.take(4) orelse return null) + 4;
        if (litlen_count > first_length_symbol + length_symbol_count or distance_count > distance_symbol_count) return null;
        var code_length_lens: [code_length_symbols]u8 = @splat(0);
        for (code_length_order[0..code_length_count]) |symbol| {
            b.refill();
            code_length_lens[symbol] = @intCast(b.take(3) orelse return null);
        }
        var code_lengths: [1 << code_length_bits]Entry = undefined;
        if ((build(code_length_bits, codeLengthEntry, code_length_symbols, &code_lengths, &code_length_lens) orelse return null) != .complete) return null;

        var lens: [first_length_symbol + length_symbol_count + distance_symbol_count]u8 = undefined;
        const total = litlen_count + distance_count;
        var at: usize = 0;
        while (at < total) {
            b.refill();
            const symbol = (b.lookup(code_length_bits, &code_lengths) orelse return null).value;
            var repeat: usize = 1;
            var len: u8 = @intCast(symbol);
            switch (symbol) {
                0...15 => {},
                16 => {
                    if (at == 0) return null;
                    len = lens[at - 1];
                    repeat = 3 + (b.take(2) orelse return null);
                },
                17 => {
                    len = 0;
                    repeat = 3 + (b.take(3) orelse return null);
                },
                else => {
                    len = 0;
                    repeat = 11 + (b.take(7) orelse return null);
                },
            }
            if (at + repeat > total) return null;
            @memset(lens[at..][0..repeat], len);
            at += repeat;
        }
        if (lens[end_of_block] == 0) return null;
        _ = build(litlen_bits, litlenEntry, first_length_symbol + length_symbol_count, &tables.litlen, lens[0..litlen_count]) orelse return null;
        tables.distance_shape = build(distance_bits, distanceEntry, distance_symbol_count, &tables.distance, lens[litlen_count..total]) orelse return null;
    }
};

pub const Inflated = struct {
    len: usize,
    consumed: usize,
};

pub fn inflate(deflated: []const u8, out: []u8) ?Inflated {
    var b: Bits = .{ .in = deflated };
    var built: Tables = undefined;
    var end: usize = 0;
    while (true) {
        b.refill();
        const final = (b.take(1) orelse return null) != 0;
        const block: BlockType = @fromBackingInt(@intCast(b.take(2) orelse return null));
        const tables: *const Tables = switch (block) {
            .reserved => return null,
            .stored => {
                b.alignToByte();
                if (b.in.len - b.pos < 4) return null;
                const len: usize = std.mem.readInt(u16, b.in[b.pos..][0..2], .little);
                if (len != ~std.mem.readInt(u16, b.in[b.pos + 2 ..][0..2], .little)) return null;
                b.pos += 4;
                if (b.in.len - b.pos < len or out.len - end < len) return null;
                @memcpy(out[end..][0..len], b.in[b.pos..][0..len]);
                b.pos += len;
                end += len;
                if (final) return .{ .len = end, .consumed = b.pos };
                continue;
            },
            .fixed => &Tables.fixed,
            .dynamic => tables: {
                built.dynamic(&b) orelse return null;
                break :tables &built;
            },
        };
        while (true) {
            b.refill();
            const entry = b.lookup(litlen_bits, &tables.litlen) orelse return null;
            switch (entry.kind) {
                .literal => {
                    if (end == out.len) return null;
                    out[end] = @intCast(entry.value);
                    end += 1;
                },
                .end => break,
                .base => {
                    const length: usize = entry.value + (b.take(entry.extra) orelse return null);
                    if (tables.distance_shape == .empty) return null;
                    const far = b.lookup(distance_bits, &tables.distance) orelse return null;
                    const distance: usize = far.value + (b.take(far.extra) orelse return null);
                    if (distance > end or out.len - end < length) return null;
                    const from = end - distance;
                    if (distance >= wide_copy and out.len - end >= length + wide_copy) {
                        var copied: usize = 0;
                        while (copied < length) : (copied += wide_copy) {
                            out[end + copied ..][0..wide_copy].* = out[from + copied ..][0..wide_copy].*;
                        }
                    } else {
                        for (out[end..][0..length], out[from..][0..length]) |*to, byte| to.* = byte;
                    }
                    end += length;
                },
                .subtable => unreachable,
            }
        }
        if (final) return .{ .len = end, .consumed = b.pos - (b.count >> 3) };
    }
}

fn largestTable(comptime symbols: usize, comptime root_bits: u4, memo: *[max_code_len + 1][symbols / 2 + 1][symbols + 1]?usize, depth: usize, open: usize, unused: usize) ?usize {
    const cached = &memo[depth][open][unused];
    if (cached.*) |known| return if (known == 0) null else known;
    const subtables = std.math.divCeil(usize, open, @as(usize, 1) << @intCast(depth - 1 - root_bits)) catch unreachable;
    const size = @as(usize, 1) << @intCast(depth - root_bits);
    var best: ?usize = null;
    if (2 * open <= unused) best = subtables * size;
    if (depth < max_code_len) {
        var leaves: usize = 0;
        while (leaves < 2 * open and leaves <= unused) : (leaves += 1) {
            const still_open = 2 * open - leaves;
            if (2 * still_open > unused - leaves) continue;
            const deeper = largestTable(symbols, root_bits, memo, depth + 1, still_open, unused - leaves) orelse continue;
            const deeper_subtables = std.math.divCeil(usize, still_open, size) catch unreachable;
            best = @max(best orelse 0, (subtables - deeper_subtables) * size + deeper);
        }
    }
    cached.* = best orelse 0;
    return best;
}

fn enough(comptime symbols: usize, comptime root_bits: u4) !usize {
    const Memo = [max_code_len + 1][symbols / 2 + 1][symbols + 1]?usize;
    const memo = try std.testing.allocator.create(Memo);
    defer std.testing.allocator.destroy(memo);
    for (memo) |*by_open| for (by_open) |*by_unused| @memset(by_unused, null);
    const root_len = @as(usize, 1) << root_bits;
    var best = root_len;
    var open: usize = 1;
    while (open <= root_len) : (open += 1) {
        const short_codes = @popCount(root_len - open);
        if (short_codes + 2 * open > symbols) break;
        if (largestTable(symbols, root_bits, memo, root_bits + 1, open, symbols - short_codes)) |sub| best = @max(best, root_len + sub);
    }
    return best;
}

test "the tables hold the largest complete code of their alphabet" {
    try std.testing.expectEqual(litlen_table_len, try enough(first_length_symbol + length_symbol_count, litlen_bits));
    try std.testing.expectEqual(distance_table_len, try enough(distance_symbol_count, distance_bits));
}
