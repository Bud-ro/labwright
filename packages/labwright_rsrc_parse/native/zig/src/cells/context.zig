const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const container = @import("container.zig");
const links = @import("links.zig");
const types = @import("types.zig");
const Error = @import("emit.zig").Error;

const vers_tag = std.mem.readInt(u32, "vers", .big);
const members_tag = std.mem.readInt(u32, "UCRF", .big);
const library_type = @backingInt(lw.container.FileType.library);

pub const Member = struct { id: u32, word: ?u32 };

pub const Context = struct {
    gpa: Allocator,
    own: ?u32 = null,
    library: bool = false,
    members: std.ArrayList(Member) = .empty,

    pub fn deinit(c: *Context) void {
        c.members.deinit(c.gpa);
    }

    pub fn governing(c: *const Context, id: u32) ?u32 {
        if (!c.library) return c.own;
        for (c.members.items) |m| {
            if (m.id == id) return m.word;
        }
        return null;
    }

    pub fn linkVersion(c: *const Context, id: u32) ?links.Version {
        return if (c.governing(id)) |word| links.Version.of(word) else null;
    }

    pub fn layoutVersion(c: *const Context, id: u32) ?lw.data_space.Version {
        return if (c.governing(id)) |word| .of(word) else null;
    }

    pub fn typeFrame(c: *const Context, id: u32) ?types.Frame {
        const word = c.governing(id) orelse return null;
        return if (lw.data_space.Version.of(word).isAtLeast(types.pooled_from)) .inline_in_pool else .inline_pool;
    }
};

fn versionOf(entries: []const container.Entry) ?u32 {
    for (entries) |e| {
        if (e.tag == vers_tag) return lw.data_space.versionWord(e.stored);
    }
    return null;
}

pub fn build(gpa: Allocator, layout: *const container.Layout) Error!Context {
    var c: Context = .{ .gpa = gpa, .own = versionOf(layout.entries), .library = layout.file_type == library_type };
    errdefer c.deinit();
    if (!c.library) return c;
    for (layout.entries) |e| {
        if (e.tag != members_tag) continue;
        var member = try container.read(gpa, e.stored) orelse {
            try c.members.append(gpa, .{ .id = e.id, .word = null });
            continue;
        };
        defer member.deinit(gpa);
        try c.members.append(gpa, .{ .id = e.id, .word = versionOf(member.entries) });
    }
    return c;
}
