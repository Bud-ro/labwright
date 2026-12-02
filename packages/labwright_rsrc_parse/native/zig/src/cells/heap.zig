const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const store_file = @import("store.zig");
const emit = @import("emit.zig");
const Cell = store_file.Cell;
const Store = store_file.Store;
pub const Error = emit.Error;
const Source = emit.Source;

pub const Lead = enum(u8) {
    marker = 0x02,
    type_descriptor = 0x04,
    close_first = 0x08,
    close_pair_last = 0x09,
    close_last = 0x0b,
    open_first = 0x10,
    open_last = 0x13,
    ref = 0x14,
    counted = 0xc4,
    counted_plain = 0xc5,
    counted_wide = 0xc6,
    _,

    fn of(byte: u8) Lead {
        return @fromBackingInt(@intCast(byte));
    }

    pub fn isOpen(byte: u8) bool {
        return byte >= @backingInt(Lead.open_first) and byte <= @backingInt(Lead.open_last);
    }

    pub fn isClose(byte: u8) bool {
        return byte >= @backingInt(Lead.close_first) and byte <= @backingInt(Lead.close_last);
    }

    fn escapes(byte: u8) bool {
        return byte == @backingInt(Lead.counted) or byte == @backingInt(Lead.counted_wide);
    }
};

pub const ItemTag = enum(u8) {
    short = 0xfb,
    oid = 0xfd,
    long = 0xfe,
    _,

    fn isListTag(byte: u8) bool {
        return switch (@as(ItemTag, @fromBackingInt(@intCast(byte)))) {
            .short, .oid, .long => true,
            _ => false,
        };
    }
};

pub const ElementWidth = enum(u2) {
    one,
    two,
    four,
    eight,

    pub fn bytes(w: ElementWidth) usize {
        return @as(usize, 1) << @backingInt(w);
    }
};

pub const HeapTag = packed struct(u16) {
    id: u8,
    alternate: bool = false,
    short: bool = false,
    oid_items: bool = false,
    width: ElementWidth = .one,
    order: u1 = @intCast(@backingInt(store_file.ByteOrder.big)),
    reserved: u2 = 0,

    pub fn of(c: Cell) HeapTag {
        return @bitCast(c.tag);
    }

    pub fn raw(t: HeapTag) u16 {
        return @bitCast(t);
    }
};

pub const HeapFlags = packed struct(u8) {
    stored_length: bool = false,
    reserved: u7 = 0,

    pub fn of(c: Cell) HeapFlags {
        return @bitCast(c.lead);
    }

    pub fn raw(f: HeapFlags) u8 {
        return @bitCast(f);
    }
};

pub const length_word = 4;
pub const first_record = length_word;
pub const pair_len = 2;
pub const counted_head = 3;
pub const escaped_head = 5;
pub const escaped_len = 0xff;
pub const max_escaped = std.math.maxInt(u16);
pub const marker_id = 0xfe;
pub const marker_width = 5;
pub const wide_bit = 0x80;
pub const wide_escape = [2]u8{ 0x80, 0x00 };
pub const narrow_limit = 0x8000;
pub const ref_items = 1;
pub const open_items = 2;
pub const list_count_at = 2;
pub const list_tag_at = 3;
pub const narrow_item = 3;
pub const wide_item = 7;
pub const short_item = 2;
pub const max_nesting = 1024;
pub const unclosed = 0;
const byte_bits = 8;

pub const ValueNibble = enum(u4) {
    clear = 0x0,
    one = 0x2,
    two = 0x4,
    three = 0x6,
    four = 0x8,
    set = 0xe,
    _,

    pub fn of(lead: u8) ValueNibble {
        return @fromBackingInt(@as(u4, @truncate(lead >> nibble_bits)));
    }

    pub fn width(n: ValueNibble) ?u8 {
        return switch (n) {
            .clear, .set => 0,
            .one => 1,
            .two => 2,
            .three => 3,
            .four => 4,
            _ => null,
        };
    }
};

pub const AttributeLow = enum(u4) {
    page_zero = 0x4,
    page_one = 0x5,
    page_two = 0x6,
    _,

    pub fn of(lead: u8) AttributeLow {
        return @fromBackingInt(@as(u4, @truncate(lead)));
    }

    pub fn holds(lead: u8) bool {
        return switch (of(lead)) {
            .page_zero, .page_one, .page_two => true,
            _ => false,
        };
    }
};

const nibble_bits = 4;
const plain_high_last = 1;

fn attributeWidth(lead: u8) ?u8 {
    if (!AttributeLow.holds(lead)) return null;
    return ValueNibble.of(lead).width();
}

const Shape = enum(u8) { none, scalar, fixed, counted, counted_escapable, ref, marker, pair_or_list };

const Framing = struct { shape: Shape = .none, width: u8 = 0 };

pub const byte_values = 1 << @bitSizeOf(u8);
const framing_eval_quota = 40 * byte_values;

const framings: [byte_values]Framing = table: {
    @setEvalBranchQuota(framing_eval_quota);
    var all: [byte_values]Framing = undefined;
    for (&all, 0..) |*f, lead| {
        f.* = switch (Lead.of(lead)) {
            .counted, .counted_wide => .{ .shape = .counted_escapable },
            .counted_plain => .{ .shape = .counted },
            .ref => .{ .shape = .ref },
            .marker => .{ .shape = .marker, .width = marker_width },
            .type_descriptor, .close_first, .close_pair_last => .{ .shape = .fixed },
            else => if (lead >> nibble_bits <= plain_high_last)
                .{ .shape = .pair_or_list }
            else if (attributeWidth(lead)) |width|
                .{ .shape = .scalar, .width = width }
            else
                .{},
        };
    }
    break :table all;
};

pub inline fn widthOf(lead: u8) ?u8 {
    const f = framings[lead];
    return switch (f.shape) {
        .scalar, .marker, .fixed, .pair_or_list => f.width,
        .none, .counted, .counted_escapable, .ref => null,
    };
}

pub const Decoded = struct { cell: Cell, len: usize };

fn be16(b: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, b[at..][0..2], .big);
}

fn be32(b: []const u8, at: usize) u32 {
    return std.mem.readInt(u32, b[at..][0..4], .big);
}

fn scalar(b: []const u8, p: usize, width: u8) ?Decoded {
    if (p + pair_len + width > b.len) return null;
    var v: u64 = 0;
    for (b[p + pair_len ..][0..width]) |byte| v = v << byte_bits | byte;
    return .{ .cell = .{ .kind = .scalar, .lead = b[p], .tag = b[p + 1], .a = @truncate(v), .b = @intCast(v >> 32) }, .len = pair_len + width };
}

pub const rect_len = 8;
const word_bytes = @sizeOf(u32);
const first_counted_lead = @backingInt(Lead.counted);
const counted_pages: usize = @backingInt(Lead.counted_wide) - first_counted_lead + 1;
pub const id_page_shift = @bitSizeOf(u8);
pub const ref_lead_mask = 0xfc;
const payload_eval_quota = 100 * byte_values * counted_pages;

pub const Rect = struct {
    top: i16 = 0,
    left: i16 = 0,
    bottom: i16 = 0,
    right: i16 = 0,

    pub fn fromBytes(p: *const [rect_len]u8) Rect {
        var r: Rect = .{};
        inline for (@typeInfo(Rect).@"struct".field_names, 0..) |name, i| @field(r, name) = std.mem.readInt(i16, p[i * @sizeOf(i16) ..][0..@sizeOf(i16)], .big);
        return r;
    }
};

const payload_kinds: [counted_pages][byte_values]store_file.Kind = table: {
    @setEvalBranchQuota(payload_eval_quota);
    var all: [counted_pages][byte_values]store_file.Kind = @splat(@splat(.counted));
    for (std.enums.values(lw.catalogue.HeapOpcode)) |op| {
        all[0][op.byte()] = switch (op.shape()) {
            .rectangle => .rect,
            .string, .help_text => .string,
            else => .counted,
        };
    }
    for (std.enums.values(lw.catalogue.HeapAttribute)) |attr| {
        const page = attr.raw() >> id_page_shift;
        if (page == 0 or page >= all.len) continue;
        all[page][@as(u8, @truncate(attr.raw()))] = switch (attr.kind()) {
            .rectangle => .rect,
            .control_param => .real,
            else => .counted,
        };
    }
    break :table all;
};

pub fn payloadKind(lead: u8, id: u8) store_file.Kind {
    const page = lead -% first_counted_lead;
    return if (page < payload_kinds.len) payload_kinds[page][id] else .counted;
}

pub fn isText(payload: []const u8) bool {
    for (payload) |byte| {
        if (byte == std.ascii.control_code.del) return false;
        if (byte < ' ' and byte != '\t' and byte != '\n' and byte != '\r') return false;
    }
    return true;
}

fn counted(s: *Store, b: []const u8, p: usize, escapable: bool) Error!?Decoded {
    if (p + counted_head > b.len) return null;
    var prefix: usize = counted_head;
    var len: usize = b[p + 2];
    const escaped = escapable and len == escaped_len;
    if (escaped) {
        if (p + escaped_head > b.len) return null;
        prefix = escaped_head;
        len = be16(b, p + 3);
    }
    if (p + prefix + len > b.len) return null;
    const tag: HeapTag = .{ .id = b[p + 1], .alternate = escaped and len < escaped_len };
    const payload = b[p + prefix ..][0..len];
    const kind = payloadKind(b[p], b[p + 1]);
    const cell: Cell = switch (kind) {
        .rect, .real => if (len == rect_len)
            .{ .kind = kind, .lead = b[p], .tag = tag.raw(), .a = be32(payload, 0), .b = be32(payload, word_bytes) }
        else
            try s.data(.counted, b[p], tag.raw(), payload),
        .string => try s.data(if (isText(payload)) .string else .counted, b[p], tag.raw(), payload),
        else => try s.data(kind, b[p], tag.raw(), payload),
    };
    return .{ .cell = cell, .len = prefix + len };
}

fn oidAt(b: []const u8, at: usize) ?struct { value: u32, alternate: bool, len: usize } {
    if (at + short_item > b.len) return null;
    if (b[at] & wide_bit == 0) return .{ .value = be16(b, at), .alternate = false, .len = short_item };
    if (at + wide_item - 1 > b.len) return null;
    const v = be32(b, at + wide_escape.len);
    return .{ .value = v, .alternate = v < narrow_limit, .len = wide_item - 1 };
}

fn typed(s: *Store, items: *std.ArrayList(Cell), b: []const u8, p: usize) Error!?Decoded {
    if (p + list_tag_at + 1 > b.len) return null;
    const n = b[p + list_count_at];
    const first = b[p + list_tag_at];
    if (n == ref_items and first == @backingInt(ItemTag.oid)) {
        const o = oidAt(b, p + list_tag_at + 1) orelse return null;
        const tag: HeapTag = .{ .id = b[p + 1], .alternate = o.alternate };
        return .{ .cell = .{ .kind = .ref, .lead = b[p], .tag = tag.raw(), .a = o.value }, .len = list_tag_at + 1 + o.len };
    }
    const class_at = p + list_tag_at + 1;
    if (n == open_items and first == @backingInt(ItemTag.long) and class_at + narrow_item <= b.len and b[class_at + short_item] == @backingInt(ItemTag.oid)) {
        const o = oidAt(b, class_at + narrow_item) orelse return null;
        const tag: HeapTag = .{ .id = b[p + 1], .alternate = o.alternate };
        return .{ .cell = .{ .kind = .open, .lead = b[p], .tag = tag.raw(), .a = be16(b, class_at), .b = o.value }, .len = list_tag_at + 1 + narrow_item + o.len };
    }
    const short = b[p + list_tag_at] == @backingInt(ItemTag.short);
    items.clearRetainingCapacity();
    try items.ensureTotalCapacity(s.gpa, n);
    var pos: usize = p + list_tag_at;
    if (short) {
        pos += 1;
        if (pos + short_item * @as(usize, n) > b.len) return null;
        for (0..n) |_| {
            items.appendAssumeCapacity(.{ .kind = .item, .a = be16(b, pos) });
            pos += short_item;
        }
    } else {
        for (0..n) |_| {
            const wide = pos + 1 < b.len and b[pos] == @backingInt(ItemTag.oid) and b[pos + 1] & wide_bit != 0;
            const step: usize = if (wide) wide_item else narrow_item;
            if (pos + step > b.len) return null;
            const v: u32 = if (wide) be32(b, pos + 1 + wide_escape.len) else be16(b, pos + 1);
            const tag: HeapTag = .{ .id = 0, .alternate = wide and v < narrow_limit };
            items.appendAssumeCapacity(.{ .kind = .item, .lead = b[pos], .tag = tag.raw(), .a = v });
            pos += step;
        }
    }
    const len = pos - p;
    const lead = b[p];
    const id = b[p + 1];
    const kids = items.items;
    if (!short and n == ref_items and kids[0].lead == @backingInt(ItemTag.oid)) {
        const tag: HeapTag = .{ .id = id, .alternate = HeapTag.of(kids[0]).alternate };
        return .{ .cell = .{ .kind = .ref, .lead = lead, .tag = tag.raw(), .a = kids[0].a }, .len = len };
    }
    if (!short and n == open_items and kids[0].lead == @backingInt(ItemTag.long) and kids[1].lead == @backingInt(ItemTag.oid)) {
        const tag: HeapTag = .{ .id = id, .alternate = HeapTag.of(kids[1]).alternate };
        return .{ .cell = .{ .kind = .open, .lead = lead, .tag = tag.raw(), .a = kids[0].a, .b = kids[1].a }, .len = len };
    }
    const item_tag = if (short or kids.len == 0) @backingInt(ItemTag.long) else kids[0].lead;
    const uniform = for (kids) |kid| {
        if (HeapTag.of(kid).alternate or kid.a > std.math.maxInt(u16) or (!short and kid.lead != item_tag) or (item_tag == @backingInt(ItemTag.oid) and kid.a >= narrow_limit)) break false;
    } else short or item_tag == @backingInt(ItemTag.long) or item_tag == @backingInt(ItemTag.oid);
    if (uniform) {
        const reserved = try s.reserveBytes(kids.len * short_item);
        for (kids, 0..) |kid, i| std.mem.writeInt(u16, reserved.bytes[i * short_item ..][0..short_item], @intCast(kid.a), .big);
        const tag: HeapTag = .{ .id = id, .short = short, .oid_items = item_tag == @backingInt(ItemTag.oid), .width = .two };
        return .{ .cell = .{ .kind = .words, .lead = lead, .tag = tag.raw(), .a = reserved.at, .b = @intCast(reserved.bytes.len) }, .len = len };
    }
    const tag: HeapTag = .{ .id = id, .short = short };
    return .{ .cell = try s.list(.typed, lead, tag.raw(), kids), .len = len };
}

pub fn record(s: *Store, items: *std.ArrayList(Cell), b: []const u8, p: usize) Error!?Decoded {
    return framed(s, items, b, p);
}

inline fn framed(s: *Store, items: *std.ArrayList(Cell), b: []const u8, p: usize) Error!?Decoded {
    if (p + pair_len > b.len) return null;
    const f = framings[b[p]];
    switch (f.shape) {
        .scalar, .fixed => return scalar(b, p, f.width),
        .counted_escapable => return counted(s, b, p, true),
        .counted => return counted(s, b, p, false),
        .ref => {
            if (p + list_tag_at + 1 > b.len or b[p + list_count_at] != ref_items) return null;
            const t = b[p + list_tag_at];
            if (t != @backingInt(ItemTag.oid) and t != @backingInt(ItemTag.long)) return null;
            return typed(s, items, b, p);
        },
        .marker => return if (b[p + 1] == marker_id) scalar(b, p, marker_width) else null,
        .pair_or_list => {
            if (p + list_tag_at + 1 <= b.len and ItemTag.isListTag(b[p + list_tag_at])) return typed(s, items, b, p);
            return scalar(b, p, 0);
        },
        .none => return null,
    }
}

fn oid(f: anytype, v: u32, alternate: bool) Error!void {
    if (!alternate and v < narrow_limit) return f.word(.value, u16, @intCast(v));
    if (alternate and v >= narrow_limit) return error.Malformed;
    f.add(.constant, &wide_escape);
    f.word(.value, u32, v);
}

fn head(f: anytype, c: Cell) void {
    f.add(.value, &.{ c.lead, HeapTag.of(c).id });
}

pub fn encode(e: anytype, c: Cell, tag: u32) Error!void {
    const s = e.store;
    switch (c.kind) {
        .heap => {
            var it = s.elements(c);
            if (HeapFlags.of(c).stored_length) {
                const stored = it.next() orelse return error.Malformed;
                if (stored.kind != .int or stored.lead != @backingInt(store_file.Word.be32)) return error.Malformed;
                try e.cell(stored, tag);
                while (it.next()) |kid| try e.cell(kid, tag);
                return;
            }
            const at = try e.reserve(.length, tag, length_word);
            while (it.next()) |kid| try e.cell(kid, tag);
            try e.patchWord(at, e.at() - at - length_word);
        },
        .nest => {
            var it = s.elements(c);
            const first = it.next() orelse return error.Malformed;
            if (!Lead.isOpen(first.lead) or !(Lead.isClose(c.lead) or c.lead == unclosed)) return error.Malformed;
            try e.cell(first, tag);
            while (it.next()) |kid| try e.cell(kid, tag);
            if (c.lead != unclosed) try e.put(.value, tag, &.{ c.lead, HeapTag.of(c).id });
        },
        else => try encodeRecord(e, c, tag),
    }
}

pub inline fn encodeRecord(e: anytype, c: Cell, tag: u32) Error!void {
    const s = e.store;
    const t = HeapTag.of(c);
    var f: @TypeOf(e.*).Fixed = .{};
    head(&f, c);
    switch (c.kind) {
        .scalar => {
            const width = widthOf(c.lead) orelse return error.Malformed;
            const v = c.value();
            if (v >> @intCast(byte_bits * width) != 0) return error.Malformed;
            const n = pair_len + width;
            const word = (@as(u64, c.lead) << byte_bits | t.id) << @intCast(byte_bits * width) | v;
            return e.putPacked(tag, word << @intCast(byte_bits * (emit.packed_len - n)), n);
        },
        .counted, .string, .rect, .real => {
            const fixed = c.kind == .rect or c.kind == .real;
            const payload = if (fixed) &[_]u8{} else s.bytesOf(c);
            const len = if (fixed) rect_len else payload.len;
            const escape = Lead.escapes(c.lead) and (t.alternate or len >= escaped_len);
            if (t.alternate and (!Lead.escapes(c.lead) or len >= escaped_len)) return error.Malformed;
            if (escape) {
                if (len > max_escaped) return error.Malformed;
                f.add(.length, &.{escaped_len});
                f.word(.length, u16, @intCast(len));
            } else {
                if (len > escaped_len or (len == escaped_len and Lead.escapes(c.lead))) return error.Malformed;
                f.add(.length, &.{@intCast(len)});
            }
            switch (c.kind) {
                .rect, .real => {
                    f.word(.value, u32, c.a);
                    f.word(.value, u32, c.b);
                    try e.flush(tag, &f);
                },
                .string => {
                    try e.flush(tag, &f);
                    try e.put(.value, tag, payload);
                },
                else => {
                    try e.flush(tag, &f);
                    try e.put(.blob, tag, payload);
                },
            }
        },
        .words => {
            const elements = s.bytesOf(c);
            if (t.width != .two or t.order != @backingInt(store_file.ByteOrder.big) or elements.len % short_item != 0 or elements.len / short_item > std.math.maxInt(u8)) return error.Malformed;
            if (t.short and t.oid_items) return error.Malformed;
            f.add(.count, &.{@intCast(elements.len / short_item)});
            if (t.short) {
                f.add(.constant, &.{@backingInt(ItemTag.short)});
                try e.flush(tag, &f);
                try e.put(.value, tag, elements);
                return;
            }
            try e.flush(tag, &f);
            const item_tag = @backingInt(if (t.oid_items) ItemTag.oid else ItemTag.long);
            var at: usize = 0;
            while (at < elements.len) : (at += short_item) {
                if (t.oid_items and elements[at] & wide_bit != 0) return error.Malformed;
                var g: @TypeOf(e.*).Fixed = .{};
                g.add(.value, &.{item_tag});
                g.add(.value, elements[at..][0..short_item]);
                try e.flush(tag, &g);
            }
        },
        .ref => {
            f.add(.constant, &.{ ref_items, @backingInt(ItemTag.oid) });
            try oid(&f, c.a, t.alternate);
            try e.flush(tag, &f);
        },
        .open => {
            if (c.a > std.math.maxInt(u16)) return error.Malformed;
            f.add(.constant, &.{ open_items, @backingInt(ItemTag.long) });
            f.word(.value, u16, @intCast(c.a));
            f.add(.constant, &.{@backingInt(ItemTag.oid)});
            try oid(&f, c.b, t.alternate);
            try e.flush(tag, &f);
        },
        .typed => {
            const items = s.run(c);
            if (items.len > std.math.maxInt(u8)) return error.Malformed;
            f.add(.count, &.{@intCast(items.len)});
            if (t.short) f.add(.constant, &.{@backingInt(ItemTag.short)});
            try e.flush(tag, &f);
            for (items) |item| {
                if (item.kind != .item) return error.Malformed;
                const alternate = HeapTag.of(item).alternate;
                var g: @TypeOf(e.*).Fixed = .{};
                if (t.short) {
                    if (item.a > std.math.maxInt(u16) or alternate) return error.Malformed;
                    g.word(.value, u16, @intCast(item.a));
                } else {
                    g.add(.value, &.{item.lead});
                    if (item.lead == @backingInt(ItemTag.oid)) {
                        try oid(&g, item.a, alternate);
                    } else {
                        if (item.a > std.math.maxInt(u16) or alternate) return error.Malformed;
                        g.word(.value, u16, @intCast(item.a));
                    }
                }
                try e.flush(tag, &g);
            }
        },
        else => return error.Malformed,
    }
}

pub const Counts = struct {
    heaps: u64 = 0,
    nested: u64 = 0,
    flat: u64 = 0,
    whole_opaque: u64 = 0,
    stored_lengths: u64 = 0,
    records: u64 = 0,
    fallbacks: u64 = 0,
    tails: u64 = 0,
    tail_bytes: u64 = 0,
    deepest: u64 = 0,
};

pub const Silent = struct {
    pub inline fn enter(_: Silent, _: Cell) Error!void {}
    pub inline fn leaf(_: Silent, _: Cell) Error!void {}
    pub inline fn leave(_: Silent, _: bool) Error!void {}
    pub inline fn discard(_: Silent) void {}
};

pub fn walk(s: *const Store, root: Cell, v: anytype) Error!void {
    if (root.kind == .heap) try walkRun(s, root, v, false);
}

fn walkRun(s: *const Store, c: Cell, v: anytype, skip_first: bool) Error!void {
    var skip = skip_first;
    for (s.run(c)) |kid| {
        if (kid.kind == .chunk) {
            try walkRun(s, kid, v, skip);
        } else if (!skip) {
            if (kid.kind == .nest) try walkNest(s, kid, v) else try v.leaf(kid);
        }
        skip = false;
    }
}

fn walkNest(s: *const Store, c: Cell, v: anytype) Error!void {
    var first = c;
    while (true) {
        const kids = s.run(first);
        if (kids.len == 0) return;
        first = kids[0];
        if (first.kind != .chunk) break;
    }
    try v.enter(first);
    try walkRun(s, c, v, true);
    try v.leave(c.lead != unclosed);
}

pub const Decoder = struct {
    store: *Store,
    gate: bool,
    counts: *Counts,
    kids: std.ArrayList(Cell) = .empty,
    frames: std.ArrayList(usize) = .empty,
    items: std.ArrayList(Cell) = .empty,

    pub fn deinit(d: *Decoder) void {
        const gpa = d.store.gpa;
        d.kids.deinit(gpa);
        d.frames.deinit(gpa);
        d.items.deinit(gpa);
    }

    inline fn reproduces(d: *Decoder, c: Cell, from: []const u8, len: usize) bool {
        var sink: emit.Compare = .{ .expected = from };
        var e: emit.Encoder(emit.Compare) = .{ .store = d.store, .sink = &sink, .mode = .inflated };
        encodeRecord(&e, c, 0) catch return false;
        return sink.len == len;
    }

    const Outcome = enum { done, unnested };

    fn records(d: *Decoder, b: []const u8, from: usize, nest: bool, stored_length: bool, v: anytype) Error!Outcome {
        const s = d.store;
        const gpa = s.gpa;
        d.kids.clearRetainingCapacity();
        d.frames.clearRetainingCapacity();
        if (stored_length) {
            const stored: Cell = .{ .kind = .int, .lead = @backingInt(store_file.Word.be32), .a = be32(b, 0) };
            try d.kids.append(gpa, stored);
            try v.leaf(stored);
        }
        var deepest: usize = 0;
        var fallbacks: u64 = 0;
        var count: u64 = 0;
        var p: usize = from;
        while (p < b.len) {
            const mark = s.mark();
            const decoded = try framed(s, &d.items, b, p) orelse break;
            const source = b[p..][0..decoded.len];
            const rest = b[p..];
            p += decoded.len;
            count += 1;
            var c = decoded.cell;
            if (d.gate and !d.reproduces(c, rest, decoded.len)) {
                s.rollback(mark);
                c = try s.data(.@"opaque", 0, 0, source);
                fallbacks += 1;
            }
            if (nest and c.kind != .@"opaque") {
                if (Lead.isOpen(c.lead) and c.kind != .scalar and c.kind != .counted) {
                    if (d.frames.items.len == max_nesting) return .unnested;
                    try d.frames.append(gpa, d.kids.items.len);
                    deepest = @max(deepest, d.frames.items.len);
                    try v.enter(c);
                } else if (Lead.isClose(c.lead)) {
                    const start = d.frames.pop() orelse return .unnested;
                    if (c.kind != .scalar or widthOf(c.lead) != 0) return .unnested;
                    const nested = try s.list(.nest, c.lead, c.tag, d.kids.items[start..]);
                    d.kids.shrinkRetainingCapacity(start);
                    d.kids.appendAssumeCapacity(nested);
                    try v.leave(true);
                    continue;
                } else try v.leaf(c);
            } else try v.leaf(c);
            if (d.kids.items.len == d.kids.capacity) try d.kids.ensureUnusedCapacity(gpa, 1);
            d.kids.appendAssumeCapacity(c);
        }
        while (nest and d.frames.items.len != 0) {
            const start = d.frames.pop().?;
            const open_end = try s.list(.nest, unclosed, 0, d.kids.items[start..]);
            d.kids.shrinkRetainingCapacity(start);
            d.kids.appendAssumeCapacity(open_end);
            try v.leave(false);
        }
        if (p < b.len) {
            const tail = try s.data(.@"opaque", 0, 0, b[p..]);
            try d.kids.append(gpa, tail);
            try v.leaf(tail);
            d.counts.tails += 1;
            d.counts.tail_bytes += b.len - p;
        }
        d.counts.records += count;
        d.counts.fallbacks += fallbacks;
        d.counts.deepest = @max(d.counts.deepest, deepest);
        return .done;
    }

    pub fn body(d: *Decoder, b: []const u8) Error!Cell {
        return d.visit(b, Silent{});
    }

    pub fn visit(d: *Decoder, b: []const u8, v: anytype) Error!Cell {
        const s = d.store;
        d.counts.heaps += 1;
        if (b.len < length_word) {
            d.counts.whole_opaque += 1;
            return s.data(.@"opaque", 0, 0, b);
        }
        const flags: HeapFlags = .{ .stored_length = be32(b, 0) != b.len - length_word };
        d.counts.stored_lengths += @intFromBool(flags.stored_length);
        const mark = s.mark();
        if (try d.records(b, first_record, true, flags.stored_length, v) == .done) {
            d.counts.nested += 1;
        } else {
            v.discard();
            s.rollback(mark);
            _ = try d.records(b, first_record, false, flags.stored_length, v);
            d.counts.flat += 1;
        }
        return s.list(.heap, flags.raw(), 0, d.kids.items);
    }

    pub const Unit = struct { cell: Cell, depth: usize };

    pub fn unit(d: *Decoder, b: []const u8) Error!?Unit {
        const before = d.counts.*;
        d.counts.deepest = 0;
        defer d.counts.deepest = @max(before.deepest, d.counts.deepest);
        if (try d.records(b, 0, true, false, Silent{}) != .done) return null;
        if (d.kids.items.len != 1 or d.counts.tails != before.tails or d.counts.fallbacks != before.fallbacks) return null;
        return .{ .cell = d.kids.items[0], .depth = d.counts.deepest };
    }
};

pub const Role = enum { open, plain, close };

pub fn roleOf(c: Cell) Role {
    if (c.kind == .nest) return .plain;
    if (Lead.isClose(c.lead)) return .close;
    if (Lead.isOpen(c.lead) and c.kind != .scalar and c.kind != .counted and c.kind != .@"opaque") return .open;
    return .plain;
}
