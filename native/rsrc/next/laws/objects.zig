//! DRAFT: The laws of the front panel and block diagram heaps of a document.

const std = @import("std");

const internal = @import("labwright_rsrc_next");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

/// DRAFT: A field and where it sits: in which heap, and the object it is a field of, null for a field of
/// a record.
const Site = struct { panel: bool, owner: ?*const lw.Object, field: lw.Field };

/// DRAFT: Calls those of `visit.object`, `visit.field`, `visit.value`, `visit.record` and `visit.list`
/// that it declares on every part of the heaps of `doc`.
pub fn walk(doc: *const lw.Doc, visit: anytype) void {
    for ([_]?*const lw.Heap{ doc.front_panel, doc.block_diagram }, [_]bool{ true, false }) |h, panel| {
        if (h) |heap| object(heap.root, panel, visit);
    }
}

fn call(visit: anytype, comptime name: []const u8, part: anytype) void {
    if (@hasDecl(@TypeOf(visit.*), name)) @field(@TypeOf(visit.*), name)(visit, part);
}

fn object(o: *const lw.Object, panel: bool, visit: anytype) void {
    call(visit, "object", o);
    fields(o.rest.items(), panel, o, visit);
}

fn fields(all: []const lw.Field, panel: bool, owner: ?*const lw.Object, visit: anytype) void {
    for (all) |f| {
        call(visit, "field", Site{ .panel = panel, .owner = owner, .field = f });
        value(f.value, panel, visit);
    }
}

fn value(v: lw.Value, panel: bool, visit: anytype) void {
    call(visit, "value", v);
    switch (v.kind) {
        .object => object(v.as.object, panel, visit),
        .record => {
            call(visit, "record", v.as.record);
            fields(v.as.record.rest.items(), panel, null, visit);
        },
        .list => {
            call(visit, "list", v.as.list);
            for (v.as.list.items.items()) |item| value(item.value, panel, visit);
        },
        .number, .boolean, .bytes, .text, .rect, .point, .color, .reference, .typed => {},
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

/// DRAFT: Whether `site` is a field of an object of `class` in the front panel when `panel`, else in the
/// block diagram.
fn ownedBy(site: Site, panel: bool, class: lw.catalog.Class) bool {
    const owner = site.owner orelse return false;
    return site.panel == panel and owner.class == class;
}

fn printable(bytes: []const u8) bool {
    for (bytes) |ch| {
        if (ch < ' ' or ch > '~') return false;
    }
    return true;
}

const f64_len = 8;
const std_num_ids = [_]u16{ 0x220, 0x221, 0x222 };

const EightBytes = struct {
    ctx: *Ctx,

    pub fn field(s: *EightBytes, site: Site) void {
        const f = site.field;
        if (f.id == .ring_values and f.value.kind == .list) {
            for (f.value.as.list.items.items()) |item| {
                if (item.value.kind == .bytes and item.value.as.bytes.len != f64_len and item.value.as.bytes.len != 0) s.ctx.fail("an item of {d} bytes in a list ring_values", .{item.value.as.bytes.len});
            }
        }
        if (std.mem.findScalar(u16, &std_num_ids, @backingInt(f.id)) != null and f.value.kind == .record) {
            for (f.value.as.record.rest.items()) |inner| {
                if (inner.value.kind == .bytes and inner.value.as.bytes.len != f64_len and inner.value.as.bytes.len != 0) s.ctx.fail("a field of {d} bytes in a record 0x{x}", .{ inner.value.as.bytes.len, @backingInt(f.id) });
            }
        }
    }
};

const RingValues = struct {
    ctx: *Ctx,

    pub fn field(s: *RingValues, site: Site) void {
        if (site.field.id != .ring_values or site.field.value.kind != .list) return;
        const owner = site.owner orelse return s.ctx.fail("a list ring_values in a record", .{});
        if (owner.class != .enum_ring) s.ctx.fail("a list ring_values in an object of class 0x{x}", .{@backingInt(owner.class)});
    }
};

const ole_signature = "\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1";
const ole_sector = 512;
const menu_root_at = 24;
const menu_root = "\x00\x00\x00\x08Menu Bar";
const assembly_version = ", Version=";
const variant_head = 8;
const type_head_min = 4;

fn framesAsVariant(b: []const u8) bool {
    if (b.len < variant_head) return false;
    const count = std.mem.readInt(u32, b[4..8], .big);
    var at: usize = variant_head;
    for (0..count) |_| {
        if (b.len - at < 2) return false;
        const len = std.mem.readInt(u16, b[at..][0..2], .big);
        if (len < type_head_min or len > b.len - at) return false;
        at += len;
    }
    if (count == 0 or b.len - at < 4) return false;
    return std.mem.readInt(u16, b[at..][0..2], .big) == 1 and std.mem.readInt(u16, b[at + 2 ..][0..2], .big) == count - 1;
}

/// DRAFT: The fields that hold bytes of a known form, each with the class and heap of the objects that
/// hold it.
const Blobs = struct {
    ctx: *Ctx,

    fn check(s: *Blobs, site: Site, panel: bool, class: lw.catalog.Class, ok: bool, what: []const u8) void {
        if (!ownedBy(site, panel, class)) s.ctx.fail("field 0x{x} outside a {s} object of class 0x{x}", .{ @backingInt(site.field.id), if (panel) "panel" else "diagram", @backingInt(class) });
        if (!ok) s.ctx.fail("field 0x{x}: {d} bytes that are no {s}", .{ @backingInt(site.field.id), site.field.value.as.bytes.len, what });
    }

    pub fn field(s: *Blobs, site: Site) void {
        if (site.field.value.kind != .bytes) return;
        const b = site.field.value.as.bytes.items();
        switch (site.field.id) {
            .oleCompoundFile => s.check(site, true, .automation_refnum, b.len % ole_sector == 0 and std.mem.startsWith(u8, b, ole_signature), "compound file"),
            .xcontrolVariant => s.check(site, true, .xcontrol, framesAsVariant(b), "variant's types and top-level list"),
            .dotNetTypeName => s.check(site, false, .invoke_parameter0112, b.len >= 2 and b[b.len - 1] == 0 and printable(b[0 .. b.len - 1]) and std.mem.find(u8, b, assembly_version) != null, "assembly-qualified type name ended by one zero byte"),
            .xnode_terminal_text => s.check(site, false, .xnode_terminal, printable(b), "printable ASCII"),
            .menu => s.check(site, true, .connector_terminal, b.len >= menu_root_at + menu_root.len and std.mem.eql(u8, b[menu_root_at..][0..menu_root.len], menu_root), "menu with its root item at offset 24"),
            else => {},
        }
    }
};

const plot_image_fields = [_]u16{ 0x1f, 0x20, 0x21 };

const PlotImages = struct {
    ctx: *Ctx,

    pub fn field(s: *PlotImages, site: Site) void {
        if (site.field.id != .plot_image_list or site.field.value.kind != .list) return;
        if (!ownedBy(site, true, .graph)) s.ctx.fail("a list plot_image_list outside a panel object of class graph", .{});
        for (site.field.value.as.list.items.items()) |item| {
            if (!holds(item.value)) s.ctx.fail("an item of a list plot_image_list that is no record of fields 0x1f, 0x20 and 0x21", .{});
        }
    }

    fn holds(v: lw.Value) bool {
        if (v.kind != .record) return false;
        const rest = v.as.record.rest.items();
        if (rest.len != plot_image_fields.len) return false;
        for (rest, plot_image_fields) |f, id| {
            if (@backingInt(f.id) != id or (f.value.kind != .number and f.value.kind != .boolean and f.value.kind != .bytes)) return false;
        }
        return true;
    }
};

const signal_reserved_bits = 0x3000;

const SignalKinds = struct {
    ctx: *Ctx,
    reserved: bool,

    pub fn field(s: *SignalKinds, site: Site) void {
        const owner = site.owner orelse return;
        if (site.field.id != .lastSignalKind or (owner.class != .signal and owner.class != .wire) or site.field.value.kind != .number) return;
        const v = site.field.value.as.number;
        if (!s.reserved and (v < std.math.minInt(i16) or v > std.math.maxInt(u16))) s.ctx.fail("lastSignalKind {d} is wider than 16 bits", .{v});
        if (s.reserved and @as(u16, @truncate(@as(u32, @bitCast(v)))) & signal_reserved_bits != 0) s.ctx.fail("lastSignalKind {d} sets bit 12 or 13", .{v});
    }
};

const ConstValues = struct {
    ctx: *Ctx,
    panel: bool = false,

    pub fn object(s: *ConstValues, o: *const lw.Object) void {
        if (s.panel) return;
        var held: u32 = 0;
        for (o.rest.items()) |f| held += @intFromBool(f.id == .constValue);
        if (held != 0 and o.class != .constant) s.ctx.fail("a constValue on class 0x{x}", .{@backingInt(o.class)});
        if (held > 1) s.ctx.fail("{d} constValue fields on one object", .{held});
    }
};

fn visitWith(T: type) fn (*Ctx, *const lw.Doc) void {
    return struct {
        fn check(ctx: *Ctx, doc: *const lw.Doc) void {
            if (!anyHeap(ctx, doc)) return;
            var v: T = .{ .ctx = ctx };
            walk(doc, &v);
        }
    }.check;
}

fn signalKindsU16(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyHeap(ctx, doc)) return;
    var v: SignalKinds = .{ .ctx = ctx, .reserved = false };
    walk(doc, &v);
}

fn signalKindBitsClear(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyHeap(ctx, doc)) return;
    var v: SignalKinds = .{ .ctx = ctx, .reserved = true };
    walk(doc, &v);
}

fn constValuesOnConstants(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyHeap(ctx, doc)) return;
    var v: ConstValues = .{ .ctx = ctx };
    if (doc.block_diagram) |heap| object(heap.root, false, &v);
}

fn declared(holder: ?lw.catalog.Class, id: lw.catalog.FieldId) lw.catalog.Holds {
    if (holder) |class| {
        for (lw.catalog.record_fields) |f| {
            if (f.class == class and f.id == id) return f.holds;
        }
        return .number;
    }
    for (lw.catalog.fields) |f| {
        if (f.id == id) return f.holds;
    }
    return .number;
}

fn kindOf(holds: lw.catalog.Holds) lw.Value.Kind {
    return switch (holds) {
        inline else => |h| @field(lw.Value.Kind, @tagName(h)),
    };
}

const Holding = struct {
    ctx: *Ctx,

    fn fields(s: *Holding, all: []const lw.Field, holder: ?lw.catalog.Class) void {
        for (all) |f| s.value(f.value, declared(holder, f.id), f.id, holder);
    }

    fn value(s: *Holding, v: lw.Value, holds: lw.catalog.Holds, id: lw.catalog.FieldId, holder: ?lw.catalog.Class) void {
        switch (v.kind) {
            .object => return s.fields(v.as.object.rest.items(), null),
            .record => return s.fields(v.as.record.rest.items(), v.as.record.class),
            .list => {
                for (v.as.list.items.items()) |item| s.value(item.value, holds, id, holder);
                return;
            },
            .reference => return,
            .number, .boolean, .bytes, .text, .rect, .point, .color, .typed => {},
        }
        if (holds == .number) return;
        if (v.kind == kindOf(holds)) return;
        if (v.kind == .boolean) return s.ctx.fail("field 0x{x} of {s} 0x{x}, declared {t}, holds true", .{ @backingInt(id), if (holder != null) "record" else "an object", if (holder) |c| @backingInt(c) else 0, holds });
        s.ctx.fail("field 0x{x} of {s} 0x{x}, declared {t}, holds {t} of {d} bytes", .{ @backingInt(id), if (holder != null) "record" else "an object", if (holder) |c| @backingInt(c) else 0, holds, v.kind, if (v.kind == .bytes) v.as.bytes.len else 4 });
    }
};

fn declaredKindsHold(ctx: *Ctx, doc: *const lw.Doc) void {
    if (!anyHeap(ctx, doc)) return;
    var h: Holding = .{ .ctx = ctx };
    for ([_]?*const lw.Heap{ doc.front_panel, doc.block_diagram }) |heap| {
        if (heap) |present| h.fields(present.root.rest.items(), null);
    }
}

const TextsUtf8 = struct {
    ctx: *Ctx,

    pub fn value(s: *TextsUtf8, v: lw.Value) void {
        if (v.kind == .text and !std.unicode.utf8ValidateSlice(v.as.text.items())) s.ctx.fail("a text that is not UTF-8", .{});
    }
};

const rgb_max = 0xffffff;
const color_flag = 0x01000000;

const Colors = struct {
    ctx: *Ctx,

    pub fn field(s: *Colors, site: Site) void {
        const v = site.field.value;
        if (v.kind == .color and v.as.color & ~@as(u32, color_flag) > rgb_max) s.ctx.fail("field 0x{x} holds color 0x{x:0>8}", .{ @backingInt(site.field.id), v.as.color });
    }
};

pub const laws = [_]law.Spec{
    .{ .name = "colors_rgb", .statement = "every color of a field of an object is a 24-bit RGB value, with a high byte of 0 or 1", .check = .{ .document = visitWith(Colors) } },
    .{ .name = "declared_kinds_hold", .statement = "every value of a field the catalog declares to hold other than numbers is of the kind it declares", .check = .{ .document = declaredKindsHold } },
    .{ .name = "heap_texts_utf8", .statement = "every text of a document's heaps is UTF-8", .check = .{ .document = visitWith(TextsUtf8) } },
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
    .{ .name = "eight_byte_list_entries", .statement = "every bytes item of a list ring_values, and every bytes field of a record held by stdNumMin, 0x221 or stdNumInc, holds eight bytes or none", .check = .{ .document = visitWith(EightBytes) } },
    .{ .name = "ring_value_lists_in_rings", .statement = "every list ring_values is a field of an object of class enum_ring", .check = .{ .document = visitWith(RingValues) } },
    .{ .name = "known_blobs", .statement = "oleCompoundFile holds a compound file (signature D0 CF 11 E0 A1 B1 1A E1, whole 512-byte sectors) on a panel automation_refnum; xcontrolVariant frames as a flattened variant's types and top-level list on a panel xcontrol; dotNetTypeName is printable ASCII ended by one zero byte holding ', Version=' on a diagram invoke_parameter0112; xnode_terminal_text is printable ASCII on a diagram xnode_terminal; menu holds the length 8 and 'Menu Bar' at offset 24 on a panel connector_terminal", .check = .{ .document = visitWith(Blobs) } },
    .{ .name = "plot_image_lists", .statement = "every list plot_image_list is a field of a panel object of class graph, and each of its items is a record of the fields 0x1f, 0x20 and 0x21 in that order, each a number, a boolean or bytes", .check = .{ .document = visitWith(PlotImages) } },
    .{ .name = "signal_kinds_u16", .statement = "the lastSignalKind of every object of class signal or wire fits 16 bits, signed or not", .check = .{ .document = signalKindsU16 } },
    .{ .name = "signal_kind_bits_clear", .statement = "the lastSignalKind of every object of class signal or wire has bits 12 and 13 of its low 16 bits clear", .check = .{ .document = signalKindBitsClear } },
    .{ .name = "const_values_on_constants", .statement = "a block diagram object has a constValue field only if it is of class constant, and at most one", .check = .{ .document = constValuesOnConstants } },
};
