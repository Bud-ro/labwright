const std = @import("std");

const fixtures = .{
    .minimal = @import("minimal.zig"),
    .compressed = @import("compressed.zig"),
    .heap = @import("heap.zig"),
    .nested = @import("nested.zig"),
};

comptime {
    const listed = @import("fixtures").names;
    const named = @typeInfo(@TypeOf(fixtures)).@"struct".field_names;
    if (listed.len != named.len) @compileError("build.zig lists other fixtures than gen.zig makes");
    for (listed, named) |a, b| if (!std.mem.eql(u8, a, b)) @compileError("build.zig lists other fixtures than gen.zig makes");
}

const Compressor = opaque {};
extern fn libdeflate_alloc_compressor(level: c_int) ?*Compressor;
extern fn libdeflate_free_compressor(c: ?*Compressor) void;
extern fn libdeflate_zlib_compress(c: *Compressor, in: [*]const u8, in_len: usize, out: [*]u8, out_len: usize) usize;
extern fn libdeflate_zlib_compress_bound(c: *Compressor, in_len: usize) usize;
const level = 6;

pub const Parts = struct {
    arena: std.mem.Allocator,
    compressor: *Compressor,

    pub fn deflate(p: Parts, bytes: []const u8) ![]const u8 {
        const out = try p.arena.alloc(u8, libdeflate_zlib_compress_bound(p.compressor, bytes.len));
        const n = libdeflate_zlib_compress(p.compressor, bytes.ptr, bytes.len, out.ptr, out.len);
        if (n == 0) return error.Deflate;
        return out[0..n];
    }

    pub fn join(p: Parts, parts: []const []const u8) ![]const u8 {
        return std.mem.concat(p.arena, u8, parts);
    }
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 2) return error.Usage;
    const compressor = libdeflate_alloc_compressor(level) orelse return error.OutOfMemory;
    defer libdeflate_free_compressor(compressor);
    const parts: Parts = .{ .arena = arena, .compressor = compressor };
    const bytes: []const u8 = inline for (@typeInfo(@TypeOf(fixtures)).@"struct".field_names) |name| {
        if (std.mem.eql(u8, name, args[1])) {
            const m = @field(fixtures, name);
            break if (@typeInfo(@TypeOf(m.bytes)) == .@"fn") try m.bytes(parts) else &m.bytes;
        }
    } else return error.Usage;
    if (args.len > 2) {
        const checked_in = try std.Io.Dir.cwd().readFileAlloc(init.io, args[2], arena, .limited(1 << 20));
        if (!std.mem.eql(u8, checked_in, bytes)) {
            std.debug.print("{s} is not what test/fixtures/{s}.zig gives: run zig build gen\n", .{ args[2], args[1] });
            return error.Stale;
        }
        return;
    }
    var buffer: [1 << 12]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buffer);
    try stdout.interface.writeAll(bytes);
    try stdout.interface.flush();
}
