//! DRAFT: Serves the directory `zig build docs` writes over HTTP on the loopback address, as `zig std` serves the standard library's.
const std = @import("std");
const Io = std.Io;

const files = [_]struct { target: []const u8, name: []const u8, content_type: []const u8 }{
    .{ .target = "/", .name = "index.html", .content_type = "text/html" },
    .{ .target = "/main.js", .name = "main.js", .content_type = "application/javascript" },
    .{ .target = "/main.wasm", .name = "main.wasm", .content_type = "application/wasm" },
    .{ .target = "/sources.tar", .name = "sources.tar", .content_type = "application/x-tar" },
};

const Context = struct { gpa: std.mem.Allocator, io: Io, docs: Io.Dir };

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var argv = try init.minimal.args.iterateAllocator(init.arena.allocator());
    defer argv.deinit();
    _ = argv.skip();
    const docs_path = argv.next() orelse return error.MissingDocsDirectory;
    const port = if (argv.next()) |text| try std.fmt.parseInt(u16, text, 10) else 0;
    var context: Context = .{ .gpa = init.gpa, .io = io, .docs = try Io.Dir.cwd().openDir(io, docs_path, .{}) };
    const address = Io.net.IpAddress.parse("127.0.0.1", port) catch unreachable;
    var listener = try address.listen(io, .{ .reuse_address = true });
    var url_buffer: [64]u8 = undefined;
    try Io.File.stdout().writeStreamingAll(io, try std.fmt.bufPrint(&url_buffer, "http://127.0.0.1:{d}/\n", .{listener.socket.address.getPort()}));
    var group: Io.Group = .init;
    defer group.cancel(io);
    while (true) group.async(io, accept, .{ &context, try listener.accept(io) });
}

fn accept(context: *Context, stream: Io.net.Stream) void {
    const io = context.io;
    defer stream.close(io);
    var receive_buffer: [4000]u8 = undefined;
    var send_buffer: [4000]u8 = undefined;
    var reader = stream.reader(io, &receive_buffer);
    var writer = stream.writer(io, &send_buffer);
    var server = std.http.Server.init(&reader.interface, &writer.interface);
    while (server.reader.state == .ready) {
        var request = server.receiveHead() catch return;
        serve(&request, context) catch |err| return std.log.err("unable to serve {s}: {t}", .{ request.head.target, err });
    }
}

fn serve(request: *std.http.Server.Request, context: *Context) !void {
    for (files) |file| {
        if (!std.mem.eql(u8, request.head.target, file.target)) continue;
        const contents = try context.docs.readFileAlloc(context.io, file.name, context.gpa, .limited(1 << 30));
        defer context.gpa.free(contents);
        return request.respond(contents, .{ .extra_headers = &.{
            .{ .name = "content-type", .value = file.content_type },
            .{ .name = "cache-control", .value = "max-age=0, must-revalidate" },
        } });
    }
    try request.respond("not found", .{ .status = .not_found, .extra_headers = &.{.{ .name = "content-type", .value = "text/plain" }} });
}
