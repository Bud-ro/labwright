//! DRAFT: Builds `link_name` and `link_path`: the first qualified name of each link, and the base and
//! components of each path a link holds. `decode` reads the paths of nodes too.

const be16 = @import("../section/bytes.zig").be16;
const links = @import("../section/links.zig");
const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const storage = @import("../storage.zig");
const types = @import("../section/types.zig");
const Doc = lw.Doc;

const Base = lw.LinkPath.Base;

const body = types.path;

const vi_lib_prefix = "<vilib>";

fn baseOf(raw: u16) Base {
    return if (raw < @backingInt(Base.other)) @fromBackingInt(raw) else .other;
}

pub fn decode(gpa: std.mem.Allocator, bytes: []const u8, at: u32, texts: *std.ArrayList(lw.DerivedText)) error{OutOfMemory}!Base {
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

pub fn names(doc: *const Doc) error{OutOfMemory}![]lw.LinkName {
    const gpa = doc.gpa;
    const parts = storage.held(doc, lw.LinkPart);
    const all = storage.held(doc, lw.Link);
    const out = try gpa.alloc(lw.LinkName, all.len);
    for (all, out) |link, *o| {
        const name = links.firstName(parts, link) orelse links.Name{ .first = 0, .count = 0 };
        o.* = .{ .texts = .{ .first = .of(name.first), .count = name.count } };
    }
    return out;
}

pub fn build(doc: *const Doc, texts: *std.ArrayList(lw.DerivedText)) error{OutOfMemory}![]lw.LinkPath {
    const gpa = doc.gpa;
    const pool = storage.storedPool(doc);
    const parts = storage.held(doc, lw.LinkPart);
    var out: std.ArrayList(lw.LinkPath) = .empty;
    errdefer out.deinit(gpa);
    for (storage.held(doc, lw.Link), 0..) |link, k| {
        for (link.parts.slice(parts), link.parts.first.index()..) |part, p| {
            if (part.kind != .path) continue;
            const span = part.bytes;
            const first: u32 = @intCast(texts.items.len);
            const base = try decode(gpa, pool[span.at..][0..span.len], span.at, texts);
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
