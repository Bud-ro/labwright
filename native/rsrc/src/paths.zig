const std = @import("std");
const rows = @import("rows.zig");
const be16 = rows.be16;
const doc_file = @import("doc.zig");
const links = @import("links.zig");
const Doc = doc_file.Doc;
const gpa = doc_file.gpa;

pub const Base = enum(u32) { absolute, relative, not_a_path, unc, other, none };

const body = struct {
    const type_at = 0;
    const count_at = 2;
    const components_at = 4;
};

const vi_lib_prefix = "<vilib>";

fn baseOf(raw: u16) Base {
    return if (raw < @backingInt(Base.other)) @fromBackingInt(raw) else .other;
}

pub fn decode(bytes: []const u8, at: u32, texts: *std.ArrayList(rows.Text)) error{OutOfMemory}!Base {
    if (bytes.len == 0) return .none;
    if (bytes.len < body.components_at) return .other;
    const count = be16(bytes, body.count_at);
    const mark = texts.items.len;
    var pos: usize = body.components_at;
    for (0..count) |_| {
        if (pos >= bytes.len or pos + 1 + bytes[pos] > bytes.len) {
            texts.shrinkRetainingCapacity(mark);
            return .other;
        }
        try texts.append(gpa, .{ .text = .{ .at = at + @as(u32, @intCast(pos + 1)), .len = bytes[pos] } });
        pos += 1 + @as(usize, bytes[pos]);
    }
    return baseOf(be16(bytes, body.type_at));
}

pub fn names(doc: *const Doc) error{OutOfMemory}![]rows.LinkName {
    const parts = doc.get(.link_part);
    const all = doc.get(.link);
    const out = try gpa.alloc(rows.LinkName, all.len);
    for (all, out) |link, *o| {
        const name = links.firstName(parts, link) orelse links.Name{ .first = 0, .count = 0 };
        o.* = .{ .texts_first = name.first, .texts_count = name.count };
    }
    return out;
}

pub fn build(doc: *const Doc, texts: *std.ArrayList(rows.Text)) error{OutOfMemory}![]rows.LinkPath {
    const pool = doc.poolBytes();
    const parts = doc.get(.link_part);
    var out: std.ArrayList(rows.LinkPath) = .empty;
    errdefer out.deinit(gpa);
    for (doc.get(.link), 0..) |link, k| {
        for (parts[link.parts_first..][0..link.parts_count], link.parts_first..) |part, p| {
            if (part.kind != @backingInt(links.PartKind.path)) continue;
            const span = part.bytes;
            const first: u32 = @intCast(texts.items.len);
            const base = try decode(pool[span.at..][0..span.len], span.at, texts);
            const count: u32 = @as(u32, @intCast(texts.items.len)) - first;
            var in_vi_lib: u32 = 0;
            if (count != 0) {
                const head = texts.items[first].text;
                in_vi_lib = @intFromBool(std.mem.startsWith(u8, pool[head.at..][0..head.len], vi_lib_prefix));
            }
            try out.append(gpa, .{ .link = @intCast(k), .link_part = @intCast(p), .path_base = @backingInt(base), .components_first = first, .components_count = count, .in_vi_lib = in_vi_lib });
        }
    }
    return out.toOwnedSlice(gpa);
}
