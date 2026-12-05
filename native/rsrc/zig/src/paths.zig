const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const types = @import("types.zig");
const declared = @import("declared.zig");
const links = @import("links.zig");
const Doc = doc_file.Doc;
const Table = rows.Table;
const gpa = doc_file.gpa;
const none = rows.none;

pub const Base = enum(u32) { absolute, relative, not_a_path, unc, other };

const body = struct {
    const type_at = 0;
    const count_at = 2;
    const components_at = 4;
};

const vi_lib_prefix = "<vilib>";

const tags = struct {
    const conp = rows.fourcc("CONP");
};

fn be16(b: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, b[at..][0..2], .big);
}

fn baseOf(raw: u16) Base {
    return if (raw < @backingInt(Base.other)) @fromBackingInt(raw) else .other;
}

pub fn decode(bytes: []const u8, at: u32, texts: *std.ArrayList(rows.Text)) error{OutOfMemory}!?Base {
    if (bytes.len < body.components_at) return null;
    const count = be16(bytes, body.count_at);
    const mark = texts.items.len;
    var pos: usize = body.components_at;
    for (0..count) |_| {
        if (pos >= bytes.len or pos + 1 + bytes[pos] > bytes.len) {
            texts.shrinkRetainingCapacity(mark);
            return null;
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
    for (all, out, 0..) |link, *o, k| {
        const name = links.firstName(parts, link) orelse links.Name{ .first = 0, .count = 0 };
        o.* = .{ .link = @intCast(k), .texts_first = name.first, .texts_count = name.count };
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
            const base = try decode(pool[span.at..][0..span.len], span.at, texts) orelse Base.other;
            const count: u32 = @as(u32, @intCast(texts.items.len)) - first;
            var in_vi_lib: u32 = 0;
            if (count != 0) {
                const head = texts.items[first].text;
                in_vi_lib = @intFromBool(std.mem.startsWith(u8, pool[head.at..][0..head.len], vi_lib_prefix));
            }
            try out.append(gpa, .{ .link = @intCast(k), .part = @intCast(p), .base = @backingInt(base), .parts_first = first, .parts_count = count, .in_vi_lib = in_vi_lib });
        }
    }
    return out.toOwnedSlice(gpa);
}

fn paneType(doc: *const Doc) ?struct { row: u32, pool: rows.TypePool } {
    const pools = doc.get(.type_pool);
    const words = doc.get(.word);
    for (doc.get(.section)) |s| {
        if (s.tag != tags.conp or s.body_table != Table.type_ref.id()) continue;
        const ref = doc.get(.type_ref)[s.body];
        switch (@as(declared.TypeRefForm, @fromBackingInt(ref.form))) {
            .index => {
                for (pools) |p| {
                    if (p.grammar != @backingInt(types.Grammar.pool)) continue;
                    if (ref.index < 1 or ref.index > p.top_count) return null;
                    return .{ .row = p.types_first + words[p.top_first + ref.index - 1].value, .pool = p };
                }
                return null;
            },
            .pool => {
                if (ref.pool == none) return null;
                const p = pools[ref.pool];
                if (p.top_count == 0) return null;
                return .{ .row = p.types_first + words[p.top_first].value, .pool = p };
            },
            else => return null,
        }
    }
    return null;
}

pub fn paneSlots(doc: *const Doc, controls: []const rows.Control) error{OutOfMemory}![]rows.PaneSlot {
    const all = doc.get(.type);
    const words = doc.get(.word);
    const pane = paneType(doc) orelse return gpa.alloc(rows.PaneSlot, 0);
    if (pane.row >= all.len or all[pane.row].shape != @backingInt(types.Shape.function)) return gpa.alloc(rows.PaneSlot, 0);
    const f = all[pane.row];
    const out = try gpa.alloc(rows.PaneSlot, f.words_count);
    for (out, words[f.words_first..][0..f.words_count], 0..) |*slot, w, i| {
        slot.* = .{ .type = none, .control = none };
        if (w.value < pane.pool.types_count) {
            const row = pane.pool.types_first + w.value;
            if (all[row].code != @backingInt(types.Code.void_type)) slot.type = row;
        }
        for (controls, 0..) |ctl, k| if (ctl.pane_terminal == i) {
            slot.control = @intCast(k);
            break;
        };
    }
    return out;
}
