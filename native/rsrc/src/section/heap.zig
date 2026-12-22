//! DRAFT: Frames the records of a heap section into `record` and `item` rows, under its `heap` row, or under
//! its `c_heap` row for the older c encoding, and writes those rows back to bytes. A record that opens
//! a scope holds the row where its scope ends. Where framing stops, the rest of the body is the heap's
//! `rest`, and a `fault` row says why.

const api = @import("../api.zig");
const lw = @import("../labwright_rsrc.zig");
const schema = @import("../schema.zig");
const std = @import("std");
const types = @import("types.zig");
const be16 = types.be16;
const be32 = types.be32;
const Builder = @import("../builder.zig").Builder;
const classes = @import("../catalog/classes.zig");
const codes = @import("../catalog/codes.zig");
const doc_file = @import("../doc.zig");
const rules = @import("../rules.zig");
const Record = lw.heaps.Record;
const Item = lw.heaps.Item;
const RecordFlags = lw.heaps.Record.Flags;
const FaultReason = rules.FaultReason;
const gpa = doc_file.gpa;

pub const length_word = 4;

pub const lead = struct {
    const marker = 0x02;
    const number_fixed = 0x04;
    const close_first = 0x08;
    const close_fixed_last = 0x09;
    const close_last = 0x0b;
    const open_first = 0x10;
    const open_last = 0x13;
    const reference_strict = 0x14;
    const reference_first = 0x14;
    const reference_last = 0x17;
    const plain_last = 0x1f;
    const counted_opcode = 0xc4;
    const counted_high = 0xc;
    pub const page_mask = 0x03;
    const attribute_low_first = 0x4;
    const attribute_low_last = 0x6;
    const nibble_bits = 4;
    const low_mask = 0x0f;
};

pub const tag = struct {
    const void_oid = 0xf8;
    const number_fa = 0xfa;
    const short = 0xfb;
    pub const oid = 0xfd;
    pub const number = 0xfe;
};

const ValueNibble = enum(u4) {
    clear = 0x0,
    one = 0x2,
    two = 0x4,
    three = 0x6,
    four = 0x8,
    set = 0xe,
    _,

    fn width(n: ValueNibble) ?u8 {
        return switch (n) {
            .clear, .set => 0,
            .one => 1,
            .two => 2,
            .three => 3,
            .four => 4,
            _ => null,
        };
    }

    fn ofWidth(w: u32, one: bool) ValueNibble {
        return switch (w) {
            0 => if (one) .set else .clear,
            1 => .one,
            2 => .two,
            3 => .three,
            else => .four,
        };
    }
};

const page_shift = 8;
pub const id_byte_mask = 0xff;
pub const max_id = 0x3ff;
pub const max_number_page = 2;
pub const pair_len = 2;
const counted_head = 3;

pub const LengthWidth = enum(u8) {
    byte,
    half,
    word,

    pub const half_marker = 0xff;
    const word_marker = 0xfe;
    pub const max_byte = word_marker - 1;
    const max_half = std.math.maxInt(u16);

    fn ofMarker(marker: u8) LengthWidth {
        return switch (marker) {
            half_marker => .half,
            word_marker => .word,
            else => .byte,
        };
    }

    pub fn needed(len: u64) LengthWidth {
        if (len <= max_byte) return .byte;
        if (len <= max_half) return .half;
        return .word;
    }

    fn written(len: u64, long: bool) LengthWidth {
        const n = needed(len);
        return if (long and n != .word) @fromBackingInt(@backingInt(n) + 1) else n;
    }

    fn wordLen(w: LengthWidth) usize {
        return switch (w) {
            .byte => 0,
            .half => @sizeOf(u16),
            .word => @sizeOf(u32),
        };
    }
};

fn countedHead(rec: Record) usize {
    const flags = rec.flags;
    const w = LengthWidth.written(rec.extent, flags.long_length);
    return counted_head + w.wordLen();
}

const wide_bit = 0x80;
const wide_escape = [2]u8{ 0x80, 0x00 };
pub const narrow_limit = 0x8000;
const narrow_oid_len = 2;
const wide_oid_len = wide_escape.len + 4;
const list_count_at = 2;
const counted_len_at = 2;
pub const list_tag_at = 3;
const list_items_at = 4;
const short_item_len = 2;
const long_item_len = 3;
const reference_items = 1;
pub const object_items = 2;
const object_class_at = 4;
const object_oid_tag_at = 6;
const object_oid_at = 7;
const reference_oid_at = 4;
pub const one_value = 1;
pub const max_list_items = std.math.maxInt(u8);
pub const max_class = std.math.maxInt(u16);
pub const max_number_width = 4;

pub fn pageOf(id: u16) u8 {
    return @intCast(id >> page_shift);
}

pub const Encoding = enum { c4, pre90_c };

pub fn isListTag(byte: u8, encoding: Encoding) bool {
    return byte == tag.short or byte == tag.oid or byte == tag.number or (encoding == .pre90_c and byte == tag.void_oid);
}

fn oidWritten(flags: RecordFlags) bool {
    return !flags.bare_oid and !flags.void_oid;
}

fn oidTag(flags: RecordFlags) u8 {
    return if (flags.void_oid) tag.void_oid else tag.oid;
}

pub fn pairLead(rec: Record) ?u8 {
    const flags = rec.flags;
    return switch (rec.shape) {
        .token => @truncate(rec.value),
        .number => if (rec.extent == 0 and !flags.one) @as(u8, @backingInt(ValueNibble.clear)) << lead.nibble_bits | (lead.attribute_low_first + pageOf(rec.id)) else null,
        .object, .list, .bytes, .reference => null,
    };
}

pub fn closeLead(open: Record) u8 {
    return lead.close_first | pageOf(open.id);
}

pub fn pairReadsOn(l: u8) bool {
    return l != lead.number_fixed and !(l >= lead.close_first and l <= lead.close_fixed_last);
}

pub fn opens(shape: lw.heaps.Record.Shape) bool {
    return shape == .object or shape == .list;
}

pub fn isTokenLead(byte: u8) bool {
    if (byte > lead.plain_last) return false;
    if (byte == lead.marker or byte == lead.reference_strict) return false;
    if (byte >= lead.number_fixed and byte <= lead.number_fixed + max_number_page) return false;
    if (byte >= lead.close_first and byte <= lead.close_last) return false;
    return true;
}

const Oid = struct { value: u32, wide: bool, len: usize };

const Stop = error{Stop};

const Held = struct { value: u32, flags: RecordFlags, len: usize };

const Framer = struct {
    b: *Builder,
    body: []const u8,
    encoding: Encoding = .c4,
    in_pool: ?u32 = null,
    reason: FaultReason = .heap_truncated,

    fn stop(f: *Framer, reason: FaultReason) Stop {
        f.reason = reason;
        return error.Stop;
    }

    fn oid(f: *Framer, q: usize) Stop!Oid {
        const body = f.body;
        if (q + narrow_oid_len > body.len) return f.stop(.heap_truncated);
        if (body[q] & wide_bit == 0) return .{ .value = be16(body, q), .wide = false, .len = narrow_oid_len };
        if (q + wide_oid_len > body.len) return f.stop(.heap_truncated);
        if (body[q] != wide_escape[0] or body[q + 1] != wide_escape[1]) return f.stop(.heap_wide_escape);
        return .{ .value = be32(body, q + wide_escape.len), .wide = true, .len = wide_oid_len };
    }

    fn holdsOid(f: *const Framer, at: usize) bool {
        return f.body[at] == tag.oid or (f.encoding == .pre90_c and f.body[at] == tag.void_oid);
    }

    fn held(f: *Framer, tag_at: usize) Stop!Held {
        const t = f.body[tag_at];
        if (f.encoding == .pre90_c) return .{ .value = 0, .flags = .{ .bare_oid = t == tag.oid, .void_oid = t == tag.void_oid }, .len = 0 };
        const o = try f.oid(tag_at + 1);
        return .{ .value = o.value, .flags = .{ .wide_oid = o.wide and o.value < narrow_limit }, .len = o.len };
    }

    fn list(f: *Framer, p: usize, id: u16, rec: *Record) (Stop || error{OutOfMemory})!usize {
        const body = f.body;
        const n: u32 = body[p + list_count_at];
        const first_tag = body[p + list_tag_at];
        if (n == object_items and first_tag == tag.number and p + object_oid_at <= body.len and f.holdsOid(p + object_oid_tag_at)) {
            const o = try f.held(p + object_oid_tag_at);
            rec.* = schema.row(.record, .{ .id = id, .shape = .object, .flags = o.flags, .value = o.value, .extent = be16(body, p + object_class_at) });
            return object_oid_at + o.len;
        }
        const items = &f.b.tables.item;
        const first: u32 = @intCast(items.items.len);
        try items.ensureUnusedCapacity(gpa, n);
        if (first_tag == tag.short) {
            const len = list_items_at + short_item_len * @as(usize, n);
            if (p + len > body.len) return f.stop(.heap_truncated);
            for (0..n) |i| items.appendAssumeCapacity(.{ .value = be16(body, p + list_items_at + i * short_item_len), .kind = .number });
            const flags: RecordFlags = .{ .short_list = true };
            rec.* = schema.row(.record, .{ .id = id, .shape = .list, .flags = flags, .value = first, .extent = n });
            return len;
        }
        var pos = p + list_tag_at;
        for (0..n) |_| {
            if (pos >= body.len) {
                items.shrinkRetainingCapacity(first);
                return f.stop(.heap_truncated);
            }
            const item_tag = body[pos];
            if (item_tag == tag.oid and f.encoding != .pre90_c) {
                const o = f.oid(pos + 1) catch |e| {
                    items.shrinkRetainingCapacity(first);
                    return e;
                };
                items.appendAssumeCapacity(.{ .value = o.value, .kind = if (o.wide) .wide_oid else .oid });
                pos += 1 + o.len;
            } else if (item_tag == tag.number or item_tag == tag.number_fa) {
                if (pos + long_item_len > body.len) {
                    items.shrinkRetainingCapacity(first);
                    return f.stop(.heap_truncated);
                }
                items.appendAssumeCapacity(.{ .value = be16(body, pos + 1), .kind = if (item_tag == tag.number) .number else .number_fa });
                pos += long_item_len;
            } else {
                items.shrinkRetainingCapacity(first);
                return f.stop(.heap_item_tag);
            }
        }
        rec.* = schema.row(.record, .{ .id = id, .shape = .list, .value = first, .extent = n });
        return pos - p;
    }

    fn reference(f: *Framer, p: usize, id: u16, rec: *Record) Stop!usize {
        const o = try f.held(p + list_tag_at);
        rec.* = schema.row(.record, .{ .id = id, .shape = .reference, .flags = o.flags, .value = o.value });
        return reference_oid_at + o.len;
    }

    fn number(f: *Framer, p: usize, id: u16, width: u8, one: bool, rec: *Record) Stop!usize {
        const body = f.body;
        if (p + pair_len + width > body.len) return f.stop(.heap_truncated);
        var v: u32 = 0;
        for (body[p + pair_len ..][0..width]) |byte| v = v << 8 | byte;
        if (one) v = one_value;
        const flags: RecordFlags = .{ .one = one };
        rec.* = schema.row(.record, .{ .id = id, .shape = .number, .flags = flags, .value = v, .extent = width });
        return pair_len + width;
    }

    fn counted(f: *Framer, p: usize, id: u16, rec: *Record) (Stop || error{ OutOfMemory, TooLarge })!usize {
        const body = f.body;
        const l = body[p];
        if (p + counted_head > body.len) return f.stop(.heap_truncated);
        const marker = body[p + counted_len_at];
        const width = LengthWidth.ofMarker(marker);
        const head = counted_head + width.wordLen();
        if (p + head > body.len) return f.stop(.heap_truncated);
        const len: usize = switch (width) {
            .byte => marker,
            .half => be16(body, p + counted_head),
            .word => be32(body, p + counted_head),
        };
        const long = width != LengthWidth.needed(len);
        if (LengthWidth.written(len, long) != width) return f.stop(.heap_length_width);
        if (p + head + len > body.len) return f.stop(.heap_truncated);
        const span: api.Span = if (f.in_pool) |base| .{ .at = base + @as(u32, @intCast(p + head)), .len = @intCast(len) } else try f.b.bytes(body[p + head ..][0..len]);
        const flags: RecordFlags = .{ .long_length = long, .opcode = l == lead.counted_opcode };
        rec.* = schema.row(.record, .{ .id = id, .shape = .bytes, .flags = flags, .value = span.at, .extent = span.len });
        return head + len;
    }
};

const Framed = struct { records: lw.Run(.record), end: usize, stopped: bool };

fn frameRun(f: *Framer, start: usize, scopes: *std.ArrayList(u32)) error{ OutOfMemory, TooLarge }!Framed {
    const b = f.b;
    const first: u32 = @intCast(b.tables.record.items.len);
    scopes.clearRetainingCapacity();
    var p = start;
    var stopped = false;
    while (p < f.body.len) {
        const advanced = step(f, p, scopes) catch |e| switch (e) {
            error.Stop => {
                stopped = true;
                break;
            },
            else => |other| return other,
        };
        p += advanced;
    }
    const records = b.tables.record.items;
    const end: u32 = @intCast(records.len);
    for (scopes.items) |open| {
        records[open].end = end;
        var flags: RecordFlags = @bitCast(records[open].flags);
        flags.unclosed = true;
        records[open].flags = flags;
    }
    return .{ .records = .{ .first = .of(first), .count = end - first }, .end = p, .stopped = stopped };
}

/// DRAFT: Whether a section of tag `tag` holds a heap.
pub fn holdsHeap(t: codes.Tag) bool {
    return std.mem.findScalar(codes.Tag, &codes.heap_tags, t) != null;
}

/// DRAFT: Frames `body` as the heap of section `section` and gives true, or gives false with a fault when
/// the body is too short to hold the heap's length.
pub fn frame(b: *Builder, body: []const u8, section: u32, scopes: *std.ArrayList(u32)) error{ OutOfMemory, TooLarge }!bool {
    if (body.len < length_word) {
        try b.tables.fault.append(gpa, .{ .section = .of(section), .at = 0, .reason = .heap_too_short });
        return false;
    }
    const heap_row: u32 = @intCast(b.tables.heap.items.len);
    b.tables.section.items[section].body_table = .heap;
    b.tables.section.items[section].body = .of(heap_row);
    if (be32(body, 0) != body.len - length_word) try b.deviate(.heap_length, .heap, heap_row, body[0..length_word]);
    var f: Framer = .{ .b = b, .body = body };
    const r = try frameRun(&f, length_word, scopes);
    const tail = if (r.end < body.len) try b.bytes(body[r.end..]) else api.Span.empty;
    if (r.stopped) try b.tables.fault.append(gpa, .{ .section = .of(section), .at = @intCast(r.end), .reason = f.reason });
    try b.tables.heap.append(gpa, .{ .section = .of(section), .records = r.records, .rest = .of(tail) });
    return true;
}

pub fn pre90FrameCHeaps(b: *Builder, scopes: *std.ArrayList(u32)) error{ OutOfMemory, TooLarge }!void {
    for (b.tables.c_heap.items) |*h| {
        const stream = h.rest;
        var f: Framer = .{ .b = b, .body = b.pool.items[stream.at..][0..stream.len], .encoding = .pre90_c, .in_pool = stream.at };
        const r = try frameRun(&f, 0, scopes);
        h.records = r.records;
        h.rest = .{ .at = stream.at + @as(u32, @intCast(r.end)), .len = stream.len - @as(u32, @intCast(r.end)) };
        if (h.rest.len == 0) h.rest = .empty;
        if (r.stopped) try b.tables.fault.append(gpa, .{ .section = h.section, .at = @intCast(length_word + r.end), .reason = f.reason });
    }
}

fn step(f: *Framer, p: usize, scopes: *std.ArrayList(u32)) (Stop || error{ OutOfMemory, TooLarge })!usize {
    const body = f.body;
    if (p + pair_len > body.len) return f.stop(.heap_truncated);
    const l = body[p];
    const id_byte = body[p + 1];
    const id: u16 = @as(u16, l & lead.page_mask) << page_shift | id_byte;
    var rec: Record = undefined;
    var len: usize = 0;
    if (l <= lead.plain_last) {
        const listed = p + list_items_at <= body.len and isListTag(body[p + list_tag_at], f.encoding);
        if (l == lead.marker) return f.stop(if (id_byte == tag.number) .heap_marker else .heap_unknown_lead);
        if (l == lead.number_fixed) {
            len = try f.number(p, id, 0, false, &rec);
        } else if (l >= lead.close_first and l <= lead.close_last) {
            if (l > lead.close_fixed_last and listed) return f.stop(.heap_close_list);
            return close(f, l, id_byte, scopes);
        } else if (l > lead.number_fixed and l <= lead.number_fixed + max_number_page) {
            if (listed) return f.stop(.heap_list_lead);
            len = try f.number(p, id, 0, false, &rec);
        } else if (l >= lead.open_first and l <= lead.open_last) {
            if (listed) {
                len = try f.list(p, id, &rec);
            } else {
                rec = schema.row(.record, .{ .id = id, .shape = .token, .value = l });
                len = pair_len;
            }
        } else if (l >= lead.reference_first and l <= lead.reference_last) {
            const reference_form = listed and body[p + list_count_at] == reference_items and f.holdsOid(p + list_tag_at);
            if (reference_form) {
                len = try f.reference(p, id, &rec);
            } else if (l == lead.reference_strict) {
                const counted_one = p + list_items_at <= body.len and body[p + list_count_at] == reference_items and body[p + list_tag_at] == tag.number;
                return f.stop(if (counted_one) .heap_list_lead else .heap_reference_form);
            } else if (listed) {
                return f.stop(.heap_list_lead);
            } else {
                rec = schema.row(.record, .{ .id = id, .shape = .token, .value = l });
                len = pair_len;
            }
        } else {
            if (listed) return f.stop(.heap_list_lead);
            rec = schema.row(.record, .{ .id = id, .shape = .token, .value = l });
            len = pair_len;
        }
    } else {
        const low = l & lead.low_mask;
        if (low < lead.attribute_low_first or low > lead.attribute_low_last) return f.stop(.heap_unknown_lead);
        const high = l >> lead.nibble_bits;
        if (high == lead.counted_high) {
            len = try f.counted(p, id, &rec);
        } else {
            const nibble: ValueNibble = @fromBackingInt(@as(u4, @intCast(high)));
            const width = nibble.width() orelse return f.stop(.heap_unknown_lead);
            len = try f.number(p, id, width, nibble == .set, &rec);
        }
    }
    const records = &f.b.tables.record;
    const row: u32 = @intCast(records.items.len);
    const list: ?u16 = if (scopes.getLastOrNull()) |s| if (records.items[s].shape == .list) records.items[s].id else null else null;
    if (rec.shape == .number and rec.value != 0 and classes.packsText(id, list)) f.b.packed_text_bound += @sizeOf(u32);
    rec.end = row + 1;
    try records.append(gpa, rec);
    if (opens(rec.shape)) try scopes.append(gpa, row);
    return len;
}

fn close(f: *Framer, l: u8, id_byte: u8, scopes: *std.ArrayList(u32)) Stop!usize {
    const top = scopes.getLastOrNull() orelse return f.stop(.heap_close_unopened);
    const records = f.b.tables.record.items;
    const open = records[top];
    if (l != lead.close_first | pageOf(open.id) or id_byte != open.id & id_byte_mask) return f.stop(.heap_close_mismatch);
    records[top].end = @intCast(records.len);
    _ = scopes.pop();
    return pair_len;
}

fn isWide(value: u32, flags: RecordFlags) bool {
    return value >= narrow_limit or flags.wide_oid;
}

fn oidLen(wide: bool) usize {
    return if (wide) wide_oid_len else narrow_oid_len;
}

fn heldLen(rec: Record, flags: RecordFlags) usize {
    return if (oidWritten(flags)) oidLen(isWide(rec.value, flags)) else 0;
}

fn recordLen(rec: Record, items: []const Item) usize {
    const flags = rec.flags;
    return switch (rec.shape) {
        .object => object_oid_at + heldLen(rec, flags),
        .list => blk: {
            if (flags.short_list) break :blk list_items_at + short_item_len * @as(usize, rec.extent);
            var len: usize = list_tag_at;
            for (items[rec.value..][0..rec.extent]) |item| len += itemLen(item);
            break :blk len;
        },
        .number => pair_len + rec.extent,
        .bytes => countedHead(rec) + rec.extent,
        .reference => reference_oid_at + heldLen(rec, flags),
        .token => pair_len,
    };
}

fn itemLen(item: Item) usize {
    return switch (item.kind) {
        .wide_oid => 1 + wide_oid_len,
        .number, .oid, .number_fa => long_item_len,
    };
}

fn putOid(out: []u8, at: usize, value: u32, wide: bool) usize {
    if (!wide) {
        std.mem.writeInt(u16, out[at..][0..2], @intCast(value), .big);
        return narrow_oid_len;
    }
    out[at] = wide_escape[0];
    out[at + 1] = wide_escape[1];
    std.mem.writeInt(u32, out[at + wide_escape.len ..][0..4], value, .big);
    return wide_oid_len;
}

fn writeRecord(out: []u8, rec: Record, items: []const Item, pool: []const u8) usize {
    const flags = rec.flags;
    const page = pageOf(rec.id);
    out[1] = @truncate(rec.id);
    switch (rec.shape) {
        .object => {
            out[0] = lead.open_first | page;
            out[list_count_at] = object_items;
            out[list_tag_at] = tag.number;
            std.mem.writeInt(u16, out[object_class_at..][0..2], @intCast(rec.extent), .big);
            out[object_oid_tag_at] = oidTag(flags);
            if (!oidWritten(flags)) return object_oid_at;
            return object_oid_at + putOid(out, object_oid_at, rec.value, isWide(rec.value, flags));
        },
        .list => {
            out[0] = lead.open_first | page;
            out[list_count_at] = @intCast(rec.extent);
            const run = items[rec.value..][0..rec.extent];
            if (flags.short_list) {
                out[list_tag_at] = tag.short;
                for (run, 0..) |item, i| std.mem.writeInt(u16, out[list_items_at + i * short_item_len ..][0..2], @intCast(item.value), .big);
                return list_items_at + short_item_len * run.len;
            }
            var pos: usize = list_tag_at;
            for (run) |item| {
                switch (item.kind) {
                    .number, .number_fa => {
                        out[pos] = if (item.kind == .number) tag.number else tag.number_fa;
                        std.mem.writeInt(u16, out[pos + 1 ..][0..2], @intCast(item.value), .big);
                        pos += long_item_len;
                    },
                    .oid, .wide_oid => {
                        out[pos] = tag.oid;
                        pos += 1 + putOid(out, pos + 1, item.value, item.kind == .wide_oid);
                    },
                }
            }
            return pos;
        },
        .number => {
            const nibble = ValueNibble.ofWidth(rec.extent, flags.one);
            out[0] = @as(u8, @backingInt(nibble)) << lead.nibble_bits | (lead.attribute_low_first + page);
            var v = rec.value;
            var i: usize = rec.extent;
            while (i > 0) : (i -= 1) {
                out[pair_len + i - 1] = @truncate(v);
                v >>= 8;
            }
            return pair_len + rec.extent;
        },
        .bytes => {
            out[0] = lead.counted_opcode + page;
            const payload = pool[rec.value..][0..rec.extent];
            const width = LengthWidth.written(rec.extent, flags.long_length);
            switch (width) {
                .byte => out[counted_len_at] = @intCast(rec.extent),
                .half => {
                    out[counted_len_at] = LengthWidth.half_marker;
                    std.mem.writeInt(u16, out[counted_head..][0..2], @intCast(rec.extent), .big);
                },
                .word => {
                    out[counted_len_at] = LengthWidth.word_marker;
                    std.mem.writeInt(u32, out[counted_head..][0..4], rec.extent, .big);
                },
            }
            const head = counted_head + width.wordLen();
            @memcpy(out[head..][0..payload.len], payload);
            return head + payload.len;
        },
        .reference => {
            out[0] = lead.reference_first | page;
            out[list_count_at] = reference_items;
            out[list_tag_at] = oidTag(flags);
            if (!oidWritten(flags)) return reference_oid_at;
            return reference_oid_at + putOid(out, reference_oid_at, rec.value, isWide(rec.value, flags));
        },
        .token => {
            out[0] = @intCast(rec.value);
            return pair_len;
        },
    }
}

pub fn bodyLen(records: []const Record, items: []const Item, tail_len: usize) usize {
    var len: usize = length_word + tail_len;
    for (records) |rec| {
        len += recordLen(rec, items);
        if (opens(rec.shape) and !rec.flags.unclosed) len += pair_len;
    }
    return len;
}

pub fn writeBody(out: []u8, first: u32, records: []const Record, items: []const Item, pool: []const u8, tail: []const u8, length: ?[]const u8, scopes: *std.ArrayList(u32)) error{OutOfMemory}!void {
    if (length) |word| @memcpy(out[0..length_word], word) else std.mem.writeInt(u32, out[0..length_word], @intCast(out.len - length_word), .big);
    scopes.clearRetainingCapacity();
    var pos: usize = length_word;
    for (records, 0..) |rec, i| {
        const row: u32 = first + @as(u32, @intCast(i));
        pos = closeUntil(out, pos, row, first, records, scopes);
        pos += writeRecord(out[pos..], rec, items, pool);
        if (opens(rec.shape)) try scopes.append(gpa, row);
    }
    pos = closeUntil(out, pos, std.math.maxInt(u32), first, records, scopes);
    @memcpy(out[pos..][0..tail.len], tail);
}

fn closeUntil(out: []u8, start: usize, row: u32, first: u32, records: []const Record, scopes: *std.ArrayList(u32)) usize {
    var pos = start;
    while (scopes.getLastOrNull()) |top| {
        const open = records[top - first];
        if (open.end > row) break;
        _ = scopes.pop();
        if (open.flags.unclosed) continue;
        out[pos] = closeLead(open);
        out[pos + 1] = @truncate(open.id);
        pos += pair_len;
    }
    return pos;
}

pub fn writable(records: []const Record, items: []const Item, pool_len: usize) bool {
    for (records) |rec| {
        switch (rec.shape) {
            .list => if (rec.extent > max_list_items or @as(u64, rec.value) + rec.extent > items.len) return false,
            .number => if (rec.extent > max_number_width) return false,
            .bytes => if (@as(u64, rec.value) + rec.extent > pool_len) return false,
            .object => if (rec.extent > max_class) return false,
            .token => if (rec.value > std.math.maxInt(u8)) return false,
            .reference => {},
        }
    }
    return true;
}

const four_value_ids = [_]u16{ 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163, 0x164 };
const four_values = 4;

pub fn valuesCalledFor(records: []const Record) u64 {
    var n: u64 = 0;
    for (records) |rec| {
        const flags = rec.flags;
        switch (rec.shape) {
            .object, .reference => if (flags.bare_oid) {
                n += 1;
            },
            .number => if (rec.extent == 0 and !flags.one and std.mem.findScalar(u16, &four_value_ids, rec.id) != null) {
                n += four_values;
            },
            else => {},
        }
    }
    return n;
}

pub fn recordExtents(list: *std.ArrayList(lw.container.Extent), records: []const Record, first: u32, items: []const Item, start: u64, scopes: *std.ArrayList(u32)) error{OutOfMemory}!void {
    scopes.clearRetainingCapacity();
    var pos = start;
    for (records, 0..) |rec, i| {
        const r: u32 = first + @as(u32, @intCast(i));
        pos += closes(records, first, r, scopes);
        const n = recordLen(rec, items);
        try list.append(gpa, .{ .table = .record, .field_index = .none, .row = .of(r), .at = @intCast(pos), .len = @intCast(n) });
        if (rec.shape == .bytes and rec.extent != 0) try list.append(gpa, .{ .table = .record, .field_index = .of(schema.field(.record, .value)), .row = .of(r), .at = @intCast(pos + countedHead(rec)), .len = rec.extent });
        if (rec.shape == .list) {
            const flags = rec.flags;
            var at: u64 = pos + @as(u64, if (flags.short_list) list_items_at else list_tag_at);
            for (items[rec.value..][0..rec.extent], 0..) |item, k| {
                const item_len: u64 = if (flags.short_list) short_item_len else itemLen(item);
                try list.append(gpa, .{ .table = .item, .field_index = .none, .row = .of(rec.value + k), .at = @intCast(at), .len = @intCast(item_len) });
                at += item_len;
            }
        }
        pos += n;
        if (opens(rec.shape)) try scopes.append(gpa, r);
    }
}

fn closes(records: []const Record, first: u32, row: u32, scopes: *std.ArrayList(u32)) u64 {
    var n: u64 = 0;
    while (scopes.getLastOrNull()) |t| {
        const open = records[t - first];
        if (open.end > row) break;
        _ = scopes.pop();
        if (!open.flags.unclosed) n += pair_len;
    }
    return n;
}
