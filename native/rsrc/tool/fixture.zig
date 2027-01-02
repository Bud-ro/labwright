//! DRAFT: Writes a small RSRC file the C binding test reads to standard output: `fixture vi` a VI of a
//! version stamp, a description and a named resource the library keeps whole; `fixture llb` an LLB that
//! holds that VI as a member.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const container = internal.rsrc.container;

const stamp = [_]u8{ 0x08, 0x60, 0x80, 0x00, 0x00, 0x00, 0x03, '8', '.', '6', 0x00 };
const description = [_]u8{ 0x00, 0x00, 0x00, 0x02, 'h', 'i' };
const saved_by = 4;

fn vi(gpa: std.mem.Allocator) error{ OutOfMemory, TooLarge }![]u8 {
    return container.write(gpa, .vi, &.{
        .{ .tag = "vers".*, .id = saved_by, .name = "", .body = &stamp },
        .{ .tag = "STRG".*, .id = 0, .name = "", .body = &description },
        .{ .tag = "XTXT".*, .id = 3, .name = "a name", .body = "opaque bytes" },
    });
}

pub fn main(init: std.process.Init) error{ Usage, OutOfMemory, Unexpected, TooLarge, WriteFailed }!void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 2) return error.Usage;
    const bytes = if (std.mem.eql(u8, args[1], "vi"))
        try vi(arena)
    else if (std.mem.eql(u8, args[1], "llb"))
        try container.write(arena, .llb, &.{.{ .tag = "UCRF".*, .id = 2, .name = "member.vi", .body = try vi(arena) }})
    else
        return error.Usage;
    var buffer: [4096]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buffer);
    try stdout.interface.writeAll(bytes);
    try stdout.interface.flush();
}
