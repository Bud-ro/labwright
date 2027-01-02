//! DRAFT: Walks each heap in the order the file stores its objects, placing them, and works out from that walk
//! what a viewer paints of the heap, part by part in the order to paint it: the `paint` of a `Panel` and a `Diagram`. Both run inside
//! `Doc.parse`, the list after the geometry of terminals and wires.

const std = @import("std");

const assert = @import("../assert.zig").assert;
const catalog = @import("../catalog.zig");
const geometry = @import("geometry.zig");
const heap = @import("heap.zig");
const Image = @import("../model/pictures.zig").Image;
const model = @import("../model/tree.zig");
const Paint = @import("../model/geometry.zig").Paint;
const pictures = @import("../model/pictures.zig");
const png = @import("png.zig");
const Segment = @import("../model/geometry.zig").Segment;
const Slice = @import("../model/slice.zig").Slice;
const types = @import("../model/types.zig");
const Flags = Paint.Flags;
const Object = model.Object;
const Rect = model.Rect;

const max_extent = 8000;
const ancestor_limit = 64;
const cluster_limit = 8;
const terminal_limit = 9;
const shell_width = 40;
const shell_height = 24;
const escape_slack = 32;
const pure_black = 0x000000;
const pure_white = 0xffffff;
const disabled_label = "disabled";

/// DRAFT: An object of a heap in the order the file stores them, its descendants the rows after it up to `end`.
pub const Row = struct {
    object: *const Object,
    parent: u32,
    end: u32,
    depth: u32,
    /// DRAFT: the nearest row above it of a constant, of a structure or a source node, and whether one above it
    /// is a control that shows a terminal's value
    constant: u32 = none,
    container: u32 = none,
    under_control_terminal: bool = false,
    hidden: bool = false,
    disabled: bool = false,
    keep: bool = false,
    flags: Flags = .{},
    rect: ?Rect = null,
    /// DRAFT: of a terminal painted as a glyph, the row of its structure
    glyph_of: u32 = none,
    /// DRAFT: of a decoration drawn with an image the file holds of its size, the place of that image among the
    /// VI's images
    image: u32 = none,
    /// DRAFT: of a wire, that it is shown
    visible: bool = false,
    /// DRAFT: of a wire terminal: the order in which the shown wires first meet it, the last wire that meets it,
    /// and whether the tunnel_link_ref of another tunnel names it
    appear: u32 = none,
    wire: ?*const Object = null,
    linked: bool = false,
};

pub const none = std.math.maxInt(u32);

/// DRAFT: The rows of a heap, and its objects sorted by address so that the row of each is found.
const Rows = struct {
    all: std.ArrayList(Row) = .empty,
    sorted: std.ArrayList(Key) = .empty,

    const Key = struct { address: usize, at: u32 };

    fn find(r: *const Rows, o: *const Object) ?u32 {
        const items = r.sorted.items;
        const want = @intFromPtr(o);
        var lo: usize = 0;
        var hi = items.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (items[mid].address < want) lo = mid + 1 else hi = mid;
        }
        return if (lo < items.len and items[lo].address == want) items[lo].at else null;
    }
};

const Walk = struct {
    gpa: std.mem.Allocator,
    rows: *std.ArrayList(Row),
    /// DRAFT: the objects of the heap in the order the file stores them, the order of the walk
    order: []const *Object,
    placing: geometry.Placing,
    parent: u32,
    depth: u32,
    frame: ?*const Object,
    /// DRAFT: the origin of what the parent holds, and that of the parent itself
    inner: model.Point,
    outer: model.Point,
    failed: bool = false,

    fn visit(w: *Walk, o: *const Object, field: catalog.FieldId) void {
        const at: u32 = @intCast(w.rows.items.len);
        var row: Row = .{ .object = o, .parent = w.parent, .end = at + 1, .depth = w.depth };
        var origin = w.inner;
        if (w.parent != none) {
            const p = w.rows.items[w.parent];
            const x = p.object;
            row.constant = if (x.class == .constant) w.parent else p.constant;
            row.container = if (isStructure(x) or x.class == .source_node) w.parent else p.container;
            row.under_control_terminal = p.under_control_terminal or isControlTerminal(x);
            origin = w.placing.originOf(x, o, field, w.inner, w.outer);
        }
        w.rows.append(w.gpa, row) catch {
            w.failed = true;
            return;
        };
        assert(at < w.order.len and w.order[at] == o);
        if (isNode(o)) {
            const n = o.as.node;
            n.frame = w.frame;
            for (n.terminals.items(), 0..) |t, k| {
                const h = t.as.terminal_holder;
                h.node = o;
                h.index = @intCast(k);
            }
        }
        if (o.kind == .terminal_holder) o.as.terminal_holder.frame = w.frame;
        var inner: Walk = .{ .gpa = w.gpa, .rows = w.rows, .order = w.order, .placing = w.placing, .parent = at, .depth = w.depth + 1, .frame = if (o.kind == .frame) o else w.frame, .inner = w.placing.object(w.order[at], origin), .outer = origin };
        heap.eachInOrder(o, &inner, visit);
        if (inner.failed) w.failed = true;
        w.rows.items[at].end = @intCast(w.rows.items.len);
    }
};

/// DRAFT: The objects of a heap in the order the file stores them, what the viewer's list of the heap is worked
/// out from.
pub const Layout = struct {
    rows: Rows = .{},
    panel: bool,

    pub fn deinit(l: *Layout, gpa: std.mem.Allocator) void {
        l.rows.all.deinit(gpa);
        l.rows.sorted.deinit(gpa);
    }

    pub fn objects(l: *const Layout) []const Row {
        return l.rows.all.items;
    }

    /// DRAFT: What a viewer paints of the heap whose layout this is, whose terminals and wires are placed, in the
    /// order to paint it, allocated with `arena`.
    pub fn paint(l: *Layout, gpa: std.mem.Allocator, arena: std.mem.Allocator, images: []const Image) error{OutOfMemory}!Slice(Paint) {
        try l.rows.sorted.resize(gpa, l.rows.all.items.len);
        for (l.rows.sorted.items, l.rows.all.items, 0..) |*x, r, k| x.* = .{ .address = @intFromPtr(r.object), .at = @intCast(k) };
        std.mem.sortUnstable(Rows.Key, l.rows.sorted.items, {}, lessAddress);
        var out: std.ArrayList(Paint) = .empty;
        if (l.panel) try panelList(gpa, arena, &l.rows, &out) else try diagramList(gpa, arena, &l.rows, &out, images);
        return .of(out.items);
    }
};

/// DRAFT: Walks the heap under `root`, whose objects in the order the file stores them `order` lists, `placing` them, giving each
/// node and terminal the frame that holds it and each terminal a node lists that node and its place, and gives
/// its layout.
pub fn walk(gpa: std.mem.Allocator, root: *const Object, order: []const *Object, placing: geometry.Placing) error{OutOfMemory}!Layout {
    var l: Layout = .{ .panel = placing.panel };
    errdefer l.deinit(gpa);
    var w: Walk = .{ .gpa = gpa, .rows = &l.rows.all, .order = order, .placing = placing, .parent = none, .depth = 0, .frame = null, .inner = .{}, .outer = .{} };
    w.visit(root, .bounds);
    if (w.failed) return error.OutOfMemory;
    return l;
}

fn lessAddress(_: void, a: Rows.Key, b: Rows.Key) bool {
    return a.address < b.address;
}

fn bounded(o: *const Object) bool {
    return !std.meta.eql(o.bounds, Rect{});
}

fn width(r: Rect) i32 {
    return @as(i32, r.right) - r.left;
}

fn height(r: Rect) i32 {
    return @as(i32, r.bottom) - r.top;
}

fn area(r: Rect) i64 {
    return @as(i64, width(r)) * height(r);
}

fn disjoint(a: Rect, b: Rect) bool {
    return a.right <= b.left or a.left >= b.right or a.bottom <= b.top or a.top >= b.bottom;
}

fn isStructure(o: *const Object) bool {
    return switch (o.class) {
        .for_loop, .while_loop, .stacked_sequence, .case_structure, .array, .cluster, .type_definition, .root, .flat_sequence, .disable_structure, .event_structure, .timed_loop, .pane, .sequence_frame, .math_script_node, .in_place_element_structure => true,
        else => false,
    };
}

fn isWire(o: *const Object) bool {
    return o.class == .signal or o.class == .source_node;
}

fn isTextLabel(o: *const Object) bool {
    return o.class == .text_label or o.class == .case_selector_label;
}

fn isControlTerminal(o: *const Object) bool {
    return switch (o.class) {
        .numeric, .boolean, .enum_ring, .path, .string => true,
        else => false,
    };
}

fn isFramed(o: *const Object) bool {
    return switch (o.class) {
        .case_structure, .disable_structure, .event_structure, .stacked_sequence => true,
        else => false,
    };
}

fn textOf(o: *const Object) []const u8 {
    const t = if (o.kind == .label or o.kind == .part) o.as.part.text_rec_field.text else return "";
    return std.mem.trim(u8, t.items(), &std.ascii.whitespace);
}

fn hideSubtree(rows: []Row, at: u32) void {
    for (rows[at..rows[at].end]) |*r| r.hidden = true;
}

fn ancestor(rows: []const Row, at: u32, limit: u32, comptime pred: fn (*const Object) bool) ?u32 {
    var p = rows[at].parent;
    var left = limit;
    while (p != none and left > 0) : (left -= 1) {
        if (pred(rows[p].object)) return p;
        p = rows[p].parent;
    }
    return null;
}

/// DRAFT: Hides the frames a structure does not show and what lies inside them, what an XNode holds, and what of
/// a pane of a block diagram lies outside the pane.
fn hide(rows: []Row) void {
    for (rows, 0..) |row, k| {
        const o = row.object;
        switch (o.kind) {
            .structure, .loop, .flat_sequence, .case_structure, .in_place_element_structure => {
                const st = o.as.structure;
                const frames = st.frames.items();
                if (frames.len >= 2 and isFramed(o) and geometry.isPositive(o.area)) {
                    // TODO: where d_idx names no frame, which frame LabVIEW shows is not established; the first is.
                    const shown = st.shown orelse frames[0];
                    for (rows[k + 1 .. row.end], k + 1..) |r, at| {
                        if (r.parent == k and r.object.class == .frame and r.object != shown) hideSubtree(rows, @intCast(at));
                    }
                }
            },
            else => {},
        }
        if (o.class == .xnode) {
            for (rows[k + 1 .. row.end]) |*r| r.hidden = true;
        }
        if (o.class == .pane) {
            const box = o.area;
            for (rows[k + 1 .. row.end], k + 1..) |r, at| {
                if (r.parent != k or !bounded(r.object)) continue;
                const b = r.object.area;
                if (b.left < box.left or b.top < box.top or b.right > box.right or b.bottom > box.bottom) hideSubtree(rows, @intCast(at));
            }
        }
    }
}

/// DRAFT: Disables what lies inside the frame a disable structure shows where its selector names it disabled.
fn mark(rows: []Row) void {
    for (rows, 0..) |row, k| {
        const o = row.object;
        if (o.class != .disable_structure) continue;
        const s = for (rows[k + 1 .. row.end]) |r| {
            if (r.parent == k and r.object.class == .case_selector_label) break r.object;
        } else continue;
        // TODO: which frames of a disable structure are disabled is read from the text of its selector label; no
        // stored field is found to say it (its field 0x228 holds the conditions of a conditional disable structure).
        if (!std.ascii.eqlIgnoreCase(textOf(s), disabled_label)) continue;
        const shown = o.as.structure.shown orelse continue;
        rows[k].flags.shows_disabled = true;
        for (rows[k + 1 .. row.end], k + 1..) |r, at| {
            if (r.object != shown) continue;
            for (rows[at + 1 .. r.end]) |*x| x.disabled = true;
            break;
        }
    }
}

/// DRAFT: The area of the object an end of a wire lies on: the box of the control of a constant, else the area of
/// the nearest object that holds it or is it and has bounds.
fn anchor(e: *const Object) ?Rect {
    return anchorPast(e, null);
}

/// DRAFT: `anchor`, passing over the objects of class `skip`.
fn anchorPast(e: *const Object, skip: ?Object.Class) ?Rect {
    if (e.kind == .terminal_holder) {
        if (e.as.terminal_holder.dco_ref) |d| {
            if (d.kind == .constant) return e.as.terminal_holder.area;
        }
    }
    var at: ?*const Object = e;
    while (at) |x| : (at = x.owner) {
        if (bounded(x) and x.class != skip) return x.area;
    }
    return null;
}

/// DRAFT: Where a wire end lies when the object it is on is empty: its terminal's area, else the area of the
/// nearest object that holds it, is shown and is not the root.
fn endBox(rows: *const Rows, e: *const Object) ?Rect {
    if (anchor(e)) |a| {
        if (geometry.isPositive(a)) return a;
    }
    if (e.kind == .terminal_holder and geometry.isPositive(e.as.terminal_holder.area)) return e.as.terminal_holder.area;
    var at: ?*const Object = e;
    var left: u32 = ancestor_limit;
    while (at) |x| : (at = x.owner) {
        if (left == 0) break;
        left -= 1;
        const r = rows.find(x) orelse continue;
        if (!rows.all.items[r].hidden and geometry.isPositive(x.area)) return if (x.owner == null) null else x.area;
    }
    return null;
}

fn visibleWire(rows: *const Rows, at: u32) bool {
    const o = rows.all.items[at].object;
    if (rows.all.items[at].hidden) return false;
    var first: ?Rect = null;
    var count: u32 = 0;
    var distinct = false;
    for (o.as.wire.terminals.items()) |end| {
        const e = end orelse continue;
        const b = endBox(rows, e) orelse continue;
        if (first) |f| {
            if (!std.meta.eql(f, b)) distinct = true;
        } else first = b;
        count += 1;
    }
    return count >= 2 and distinct;
}

/// DRAFT: The part that draws terminal `e`, which lies on a structure's border where it is a tunnel, a shift
/// register or a selector.
fn part(e: *const Object) ?*const Object {
    if (e.kind != .terminal_holder) return null;
    const d = e.as.terminal_holder.dco_ref orelse return null;
    return if (d.kind.is(model.Terminal)) d else null;
}

fn onBorder(o: *const Object) bool {
    return catalog.borderBox(o.class) != null;
}

fn placedArea(e: *const Object) ?Rect {
    if (e.kind != .terminal_holder) return null;
    const a = e.as.terminal_holder.area;
    if (a.right == a.left and a.bottom == a.top) return null;
    return a;
}

/// DRAFT: Marks each terminal on a structure's border that a shown wire meets as a wire terminal, and each tunnel
/// the tunnel_link_ref of another names as linked.
fn borders(rows: *Rows, visible: []const u32) void {
    var appear: u32 = 0;
    for (visible) |at| {
        const w = rows.all.items[at].object;
        for (w.as.wire.terminals.items()) |end| {
            const e = end orelse continue;
            const t = part(e) orelse continue;
            const r = &rows.all.items[rows.find(t) orelse continue];
            if (r.appear == none) {
                r.appear = appear;
                appear += 1;
            }
            const box = placedArea(e) orelse continue;
            if (!onBorder(t)) continue;
            r.flags.wire_terminal = true;
            r.keep = true;
            if (r.rect == null) r.rect = box;
            if (anchorPast(e, .source_node)) |a| {
                if (width(a) > 0 or height(a) > 0) r.wire = w;
            }
        }
    }
    for (rows.all.items) |r| {
        if (r.object.kind != .tunnel) continue;
        const target = r.object.as.tunnel.tunnel_link_ref orelse continue;
        if (rows.find(target)) |k| rows.all.items[k].linked = true;
    }
}

fn scaffolding(rows: []const Row, at: u32) bool {
    const o = rows[at].object;
    switch (o.class) {
        .chrome => return rows[at].image == none and decorationLook(o) == null,
        .pane => return true,
        .annex => if (!bounded(o)) return true,
        .io_name => if (o.owner != null and o.owner.?.class == .refnum) return true,
        .numeric_display, .control_part, .terminal_cluster, .item_list => if (rows[at].under_control_terminal or (o.owner != null and o.owner.?.class == .polymorphic_selector)) return true,
        else => {},
    }
    var p = rows[at].parent;
    var left: u32 = cluster_limit;
    while (p != none and left > 0) : (left -= 1) {
        const x = rows[p].object;
        if (x.class == .cluster and bounded(x) and width(x.area) <= shell_width and height(x.area) <= shell_height) return true;
        p = rows[p].parent;
    }
    return false;
}

/// DRAFT: Whether an object under a constant, or one of the objects between, lies apart from the outermost of
/// them with a positive area.
fn escapesConstant(rows: []const Row, at: u32) bool {
    if (rows[at].constant == none) return false;
    var chain: [ancestor_limit]u32 = undefined;
    var n: usize = 0;
    var p = rows[at].parent;
    const under = while (p != none and n < ancestor_limit) {
        if (rows[p].object.class == .constant) break true;
        chain[n] = p;
        n += 1;
        p = rows[p].parent;
    } else false;
    if (!under) return false;
    var k = n;
    const outer = while (k > 0) {
        k -= 1;
        if (geometry.isPositive(rows[chain[k]].object.area) and bounded(rows[chain[k]].object)) break chain[k];
    } else return false;
    const box = rows[outer].object.area;
    for (chain[0..n]) |a| {
        const x = rows[a].object;
        if (!bounded(x) or !geometry.isPositive(x.area) or a == outer) continue;
        if (disjoint(x.area, box)) return true;
    }
    const o = rows[at].object;
    if (isTextLabel(o) or !bounded(o)) return false;
    return geometry.isPositive(o.area) and disjoint(o.area, box);
}

const Rect32 = struct { top: i32, left: i32, bottom: i32, right: i32 };

fn escapesStructure(rows: []const Row, at: u32) bool {
    const o = rows[at].object;
    if (isTextLabel(o) or isWire(o) or !bounded(o) or !geometry.isPositive(o.area)) return false;
    const b = o.area;
    var p = rows[at].container;
    while (p != none) : (p = rows[p].container) {
        const x = rows[p].object;
        if (x.class == .source_node) return false;
        if (bounded(x) and geometry.isPositive(x.area)) {
            const box = x.area;
            const slack: Rect32 = .{ .top = @as(i32, box.top) - escape_slack, .left = @as(i32, box.left) - escape_slack, .bottom = @as(i32, box.bottom) + escape_slack, .right = @as(i32, box.right) + escape_slack };
            return b.right <= slack.left or b.left >= slack.right or b.bottom <= slack.top or b.top >= slack.bottom;
        }
    }
    return false;
}

fn drawable(rows: []const Row, at: u32) bool {
    const row = rows[at];
    const o = row.object;
    if (!bounded(o)) return false;
    const b = o.area;
    if (b.bottom < b.top or b.right < b.left) return false;
    if (!isWire(o) and !geometry.isPositive(b)) return false;
    if (width(b) >= max_extent or height(b) >= max_extent) return false;
    if (row.hidden or o.class == .source_node or o.class == .attachment_arrow) return false;
    if (escapesConstant(rows, at) or escapesStructure(rows, at)) return false;
    if (isTextLabel(o) and b.left == 0 and b.bottom == 0) return false;
    return !scaffolding(rows, at);
}

/// DRAFT: Whether `o` is the conditional terminal of a loop that continues while its value is true, which draws its
/// picture though it stores no term_bmps.
fn continues(o: *const Object) bool {
    return o.class == .conditional_terminal and !o.obj_flags.conditional_terminal.stop_if_true;
}

/// DRAFT: Whether `t` is a conditional terminal that a shown wire of the error cluster meets, whose picture LabVIEW
/// draws in the error cluster's color.
fn errorWired(rows: []const Row, visible: []const u32, t: *const Object) bool {
    if (t.class != .conditional_terminal) return false;
    for (visible) |at| {
        const w = rows[at].object;
        if (wireInk(w) != .error_cluster) continue;
        for (w.as.wire.ends.items()) |e| {
            if (e.terminal.kind == .terminal_holder and e.terminal.as.terminal_holder.dco_ref == t) return true;
        }
    }
    return false;
}

/// DRAFT: Of each terminal on the border of a structure that `drawsGlyphs` that draws a picture and that no wire
/// terminal covers, the row of the structure it is painted after.
fn glyphs(gpa: std.mem.Allocator, rows: []Row) error{OutOfMemory}!void {
    var squares: std.ArrayList(Rect) = .empty;
    defer squares.deinit(gpa);
    for (rows) |r| {
        if (r.flags.wire_terminal and r.rect != null) try squares.append(gpa, r.rect.?);
    }
    for (rows, 0..) |row, k| {
        const o = row.object;
        if (!o.kind.is(model.Terminal)) continue;
        const t = o.as.terminal;
        if (t.term_bmps == 0 and !continues(o) or !geometry.isPositive(t.term_bounds)) continue;
        if (o.owner) |h| {
            if (glyphHiddenBy(h, o)) continue;
        }
        const hidden = for (t.terminals.items()) |h| {
            if (glyphHiddenBy(h, o)) break true;
        } else false;
        if (hidden) continue;
        const p = ancestor(rows, @intCast(k), terminal_limit, isStructure) orelse continue;
        if (!rows[p].keep or !drawsGlyphs(rows[p].object)) continue;
        const covered = for (squares.items) |q| {
            if (std.meta.eql(q, t.area)) break true;
        } else false;
        if (covered) continue;
        rows[k].glyph_of = p;
    }
}

/// DRAFT: Whether the paint list paints the pictures of the terminals on the border of structure `o`: of a For or
/// While Loop, a case structure, a flat sequence, a disable structure or an event structure.
fn drawsGlyphs(o: *const Object) bool {
    return switch (o.class) {
        .for_loop, .while_loop, .case_structure, .flat_sequence, .disable_structure, .event_structure => true,
        else => false,
    };
}

/// DRAFT: Whether `h` is a terminal whose part `o` is, and which hides the picture of its part.
fn glyphHiddenBy(h: *const Object, o: *const Object) bool {
    return h.kind == .terminal_holder and h.as.terminal_holder.dco_ref == o and h.obj_flags.terminal_holder.glyph_hidden;
}

const Phase = enum(u8) { decoration, wire, structure, selector, wire_terminal, wire_object, solid, label };

fn phaseOf(rows: []const Row, at: u32) Phase {
    const row = rows[at];
    const o = row.object;
    if (row.flags.wire_terminal) return .wire_terminal;
    if (o.class == .case_selector_label) return if (o.owner != null and isStructure(o.owner.?)) .selector else .label;
    if (o.class == .text_label) return .label;
    if (o.class == .chrome or o.class == .list_item or o.class == .attachment_arrow) return .decoration;
    if (isStructure(o)) return .structure;
    if (isWire(o)) return if (o.class == .signal and row.visible) .wire else .wire_object;
    return .solid;
}

fn borderRank(o: *const Object) u8 {
    return switch (o.class) {
        .loop_tunnel, .case_tunnel => 1,
        .left_shift_register, .right_shift_register => 0,
        else => 2,
    };
}

// TODO: how LabVIEW draws the image of a decoration that the file holds as a raster is not established.
/// DRAFT: Of a decoration on a frame, the place among `images` of the image its graphic names by a positive id,
/// where the file holds it as a PNG file at the decoration's size.
fn imageOf(o: *const Object, images: []const Image) u32 {
    if (o.kind != .part or o.class != .chrome or o.owner == null or o.owner.?.kind != .frame) return none;
    const id = o.as.part.graphic.image_res_id.image_res_id;
    if (id <= 0) return none;
    for (images, 0..) |i, k| {
        if (i.id == id and i.form == .png and i.width == width(o.area) and i.height == height(o.area)) return @intCast(k);
    }
    return none;
}

/// DRAFT: The look `catalog.decorations` gives `o` where it is a decoration on a frame drawn with one of LabVIEW's own
/// images; null where it is not, or the table gives its image none.
fn decorationLook(o: *const Object) ?catalog.Decoration.Look {
    if (o.kind != .part or o.class != .chrome or o.owner == null or o.owner.?.kind != .frame) return null;
    for (catalog.decorations) |d| {
        if (d.image == o.as.part.graphic.image_res_id.image_res_id) return d.look;
    }
    return null;
}

// TODO: the foreground a decoration stores as the default of its class is not decoded; black in each picture.
/// DRAFT: The fills of `o`, a decoration on a frame drawn with one of LabVIEW's own images, in the look
/// `catalog.decorations` gives that image; a line or an arrow whose area is wider across is not painted.
fn decorationFills(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object) error{OutOfMemory}!void {
    const look = decorationLook(o) orelse return;
    const shape = o.as.part;
    const ink = shape.fg_color.stored() orelse pure_black;
    const a = o.area;
    switch (look) {
        .rings => {
            try ring(gpa, out, o, a, 1, ink);
            try ring(gpa, out, o, inset(a, 1), 1, shape.background_color.stored() orelse pure_black);
            try ring(gpa, out, o, inset(a, 2), 1, ink);
        },
        .line => |l| if (width(a) == l.across or height(a) == l.across) try fill(gpa, out, o, a, ink),
        .arrow => |x| {
            const down = width(a) == x.across;
            if (!down and height(a) != x.across) return;
            const length: i16 = @intCast(if (down) height(a) else width(a));
            const base = length - @as(i16, @intCast(x.head.len));
            try fill(gpa, out, o, arrowPart(a, down, (x.across - x.shaft) / 2, x.shaft, 0, base), ink);
            for (x.head, 0..) |w, k| {
                const at = base + @as(i16, @intCast(k));
                try fill(gpa, out, o, arrowPart(a, down, (x.across - w) / 2, w, at, at + 1), ink);
            }
        },
    }
}

/// DRAFT: The part of `a`, an area that runs down where `down` says and else right, `w` pixels across from `from`
/// pixels in, and along it from `lo` to `hi` pixels past its start.
fn arrowPart(a: Rect, down: bool, from: i16, w: i16, lo: i16, hi: i16) Rect {
    return if (down)
        .{ .left = a.left + from, .right = a.left + from + w, .top = a.top + lo, .bottom = a.top + hi }
    else
        .{ .top = a.top + from, .bottom = a.top + from + w, .left = a.left + lo, .right = a.left + hi };
}

/// DRAFT: The row `image` of `row`, which draws the image it is drawn with; null where it has none.
fn imaged(row: Row) ?Paint {
    if (row.image == none) return null;
    return .{ .object = row.object, .part = .image, .icon = @intCast(row.image), .flags = row.flags, .rect = row.object.area };
}

fn rowOf(row: Row) Paint {
    return .{ .object = row.object, .flags = row.flags, .rect = row.rect orelse if (bounded(row.object)) row.object.area else .{} };
}

const Ranked = struct { at: u32, key: i64 };

fn byKey(_: void, a: Ranked, b: Ranked) bool {
    return a.key < b.key;
}

/// DRAFT: The rows `keep` marks, by depth, each depth in the order of the file.
fn byDepth(gpa: std.mem.Allocator, rows: []const Row, comptime keep: fn (Row) bool) error{OutOfMemory}![]u32 {
    var deepest: u32 = 0;
    var total: usize = 0;
    for (rows) |r| {
        if (!keep(r)) continue;
        deepest = @max(deepest, r.depth);
        total += 1;
    }
    const counts = try gpa.alloc(u32, deepest + 2);
    defer gpa.free(counts);
    @memset(counts, 0);
    for (rows) |r| {
        if (keep(r)) counts[r.depth + 1] += 1;
    }
    for (1..counts.len) |d| counts[d] += counts[d - 1];
    const out = try gpa.alloc(u32, total);
    for (rows, 0..) |r, k| {
        if (!keep(r)) continue;
        out[counts[r.depth]] = @intCast(k);
        counts[r.depth] += 1;
    }
    return out;
}

fn kept(r: Row) bool {
    return r.keep;
}

fn backed(rows: []const Row, at: u32) bool {
    const o = rows[at].object;
    if (o.kind != .label or o.obj_flags.label.hidden) return false;
    switch (o.as.part.background_color.kind) {
        .default, .transparent => return false,
        .rgb, .system => {},
    }
    const holder = o.owner orelse return false;
    return switch (holder.class) {
        .frame => true,
        .array => !o.obj_flags.label.no_backing,
        else => false,
    };
}

fn arrowTarget(o: *const Object) ?*const Object {
    if (o.kind != .label) return null;
    const arrow = o.as.label.attachment_ref orelse return null;
    return if (arrow.kind == .arrow) arrow.as.arrow.attached_object_ref else null;
}

/// DRAFT: The rows of the box `catalog.border_boxes` gives wire terminal `p` of row `row`: its border, the fill of its
/// inside in the color of its value or, where its glyph is drawn on that, in `catalog.tunnel_fill`, and from the top
/// left of its inside the glyphs of its kind and mode; each row in the color of its value names its wire.
fn borderBox(gpa: std.mem.Allocator, p: Paint, row: Row, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const o = p.object;
    const b = catalog.borderBox(o.class).?;
    const value = valueColor(o, row.wire);
    const flags: Flags = .{ .disabled = p.flags.disabled };
    const valued: Paint = .{ .object = o, .part = .fill, .flags = flags, .wire = row.wire, .color = value };
    var edge = valued;
    edge.rect = p.rect;
    if (b.node_ink) {
        edge.wire = null;
        edge.color = model.Color.of(catalog.node_border).?;
    }
    try out.append(gpa, edge);
    const inside = inset(p.rect, b.border);
    if (!geometry.isPositive(inside)) return;
    const tunnel = o.kind == .tunnel;
    const ground_glyph = groundGlyph(o);
    const marks = [_]struct { on: bool, role: catalog.Pattern.Role }{
        .{ .on = ground_glyph != null, .role = ground_glyph orelse .tunnel_brackets },
        .{ .on = tunnel and o.obj_flags.tunnel.uses_default, .role = .tunnel_default },
        .{ .on = row.linked, .role = .tunnel_linked_input },
        .{ .on = tunnel and o.as.tunnel.tunnel_link_ref != null, .role = .tunnel_linked_output },
    };
    var ground = valued;
    ground.rect = inside;
    if (ground_glyph != null) {
        ground.wire = null;
        ground.color = model.Color.of(catalog.tunnel_fill).?;
    }
    try out.append(gpa, ground);
    for (marks) |g| {
        if (!g.on) continue;
        var q = valued;
        q.part = .pattern;
        q.icon = catalog.pattern(g.role);
        q.rect = .{ .top = inside.top, .left = inside.left, .bottom = @intCast(inside.top + catalog.patterns[q.icon].height()), .right = @intCast(inside.left + catalog.patterns[q.icon].width) };
        q.origin = topLeft(q.rect);
        try out.append(gpa, q);
    }
}

/// DRAFT: The glyph drawn over `catalog.tunnel_fill` inside the box of terminal `o` on a structure's border: the arrow
/// of a shift register, the question mark of a selector, the brackets of a tunnel that indexes and the bars of one
/// of mode `unknown_2`; null where its inside is the color of its value.
fn groundGlyph(o: *const Object) ?catalog.Pattern.Role {
    if (o.class == .left_shift_register) return .shift_left_arrow;
    if (o.class == .right_shift_register) return .shift_right_arrow;
    if (o.class == .case_selector_terminal) return .selector_question;
    if (o.kind != .tunnel) return null;
    if (o.as.tunnel.indexes) return .tunnel_brackets;
    if (o.as.tunnel.tunnel_type == .unknown_2) return .tunnel_bars;
    return null;
}

/// DRAFT: The color of the value of terminal `o` on a structure's border whose wire is `w`: that of the pens of a
/// LabVIEW class where `w` carries one, else that `catalog.type_colors` gives a terminal of the type of `o`, else
/// `wireColor` of `w`.
fn valueColor(o: *const Object, w: ?*const Object) model.Color {
    if (w) |x| if (wireLook(x) == .pens) return wireColor(x);
    if (controlColor(o, .terminal)) |c| return model.Color.of(c).?;
    return if (w) |x| wireColor(x) else .{};
}

/// DRAFT: The box of the terminal that decides whether loop tunnel `t` takes an iteration's value, where its area lies
/// just below the tunnel's box and as wide: the tunnel's box drawn on over that area, its border that of
/// `catalog.node_borders` and its fill `catalog.tunnel_fill`, and the question mark of `tunnel_condition` in the color
/// of a boolean wire.
fn tunnelCondition(gpa: std.mem.Allocator, t: Paint, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const c = t.object.as.tunnel.condition_ref orelse return;
    const a = c.as.terminal.area;
    const b = t.rect;
    if (!geometry.isPositive(a) or a.top != b.bottom or a.left != b.left or a.right != b.right) return;
    const flags: Flags = .{ .disabled = t.flags.disabled };
    try out.append(gpa, .{ .object = c, .part = .fill, .flags = flags, .rect = .{ .top = a.top - 1, .left = a.left, .bottom = a.bottom, .right = a.right }, .color = model.Color.of(catalog.node_border).? });
    try out.append(gpa, .{ .object = c, .part = .fill, .flags = flags, .rect = .{ .top = a.top - 1, .left = a.left + 1, .bottom = a.bottom - 1, .right = a.right - 1 }, .color = model.Color.of(catalog.tunnel_fill).? });
    try placedAt(gpa, out, c, catalog.pattern(.tunnel_condition), a.left + 3, a.top + 1, model.Color.of(catalog.typeColor(.boolean, .wire).?).?, flags);
}

/// DRAFT: Where object `o` is drawn for an arrow to point at: the rect of its function icon where `rows` paints
/// one, else `targetRect`.
fn drawnRect(rows: []const Paint, o: *const Object) Rect {
    for (rows) |p| {
        if (p.part == .function_icon and p.object == o) return p.rect;
    }
    return targetRect(o);
}

/// DRAFT: The two pixels an attachment arrow from a label in `label` to an object drawn in `target` runs between: in
/// `right` and `bottom` its tip, where the line from the middle pixel of the label to that of the target enters the
/// target, and in `left` and `top` the start of its shaft, where the line from the tip to the middle pixel of the
/// label enters the label; null where the target has no area or a line meets no rect.
fn arrowEnds(label: Rect, target: Rect) ?[2]model.Point {
    if (!geometry.isPositive(target)) return null;
    const from = middlePixel(label);
    const tip = rayPixel(from, middlePixel(target), target) orelse return null;
    const tail = rayPixel(.{ @floatFromInt(tip[0]), @floatFromInt(tip[1]) }, from, label) orelse return null;
    return .{ .{ .v = tail[1], .h = tail[0] }, .{ .v = tip[1], .h = tip[0] } };
}

fn middlePixel(r: Rect) [2]f64 {
    return .{ @floor((@as(f64, @floatFromInt(r.left)) + @as(f64, @floatFromInt(r.right))) / 2), @floor((@as(f64, @floatFromInt(r.top)) + @as(f64, @floatFromInt(r.bottom))) / 2) };
}

/// DRAFT: The pixel where the ray from `from` through `to` enters `r`, the nearer side it crosses on each axis it
/// moves along; null where the points coincide or `r` lies behind `from`.
fn rayPixel(from: [2]f64, to: [2]f64, r: Rect) ?[2]i16 {
    const near = [2][2]f64{ .{ @floatFromInt(r.left), @floatFromInt(r.right) }, .{ @floatFromInt(r.top), @floatFromInt(r.bottom) } };
    const span = [2]f64{ to[0] - from[0], to[1] - from[1] };
    const n = @sqrt(span[0] * span[0] + span[1] * span[1]);
    if (n == 0) return null;
    var d = -std.math.inf(f64);
    for (0..2) |k| {
        const u = span[k] / n;
        if (u > 0) d = @max(d, (near[k][0] - from[k]) / u) else if (u < 0) d = @max(d, (near[k][1] - from[k]) / u);
    }
    if (!(d >= 0) or !std.math.isFinite(d)) return null;
    var at: [2]i16 = undefined;
    for (0..2) |k| at[k] = std.math.lossyCast(i16, @floor(from[k] + span[k] / n * d));
    return at;
}

fn targetRect(o: *const Object) Rect {
    if (!bounded(o)) {
        if (o.kind.is(model.Terminal)) return o.as.terminal.area;
        return .{};
    }
    if (o.class != .array or o.kind != .control) return o.area;
    const own = o.area;
    var best: ?Rect = null;
    for (o.as.control.parts.items()) |p| {
        if (p.class != .chrome or !bounded(p)) continue;
        const b = p.area;
        if (b.right != own.right or b.bottom != own.bottom) continue;
        if (b.left <= own.left and b.top <= own.top) continue;
        if (best == null or area(b) > area(best.?)) best = b;
    }
    return best orelse own;
}

/// DRAFT: The part of `o`, a control under a constant, that shows its value: its item list where it has one, else
/// its numeric display; null where it has neither.
/// DRAFT: The display of ring `o` where it shows one, its numeric display lying inside its area.
fn ringDisplay(o: *const Object) ?*const Object {
    if (o.class != .enum_ring) return null;
    for (o.as.control.parts.items()) |q| {
        if (q.class == .numeric_display and bounded(q) and contains(o.area, q.area)) return q;
    }
    return null;
}

/// DRAFT: The text item list `d` shows, the item its index names; empty for another part or where the index names none.
fn itemShown(d: *const Object) Slice(u8) {
    if (d.class != .item_list) return .empty;
    const items = d.as.part.buf_value.items();
    const k = d.as.part.index;
    return if (k >= 0 and k < items.len) items[@intCast(k)] else .empty;
}

/// DRAFT: Whether `o` is a refnum control of a refnum to a control or another VI Server object.
/// DRAFT: Whether `o` is a refnum constant of a VISA, IVI or tag refnum that holds an I/O name.
fn ioRefnum(o: *const Object) bool {
    for (o.children.items()) |c| {
        if (c.class != .io_name) continue;
        const t = types.resolved(heap.typeOf(o) orelse return false);
        if (t.code.shape() != .refnum) return false;
        return switch (t.as.refnum.kind) {
            .visa, .ivi, .user_defined_tag => true,
            else => false,
        };
    }
    return false;
}

fn controlRefnum(o: *const Object) bool {
    if (o.class != .refnum) return false;
    const t = types.resolved(heap.typeOf(o) orelse return false);
    return t.code.shape() == .refnum and t.as.refnum.kind == .lv_object_control;
}

fn valueShown(o: *const Object) ?*const Object {
    var display: ?*const Object = null;
    for (o.as.control.parts.items()) |p| {
        if (!bounded(p)) continue;
        if (p.class == .item_list) return p;
        if (p.class == .numeric_display) display = p;
    }
    return display;
}

fn captioned(o: *const Object) bool {
    return switch (o.class) {
        .case_selector_label => true,
        .text_label => !o.obj_flags.label.hidden,
        else => !isStructure(o) and !isNode(o) and (o.class == .constant or textOf(o).len != 0),
    };
}

/// DRAFT: The text a label or a part shows: that of its text record, its runs in order, else of its text; where it has
/// none and a panel terminal holds it, the name of that terminal; empty for any other object.
fn captionText(arena: std.mem.Allocator, o: *const Object) error{OutOfMemory}!Slice(u8) {
    if (o.kind != .label and o.kind != .part) return .empty;
    const part_of = o.as.part;
    const own: Slice(u8) = if (part_of.text_record) |r| switch (r.runs.len) {
        0 => .empty,
        1 => r.runs.items()[0],
        else => join: {
            var all: std.ArrayList(u8) = .empty;
            for (r.runs.items()) |run| try all.appendSlice(arena, run.items());
            break :join .of(all.items);
        },
    } else part_of.text_rec_field.text;
    if (own.len != 0) return own;
    const owner = o.owner orelse return own;
    return if (owner.class == .panel_terminal) owner.as.terminal_holder.name else own;
}

fn isNode(o: *const Object) bool {
    return o.kind.is(model.Node);
}

/// DRAFT: The fills of the rectangles an array shell wraps its elements in, white inside a line in `color`: the decorations
/// of the array that no other of its decorations holds wholly and that hold no numeric of a smaller box than the largest
/// decoration holding it.
fn shellWraps(rows: []const Row, at: u32, color: model.Color, out: *std.ArrayList(Paint), gpa: std.mem.Allocator) error{OutOfMemory}!void {
    const c = color.stored() orelse return;
    const row = rows[at];
    wraps: for (rows[at + 1 .. row.end], at + 1..) |w, wi| {
        if (w.parent != at or w.object.class != .chrome or !bounded(w.object)) continue;
        const wrap = w.object.area;
        for (rows[at + 1 .. row.end], at + 1..) |k, ki| {
            if (k.parent != at or !bounded(k.object)) continue;
            const b = k.object.area;
            if (ki != wi and k.object.class == .chrome and contains(b, wrap) and !contains(wrap, b)) continue :wraps;
            if (k.object.class == .numeric and contains(wrap, b) and area(wrap) < largestHolder(rows, at, b)) continue :wraps;
        }
        try fill(gpa, out, row.object, wrap, pure_white);
        try ring(gpa, out, row.object, wrap, 1, c);
    }
}

fn contains(outer: Rect, inner: Rect) bool {
    return outer.left <= inner.left and outer.top <= inner.top and outer.right >= inner.right and outer.bottom >= inner.bottom;
}

fn largestHolder(rows: []const Row, at: u32, b: Rect) i64 {
    var best: i64 = -1;
    for (rows[at + 1 .. rows[at].end]) |k| {
        if (k.parent != at or k.object.class != .chrome or !bounded(k.object)) continue;
        if (contains(k.object.area, b)) best = @max(best, area(k.object.area));
    }
    return best;
}

fn diagramList(gpa: std.mem.Allocator, arena: std.mem.Allocator, rows: *Rows, out: *std.ArrayList(Paint), images: []const Image) error{OutOfMemory}!void {
    const all = rows.all.items;
    for (all) |*r| r.image = imageOf(r.object, images);
    hide(all);
    mark(all);
    var visible: std.ArrayList(u32) = .empty;
    defer visible.deinit(gpa);
    for (all, 0..) |r, k| {
        if (r.object.kind != .wire or !visibleWire(rows, @intCast(k))) continue;
        try visible.append(gpa, @intCast(k));
        all[k].keep = true;
        all[k].visible = true;
    }
    borders(rows, visible.items);
    for (all, 0..) |*r, k| {
        if (!r.keep and drawable(all, @intCast(k))) {
            r.keep = true;
            if (r.rect == null and r.constant != none) r.rect = geometry.body(r.object);
        }
        if (r.disabled) r.flags.disabled = true;
        if (r.object.class == .text_label) r.rect = iconLabel(r.object) orelse r.rect;
    }
    try glyphs(gpa, all);
    const order = try byDepth(gpa, all, kept);
    defer gpa.free(order);
    var list: std.ArrayList(Paint) = .empty;
    defer list.deinit(gpa);
    try layOut(gpa, arena, all, visible.items, order, &list);
    annotate(all, rows, list.items);
    out.* = .fromOwnedSlice(try arena.dupe(Paint, list.items));
}

fn layOut(gpa: std.mem.Allocator, arena: std.mem.Allocator, rows: []const Row, visible: []const u32, order: []const u32, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    var glyph_rows: std.ArrayList(u32) = .empty;
    defer glyph_rows.deinit(gpa);
    for (rows, 0..) |r, k| {
        if (r.glyph_of != none) try glyph_rows.append(gpa, @intCast(k));
    }
    for (order) |at| {
        if (phaseOf(rows, at) != .decoration) continue;
        try out.append(gpa, imaged(rows[at]) orelse rowOf(rows[at]));
        try decorationFills(gpa, out, rows[at].object);
    }
    var wires = visible.len;
    while (wires > 0) {
        wires -= 1;
        const at = visible[wires];
        var p = rowOf(rows[at]);
        p.color = wireColor(rows[at].object);
        const band = wireBand(rows[at].object);
        p.icon = @backingInt(band.look);
        p.band_top = band.top;
        p.band_bottom = band.bottom;
        try wireMargin(gpa, out, p.object, band);
        try shellRows(gpa, out, p.object, band);
        if (band.look != .pens) try wireRows(gpa, out, p.object, p.color);
        try out.append(gpa, p);
    }
    for (order) |at| {
        if (phaseOf(rows, at) != .structure) continue;
        var p = rowOf(rows[at]);
        p.color = if (rows[at].constant != none) constantColor(p.object) else frameBackground(p.object);
        try out.append(gpa, p);
        if (rows[at].object.class == .array) {
            try shellWraps(rows, at, p.color, out, gpa);
            try elementCells(gpa, out, p.object, rows[at].flags.disabled);
            if (rows[at].constant != none) try arrayIndexes(gpa, out, p.object, p.color);
        }
        if (rows[at].object.class == .in_place_element_structure) try inPlaceBand(gpa, out, p.object, p.rect);
        if (rows[at].object.class == .cluster and rows[at].constant != none) try clusterShell(gpa, out, p.object, p.rect, p.color);
        try border(gpa, out, p.object, rows[at].flags);
        for (glyph_rows.items) |gk| {
            const g = rows[gk];
            if (g.glyph_of != at) continue;
            var flags = g.flags;
            flags.wire_terminal = false;
            flags.glyph = true;
            flags.disabled = flags.disabled or rows[at].flags.disabled;
            const t = g.object.as.terminal;
            const stops = for (rows[at + 1 .. rows[at].end]) |c| {
                if (c.parent == at and c.object.class == .conditional_terminal) break true;
            } else false;
            const chosen = for (catalog.terminal_pictures, 0..) |q, n| {
                if (q.term_bmps == t.term_bmps and q.stops == stops) break n;
            } else for (catalog.terminal_pictures, 0..) |q, n| {
                if (q.term_bmps == t.term_bmps and !q.stops) break n;
            } else null;
            if (chosen) |n| {
                const q = catalog.terminal_pictures[n];
                const inside: Rect = .{ .top = t.area.top + q.inset, .left = t.area.left + q.inset, .bottom = t.area.bottom - q.inset, .right = t.area.right - q.inset };
                try out.append(gpa, .{ .object = g.object, .part = .fill, .flags = flags, .rect = inside, .color = model.Color.of(q.fill).? });
                const ink = if (errorWired(rows, visible, g.object)) catalog.typeColor(.error_cluster, .terminal).? else q.color;
                try placedAt(gpa, out, g.object, catalog.patternOf(catalog.TerminalPicture, n), t.area.left, t.area.top, model.Color.of(ink).?, flags);
            } else try out.append(gpa, .{ .object = g.object, .flags = flags, .rect = t.area });
        }
        if (rows[at].object.class == .while_loop) try whileArrow(gpa, out, p.object, .{ .disabled = rows[at].flags.disabled });
    }
    var ranked: std.ArrayList(Ranked) = .empty;
    defer ranked.deinit(gpa);
    try backings(gpa, rows, order, true, &ranked, out);
    for ([_]Phase{ .selector, .wire_terminal, .wire_object, .solid }) |phase| {
        ranked.clearRetainingCapacity();
        for (order) |at| {
            if (phaseOf(rows, at) != phase) continue;
            const o = rows[at].object;
            const key: i64 = switch (phase) {
                .wire_terminal => @as(i64, borderRank(o)) << 32 | (if (rows[at].appear == none) 0 else rows[at].appear),
                .wire_object => 0,
                else => -area(rowOf(rows[at]).rect),
            };
            try ranked.append(gpa, .{ .at = at, .key = key });
        }
        std.sort.block(Ranked, ranked.items, {}, byKey);
        for (ranked.items) |x| {
            var p = rowOf(rows[x.at]);
            if (phase == .selector) {
                p.part = .fill;
                p.rect = selectorBox(p.rect);
                p.color = model.Color.of(pure_white).?;
            }
            const row_node = if (phase == .solid) RowNode.of(p.object) else null;
            if (row_node) |k| {
                p.color = model.Color.of(k.look(p.object).border).?;
            } else if (catalog.growNode(p.object.class) != null) {
                p.color = model.Color.of(catalog.node_border).?;
            } else if (catalog.iconFill(p.object.class)) |c| p.color = model.Color.of(c).?;
            if (p.object.class == .panel_terminal) p.color = typeColor(p.object.as.terminal_holder.dco_ref, .terminal);
            const glyph_node = glyphNode(p.object);
            if (glyph_node) |v| p.color = typeColor(v.typed, .terminal);
            if (rows[x.at].constant != none) p.color = constantColor(p.object);
            if (isTextNode(p.object)) p.color = if (p.object.as.node.background_color.kind == .rgb) p.object.as.node.background_color else model.Color.of(pure_white).?;
            if (p.object.class == .bundle_by_name) p.color = model.Color.of(catalog.node_border).?;
            if (functionIcon(p.object)) |icon| {
                p.part = .function_icon;
                p.icon = icon.row;
                p.rect = icon.rect;
            }
            try out.append(gpa, p);
            if (phase == .selector) try selectorStrip(gpa, out, p.object, p.rect);
            if (catalog.growNode(p.object.class)) |g| try grown(gpa, p, g, out);
            if (std.mem.findScalar(Object.Class, &catalog.node_border_classes, p.object.class) != null) try sides(gpa, p.object, .{ .disabled = p.flags.disabled }, model.Color.of(catalog.node_border).?, out);
            if (p.object.class == .panel_terminal) {
                if (p.object.obj_flags.terminal_holder.view_as_icon) try iconTerminal(gpa, p, out) else try boxTerminal(gpa, p, out);
            }
            if (glyph_node) |v| try glyphRows(gpa, p, v, out);
            if (phase == .wire_terminal) try borderBox(gpa, p, rows[x.at], out);
            if (p.object.class == .loop_tunnel) try tunnelCondition(gpa, p, out);
            if (p.object.class == .bundle_by_name) try byNameRows(gpa, p, out);
            if (row_node) |k| try rowFills(gpa, p.object, k, out);
            if (p.object.class == .decompose_data_val_ref_node) try referenceGlyph(gpa, p.object, out);
            if (isTextNode(p.object)) {
                try textNodeBand(gpa, out, p.object);
                try textNodeCode(gpa, out, p.object);
                try textNodeTitle(gpa, out, p.object);
            }
            if (expressIcon(p.object)) |r| {
                try out.append(gpa, .{ .object = p.object, .part = .icon, .rect = r });
                try gripChevron(gpa, p.object, out);
            }
            if (p.object.class == .polymorphic_selector) try selectorFills(gpa, p.object, out);
            if (rows[x.at].constant != none and p.object.kind == .control) try constantBox(gpa, out, p.object, p.color);
            if (rows[x.at].constant != none and p.object.class == .enum_ring) try arrowFills(gpa, p.object, p.color, out);
            if (rows[x.at].constant != none) try browseFills(gpa, p.object, p.color, out);
        }
    }
    for (visible) |at| {
        for (rows[at].object.as.wire.terminals.items()) |end| {
            try coercionDot(gpa, out, end orelse continue);
        }
    }
    for (visible) |at| {
        if (brokenCross(rows[at].object)) |p| try out.append(gpa, p);
    }
    try backings(gpa, rows, order, false, &ranked, out);
    for (order) |at| {
        if (!bounded(rows[at].object) or arrowTarget(rows[at].object) == null) continue;
        var p = rowOf(rows[at]);
        p.part = .arrow;
        try out.append(gpa, p);
    }
    const texts = out.items.len;
    for (order) |at| {
        if (phaseOf(rows, at) == .solid) {
            if (RowNode.of(rows[at].object)) |k| {
                if (k != .call_library or !rows[at].object.obj_flags.call_library.shows_types) try rowTexts(gpa, rows[at].object, k, out);
            }
        }
        if (rows[at].object.class == .bundle_by_name and phaseOf(rows, at) == .solid) try byNameTexts(gpa, rows[at].object, out);
        if (rows[at].constant != none and rows[at].object.kind == .control) {
            const off: Flags = .{ .disabled = rows[at].flags.disabled };
            if (valueShown(rows[at].object)) |d| try out.append(gpa, .{ .object = d, .part = .text, .flags = off, .rect = d.area, .element = elementShown(rows[at].object), .text = itemShown(d) });
            if (ringDisplay(rows[at].object)) |d| try out.append(gpa, .{ .object = d, .part = .text, .flags = off, .rect = d.area });
            if (rows[at].object.class == .array and phaseOf(rows, at) == .structure) {
                const a = rows[at].object;
                const first = a.as.control.index_values.items();
                var dim: usize = 0;
                for (a.as.control.parts.items()) |index| {
                    if (!isIndex(a, index)) continue;
                    const shown: u32 = if (dim < first.len) @intCast(@max(first[dim], 0)) else 0;
                    dim += 1;
                    for (index.as.control.parts.items()) |d| {
                        if (d.class == .numeric_display) try out.append(gpa, .{ .object = d, .part = .text, .flags = off, .rect = d.area, .element = shown });
                    }
                }
            }
        }
        const o = rows[at].object;
        if (o.class == .polymorphic_selector) {
            for (o.as.control.parts.items()) |l| {
                if (l.class == .item_list) try out.append(gpa, .{ .object = l, .part = .text, .rect = l.area, .text = itemShown(l) });
            }
        }
        if (!captioned(rows[at].object)) continue;
        var p = rowOf(rows[at]);
        p.part = .text;
        p.text = try captionText(arena, o);
        try out.append(gpa, p);
    }
    const end = out.items.len;
    var dropped: std.ArrayList(usize) = .empty;
    defer dropped.deinit(gpa);
    for (order) |at| {
        if (rows[at].constant == none or rows[at].object.class != .array or phaseOf(rows, at) != .structure) continue;
        try cellTexts(gpa, out, rows[at].object, texts, end, &dropped);
    }
    std.mem.sortUnstable(usize, dropped.items, {}, std.sort.asc(usize));
    var unique: usize = 0;
    for (dropped.items) |k| {
        if (unique > 0 and dropped.items[unique - 1] == k) continue;
        dropped.items[unique] = k;
        unique += 1;
    }
    out.orderedRemoveMany(dropped.items[0..unique]);
}

/// DRAFT: The backing rows of the labels of `order` that draw one, the larger first: of the labels of subdiagrams
/// where `subdiagrams`, else of the others.
fn backings(gpa: std.mem.Allocator, rows: []const Row, order: []const u32, subdiagrams: bool, ranked: *std.ArrayList(Ranked), out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    ranked.clearRetainingCapacity();
    for (order) |at| {
        const o = rows[at].object;
        if (phaseOf(rows, at) != .label or !backed(rows, at) or (o.as.part.part_role == .subdiagram_label) != subdiagrams) continue;
        try ranked.append(gpa, .{ .at = at, .key = -area(rowOf(rows[at]).rect) });
    }
    std.sort.block(Ranked, ranked.items, {}, byKey);
    for (ranked.items) |x| {
        var p = rowOf(rows[x.at]);
        p.part = .backing;
        try out.append(gpa, p);
    }
}

/// DRAFT: For each cell of array `a` under a constant, each text row of `out` from `from` to `to` of an object its
/// element holds or the element itself, moved from the element's cell to that cell, the row itself in the element's
/// cell: where the cell shows no element of the constant's value, none of the text of a string's value, the place of
/// such a row in the element's cell added to `dropped`, and another in black taken 6 tenths of the way to white.
fn cellTexts(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), a: *const Object, from: usize, to: usize, dropped: *std.ArrayList(usize)) error{OutOfMemory}!void {
    if (a.kind != .control) return;
    const cells = Cells.of(a) orelse return;
    const element = a.as.control.ddo_ref.?;
    const faint = pale(model.Color.of(pure_black).?);
    for (from..to) |k| {
        const t = out.items[k];
        if (t.part != .text) continue;
        var at: ?*const Object = t.object;
        while (at) |x| : (at = x.owner) {
            if (x == element) break;
        } else continue;
        const value = t.object.owner != null and t.object.owner.?.class == .string and !isCaption(t.object);
        for (0..@intCast(cells.down)) |row| {
            for (0..@intCast(cells.across)) |col| {
                const c: Cells.Cell = .{ .col = @intCast(col), .row = @intCast(row) };
                const r = cells.rect(c);
                var moved = t;
                if (cells.past(c)) {
                    if (value) {
                        if (std.meta.eql(c, cells.own)) try dropped.append(gpa, k);
                        continue;
                    }
                    moved.color = faint;
                }
                moved.element = cells.index(c);
                if (std.meta.eql(c, cells.own)) {
                    out.items[k] = moved;
                    continue;
                }
                moved.flags.cell = true;
                moved.rect = geometry.shift(t.rect, .{ .h = r.left - cells.element.left, .v = r.top - cells.element.top });
                try out.append(gpa, moved);
            }
        }
    }
}

/// DRAFT: Whether text label `t` is the label of the control that holds it.
fn isCaption(t: *const Object) bool {
    const c = t.owner orelse return true;
    return c.kind != .control or c.as.control.label == t;
}

/// DRAFT: Of control `o` under a constant, the place in the constant's value of the element the cell of the array
/// whose element it is shows; 0 where no such array holds it.
fn elementShown(o: *const Object) u32 {
    const a = o.owner orelse return 0;
    if (a.class != .array or a.kind != .control or a.as.control.ddo_ref != o) return 0;
    const cells = Cells.of(a) orelse return 0;
    return cells.index(cells.own);
}

/// DRAFT: The width of the bar a string constant draws at the left of its box, and how far the bar reaches right of
/// the part of the control that it draws a backslash in where that part is not hidden.
const string_bar = 4;
const string_bar_beyond = 2;

/// DRAFT: The rows of the bar at the left of `chrome`, the box of `o`, a string constant, in `color`: `string_bar`
/// wide, or where a control part of `o` is not hidden, to `string_bar_beyond` right of that part, which draws a
/// backslash centered in it.
fn stringBar(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, chrome: Rect, color: model.Color) error{OutOfMemory}!void {
    const c = color.stored() orelse return;
    for (o.as.control.parts.items()) |q| {
        if (q.class != .control_part or q.obj_flags.part.hidden) continue;
        try fill(gpa, out, o, .{ .left = chrome.left, .top = chrome.top, .right = q.area.right + string_bar_beyond, .bottom = chrome.bottom }, c);
        const glyph = catalog.patterns[catalog.pattern(.backslash)];
        return placed(gpa, out, o, .backslash, q.area.left + @divTrunc(width(q.area) - glyph.width, 2), q.area.top + @divTrunc(height(q.area) - glyph.height(), 2), color);
    }
    try fill(gpa, out, o, .{ .left = chrome.left, .top = chrome.top, .right = chrome.left + string_bar, .bottom = chrome.bottom }, c);
}

/// DRAFT: How far right of the left of its box the glyph of a path constant lies, centered down it, that of an
/// I/O name constant or of a refnum constant that holds an I/O name, centered down it a pixel nearer its bottom
/// where that leaves an odd count, and that of a VI Server refnum constant, `vi_server_glyph_top` below its top.
const path_glyph_left = 3;
const vi_server_glyph_top = 3;

/// DRAFT: The row of the glyph of an I/O name that `o` draws in its box `chrome`.
fn ioNameGlyph(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, chrome: Rect, color: model.Color) error{OutOfMemory}!void {
    try placed(gpa, out, o, .io_name, chrome.left + path_glyph_left, chrome.top + @divTrunc(height(chrome) - catalog.patterns[catalog.pattern(.io_name)].height() + 1, 2), color);
}

/// DRAFT: The marker a numeric constant whose radix part shows draws by the conversion of the format of its display,
/// a number of an integer type shown as a fraction being shown in decimal, and where it lies from the top left of its radix part.
const RadixMarker = enum {
    decimal,
    hex,
    binary,

    fn of(conversion: u8) ?RadixMarker {
        return switch (conversion) {
            'd', 'u', 'f' => .decimal,
            'x', 'X' => .hex,
            'b', 'B' => .binary,
            else => null,
        };
    }

    fn role(m: RadixMarker) catalog.Pattern.Role {
        return switch (m) {
            .decimal => .radix_decimal,
            .hex => .radix_hex,
            .binary => .radix_binary,
        };
    }

    fn at(m: RadixMarker) model.Point {
        return switch (m) {
            .hex => .{ .h = 1, .v = 5 },
            .decimal, .binary => .{ .h = 1, .v = 3 },
        };
    }
};

/// DRAFT: The conversion letter of a format such as `%#x`: the first letter past its flags, width and precision;
/// `d` of no format.
fn conversionOf(format: []const u8) ?u8 {
    if (format.len == 0) return 'd';
    if (format[0] != '%') return null;
    for (format[1..]) |c| {
        if (std.ascii.isAlphabetic(c)) return c;
        if (!std.ascii.isDigit(c) and std.mem.findScalar(u8, "-+ #0._", c) == null) return null;
    }
    return null;
}

/// DRAFT: The rows of control `o` under a constant, in `color`, the color of its whole row, in its box, the largest of the parts that lie
/// inside its area, its control parts of a Boolean and else its chrome parts, or else its area: of a Boolean control whose box is 16 pixels
/// wide and 14 tall and whose value the constant gives, the pattern of that value; of an icon constant, its picture; else a ring 2 pixels wide inward from the edges of the box, inside it of a refnum of a control the background its largest chrome part stores, else white, with a bar at its left of a string, the glyph of a path centered down it, that of an I/O name near its top, the frame of the display of a ring that lies inside its area, and the marker
/// of a numeric shown in decimal, hexadecimal or binary at its radix part where that lies inside the box.
fn constantBox(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, color: model.Color) error{OutOfMemory}!void {
    const c = color.stored() orelse return;
    switch (o.class) {
        .array, .cluster, .type_definition => return,
        .icon_constant => return iconConstant(gpa, out, o),
        .object_refnum => if (classConstant(o)) |r| return classFrame(gpa, out, o, r),
        else => {},
    }
    if (o.owner) |a| if (a.class == .array and isIndex(a, o)) return;
    const parts = o.as.control.parts.items();
    var largest: ?*const Object = null;
    for (parts) |q| {
        const boxed = if (o.class == .boolean) q.class == .control_part else q.class == .chrome;
        if (boxed and bounded(q) and contains(o.area, q.area) and (largest == null or area(q.area) > area(largest.?.area))) largest = q;
    }
    const chrome = if (largest) |q| q.area else o.area;
    const ground: u32 = if (!controlRefnum(o)) pure_white else if (largest) |q| (if (q.kind == .part) q.as.part.background_color.stored() orelse pure_white else pure_white) else pure_white;
    const shown = catalog.patterns[catalog.pattern(.boolean_true)];
    if (o.class == .boolean and width(chrome) == shown.width and height(chrome) == shown.height()) if (valueOf(o)) |v| if (v.kind == .boolean) {
        return placed(gpa, out, o, if (v.as.boolean) .boolean_true else .boolean_false, chrome.left, chrome.top, color);
    };
    try ring(gpa, out, o, chrome, 2, c);
    try fill(gpa, out, o, inset(chrome, 2), ground);
    switch (o.class) {
        .string => try stringBar(gpa, out, o, chrome, color),
        .path => try placed(gpa, out, o, .path, chrome.left + path_glyph_left, chrome.top + @divTrunc(height(chrome) - catalog.patterns[catalog.pattern(.path)].height(), 2), color),
        .io_name => try ioNameGlyph(gpa, out, o, chrome, color),
        .refnum => if (controlRefnum(o)) {
            try placed(gpa, out, o, .vi_server_refnum, chrome.left + path_glyph_left, chrome.top + vi_server_glyph_top, color);
        } else if (ioRefnum(o)) try ioNameGlyph(gpa, out, o, chrome, color),
        else => {},
    }
    if (ringDisplay(o)) |d| {
        try ring(gpa, out, o, d.area, 1, pure_black);
        try fill(gpa, out, o, inset(d.area, 1), pure_white);
    }
    for (parts) |q| {
        if (o.class == .enum_ring and q.class == .chrome and bounded(q) and contains(chrome, q.area) and !std.meta.eql(q.area, chrome)) try placed(gpa, out, o, .ring_arrows, q.area.left, q.area.top, color);
        if (o.class == .enum_ring or q.class != .numeric_display or !bounded(q) or !contains(o.area, q.area)) continue;
        const marker = RadixMarker.of(conversionOf(q.as.part.format_style.items()) orelse continue) orelse continue;
        const radix = for (parts) |r| {
            if (r.class == .control_part and bounded(r) and contains(chrome, r.area)) break r.area;
        } else continue;
        try placed(gpa, out, o, marker.role(), radix.left + marker.at().h, radix.top + marker.at().v, color);
    }
    const t = o.owner orelse return;
    if (t.class == .type_definition) try definitionCorner(gpa, out, o, t);
}

/// DRAFT: The corner of type definition `t` drawn over control `o` it holds: at the top left of each bounded chrome
/// part of `t`, in its foreground color.
fn definitionCorner(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, t: *const Object) error{OutOfMemory}!void {
    for (t.as.control.parts.items()) |q| {
        if (q.class == .chrome and bounded(q)) try placed(gpa, out, o, .type_definition_corner, q.area.left, q.area.top, q.as.part.fg_color);
    }
}

/// DRAFT: The rows of icon constant `o` that its chrome part draws in the middle of itself: a frame
/// `icon_constant_frame` pixels wide in its foreground color around a box in its background color, and over the box the
/// letters `catalog.icon_constants` gives for the image of the constant's frame part in its foreground color.
fn iconConstant(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object) error{OutOfMemory}!void {
    const image = partImage(o, .frame);
    const n = for (catalog.icon_constants, 0..) |x, k| {
        if (x.image == image) break k;
    } else return;
    for (o.as.control.parts.items()) |q| {
        if (q.class != .chrome or !bounded(q)) continue;
        const ink = q.as.part.fg_color.stored() orelse return;
        const k = catalog.patternOf(catalog.IconConstant, n);
        const glyph = catalog.patterns[k];
        const w: i16 = glyph.width + 2 * icon_constant_frame;
        const h: i16 = glyph.height() + 2 * icon_constant_frame;
        const left: i16 = @intCast(q.area.left + @divTrunc(width(q.area) - w, 2));
        const bottom: i16 = @intCast(q.area.bottom - @divTrunc(height(q.area) - h, 2));
        const box: Rect = .{ .left = left, .top = bottom - h, .right = left + w, .bottom = bottom };
        try fill(gpa, out, o, box, ink);
        if (q.as.part.background_color.stored()) |back| try fill(gpa, out, o, inset(box, icon_constant_frame), back);
        return placedAt(gpa, out, o, k, left + icon_constant_frame, bottom - h + icon_constant_frame, q.as.part.fg_color, .{});
    }
}

const icon_constant_frame = 2;

/// DRAFT: The box of `o`, an object refnum under a constant, beside its label, where it has the size of
/// `catalog.class_constant_frame`; null otherwise.
fn classConstant(o: *const Object) ?Rect {
    const f = catalog.class_constant_frame;
    const r = geometry.body(o);
    return if (width(r) == f.width and height(r) == f.height) r else null;
}

/// DRAFT: The rows of a constant of a LabVIEW class at `r`: the box of `catalog.class_constant_frame`, and over its
/// square the icon of the class its link names.
fn classFrame(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, r: Rect) error{OutOfMemory}!void {
    const f = catalog.class_constant_frame;
    try out.append(gpa, .{ .object = o, .part = .picture, .icon = catalog.class_constant_picture, .rect = r });
    try out.append(gpa, .{ .object = o, .part = .icon, .rect = iconSquare(r.left + f.icon_left, r.top + f.icon_top) });
}

/// DRAFT: The square of an icon whose top left is at `left`, `top`.
fn iconSquare(left: i32, top: i32) Rect {
    return .{ .left = @intCast(left), .top = @intCast(top), .right = @intCast(left + pictures.Icon.side), .bottom = @intCast(top + pictures.Icon.side) };
}

/// DRAFT: The value a constant gives control `o`: the constant's value where the constant holds it, else the member
/// of the value of the cluster whose member list names it, in its place there.
fn valueOf(o: *const Object) ?types.Data {
    const holder = o.owner orelse return null;
    if (holder.class == .constant) return holder.as.constant.const_value;
    const cluster = holder.owner orelse return null;
    if (cluster.kind != .control or cluster.class != .cluster) return null;
    const v = valueOf(cluster) orelse return null;
    if (v.kind != .cluster) return null;
    const members = cluster.as.control.member_list.items();
    const values = v.as.cluster.items();
    if (members.len != values.len) return null;
    for (members, values) |m, x| {
        if (m == o) return x;
    }
    return null;
}

/// DRAFT: The width of the top row of the down arrow a polymorphic selector, a ring or an I/O name draws at the middle
/// of its arrow part, rounded up and to the left: row k from the top 2k pixels narrower, down to a row 1 pixel wide.
const arrow_width = 7;

/// DRAFT: The fills of polymorphic selector `o`: each decoration from the last, in its fg_color with its inside in its
/// background_color, then its down arrow in the fg_color of the first.
fn selectorFills(gpa: std.mem.Allocator, o: *const Object, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const parts = o.as.control.parts.items();
    var ink: model.Color = .{};
    var k = parts.len;
    while (k > 0) {
        k -= 1;
        const c = parts[k];
        if (c.class != .chrome or !bounded(c)) continue;
        const a = c.area;
        ink = c.as.part.fg_color;
        try out.append(gpa, .{ .object = o, .part = .fill, .rect = a, .color = ink });
        try out.append(gpa, .{ .object = o, .part = .fill, .rect = .{ .top = a.top + 1, .left = a.left + 1, .bottom = a.bottom - 1, .right = a.right - 1 }, .color = c.as.part.background_color });
    }
    try arrowFills(gpa, o, ink, out);
}

/// DRAFT: Of `o`, an I/O name or a refnum that holds one, the rows of the browse button of the I/O name in `ink`:
/// in each of its arrow parts that is not hidden a line down its left edge and the down arrow.
fn browseFills(gpa: std.mem.Allocator, o: *const Object, ink: model.Color, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const name = if (o.class == .io_name) o else if (o.class == .refnum) for (o.children.items()) |c| {
        if (c.class == .io_name) break c;
    } else return else return;
    for (name.as.control.parts.items()) |c| {
        if (c.class != .control_part or !bounded(c) or c.obj_flags.part.hidden) continue;
        try out.append(gpa, .{ .object = o, .part = .fill, .rect = .{ .top = c.area.top, .left = c.area.left, .bottom = c.area.bottom, .right = c.area.left + 1 }, .color = ink });
    }
    try arrowFills(gpa, name, ink, out);
}

/// DRAFT: The rows of the down arrow in `ink` in each arrow part of control `o` that is not hidden.
fn arrowFills(gpa: std.mem.Allocator, o: *const Object, ink: model.Color, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    for (o.as.control.parts.items()) |c| {
        if (c.class != .control_part or !bounded(c) or c.obj_flags.part.hidden) continue;
        const a = c.area;
        var w: i16 = arrow_width;
        var at: model.Point = .{ .v = @intCast(a.top + @divTrunc(height(a) - @divTrunc(w + 1, 2), 2)), .h = @intCast(a.left + @divTrunc(width(a) - w, 2)) };
        while (w > 0) : (w -= 2) {
            try out.append(gpa, .{ .object = o, .part = .fill, .rect = .{ .top = at.v, .left = at.h, .bottom = at.v + 1, .right = at.h + w }, .color = ink });
            at = .{ .v = at.v + 1, .h = at.h + 1 };
        }
    }
}

/// DRAFT: The kinds of node LabVIEW draws as a strip above rows inside a border: property, invoke and constructor
/// nodes, event data nodes, nodes drawn expanded, whose terminals are shown as rows beneath their icon, calls of
/// shared libraries, and the nodes that register events, Register For Events and Register Event Callback, whose
/// rows go in threes, an event, the callback VI, and the user parameter.
const RowNode = enum {
    property,
    invoke,
    event_data,
    expanded,
    call_library,
    register,
    callback,

    fn of(o: *const Object) ?RowNode {
        return switch (o.class) {
            .property_node => .property,
            .invoke_node, .constructor_node => .invoke,
            .event_data_node => .event_data,
            .call_library => .call_library,
            .register_for_events => .register,
            .event_refnum_node => .callback,
            else => if (isExpanded(o)) .expanded else null,
        };
    }

    /// DRAFT: How a node of the kind is drawn: the colors of its border, of the strips above and below its rows,
    /// of the line atop each row and of the rest of the row; whether the lowest row is closed by a line too; the
    /// arrow its rows draw; whether a handle lies at its left; and the height of a strip that does not reach down
    /// to its highest terminal, below which its rows share the rest equally, 0 where its rows lie at its terminals.
    fn look(k: RowNode, o: *const Object) struct { border: u32, strip: u32, line: u32, fill: u32, closed: bool, arrow: ?RowArrow, handle: bool, strip_height: i16 } {
        const edge = catalog.node_border;
        const item = @backingInt(RowFill.item);
        return switch (k) {
            .property, .invoke => .{ .border = edge, .strip = @backingInt(stripKind(o)), .line = edge, .fill = item, .closed = false, .arrow = if (k == .property) .property else .invoke, .handle = false, .strip_height = 0 },
            .event_data => .{ .border = edge, .strip = item, .line = 0, .fill = item, .closed = false, .arrow = null, .handle = true, .strip_height = 0 },
            .expanded => .{ .border = @backingInt(RowFill.expanded_line), .strip = @backingInt(RowFill.expanded_strip), .line = @backingInt(RowFill.expanded_line), .fill = item, .closed = true, .arrow = .expanded, .handle = false, .strip_height = 0 },
            .call_library => .{ .border = edge, .strip = @backingInt(@as(CallFill, switch (o.as.call_library.thread) {
                .ui => .ui,
                .any => .any,
            })), .line = 0, .fill = item, .closed = false, .arrow = null, .handle = false, .strip_height = 0 },
            .register, .callback => .{ .border = edge, .strip = @backingInt(catalog.StripKind.ordinary), .line = 0, .fill = item, .closed = false, .arrow = .property, .handle = false, .strip_height = event_strip },
        };
    }

    /// DRAFT: The color the row `at` of the rows of a node of the kind, that of terminal `h`, is filled in other than
    /// the kind's: that of a terminal whose part is `shaded`, of the input of the return value of a call of a
    /// shared library, its highest row, and of the user parameter of a Register Event Callback node; null for any
    /// other.
    fn rowFill(k: RowNode, h: *const Object, at: usize, highest: bool) ?u32 {
        return switch (k) {
            .property, .invoke => if (itemPart(h)) |d| (if (d.obj_flags.terminal.shaded) @backingInt(RowFill.shaded) else null) else null,
            .call_library => if (highest and h.as.terminal_holder.direction == .sink) @backingInt(CallFill.return_input) else null,
            .callback => if (at % callback_rows == callback_rows - 1) @backingInt(RowFill.parameter) else null,
            .event_data, .expanded, .register => null,
        };
    }

    /// DRAFT: Whether the row `at` of a node of the kind shows a down arrow at its right: each row of a Register For
    /// Events node, and the row of each event of a Register Event Callback node.
    fn down(k: RowNode, at: usize) bool {
        return switch (k) {
            .register => true,
            .callback => at % callback_rows == 0,
            .property, .invoke, .event_data, .expanded, .call_library => false,
        };
    }

    /// DRAFT: The rows of `o`, a node of the kind, inside its border `inside`: the top of the highest and the bottom
    /// of the lowest, and where its strip has a height the height each row takes; where its rows lie at its
    /// terminals, each cut to `inside`, the bottom and the top of `inside` where it shows none; null where the rows
    /// of a strip with a height do not fit.
    fn span(k: RowNode, o: *const Object, inside: Rect, strip_height: i16) ?Span {
        if (strip_height != 0) {
            var n: i16 = 0;
            for (o.as.node.terminals.items()) |h| n += @intFromBool(k.shows(h));
            const first = inside.top + strip_height;
            if (n == 0 or inside.bottom - first < n) return null;
            const pitch = @divTrunc(inside.bottom - first, n);
            return .{ .first = first, .last = first + pitch * n, .pitch = pitch };
        }
        var first = inside.bottom;
        var last = inside.top;
        for (o.as.node.terminals.items()) |h| {
            if (!k.shows(h)) continue;
            const t = h.as.terminal_holder.area;
            if (!geometry.isPositive(t)) continue;
            first = @min(first, @max(t.top, inside.top));
            last = @max(last, @min(t.bottom, inside.bottom));
        }
        return .{ .first = first, .last = last, .pitch = 0 };
    }

    /// DRAFT: The rect of the row `at` of the rows of `o`, that of terminal `h`, inside its border `inside` as `span`
    /// places them: the terminal's area cut to `inside`, or the `at`th share below the strip across `inside`.
    fn row(h: *const Object, at: usize, inside: Rect, rows: Span) Rect {
        if (rows.pitch != 0) {
            const top = rows.first + rows.pitch * @as(i16, @intCast(at));
            return .{ .top = top, .left = inside.left, .bottom = top + rows.pitch, .right = inside.right };
        }
        const t = h.as.terminal_holder.area;
        return .{ .top = @max(t.top, inside.top), .left = @max(t.left, inside.left), .bottom = @min(t.bottom, inside.bottom), .right = @min(t.right, inside.right) };
    }

    /// DRAFT: Whether terminal `h` of a node of the kind is shown as a row: one whose part names a property, a
    /// method or a parameter, other than one `in_header` of a constructor node; one whose part names a member of
    /// the event data; a node row; one whose part is a parameter of a call of a shared library; or an event
    /// terminal of a node that registers events.
    fn shows(k: RowNode, h: *const Object) bool {
        if (h.kind != .terminal_holder) return false;
        const d = h.as.terminal_holder.dco_ref;
        return switch (k) {
            .property, .invoke => itemPart(h) != null,
            .event_data => if (d) |p| p.class == .by_name_terminal else false,
            .expanded => h.obj_flags.terminal_holder.node_row,
            .call_library => if (d) |p| p.class == .call_library_terminal else false,
            .register, .callback => if (d) |p| p.class == .register_for_events_terminal or p.class == .event_refnum_terminal else false,
        };
    }
};

/// DRAFT: The top of the highest row of a node drawn as rows, the bottom of the lowest, and the height each takes
/// where they share the height below its strip equally, else 0.
const Span = struct { first: i16, last: i16, pitch: i16 };

/// DRAFT: The colors LabVIEW fills the parts of a call of a function of a shared library in: its strip, by the thread
/// it calls the function in, and the input of the return value, which takes no wire.
const CallFill = enum(u32) { ui = 0xffaf00, any = 0xffffcc, return_input = 0xcccccc };

/// DRAFT: The colors LabVIEW fills the parts of a node of rows in: a row, a row whose part is `shaded`, the row of
/// the user parameter of a Register Event Callback node, and the strips and lines of an expanded node.
const RowFill = enum(u32) { item = 0xffffff, shaded = 0xeeeeee, parameter = 0xcccccc, expanded_strip = 0xcce8ff, expanded_line = 0x3366ff };

/// DRAFT: The rows of a Register Event Callback node that one event takes.
const callback_rows = 3;

/// DRAFT: The height of the strip of a node that registers events inside its border.
const event_strip = 17;

/// DRAFT: How many rows below the picture of the reference of a node that registers events that of its error
/// cluster lies in its strip.
const event_error_top = 9;

/// DRAFT: The columns a down arrow of a row takes at its right: it lies one column in from them, and the row's text
/// stops at them.
const down_column = 11;

/// DRAFT: The width of the box at either end of the strip of a node linked to a control, inside its border, and
/// the rows of the band of the bar between them that the control's type colors.
const linked_end = 12;
const band_top = 1;
const band_bottom = 6;

/// DRAFT: The kind of the strip of `o`, a property or invoke node: that `catalog.strip_items` gives its method or the
/// first of the properties of its terminals it lists, else ordinary.
pub fn stripKind(o: *const Object) catalog.StripKind {
    const class = if (o.kind == .invoke_node) o.as.invoke_node.node_name.items() else o.as.property_node.node_name.items();
    const method = if (o.kind == .invoke_node) o.as.invoke_node.method_name.items() else "";
    for (catalog.strip_items) |s| {
        if (!std.mem.eql(u8, s.class, class)) continue;
        if (s.item.len == 0 and method.len != 0 and std.mem.eql(u8, s.method, method)) return s.kind;
        if (s.item.len == 0) continue;
        for (o.as.node.terminals.items()) |h| {
            const d = h.as.terminal_holder.dco_ref orelse continue;
            if (!d.kind.is(model.Terminal)) continue;
            for (d.as.terminal.property_items.items()) |i| {
                const item = i.as.property_item;
                if (item.prop_item_code == s.code and std.mem.eql(u8, item.prop_item_name.items(), s.item)) return s.kind;
            }
        }
    }
    return .ordinary;
}

/// DRAFT: The part of a terminal of a property or invoke node whose row the node draws: one that names a property,
/// a method or a parameter, other than one `in_header` of a constructor node.
fn itemPart(h: *const Object) ?*const Object {
    const d = h.as.terminal_holder.dco_ref orelse return null;
    if (d.class != .property_terminal and d.class != .invoke_terminal) return null;
    const n = h.as.terminal_holder.node orelse return d;
    return if (n.class == .constructor_node and d.obj_flags.terminal.in_header) null else d;
}

/// DRAFT: The rings LabVIEW draws inward from the edges of an in-place element structure: a line, a band of pale
/// yellow 3 pixels wide, and a line.
const in_place_rings = [_]struct { width: i16, color: u32 }{ .{ .width = 1, .color = 0x000000 }, .{ .width = 3, .color = 0xffffcc }, .{ .width = 1, .color = 0x000000 } };

/// DRAFT: The fills of the rings of `o`, an in-place element structure at `r`.
fn inPlaceBand(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, r: Rect) error{OutOfMemory}!void {
    var a = r;
    for (in_place_rings) |x| {
        try ring(gpa, out, o, a, x.width, x.color);
        a = inset(a, x.width);
    }
}

/// DRAFT: The lines LabVIEW draws around the elements of a cluster under a constant in the cluster's color, at its
/// edges and `cluster_inner_line` pixels in from them, with white between them over any wire under it; of a cluster
/// no wider than `shell_width` and no taller than `shell_height`, white inside them, and where a constant holds it the
/// picture of a cluster `cluster_glyph_left` and `cluster_glyph_top` in from its top left.
const cluster_inner_line = 2;
const cluster_glyph_left = 5;
const cluster_glyph_top = 6;

fn clusterShell(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, r: Rect, color: model.Color) error{OutOfMemory}!void {
    const c = color.stored() orelse return;
    if (o.obj_flags.control.icon_view) if (o.owner) |t| if (t.class == .type_definition) return definitionIcon(gpa, out, o, t, r, color);
    const small = width(r) <= shell_width and height(r) <= shell_height;
    try ring(gpa, out, o, r, 1, c);
    try ring(gpa, out, o, inset(r, 1), 1, pure_white);
    try ring(gpa, out, o, inset(r, cluster_inner_line), 1, c);
    if (!small) return;
    try fill(gpa, out, o, inset(r, cluster_inner_line + 1), pure_white);
    if (o.owner != null and o.owner.?.class == .constant) try placed(gpa, out, o, .cluster, r.left + cluster_glyph_left, r.top + cluster_glyph_top, color);
}

/// DRAFT: Where a cluster of a type definition shown as an icon draws the icon of the type definition, in from its top
/// left, and the tab over the bottom of the icon that holds the picture of a cluster, with that picture.
const definition_icon_inset = 3;
const definition_tab: Rect = .{ .left = 11, .top = 30, .right = 28, .bottom = 36 };
const definition_glyph_left = 13;
const definition_glyph_top = 32;

/// DRAFT: The rows of cluster `o` of type definition `t` under a constant, shown as an icon at `r`: lines at its edges
/// and 2 pixels in from them in `color` with white between and inside, over that the icon of the type definition its
/// link names and the corner of a type definition, and the tab, in `color` around white, holding the picture of a
/// cluster.
fn definitionIcon(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, t: *const Object, r: Rect, color: model.Color) error{OutOfMemory}!void {
    const c = color.stored() orelse return;
    try ring(gpa, out, o, r, 1, c);
    try ring(gpa, out, o, inset(r, 1), 1, pure_white);
    try ring(gpa, out, o, inset(r, cluster_inner_line), 1, c);
    const inside = inset(r, definition_icon_inset);
    try fill(gpa, out, o, inside, pure_white);
    try out.append(gpa, .{ .object = t, .part = .icon, .rect = iconSquare(inside.left, inside.top) });
    try definitionCorner(gpa, out, o, t);
    const tab: Rect = .{ .left = r.left + definition_tab.left, .top = r.top + definition_tab.top, .right = r.left + definition_tab.right, .bottom = r.top + definition_tab.bottom };
    try fill(gpa, out, o, tab, c);
    try fill(gpa, out, o, .{ .left = tab.left + 1, .top = tab.top + 1, .right = tab.right - 1, .bottom = tab.bottom + 1 }, pure_white);
    try placed(gpa, out, o, .cluster, r.left + definition_glyph_left, r.top + definition_glyph_top, color);
}

/// DRAFT: The fills of a ring `w` pixels wide inward from the edges of `a` in `color`: its top, bottom, left and right
/// sides.
fn ring(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, a: Rect, w: i16, color: u32) error{OutOfMemory}!void {
    try fill(gpa, out, o, .{ .left = a.left, .top = a.top, .right = a.right, .bottom = a.top + w }, color);
    try fill(gpa, out, o, .{ .left = a.left, .top = a.bottom - w, .right = a.right, .bottom = a.bottom }, color);
    try fill(gpa, out, o, .{ .left = a.left, .top = a.top + w, .right = a.left + w, .bottom = a.bottom - w }, color);
    try fill(gpa, out, o, .{ .left = a.right - w, .top = a.top + w, .right = a.right, .bottom = a.bottom - w }, color);
}

fn fill(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, r: Rect, color: u32) error{OutOfMemory}!void {
    if (geometry.isPositive(r)) try out.append(gpa, .{ .object = o, .part = .fill, .rect = r, .color = model.Color.of(color).? });
}

/// DRAFT: The fills of `o`, a node of kind `k`: its border, and inside it the strip above its rows and, where they lie at
/// its terminals, below them, the bar of a node linked to a control, each row where it lies inside the border with
/// its top line, its arrow and its down arrow, the pictures of the strip, and the handle of an event data node.
fn rowFills(gpa: std.mem.Allocator, o: *const Object, k: RowNode, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const a = o.area;
    const look = k.look(o);
    try ring(gpa, out, o, a, 1, look.border);
    const inside = inset(a, 1);
    if (!geometry.isPositive(inside)) return;
    const span = k.span(o, inside, look.strip_height) orelse return;
    const first = span.first;
    const last = span.last;
    const above: Rect = .{ .top = inside.top, .left = inside.left, .bottom = first, .right = inside.right };
    try fill(gpa, out, o, above, look.strip);
    if (span.pitch == 0 and last > inside.top) try fill(gpa, out, o, .{ .top = last, .left = inside.left, .bottom = inside.bottom, .right = inside.right }, look.strip);
    if (linkedColor(o)) |c| {
        const bar: Rect = .{ .top = above.top, .left = above.left + linked_end, .bottom = above.bottom, .right = above.right - linked_end };
        if (geometry.isPositive(bar)) {
            try fill(gpa, out, o, bar, @backingInt(RowFill.item));
            try fill(gpa, out, o, .{ .top = bar.top + band_top, .left = bar.left, .bottom = @min(bar.top + band_bottom, bar.bottom), .right = bar.right }, c);
        }
    }
    var at: usize = 0;
    for (o.as.node.terminals.items()) |h| {
        if (!k.shows(h)) continue;
        defer at += 1;
        const r = RowNode.row(h, at, inside, span);
        if (!geometry.isPositive(r)) continue;
        const lined = span.pitch != 0 or h.as.terminal_holder.area.top >= inside.top;
        try fill(gpa, out, h, .{ .top = r.top + @intFromBool(lined), .left = r.left, .bottom = r.bottom, .right = r.right }, k.rowFill(h, at, r.top == first) orelse look.fill);
        if (lined) try fill(gpa, out, h, .{ .top = r.top, .left = r.left, .bottom = r.top + 1, .right = r.right }, look.line);
        if (look.closed and r.bottom == last) try fill(gpa, out, h, .{ .top = r.bottom - 1, .left = r.left, .bottom = r.bottom, .right = r.right }, look.line);
        if (look.arrow) |arrow| try rowArrow(gpa, h, r, arrow, catalog.node_border, out);
        if (k.down(at)) {
            const rows: i32 = catalog.patterns[catalog.pattern(.selector_down)].height();
            try placed(gpa, out, h, .selector_down, r.right - down_column + 1, r.top + @divTrunc(height(r) - rows, 2), model.Color.of(pure_black).?);
        }
    }
    if (k == .call_library and o.obj_flags.call_library.shows_types) try typeCells(gpa, o, inside, first, last, out);
    if (k == .expanded) {
        for (o.as.node.terminals.items()) |h| {
            if (h.kind != .terminal_holder or k.shows(h)) continue;
            const t = h.as.terminal_holder.area;
            const r: Rect = .{ .top = @max(t.top, inside.top), .left = @max(t.left, inside.left), .bottom = @min(t.bottom, inside.bottom), .right = @min(t.right, inside.right) };
            if (geometry.isPositive(r) and r.bottom <= first) try rowArrow(gpa, h, r, .expanded, controlColor(h.as.terminal_holder.dco_ref, .terminal) orelse pure_black, out);
        }
    }
    try stripGlyphs(gpa, o, look.strip_height, model.Color.of(catalog.node_border).?, out);
    if (look.handle and width(a) > handle_width + 1) {
        try fill(gpa, out, o, .{ .top = inside.top, .left = inside.left, .bottom = inside.bottom, .right = a.left + handle_width }, @backingInt(EventHandle.fill));
        try fill(gpa, out, o, .{ .top = inside.top + 1, .left = a.left + grip_left, .bottom = inside.bottom - 1, .right = a.left + grip_right }, @backingInt(EventHandle.grip));
        try fill(gpa, out, o, .{ .top = a.top, .left = a.left, .bottom = a.bottom, .right = a.left + 1 }, 0);
        try fill(gpa, out, o, .{ .top = inside.top, .left = a.left + handle_width, .bottom = inside.bottom, .right = a.left + handle_width + 1 }, 0);
    }
}

/// DRAFT: Where the picture of a node on the border of an In Place Element structure by which a data value reference
/// is read or written lies from the node's top left.
const reference_glyph_inset = 3;

/// DRAFT: The picture of `o`, a node on the border of an In Place Element structure by which a data value reference
/// is read where it is the left node of its pair, else written.
fn referenceGlyph(gpa: std.mem.Allocator, o: *const Object, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const pair = o.as.border_node.border_node_pair orelse return;
    const role: catalog.Pattern.Role = if (pair.as.border_node_pair.left_border_node == o) .reference_read else .reference_write;
    try placed(gpa, out, o, role, o.area.left + reference_glyph_inset, o.area.top + reference_glyph_inset, model.Color.of(0).?);
}

/// DRAFT: The width of the line between the two columns of the cells of a call of a shared library that shows the
/// types of its parameters.
const cell_line = 2;

/// DRAFT: Of `o`, a call of a shared library that shows the types of its parameters, inside its border `inside`: the
/// black line between its columns of cells, from the top of its highest row `first` to the bottom of its lowest
/// `last`, and in each cell but that of the input of its return value the picture of the type of its terminal,
/// centered in the cell beside the line.
fn typeCells(gpa: std.mem.Allocator, o: *const Object, inside: Rect, first: i16, last: i16, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const mid: i16 = @intCast(inside.left + @divTrunc(width(inside), 2));
    try fill(gpa, out, o, .{ .top = first, .left = mid - cell_line / 2, .bottom = last, .right = mid + cell_line / 2 }, 0);
    for (o.as.node.terminals.items()) |h| {
        if (!RowNode.call_library.shows(h)) continue;
        const t = h.as.terminal_holder.area;
        const r: Rect = .{ .top = @max(t.top, inside.top), .left = @max(t.left, inside.left), .bottom = @min(t.bottom, inside.bottom), .right = @min(t.right, inside.right) };
        if (!geometry.isPositive(r) or (r.top == first and h.as.terminal_holder.direction == .sink)) continue;
        const cell: Rect = .{ .top = r.top + 1, .left = if (r.left < mid) r.left else mid + cell_line / 2, .bottom = r.bottom, .right = if (r.left < mid) mid - cell_line / 2 else r.right };
        const left = @as(i32, cell.left) + @divTrunc(width(cell) - catalog.TypeGlyph.width, 2);
        const top = @as(i32, cell.top) + @divTrunc(height(cell) - catalog.TypeGlyph.height, 2);
        try typeGlyph(gpa, .{ .object = h }, h.as.terminal_holder.dco_ref orelse continue, false, left, top, out);
    }
}

/// DRAFT: How far in from the left of a row that shares the height below its node's strip its text begins, past
/// its row arrow.
const row_text_inset = 5;

/// DRAFT: The width of the icon of its class a node whose class `catalog.strip_kind_glyphs` gives no picture for
/// draws in its strip beside the box at its left.
const class_icon = 12;

/// DRAFT: The texts of `o`, a node of kind `k`: its title in black in the strip above its rows from the right of the
/// picture of its kind, or of the icon of its class, to the box at its right, the class a property or invoke node linked to no control names, the function a call of a shared library calls or
/// the name of a node that registers events; and the name of each row's terminal, across a row at a terminal whose
/// area lies inside the node, in the color of the type of the first of the row's terminals whose part has one, else black, and in black past the
/// row arrow and short of the down arrow of a row that shares the height below the strip.
fn rowTexts(gpa: std.mem.Allocator, o: *const Object, k: RowNode, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const a = o.area;
    const inside = inset(a, 1);
    if (!geometry.isPositive(inside)) return;
    const span = k.span(o, inside, k.look(o).strip_height) orelse return;
    const black = model.Color.of(0).?;
    const class: []const u8 = if (o.kind == .property_node) o.as.property_node.node_name.items() else if (o.kind == .invoke_node) o.as.invoke_node.node_name.items() else if (o.kind == .call_library) o.as.call_library.node_name.items() else "";
    const titled = if (span.pitch != 0) true else class.len != 0 and linkedColor(o) == null;
    const left = if (stripKindGlyph(o)) |g| a.left + g.left + @as(i16, catalog.patterns[catalog.pattern(g.role)].width) else inside.left + linked_end + class_icon;
    const title: Rect = .{ .top = inside.top, .left = left, .bottom = span.first, .right = inside.right - linked_end };
    if (titled and geometry.isPositive(title)) try out.append(gpa, .{ .object = o, .part = .text, .rect = title, .text = .of(class), .color = black });
    if (span.pitch != 0) {
        const events = registered(o);
        var at: usize = 0;
        for (o.as.node.terminals.items()) |h| {
            if (!k.shows(h)) continue;
            defer at += 1;
            const r = RowNode.row(h, at, inside, span);
            const name = if (at < events.len) catalog.eventName(events[at].code) orelse h.as.terminal_holder.name.items() else h.as.terminal_holder.name.items();
            if (name.len != 0) try out.append(gpa, .{ .object = h, .part = .text, .rect = .{ .top = r.top + 1, .left = r.left + row_text_inset, .bottom = r.bottom, .right = r.right - down_column }, .text = .of(name), .color = model.Color.of(controlColor(h.as.terminal_holder.dco_ref, .terminal) orelse pure_black).? });
        }
        return;
    }
    const terminals = o.as.node.terminals.items();
    const cells: Rect = if (k.look(o).handle) .{ .top = inside.top, .left = a.left + handle_width + 1, .bottom = inside.bottom, .right = inside.right } else inside;
    for (terminals, 0..) |h, at| {
        if (!k.shows(h)) continue;
        const r = rowAcross(h, cells);
        if (!geometry.isPositive(r)) continue;
        const shared = for (terminals[0..at]) |e| {
            if (k.shows(e) and geometry.isPositive(rowAcross(e, cells)) and rowAcross(e, cells).top == r.top) break true;
        } else false;
        if (shared) continue;
        var color = black;
        var name = h.as.terminal_holder.name.items();
        for (terminals[at..]) |e| {
            if (!k.shows(e) or !geometry.isPositive(rowAcross(e, cells)) or rowAcross(e, cells).top != r.top) continue;
            if (name.len == 0) name = e.as.terminal_holder.name.items();
            if (controlColor(e.as.terminal_holder.dco_ref, .terminal)) |c| {
                color = model.Color.of(c).?;
                break;
            }
        }
        if (name.len != 0) try out.append(gpa, .{ .object = h, .part = .text, .rect = r, .text = .of(name), .color = color });
    }
}

/// DRAFT: The row across `inside` at the height of terminal `h`, cut to `inside`.
fn rowAcross(h: *const Object, inside: Rect) Rect {
    const t = h.as.terminal_holder.area;
    return .{ .top = @max(t.top, inside.top), .left = inside.left, .bottom = @min(t.bottom, inside.bottom), .right = inside.right };
}

/// DRAFT: The events `o` registers where it is a Register For Events node whose output is an event registration
/// refnum, one for each of its terminals through which it registers events; none for any other node.
fn registered(o: *const Object) []const types.Type.Refnum.EventRegistration.Event {
    if (o.class != .register_for_events) return &.{};
    for (o.as.node.terminals.items()) |h| {
        if (h.kind != .terminal_holder) continue;
        const t = heap.typeOf(h.as.terminal_holder.dco_ref orelse continue) orelse continue;
        if (t.code.shape() == .refnum and t.as.refnum.kind == .event_registration) return t.as.refnum.as.event_registration.events.items();
    }
    return &.{};
}

/// DRAFT: The pale yellow of the cell of the cluster of a Bundle or Unbundle By Name node.
const by_name_cell = 0xffffcc;

/// DRAFT: The area of the terminal of a Bundle or Unbundle By Name node that `h` holds, where its part is a By Name
/// terminal: that of its part, else its own.
fn byNameArea(h: *const Object) ?Rect {
    if (h.kind != .terminal_holder) return null;
    const d = h.as.terminal_holder.dco_ref orelse return null;
    if (d.class != .by_name_terminal) return null;
    const a = d.as.terminal.area;
    return if (geometry.isPositive(a)) a else h.as.terminal_holder.area;
}

fn lessTop(_: void, a: Rect, b: Rect) bool {
    return a.top < b.top;
}

/// DRAFT: How far the top of the picture of a waveform lies above the middle of the cell or strip it is drawn in.
const waveform_above_middle = 2;

/// DRAFT: The rows that draw `p`, the whole row of a Bundle or Unbundle By Name node: its border in the color of `p`,
/// inside it its area filled white, a
/// black line below each of its rows that the next row meets, and the cell of its cluster, a terminal as tall as the
/// node, filled pale yellow between black lines with the arrow of its input at the node's left, or of its output
/// from the right of its highest row. Of a waveform or digital data the cell draws its picture centered in place of
/// the arrow, and the input of a Bundle By Name node is a strip above its rows, filled pale yellow over a black line,
/// the picture centered in it in `catalog.node_border`.
fn byNameRows(gpa: std.mem.Allocator, p: Paint, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const o = p.object;
    const a = o.area;
    if (p.color.stored()) |c| try ring(gpa, out, o, a, 1, c);
    try fill(gpa, out, o, inset(a, 1), @backingInt(RowFill.item));
    var rows: std.ArrayList(Rect) = .empty;
    defer rows.deinit(gpa);
    var cells: std.ArrayList(Rect) = .empty;
    defer cells.deinit(gpa);
    var waveform: ?catalog.Pattern.Role = null;
    var strip = false;
    for (o.as.node.terminals.items()) |h| {
        const t = byNameArea(h) orelse continue;
        const cell = height(t) >= height(a);
        if (cell) if (h.as.terminal_holder.dco_ref.?.type_desc_index) |ty| {
            waveform = waveform orelse waveformGlyph(ty.*);
        };
        if (cell and waveform != null and !o.obj_flags.bundle_by_name.unbundle and h.as.terminal_holder.direction == .sink) {
            strip = true;
            continue;
        }
        const listed = for (cells.items) |c| {
            if (std.meta.eql(c, t)) break true;
        } else false;
        if (cell and listed) continue;
        try (if (cell) &cells else &rows).append(gpa, t);
    }
    std.mem.sortUnstable(Rect, rows.items, {}, lessTop);
    for (rows.items[0..rows.items.len -| 1], rows.items[@min(1, rows.items.len)..]) |r, next| {
        if (r.bottom == next.top) try fill(gpa, out, o, .{ .top = r.bottom, .left = r.left + 1, .bottom = r.bottom + 1, .right = r.right - 1 }, 0);
    }
    const middle = a.top + @divTrunc(height(a), 2);
    const black = model.Color.of(0).?;
    if (strip and rows.items.len != 0) {
        const first = rows.items[0];
        try fill(gpa, out, o, .{ .top = a.top + 1, .left = a.left + 1, .bottom = first.top, .right = first.right - 1 }, by_name_cell);
        try fill(gpa, out, o, .{ .top = first.top, .left = a.left + 1, .bottom = first.top + 1, .right = first.right - 1 }, 0);
    }
    for (cells.items) |c| {
        const top = a.top + 1;
        const bottom = a.bottom - 1;
        if (c.left - a.left < a.right - c.right) {
            try fill(gpa, out, o, .{ .top = top, .left = a.left + 1, .bottom = bottom, .right = c.right }, by_name_cell);
            try fill(gpa, out, o, .{ .top = top, .left = c.right, .bottom = bottom, .right = c.right + 1 }, 0);
            if (waveform) |w| {
                try placed(gpa, out, o, w, centeredAcross(a.left, c.right, w), middle - waveform_above_middle, black);
            } else try placed(gpa, out, o, .by_name_input, a.left + 1, middle - 3, black);
        } else {
            const left = if (rows.items.len != 0) rows.items[0].right else c.left;
            try fill(gpa, out, o, .{ .top = top, .left = left, .bottom = bottom, .right = c.right - 1 }, by_name_cell);
            try fill(gpa, out, o, .{ .top = top, .left = left - 1, .bottom = bottom, .right = left }, 0);
            try fill(gpa, out, o, .{ .top = top, .left = c.left - 1, .bottom = bottom, .right = c.left }, 0);
            if (waveform) |w| {
                const k = catalog.pattern(w);
                const at = centeredAcross(left, c.right, w);
                const top_at = middle - waveform_above_middle;
                try pattern(gpa, out, o, k, .{ .top = @intCast(top_at), .left = @intCast(at), .bottom = @intCast(top_at + catalog.patterns[k].height()), .right = @intCast(@min(at + catalog.patterns[k].width, a.right - 1)) }, black, .{});
            } else try placed(gpa, out, o, .by_name_output, left, middle - 3, black);
        }
    }
    if (strip and rows.items.len != 0) try placed(gpa, out, o, waveform.?, centeredAcross(a.left, rows.items[0].right, waveform.?), a.top + @divTrunc(rows.items[0].top - a.top, 2) - waveform_above_middle, model.Color.of(catalog.node_border).?);
}

/// DRAFT: The picture a By Name node draws for a cluster of type `t`: of an analog waveform, a digital waveform or
/// digital data; null for any other type.
fn waveformGlyph(t: *const types.Type) ?catalog.Pattern.Role {
    var r = types.resolved(t);
    while (r.code.shape() == .array) r = types.resolved(r.as.array.element);
    if (r.code != .measure_data) return null;
    return switch (r.as.measure) {
        .float64_waveform => .by_name_waveform,
        .digital_waveform => .by_name_digital_waveform,
        .digital_data => .by_name_digital_data,
        else => null,
    };
}

/// DRAFT: The left of picture `role` centered between `left` and `right`, a pixel nearer the right where that leaves
/// an odd count.
fn centeredAcross(left: i32, right: i32, role: catalog.Pattern.Role) i32 {
    return left + @divFloor(right - left - @as(i32, catalog.patterns[catalog.pattern(role)].width) + 1, 2);
}

/// DRAFT: The texts of `o`, a Bundle or Unbundle By Name node: the name of the member each of its rows names, where it
/// has one, across the row inside its sides, in the color of the member's type, else black.
fn byNameTexts(gpa: std.mem.Allocator, o: *const Object, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    for (o.as.node.terminals.items()) |h| {
        const t = byNameArea(h) orelse continue;
        if (height(t) >= height(o.area)) continue;
        const d = h.as.terminal_holder.dco_ref.?;
        const name = memberName(d);
        if (name.len != 0) try out.append(gpa, .{ .object = d, .part = .text, .rect = .{ .top = t.top, .left = t.left + 1, .bottom = t.bottom, .right = t.right - 1 }, .text = .of(name), .color = model.Color.of(controlColor(d, .terminal) orelse 0).? });
    }
}

/// DRAFT: The name of the member of a cluster By Name terminal `d` names: the label of its type, or of the first
/// type through its type definitions that has one, without the spaces at its ends; empty where none has one.
fn memberName(d: *const Object) []const u8 {
    var t: *const types.Type = (d.type_desc_index orelse return "").*;
    while (true) {
        if (t.label.len != 0) return std.mem.trim(u8, t.label.items(), " \t\r\n");
        if (t.code.shape() != .typedef) return "";
        t = t.as.typedef.base;
    }
}

/// DRAFT: The colors of the handle at the left of an event data node, and its columns from the node's left edge: a
/// black line on that edge and on the edge of its rows, between them its fill, and its grip down the middle but for
/// the top and bottom rows inside the border.
const EventHandle = enum(u32) { fill = 0xccccb7, grip = 0x666666 };
const handle_width = 8;
const grip_left = 3;
const grip_right = 6;

/// DRAFT: Whether `o` is a formula node or a MATLAB script node, a node whose text the background_color fills behind.
fn isTextNode(o: *const Object) bool {
    return o.class == .formula_node or o.class == .matlab_script_node;
}

/// DRAFT: The band `text_node_band` wide LabVIEW draws inside the black edge of a formula or script node in its
/// fg_color, and the black line inside it.
const text_node_band = 5;

fn textNodeBand(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object) error{OutOfMemory}!void {
    const band = o.as.node.fg_color;
    if (band.kind == .rgb) try ring(gpa, out, o, inset(o.area, 1), text_node_band, band.stored().?);
    try ring(gpa, out, o, inset(o.area, 1 + text_node_band), 1, pure_black);
}

/// DRAFT: `r` moved in by the top and left of `by` and out by its bottom and right, as a text of a formula or script
/// node or of one of its terminals stores its bounds.
fn insetBy(r: Rect, by: Rect) Rect {
    return .{ .top = r.top + by.top, .left = r.left + by.left, .bottom = r.bottom + by.bottom, .right = r.right + by.right };
}

/// DRAFT: The fill behind `t`, a text of `o` whose bounds are inset from `a`, in its background color, and its text
/// in `ink` with `flags` where it names one other than a zero byte.
fn storedText(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, a: Rect, t: model.Text, ink: model.Color, flags: Flags) error{OutOfMemory}!void {
    const r = insetBy(a, t.bounds);
    if (!geometry.isPositive(r)) return;
    if (t.background_color.kind == .rgb) try out.append(gpa, .{ .object = o, .part = .fill, .rect = r, .color = t.background_color });
    const text = t.text.items();
    if (text.len != 0 and !(text.len == 1 and text[0] == 0)) try out.append(gpa, .{ .object = o, .part = .text, .flags = flags, .rect = r, .text = t.text, .color = ink });
}

/// DRAFT: The width of the frame of a terminal of a formula or script node: 2 where the name of its variable is
/// aligned right, as that of an output is, else 1.
fn variableFrame(t: model.Text) i16 {
    // TODO: whether an output whose name is stored aligned left draws the wider frame is not established.
    return if (t.mode.right) 2 else 1;
}

/// DRAFT: How far in from the top left of the terminal of an error cluster of a script node the error mark lies, which
/// it draws in place of the name of its variable.
const error_mark_inset = 2;

/// DRAFT: The code and line numbers of `o`, a formula or script node, and its terminals: each a box framed in the color
/// of its type with the name of its variable inside.
fn textNodeCode(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object) error{OutOfMemory}!void {
    const n = o.as.node;
    try storedText(gpa, out, o, o.area, n.line_numbers, .{}, .{ .lines = true });
    try storedText(gpa, out, o, o.area, n.code, .{}, .{ .lines = true });
    for (n.terminals.items()) |h| {
        if (h.kind != .terminal_holder) continue;
        const d = h.as.terminal_holder.dco_ref orelse continue;
        if (!d.kind.is(model.Terminal)) continue;
        const v = d.as.terminal.variable_name;
        if (v.background_color.kind == .default) continue;
        const a = h.as.terminal_holder.area;
        const color = typeColor(d, .terminal);
        if (color.stored()) |c| try ring(gpa, out, h, a, variableFrame(v), c);
        if (v.background_color.kind == .rgb) try out.append(gpa, .{ .object = h, .part = .fill, .rect = inset(a, variableFrame(v)), .color = v.background_color });
        const t = d.type_desc_index orelse continue;
        if (types.inkOf(t.*) == .error_cluster) {
            try placed(gpa, out, h, .strip_error, a.left + error_mark_inset, a.top + error_mark_inset, color);
        } else try storedText(gpa, out, h, a, .{ .text = v.text, .bounds = v.bounds }, color, .{});
    }
}

/// DRAFT: The title box `catalog.text_node_titles` gives `o`, a formula or script node, over its top edge: its frame, the
/// white inside it and its title.
fn textNodeTitle(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object) error{OutOfMemory}!void {
    const t = catalog.textNodeTitle(o.class) orelse return;
    const a = o.area;
    // TODO: where the node's width less the box's is odd, on which side the spare column lies is not established.
    const left = a.left + @divFloor(width(a) - t.width, 2);
    const box: Rect = .{ .top = a.top, .left = @intCast(left), .bottom = a.top + t.height, .right = @intCast(left + t.width) };
    try fill(gpa, out, o, box, pure_black);
    try fill(gpa, out, o, inset(box, 1), pure_white);
    try out.append(gpa, .{ .object = o, .part = .text, .rect = inset(box, 1), .text = .of(t.title), .color = model.Color.of(pure_black).? });
}

/// DRAFT: Of a structure, the background of the frame it shows, or of its one frame where it names none it shows;
/// the default for any other object, or where the frame stores no color.
fn frameBackground(o: *const Object) model.Color {
    if (!o.kind.is(model.Structure)) return .{};
    const st = o.as.structure;
    const frames = st.frames.items();
    const f = st.shown orelse if (frames.len == 1) frames[0] else return .{};
    return f.as.frame.background_color;
}

/// DRAFT: The arrows the rows of a node draw, by the kind of node: the pattern that draws them, how far in from the
/// left and from the right end of the row they lie, and what is taken from the row's height before halving it gives
/// how far below its top row they lie.
const RowArrow = enum {
    property,
    invoke,
    expanded,

    fn of(a: RowArrow) struct { role: catalog.Pattern.Role, left: i16, right: i16, less: i16 } {
        return switch (a) {
            .property => .{ .role = .arrow, .left = 1, .right = 1, .less = 6 },
            .invoke => .{ .role = .invoke_arrow, .left = 2, .right = 1, .less = 3 },
            .expanded => .{ .role = .expanded_arrow, .left = 1, .right = 1, .less = 5 },
        };
    }
};

/// DRAFT: The row arrow of `h`, a terminal whose row of its node lies at `r`, where the part it holds has a type
/// other than void, in `ink`: at the row's left end where the terminal is a sink, else at its right end.
fn rowArrow(gpa: std.mem.Allocator, h: *const Object, r: Rect, kind: RowArrow, ink: u32, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const d = h.as.terminal_holder.dco_ref orelse return;
    const t = d.type_desc_index orelse return;
    if (types.resolved(t.*).code == .void) return;
    const z = kind.of();
    const k = catalog.pattern(z.role);
    const w: i16 = catalog.patterns[k].width;
    const left = if (h.as.terminal_holder.direction == .sink) r.left + z.left else r.right - z.right - w;
    const top = r.top + @divFloor(r.bottom - r.top - z.less, 2);
    try placedAt(gpa, out, h, k, left, top, model.Color.of(ink).?, .{});
}

/// DRAFT: Where label `l` of a node drawn as a function icon lies: its area moved by as far as the icon lies from the
/// top left of the node's area; null for the label of any other object.
fn iconLabel(l: *const Object) ?Rect {
    const owner = l.owner orelse return null;
    const icon = functionIcon(owner) orelse return null;
    const dx = icon.rect.left - owner.area.left;
    const dy = icon.rect.top - owner.area.top;
    const a = l.area;
    return .{ .top = a.top + dy, .left = a.left + dx, .bottom = a.bottom + dy, .right = a.right + dx };
}

/// DRAFT: The row of `catalog.function_icons` LabVIEW draws for node `o`, of a built-in function, and the rect it
/// draws it in: along each axis `catalog.icon_offsets` gives for it from the node's top or left, else centered in its
/// area, a pixel nearer its bottom right where that leaves an odd count of pixels. Null where no row has its facts.
fn functionIcon(o: *const Object) ?struct { row: u16, rect: Rect } {
    if (o.kind != .primitive) return null;
    const function = o.as.primitive.prim_res_id;
    var found: ?usize = null;
    for (catalog.function_icons, 0..) |icon, k| {
        if (icon.function != function or o.obj_flags.word & icon.obj_flags_mask != icon.obj_flags) continue;
        if (found) |f| if (@popCount(icon.obj_flags_mask) < @popCount(catalog.function_icons[f].obj_flags_mask)) continue;
        found = k;
    }
    const k = found orelse return null;
    const size = png.size(catalog.function_icons[k].png.items()).?;
    const a = o.area;
    var left = a.left + @divFloor(width(a) - @as(i32, @intCast(size.width)) + 1, 2);
    var top = a.top + @divFloor(height(a) - @as(i32, @intCast(size.height)) + 1, 2);
    for (catalog.icon_offsets) |off| {
        if (off.id != function) continue;
        switch (off.axis) {
            .h => left = a.left + off.at,
            .v => top = a.top + off.at,
        }
    }
    return .{ .row = @intCast(k), .rect = .{ .left = @intCast(left), .top = @intCast(top), .right = @intCast(left + @as(i32, @intCast(size.width))), .bottom = @intCast(top + @as(i32, @intCast(size.height))) } };
}

/// DRAFT: The rows that draw `p`, the whole row of a node of a class `catalog.grow_nodes` lists as `g`: its area inside its border filled in the color `catalog.icon_fills` gives for its class, each piece of
/// `catalog.grow_pieces` it draws, in their order, then each side of its border in the color of `p`.
fn grown(gpa: std.mem.Allocator, p: Paint, g: catalog.GrowNode, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const o = p.object;
    const a = o.area;
    const flags: Flags = .{ .disabled = p.flags.disabled };
    try out.append(gpa, .{ .object = o, .part = .fill, .flags = flags, .rect = .{ .top = a.top + 1, .left = a.left + 1, .bottom = a.bottom - 1, .right = a.right - 1 }, .color = model.Color.of(catalog.iconFill(o.class).?).? });
    const holders = o.as.node.terminals.items();
    var count: u32 = 0;
    for (holders, 0..) |h, k| {
        if (k >= g.fixed_terminals and isGrowRow(h)) count += 1;
    }
    for ([_]catalog.GrowPiece.At{ .top, .terminal, .row, .middle }) |at| {
        if (at == .terminal) {
            for (catalog.grow_pieces, 0..) |x, k| {
                if (x.at != .terminal or !drawsOn(x, o)) continue;
                for (holders) |h| {
                    if (h.kind != .terminal_holder) continue;
                    const held = h.as.terminal_holder.dco_ref orelse continue;
                    if (held.obj_flags.word & x.part_flags_mask != x.part_flags or !ofDims(x.dims, dimensionsOf(held))) continue;
                    const t = h.as.terminal_holder.area;
                    try piece(gpa, p, k, a.left + x.left, t.top + @divTrunc(height(t), 2) - @divTrunc(@as(i32, @intCast(x.letters.len / x.width)) - 1, 2), out);
                }
            }
            continue;
        }
        if (at != .row) {
            for (catalog.grow_pieces, 0..) |x, k| {
                if (x.at != at or !drawsOn(x, o)) continue;
                const top = if (at == .top) a.top + x.top else a.top + @divFloor(height(a) - @as(i32, @intCast(x.letters.len / x.width)) + 1, 2);
                try piece(gpa, p, k, a.left + x.left, top, out);
            }
            continue;
        }
        var output: ?*const Object = null;
        for (holders, 0..) |h, at_holder| {
            if (h.kind != .terminal_holder) continue;
            if (h.as.terminal_holder.direction == .source) {
                output = h;
                continue;
            }
            if (at_holder < g.fixed_terminals or !isGrowRow(h)) continue;
            var place: u32 = 0;
            for (holders[@min(g.fixed_terminals, holders.len)..]) |e| {
                if (isGrowRow(e) and e.as.terminal_holder.area.top < h.as.terminal_holder.area.top) place += 1;
            }
            const rows: catalog.GrowPiece.Rows = if (count == 1) .{ .only = true } else if (place == 0) .{ .first = true } else if (place + 1 == count) .{ .last = true } else .{ .middle = true };
            const held = h.as.terminal_holder.dco_ref orelse continue;
            for (catalog.grow_pieces, 0..) |x, k| {
                if (x.at != .row or !drawsOn(x, o)) continue;
                if (@as(u8, @bitCast(x.rows)) & @as(u8, @bitCast(rows)) == 0) continue;
                if (held.obj_flags.word & x.part_flags_mask != x.part_flags) continue;
                const judged = if (x.of == .row) held else (output orelse continue).as.terminal_holder.dco_ref orelse continue;
                if (!ofDims(x.dims, dimensionsOf(judged))) continue;
                const top = h.as.terminal_holder.area.top + x.top;
                if (x.glyph) {
                    try typeGlyph(gpa, p, held, false, a.left + x.left, top, out);
                } else try piece(gpa, p, k, a.left + x.left, top, out);
            }
        }
    }
    try sides(gpa, o, flags, p.color, out);
}

/// DRAFT: The rows of the four sides of the border of `o` in `color`.
fn sides(gpa: std.mem.Allocator, o: *const Object, flags: Flags, color: model.Color, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const a = o.area;
    for ([_]Rect{
        .{ .top = a.top, .left = a.left, .bottom = a.top + 1, .right = a.right },
        .{ .top = a.bottom - 1, .left = a.left, .bottom = a.bottom, .right = a.right },
        .{ .top = a.top + 1, .left = a.left, .bottom = a.bottom - 1, .right = a.left + 1 },
        .{ .top = a.top + 1, .left = a.right - 1, .bottom = a.bottom - 1, .right = a.right },
    }) |side| try out.append(gpa, .{ .object = o, .part = .fill, .flags = flags, .rect = side, .color = color });
}

/// DRAFT: The rows that draw `p`, the whole row of a panel terminal shown as the icon of its control, over it:
/// the picture `catalog.control_icons` holds for its control, the letters of `catalog.terminal_frames` for its
/// direction in the color of `p`, and the picture of the type of its value or of the elements of its array; none
/// for a control of a type definition or an XControl, which LabVIEW draws otherwise.
fn iconTerminal(gpa: std.mem.Allocator, p: Paint, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const o = p.object;
    const a = o.area;
    const indicator = o.as.terminal_holder.direction == .sink;
    const frame_row = catalog.terminalFrame(.icon, 0, indicator) orelse return;
    const frame = catalog.patternOf(catalog.TerminalFrame, frame_row);
    if (width(a) != catalog.patterns[frame].width or height(a) != catalog.patterns[frame].height()) return;
    const control = o.as.terminal_holder.dco_ref orelse return;
    if (control.kind != .dco) return;
    const shown = control.as.dco.ddo_ref orelse return;
    if (shown.class == .type_definition or shown.class == .xcontrol) return;
    const flags: Flags = .{ .disabled = p.flags.disabled };
    const template = annexId(shown);
    for (catalog.control_icons, 0..) |x, k| {
        if (template == 0 or x.class != shown.class or x.indicator != indicator or std.mem.findScalar(i32, x.rsrc_ids, template) == null) continue;
        const size = png.size(x.png.items()).?;
        const left = a.left + catalog.control_icon_at;
        const top = a.top + catalog.control_icon_at;
        try out.append(gpa, .{ .object = o, .part = .picture, .icon = @intCast(k), .flags = flags, .rect = .{ .left = left, .top = top, .right = left + @as(i16, @intCast(size.width)), .bottom = top + @as(i16, @intCast(size.height)) } });
        break;
    }
    try placedAt(gpa, out, o, frame, a.left, a.top, p.color, flags);
    try typeGlyph(gpa, p, control, true, a.left + catalog.terminal_frames[frame_row].glyph_left, a.top + catalog.terminal_frames[frame_row].glyph_top, out);
}

/// DRAFT: The rsrc_id the annex of `control` names; 0 where it has no annex.
fn annexId(control: *const Object) i32 {
    if (control.kind != .control) return 0;
    for (control.as.control.parts.items()) |p| if (p.kind == .annex) return p.as.annex.rsrc_id;
    return 0;
}

/// DRAFT: The id of the image LabVIEW draws the part of `role` of `control` with, one of its own images, which sets
/// the control's style: of a picture item part, that of its first item; 0 where it has no such part.
fn partImage(control: *const Object, role: model.PartRole) i32 {
    if (control.kind != .control) return 0;
    for (control.as.control.parts.items()) |p| switch (p.kind) {
        .part => if (p.as.part.part_role == role) return p.as.part.graphic.image_res_id.image_res_id,
        .picture_item_part => if (p.as.picture_item_part.part.part_role == role) {
            const items = p.as.picture_item_part.images.items();
            return if (items.len == 0) 0 else items[0].image.image_res_id;
        },
        else => {},
    };
    return 0;
}

/// DRAFT: The rows that draw `p`, the whole row of a panel terminal shown as a box: the frame `catalog.terminal_frames`
/// gives for its direction and the dimensions of its array, over it the glyph `catalog.terminal_glyphs` gives for its
/// type or that of its elements, a row for each run of a row of the glyph over pixels of the frame that are `.`, in
/// the color of `p`, or `l`, in its tone `catalog.pattern_mid_tone` of the way to white, then `terminalMarks`.
fn boxTerminal(gpa: std.mem.Allocator, p: Paint, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const frame = try boxRows(gpa, p, out) orelse return;
    try terminalMarks(gpa, out, p, catalog.terminal_frames[frame]);
}

/// DRAFT: Over the box of panel terminal `p`, whose frame is `frame`: its arrow, the pattern `arrow` in
/// `catalog.node_border` where the frame places it, and where its control is a type definition the corner of a type
/// definition in black at its top left.
fn terminalMarks(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), p: Paint, frame: catalog.TerminalFrame) error{OutOfMemory}!void {
    const r = p.rect;
    const flags: Flags = .{ .disabled = p.flags.disabled };
    try placedAt(gpa, out, p.object, catalog.pattern(.arrow), r.left + frame.arrow_left, r.top + frame.arrow_top, model.Color.of(catalog.node_border).?, flags);
    const control = p.object.as.terminal_holder.dco_ref orelse return;
    if (control.kind != .dco) return;
    const shown = control.as.dco.ddo_ref orelse return;
    if (shown.class == .type_definition) try placedAt(gpa, out, p.object, catalog.pattern(.type_definition_corner), r.left, r.top, model.Color.of(pure_black).?, flags);
}

/// DRAFT: The frame and glyph rows `boxTerminal` gives `p`, and the row of `catalog.terminal_frames` of its frame;
/// null where it draws no frame.
fn boxRows(gpa: std.mem.Allocator, p: Paint, out: *std.ArrayList(Paint)) error{OutOfMemory}!?usize {
    const r = p.rect;
    const control = p.object.as.terminal_holder.dco_ref orelse return null;
    const t = heap.typeOf(control) orelse return null;
    const array = t.code == .array;
    const code = glyphCode(if (array) types.resolved(t.as.array.element) else t);
    const frame = catalog.terminalFrame(.box, if (array) t.as.array.dimensions.len else 0, p.object.as.terminal_holder.direction == .sink) orelse return null;
    const box = catalog.patterns[catalog.patternOf(catalog.TerminalFrame, frame)];
    if (width(r) != box.width or height(r) != box.height()) return null;
    const flags: Flags = .{ .disabled = p.flags.disabled };
    try placedAt(gpa, out, p.object, catalog.patternOf(catalog.TerminalFrame, frame), r.left, r.top, p.color, flags);
    const glyph = catalog.terminalGlyph(code, types.inkOf(t)) orelse return frame;
    const c = p.color.stored() orelse return frame;
    const letters = catalog.terminal_frames[frame];
    const at = catalog.patternOf(catalog.TerminalGlyph, glyph);
    const left = r.left + letters.glyph_left;
    const top = r.top + letters.glyph_top;
    const origin: model.Point = .{ .v = top, .h = left };
    var y: i16 = 0;
    while (y < catalog.TerminalGlyph.height) : (y += 1) {
        const row = letters.letters[@intCast((letters.glyph_top + y) * letters.width + letters.glyph_left)..][0..catalog.TerminalGlyph.width];
        var x: usize = 0;
        while (x < row.len) {
            const under = row[x];
            var end = x + 1;
            while (end < row.len and row[end] == under) end += 1;
            const ink: ?u32 = switch (under) {
                '.' => c,
                'l' => catalog.towardWhite(c, catalog.pattern_mid_tone),
                else => null,
            };
            if (ink) |i| try patternFrom(gpa, out, p.object, at, .{ .left = left + @as(i16, @intCast(x)), .top = top + y, .right = left + @as(i16, @intCast(end)), .bottom = top + y + 1 }, origin, model.Color.of(i).?, flags);
            x = end;
        }
    }
    return frame;
}

/// DRAFT: The code whose glyph of `catalog.terminal_glyphs` a panel terminal shown as a box draws for a value of
/// type `t`: that of a tag for a refnum of a VISA or IVI resource, else its own.
fn glyphCode(t: *const types.Type) catalog.TypeCode {
    if (t.code == .refnum and (t.as.refnum.kind == .visa or t.as.refnum.kind == .ivi or t.as.refnum.kind == .user_defined_tag)) return .tag;
    return t.code;
}

/// DRAFT: The row of `catalog.glyph_nodes` that draws a node, its terminal and the object whose type colors it: the
/// control or pane a VI Server Reference refers to, else its terminal's part.
const GlyphNode = struct { row: u16, holder: *const Object, typed: ?*const Object };

/// DRAFT: The row of `catalog.glyph_nodes` that draws `o`, a variable by whether its first terminal is a sink and
/// whether it is global, a shared variable by whether that terminal is a sink, or a VI Server Reference; null for any
/// other object or where the catalog holds none.
fn glyphNode(o: *const Object) ?GlyphNode {
    if (o.kind != .variable and o.kind != .vi_server_reference) return null;
    const terminals = o.as.node.terminals.items();
    if (terminals.len == 0 or terminals[0].kind != .terminal_holder) return null;
    const writes = terminals[0].as.terminal_holder.direction == .sink;
    const global = o.class == .variable and o.as.variable.link != null;
    const control = if (o.kind == .vi_server_reference) o.as.vi_server_reference.ddo_ref else null;
    for (catalog.glyph_nodes, 0..) |x, k| {
        if (x.class == o.class and x.writes == writes and x.global == global) return .{ .row = @intCast(k), .holder = terminals[0], .typed = control orelse terminals[0].as.terminal_holder.dco_ref };
    }
    return null;
}

/// DRAFT: The rows that draw `p`, the whole row of a node that `v` draws: its border in the color of `p`, inside it the
/// rest of its border and its fill, its inner box, its glyph, its error marks, its arrow and its name.
fn glyphRows(gpa: std.mem.Allocator, p: Paint, v: GlyphNode, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const o = p.object;
    const x = catalog.glyph_nodes[v.row];
    const a = o.area;
    const flags: Flags = .{ .disabled = p.flags.disabled };
    if (p.color.stored()) |c| try ring(gpa, out, o, a, 1, c);
    var k: i16 = 1;
    while (k < x.border) : (k += 1) try fill(gpa, out, o, inset(a, k), p.color.stored() orelse continue);
    const inside = inset(a, x.border);
    try out.append(gpa, .{ .object = o, .part = .fill, .flags = flags, .rect = inside, .color = model.Color.of(catalog.iconFill(o.class).?).? });
    if (x.inner_left != 0) {
        if (p.color.stored()) |c| {
            const box: Rect = .{ .top = a.top + x.inner_top, .left = a.left + x.inner_left, .bottom = a.bottom - x.inner_top, .right = a.right - x.inner_left };
            try fill(gpa, out, o, box, c);
            try fill(gpa, out, o, inset(box, 1), catalog.iconFill(o.class).?);
        }
    }
    const size = png.size(x.png.items()).?;
    const glyph = centered(a, a.left + x.glyph_left, @intCast(size.width), @intCast(size.height));
    try out.append(gpa, .{ .object = o, .part = .picture, .icon = @intCast(catalog.control_icons.len + v.row), .flags = flags, .rect = glyph });
    if (x.error_mark_inset != 0) {
        const marks = catalog.patterns[catalog.pattern(.strip_error)];
        const rows: i32 = marks.height();
        const ink = model.Color.of(catalog.typeColor(.error_cluster, .terminal).?).?;
        const top = a.bottom - x.error_mark_inset - rows;
        try placed(gpa, out, o, .strip_error, a.left + x.error_mark_inset, top, ink);
        try placed(gpa, out, o, .strip_error, a.right - x.error_mark_inset - @as(i32, marks.width), top, ink);
    }
    if (x.arrow != .none) {
        const arrow = catalog.pattern(x.arrow_pattern);
        const left = if (x.arrow == .left) a.left + x.arrow_inset else a.right - x.arrow_inset - catalog.patterns[arrow].width;
        const top = v.holder.as.terminal_holder.attach.v - @divTrunc(catalog.patterns[arrow].height(), 2);
        try placedAt(gpa, out, v.holder, arrow, left, top, p.color, flags);
    }
    const name: Rect = .{ .top = inside.top, .left = glyph.right, .bottom = inside.bottom, .right = a.right - x.name_right };
    if (geometry.isPositive(name) and v.holder.as.terminal_holder.name.len != 0) try out.append(gpa, .{ .object = v.holder, .part = .text, .flags = flags, .rect = name, .text = v.holder.as.terminal_holder.name, .color = p.color });
}

fn inset(r: Rect, by: i16) Rect {
    return .{ .top = r.top + by, .left = r.left + by, .bottom = r.bottom - by, .right = r.right - by };
}

fn topLeft(r: Rect) model.Point {
    return .{ .v = r.top, .h = r.left };
}

/// DRAFT: The rect `w` by `h` from `left`, centered in the height of `r`, a pixel nearer its top where that
/// leaves an odd count.
fn centered(r: Rect, left: i32, w: i32, h: i32) Rect {
    const top = r.top + @divFloor(height(r) - h, 2);
    return .{ .top = @intCast(top), .left = @intCast(left), .bottom = @intCast(top + h), .right = @intCast(left + w) };
}

/// DRAFT: The rows that draw the border of `o`, a flat or stacked sequence, in its struct_color, black and white:
/// a band at its top and bottom, its sides, the caps of the holes of its left side, the holes of each band, and
/// between the frames of a flat sequence a separator.
fn film(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, disabled: bool) error{OutOfMemory}!void {
    const a = o.area;
    const color = o.as.structure.struct_color;
    const flags: Flags = .{ .disabled = disabled };
    const line = 0x000000;
    const band: i16 = @intCast(catalog.patterns[catalog.pattern(.film_band)].letters.len);
    for ([_]i16{ a.top, a.bottom - band }) |top| try pattern(gpa, out, o, catalog.pattern(.film_band), .{ .top = top, .left = a.left, .bottom = top + band, .right = a.right }, color, flags);
    const inner: Rect = .{ .top = a.top + band, .left = a.left, .bottom = a.bottom - band, .right = a.right };
    const side: i16 = catalog.patterns[catalog.pattern(.film_left)].width;
    if (inner.bottom > inner.top) {
        try pattern(gpa, out, o, catalog.pattern(.film_left), .{ .top = a.top + 1, .left = a.left, .bottom = a.bottom - 1, .right = a.left + side }, color, flags);
        try pattern(gpa, out, o, catalog.pattern(.film_right), .{ .top = a.top + 1, .left = a.right - side, .bottom = a.bottom - 1, .right = a.right }, color, flags);
        try fill(gpa, out, o, .{ .top = inner.top, .left = a.left + side, .bottom = inner.bottom, .right = a.left + side + 1 }, line);
        try fill(gpa, out, o, .{ .top = inner.top, .left = a.right - side - 1, .bottom = inner.bottom, .right = a.right - side }, line);
        const cap = catalog.patterns[catalog.pattern(.film_cap)];
        const rows: i16 = cap.height();
        for ([_]i16{ a.top + catalog.film.hole_top, a.bottom - catalog.film.hole_top - rows }) |top| try pattern(gpa, out, o, catalog.pattern(.film_cap), .{ .top = top, .left = a.left + catalog.film.cap_left, .bottom = top + rows, .right = a.left + catalog.film.cap_left + cap.width }, color, flags);
    }
    const holes = catalog.patterns[catalog.pattern(.film_holes)];
    const hole_rows: i16 = holes.height();
    const pitch: i16 = holes.width;
    const hole_width: i16 = @intCast(std.mem.findScalar(u8, holes.letters, ' ') orelse holes.width);
    const end = a.right - catalog.film.hole_end;
    const whole = @max(0, @divFloor(end - a.left - catalog.film.hole_left - hole_width, pitch) + 1);
    const cut = a.left + catalog.film.hole_left + whole * pitch;
    for ([_]i16{ a.top + catalog.film.hole_top, a.bottom - catalog.film.hole_top - hole_rows }) |top| {
        if (whole > 0) try pattern(gpa, out, o, catalog.pattern(.film_holes), .{ .top = top, .left = a.left + catalog.film.hole_left, .bottom = top + hole_rows, .right = cut - (pitch - hole_width) }, color, flags);
        if (cut + catalog.film.hole_end <= end) try pattern(gpa, out, o, catalog.pattern(.film_hole_end), .{ .top = top, .left = cut, .bottom = top + hole_rows, .right = end + 1 }, color, flags);
    }
    if (o.class != .flat_sequence or inner.bottom <= inner.top) return;
    const frames = o.as.flat_sequence.sequence_frames.items();
    for (frames[@min(1, frames.len)..]) |f| {
        const x = f.area.left - 1;
        try fill(gpa, out, o, .{ .top = inner.top, .left = x, .bottom = inner.bottom, .right = x + 1 }, line);
        if (color.stored()) |c| try fill(gpa, out, o, .{ .top = inner.top - 1, .left = x + 1, .bottom = inner.bottom + 1, .right = x + 1 + catalog.film.separator }, c);
        try fill(gpa, out, o, .{ .top = inner.top, .left = x + 1 + catalog.film.separator, .bottom = inner.bottom, .right = x + 2 + catalog.film.separator }, line);
    }
}

/// DRAFT: The pictures of the strip of `o`, a node drawn as rows, in `color`: of each terminal of its reference, a
/// refnum or a tag, or its error cluster that does not hide the picture of its part, in the terminal's area, or where its strip has
/// a height at the left of the node for an input and in the box at its right for an output, the error cluster
/// `event_error_top` rows below the reference; and of the node's kind where it is linked to no control; none for a
/// class `catalog.strip_kind_glyphs` gives no picture for.
fn stripGlyphs(gpa: std.mem.Allocator, o: *const Object, strip_height: i16, color: model.Color, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const kind = stripKindGlyph(o) orelse return;
    const a = o.area;
    for (o.as.node.terminals.items()) |h| {
        if (h.kind != .terminal_holder) continue;
        const d = h.as.terminal_holder.dco_ref orelse continue;
        if (d.class != .ref_error_terminal or h.obj_flags.terminal_holder.glyph_hidden or h.obj_flags.terminal_holder.unknown_27) continue;
        const t = d.type_desc_index orelse continue;
        const ink = types.inkOf(t.*);
        const role: catalog.Pattern.Role = if (ink == .error_cluster) .strip_error else if (ink == .refnum or ink == .tag) .strip_reference else continue;
        const sink = h.as.terminal_holder.direction == .sink;
        const box: Rect = if (strip_height == 0) h.as.terminal_holder.area else .{ .top = if (role == .strip_error) a.top + event_error_top else a.top, .left = if (sink) a.left else a.right - 1 - linked_end };
        const left = @as(i32, box.left) + @as(i32, if (sink) kind.input_left else kind.output_left);
        try placed(gpa, out, o, role, left, box.top + kind.terminal_top, color);
    }
    if (linkedColor(o) == null) try placed(gpa, out, o, kind.role, a.left + kind.left, a.top + kind.top, color);
}

/// DRAFT: The row of `catalog.strip_kind_glyphs` for the class of `o`; null where it has none.
fn stripKindGlyph(o: *const Object) ?catalog.StripKindGlyph {
    for (catalog.strip_kind_glyphs) |g| {
        if (g.class == o.class) return g;
    }
    return null;
}

/// DRAFT: A row of the pattern of `role` drawn once, its size, from `left` and `top`.
fn placed(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, role: catalog.Pattern.Role, left: i32, top: i32, color: model.Color) error{OutOfMemory}!void {
    try placedAt(gpa, out, o, catalog.pattern(role), left, top, color, .{});
}

/// DRAFT: A row of the pattern at `k` of `catalog.patterns` drawn once, its size, from `left` and `top`.
fn placedAt(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, k: u16, left: i32, top: i32, color: model.Color, flags: Flags) error{OutOfMemory}!void {
    const p = catalog.patterns[k];
    try pattern(gpa, out, o, k, .{ .top = @intCast(top), .left = @intCast(left), .bottom = @intCast(top + p.height()), .right = @intCast(left + p.width) }, color, flags);
}

fn pattern(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, k: u16, r: Rect, color: model.Color, flags: Flags) error{OutOfMemory}!void {
    try patternFrom(gpa, out, o, k, r, if (catalog.patterns[k].unstored_phase) .{} else topLeft(r), color, flags);
}

fn patternFrom(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, k: u16, r: Rect, origin: model.Point, color: model.Color, flags: Flags) error{OutOfMemory}!void {
    if (geometry.isPositive(r)) try out.append(gpa, .{ .object = o, .part = .pattern, .icon = k, .flags = flags, .rect = r, .origin = origin, .color = color });
}

/// DRAFT: The rows of a ring `w` pixels wide inward from the edges of `a` drawing the pattern of `role` from `origin`.
fn patternRing(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, role: catalog.Pattern.Role, a: Rect, w: i16, origin: model.Point, color: model.Color, flags: Flags) error{OutOfMemory}!void {
    const k = catalog.pattern(role);
    try patternFrom(gpa, out, o, k, .{ .left = a.left, .top = a.top, .right = a.right, .bottom = a.top + w }, origin, color, flags);
    try patternFrom(gpa, out, o, k, .{ .left = a.left, .top = a.bottom - w, .right = a.right, .bottom = a.bottom }, origin, color, flags);
    try patternFrom(gpa, out, o, k, .{ .left = a.left, .top = a.top + w, .right = a.left + w, .bottom = a.bottom - w }, origin, color, flags);
    try patternFrom(gpa, out, o, k, .{ .left = a.right - w, .top = a.top + w, .right = a.right, .bottom = a.bottom - w }, origin, color, flags);
}

/// DRAFT: The rows that draw the border of `o`, a structure whose whole row has `flags`; none for a class whose border
/// is not drawn as rows.
fn border(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, flags: Flags) error{OutOfMemory}!void {
    const f: Flags = .{ .disabled = flags.disabled };
    switch (o.class) {
        .flat_sequence, .stacked_sequence => try film(gpa, out, o, flags.disabled),
        .for_loop => try forBorder(gpa, out, o, f),
        .while_loop => try whileBorder(gpa, out, o, f),
        .case_structure => try caseBorder(gpa, out, o, f),
        .event_structure => try eventBorder(gpa, out, o, f),
        .disable_structure => try disableBorder(gpa, out, o, flags),
        else => {},
    }
}

/// DRAFT: The colors of the band of a case structure whose selector carries an error cluster: a field and the stripes
/// drawn over it, of one look while it shows the frame for no error, of another while it shows another.
const ErrorBand = enum(u32) { no_error_field = 0xb2ffb2, no_error_stripe = 0x7f7f7f, error_field = 0xff7f7f, error_stripe = 0xffffff };
const case_insensitive_ink = 0xff00ff;

/// DRAFT: Whether the selector of `o`, a case structure, carries an error cluster.
fn errorSelector(o: *const Object) bool {
    const s = o.as.structure.selector_ref orelse return false;
    const t = s.type_desc_index orelse if (s.kind == .terminal_holder) (if (s.as.terminal_holder.dco_ref) |d| d.type_desc_index orelse return false else return false) else return false;
    return types.inkOf(t.*) == .error_cluster;
}

/// DRAFT: Whether `f`, a frame of a case structure whose selector carries an error cluster, is the frame for no
/// error: one of its ranges is the single value 0, or is open below and ends at the least 32-bit integer.
fn carriesNoError(f: *const Object) bool {
    for (f.as.frame.ranges.items()) |r| {
        if (r.low_bound == .single and r.low == 0) return true;
        if (r.low_bound == .open and r.high_bound == .inclusive and r.high == std.math.minInt(i32)) return true;
    }
    return false;
}

/// DRAFT: The rows of the border of `o`, a case structure: a black line at its edges, inside it a band
/// `catalog.structureBand(.case_structure)` wide hatched in black, or where its selector carries an error cluster a field
/// with stripes in the colors of `ErrorBand`, and where it matches strings ignoring case its badge at its bottom left.
fn caseBorder(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, flags: Flags) error{OutOfMemory}!void {
    const a = o.area;
    try ring(gpa, out, o, a, 1, pure_black);
    const band = inset(a, 1);
    if (errorSelector(o)) {
        const no_error = if (o.as.structure.shown) |f| carriesNoError(f) else true;
        try ring(gpa, out, o, band, catalog.structureBand(.case_structure), @backingInt(if (no_error) ErrorBand.no_error_field else ErrorBand.error_field));
        try patternRing(gpa, out, o, .error_hatch, band, catalog.structureBand(.case_structure), .{}, model.Color.of(@backingInt(if (no_error) ErrorBand.no_error_stripe else ErrorBand.error_stripe)).?, flags);
    } else try patternRing(gpa, out, o, .hatch, band, catalog.structureBand(.case_structure), .{}, model.Color.of(pure_black).?, flags);
    if (o.obj_flags.case_structure.case_insensitive) {
        const badge = catalog.patterns[catalog.pattern(.case_insensitive)];
        try placedAt(gpa, out, o, catalog.pattern(.case_insensitive), a.left + 1, a.bottom - 1 - badge.height(), model.Color.of(case_insensitive_ink).?, flags);
    }
}

/// DRAFT: The colors of the band of an event structure: a field and the stripes drawn over it.
const EventBand = enum(u32) { field = 0xffffe5, stripe = 0xd8d8c2 };

/// DRAFT: The rows of the border of `o`, an event structure: a black line at its edges and one inside a band
/// `catalog.structureBand(.event_structure)` wide, its field striped from its top left in the colors of `EventBand`.
fn eventBorder(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, flags: Flags) error{OutOfMemory}!void {
    const a = o.area;
    const band = catalog.structureBand(.event_structure);
    if (width(a) <= 2 * band + 2 or height(a) <= 2 * band + 2) return;
    try ring(gpa, out, o, a, 1, pure_black);
    try ring(gpa, out, o, inset(a, 1), band, @backingInt(EventBand.field));
    try patternRing(gpa, out, o, .event_stripes, inset(a, 1), band, topLeft(a), model.Color.of(@backingInt(EventBand.stripe)).?, flags);
    try ring(gpa, out, o, inset(a, band + 1), 1, pure_black);
}

const shown_disabled_ink = 0x999999;
const disable_hatch_ink = 0x7f7f7f;

/// DRAFT: The rows of the border of `o`, a disable structure: a gray line at its edges where it shows a disabled
/// frame, else a band `catalog.structureBand(.disable_structure)` wide hatched in gray.
fn disableBorder(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, flags: Flags) error{OutOfMemory}!void {
    if (flags.shows_disabled) return ring(gpa, out, o, o.area, 1, shown_disabled_ink);
    try patternRing(gpa, out, o, .hatch, o.area, catalog.structureBand(.disable_structure), .{}, model.Color.of(disable_hatch_ink).?, .{ .disabled = flags.disabled });
}

/// DRAFT: The box of the strip of a selector label whose text lies in `r`, as tall as `r`: a pager
/// `catalog.selector_strip.pager` wide at its left, the text and the down arrow `catalog.selector_strip.down` wide
/// right of it, a pager at its right, and a line at each edge and between them.
fn selectorBox(r: Rect) Rect {
    return .{ .top = r.top, .left = r.left - catalog.selector_strip.pager, .bottom = r.bottom, .right = r.right + catalog.selector_strip.down + catalog.selector_strip.pager + 1 };
}

/// DRAFT: The rows of the strip of the selector label `o` in its box `b`, after its white fill: its black lines and
/// the pictures of its pagers and down arrow, each at the left of its part, centered in its height.
fn selectorStrip(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, b: Rect) error{OutOfMemory}!void {
    try ring(gpa, out, o, b, 1, pure_black);
    const text_left = b.left + catalog.selector_strip.pager;
    const down_left = b.right - 1 - catalog.selector_strip.pager - catalog.selector_strip.down;
    for ([_]i32{ text_left, down_left + catalog.selector_strip.down }) |x| try fill(gpa, out, o, .{ .top = b.top, .left = @intCast(x), .bottom = b.bottom, .right = @intCast(x + 1) }, pure_black);
    for ([_]struct { role: catalog.Pattern.Role, left: i32 }{ .{ .role = .selector_left, .left = b.left + 1 }, .{ .role = .selector_down, .left = down_left + 1 }, .{ .role = .selector_right, .left = down_left + catalog.selector_strip.down + 1 } }) |g| {
        const p = catalog.patterns[catalog.pattern(g.role)];
        const rows: i32 = p.height();
        try placed(gpa, out, o, g.role, g.left, b.top + 1 + @divFloor(height(b) - 2 - rows, 2), .{});
    }
}

/// DRAFT: The rows of the border of `o`, a For Loop: its pages behind it from the last, each a strip along its right
/// and bottom in the background of the frame it shows, or white, with a black line at its edge and the ends of its
/// top and left edges, the last page's right and bottom edges those of its area; then the lines of the front page and
/// its fold.
fn forBorder(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, flags: Flags) error{OutOfMemory}!void {
    const a = o.area;
    const back = std.mem.max(i16, &catalog.for_pages) + 1;
    const page = frameBackground(o).stored() orelse pure_white;
    for (catalog.for_pages) |d| {
        const right = a.right - back + d;
        const bottom = a.bottom - back + d;
        try fill(gpa, out, o, .{ .top = a.top + d, .left = right - 1, .bottom = bottom + 1, .right = right + 1 }, page);
        try fill(gpa, out, o, .{ .top = bottom - 1, .left = a.left + d, .bottom = bottom + 1, .right = right + 1 }, page);
        try fill(gpa, out, o, .{ .top = a.top + d, .left = right, .bottom = bottom + 1, .right = right + 1 }, pure_black);
        try fill(gpa, out, o, .{ .top = bottom, .left = a.left + d, .bottom = bottom + 1, .right = right + 1 }, pure_black);
        try fill(gpa, out, o, .{ .top = a.top + d, .left = right - 1, .bottom = a.top + d + 1, .right = right + 1 }, pure_black);
        try fill(gpa, out, o, .{ .top = bottom - 1, .left = a.left + d, .bottom = bottom + 1, .right = a.left + d + 1 }, pure_black);
    }
    const fold = catalog.patterns[catalog.pattern(.for_fold)];
    const side: i16 = fold.width;
    const right = a.right - back;
    const bottom = a.bottom - back;
    try fill(gpa, out, o, .{ .top = a.top, .left = a.left, .bottom = a.top + 1, .right = right + 1 }, pure_black);
    try fill(gpa, out, o, .{ .top = a.top, .left = a.left, .bottom = bottom + 1, .right = a.left + 1 }, pure_black);
    try fill(gpa, out, o, .{ .top = a.top, .left = right, .bottom = bottom - side + 2, .right = right + 1 }, pure_black);
    try fill(gpa, out, o, .{ .top = bottom, .left = a.left, .bottom = bottom + 1, .right = right - side + 2 }, pure_black);
    try pattern(gpa, out, o, catalog.pattern(.for_fold), .{ .top = bottom - side + 1, .left = right - side + 1, .bottom = bottom + 1, .right = right + 1 }, model.Color.of(page).?, flags);
}

/// DRAFT: The rows of the border of `o`, a While Loop, in its struct_color: a band the width of its corners and its
/// corners at the top left, rounder where it lies at the heap's left edge, top right and bottom left, the band stopping
/// short of the arrow `whileArrow` draws; none where it stores no struct_color.
fn whileBorder(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, flags: Flags) error{OutOfMemory}!void {
    const a = o.area;
    const color = o.as.structure.struct_color;
    const c = color.stored() orelse return;
    const band: i16 = catalog.patterns[catalog.pattern(.while_top_left)].width;
    const arrow = catalog.patterns[catalog.pattern(.while_arrow)];
    const aw: i16 = arrow.width;
    const ah: i16 = arrow.height();
    try fill(gpa, out, o, .{ .top = a.top, .left = a.left + band, .bottom = a.top + band, .right = a.right - band }, c);
    try fill(gpa, out, o, .{ .top = a.top + band, .left = a.left, .bottom = a.bottom - band, .right = a.left + band }, c);
    try fill(gpa, out, o, .{ .top = a.bottom - band, .left = a.left + band, .bottom = a.bottom, .right = a.right - aw }, c);
    try fill(gpa, out, o, .{ .top = a.top + band, .left = a.right - band, .bottom = a.bottom - ah, .right = a.right }, c);
    try placedAt(gpa, out, o, catalog.pattern(if (a.left == 0) .while_top_left_edge else .while_top_left), a.left, a.top, color, flags);
    try placedAt(gpa, out, o, catalog.pattern(.while_top_right), a.right - band, a.top, color, flags);
    try placedAt(gpa, out, o, catalog.pattern(.while_bottom_left), a.left, a.bottom - band, color, flags);
}

/// DRAFT: The row of the arrow at the bottom right of `o`, a While Loop, in its struct_color, which LabVIEW draws over
/// the terminals it shows as pictures; none where it stores no struct_color.
fn whileArrow(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), o: *const Object, flags: Flags) error{OutOfMemory}!void {
    const color = o.as.structure.struct_color;
    if (color.stored() == null) return;
    const arrow = catalog.patterns[catalog.pattern(.while_arrow)];
    try placedAt(gpa, out, o, catalog.pattern(.while_arrow), o.area.right - arrow.width, o.area.bottom - @as(i16, arrow.height()), color, flags);
}

/// DRAFT: Whether `h` is a row of a node that grows: a sink terminal holder `catalog.grow_row_height` tall.
fn isGrowRow(h: *const Object) bool {
    if (h.kind != .terminal_holder) return false;
    const th = h.as.terminal_holder;
    return th.direction == .sink and height(th.area) == catalog.grow_row_height;
}

fn ofDims(d: catalog.GrowPiece.Dims, dims: u32) bool {
    return switch (d) {
        .any => true,
        .scalar => dims == 0,
        .array => dims != 0,
        .one => dims == 1,
    };
}

fn drawsOn(x: catalog.GrowPiece, o: *const Object) bool {
    return x.class == o.class and o.obj_flags.word & x.node_flags_mask == x.node_flags;
}

fn piece(gpa: std.mem.Allocator, p: Paint, k: usize, left: i32, top: i32, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    try placedAt(gpa, out, p.object, catalog.patternOf(catalog.GrowPiece, k), left, top, model.Color.of(catalog.grow_gray).?, .{ .disabled = p.flags.disabled });
}

/// DRAFT: The row of the picture `catalog.type_glyphs` gives for the type of `control`, or with `elements` for the
/// type of the elements of an array, at `left` and `top`, in the color of a terminal `catalog.type_colors` gives for it;
/// none where either gives none.
fn typeGlyph(gpa: std.mem.Allocator, p: Paint, control: *const Object, elements: bool, left: i32, top: i32, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const t = control.type_desc_index orelse return;
    const ink = types.inkOf(t.*);
    const color = catalog.typeColor(ink, .terminal) orelse return;
    var r = types.resolved(t.*);
    if (elements) {
        while (r.code.shape() == .array) r = types.resolved(r.as.array.element);
    }
    const dims = if (elements) 0 else dimensionsOf(control);
    const code = r.code;
    const k = for (catalog.type_glyphs, 0..) |x, k| {
        if (if (dims != 0) x.code == .array and x.dims == dims else x.code == code and x.ink == ink) break k;
    } else return;
    try placedAt(gpa, out, p.object, catalog.patternOf(catalog.TypeGlyph, k), left, top, model.Color.of(color).?, .{ .disabled = p.flags.disabled });
}

/// DRAFT: The count of the dimensions of the type of `control`, through arrays of arrays; 0 where it is no array or
/// has no type.
fn dimensionsOf(control: *const Object) u32 {
    const t = control.type_desc_index orelse return 0;
    var r = types.resolved(t.*);
    var dims: u32 = 0;
    while (r.code.shape() == .array) : (r = types.resolved(r.as.array.element)) dims += @intCast(r.as.array.dimensions.len);
    return dims;
}

/// DRAFT: Where `o`, a call of an Express VI, draws its icon: the icon_bounds of its express part, from the top left
/// of its header_bounds, which is the node's top left; null for any other object.
fn expressIcon(o: *const Object) ?Rect {
    if (o.kind != .sub_vi) return null;
    for (o.children.items()) |c| {
        if (c.kind != .express_vi_part) continue;
        const x = c.as.express_vi_part;
        const top = o.area.top - x.header_bounds.top;
        const left = o.area.left - x.header_bounds.left;
        return .{ .top = x.icon_bounds.top + top, .left = x.icon_bounds.left + left, .bottom = x.icon_bounds.bottom + top, .right = x.icon_bounds.right + left };
    }
    return null;
}

/// DRAFT: The double chevron a call of an Express VI drawn expanded draws in the strip of `express_grip` rows that ends
/// it below its rows where a terminal of a type other than void is not drawn as a row: a row each from the strip's top, its bits the columns from 3 left of the node's middle, in
/// `grip_ink`.
const grip_chevron = [_]u7{ 0b1000001, 0b0100010, 0b0010100, 0b1001001, 0b0100010, 0b0010100, 0b0001000 };
const grip_ink = 0x8496a5;
const express_grip = 9;

fn gripChevron(gpa: std.mem.Allocator, o: *const Object, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    for (o.as.node.terminals.items()) |h| {
        if (h.kind != .terminal_holder or h.obj_flags.terminal_holder.node_row) continue;
        const d = h.as.terminal_holder.dco_ref orelse continue;
        const t = d.type_desc_index orelse continue;
        if (types.resolved(t.*).code != .void) break;
    } else return;
    const a = o.area;
    const left = a.left + @divFloor(a.right - a.left, 2) - 3;
    for (grip_chevron, 0..) |bits, y| {
        for (0..7) |x| {
            if (bits >> @intCast(6 - x) & 1 == 0) continue;
            const top = a.bottom - express_grip + @as(i16, @intCast(y));
            const at = left + @as(i16, @intCast(x));
            try fill(gpa, out, o, .{ .top = top, .left = at, .bottom = top + 1, .right = at + 1 }, grip_ink);
        }
    }
}

/// DRAFT: Whether `o` is a node drawn expanded: its label is drawn inside it, or a terminal of it is a node row.
fn isExpanded(o: *const Object) bool {
    if (!isNode(o)) return false;
    if (o.as.node.label) |l| {
        if (l.kind == .label and l.obj_flags.label.in_node and !l.obj_flags.label.hidden) return true;
    }
    for (o.as.node.terminals.items()) |h| {
        if (h.kind == .terminal_holder and h.obj_flags.terminal_holder.node_row) return true;
    }
    return false;
}

/// DRAFT: The color `catalog.type_colors` gives for `use` of the type of `control`; null where it is null or the
/// table gives none.
fn controlColor(control: ?*const Object, use: catalog.TypeColor.Use) ?u32 {
    const t = (control orelse return null).type_desc_index orelse return null;
    return catalog.typeColor(types.inkOf(t.*), use);
}

/// DRAFT: The color `controlColor` gives, the default where it gives none.
fn typeColor(control: ?*const Object, use: catalog.TypeColor.Use) model.Color {
    return model.Color.of(controlColor(control, use) orelse return .{}).?;
}

/// DRAFT: The color an object under a constant is painted in: `typeColor` of `colored`, that of a constant for the
/// element of an array or an object no array holds and else that of a terminal, taken 6 tenths of the way to white
/// where it lies in the element of an array whose cell holds no element of the array's value.
fn constantColor(o: *const Object) model.Color {
    const by = colored(o);
    const element = by == o and o.class != .array or by.as.control.ddo_ref == o;
    const c = typeColor(by, if (element) .constant else .terminal);
    var at: *const Object = o;
    while (at.owner) |holder| : (at = holder) {
        if (holder.class != .array or holder.kind != .control or holder.as.control.ddo_ref != at) continue;
        const cells = Cells.of(holder) orelse continue;
        if (cells.past(cells.own)) return pale(c);
    }
    return c;
}

const pale_tenths = 6;

fn pale(c: model.Color) model.Color {
    if (c.kind != .rgb) return c;
    var out = c;
    for ([_]*u8{ &out.red, &out.green, &out.blue }) |v| v.* = @intCast((@as(u32, v.*) * (10 - pale_tenths) + std.math.maxInt(u8) * pale_tenths + 5) / 10);
    return out;
}

/// DRAFT: The cells in which an array under a constant shows its elements: the smallest of its decorations that
/// holds the box of its element and is a whole number of them wide and tall, cut into boxes of the element's size on the lattice the element lies on, the
/// last dimension of the array's value across and the one before it down.
const Cells = struct {
    array: *const Object,
    element: Rect,
    across: i32,
    down: i32,
    /// DRAFT: the cell the element lies in
    own: Cell,

    const Cell = struct { col: i32, row: i32 };

    fn of(a: *const Object) ?Cells {
        const e = (a.as.control.ddo_ref orelse return null).area;
        const w = width(e);
        const h = height(e);
        if (w <= 0 or h <= 0) return null;
        var grid: ?Rect = null;
        for (a.as.control.parts.items()) |p| {
            if (p.class != .chrome or !contains(p.area, e) or @rem(width(p.area), w) != 0 or @rem(height(p.area), h) != 0) continue;
            if (grid == null or area(p.area) < area(grid.?)) grid = p.area;
        }
        const g = grid orelse return null;
        const own: Cell = .{ .col = @divTrunc(e.left - g.left, w), .row = @divTrunc(e.top - g.top, h) };
        return .{ .array = a, .element = e, .own = own, .across = own.col + @divTrunc(g.right - e.left, w), .down = own.row + @divTrunc(g.bottom - e.top, h) };
    }

    fn bounds(c: Cells) Rect {
        return .{ .left = c.rect(.{ .col = 0, .row = 0 }).left, .top = c.rect(.{ .col = 0, .row = 0 }).top, .right = c.rect(.{ .col = c.across - 1, .row = c.down - 1 }).right, .bottom = c.rect(.{ .col = c.across - 1, .row = c.down - 1 }).bottom };
    }

    /// DRAFT: The place in the value of the constant that holds the array of the element cell `at` shows, its
    /// elements in row-major order: past the last where the cell shows none; 0 where the value is not known.
    fn index(c: Cells, at: Cell) u32 {
        const k = c.array.owner orelse return 0;
        if (k.class != .constant) return 0;
        const v = k.as.constant.const_value;
        if (v.kind != .array) return 0;
        const dims = v.as.array.dimensions.items();
        const first = c.array.as.control.index_values.items();
        const n = dims.len;
        if (n == 0 or first.len != n) return 0;
        var flat: u64 = 0;
        var total: u64 = 1;
        for (dims) |d| total *= @max(d, 0);
        for (dims, first, 0..) |d, f, i| {
            const step = if (n == 1) at.row * c.across + at.col else if (i == n - 1) at.col else if (i == n - 2) at.row else 0;
            const place = @as(i64, f) + step;
            if (place < 0 or place >= d) return @intCast(@min(total, std.math.maxInt(u32)));
            flat = flat * @as(u64, @intCast(d)) + @as(u64, @intCast(place));
        }
        return @intCast(@min(flat, std.math.maxInt(u32)));
    }

    fn rect(c: Cells, at: Cell) Rect {
        return geometry.shift(c.element, .{ .h = @intCast((at.col - c.own.col) * width(c.element)), .v = @intCast((at.row - c.own.row) * height(c.element)) });
    }

    /// DRAFT: Whether cell `at` shows no element of the value of the constant that holds the array: an index it
    /// shows lies at or past the size of its dimension; false where the array's value is not known.
    fn past(c: Cells, at: Cell) bool {
        const k = c.array.owner orelse return false;
        if (k.class != .constant) return false;
        const v = k.as.constant.const_value;
        if (v.kind != .array) return false;
        const dims = v.as.array.dimensions.items();
        const first = c.array.as.control.index_values.items();
        const n = dims.len;
        if (n == 0 or first.len != n) return false;
        for (dims, first, 0..) |d, f, i| {
            const step = if (n == 1) at.row * c.across + at.col else if (i == n - 1) at.col else if (i == n - 2) at.row else 0;
            if (@as(i64, f) + step >= d) return true;
        }
        return false;
    }
};

/// DRAFT: Whether `p`, a part of array `a`, is a numeric control in which `a` shows the index, in a dimension, of
/// the element it shows first: a numeric part that is not its element.
fn isIndex(a: *const Object, p: *const Object) bool {
    return p.class == .numeric and p != a.as.control.ddo_ref;
}

/// DRAFT: How many rows from the edge between the increment and decrement buttons of an index their arrows lie, the
/// rows between the arrow and the far edge of its button as many as the button's height leaves.
const index_arrow_inset = 2;

/// DRAFT: The rows of each index of array `a` under a constant, in `color`: a line at the edges of its control, a line
/// at the edges of its increment and decrement parts with the arrow of each, and a line at the edges of the frame of
/// its display.
fn arrayIndexes(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), a: *const Object, color: model.Color) error{OutOfMemory}!void {
    if (a.kind != .control) return;
    const c = color.stored() orelse return;
    for (a.as.control.parts.items()) |index| {
        if (!isIndex(a, index)) continue;
        try ring(gpa, out, index, index.area, 1, c);
        for (index.as.control.parts.items()) |p| {
            switch (p.class) {
                .control_part => {
                    try ring(gpa, out, index, p.area, 1, c);
                    const up = p.area.top == index.area.top;
                    const arrow = catalog.patterns[catalog.pattern(.index_up)];
                    const top = if (up) p.area.bottom - index_arrow_inset - @as(i32, @intCast(arrow.letters.len / arrow.width)) else p.area.top + index_arrow_inset;
                    try placed(gpa, out, index, if (up) .index_up else .index_down, p.area.left + 1, top, color);
                },
                .chrome => try ring(gpa, out, index, p.area, 1, c),
                else => {},
            }
        }
    }
}

/// DRAFT: A line around the cells of array `a` that a constant holds, in the color of a constant of its type, then a row `element`
/// for each cell of array `a` under a constant but the one its element lies in.
fn elementCells(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), a: *const Object, disabled: bool) error{OutOfMemory}!void {
    if (a.kind != .control) return;
    const cells = Cells.of(a) orelse return;
    if (a.owner != null and a.owner.?.class == .constant) if (typeColor(a, .constant).stored()) |c| try ring(gpa, out, a, inset(cells.bounds(), -1), 1, c);
    for (0..@intCast(cells.down)) |row| {
        for (0..@intCast(cells.across)) |col| {
            const at: Cells.Cell = .{ .col = @intCast(col), .row = @intCast(row) };
            if (std.meta.eql(at, cells.own)) continue;
            const full = typeColor(a, .constant);
            try out.append(gpa, .{ .object = a.as.control.ddo_ref.?, .part = .element, .flags = .{ .disabled = disabled }, .rect = cells.rect(at), .color = if (cells.past(at)) pale(full) else full });
        }
    }
}

/// DRAFT: The object whose type colors `o`, an object under a constant: the array that holds it, whose element it
/// is or whose index it shows, else itself.
fn colored(o: *const Object) *const Object {
    const holder = o.owner orelse return o;
    return if (holder.class == .array) holder else o;
}

/// DRAFT: Of a property or invoke node linked to a control, the color of the control's type.
fn linkedColor(o: *const Object) ?u32 {
    return controlColor(if (o.kind == .property_node) o.as.property_node.ddo_ref else if (o.kind == .invoke_node) o.as.invoke_node.ddo_ref else null, .terminal);
}

/// DRAFT: The kind of value by which LabVIEW colors wire `w`: a tag where it was last drawn as one, else that of
/// the type of the wire that first carries its value, else of its own, else of the code it was last drawn as.
pub fn wireInk(w: *const Object) catalog.Ink {
    const wire = w.as.wire;
    const drawn = wire.last_signal_kind.code.family();
    if (drawn == .tag) return .tag;
    const net = if (wire.net) |n| n.as.wire.type else null;
    const ink: catalog.Ink = if (net orelse wire.type) |t| types.inkOf(t.*) else .none;
    return if (ink == .none) types.inkOfFamily(drawn) else ink;
}

/// DRAFT: How LabVIEW draws wire `w`: of a LabVIEW class with its pens, else by what it last drew it as, and of a
/// typed refnum the look of the value it refers to, which `shellRows` encloses.
pub fn wireLook(w: *const Object) catalog.WireLook {
    const wire = w.as.wire;
    if (wire.broken) return .dashed;
    if (wireClass(w) != null) return .pens;
    if (shelled(w)) |s| return lookOf(.of(s.code, s.dims), types.inkOf(s.client));
    return lookOf(wire.last_signal_kind, wireInk(w));
}

/// DRAFT: How LabVIEW draws a wire it last drew as `k`, of ink `ink`: a number, a boolean, a string or path, and a
/// cluster, a measure or a variant by the dimensions of the arrays around it, a waveform and a time stamp by theirs
/// in looks of their own, the error cluster as a braid of its own, a picture at depth 2 as a zigzag, a refnum and a tag by
/// its depth, a map at depth 3 as a weave, and another value as a number.
fn lookOf(k: model.Wire.SignalKind, ink: catalog.Ink) catalog.WireLook {
    const dims = k.dimensions();
    return switch (k.code.family()) {
        .integer, .float, .complex, .enumeration, .fixed_point => byDimensions(dims, &.{ .thin, .thick, .double_line, .double_line_wide, .double_line_wider }),
        .boolean => byDimensions(dims, &.{ .dotted, .dotted_thick, .dotted_wide, .dotted_wider }),
        .string, .path => byDimensions(dims, &.{ .zigzag, .chain, .chain_wide, .chain_wider }),
        .cluster => if (dims == 0 and ink == .error_cluster) .error_braid else byDimensions(dims, &.{ .braid, .braid_wide }),
        .variant => byDimensions(dims, &.{ .braid_dense, .braid_dense_wide, .braid_dense_wider }),
        .picture => if (k.depth == 2) .zigzag else .thin,
        .refnum => lookOfDepth(k.depth, &.{ .thin, .thick, .braid, .braid_wide }),
        .tag => lookOfDepth(k.depth, &.{ .thin, .zigzag, .chain, .chain_wide }),
        .other, .void, .array, .function, .typedef => switch (k.code) {
            .cluster_variant => byDimensions(dims, &.{ .braid_dense, .braid_dense_wide, .braid_dense_wider }),
            .measure_data => byDimensions(dims, switch (ink) {
                .waveform => &.{ .waveform, .waveform_wide, .waveform_wider },
                .time_stamp => &.{ .braid_sparse, .braid_sparse_wide },
                .none, .float, .integer, .boolean, .string, .path, .refnum, .tag, .error_cluster, .numeric_cluster, .cluster, .variant, .fixed_point, .picture, .digital, .dynamic_data => &.{ .braid, .braid_wide },
            }),
            // TODO: the pattern inside the braid of a set is not yet transcribed.
            .set => if (k.depth == 3) .braid else .thin,
            .map => if (k.depth == 3) .weave else .thin,
            .void, .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .sgl, .dbl, .ext, .complex_sgl, .complex_dbl, .complex_ext, .enum_u8, .enum_u16, .enum_u32, .unit_sgl, .unit_dbl, .unit_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext, .boolean_u16, .boolean, .string, .path, .picture, .c_string, .pascal_string, .tag, .sub_string, .array, .array_data_pointer, .sub_array, .cluster, .variant, .complex_fixed_point, .fixed_point, .block, .type_block, .void_block, .aligned_block, .repeated_block, .alignment_marker, .refnum, .typed_refnum, .ptr, .ptr_to, .function, .typedef, .poly_vi, .untyped, _ => byDimensions(dims, &.{}),
        },
    };
}

/// DRAFT: The qualified name of the LabVIEW class whose refnums, or arrays of them, wire `w` carries; null for
/// another wire.
pub fn wireClass(w: *const Object) ?[]const Slice(u8) {
    const wire = w.as.wire;
    const t = if (wire.net) |n| n.as.wire.type orelse wire.type else wire.type;
    var r = types.resolved((t orelse return null).*);
    while (r.code.shape() == .array) r = types.resolved(r.as.array.element);
    if (r.code.shape() != .refnum or r.as.refnum.kind != .class_instance) return null;
    return r.as.refnum.as.class.name.items();
}

/// DRAFT: Of a wire LabVIEW draws as a typed refnum: the value it refers to, the code that value resolves to past
/// its arrays, their count, and that of the arrays around the refnum.
const Shelled = struct { client: *const types.Type, code: catalog.TypeCode, dims: u32, outer: u32 };

fn shelled(w: *const Object) ?Shelled {
    const wire = w.as.wire;
    if (wire.last_signal_kind.code != .typed_refnum) return null;
    var r = types.resolved((wire.type orelse return null).*);
    var outer: u32 = 0;
    while (r.code.shape() == .array) : (outer += 1) r = types.resolved(r.as.array.element);
    if (r.code.shape() != .refnum or r.as.refnum.clients.len == 0) return null;
    const client = r.as.refnum.clients.items()[0];
    var e = types.resolved(client);
    var dims: u32 = 0;
    while (e.code.shape() == .array) : (dims += 1) e = types.resolved(e.as.array.element);
    return .{ .client = client, .code = e.code, .dims = dims, .outer = outer };
}

/// DRAFT: The rows across its route LabVIEW draws wire `w` in, with the look it draws inside them: those of the
/// look, or of a LabVIEW class, a typed refnum or a waveform, as many as the depth it was last drawn at, of a typed
/// refnum or a waveform the look in the middle and `shellRows` around it.
pub fn wireBand(w: *const Object) catalog.WireBand {
    const look = wireLook(w);
    if (look != .pens and shellLine(w) == null) return catalog.wire_bands[@backingInt(look)];
    const d: i16 = w.as.wire.last_signal_kind.depth;
    return .{ .look = look, .top = -@divTrunc(d, 2), .bottom = @divTrunc(d - 1, 2) };
}

/// DRAFT: The color of the outer rows of `wireBand` around the look of wire `w`: those of a typed refnum, and of a
/// waveform that of its terminals; null for another wire.
fn shellLine(w: *const Object) ?u32 {
    if (w.as.wire.broken) return null;
    if (shelled(w) != null) return @backingInt(catalog.RefnumShell.line);
    const look = wireLook(w);
    if (look == .waveform or look == .waveform_wide or look == .waveform_wider) return catalog.typeColor(.waveform, .terminal).?;
    return null;
}

/// DRAFT: The look of `looks` for depth `depth`, that for depth 1 first; thin past them.
fn lookOfDepth(depth: u4, looks: []const catalog.WireLook) catalog.WireLook {
    return if (depth >= 1 and depth <= looks.len) looks[depth - 1] else .thin;
}

/// DRAFT: The look of `looks` for an array of `dims` dimensions, that for a scalar first; past them, thick for an
/// array and thin for a scalar, or where the dimensions are not known.
fn byDimensions(dims: ?u32, looks: []const catalog.WireLook) catalog.WireLook {
    const d = dims orelse return .thin;
    if (d < looks.len) return looks[d];
    return if (d >= 1) .thick else .thin;
}

/// DRAFT: The white of a block diagram where no frame holding a wire gives a background of its own.
const diagram_white = 0xffffff;

/// DRAFT: The fills over which LabVIEW draws wire `w` of `band`, each of its runs a pixel wider than the band on
/// either side and, at an end where another run meets it, as far past the end as the band reaches beyond it and a
/// pixel more, in the background of the frame that holds the wire, the diagram's white where it has none.
fn wireMargin(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), w: *const Object, band: catalog.WireBand) error{OutOfMemory}!void {
    const color = marginColor(w);
    for (w.as.wire.segments.items()) |g| try runFill(gpa, out, w, g, band.top - 1, band.bottom + 1, band.bottom + 1, 1 - band.top, color);
}

/// DRAFT: The rows of `band` of wire `w` around its look: its last row and as many first rows as arrays surround a
/// typed refnum and one more in the color of `shellLine`, and those between them and the look in the gray of
/// `catalog.RefnumShell`, along each run and past an end where another run meets it as far as the band reaches
/// beyond it.
fn shellRows(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), w: *const Object, band: catalog.WireBand) error{OutOfMemory}!void {
    const line = shellLine(w) orelse return;
    const own = catalog.wire_bands[@backingInt(band.look)];
    const lines: i16 = 1 + if (shelled(w)) |s| @as(i16, @intCast(s.outer)) else 0;
    const pad = @backingInt(catalog.RefnumShell.pad);
    for (w.as.wire.segments.items()) |g| {
        var row = band.top;
        while (row <= band.bottom) : (row += 1) {
            if (row >= own.top and row <= own.bottom) continue;
            const color = if (row < band.top + lines or row == band.bottom) line else pad;
            try runFill(gpa, out, w, g, row, row, band.bottom, -band.top, color);
        }
    }
}

fn runFill(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), w: *const Object, g: Segment, near: i32, far: i32, past_hi: i32, past_lo: i32, color: u32) error{OutOfMemory}!void {
    const r = runRect(w.as.wire.segments.items(), g, near, far, past_hi, past_lo);
    if (geometry.isPositive(r)) try out.append(gpa, .{ .object = w, .part = .fill, .rect = r, .color = model.Color.of(color).? });
}

/// DRAFT: The rectangle of rows `near` to `far` across run `g` of `segments`, past an end where another run meets it
/// `past_hi` further toward the bottom or right and `past_lo` further toward the top or left.
fn runRect(segments: []const Segment, g: Segment, near: i32, far: i32, past_hi: i32, past_lo: i32) Rect {
    const horizontal = g.from.v == g.to.v;
    const forward = if (horizontal) g.from.h <= g.to.h else g.from.v <= g.to.v;
    const lo = if (forward) g.from else g.to;
    const hi = if (forward) g.to else g.from;
    const start = @as(i32, if (horizontal) lo.h else lo.v) - (if (joined(segments, lo)) past_lo else 0);
    const end = @as(i32, if (horizontal) hi.h else hi.v) + 1 + (if (joined(segments, hi)) past_hi else 0);
    const cross: i32 = if (horizontal) g.from.v else g.from.h;
    const a = cross + near;
    const b = cross + far + 1;
    return if (horizontal) .{ .top = @intCast(a), .left = @intCast(start), .bottom = @intCast(b), .right = @intCast(end) } else .{ .top = @intCast(start), .left = @intCast(a), .bottom = @intCast(end), .right = @intCast(b) };
}

/// DRAFT: The rows LabVIEW draws wire `w` with in `color`, as `catalog.WireBand` gives them for its look: along each
/// run, past an end where another run meets it as far as the same rows of that run reach, first the rows of the
/// band in its texture, or of an edged band solid, and the dot of each junction, or where `shellRows` draws lines
/// around a texture the dot in their color and then the rows over the gap color; then of an edged band the inner
/// rows in the gap color and the inner texture; then the ring and center of each junction. A wire broken or of no type color draws in the color
/// `catalog.WireInk` gives it. Of the error cluster the inner texture draws in the black and the
/// gap in the yellow of `catalog.ErrorBraid`, of another wire in its color over its margin.
fn wireRows(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), w: *const Object, typed: model.Color) error{OutOfMemory}!void {
    const b = catalog.wire_bands[@backingInt(wireLook(w))];
    const color = if (typed.kind == .rgb) typed else model.Color.of(@backingInt(if (w.as.wire.broken) catalog.WireInk.broken else catalog.WireInk.untyped)).?;
    const error_braid = b.look == .error_braid;
    const ink = if (error_braid) model.Color.of(@backingInt(catalog.ErrorBraid.ink)).? else color;
    const gap = model.Color.of(if (error_braid) @backingInt(catalog.ErrorBraid.gap) else marginColor(w)).?;
    const segments = w.as.wire.segments.items();
    const junctions = w.as.wire.junctions.items();
    const lined = shellLine(w) != null and !b.edged and b.texture != .solid;
    if (lined) for (junctions) |j| try aroundRows(gpa, out, w, j, b.dot, .solid, model.Color.of(shellLine(w).?).?);
    for (segments) |g| {
        if (lined) try runRows(gpa, out, w, g, b.top, b.bottom, .solid, gap);
        try runRows(gpa, out, w, g, b.top, b.bottom, if (b.edged) .solid else b.texture, color);
    }
    if (!lined) for (junctions) |j| try aroundRows(gpa, out, w, j, b.dot, .solid, color);
    if (b.edged) {
        for (segments) |g| {
            try runRows(gpa, out, w, g, b.top + 1, b.bottom - 1, .solid, gap);
            try runRows(gpa, out, w, g, b.top + 1, b.bottom - 1, b.inner, ink);
        }
    }
    if (b.look == .thin) try turnRows(gpa, out, w, color);
    const inside = if (b.edged) b.inner else b.texture;
    for (junctions) |j| {
        try aroundRows(gpa, out, w, j, b.ring, .solid, if (b.edged and b.inner == .none) gap else ink);
        if (inside == .solid) continue;
        try aroundRows(gpa, out, w, j, b.center, .solid, gap);
        try aroundRows(gpa, out, w, j, b.center, inside, ink);
    }
}

/// DRAFT: The pixel of each turn of thin wire `w` of `color`, where the ends of two runs alone meet, one across and
/// one upright, in the color `catalog.TurnShare` gives it.
fn turnRows(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), w: *const Object, color: model.Color) error{OutOfMemory}!void {
    if (color.kind != .rgb) return;
    const rgb = color.stored().?;
    const segments = w.as.wire.segments.items();
    for (segments) |g| {
        if (g.from.v != g.to.v or g.from.h == g.to.h) continue;
        for ([2]model.Point{ g.from, g.to }) |at| {
            var upright: ?Segment = null;
            var ends: u32 = 0;
            for (segments) |o| {
                if (std.meta.eql(o.from, o.to)) continue;
                const meets = std.meta.eql(o.from, at) or std.meta.eql(o.to, at);
                ends += @intFromBool(meets);
                if (meets and o.from.h == o.to.h) upright = o;
            }
            const u = upright orelse continue;
            if (ends != 2) continue;
            const down = @max(u.from.v, u.to.v) > at.v;
            const turn = model.Color.of((if (down) catalog.TurnShare.down else catalog.TurnShare.up).of(rgb)).?;
            try out.append(gpa, .{ .object = w, .part = .fill, .rect = .{ .left = at.h, .top = at.v, .right = at.h + 1, .bottom = at.v + 1 }, .color = turn });
        }
    }
}

/// DRAFT: The row of rows `first` to `last` across run `g` of wire `w` in `texture` and `color`, as `wireRows`
/// extends them; of a weave, whose texture repeats from the run's row, a vertical run draws its route solid.
fn runRows(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), w: *const Object, g: Segment, first: i16, last: i16, texture: catalog.WireFill, color: model.Color) error{OutOfMemory}!void {
    if (std.meta.eql(g.from, g.to)) return;
    const horizontal = g.from.v == g.to.v;
    const upright_weave = texture == .weave and !horizontal;
    const near: i16 = if (upright_weave) 0 else first;
    const far: i16 = if (upright_weave) 0 else last;
    const r = runRect(w.as.wire.segments.items(), g, near, far, far, -near);
    const origin: model.Point = if (texture == .weave) .{ .h = -2 * @as(i16, @intCast(@mod(g.from.v, 2))), .v = @intCast(@as(i32, g.from.v) - 1) } else .{};
    try textured(gpa, out, w, r, if (upright_weave) .solid else texture, color, origin);
}

/// DRAFT: The rows of each rectangle of `shape` around junction `j` of wire `w` in `texture` and `color`.
fn aroundRows(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), w: *const Object, j: model.Point, shape: catalog.WireDot, texture: catalog.WireFill, color: model.Color) error{OutOfMemory}!void {
    for (shape.rects()) |a| try textured(gpa, out, w, .{ .left = j.h + a.left, .top = j.v + a.top, .right = j.h + a.right + 1, .bottom = j.v + a.bottom + 1 }, texture, color, .{});
}

/// DRAFT: The row that draws `texture` over `r` of wire `w` in `color`: a fill where it is solid, else the pattern
/// of the texture repeated from `origin`; none where it is none or `r` is empty.
fn textured(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), w: *const Object, r: Rect, texture: catalog.WireFill, color: model.Color, origin: model.Point) error{OutOfMemory}!void {
    if (!geometry.isPositive(r)) return;
    const role: catalog.Pattern.Role = switch (texture) {
        .none => return,
        .solid => return out.append(gpa, .{ .object = w, .part = .fill, .rect = r, .color = color }),
        .stripe => .wire_stripe,
        .checker => .wire_checker,
        .sparse => .wire_sparse,
        .zigzag => .wire_zigzag,
        .dashed => .wire_dashed,
        .weave => .wire_weave,
    };
    try out.append(gpa, .{ .object = w, .part = .pattern, .rect = r, .icon = catalog.pattern(role), .color = color, .origin = origin });
}

/// DRAFT: Whether two runs of `segments` or more have an end at `p`.
fn joined(segments: []const Segment, p: model.Point) bool {
    var ends: u32 = 0;
    for (segments) |g| {
        if (std.meta.eql(g.from, p)) ends += 1;
        if (std.meta.eql(g.to, p)) ends += 1;
    }
    return ends >= 2;
}

/// DRAFT: The background of the frame that holds wire `w`, the diagram's white where it has none or stores none.
fn marginColor(w: *const Object) u32 {
    var at = w.owner;
    while (at) |x| : (at = x.owner) {
        if (x.kind != .frame) continue;
        const c = x.as.frame.background_color;
        return if (c.kind == .rgb) c.stored().? else diagram_white;
    }
    return diagram_white;
}

// TODO: the pictures do not tell apart the edge pen's foreground and the core pen's background where both draw it.
/// DRAFT: The color `catalog.type_colors` gives for the `wireInk` of `w`, and of a LabVIEW class the foreground of
/// the edge pen of `catalog.default_pens`; the default where `w` is broken or the table gives none.
fn wireColor(w: *const Object) model.Color {
    if (w.as.wire.broken) return .{};
    if (wireLook(w) == .pens) return model.Color.of(catalog.default_pens.edge.foreground).?;
    if (shelled(w)) |s| return model.Color.of(catalog.typeColor(types.inkOf(s.client), .wire) orelse return .{}).?;
    return model.Color.of(catalog.typeColor(wireInk(w), .wire) orelse return .{}).?;
}

/// DRAFT: The length of the base of a coercion dot along its terminal's edge: narrow on a terminal of the part of a
/// node that grows, set in a pixel from the terminal's left edge, else wide.
const CoercionBase = enum(i16) { wide = 6, narrow = 4 };

const coercion_red = 0xff0000;

/// DRAFT: The fills of the coercion dot of `e`, a terminal that a shown wire meets, where it is coerced other than
/// from a subset of its own elements: a triangle of `coercion_red` pointing in from its base, each row toward its tip
/// a pixel shorter at both ends, centered on its attach, on the top or bottom edge of its area where that lies on the
/// edge of its node's area and its left edge does not, else on its left edge.
fn coercionDot(gpa: std.mem.Allocator, out: *std.ArrayList(Paint), e: *const Object) error{OutOfMemory}!void {
    if (e.kind != .terminal_holder or !e.obj_flags.terminal_holder.coerced or takesSubset(e)) return;
    const h = e.as.terminal_holder;
    const a = h.area;
    if (!geometry.isPositive(a)) return;
    const base: i16 = @backingInt(if (grows(e)) CoercionBase.narrow else CoercionBase.wide);
    const depth = @divExact(base, 2);
    const node = if (h.node) |n| n.area else a;
    const from_top = a.left != node.left and a.top == node.top;
    const from_bottom = a.left != node.left and !from_top and a.bottom == node.bottom;
    const left = h.attach.h - depth;
    const side = a.left + @intFromBool(base == @backingInt(CoercionBase.narrow));
    var d: i16 = 0;
    while (d < depth) : (d += 1) {
        const r: Rect = if (from_top)
            .{ .top = a.top + d, .left = left + d, .bottom = a.top + d + 1, .right = left + base - d }
        else if (from_bottom)
            .{ .top = a.bottom - 1 - d, .left = left + d, .bottom = a.bottom - d, .right = left + base - d }
        else
            .{ .top = h.attach.v - depth + d, .left = side + d, .bottom = h.attach.v - depth + base - d, .right = side + d + 1 };
        try fill(gpa, out, e, r, coercion_red);
    }
}

/// DRAFT: The row of the cross of `w`, a shown wire, where it is broken: its pattern centered on the middle point of
/// the route outside the areas of the wire's terminals, the middle of its even side counting right of it and below it.
fn brokenCross(w: *const Object) ?Paint {
    if (!w.as.wire.broken) return null;
    const count = routePoint(w, std.math.maxInt(usize)).count;
    if (count == 0) return null;
    const at = routePoint(w, count / 2).point.?;
    const k = catalog.pattern(.broken_cross);
    const half: i16 = catalog.patterns[k].width / 2;
    const r: Rect = .{ .top = at.v - half, .left = at.h - half, .bottom = at.v + half, .right = at.h + half };
    return .{ .object = w, .part = .pattern, .icon = k, .rect = r, .origin = topLeft(r) };
}

/// DRAFT: Walks the points of the route of wire `w` in the order of its segments, each segment's first point only on
/// the first, skipping those inside the area of one of its terminals: the point at place `stop` of those it keeps,
/// or the count of them where it keeps fewer.
fn routePoint(w: *const Object, stop: usize) struct { count: usize, point: ?model.Point } {
    var count: usize = 0;
    for (w.as.wire.segments.items(), 0..) |g, k| {
        const dh = std.math.sign(@as(i32, g.to.h) - g.from.h);
        const dv = std.math.sign(@as(i32, g.to.v) - g.from.v);
        var h: i32 = g.from.h;
        var v: i32 = g.from.v;
        if (k != 0) {
            h += dh;
            v += dv;
        }
        while (true) : ({
            h += dh;
            v += dv;
        }) {
            if (!onTerminal(w, h, v)) {
                if (count == stop) return .{ .count = count, .point = .{ .v = @intCast(v), .h = @intCast(h) } };
                count += 1;
            }
            if (h == g.to.h and v == g.to.v) break;
        }
    }
    return .{ .count = count, .point = null };
}

fn onTerminal(w: *const Object, h: i32, v: i32) bool {
    for (w.as.wire.terminals.items()) |end| {
        const a = (end orelse continue).as.terminal_holder.area;
        if (h >= a.left and h < a.right and v >= a.top and v < a.bottom) return true;
    }
    return false;
}

/// DRAFT: Whether the wire of terminal `e` carries a subarray or substring whose elements are those of the type of
/// the part `e` holds, innermost arrays aside.
fn takesSubset(e: *const Object) bool {
    const h = e.as.terminal_holder;
    const w = (h.wire orelse return false).as.wire;
    const carried = types.resolved((w.type orelse return false).*).code;
    if (carried != .sub_array and carried != .sub_string) return false;
    var t = types.resolved(((h.dco_ref orelse return false).type_desc_index orelse return false).*);
    while (t.code == .array) t = types.resolved(t.as.array.element);
    return t.code == w.last_signal_kind.code;
}

/// DRAFT: Whether `e` is a terminal of the part of its node that grows: one whose part the node's dco_list names.
fn grows(e: *const Object) bool {
    const h = e.as.terminal_holder;
    const n = h.node orelse return false;
    const p = h.dco_ref orelse return false;
    if (!n.kind.is(model.Node)) return false;
    return std.mem.findScalar(*const Object, n.as.node.dco_list.items(), p) != null;
}

/// DRAFT: Gives each wire terminal row the last shown wire one of whose ends lies on an object of some area and
/// that wire's color, and each arrow row the object it points at.
fn annotate(rows: []const Row, found: *const Rows, out: []Paint) void {
    for (out) |*p| {
        switch (p.part) {
            .whole => if (p.flags.wire_terminal) {
                p.wire = rows[found.find(p.object).?].wire;
                if (p.wire) |w| p.color = wireColor(w);
            },
            .arrow => if (arrowTarget(p.object)) |t| {
                p.target = t;
                const ends = arrowEnds(p.rect, drawnRect(out, t)) orelse [2]model.Point{ .{}, .{} };
                p.tail = ends[0];
                p.tip = ends[1];
            },
            .backing, .text, .fill, .element, .icon, .function_icon, .picture, .pattern, .image => {},
        }
    }
}

fn underControl(rows: []const Row, at: u32) bool {
    return ancestor(rows, at, std.math.maxInt(u32), isControl) != null;
}

fn isControl(o: *const Object) bool {
    return o.kind == .control;
}

fn panelList(gpa: std.mem.Allocator, arena: std.mem.Allocator, rows: *Rows, out: *std.ArrayList(Paint)) error{OutOfMemory}!void {
    const all = rows.all.items;
    for (all, 0..) |*r, k| r.keep = panelDrawable(all, @intCast(k));
    const order = try byDepth(gpa, all, kept);
    defer gpa.free(order);
    const list = try arena.alloc(Paint, order.len);
    for (list, order) |*p, at| p.* = .{ .object = all[at].object, .flags = .{ .label = all[at].object.class == .text_label }, .rect = all[at].object.area };
    out.* = .fromOwnedSlice(list);
}

fn panelDrawable(rows: []const Row, at: u32) bool {
    const o = rows[at].object;
    if (!bounded(o)) return false;
    const b = o.area;
    if (width(b) <= 0 or width(b) >= max_extent or height(b) <= 0 or height(b) >= max_extent) return false;
    if (o.class == .root) return false;
    if (o.class == .text_label and (o.obj_flags.label.hidden or (b.left == 0 and b.bottom == 0))) return false;
    if (o.class == .chrome) return false;
    return switch (o.class) {
        .numeric_display, .control_part, .terminal_cluster, .item_list => !underControl(rows, at),
        else => true,
    };
}

/// DRAFT: A loop holding a frame that holds a node with a label, for the tests.
const Tiny = struct {
    label_members: model.Label = .{ .part = .{ .text_rec_field = .{ .text = .of("Add") } } },
    label: Object = undefined,
    node_members: model.Node = .{},
    node: Object = undefined,
    objects: [1]*const Object = undefined,
    frame_members: model.Frame = .{},
    frame: Object = undefined,
    frames: [1]*const Object = undefined,
    loop_members: model.Loop = .{},
    loop: Object = undefined,

    fn init(t: *Tiny) *const Object {
        t.label = .{ .class = .text_label, .kind = .label, .oid = 3, .owner = &t.node, .held_in = .label, .bounds = .{ .top = -14, .left = 0, .bottom = 0, .right = 30 }, .as = .{ .label = &t.label_members }, .rest = .empty };
        t.node_members.label = &t.label;
        t.node = .{ .class = .bundle, .kind = .node, .oid = 2, .owner = &t.frame, .held_in = .objects, .bounds = .{ .top = 10, .left = 20, .bottom = 42, .right = 52 }, .as = .{ .node = &t.node_members }, .rest = .empty };
        t.objects = .{&t.node};
        t.frame_members.objects = .of(&t.objects);
        t.frame = .{ .class = .frame, .kind = .frame, .oid = 1, .owner = &t.loop, .held_in = .frames, .as = .{ .frame = &t.frame_members }, .rest = .empty };
        t.frames = .{&t.frame};
        t.loop_members.structure.frames = .of(&t.frames);
        t.loop = .{ .class = .while_loop, .kind = .loop, .oid = 4, .owner = null, .bounds = .{ .top = 100, .left = 200, .bottom = 300, .right = 400 }, .as = .{ .loop = &t.loop_members }, .rest = .empty };
        return &t.loop;
    }
};

test walk {
    var t: Tiny = .{};
    const h = t.init();
    const order = [_]*Object{ &t.loop, &t.frame, &t.node, &t.label };

    var l = try walk(std.testing.allocator, h, &order, .{ .panel = false, .before86 = false });
    defer l.deinit(std.testing.allocator);

    try std.testing.expectEqual(4, l.objects().len);
    try std.testing.expectEqual(Rect{ .top = 110, .left = 220, .bottom = 142, .right = 252 }, t.node.area);
    try std.testing.expectEqual(Rect{ .top = 96, .left = 220, .bottom = 110, .right = 250 }, t.label.area);
    try std.testing.expectEqual(&t.frame, t.node_members.frame.?);

    var shared = try walk(std.testing.allocator, h, &order, .{ .panel = false, .before86 = true });
    defer shared.deinit(std.testing.allocator);

    try std.testing.expectEqual(Rect{ .top = 10, .left = 20, .bottom = 42, .right = 52 }, t.node.area);
}

test Layout {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var t: Tiny = .{};
    const h = t.init();
    const order = [_]*Object{ &t.loop, &t.frame, &t.node, &t.label };
    var l = try walk(std.testing.allocator, h, &order, .{ .panel = false, .before86 = false });
    defer l.deinit(std.testing.allocator);

    const rows = (try l.paint(std.testing.allocator, arena.allocator(), &.{})).items();
    try std.testing.expectEqual(9, rows.len);
    try std.testing.expectEqual(&t.loop, rows[0].object);
    try std.testing.expectEqual(&t.node, rows[1].object);
    try std.testing.expectEqual(t.node.area, rows[1].rect);
    try std.testing.expectEqual(Paint.Part.fill, rows[2].part);
    try std.testing.expectEqual(Rect{ .top = 111, .left = 221, .bottom = 141, .right = 251 }, rows[2].rect);
    try std.testing.expectEqual(Paint.Part.pattern, rows[3].part);
    const middle = for (catalog.grow_pieces, 0..) |x, k| {
        if (!x.glyph and catalog.patternOf(catalog.GrowPiece, k) == rows[3].icon) break x;
    } else unreachable;
    try std.testing.expectEqual(catalog.GrowPiece.At.middle, middle.at);
    try std.testing.expectEqual(Object.Class.bundle, middle.class);
    try std.testing.expectEqual(Rect{ .top = 123, .left = 235, .bottom = 130, .right = 252 }, rows[3].rect);
    try std.testing.expectEqual(Paint.Part.fill, rows[4].part);
    try std.testing.expectEqual(Rect{ .top = 110, .left = 220, .bottom = 111, .right = 252 }, rows[4].rect);
    try std.testing.expectEqual(&t.label, rows[8].object);
    try std.testing.expectEqual(Paint.Part.text, rows[8].part);
}
