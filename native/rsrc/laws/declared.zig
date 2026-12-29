//! DRAFT: The laws of the versions and the settings of a document.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

fn undecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi, tag: []const u8) void {
    var any = false;
    for (doc.undecoded.items()) |r| {
        if (!std.mem.eql(u8, &r.tag, tag)) continue;
        any = true;
        ctx.fail("{s} {d} is undecoded", .{ &r.tag, r.id });
    }
    if (!any and (if (std.mem.eql(u8, tag, "vers")) vi.versions.len == 0 else vi.settings == null)) ctx.skip();
}

fn versionsDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    undecoded(ctx, doc, vi, "vers");
}

fn lvsrDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    undecoded(ctx, doc, vi, "LVSR");
}

fn byKind(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.settings == null or vi.version() == null) ctx.fail("a {t} without settings or the version that saved it", .{doc.kind});
}

fn ofDoc(ctx: *Ctx, doc: *const lw.Doc) ?*const lw.versions.Settings {
    return (doc.vi() orelse {
        ctx.skip();
        return null;
    }).settings orelse {
        ctx.skip();
        return null;
    };
}

fn patchZero(ctx: *Ctx, doc: *const lw.Doc) void {
    const s = ofDoc(ctx, doc) orelse return;
    if (s.version.patch != 0) ctx.fail("the settings follow version {d}.{d}.{d}", .{ s.version.major, s.version.minor, s.version.patch });
}

fn stagesNamed(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.versions.len == 0 and vi.settings == null) return ctx.skip();
    for (vi.versions.items()) |s| {
        if (std.enums.tagName(lw.versions.Version.Stage, s.version.stage) == null) ctx.fail("vers {d} has stage {d}", .{ s.id, @backingInt(s.version.stage) });
    }
    if (vi.settings) |s| {
        if (std.enums.tagName(lw.versions.Version.Stage, s.version.stage) == null) ctx.fail("the settings have stage {d}", .{@backingInt(s.version.stage)});
    }
}

const guid_version_at = 6;
const guid_variant_at = 8;
const guid_variant_mask = 0xc0;
const guid_variant = 0x80;
const guid_v4 = 0x40;

fn guidOrZero(b: [16]u8, stored: bool) bool {
    if (!stored or std.mem.allEqual(u8, &b, 0)) return true;
    if (b[guid_variant_at] & guid_variant_mask != guid_variant) return false;
    return b[guid_version_at] & 0xf0 == guid_v4 or b[guid_version_at + 1] & 0xf0 == guid_v4;
}

const guid_120_end = 136;

fn guids(ctx: *Ctx, doc: *const lw.Doc) void {
    const s = ofDoc(ctx, doc) orelse return;
    for ([_][16]u8{ s.unknown_52, s.unknown_80, s.unknown_120 }, [_]bool{ true, true, s.stored_len >= guid_120_end }, [_][]const u8{ "52", "80", "120" }) |b, stored, at| {
        if (!guidOrZero(b, stored)) ctx.fail("unknown_{s} is neither zero nor a version-4 GUID", .{at});
    }
}

pub const laws = [_]law.Spec{
    .{ .name = "versions_decoded", .statement = "no vers resource of a VI or a control stays undecoded", .check = .{ .vi = versionsDecoded } },
    .{ .name = "settings_decoded", .statement = "no LVSR resource of a VI or a control stays undecoded", .check = .{ .vi = lvsrDecoded } },
    .{ .name = "settings_by_kind", .statement = "every VI and control has settings and the version that saved it", .check = .{ .vi = byKind } },
    .{ .name = "settings_patch_zero", .statement = "the version the settings follow has patch 0", .check = .{ .document = patchZero } },
    .{ .name = "stages_named", .statement = "every version a document records has a named stage", .check = .{ .vi = stagesNamed } },
    .{ .name = "settings_guids", .statement = "each of unknown_52, unknown_80 and unknown_120 of the settings, where stored, is 16 zero bytes or a version-4 GUID of variant bits 10 in byte 8, the version in the high nibble of byte 6 or of byte 7", .check = .{ .document = guids }, .expect = .{ .documents = 4, .violations = 11, .reason = "_LaunchHelp.vi holds a version-1 GUID in Microsoft's byte order in unknown_52 and unknown_80, and three files of one tooling repository hold in all three 16 bytes that read as two little-endian doubles between 0 and 1" } },
};
