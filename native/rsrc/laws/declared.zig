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
    if (!any and std.mem.eql(u8, tag, "vers") and vi.versions.len == 0) ctx.skip();
}

fn versionsDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    undecoded(ctx, doc, vi, "vers");
}

fn lvsrDecoded(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    undecoded(ctx, doc, vi, "LVSR");
}

fn ofDoc(ctx: *Ctx, doc: *const lw.Doc) ?*const lw.versions.Settings {
    const vi = doc.vi() orelse {
        ctx.skip();
        return null;
    };
    return &vi.settings;
}

fn patchZero(ctx: *Ctx, doc: *const lw.Doc) void {
    const s = ofDoc(ctx, doc) orelse return;
    if (s.version.patch != 0) ctx.fail("the settings follow version {d}.{d}.{d}", .{ s.version.major, s.version.minor, s.version.patch });
}

fn stagesNamed(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    for (vi.versions.items()) |s| {
        if (std.enums.tagName(lw.versions.Version.Stage, s.version.stage) == null) ctx.fail("vers {d} has stage {d}", .{ s.id, @backingInt(s.version.stage) });
    }
    if (std.enums.tagName(lw.versions.Version.Stage, vi.settings.version.stage) == null) ctx.fail("the settings have stage {d}", .{@backingInt(vi.settings.version.stage)});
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

fn writtenBy10(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.settings.stored_len == 0 or vi.version == null) return ctx.skip();
    if (vi.written_by_10_or_later != (vi.settings.stored_len >= guid_120_end)) ctx.fail("written_by_10_or_later is {}, the settings store {d} bytes", .{ vi.written_by_10_or_later, vi.settings.stored_len });
}

pub const laws = [_]law.Spec{
    .{ .name = "versions_decoded", .statement = "no vers resource of a VI or a control stays undecoded", .check = .{ .vi = versionsDecoded } },
    .{ .name = "settings_decoded", .statement = "no LVSR resource of a VI or a control stays undecoded", .check = .{ .vi = lvsrDecoded } },
    .{ .name = "settings_patch_zero", .statement = "the version the settings follow has patch 0", .check = .{ .document = patchZero } },
    .{ .name = "stages_named", .statement = "every version a document records has a named stage", .check = .{ .vi = stagesNamed } },
    .{ .name = "written_by_10_settings", .statement = "a document is written_by_10_or_later exactly where its settings store unknown_120, as those of every file of LabVIEW 10.0 or later do: a file of an earlier version records the stamp of id written_by_10_stamp exactly where its settings are as long as those of a later version", .check = .{ .vi = writtenBy10 } },
    .{ .name = "settings_guids", .statement = "each of unknown_52, unknown_80 and unknown_120 of the settings, where stored, is 16 zero bytes or a version-4 GUID of variant bits 10 in byte 8, the version in the high nibble of byte 6 or of byte 7", .check = .{ .document = guids }, .expect = .{ .documents = 4, .violations = 11, .reason = "_LaunchHelp.vi holds a version-1 GUID in Microsoft's byte order in unknown_52 and unknown_80, and three files of one tooling repository hold in all three 16 bytes that read as two little-endian doubles between 0 and 1" } },
};
