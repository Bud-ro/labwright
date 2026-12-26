//! DRAFT: The object graph that the diagram derivations read: what each object's records say of it,
//! its children and references, the texts packed into number records, and lookup by oid. One is built
//! per document while its derived tables are built, and freed before they are done.
const ObjectGraph = @This();

doc: *const Doc,
objects: []const lw.Derived.Object,
references: []const lw.Derived.Reference,
records: []const lw.Stored.Record,
pool: []const u8,
packed_texts: []const objects_file.PackedText,
facts: []Facts,
ranges: []Range,
range_of: []u32,
ref_start: []u32,
ref_rows: []u32,
by_oid: std.AutoHashMapUnmanaged(u32, u32) = .empty,
pre86_without_terms: bool,

const adopt = @import("../section/adopt.zig");
const be16 = @import("../section/bytes.zig").be16;
const cat = @import("../catalog/classes.zig");
const codes = @import("../catalog/codes.zig");
const HeapWalk = @import("HeapWalk.zig");
const lw = @import("../labwright_rsrc.zig");
const objects_file = @import("objects.zig");
const std = @import("std");
const types = @import("../section/types.zig");
const Doc = lw.Doc;
const TextSpan = lw.Span(.text);
const none = lw.schema.none;

pub const part_role = struct {
    pub const label = 16;
};

const rect_bytes = 8;
const f64_bytes = 8;
pub const prim_res_bytes = 2;
const max_signal_kind = 0xffff;

pub const Rect = struct {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,

    pub fn width(r: Rect) i32 {
        return r.right -% r.left;
    }

    pub fn height(r: Rect) i32 {
        return r.bottom -% r.top;
    }

    pub fn area(r: Rect) i64 {
        return @as(i64, r.width()) * r.height();
    }

    pub fn positive(r: Rect) bool {
        return r.width() > 0 and r.height() > 0;
    }

    pub fn shift(r: Rect, top: i32, left: i32) Rect {
        return .{ .left = r.left +% left, .top = r.top +% top, .right = r.right +% left, .bottom = r.bottom +% top };
    }

    pub fn eql(a: Rect, b: Rect) bool {
        return a.left == b.left and a.top == b.top and a.right == b.right and a.bottom == b.bottom;
    }
};

const Facts = struct {
    term_bounds: ?Rect = null,
    term_bmp: ?u32 = null,
    prim_res: ?u32 = null,
    image_id: ?u32 = null,
    d_idx: ?u32 = null,
    wire_table: u32 = none,
    select_default: ?u32 = null,
    signal_kind: ?u32 = null,
    const_value: u32 = none,
    pre100_td_offset: ?u32 = null,
    default_data: u32 = none,
    format_style: u32 = 0,
    first_shown: u32 = 0,
    con_num: ?u32 = null,
    std_min: ?f64 = null,
    std_max: ?f64 = null,
    symbol: u32 = none,
    library: u32 = none,
    string_table: u32 = none,
    selector_ranges: u32 = none,
    selector_strings: u32 = none,
    has_type_desc: bool = false,
    evidence: u8 = 0,
};

pub const evidence_bit = struct {
    pub const foreign = 1;
    pub const path = 2;
    pub const items = 4;
    pub const numeric = 8;
    pub const integer = 16;
};

/// DRAFT: What evidence `seen` becomes once the object's opcode record `op`, of bytes `bytes`, is read.
pub fn evidence(seen: u8, op: cat.OpcodeId, bytes: []const u8) u8 {
    return switch (op) {
        .symbol_name => seen | evidence_bit.foreign,
        .path => seen | evidence_bit.path,
        .string_table => seen | evidence_bit.items,
        .format_string => if (seen & evidence_bit.numeric != 0) seen else if (integerFormat(bytes)) seen | evidence_bit.numeric | evidence_bit.integer else seen | evidence_bit.numeric,
        else => seen,
    };
}

const percent = '%';
const integer_conversions = "bdoxX";

pub fn integerFormat(bytes: []const u8) bool {
    const at = std.mem.findScalar(u8, bytes, percent) orelse return false;
    for (bytes[at + 1 ..]) |b| {
        if (std.ascii.isAlphabetic(b)) return std.mem.findScalar(u8, integer_conversions, b) != null;
    }
    return false;
}

const Range = struct { first: u32, end: u32, kind: u8 };

fn deinit(c: *ObjectGraph) void {
    const gpa = c.doc.gpa;
    gpa.free(c.facts);
    gpa.free(c.ranges);
    gpa.free(c.range_of);
    gpa.free(c.ref_start);
    gpa.free(c.ref_rows);
    c.by_oid.deinit(gpa);
}

pub fn class(c: *const ObjectGraph, r: u32) cat.DiagramClass {
    return cat.diagramClass(@backingInt(c.objects[r].class_code));
}

pub fn panelClass(c: *const ObjectGraph, r: u32) cat.PanelClass {
    return cat.panelClass(@backingInt(c.objects[r].class_code));
}

pub fn isDiagram(c: *const ObjectGraph, r: u32) bool {
    return c.objects[r].heap == .diagram;
}

pub fn parent(c: *const ObjectGraph, r: u32) ?u32 {
    return if (c.objects[r].parent.unwrap()) |p| p.index() else null;
}

/// DRAFT: The parent of `r`, its parent, and so on to the root, nearest first.
pub fn ancestors(c: *const ObjectGraph, r: u32) Ancestors {
    return .{ .c = c, .at = c.parent(r) };
}

pub fn children(c: *const ObjectGraph, r: u32) Children {
    return .{ .objects = c.objects, .at = r + 1, .end = c.objects[r].end };
}

pub fn typeOf(c: *const ObjectGraph, r: u32) u32 {
    return if (c.objects[r].type.unwrap()) |t| t.index() else none;
}

pub fn endType(c: *const ObjectGraph, r: u32) u32 {
    if (r == none) return none;
    if (c.objects[r].type != .none) return c.typeOf(r);
    var parts = c.children(r);
    return if (parts.next()) |part| c.typeOf(part) else none;
}

pub fn find(c: *const ObjectGraph, oid: u32) u32 {
    return c.by_oid.get(oid) orelse none;
}

pub fn findNear(c: *const ObjectGraph, r: u32, oid: u32) u32 {
    const t = c.find(oid);
    if (t == none or c.range_of[t] != c.range_of[r]) return none;
    return t;
}

pub fn refs(c: *const ObjectGraph, r: u32) []const u32 {
    return c.ref_rows[c.ref_start[r]..c.ref_start[r + 1]];
}

pub fn refsOf(c: *const ObjectGraph, r: u32, kind: cat.ReferenceId) RefIter {
    return .{ .c = c, .list = c.refs(r), .kind = kind };
}

pub fn firstRef(c: *const ObjectGraph, r: u32, kind: cat.ReferenceId) ?u32 {
    var it = c.refsOf(r, kind);
    return it.next();
}

pub fn hasRef(c: *const ObjectGraph, r: u32, kind: cat.ReferenceId, oid: u32) bool {
    var it = c.refsOf(r, kind);
    while (it.next()) |t| if (t == oid) return true;
    return false;
}

pub fn bounds(c: *const ObjectGraph, r: u32) ?Rect {
    const o = c.objects[r];
    if (!o.has_bounds.set) return null;
    return .{ .left = o.bounds.left, .top = o.bounds.top, .right = o.bounds.right, .bottom = o.bounds.bottom };
}

pub fn boundedOwner(c: *const ObjectGraph, r: u32) ?u32 {
    if (c.objects[r].has_bounds.set) return r;
    var it = c.ancestors(r);
    while (it.next()) |a| if (c.objects[a].has_bounds.set) return a;
    return null;
}

pub fn boundedOwnerBounds(c: *const ObjectGraph, r: ?u32) ?Rect {
    return c.bounds(c.boundedOwner(r orelse return null) orelse return null);
}

fn shownLabel(c: *const ObjectGraph, r: u32) ?u32 {
    var it = c.children(r);
    while (it.next()) |k| {
        if (c.class(k) != .text_label) continue;
        if (c.trimmedLabel(k).len == 0) continue;
        return if (c.objects[k].flags.label_hidden) null else k;
    }
    return null;
}

pub fn body(c: *const ObjectGraph, r: u32) ?Rect {
    const b = c.bounds(r) orelse return null;
    const label = c.shownLabel(r) orelse return b;
    const l = c.bounds(label) orelse return b;
    if (l.left < b.left or l.top < b.top or l.right > b.right or l.bottom > b.bottom) return b;
    var u: ?Rect = null;
    var frame: ?Rect = null;
    var it = c.children(r);
    while (it.next()) |k| {
        if (k == label) continue;
        const kb = c.bounds(k) orelse continue;
        if (!kb.positive()) continue;
        u = if (u) |v| .{ .left = @min(v.left, kb.left), .top = @min(v.top, kb.top), .right = @max(v.right, kb.right), .bottom = @max(v.bottom, kb.bottom) } else kb;
        if (c.objects[k].role == .decoration and kb.right == b.right and kb.bottom == b.bottom and frame == null) frame = kb;
    }
    const v = (if (c.objects[r].role == .structure) null else frame) orelse u orelse return b;
    const clipped: Rect = .{ .left = @max(v.left, b.left), .top = @max(v.top, b.top), .right = @min(v.right, b.right), .bottom = @min(v.bottom, b.bottom) };
    return if (clipped.positive()) clipped else b;
}

pub fn recordBytes(c: *const ObjectGraph, row: u32) []const u8 {
    const rec = c.records[row];
    return c.pool[rec.value..][0..rec.extent];
}

fn labelText(c: *const ObjectGraph, r: u32) []const u8 {
    const s = c.objects[r].label;
    return c.pool[s.at..][0..s.len];
}

pub fn trimmedLabelSpan(c: *const ObjectGraph, r: u32) lw.Span(.text) {
    return trimmedSpan(c, c.objects[r].label);
}

pub fn trimmedLabel(c: *const ObjectGraph, r: u32) []const u8 {
    return std.mem.trim(u8, c.labelText(r), &std.ascii.whitespace);
}

pub fn trimmedSpan(c: *const ObjectGraph, s: anytype) TextSpan {
    var at = s.at;
    var len = s.len;
    while (len != 0 and std.ascii.isWhitespace(c.pool[at])) {
        at += 1;
        len -= 1;
    }
    while (len != 0 and std.ascii.isWhitespace(c.pool[at + len - 1])) len -= 1;
    return .{ .at = at, .len = len };
}

const Children = struct {
    objects: []const lw.Derived.Object,
    at: u32,
    end: u32,

    pub fn next(it: *Children) ?u32 {
        if (it.at >= it.end) return null;
        const r = it.at;
        it.at = it.objects[r].end;
        return r;
    }
};

const Ancestors = struct {
    c: *const ObjectGraph,
    at: ?u32,
    left: u32 = std.math.maxInt(u32),

    /// DRAFT: The same walk, stopped after `n` ancestors.
    pub fn upTo(it: Ancestors, n: u32) Ancestors {
        return .{ .c = it.c, .at = it.at, .left = n };
    }

    pub fn next(it: *Ancestors) ?u32 {
        if (it.left == 0) return null;
        const r = it.at orelse return null;
        it.left -= 1;
        it.at = it.c.parent(r);
        return r;
    }
};

const RefIter = struct {
    c: *const ObjectGraph,
    list: []const u32,
    kind: cat.ReferenceId,
    i: usize = 0,

    pub fn next(it: *RefIter) ?u32 {
        while (it.i < it.list.len) {
            const ref = it.c.references[it.list[it.i]];
            it.i += 1;
            if (cat.referenceId(ref.record_id) == it.kind) return ref.target_oid;
        }
        return null;
    }
};

fn numberValue(rec: lw.Stored.Record) u32 {
    return if (rec.flags.one) 1 else rec.value;
}

fn intValue(c: *const ObjectGraph, row: u32) ?u32 {
    const rec = c.records[row];
    return if (rec.shape == .number) numberValue(rec) else null;
}

fn rectOf(bytes: []const u8) Rect {
    const t = std.mem.readInt(i16, bytes[0..2], .big);
    const l = std.mem.readInt(i16, bytes[2..4], .big);
    const b = std.mem.readInt(i16, bytes[4..6], .big);
    const r = std.mem.readInt(i16, bytes[6..8], .big);
    return .{ .left = l, .top = t, .right = r, .bottom = b };
}

fn scanHeap(c: *ObjectGraph, kind: lw.Stored.Heap.Kind, walk: *HeapWalk, first_record: u32, count: u32) error{OutOfMemory}!void {
    var capture: ?usize = null;
    var index: ?usize = null;
    walk.heap(first_record, count);
    while (try walk.next()) |step| {
        const item = switch (step) {
            .record => |item| item,
            .close => {
                if (capture == walk.open.items.len) capture = null;
                if (index == walk.open.items.len) index = null;
                continue;
            },
        };
        const i = item.index;
        const rec = item.rec;
        const form = rec.flags;
        switch (rec.shape) {
            .list => {
                const owner = item.owner orelse continue;
                const level = walk.open.items.len - 1;
                const id_byte: u8 = @truncate(rec.id);
                if (capture == null and kind == .diagram and c.class(owner) == .case_structure) {
                    const f = &c.facts[owner];
                    switch (cat.listId(id_byte)) {
                        .selector_range_list, .selector_range_list_alt => {
                            if (f.selector_ranges == none) f.selector_ranges = i;
                            capture = level;
                        },
                        .selector_string_pool => {
                            if (f.selector_strings == none) f.selector_strings = i;
                            capture = level;
                        },
                        else => {},
                    }
                }
                if (index == null and kind == .diagram and cat.listId(id_byte) == .array_index and c.class(owner) == .array) index = level;
            },
            .number, .bytes => {
                const owner = item.owner orelse continue;
                if (capture) |at| if (walk.open.items[at].owner == owner) continue;
                const f = &c.facts[owner];
                const code = c.class(owner);
                if (rec.shape == .bytes and form.opcode) {
                    const op = cat.opcodeId(@as(u8, @truncate(rec.id)));
                    f.evidence = evidence(f.evidence, op, c.pool[rec.value..][0..rec.extent]);
                    if (op == .string_table) {
                        if (f.string_table == none) f.string_table = i;
                    } else if (kind == .diagram and code == .call_library) {
                        const bytes = c.pool[rec.value..][0..rec.extent];
                        if (op == .symbol_name and f.symbol == none and recordText(bytes)) f.symbol = i;
                        if (op == .path and f.library == none and recordPath(bytes)) f.library = i;
                    }
                    continue;
                }
                const id = cat.attributeId(rec.id);
                if (id == .typeDescIndex) f.has_type_desc = true;
                if (index != null and walk.open.items[index.?].owner == owner and id == .arrayElementValue) {
                    if (intValue(c, i)) |v| f.first_shown = v;
                    continue;
                }
                if (kind == .panel) {
                    const panel_code = c.panelClass(owner);
                    if (panel_code == .dco and (id == .conNum or id == .tdOffset or id == .defaultData)) {
                        switch (id) {
                            .conNum => if (f.con_num == null) {
                                f.con_num = intValue(c, i);
                            },
                            .tdOffset => if (f.pre100_td_offset == null and rec.shape == .number) {
                                f.pre100_td_offset = rec.value;
                            },
                            else => if (f.default_data == none and (rec.shape == .number or rec.shape == .bytes)) {
                                f.default_data = i;
                            },
                        }
                    } else if ((id == .stdNumMin or id == .stdNumMax) and (panel_code == .numeric or panel_code == .enum_ring)) {
                        if (rec.shape != .bytes or rec.extent != f64_bytes) continue;
                        const v: f64 = @bitCast(std.mem.readInt(u64, c.pool[rec.value..][0..f64_bytes], .big));
                        if (id == .stdNumMin) {
                            if (f.std_min == null) f.std_min = v;
                        } else if (f.std_max == null) f.std_max = v;
                    }
                    continue;
                }
                switch (id) {
                    .termBounds => {
                        if (f.term_bounds == null and rec.shape == .bytes and rec.extent == rect_bytes) f.term_bounds = rectOf(c.pool[rec.value..][0..rect_bytes]);
                    },
                    .termBMPs => {
                        if (f.term_bmp == null) f.term_bmp = intValue(c, i);
                    },
                    .primResID => {
                        if (code == .primitive and f.prim_res == null and rec.shape == .number and rec.extent == prim_res_bytes) f.prim_res = rec.value;
                    },
                    .imageResID => {
                        if (code == .xnode and f.image_id == null and rec.shape == .number) f.image_id = rec.value;
                    },
                    .dIdx => {
                        if (f.d_idx == null and isFramed(code)) f.d_idx = intValue(c, i);
                    },
                    .compressedWireTable => {
                        if (code == .signal and f.wire_table == none) f.wire_table = i;
                    },
                    .selectDefaultCase => {
                        if (code == .case_structure and f.select_default == null) f.select_default = intValue(c, i);
                    },
                    .lastSignalKind => {
                        if (code == .signal and f.signal_kind == null) {
                            if (intValue(c, i)) |v| {
                                if (v <= max_signal_kind) f.signal_kind = v;
                            }
                        }
                    },
                    .formatStyle => {
                        if (code == .numeric_display and f.format_style == 0 and rec.shape == .number and formatWord(rec)) f.format_style = rec.value;
                    },
                    .constValue => {
                        if (code == .constant and f.const_value == none) f.const_value = i;
                    },
                    .tdOffset => {
                        if (code == .constant and f.pre100_td_offset == null and rec.shape == .number) f.pre100_td_offset = rec.value;
                    },
                    else => {},
                }
            },
            else => {},
        }
    }
}

fn formatWord(rec: lw.Stored.Record) bool {
    if (rec.extent == 0 or rec.extent > @sizeOf(u32)) return false;
    var buf: [@sizeOf(u32)]u8 = undefined;
    std.mem.writeInt(u32, &buf, rec.value, .big);
    const bytes = buf[buf.len - rec.extent ..];
    if (bytes[0] != percent) return false;
    for (bytes) |b| if (!std.ascii.isPrint(b)) return false;
    return true;
}

const path_fixed = types.path.body_at + types.path.components_at;
const path_count_at = types.path.body_at + types.path.count_at;

fn recordText(bytes: []const u8) bool {
    if (bytes.len == 0) return false;
    for (bytes) |b| {
        if (b == '\r' or b == '\t' or b == '\n') continue;
        if (!std.ascii.isPrint(b)) return false;
    }
    return true;
}

pub fn recordPath(bytes: []const u8) bool {
    if (bytes.len <= path_fixed or !std.mem.eql(u8, bytes[0..types.path_magic.len], types.path_magic)) return false;
    if (be16(bytes, path_count_at) == 0) return false;
    const len = bytes[path_fixed];
    if (path_fixed + 1 + @as(usize, len) > bytes.len) return false;
    for (bytes[path_fixed + 1 ..][0..len]) |b| if (!std.ascii.isPrint(b)) return false;
    return true;
}

pub fn isControlTerminal(code: cat.DiagramClass) bool {
    return switch (code) {
        .numeric, .boolean, .enum_ring, .path, .string => true,
        else => false,
    };
}

pub fn isFramed(code: cat.DiagramClass) bool {
    return switch (code) {
        .case_structure, .disable_structure, .event_structure, .stacked_sequence => true,
        else => false,
    };
}

/// DRAFT: The graph of the objects of `doc`, which reads `packed_texts`, ascending by value, until it is destroyed.
pub fn create(doc: *const Doc, packed_texts: []const objects_file.PackedText) error{OutOfMemory}!*ObjectGraph {
    const gpa = doc.gpa;
    const c = try gpa.create(ObjectGraph);
    errdefer gpa.destroy(c);
    c.* = try init(doc, doc.derived.objects, doc.derived.references, packed_texts);
    return c;
}

/// DRAFT: The span of the text packed as `value`, or an empty span.
pub fn packedText(c: *const ObjectGraph, value: u32) TextSpan {
    return objects_file.packedSpan(c.packed_texts, value);
}

pub fn destroy(c: *ObjectGraph) void {
    const gpa = c.doc.gpa;
    c.deinit();
    gpa.destroy(c);
}

fn init(doc: *const Doc, objects: []const lw.Derived.Object, references: []const lw.Derived.Reference, packed_texts: []const objects_file.PackedText) error{OutOfMemory}!ObjectGraph {
    const gpa = doc.gpa;
    const n = objects.len;
    const facts = try gpa.alloc(Facts, n);
    errdefer gpa.free(facts);
    @memset(facts, .{});
    const range_of = try gpa.alloc(u32, n);
    errdefer gpa.free(range_of);
    const ref_start = try gpa.alloc(u32, n + 1);
    errdefer gpa.free(ref_start);
    const ref_rows = try gpa.alloc(u32, references.len);
    errdefer gpa.free(ref_rows);
    var ranges: std.ArrayList(Range) = .empty;
    errdefer ranges.deinit(gpa);
    const v = adopt.firstVersion(doc.stored.sections, doc.stored.versions, null);
    var c: ObjectGraph = .{
        .doc = doc,
        .objects = objects,
        .references = references,
        .records = doc.stored.records,
        .pool = doc.pool(),
        .packed_texts = packed_texts,
        .facts = facts,
        .ranges = &.{},
        .range_of = range_of,
        .ref_start = ref_start,
        .ref_rows = ref_rows,
        .pre86_without_terms = if (v) |w| !w.atLeast(.v8_6) else false,
    };
    errdefer c.by_oid.deinit(gpa);
    @memset(ref_start, 0);
    for (references) |ref| {
        const owner = ref.owner.index();
        if (owner != none) ref_start[owner + 1] += 1;
    }
    for (1..n + 1) |r| ref_start[r] += ref_start[r - 1];
    {
        const fill = try gpa.alloc(u32, n);
        defer gpa.free(fill);
        @memcpy(fill, ref_start[0..n]);
        for (references, 0..) |ref, k| {
            const owner = ref.owner.index();
            if (owner == none) continue;
            ref_rows[fill[owner]] = @intCast(k);
            fill[owner] += 1;
        }
    }
    try c.by_oid.ensureTotalCapacity(gpa, @intCast(n));
    for (objects, 0..) |o, r| {
        const e = c.by_oid.getOrPutAssumeCapacity(o.oid);
        if (!e.found_existing) e.value_ptr.* = @intCast(r);
    }
    var walk: HeapWalk = .{ .gpa = gpa, .records = c.records };
    defer walk.deinit();
    const sections = doc.stored.sections;
    const heaps = doc.stored.heaps;
    for ([_]lw.Stored.Heap.Kind{ .diagram, .panel }) |kind| {
        const tag = codes.heapTag(kind);
        for (sections) |s| {
            if (s.tag != tag or s.body_table != .heap) continue;
            const h = s.body.at(heaps);
            const first = walk.next_object;
            try scanHeap(&c, kind, &walk, h.records.first.index(), h.records.count);
            const id: u32 = @intCast(ranges.items.len);
            try ranges.append(gpa, .{ .first = first, .end = walk.next_object, .kind = @backingInt(kind) });
            @memset(range_of[first..walk.next_object], id);
        }
    }
    c.ranges = try ranges.toOwnedSlice(gpa);
    return c;
}
