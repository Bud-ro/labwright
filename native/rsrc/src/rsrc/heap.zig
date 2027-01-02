//! DRAFT: The heap of a front panel or block diagram resource: a big-endian word that counts the bytes
//! after it, then one node, the root object. A node is a big-endian `Header`, the attributes it says it
//! has (a count, then each a type byte and a value), its content, and, when it opens a scope, the nodes
//! inside up to the node that closes it. In the split form the nodes are followed by a table of big-endian
//! half-words and a word that counts its bytes: in the order of the nodes, what each uid differs by from one past
//! the last of its run, where the node stores it apart, and the top, left, height and width of each rect, which
//! its node holds no bytes of. `decode` reads the heaps of one document and `encode` writes one.

const std = @import("std");

const assert = @import("../assert.zig").assert;
const catalog = @import("../catalog.zig");
const codec = @import("codec.zig");
const links = @import("links.zig");
const model = @import("../model/tree.zig");
const text = @import("text.zig");
const CodePage = text.CodePage;
const Data = types.Data;
const DataSpace = types.DataSpace;
const Field = model.Field;
const Item = model.Value.List.Item;
const Object = model.Object;
const Bytes = @import("../model/slice.zig").Bytes;
const Slice = @import("../model/slice.zig").Slice;
const Type = types.Type;
const types = @import("../model/types.zig");
const Value = model.Value;
const eql = @import("../model/eql.zig").eql;
const flat = @import("flat.zig");
const Form = @import("../model/document.zig").Vi.HeapForm;
const Path = @import("../model/links.zig").Path;
const Route = @import("../model/geometry.zig").Route;
const route = @import("route.zig");
const Saved = @import("../model/versions.zig").Saved;
const Version = @import("../model/versions.zig").Version;

pub const Header = packed struct(u16) {
    id: u10,
    scope: Scope,
    attributes: bool,
    content: Content,

    const Scope = enum(u2) { open, leaf, close, _ };

    /// DRAFT: what follows the attributes: no bytes, 1 to 4 bytes of a number, or a counted run of bytes
    const Content = enum(u3) { none, one, two, three, four, counted = 6, set = 7, _ };
};

/// DRAFT: The type byte of an attribute. In the split form `uid` stores no value: the table holds what its uid differs
/// by, and `next_uid` stands for the uid one past the last.
const Attribute = enum(u8) { next_uid = 0xf8, index = 0xfa, elements = 0xfb, uid = 0xfd, class = 0xfe, _ };

/// DRAFT: Of a heap in the split form, the uids of objects, and those references name, each a run of its own: a uid is
/// one past the last of its run, plus what the table holds for it.
const Run = enum(u1) { object, reference };

const Tag = enum(u10) { root = 0x18, element = 0x19 };

const length_len = 4;
const wide_escape: i16 = std.math.minInt(i16);
const wide_from = std.math.maxInt(i16);
const counted_u16 = 0xff;
const counted_u32 = 0xfe;
const max_depth = 1024;
const chunk_len = 8 << 10;

/// DRAFT: What the leaves of a field hold and how many bytes its numbers take.
const Decl = struct { holds: catalog.Field.Holds = .number, width: catalog.Field.Width = .fewest };

const object_decls = decls: {
    var all: [1 << @bitSizeOf(u10)]Decl = @splat(.{});
    for (catalog.fields) |f| all[@backingInt(f.id)] = .{ .holds = f.holds, .width = f.width };
    break :decls all;
};

fn recordDecl(class: Object.Class, id: catalog.FieldId) Decl {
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
    record: Object.Class,
    list: Decl,

    fn decl(h: Holder, id: u10) Decl {
        return switch (h) {
            .object => object_decls[id],
            .record => |c| recordDecl(c, @fromBackingInt(@intCast(id))),
            .list => |l| l,
        };
    }
};

const Fixup = struct { slot: *?*const Object, oid: u32, heap: usize };

pub const Entry = struct { oid: u32, object: *Object, heap: usize };

/// DRAFT: Carves the model out of large blocks of the arena, so that each object and run costs no call to it.
const Bump = struct {
    arena: std.mem.Allocator,
    /// DRAFT: the block carved last
    block: []u8 = &.{},
    free: []u8 = &.{},

    pub fn alloc(b: *Bump, T: type, n: usize) error{OutOfMemory}![]T {
        const size = @sizeOf(T) * n;
        var at = std.mem.alignForward(usize, @intFromPtr(b.free.ptr), @alignOf(T)) - @intFromPtr(b.free.ptr);
        if (at + size > b.free.len) {
            b.block = try b.arena.alignedAlloc(u8, .of(T), @max(size, chunk_len));
            b.free = b.block;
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

    /// DRAFT: Where the bump stands, which `rewind` returns it to.
    const Mark = struct { block: [*]u8, free: []u8 };

    fn mark(b: *const Bump) Mark {
        return .{ .block = b.block.ptr, .free = b.free };
    }

    /// DRAFT: Gives back what was carved since `m`: of a block carved since, all of it.
    fn rewind(b: *Bump, m: Mark) void {
        b.free = if (b.block.ptr == m.block) m.free else b.block;
    }

    /// DRAFT: Gives the arena back what is left free of the last block, where nothing was allocated after it.
    fn release(b: *Bump) void {
        if (b.arena.resize(b.block, b.block.len - b.free.len)) b.free = &.{};
    }
};

const Decoder = struct {
    /// DRAFT: allocates the lists the decoder works with, which `Read` hands on
    gpa: std.mem.Allocator,
    /// DRAFT: carves the model out of the arena
    bump: Bump,
    /// DRAFT: carves, in `scratch`, what a value is built of that a member of its object takes a copy of
    work: Bump,
    /// DRAFT: whether the value being read is one a member of its object takes a copy of, built in `work`
    transient: bool = false,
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
    /// DRAFT: what the document was saved as, which says which fields LabVIEW writes whatever their value
    saved: Saved,
    /// DRAFT: the document's heap types, which the fields that name a type name by place
    run: Slice(*const Type),
    /// DRAFT: every value read of a field that holds a value of its object's type
    typed: std.ArrayList(Typed) = .empty,
    /// DRAFT: the innermost object being read
    object: ?*Object = null,
    /// DRAFT: the field of `object` being read
    held_in: catalog.FieldId = .heap_root,
    form: Form,
    /// DRAFT: of a heap in the split form, the half-words after its nodes
    table: []const u8 = &.{},
    cursor: Cursor = .{},

    /// DRAFT: Where a heap in the split form is read up to in its table, and the last uid of each run.
    const Cursor = struct { at: usize = 0, last: [2]u32 = .{ 0, 0 } };

    fn half(d: *Decoder) Undecodable!i16 {
        if (d.table.len - d.cursor.at < 2) return error.Undecodable;
        defer d.cursor.at += 2;
        return be(i16, d.table[d.cursor.at..][0..2]);
    }

    /// DRAFT: The next uid of `run`, by `stored` what the table holds for it, else by one past the last.
    fn splitUid(d: *Decoder, run: Run, stored: bool) Undecodable!u32 {
        const delta: i64 = if (stored) try d.half() else 0;
        const uid = std.math.cast(u32, @as(i64, d.cursor.last[@backingInt(run)]) + 1 + delta) orelse return error.Undecodable;
        d.cursor.last[@backingInt(run)] = uid;
        return uid;
    }

    fn box(d: *Decoder) *Bump {
        return if (d.transient) &d.work else &d.bump;
    }

    /// DRAFT: Moves the entry of `d.texts` that names `old`, searching back from the last, to name `new`.
    fn repoint(d: *Decoder, old: *const Slice(u8), new: *Slice(u8)) void {
        var k = d.texts.items.len;
        while (k > 0) {
            k -= 1;
            if (d.texts.items[k] != old) continue;
            d.texts.items[k] = new;
            return;
        }
        assert(false);
    }

    fn repointReference(d: *Decoder, old: *const ?*const Object, new: *?*const Object) void {
        var k = d.fixups.items.len;
        while (k > 0) {
            k -= 1;
            if (d.fixups.items[k].slot != old) continue;
            d.fixups.items[k].slot = new;
            return;
        }
        assert(false);
    }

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
                        @field(attributes, @tagName(t)) = switch (d.form) {
                            .whole => try d.attributeValue(),
                            .split => switch (t) {
                                .uid => try d.splitUid(try runOf(header), true),
                                .index => return error.Undecodable,
                                else => try d.attributeValue(),
                            },
                        };
                    },
                    .next_uid => {
                        if (d.form != .split or attributes.present.uid) return error.Undecodable;
                        attributes.present.uid = true;
                        attributes.uid = try d.splitUid(try runOf(header), false);
                    },
                    _ => return error.Undecodable,
                }
            }
        }
        return .{ .header = header, .attributes = attributes };
    }

    fn runOf(header: Header) Undecodable!Run {
        return switch (header.scope) {
            .open => .object,
            .leaf => .reference,
            .close, _ => error.Undecodable,
        };
    }

    fn class(code: u32) Undecodable!Object.Class {
        return @fromBackingInt(@intCast(std.math.cast(u16, code) orelse return error.Undecodable));
    }

    fn value(d: *Decoder, n: Node, holder: Holder, id: u10) Undecodable!Value {
        const a = n.attributes;
        switch (n.header.scope) {
            .open => {
                if (a.are(.{ .class = true, .uid = true })) {
                    const c = try class(a.class);
                    const o = try blank(&d.bump, c, a.uid, d.object, d.held_in);
                    try d.objects.append(d.gpa, .{ .oid = o.oid, .object = o, .heap = d.which });
                    const outer = d.object;
                    d.object = o;
                    o.rest = .of(try d.scope(n.header.id, .object, o));
                    d.object = outer;
                    return .{ .kind = .object, .as = .{ .object = o } };
                }
                if (a.are(.{ .class = true })) return .{ .kind = .record, .as = .{ .record = try d.record(n) } };
                if (!a.are(.{ .elements = true })) return error.Undecodable;
                const l = try d.box().create(model.Value.List, .{ .len = a.elements, .items = .of(try d.list(n.header.id, holder.decl(id))) });
                return .{ .kind = .list, .as = .{ .list = l } };
            },
            .leaf => {
                if (n.header.attributes) {
                    if (!a.are(.{ .uid = true }) or n.header.content != .none) return error.Undecodable;
                    try d.pending.append(d.gpa, a.uid);
                    return .{ .kind = .reference, .as = .{ .reference = null } };
                }
                if (d.form == .split and holder.decl(id).holds == .rect) {
                    if (n.header.content != .none) return error.Undecodable;
                    return .{ .kind = .rect, .as = .{ .rect = try d.tableRect() } };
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
    fn leaf(d: *Decoder, bytes: []const u8, holds: catalog.Field.Holds) Undecodable!Value {
        switch (holds) {
            .number, .type => if (bytes.len >= 1 and bytes.len <= word_len) {
                var v: i32 = if (@as(i8, @bitCast(bytes[0])) < 0) -1 else 0;
                for (bytes) |b| v = v << 8 | b;
                if (holds == .type and v >= 1 and v <= d.run.len) return .{ .kind = .type, .as = .{ .type = &d.run.ptr[@intCast(v - 1)] } };
                return .{ .kind = .number, .as = .{ .number = v } };
            },
            .boolean => if (bytes.len == 0) return .{ .kind = .boolean, .as = .{ .boolean = false } },
            .bytes => {},
            .typed_least, .typed_flat => {
                const data = try d.box().create(Data, .{ .kind = .typed, .as = .{ .typed = .of(bytes) } });
                try d.typed.append(d.gpa, .{ .data = data, .owner = d.object.?, .form = holds });
                return .{ .kind = .data, .as = .{ .data = data } };
            },
            .text => return .{ .kind = .text, .as = .{ .text = .of(bytes) } },
            .texts => if (try pascals(d.box(), bytes)) |all| return .{ .kind = .texts, .as = .{ .texts = .of(all) } },
            .rect => if (bytes.len == rect_len) return .{ .kind = .rect, .as = .{ .rect = .{ .top = be(i16, bytes[0..2]), .left = be(i16, bytes[2..4]), .bottom = be(i16, bytes[4..6]), .right = be(i16, bytes[6..8]) } } },
            .point => if (bytes.len == word_len) return .{ .kind = .point, .as = .{ .point = .{ .v = be(i16, bytes[0..2]), .h = be(i16, bytes[2..4]) } } },
            .color => if (bytes.len == word_len) {
                if (model.Color.of(be(u32, bytes[0..4]))) |c| return .{ .kind = .color, .as = .{ .color = c } };
            },
        }
        if (d.transient) return .{ .kind = .bytes, .as = .{ .bytes = .of(bytes) } };
        const own = try d.bump.alloc(u8, bytes.len);
        @memcpy(own, bytes);
        return .{ .kind = .bytes, .as = .{ .bytes = .of(own) } };
    }

    /// DRAFT: A rect of the table, which holds its top, left, height and width.
    fn tableRect(d: *Decoder) Undecodable!model.Rect {
        const top = try d.half();
        const left = try d.half();
        return .{ .top = top, .left = left, .bottom = top +% try d.half(), .right = left +% try d.half() };
    }

    fn record(d: *Decoder, n: Node) Undecodable!*const model.Record {
        const r = try d.box().create(model.Record, .{ .class = try class(n.attributes.class), .rest = .empty });
        r.rest = .of(try d.scope(n.header.id, .{ .record = r.class }, null));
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

    /// DRAFT: The fields of a scope up to the node that closes it; of an object `o`, those its members do
    /// not take.
    fn scope(d: *Decoder, id: u10, holder: Holder, o: ?*Object) Undecodable![]Field {
        try d.enter();
        const first = d.fields.items.len;
        const mark = d.pending.items.len;
        const outer = d.held_in;
        defer d.held_in = outer;
        var taken: u64 = 0;
        while (true) {
            const start = d.at;
            const n = try d.node();
            if (try d.closes(n, id)) break;
            if (o != null) d.held_in = @fromBackingInt(n.header.id);
            const v = if (o) |object| try d.field(object, n, start, &taken) orelse continue else try d.value(n, holder, n.header.id);
            try d.fields.append(d.gpa, .{ .id = @fromBackingInt(@intCast(n.header.id)), .value = v });
        }
        const own = try (if (o != null) &d.bump else d.box()).alloc(Field, d.fields.items.len - first);
        @memcpy(own, d.fields.items[first..]);
        d.fields.shrinkRetainingCapacity(first);
        try d.fix(own, mark);
        return own;
    }

    /// DRAFT: The value of field `n` of `o`, whose node starts at `start`, or null where a member of `o` takes it.
    /// A value a member would take a copy of is built in `work`; where the member does not take it after all, it is
    /// read again from `start`, built where the document holds it.
    fn field(d: *Decoder, o: *Object, n: Node, start: usize, taken: *u64) Undecodable!?Value {
        const outer = d.transient;
        defer d.transient = outer;
        const place = places[@backingInt(o.kind)][n.header.id];
        d.transient = false;
        if (place == no_member) return try d.value(n, .object, n.header.id);
        d.transient = copies[@backingInt(o.kind)][place] and taken.* & @as(u64, 1) << @intCast(place) == 0 and !dataSpaceHeld(o.class, @fromBackingInt(n.header.id), d.saved.version);
        const marks: [5]usize = .{ d.pending.items.len, d.objects.items.len, d.fixups.items.len, d.texts.items.len, d.typed.items.len };
        const cursor = d.cursor;
        const work = d.work.mark();
        const v = try d.value(n, .object, n.header.id);
        if (try lift(d, o, place, v, taken)) {
            d.work.rewind(work);
            return null;
        }
        if (!d.transient) return v;
        d.work.rewind(work);
        d.pending.shrinkRetainingCapacity(marks[0]);
        d.objects.shrinkRetainingCapacity(marks[1]);
        d.fixups.shrinkRetainingCapacity(marks[2]);
        d.texts.shrinkRetainingCapacity(marks[3]);
        d.typed.shrinkRetainingCapacity(marks[4]);
        d.cursor = cursor;
        d.at = start;
        d.transient = false;
        return try d.value(try d.node(), .object, n.header.id);
    }

    /// DRAFT: Records where each reference of `own`, a scope just closed, sits, with the oid it names, and
    /// where each text sits.
    fn fix(d: *Decoder, own: anytype, mark: usize) Undecodable!void {
        var k = mark;
        for (own) |*f| {
            if (f.value.kind == .text) try d.texts.append(d.gpa, &f.value.as.text);
            if (f.value.kind == .texts) {
                for (@constCast(f.value.as.texts.items())) |*t| try d.texts.append(d.gpa, t);
            }
            if (f.value.kind != .reference) continue;
            try d.fixups.append(d.gpa, .{ .slot = &f.value.as.reference, .oid = d.pending.items[k], .heap = d.which });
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
            try d.items.append(d.gpa, item);
        }
        const own = try d.box().alloc(Item, d.items.items.len - first);
        @memcpy(own, d.items.items[first..]);
        d.items.shrinkRetainingCapacity(first);
        try d.fix(own, mark);
        return own;
    }

    fn heap(d: *Decoder, body: []const u8) Undecodable!*const Object {
        d.depth = 0;
        d.fields.clearRetainingCapacity();
        d.items.clearRetainingCapacity();
        d.pending.clearRetainingCapacity();
        d.body = body;
        d.at = 0;
        d.cursor = .{};
        d.table = &.{};
        d.held_in = .heap_root;
        if (try d.int(u32) != body.len - length_len) return error.Undecodable;
        if (d.form == .split) {
            if (body.len < 2 * length_len) return error.Undecodable;
            const len = be(u32, body[body.len - length_len ..][0..length_len]);
            if (len % 2 != 0 or len > body.len - 2 * length_len) return error.Undecodable;
            const end = body.len - length_len - len;
            d.table = body[end .. body.len - length_len];
            d.body = body[0..end];
        }
        const n = try d.node();
        if (n.header.id != @backingInt(Tag.root) or n.header.scope != .open) return error.Undecodable;
        const root = try d.value(n, .object, n.header.id);
        if (root.kind != .object or d.at != d.body.len or d.cursor.at != d.table.len) return error.Undecodable;
        return root.as.object;
    }
};

/// DRAFT: A member of an object that holds a field: the field, the member's type, where it sits in the
/// object, or in the struct of its kind when `in_kind`, and its default.
const Member = struct { id: catalog.FieldId, T: type, in_kind: bool, at: usize, default: *const anyopaque };

fn membersIn(S: type, in_kind: bool, base: usize, before: []const Member) []const Member {
    @setEvalBranchQuota(1 << 16);
    var all = before;
    const info = @typeInfo(S).@"struct";
    for (info.field_names, info.field_types, info.field_attrs) |name, T, attrs| {
        if (model.isComputed(S, name)) continue;
        if (model.isBase(T)) {
            all = membersIn(T, in_kind, base + @offsetOf(S, name), all);
        } else if (@hasField(catalog.FieldId, name)) {
            all = all ++ .{Member{ .id = @field(catalog.FieldId, name), .T = T, .in_kind = in_kind, .at = base + @offsetOf(S, name), .default = attrs.default_value_ptr.? }};
        }
    }
    return all;
}

/// DRAFT: The struct that holds the members of an object of `kind` beyond those of every object.
fn KindOf(comptime kind: Object.Kind) type {
    return @typeInfo(@FieldType(@FieldType(Object, "as"), @tagName(kind))).pointer.child;
}

/// DRAFT: The members of an object of `kind` that hold fields: those of every object, then those of its kind.
fn members(comptime kind: Object.Kind) []const Member {
    const common = membersIn(Object, false, 0, &.{});
    if (kind == .other) return common;
    return unshadowed(membersIn(KindOf(kind), true, 0, common));
}

/// DRAFT: `all` without each member that a later one of the same field replaces, as a kind's own member replaces
/// that of its base.
fn unshadowed(comptime all: []const Member) []const Member {
    @setEvalBranchQuota(1 << 16);
    var kept: []const Member = &.{};
    for (all, 0..) |m, i| {
        for (all[i + 1 ..]) |later| {
            if (later.id == m.id) break;
        } else kept = kept ++ .{m};
    }
    return kept;
}

fn slot(comptime m: Member, o: *Object) *m.T {
    const base: [*]u8 = if (m.in_kind) @ptrCast(o.as.frame) else @ptrCast(o);
    return @ptrCast(@alignCast(base + m.at));
}

fn get(comptime m: Member, o: *const Object) *const m.T {
    const base: [*]const u8 = if (m.in_kind) @ptrCast(o.as.frame) else @ptrCast(o);
    return @ptrCast(@alignCast(base + m.at));
}

fn isDefault(comptime m: Member, o: *const Object, v: *const m.T) bool {
    if (m.T == Route) return v.shape == .none;
    if (m.T == model.Object.Flags) return v.word == 0;
    if (m.T == Data) {
        if (comptime std.mem.findScalar(catalog.FieldId, &catalog.type_defaulted, m.id) == null) return eql(v.*, Data.empty);
        const t = typeOf(o) orelse return eql(v.*, Data.empty);
        return flat.isDefault(t, v.*);
    }
    if (comptime isRun(m.T) or isRecord(m.T)) return isZero(m.T, v);
    const d: *const m.T = @ptrCast(@alignCast(m.default));
    return std.mem.eql(u8, std.mem.asBytes(v), std.mem.asBytes(d));
}

/// DRAFT: Whether `T` is a word of flags of a record, a packed struct of 32 bits.
fn isWord(T: type) bool {
    return @typeInfo(T) == .@"struct" and @typeInfo(T).@"struct".layout == .@"packed" and @bitSizeOf(T) == 32;
}

fn isRun(T: type) bool {
    return @typeInfo(T) == .@"struct" and @hasField(T, "ptr") and @hasField(T, "len") and T != Bytes;
}

/// DRAFT: Whether `T` is a struct of the model that holds a record of a kind `catalog.recordSpec` names.
fn isRecord(T: type) bool {
    return @typeInfo(T) == .@"struct" and @hasDecl(T, "record");
}

fn isRecordRun(T: type) bool {
    return isRun(T) and T != Slice(u8) and isRecord(@typeInfo(@FieldType(T, "ptr")).pointer.child);
}

fn isTextRun(T: type) bool {
    return T == Slice(Slice(u8));
}

/// DRAFT: Whether `v` holds the default of every member of `T`: no items for a run.
fn isZero(T: type, v: *const T) bool {
    if (comptime isRun(T)) return v.len == 0;
    if (T == ?*const Object) return v.* == null;
    if (comptime isRecord(T)) {
        inline for (@typeInfo(T).@"struct".field_names) |name| {
            if (comptime model.isComputed(T, name)) continue;
            if (!isZero(@FieldType(T, name), &@field(v, name))) return false;
        }
        return true;
    }
    const zero: T = switch (@typeInfo(T)) {
        .@"enum" => @fromBackingInt(@intCast(0)),
        .int => 0,
        else => .{},
    };
    return std.mem.eql(u8, std.mem.asBytes(v), std.mem.asBytes(&zero));
}

fn recordAlways(comptime spec: catalog.RecordSpec, id: u16) bool {
    return std.mem.findScalar(u16, spec.always, id) != null;
}

fn recordId(R: type, comptime name: []const u8) u16 {
    return @backingInt(@field(catalog.recordSpec(R.record).ids, name));
}

comptime {
    for ([_]type{ model.Text, model.FontRun, model.CaseRange, model.GraphicImage, model.PictureItem, model.ConnectorTerminal, model.BrowseOptions }) |R| {
        var last: i32 = -1;
        for (@typeInfo(R).@"struct".field_names) |name| {
            if (model.isComputed(R, name)) continue;
            if (recordId(R, name) <= last) @compileError("the members of " ++ @typeName(R) ++ " are not in ascending order of field id");
            last = recordId(R, name);
        }
    }
}

/// DRAFT: Whether `v`, a value read, stands for a value of `T`, a member of a struct of a record kind, and
/// whether that value is the member's default.
fn fits(d: *Decoder, T: type, v: Value) error{OutOfMemory}!?bool {
    switch (T) {
        u32, i32 => return if (v.kind == .number) v.as.number == 0 else null,
        model.Color => return if (v.kind == .color) false else null,
        Data => return if (v.kind == .data) false else null,
        model.Rect => return if (v.kind == .rect) std.meta.eql(v.as.rect, model.Rect{}) else null,
        Slice(u8) => return if (v.kind == .text) v.as.text.len == 0 else null,
        ?*const Object => return if (v.kind == .reference) false else null,
        Path => {
            if (v.kind != .bytes) return null;
            var texts: std.ArrayList(*Slice(u8)) = .empty;
            defer texts.deinit(d.gpa);
            return if (try startPath(d, v.as.bytes.items(), &texts)) |p| std.meta.eql(p, Path{}) else null;
        },
        else => {},
    }
    if (comptime isWord(T)) return if (v.kind == .number) v.as.number == 0 else null;
    if (@typeInfo(T) == .@"enum") {
        if (v.kind != .number) return null;
        _ = std.enums.fromInt(T, v.as.number) orelse return null;
        return v.as.number == 0;
    }
    if (comptime isRecord(T)) return if (v.kind == .record and try recordFits(d, T, v.as.record)) false else null;
    if (comptime isTextRun(T)) {
        if (v.kind != .list or !whole(v.as.list)) return null;
        for (v.as.list.items.items()) |item| {
            if (item.value.kind != .text) return null;
        }
        return v.as.list.len == 0;
    }
    if (comptime isRun(T)) {
        const R = @typeInfo(@FieldType(T, "ptr")).pointer.child;
        const sparse = comptime isRecord(R) and catalog.recordSpec(R.record).leaves_out_empty;
        if (v.kind != .list or !sparse and !whole(v.as.list)) return null;
        for (v.as.list.items.items()) |item| {
            _ = try fits(d, R, item.value) orelse return null;
            if (sparse and item.value.as.record.rest.len == 0) return null;
        }
        return v.as.list.len == 0;
    }
    @compileError("no field converts to a member of a record of " ++ @typeName(T));
}

/// DRAFT: Whether the items of `l` are all there, each at its place.
fn whole(l: *const model.Value.List) bool {
    if (l.len != l.items.len) return false;
    for (l.items.items(), 0..) |item, k| {
        if (item.index != k) return false;
    }
    return true;
}

/// DRAFT: Whether `r` is a record of kind `R.record` whose fields its members hold: of its class, each field
/// once, in ascending order of id, those LabVIEW writes whatever their value present, and the others not at
/// their defaults.
fn recordFits(d: *Decoder, R: type, r: *const model.Record) error{OutOfMemory}!bool {
    const spec = comptime catalog.recordSpec(R.record);
    if (@backingInt(r.class) != spec.class) return false;
    var last: i32 = -1;
    var always_seen: usize = 0;
    for (r.rest.items()) |f| {
        const id = @backingInt(f.id);
        if (id <= last) return false;
        last = id;
        const known = inline for (@typeInfo(R).@"struct".field_names) |name| {
            if (comptime model.isComputed(R, name)) continue;
            if (recordId(R, name) == id) {
                const default = try fits(d, @FieldType(R, name), f.value) orelse return false;
                if (recordAlways(spec, id)) {
                    always_seen += 1;
                } else if (default) return false;
                break true;
            }
        } else false;
        if (!known) return false;
    }
    return always_seen == spec.always.len;
}

/// DRAFT: The path `bytes` hold whole in LabVIEW's flattened form, its components appended to `texts`; null where
/// they hold none.
fn startPath(d: *Decoder, bytes: []const u8, texts: *std.ArrayList(*Slice(u8))) error{OutOfMemory}!?Path {
    var fixups: std.ArrayList(codec.Fixup) = .empty;
    defer fixups.deinit(d.gpa);
    const p = try codec.decode(Path, links.path, d.gpa, d.bump.arena, bytes, null, texts, &fixups) orelse return null;
    return p.*;
}

/// DRAFT: The bytes of `p` in LabVIEW's flattened form, its components in `page`; null where it has none there.
fn pathBytes(gpa: std.mem.Allocator, page: CodePage, p: *const Path) error{OutOfMemory}!?[]u8 {
    var w: codec.Writer = .{ .gpa = gpa, .page = page, .version = null };
    links.path(&w, @constCast(p)) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else null;
    return w.out.items;
}

/// DRAFT: The value of `T` that `v` stands for, which `fits` accepts, its runs allocated in the arena.
fn take(d: *Decoder, T: type, v: Value) Undecodable!T {
    switch (T) {
        u32 => return @bitCast(v.as.number),
        i32 => return v.as.number,
        model.Color => return v.as.color,
        model.Rect => return v.as.rect,
        Data => return v.as.data.*,
        Slice(u8) => return v.as.text,
        ?*const Object => return null,
        Path => return (try startPath(d, v.as.bytes.items(), &d.texts)).?,
        else => {},
    }
    if (comptime isWord(T)) return @bitCast(v.as.number);
    if (@typeInfo(T) == .@"enum") return std.enums.fromInt(T, v.as.number).?;
    if (comptime isRecord(T)) {
        var out: T = .{};
        for (v.as.record.rest.items()) |f| {
            inline for (@typeInfo(T).@"struct".field_names) |name| {
                if (comptime model.isComputed(T, name)) continue;
                if (recordId(T, name) == @backingInt(f.id)) @field(out, name) = try take(d, @FieldType(T, name), f.value);
            }
        }
        return out;
    }
    const R = @typeInfo(@FieldType(T, "ptr")).pointer.child;
    const all = try d.bump.alloc(R, v.as.list.len);
    if (comptime isRecord(R)) @memset(all, .{});
    for (v.as.list.items.items()) |item| all[item.index] = try take(d, R, item.value);
    return .of(all);
}

/// DRAFT: Points the entries of `d.texts` that name the texts of `v`, a value read, at the members of `dest`
/// that now hold them.
fn adopt(d: *Decoder, T: type, dest: *const T, v: *const Value) void {
    if (T == Slice(u8)) return d.repoint(&v.as.text, @constCast(dest));
    if (T == ?*const Object) return d.repointReference(&v.as.reference, @constCast(dest));
    if (comptime isRecord(T)) {
        for (v.as.record.rest.items()) |*f| {
            inline for (@typeInfo(T).@"struct".field_names) |name| {
                if (comptime model.isComputed(T, name)) continue;
                if (recordId(T, name) == @backingInt(f.id)) adopt(d, @FieldType(T, name), &@field(dest, name), &f.value);
            }
        }
        return;
    }
    if (comptime isRun(T)) {
        const R = @typeInfo(@FieldType(T, "ptr")).pointer.child;
        if (R != Slice(u8) and !isRecord(R)) return;
        const items = v.as.list.items.items();
        var k = items.len;
        while (k > 0) {
            k -= 1;
            adopt(d, R, &dest.items()[items[k].index], &items[k].value);
        }
    }
}

/// DRAFT: A new object of `class` with every member at its default, and the struct of its kind beside it in
/// one allocation.
fn blank(b: *Bump, class: Object.Class, oid: u32, owner: ?*const Object, held_in: catalog.FieldId) error{OutOfMemory}!*Object {
    const fixed: Object = .{ .class = class, .kind = catalog.kindOf(class), .oid = oid, .owner = owner, .held_in = held_in, .as = std.mem.zeroes(@FieldType(Object, "as")), .rest = .empty };
    if (fixed.kind == .other) return b.create(Object, fixed);
    inline for (comptime std.enums.values(Object.Kind)[1..]) |k| {
        if (fixed.kind == k) {
            const Pair = extern struct { object: Object, members: KindOf(k) };
            const pair = try b.create(Pair, .{ .object = fixed, .members = .{} });
            pair.object.as = @unionInit(@FieldType(Object, "as"), @tagName(k), &pair.members);
            return &pair.object;
        }
    }
    unreachable;
}

const has_always = all: {
    @setEvalBranchQuota(1 << 12);
    var set: [1 << @bitSizeOf(u10)]bool = @splat(false);
    for (catalog.always) |a| set[@backingInt(a.field)] = true;
    break :all set;
};

fn atLeast(v: ?Version, r: catalog.Release) bool {
    const got = v orelse return r.major == 0 and r.minor == 0;
    return got.atLeast(r.major, r.minor);
}

/// DRAFT: Whether a file `saved` as says is written by `writer`.
fn writtenBy(saved: Saved, writer: catalog.Writer) bool {
    return switch (writer) {
        .any => true,
        .before_10 => !saved.by_10_or_later,
        .from_10 => saved.by_10_or_later,
    };
}

/// DRAFT: Whether LabVIEW writes field `id` of an object of `class` whatever its value in a file `saved` as says.
pub fn always(class: Object.Class, id: catalog.FieldId, saved: Saved) bool {
    if (!has_always[@backingInt(id)]) return false;
    for (catalog.always) |a| {
        if (a.field != id or std.mem.findScalar(Object.Class, a.classes, class) == null) continue;
        if (atLeast(saved.version, a.from) and !atLeast(saved.version, a.before) and writtenBy(saved, a.writer)) return true;
    }
    return false;
}

const ranks = all: {
    @setEvalBranchQuota(1 << 16);
    var r: [1 << @bitSizeOf(u10)]u32 = undefined;
    for (&r, 0..) |*x, k| x.* = 2 * (catalog.order.len + k);
    for (catalog.order, 0..) |f, k| r[@backingInt(f)] = 2 * k;
    break :all r;
};

const placed = all: {
    var set: [1 << 9]bool = @splat(false);
    for (catalog.placements) |p| {
        for (p.classes) |c| set[@backingInt(c)] = true;
    }
    break :all set;
};

fn rank(class: Object.Class, id: catalog.FieldId) u32 {
    if (@backingInt(class) < placed.len and placed[@backingInt(class)]) {
        for (catalog.placements) |p| {
            if (p.field != id or std.mem.findScalar(Object.Class, p.classes, class) == null) continue;
            return switch (p.side) {
                .before => ranks[@backingInt(p.of)] - 1,
                .after => ranks[@backingInt(p.of)] + 1,
            };
        }
    }
    return ranks[@backingInt(id)];
}

/// DRAFT: Whether an object of `class` writes field `a` before field `b`.
pub fn precedes(class: Object.Class, a: catalog.FieldId, b: catalog.FieldId) bool {
    return rank(class, a) < rank(class, b);
}

/// DRAFT: Whether a member of the objects of `kind` holds field `id`.
pub fn lifts(kind: Object.Kind, id: catalog.FieldId) bool {
    switch (kind) {
        inline else => |k| inline for (comptime members(k)) |m| {
            if (m.id == id) return true;
        },
    }
    return false;
}

fn inRest(o: *const Object, id: catalog.FieldId) bool {
    for (o.rest.items()) |f| {
        if (f.id == id) return true;
    }
    return false;
}

/// DRAFT: Whether emit writes member `m` of `o` in `form` in a file `saved` as says.
fn writes(comptime m: Member, o: *const Object, form: Form, saved: Saved) bool {
    return (!isDefault(m, o, get(m, o)) or always(o.class, m.id, saved) and !replaced(o, m.id) or splitAlways(form, o.class, m.id)) and !inRest(o, m.id) and !dataSpaceHeld(o.class, m.id, saved.version);
}

/// DRAFT: Whether a heap in `form` writes field `id` of an object of `class` whatever its value.
fn splitAlways(form: Form, class: Object.Class, id: catalog.FieldId) bool {
    if (form != .split) return false;
    for (catalog.split_always) |a| {
        if (a.field == id and std.mem.findScalar(Object.Class, a.classes, class) != null) return true;
    }
    return false;
}

/// DRAFT: Whether LabVIEW of `version` holds field `id` of an object of `class` in the data space.
pub fn dataSpaceHeld(class: Object.Class, id: catalog.FieldId, version: ?Version) bool {
    for (catalog.data_space_held) |h| {
        if (h.field == id and std.mem.findScalar(Object.Class, h.classes, class) != null and !atLeast(version, h.before)) return true;
    }
    return false;
}

fn replaced(o: *const Object, id: catalog.FieldId) bool {
    for (catalog.replacements) |r| {
        if (r.field == id and std.mem.findScalar(Object.Class, r.classes, o.class) != null and (inRest(o, r.by) or held(o, r.by))) return true;
    }
    return false;
}

/// DRAFT: Whether a member of `o` holds field `id` with other than its default value.
fn held(o: *const Object, id: catalog.FieldId) bool {
    switch (o.kind) {
        inline else => |k| inline for (comptime members(k)) |m| {
            if (m.id == id) return !isDefault(m, o, get(m, o));
        },
    }
    return false;
}

/// DRAFT: Whether `p`, a pointer the member of `o` that holds field `field` holds, names an object `o` holds in that
/// field as its own.
fn owns(o: *const Object, field: catalog.FieldId, p: ?*const Object) bool {
    const target = p orelse return false;
    return target.owner == o and target.held_in == field;
}

/// DRAFT: Calls `visit(context, child)` on every object that a member of `o` holds as `o`'s own.
pub fn eachChild(o: *const Object, context: anytype, comptime visit: fn (@TypeOf(context), *const Object) void) void {
    switch (o.kind) {
        inline else => |k| inline for (comptime members(k)) |m| {
            const v = get(m, o);
            if (m.T == ?*const Object) {
                if (owns(o, m.id, v.*)) visit(context, v.*.?);
            } else if (m.T == Slice(*const Object) or m.T == Slice(?*const Object)) {
                for (v.items()) |c| {
                    const x: ?*const Object = c;
                    if (owns(o, m.id, x)) visit(context, x.?);
                }
            }
        },
    }
}

/// DRAFT: The members of an object of `kind` that may hold objects as its own.
fn holders(comptime kind: Object.Kind) []const Member {
    var all: []const Member = &.{};
    for (members(kind)) |m| {
        if (m.T == ?*const Object or m.T == Slice(*const Object) or m.T == Slice(?*const Object)) all = all ++ .{m};
    }
    return all;
}

/// DRAFT: Calls `visit(context, child, field)` on every object `o` holds as its own, with the field of `o` that
/// holds it, in the order the file stores them.
pub fn eachInOrder(o: *const Object, context: anytype, comptime visit: fn (@TypeOf(context), *const Object, catalog.FieldId) void) void {
    switch (o.kind) {
        inline else => |k| {
            const hs = comptime holders(k);
            var order: [hs.len]u8 = undefined;
            var n: usize = 0;
            inline for (hs, 0..) |m, i| {
                if (holdsOwn(o, m.id, get(m, o))) {
                    var at = n;
                    while (at > 0 and precedes(o.class, m.id, hs[order[at - 1]].id)) : (at -= 1) order[at] = order[at - 1];
                    order[at] = i;
                    n += 1;
                }
            }
            const rest = o.rest.items();
            var r: usize = 0;
            for (order[0..n]) |i| {
                inline for (hs, 0..) |m, j| {
                    if (i == j) {
                        while (r < rest.len and precedes(o.class, rest[r].id, m.id)) : (r += 1) eachIn(rest[r].value, rest[r].id, context, visit);
                        const v = get(m, o);
                        if (m.T == ?*const Object) {
                            visit(context, v.*.?, m.id);
                        } else for (v.items()) |c| {
                            const x: ?*const Object = c;
                            if (owns(o, m.id, x)) visit(context, x.?, m.id);
                        }
                    }
                }
            }
            for (rest[r..]) |f| eachIn(f.value, f.id, context, visit);
        },
    }
}

fn holdsOwn(o: *const Object, field: catalog.FieldId, v: anytype) bool {
    if (@TypeOf(v) == *const ?*const Object) return owns(o, field, v.*);
    for (v.items()) |c| {
        if (owns(o, field, c)) return true;
    }
    return false;
}

fn eachIn(v: Value, id: catalog.FieldId, context: anytype, comptime visit: fn (@TypeOf(context), *const Object, catalog.FieldId) void) void {
    switch (v.kind) {
        .object => visit(context, v.as.object, id),
        .record => for (v.as.record.rest.items()) |f| eachIn(f.value, id, context, visit),
        .list => for (v.as.list.items.items()) |item| eachIn(item.value, id, context, visit),
        .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .type, .data => {},
    }
}

fn holdsOf(id: catalog.FieldId) catalog.Field.Holds {
    return object_decls[@backingInt(id)].holds;
}

/// DRAFT: How many references the items of `l` hold, or null when an item is not an object or a reference
/// or the items leave one out.
fn references(l: *const model.Value.List) ?usize {
    if (l.len != l.items.len) return null;
    var n: usize = 0;
    for (l.items.items(), 0..) |item, k| {
        if (item.index != k) return null;
        switch (item.value.kind) {
            .object => {},
            .reference => n += 1,
            else => return null,
        }
    }
    return n;
}

/// DRAFT: The value of member `m` that `v`, the value read for its field, stands for, or null when no value of
/// the member's type stands for it.
fn convert(d: *Decoder, comptime m: Member, v: Value) Undecodable!?m.T {
    switch (m.T) {
        model.Rect => return if (v.kind == .rect) v.as.rect else null,
        model.Point => return if (v.kind == .point) v.as.point else null,
        model.Color => return if (v.kind == .color) v.as.color else null,
        model.Object.Flags => return if (v.kind == .number) .{ .word = @bitCast(v.as.number) } else null,
        u32 => return if (v.kind == .number) @bitCast(v.as.number) else null,
        i32 => return if (v.kind == .number) v.as.number else null,
        bool => return if (v.kind == .boolean) v.as.boolean else null,
        f64 => return if (v.kind == .bytes and v.as.bytes.len == 8) @bitCast(std.mem.readInt(u64, v.as.bytes.items()[0..8], .big)) else null,
        model.Wire.SignalKind => return if (v.kind == .number and v.as.number >= std.math.minInt(i16) and v.as.number <= std.math.maxInt(i16)) @bitCast(@as(i16, @intCast(v.as.number))) else null,
        ?*const *const Type => {
            if (v.kind == .type) return v.as.type;
            return if (d.form == .split and v.kind == .number and v.as.number == 0) @as(m.T, null) else null;
        },
        ?*const Object => return switch (v.kind) {
            .object => @as(m.T, v.as.object),
            .reference => @as(m.T, null),
            .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .record, .list, .type, .data => null,
        },
        Slice(u8) => {
            if (comptime holdsOf(m.id) != .text) @compileError("a member of text holds a field of text");
            return if (v.kind == .text) v.as.text else null;
        },
        Bytes => {
            if (comptime holdsOf(m.id) != .bytes) @compileError("a member of bytes holds a field of bytes");
            return if (v.kind == .bytes) v.as.bytes else null;
        },
        Slice(*const Object), Slice(?*const Object) => {
            if (v.kind != .list) return null;
            const refs = references(v.as.list) orelse return null;
            if (m.T == Slice(*const Object)) {
                for (d.fixups.items[d.fixups.items.len - refs ..]) |f| {
                    if (f.oid == 0) return null;
                }
            }
            const all = try d.bump.alloc(@typeInfo(@FieldType(m.T, "ptr")).pointer.child, v.as.list.len);
            for (all, v.as.list.items.items()) |*x, item| x.* = if (item.value.kind == .object) item.value.as.object else undefined;
            return .of(all);
        },
        Route => {
            if (v.kind != .bytes) return null;
            const r = try route.decode(&d.bump, v.as.bytes.items()) orelse return null;
            var buf: [route.max_len]u8 = undefined;
            return if (std.mem.eql(u8, route.encode(r, &buf), v.as.bytes.items())) r else null;
        },
        Data => return if (v.kind == .data) v.as.data.* else null,
        else => {
            if (comptime holdsOf(m.id) == .texts) return if (v.kind == .texts) v.as.texts else null;
            if (comptime @typeInfo(m.T) == .@"enum") return if (v.kind == .number) std.enums.fromInt(m.T, v.as.number) else null;
            if (comptime isWord(m.T)) return if (v.kind == .number) @bitCast(v.as.number) else null;
            if (comptime !isRecord(m.T) and !isRun(m.T)) @compileError("no field converts to a member of " ++ @typeName(m.T));
            _ = try fits(d, m.T, v) orelse return null;
            return try take(d, m.T, v);
        },
    }
}

const kind_count = std.enums.values(Object.Kind).len;
const no_member = std.math.maxInt(u8);

/// DRAFT: For each kind of object and field id, the place among `members(kind)` of the member that holds the field;
/// `no_member` where none does.
const places = table: {
    @setEvalBranchQuota(1 << 16);
    var t: [kind_count][1 << @bitSizeOf(u10)]u8 = @splat(@splat(no_member));
    for (std.enums.values(Object.Kind)) |k| {
        for (members(k), 0..) |m, i| t[@backingInt(k)][@backingInt(m.id)] = i;
    }
    break :table t;
};

/// DRAFT: For each kind of object and place among its members, whether the member holds a copy of the value read
/// for its field, so that what the value is built of need not outlive the parse: a member of bytes, or of texts the
/// field holds as Pascal strings, holds the value's own run.
const copies = table: {
    @setEvalBranchQuota(1 << 16);
    var t: [kind_count][@bitSizeOf(u64)]bool = @splat(@splat(false));
    for (std.enums.values(Object.Kind)) |k| {
        for (members(k), 0..) |m, i| t[@backingInt(k)][i] = !(m.T == Bytes or isTextRun(m.T) and holdsOf(m.id) == .texts);
    }
    break :table t;
};

/// DRAFT: Moves `v`, the value read for the field the member of `o` at `place` among those of its kind holds, into
/// that member, and tells whether it did: not when the member holds a field already, no value of its type stands
/// for `v`, or emit would not write it back.
fn lift(d: *Decoder, o: *Object, place: u8, v: Value, taken: *u64) Undecodable!bool {
    @setEvalBranchQuota(1 << 16);
    switch (o.kind) {
        inline else => |k| inline for (comptime members(k), 0..) |m, i| {
            if (i == place) {
                const bit = @as(u64, 1) << i;
                if (taken.* & bit != 0) return false;
                const x = try convert(d, m, v) orelse return false;
                const named = if (v.kind == .reference) d.pending.items[d.pending.items.len - 1] != 0 else false;
                const default = if (v.kind == .reference) !named else isDefault(m, o, &x);
                if (default and !always(o.class, m.id, d.saved) and !splitAlways(d.form, o.class, m.id) or dataSpaceHeld(o.class, m.id, d.saved.version)) return false;
                const p = slot(m, o);
                p.* = x;
                taken.* |= bit;
                if (m.T == ?*const Object and v.kind == .reference) try d.fixups.append(d.gpa, .{ .slot = @ptrCast(p), .oid = d.pending.pop().?, .heap = d.which });
                if (m.T == Slice(u8)) try d.texts.append(d.gpa, @ptrCast(p));
                if (comptime isRecord(m.T) or isRecordRun(m.T) or isTextRun(m.T) and holdsOf(m.id) != .texts) adopt(d, m.T, p, &v);
                if (comptime isTextRun(m.T) and holdsOf(m.id) == .texts) {
                    for (@constCast(p.items())) |*t| try d.texts.append(d.gpa, t);
                }
                if (m.T == Data) {
                    assert(d.typed.items[d.typed.items.len - 1].data == v.as.data);
                    d.typed.items[d.typed.items.len - 1].data = p;
                }
                if (m.T == Slice(Data)) {
                    const items = v.as.list.items.items();
                    const first = d.typed.items.len - items.len;
                    for (items, @constCast(p.items()), d.typed.items[first..]) |item, *kept, *t| {
                        assert(t.data == item.value.as.data);
                        t.data = kept;
                    }
                }
                if (m.T == Slice(*const Object) or m.T == Slice(?*const Object)) {
                    const items = v.as.list.items.items();
                    var at = d.fixups.items.len - (references(v.as.list) orelse 0);
                    for (items, @constCast(p.items())) |*item, *pointer| {
                        if (item.value.kind != .reference) continue;
                        assert(d.fixups.items[at].slot == &item.value.as.reference);
                        d.fixups.items[at].slot = @ptrCast(pointer);
                        at += 1;
                    }
                }
                return true;
            }
        },
    }
    return false;
}

/// DRAFT: Writes the fields of `o`: the members emit writes, `ms` its kind's, and `rest`, merged in the order
/// LabVIEW writes them.
fn putObject(sink: anytype, o: *const Object, comptime ms: []const Member) void {
    var buf: [ms.len]u8 = undefined;
    var counts: [max_computed]Field = undefined;
    var rest: Rest = .{ .class = o.class, .rest = o.rest.items(), .counts = computedFields(o, sink.saved, &counts) };
    for (chosen(o, ms, sink.form, sink.saved, &buf)) |i| {
        while (rest.next(ms[i].id)) |f| encodeValue(sink, @intCast(@backingInt(f.id)), f.value, .object, null);
        inline for (ms, 0..) |m, j| {
            if (i == j) putMember(sink, o, m);
        }
    }
    while (rest.next(null)) |f| encodeValue(sink, @intCast(@backingInt(f.id)), f.value, .object, null);
}

/// DRAFT: The fields of an object that no member holds, as emit writes them: those of its rest, in order, and the
/// fields emit computes for it, each before the first field of the rest that it precedes.
const Rest = struct {
    class: Object.Class,
    rest: []const Field,
    counts: []const Field,
    r: usize = 0,
    c: usize = 0,

    /// DRAFT: The next field, where it precedes field `before` or `before` is null; else null.
    fn next(s: *Rest, before: ?catalog.FieldId) ?Field {
        const count = s.c < s.counts.len and (s.r == s.rest.len or precedes(s.class, s.counts[s.c].id, s.rest[s.r].id));
        const f = if (count) s.counts[s.c] else if (s.r < s.rest.len) s.rest[s.r] else return null;
        if (before) |b| {
            if (!precedes(s.class, f.id, b)) return null;
        }
        if (count) s.c += 1 else s.r += 1;
        return f;
    }
};

const max_computed = 2;

/// DRAFT: The value of field `c.field` of `o`, which parse finds: of a terminal holder, the wire that ends at it; of a
/// node, the part of its first terminal; of a panel root, its bounds moved so that its top left corner is 0, 0. Null
/// where it names no object.
fn computedValue(o: *const Object, comptime c: catalog.Computed) ?Value {
    const named: ?*const Object = switch (c.field) {
        .wire => o.as.terminal_holder.wire,
        .src_dco_ref => named: {
            const first = if (o.as.node.terminals.len == 0) return null else o.as.node.terminals.items()[0];
            break :named if (first.kind == .terminal_holder) first.as.terminal_holder.dco_ref else null;
        },
        .saved_size => {
            const b = o.bounds;
            return .{ .kind = .rect, .as = .{ .rect = .{ .bottom = b.bottom -% b.top, .right = b.right -% b.left } } };
        },
        else => @compileError("no value is computed for field " ++ @tagName(c.field)),
    };
    return .{ .kind = .reference, .as = .{ .reference = named orelse return null } };
}

fn sameComputed(a: Value, b: Value) bool {
    if (a.kind != b.kind) return false;
    return switch (a.kind) {
        .reference => a.as.reference == b.as.reference,
        .rect => std.meta.eql(a.as.rect, b.as.rect),
        .number, .boolean, .bytes, .text, .texts, .point, .color, .object, .record, .list, .type, .data => false,
    };
}

/// DRAFT: Whether LabVIEW writes field `c.field` of `o` in a file `saved` as says; a file that records no version is
/// saved by none of the releases of a window that `c` bounds.
fn computes(comptime c: catalog.Computed, o: *const Object, saved: Saved) bool {
    if (std.mem.findScalar(Object.Class, c.classes, o.class) == null or !writtenBy(saved, c.writer)) return false;
    const v = saved.version orelse return std.meta.eql(c.from, catalog.Computed.all.from) and std.meta.eql(c.before, catalog.Computed.all.before);
    return v.atLeast(c.from.major, c.from.minor) and !v.atLeast(c.before.major, c.before.minor);
}

/// DRAFT: The fields emit computes for `o`, written to `buf`, in the order LabVIEW writes them: the length of each
/// list of `counts` of its kind that it records, and each field of `catalog.computed` its class and `saved` write that
/// has a value and that its rest does not hold.
fn computedFields(o: *const Object, saved: Saved, buf: *[max_computed]Field) []const Field {
    var n: usize = 0;
    switch (o.kind) {
        inline else => |k| {
            if (comptime k != .other and @hasDecl(KindOf(k), "counts")) {
                const K = KindOf(k);
                const m = @field(o.as, @tagName(k));
                inline for (K.counts) |c| {
                    if (@field(m, c.recorded)) {
                        buf[n] = .{ .id = c.field, .value = .{ .kind = .number, .as = .{ .number = @intCast(@field(m, c.list).len) } } };
                        n += 1;
                    }
                }
            }
        },
    }
    inline for (catalog.computed) |c| {
        if (computes(c, o, saved) and !inRest(o, c.field)) {
            if (computedValue(o, c)) |v| {
                buf[n] = .{ .id = c.field, .value = v };
                n += 1;
            }
        }
    }
    return buf[0..n];
}

/// DRAFT: Moves out of the rest of `o` each field that emit computes from the model as `computedFields` does and
/// that holds what it computes, setting the member that records each count.
fn takeComputed(o: *Object, saved: Saved) void {
    const rest: []Field = @constCast(o.rest.items());
    var kept: usize = 0;
    next: for (rest) |f| {
        switch (o.kind) {
            inline else => |k| {
                if (comptime k != .other and @hasDecl(KindOf(k), "counts")) {
                    const m = @field(o.as, @tagName(k));
                    inline for (KindOf(k).counts) |c| {
                        if (f.id == c.field and !@field(m, c.recorded) and f.value.kind == .number and f.value.as.number == @field(m, c.list).len) {
                            @field(m, c.recorded) = true;
                            continue :next;
                        }
                    }
                }
            },
        }
        inline for (catalog.computed) |c| {
            if (f.id == c.field and computes(c, o, saved)) {
                if (computedValue(o, c)) |v| {
                    if (sameComputed(f.value, v)) continue :next;
                }
            }
        }
        rest[kept] = f;
        kept += 1;
    }
    o.rest.len = kept;
}

/// DRAFT: Gives each terminal holder of the decoded `heaps` the wire that ends at it, and moves out of the rest of
/// every object the fields emit computes, after its texts and typed values are read.
pub fn takeAllComputed(comptime n: usize, heaps: [n]?*const Object, entries: []const Entry, saved: Saved) void {
    for (entries) |e| {
        if (heaps[e.heap] == null or e.object.kind != .wire) continue;
        for (e.object.as.wire.terminals.items()) |end| {
            const t = end orelse continue;
            if (t.kind == .terminal_holder) t.as.terminal_holder.wire = e.object;
        }
    }
    for (entries) |e| {
        if (heaps[e.heap] != null) takeComputed(e.object, saved);
    }
}

fn pointed(o: *const Object, field: catalog.FieldId, p: ?*const Object) Value {
    return if (owns(o, field, p)) .{ .kind = .object, .as = .{ .object = p.? } } else .{ .kind = .reference, .as = .{ .reference = p } };
}

fn memberValue(comptime m: Member, o: *const Object) Value {
    const v = get(m, o).*;
    return switch (m.T) {
        model.Rect => .{ .kind = .rect, .as = .{ .rect = v } },
        model.Point => .{ .kind = .point, .as = .{ .point = v } },
        model.Color => .{ .kind = .color, .as = .{ .color = v } },
        model.Object.Flags => .{ .kind = .number, .as = .{ .number = @bitCast(v.word) } },
        u32 => .{ .kind = .number, .as = .{ .number = @bitCast(v) } },
        i32 => .{ .kind = .number, .as = .{ .number = v } },
        bool => .{ .kind = .boolean, .as = .{ .boolean = v } },
        model.Wire.SignalKind => .{ .kind = .number, .as = .{ .number = @as(i16, @bitCast(v)) } },
        ?*const *const Type => if (v) |t| .{ .kind = .type, .as = .{ .type = t } } else .{ .kind = .number, .as = .{ .number = 0 } },
        ?*const Object => pointed(o, m.id, v),
        Data => .{ .kind = .data, .as = .{ .data = get(m, o) } },
        Slice(Slice(u8)) => .{ .kind = .texts, .as = .{ .texts = v } },
        Slice(u8) => .{ .kind = .text, .as = .{ .text = v } },
        Bytes => .{ .kind = .bytes, .as = .{ .bytes = v } },
        else => if (@typeInfo(m.T) == .@"enum") .{ .kind = .number, .as = .{ .number = @backingInt(v) } } else if (comptime isWord(m.T)) .{ .kind = .number, .as = .{ .number = @bitCast(v) } } else @compileError("a list member has no single value"),
    };
}

/// DRAFT: Whether member `m` holds a record, or a list of records or texts, which `putPlain` writes.
fn plain(comptime m: Member) bool {
    if (isRecord(m.T)) return true;
    if (!isRun(m.T) or m.T == Slice(u8) or m.T == Slice(*const Object) or m.T == Slice(?*const Object)) return false;
    return holdsOf(m.id) != .texts;
}

fn putMember(sink: anytype, o: *const Object, comptime m: Member) void {
    const id: u10 = @intCast(@backingInt(m.id));
    if (comptime plain(m)) return putPlain(sink, id, m.T, get(m, o), object_decls[id]);
    if (m.T == Route) {
        var buf: [route.max_len]u8 = undefined;
        return putLeaf(sink, id, route.encode(get(m, o).*, &buf));
    }
    if (m.T == f64) return putLeaf(sink, id, &doubleBytes(get(m, o).*));
    if (m.T == Slice(*const Object) or m.T == Slice(?*const Object)) {
        const all = get(m, o).items();
        putHeader(sink, id, .open, true, .none);
        putAttributes(sink, &.{.{ .elements, @intCast(all.len) }}, .object);
        for (all) |p| encodeValue(sink, @backingInt(Tag.element), pointed(o, m.id, p), .object, null);
        return close(sink, id);
    }
    encodeValue(sink, id, memberValue(m, o), .object, null);
}

/// DRAFT: The members of `o` that emit writes in `form` in a file `saved` as says, as indices into `ms`, in the order
/// LabVIEW writes them.
fn chosen(o: *const Object, comptime ms: []const Member, form: Form, saved: Saved, out: *[ms.len]u8) []const u8 {
    var n: usize = 0;
    inline for (ms, 0..) |m, i| {
        if (writes(m, o, form, saved)) {
            var at = n;
            while (at > 0 and precedes(o.class, m.id, ms[out[at - 1]].id)) : (at -= 1) out[at] = out[at - 1];
            out[at] = i;
            n += 1;
        }
    }
    return out[0..n];
}

/// DRAFT: The fields of `o` as emit writes them in `form` in a file `saved` as says, in order, allocated with `gpa`.
pub fn fieldsOf(gpa: std.mem.Allocator, page: CodePage, o: *const Object, form: Form, saved: Saved) error{OutOfMemory}![]Field {
    var out: std.ArrayList(Field) = .empty;
    switch (o.kind) {
        inline else => |k| {
            const ms = comptime members(k);
            var counts: [max_computed]Field = undefined;
            var rest: Rest = .{ .class = o.class, .rest = o.rest.items(), .counts = computedFields(o, saved, &counts) };
            try out.ensureTotalCapacity(gpa, o.rest.len + rest.counts.len + ms.len);
            var buf: [ms.len]u8 = undefined;
            for (chosen(o, ms, form, saved, &buf)) |i| {
                while (rest.next(ms[i].id)) |f| out.appendAssumeCapacity(f);
                inline for (ms, 0..) |m, j| {
                    if (i == j) out.appendAssumeCapacity(.{ .id = m.id, .value = try fieldValue(gpa, page, m, o) });
                }
            }
            while (rest.next(null)) |f| out.appendAssumeCapacity(f);
        },
    }
    return out.items;
}

fn fieldValue(gpa: std.mem.Allocator, page: CodePage, comptime m: Member, o: *const Object) error{OutOfMemory}!Value {
    if (comptime plain(m)) return plainValue(gpa, page, m.T, get(m, o));
    if (m.T == Route) {
        var buf: [route.max_len]u8 = undefined;
        return .{ .kind = .bytes, .as = .{ .bytes = .of(try gpa.dupe(u8, route.encode(get(m, o).*, &buf))) } };
    }
    if (m.T == f64) return .{ .kind = .bytes, .as = .{ .bytes = .of(try gpa.dupe(u8, &doubleBytes(get(m, o).*))) } };
    if (m.T != Slice(*const Object) and m.T != Slice(?*const Object)) return memberValue(m, o);
    const all = get(m, o).items();
    const items = try gpa.alloc(Item, all.len);
    for (items, all, 0..) |*item, p, at| item.* = .{ .index = @intCast(at), .value = pointed(o, m.id, p) };
    return .{ .kind = .list, .as = .{ .list = try create(gpa, model.Value.List, .{ .len = @intCast(all.len), .items = .of(items) }) } };
}

fn doubleBytes(x: f64) [8]u8 {
    var b: [8]u8 = undefined;
    std.mem.writeInt(u64, &b, @bitCast(x), .big);
    return b;
}

/// DRAFT: The value of `v`, of `T`, a member of a struct of a record kind, a record or a run of records or
/// texts, as a value read; its parts allocated with `gpa`.
fn plainValue(gpa: std.mem.Allocator, page: CodePage, T: type, v: *const T) error{OutOfMemory}!Value {
    switch (T) {
        u32 => return .{ .kind = .number, .as = .{ .number = @bitCast(v.*) } },
        i32 => return .{ .kind = .number, .as = .{ .number = v.* } },
        model.Color => return .{ .kind = .color, .as = .{ .color = v.* } },
        model.Rect => return .{ .kind = .rect, .as = .{ .rect = v.* } },
        Slice(u8) => return .{ .kind = .text, .as = .{ .text = v.* } },
        Data => return .{ .kind = .data, .as = .{ .data = v } },
        ?*const Object => return .{ .kind = .reference, .as = .{ .reference = v.* } },
        Path => return .{ .kind = .bytes, .as = .{ .bytes = .of(try pathBytes(gpa, page, v) orelse &.{}) } },
        else => {},
    }
    if (comptime isWord(T)) return .{ .kind = .number, .as = .{ .number = @bitCast(v.*) } };
    if (@typeInfo(T) == .@"enum") return .{ .kind = .number, .as = .{ .number = @intCast(@backingInt(v.*)) } };
    if (comptime isRecord(T)) {
        const spec = comptime catalog.recordSpec(T.record);
        var fields: std.ArrayList(Field) = .empty;
        inline for (@typeInfo(T).@"struct".field_names) |name| {
            if (comptime model.isComputed(T, name)) continue;
            const id = recordId(T, name);
            if (!isZero(@FieldType(T, name), &@field(v, name)) or recordAlways(spec, id)) try fields.append(gpa, .{ .id = @fromBackingInt(@intCast(id)), .value = try plainValue(gpa, page, @FieldType(T, name), &@field(v, name)) });
        }
        return .{ .kind = .record, .as = .{ .record = try create(gpa, model.Record, .{ .class = @fromBackingInt(spec.class), .rest = .of(fields.items) }) } };
    }
    const R = @typeInfo(@FieldType(T, "ptr")).pointer.child;
    var items: std.ArrayList(Item) = try .initCapacity(gpa, v.len);
    for (v.items(), 0..) |*x, at| {
        if (writesItem(R, x)) items.appendAssumeCapacity(.{ .index = @intCast(at), .value = try plainValue(gpa, page, R, x) });
    }
    return .{ .kind = .list, .as = .{ .list = try create(gpa, model.Value.List, .{ .len = @intCast(v.len), .items = .of(items.items) }) } };
}

/// DRAFT: Writes `v`, of `T`, a member of a struct of a record kind, a record or a run of records or texts, as
/// field `id` declared `decl`.
fn putPlain(sink: anytype, id: u10, T: type, v: *const T, decl: Decl) void {
    putPlainAt(sink, id, T, v, decl, null);
}

/// DRAFT: Whether LabVIEW writes `v`, an item of a list of `T`: not a record of a kind whose empty items it leaves out
/// where it holds no field.
fn writesItem(T: type, v: *const T) bool {
    if (comptime !isRecord(T) or !catalog.recordSpec(T.record).leaves_out_empty) return true;
    return !isZero(T, v);
}

/// DRAFT: Writes `v` as `putPlain` does, a record with the place `index` among the items of its list where that
/// place follows a left out item.
fn putPlainAt(sink: anytype, id: u10, T: type, v: *const T, decl: Decl, index: ?u32) void {
    if (comptime isRecord(T)) {
        const spec = comptime catalog.recordSpec(T.record);
        putHeader(sink, id, .open, true, .none);
        if (index) |i| putAttributes(sink, &.{ .{ .class, spec.class }, .{ .index, i } }, .object) else putAttributes(sink, &.{.{ .class, spec.class }}, .object);
        inline for (@typeInfo(T).@"struct".field_names) |name| {
            if (comptime model.isComputed(T, name)) continue;
            const field: u10 = @intCast(recordId(T, name));
            const x = &@field(v, name);
            if (!isZero(@FieldType(T, name), x) or recordAlways(spec, field)) putPlain(sink, field, @FieldType(T, name), x, recordDecl(@fromBackingInt(spec.class), @fromBackingInt(field)));
        }
        return close(sink, id);
    }
    if (comptime isRun(T) and T != Slice(u8)) {
        const R = @typeInfo(@FieldType(T, "ptr")).pointer.child;
        putHeader(sink, id, .open, true, .none);
        putAttributes(sink, &.{.{ .elements, @intCast(v.len) }}, .object);
        var next: usize = 0;
        for (v.items(), 0..) |*x, at| {
            if (!writesItem(R, x)) continue;
            putPlainAt(sink, @backingInt(Tag.element), R, x, decl, if (at != next) @intCast(at) else null);
            next = at + 1;
        }
        return close(sink, id);
    }
    if (T == Path) {
        const bytes = pathBytes(sink.gpa, sink.page, v) catch null orelse return sink.refuse();
        defer sink.gpa.free(bytes);
        return putLeaf(sink, id, bytes);
    }
    const value: Value = switch (T) {
        u32 => .{ .kind = .number, .as = .{ .number = @bitCast(v.*) } },
        i32 => .{ .kind = .number, .as = .{ .number = v.* } },
        model.Color => .{ .kind = .color, .as = .{ .color = v.* } },
        model.Rect => .{ .kind = .rect, .as = .{ .rect = v.* } },
        Slice(u8) => .{ .kind = .text, .as = .{ .text = v.* } },
        Data => .{ .kind = .data, .as = .{ .data = v } },
        ?*const Object => .{ .kind = .reference, .as = .{ .reference = v.* } },
        else => .{ .kind = .number, .as = .{ .number = if (comptime isWord(T)) @bitCast(v.*) else @intCast(@backingInt(v.*)) } },
    };
    encodeValue(sink, id, value, .{ .list = decl }, null);
}

fn create(gpa: std.mem.Allocator, T: type, v: T) error{OutOfMemory}!*const T {
    const p = try gpa.create(T);
    p.* = v;
    return p;
}

/// DRAFT: Points every reference at the object it names where `point`, and makes null every heap that holds a
/// reference to no object of a heap that is not null, until no more change.
fn settle(comptime n: usize, heaps: *[n]?*const Object, fixups: []const Fixup, entries: []const Entry, comptime point: bool) void {
    var changed = true;
    while (changed) {
        changed = false;
        for (fixups) |f| {
            if (heaps[f.heap] == null) continue;
            if (f.oid == 0) {
                if (point) f.slot.* = null;
                continue;
            }
            if (find(entries, f.oid)) |target| {
                if (heaps[target.heap] != null) {
                    if (point) f.slot.* = target.object;
                    continue;
                }
            }
            heaps[f.heap] = null;
            changed = true;
        }
    }
}

/// DRAFT: The control of the front panel that `o`, a VI Server Reference or a property or invoke node, names; null
/// for any other object.
fn linkedControl(o: *const Object) ?*const Object {
    if (o.kind == .vi_server_reference) return o.as.vi_server_reference.ddo_ref;
    if (o.kind == .property_node) return o.as.property_node.ddo_ref;
    if (o.kind == .invoke_node) return o.as.invoke_node.ddo_ref;
    return null;
}

/// DRAFT: Gives each annex of the decoded `heaps` the VI Server references and the linked nodes of its control.
fn linkAnnexes(comptime n: usize, scratch: std.mem.Allocator, arena: std.mem.Allocator, heaps: *const [n]?*const Object, entries: []const Entry) error{OutOfMemory}!void {
    var annexes: std.AutoHashMapUnmanaged(*const Object, *model.Annex) = .empty;
    defer annexes.deinit(scratch);
    for (entries) |e| {
        if (e.object.kind != .annex or heaps[e.heap] == null) continue;
        try annexes.put(scratch, e.object.owner orelse continue, e.object.as.annex);
    }
    if (annexes.count() == 0) return;
    for ([_]bool{ false, true }) |fill| {
        for (entries) |e| {
            if (heaps[e.heap] == null) continue;
            const a = annexes.get(linkedControl(e.object) orelse continue) orelse continue;
            const list = if (e.object.kind == .vi_server_reference) &a.references else &a.linked_nodes;
            if (fill) @constCast(list.ptr)[list.len] = e.object;
            list.len += 1;
        }
        if (fill) break;
        var it = annexes.valueIterator();
        while (it.next()) |a| {
            inline for (.{ &a.*.references, &a.*.linked_nodes }) |list| {
                if (list.len != 0) list.* = .{ .ptr = (try arena.alloc(*const Object, list.len)).ptr, .len = 0 };
            }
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

/// DRAFT: The heaps of one document as read from the bodies of its heap resources, each by its root object, their
/// texts still in the document's code page; `check` keeps the heaps that encode back exactly.
pub fn Read(comptime n: usize) type {
    return struct {
        heaps: [n]?*const Object,
        fixups: []const Fixup,
        entries: []const Entry,
        /// DRAFT: the objects of each heap in the order the file stores them, through which parse works out
        /// the members of an object that every kind has
        order: [n][]const *Object,
        /// DRAFT: where each text of the heaps sits
        texts: []const *Slice(u8),
        /// DRAFT: where each value of a field that holds a value of its object's type sits
        typed: []const Typed,
        /// DRAFT: what the document was saved as and the heap types the heaps were read with
        saved: Saved,
        run: Slice(*const Type),
        form: Form,

        /// DRAFT: Frees the lists `decode` allocated with `gpa`.
        pub fn deinit(r: *const @This(), gpa: std.mem.Allocator) void {
            gpa.free(r.fixups);
            gpa.free(r.entries);
            gpa.free(r.texts);
            gpa.free(r.typed);
        }

        /// DRAFT: The heaps, each null where it does not encode back to exactly its body in `page`, or holds a
        /// reference to an object of a heap that is null.
        pub fn check(r: *const @This(), scratch: std.mem.Allocator, page: CodePage, bodies: [n]?[]const u8) error{OutOfMemory}![n]?*const Object {
            var heaps = r.heaps;
            var failed = false;
            for (&heaps, bodies) |*h, body| {
                const root = h.* orelse continue;
                var c: Comparer = .{ .gpa = scratch, .page = page, .heap_types = r.run, .saved = r.saved, .form = r.form, .body = body.? };
                encodeRoot(&c, root);
                if (r.form == .split) {
                    c.put(c.table.items);
                    put(&c, u32, @intCast(c.table.items.len));
                }
                if (c.same and c.at == body.?.len) continue;
                h.* = null;
                failed = true;
            }
            if (failed) settle(n, &heaps, r.fixups, r.entries, false);
            return heaps;
        }
    };
}

/// DRAFT: Reads the heaps of one document from the bodies of its heap resources, allocated with `arena`, the
/// lists of `Read` with `gpa`, which `Read.deinit` frees, and what else it works with in `scratch`, which the caller
/// frees whole, as a file `saved` as says writes them, a field that names a type naming an entry of `run`. A heap is
/// null where its body is null, does not read, or holds a reference to no object of the document or to one of a heap
/// that is null.
pub fn decode(comptime n: usize, gpa: std.mem.Allocator, scratch: std.mem.Allocator, arena: std.mem.Allocator, bodies: [n]?[]const u8, form: Form, saved: Saved, run: Slice(*const Type)) error{OutOfMemory}!Read(n) {
    var heaps: [n]?*const Object = @splat(null);
    var ranges: [n][2]usize = @splat(.{ 0, 0 });
    var d: Decoder = .{ .gpa = gpa, .bump = .{ .arena = arena }, .work = .{ .arena = scratch }, .body = &.{}, .at = 0, .saved = saved, .run = run, .form = form };
    defer {
        d.fields.deinit(gpa);
        d.items.deinit(gpa);
        d.pending.deinit(gpa);
        d.objects.deinit(gpa);
        d.fixups.deinit(gpa);
        d.texts.deinit(gpa);
        d.typed.deinit(gpa);
    }
    for (bodies, &ranges, 0..) |body, *range, k| {
        const b = body orelse continue;
        const objects = d.objects.items.len;
        defer range.* = .{ objects, d.objects.items.len };
        const fixups = d.fixups.items.len;
        const texts = d.texts.items.len;
        const typed = d.typed.items.len;
        d.which = k;
        heaps[k] = d.heap(b) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Undecodable => {
                d.objects.shrinkRetainingCapacity(objects);
                d.fixups.shrinkRetainingCapacity(fixups);
                d.texts.shrinkRetainingCapacity(texts);
                d.typed.shrinkRetainingCapacity(typed);
                continue;
            },
        };
    }
    const entries = d.objects.items;
    const all = try scratch.alloc(*Object, entries.len);
    for (all, entries) |*o, e| o.* = e.object;
    var order: [n][]const *Object = undefined;
    for (&order, ranges) |*o, r| o.* = all[r[0]..r[1]];
    std.mem.sortUnstable(Entry, entries, {}, lessOid);
    for (entries, 0..) |e, k| {
        if (k != 0 and e.oid == entries[k - 1].oid) return .{ .heaps = @splat(null), .fixups = &.{}, .entries = &.{}, .order = @splat(&.{}), .texts = &.{}, .typed = &.{}, .saved = saved, .run = run, .form = form };
    }
    settle(n, &heaps, d.fixups.items, entries, true);
    try linkAnnexes(n, scratch, arena, &heaps, entries);
    d.bump.release();
    var read: Read(n) = .{ .heaps = heaps, .fixups = &.{}, .entries = &.{}, .order = order, .texts = &.{}, .typed = &.{}, .saved = saved, .run = run, .form = form };
    errdefer read.deinit(gpa);
    read.fixups = try d.fixups.toOwnedSlice(gpa);
    read.entries = try d.objects.toOwnedSlice(gpa);
    read.texts = try d.texts.toOwnedSlice(gpa);
    read.typed = try d.typed.toOwnedSlice(gpa);
    return read;
}

const Comparer = struct {
    gpa: std.mem.Allocator,
    page: CodePage,
    heap_types: Slice(*const Type),
    saved: Saved,
    owner: ?*const Type = null,
    form: Form,
    table: std.ArrayList(u8) = .empty,
    last: [2]u32 = .{ 0, 0 },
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
    saved: Saved,
    owner: ?*const Type = null,
    form: Form,
    table: std.ArrayList(u8) = .empty,
    last: [2]u32 = .{ 0, 0 },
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

/// DRAFT: The body of the heap resource of the heap under `root` in `form`, its texts in `page`, as a file `saved` as
/// says writes it, allocated with `gpa`.
pub fn encode(gpa: std.mem.Allocator, page: CodePage, heap_types: Slice(*const Type), form: Form, saved: Saved, root: *const Object) error{ OutOfMemory, TooLarge, NotInCodePage }![]u8 {
    var a: Appender = .{ .gpa = gpa, .page = page, .heap_types = heap_types, .form = form, .saved = saved };
    errdefer a.out.deinit(gpa);
    defer a.table.deinit(gpa);
    a.put(&@as([length_len]u8, @splat(0)));
    encodeRoot(&a, root);
    if (form == .split) {
        a.put(a.table.items);
        put(&a, u32, std.math.cast(u32, a.table.items.len) orelse return error.TooLarge);
    }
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

/// DRAFT: Appends `v` to the table of a heap in the split form.
fn putHalf(sink: anytype, v: i16) void {
    var b: [2]u8 = undefined;
    std.mem.writeInt(i16, &b, v, .big);
    sink.table.appendSlice(sink.gpa, &b) catch sink.refuse();
}

/// DRAFT: Writes the attributes of a node, a uid among them that of an object or, by `run`, of a reference.
fn putAttributes(sink: anytype, attributes: []const struct { Attribute, u32 }, run: Run) void {
    sink.put(&.{@intCast(attributes.len)});
    for (attributes) |a| {
        if (a[0] == .uid and sink.form == .split) {
            const last = &sink.last[@backingInt(run)];
            const delta = @as(i64, a[1]) - last.* - 1;
            last.* = a[1];
            if (delta == 0) {
                sink.put(&.{@backingInt(Attribute.next_uid)});
                continue;
            }
            sink.put(&.{@backingInt(Attribute.uid)});
            putHalf(sink, std.math.cast(i16, delta) orelse return sink.refuse());
            continue;
        }
        if (a[0] == .index and sink.form == .split) return sink.refuse();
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
            putAttributes(sink, &.{ .{ .class, @backingInt(o.class) }, .{ .uid, o.oid } }, .object);
            const outer = sink.owner;
            sink.owner = valueTypeOf(o);
            switch (o.kind) {
                inline else => |k| putObject(sink, o, comptime members(k)),
            }
            sink.owner = outer;
            close(sink, id);
        },
        .record => {
            const r = v.as.record;
            putHeader(sink, id, .open, true, .none);
            if (index) |i| putAttributes(sink, &.{ .{ .class, @backingInt(r.class) }, .{ .index, i } }, .object) else putAttributes(sink, &.{.{ .class, @backingInt(r.class) }}, .object);
            putFields(sink, r.rest.items(), .{ .record = r.class });
            close(sink, id);
        },
        .list => {
            const l = v.as.list;
            const decl = holder.decl(id);
            putHeader(sink, id, .open, true, .none);
            putAttributes(sink, &.{.{ .elements, l.len }}, .object);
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
            putAttributes(sink, &.{.{ .uid, if (v.as.reference) |o| o.oid else 0 }}, .reference);
        },
        .boolean, .text => switch (holder.decl(id).holds) {
            .text => {
                const stored = text.fromUtf8(sink.gpa, sink.page, v.as.text.items()) catch null orelse return sink.refuse();
                putLeaf(sink, id, stored);
            },
            .typed_flat, .typed_least => sink.refuse(),
            else => putHeader(sink, id, .leaf, false, if (v.as.boolean) .set else .none),
        },
        .data => {
            const data = v.as.data;
            if (data.kind == .typed) return putLeaf(sink, id, data.as.typed.items());
            switch (holder.decl(id).holds) {
                .typed_flat => {
                    const bytes = flatBytes(sink.gpa, sink.page, sink.owner.?, data) catch null orelse return sink.refuse();
                    defer sink.gpa.free(bytes);
                    putLeaf(sink, id, bytes);
                },
                .typed_least => {
                    var b: [max_typed]u8 = undefined;
                    putLeaf(sink, id, leastBytes(sink.owner.?, data.*, &b) orelse return sink.refuse());
                },
                else => sink.refuse(),
            }
        },
        .bytes => {
            if (sink.form == .split and holder.decl(id).holds == .rect) return sink.refuse();
            putLeaf(sink, id, v.as.bytes.items());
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
            const r = v.as.rect;
            if (sink.form == .split) {
                if (holder.decl(id).holds != .rect) return sink.refuse();
                putHeader(sink, id, .leaf, false, .none);
                for ([_]i16{ r.top, r.left, r.bottom -% r.top, r.right -% r.left }) |x| putHalf(sink, x);
                return;
            }
            var b: [rect_len]u8 = undefined;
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
            std.mem.writeInt(u32, &b, v.as.color.stored() orelse return sink.refuse(), .big);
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
    eachChild(o, &m, raise);
    return m;
}

fn raise(m: *u32, child: *const Object) void {
    m.* = @max(m.*, maxOid(child));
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
        .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .type, .data => {},
    }
    return m;
}

/// DRAFT: The Pascal strings that `bytes` holds end to end, carved from `bump`, or null when they do not.
fn pascals(bump: *Bump, bytes: []const u8) error{OutOfMemory}!?[]Slice(u8) {
    var n: usize = 0;
    var at: usize = 0;
    while (at < bytes.len) : (n += 1) at += 1 + @as(usize, bytes[at]);
    if (at != bytes.len) return null;
    const all = try bump.alloc(Slice(u8), n);
    at = 0;
    for (all) |*t| {
        t.* = .of(bytes[at + 1 ..][0..bytes[at]]);
        at += 1 + @as(usize, bytes[at]);
    }
    return all;
}

/// DRAFT: A value of a field that holds a value of its object's type, before it is read against that type.
pub const Typed = struct { data: *Data, owner: *const Object, form: catalog.Field.Holds };

const extended_len = 16;
const max_typed = extended_len;

/// DRAFT: Gives every member that holds a field of `catalog.type_defaulted`, and holds no value because the file
/// stores none, the default value of its object's type, allocated in `arena`; but where the data space holds the
/// field for `version`.
pub fn fillTypeDefaults(arena: std.mem.Allocator, entries: []const Entry, version: ?Version) error{OutOfMemory}!void {
    for (entries) |e| {
        if (e.object.kind != .dco or dataSpaceHeld(e.object.class, .default_data, version)) continue;
        const v = &e.object.as.dco.default_data;
        if (eql(v.*, Data.empty)) v.* = if (typeOf(e.object)) |t| try flat.default(arena, t) else .empty;
    }
}

/// DRAFT: Moves to every constant and DCO whose value `catalog.data_space_held` holds in `space`, the data space of id
/// 0, the value the entry its td_offset names holds of it, as its const_value or default_data, leaving in the entry the
/// object that holds it.
pub fn fillDataSpaceValues(arena: std.mem.Allocator, entries: []const Entry, space: *const DataSpace, version: ?Version) error{OutOfMemory}!void {
    for (entries) |e| {
        const target = switch (e.object.kind) {
            .constant => &e.object.as.constant.const_value,
            .dco => &e.object.as.dco.default_data,
            else => continue,
        };
        if (!dataSpaceHeld(e.object.class, if (e.object.kind == .dco) .default_data else .const_value, version)) continue;
        const k = for (e.object.rest.items()) |f| {
            if (f.id == .td_offset and f.value.kind == .number) break f.value.as.number;
        } else continue;
        if (k < 0 or k >= space.values.len) continue;
        const at: usize = @intCast(k);
        const t = e.object.type_desc_index orelse continue;
        const entry_type, const v = heldOf(space, at) orelse continue;
        if (!alike(entry_type, t.*)) continue;
        // TODO: an entry of bit_11, which holds no value, read as giving the object the default value of its type;
        // not established.
        if (space.flags.items()[at].bit_11 and eql(v.*, Data.empty)) {
            target.* = try flat.default(arena, t.*);
            continue;
        }
        target.* = v.*;
        v.* = .{ .kind = .object, .as = .{ .object = e.object } };
    }
}

/// DRAFT: The type and the value entry `at` of `space` holds of its object: the entry's own, or of a panel operation
/// cluster those of the member that holds the default data of the control; null where it has none.
fn heldOf(space: *const DataSpace, at: usize) ?struct { *const Type, *Data } {
    const t = space.types.items()[at];
    const v = &@constCast(space.values.items())[at];
    if (!space.flags.items()[at].panel_operation) return .{ t, v };
    const c = types.resolved(t);
    if (c.code != .cluster or v.kind != .cluster) return null;
    for (c.as.cluster.members.items(), @constCast(v.as.cluster.items())) |member_type, *member| {
        if (std.mem.eql(u8, member_type.label.items(), catalog.default_data_member)) return .{ member_type, member };
    }
    return null;
}

/// DRAFT: Whether `a` and `b` hold the same values: one type at every level but for labels and typedefs.
fn alike(a0: *const Type, b0: *const Type) bool {
    const a = types.resolved(a0);
    const b = types.resolved(b0);
    if (a == b) return true;
    if (a.code != b.code or a.flags != b.flags) return false;
    switch (a.code) {
        .cluster => {
            const am = a.as.cluster.members.items();
            const bm = b.as.cluster.members.items();
            if (am.len != bm.len or !std.mem.eql(u8, a.unknown.items(), b.unknown.items())) return false;
            for (am, bm) |x, y| {
                if (!alike(x, y)) return false;
            }
            return true;
        },
        .array => return std.mem.eql(i32, a.as.array.dimensions.items(), b.as.array.dimensions.items()) and alike(a.as.array.element, b.as.array.element),
        else => {
            var relabeled = a.*;
            relabeled.label = b.label;
            return eql(relabeled, b.*);
        },
    }
}

/// DRAFT: The type of object `o`: what its type_desc_index names, through the bases of typedefs.
pub fn typeOf(o: *const Object) ?*const Type {
    return types.resolved((o.type_desc_index orelse return null).*);
}

/// DRAFT: The type of the values the fields of object `o` hold of its type: of an array control, its element's; of
/// a slide or gauge of several values, a cluster, its members'; else its own.
pub fn valueTypeOf(o: *const Object) ?*const Type {
    const t = typeOf(o) orelse return null;
    if (o.class == .array and t.code == .array) return types.resolved(t.as.array.element);
    if ((o.class == .slide or o.class == .gauge) and t.code == .cluster and t.as.cluster.members.len != 0) return types.resolved(t.as.cluster.members.items()[0]);
    return t;
}

const Width = struct { len: u4, signed: bool };

fn integerWidth(n: Type.Number) ?Width {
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
/// bytes of a value of `t` in that form. Its parts are allocated with `arena`, working memory with `gpa`.
pub fn typedValue(gpa: std.mem.Allocator, arena: std.mem.Allocator, page: CodePage, form: catalog.Field.Holds, t: *const Type, stored: []const u8) error{OutOfMemory}!?Data {
    if (form == .typed_flat) {
        const b = if (stored.len != 0 and std.mem.allEqual(u8, stored, 0)) stored[0 .. stored.len - 1] else stored;
        const v = try flat.read(gpa, arena, page, t, b) orelse return null;
        if (v.kind == .typed) return null;
        const back = try flatBytes(gpa, page, t, &v) orelse return null;
        defer gpa.free(back);
        return if (std.mem.eql(u8, back, stored)) v else null;
    }
    const n = t.code.number();
    const out: Data = if (integerWidth(n)) |w| blk: {
        if (stored.len == 0 or stored.len > w.len) return null;
        var v: i64 = if (@as(i8, @bitCast(stored[0])) < 0) -1 else 0;
        for (stored) |x| v = v << 8 | x;
        if (!w.signed and w.len < 8) v &= (@as(i64, 1) << (@as(u6, w.len) * 8)) - 1;
        break :blk .{ .kind = .integer, .as = .{ .integer = v } };
    } else switch (n) {
        .single => if (stored.len == 4) .{ .kind = .single, .as = .{ .single = @bitCast(std.mem.readInt(u32, stored[0..4], .big)) } } else return null,
        .double => if (stored.len == 8) .{ .kind = .double, .as = .{ .double = @bitCast(std.mem.readInt(u64, stored[0..8], .big)) } } else return null,
        .extended => if (stored.len == extended_len) .{ .kind = .extended, .as = .{ .extended = stored[0..extended_len].* } } else return null,
        else => if (t.code == .fixed_point and stored.len != 0 and stored.len <= 8) blk: {
            var v: i64 = if (@as(i8, @bitCast(stored[0])) < 0) -1 else 0;
            for (stored) |x| v = v << 8 | x;
            break :blk .{ .kind = .fixed_point, .as = .{ .fixed_point = @bitCast(v) } };
        } else return null,
    };
    var again: [max_typed]u8 = undefined;
    const back = leastBytes(t, out, &again) orelse return null;
    return if (std.mem.eql(u8, back, stored)) out else null;
}

/// DRAFT: The bytes of `v`, a value of type `t`, in a field that holds a flattened value: its flattened form, and
/// one zero byte more where those bytes are all zero; null where `v` is no value of `t` the form writes.
fn flatBytes(gpa: std.mem.Allocator, page: CodePage, t: *const Type, v: *const Data) error{OutOfMemory}!?[]u8 {
    const bytes = try flat.write(gpa, page, t, v) orelse return null;
    if (!std.mem.allEqual(u8, bytes, 0)) return bytes;
    defer gpa.free(bytes);
    const padded = try gpa.alloc(u8, bytes.len + 1);
    @memset(padded, 0);
    return padded;
}

/// DRAFT: The bytes of `v`, a number of type `t`, in a field that holds a number in the fewest bytes, written
/// to `buf`; null when `v` is not a number `t` holds.
fn leastBytes(t: *const Type, v: Data, buf: *[max_typed]u8) ?[]const u8 {
    switch (v.kind) {
        .integer => {
            const w = integerWidth(t.code.number()) orelse return null;
            const bits: u7 = @as(u7, w.len) * 8;
            var x = v.as.integer;
            if (bits < 64) {
                const shift: u6 = @intCast(64 - bits);
                x = (x << shift) >> shift;
            }
            const len = fewestBytes(x);
            var all: [8]u8 = undefined;
            std.mem.writeInt(i64, &all, x, .big);
            @memcpy(buf[0..len], all[8 - len ..]);
            return buf[0..len];
        },
        .single => {
            if (t.code.number() != .single) return null;
            std.mem.writeInt(u32, buf[0..4], @bitCast(v.as.single), .big);
            return buf[0..4];
        },
        .double => {
            if (t.code.number() != .double) return null;
            std.mem.writeInt(u64, buf[0..8], @bitCast(v.as.double), .big);
            return buf[0..8];
        },
        .extended => {
            if (t.code.number() != .extended) return null;
            buf[0..extended_len].* = v.as.extended;
            return buf[0..extended_len];
        },
        .fixed_point => {
            if (t.code != .fixed_point) return null;
            const x: i64 = @bitCast(v.as.fixed_point);
            const len = fewestBytes(x);
            var all: [8]u8 = undefined;
            std.mem.writeInt(i64, &all, x, .big);
            @memcpy(buf[0..len], all[8 - len ..]);
            return buf[0..len];
        },
        .typed, .boolean, .complex_single, .complex_double, .text, .bytes, .timestamp, .path, .refnum, .array, .cluster, .variant, .class_instance, .flattened_tag, .object, .picture => return null,
    }
}

fn putNumber(sink: anytype, id: u10, number: i32, width: catalog.Field.Width) void {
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
    "\x10\x18\x02\xfe\x01\x01\xfd\x00\x01" ++
    "\xc4\x2d\x08abcdefgh" ++
    "\x84\x28\x00\x00\x00\x0c" ++
    "\x10\x55\x01\xfb\x00\x03" ++
    "\x10\x19\x02\xfe\x00\x0b\xfd\x00\x02" ++ "\x15\xcf\x01\xfd\x00\x01" ++ "\x08\x19" ++
    "\x10\x19\x02\xfe\x01\x90\xfa\x00\x02" ++ "\xe4\x33" ++ "\x08\x19" ++
    "\x08\x55" ++
    "\x46\x6c\xff\xff" ++
    "\x24\x90\xff" ++
    "\x08\x18";

test decode {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const root = (try (try decode(1, arena.allocator(), arena.allocator(), arena.allocator(), .{example}, .whole, .{}, .empty)).check(arena.allocator(), .windows_1252, .{example}))[0].?;

    try std.testing.expectEqual(Object.Class.key_map_list, root.class);
    const fields = root.rest.items();
    try std.testing.expectEqual(4, fields.len);
    try std.testing.expectEqual(model.Rect{ .top = 0x6162, .left = 0x6364, .bottom = 0x6566, .right = 0x6768 }, root.bounds);
    try std.testing.expectEqual(12, fields[0].value.as.color.stored().?);
    const items = fields[1].value.as.list.items.items();
    try std.testing.expectEqual(3, fields[1].value.as.list.len);
    try std.testing.expectEqual(root, items[0].value.as.object.rest.items()[0].value.as.reference.?);
    try std.testing.expectEqual(root, items[0].value.as.object.owner.?);
    try std.testing.expectEqual(2, items[1].index);
    try std.testing.expect(items[1].value.as.record.rest.items()[0].value.as.boolean);
    try std.testing.expectEqualSlices(u8, "\xff\xff", fields[2].value.as.data.as.typed.items());
    try std.testing.expectEqual(-1, fields[3].value.as.number);
    try std.testing.expectEqual(null, (try decode(1, arena.allocator(), arena.allocator(), arena.allocator(), .{example[0 .. example.len - 2]}, .whole, .{}, .empty)).heaps[0]);
    try expectSplit();
}

test encode {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const root = (try decode(1, arena.allocator(), arena.allocator(), arena.allocator(), .{example}, .whole, .{}, .empty)).heaps[0].?;

    const body = try encode(arena.allocator(), .windows_1252, .empty, .whole, .{}, root);

    try std.testing.expectEqualSlices(u8, example, body);
}

const split_example = "\x00\x00\x00\x30" ++
    "\x10\x18\x02\xfe\x01\x01\xf8" ++
    "\x04\x2d" ++
    "\x10\x55\x01\xfb\x00\x01" ++
    "\x10\x19\x02\xfe\x00\x0b\xfd" ++ "\x15\xcf\x01\xfd" ++ "\x08\x19" ++
    "\x08\x55" ++
    "\x08\x18" ++
    "\x00\x01\x00\x02\x00\x0a\x00\x14" ++ "\x00\x03" ++ "\x00\x04" ++
    "\x00\x00\x00\x0c";

fn expectSplit() !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const root = (try (try decode(1, arena.allocator(), arena.allocator(), arena.allocator(), .{split_example}, .split, .{}, .empty)).check(arena.allocator(), .windows_1252, .{split_example}))[0].?;

    try std.testing.expectEqual(1, root.oid);
    try std.testing.expectEqual(model.Rect{ .top = 1, .left = 2, .bottom = 11, .right = 22 }, root.bounds);
    const element = root.rest.items()[0].value.as.list.items.items()[0].value.as.object;
    try std.testing.expectEqual(5, element.oid);
    try std.testing.expectEqual(element, element.rest.items()[0].value.as.reference.?);
    try std.testing.expectEqualSlices(u8, split_example, try encode(arena.allocator(), .windows_1252, .empty, .split, .{}, root));
    try std.testing.expectEqual(null, (try decode(1, arena.allocator(), arena.allocator(), arena.allocator(), .{split_example}, .whole, .{}, .empty)).heaps[0]);
}

/// DRAFT: Builds the body of a heap resource for the tests, node by node.
const Builder = struct {
    out: std.ArrayList(u8) = .empty,

    fn header(b: *Builder, id: u10, scope: Header.Scope, attributes: bool, content: Header.Content) !void {
        var two: [2]u8 = undefined;
        std.mem.writeInt(u16, &two, @bitCast(Header{ .id = id, .scope = scope, .attributes = attributes, .content = content }), .big);
        try b.out.appendSlice(std.testing.allocator, &two);
    }

    fn attribute(b: *Builder, a: Attribute, v: u16) !void {
        try b.out.append(std.testing.allocator, @backingInt(a));
        try b.out.appendSlice(std.testing.allocator, &.{ @intCast(v >> 8), @truncate(v) });
    }

    fn object(b: *Builder, id: u10, class: Object.Class, oid: u16) !void {
        try b.header(id, .open, true, .none);
        try b.out.append(std.testing.allocator, 2);
        try b.attribute(.class, @backingInt(class));
        try b.attribute(.uid, oid);
    }

    fn list(b: *Builder, id: catalog.FieldId, len: u16) !void {
        try b.header(@intCast(@backingInt(id)), .open, true, .none);
        try b.out.append(std.testing.allocator, 1);
        try b.attribute(.elements, len);
    }

    fn record(b: *Builder, id: u10, class: u16) !void {
        try b.header(id, .open, true, .none);
        try b.out.append(std.testing.allocator, 1);
        try b.attribute(.class, class);
    }

    fn reference(b: *Builder, id: u10, oid: u16) !void {
        try b.header(id, .leaf, true, .none);
        try b.out.append(std.testing.allocator, 1);
        try b.attribute(.uid, oid);
    }

    fn leaf(b: *Builder, id: catalog.FieldId, bytes: []const u8) !void {
        if (bytes.len > word_len) {
            try b.header(@intCast(@backingInt(id)), .leaf, false, .counted);
            try b.out.append(std.testing.allocator, @intCast(bytes.len));
        } else try b.header(@intCast(@backingInt(id)), .leaf, false, @fromBackingInt(@intCast(bytes.len)));
        try b.out.appendSlice(std.testing.allocator, bytes);
    }

    fn close(b: *Builder, id: u10) !void {
        try b.header(id, .close, false, .none);
    }

    fn body(b: *Builder) ![]u8 {
        const out = try std.testing.allocator.alloc(u8, length_len + b.out.items.len);
        std.mem.writeInt(u32, out[0..length_len], @intCast(b.out.items.len), .big);
        @memcpy(out[length_len..], b.out.items);
        b.out.deinit(std.testing.allocator);
        return out;
    }
};

test fieldsOf {
    const element = @backingInt(Tag.element);
    var b: Builder = .{};
    try b.object(@backingInt(Tag.root), .root, 1);
    try b.object(0x0f5, .frame, 2);
    try b.list(.objects, 1);
    try b.object(element, .primitive, 3);
    try b.list(.terminals, 1);
    try b.object(element, .terminal_holder, 4);
    try b.object(@intCast(@backingInt(catalog.FieldId.dco_ref)), .primitive_terminal, 5);
    try b.leaf(.term_bounds, "\x00\x01\x00\x02\x00\x03\x00\x04");
    try b.close(@intCast(@backingInt(catalog.FieldId.dco_ref)));
    try b.close(element);
    try b.close(@intCast(@backingInt(catalog.FieldId.terminals)));
    try b.leaf(.bounds, "\x00\x0a\x00\x14\x00\x2a\x00\x34");
    try b.leaf(.short_count, "\x02");
    try b.leaf(.prim_res_id, "\x04\x4e");
    try b.close(element);
    try b.close(@intCast(@backingInt(catalog.FieldId.objects)));
    try b.list(.signals, 1);
    try b.object(element, .signal, 6);
    try b.list(.terminals, 1);
    try b.reference(element, 4);
    try b.close(@intCast(@backingInt(catalog.FieldId.terminals)));
    try b.close(element);
    try b.close(@intCast(@backingInt(catalog.FieldId.signals)));
    try b.close(0x0f5);
    try b.leaf(.p_bounds, &@as([8]u8, @splat(0)));
    try b.leaf(.d_bounds, &@as([8]u8, @splat(0)));
    try b.close(@backingInt(Tag.root));
    const body = try b.body();
    defer std.testing.allocator.free(body);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const root = (try (try decode(1, arena.allocator(), arena.allocator(), arena.allocator(), .{body}, .whole, .{}, .empty)).check(arena.allocator(), .windows_1252, .{body}))[0].?;

    const frame = root.as.root.root.?.as.frame;
    const primitive = frame.objects.items()[0];
    const holder = primitive.as.primitive.node.terminals.items()[0];
    const part = holder.as.terminal_holder.dco_ref.?;
    const wire = frame.signals.items()[0].as.wire;
    try std.testing.expectEqual(Object.Kind.primitive, primitive.kind);
    try std.testing.expectEqual(model.Rect{ .top = 10, .left = 20, .bottom = 42, .right = 52 }, primitive.bounds);
    try std.testing.expectEqual(0x44e, primitive.as.primitive.prim_res_id);
    try std.testing.expectEqual(2, primitive.as.primitive.node.short_count);
    try std.testing.expectEqual(0, primitive.rest.len);
    try std.testing.expectEqual(holder, part.owner.?);
    try std.testing.expectEqual(model.Rect{ .top = 1, .left = 2, .bottom = 3, .right = 4 }, part.as.terminal.term_bounds);
    try std.testing.expectEqual(holder, wire.terminals.items()[0].?);
    var ids: [4]catalog.FieldId = undefined;
    for (try fieldsOf(arena.allocator(), .windows_1252, primitive, .whole, .{}), &ids) |f, *id| id.* = f.id;
    try std.testing.expectEqualSlices(catalog.FieldId, &.{ .terminals, .bounds, .short_count, .prim_res_id }, &ids);
    try std.testing.expectEqualSlices(u8, body, try encode(arena.allocator(), .windows_1252, .empty, .whole, .{}, root));
}

test Read {
    const element = @backingInt(Tag.element);
    const text_field: u10 = @intCast(@backingInt(catalog.FieldId.text_rec_field));
    var b: Builder = .{};
    try b.object(@backingInt(Tag.root), .control_part, 1);
    try b.record(text_field, 1);
    try b.leaf(@fromBackingInt(0x021), "\x04");
    try b.leaf(@fromBackingInt(0x022), "hello");
    try b.leaf(@fromBackingInt(0x024), "\x01\x00\x00\x00");
    try b.list(@fromBackingInt(0x025), 2);
    try b.record(element, 0);
    try b.leaf(@fromBackingInt(0x028), "\x02");
    try b.close(element);
    try b.record(element, 0);
    try b.leaf(@fromBackingInt(0x027), "\x03");
    try b.leaf(@fromBackingInt(0x029), "\x00\xff\x00\x00");
    try b.close(element);
    try b.close(0x025);
    try b.close(text_field);
    try b.close(@backingInt(Tag.root));
    const body = try b.body();
    defer std.testing.allocator.free(body);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const read = try decode(1, arena.allocator(), arena.allocator(), arena.allocator(), .{body}, .whole, .{}, .empty);
    for (read.texts) |t| t.* = .of((try text.toUtf8(arena.allocator(), .windows_1252, t.items())).?);
    const root = (try read.check(arena.allocator(), .windows_1252, .{body}))[0].?;

    const t = root.as.part.text_rec_field;
    try std.testing.expectEqual(0, root.rest.len);
    try std.testing.expectEqual(4, @as(u32, @bitCast(t.mode)));
    try std.testing.expectEqualStrings("hello", t.text.items());
    try std.testing.expectEqual(model.Color{ .kind = .transparent }, t.background_color);
    try std.testing.expectEqual(2, t.runs.len);
    try std.testing.expectEqual(model.FontRun{ .font_index = 2 }, t.runs.items()[0]);
    try std.testing.expectEqual(model.FontRun{ .start = 3, .color = .{ .kind = .rgb, .red = 255 } }, t.runs.items()[1]);
    try std.testing.expectEqualSlices(u8, body, try encode(arena.allocator(), .windows_1252, .empty, .whole, .{}, root));
}

fn expectUnfitInRest() !void {
    const text_field: u10 = @intCast(@backingInt(catalog.FieldId.text_rec_field));
    var b: Builder = .{};
    try b.object(@backingInt(Tag.root), .control_part, 1);
    try b.record(text_field, 1);
    try b.leaf(@fromBackingInt(0x022), "no mode");
    try b.close(text_field);
    try b.close(@backingInt(Tag.root));
    const body = try b.body();
    defer std.testing.allocator.free(body);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const root = (try decode(1, arena.allocator(), arena.allocator(), arena.allocator(), .{body}, .whole, .{}, .empty)).heaps[0].?;

    try std.testing.expectEqual(catalog.FieldId.text_rec_field, root.rest.items()[0].id);
    try std.testing.expectEqualSlices(u8, body, try encode(arena.allocator(), .windows_1252, .empty, .whole, .{}, root));
}

test lifts {
    const element = @backingInt(Tag.element);
    var b: Builder = .{};
    try b.object(@backingInt(Tag.root), .case_structure, 1);
    try b.list(.tunnels, 0);
    try b.close(@intCast(@backingInt(catalog.FieldId.tunnels)));
    try b.list(.select_range_list, 1);
    try b.record(element, 0x3a2);
    for ([_]u10{ 0x01f, 0x020, 0x021, 0x022, 0x023 }, [_][]const u8{ "\x00", "\x01", "\x01", "\x01", "\x01" }) |id, v| try b.leaf(@fromBackingInt(id), v);
    try b.close(element);
    try b.close(@intCast(@backingInt(catalog.FieldId.select_range_list)));
    try b.list(.select_string_list, 2);
    try b.leaf(@fromBackingInt(element), "ab");
    try b.leaf(@fromBackingInt(element), "longer");
    try b.close(@intCast(@backingInt(catalog.FieldId.select_string_list)));
    try b.close(@backingInt(Tag.root));
    const body = try b.body();
    defer std.testing.allocator.free(body);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const read = try decode(1, arena.allocator(), arena.allocator(), arena.allocator(), .{body}, .whole, .{}, .empty);
    for (read.texts) |t| t.* = .of((try text.toUtf8(arena.allocator(), .windows_1252, t.items())).?);
    const root = (try read.check(arena.allocator(), .windows_1252, .{body}))[0].?;

    const c = root.as.case_structure;
    try std.testing.expectEqual(model.CaseRange{ .low = 0, .high = 1, .low_bound = .inclusive, .high_bound = .inclusive, .frame = 1 }, c.select_range_list.items()[0]);
    try std.testing.expectEqualStrings("ab", c.select_string_list.items()[0].items());
    try std.testing.expectEqualStrings("longer", c.select_string_list.items()[1].items());
    try std.testing.expectEqualSlices(u8, body, try encode(arena.allocator(), .windows_1252, .empty, .whole, .{}, root));
    try expectUnfitInRest();
}
