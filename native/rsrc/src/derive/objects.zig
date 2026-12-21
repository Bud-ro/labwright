//! Builds `object` and `reference` from the block-diagram and front-panel heaps: one object per object
//! record, with its owner, class, role, absolute bounds, colors, label and type, and one reference per
//! reference it holds, resolved to its target by oid. Texts packed into number records are added to
//! the pool.

const std = @import("std");
const api = @import("../api.zig");
const doc_file = @import("../doc.zig");
const heap = @import("../section/heap.zig");
const cat = @import("../catalog/classes.zig");
const types = @import("../section/types.zig");
const primitives = @import("../catalog/primitives.zig");
const graph = @import("graph.zig");
const declared = @import("../section/declared.zig");
const maps = @import("../section/maps.zig");
const text_objects = @import("texts.zig");
const adopt = @import("../section/adopt.zig");
const Doc = doc_file.Doc;
const Span = api.Span;
const Role = api.ClassRole;
const Tag = api.Key(.tag, api.Fourcc);
const none = api.none;
const gpa = doc_file.gpa;

const transparent = struct {
    const word = 0x1;
    const flag = 0x01;
    const rgb_mask = 0xffffff;
    const flag_shift = 24;
};

const printable_first = 0x20;
const printable_end = 0x7f;
const rect_len = 8;
const first_heap_type = 2;

const tags = struct {
    const diagram: Tag = .of("BDHb");
    const panel: Tag = .of("FPHb");
};

const no_colors: api.table.Colors = .{ .background = .none, .foreground = .none, .content = .none, .chrome = .none };

const LabelState = enum(u8) { none, caption, short };

const Work = struct {
    origin_top: i32 = 0,
    origin_left: i32 = 0,
    stored_top: i32 = 0,
    stored_left: i32 = 0,
    base_top: i32 = 0,
    base_left: i32 = 0,
    pane_origin: [2]i32 = @splat(0),
    abs: [4]i32 = @splat(0),
    local: [4]i16 = @splat(0),
    bounded: bool = false,
    pane_member: bool = false,
    term_count: u32 = 0,
    type_desc: ?u32 = null,
    dco: ?u32 = null,
    label: LabelState = .none,
    span: Span = .empty,
    colors: api.table.Colors = no_colors,
    flags: ?u32 = null,
    short_text: u32 = 0,
    pre86_text_record: ?u32 = null,
    evidence: u8 = 0,
    primitive: ?u32 = null,
};

const Evidence = struct {
    const foreign = 1;
    const path = 2;
    const items = 4;
    const numeric = 8;
    const integer = 16;
};

const evidence_opcode = struct {
    const string_table = 0x2e;
    const symbol_name = 0xc4;
    const path = 0xa4;
    const format_string = 0x74;
};

fn evidenceCode(e: u8) ?types.Code {
    if (e & Evidence.foreign != 0) return .function;
    if (e & Evidence.path != 0) return .path;
    if (e & Evidence.items != 0) return .enum_u16;
    if (e & Evidence.numeric != 0) return if (e & Evidence.integer != 0) .i32 else .dbl;
    return null;
}

fn kindOfData(key: api.TypeCodeKey) bool {
    return switch (types.codeOf(key)) {
        .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .sgl, .dbl, .ext, .complex_sgl, .complex_dbl, .complex_ext, .enum_u8, .enum_u16, .enum_u32, .boolean, .string, .c_string, .pascal_string, .sub_string, .path, .cluster, .array, .sub_array, .array_data_pointer, .refnum => true,
        else => false,
    };
}

fn informative(o: api.Object) bool {
    return o.carries_basis == .evidence or (o.carries_basis == .type and kindOfData(o.carries));
}

fn carries(doc: *const Doc, o: *api.Object, evidence: u8) void {
    const type_code = if (o.type.value()) |t| t.at(doc.get(.type)).code else null;
    if (type_code) |code| {
        if (kindOfData(code)) {
            o.carries = code;
            o.carries_basis = .type;
            return;
        }
    }
    if (evidenceCode(evidence)) |code| {
        o.carries = types.keyOf(code);
        o.carries_basis = .evidence;
        return;
    }
    if (type_code) |code| {
        o.carries = code;
        o.carries_basis = .type;
    }
}

fn classCode(o: api.Object) u16 {
    return @backingInt(o.class_code);
}

const top = 0;
const left = 1;
const bottom = 2;
const right = 3;

const Scope = struct { end: u32, object: u32, closed: bool, id: u16 = 0 };

const Capture = struct { active: bool = false, owner: u32 = 0, depth: u32 = 0, run_open: bool = false };

const Result = struct {
    objects: []api.Object,
    references: []api.Reference,
    pool: ?[]u8,
    spare_len: u32,
    packed_texts: []doc_file.PackedText,
};

const Packed = struct { pool: ?[]u8 = null, spare_len: u32 = 0, texts: []doc_file.PackedText = &.{} };

fn packedTexts(doc: *const Doc, values: *std.ArrayList(u32)) error{OutOfMemory}!Packed {
    std.mem.sortUnstable(u32, values.items, {}, std.sort.asc(u32));
    var n: usize = 0;
    var extra: usize = 0;
    for (values.items) |v| {
        if (v == 0 or (n != 0 and values.items[n - 1] == v)) continue;
        values.items[n] = v;
        n += 1;
        extra += 4 - @clz(v) / 8;
    }
    if (n == 0) return .{};
    const base = doc.poolBytes();
    const in_place = doc.owns_spare and doc.stored_pool.?.spare().len >= extra;
    const pool = if (in_place) doc.stored_pool.?.bytes.ptr[0 .. base.len + extra] else try gpa.alloc(u8, base.len + extra);
    errdefer if (!in_place) gpa.free(pool);
    if (!in_place) @memcpy(pool[0..base.len], base);
    const texts = try gpa.alloc(doc_file.PackedText, n);
    var at: u32 = @intCast(base.len);
    for (values.items[0..n], texts) |v, *t| {
        var buf: [4]u8 = undefined;
        std.mem.writeInt(u32, &buf, v, .big);
        const text = buf[@clz(v) / 8 ..];
        @memcpy(pool[at..][0..text.len], text);
        t.* = .{ .value = v, .span = .{ .at = at, .len = @intCast(text.len) } };
        at += @intCast(text.len);
    }
    return if (in_place) .{ .spare_len = @intCast(extra), .texts = texts } else .{ .pool = pool, .texts = texts };
}

const Builder = struct {
    doc: *const Doc,
    objects: std.ArrayList(api.Object) = .empty,
    work: std.ArrayList(Work) = .empty,
    refs: std.ArrayList(api.Reference) = .empty,
    scopes: std.ArrayList(Scope) = .empty,
    kind: api.HeapKind = .diagram,
    pre86_shared_structure_space: bool = false,
    packed_texts: []const doc_file.PackedText = &.{},
    packed_values: std.ArrayList(u32) = .empty,

    fn deinit(b: *Builder) void {
        b.packed_values.deinit(gpa);
        b.objects.deinit(gpa);
        b.work.deinit(gpa);
        b.refs.deinit(gpa);
        b.scopes.deinit(gpa);
    }

    fn parentClass(b: *const Builder, r: u32) ?u16 {
        const p = b.objects.items[r].parent.value() orelse return null;
        return classCode(p.at(b.objects.items));
    }

    fn paneMember(b: *const Builder, owner: u32) bool {
        if (classCode(b.objects.items[owner]) != cat.fp.pane) return false;
        const top_scope = b.scopes.getLast();
        return top_scope.object == none and top_scope.id == cat.fp.pane_members;
    }

    fn cur(b: *const Builder) u32 {
        var i = b.scopes.items.len;
        while (i > 0) {
            i -= 1;
            if (b.scopes.items[i].object != none) return b.scopes.items[i].object;
        }
        return none;
    }

    fn depth(b: *const Builder) u16 {
        var n: u16 = 0;
        for (b.scopes.items) |s| {
            if (s.object != none) n += 1;
        }
        return n;
    }
};

fn chromeId(kind: api.HeapKind) u16 {
    return if (kind == .diagram) cat.attr.struct_color else cat.attr.border_color;
}

fn rgb(value: u32) ?u32 {
    const color = value & transparent.rgb_mask;
    if (value == transparent.word or (color == 0 and value >> transparent.flag_shift == transparent.flag)) return null;
    return color;
}

fn printable(bytes: []const u8) bool {
    for (bytes) |c| if (c < printable_first or c >= printable_end) return false;
    return true;
}

fn captionText(bytes: []const u8) bool {
    if (bytes.len == 0) return false;
    for (bytes) |c| {
        if (c < printable_first and c != '\r' and c != '\t' and c != '\n') return false;
    }
    return true;
}

fn numberBytes(rec: api.Record, buf: *[4]u8) []const u8 {
    std.mem.writeInt(u32, buf, rec.value, .big);
    return buf[4 - rec.extent ..];
}

fn walkHeap(b: *Builder, first: u32, count: u32) error{OutOfMemory}!void {
    const records = b.doc.get(.record);
    const pool = b.doc.poolBytes();
    var capture: Capture = .{};
    b.scopes.clearRetainingCapacity();
    const last = first + count;
    var i = first;
    while (i <= last) : (i += 1) {
        while (b.scopes.items.len != 0 and b.scopes.items[b.scopes.items.len - 1].end <= i) {
            const s = b.scopes.pop().?;
            if (s.object != none) {
                b.objects.items[s.object].end = @intCast(b.objects.items.len);
            } else if (s.closed and capture.active) {
                capture.depth -= 1;
                if (capture.run_open and capture.depth == 1) capture.run_open = false;
                if (capture.depth == 0) capture = .{};
            }
        }
        if (i == last) break;
        const rec = records[i];
        const form = rec.flags;
        const id_byte: u8 = @truncate(rec.id);
        const owner = b.cur();
        switch (rec.shape) {
            .object => {
                const row: u32 = @intCast(b.objects.items.len);
                var w: Work = .{};
                if (owner != none) {
                    const o = &b.work.items[owner];
                    const shared = b.pre86_shared_structure_space and b.kind == .diagram and o.bounded and classRole(b.kind, classCode(b.objects.items[owner])) == .structure;
                    w.origin_top = if (shared) o.base_top else o.origin_top;
                    w.origin_left = if (shared) o.base_left else o.origin_left;
                    w.pane_member = b.paneMember(owner);
                    if (w.pane_member and b.kind == .panel) {
                        const nested = b.parentClass(owner) == cat.fp.cluster;
                        const cosmetic = b.parentClass(owner) == cat.fp.root_frame and (rec.extent == cat.fp.chrome or rec.extent == cat.fp.text_label);
                        w.origin_top +%= o.pane_origin[0] +% if (nested) o.stored_top else if (cosmetic) o.local[top] else 0;
                        w.origin_left +%= o.pane_origin[1] +% if (nested) o.stored_left else if (cosmetic) o.local[left] else 0;
                    }
                }
                try b.objects.append(gpa, .{ .oid = rec.value, .record = .of(i), .parent = if (owner == none) .none else .of(owner), .end = row + 1, .class_code = @fromBackingInt(@as(u16, @intCast(rec.extent))), .heap = b.kind, .role = .unknown, .flags = .{}, .bounds = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 }, .has_bounds = .{ .set = false }, .carries = @fromBackingInt(0), .carries_basis = .unknown, .depth = b.depth(), .label = .empty, .type = .none, .colors = no_colors });
                try b.work.append(gpa, w);
                try b.scopes.append(gpa, .{ .end = rec.end, .object = row, .closed = !form.unclosed });
            },
            .list => {
                if (capture.active) {
                    capture.depth += 1;
                    if (id_byte == cat.group.entry and capture.depth == 2) capture.run_open = true;
                }
                if (owner != none and !capture.active and id_byte == cat.group.font_run_list) capture = .{ .active = true, .owner = owner, .depth = 1 };
                try b.scopes.append(gpa, .{ .end = rec.end, .object = none, .closed = !form.unclosed, .id = rec.id });
            },
            .reference => {
                try b.refs.append(gpa, .{ .owner = @fromBackingInt(owner), .record = .of(i), .target_oid = rec.value, .target = .none, .record_id = rec.id });
                if (owner != none and rec.id == cat.ref.dco_ref and b.work.items[owner].dco == null) b.work.items[owner].dco = rec.value;
            },
            .number => {
                const value: u32 = if (form.one) 1 else rec.value;
                const scope = b.scopes.getLastOrNull();
                const list: ?u16 = if (scope != null and scope.?.object == none) scope.?.id else null;
                if (value != 0 and cat.packsText(rec.id, list)) try b.packed_values.append(gpa, value);
                if (owner == none) continue;
                if (capture.active and capture.owner == owner and capture.run_open and (rec.id == cat.font_run.start or rec.id == cat.font_run.font_id)) continue;
                const w = &b.work.items[owner];
                if (rec.id == cat.fp.pane_origin and b.kind == .panel and b.scopes.getLast().object == owner) {
                    w.pane_origin = .{ @as(i16, @bitCast(@as(u16, @truncate(value >> 16)))), @as(i16, @bitCast(@as(u16, @truncate(value)))) };
                } else if (rec.id == cat.attr.type_desc_index) {
                    if (w.type_desc == null) w.type_desc = value;
                } else if (rec.id == cat.attr.text_rec_field and text_objects.isLabel(classCode(b.objects.items[owner]), b.kind)) {
                    if (w.pre86_text_record == null) w.pre86_text_record = value;
                } else if (rec.id == cat.attr.obj_flags) {
                    if (w.flags == null) w.flags = value;
                } else if (rec.id == graph.attr.prim_res_id and rec.extent == graph.prim_res_bytes and classCode(b.objects.items[owner]) == graph.class.primitive) {
                    if (w.primitive == null) w.primitive = value;
                } else if (rec.id == cat.attr.short_text) {
                    var buf: [4]u8 = undefined;
                    const text = numberBytes(rec, &buf);
                    if (text.len != 0 and printable(text)) {
                        if (w.label == .none) w.label = .short;
                        if (w.short_text == 0) w.short_text = rec.value;
                    }
                } else {
                    const which: ?*api.Optional(u32) = if (rec.id == cat.attr.background_color) &w.colors.background else if (rec.id == cat.attr.fg_color) &w.colors.foreground else if (rec.id == cat.attr.content_color) &w.colors.content else if (rec.id == chromeId(b.kind)) &w.colors.chrome else null;
                    if (which) |c| {
                        if (c.* == .none) c.* = .from(rgb(value));
                    }
                }
            },
            .bytes => {
                if (owner == none or !form.opcode) continue;
                const w = &b.work.items[owner];
                const payload = pool[rec.value..][0..rec.extent];
                if (id_byte == cat.op.bounds) {
                    if (w.bounded or payload.len != rect_len) continue;
                    var local: [4]i16 = undefined;
                    for (&local, 0..) |*e, k| e.* = std.mem.readInt(i16, payload[k * 2 ..][0..2], .big);
                    w.local = local;
                    w.bounded = true;
                    const p = b.objects.items[owner].parent.index();
                    const parent: Work = if (p) |x| b.work.items[x] else .{};
                    w.stored_top = local[top] +% if (parent.bounded) parent.stored_top else 0;
                    w.stored_left = local[left] +% if (parent.bounded) parent.stored_left else 0;
                    const window = b.kind == .panel and classCode(b.objects.items[owner]) == cat.fp.pane and b.parentClass(owner) == cat.fp.root_frame;
                    w.base_top = w.origin_top;
                    w.base_left = w.origin_left;
                    const t = if (window) 0 else w.origin_top +% local[top];
                    const l = if (window) 0 else w.origin_left +% local[left];
                    w.origin_top = t;
                    w.origin_left = l;
                    w.abs = .{ t, l, t +% local[bottom] -% local[top], l +% local[right] -% local[left] };
                } else if (id_byte == cat.op.caption) {
                    if (w.label == .none and captionText(payload)) {
                        w.label = .caption;
                        w.span = .{ .at = rec.value, .len = rec.extent };
                    }
                } else if (id_byte == cat.op.size) {
                    w.term_count += 1;
                }
                switch (id_byte) {
                    evidence_opcode.symbol_name => w.evidence |= Evidence.foreign,
                    evidence_opcode.path => w.evidence |= Evidence.path,
                    evidence_opcode.string_table => w.evidence |= Evidence.items,
                    evidence_opcode.format_string => if (w.evidence & Evidence.numeric == 0) {
                        w.evidence |= Evidence.numeric;
                        if (graph.integerFormat(payload)) w.evidence |= Evidence.integer;
                    },
                    else => {},
                }
            },
            else => {},
        }
    }
}

fn shift(b: *Builder, root: u32, d_top: i32, d_left: i32) void {
    if (d_top == 0 and d_left == 0) return;
    for (root..b.objects.items[root].end) |r| {
        const w = &b.work.items[r];
        if (!w.bounded) continue;
        w.abs[top] +%= d_top;
        w.abs[bottom] +%= d_top;
        w.abs[left] +%= d_left;
        w.abs[right] +%= d_left;
    }
}

fn correct(b: *Builder, first: u32, end: u32) error{OutOfMemory}!void {
    const o = b.objects.items;
    const w = b.work.items;
    const label_class: u16 = if (b.kind == .diagram) cat.bd.text_label else cat.fp.text_label;
    for (first..end) |r| {
        if (classCode(o[r]) != label_class or !w[r].bounded or (b.kind == .panel and w[r].pane_member)) continue;
        const parent = o[r].parent.index() orelse continue;
        if (!w[parent].bounded) continue;
        const t = w[parent].abs[top];
        const l = w[parent].abs[left];
        w[r].abs = .{ w[r].local[top] +% t, w[r].local[left] +% l, w[r].local[bottom] +% t, w[r].local[right] +% l };
    }
    if (b.kind == .diagram) {
        for (first..end) |r| {
            if (classCode(o[r]) != cat.bd.flat_sequence or !w[r].bounded) continue;
            var c: u32 = @intCast(r + 1);
            while (c < o[r].end) : (c = o[c].end) {
                if (classCode(o[c]) != cat.bd.sequence_frame or !w[c].bounded) continue;
                shift(b, c, w[r].abs[top] +% w[c].local[top] -% w[c].abs[top], w[r].abs[left] +% w[c].local[left] -% w[c].abs[left]);
            }
        }
    }
    if (b.kind == .panel) return;
    var groups: std.AutoArrayHashMapUnmanaged(u32, std.ArrayList(u32)) = .empty;
    defer {
        for (groups.values()) |*l| l.deinit(gpa);
        groups.deinit(gpa);
    }
    for (first..end) |r| {
        if (!w[r].bounded or !w[r].pane_member or classCode(o[r]) == cat.bd.chrome) continue;
        const entry = try groups.getOrPut(gpa, @backingInt(o[r].parent));
        if (!entry.found_existing) entry.value_ptr.* = .empty;
        try entry.value_ptr.append(gpa, @intCast(r));
    }
    for (groups.keys(), groups.values()) |p, members| {
        if (!w[p].bounded) continue;
        var min_top: i32 = w[members.items[0]].local[top];
        var min_left: i32 = w[members.items[0]].local[left];
        for (members.items) |c| {
            min_top = @min(min_top, w[c].local[top]);
            min_left = @min(min_left, w[c].local[left]);
        }
        for (members.items) |c| {
            const d_top = w[p].abs[top] +% w[c].local[top] -% min_top -% w[c].abs[top];
            const d_left = w[p].abs[left] +% w[c].local[left] -% min_left -% w[c].abs[left];
            shift(b, c, d_top, d_left);
        }
    }
}

fn classRole(kind: api.HeapKind, class_code: u16) Role {
    for (cat.classes) |c| {
        if (@backingInt(c.code) == class_code and c.heap == kind) return c.role;
    }
    return .unknown;
}

fn roles(b: *Builder, first: u32, end: u32) void {
    const o = b.objects.items;
    const w = b.work.items;
    for (first..end) |r| {
        var role = classRole(b.kind, classCode(o[r]));
        if (role == .unknown and w[r].term_count >= 1) role = .terminal_cluster;
        o[r].role = role;
    }
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 0x0b or c == 0x0c;
}

fn trimmed(pool: []const u8, s: Span) Span {
    var at = s.at;
    var len = s.len;
    while (len != 0 and isSpace(pool[at])) {
        at += 1;
        len -= 1;
    }
    while (len != 0 and isSpace(pool[at + len - 1])) len -= 1;
    return .{ .at = at, .len = len };
}

fn bubbleLabels(b: *Builder, first: u32, end: u32) void {
    const o = b.objects.items;
    const w = b.work.items;
    const pool = b.doc.poolBytes();
    const label_class: u16 = if (b.kind == .diagram) cat.bd.text_label else cat.fp.text_label;
    for (first..end) |r| {
        if (o[r].role != .node or w[r].label != .none) continue;
        var c: u32 = @intCast(r + 1);
        while (c < o[r].end) : (c = o[c].end) {
            if (classCode(o[c]) != label_class or w[c].label == .none) continue;
            if (w[c].label == .short) {
                if (o[r].label.len == 0) o[r].label = .of(doc_file.packedSpan(b.packed_texts, w[c].short_text));
                break;
            }
            const t = trimmed(pool, w[c].span);
            if (t.len == 0) continue;
            o[r].label = .of(t);
            break;
        }
    }
}

pub fn compute(doc: *const Doc) error{OutOfMemory}!Result {
    const version = graph.versionWord(doc);
    var b: Builder = .{ .doc = doc, .pre86_shared_structure_space = if (version) |v| declared.pre86(v) else false };
    defer b.deinit();
    const sections = doc.get(.section);
    const heaps = doc.get(.heap);
    var spans: [2]struct { first: u32, end: u32 } = undefined;
    for ([_]api.HeapKind{ .diagram, .panel }, 0..) |kind, k| {
        const tag = if (kind == .diagram) tags.diagram else tags.panel;
        b.kind = kind;
        const kind_first: u32 = @intCast(b.objects.items.len);
        for (sections) |s| {
            if (s.tag != tag or s.body_table != .heap) continue;
            const h = s.body.at(heaps);
            const first: u32 = @intCast(b.objects.items.len);
            try walkHeap(&b, h.records.first.index(), h.records.count);
            const end: u32 = @intCast(b.objects.items.len);
            try correct(&b, first, end);
            roles(&b, first, end);
        }
        spans[k] = .{ .first = kind_first, .end = @intCast(b.objects.items.len) };
    }
    const packed_texts = try packedTexts(doc, &b.packed_values);
    errdefer {
        if (packed_texts.pool) |p| gpa.free(p);
        gpa.free(packed_texts.texts);
    }
    b.packed_texts = packed_texts.texts;
    const o = b.objects.items;
    const w = b.work.items;
    for (w) |*x| {
        const id = x.pre86_text_record orelse continue;
        if (x.label != .none) continue;
        x.span = pre86TextRecordText(doc, id);
        if (x.span.len != 0) x.label = .caption;
    }
    for (o, w) |*obj, *x| {
        if (x.label == .caption) obj.label = .of(x.span);
        if (obj.label.len == 0 and x.short_text != 0) obj.label = .of(doc_file.packedSpan(b.packed_texts, x.short_text));
        obj.flags = @bitCast(x.flags orelse 0);
        if (x.bounded) {
            obj.has_bounds = .{ .set = true };
            obj.bounds = .{ .left = x.abs[left], .top = x.abs[top], .right = x.abs[right], .bottom = x.abs[bottom] };
        }
        obj.colors = x.colors;
    }
    for ([_]api.HeapKind{ .diagram, .panel }, 0..) |kind, k| {
        b.kind = kind;
        bubbleLabels(&b, spans[k].first, spans[k].end);
    }
    var by_oid: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    defer by_oid.deinit(gpa);
    for (o, 0..) |obj, r| {
        const entry = try by_oid.getOrPut(gpa, obj.oid);
        if (!entry.found_existing) entry.value_ptr.* = @intCast(r);
    }
    const join = typeJoin(doc);
    if (join.resolvable) {
        for (o, w) |*obj, x| {
            if (x.type_desc) |idx| obj.type = join.resolve(doc, idx);
        }
    }
    for (o, w) |*obj, x| carries(doc, obj, x.evidence);
    if (join.resolvable) {
        for (o[spans[0].first..spans[0].end], w[spans[0].first..spans[0].end]) |*obj, x| {
            if (x.type_desc != null) continue;
            const dco = x.dco orelse continue;
            const target = by_oid.get(dco) orelse continue;
            if (o[target].type != .none) obj.type = o[target].type;
            if (informative(o[target])) {
                obj.carries = o[target].carries;
                obj.carries_basis = o[target].carries_basis;
            }
        }
    }
    for (o) |*obj| {
        const parent = obj.parent.index() orelse continue;
        if (informative(obj.*) or obj.role != .terminal or obj.flags.sink or obj.flags.input) continue;
        const id = w[parent].primitive orelse continue;
        const produced = primitives.producedBy(id) orelse continue;
        obj.carries = types.keyOf(produced);
        obj.carries_basis = .catalog;
    }
    for (b.refs.items) |*ref| ref.target = if (by_oid.get(ref.target_oid)) |t| .of(t) else .none;
    const objects = try b.objects.toOwnedSlice(gpa);
    errdefer gpa.free(objects);
    const references = try b.refs.toOwnedSlice(gpa);
    return .{ .objects = objects, .references = references, .pool = packed_texts.pool, .spare_len = packed_texts.spare_len, .packed_texts = packed_texts.texts };
}

const Join = struct {
    resolvable: bool = false,
    base: i64 = 0,
    top_types_first: u32 = 0,
    top_types_count: u32 = 0,
    pool: api.TypePool = undefined,

    fn resolve(j: Join, doc: *const Doc, idx: u32) api.Optional(api.Ref(.type)) {
        const ti = j.base + idx;
        if (ti < 0 or ti >= j.top_types_count) return .none;
        const pi = doc.get(.word)[j.top_types_first + @as(u32, @intCast(ti))].value;
        return if (pi < j.pool.types.count) .of(j.pool.types.first.index() + pi) else .none;
    }
};

fn typeJoin(doc: *const Doc) Join {
    const j: Join = .{};
    var dthp: ?api.HeapTypeList = null;
    var pool: ?api.TypePool = null;
    for (doc.get(.section)) |s| {
        if (s.tag == adopt.tag.dthp and dthp == null) {
            if (s.body_table != .heap_type_list) return j;
            dthp = s.body.at(doc.get(.heap_type_list));
        }
        if (s.tag == adopt.tag.vctp and pool == null) {
            if (s.body_table != .type_pool) return j;
            pool = s.body.at(doc.get(.type_pool));
        }
    }
    const d = dthp orelse return j;
    if (d.form == maps.pre86_inline_heap_types) return if (d.pool.value()) |dp| .{ .resolvable = true, .base = -1, .top_types_first = d.words.first.index(), .top_types_count = d.words.count, .pool = dp.at(doc.get(.type_pool)) } else j;
    const p = pool orelse return j;
    if (d.form != .compact or p.types.count == 0 or p.top_types.count == 0) return j;
    return .{ .resolvable = true, .base = @as(i64, d.b) - first_heap_type, .top_types_first = p.top_types.first.index(), .top_types_count = p.top_types.count, .pool = p };
}

fn pre86TextRecordText(doc: *const Doc, id: u32) Span {
    const sections = doc.get(.section);
    for (doc.get(.text_record)) |t| {
        if (t.section.at(sections).id != @as(i32, @bitCast(id))) continue;
        return if (t.runs.count == 1) .of(t.runs.first.at(doc.get(.text)).text) else .empty;
    }
    return .empty;
}
