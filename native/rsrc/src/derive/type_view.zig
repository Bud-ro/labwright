//! DRAFT: Builds `type_view` and `type_member`: what each type comes to once typedefs are followed, its
//! element or its members, the pool it lies in, and whether it is an error cluster.

const api = @import("../api.zig");
const doc_file = @import("../doc.zig");
const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const types = @import("../section/types.zig");
const Doc = doc_file.Doc;
const Block = doc_file.Block;
const Code = types.Code;
const Family = lw.catalog.TypeCode.Family;
const gpa = doc_file.gpa;
const none = api.none;

const error_shape = [_]struct { family: ?Family, code: ?Code }{
    .{ .family = .boolean, .code = null },
    .{ .family = null, .code = .i32 },
    .{ .family = null, .code = .string },
};

const Views = doc_file.Group(.type_views);

pub const Pools = struct {
    pools: []const lw.types.Pool,

    fn start(p: Pools, row: u32) ?lw.types.Pool {
        for (p.pools) |pool| {
            const first = pool.types.first.index();
            if (row >= first and row - first < pool.types.count + pool.nested_count) return pool;
        }
        return null;
    }

    pub fn indexed(p: Pools, row: u32, index: u32) u32 {
        const pool = p.start(row) orelse return none;
        return if (index < pool.types.count) pool.types.first.index() + index else none;
    }
};

pub fn resolve(all: []const lw.types.Type, row: u32) u32 {
    var at = row;
    var hops: usize = 0;
    while (hops < all.len) : (hops += 1) {
        const t = all[at];
        if (t.shape != .typedef or t.b >= all.len) return at;
        at = t.b;
    }
    return at;
}

fn matches(all: []const lw.types.Type, member: lw.Optional(lw.Ref(.type)), want: @TypeOf(error_shape[0])) bool {
    const m = member.index() orelse return false;
    const code = types.codeOf(all[resolve(all, m)].code);
    if (want.family) |f| return types.familyOf(code) == f;
    return code == want.code.?;
}

fn errorCluster(all: []const lw.types.Type, row: u32, members: []const lw.types.Member) bool {
    if (types.codeOf(all[row].code) != .cluster or members.len != error_shape.len) return false;
    for (members, error_shape) |m, want| if (!matches(all, m.type, want)) return false;
    return true;
}

pub fn build(doc: *const Doc) error{OutOfMemory}!Views {
    const all = doc.held(.type);
    const words = doc.held(.word);
    const pools: Pools = .{ .pools = doc.held(.type_pool) };
    const views = try gpa.alloc(lw.types.View, all.len);
    var views_owned = true;
    errdefer if (views_owned) gpa.free(views);
    var members: std.ArrayList(lw.types.Member) = .empty;
    defer members.deinit(gpa);
    for (all, views, 0..) |_, *v, i| {
        const r = resolve(all, @intCast(i));
        const t = all[r];
        const first: u32 = @intCast(members.items.len);
        v.* = .{ .resolved = .of(r), .element = .none, .members = .{ .first = .of(first), .count = 0 }, .flags = .{}, .pool = .none };
        switch (t.shape) {
            .array => v.element = .of(pools.indexed(r, t.a)),
            .cluster, .function => {
                const member_words = t.words.get(words) orelse continue;
                const extra = t.extra_words.get(words);
                const flagged = t.shape == .function and t.c != 0 and t.extra_words.count >= t.words.count and extra != null;
                for (member_words, 0..) |w, k| try members.append(gpa, .{ .type = .of(pools.indexed(r, w.value)), .flags = @bitCast(if (flagged) extra.?[k].value else 0) });
                v.members.count = t.words.count;
                if (errorCluster(all, r, members.items[first..])) v.flags.error_cluster = true;
            },
            else => {},
        }
    }
    for (pools.pools, 0..) |pool, p| {
        const types_first = pool.types.first.index();
        const end = @min(@as(u64, types_first) + pool.types.count + pool.nested_count, views.len);
        if (types_first >= end) continue;
        for (views[types_first..@intCast(end)]) |*v| v.pool = .of(p);
    }
    var out: Views = .{};
    errdefer out.release();
    views_owned = false;
    out.put(.type_view, try Block.fromSlice(lw.types.View, views));
    out.put(.type_member, try Block.fromSlice(lw.types.Member, try members.toOwnedSlice(gpa)));
    return out;
}
