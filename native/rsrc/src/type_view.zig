const std = @import("std");
const rows = @import("rows.zig");
const types = @import("types.zig");
const doc_file = @import("doc.zig");
const Doc = doc_file.Doc;
const Block = doc_file.Block;
const Code = types.Code;
const Shape = types.Shape;
const Family = @import("api.zig").TypeFamily;
const gpa = doc_file.gpa;
const none = rows.none;

const type_view_tables = [_]rows.Table{ .type_view, .type_member };

pub const Flags = struct {
    pub const error_cluster: u32 = 1 << 0;
};

const error_shape = [_]struct { family: ?Family, code: ?Code }{
    .{ .family = .boolean, .code = null },
    .{ .family = null, .code = .i32 },
    .{ .family = null, .code = .string },
};

pub const Views = struct {
    blocks: [tables.len]?*Block = @splat(null),

    pub const tables = type_view_tables;

    pub fn release(v: *Views) void {
        for (v.blocks) |b| if (b) |x| x.release();
    }
};

pub const Pools = struct {
    pools: []const rows.TypePool,

    fn start(p: Pools, row: u32) ?rows.TypePool {
        for (p.pools) |pool| {
            if (row >= pool.types_first and row - pool.types_first < pool.types_count + pool.nested_count) return pool;
        }
        return null;
    }

    pub fn indexed(p: Pools, row: u32, index: u32) u32 {
        const pool = p.start(row) orelse return none;
        return if (index < pool.types_count) pool.types_first + index else none;
    }
};

pub fn resolve(all: []const rows.Type, row: u32) u32 {
    var at = row;
    var hops: usize = 0;
    while (hops < all.len) : (hops += 1) {
        const t = all[at];
        if (t.shape != @backingInt(Shape.typedef) or t.b >= all.len) return at;
        at = t.b;
    }
    return at;
}

fn matches(all: []const rows.Type, member: u32, want: @TypeOf(error_shape[0])) bool {
    if (member == none) return false;
    const code = all[resolve(all, member)].code;
    if (want.family) |f| return types.familyOf(code) == f;
    return code == @backingInt(want.code.?);
}

fn errorCluster(all: []const rows.Type, row: u32, members: []const rows.TypeMember) bool {
    if (all[row].code != @backingInt(Code.cluster) or members.len != error_shape.len) return false;
    for (members, error_shape) |m, want| if (!matches(all, m.type, want)) return false;
    return true;
}

pub fn build(doc: *const Doc) error{OutOfMemory}!Views {
    const all = doc.get(.type);
    const words = doc.get(.word);
    const pools: Pools = .{ .pools = doc.get(.type_pool) };
    const views = try gpa.alloc(rows.TypeView, all.len);
    var views_owned = true;
    errdefer if (views_owned) gpa.free(views);
    var members: std.ArrayList(rows.TypeMember) = .empty;
    defer members.deinit(gpa);
    for (all, views, 0..) |_, *v, i| {
        const r = resolve(all, @intCast(i));
        const t = all[r];
        const first: u32 = @intCast(members.items.len);
        v.* = .{ .resolved = r, .element = none, .members_first = first, .members_count = 0, .flags = 0 };
        switch (@as(Shape, @fromBackingInt(t.shape))) {
            .array => v.element = pools.indexed(r, t.a),
            .cluster, .function => {
                if (@as(u64, t.words_first) + t.words_count > words.len) continue;
                const flagged = t.shape == @backingInt(Shape.function) and t.c != 0 and t.extra_words_count >= t.words_count and @as(u64, t.extra_words_first) + t.extra_words_count <= words.len;
                for (words[t.words_first..][0..t.words_count], 0..) |w, k| try members.append(gpa, .{ .type = pools.indexed(r, w.value), .flags = if (flagged) words[t.extra_words_first + k].value else 0 });
                v.members_count = t.words_count;
                if (errorCluster(all, r, members.items[first..])) v.flags |= Flags.error_cluster;
            },
            else => {},
        }
    }
    for (pools.pools, 0..) |pool, p| {
        const end = @min(@as(u64, pool.types_first) + pool.types_count + pool.nested_count, views.len);
        if (pool.types_first >= end) continue;
        for (views[pool.types_first..@intCast(end)]) |*v| v.pool = @intCast(p);
    }
    var out: Views = .{};
    errdefer out.release();
    views_owned = false;
    out.blocks[0] = try Block.fromSlice(rows.TypeView, views);
    out.blocks[1] = try Block.fromSlice(rows.TypeMember, try members.toOwnedSlice(gpa));
    return out;
}
