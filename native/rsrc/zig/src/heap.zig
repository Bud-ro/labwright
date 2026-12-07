const std = @import("std");
const rows = @import("rows.zig");
const rules = @import("rules.zig");
const doc_file = @import("doc.zig");
const Builder = doc_file.Builder;
const Record = rows.Record;
const Item = rows.Item;
const Shape = rows.Shape;
const Form = rows.Form;
const ItemKind = rows.ItemKind;
const FaultReason = rules.FaultReason;
const gpa = doc_file.gpa;

pub const length_word = 4;

pub const lead = struct {
    pub const marker = 0x02;
    pub const number_fixed = 0x04;
    pub const close_first = 0x08;
    pub const close_fixed_last = 0x09;
    pub const close_last = 0x0b;
    pub const open_first = 0x10;
    pub const open_last = 0x13;
    pub const reference_strict = 0x14;
    pub const reference_first = 0x14;
    pub const reference_last = 0x17;
    pub const plain_last = 0x1f;
    pub const counted_opcode = 0xc4;
    pub const counted_high = 0xc;
    pub const page_mask = 0x03;
    pub const attribute_low_first = 0x4;
    pub const attribute_low_last = 0x6;
    pub const nibble_bits = 4;
    pub const low_mask = 0x0f;
};

pub const tag = struct {
    pub const number_fa = 0xfa;
    pub const short = 0xfb;
    pub const oid = 0xfd;
    pub const number = 0xfe;
};

pub const ValueNibble = enum(u4) {
    clear = 0x0,
    one = 0x2,
    two = 0x4,
    three = 0x6,
    four = 0x8,
    set = 0xe,
    _,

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

    pub fn ofWidth(w: u32, flag_set: bool) ValueNibble {
        return switch (w) {
            0 => if (flag_set) .set else .clear,
            1 => .one,
            2 => .two,
            3 => .three,
            else => .four,
        };
    }
};

pub const page_shift = 8;
pub const id_byte_mask = 0xff;
pub const max_id = 0x3ff;
pub const max_number_page = 2;
pub const pair_len = 2;
pub const counted_head = 3;

pub const LengthWidth = enum(u8) {
    byte,
    half,
    word,

    pub const half_marker = 0xff;
    pub const word_marker = 0xfe;
    pub const max_byte = word_marker - 1;
    pub const max_half = std.math.maxInt(u16);

    pub fn ofMarker(marker: u8) LengthWidth {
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

    pub fn written(len: u64, long: bool) LengthWidth {
        const n = needed(len);
        return if (long and n != .word) @fromBackingInt(@backingInt(n) + 1) else n;
    }

    pub fn wordLen(w: LengthWidth) usize {
        return switch (w) {
            .byte => 0,
            .half => @sizeOf(u16),
            .word => @sizeOf(u32),
        };
    }
};

pub fn countedHead(rec: Record) usize {
    const form: Form = @bitCast(rec.form);
    const w = LengthWidth.written(rec.extent, form.long_length);
    return counted_head + w.wordLen();
}

pub fn lengthEscaped(rec: Record) bool {
    return countedHead(rec) != counted_head;
}

pub const wide_bit = 0x80;
pub const wide_escape = [2]u8{ 0x80, 0x00 };
pub const narrow_limit = 0x8000;
pub const narrow_oid_len = 2;
pub const wide_oid_len = wide_escape.len + 4;
pub const list_count_at = 2;
pub const counted_len_at = 2;
pub const list_tag_at = 3;
pub const list_items_at = 4;
pub const short_item_len = 2;
pub const long_item_len = 3;
pub const reference_items = 1;
pub const object_items = 2;
pub const object_class_at = 4;
pub const object_oid_tag_at = 6;
pub const object_oid_at = 7;
pub const reference_oid_at = 4;
pub const flag_set_value = 1;
pub const max_list_items = std.math.maxInt(u8);
pub const max_class = std.math.maxInt(u16);
pub const max_number_width = 4;

pub fn pageOf(id: u16) u8 {
    return @intCast(id >> page_shift);
}

pub fn isListTag(byte: u8) bool {
    return byte == tag.short or byte == tag.oid or byte == tag.number;
}

pub fn pairLead(rec: Record) ?u8 {
    const form: Form = @bitCast(rec.form);
    return switch (@as(Shape, @fromBackingInt(rec.shape))) {
        .token => @truncate(rec.value),
        .number => if (rec.extent == 0 and !form.flag_set) @as(u8, @backingInt(ValueNibble.clear)) << lead.nibble_bits | (lead.attribute_low_first + pageOf(rec.id)) else null,
        else => null,
    };
}

pub fn closeLead(open: Record) u8 {
    return lead.close_first | pageOf(open.id);
}

pub fn pairReadsOn(l: u8) bool {
    return l != lead.number_fixed and !(l >= lead.close_first and l <= lead.close_fixed_last);
}

pub fn opens(shape: u8) bool {
    return shape == @backingInt(Shape.object) or shape == @backingInt(Shape.list);
}

pub fn isTokenLead(byte: u8) bool {
    if (byte > lead.plain_last) return false;
    if (byte == lead.marker or byte == lead.reference_strict) return false;
    if (byte >= lead.number_fixed and byte <= lead.number_fixed + max_number_page) return false;
    if (byte >= lead.close_first and byte <= lead.close_last) return false;
    return true;
}

fn be16(b: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, b[at..][0..2], .big);
}

fn be32(b: []const u8, at: usize) u32 {
    return std.mem.readInt(u32, b[at..][0..4], .big);
}

const Oid = struct { value: u32, wide: bool, len: usize };

const Stop = error{Stop};

const Framer = struct {
    b: *Builder,
    body: []const u8,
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

    fn list(f: *Framer, p: usize, id: u16, rec: *Record) (Stop || error{OutOfMemory})!usize {
        const body = f.body;
        const n: u32 = body[p + list_count_at];
        const first_tag = body[p + list_tag_at];
        if (n == object_items and first_tag == tag.number and p + object_oid_at <= body.len and body[p + object_oid_tag_at] == tag.oid) {
            const o = try f.oid(p + object_oid_at);
            const form: Form = .{ .wide_oid = o.wide and o.value < narrow_limit };
            rec.* = .{ .end = 0, .id = id, .shape = @backingInt(Shape.object), .form = @bitCast(form), .value = o.value, .extent = be16(body, p + object_class_at) };
            return object_oid_at + o.len;
        }
        const items = &f.b.item;
        const first: u32 = @intCast(items.items.len);
        try items.ensureUnusedCapacity(gpa, n);
        if (first_tag == tag.short) {
            const len = list_items_at + short_item_len * @as(usize, n);
            if (p + len > body.len) return f.stop(.heap_truncated);
            for (0..n) |i| items.appendAssumeCapacity(.{ .value = be16(body, p + list_items_at + i * short_item_len), .kind = @backingInt(ItemKind.number) });
            const form: Form = .{ .short_list = true };
            rec.* = .{ .end = 0, .id = id, .shape = @backingInt(Shape.list), .form = @bitCast(form), .value = first, .extent = n };
            return len;
        }
        var pos = p + list_tag_at;
        for (0..n) |_| {
            if (pos >= body.len) {
                items.shrinkRetainingCapacity(first);
                return f.stop(.heap_truncated);
            }
            const item_tag = body[pos];
            if (item_tag == tag.oid) {
                const o = f.oid(pos + 1) catch |e| {
                    items.shrinkRetainingCapacity(first);
                    return e;
                };
                items.appendAssumeCapacity(.{ .value = o.value, .kind = @backingInt(if (o.wide) ItemKind.wide_oid else ItemKind.oid) });
                pos += 1 + o.len;
            } else if (item_tag == tag.number or item_tag == tag.number_fa) {
                if (pos + long_item_len > body.len) {
                    items.shrinkRetainingCapacity(first);
                    return f.stop(.heap_truncated);
                }
                items.appendAssumeCapacity(.{ .value = be16(body, pos + 1), .kind = @backingInt(if (item_tag == tag.number) ItemKind.number else ItemKind.number_fa) });
                pos += long_item_len;
            } else {
                items.shrinkRetainingCapacity(first);
                return f.stop(.heap_item_tag);
            }
        }
        rec.* = .{ .end = 0, .id = id, .shape = @backingInt(Shape.list), .form = 0, .value = first, .extent = n };
        return pos - p;
    }

    fn reference(f: *Framer, p: usize, id: u16, rec: *Record) Stop!usize {
        const o = try f.oid(p + reference_oid_at);
        const form: Form = .{ .wide_oid = o.wide and o.value < narrow_limit };
        rec.* = .{ .end = 0, .id = id, .shape = @backingInt(Shape.reference), .form = @bitCast(form), .value = o.value, .extent = 0 };
        return reference_oid_at + o.len;
    }

    fn number(f: *Framer, p: usize, id: u16, width: u8, flag_set: bool, rec: *Record) Stop!usize {
        const body = f.body;
        if (p + pair_len + width > body.len) return f.stop(.heap_truncated);
        var v: u32 = 0;
        for (body[p + pair_len ..][0..width]) |byte| v = v << 8 | byte;
        if (flag_set) v = flag_set_value;
        const form: Form = .{ .flag_set = flag_set };
        rec.* = .{ .end = 0, .id = id, .shape = @backingInt(Shape.number), .form = @bitCast(form), .value = v, .extent = width };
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
        const span = try f.b.bytes(body[p + head ..][0..len]);
        const form: Form = .{ .long_length = long, .opcode = l == lead.counted_opcode };
        rec.* = .{ .end = 0, .id = id, .shape = @backingInt(Shape.bytes), .form = @bitCast(form), .value = span.at, .extent = span.len };
        return head + len;
    }
};

pub fn frame(b: *Builder, body: []const u8, section: u32, scopes: *std.ArrayList(u32)) error{ OutOfMemory, TooLarge }!void {
    const heap_row: u32 = @intCast(b.heap.items.len);
    if (be32(body, 0) != body.len - length_word) try b.deviate(.heap_length, .heap, heap_row, body[0..length_word]);
    const first: u32 = @intCast(b.record.items.len);
    scopes.clearRetainingCapacity();
    var f: Framer = .{ .b = b, .body = body };
    var p: usize = length_word;
    var stopped = false;
    while (p < body.len) {
        const advanced = step(&f, p, scopes) catch |e| switch (e) {
            error.Stop => {
                stopped = true;
                break;
            },
            else => |other| return other,
        };
        p += advanced;
    }
    const records = b.record.items;
    const end: u32 = @intCast(records.len);
    for (scopes.items) |open| {
        records[open].end = end;
        var form: Form = @bitCast(records[open].form);
        form.unclosed = true;
        records[open].form = @bitCast(form);
    }
    const tail = if (p < body.len) try b.bytes(body[p..]) else rows.Span.empty;
    if (stopped) try b.fault.append(gpa, .{ .section = section, .at = @intCast(p), .reason = @backingInt(f.reason) });
    try b.heap.append(gpa, .{ .section = section, .records_first = first, .records_count = end - first, .tail = tail });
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
        const listed = p + list_items_at <= body.len and isListTag(body[p + list_tag_at]);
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
                rec = .{ .end = 0, .id = id, .shape = @backingInt(Shape.token), .form = 0, .value = l, .extent = 0 };
                len = pair_len;
            }
        } else if (l >= lead.reference_first and l <= lead.reference_last) {
            const reference_form = listed and body[p + list_count_at] == reference_items and body[p + list_tag_at] == tag.oid;
            if (reference_form) {
                len = try f.reference(p, id, &rec);
            } else if (l == lead.reference_strict) {
                const counted_one = p + list_items_at <= body.len and body[p + list_count_at] == reference_items and body[p + list_tag_at] == tag.number;
                return f.stop(if (counted_one) .heap_list_lead else .heap_reference_form);
            } else if (listed) {
                return f.stop(.heap_list_lead);
            } else {
                rec = .{ .end = 0, .id = id, .shape = @backingInt(Shape.token), .form = 0, .value = l, .extent = 0 };
                len = pair_len;
            }
        } else {
            if (listed) return f.stop(.heap_list_lead);
            rec = .{ .end = 0, .id = id, .shape = @backingInt(Shape.token), .form = 0, .value = l, .extent = 0 };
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
    const records = &f.b.record;
    const row: u32 = @intCast(records.items.len);
    rec.end = row + 1;
    try records.append(gpa, rec);
    if (opens(rec.shape)) try scopes.append(gpa, row);
    return len;
}

fn close(f: *Framer, l: u8, id_byte: u8, scopes: *std.ArrayList(u32)) Stop!usize {
    const top = scopes.getLastOrNull() orelse return f.stop(.heap_close_unopened);
    const records = f.b.record.items;
    const open = records[top];
    if (l != lead.close_first | pageOf(open.id) or id_byte != open.id & id_byte_mask) return f.stop(.heap_close_mismatch);
    records[top].end = @intCast(records.len);
    _ = scopes.pop();
    return pair_len;
}

pub fn isWide(value: u32, form: Form) bool {
    return value >= narrow_limit or form.wide_oid;
}

fn oidLen(wide: bool) usize {
    return if (wide) wide_oid_len else narrow_oid_len;
}

pub fn recordLen(rec: Record, items: []const Item) usize {
    const form: Form = @bitCast(rec.form);
    return switch (@as(Shape, @fromBackingInt(rec.shape))) {
        .object => object_oid_at + oidLen(isWide(rec.value, form)),
        .list => blk: {
            if (form.short_list) break :blk list_items_at + short_item_len * @as(usize, rec.extent);
            var len: usize = list_tag_at;
            for (items[rec.value..][0..rec.extent]) |item| len += itemLen(item);
            break :blk len;
        },
        .number => pair_len + rec.extent,
        .bytes => countedHead(rec) + rec.extent,
        .reference => reference_oid_at + oidLen(isWide(rec.value, form)),
        .token => pair_len,
        _ => 0,
    };
}

pub fn itemLen(item: Item) usize {
    return switch (@as(ItemKind, @fromBackingInt(item.kind))) {
        .wide_oid => 1 + wide_oid_len,
        else => long_item_len,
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

pub fn writeRecord(out: []u8, rec: Record, items: []const Item, pool: []const u8) usize {
    const form: Form = @bitCast(rec.form);
    const page = pageOf(rec.id);
    out[1] = @truncate(rec.id);
    switch (@as(Shape, @fromBackingInt(rec.shape))) {
        .object => {
            out[0] = lead.open_first | page;
            out[list_count_at] = object_items;
            out[list_tag_at] = tag.number;
            std.mem.writeInt(u16, out[object_class_at..][0..2], @intCast(rec.extent), .big);
            out[object_oid_tag_at] = tag.oid;
            return object_oid_at + putOid(out, object_oid_at, rec.value, isWide(rec.value, form));
        },
        .list => {
            out[0] = lead.open_first | page;
            out[list_count_at] = @intCast(rec.extent);
            const run = items[rec.value..][0..rec.extent];
            if (form.short_list) {
                out[list_tag_at] = tag.short;
                for (run, 0..) |item, i| std.mem.writeInt(u16, out[list_items_at + i * short_item_len ..][0..2], @intCast(item.value), .big);
                return list_items_at + short_item_len * run.len;
            }
            var pos: usize = list_tag_at;
            for (run) |item| {
                switch (@as(ItemKind, @fromBackingInt(item.kind))) {
                    .number, .number_fa => {
                        out[pos] = if (item.kind == @backingInt(ItemKind.number)) tag.number else tag.number_fa;
                        std.mem.writeInt(u16, out[pos + 1 ..][0..2], @intCast(item.value), .big);
                        pos += long_item_len;
                    },
                    .oid, .wide_oid => {
                        out[pos] = tag.oid;
                        pos += 1 + putOid(out, pos + 1, item.value, item.kind == @backingInt(ItemKind.wide_oid));
                    },
                    _ => unreachable,
                }
            }
            return pos;
        },
        .number => {
            const nibble = ValueNibble.ofWidth(rec.extent, form.flag_set);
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
            const width = LengthWidth.written(rec.extent, form.long_length);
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
            out[list_tag_at] = tag.oid;
            return reference_oid_at + putOid(out, reference_oid_at, rec.value, isWide(rec.value, form));
        },
        .token => {
            out[0] = @intCast(rec.value);
            return pair_len;
        },
        _ => unreachable,
    }
}

pub fn bodyLen(records: []const Record, items: []const Item, tail_len: usize) usize {
    var len: usize = length_word + tail_len;
    for (records) |rec| {
        len += recordLen(rec, items);
        if (opens(rec.shape) and !@as(Form, @bitCast(rec.form)).unclosed) len += pair_len;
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
        if (@as(Form, @bitCast(open.form)).unclosed) continue;
        out[pos] = closeLead(open);
        out[pos + 1] = @truncate(open.id);
        pos += pair_len;
    }
    return pos;
}
