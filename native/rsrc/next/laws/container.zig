//! DRAFT: The laws of the RSRC container and of the resources a document holds.

const internal = @import("labwright_rsrc_next");
const law = @import("law.zig");
const lw = internal.lw;
const std = @import("std");
const container = internal.rsrc.container;
const Ctx = law.Ctx;

fn read(ctx: *Ctx, image: []const u8) ?container.Image {
    return container.read(ctx.gpa, image) catch |e| switch (e) {
        error.OutOfMemory => law.oom(),
        error.NotRsrc, error.Damaged, error.Unsupported => {
            ctx.fail("does not read: {t}", .{e});
            return null;
        },
    };
}

fn layoutReproduces(ctx: *Ctx, image: []const u8) void {
    const read_image = read(ctx, image) orelse return;
    defer ctx.gpa.free(read_image.resources);
    var body_end: usize = 0;
    var name_end: usize = 0;
    for (read_image.resources) |r| {
        const body_at = @intFromPtr(r.body.ptr);
        const name_at = @intFromPtr(r.name.ptr);
        if (body_at < body_end or (r.name.len != 0 and name_at < name_end)) return ctx.skip();
        body_end = body_at + r.body.len;
        if (r.name.len != 0) name_end = name_at + r.name.len;
    }
    const out = container.write(ctx.gpa, read_image.kind, read_image.resources) catch |e| return ctx.fail("does not write: {t}", .{e});
    defer ctx.gpa.free(out);
    if (std.mem.eql(u8, out, image)) return;
    const at = std.mem.findDiff(u8, out, image) orelse @min(out.len, image.len);
    ctx.fail("writes {d} bytes for {d}; they first differ at {d}", .{ out.len, image.len, at });
}

fn compressionFollowsTag(ctx: *Ctx, image: []const u8) void {
    const read_image = read(ctx, image) orelse return;
    defer ctx.gpa.free(read_image.resources);
    var inflater: internal.rsrc.zlib.Inflater = .{};
    defer inflater.deinit();
    for (read_image.resources) |r| {
        const inflated = inflater.inflate(ctx.gpa, r.body) catch law.oom();
        defer if (inflated) |body| ctx.gpa.free(body);
        if ((inflated != null) != internal.rsrc.compresses(r.tag)) ctx.fail("{s} {d} is stored {s}", .{ &r.tag, r.id, if (inflated != null) "compressed" else "uncompressed" });
    }
}

fn before(a: lw.Resource, b: lw.Resource) bool {
    return switch (std.mem.order(u8, &a.tag, &b.tag)) {
        .lt => true,
        .gt => false,
        .eq => a.id < b.id,
    };
}

fn resourcesOrdered(ctx: *Ctx, doc: *const lw.Doc) void {
    const undecoded = doc.undecoded.items();
    for (undecoded, 0..) |r, k| {
        if (k == 0) continue;
        const previous = undecoded[k - 1];
        if (!before(previous, r)) ctx.fail("{s} {d} follows {s} {d}", .{ &r.tag, r.id, &previous.tag, previous.id });
    }
    for ([_][]const lw.File{ doc.members.items(), doc.instances.items() }) |files| {
        for (files, 0..) |f, k| {
            if (k != 0 and f.id <= files[k - 1].id) ctx.fail("the file of id {d} follows that of id {d}", .{ f.id, files[k - 1].id });
        }
    }
}

fn filesOpen(ctx: *Ctx, doc: *const lw.Doc) void {
    for (doc.undecoded.items()) |r| {
        if (std.mem.startsWith(u8, r.body.items(), container.magic)) ctx.fail("{s} {d} holds an RSRC file", .{ &r.tag, r.id });
    }
}

fn named(ctx: *Ctx, doc: *const lw.Doc) void {
    switch (doc.kind) {
        .vi, .control => if (doc.name.len == 0) ctx.fail("a {t} with no name", .{doc.kind}),
        .llb, .menu => ctx.skip(),
    }
}

pub const laws = [_]law.Spec{
    .{
        .name = "layout_reproduces",
        .statement = "an RSRC file whose data area and name table follow its block list is what writing its resources, bodies as stored, in block-list order gives, byte for byte",
        .check = .{ .image = layoutReproduces },
        .expect = .{ .documents = 1, .violations = 1, .reason = "the last word of its descriptors holds values other than zero, which the writer does not carry" },
    },
    .{
        .name = "compression_follows_tag",
        .statement = "a resource is stored compressed exactly when the stored form of emit compresses its tag",
        .check = .{ .image = compressionFollowsTag },
        .expect = .{ .documents = 308, .violations = 309, .reason = "LabVIEW stores TM80 compressed only from 10.0 on, and DFDS and VICD uncompressed in 7.0; the version is not decoded yet" },
    },
    .{ .name = "resources_ordered", .statement = "the undecoded resources of a document ascend by tag, then by id, and its members and instances by id, so no two share a tag and an id", .check = .{ .document = resourcesOrdered } },
    .{ .name = "files_open", .statement = "no undecoded resource holds an RSRC file", .check = .{ .document = filesOpen } },
    .{
        .name = "named",
        .statement = "every VI and control has a name",
        .check = .{ .document = named },
        .expect = .{ .documents = 1, .violations = 1, .reason = "a VI whose name the file gives on another resource" },
    },
};
