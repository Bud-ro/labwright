//! DRAFT: Builds `link_name` and `link_path`: the first qualified name of each link, and the base and
//! components of each path a link holds. `decode` reads the paths of nodes too.

const be16 = @import("../section/bytes.zig").be16;
const links = @import("../section/links.zig");
const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const storage = @import("../storage.zig");
const types = @import("../section/types.zig");
const Doc = lw.Doc;
const gpa = storage.gpa;

const Base = lw.links.Path.Base;

const body = types.path;

const vi_lib_prefix = "<vilib>";

fn baseOf(raw: u16) Base {
    return if (raw < @backingInt(Base.other)) @fromBackingInt(raw) else .other;
}

pub fn decode(bytes: []const u8, at: u32, texts: *std.ArrayList(lw.container.Text)) error{OutOfMemory}!Base {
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
    return baseOf(be16(bytes, body.base_at));
}

pub fn names(doc: *const Doc) error{OutOfMemory}![]lw.links.Name {
    const parts = doc.held(.link_part);
    const all = doc.held(.link);
    const out = try gpa.alloc(lw.links.Name, all.len);
    for (all, out) |link, *o| {
        const name = links.firstName(parts, link) orelse links.Name{ .first = 0, .count = 0 };
        o.* = .{ .texts = .{ .first = .of(name.first), .count = name.count } };
    }
    return out;
}

pub fn build(doc: *const Doc, texts: *std.ArrayList(lw.container.Text)) error{OutOfMemory}![]lw.links.Path {
    const pool = doc.storedPool();
    const parts = doc.held(.link_part);
    var out: std.ArrayList(lw.links.Path) = .empty;
    errdefer out.deinit(gpa);
    for (doc.held(.link), 0..) |link, k| {
        for (link.parts.of(parts), link.parts.first.index()..) |part, p| {
            if (part.kind != .path) continue;
            const span = part.bytes;
            const first: u32 = @intCast(texts.items.len);
            const base = try decode(pool[span.at..][0..span.len], span.at, texts);
            const count: u32 = @as(u32, @intCast(texts.items.len)) - first;
            var in_vi_lib = false;
            if (count != 0) {
                const head = texts.items[first].text;
                in_vi_lib = std.mem.startsWith(u8, pool[head.at..][0..head.len], vi_lib_prefix);
            }
            try out.append(gpa, .{ .link = .of(k), .link_part = .of(p), .path_base = base, .components = .{ .first = .of(first), .count = count }, .in_vi_lib = .{ .set = in_vi_lib } });
        }
    }
    return out.toOwnedSlice(gpa);
}
