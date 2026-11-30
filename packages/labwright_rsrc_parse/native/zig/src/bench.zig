const std = @import("std");
const builtin = @import("builtin");
const lw = @import("labwright_rsrc");

const extensions = [_][]const u8{ ".vi", ".ctl", ".vim", ".vit", ".ctt" };
const max_file_bytes = lw.container.max_file_len;
const bytes_per_kib = 1024;
const bytes_per_mb = 1e6;

fn peakRssBytes() usize {
    return switch (builtin.os.tag) {
        .linux => @as(usize, @intCast(std.posix.getrusage(std.posix.rusage.SELF).maxrss)) * bytes_per_kib,
        .macos => @intCast(std.posix.getrusage(std.posix.rusage.SELF).maxrss),
        else => 0,
    };
}

fn isVi(path: []const u8) bool {
    for (extensions) |extension| {
        if (path.len >= extension.len and std.ascii.eqlIgnoreCase(path[path.len - extension.len ..], extension)) return true;
    }
    return false;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const gpa = std.heap.c_allocator;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 2) {
        std.debug.print("usage: lw-bench <directory> [passes]\n", .{});
        return error.MissingDirectory;
    }
    const passes = if (args.len > 2) try std.fmt.parseInt(usize, args[2], 10) else 1;

    var root = try std.Io.Dir.cwd().openDir(io, args[1], .{ .iterate = true });
    defer root.close(io);
    var files: std.ArrayList([]const u8) = .empty;
    var total_bytes: usize = 0;
    var walker = try root.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or !isVi(entry.basename)) continue;
        const bytes = try entry.dir.readFileAlloc(io, entry.basename, arena, .limited(max_file_bytes));
        try files.append(arena, bytes);
        total_bytes += bytes.len;
    }

    var failures: usize = 0;
    var objects: usize = 0;
    const start = std.Io.Timestamp.now(io, .awake);
    for (0..passes) |_| {
        for (files.items) |bytes| {
            const doc = lw.Doc.parse(gpa, bytes, .{}) catch |err| switch (err) {
                error.OutOfMemory => return err,
                else => {
                    failures += 1;
                    continue;
                },
            };
            defer doc.deinit(gpa);
            objects += doc.tables.object.len;
        }
    }
    const nanoseconds = start.durationTo(std.Io.Timestamp.now(io, .awake)).toNanoseconds();
    const seconds = @as(f64, @floatFromInt(nanoseconds)) / std.time.ns_per_s;
    const megabytes = @as(f64, @floatFromInt(total_bytes * passes)) / bytes_per_mb;

    var buffer: [256]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    try stdout.interface.print(
        "files={d} passes={d} bytes={d} failures={d} objects={d} seconds={d:.3} mb_per_s={d:.1} max_rss_mb={d:.0}\n",
        .{ files.items.len, passes, total_bytes, failures, objects, seconds, megabytes / seconds, @as(f64, @floatFromInt(peakRssBytes())) / bytes_per_mb },
    );
    try stdout.interface.flush();
}
