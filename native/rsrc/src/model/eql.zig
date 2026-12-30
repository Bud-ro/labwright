const std = @import("std");

const Data = @import("types.zig").Data;
const Diagram = @import("document.zig").Diagram;
const Doc = @import("document.zig").Doc;
const Link = @import("links.zig").Link;
const Llb = @import("document.zig").Llb;
const Object = tree.Object;
const Panel = @import("document.zig").Panel;
const Slice = @import("slice.zig").Slice;
const tree = @import("tree.zig");
const Type = @import("types.zig").Type;
const Value = @import("tree.zig").Value;

/// DRAFT: Whether `a` and `b` hold the same model: equal numbers, enums and booleans, equal fields, the
/// same member of a value, equal items of runs and of what pointers reach, however they are laid out in
/// memory, and objects that hold the same members and fields in depth, except that two pointers to objects
/// an object does not own are equal when they name objects of one oid.
pub fn eql(a: anytype, b: @TypeOf(a)) bool {
    const T = @TypeOf(a);
    if (T == Value) return sameValue(a, b);
    if (T == Data) return sameData(a, b);
    if (T == Type) return sameType(a, b);
    if (T == Panel or T == Diagram) return sameHeap(a, b);
    if (T == Doc) return sameDoc(a, b);
    if (T == Llb.Member) return sameMember(a, b);
    if (T == Link) return sameLink(a, b);
    if (T == *const Object) return a.oid == b.oid;
    if (T == Object.Flags) return a.word == b.word;
    switch (@typeInfo(T)) {
        .int, .bool, .@"enum" => return a == b,
        .float => |f| return @as(@Int(.unsigned, f.bits), @bitCast(a)) == @as(@Int(.unsigned, f.bits), @bitCast(b)),
        .optional => {
            if (a == null or b == null) return a == null and b == null;
            return eql(a.?, b.?);
        },
        .array => {
            for (a, b) |x, y| {
                if (!eql(x, y)) return false;
            }
            return true;
        },
        .pointer => |p| {
            if (p.size != .one) @compileError("the model holds no " ++ @typeName(T));
            return eql(a.*, b.*);
        },
        .@"struct" => |s| {
            if (@hasField(T, "ptr") and @hasField(T, "len")) {
                if (a.len != b.len) return false;
                for (a.items(), b.items()) |x, y| {
                    if (!eql(x, y)) return false;
                }
                return true;
            }
            inline for (s.field_names) |name| {
                if (!eql(@field(a, name), @field(b, name))) return false;
            }
            return true;
        },
        else => @compileError("the model holds no " ++ @typeName(T)),
    }
}

fn sameDoc(a: Doc, b: Doc) bool {
    if (a.kind != b.kind or a.code_page != b.code_page or !eql(a.icons, b.icons) or !eql(a.undecoded, b.undecoded)) return false;
    return switch (a.kind) {
        .vi, .control => eql(a.as.vi, b.as.vi),
        .llb => eql(a.as.llb, b.as.llb),
        .menu => true,
    };
}

/// DRAFT: Whether `a` and `b`, two front panels or two block diagrams, hold equal members but those parse computes,
/// the objects under their roots the same in depth.
fn sameHeap(a: anytype, b: @TypeOf(a)) bool {
    const T = @TypeOf(a);
    if (a.root == null or b.root == null) {
        if (a.root != null or b.root != null) return false;
    } else if (!sameObject(a.root.?, b.root.?)) return false;
    inline for (@typeInfo(T).@"struct".field_names) |name| {
        if (comptime tree.isComputed(T, name) or std.mem.eql(u8, name, "root")) continue;
        if (!eql(@field(a, name), @field(b, name))) return false;
    }
    return true;
}

fn sameMember(a: Llb.Member, b: Llb.Member) bool {
    if (a.id != b.id or a.kind != b.kind or !eql(a.name, b.name) or !eql(a.listing, b.listing) or !eql(a.description, b.description) or !eql(a.window_title, b.window_title)) return false;
    return switch (a.kind) {
        .doc => eql(a.as.doc, b.as.doc),
        .file => eql(a.as.file, b.as.file),
    };
}

fn sameLink(a: Link, b: Link) bool {
    if (a.kind != b.kind or !eql(a.name, b.name) or !eql(a.path, b.path) or a.unknown_flags != b.unknown_flags) return false;
    return switch (a.kind.holds()) {
        inline else => |h| if (h == .none) true else eql(@field(a.as, @tagName(h)), @field(b.as, @tagName(h))),
    };
}

fn sameValue(a: Value, b: Value) bool {
    if (a.kind != b.kind) return false;
    switch (a.kind) {
        .reference => {
            const x = a.as.reference orelse return b.as.reference == null;
            const y = b.as.reference orelse return false;
            return x.oid == y.oid;
        },
        .object => return sameObject(a.as.object, b.as.object),
        inline .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .record, .list, .type, .data => |k| return eql(@field(a.as, @tagName(k)), @field(b.as, @tagName(k))),
    }
}

fn sameData(a: Data, b: Data) bool {
    if (a.kind != b.kind) return false;
    switch (a.kind) {
        .object => return sameObject(a.as.object, b.as.object),
        inline .typed, .boolean, .integer, .single, .double, .extended, .complex_single, .complex_double, .text, .bytes, .timestamp, .path, .refnum, .array, .cluster, .variant, .class_instance, .flattened_tag, .fixed_point, .picture => |k| return eql(@field(a.as, @tagName(k)), @field(b.as, @tagName(k))),
    }
}

/// DRAFT: Whether `a` and `b` are the same object in depth: the same class, oid, members and fields, the
/// objects each owns the same in depth, and those it names but does not own of one oid.
fn sameObject(a: *const Object, b: *const Object) bool {
    if (a.class != b.class or a.kind != b.kind or a.oid != b.oid) return false;
    if (!eql(a.obj_flags, b.obj_flags) or !eql(a.bounds, b.bounds) or !eql(a.type_desc_index, b.type_desc_index) or !eql(a.owner, b.owner)) return false;
    if (a.rest.len != b.rest.len) return false;
    for (a.rest.items(), b.rest.items()) |x, y| {
        if (x.id != y.id or !sameValue(x.value, y.value)) return false;
    }
    switch (a.kind) {
        inline else => |k| {
            if (comptime k == .other) return true;
            return sameMembers(a, b, @field(a.as, @tagName(k)).*, @field(b.as, @tagName(k)).*);
        },
    }
}

fn sameMembers(a: *const Object, b: *const Object, x: anytype, y: @TypeOf(x)) bool {
    const S = @TypeOf(x);
    inline for (@typeInfo(S).@"struct".field_names) |name| {
        const T = @FieldType(S, name);
        const p = @field(x, name);
        const q = @field(y, name);
        const stored = !tree.isComputed(S, name);
        const same = switch (T) {
            ?*const Object => if (stored) sameHeld(a, b, p, q) else eql(p, q),
            Slice(*const Object), Slice(?*const Object) => all: {
                if (p.len != q.len) break :all false;
                for (p.items(), q.items()) |c, d| {
                    if (!(if (stored) sameHeld(a, b, c, d) else eql(c, d))) break :all false;
                }
                break :all true;
            },
            tree.Node, tree.Structure, tree.Terminal => sameMembers(a, b, p, q),
            else => eql(p, q),
        };
        if (!same) return false;
    }
    return true;
}

/// DRAFT: Whether `p`, held by `a`, and `q`, held by `b`, are the same: in depth where `a` owns `p`, else of
/// one oid.
fn sameHeld(a: *const Object, b: *const Object, p: ?*const Object, q: ?*const Object) bool {
    const x = p orelse return q == null;
    const y = q orelse return false;
    if (x.owner != a) return y.owner != b and x.oid == y.oid;
    return y.owner == b and sameObject(x, y);
}

fn sameType(a: Type, b: Type) bool {
    if (a.code != b.code or a.flags != b.flags or !eql(a.label, b.label) or !eql(a.unknown, b.unknown)) return false;
    return switch (a.code.shape()) {
        .none, .unknown => true,
        .refnum => sameRefnum(a.as.refnum, b.as.refnum),
        inline .numeric, .unit, .enumeration, .string, .poly, .tag, .array, .cluster, .function, .measure, .pointer, .block, .block_of, .typedef, .fixed_point => |s| eql(@field(a.as, @tagName(s)), @field(b.as, @tagName(s))),
    };
}

fn sameRefnum(a: Type.Refnum, b: Type.Refnum) bool {
    if (a.kind != b.kind or !eql(a.clients, b.clients)) return false;
    return switch (a.kind.layout().holds) {
        .none => true,
        inline .control, .class, .event_registration, .dot_net, .auto_ref, .tag => |h| eql(@field(a.as, @tagName(h)), @field(b.as, @tagName(h))),
    };
}

test eql {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const container = @import("../rsrc/container.zig");
    const file = try container.write(a, .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "a.vi", .body = "abc" }});
    const other = try container.write(a, .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "a.vi", .body = "abd" }});

    const first = try Doc.parse(std.testing.allocator, a, file, .rsrc);
    const second = try Doc.parse(std.testing.allocator, a, file, .rsrc);
    const third = try Doc.parse(std.testing.allocator, a, other, .rsrc);

    try std.testing.expect(eql(first, second));
    try std.testing.expect(!eql(first, third));
    try expectDeep();
}

fn expectDeep() !void {
    var node_members: tree.Node = .{};
    var other_members: tree.Node = .{};
    var node: Object = .{ .class = .bundle, .kind = .node, .oid = 2, .owner = null, .as = .{ .node = &node_members }, .rest = .empty };
    var moved = node;
    moved.as = .{ .node = &other_members };
    moved.bounds = .{ .top = 1 };
    const one = [_]*const Object{&node};
    const two = [_]*const Object{&moved};
    var frame_one: tree.Frame = .{ .objects = .of(&one) };
    var frame_two: tree.Frame = .{ .objects = .of(&two) };
    const first: Object = .{ .class = .frame, .kind = .frame, .oid = 1, .owner = null, .as = .{ .frame = &frame_one }, .rest = .empty };
    const second: Object = .{ .class = .frame, .kind = .frame, .oid = 1, .owner = null, .as = .{ .frame = &frame_two }, .rest = .empty };
    node.owner = &first;
    moved.owner = &second;

    try std.testing.expect(!eql(Diagram{ .root = &first }, Diagram{ .root = &second }));

    moved.bounds = .{};
    try std.testing.expect(eql(Diagram{ .root = &first }, Diagram{ .root = &second }));
}
