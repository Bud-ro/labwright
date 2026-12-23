//! DRAFT: Finds a row by its key: the fields the description marks as key parts, packed into one integer
//! by `declarations.packKey`, part 1 in the lowest bits.

const erased = @import("erased.zig");
const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Table = lw.Table;
const ErasedRows = erased.Rows;

const max_key_parts = 4;
const word_bits = 32;

const Part = struct { offset: u16, size: u16, span: bool };

fn partsOf(info: *const schema.Description, out: *[max_key_parts]Part) usize {
    var n: usize = 0;
    for (info.fields) |f| {
        if (f.is_key == 0 or f.is_key > max_key_parts) continue;
        out[f.is_key - 1] = .{ .offset = f.offset, .size = f.size, .span = f.type == .span };
        n = @max(n, f.is_key);
    }
    return n;
}

fn partValue(row: [*]const u8, p: Part) u64 {
    const endian = @import("builtin").cpu.arch.endian();
    const at = row + p.offset;
    if (p.span) return @as(u64, std.mem.readInt(u32, at[0..4], endian)) << word_bits | std.mem.readInt(u32, at[4..8], endian);
    return switch (p.size) {
        1 => at[0],
        2 => std.mem.readInt(u16, at[0..2], endian),
        4 => std.mem.readInt(u32, at[0..4], endian),
        else => std.mem.readInt(u64, at[0..8], endian),
    };
}

/// DRAFT: The first row of `rows`, rows of `t`, whose key is `key`, or null.
pub fn find(t: Table, rows: ErasedRows, key: u64) ?u32 {
    const p = rows.ptr orelse return null;
    const base: [*]const u8 = @ptrCast(p);
    const info = schema.describe(t);
    var parts: [max_key_parts]Part = undefined;
    const n = partsOf(info, &parts);
    if (n == 0) return null;
    for (0..rows.count) |k| {
        const row = base + k * info.row_size;
        var v: u64 = 0;
        var shift: u32 = 0;
        for (parts[0..n]) |part| {
            if (shift < @bitSizeOf(u64)) v |= partValue(row, part) << @intCast(shift);
            shift += @as(u32, part.size) * @bitSizeOf(u8);
        }
        if (v == key) return @intCast(k);
    }
    return null;
}
