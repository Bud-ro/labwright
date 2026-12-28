//! DRAFT: The heap of a front panel or block diagram resource: a big-endian word that counts the bytes
//! after it, then one node, the root object. A node is a big-endian `Header`, the attributes it says it
//! has (a count, then each a type byte and a value), its content, and, when it opens a scope, the nodes
//! inside up to the node that closes it. `decode` reads the heaps of one document and `encode` writes one.

const std = @import("std");

const assert = @import("../assert.zig").assert;
const catalog = @import("../catalog.zig");
const model = @import("../model/tree.zig");
const text = @import("text.zig");
const CodePage = text.CodePage;
const Field = model.Field;
const Item = model.Item;
const Object = model.Object;
const Slice = @import("../model/slice.zig").Slice;
const Type = @import("../model/types.zig").Type;
const Value = model.Value;

const Header = packed struct(u16) {
    id: u10,
    scope: Scope,
    attributes: bool,
    content: Content,

    const Scope = enum(u2) { open, leaf, close, _ };

    /// DRAFT: what follows the attributes: no bytes, 1 to 4 bytes of a number, or a counted run of bytes
    const Content = enum(u3) { none, one, two, three, four, counted = 6, set = 7, _ };
};

const Attribute = enum(u8) { index = 0xfa, elements = 0xfb, uid = 0xfd, class = 0xfe, _ };

const Tag = enum(u10) { root = 0x18, element = 0x19 };

const length_len = 4;
const wide_escape: i16 = std.math.minInt(i16);
const wide_from = std.math.maxInt(i16);
const counted_u16 = 0xff;
const counted_u32 = 0xfe;
const max_depth = 1024;
const chunk_len = 64 << 10;

/// DRAFT: What the leaves of a field hold and how many bytes its numbers take.
const Decl = struct { holds: catalog.Holds = .number, width: catalog.Width = .fewest };

const object_decls = decls: {
    var all: [1 << @bitSizeOf(u10)]Decl = @splat(.{});
    for (catalog.fields) |f| all[@backingInt(f.id)] = .{ .holds = f.holds, .width = f.width };
    break :decls all;
};

fn recordDecl(class: catalog.Class, id: catalog.FieldId) Decl {
    for (catalog.record_fields) |f| {
        if (f.class == class and f.id == id) return .{ .holds = f.holds, .width = f.width };
    }
    return .{};
}

const rect_len = 8;
const word_len = 4;

fn be(T: type, b: *const [@sizeOf(T)]u8) T {
    return std.mem.readInt(T, b, .big);
}

fn fewest(v: i32) u3 {
    if (v >= std.math.minInt(i8) and v <= std.math.maxInt(i8)) return 1;
    if (v >= std.math.minInt(i16) and v <= std.math.maxInt(i16)) return 2;
    if (v >= std.math.minInt(i24) and v <= std.math.maxInt(i24)) return 3;
    return 4;
}

/// DRAFT: The attributes of a node: those `present` names, with their values.
const Attributes = struct {
    present: Set = .{},
    class: u32 = 0,
    uid: u32 = 0,
    elements: u32 = 0,
    index: u32 = 0,

    const Set = packed struct(u4) { class: bool = false, uid: bool = false, elements: bool = false, index: bool = false };

    fn are(a: Attributes, set: Set) bool {
        return @as(u4, @bitCast(a.present)) == @as(u4, @bitCast(set));
    }
};

const Node = struct { header: Header, attributes: Attributes };

const Undecodable = error{ Undecodable, OutOfMemory };

/// DRAFT: What holds a field, which says what the field holds: an object, a record of a class, or a list
/// whose items take the declaration of the list's field.
const Holder = union(enum) {
    object,
    record: catalog.Class,
    list: Decl,

    fn decl(h: Holder, id: u10) Decl {
        return switch (h) {
            .object => object_decls[id],
            .record => |c| recordDecl(c, @fromBackingInt(@intCast(id))),
            .list => |l| l,
        };
    }
};

const Fixup = struct { value: *Value, oid: u32, heap: usize };

pub const Entry = struct { oid: u32, object: *const Object, heap: usize };

/// DRAFT: Carves the model out of large blocks of the arena, so that each object and run costs no call to it.
const Bump = struct {
    arena: std.mem.Allocator,
    free: []u8 = &.{},

    fn alloc(b: *Bump, T: type, n: usize) error{OutOfMemory}![]T {
        const size = @sizeOf(T) * n;
        var at = std.mem.alignForward(usize, @intFromPtr(b.free.ptr), @alignOf(T)) - @intFromPtr(b.free.ptr);
        if (at + size > b.free.len) {
            b.free = try b.arena.alignedAlloc(u8, .of(T), @max(size, chunk_len));
            at = 0;
        }
        const out: [*]T = @ptrCast(@alignCast(b.free.ptr + at));
        b.free = b.free[at + size ..];
        return out[0..n];
    }

    fn create(b: *Bump, T: type, v: T) error{OutOfMemory}!*T {
        const p = &(try b.alloc(T, 1))[0];
        p.* = v;
        return p;
    }
};

const Decoder = struct {
    arena: std.mem.Allocator,
    bump: Bump,
    body: []const u8,
    at: usize,
    which: usize = 0,
    depth: usize = 0,
    fields: std.ArrayList(Field) = .empty,
    items: std.ArrayList(Item) = .empty,
    /// DRAFT: the oids of the references read whose scope is still open, innermost last
    pending: std.ArrayList(u32) = .empty,
    objects: std.ArrayList(Entry) = .empty,
    fixups: std.ArrayList(Fixup) = .empty,
    /// DRAFT: every text read, still in the document's code page
    texts: std.ArrayList(*Slice(u8)) = .empty,
    /// DRAFT: every number read of a field that names a type
    types: std.ArrayList(*Value) = .empty,
    /// DRAFT: every value read of a field that holds a value of its object's type
    typed: std.ArrayList(Typed) = .empty,
    /// DRAFT: the innermost object being read
    object: ?*const Object = null,

    fn need(d: *Decoder, len: usize) Undecodable![]const u8 {
        if (d.body.len - d.at < len) return error.Undecodable;
        defer d.at += len;
        return d.body[d.at..][0..len];
    }

    fn int(d: *Decoder, T: type) Undecodable!T {
        return std.mem.readInt(T, (try d.need(@sizeOf(T)))[0..@sizeOf(T)], .big);
    }

    fn count(d: *Decoder) Undecodable!u32 {
        return switch (try d.int(u8)) {
            counted_u16 => try d.int(u16),
            counted_u32 => try d.int(u32),
            else => |n| n,
        };
    }

    fn attributeValue(d: *Decoder) Undecodable!u32 {
        const narrow = try d.int(i16);
        if (narrow == wide_escape) return try d.int(u32);
        if (narrow < 0) return error.Undecodable;
        return @intCast(narrow);
    }

    fn node(d: *Decoder) Undecodable!Node {
        const header: Header = @bitCast(try d.int(u16));
        var attributes: Attributes = .{};
        if (header.attributes) {
            for (0..try d.count()) |_| {
                switch (@as(Attribute, @fromBackingInt(@intCast(try d.int(u8))))) {
                    inline .class, .uid, .elements, .index => |t| {
                        if (@field(attributes.present, @tagName(t))) return error.Undecodable;
                        @field(attributes.present, @tagName(t)) = true;
                        @field(attributes, @tagName(t)) = try d.attributeValue();
                    },
                    _ => return error.Undecodable,
                }
            }
        }
        return .{ .header = header, .attributes = attributes };
    }

    fn class(code: u32) Undecodable!catalog.Class {
        return @fromBackingInt(@intCast(std.math.cast(u16, code) orelse return error.Undecodable));
    }

    fn value(d: *Decoder, n: Node, holder: Holder, id: u10) Undecodable!Value {
        const a = n.attributes;
        switch (n.header.scope) {
            .open => {
                if (a.are(.{ .class = true, .uid = true })) {
                    const o = try d.bump.create(Object, .{ .class = try class(a.class), .oid = a.uid, .rest = .empty });
                    try d.objects.append(d.arena, .{ .oid = o.oid, .object = o, .heap = d.which });
                    const outer = d.object;
                    d.object = o;
                    o.rest = .of(try d.scope(n.header.id, .object));
                    d.object = outer;
                    return .{ .kind = .object, .as = .{ .object = o } };
                }
                if (a.are(.{ .class = true })) return .{ .kind = .record, .as = .{ .record = try d.record(n) } };
                if (!a.are(.{ .elements = true })) return error.Undecodable;
                const l = try d.bump.create(model.List, .{ .len = a.elements, .items = .of(try d.list(n.header.id, holder.decl(id))) });
                return .{ .kind = .list, .as = .{ .list = l } };
            },
            .leaf => {
                if (n.header.attributes) {
                    if (!a.are(.{ .uid = true }) or n.header.content != .none) return error.Undecodable;
                    try d.pending.append(d.arena, a.uid);
                    return .{ .kind = .reference, .as = .{ .reference = null } };
                }
                const bytes = switch (n.header.content) {
                    .set => return .{ .kind = .boolean, .as = .{ .boolean = true } },
                    .none => "",
                    .counted => try d.need(try d.count()),
                    .one, .two, .three, .four => try d.need(@backingInt(n.header.content)),
                    _ => return error.Undecodable,
                };
                return d.leaf(bytes, holder.decl(id).holds);
            },
            .close, _ => return error.Undecodable,
        }
    }

    /// DRAFT: The value of a leaf of `bytes` in a field that holds `holds`: a number or bytes when the bytes
    /// do not take the form it declares.
    fn leaf(d: *Decoder, bytes: []const u8, holds: catalog.Holds) Undecodable!Value {
        switch (holds) {
            .number, .type => if (bytes.len >= 1 and bytes.len <= word_len) {
                var v: i32 = if (@as(i8, @bitCast(bytes[0])) < 0) -1 else 0;
                for (bytes) |b| v = v << 8 | b;
                return .{ .kind = .number, .as = .{ .number = v } };
            },
            .boolean => if (bytes.len == 0) return .{ .kind = .boolean, .as = .{ .boolean = false } },
            .bytes => {},
            .typed_least, .typed_flat => return .{ .kind = .typed, .as = .{ .typed = .of(bytes) } },
            .text => return .{ .kind = .text, .as = .{ .text = .of(bytes) } },
            .texts => if (try pascals(d.arena, bytes)) |all| return .{ .kind = .texts, .as = .{ .texts = .of(all) } },
            .rect => if (bytes.len == rect_len) return .{ .kind = .rect, .as = .{ .rect = .{ .top = be(i16, bytes[0..2]), .left = be(i16, bytes[2..4]), .bottom = be(i16, bytes[4..6]), .right = be(i16, bytes[6..8]) } } },
            .point => if (bytes.len == word_len) return .{ .kind = .point, .as = .{ .point = .{ .v = be(i16, bytes[0..2]), .h = be(i16, bytes[2..4]) } } },
            .color => if (bytes.len == word_len) return .{ .kind = .color, .as = .{ .color = be(u32, bytes[0..4]) } },
        }
        return .{ .kind = .bytes, .as = .{ .bytes = .of(bytes) } };
    }

    fn record(d: *Decoder, n: Node) Undecodable!*const model.Record {
        const r = try d.bump.create(model.Record, .{ .class = try class(n.attributes.class), .rest = .empty });
        r.rest = .of(try d.scope(n.header.id, .{ .record = r.class }));
        return r;
    }

    fn enter(d: *Decoder) Undecodable!void {
        d.depth += 1;
        if (d.depth > max_depth) return error.Undecodable;
    }

    fn closes(d: *Decoder, n: Node, id: u10) Undecodable!bool {
        if (n.header.scope != .close) return false;
        if (n.header.id != id or n.header.attributes or n.header.content != .none) return error.Undecodable;
        d.depth -= 1;
        return true;
    }

    fn scope(d: *Decoder, id: u10, holder: Holder) Undecodable![]Field {
        try d.enter();
        const first = d.fields.items.len;
        const mark = d.pending.items.len;
        while (true) {
            const n = try d.node();
            if (try d.closes(n, id)) break;
            const v = try d.value(n, holder, n.header.id);
            try d.fields.append(d.arena, .{ .id = @fromBackingInt(@intCast(n.header.id)), .value = v });
        }
        const own = try d.bump.alloc(Field, d.fields.items.len - first);
        @memcpy(own, d.fields.items[first..]);
        d.fields.shrinkRetainingCapacity(first);
        try d.fix(own, mark, holder);
        return own;
    }

    /// DRAFT: Records where each reference of `own`, a scope just closed, sits, with the oid it names, and
    /// where each text and each number of a field that names a type sits.
    fn fix(d: *Decoder, own: anytype, mark: usize, holder: Holder) Undecodable!void {
        var k = mark;
        for (own) |*f| {
            if (f.value.kind == .text) try d.texts.append(d.arena, &f.value.as.text);
            if (f.value.kind == .texts) {
                for (@constCast(f.value.as.texts.items())) |*t| try d.texts.append(d.arena, t);
            }
            const id: u10 = if (@hasField(@TypeOf(f.*), "id")) @intCast(@backingInt(f.id)) else @backingInt(Tag.element);
            const holds = holder.decl(id).holds;
            if (f.value.kind == .number and holds == .type) try d.types.append(d.arena, &f.value);
            if (f.value.kind == .typed) try d.typed.append(d.arena, .{ .value = &f.value, .owner = d.object.?, .form = holds });
            if (f.value.kind != .reference) continue;
            try d.fixups.append(d.arena, .{ .value = &f.value, .oid = d.pending.items[k], .heap = d.which });
            k += 1;
        }
        assert(k == d.pending.items.len);
        d.pending.shrinkRetainingCapacity(mark);
    }

    fn list(d: *Decoder, id: u10, decl: Decl) Undecodable![]Item {
        try d.enter();
        const first = d.items.items.len;
        const mark = d.pending.items.len;
        var next: u32 = 0;
        while (true) {
            const n = try d.node();
            if (try d.closes(n, id)) break;
            if (n.header.id != @backingInt(Tag.element)) return error.Undecodable;
            var item: Item = undefined;
            if (n.header.scope == .open and n.attributes.are(.{ .class = true, .index = true })) {
                item = .{ .index = n.attributes.index, .value = .{ .kind = .record, .as = .{ .record = try d.record(n) } } };
            } else {
                item = .{ .index = next, .value = try d.value(n, .{ .list = decl }, n.header.id) };
            }
            if (item.index < next) return error.Undecodable;
            next = item.index + 1;
            try d.items.append(d.arena, item);
        }
        const own = try d.bump.alloc(Item, d.items.items.len - first);
        @memcpy(own, d.items.items[first..]);
        d.items.shrinkRetainingCapacity(first);
        try d.fix(own, mark, .{ .list = decl });
        return own;
    }

    fn heap(d: *Decoder, body: []const u8) Undecodable!*const model.Heap {
        d.depth = 0;
        d.fields.clearRetainingCapacity();
        d.items.clearRetainingCapacity();
        d.pending.clearRetainingCapacity();
        d.body = body;
        d.at = 0;
        if (try d.int(u32) != body.len - length_len) return error.Undecodable;
        const n = try d.node();
        if (n.header.id != @backingInt(Tag.root) or n.header.scope != .open) return error.Undecodable;
        const root = try d.value(n, .object, n.header.id);
        if (root.kind != .object or d.at != body.len) return error.Undecodable;
        return d.bump.create(model.Heap, .{ .root = root.as.object });
    }
};

/// DRAFT: Points every reference at the object it names, and makes null every heap that holds a reference
/// to no object of a heap that is not null, until no more change.
fn settle(comptime n: usize, heaps: *[n]?*const model.Heap, fixups: []const Fixup, entries: []const Entry) void {
    var changed = true;
    while (changed) {
        changed = false;
        for (fixups) |f| {
            if (heaps[f.heap] == null) continue;
            if (f.oid == 0) {
                f.value.as.reference = null;
                continue;
            }
            if (find(entries, f.oid)) |target| {
                if (heaps[target.heap] != null) {
                    f.value.as.reference = target.object;
                    continue;
                }
            }
            heaps[f.heap] = null;
            changed = true;
        }
    }
}

fn lessOid(_: void, a: Entry, b: Entry) bool {
    return a.oid < b.oid;
}

pub fn find(entries: []const Entry, oid: u32) ?Entry {
    var lo: usize = 0;
    var hi = entries.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (entries[mid].oid < oid) lo = mid + 1 else hi = mid;
    }
    return if (lo < entries.len and entries[lo].oid == oid) entries[lo] else null;
}

/// DRAFT: The heaps of one document as read from the bodies of its heap resources, their texts still in the
/// document's code page; `check` converts them and keeps the heaps that encode back exactly.
pub fn Read(comptime n: usize) type {
    return struct {
        heaps: [n]?*const model.Heap,
        fixups: []const Fixup,
        entries: []const Entry,
        /// DRAFT: where each text of the heaps sits
        texts: []const *Slice(u8),
        /// DRAFT: where each number of a field that names a type sits
        types: []const *Value,
        /// DRAFT: where each value of a field that holds a value of its object's type sits
        typed: []const Typed,

        /// DRAFT: The heaps, each null where it does not encode back to exactly its body in `page`, or holds a
        /// reference to an object of a heap that is null.
        pub fn check(r: *const @This(), arena: std.mem.Allocator, page: CodePage, heap_types: Slice(*const Type), bodies: [n]?[]const u8) error{OutOfMemory}![n]?*const model.Heap {
            var heaps = r.heaps;
            var failed = false;
            for (&heaps, bodies) |*h, body| {
                const heap = h.* orelse continue;
                var c: Comparer = .{ .gpa = arena, .page = page, .heap_types = heap_types, .body = body.? };
                encodeRoot(&c, heap.root);
                if (c.same and c.at == body.?.len) continue;
                h.* = null;
                failed = true;
            }
            if (failed) settle(n, &heaps, r.fixups, r.entries);
            return heaps;
        }
    };
}

/// DRAFT: Reads the heaps of one document from the bodies of its heap resources, allocated with `arena`. A
/// heap is null where its body is null, does not read, or holds a reference to no object of the document or
/// to one of a heap that is null.
pub fn decode(comptime n: usize, arena: std.mem.Allocator, bodies: [n]?[]const u8) error{OutOfMemory}!Read(n) {
    var heaps: [n]?*const model.Heap = @splat(null);
    var d: Decoder = .{ .arena = arena, .bump = .{ .arena = arena }, .body = &.{}, .at = 0 };
    for (bodies, 0..) |body, k| {
        const b = body orelse continue;
        const objects = d.objects.items.len;
        const fixups = d.fixups.items.len;
        const texts = d.texts.items.len;
        const named = d.types.items.len;
        const typed = d.typed.items.len;
        d.which = k;
        heaps[k] = d.heap(b) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Undecodable => {
                d.objects.shrinkRetainingCapacity(objects);
                d.fixups.shrinkRetainingCapacity(fixups);
                d.texts.shrinkRetainingCapacity(texts);
                d.types.shrinkRetainingCapacity(named);
                d.typed.shrinkRetainingCapacity(typed);
                continue;
            },
        };
    }
    const entries = d.objects.items;
    std.mem.sortUnstable(Entry, entries, {}, lessOid);
    for (entries, 0..) |e, k| {
        if (k != 0 and e.oid == entries[k - 1].oid) return .{ .heaps = @splat(null), .fixups = &.{}, .entries = &.{}, .texts = &.{}, .types = &.{}, .typed = &.{} };
    }
    settle(n, &heaps, d.fixups.items, entries);
    return .{ .heaps = heaps, .fixups = d.fixups.items, .entries = entries, .texts = d.texts.items, .types = d.types.items, .typed = d.typed.items };
}

const Comparer = struct {
    gpa: std.mem.Allocator,
    page: CodePage,
    heap_types: Slice(*const Type),
    owner: ?*const Type = null,
    body: []const u8,
    at: usize = length_len,
    same: bool = true,

    fn refuse(c: *Comparer) void {
        c.same = false;
    }

    fn put(c: *Comparer, bytes: []const u8) void {
        if (!c.same) return;
        if (c.body.len - c.at < bytes.len or !std.mem.eql(u8, c.body[c.at..][0..bytes.len], bytes)) {
            c.same = false;
            return;
        }
        c.at += bytes.len;
    }
};

const Appender = struct {
    gpa: std.mem.Allocator,
    page: CodePage,
    heap_types: Slice(*const Type),
    owner: ?*const Type = null,
    out: std.ArrayList(u8) = .empty,
    failed: bool = false,
    refused: bool = false,

    fn refuse(a: *Appender) void {
        a.refused = true;
    }

    fn put(a: *Appender, bytes: []const u8) void {
        if (a.failed) return;
        a.out.appendSlice(a.gpa, bytes) catch {
            a.failed = true;
        };
    }
};

/// DRAFT: The body of the heap resource of `heap`, its texts in `page`, allocated with `gpa`.
pub fn encode(gpa: std.mem.Allocator, page: CodePage, heap_types: Slice(*const Type), heap: *const model.Heap) error{ OutOfMemory, TooLarge, NotInCodePage }![]u8 {
    var a: Appender = .{ .gpa = gpa, .page = page, .heap_types = heap_types };
    errdefer a.out.deinit(gpa);
    a.put(&@as([length_len]u8, @splat(0)));
    encodeRoot(&a, heap.root);
    if (a.failed) return error.OutOfMemory;
    if (a.refused) return error.NotInCodePage;
    if (a.out.items.len - length_len > std.math.maxInt(u32)) return error.TooLarge;
    std.mem.writeInt(u32, a.out.items[0..length_len], @intCast(a.out.items.len - length_len), .big);
    return a.out.toOwnedSlice(gpa);
}

fn encodeRoot(sink: anytype, root: *const Object) void {
    const v: Value = .{ .kind = .object, .as = .{ .object = root } };
    encodeValue(sink, @backingInt(Tag.root), v, .object, null);
}

fn put(sink: anytype, T: type, v: T) void {
    var b: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &b, v, .big);
    sink.put(&b);
}

fn putHeader(sink: anytype, id: u10, scope: Header.Scope, attributes: bool, content: Header.Content) void {
    put(sink, u16, @bitCast(Header{ .id = id, .scope = scope, .attributes = attributes, .content = content }));
}

fn putAttributes(sink: anytype, attributes: []const struct { Attribute, u32 }) void {
    sink.put(&.{@intCast(attributes.len)});
    for (attributes) |a| {
        sink.put(&.{@backingInt(a[0])});
        if (a[1] < wide_from) {
            put(sink, u16, @intCast(a[1]));
        } else {
            put(sink, i16, wide_escape);
            put(sink, u32, a[1]);
        }
    }
}

fn putCount(sink: anytype, n: usize) void {
    if (n < counted_u32) {
        sink.put(&.{@intCast(n)});
    } else if (n <= std.math.maxInt(u16)) {
        sink.put(&.{counted_u16});
        put(sink, u16, @intCast(n));
    } else {
        sink.put(&.{counted_u32});
        put(sink, u32, @intCast(n));
    }
}

fn putFields(sink: anytype, fields: []const Field, holder: Holder) void {
    for (fields) |f| encodeValue(sink, @intCast(@backingInt(f.id)), f.value, holder, null);
}

fn close(sink: anytype, id: u10) void {
    putHeader(sink, id, .close, false, .none);
}

fn encodeValue(sink: anytype, id: u10, v: Value, holder: Holder, index: ?u32) void {
    switch (v.kind) {
        .object => {
            const o = v.as.object;
            putHeader(sink, id, .open, true, .none);
            putAttributes(sink, &.{ .{ .class, @backingInt(o.class) }, .{ .uid, o.oid } });
            const outer = sink.owner;
            sink.owner = typeOf(o);
            putFields(sink, o.rest.items(), .object);
            sink.owner = outer;
            close(sink, id);
        },
        .record => {
            const r = v.as.record;
            putHeader(sink, id, .open, true, .none);
            if (index) |i| putAttributes(sink, &.{ .{ .class, @backingInt(r.class) }, .{ .index, i } }) else putAttributes(sink, &.{.{ .class, @backingInt(r.class) }});
            putFields(sink, r.rest.items(), .{ .record = r.class });
            close(sink, id);
        },
        .list => {
            const l = v.as.list;
            const decl = holder.decl(id);
            putHeader(sink, id, .open, true, .none);
            putAttributes(sink, &.{.{ .elements, l.len }});
            var next: u32 = 0;
            for (l.items.items()) |item| {
                const jumps = item.index != next;
                assert(!jumps or item.value.kind == .record);
                encodeValue(sink, @backingInt(Tag.element), item.value, .{ .list = decl }, if (jumps) item.index else null);
                next = item.index + 1;
            }
            close(sink, id);
        },
        .reference => {
            putHeader(sink, id, .leaf, true, .none);
            putAttributes(sink, &.{.{ .uid, if (v.as.reference) |o| o.oid else 0 }});
        },
        .boolean, .integer, .single, .double => {
            const holds = holder.decl(id).holds;
            if (holds != .typed_least and holds != .typed_flat) return putHeader(sink, id, .leaf, false, if (v.as.boolean) .set else .none);
            var b: [max_typed]u8 = undefined;
            putLeaf(sink, id, typedBytes(holds, sink.owner.?, v, &b) orelse return sink.refuse());
        },
        .bytes => putLeaf(sink, id, v.as.bytes.items()),
        .typed => putLeaf(sink, id, v.as.typed.items()),
        .text => {
            const stored = text.fromUtf8(sink.gpa, sink.page, v.as.text.items()) catch null orelse return sink.refuse();
            if (holder.decl(id).holds != .typed_flat) return putLeaf(sink, id, stored);
            const flat = sink.gpa.alloc(u8, word_len + stored.len + @intFromBool(stored.len == 0)) catch return sink.refuse();
            defer sink.gpa.free(flat);
            @memset(flat, 0);
            std.mem.writeInt(u32, flat[0..word_len], std.math.cast(u32, stored.len) orelse return sink.refuse(), .big);
            @memcpy(flat[word_len..][0..stored.len], stored);
            putLeaf(sink, id, flat);
        },
        .texts => {
            var all: std.ArrayList(u8) = .empty;
            defer all.deinit(sink.gpa);
            for (v.as.texts.items()) |t| {
                const stored = text.fromUtf8(sink.gpa, sink.page, t.items()) catch null orelse return sink.refuse();
                if (stored.len > std.math.maxInt(u8)) return sink.refuse();
                all.append(sink.gpa, @intCast(stored.len)) catch return sink.refuse();
                all.appendSlice(sink.gpa, stored) catch return sink.refuse();
            }
            putLeaf(sink, id, all.items);
        },
        .rect => {
            var b: [rect_len]u8 = undefined;
            const r = v.as.rect;
            for ([_]i16{ r.top, r.left, r.bottom, r.right }, 0..) |x, k| std.mem.writeInt(i16, b[2 * k ..][0..2], x, .big);
            putLeaf(sink, id, &b);
        },
        .point => {
            var b: [word_len]u8 = undefined;
            std.mem.writeInt(i16, b[0..2], v.as.point.v, .big);
            std.mem.writeInt(i16, b[2..4], v.as.point.h, .big);
            putLeaf(sink, id, &b);
        },
        .color => {
            var b: [word_len]u8 = undefined;
            std.mem.writeInt(u32, &b, v.as.color, .big);
            putLeaf(sink, id, &b);
        },
        .number => putNumber(sink, id, v.as.number, holder.decl(id).width),
        .type => {
            const at = (@intFromPtr(v.as.type) - @intFromPtr(sink.heap_types.ptr)) / @sizeOf(*const Type);
            assert(at < sink.heap_types.len);
            putNumber(sink, id, @intCast(at + 1), holder.decl(id).width);
        },
    }
}

/// DRAFT: The largest oid of `o` and the objects under it.
pub fn maxOid(o: *const Object) u32 {
    var m = o.oid;
    for (o.rest.items()) |f| m = @max(m, maxIn(f.value));
    return m;
}

fn maxIn(v: Value) u32 {
    var m: u32 = 0;
    switch (v.kind) {
        .object => m = maxOid(v.as.object),
        .record => for (v.as.record.rest.items()) |f| {
            m = @max(m, maxIn(f.value));
        },
        .list => for (v.as.list.items.items()) |item| {
            m = @max(m, maxIn(item.value));
        },
        .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .typed, .type, .integer, .single, .double => {},
    }
    return m;
}

/// DRAFT: The Pascal strings that `bytes` holds end to end, allocated with `arena`, or null when they do not.
fn pascals(arena: std.mem.Allocator, bytes: []const u8) error{OutOfMemory}!?[]Slice(u8) {
    var n: usize = 0;
    var at: usize = 0;
    while (at < bytes.len) : (n += 1) at += 1 + @as(usize, bytes[at]);
    if (at != bytes.len) return null;
    const all = try arena.alloc(Slice(u8), n);
    at = 0;
    for (all) |*t| {
        t.* = .of(bytes[at + 1 ..][0..bytes[at]]);
        at += 1 + @as(usize, bytes[at]);
    }
    return all;
}

/// DRAFT: A value of a field that holds a value of its object's type, before it is read against that type.
pub const Typed = struct { value: *Value, owner: *const Object, form: catalog.Holds };

const max_typed = 9;

/// DRAFT: The type of object `o`: what its typeDescIndex names, through the bases of typedefs.
pub fn typeOf(o: *const Object) ?*const Type {
    for (o.rest.items()) |f| {
        if (f.id != .typeDescIndex or f.value.kind != .type) continue;
        var t = f.value.as.type.*;
        while (t.code.shape() == .typedef) t = t.as.typedef.base;
        return t;
    }
    return null;
}

const Width = struct { len: u4, signed: bool };

fn integerWidth(n: catalog.Number) ?Width {
    return switch (n) {
        .i8 => .{ .len = 1, .signed = true },
        .i16 => .{ .len = 2, .signed = true },
        .i32 => .{ .len = 4, .signed = true },
        .i64 => .{ .len = 8, .signed = true },
        .u8 => .{ .len = 1, .signed = false },
        .u16 => .{ .len = 2, .signed = false },
        .u32 => .{ .len = 4, .signed = false },
        .u64 => .{ .len = 8, .signed = false },
        .none, .single, .double, .extended, .complex_single, .complex_double, .complex_extended => null,
    };
}

fn fewestBytes(v: i64) u4 {
    var n: u4 = 1;
    while (n < 8 and (v < -(@as(i64, 1) << (@as(u6, n) * 8 - 1)) or v >= @as(i64, 1) << (@as(u6, n) * 8 - 1))) n += 1;
    return n;
}

/// DRAFT: `stored`, the bytes of a field of `form`, read as a value of type `t`; null when they are not the
/// bytes of a value of `t` in that form.
pub fn typedValue(arena: std.mem.Allocator, page: CodePage, form: catalog.Holds, t: *const Type, stored: []const u8) error{OutOfMemory}!?Value {
    if (form == .typed_flat and t.code == .string) {
        if (stored.len < word_len) return null;
        const chars = if (std.mem.allEqual(u8, stored, 0)) stored[word_len .. stored.len - 1] else stored[word_len..];
        if (be(u32, stored[0..word_len]) != chars.len) return null;
        const utf8 = try text.toUtf8(arena, page, chars) orelse return null;
        return .{ .kind = .text, .as = .{ .text = .of(utf8) } };
    }
    var b = stored;
    if (form == .typed_flat and b.len != 0 and std.mem.allEqual(u8, b, 0)) b = b[0 .. b.len - 1];
    const n = t.code.number();
    const out: Value = if (integerWidth(n)) |w| blk: {
        if (b.len == 0 or b.len > w.len) return null;
        var v: i64 = if (@as(i8, @bitCast(b[0])) < 0) -1 else 0;
        for (b) |x| v = v << 8 | x;
        if (!w.signed and w.len < 8) v &= (@as(i64, 1) << (@as(u6, w.len) * 8)) - 1;
        break :blk .{ .kind = .integer, .as = .{ .integer = v } };
    } else switch (n) {
        .single => if (b.len == 4) .{ .kind = .single, .as = .{ .single = @bitCast(std.mem.readInt(u32, b[0..4], .big)) } } else return null,
        .double => if (b.len == 8) .{ .kind = .double, .as = .{ .double = @bitCast(std.mem.readInt(u64, b[0..8], .big)) } } else return null,
        else => if (t.code == .boolean and b.len == 1) .{ .kind = .boolean, .as = .{ .boolean = b[0] != 0 } } else return null,
    };
    var again: [max_typed]u8 = undefined;
    const back = typedBytes(form, t, out, &again) orelse return null;
    return if (std.mem.eql(u8, back, stored)) out else null;
}

/// DRAFT: The bytes of `v`, a value of type `t`, in a field of `form`, written to `buf`; null when `v` is not
/// a value `t` holds.
fn typedBytes(form: catalog.Holds, t: *const Type, v: Value, buf: *[max_typed]u8) ?[]const u8 {
    const flat = form == .typed_flat;
    var len: usize = 0;
    switch (v.kind) {
        .integer => {
            const w = integerWidth(t.code.number()) orelse return null;
            const bits: u7 = @as(u7, w.len) * 8;
            var x = v.as.integer;
            if (bits < 64) {
                const shift: u6 = @intCast(64 - bits);
                x = (x << shift) >> shift;
            }
            len = if (flat) w.len else fewestBytes(x);
            var all: [8]u8 = undefined;
            std.mem.writeInt(i64, &all, x, .big);
            @memcpy(buf[0..len], all[8 - len ..]);
        },
        .single => {
            if (t.code.number() != .single) return null;
            std.mem.writeInt(u32, buf[0..4], @bitCast(v.as.single), .big);
            len = 4;
        },
        .double => {
            if (t.code.number() != .double) return null;
            std.mem.writeInt(u64, buf[0..8], @bitCast(v.as.double), .big);
            len = 8;
        },
        .boolean => {
            if (!flat or t.code != .boolean) return null;
            buf[0] = @intFromBool(v.as.boolean);
            len = 1;
        },
        .number, .bytes, .text, .texts, .rect, .point, .color, .object, .record, .list, .reference, .typed, .type => return null,
    }
    if (flat and std.mem.allEqual(u8, buf[0..len], 0)) {
        buf[len] = 0;
        len += 1;
    }
    return buf[0..len];
}

fn putNumber(sink: anytype, id: u10, number: i32, width: catalog.Width) void {
    const len: u3 = switch (width) {
        .fewest => fewest(number),
        .four => 4,
        .two => 2,
    };
    var b: [word_len]u8 = undefined;
    std.mem.writeInt(i32, &b, number, .big);
    putLeaf(sink, id, b[word_len - @as(usize, len) ..]);
}

/// DRAFT: A leaf of `bytes`: no content when empty, the bytes after the header when they fit in four, else
/// a counted run.
fn putLeaf(sink: anytype, id: u10, bytes: []const u8) void {
    if (bytes.len > word_len) {
        putHeader(sink, id, .leaf, false, .counted);
        putCount(sink, bytes.len);
    } else {
        putHeader(sink, id, .leaf, false, @fromBackingInt(@intCast(bytes.len)));
    }
    sink.put(bytes);
}

const example = "\x00\x00\x00\x49" ++
    "\x10\x18\x02\xfe\x00\x7e\xfd\x00\x01" ++
    "\x84\x28\x00\x00\x00\x0c" ++
    "\xc4\x2d\x08abcdefgh" ++
    "\x10\x55\x01\xfb\x00\x03" ++
    "\x10\x19\x02\xfe\x00\x0a\xfd\x00\x02" ++ "\x15\xcf\x01\xfd\x00\x01" ++ "\x08\x19" ++
    "\x10\x19\x02\xfe\x01\x90\xfa\x00\x02" ++ "\xe4\x33" ++ "\x08\x19" ++
    "\x08\x55" ++
    "\x46\x6c\xff\xff" ++
    "\x24\x90\xff" ++
    "\x08\x18";

test decode {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const heap = (try (try decode(1, arena.allocator(), .{example})).check(arena.allocator(), .windows_1252, .empty, .{example}))[0].?;

    const root = heap.root;
    try std.testing.expectEqual(catalog.Class.root, root.class);
    const fields = root.rest.items();
    try std.testing.expectEqual(5, fields.len);
    try std.testing.expectEqual(12, fields[0].value.as.color);
    try std.testing.expectEqual(model.Rect{ .top = 0x6162, .left = 0x6364, .bottom = 0x6566, .right = 0x6768 }, fields[1].value.as.rect);
    const items = fields[2].value.as.list.items.items();
    try std.testing.expectEqual(3, fields[2].value.as.list.len);
    try std.testing.expectEqual(root, items[0].value.as.object.rest.items()[0].value.as.reference.?);
    try std.testing.expectEqual(2, items[1].index);
    try std.testing.expect(items[1].value.as.record.rest.items()[0].value.as.boolean);
    try std.testing.expectEqualSlices(u8, "\xff\xff", fields[3].value.as.typed.items());
    try std.testing.expectEqual(-1, fields[4].value.as.number);
    try std.testing.expectEqual(null, (try decode(1, arena.allocator(), .{example[0 .. example.len - 2]})).heaps[0]);
}

test encode {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const heap = (try decode(1, arena.allocator(), .{example})).heaps[0].?;

    const body = try encode(arena.allocator(), .windows_1252, .empty, heap);

    try std.testing.expectEqualSlices(u8, example, body);
}
