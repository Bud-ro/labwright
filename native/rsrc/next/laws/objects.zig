//! DRAFT: The laws of the front panel and block diagram heaps of a document.

const std = @import("std");

const internal = @import("labwright_rsrc_next");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

/// DRAFT: Calls those of `visit.object`, `visit.field`, `visit.value`, `visit.record` and `visit.list`
/// that it declares on every part of the heaps of `doc`.
fn walk(doc: *const lw.Doc, visit: anytype) void {
    for ([_]?*const lw.Heap{ doc.front_panel, doc.block_diagram }) |h| {
        if (h) |heap| object(heap.root, visit);
    }
}

fn call(visit: anytype, comptime name: []const u8, part: anytype) void {
    if (@hasDecl(@TypeOf(visit.*), name)) @field(@TypeOf(visit.*), name)(visit, part);
}

fn object(o: *const lw.Object, visit: anytype) void {
    call(visit, "object", o);
    fields(o.rest.items(), visit);
}

fn fields(all: []const lw.Field, visit: anytype) void {
    for (all) |f| {
        call(visit, "field", f);
        value(f.value, visit);
    }
}

fn value(v: lw.Value, visit: anytype) void {
    call(visit, "value", v);
    switch (v.kind) {
        .object => object(v.as.object, visit),
        .record => {
            call(visit, "record", v.as.record);
            fields(v.as.record.rest.items(), visit);
        },
        .list => {
            call(visit, "list", v.as.list);
            for (v.as.list.items.items()) |item| value(item.value, visit);
        },
        .number, .boolean, .bytes, .reference, .typed_number => {},
    }
}

fn undecodedNone(ctx: *Ctx, doc: *const lw.Doc) void {
    var any = false;
    for (doc.undecoded.items()) |r| {
        if (!std.mem.eql(u8, &r.tag, "FPHb") and !std.mem.eql(u8, &r.tag, "BDHb")) continue;
        any = true;
        ctx.fail("{s} {d} is undecoded", .{ &r.tag, r.id });
    }
    if (!any and doc.front_panel == null and doc.block_diagram == null) ctx.skip();
}

const Oids = struct {
    gpa: std.mem.Allocator,
    seen: std.AutoHashMapUnmanaged(u32, *const lw.Object) = .empty,
    duplicates: u32 = 0,

    pub fn object(s: *Oids, o: *const lw.Object) void {
        const slot = s.seen.getOrPut(s.gpa, o.oid) catch law.oom();
        if (slot.found_existing) s.duplicates += 1 else slot.value_ptr.* = o;
    }
};

fn anyHeap(ctx: *Ctx, doc: *const lw.Doc) bool {
    if (doc.front_panel != null or doc.block_diagram != null) return true;
    ctx.skip();
    return false;
}

fn oidsUnique(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyHeap(ctx, doc)) return;
    var oids: Oids = .{ .gpa = ctx.gpa };
    defer oids.seen.deinit(ctx.gpa);
    walk(doc, &oids);
    if (oids.duplicates != 0) ctx.fail("{d} objects share the oid of another", .{oids.duplicates});
}

const References = struct {
    oids: *const Oids,
    ctx: *Ctx,
    null_ones: u32 = 0,

    pub fn value(s: *References, v: lw.Value) void {
        if (v.kind != .reference) return;
        const target = v.as.reference orelse {
            s.null_ones += 1;
            return;
        };
        if (s.oids.seen.get(target.oid) != target) s.ctx.fail("a reference names oid {d}, no object of the document", .{target.oid});
    }
};

fn referencesResolve(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyHeap(ctx, doc)) return;
    var oids: Oids = .{ .gpa = ctx.gpa };
    defer oids.seen.deinit(ctx.gpa);
    walk(doc, &oids);
    var refs: References = .{ .oids = &oids, .ctx = ctx };
    walk(doc, &refs);
}

const Names = struct {
    gpa: std.mem.Allocator,
    unnamed: std.AutoHashMapUnmanaged(u16, void) = .empty,
    classes: bool,

    fn note(s: *Names, code: u16, named: bool) void {
        if (!named) s.unnamed.put(s.gpa, code, {}) catch law.oom();
    }
    pub fn object(s: *Names, o: *const lw.Object) void {
        if (s.classes) return s.note(@backingInt(o.class), std.enums.tagName(lw.catalog.Class, o.class) != null);
        for (o.rest.items()) |f| s.note(@backingInt(f.id), std.enums.tagName(lw.catalog.FieldId, f.id) != null);
    }
};

fn names(ctx: *Ctx, doc: *const lw.Doc, classes: bool) void {
    if (!anyHeap(ctx, doc)) return;
    var n: Names = .{ .gpa = ctx.gpa, .classes = classes };
    defer n.unnamed.deinit(ctx.gpa);
    walk(doc, &n);
    var it = n.unnamed.keyIterator();
    while (it.next()) |code| ctx.fail("{s} 0x{x:0>3} is not named in the catalog", .{ if (classes) "class" else "field", code.* });
}

fn classesNamed(ctx: *Ctx, doc: *const lw.Doc) void {
    names(ctx, doc, true);
}

fn fieldIdsNamed(ctx: *Ctx, doc: *const lw.Doc) void {
    names(ctx, doc, false);
}

const Lists = struct {
    ctx: *Ctx,

    pub fn list(s: *Lists, l: *const lw.List) void {
        var next: u32 = 0;
        for (l.items.items()) |item| {
            if (item.index < next) s.ctx.fail("a list item of index {d} follows one of index {d}", .{ item.index, next - 1 });
            next = item.index + 1;
        }
        if (next > l.len) s.ctx.fail("a list of length {d} holds an item of index {d}", .{ l.len, next - 1 });
    }
};

fn listItemsInRange(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyHeap(ctx, doc)) return;
    var lists: Lists = .{ .ctx = ctx };
    walk(doc, &lists);
}

fn rootsAreRoots(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyHeap(ctx, doc)) return;
    for ([_]?*const lw.Heap{ doc.front_panel, doc.block_diagram }) |h| {
        const heap = h orelse continue;
        if (heap.root.class != .root) ctx.fail("a heap's root is of class 0x{x:0>4}", .{@backingInt(heap.root.class)});
    }
}

pub const laws = [_]law.Spec{
    .{ .name = "heaps_decoded", .statement = "no FPHb or BDHb resource of a document stays undecoded", .check = .{ .document = undecodedNone } },
    .{ .name = "oids_unique", .statement = "no two objects of a document's heaps share an oid", .check = .{ .document = oidsUnique } },
    .{ .name = "references_resolve", .statement = "every reference of a document's heaps that names an object names one of its heaps", .check = .{ .document = referencesResolve } },
    .{ .name = "roots_are_roots", .statement = "the root object of every heap is of class root", .check = .{ .document = rootsAreRoots } },
    .{ .name = "list_items_in_range", .statement = "the items of every list ascend by index and lie below its length", .check = .{ .document = listItemsInRange } },
    .{
        .name = "classes_named",
        .statement = "the class of every object is named in the catalog; a document violates it once per class it has that is not",
        .check = .{ .document = classesNamed },
        .expect = .{ .documents = 9, .violations = 9, .reason = "objects of 215 classes occur, and the catalog names 214: not 0x18a" },
    },
    .{
        .name = "field_ids_named",
        .statement = "the id of every field of an object is named in the catalog; a document violates it once per id it has that is not",
        .check = .{ .document = fieldIdsNamed },
        .expect = .{ .documents = 10067, .violations = 240412, .reason = "objects have fields of 423 ids, and the catalog names 132 of them" },
    },
};
