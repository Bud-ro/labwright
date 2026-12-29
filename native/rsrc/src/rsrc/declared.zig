//! DRAFT: The resources that hold the versions and the settings of a VI or control. A vers resource follows
//! the Mac OS layout: a version word, the region, the version as a Pascal string, then a note as a Pascal
//! string. An LVSR resource holds the settings in the fixed layout below, up to the length it stores.

const std = @import("std");

const assert = @import("../assert.zig").assert;
const fixed = @import("fixed.zig");
const model = @import("../model/versions.zig");
const text = @import("text.zig");
const Region = model.Region;
const Settings = model.Settings;
const Stamp = model.Stamp;
const Version = model.Version;

const F = std.meta.FieldEnum(Settings);
const head = [_]F{ .version, .status, .options, .unknown_12, .unknown_16, .window, .hidden_buttons, .panel, .state, .unknown_28, .priority, .kind, .execution_system, .unknown_40, .unknown_40, .unknown_48, .unknown_52, .panel_grid, .diagram_grid };
const tail = [_]F{ .control_style, .unknown_80, .digest_96, .unknown_112, .unknown_116, .unknown_120, .unknown_136, .unknown_140, .digest_144 };
const region_at = fixed.len(Settings, &head);
const tail_at = region_at + @sizeOf(Region);
const settings_len = tail_at + fixed.len(Settings, &tail);
const word = 4;
const max_text_len = std.math.maxInt(u8);

pub const Stamped = struct { stamp: Stamp, region: Region };

/// DRAFT: The vers resource of `id` whose body is `body`, or null when it does not take the layout.
pub fn readStamp(id: i32, body: []const u8) ?Stamped {
    const text_at = word + @sizeOf(Region);
    if (body.len < text_at + 2) return null;
    const short_len = body[text_at];
    const note_at = text_at + 1 + short_len;
    if (body.len <= note_at or body.len != note_at + 1 + body[note_at]) return null;
    var stamp: Stamp = .{ .id = id, .version = undefined, .note = .of(body[note_at + 1 ..]) };
    fixed.read(Stamp, &.{.version}, body, &stamp);
    return .{ .stamp = stamp, .region = @fromBackingInt(std.mem.readInt(u16, body[word..][0..2], .big)) };
}

/// DRAFT: Writes the version as LabVIEW writes it in text: 8.6, 20.0.1, 18.0b34 or 26.1d370.
fn printText(w: *std.Io.Writer, v: Version) std.Io.Writer.Error!void {
    try w.print("{d}.{d}", .{ v.major, v.minor });
    if (v.patch != 0) try w.print(".{d}", .{v.patch});
    const letter: u8 = switch (v.stage) {
        .release => return,
        .development => 'd',
        .alpha => 'a',
        .beta => 'b',
        _ => '?',
    };
    try w.print("{c}{d}", .{ letter, v.build });
}

pub fn writeStamp(gpa: std.mem.Allocator, stamp: *const Stamp, region: Region, page: text.CodePage) error{ OutOfMemory, NotInCodePage }![]u8 {
    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    const w = &out.writer;
    var head_bytes: [word + @sizeOf(Region) + 1]u8 = undefined;
    fixed.write(Stamp, &.{.version}, stamp, &head_bytes);
    std.mem.writeInt(u16, head_bytes[word..][0..2], @backingInt(region), .big);
    const note = try text.fromUtf8(gpa, page, stamp.note.items()) orelse return error.NotInCodePage;
    assert(note.len <= max_text_len);
    w.writeAll(&head_bytes) catch return error.OutOfMemory;
    printText(w, stamp.version) catch return error.OutOfMemory;
    const short_len = out.written().len - head_bytes.len;
    assert(short_len <= max_text_len);
    out.written()[head_bytes.len - 1] = @intCast(short_len);
    w.writeByte(@intCast(note.len)) catch return error.OutOfMemory;
    w.writeAll(note) catch return error.OutOfMemory;
    return out.toOwnedSlice();
}

pub const Read = struct { settings: Settings, region: Region };

/// DRAFT: The settings an LVSR body holds, or null when it is too short to hold the region or longer than
/// the layout.
pub fn readSettings(body: []const u8) ?Read {
    if (body.len < tail_at or body.len > settings_len) return null;
    var full: [settings_len]u8 = @splat(0);
    @memcpy(full[0..body.len], body);
    var s: Settings = undefined;
    fixed.read(Settings, &head, &full, &s);
    fixed.read(Settings, &tail, full[tail_at..], &s);
    s.stored_len = @intCast(body.len);
    return .{ .settings = s, .region = @fromBackingInt(std.mem.readInt(u16, full[region_at..][0..2], .big)) };
}

pub fn writeSettings(gpa: std.mem.Allocator, s: *const Settings, region: Region) error{OutOfMemory}![]u8 {
    var full: [settings_len]u8 = undefined;
    fixed.write(Settings, &head, s, &full);
    std.mem.writeInt(u16, full[region_at..][0..2], @backingInt(region), .big);
    fixed.write(Settings, &tail, s, full[tail_at..]);
    return gpa.dupe(u8, full[0..@min(s.stored_len, settings_len)]);
}

test readStamp {
    const body = "\x18\x00\x60\x34\x00\x0e\x0718.0b34\x00";

    const read = readStamp(4, body).?;

    try std.testing.expectEqual(Version{ .major = 18, .minor = 0, .patch = 0, .stage = .beta, .build = 34 }, read.stamp.version);
    try std.testing.expectEqual(Region.japanese, read.region);
    const out = try writeStamp(std.testing.allocator, &read.stamp, read.region, .shift_jis);
    defer std.testing.allocator.free(out);
    try std.testing.expectEqualSlices(u8, body, out);
}

test readSettings {
    var body: [settings_len - 16]u8 = @splat(0);
    body[0] = 0x20;
    body[2] = 0x80;
    body[region_at + 1] = 33;
    body[40] = 'B';
    body[44] = 'B';

    const read = readSettings(&body).?;

    try std.testing.expectEqual(Region.chinese, read.region);
    try std.testing.expectEqual(20, read.settings.version.major);
    const out = try writeSettings(std.testing.allocator, &read.settings, read.region);
    defer std.testing.allocator.free(out);
    try std.testing.expectEqualSlices(u8, &body, out);
}
