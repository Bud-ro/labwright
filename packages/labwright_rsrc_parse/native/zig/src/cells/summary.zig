const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const store_file = @import("store.zig");
const heap = @import("heap.zig");
const Cell = store_file.Cell;
const Store = store_file.Store;
const t = lw.tables;
const today = lw.heap;
const bytes = lw.bytes;
const BdClass = lw.catalogue.BdObjectClass;
const FpClass = lw.catalogue.FpObjectClass;
const RawId = lw.catalogue.HeapAttribute;
const Opcode = lw.catalogue.HeapOpcode;
const GroupTag = lw.catalogue.HeapGroupTag;
const FontRunField = lw.catalogue.HeapFontRunField;
const SelectorRangeField = lw.catalogue.HeapSelectorRangeField;

pub const HeapKind = t.HeapKind;
pub const no_row: i32 = -1;
const id_page_mask = 0x03;
const ref_lead_mask = 0xfc;
const id_page_shift = 8;
const low_nibble = 0x0f;
const nibble_shift = 4;
const raw_id_count = 0x400;
const capture_entry_depth = 2;
const counted_head = 3;
const escaped_head = 5;
const text_len_word = 4;
const printable_share_numerator = 9;
const printable_share_denominator = 10;
const const_text_min = text_len_word + 1;
const const_text_short = 2;
const half_rect = heap.rect_len / 2;
const max_u16 = std.math.maxInt(u16);
const flag_value = 1;
const column_eval_quota = 100 * column_count;

pub const ObjectRow = struct {
    oid: u32 = 0,
    class_code: u16 = 0,
    parent: i32 = no_row,
    payload: i32 = no_row,
    bounds: i32 = no_row,
    color: i32 = no_row,
    detail: i32 = no_row,
    present: t.ObjectFields = .{},
    type_evidence: t.TypeEvidence = .{},
    term_count: u32 = 0,
    obj_flags: u32 = 0,
    type_desc_idx: u32 = 0,
    term_bounds_top: i16 = 0,
    term_bounds_left: i16 = 0,
    term_bounds_bottom: i16 = 0,
    term_bounds_right: i16 = 0,
    refs_end: u32 = 0,
    origin_top: i32 = 0,
    origin_left: i32 = 0,
    subtree_end: u32 = 0,
};

pub const BoundsRow = struct {
    top: i16 = 0,
    left: i16 = 0,
    bottom: i16 = 0,
    right: i16 = 0,
    abs_top: i32 = 0,
    abs_left: i32 = 0,
    abs_bottom: i32 = 0,
    abs_right: i32 = 0,
};

pub const ColorRow = struct {
    present: t.ObjectColorFields = .{},
    bg: u32 = 0,
    fg: u32 = 0,
    content: u32 = 0,
    chrome: u32 = 0,
};

pub const DetailRow = struct {
    present: t.ObjectDetailFields = .{},
    label_length: u32 = 0,
    label_at: u32 = 0,
    label_len: u32 = 0,
    help_text_at: u32 = 0,
    help_text_len: u32 = 0,
    display_format_at: u32 = 0,
    display_format_len: u32 = 0,
    label_mode_word: u32 = 0,
    array_index: u32 = 0,
    text_runs_first: u32 = 0,
    text_runs_count: u32 = 0,
    items_first: u32 = 0,
    items_count: u32 = 0,
    term_bmp: u32 = 0,
    con_num: u32 = 0,
};

pub const RefRow = struct { owner: u32 = 0, kind: u16 = 0, target: u32 = 0 };
pub const PairRow = struct { first: u32 = 0, second: u32 = 0 };
pub const RangeRow = struct { low: i32 = 0, high: i32 = 0, low_bound: u32 = 0, high_bound: u32 = 0, frame: u32 = 0 };
pub const OwnedRow = struct { owner: u32 = 0, first: u32 = 0, second: u32 = 0 };
pub const ConstantRow = struct { present: t.BdConstantFields = .{}, raw_at: u32 = 0, raw_len: u32 = 0, scalar: u8 = 0, text_at: u32 = 0, text_len: u32 = 0 };
pub const FramesRow = struct { present: t.BdFramesFields = .{}, d_idx: u32 = 0, default_frame: u32 = 0, ranges_first: u32 = 0, ranges_count: u32 = 0, strings_first: u32 = 0, strings_count: u32 = 0 };
pub const SignalRow = struct { present: t.BdSignalFields = .{}, wire_table_at: u32 = 0, wire_table_len: u32 = 0, last_signal_kind: u16 = 0 };
pub const PrimitiveRow = struct { present: t.BdPrimitiveFields = .{}, prim_res_id: u16 = 0 };
pub const CallRow = struct { present: t.BdForeignCallFields = .{}, library_path_at: u32 = 0, library_path_len: u32 = 0, entry_point_at: u32 = 0, entry_point_len: u32 = 0 };
pub const NumericRangeRow = struct { present: t.FpNumericRangeFields = .{}, min: f64 = 0, max: f64 = 0 };
pub const GraphRow = struct { names_first: u32 = 0, names_count: u32 = 0, colors_first: u32 = 0, colors_count: u32 = 0 };
pub const HeapRow = struct { section: u32 = 0, kind: t.HeapKind = .block_diagram, objects_first: u32 = 0, objects_count: u32 = 0 };

pub const Table = enum {
    object,
    bounds,
    color,
    detail,
    ref,
    text_run,
    item,
    selector_range,
    selector_string,
    plot_name,
    plot_color,
    constant,
    frames,
    signal,
    primitive,
    foreign_call,
    numeric_range,
    graph,
    heap,

    pub fn Row(comptime table: Table) type {
        return switch (table) {
            .object => ObjectRow,
            .bounds => BoundsRow,
            .color => ColorRow,
            .detail => DetailRow,
            .ref => RefRow,
            .text_run, .item, .selector_string => PairRow,
            .selector_range => RangeRow,
            .plot_name, .plot_color => OwnedRow,
            .constant => ConstantRow,
            .frames => FramesRow,
            .signal => SignalRow,
            .primitive => PrimitiveRow,
            .foreign_call => CallRow,
            .numeric_range => NumericRangeRow,
            .graph => GraphRow,
            .heap => HeapRow,
        };
    }
};

fn Rows(comptime table: Table) type {
    return std.MultiArrayList(table.Row());
}

const Tables = blk: {
    const tables = std.enums.values(Table);
    var names: [tables.len][:0]const u8 = undefined;
    var types: [tables.len]type = undefined;
    var attrs: [tables.len]std.builtin.Type.Struct.FieldAttributes = undefined;
    for (tables, 0..) |table, i| {
        names[i] = @tagName(table);
        types[i] = Rows(table);
        attrs[i] = .{ .default_value_ptr = &Rows(table).empty };
    }
    break :blk @Struct(.auto, null, &names, &types, &attrs);
};

const Slices = blk: {
    const tables = std.enums.values(Table);
    var names: [tables.len][:0]const u8 = undefined;
    var types: [tables.len]type = undefined;
    for (tables, 0..) |table, i| {
        names[i] = @tagName(table);
        types[i] = Rows(table).Slice;
    }
    break :blk @Struct(.auto, null, &names, &types, &@splat(.{}));
};

pub const column_count = blk: {
    var n: usize = 0;
    for (std.enums.values(Table)) |table| n += @typeInfo(table.Row()).@"struct".field_names.len;
    break :blk n;
};

pub const View = extern struct {
    rows: [std.enums.values(Table).len]usize,
    columns: [column_count]usize,
    strings: [*]const u8,
    strings_len: usize,
    blobs: [*]const u8,
    blobs_len: usize,
};

const Attribute = enum(u8) {
    none,
    type_desc_index,
    obj_flags,
    background_color,
    fg_color,
    content_color,
    cosm_color_b,
    short_text,
    format_style,
    term_bounds,
    term_bmps,
    chrome_color,
    con_num,
    const_value,
    prim_res_id,
    d_idx,
    select_default_case,
    compressed_wire_table,
    last_signal_kind,
    std_num_min,
    std_num_max,
    plot_color,
};

const attributes_of: [2][raw_id_count]Attribute = tables: {
    var shared: [raw_id_count]Attribute = @splat(.none);
    shared[RawId.background_color.raw()] = .background_color;
    shared[RawId.content_color.raw()] = .content_color;
    shared[RawId.cosm_color_b.raw()] = .cosm_color_b;
    shared[RawId.fg_color.raw()] = .fg_color;
    shared[RawId.format_style.raw()] = .format_style;
    shared[RawId.obj_flags.raw()] = .obj_flags;
    shared[RawId.short_text.raw()] = .short_text;
    shared[RawId.type_desc_index.raw()] = .type_desc_index;
    var diagram = shared;
    diagram[RawId.compressed_wire_table.raw()] = .compressed_wire_table;
    diagram[RawId.const_value.raw()] = .const_value;
    diagram[RawId.d_idx.raw()] = .d_idx;
    diagram[RawId.last_signal_kind.raw()] = .last_signal_kind;
    diagram[RawId.prim_res_id.raw()] = .prim_res_id;
    diagram[RawId.select_default_case.raw()] = .select_default_case;
    diagram[RawId.struct_color.raw()] = .chrome_color;
    diagram[RawId.term_bmps.raw()] = .term_bmps;
    diagram[RawId.term_bounds.raw()] = .term_bounds;
    var panel = shared;
    panel[RawId.border_color.raw()] = .chrome_color;
    panel[RawId.con_num.raw()] = .con_num;
    panel[RawId.plot_color.raw()] = .plot_color;
    panel[RawId.std_num_max.raw()] = .std_num_max;
    panel[RawId.std_num_min.raw()] = .std_num_min;
    break :tables .{ diagram, panel };
};

const Width = enum { u8, u16, u24, rgb, flag, f64, blob, rect, container };

fn scalarBytes(w: Width) ?u32 {
    return switch (w) {
        .flag => 0,
        .u8 => 1,
        .u16 => 2,
        .u24 => 3,
        .rgb => 4,
        else => null,
    };
}

fn signed(w: Width, value: u32) i32 {
    return switch (w) {
        .u8 => @as(i8, @bitCast(@as(u8, @truncate(value)))),
        .u16 => @as(i16, @bitCast(@as(u16, @truncate(value)))),
        .u24 => @as(i24, @bitCast(@as(u24, @truncate(value)))),
        else => @bitCast(value),
    };
}

fn nibbleWidth(high: u8) ?Width {
    return switch (high) {
        0x0, 0xe => .flag,
        0x2 => .u8,
        0x4 => .u16,
        0x6 => .u24,
        0x8 => .rgb,
        else => null,
    };
}

fn isAttributeLow(low: u8) bool {
    return low == 4 or low == 5 or low == 6;
}

fn isRectRaw(raw: u16) bool {
    return raw == RawId.term_bounds.raw() or raw == RawId.total_bounds.raw() or raw == RawId.src_rect.raw() or raw == RawId.saved_size.raw();
}

fn isFloatRaw(raw: u16) bool {
    return (raw >= RawId.scale_dmin.raw() and raw <= RawId.scale_dmultiplier.raw()) or (raw >= RawId.std_num_min.raw() and raw <= RawId.std_num_inc.raw());
}

fn hasFrames(class: u16) bool {
    return class == BdClass.case_structure.code() or class == BdClass.disable_structure.code() or class == BdClass.event_structure.code() or class == BdClass.stacked_sequence.code();
}

fn hasNumericRange(class: u16) bool {
    return class == FpClass.numeric.code() or class == FpClass.enum_ring.code();
}

fn isControlTerminal(bd: bool, class: u16) bool {
    if (bd) return class == BdClass.numeric.code() or class == BdClass.boolean.code() or class == BdClass.enum_ring.code() or class == BdClass.path.code() or class == BdClass.string.code();
    return class == FpClass.numeric.code() or class == FpClass.boolean.code() or class == FpClass.enum_ring.code() or class == FpClass.path.code() or class == FpClass.string.code();
}

const read_opcodes = [_]Opcode{ .bounds, .caption, .size, .format_string, .string_table, .description, .path, .symbol_name, .plot_name };

const opcode_read: [256]bool = table: {
    var all: [256]bool = @splat(false);
    for (read_opcodes) |op| all[op.byte()] = true;
    break :table all;
};

const CaptureKind = enum(u8) { font_runs, array_index, selector };

const Capture = struct {
    owner: i32 = no_row,
    depth: u32 = 0,
    first: u32 = 0,
    entry: i32 = no_row,
    in_pool: bool = false,
};

const Attr = struct {
    raw: u16 = 0,
    width: Width = .flag,
    int: ?u32 = null,
    float: f64 = 0,
    rect: [4]i16 = @splat(0),
    text: ?[]const u8 = null,
    flat: ?[]const u8 = null,
};

const Frame = struct { row: i32, outer: i32 };

pub const Mark = struct { rows: [std.enums.values(Table).len]usize, strings: usize, blobs: usize };

pub const DerivedObjectSummary = struct {
    gpa: Allocator,
    rows: Tables = .{},
    slices: Slices = undefined,
    strings: std.ArrayList(u8) = .empty,
    blobs: std.ArrayList(u8) = .empty,
    captures: [std.enums.values(CaptureKind).len]Capture = @splat(.{}),
    active: [std.enums.values(CaptureKind).len]CaptureKind = undefined,
    active_len: usize = 0,
    bd: bool = false,
    store: *const Store = undefined,
    fixed: [heap.rect_len]u8 = undefined,
    scalar: [@sizeOf(u32)]u8 = undefined,
    work: std.ArrayList(u32) = .empty,
    cur: i32 = no_row,
    frames: std.ArrayList(Frame) = .empty,
    began: Mark = undefined,
    kind: t.HeapKind = .block_diagram,
    section: u32 = 0,
    panes: std.AutoArrayHashMapUnmanaged(u32, std.ArrayList(u32)) = .empty,

    pub fn init(gpa: Allocator) DerivedObjectSummary {
        var d: DerivedObjectSummary = .{ .gpa = gpa };
        inline for (comptime std.enums.values(Table)) |table| d.refresh(table);
        return d;
    }

    fn refresh(d: *DerivedObjectSummary, comptime table: Table) void {
        @field(d.slices, @tagName(table)) = d.rowsOf(table).slice();
    }

    fn truncate(d: *DerivedObjectSummary, comptime table: Table, len: usize) void {
        d.rowsOf(table).shrinkRetainingCapacity(len);
        d.refresh(table);
    }

    pub fn deinit(d: *DerivedObjectSummary) void {
        inline for (comptime std.enums.values(Table)) |table| @field(d.rows, @tagName(table)).deinit(d.gpa);
        d.strings.deinit(d.gpa);
        d.blobs.deinit(d.gpa);
        d.work.deinit(d.gpa);
        d.frames.deinit(d.gpa);
        for (d.panes.values()) |*list| list.deinit(d.gpa);
        d.panes.deinit(d.gpa);
    }

    fn rowsOf(d: *DerivedObjectSummary, comptime table: Table) *Rows(table) {
        return &@field(d.rows, @tagName(table));
    }

    fn add(d: *DerivedObjectSummary, comptime table: Table) Allocator.Error!u32 {
        const rows = d.rowsOf(table);
        const slice = &@field(d.slices, @tagName(table));
        const at = rows.len;
        if (at == rows.capacity) {
            try rows.ensureUnusedCapacity(d.gpa, 1);
            rows.len = at + 1;
            d.refresh(table);
        } else {
            rows.len = at + 1;
            slice.len = at + 1;
        }
        slice.set(at, .{});
        return @intCast(at);
    }

    fn col(d: *DerivedObjectSummary, comptime table: Table, comptime field: std.meta.FieldEnum(table.Row())) []@FieldType(table.Row(), @tagName(field)) {
        return @field(d.slices, @tagName(table)).items(field);
    }

    pub fn mark(d: *const DerivedObjectSummary) Mark {
        var m: Mark = .{ .rows = undefined, .strings = d.strings.items.len, .blobs = d.blobs.items.len };
        inline for (comptime std.enums.values(Table), 0..) |table, i| m.rows[i] = @field(d.rows, @tagName(table)).len;
        return m;
    }

    pub fn rollback(d: *DerivedObjectSummary, m: Mark) void {
        inline for (comptime std.enums.values(Table), 0..) |table, i| d.truncate(table, m.rows[i]);
        d.strings.shrinkRetainingCapacity(m.strings);
        d.blobs.shrinkRetainingCapacity(m.blobs);
    }

    pub fn beginHeap(d: *DerivedObjectSummary, store: *const Store, kind: t.HeapKind, section_row: u32) void {
        d.store = store;
        d.bd = kind == .block_diagram;
        d.kind = kind;
        d.section = section_row;
        d.began = d.mark();
        d.cur = no_row;
        d.frames.clearRetainingCapacity();
    }

    pub fn discard(d: *DerivedObjectSummary) void {
        d.rollback(d.began);
        for (&d.captures) |*capture| capture.owner = no_row;
        d.active_len = 0;
        d.cur = no_row;
        d.frames.clearRetainingCapacity();
    }

    pub fn endHeap(d: *DerivedObjectSummary) Allocator.Error!void {
        for (d.active[0..d.active_len]) |active| {
            d.abandon(active);
            d.captures[@backingInt(active)].owner = no_row;
        }
        d.active_len = 0;
        const first: u32 = @intCast(d.began.rows[@backingInt(Table.object)]);
        const last: u32 = @intCast(d.rowsOf(.object).len);
        try d.correct(first, last);
        const row = try d.add(.heap);
        d.col(.heap, .section)[row] = d.section;
        d.col(.heap, .kind)[row] = d.kind;
        d.col(.heap, .objects_first)[row] = first;
        d.col(.heap, .objects_count)[row] = last - first;
    }

    pub fn heapOf(d: *DerivedObjectSummary, store: *const Store, root: Cell, kind: t.HeapKind, section_row: u32) heap.Error!void {
        d.beginHeap(store, kind, section_row);
        try heap.walk(store, root, d);
        try d.endHeap();
    }

    pub fn enter(d: *DerivedObjectSummary, first: Cell) Allocator.Error!void {
        const outer = d.cur;
        if (first.kind == .open and first.lead <= today.lead.header_last) {
            const row = try d.object(@intCast(first.a), first.b, outer);
            try d.frames.append(d.gpa, .{ .row = row, .outer = outer });
            d.cur = row;
            return;
        }
        try d.frames.append(d.gpa, .{ .row = no_row, .outer = outer });
        const group_tag: u8 = heap.HeapTag.of(first).id;
        for (d.active[0..d.active_len]) |active| {
            d.captures[@backingInt(active)].depth += 1;
            try d.openCapture(active, group_tag);
        }
        if (outer >= 0) d.startCapture(group_tag, outer);
    }

    pub inline fn leaf(d: *DerivedObjectSummary, c: Cell) Allocator.Error!void {
        if (d.cur >= 0 and (d.active_len != 0 or d.interesting(c))) try d.record(c, d.cur);
    }

    pub fn leave(d: *DerivedObjectSummary, closed: bool) Allocator.Error!void {
        const frame = d.frames.pop().?;
        d.cur = frame.outer;
        if (frame.row >= 0) {
            d.col(.object, .subtree_end)[@intCast(frame.row)] = @intCast(d.rowsOf(.object).len);
            return;
        }
        if (!closed) return;
        var i: usize = 0;
        while (i < d.active_len) {
            const active = d.active[i];
            const capture = &d.captures[@backingInt(active)];
            capture.depth -= 1;
            try d.closeCapture(active);
            if (capture.depth == 0) {
                capture.owner = no_row;
                std.mem.copyForwards(CaptureKind, d.active[i .. d.active_len - 1], d.active[i + 1 .. d.active_len]);
                d.active_len -= 1;
            } else i += 1;
        }
    }

    fn object(d: *DerivedObjectSummary, class: u16, oid: u32, cur: i32) Allocator.Error!i32 {
        const payload = try d.payloadOf(class);
        const row = try d.add(.object);
        const o = d.slices.object;
        o.items(.oid)[row] = oid;
        o.items(.class_code)[row] = class;
        o.items(.parent)[row] = cur;
        o.items(.payload)[row] = payload;
        if (cur >= 0) {
            o.items(.origin_top)[row] = o.items(.origin_top)[@intCast(cur)];
            o.items(.origin_left)[row] = o.items(.origin_left)[@intCast(cur)];
        }
        return @intCast(row);
    }

    fn payloadOf(d: *DerivedObjectSummary, class: u16) Allocator.Error!i32 {
        if (d.bd) {
            if (class == BdClass.constant.code()) return @intCast(try d.add(.constant));
            if (hasFrames(class)) return @intCast(try d.add(.frames));
            if (class == BdClass.signal.code()) return @intCast(try d.add(.signal));
            if (class == BdClass.primitive.code()) return @intCast(try d.add(.primitive));
            if (class == BdClass.call_library.code()) return @intCast(try d.add(.foreign_call));
            return no_row;
        }
        if (hasNumericRange(class)) return @intCast(try d.add(.numeric_range));
        if (class == FpClass.graph.code()) return @intCast(try d.add(.graph));
        return no_row;
    }

    fn startCapture(d: *DerivedObjectSummary, group_tag: u8, cur: i32) void {
        const class = d.col(.object, .class_code)[@intCast(cur)];
        var in_pool = false;
        const chosen: CaptureKind = if (group_tag == GroupTag.font_run_list.byte())
            .font_runs
        else if (d.bd and class == BdClass.case_structure.code() and (group_tag == GroupTag.selector_range_list.byte() or
            group_tag == GroupTag.selector_range_list_alt.byte() or group_tag == GroupTag.selector_string_pool.byte()))
        selector: {
            in_pool = group_tag == GroupTag.selector_string_pool.byte();
            break :selector .selector;
        } else if (d.bd and group_tag == GroupTag.array_index.byte() and class == BdClass.array.code())
            .array_index
        else
            return;
        const capture = &d.captures[@backingInt(chosen)];
        if (capture.owner >= 0) return;
        const first: usize = switch (chosen) {
            .font_runs => d.rowsOf(.text_run).len,
            .array_index => d.rowsOf(.selector_range).len,
            .selector => if (in_pool) d.rowsOf(.selector_string).len else d.rowsOf(.selector_range).len,
        };
        capture.* = .{ .owner = cur, .depth = 1, .entry = no_row, .in_pool = in_pool, .first = @intCast(first) };
        d.active[d.active_len] = chosen;
        d.active_len += 1;
    }

    fn openCapture(d: *DerivedObjectSummary, kind: CaptureKind, tag: u8) Allocator.Error!void {
        const capture = &d.captures[@backingInt(kind)];
        if (capture.depth != capture_entry_depth or kind == .array_index or capture.in_pool or tag != GroupTag.entry.byte()) return;
        capture.entry = @intCast(if (kind == .font_runs) try d.add(.text_run) else try d.add(.selector_range));
    }

    fn abandon(d: *DerivedObjectSummary, kind: CaptureKind) void {
        const capture = &d.captures[@backingInt(kind)];
        switch (kind) {
            .font_runs => d.truncate(.text_run, capture.first),
            .selector => if (capture.in_pool) d.truncate(.selector_string, capture.first) else d.truncate(.selector_range, capture.first),
            .array_index => {},
        }
    }

    fn closeCapture(d: *DerivedObjectSummary, kind: CaptureKind) Allocator.Error!void {
        const capture = &d.captures[@backingInt(kind)];
        if (capture.depth == 1) capture.entry = no_row;
        if (capture.depth != 0) return;
        const owner: usize = @intCast(capture.owner);
        switch (kind) {
            .font_runs => {
                const len: u32 = @intCast(d.rowsOf(.text_run).len);
                const detail = d.col(.object, .detail)[owner];
                if (len == capture.first or (detail >= 0 and d.col(.detail, .text_runs_count)[@intCast(detail)] != 0)) return d.abandon(kind);
                const at = try d.detailRow(owner);
                d.col(.detail, .text_runs_first)[at] = capture.first;
                d.col(.detail, .text_runs_count)[at] = len - capture.first;
            },
            .selector => {
                const payload: usize = @intCast(d.col(.object, .payload)[owner]);
                if (capture.in_pool) {
                    if (d.col(.frames, .strings_count)[payload] != 0) return d.abandon(kind);
                    d.col(.frames, .strings_first)[payload] = capture.first;
                    d.col(.frames, .strings_count)[payload] = @as(u32, @intCast(d.rowsOf(.selector_string).len)) - capture.first;
                } else {
                    if (d.col(.frames, .ranges_count)[payload] != 0) return d.abandon(kind);
                    d.col(.frames, .ranges_first)[payload] = capture.first;
                    d.col(.frames, .ranges_count)[payload] = @as(u32, @intCast(d.rowsOf(.selector_range).len)) - capture.first;
                }
            },
            .array_index => {},
        }
    }

    fn detailRow(d: *DerivedObjectSummary, row: usize) Allocator.Error!u32 {
        const known = d.col(.object, .detail)[row];
        if (known >= 0) return @intCast(known);
        const at = try d.add(.detail);
        d.col(.object, .detail)[row] = @intCast(at);
        return at;
    }

    fn colorRow(d: *DerivedObjectSummary, row: usize) Allocator.Error!u32 {
        const known = d.col(.object, .color)[row];
        if (known >= 0) return @intCast(known);
        const at = try d.add(.color);
        d.col(.object, .color)[row] = @intCast(at);
        return at;
    }

    fn detailFields(d: *DerivedObjectSummary, row: usize) t.ObjectDetailFields {
        const at = d.col(.object, .detail)[row];
        return if (at >= 0) d.col(.detail, .present)[@intCast(at)] else .{};
    }

    fn putBytes(d: *DerivedObjectSummary, text: []const u8) Allocator.Error!u32 {
        const at: u32 = @intCast(d.strings.items.len);
        try d.strings.appendSlice(d.gpa, text);
        return at;
    }

    fn payloadBytes(d: *DerivedObjectSummary, c: Cell) ?[]const u8 {
        return switch (c.kind) {
            .rect, .real => {
                std.mem.writeInt(u32, d.fixed[0..half_rect], c.a, .big);
                std.mem.writeInt(u32, d.fixed[half_rect..], c.b, .big);
                return &d.fixed;
            },
            .counted, .string => d.store.bytesOf(c),
            else => null,
        };
    }

    inline fn interesting(d: *const DerivedObjectSummary, c: Cell) bool {
        const id = heap.HeapTag.of(c).id;
        if (c.lead == @backingInt(heap.Lead.counted)) return opcode_read[id];
        if (c.lead & ref_lead_mask == @backingInt(heap.Lead.ref)) return true;
        return attributes_of[@intFromBool(!d.bd)][@as(u16, c.lead & id_page_mask) << id_page_shift | id] != .none;
    }

    fn record(d: *DerivedObjectSummary, c: Cell, cur: i32) Allocator.Error!void {
        const lead = c.lead;
        const id = heap.HeapTag.of(c).id;
        for (d.active[0..d.active_len]) |active| {
            if (d.captures[@backingInt(active)].owner == cur and try d.captured(active, c)) return;
        }
        if (lead == @backingInt(heap.Lead.counted)) {
            if (d.payloadBytes(c)) |bytes_| try d.opcode(c, bytes_, @intCast(cur));
            return;
        }
        if (lead & ref_lead_mask == @backingInt(heap.Lead.ref)) {
            if (c.kind != .ref) return;
            const at = try d.add(.ref);
            d.col(.ref, .owner)[at] = @intCast(cur);
            d.col(.ref, .kind)[at] = @as(u16, lead & id_page_mask) << id_page_shift | id;
            d.col(.ref, .target)[at] = c.a;
            d.col(.object, .refs_end)[@intCast(cur)] += 1;
            return;
        }
        const which = attributes_of[@intFromBool(!d.bd)][@as(u16, lead & id_page_mask) << id_page_shift | id];
        if (which == .none) return;
        const attr = d.decodeAttr(c) orelse return;
        try d.attribute(@intCast(cur), which, attr);
    }

    fn decodeAttr(d: *DerivedObjectSummary, c: Cell) ?Attr {
        const lead = c.lead;
        const raw = @as(u16, lead & id_page_mask) << id_page_shift | heap.HeapTag.of(c).id;
        const wide = lead == @backingInt(heap.Lead.counted_wide);
        if (wide or lead == @backingInt(heap.Lead.counted_plain)) if (d.payloadBytes(c)) |p| {
            const escaped = wide and (heap.HeapTag.of(c).alternate or p.len >= heap.escaped_len);
            if (wide and !escaped and raw == RawId.prop_item_name.raw()) return .{ .raw = raw, .width = .blob, .text = p, .flat = p };
            if (!escaped and p.len == heap.rect_len) {
                if (isRectRaw(raw)) {
                    var rect: [4]i16 = undefined;
                    for (&rect, 0..) |*edge, i| edge.* = @bitCast(std.mem.readInt(u16, p[2 * i ..][0..2], .big));
                    return .{ .raw = raw, .width = .rect, .rect = rect };
                }
                if (isFloatRaw(raw)) return .{ .raw = raw, .width = .f64, .float = @bitCast(std.mem.readInt(u64, p[0..heap.rect_len], .big)), .flat = p };
            }
            if (wide and escaped and p.len >= text_len_word) {
                const text_len = std.mem.readInt(u32, p[0..text_len_word], .big);
                const end = if (text_len <= p.len - text_len_word) text_len_word + text_len else p.len;
                const text = p[text_len_word..end];
                if (text.len != 0 and bytes.countPrintable(text) * printable_share_denominator >= text.len * printable_share_numerator) {
                    return .{ .raw = raw, .width = .blob, .text = text, .flat = p };
                }
            }
            if (wide and !escaped and raw == RawId.const_value.raw() and p.len != heap.rect_len and p.len >= const_text_min) {
                const text_len = std.mem.readInt(u32, p[0..text_len_word], .big);
                if (text_len >= 1 and text_len <= p.len - text_len_word) {
                    const slack = p.len - text_len_word - text_len;
                    const text = p[text_len_word..][0..text_len];
                    if (!(text_len <= const_text_short and slack >= heap.rect_len) and bytes.allPrintable(text)) {
                        return .{ .raw = raw, .width = .blob, .text = text, .flat = p };
                    }
                }
            }
            return .{ .raw = raw, .width = .container, .int = if (p.len > 0) p[0] else 0, .flat = p };
        };
        if (c.kind != .scalar) return null;
        if (!isAttributeLow(lead & low_nibble)) return null;
        const high = lead >> nibble_shift;
        const width = nibbleWidth(high) orelse return null;
        const value: u32 = switch (high) {
            0x0 => 0,
            0xe => flag_value,
            else => c.a,
        };
        const n = scalarBytes(width).?;
        std.mem.writeInt(u32, &d.scalar, value, .big);
        return .{ .raw = raw, .width = width, .int = value, .flat = if (n == 0) null else d.scalar[d.scalar.len - n ..] };
    }

    fn rgb(attr: Attr) ?u32 {
        const value = attr.int orelse return null;
        if (scalarBytes(attr.width) == null) return null;
        const color = value & today.transparent.rgb_mask;
        if (value == today.transparent.word or (color == 0 and value >> today.transparent.flag_shift == today.transparent.flag)) return null;
        return color;
    }

    fn selectorString(d: *DerivedObjectSummary, at: u32, len: u32) Allocator.Error!void {
        const row = try d.add(.selector_string);
        d.col(.selector_string, .first)[row] = at;
        d.col(.selector_string, .second)[row] = len;
    }

    fn captured(d: *DerivedObjectSummary, kind: CaptureKind, c: Cell) Allocator.Error!bool {
        const capture = &d.captures[@backingInt(kind)];
        const in_pool = kind == .selector and capture.in_pool;
        const pool_record = in_pool and c.lead == @backingInt(heap.Lead.counted);
        const attr: ?Attr = if (pool_record) null else d.decodeAttr(c);
        const value: ?u32 = if (attr) |a| a.int else null;
        if (in_pool) {
            if (pool_record) {
                const p = d.payloadBytes(c) orelse return false;
                const escaped = heap.HeapTag.of(c).alternate or p.len >= heap.escaped_len;
                if (!escaped) {
                    try d.selectorString(try d.putBytes(p), @intCast(p.len));
                    return true;
                }
                if (counted_head + heap.escaped_len > escaped_head + p.len) return false;
                const at: u32 = @intCast(d.strings.items.len);
                var len_bytes: [2]u8 = undefined;
                std.mem.writeInt(u16, &len_bytes, @intCast(p.len), .big);
                _ = try d.putBytes(&len_bytes);
                _ = try d.putBytes(p[0 .. heap.escaped_len - len_bytes.len]);
                try d.selectorString(at, heap.escaped_len);
                return true;
            }
            if (value == null) return false;
            const flat = attr.?.flat orelse &[_]u8{};
            const n = scalarBytes(attr.?.width) orelse 0;
            var text = flat[0..@min(n, flat.len)];
            while (text.len != 0 and text[0] == 0) text = text[1..];
            try d.selectorString(try d.putBytes(text), @intCast(text.len));
            return true;
        }
        const number = value orelse return false;
        if (kind != .array_index and capture.entry < 0) return false;
        const raw = attr.?.raw;
        switch (kind) {
            .array_index => {
                if (raw != RawId.array_elem_value.raw()) return false;
                const at = try d.detailRow(@intCast(capture.owner));
                d.col(.detail, .array_index)[at] = number;
                d.col(.detail, .present)[at].array_index = true;
            },
            .font_runs => {
                const entry: usize = @intCast(capture.entry);
                if (raw == FontRunField.start.raw()) {
                    d.col(.text_run, .first)[entry] = number;
                } else if (raw == FontRunField.font_id.raw()) {
                    d.col(.text_run, .second)[entry] = number;
                } else return false;
            },
            .selector => {
                const entry: usize = @intCast(capture.entry);
                const w = attr.?.width;
                if (raw == SelectorRangeField.low.raw()) {
                    d.col(.selector_range, .low)[entry] = signed(w, number);
                } else if (raw == SelectorRangeField.high.raw()) {
                    d.col(.selector_range, .high)[entry] = signed(w, number);
                } else if (raw == SelectorRangeField.low_bound.raw()) {
                    d.col(.selector_range, .low_bound)[entry] = number;
                } else if (raw == SelectorRangeField.high_bound.raw()) {
                    d.col(.selector_range, .high_bound)[entry] = number;
                } else if (raw == SelectorRangeField.frame.raw()) {
                    d.col(.selector_range, .frame)[entry] = number;
                } else return false;
            },
        }
        return true;
    }

    fn recordLength(c: Cell, len: usize) u32 {
        const escaped = heap.HeapTag.of(c).alternate or len >= heap.escaped_len;
        const head: usize = if (escaped) escaped_head else counted_head;
        return @intCast(head + len);
    }

    fn opcode(d: *DerivedObjectSummary, c: Cell, p: []const u8, row: usize) Allocator.Error!void {
        const gpa = d.gpa;
        const o = d.slices.object;
        const class = o.items(.class_code)[row];
        const evidence = &o.items(.type_evidence)[row];
        switch (@as(Opcode, @fromBackingInt(@intCast(heap.HeapTag.of(c).id)))) {
            .bounds => if (o.items(.bounds)[row] < 0 and p.len == heap.rect_len) {
                var edge: [4]i16 = undefined;
                for (&edge, 0..) |*e, i| e.* = @bitCast(std.mem.readInt(u16, p[2 * i ..][0..2], .big));
                const at = try d.add(.bounds);
                o.items(.bounds)[row] = @intCast(at);
                const top = o.items(.origin_top)[row] +% edge[0];
                const left = o.items(.origin_left)[row] +% edge[1];
                o.items(.origin_top)[row] = top;
                o.items(.origin_left)[row] = left;
                d.slices.bounds.set(at, .{
                    .top = edge[0],
                    .left = edge[1],
                    .bottom = edge[2],
                    .right = edge[3],
                    .abs_top = top,
                    .abs_left = left,
                    .abs_bottom = top +% edge[2] -% edge[0],
                    .abs_right = left +% edge[3] -% edge[1],
                });
            },
            .caption => if (!d.detailFields(row).label) {
                const text = try today.textInto(&d.strings, gpa, p) orelse return;
                const at = try d.detailRow(row);
                d.col(.detail, .label_at)[at] = text.at;
                d.col(.detail, .label_len)[at] = text.len;
                d.col(.detail, .label_length)[at] = recordLength(c, p.len);
                d.col(.detail, .present)[at].label = true;
                d.col(.detail, .present)[at].label_record = true;
            },
            .size => o.items(.term_count)[row] += 1,
            .format_string => if (!evidence.numeric) {
                const found = today.formatEvidence(p);
                evidence.numeric = true;
                evidence.integer_format = evidence.integer_format or found.integer_format;
            },
            .string_table => {
                evidence.enum_ring = true;
                const detail = o.items(.detail)[row];
                if (detail < 0 or d.col(.detail, .items_count)[@intCast(detail)] == 0) try d.items(row, p);
            },
            .description => if (!d.detailFields(row).help_text) {
                const text = try today.descriptionInto(&d.strings, gpa, p) orelse return;
                const at = try d.detailRow(row);
                d.col(.detail, .help_text_at)[at] = text.at;
                d.col(.detail, .help_text_len)[at] = text.len;
                d.col(.detail, .present)[at].help_text = true;
            },
            .path => {
                evidence.path = true;
                if (!d.bd or class != BdClass.call_library.code()) return;
                const at: usize = @intCast(o.items(.payload)[row]);
                if (d.col(.foreign_call, .present)[at].library_path) return;
                const text = try today.pathInto(&d.strings, gpa, p) orelse return;
                d.col(.foreign_call, .library_path_at)[at] = text.at;
                d.col(.foreign_call, .library_path_len)[at] = text.len;
                d.col(.foreign_call, .present)[at].library_path = true;
            },
            .symbol_name => {
                evidence.cln_node = true;
                if (!d.bd or class != BdClass.call_library.code()) return;
                const at: usize = @intCast(o.items(.payload)[row]);
                if (d.col(.foreign_call, .present)[at].entry_point) return;
                const text = try today.textInto(&d.strings, gpa, p) orelse return;
                d.col(.foreign_call, .entry_point_at)[at] = text.at;
                d.col(.foreign_call, .entry_point_len)[at] = text.len;
                d.col(.foreign_call, .present)[at].entry_point = true;
            },
            .plot_name => {
                if (d.bd or class != FpClass.graph.code()) return;
                const text = try today.textInto(&d.strings, gpa, p) orelse return;
                const graph: u32 = @intCast(o.items(.payload)[row]);
                const at = try d.add(.plot_name);
                d.slices.plot_name.set(at, .{ .owner = graph, .first = text.at, .second = text.len });
                d.col(.graph, .names_count)[graph] += 1;
            },
            else => {},
        }
    }

    fn items(d: *DerivedObjectSummary, row: usize, table: []const u8) Allocator.Error!void {
        const first_item = d.rowsOf(.item).len;
        const first_byte = d.strings.items.len;
        var i: usize = 0;
        while (i < table.len) {
            const len: usize = table[i];
            i += 1;
            if (len == 0) continue;
            if (i + len > table.len or !bytes.allPrintable(table[i..][0..len])) {
                d.truncate(.item, first_item);
                d.strings.shrinkRetainingCapacity(first_byte);
                return;
            }
            const at = try d.add(.item);
            const put = try d.putBytes(table[i..][0..len]);
            d.slices.item.set(at, .{ .first = put, .second = @intCast(len) });
            i += len;
        }
        if (d.rowsOf(.item).len == first_item) return;
        const at = try d.detailRow(row);
        d.col(.detail, .items_first)[at] = @intCast(first_item);
        d.col(.detail, .items_count)[at] = @intCast(d.rowsOf(.item).len - first_item);
    }

    fn blob(d: *DerivedObjectSummary, flat: []const u8) Allocator.Error!u32 {
        const at: u32 = @intCast(d.blobs.items.len);
        try d.blobs.appendSlice(d.gpa, flat);
        return at;
    }

    fn attribute(d: *DerivedObjectSummary, row: usize, which: Attribute, attr: Attr) Allocator.Error!void {
        const o = d.slices.object;
        const class = o.items(.class_code)[row];
        const payload_row = o.items(.payload)[row];
        const present = &o.items(.present)[row];
        switch (which) {
            .none => {},
            .type_desc_index => if (attr.int) |value| if (!present.type_desc_idx) {
                present.type_desc_idx = true;
                o.items(.type_desc_idx)[row] = value;
            },
            .obj_flags => if (attr.int) |value| if (!present.obj_flags) {
                present.obj_flags = true;
                o.items(.obj_flags)[row] = value;
            },
            .background_color, .fg_color, .content_color, .chrome_color => {
                const value = rgb(attr) orelse return;
                const known = o.items(.color)[row];
                const fields: t.ObjectColorFields = if (known >= 0) d.col(.color, .present)[@intCast(known)] else .{};
                const set = switch (which) {
                    .background_color => fields.bg_rgb,
                    .fg_color => fields.fg_rgb,
                    .content_color => fields.content_rgb,
                    else => fields.chrome_rgb,
                };
                if (set) return;
                const at = try d.colorRow(row);
                const flags = &d.col(.color, .present)[at];
                switch (which) {
                    .background_color => {
                        flags.bg_rgb = true;
                        d.col(.color, .bg)[at] = value;
                    },
                    .fg_color => {
                        flags.fg_rgb = true;
                        d.col(.color, .fg)[at] = value;
                    },
                    .content_color => {
                        flags.content_rgb = true;
                        d.col(.color, .content)[at] = value;
                    },
                    else => {
                        flags.chrome_rgb = true;
                        d.col(.color, .chrome)[at] = value;
                    },
                }
            },
            .cosm_color_b => {
                const value = attr.int orelse return;
                if (class != if (d.bd) BdClass.text_label.code() else FpClass.text_label.code()) return;
                if (d.detailFields(row).label_mode_word) return;
                const at = try d.detailRow(row);
                d.col(.detail, .present)[at].label_mode_word = true;
                d.col(.detail, .label_mode_word)[at] = value;
            },
            .short_text => {
                const flat = attr.flat orelse return;
                if (attr.int == null or scalarBytes(attr.width) == null) return;
                if (!bytes.allPrintable(flat) or d.detailFields(row).label) return;
                const at = try d.detailRow(row);
                const put = try d.putBytes(flat);
                d.col(.detail, .present)[at].label = true;
                d.col(.detail, .label_at)[at] = put;
                d.col(.detail, .label_len)[at] = @intCast(flat.len);
            },
            .format_style => {
                const flat = attr.flat orelse return;
                if (flat.len == 0 or flat[0] != today.format_marker or !bytes.allPrintable(flat)) return;
                if (d.detailFields(row).display_format) return;
                const at = try d.detailRow(row);
                const put = try d.putBytes(flat);
                d.col(.detail, .present)[at].display_format = true;
                d.col(.detail, .display_format_at)[at] = put;
                d.col(.detail, .display_format_len)[at] = @intCast(flat.len);
            },
            .term_bounds => if (attr.width == .rect and !present.term_bounds) {
                present.term_bounds = true;
                o.items(.term_bounds_top)[row] = attr.rect[0];
                o.items(.term_bounds_left)[row] = attr.rect[1];
                o.items(.term_bounds_bottom)[row] = attr.rect[2];
                o.items(.term_bounds_right)[row] = attr.rect[3];
            },
            .term_bmps => {
                const value = attr.int orelse return;
                if (d.detailFields(row).term_bmp) return;
                const at = try d.detailRow(row);
                d.col(.detail, .present)[at].term_bmp = true;
                d.col(.detail, .term_bmp)[at] = value;
            },
            .con_num => {
                const value = attr.int orelse return;
                if (class != FpClass.dco.code() or d.detailFields(row).con_num) return;
                const at = try d.detailRow(row);
                d.col(.detail, .present)[at].con_num = true;
                d.col(.detail, .con_num)[at] = value;
            },
            .const_value => {
                if (class != BdClass.constant.code()) return;
                const at: usize = @intCast(payload_row);
                const fields = &d.col(.constant, .present)[at];
                if (attr.text) |text| if (bytes.countPrintable(text) != 0 and !fields.text) {
                    fields.text = true;
                    const put = try today.printableInto(&d.strings, d.gpa, text);
                    d.col(.constant, .text_at)[at] = put.at;
                    d.col(.constant, .text_len)[at] = put.len;
                };
                if (fields.raw) return;
                d.col(.constant, .scalar)[at] = @intFromBool(scalarBytes(attr.width) != null);
                const flat = attr.flat orelse return;
                d.col(.constant, .raw_at)[at] = try d.blob(flat);
                d.col(.constant, .raw_len)[at] = @intCast(flat.len);
                d.col(.constant, .present)[at].raw = true;
            },
            .prim_res_id => {
                const value = attr.int orelse return;
                if (class != BdClass.primitive.code() or attr.width != .u16) return;
                const at: usize = @intCast(payload_row);
                if (d.col(.primitive, .present)[at].prim_res_id) return;
                d.col(.primitive, .present)[at].prim_res_id = true;
                d.col(.primitive, .prim_res_id)[at] = @intCast(value);
            },
            .d_idx => {
                const value = attr.int orelse return;
                if (!hasFrames(class)) return;
                const at: usize = @intCast(payload_row);
                if (d.col(.frames, .present)[at].d_idx) return;
                d.col(.frames, .present)[at].d_idx = true;
                d.col(.frames, .d_idx)[at] = value;
            },
            .select_default_case => {
                const value = attr.int orelse return;
                if (class != BdClass.case_structure.code() or value == today.no_default_frame) return;
                const at: usize = @intCast(payload_row);
                if (d.col(.frames, .present)[at].default_frame) return;
                d.col(.frames, .present)[at].default_frame = true;
                d.col(.frames, .default_frame)[at] = value;
            },
            .compressed_wire_table => {
                const flat = attr.flat orelse return;
                if (class != BdClass.signal.code()) return;
                const at: usize = @intCast(payload_row);
                if (d.col(.signal, .present)[at].wire_table) return;
                d.col(.signal, .present)[at].wire_table = true;
                d.col(.signal, .wire_table_at)[at] = try d.blob(flat);
                d.col(.signal, .wire_table_len)[at] = @intCast(flat.len);
            },
            .last_signal_kind => {
                const value = attr.int orelse return;
                if (class != BdClass.signal.code() or value > max_u16) return;
                const at: usize = @intCast(payload_row);
                if (d.col(.signal, .present)[at].last_signal_kind) return;
                d.col(.signal, .present)[at].last_signal_kind = true;
                d.col(.signal, .last_signal_kind)[at] = @intCast(value);
            },
            .std_num_min, .std_num_max => {
                if (!hasNumericRange(class) or attr.width != .f64) return;
                const at: usize = @intCast(payload_row);
                const fields = &d.col(.numeric_range, .present)[at];
                if (which == .std_num_min) {
                    if (fields.min) return;
                    fields.min = true;
                    d.col(.numeric_range, .min)[at] = attr.float;
                } else {
                    if (fields.max) return;
                    fields.max = true;
                    d.col(.numeric_range, .max)[at] = attr.float;
                }
            },
            .plot_color => {
                const value = rgb(attr) orelse return;
                if (class != FpClass.graph.code()) return;
                const graph: u32 = @intCast(payload_row);
                const at = try d.add(.plot_color);
                d.slices.plot_color.set(at, .{ .owner = graph, .first = value });
                d.col(.graph, .colors_count)[graph] += 1;
            },
        }
    }

    fn shiftSubtree(d: *DerivedObjectSummary, root: usize, d_top: i32, d_left: i32) void {
        if (d_top == 0 and d_left == 0) return;
        const o = d.slices.object;
        const b = d.slices.bounds;
        const end = o.items(.subtree_end)[root];
        for (root..end) |row| {
            const at = o.items(.bounds)[row];
            if (at < 0) continue;
            const k: usize = @intCast(at);
            b.items(.abs_top)[k] +%= d_top;
            b.items(.abs_bottom)[k] +%= d_top;
            b.items(.abs_left)[k] +%= d_left;
            b.items(.abs_right)[k] +%= d_left;
        }
    }

    fn correct(d: *DerivedObjectSummary, first: u32, end: u32) Allocator.Error!void {
        const o = d.slices.object;
        const b = d.slices.bounds;
        const label: u16 = if (d.bd) BdClass.text_label.code() else FpClass.text_label.code();
        for (first..end) |row| {
            if (o.items(.class_code)[row] != label) continue;
            const at = o.items(.bounds)[row];
            const owner = o.items(.parent)[row];
            if (at < 0 or owner < first) continue;
            const owner_at = o.items(.bounds)[@intCast(owner)];
            if (owner_at < 0) continue;
            const k: usize = @intCast(at);
            const top = b.items(.abs_top)[@intCast(owner_at)];
            const left = b.items(.abs_left)[@intCast(owner_at)];
            b.items(.abs_top)[k] = b.items(.top)[k] +% top;
            b.items(.abs_left)[k] = b.items(.left)[k] +% left;
            b.items(.abs_bottom)[k] = b.items(.bottom)[k] +% top;
            b.items(.abs_right)[k] = b.items(.right)[k] +% left;
        }
        if (d.bd) {
            for (first..end) |row| {
                if (o.items(.class_code)[row] != BdClass.flat_sequence.code() or o.items(.bounds)[row] < 0) continue;
                const owner_at: usize = @intCast(o.items(.bounds)[row]);
                for (row + 1..o.items(.subtree_end)[row]) |child| {
                    if (o.items(.parent)[child] != row) continue;
                    const at = o.items(.bounds)[child];
                    if (o.items(.class_code)[child] != BdClass.sequence_frame.code() or at < 0) continue;
                    const k: usize = @intCast(at);
                    d.shiftSubtree(child, b.items(.abs_top)[owner_at] +% b.items(.top)[k] -% b.items(.abs_top)[k], b.items(.abs_left)[owner_at] +% b.items(.left)[k] -% b.items(.abs_left)[k]);
                }
            }
        }
        const pane: u16 = if (d.bd) BdClass.pane.code() else FpClass.pane.code();
        for (d.panes.values()) |*controls| controls.deinit(d.gpa);
        d.panes.clearRetainingCapacity();
        for (first..end) |row| {
            if (o.items(.bounds)[row] < 0 or !isControlTerminal(d.bd, o.items(.class_code)[row])) continue;
            var owner = o.items(.parent)[row];
            const found: ?u32 = while (owner >= first) : (owner = o.items(.parent)[@intCast(owner)]) {
                const class = o.items(.class_code)[@intCast(owner)];
                if (class == pane) break @intCast(owner);
                if (isControlTerminal(d.bd, class) or o.items(.bounds)[@intCast(owner)] >= 0) break null;
            } else null;
            const at = found orelse continue;
            const entry = try d.panes.getOrPut(d.gpa, at);
            if (!entry.found_existing) entry.value_ptr.* = .empty;
            try entry.value_ptr.append(d.gpa, @intCast(row));
        }
        for (d.panes.keys(), d.panes.values()) |pane_row, controls| {
            const pane_at = o.items(.bounds)[pane_row];
            if (pane_at < 0) continue;
            const p: usize = @intCast(pane_at);
            var min_top: i32 = b.items(.top)[@intCast(o.items(.bounds)[controls.items[0]])];
            var min_left: i32 = b.items(.left)[@intCast(o.items(.bounds)[controls.items[0]])];
            for (controls.items) |control| {
                const k: usize = @intCast(o.items(.bounds)[control]);
                min_top = @min(min_top, b.items(.top)[k]);
                min_left = @min(min_left, b.items(.left)[k]);
            }
            for (controls.items) |control| {
                const k: usize = @intCast(o.items(.bounds)[control]);
                const d_top = b.items(.abs_top)[p] +% b.items(.top)[k] -% min_top -% b.items(.abs_top)[k];
                const d_left = b.items(.abs_left)[p] +% b.items(.left)[k] -% min_left -% b.items(.abs_left)[k];
                d.shiftSubtree(control, d_top, d_left);
            }
        }
    }

    pub fn finish(d: *DerivedObjectSummary) Allocator.Error!void {
        const gpa = d.gpa;
        const ends = d.col(.object, .refs_end);
        var at: u32 = 0;
        for (ends) |*end| {
            const count = end.*;
            end.* = at;
            at += count;
        }
        var grouped: Rows(.ref) = .empty;
        try grouped.resize(gpa, d.rowsOf(.ref).len);
        for (0..d.rowsOf(.ref).len) |i| {
            const r = d.rowsOf(.ref).get(i);
            const slot = &ends[r.owner];
            grouped.set(slot.*, r);
            slot.* += 1;
        }
        d.rowsOf(.ref).deinit(gpa);
        d.rowsOf(.ref).* = grouped;
        d.refresh(.ref);
        try d.groupOwned(.plot_name, .names_first, .names_count);
        try d.groupOwned(.plot_color, .colors_first, .colors_count);
    }

    fn groupOwned(d: *DerivedObjectSummary, comptime table: Table, comptime first: std.meta.FieldEnum(GraphRow), comptime count: std.meta.FieldEnum(GraphRow)) Allocator.Error!void {
        const firsts = d.col(.graph, first);
        const counts = d.col(.graph, count);
        var at: u32 = 0;
        for (firsts, counts) |*start, n| {
            start.* = at;
            at += n;
        }
        var grouped: Rows(table) = .empty;
        try grouped.resize(d.gpa, d.rowsOf(table).len);
        for (0..d.rowsOf(table).len) |i| {
            const r = d.rowsOf(table).get(i);
            grouped.set(firsts[r.owner], r);
            firsts[r.owner] += 1;
        }
        for (firsts, counts) |*start, n| start.* -= n;
        d.rowsOf(table).deinit(d.gpa);
        d.rowsOf(table).* = grouped;
        d.refresh(table);
    }

    pub fn objects(d: *const DerivedObjectSummary) usize {
        return d.rows.object.len;
    }

    pub fn heaps(d: *const DerivedObjectSummary) usize {
        return d.rows.heap.len;
    }

    pub fn same(x: *DerivedObjectSummary, y: *DerivedObjectSummary) bool {
        @setEvalBranchQuota(column_eval_quota);
        if (!std.mem.eql(u8, x.strings.items, y.strings.items) or !std.mem.eql(u8, x.blobs.items, y.blobs.items)) return false;
        inline for (comptime std.enums.values(Table)) |table| {
            const a = x.rowsOf(table).slice();
            const b = y.rowsOf(table).slice();
            if (a.len != b.len) return false;
            inline for (comptime std.meta.fieldNames(table.Row())) |name| {
                const field = @field(std.meta.FieldEnum(table.Row()), name);
                if (!std.mem.eql(u8, std.mem.sliceAsBytes(a.items(field)), std.mem.sliceAsBytes(b.items(field)))) return false;
            }
        }
        return true;
    }

    pub fn view(d: *DerivedObjectSummary) View {
        @setEvalBranchQuota(column_eval_quota);
        var out: View = undefined;
        var k: usize = 0;
        inline for (comptime std.enums.values(Table), 0..) |table, i| {
            const rows = d.rowsOf(table);
            out.rows[i] = @intCast(rows.len);
            const s = rows.slice();
            inline for (comptime std.meta.fieldNames(table.Row())) |name| {
                out.columns[k] = @intFromPtr(s.items(@field(std.meta.FieldEnum(table.Row()), name)).ptr);
                k += 1;
            }
        }
        out.strings = d.strings.items.ptr;
        out.strings_len = d.strings.items.len;
        out.blobs = d.blobs.items.ptr;
        out.blobs_len = d.blobs.items.len;
        return out;
    }
};
