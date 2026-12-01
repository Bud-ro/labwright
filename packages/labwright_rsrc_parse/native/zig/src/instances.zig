const std = @import("std");
const Allocator = std.mem.Allocator;
const blocks = @import("blocks.zig");
const builder = @import("builder.zig");
const catalogue = @import("catalogue.zig");
const layouts = @import("block_layouts.zig");
const t = @import("tables.zig");

pub const Directory = blocks.View(.instance_directory);
pub const slot_len = blocks.fixedLenOf(&layouts.instance_slot).?;
pub const slots_at = blocks.offsetOf(.instance_directory, "slots");
pub const unlisted = 0;

pub fn slotAt(listed: usize, position: usize) u32 {
    return if (position < listed) @intCast(slots_at + position * slot_len) else unlisted;
}

pub fn pair(b: *builder.Builder, file: []const u8) Allocator.Error!void {
    const sections = b.lists.section.slice();
    const decoded = b.lists.block_decode.slice();
    var directory: usize = 0;
    var listed: usize = 0;
    var position: usize = 0;
    for (sections.items(.tag), sections.items(.index), decoded.items(.layout), decoded.items(.fault), 0..) |tag, index, layout, fault, section| {
        if (tag != catalogue.BlockTag.vins.word()) continue;
        if (index == 0) {
            listed = 0;
            position = 0;
        }
        if (fault != .none) continue;
        switch (layout) {
            .instance_directory => {
                const arena = if (sections.items(.compressed)[section] != 0) b.inflated else file;
                const body = arena[sections.items(.body_at)[section]..][0..sections.items(.body_len)[section]];
                directory = section;
                listed = blocks.Scalar.get(layouts.instance_directory[0].kind.int, body, 0);
                position = 0;
            },
            .instance_file => {
                const row = try builder.add(t.Instance, &b.lists.instance, b.gpa);
                const rows = b.lists.instance.slice();
                const slot_at = slotAt(listed, position);
                rows.items(.section)[row] = @fromBackingInt(@intCast(section));
                rows.items(.directory)[row] = @fromBackingInt(@intCast(if (slot_at == unlisted) 0 else directory));
                rows.items(.slot_at)[row] = slot_at;
                position += 1;
            },
            else => {},
        }
    }
}

pub fn name(directory_body: []const u8, slot_at: u32) []const u8 {
    return directory_body[slot_at + blocks.pascal_length_len ..][0..directory_body[slot_at]];
}
