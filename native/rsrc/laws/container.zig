//! DRAFT: The laws of the RSRC container and of the resources a document holds.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const container = internal.rsrc.container;
const Ctx = law.Ctx;

fn read(ctx: *Ctx, file: []const u8) ?container.Contents {
    return container.read(ctx.gpa, file) catch |e| switch (e) {
        error.OutOfMemory => law.oom(),
        error.NotRsrc, error.Damaged, error.Unsupported => {
            ctx.fail("does not read: {t}", .{e});
            return null;
        },
    };
}

fn layoutReproduces(ctx: *Ctx, file: []const u8) void {
    const contents = read(ctx, file) orelse return;
    defer ctx.gpa.free(contents.resources);
    var body_end: usize = 0;
    var name_end: usize = 0;
    for (contents.resources) |r| {
        const body_at = @intFromPtr(r.body.ptr);
        const name_at = @intFromPtr(r.name.ptr);
        if (body_at < body_end or (r.name.len != 0 and name_at < name_end)) return ctx.skip();
        body_end = body_at + r.body.len;
        if (r.name.len != 0) name_end = name_at + r.name.len;
    }
    const out = container.write(ctx.gpa, contents.kind, contents.resources) catch |e| return ctx.fail("does not write: {t}", .{e});
    defer ctx.gpa.free(out);
    if (std.mem.eql(u8, out, file)) return;
    const at = std.mem.findDiff(u8, out, file) orelse @min(out.len, file.len);
    ctx.fail("writes {d} bytes for {d}; they first differ at {d}", .{ out.len, file.len, at });
}

fn compressionFollowsVersion(ctx: *Ctx, file: []const u8) void {
    const contents = read(ctx, file) orelse return;
    defer ctx.gpa.free(contents.resources);
    var inflater: internal.rsrc.zlib.Inflater = .{};
    defer inflater.deinit();
    var saved: ?lw.versions.Version = null;
    for (contents.resources) |r| {
        if (!std.mem.eql(u8, &r.tag, "vers") or r.id != lw.Vi.saved_by) continue;
        if (internal.rsrc.declared.readStamp(r.id, r.body)) |s| saved = s.stamp.version;
    }
    for (contents.resources) |r| {
        const inflated = inflater.inflate(ctx.gpa, r.body) catch law.oom();
        defer if (inflated) |body| ctx.gpa.free(body);
        if ((inflated != null) != internal.rsrc.compresses(r.tag, saved)) ctx.fail("{s} {d} is stored {s}", .{ &r.tag, r.id, if (inflated != null) "compressed" else "uncompressed" });
    }
}

fn idsAscend(ctx: *Ctx, file: []const u8) void {
    const contents = read(ctx, file) orelse return;
    defer ctx.gpa.free(contents.resources);
    const r = contents.resources;
    for (r[0..r.len -| 1], r[@min(1, r.len)..]) |a, b| {
        if (std.mem.eql(u8, &a.tag, &b.tag) and b.id <= a.id) ctx.fail("{s} {d} follows {s} {d} in the block list", .{ &b.tag, b.id, &a.tag, a.id });
    }
}

fn before(a: lw.Doc.Resource, b: lw.Doc.Resource) bool {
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
    if (doc.kind != .llb) return;
    const members = doc.as.llb.members.items();
    for (members, 0..) |f, k| {
        if (k != 0 and f.id <= members[k - 1].id) ctx.fail("the member of id {d} follows that of id {d}", .{ f.id, members[k - 1].id });
    }
}

fn filesOpen(ctx: *Ctx, doc: *const lw.Doc) void {
    for (doc.undecoded.items()) |r| {
        if (std.mem.startsWith(u8, r.body.items(), container.magic)) ctx.fail("{s} {d} holds an RSRC file", .{ &r.tag, r.id });
    }
}

fn named(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.name.len == 0) ctx.fail("a {t} with no name", .{doc.kind});
}

fn textsUtf8(ctx: *Ctx, doc: *const lw.Doc) void {
    for (doc.undecoded.items()) |r| {
        if (!std.unicode.utf8ValidateSlice(r.name.items())) ctx.fail("the name of {s} {d} is not UTF-8", .{ &r.tag, r.id });
    }
    switch (doc.kind) {
        .vi, .control => {
            if (!std.unicode.utf8ValidateSlice(doc.as.vi.name.items())) ctx.fail("the name is not UTF-8", .{});
            for (doc.as.vi.versions.items()) |s| {
                if (!std.unicode.utf8ValidateSlice(s.note.items())) ctx.fail("the note of vers {d} is not UTF-8", .{s.id});
            }
        },
        .llb => for (doc.as.llb.members.items()) |m| {
            if (!std.unicode.utf8ValidateSlice(m.name.items())) ctx.fail("the name of member {d} is not UTF-8", .{m.id});
        },
        .menu => {},
    }
}

pub const laws = [_]law.Spec{
    .{
        .name = "layout_reproduces",
        .statement = "an RSRC file whose data area and name table follow its block list is what writing its resources, bodies as stored, in block-list order gives, byte for byte",
        .check = .{ .rsrc = layoutReproduces },
        .expect = .{ .documents = 1, .violations = 1, .reason = "the last word of its descriptors holds values other than zero, which the writer does not carry" },
    },
    .{
        .name = "compression_follows_version",
        .statement = "a resource is stored compressed exactly when the stored form of emit compresses its tag in a file of its version",
        .check = .{ .rsrc = compressionFollowsVersion },
    },
    .{ .name = "ids_ascend_in_block_list", .statement = "the resources of one tag are listed in the block list of an RSRC file with their ids ascending", .check = .{ .rsrc = idsAscend } },
    .{ .name = "resources_ordered", .statement = "the undecoded resources of a document ascend by tag, then by id, and the members of an LLB by id, so no two share a tag and an id", .check = .{ .document = resourcesOrdered } },
    .{ .name = "texts_utf8", .statement = "the name of every VI and of every member of an LLB, the name of every undecoded resource and the note of every version are UTF-8", .check = .{ .document = textsUtf8 } },
    .{ .name = "files_open", .statement = "no undecoded resource holds an RSRC file", .check = .{ .document = filesOpen } },
    .{
        .name = "named",
        .statement = "every VI and control has a name",
        .check = .{ .vi = named },
        .expect = .{ .documents = 1, .violations = 1, .reason = "a VI whose name the file gives on another resource" },
    },
};
