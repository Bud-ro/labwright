//! DRAFT: The laws of the front panel and block diagram heaps of a document.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

/// DRAFT: A field and where it sits: in which heap, and the object it is a field of, null for a field of
/// a record.
const Site = struct { panel: bool, owner: ?*const lw.tree.Object, field: lw.tree.Field };

/// DRAFT: An object, its fields as the file stores them, and the object whose field holds it.
pub const Held = struct { object: *const lw.tree.Object, fields: []const lw.tree.Field, holder: ?*const lw.tree.Object };

/// DRAFT: Calls those of `visit.object`, `visit.field`, `visit.value`, `visit.record` and `visit.list`
/// that it declares on every part of the heaps of `vi`, the VI of `doc`.
pub fn walk(gpa: std.mem.Allocator, doc: *const lw.Doc, vi: *const lw.Vi, visit: anytype) void {
    var depths: law.Depths = .{ .gpa = gpa, .doc = doc };
    defer depths.deinit();
    const w: Walker = .{ .depths = &depths };
    for (law.roots(vi), [_]bool{ true, false }) |root, panel| {
        if (root) |r| w.object(r, null, panel, 0, visit);
    }
}

fn call(visit: anytype, comptime name: []const u8, part: anytype) void {
    if (@hasDecl(@TypeOf(visit.*), name)) @field(@TypeOf(visit.*), name)(visit, part);
}

const Walker = struct {
    depths: *law.Depths,

    fn object(w: Walker, o: *const lw.tree.Object, holder: ?*const lw.tree.Object, panel: bool, depth: usize, visit: anytype) void {
        const all = w.depths.fields(depth, o);
        call(visit, "object", Held{ .object = o, .fields = all, .holder = holder });
        w.fields(all, panel, o, o, depth, visit);
    }

    fn fields(w: Walker, all: []const lw.tree.Field, panel: bool, owner: ?*const lw.tree.Object, holder: *const lw.tree.Object, depth: usize, visit: anytype) void {
        for (all) |f| {
            call(visit, "field", Site{ .panel = panel, .owner = owner, .field = f });
            w.value(f.value, panel, holder, depth, visit);
        }
    }

    fn value(w: Walker, v: lw.tree.Value, panel: bool, holder: *const lw.tree.Object, depth: usize, visit: anytype) void {
        call(visit, "value", v);
        switch (v.kind) {
            .object => w.object(v.as.object, holder, panel, depth + 1, visit),
            .record => {
                call(visit, "record", v.as.record);
                w.fields(v.as.record.rest.items(), panel, null, holder, depth, visit);
            },
            .list => {
                call(visit, "list", v.as.list);
                for (v.as.list.items.items()) |item| w.value(item.value, panel, holder, depth, visit);
            },
            .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .type, .data => {},
        }
    }
};

fn undecodedNone(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    var any = false;
    for (doc.undecoded.items()) |r| {
        const heap = for ([_][]const u8{ "FPHb", "BDHb", "FPHc", "BDHc" }) |t| {
            if (std.mem.eql(u8, &r.tag, t)) break true;
        } else false;
        if (!heap) continue;
        any = true;
        ctx.fail("{s} {d} is undecoded", .{ &r.tag, r.id });
    }
    if (!any and !law.anyHeap(vi)) ctx.skip();
}

const Oids = struct {
    gpa: std.mem.Allocator,
    seen: std.AutoHashMapUnmanaged(u32, *const lw.tree.Object) = .empty,
    duplicates: u32 = 0,

    pub fn object(s: *Oids, held: Held) void {
        const slot = s.seen.getOrPut(s.gpa, held.object.oid) catch law.oom();
        if (slot.found_existing) s.duplicates += 1 else slot.value_ptr.* = held.object;
    }
};

fn oidsUnique(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    var oids: Oids = .{ .gpa = ctx.gpa };
    defer oids.seen.deinit(ctx.gpa);
    walk(ctx.gpa, doc, vi, &oids);
    if (oids.duplicates != 0) ctx.fail("{d} objects share the oid of another", .{oids.duplicates});
}

const Count = struct {
    objects: usize = 0,

    pub fn object(s: *Count, _: Held) void {
        s.objects += 1;
    }
};

fn childrenOwned(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    var count: Count = .{};
    walk(ctx.gpa, doc, vi, &count);
    var reached: usize = 0;
    var stack: std.ArrayList(*const lw.tree.Object) = .empty;
    defer stack.deinit(ctx.gpa);
    for (law.roots(vi)) |root| {
        stack.append(ctx.gpa, root orelse continue) catch law.oom();
    }
    while (stack.pop()) |o| {
        reached += 1;
        for (o.children.items()) |c| {
            if (c.owner != o) ctx.fail("object {d} lists object {d}, whose owner it is not, as a child", .{ o.oid, c.oid });
            stack.append(ctx.gpa, c) catch law.oom();
        }
    }
    if (reached != count.objects) ctx.fail("the children reach {d} objects of the {d} the heaps hold", .{ reached, count.objects });
}

const References = struct {
    oids: *const Oids,
    ctx: *Ctx,
    null_ones: u32 = 0,

    pub fn value(s: *References, v: lw.tree.Value) void {
        if (v.kind != .reference) return;
        const target = v.as.reference orelse {
            s.null_ones += 1;
            return;
        };
        if (s.oids.seen.get(target.oid) != target) s.ctx.fail("a reference names oid {d}, no object of the document", .{target.oid});
    }
};

fn referencesResolve(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    var oids: Oids = .{ .gpa = ctx.gpa };
    defer oids.seen.deinit(ctx.gpa);
    walk(ctx.gpa, doc, vi, &oids);
    var refs: References = .{ .oids = &oids, .ctx = ctx };
    walk(ctx.gpa, doc, vi, &refs);
}

const Names = struct {
    gpa: std.mem.Allocator,
    unnamed: std.AutoHashMapUnmanaged(u16, void) = .empty,
    classes: bool,

    fn note(s: *Names, code: u16, named: bool) void {
        if (!named) s.unnamed.put(s.gpa, code, {}) catch law.oom();
    }
    pub fn object(s: *Names, held: Held) void {
        if (s.classes) return s.note(@backingInt(held.object.class), std.enums.tagName(lw.tree.Object.Class, held.object.class) != null);
        for (held.fields) |f| s.note(@backingInt(f.id), std.enums.tagName(lw.catalog.FieldId, f.id) != null);
    }
};

fn names(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi, classes: bool) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    var n: Names = .{ .gpa = ctx.gpa, .classes = classes };
    defer n.unnamed.deinit(ctx.gpa);
    walk(ctx.gpa, doc, vi, &n);
    var it = n.unnamed.keyIterator();
    while (it.next()) |code| ctx.fail("{s} 0x{x:0>3} is not named in the catalog", .{ if (classes) "class" else "field", code.* });
}

fn classesNamed(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    names(ctx, doc, vi, true);
}

fn fieldIdsNamed(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    names(ctx, doc, vi, false);
}

const Lists = struct {
    ctx: *Ctx,

    pub fn list(s: *Lists, l: *const lw.tree.Value.List) void {
        var next: u32 = 0;
        for (l.items.items()) |item| {
            if (item.index < next) s.ctx.fail("a list item of index {d} follows one of index {d}", .{ item.index, next - 1 });
            next = item.index + 1;
        }
        if (next > l.len) s.ctx.fail("a list of length {d} holds an item of index {d}", .{ l.len, next - 1 });
    }
};

fn listItemsInRange(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    var lists: Lists = .{ .ctx = ctx };
    walk(ctx.gpa, doc, vi, &lists);
}

fn rootsAreRoots(ctx: *Ctx, _: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    for (law.roots(vi)) |r| {
        const root = r orelse continue;
        if (root.class != .root) ctx.fail("a heap's root is of class 0x{x:0>4}", .{@backingInt(root.class)});
    }
}

/// DRAFT: Whether `site` is a field of an object of `class` in the front panel when `panel`, else in the
/// block diagram.
fn ownedBy(site: Site, panel: bool, class: lw.tree.Object.Class) bool {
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

    fn check(s: *Blobs, site: Site, panel: bool, class: lw.tree.Object.Class, ok: bool, what: []const u8) void {
        if (!ownedBy(site, panel, class)) s.ctx.fail("field 0x{x} outside a {s} object of class 0x{x}", .{ @backingInt(site.field.id), if (panel) "panel" else "diagram", @backingInt(class) });
        if (!ok) s.ctx.fail("field 0x{x}: {d} bytes that are no {s}", .{ @backingInt(site.field.id), site.field.value.as.bytes.len, what });
    }

    pub fn field(s: *Blobs, site: Site) void {
        if (site.field.value.kind != .bytes) return;
        const b = site.field.value.as.bytes.items();
        switch (site.field.id) {
            .ole_compound_file => s.check(site, true, .automation_refnum, b.len % ole_sector == 0 and std.mem.startsWith(u8, b, ole_signature), "compound file"),
            .xcontrol_variant => s.check(site, true, .xcontrol, framesAsVariant(b), "variant's types and top-level list"),
            .dot_net_type_name => s.check(site, false, .invoke_parameter0112, b.len >= 2 and b[b.len - 1] == 0 and printable(b[0 .. b.len - 1]) and std.mem.find(u8, b, assembly_version) != null, "assembly-qualified type name ended by one zero byte"),
            .xnode_terminal_text => s.check(site, false, .xnode_terminal, printable(b), "printable ASCII"),
            .run_time_menu => s.check(site, true, .annex, b.len >= menu_root_at + menu_root.len and std.mem.eql(u8, b[menu_root_at..][0..menu_root.len], menu_root), "menu with its root item at offset 24"),
            else => {},
        }
    }
};

fn textual(bytes: []const u8) bool {
    for (bytes) |ch| {
        if (ch < ' ' and ch != '\t' and ch != '\n' and ch != '\r') return false;
    }
    return true;
}

const TipTexts = struct {
    ctx: *Ctx,

    pub fn object(s: *TipTexts, h: Held) void {
        if (h.object.kind != .tip_strip) return;
        for (h.object.as.tip_strip.tip_texts.items(), 0..) |t, k| {
            if (!textual(t.items())) s.ctx.fail("text {d} of the tip strip {d} holds a control character", .{ k, h.object.oid });
        }
    }
};

const plot_class = 0x396;
const plot_name = 0x027;

const PlotNames = struct {
    ctx: *Ctx,

    pub fn record(s: *PlotNames, r: *const lw.tree.Record) void {
        if (@backingInt(r.class) != plot_class) return;
        for (r.rest.items()) |f| {
            if (@backingInt(f.id) != plot_name) continue;
            const t = if (f.value.kind == .text) f.value.as.text.items() else return s.ctx.fail("a plot name of kind {t}", .{f.value.kind});
            const clean = for (t) |ch| {
                if (ch < ' ' or ch == 0x7f) break false;
            } else true;
            if (t.len == 0 or !clean) s.ctx.fail("the plot name '{s}'", .{t});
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

    fn holds(v: lw.tree.Value) bool {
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
        if (site.field.id != .last_signal_kind or (owner.class != .signal and owner.class != .source_node) or site.field.value.kind != .number) return;
        const v = site.field.value.as.number;
        if (!s.reserved and (v < std.math.minInt(i16) or v > std.math.maxInt(u16))) s.ctx.fail("last_signal_kind {d} is wider than 16 bits", .{v});
        if (s.reserved and @as(u16, @truncate(@as(u32, @bitCast(v)))) & signal_reserved_bits != 0) s.ctx.fail("last_signal_kind {d} sets bit 12 or 13", .{v});
    }
};

const ConstValues = struct {
    ctx: *Ctx,

    pub fn object(s: *ConstValues, h: Held) void {
        var held: u32 = 0;
        for (h.fields) |f| held += @intFromBool(f.id == .const_value);
        if (held != 0 and h.object.class != .constant) s.ctx.fail("a const_value on class 0x{x}", .{@backingInt(h.object.class)});
        if (held > 1) s.ctx.fail("{d} const_value fields on one object", .{held});
    }
};

fn visitWith(T: type) fn (*Ctx, *const lw.Doc, *const lw.Vi) void {
    return struct {
        fn check(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
            if (!law.anyHeap(vi)) return ctx.skip();
            var v: T = .{ .ctx = ctx };
            walk(ctx.gpa, doc, vi, &v);
        }
    }.check;
}

fn signalKindsU16(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    var v: SignalKinds = .{ .ctx = ctx, .reserved = false };
    walk(ctx.gpa, doc, vi, &v);
}

fn signalKindBitsClear(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    var v: SignalKinds = .{ .ctx = ctx, .reserved = true };
    walk(ctx.gpa, doc, vi, &v);
}

fn constValuesOnConstants(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    var v: ConstValues = .{ .ctx = ctx };
    var depths: law.Depths = .{ .gpa = ctx.gpa, .doc = doc };
    defer depths.deinit();
    const w: Walker = .{ .depths = &depths };
    if (vi.block_diagram.root) |root| w.object(root, null, false, 0, &v);
}

fn declared(holder: ?lw.tree.Object.Class, id: lw.catalog.FieldId) lw.catalog.Field.Holds {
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

fn kindOf(holds: lw.catalog.Field.Holds) lw.tree.Value.Kind {
    return switch (holds) {
        .typed_least, .typed_flat => .data,
        inline .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .type => |h| @field(lw.tree.Value.Kind, @tagName(h)),
    };
}

fn least(kind: lw.types.Data.Kind) bool {
    return kind == .typed or kind == .integer or kind == .single or kind == .double or kind == .extended or kind == .fixed_point;
}

const Holding = struct {
    ctx: *Ctx,
    depths: *law.Depths,
    typeless: bool,
    split: bool,

    fn fields(s: *Holding, all: []const lw.tree.Field, holder: ?lw.tree.Object.Class, depth: usize) void {
        for (all) |f| s.value(f.value, declared(holder, f.id), f.id, holder, depth);
    }

    fn value(s: *Holding, v: lw.tree.Value, holds: lw.catalog.Field.Holds, id: lw.catalog.FieldId, holder: ?lw.tree.Object.Class, depth: usize) void {
        switch (v.kind) {
            .object => return s.fields(s.depths.fields(depth + 1, v.as.object), null, depth + 1),
            .record => return s.fields(v.as.record.rest.items(), v.as.record.class, depth),
            .list => {
                for (v.as.list.items.items()) |item| s.value(item.value, holds, id, holder, depth);
                return;
            },
            .reference => return,
            .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .type, .data => {},
        }
        if (holds == .number) return;
        if (v.kind == kindOf(holds) and (holds != .typed_least or least(v.as.data.kind))) return;
        if (holds == .type and v.kind == .number and (s.typeless or s.split and v.as.number == 0)) return;
        if (holds == .typed_flat and v.kind != .number and v.kind != .bytes) return;
        if (v.kind == .boolean) return s.ctx.fail("field 0x{x} of {s} 0x{x}, declared {t}, holds true", .{ @backingInt(id), if (holder != null) "record" else "an object", if (holder) |c| @backingInt(c) else 0, holds });
        s.ctx.fail("field 0x{x} of {s} 0x{x}, declared {t}, holds {t} of {d} bytes", .{ @backingInt(id), if (holder != null) "record" else "an object", if (holder) |c| @backingInt(c) else 0, holds, v.kind, if (v.kind == .bytes) v.as.bytes.len else 4 });
    }
};

fn declaredKindsHold(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (!law.anyHeap(vi)) return ctx.skip();
    var depths: law.Depths = .{ .gpa = ctx.gpa, .doc = doc };
    defer depths.deinit();
    var h: Holding = .{ .ctx = ctx, .depths = &depths, .typeless = vi.types.list.len == 0, .split = vi.heap_form == .split };
    for (law.roots(vi)) |root| {
        if (root) |r| h.fields(depths.fields(0, r), null, 0);
    }
}

const TextsUtf8 = struct {
    ctx: *Ctx,

    pub fn value(s: *TextsUtf8, v: lw.tree.Value) void {
        if (v.kind == .text and !std.unicode.utf8ValidateSlice(v.as.text.items())) s.ctx.fail("a text that is not UTF-8", .{});
    }
};

const font_run_class = 0x000;

const Colors = struct {
    ctx: *Ctx,
    class: ?lw.tree.Object.Class = null,

    pub fn record(s: *Colors, r: *const lw.tree.Record) void {
        s.class = r.class;
    }

    pub fn field(s: *Colors, site: Site) void {
        const id = site.field.id;
        const holds_color = if (site.owner != null)
            std.mem.findScalar(lw.catalog.FieldId, &held_colors, id) != null
        else
            s.class != null and @backingInt(s.class.?) == font_run_class and id == .text_color;
        if (holds_color and site.field.value.kind != .color) s.ctx.fail("field 0x{x} holds {t}", .{ @backingInt(id), site.field.value.kind });
    }
};

const held_colors = [_]lw.catalog.FieldId{ .background_color, .border_color, .content_color, .fg_color, .struct_color };

const HeldColors = struct {
    ctx: *Ctx,

    pub fn object(s: *HeldColors, held: Held) void {
        for (held.object.rest.items()) |f| {
            if (std.mem.findScalar(lw.catalog.FieldId, &held_colors, f.id) != null) s.ctx.fail("{t} {d} keeps {t} in rest", .{ held.object.class, held.object.oid, f.id });
        }
    }
};

const ComputedFields = struct {
    ctx: *Ctx,

    pub fn object(s: *ComputedFields, held: Held) void {
        const o = held.object;
        for (o.rest.items()) |f| {
            for (lw.catalog.computed) |c| {
                if (f.id == c.field and std.mem.findScalar(lw.tree.Object.Class, c.classes, o.class) != null) s.ctx.fail("{t} {d} keeps {t} in rest", .{ o.class, o.oid, f.id });
            }
        }
    }
};

const AnnexCounts = struct {
    ctx: *Ctx,

    pub fn object(s: *AnnexCounts, held: Held) void {
        const o = held.object;
        for (o.rest.items()) |f| {
            if (f.id == .ref_list_length or f.id == .h_grow_node_list_length) s.ctx.fail("{t} {d} keeps {t} in rest", .{ o.class, o.oid, f.id });
        }
        if (o.kind != .annex) return;
        const a = o.as.annex;
        for (a.local_variables.items()) |v| {
            if (v.kind != .variable or v.as.variable.ddo_ref != o.owner) s.ctx.fail("annex {d} lists object {d} as a local variable of its control", .{ o.oid, v.oid });
        }
        for (a.linked_nodes.items()) |n| {
            const control = switch (n.kind) {
                .property_node => n.as.property_node.ddo_ref,
                .invoke_node => n.as.invoke_node.ddo_ref,
                else => null,
            };
            if (control == null or control != o.owner) s.ctx.fail("annex {d} lists object {d} as a node linked to its control", .{ o.oid, n.oid });
        }
    }
};

const DcoLists = struct {
    ctx: *Ctx,

    pub fn object(s: *DcoLists, held: Held) void {
        const o = held.object;
        if (!o.kind.is(lw.tree.Node)) return;
        const list = o.as.node.dco_list.items();
        var next: usize = 0;
        for (o.as.node.terminals.items()) |h| {
            if (next < list.len and h.kind == .terminal_holder and h.as.terminal_holder.dco_ref == list[next]) next += 1;
        }
        if (next != list.len) s.ctx.fail("{t} {d}: item {d} of its dco_list is no later terminal of its terminal holders", .{ o.class, o.oid, next });
    }
};

const PanelSavedSize = struct {
    ctx: *Ctx,

    pub fn object(s: *PanelSavedSize, held: Held) void {
        const o = held.object;
        if (o.class != .panel_root) return;
        for (o.rest.items()) |f| {
            if (f.id != .saved_size) continue;
            const b = o.bounds;
            const sized: lw.tree.Rect = .{ .top = 0, .left = 0, .bottom = b.bottom - b.top, .right = b.right - b.left };
            if (f.value.kind != .rect or !std.meta.eql(f.value.as.rect, sized)) s.ctx.fail("panel root {d} keeps a saved_size other than its bounds moved to 0, 0", .{o.oid});
        }
    }
};

const ShownItems = struct {
    ctx: *Ctx,

    pub fn object(s: *ShownItems, held: Held) void {
        const o = held.object;
        const items = switch (o.class) {
            .item_list => o.as.part.buf_value.len,
            .terminal_cluster => o.as.picture_item_part.images.len,
            else => return,
        };
        const shown = o.as.part.index;
        if (shown < 0 or shown >= items) s.ctx.fail("{t} {d} of {t} shows item {d} of {d}", .{ o.class, o.oid, o.owner.?.class, shown, items });
    }
};

fn sameShape(a0: *const lw.types.Type, b0: *const lw.types.Type) bool {
    const a = lw.types.resolved(a0);
    const b = lw.types.resolved(b0);
    if (a.code != b.code) return false;
    switch (a.code.shape()) {
        .array => return a.as.array.dimensions.len == b.as.array.dimensions.len and sameShape(a.as.array.element, b.as.array.element),
        .cluster => {
            const am = a.as.cluster.members.items();
            const bm = b.as.cluster.members.items();
            if (am.len != bm.len) return false;
            for (am, bm) |x, y| {
                if (!sameShape(x, y)) return false;
            }
            return true;
        },
        else => return true,
    }
}

const PropertyTypes = struct {
    ctx: *Ctx,

    pub fn object(s: *PropertyTypes, held: Held) void {
        const o = held.object;
        if (o.class != .property_terminal) return;
        const items = o.as.terminal.property_items.items();
        if (items.len == 0 or items[items.len - 1].kind != .property_item) return;
        const last = items[items.len - 1].as.property_item;
        const want = (o.type_desc_index orelse return).*;
        const got = (last.data_type_desc orelse return).*;
        if (!sameShape(got, want)) s.ctx.fail("the last property of terminal {d}, {s}, is of type code 0x{x:0>2}, the terminal of 0x{x:0>2}", .{ o.oid, last.prop_item_name.items(), @backingInt(lw.types.resolved(got).code), @backingInt(lw.types.resolved(want).code) });
    }
};

const IndexValues = struct {
    ctx: *Ctx,

    pub fn object(s: *IndexValues, held: Held) void {
        const o = held.object;
        for (o.rest.items()) |f| {
            if (f.id == .index_values) s.ctx.fail("{t} {d} keeps index_values in rest", .{ o.class, o.oid });
        }
        if (o.class != .array) return;
        const t = (o.type_desc_index orelse return).*.resolved;
        if (t.code.shape() != .array) return s.ctx.fail("array {d} is of type code 0x{x:0>2}", .{ o.oid, @backingInt(t.code) });
        const n = o.as.control.index_values.len;
        if (n != 0 and n != t.as.array.dimensions.len) s.ctx.fail("array {d} of {d} dimensions holds {d} index values", .{ o.oid, t.as.array.dimensions.len, n });
    }
};

const NamedTypes = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,
    lowest: ?usize = null,

    pub fn value(s: *NamedTypes, v: lw.tree.Value) void {
        if (v.kind != .type) return;
        const run = s.vi.types.heap;
        const at = (@intFromPtr(v.as.type) -% @intFromPtr(run.ptr)) / @sizeOf(*const lw.types.Type);
        if (at >= run.len) return s.ctx.fail("a field names an entry outside the heap types", .{});
        s.lowest = @min(s.lowest orelse at, at);
    }
};

fn typesInRun(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.types.list.len == 0 or !law.anyHeap(vi)) return ctx.skip();
    var v: NamedTypes = .{ .ctx = ctx, .vi = vi };
    walk(ctx.gpa, doc, vi, &v);
    if (v.lowest) |l| {
        if (l != 0 and vi.heap_form == .whole) ctx.fail("the first heap type the heaps name is entry {d} of the run", .{l});
    }
}

/// DRAFT: The first object of class `class` under `o`, depth first, those of `rest` first.
fn firstUnder(o: *const lw.tree.Object, class: lw.tree.Object.Class) ?*const lw.tree.Object {
    for (o.rest.items()) |f| {
        if (firstIn(f.value, class)) |found| return found;
    }
    var find: Find = .{ .class = class };
    internal.rsrc.heap.eachChild(o, &find, Find.visit);
    return find.found;
}

const Find = struct {
    class: lw.tree.Object.Class,
    found: ?*const lw.tree.Object = null,

    fn visit(f: *Find, child: *const lw.tree.Object) void {
        if (f.found == null) f.found = if (child.class == f.class) child else firstUnder(child, f.class);
    }
};

fn firstIn(v: lw.tree.Value, class: lw.tree.Object.Class) ?*const lw.tree.Object {
    switch (v.kind) {
        .object => return if (v.as.object.class == class) v.as.object else firstUnder(v.as.object, class),
        .record => for (v.as.record.rest.items()) |f| {
            if (firstIn(f.value, class)) |found| return found;
        },
        .list => for (v.as.list.items.items()) |item| {
            if (firstIn(item.value, class)) |found| return found;
        },
        .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .type, .data => {},
    }
    return null;
}

fn fieldOf(o: *const lw.tree.Object, id: lw.catalog.FieldId) ?lw.tree.Value {
    for (o.rest.items()) |f| {
        if (f.id == id) return f.value;
    }
    return null;
}

const Ring = struct { values: []const lw.types.Data, items: usize, shown: ?i32 };

fn ringOf(checked: ?*Ctx, ring: *const lw.tree.Object) Ring {
    var out: Ring = .{ .values = if (ring.kind == .control) ring.as.control.ring_values.items() else &.{}, .items = 0, .shown = null };
    if (firstUnder(ring, .item_list)) |list| {
        if (list.kind == .part) out.items = list.as.part.buf_value.len;
        if (list.kind == .part) out.shown = list.as.part.index;
    }
    if (out.values.len == 0) return out;
    const double = if (objectType(ring)) |t| t.code == .dbl else false;
    for (out.values) |v| {
        const want: lw.types.Data.Kind = if (double) .double else .integer;
        if (v.kind != want) if (checked) |ctx| ctx.fail("a ring value of kind {t} in a ring of type DBL {}", .{ v.kind, double });
    }
    if (out.values.len != out.items) if (checked) |ctx| ctx.fail("{d} values for {d} items", .{ out.values.len, out.items });
    return out;
}

const Rings = struct {
    ctx: *Ctx,

    pub fn object(s: *Rings, h: Held) void {
        const o = h.object;
        if (o.class == .enum_ring) _ = ringOf(s.ctx, o);
        if (o.class != .constant) return;
        const held = o.as.constant.const_value;
        if (held.kind != .integer) return;
        for (h.fields) |f| {
            if (f.value.kind != .object or f.value.as.object.class != .enum_ring) continue;
            const r = ringOf(null, f.value.as.object);
            const shown = r.shown orelse return;
            var want: i64 = shown;
            if (shown >= 0 and shown < r.values.len and r.values[@intCast(shown)].kind == .integer) want = r.values[@intCast(shown)].as.integer;
            if (held.as.integer != want) s.ctx.fail("a constant holds {d}, its ring shows item {d} of value {d}", .{ held.as.integer, shown, want });
            return;
        }
    }
};

const MemberLists = struct {
    ctx: *Ctx,

    pub fn object(s: *MemberLists, h: Held) void {
        const o = h.object;
        const listed = if (o.kind == .control) o.as.control.member_list.items() else if (o.kind == .panel_root) o.as.panel_root.member_list.items() else &.{};
        const holds = o.class == .cluster or o.class == .radio_buttons or o.class == .panel_root;
        if (!holds) {
            if (listed.len != 0) s.ctx.fail("an object of class {t} holds a member_list", .{o.class});
            if (fieldOf(o, .member_list) != null) s.ctx.fail("an object of class {t} keeps a member_list in rest", .{o.class});
            return;
        }
        if (fieldOf(o, .member_list) != null) return s.ctx.fail("a {t} keeps its member_list in rest", .{o.class});
        if (o.class != .cluster) return;
        const t = objectType(o) orelse return;
        if (t.code != .cluster) return s.ctx.fail("a cluster of type code {t}", .{t.code});
        if (t.as.cluster.members.len != listed.len) s.ctx.fail("a cluster lists {d} member controls for {d} members", .{ listed.len, t.as.cluster.members.len });
    }
};

fn ringValues(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.types.list.len == 0 or !law.anyHeap(vi)) return ctx.skip();
    var v: Rings = .{ .ctx = ctx };
    walk(ctx.gpa, doc, vi, &v);
}

const objectType = internal.rsrc.heap.typeOf;

const Valued = struct {
    ctx: *Ctx,
    vi: *const lw.Vi,
    kind: lw.tree.Object.Kind,

    pub fn object(s: *Valued, h: Held) void {
        const o = h.object;
        if (o.kind != s.kind or o.type_desc_index == null) return;
        const v = if (o.kind == .dco) o.as.dco.default_data else o.as.constant.const_value;
        if (v.kind != .typed or v.as.typed.len != 0) return;
        const values = for (s.vi.data_spaces.items()) |d| {
            if (d.id == 0) break d.values.len != 0;
        } else false;
        s.ctx.fail("{t} {d} of type {t} holds no value; its data space values are decoded: {}", .{ o.kind, o.oid, o.type_desc_index.?.*.code, values });
    }
};

fn valued(comptime kind: lw.tree.Object.Kind) fn (*Ctx, *const lw.Doc, *const lw.Vi) void {
    return struct {
        fn check(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
            if (vi.types.list.len == 0 or !law.anyHeap(vi)) return ctx.skip();
            if (kind == .dco and (law.savedBy(doc) == null or law.savedBy(doc).?.atLeast(10, 0))) return ctx.skip();
            var v: Valued = .{ .ctx = ctx, .vi = vi, .kind = kind };
            walk(ctx.gpa, doc, vi, &v);
        }
    }.check;
}

/// DRAFT: Calls `check(ctx, owner, id, value)` on every value of a field or list item under `o`, `owner` the
/// innermost object, with the fields of each object as the file stores them.
fn eachUnder(ctx: *Ctx, depths: *law.Depths, depth: usize, o: *const lw.tree.Object, comptime check: fn (*Ctx, *const lw.tree.Object, lw.catalog.FieldId, lw.tree.Value) void) void {
    for (depths.fields(depth, o)) |f| underValue(ctx, depths, depth, o, f.id, f.value, check);
}

fn underValue(ctx: *Ctx, depths: *law.Depths, depth: usize, owner: *const lw.tree.Object, id: lw.catalog.FieldId, v: lw.tree.Value, comptime check: fn (*Ctx, *const lw.tree.Object, lw.catalog.FieldId, lw.tree.Value) void) void {
    check(ctx, owner, id, v);
    switch (v.kind) {
        .object => eachUnder(ctx, depths, depth + 1, v.as.object, check),
        .record => for (v.as.record.rest.items()) |f| underValue(ctx, depths, depth, owner, f.id, f.value, check),
        .list => for (v.as.list.items.items()) |item| underValue(ctx, depths, depth, owner, id, item.value, check),
        .number, .boolean, .bytes, .text, .texts, .rect, .point, .color, .reference, .type, .data => {},
    }
}

fn typedRead(ctx: *Ctx, owner: *const lw.tree.Object, id: lw.catalog.FieldId, v: lw.tree.Value) void {
    if (v.kind != .data or v.as.data.kind != .typed) return;
    const len = v.as.data.as.typed.len;
    const t = internal.rsrc.heap.valueTypeOf(owner) orelse return ctx.fail("field 0x{x} of an object of no type", .{@backingInt(id)});
    const r = lw.types.resolved(t);
    if (r.code == .refnum) return ctx.fail("field 0x{x}: {d} bytes of a refnum of kind 0x{x}", .{ @backingInt(id), len, @backingInt(r.as.refnum.kind) });
    ctx.fail("field 0x{x}: {d} bytes of a value of code 0x{x:0>2}", .{ @backingInt(id), len, @backingInt(t.code) });
}

const fixed_signed_bit = 0x40;

fn fixedInRange(ctx: *Ctx, owner: *const lw.tree.Object, id: lw.catalog.FieldId, v: lw.tree.Value) void {
    if (v.kind != .data or v.as.data.kind != .fixed_point or declared(null, id) != .typed_least) return;
    const t = internal.rsrc.heap.valueTypeOf(owner) orelse return;
    const f = t.as.fixed_point;
    const word: i64 = @bitCast(v.as.data.as.fixed_point);
    const signed = f.encoding & fixed_signed_bit != 0;
    const bits: u7 = @intCast(@min(f.word_length, 64));
    const low: i128 = if (signed) -(@as(i128, 1) << @intCast(bits - 1)) else 0;
    const high: i128 = if (signed) (@as(i128, 1) << @intCast(bits - 1)) - 1 else (@as(i128, 1) << @intCast(bits)) - 1;
    if (word < low or word > high) ctx.fail("object {d}: field 0x{x} holds the word {d}, outside the {d} bits of its type", .{ owner.oid, @backingInt(id), word, f.word_length });
}

fn fixedWordsInRange(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.types.list.len == 0 or !law.anyHeap(vi)) return ctx.skip();
    var depths: law.Depths = .{ .gpa = ctx.gpa, .doc = doc };
    defer depths.deinit();
    for (law.roots(vi)) |root| {
        if (root) |r| eachUnder(ctx, &depths, 0, r, fixedInRange);
    }
}

const seconds_1970 = 2_082_844_800;
const seconds_2100 = 6_185_289_600;

fn dated(ctx: *Ctx, owner: *const lw.tree.Object, _: lw.catalog.FieldId, v: lw.tree.Value) void {
    if (v.kind == .data) datedData(ctx, owner, v.as.data.*);
}

fn datedData(ctx: *Ctx, owner: *const lw.tree.Object, v: lw.types.Data) void {
    switch (v.kind) {
        .timestamp => {
            const t = v.as.timestamp;
            if (t.seconds == 0 and t.fraction == 0) return;
            if (t.seconds < seconds_1970 or t.seconds >= seconds_2100) ctx.fail("object {d} holds a time {d} s after 1904", .{ owner.oid, t.seconds });
        },
        .array => for (v.as.array.elements.items()) |e| datedData(ctx, owner, e),
        .cluster => for (v.as.cluster.items()) |e| datedData(ctx, owner, e),
        .typed, .boolean, .integer, .single, .double, .extended, .complex_single, .complex_double, .text, .bytes, .path, .refnum, .variant, .class_instance, .flattened_tag, .fixed_point, .object => {},
    }
}

fn timestampsDated(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.types.list.len == 0 or !law.anyHeap(vi)) return ctx.skip();
    var depths: law.Depths = .{ .gpa = ctx.gpa, .doc = doc };
    defer depths.deinit();
    for (law.roots(vi)) |root| {
        if (root) |r| eachUnder(ctx, &depths, 0, r, dated);
    }
}

fn typedValuesRead(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    if (vi.types.list.len == 0 or !law.anyHeap(vi)) return ctx.skip();
    var depths: law.Depths = .{ .gpa = ctx.gpa, .doc = doc };
    defer depths.deinit();
    for (law.roots(vi)) |root| {
        if (root) |r| eachUnder(ctx, &depths, 0, r, typedRead);
    }
}

pub const laws = [_]law.Spec{
    .{ .name = "timestamps_dated", .statement = "every time stamp a constant or a control's default holds is the zero, 1904-01-01 00:00 UTC, or a moment from 1970 to 2100", .check = .{ .vi = timestampsDated }, .expect = .{ .documents = 7, .violations = 12, .reason = "one time stamp of -32400 s, nine hours before the zero, in a snippet of NI XNET frame timing, two of -9582782400 s in a snippet, four of -9593251200 s, 1600-01-01 00:00 UTC, in two VIs, and the start times of five waveforms, four of 2 s in two VIs and one of 8 s in a snippet" } },
    .{ .name = "typed_values_read", .statement = "in a document whose types are decoded, every value of a field that holds a value of its object's type is read as a value of that type, but an array control's as a value of its element and that of a slide or gauge of several values, a cluster, as a value of its members", .check = .{ .vi = typedValuesRead }, .expect = .{ .documents = 43, .violations = 91, .reason = "values not decoded yet: 86 pictures, whose drawing is not decoded; 2 voids stored as one zero byte; one complex extended float; one array element whose variants hold a typedef the type reader does not read; and one string whose text does not convert" } },
    .{ .name = "fixed_point_words_in_range", .statement = "every fixed-point number a field holds in the fewest bytes is its word as a signed integer, within the range of its type's word length: from -2^(n-1) to 2^(n-1)-1 for a signed type, from 0 to 2^n-1 for another", .check = .{ .vi = fixedWordsInRange } },
    .{ .name = "constants_valued", .statement = "every constant of a document whose types are decoded holds a value: its const_value, or before LabVIEW 10.0 the entry of the data space its td_offset names", .check = .{ .vi = valued(.constant) }, .expect = .{ .documents = 3, .violations = 4, .reason = "4 refnum and variant constants whose data space entry holds no value" } },
    .{ .name = "controls_valued", .statement = "every DCO of a file before LabVIEW 10.0 whose types are decoded holds a default: the value the entry of the data space its td_offset names holds of it", .check = .{ .vi = valued(.dco) } },
    .{ .name = "ring_values_match_items", .statement = "the ring_values of a ring hold one value per item of its first item list, read as integers but for a ring of type DBL, whose values are doubles; the const_value of a diagram constant that shows a ring is the value of the item the ring shows (the item list's index), or that index where the ring holds no ring_values", .check = .{ .vi = ringValues }, .expect = .{ .documents = 4, .violations = 13, .reason = "13 constants of four picotech VIs of LabVIEW 9.0 whose data space entry holds a value other than that of the item their ring shows, 6 of them where the ring shows its first item" } },
    .{ .name = "heap_type_names_in_run", .statement = "every field that names a type names an entry of the heap types, and heaps in the whole form name the first of them", .check = .{ .vi = typesInRun } },
    .{ .name = "computed_fields_found", .statement = "no object keeps in rest a field catalog.computed names for its class: LabVIEW writes it exactly where it names an object, the one parse finds, before LabVIEW 8.6 the wire that ends at a terminal holder and on an Index Array, Initialize Array or Reshape Array node the part of its first terminal", .check = .{ .vi = visitWith(ComputedFields) } },
    .{ .name = "annex_counts_computed", .statement = "no object keeps ref_list_length or h_grow_node_list_length in rest: an annex that records them records the count of the local variables that name its control and the count of the property and invoke nodes linked to it", .check = .{ .vi = visitWith(AnnexCounts) } },
    .{ .name = "dco_lists_in_order", .statement = "the dco_list of every node names terminals that its terminal holders name, each once, in the order of its terminal holders", .check = .{ .vi = visitWith(DcoLists) } },
    .{ .name = "panel_saved_size_is_bounds", .statement = "the saved_size of every panel root is its bounds moved so that its top left corner is 0, 0", .check = .{ .vi = visitWith(PanelSavedSize) } },
    .{ .name = "shown_items_in_range", .statement = "the index of every picture item part names one of its picture items, and that of every item list one of its items", .check = .{ .vi = visitWith(ShownItems) }, .expect = .{ .documents = 15, .violations = 18, .reason = "16 item lists of Booleans that hold one item and show item 1, and the item list of an enumeration, in two files, that shows item 3 of 2" } },
    .{ .name = "property_types_agree", .statement = "the type of every terminal of a property node is, but for labels and typedefs, the data_type_desc of the last property it reads or writes", .check = .{ .vi = visitWith(PropertyTypes) }, .expect = .{ .documents = 61, .violations = 228, .reason = "192 terminals of the property Disabled, an unsigned byte whose terminal is an enumeration of it, and 36 others whose types differ in code: 18 of Parent, a cluster beside a refnum terminal, 10 of Member Data, 4 of Application:Menu Launch:VI and 4 of Application" } },
    .{ .name = "index_values_per_dimension", .statement = "no object keeps index_values in rest, and an array of an array type that holds index values holds one for each dimension of its type", .check = .{ .vi = visitWith(IndexValues) } },
    .{ .name = "colors_held", .statement = "no object keeps background_color, border_color, content_color, fg_color or struct_color in rest: a member of its kind holds each", .check = .{ .vi = visitWith(HeldColors) } },
    .{ .name = "colors_rgb", .statement = "every background_color, border_color, content_color, fg_color and struct_color of an object and the color of every font run is a color: an RGB value under a high byte of 0, transparent, or a system color by its index in the low byte under a high byte of 1", .check = .{ .vi = visitWith(Colors) } },
    .{ .name = "declared_kinds_hold", .statement = "every value of a field the catalog declares to hold other than numbers is of the kind it declares, but that a field that names a type is a number in a document whose types are not decoded, or 0, which names no type, in the split form, and one that holds a value of its object's type in the fewest bytes is an integer, a float or a fixed-point number, and one that holds it flattened is any value of a type", .check = .{ .vi = declaredKindsHold } },
    .{ .name = "heap_texts_utf8", .statement = "every text of a document's heaps is UTF-8", .check = .{ .vi = visitWith(TextsUtf8) } },
    .{ .name = "heaps_decoded", .statement = "no FPHb, BDHb, FPHc or BDHc resource of a VI or a control stays undecoded", .check = .{ .vi = undecodedNone } },
    .{ .name = "children_owned", .statement = "the children of every object are objects it owns, and from the roots of the heaps they reach every object the heaps hold exactly once", .check = .{ .vi = childrenOwned } },
    .{ .name = "oids_unique", .statement = "no two objects of a document's heaps share an oid", .check = .{ .vi = oidsUnique } },
    .{ .name = "references_resolve", .statement = "every reference of a document's heaps that names an object names one of its heaps", .check = .{ .vi = referencesResolve } },
    .{ .name = "roots_are_roots", .statement = "the root object of every heap is of class root", .check = .{ .vi = rootsAreRoots } },
    .{ .name = "list_items_in_range", .statement = "the items of every list ascend by index and lie below its length", .check = .{ .vi = listItemsInRange } },
    .{
        .name = "classes_named",
        .statement = "the class of every object is named in the catalog; a document violates it once per class it has that is not",
        .check = .{ .vi = classesNamed },
    },
    .{
        .name = "field_ids_named",
        .statement = "the id of every field of an object is named in the catalog; a document violates it once per id it has that is not",
        .check = .{ .vi = fieldIdsNamed },
        .expect = .{ .documents = 10146, .violations = 54081, .reason = "objects have fields of 429 ids, and the catalog names 170 of them" },
    },
    .{ .name = "eight_byte_list_entries", .statement = "every bytes item of a list ring_values, and every bytes field of a record held by std_num_min, 0x221 or std_num_inc, holds eight bytes or none", .check = .{ .vi = visitWith(EightBytes) } },
    .{ .name = "member_lists", .statement = "every cluster and radio buttons holds the controls of its members as member_list, a cluster one for each member of its type, and no other object holds one but the panel root", .check = .{ .vi = visitWith(MemberLists) } },
    .{ .name = "ring_value_lists_in_rings", .statement = "every list ring_values is a field of an object of class enum_ring", .check = .{ .vi = visitWith(RingValues) } },
    .{ .name = "known_blobs", .statement = "ole_compound_file holds a compound file (signature D0 CF 11 E0 A1 B1 1A E1, whole 512-byte sectors) on a panel automation_refnum; xcontrol_variant frames as a flattened variant's types and top-level list on a panel xcontrol; dot_net_type_name is printable ASCII ended by one zero byte holding ', Version=' on a diagram invoke_parameter0112; xnode_terminal_text is printable ASCII on a diagram xnode_terminal; run_time_menu holds the length 8 and 'Menu Bar' at offset 24 on a panel annex", .check = .{ .vi = visitWith(Blobs) } },
    .{ .name = "tip_texts_text", .statement = "no text of a tip strip holds a byte below 0x20 but tab, line feed and carriage return", .check = .{ .vi = visitWith(TipTexts) }, .expect = .{ .documents = 1, .violations = 1, .reason = "a snippet whose tip strip holds as its third text the four bytes 0, 0, 0 and 1" } },
    .{ .name = "plot_names_text", .statement = "every plot name, field 0x027 of a record of class 0x396, is non-empty text that holds no control character", .check = .{ .vi = visitWith(PlotNames) } },
    .{ .name = "plot_image_lists", .statement = "every list plot_image_list is a field of a panel object of class graph, and each of its items is a record of the fields 0x1f, 0x20 and 0x21 in that order, each a number, a boolean or bytes", .check = .{ .vi = visitWith(PlotImages) } },
    .{ .name = "signal_kinds_u16", .statement = "the last_signal_kind of every object of class signal or source_node fits 16 bits, signed or not", .check = .{ .vi = signalKindsU16 } },
    .{ .name = "signal_kind_bits_clear", .statement = "the last_signal_kind of every object of class signal or source_node has bits 12 and 13 of its low 16 bits clear", .check = .{ .vi = signalKindBitsClear } },
    .{ .name = "const_values_on_constants", .statement = "a block diagram object has a const_value field only if it is of class constant, and at most one", .check = .{ .vi = constValuesOnConstants } },
};
