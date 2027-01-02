//! DRAFT: The laws of what a file of each kind holds: the tags of its resources, and the files it holds.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const container = internal.rsrc.container;
const Ctx = law.Ctx;

const llb_tags = [_][]const u8{ "ADir", "CONP", "CPC2", "CPST", "ICON", "PALM", "PLM2", "STR ", "STR#", "STRG", "TITL", "UCRF", "icl4", "icl8" };
const menu_tags = [_][]const u8{ "CPST", "FLAG", "HLPT", "ICON", "LPTH", "LST#", "PATH", "PLM2", "STR#", "icl4", "icl8" };
const not_vi_tags = [_][]const u8{ "ADir", "FLAG", "LPTH", "LST#", "PALM", "PATH", "PLM2", "UCRF" };

fn among(tag: *const [4]u8, all: []const []const u8) bool {
    for (all) |t| {
        if (std.mem.eql(u8, tag, t)) return true;
    }
    return false;
}

fn tagsOf(ctx: *Ctx, bytes: []const u8) void {
    const read = container.read(ctx.gpa, bytes) catch return ctx.skip();
    defer ctx.gpa.free(read.resources);
    for (read.resources) |r| {
        const ok = switch (read.kind) {
            .vi, .control => !among(&r.tag, &not_vi_tags),
            .llb => among(&r.tag, &llb_tags),
            .menu => among(&r.tag, &menu_tags),
        };
        if (!ok) ctx.fail("a file of kind {t} holds {s} {d}", .{ read.kind, &r.tag, r.id });
    }
}

fn instancesCount(ctx: *Ctx, bytes: []const u8) void {
    const read = container.read(ctx.gpa, bytes) catch return ctx.skip();
    defer ctx.gpa.free(read.resources);
    var next: i32 = 1;
    for (read.resources) |r| {
        if (!std.mem.eql(u8, &r.tag, "VINS") or r.id == 0) continue;
        if (read.kind != .vi) ctx.fail("a file of kind {t} holds VINS {d}", .{ read.kind, r.id });
        if (r.name.len != 0) ctx.fail("VINS {d} has a name", .{r.id});
        if (r.id != next) ctx.fail("VINS {d} where {d} is next", .{ r.id, next });
        next += 1;
    }
    if (next == 1) ctx.skip();
}

/// DRAFT: The resources every VI and control holds, which `lw.Vi` holds by value.
const held_by_every_vi = [_]struct { []const u8, i32 }{ .{ "LVSR", 0 }, .{ "vers", 4 }, .{ "FTAB", 128 }, .{ "HIST", 0 }, .{ "LIvi", 0 }, .{ "LIfp", 0 }, .{ "LIbd", 0 } };

fn heldByEveryVi(ctx: *Ctx, bytes: []const u8) void {
    const read = container.read(ctx.gpa, bytes) catch return ctx.skip();
    defer ctx.gpa.free(read.resources);
    if (read.kind != .vi and read.kind != .control) return ctx.skip();
    for (held_by_every_vi) |want| {
        for (read.resources) |r| {
            if (std.mem.eql(u8, &r.tag, want[0]) and r.id == want[1]) break;
        } else ctx.fail("no {s} {d}", .{ want[0], want[1] });
    }
}

fn holds(read: container.Contents, tag: []const u8) bool {
    for (read.resources) |r| {
        if (std.mem.eql(u8, &r.tag, tag)) return true;
    }
    return false;
}

fn dataSpaceLinks(ctx: *Ctx, bytes: []const u8) void {
    const read = container.read(ctx.gpa, bytes) catch return ctx.skip();
    defer ctx.gpa.free(read.resources);
    if (read.kind != .vi and read.kind != .control) return ctx.skip();
    if (holds(read, "LIds") != holds(read, "DFDS")) ctx.fail("LIds without DFDS or DFDS without LIds", .{});
}

pub const laws = [_]law.Spec{
    .{ .name = "held_by_every_vi", .statement = "every VI and control holds LVSR 0, vers 4, FTAB 128, HIST 0, LIvi 0, LIfp 0 and LIbd 0", .check = .{ .rsrc = heldByEveryVi } },
    .{ .name = "data_space_links_with_values", .statement = "a VI or a control holds its data space links (LIds) exactly when it holds the values of its data space (DFDS)", .check = .{ .rsrc = dataSpaceLinks } },
    .{ .name = "tags_by_kind", .statement = "an LLB holds resources only of the tags ADir, CONP, CPC2, CPST, ICON, PALM, PLM2, STR, STR#, STRG, TITL, UCRF, icl4 and icl8; a menu only of CPST, FLAG, HLPT, ICON, LPTH, LST#, PATH, PLM2, STR#, icl4 and icl8; a VI or a control none of ADir, FLAG, LPTH, LST#, PALM, PATH, PLM2 and UCRF", .check = .{ .rsrc = tagsOf } },
    .{ .name = "instances_count_from_one", .statement = "the VINS resources of a file but that of id 0 belong to a VI, have no name and have the ids 1, 2, 3 and on, one each", .check = .{ .rsrc = instancesCount } },
};
