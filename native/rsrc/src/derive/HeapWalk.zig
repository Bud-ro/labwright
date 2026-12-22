//! DRAFT: Walks the records of the heaps in order, keeping the scopes that object and list records open. A
//! scope ends at its record's `end`; the owner of a record is the nearest enclosing object; objects are
//! numbered in record order, continuing from one heap to the next.

const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const storage = @import("../storage.zig");
const gpa = storage.gpa;
const Record = lw.heaps.Record;

const HeapWalk = @This();

records: []const Record,
open: std.ArrayList(Scope) = .empty,
at: u32 = 0,
last: u32 = 0,
next_object: u32 = 0,

/// DRAFT: A scope an object or list record opens until record `end`, with the object it opens and its owner.
pub const Scope = struct { end: u32, object: ?u32, owner: ?u32, id: u16, closed: bool };

/// DRAFT: A record with what encloses it: `owner` the nearest enclosing object, `object` the number of the
/// object it opens, and `list` the id of the enclosing scope when that scope is a list.
pub const Item = struct { index: u32, rec: Record, owner: ?u32, object: ?u32 = null, list: ?u16 };

/// DRAFT: What `next` yields: a record, or a scope that has ended, which lay at `open.items.len` in the
/// stack of open scopes, innermost last.
pub const Step = union(enum) { record: Item, close: Scope };

pub fn deinit(w: *HeapWalk) void {
    w.open.deinit(gpa);
}

/// DRAFT: Starts on the `count` records of a heap from record `first`; object numbering continues.
pub fn heap(w: *HeapWalk, first: u32, count: u32) void {
    w.open.clearRetainingCapacity();
    w.at = first;
    w.last = first + count;
}

pub inline fn next(w: *HeapWalk) error{OutOfMemory}!?Step {
    if (w.open.getLastOrNull()) |top| if (top.end <= w.at) {
        _ = w.open.pop();
        return .{ .close = top };
    };
    if (w.at >= w.last) return null;
    const rec = w.records[w.at];
    const top = w.open.getLastOrNull();
    var item: Item = .{ .index = w.at, .rec = rec, .owner = if (top) |t| t.owner else null, .list = if (top) |t| (if (t.object == null) t.id else null) else null };
    w.at += 1;
    if (rec.shape == .object) {
        item.object = w.next_object;
        w.next_object += 1;
    }
    if (rec.shape == .object or rec.shape == .list) {
        try w.open.append(gpa, .{ .end = rec.end, .object = item.object, .owner = item.object orelse item.owner, .id = rec.id, .closed = !rec.flags.unclosed });
    }
    return .{ .record = item };
}
