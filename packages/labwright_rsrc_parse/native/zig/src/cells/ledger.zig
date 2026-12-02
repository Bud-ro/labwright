const std = @import("std");
const Allocator = std.mem.Allocator;
const store_file = @import("store.zig");
const emit = @import("emit.zig");
const Source = emit.Source;
const Error = emit.Error;

pub const Row = std.EnumArray(Source, u64);

pub const Ledger = struct {
    pub const classifies = true;

    gpa: Allocator,
    rows: std.AutoArrayHashMapUnmanaged(u32, Row) = .empty,
    len: usize = 0,

    pub fn deinit(l: *Ledger) void {
        l.rows.deinit(l.gpa);
    }

    fn add(l: *Ledger, source: Source, tag: u32, n: usize) Error!void {
        const entry = try l.rows.getOrPut(l.gpa, tag);
        if (!entry.found_existing) entry.value_ptr.* = .initFill(0);
        entry.value_ptr.getPtr(source).* += n;
        l.len += n;
    }

    pub fn put(l: *Ledger, source: Source, tag: u32, bytes: []const u8) Error!void {
        return l.add(source, tag, bytes.len);
    }

    pub fn reserve(l: *Ledger, source: Source, tag: u32, n: usize) Error!usize {
        const at = l.len;
        try l.add(source, tag, n);
        return at;
    }

    pub fn patch(_: *Ledger, _: usize, _: []const u8) Error!void {}

    pub fn merge(into: *Ledger, from: *const Ledger) Allocator.Error!void {
        var it = from.rows.iterator();
        while (it.next()) |entry| {
            const slot = try into.rows.getOrPut(into.gpa, entry.key_ptr.*);
            if (!slot.found_existing) slot.value_ptr.* = .initFill(0);
            for (std.enums.values(Source)) |source| slot.value_ptr.getPtr(source).* += entry.value_ptr.get(source);
        }
        into.len += from.len;
    }

    pub fn total(l: *const Ledger, source: Source) u64 {
        var sum: u64 = 0;
        for (l.rows.values()) |row| sum += row.get(source);
        return sum;
    }

    const ByTag = struct {
        keys: []const u32,

        pub fn lessThan(ctx: ByTag, a: usize, b: usize) bool {
            return ctx.keys[a] < ctx.keys[b];
        }
    };

    pub fn write(l: *Ledger, w: *std.Io.Writer) std.Io.Writer.Error!void {
        l.rows.sort(ByTag{ .keys = l.rows.keys() });
        for (l.rows.keys(), l.rows.values()) |tag, row| {
            try writeTag(w, tag);
            for (std.enums.values(Source)) |source| {
                if (row.get(source) != 0) try w.print(" {t}={d}", .{ source, row.get(source) });
            }
            try w.writeByte('\n');
        }
        try w.writeAll("total");
        for (std.enums.values(Source)) |source| {
            if (l.total(source) != 0) try w.print(" {t}={d}", .{ source, l.total(source) });
        }
        try w.writeByte('\n');
    }
};

fn writeTag(w: *std.Io.Writer, tag: u32) std.Io.Writer.Error!void {
    var text: [4]u8 = undefined;
    std.mem.writeInt(u32, &text, tag, .big);
    for (text) |byte| {
        if (byte < ' ' or byte >= std.ascii.control_code.del) return w.print("0x{x:0>8}", .{tag});
    }
    try w.writeAll(&text);
}
