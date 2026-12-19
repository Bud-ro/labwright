const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const cat = @import("heap_catalogue.zig");
const declared = @import("declared.zig");
const Doc = doc_file.Doc;
const Table = rows.Table;
const Span = rows.Span;
const Shape = rows.Shape;
const Form = rows.Form;
const gpa = doc_file.gpa;
const none = rows.none;

pub const class = struct {
    pub const text_label = 0x0a;
    pub const chrome = 0x09;
    pub const control_part = 0x0b;
    pub const terminal_cluster = 0x0c;
    pub const item_list = 0x0d;
    pub const dco = 0x12;
    pub const constant = 0x13;
    pub const terminal_holder = 0x15;
    pub const panel_terminal = 0x16;
    pub const signal = 0x17;
    pub const frame = 0x1b;
    pub const wire = 0x1d;
    pub const for_loop = 0x20;
    pub const while_loop = 0x21;
    pub const loop_tunnel = 0x22;
    pub const tunnel_indexer = 0x23;
    pub const iteration = 0x24;
    pub const conditional = 0x25;
    pub const count = 0x26;
    pub const left_shift_register = 0x27;
    pub const right_shift_register = 0x28;
    pub const stacked_sequence = 0x29;
    pub const sequence_tunnel = 0x2a;
    pub const case_structure = 0x2c;
    pub const case_tunnel = 0x2d;
    pub const case_selector = 0x2e;
    pub const primitive = 0x2f;
    pub const sub_vi_call = 0x31;
    pub const variable = 0x32;
    pub const bundle = 0x34;
    pub const bundle_terminal = 0x35;
    pub const build_array = 0x3a;
    pub const concatenate_strings = 0x3e;
    pub const index_array = 0x44;
    pub const boolean = 0x4f;
    pub const numeric = 0x50;
    pub const string = 0x51;
    pub const array = 0x52;
    pub const cluster = 0x53;
    pub const refnum = 0x55;
    pub const enum_ring = 0x57;
    pub const path = 0x5b;
    pub const by_name_terminal = 0x62;
    pub const type_definition = 0x64;
    pub const connector_terminal = 0x68;
    pub const call_library = 0x6a;
    pub const compound_arithmetic = 0x6c;
    pub const root = 0x7e;
    pub const property_node = 0x8c;
    pub const format_into_string = 0x93;
    pub const io_name = 0x94;
    pub const case_selector_label = 0x95;
    pub const replace_array_subset = 0xb9;
    pub const variant = 0xc2;
    pub const polymorphic_vi_call = 0xc5;
    pub const flat_sequence = 0xca;
    pub const sequence_frame_tunnel = 0xcb;
    pub const disable_structure = 0xcd;
    pub const disable_tunnel = 0xce;
    pub const event_structure = 0xd5;
    pub const numeric_display = 0xe0;
    pub const polymorphic_selector = 0xe5;
    pub const timed_loop = 0xfb;
    pub const strict_static_vi_reference = 0x103;
    pub const class_method_call = 0x104;
    pub const xnode = 0x105;
    pub const pane = 0x11c;
    pub const sequence_frame = 0x121;
    pub const class_method_call_alt = 0x124;
    pub const math_script = 0x12a;
    pub const in_place = 0x14d;
    pub const in_place_tunnel = 0x14e;
    pub const merge_errors = 0x172;
    pub const tunnel_condition = 0x176;
    pub const attachment_arrow = 0x177;
};

pub const panel_class = struct {
    pub const dco = 0x12;
    pub const numeric = 0x50;
    pub const enum_ring = 0x57;
};

pub const attr = struct {
    pub const d_idx = 0x04d;
    pub const con_num = 0x044;
    pub const last_signal_kind = 0x09f;
    pub const prim_res_id = 0x0ea;
    pub const image_res_id = 0x08d;
    pub const term_bmps = 0x128;
    pub const term_bounds = 0x129;
    pub const wire_table = 0x1e7;
    pub const std_num_min = 0x220;
    pub const std_num_max = 0x221;
    pub const select_default_case = 0x254;
    pub const const_value = 0x26c;
    pub const td_offset = 0x127;
    pub const default_data = 0x25a;
    pub const type_desc_index = 0x13a;
    pub const format_style = 0x074;
    pub const array_element_value = 0x019;
    pub const part_role = 0x0df;
};

pub const part_role = struct {
    pub const label = 16;
};

pub const opcode = struct {
    pub const string_table = 0x2e;
    pub const symbol_name = 0xc4;
    pub const path = 0xa4;
    pub const format_string = 0x74;
};

pub const group = struct {
    pub const selector_ranges = 0x56;
    pub const selector_ranges_alt = 0x57;
    pub const selector_strings = 0x58;
    pub const array_index = 0x15;
};

pub const ref_kind = struct {
    pub const child = 0x019;
    pub const dco = 0x04f;
    pub const attached_object = 0x289;
    pub const attachment = 0x28a;
};

pub const flag = struct {
    pub const sink = 0x8000;
    pub const input = 0x4000;
    pub const indicator = 0x1;
    pub const part_gives = 0x1;
    pub const glyph_hidden = 0x800000;
    pub const tunnel_center_dot = 0x300000;
    pub const tunnel_hollow = 0x1000000;
    pub const label_hidden = 0x08;
    pub const label_no_backing = 0x800;
    pub const read_lines = 0x4000000;
    pub const convert_legacy = 0x400000;
};

pub const rect_bytes = 8;
pub const f64_bytes = 8;
pub const prim_res_bytes = 2;
pub const max_signal_kind = 0xffff;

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

pub const Facts = struct {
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

pub const Evidence = struct {
    pub const foreign = 1;
    pub const path = 2;
    pub const items = 4;
    pub const numeric = 8;
    pub const integer = 16;
};

const percent = '%';
const integer_conversions = "bdoxX";

pub fn integerFormat(bytes: []const u8) bool {
    const at = std.mem.indexOfScalar(u8, bytes, percent) orelse return false;
    for (bytes[at + 1 ..]) |b| {
        if (std.ascii.isAlphabetic(b)) return std.mem.indexOfScalar(u8, integer_conversions, b) != null;
    }
    return false;
}

pub const Range = struct { first: u32, end: u32, kind: u8 };

pub const Ctx = struct {
    doc: *const Doc,
    objects: []const rows.Object,
    references: []const rows.Reference,
    records: []const rows.Record,
    pool: []const u8,
    facts: []Facts,
    ranges: []Range,
    range_of: []u32,
    ref_start: []u32,
    ref_rows: []u32,
    by_oid: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    pre86_without_terms: bool,

    pub fn deinit(c: *Ctx) void {
        gpa.free(c.facts);
        gpa.free(c.ranges);
        gpa.free(c.range_of);
        gpa.free(c.ref_start);
        gpa.free(c.ref_rows);
        c.by_oid.deinit(gpa);
    }

    pub fn code(c: *const Ctx, r: u32) u16 {
        return c.objects[r].class_code;
    }

    pub fn isDiagram(c: *const Ctx, r: u32) bool {
        return c.objects[r].heap == @backingInt(HeapKind.diagram);
    }

    pub fn parent(c: *const Ctx, r: u32) u32 {
        return c.objects[r].parent;
    }

    pub fn children(c: *const Ctx, r: u32) Children {
        return .{ .objects = c.objects, .at = r + 1, .end = c.objects[r].end };
    }

    pub fn endType(c: *const Ctx, r: u32) u32 {
        if (r == none) return none;
        if (c.objects[r].type != none) return c.objects[r].type;
        var parts = c.children(r);
        return if (parts.next()) |part| c.objects[part].type else none;
    }

    pub fn find(c: *const Ctx, oid: u32) u32 {
        return c.by_oid.get(oid) orelse none;
    }

    pub fn findNear(c: *const Ctx, r: u32, oid: u32) u32 {
        const t = c.find(oid);
        if (t == none or c.range_of[t] != c.range_of[r]) return none;
        return t;
    }

    pub fn refs(c: *const Ctx, r: u32) []const u32 {
        return c.ref_rows[c.ref_start[r]..c.ref_start[r + 1]];
    }

    pub fn refsOf(c: *const Ctx, r: u32, kind: u32) RefIter {
        return .{ .c = c, .list = c.refs(r), .kind = kind };
    }

    pub fn firstRef(c: *const Ctx, r: u32, kind: u32) ?u32 {
        var it = c.refsOf(r, kind);
        return it.next();
    }

    pub fn hasRef(c: *const Ctx, r: u32, kind: u32, oid: u32) bool {
        var it = c.refsOf(r, kind);
        while (it.next()) |t| if (t == oid) return true;
        return false;
    }

    pub fn bounds(c: *const Ctx, r: u32) ?Rect {
        const o = c.objects[r];
        if (o.has_bounds == 0) return null;
        return .{ .left = o.bounds[0], .top = o.bounds[1], .right = o.bounds[2], .bottom = o.bounds[3] };
    }

    pub fn boundedOwner(c: *const Ctx, r: u32) u32 {
        var at = r;
        while (at != none) : (at = c.objects[at].parent) {
            if (c.objects[at].has_bounds != 0) return at;
        }
        return none;
    }

    pub fn boundedOwnerBounds(c: *const Ctx, r: u32) ?Rect {
        if (r == none) return null;
        const at = c.boundedOwner(r);
        return if (at == none) null else c.bounds(at);
    }

    pub fn shownLabel(c: *const Ctx, r: u32) ?u32 {
        var it = c.children(r);
        while (it.next()) |k| {
            if (c.code(k) != class.text_label) continue;
            if (c.trimmedLabel(k).len == 0) continue;
            return if (c.objects[k].flags & flag.label_hidden != 0) null else k;
        }
        return null;
    }

    pub fn body(c: *const Ctx, r: u32) ?Rect {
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
            if (c.objects[k].role == @backingInt(cat.Role.decoration) and kb.right == b.right and kb.bottom == b.bottom and frame == null) frame = kb;
        }
        const v = (if (c.objects[r].role == @backingInt(cat.Role.structure)) null else frame) orelse u orelse return b;
        const clipped: Rect = .{ .left = @max(v.left, b.left), .top = @max(v.top, b.top), .right = @min(v.right, b.right), .bottom = @min(v.bottom, b.bottom) };
        return if (clipped.positive()) clipped else b;
    }

    pub fn recordBytes(c: *const Ctx, row: u32) []const u8 {
        const rec = c.records[row];
        return c.pool[rec.value..][0..rec.extent];
    }

    pub fn labelText(c: *const Ctx, r: u32) []const u8 {
        const s = c.objects[r].label;
        return c.pool[s.at..][0..s.len];
    }

    pub fn trimmedLabelSpan(c: *const Ctx, r: u32) Span {
        return trimmedSpan(c, c.objects[r].label);
    }

    pub fn trimmedLabel(c: *const Ctx, r: u32) []const u8 {
        return std.mem.trim(u8, c.labelText(r), &std.ascii.whitespace);
    }
};

pub fn trimmedSpan(c: *const Ctx, s: Span) Span {
    var at = s.at;
    var len = s.len;
    while (len != 0 and std.ascii.isWhitespace(c.pool[at])) {
        at += 1;
        len -= 1;
    }
    while (len != 0 and std.ascii.isWhitespace(c.pool[at + len - 1])) len -= 1;
    return .{ .at = at, .len = len };
}

pub const HeapKind = enum(u8) { diagram, panel };

pub const Children = struct {
    objects: []const rows.Object,
    at: u32,
    end: u32,

    pub fn next(it: *Children) ?u32 {
        if (it.at >= it.end) return null;
        const r = it.at;
        it.at = it.objects[r].end;
        return r;
    }
};

pub const RefIter = struct {
    c: *const Ctx,
    list: []const u32,
    kind: u32,
    i: usize = 0,

    pub fn next(it: *RefIter) ?u32 {
        while (it.i < it.list.len) {
            const ref = it.c.references[it.list[it.i]];
            it.i += 1;
            if (ref.record_id == it.kind) return ref.target_oid;
        }
        return null;
    }
};

const tags = struct {
    const diagram = rows.fourcc("BDHb");
    const panel = rows.fourcc("FPHb");
    const vers = rows.fourcc("vers");
};

fn numberValue(rec: rows.Record) u32 {
    const form: Form = @bitCast(rec.flags);
    return if (form.flag_set) 1 else rec.value;
}

fn intValue(c: *const Ctx, row: u32) ?u32 {
    const rec = c.records[row];
    return if (rec.shape == @backingInt(Shape.number)) numberValue(rec) else null;
}

fn rectOf(bytes: []const u8) Rect {
    const t = std.mem.readInt(i16, bytes[0..2], .big);
    const l = std.mem.readInt(i16, bytes[2..4], .big);
    const b = std.mem.readInt(i16, bytes[4..6], .big);
    const r = std.mem.readInt(i16, bytes[6..8], .big);
    return .{ .left = l, .top = t, .right = r, .bottom = b };
}

const Scope = struct { end: u32, object: u32, capture: bool, array_index: bool = false };

fn scanHeap(c: *Ctx, kind: HeapKind, first_record: u32, count: u32, next_object: *u32, scopes: *std.ArrayList(Scope)) error{OutOfMemory}!void {
    scopes.clearRetainingCapacity();
    var capture_owner: u32 = none;
    var index_owner: u32 = none;
    const last = first_record + count;
    var i = first_record;
    while (i <= last) : (i += 1) {
        while (scopes.items.len != 0 and scopes.items[scopes.items.len - 1].end <= i) {
            const s = scopes.pop().?;
            if (s.capture) capture_owner = none;
            if (s.array_index) index_owner = none;
        }
        if (i == last) break;
        const rec = c.records[i];
        const form: Form = @bitCast(rec.flags);
        var owner: u32 = none;
        var k = scopes.items.len;
        while (k > 0) {
            k -= 1;
            if (scopes.items[k].object != none) {
                owner = scopes.items[k].object;
                break;
            }
        }
        switch (@as(Shape, @fromBackingInt(rec.shape))) {
            .object => {
                const row = next_object.*;
                next_object.* += 1;
                try scopes.append(gpa, .{ .end = rec.end, .object = row, .capture = false });
            },
            .list => {
                var opens_capture = false;
                const id_byte: u8 = @truncate(rec.id);
                if (owner != none and capture_owner == none and kind == .diagram and c.objects[owner].class_code == class.case_structure) {
                    const f = &c.facts[owner];
                    if (id_byte == group.selector_ranges or id_byte == group.selector_ranges_alt) {
                        if (f.selector_ranges == none) f.selector_ranges = i;
                        opens_capture = true;
                    } else if (id_byte == group.selector_strings) {
                        if (f.selector_strings == none) f.selector_strings = i;
                        opens_capture = true;
                    }
                }
                if (opens_capture) capture_owner = owner;
                const opens_index = owner != none and index_owner == none and kind == .diagram and id_byte == group.array_index and c.objects[owner].class_code == class.array;
                if (opens_index) index_owner = owner;
                try scopes.append(gpa, .{ .end = rec.end, .object = none, .capture = opens_capture, .array_index = opens_index });
            },
            .number, .bytes => {
                if (owner == none or owner == capture_owner) continue;
                const f = &c.facts[owner];
                const code = c.objects[owner].class_code;
                if (rec.shape == @backingInt(Shape.bytes) and form.opcode) {
                    const id_byte: u8 = @truncate(rec.id);
                    switch (id_byte) {
                        opcode.symbol_name => f.evidence |= Evidence.foreign,
                        opcode.path => f.evidence |= Evidence.path,
                        opcode.string_table => f.evidence |= Evidence.items,
                        opcode.format_string => if (f.evidence & Evidence.numeric == 0) {
                            f.evidence |= Evidence.numeric;
                            if (integerFormat(c.pool[rec.value..][0..rec.extent])) f.evidence |= Evidence.integer;
                        },
                        else => {},
                    }
                    if (id_byte == opcode.string_table) {
                        if (f.string_table == none) f.string_table = i;
                    } else if (kind == .diagram and code == class.call_library) {
                        const bytes = c.pool[rec.value..][0..rec.extent];
                        if (id_byte == opcode.symbol_name and f.symbol == none and recordText(bytes)) f.symbol = i;
                        if (id_byte == opcode.path and f.library == none and recordPath(bytes)) f.library = i;
                    }
                    continue;
                }
                if (rec.id == attr.type_desc_index) f.has_type_desc = true;
                if (owner == index_owner and rec.id == attr.array_element_value) {
                    if (intValue(c, i)) |v| f.first_shown = v;
                    continue;
                }
                if (kind == .panel) {
                    if (code == panel_class.dco and (rec.id == attr.con_num or rec.id == attr.td_offset or rec.id == attr.default_data)) {
                        switch (rec.id) {
                            attr.con_num => if (f.con_num == null) {
                                f.con_num = intValue(c, i);
                            },
                            attr.td_offset => if (f.pre100_td_offset == null and rec.shape == @backingInt(Shape.number)) {
                                f.pre100_td_offset = rec.value;
                            },
                            else => if (f.default_data == none and (rec.shape == @backingInt(Shape.number) or rec.shape == @backingInt(Shape.bytes))) {
                                f.default_data = i;
                            },
                        }
                    } else if ((rec.id == attr.std_num_min or rec.id == attr.std_num_max) and (code == panel_class.numeric or code == panel_class.enum_ring)) {
                        if (rec.shape != @backingInt(Shape.bytes) or rec.extent != f64_bytes) continue;
                        const v: f64 = @bitCast(std.mem.readInt(u64, c.pool[rec.value..][0..f64_bytes], .big));
                        if (rec.id == attr.std_num_min) {
                            if (f.std_min == null) f.std_min = v;
                        } else if (f.std_max == null) f.std_max = v;
                    }
                    continue;
                }
                switch (rec.id) {
                    attr.term_bounds => {
                        if (f.term_bounds == null and rec.shape == @backingInt(Shape.bytes) and rec.extent == rect_bytes) f.term_bounds = rectOf(c.pool[rec.value..][0..rect_bytes]);
                    },
                    attr.term_bmps => {
                        if (f.term_bmp == null) f.term_bmp = intValue(c, i);
                    },
                    attr.prim_res_id => {
                        if (code == class.primitive and f.prim_res == null and rec.shape == @backingInt(Shape.number) and rec.extent == prim_res_bytes) f.prim_res = rec.value;
                    },
                    attr.image_res_id => {
                        if (code == class.xnode and f.image_id == null and rec.shape == @backingInt(Shape.number)) f.image_id = rec.value;
                    },
                    attr.d_idx => {
                        if (f.d_idx == null and isFramed(code)) f.d_idx = intValue(c, i);
                    },
                    attr.wire_table => {
                        if (code == class.signal and f.wire_table == none) f.wire_table = i;
                    },
                    attr.select_default_case => {
                        if (code == class.case_structure and f.select_default == null) f.select_default = intValue(c, i);
                    },
                    attr.last_signal_kind => {
                        if (code == class.signal and f.signal_kind == null) {
                            if (intValue(c, i)) |v| {
                                if (v <= max_signal_kind) f.signal_kind = v;
                            }
                        }
                    },
                    attr.format_style => {
                        if (code == class.numeric_display and f.format_style == 0 and rec.shape == @backingInt(Shape.number) and formatWord(rec)) f.format_style = rec.value;
                    },
                    attr.const_value => {
                        if (code == class.constant and f.const_value == none) f.const_value = i;
                    },
                    attr.td_offset => {
                        if (code == class.constant and f.pre100_td_offset == null and rec.shape == @backingInt(Shape.number)) f.pre100_td_offset = rec.value;
                    },
                    else => {},
                }
            },
            else => {},
        }
    }
}

fn formatWord(rec: rows.Record) bool {
    if (rec.extent == 0 or rec.extent > @sizeOf(u32)) return false;
    var buf: [@sizeOf(u32)]u8 = undefined;
    std.mem.writeInt(u32, &buf, rec.value, .big);
    const bytes = buf[buf.len - rec.extent ..];
    if (bytes[0] != percent) return false;
    for (bytes) |b| if (b < text_first or b >= text_end) return false;
    return true;
}

const text_tab = 0x09;
const text_lf = 0x0a;
const text_cr = 0x0d;
const text_first = 0x20;
const text_end = 0x7f;
const path_fixed = 12;
const path_count_at = 10;

pub fn recordText(bytes: []const u8) bool {
    if (bytes.len == 0) return false;
    for (bytes) |b| {
        if (b == text_cr or b == text_tab or b == text_lf) continue;
        if (b < text_first or b >= text_end) return false;
    }
    return true;
}

pub fn recordPath(bytes: []const u8) bool {
    if (bytes.len <= path_fixed or !std.mem.eql(u8, bytes[0..4], "PTH0")) return false;
    if (std.mem.readInt(u16, bytes[path_count_at..][0..2], .big) == 0) return false;
    const len = bytes[path_fixed];
    if (path_fixed + 1 + @as(usize, len) > bytes.len) return false;
    for (bytes[path_fixed + 1 ..][0..len]) |b| if (b < text_first or b >= text_end) return false;
    return true;
}

pub fn isFramed(code: u16) bool {
    return code == class.case_structure or code == class.disable_structure or code == class.event_structure or code == class.stacked_sequence;
}

pub fn versionWord(doc: *const Doc) ?u32 {
    for (doc.get(.section)) |s| {
        if (s.tag != tags.vers) continue;
        if (s.body_table != Table.version.id()) return null;
        return doc.get(.version)[s.body].version;
    }
    return null;
}

pub fn create(doc: *const Doc) error{OutOfMemory}!*Ctx {
    const c = try gpa.create(Ctx);
    errdefer gpa.destroy(c);
    c.* = try init(doc, doc.get(.object), doc.get(.reference));
    return c;
}

pub fn destroy(c: *Ctx) void {
    c.deinit();
    gpa.destroy(c);
}

pub fn init(doc: *const Doc, objects: []const rows.Object, references: []const rows.Reference) error{OutOfMemory}!Ctx {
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
    const v = versionWord(doc);
    var c: Ctx = .{
        .doc = doc,
        .objects = objects,
        .references = references,
        .records = doc.get(.record),
        .pool = doc.publishedPool(),
        .facts = facts,
        .ranges = &.{},
        .range_of = range_of,
        .ref_start = ref_start,
        .ref_rows = ref_rows,
        .pre86_without_terms = if (v) |w| declared.pre86(w) else false,
    };
    errdefer c.by_oid.deinit(gpa);
    @memset(ref_start, 0);
    for (references) |ref| {
        if (ref.owner != none) ref_start[ref.owner + 1] += 1;
    }
    for (1..n + 1) |r| ref_start[r] += ref_start[r - 1];
    {
        const fill = try gpa.alloc(u32, n);
        defer gpa.free(fill);
        @memcpy(fill, ref_start[0..n]);
        for (references, 0..) |ref, k| {
            if (ref.owner == none) continue;
            ref_rows[fill[ref.owner]] = @intCast(k);
            fill[ref.owner] += 1;
        }
    }
    try c.by_oid.ensureTotalCapacity(gpa, @intCast(n));
    for (objects, 0..) |o, r| {
        const e = c.by_oid.getOrPutAssumeCapacity(o.oid);
        if (!e.found_existing) e.value_ptr.* = @intCast(r);
    }
    var scopes: std.ArrayList(Scope) = .empty;
    defer scopes.deinit(gpa);
    var next_object: u32 = 0;
    const sections = doc.get(.section);
    const heaps = doc.get(.heap);
    for ([_]HeapKind{ .diagram, .panel }) |kind| {
        const tag = if (kind == .diagram) tags.diagram else tags.panel;
        for (sections) |s| {
            if (s.tag != tag or s.body_table != Table.heap.id()) continue;
            const h = heaps[s.body];
            const first = next_object;
            try scanHeap(&c, kind, h.records_first, h.records_count, &next_object, &scopes);
            const id: u32 = @intCast(ranges.items.len);
            try ranges.append(gpa, .{ .first = first, .end = next_object, .kind = @backingInt(kind) });
            @memset(range_of[first..next_object], id);
        }
    }
    c.ranges = try ranges.toOwnedSlice(gpa);
    return c;
}
