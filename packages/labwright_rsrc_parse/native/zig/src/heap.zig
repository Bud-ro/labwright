const std = @import("std");
const Allocator = std.mem.Allocator;
const bytes = @import("bytes.zig");
const builder = @import("builder.zig");
const t = @import("tables.zig");

pub const min_body_len = 6;
pub const first_record = 4;
pub const zeroed_rows_ahead = 64;
pub const bytes_per_ref_estimate = 80;

pub fn tagWord(kind: t.HeapKind) u32 {
    return switch (kind) {
        .block_diagram => std.mem.readInt(u32, "BDHb", .big),
        .front_panel => std.mem.readInt(u32, "FPHb", .big),
    };
}

pub fn bytesPerObjectEstimate(kind: t.HeapKind) usize {
    return switch (kind) {
        .block_diagram => 32,
        .front_panel => 64,
    };
}

pub const lead = struct {
    pub const marker = 0x02;
    pub const type_descriptor = 0x04;
    pub const close_first = 0x08;
    pub const close_fixed_last = 0x09;
    pub const close_last = 0x0b;
    pub const open_first = 0x10;
    pub const header_last = 0x12;
    pub const open_last = 0x13;
    pub const ref = 0x14;
    pub const ref_mask = 0xfc;
    pub const record = 0xc4;
    pub const counted = 0xc5;
    pub const counted_wide = 0xc6;
    pub const id_page_mask = 0x03;
};

pub const type_tag = struct {
    pub const short = 0xfb;
    pub const oid = 0xfd;
    pub const long = 0xfe;
};

pub const escaped_len = 0xff;
pub const wide_bit = 0x80;
pub const marker_tag = 0xfe;
pub const marker_len = 7;
pub const pair_len = t.min_record_bytes;
pub const counted_header_len = 3;
pub const escaped_header_len = 5;
pub const raw_id_count = 0x400;

pub const header = struct {
    pub const len = t.min_object_bytes;
    pub const wide_len = 13;
    pub const item_count_at = 2;
    pub const item_count = 0x02;
    pub const kind_tag_at = 3;
    pub const kind_at = 4;
    pub const oid_tag_at = 6;
    pub const oid_at = 7;
    pub const wide_oid_at = 9;
};

pub const reference = struct {
    pub const len = 6;
    pub const wide_len = 10;
    pub const item_count_at = 2;
    pub const item_count = 0x01;
    pub const tag_at = 3;
    pub const oid_at = 4;
    pub const wide_oid_at = 6;
};

pub const typed_list = struct {
    pub const count_at = 2;
    pub const tag_at = 3;
    pub const items_at = 4;
    pub const short_item_len = 2;
    pub const item_len = 3;
    pub const wide_item_len = 7;
};

pub const Opcode = enum(u8) {
    description = 0x19,
    size = 0x1f,
    caption = 0x22,
    plot_name = 0x27,
    bounds = 0x2d,
    string_table = 0x2e,
    format_string = 0x74,
    path = 0xa4,
    symbol_name = 0xc4,
    _,
};

pub const GroupTag = struct {
    pub const array_index = 0x15;
    pub const entry = 0x19;
    pub const font_run_list = 0x25;
    pub const selector_range_list = 0x56;
    pub const selector_range_list_alt = 0x57;
    pub const selector_string_pool = 0x58;
};

pub const Raw = struct {
    pub const array_elem_value = 0x019;
    pub const cosm_color_b = 0x021;
    pub const short_text = 0x022;
    pub const content_color = 0x024;
    pub const background_color = 0x028;
    pub const plot_color = 0x02a;
    pub const border_color = 0x02b;
    pub const con_num = 0x044;
    pub const d_idx = 0x04d;
    pub const fg_color = 0x06f;
    pub const format_style = 0x074;
    pub const last_signal_kind = 0x09f;
    pub const node_name = 0x0c4;
    pub const obj_flags = 0x0cb;
    pub const prim_res_id = 0x0ea;
    pub const struct_color = 0x119;
    pub const term_bmps = 0x128;
    pub const term_bounds = 0x129;
    pub const type_desc_index = 0x13a;
    pub const total_bounds = 0x163;
    pub const src_rect = 0x164;
    pub const compressed_wire_table = 0x1e7;
    pub const scale_first = 0x1f5;
    pub const scale_last = 0x1fa;
    pub const std_num_min = 0x220;
    pub const std_num_max = 0x221;
    pub const std_num_inc = 0x222;
    pub const prop_item_name = 0x231;
    pub const select_default_case = 0x254;
    pub const const_value = 0x26c;
    pub const saved_size = 0x275;

    pub const font_run_start = 0x027;
    pub const font_run_font_id = 0x028;
    pub const selector_low = 0x01f;
    pub const selector_high = 0x020;
    pub const selector_low_bound = 0x021;
    pub const selector_high_bound = 0x022;
    pub const selector_frame = 0x023;
};

pub const BdClass = struct {
    pub const text_label: u16 = 0x000a;
    pub const constant: u16 = 0x0013;
    pub const signal: u16 = 0x0017;
    pub const for_loop: u16 = 0x0020;
    pub const while_loop: u16 = 0x0021;
    pub const stacked_sequence: u16 = 0x0029;
    pub const case_structure: u16 = 0x002c;
    pub const primitive: u16 = 0x002f;
    pub const array: u16 = 0x0052;
    pub const cluster: u16 = 0x0053;
    pub const type_definition: u16 = 0x0064;
    pub const call_library: u16 = 0x006a;
    pub const root: u16 = 0x007e;
    pub const flat_sequence: u16 = 0x00ca;
    pub const disable_structure: u16 = 0x00cd;
    pub const event_structure: u16 = 0x00d5;
    pub const timed_loop: u16 = 0x00fb;
    pub const pane: u16 = 0x011c;
    pub const sequence_frame: u16 = 0x0121;
    pub const mathscript_node: u16 = 0x012a;
    pub const in_place_element_structure: u16 = 0x014d;

    pub const structures = [_]u16{
        for_loop,      while_loop,        stacked_sequence, case_structure, array, cluster,        type_definition, root,
        flat_sequence, disable_structure, event_structure,  timed_loop,     pane,  sequence_frame, mathscript_node, in_place_element_structure,
    };

    pub fn hasFrames(class: u16) bool {
        return class == case_structure or class == disable_structure or class == event_structure or class == stacked_sequence;
    }

    pub fn isStructure(class: u16) bool {
        return std.mem.indexOfScalar(u16, &structures, class) != null;
    }
};

pub const FpClass = struct {
    pub const text_label: u16 = 0x000a;
    pub const dco: u16 = 0x0012;
    pub const numeric: u16 = 0x0050;
    pub const enum_ring: u16 = 0x0057;
    pub const graph: u16 = 0x005e;

    pub fn hasNumericRange(class: u16) bool {
        return class == numeric or class == enum_ring;
    }
};

pub const no_default_frame = 255;
pub const rect_payload_len = 8;
pub const transparent = struct {
    pub const word = 0x1;
    pub const flag = 0x01;
    pub const rgb_mask = 0xffffff;
    pub const flag_shift = 24;
};
pub const description_run_min = 6;
pub const path_magic = "PTH0";
pub const path_count_at = 10;
pub const path_components_at = 12;
pub const format_marker = '%';

pub fn rawId(lead_byte: u8, id: u8) u16 {
    return @as(u16, lead_byte & lead.id_page_mask) << 8 | id;
}

pub fn isTypeTag(byte: u8) bool {
    return byte == type_tag.short or byte == type_tag.long or byte == type_tag.oid;
}

fn nibbleValueBytes(nibble: u8) ?u8 {
    return switch (nibble) {
        0x0, 0xe => 0,
        0x2 => 1,
        0x4 => 2,
        0x6 => 3,
        0x8 => 4,
        else => null,
    };
}

fn isAttributeLow(low: u8) bool {
    return low == 4 or low == 5 or low == 6;
}

const fixed_record_len: [256]u8 = table: {
    var lens: [256]u8 = @splat(0);
    for (&lens, 0..) |*len, op| {
        const low = op & 0x0f;
        const high = op >> 4;
        if (op == lead.type_descriptor or op == lead.close_first or op == lead.close_fixed_last) {
            len.* = pair_len;
        } else if (isAttributeLow(low) and high != 0 and high != 1 and high != 0xc) {
            if (nibbleValueBytes(high)) |value_bytes| len.* = pair_len + value_bytes;
        }
    }
    break :table lens;
};

fn typedListLen(body: []const u8, offset: usize) ?usize {
    if (offset + typed_list.items_at > body.len) return null;
    const count: usize = body[offset + typed_list.count_at];
    const tag = body[offset + typed_list.tag_at];
    if (tag == type_tag.short) {
        const end = offset + typed_list.items_at + typed_list.short_item_len * count;
        return if (end <= body.len) end - offset else null;
    }
    if (tag == type_tag.long or tag == type_tag.oid) {
        var pos = offset + typed_list.tag_at;
        for (0..count) |_| {
            const wide = pos + 1 < body.len and body[pos] == type_tag.oid and body[pos + 1] & wide_bit != 0;
            const step: usize = if (wide) typed_list.wide_item_len else typed_list.item_len;
            if (pos + step > body.len) return null;
            pos += step;
        }
        return pos - offset;
    }
    return null;
}

pub fn recordLen(body: []const u8, offset: usize) ?usize {
    if (offset >= body.len) return null;
    const op = body[offset];
    const fixed = fixed_record_len[op];
    if (fixed != 0) return fixed;
    switch (op) {
        lead.record => {
            if (offset + counted_header_len > body.len) return null;
            const len = body[offset + 2];
            if (len != escaped_len) return counted_header_len + @as(usize, len);
            if (offset + escaped_header_len > body.len) return null;
            return escaped_header_len + @as(usize, bytes.be16(body, offset + 3));
        },
        lead.ref => {
            if (offset + typed_list.items_at > body.len or body[offset + reference.item_count_at] != reference.item_count) return null;
            const tag = body[offset + reference.tag_at];
            return if (tag == type_tag.oid or tag == type_tag.long) typedListLen(body, offset) else null;
        },
        lead.marker => return if (offset + 2 <= body.len and body[offset + 1] == marker_tag) marker_len else null,
        lead.counted_wide => if (offset + counted_header_len <= body.len and body[offset + 2] == escaped_len) {
            if (offset + escaped_header_len > body.len) return null;
            return escaped_header_len + @as(usize, bytes.be16(body, offset + 3));
        },
        else => {},
    }
    const low = op & 0x0f;
    const high = op >> 4;
    if (isAttributeLow(low) and high != 0) {
        if (high == 0xc) return if (offset + counted_header_len <= body.len) counted_header_len + @as(usize, body[offset + 2]) else null;
        if (nibbleValueBytes(high)) |value_bytes| return pair_len + @as(usize, value_bytes);
    }
    if (high == 0 or high == 1) {
        if (offset + typed_list.items_at <= body.len and isTypeTag(body[offset + typed_list.tag_at])) return typedListLen(body, offset);
        return pair_len;
    }
    return null;
}

fn headerLen(body: []const u8, offset: usize) usize {
    if (offset + header.len > body.len) return 0;
    if (body[offset + header.item_count_at] != header.item_count or body[offset + header.kind_tag_at] != type_tag.long or
        body[offset + header.oid_tag_at] != type_tag.oid) return 0;
    return if (body[offset + header.oid_at] & wide_bit != 0 and offset + header.wide_len <= body.len) header.wide_len else header.len;
}

const Width = enum {
    u8,
    u16,
    u24,
    rgb,
    flag,
    f64,
    blob,
    rect,
    container,

    fn scalarBytes(width: Width) ?u32 {
        return switch (width) {
            .flag => 0,
            .u8 => 1,
            .u16 => 2,
            .u24 => 3,
            .rgb => 4,
            else => null,
        };
    }

    fn signed(width: Width, value: u32) i32 {
        return switch (width) {
            .u8 => @as(i8, @bitCast(@as(u8, @truncate(value)))),
            .u16 => @as(i16, @bitCast(@as(u16, @truncate(value)))),
            .u24 => @as(i24, @bitCast(@as(u24, @truncate(value)))),
            else => @bitCast(value),
        };
    }
};

const Span = struct { at: u32, len: u32 };

const Attr = struct {
    raw: u16,
    width: Width,
    int: ?u32 = null,
    float: f64 = 0,
    rect: [4]i16 = @splat(0),
    text: ?Span = null,
    flat: ?Span = null,

    fn rgb(attr: Attr) ?u32 {
        const value = attr.int orelse return null;
        if (attr.width.scalarBytes() == null) return null;
        const color = value & transparent.rgb_mask;
        if (value == transparent.word or (color == 0 and value >> transparent.flag_shift == transparent.flag)) return null;
        return color;
    }
};

fn isRectRaw(raw: u16) bool {
    return raw == Raw.term_bounds or raw == Raw.total_bounds or raw == Raw.src_rect or raw == Raw.saved_size;
}

fn isFloatRaw(raw: u16) bool {
    return (raw >= Raw.scale_first and raw <= Raw.scale_last) or (raw >= Raw.std_num_min and raw <= Raw.std_num_inc);
}

fn span(at: usize, len: usize) Span {
    return .{ .at = @intCast(at), .len = @intCast(len) };
}

fn decodeAttr(body: []const u8, offset: usize) ?Attr {
    if (offset + pair_len > body.len) return null;
    const op = body[offset];
    const raw = rawId(op, body[offset + 1]);
    const counted = op == lead.counted or op == lead.counted_wide;

    if (op == lead.counted_wide and offset + counted_header_len <= body.len and raw == Raw.prop_item_name and body[offset + 2] != escaped_len) {
        const len: usize = body[offset + 2];
        if (offset + counted_header_len + len <= body.len) {
            const payload = span(offset + counted_header_len, len);
            return .{ .raw = raw, .width = .blob, .text = payload, .flat = payload };
        }
    }

    if (counted and offset + counted_header_len + rect_payload_len <= body.len and body[offset + 2] == rect_payload_len) {
        const at = offset + counted_header_len;
        if (isRectRaw(raw)) {
            var rect: [4]i16 = undefined;
            for (&rect, 0..) |*edge, i| edge.* = @bitCast(bytes.be16(body, at + 2 * i));
            return .{ .raw = raw, .width = .rect, .rect = rect };
        }
        if (isFloatRaw(raw)) {
            const bits = std.mem.readInt(u64, body[at..][0..8], .big);
            return .{ .raw = raw, .width = .f64, .float = @bitCast(bits), .flat = span(at, rect_payload_len) };
        }
    }

    if (op == lead.counted_wide and offset + escaped_header_len <= body.len and body[offset + 2] == escaped_len) {
        const len: usize = bytes.be16(body, offset + 3);
        const end = offset + escaped_header_len + len;
        if (end <= body.len and len >= 4) {
            const text_len: u64 = bytes.be32(body, offset + escaped_header_len);
            const from = offset + escaped_header_len + 4;
            const to: usize = if (from + text_len <= end) @intCast(from + text_len) else end;
            const printable = bytes.countPrintable(body[from..to]);
            if (to != from and printable * 10 >= (to - from) * 9) {
                return .{ .raw = raw, .width = .blob, .text = span(from, to - from), .flat = span(offset + escaped_header_len, len) };
            }
        }
    }

    if (op == lead.counted_wide and offset + counted_header_len <= body.len and raw == Raw.const_value) {
        const len: usize = body[offset + 2];
        if (len != escaped_len and len != rect_payload_len and len >= 5 and offset + counted_header_len + len <= body.len) {
            const at = offset + counted_header_len;
            const text_len: u64 = bytes.be32(body, at);
            if (text_len >= 1 and text_len + 4 <= len) {
                const slack = len - (text_len + 4);
                const text = body[at + 4 ..][0..@intCast(text_len)];
                if (!(text_len <= 2 and slack >= 8) and bytes.allPrintable(text)) {
                    return .{ .raw = raw, .width = .blob, .text = span(at + 4, text.len), .flat = span(at, len) };
                }
            }
        }
    }

    if (counted) {
        if (offset + counted_header_len > body.len) return null;
        var header_len: usize = counted_header_len;
        var len: usize = body[offset + 2];
        if (op == lead.counted_wide and len == escaped_len) {
            if (offset + escaped_header_len > body.len) return null;
            header_len = escaped_header_len;
            len = bytes.be16(body, offset + 3);
        }
        if (offset + header_len + len > body.len) return null;
        const first: u32 = if (len > 0) body[offset + header_len] else 0;
        return .{ .raw = raw, .width = .container, .int = first, .flat = span(offset + header_len, len) };
    }

    const low = op & 0x0f;
    const high = op >> 4;
    if (!isAttributeLow(low)) return null;
    const value_bytes = nibbleValueBytes(high) orelse return null;
    if (high == 0 and op != lead.type_descriptor and offset + typed_list.items_at <= body.len and isTypeTag(body[offset + typed_list.tag_at])) return null;
    const at = offset + pair_len;
    if (at + value_bytes > body.len) return null;
    const flat: ?Span = if (value_bytes == 0) null else span(at, value_bytes);
    return switch (high) {
        0x0 => .{ .raw = raw, .width = .flag, .int = 0 },
        0x2 => .{ .raw = raw, .width = .u8, .int = body[at], .flat = flat },
        0x4 => .{ .raw = raw, .width = .u16, .int = bytes.be16(body, at), .flat = flat },
        0x6 => .{ .raw = raw, .width = .u24, .int = @as(u32, bytes.be16(body, at)) << 8 | body[at + 2], .flat = flat },
        0x8 => .{ .raw = raw, .width = .rgb, .int = bytes.be32(body, at), .flat = flat },
        else => .{ .raw = raw, .width = .flag, .int = 1 },
    };
}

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
    shared[Raw.background_color] = .background_color;
    shared[Raw.content_color] = .content_color;
    shared[Raw.cosm_color_b] = .cosm_color_b;
    shared[Raw.fg_color] = .fg_color;
    shared[Raw.format_style] = .format_style;
    shared[Raw.obj_flags] = .obj_flags;
    shared[Raw.short_text] = .short_text;
    shared[Raw.type_desc_index] = .type_desc_index;
    var diagram = shared;
    diagram[Raw.compressed_wire_table] = .compressed_wire_table;
    diagram[Raw.const_value] = .const_value;
    diagram[Raw.d_idx] = .d_idx;
    diagram[Raw.last_signal_kind] = .last_signal_kind;
    diagram[Raw.prim_res_id] = .prim_res_id;
    diagram[Raw.select_default_case] = .select_default_case;
    diagram[Raw.struct_color] = .chrome_color;
    diagram[Raw.term_bmps] = .term_bmps;
    diagram[Raw.term_bounds] = .term_bounds;
    var panel = shared;
    panel[Raw.border_color] = .chrome_color;
    panel[Raw.con_num] = .con_num;
    panel[Raw.plot_color] = .plot_color;
    panel[Raw.std_num_max] = .std_num_max;
    panel[Raw.std_num_min] = .std_num_min;
    break :tables .{ diagram, panel };
};

const object_scope = -1;
const no_row = -1;

const Scope = struct {
    row: t.OptionalObjectId,
    tag: i16,
    object: u32,
    top: i32,
    left: i32,
};

const CaptureKind = enum(u8) { font_runs, array_index, selector };

const Capture = struct {
    owner: t.OptionalObjectId = .none,
    depth: u32 = 0,
    first: usize = 0,
    entry: i32 = no_row,
    in_pool: bool = false,
};

fn isDescriptionByte(byte: u8) bool {
    return bytes.isPrintable(byte) or byte == '\t' or byte == '\n' or byte == '\r';
}

fn isTrimmed(byte: u8) bool {
    return byte == ' ' or byte == '\t' or byte == '\n' or byte == '\r';
}

pub fn formatEvidence(format: []const u8) t.TypeEvidence {
    var at: usize = 0;
    while (at < format.len and format[at] != format_marker) at += 1;
    at += 1;
    while (at < format.len) : (at += 1) {
        const byte = format[at];
        if (std.ascii.isAlphabetic(byte)) {
            const integer = byte == 'b' or byte == 'd' or byte == 'o' or byte == 'x' or byte == 'X';
            return .{ .numeric = true, .integer_format = integer };
        }
    }
    return .{ .numeric = true };
}

pub const Walk = struct {
    b: *builder.Builder,
    scopes: std.ArrayList(Scope) = .empty,
    captures: [3]Capture = @splat(.{}),
    active: [3]CaptureKind = undefined,
    active_len: usize = 0,
    zeroed_objects: usize = 0,

    pub fn deinit(walk: *Walk) void {
        walk.scopes.deinit(walk.b.gpa);
        walk.* = undefined;
    }

    fn putBytes(walk: *Walk, text: []const u8) Allocator.Error!u32 {
        const strings = &walk.b.strings;
        const at = strings.items.len;
        try strings.appendSlice(walk.b.gpa, text);
        return @intCast(at);
    }

    fn putPrintable(walk: *Walk, text: []const u8) Allocator.Error!Span {
        const strings = &walk.b.strings;
        const at = strings.items.len;
        try strings.ensureUnusedCapacity(walk.b.gpa, text.len);
        for (text) |byte| {
            if (bytes.isPrintable(byte)) strings.appendAssumeCapacity(byte);
        }
        return span(at, strings.items.len - at);
    }

    fn putText(walk: *Walk, text: []const u8) Allocator.Error!?Span {
        if (text.len == 0) return null;
        var returns = false;
        for (text) |byte| {
            if (byte == '\r') {
                returns = true;
            } else if ((byte < bytes.printable_first and byte != '\t' and byte != '\n') or byte >= bytes.printable_end) {
                return null;
            }
        }
        const strings = &walk.b.strings;
        const at = strings.items.len;
        if (!returns) {
            try strings.appendSlice(walk.b.gpa, text);
            return span(at, text.len);
        }
        try strings.ensureUnusedCapacity(walk.b.gpa, text.len);
        var i: usize = 0;
        while (i < text.len) : (i += 1) {
            if (text[i] == '\r' and i + 1 < text.len and text[i + 1] == '\n') i += 1;
            strings.appendAssumeCapacity(if (text[i] == '\r') '\n' else text[i]);
        }
        return span(at, strings.items.len - at);
    }

    fn putDescription(walk: *Walk, payload: []const u8) Allocator.Error!?Span {
        const strings = &walk.b.strings;
        const gpa = walk.b.gpa;
        const at = strings.items.len;
        if (payload.len != 0) {
            var printable: usize = 0;
            for (payload) |byte| printable += @intFromBool(isDescriptionByte(byte));
            if (printable * 10 >= payload.len * 9) {
                try strings.ensureUnusedCapacity(gpa, payload.len);
                var leading = true;
                for (payload) |byte| {
                    if (!isDescriptionByte(byte) or (leading and isTrimmed(byte))) continue;
                    leading = false;
                    strings.appendAssumeCapacity(byte);
                }
                while (strings.items.len > at and isTrimmed(strings.items[strings.items.len - 1])) strings.items.len -= 1;
                return span(at, strings.items.len - at);
            }
        }
        var runs: usize = 0;
        var i: usize = 0;
        while (i < payload.len) {
            const len: usize = payload[i];
            if (len >= description_run_min and i + 1 + len <= payload.len and allDescription(payload[i + 1 ..][0..len])) {
                try strings.ensureUnusedCapacity(gpa, len + 1);
                if (runs != 0) strings.appendAssumeCapacity('\n');
                strings.appendSliceAssumeCapacity(payload[i + 1 ..][0..len]);
                runs += 1;
                i += 1 + len;
            } else {
                i += 1;
            }
        }
        return if (runs == 0) null else span(at, strings.items.len - at);
    }

    fn allDescription(text: []const u8) bool {
        for (text) |byte| {
            if (!isDescriptionByte(byte)) return false;
        }
        return true;
    }

    fn putPath(walk: *Walk, payload: []const u8) Allocator.Error!?Span {
        if (payload.len < path_components_at or !std.mem.eql(u8, payload[0..path_magic.len], path_magic)) return null;
        const strings = &walk.b.strings;
        const at = strings.items.len;
        const count = bytes.be16(payload, path_count_at);
        var parts: usize = 0;
        var i: usize = path_components_at;
        var component: usize = 0;
        while (component < count and i < payload.len) : (component += 1) {
            const len: usize = payload[i];
            if (i + 1 + len > payload.len) break;
            const part = payload[i + 1 ..][0..len];
            if (!bytes.allPrintable(part)) break;
            try strings.ensureUnusedCapacity(walk.b.gpa, len + 1);
            if (parts != 0) strings.appendAssumeCapacity('/');
            strings.appendSliceAssumeCapacity(part);
            parts += 1;
            i += 1 + len;
        }
        return if (parts == 0) null else span(at, strings.items.len - at);
    }

    fn items(walk: *Walk, o: *const std.MultiArrayList(t.Object).Slice, cur: usize, table: []const u8) Allocator.Error!void {
        const gpa = walk.b.gpa;
        const list = &walk.b.lists.item;
        const strings = &walk.b.strings;
        const first_item = list.len;
        const first_byte = strings.items.len;
        var i: usize = 0;
        while (i < table.len) {
            const len: usize = table[i];
            i += 1;
            if (len == 0) continue;
            if (i + len > table.len or !bytes.allPrintable(table[i..][0..len])) {
                builder.truncate(t.Item, list, first_item);
                strings.items.len = first_byte;
                return;
            }
            const row = try builder.add(t.Item, list, gpa);
            list.items(.text_at)[row] = try walk.putBytes(table[i..][0..len]);
            list.items(.text_len)[row] = @intCast(len);
            i += len;
        }
        if (list.len == first_item) return;
        const detail = try walk.detailRow(o, cur);
        const details = walk.b.lists.object_detail.slice();
        details.items(.items_first)[detail] = @intCast(first_item);
        details.items(.items_count)[detail] = @intCast(list.len - first_item);
    }

    fn rowOf(id: anytype) ?usize {
        return if (id == .none) null else @intCast(@backingInt(id));
    }

    fn boundsRow(walk: *Walk, o: *const std.MultiArrayList(t.Object).Slice, row: usize) Allocator.Error!usize {
        const at = try builder.add(t.ObjectBounds, &walk.b.lists.object_bounds, walk.b.gpa);
        o.items(.bounds)[row] = @fromBackingInt(@intCast(at));
        return at;
    }

    fn colorRow(walk: *Walk, o: *const std.MultiArrayList(t.Object).Slice, row: usize) Allocator.Error!usize {
        if (rowOf(o.items(.color)[row])) |at| return at;
        const at = try builder.add(t.ObjectColor, &walk.b.lists.object_color, walk.b.gpa);
        o.items(.color)[row] = @fromBackingInt(@intCast(at));
        return at;
    }

    fn colorFields(walk: *Walk, o: *const std.MultiArrayList(t.Object).Slice, row: usize) t.ObjectColorFields {
        const at = rowOf(o.items(.color)[row]) orelse return .{};
        return walk.b.lists.object_color.items(.present)[at];
    }

    fn detailRow(walk: *Walk, o: *const std.MultiArrayList(t.Object).Slice, row: usize) Allocator.Error!usize {
        if (rowOf(o.items(.detail)[row])) |at| return at;
        const at = try builder.add(t.ObjectDetail, &walk.b.lists.object_detail, walk.b.gpa);
        o.items(.detail)[row] = @fromBackingInt(@intCast(at));
        return at;
    }

    fn detailFields(walk: *Walk, o: *const std.MultiArrayList(t.Object).Slice, row: usize) t.ObjectDetailFields {
        const at = rowOf(o.items(.detail)[row]) orelse return .{};
        return walk.b.lists.object_detail.items(.present)[at];
    }

    fn hasTextRuns(walk: *Walk, o: *const std.MultiArrayList(t.Object).Slice, row: usize) bool {
        const at = rowOf(o.items(.detail)[row]) orelse return false;
        return walk.b.lists.object_detail.items(.text_runs_count)[at] != 0;
    }

    fn hasItems(walk: *Walk, o: *const std.MultiArrayList(t.Object).Slice, row: usize) bool {
        const at = rowOf(o.items(.detail)[row]) orelse return false;
        return walk.b.lists.object_detail.items(.items_count)[at] != 0;
    }

    fn capture(walk: *Walk, kind: CaptureKind) *Capture {
        return &walk.captures[@backingInt(kind)];
    }

    fn captureLen(walk: *Walk, kind: CaptureKind, in_pool: bool) usize {
        return switch (kind) {
            .font_runs => walk.b.lists.text_run.len,
            .array_index => walk.b.lists.selector_range.len,
            .selector => if (in_pool) walk.b.lists.selector_string.len else walk.b.lists.selector_range.len,
        };
    }

    fn openCapture(walk: *Walk, kind: CaptureKind, tag: u8) Allocator.Error!void {
        const c = walk.capture(kind);
        if (c.depth != 2 or kind == .array_index or c.in_pool or tag != GroupTag.entry) return;
        const gpa = walk.b.gpa;
        c.entry = @intCast(switch (kind) {
            .font_runs => try builder.add(t.TextRun, &walk.b.lists.text_run, gpa),
            else => try builder.add(t.SelectorRange, &walk.b.lists.selector_range, gpa),
        });
    }

    fn abandon(walk: *Walk, kind: CaptureKind) void {
        const c = walk.capture(kind);
        switch (kind) {
            .font_runs => builder.truncate(t.TextRun, &walk.b.lists.text_run, c.first),
            .selector => if (c.in_pool) {
                builder.truncate(t.SelectorString, &walk.b.lists.selector_string, c.first);
            } else {
                builder.truncate(t.SelectorRange, &walk.b.lists.selector_range, c.first);
            },
            .array_index => {},
        }
    }

    fn closeCapture(walk: *Walk, kind: CaptureKind, o: *const std.MultiArrayList(t.Object).Slice) Allocator.Error!void {
        const c = walk.capture(kind);
        if (c.depth == 1) c.entry = no_row;
        if (c.depth != 0) return;
        const owner = rowOf(c.owner).?;
        switch (kind) {
            .font_runs => {
                const len = walk.b.lists.text_run.len;
                if (len == c.first or walk.hasTextRuns(o, owner)) return walk.abandon(kind);
                const detail = try walk.detailRow(o, owner);
                const details = walk.b.lists.object_detail.slice();
                details.items(.text_runs_first)[detail] = @intCast(c.first);
                details.items(.text_runs_count)[detail] = @intCast(len - c.first);
            },
            .selector => {
                const frames = walk.b.lists.bd_frames.slice();
                const payload: usize = @intCast(o.items(.payload)[owner]);
                if (c.in_pool) {
                    if (frames.items(.selector_strings_count)[payload] != 0) return walk.abandon(kind);
                    frames.items(.selector_strings_first)[payload] = @intCast(c.first);
                    frames.items(.selector_strings_count)[payload] = @intCast(walk.b.lists.selector_string.len - c.first);
                } else {
                    if (frames.items(.selector_ranges_count)[payload] != 0) return walk.abandon(kind);
                    frames.items(.selector_ranges_first)[payload] = @intCast(c.first);
                    frames.items(.selector_ranges_count)[payload] = @intCast(walk.b.lists.selector_range.len - c.first);
                }
            },
            .array_index => {},
        }
    }

    fn captured(walk: *Walk, kind: CaptureKind, o: *const std.MultiArrayList(t.Object).Slice, body: []const u8, offset: usize, record_len: usize) Allocator.Error!bool {
        const c = walk.capture(kind);
        const pool = kind == .selector and c.in_pool;
        const pool_record = pool and body[offset] == lead.record;
        const attr: ?Attr = if (pool_record) null else decodeAttr(body, offset);
        const value: ?u32 = if (attr) |a| a.int else null;
        if (pool) {
            var from = offset + pair_len;
            var to = from;
            if (pool_record) {
                from = offset + counted_header_len;
                if (from > body.len) return false;
                to = from + body[offset + 2];
                if (to - offset > record_len or to > body.len) return false;
            } else {
                if (value == null) return false;
                to = from + (attr.?.width.scalarBytes() orelse 0);
                while (from < to and body[from] == 0) from += 1;
            }
            const list = &walk.b.lists.selector_string;
            const row = try builder.add(t.SelectorString, list, walk.b.gpa);
            list.items(.text_at)[row] = try walk.putBytes(body[from..to]);
            list.items(.text_len)[row] = @intCast(to - from);
            return true;
        }
        const number = value orelse return false;
        if (kind != .array_index and c.entry < 0) return false;
        const raw = attr.?.raw;
        switch (kind) {
            .array_index => {
                if (raw != Raw.array_elem_value) return false;
                const owner = rowOf(c.owner).?;
                const detail = try walk.detailRow(o, owner);
                const details = walk.b.lists.object_detail.slice();
                details.items(.array_index)[detail] = number;
                details.items(.present)[detail].array_index = true;
            },
            .font_runs => {
                const entry: usize = @intCast(c.entry);
                const runs = walk.b.lists.text_run.slice();
                switch (raw) {
                    Raw.font_run_start => runs.items(.start)[entry] = number,
                    Raw.font_run_font_id => runs.items(.font_id)[entry] = number,
                    else => return false,
                }
            },
            .selector => {
                const entry: usize = @intCast(c.entry);
                const ranges = walk.b.lists.selector_range.slice();
                switch (raw) {
                    Raw.selector_low => ranges.items(.low)[entry] = attr.?.width.signed(number),
                    Raw.selector_high => ranges.items(.high)[entry] = attr.?.width.signed(number),
                    Raw.selector_low_bound => ranges.items(.low_bound)[entry] = number,
                    Raw.selector_high_bound => ranges.items(.high_bound)[entry] = number,
                    Raw.selector_frame => ranges.items(.frame)[entry] = number,
                    else => return false,
                }
            },
        }
        return true;
    }

    fn payloadOf(walk: *Walk, kind: t.HeapKind, class: u16) Allocator.Error!i32 {
        const lists = &walk.b.lists;
        const gpa = walk.b.gpa;
        const row = switch (kind) {
            .block_diagram => switch (class) {
                BdClass.constant => try builder.add(t.BdConstant, &lists.bd_constant, gpa),
                BdClass.case_structure, BdClass.disable_structure, BdClass.event_structure, BdClass.stacked_sequence => try builder.add(t.BdFrames, &lists.bd_frames, gpa),
                BdClass.signal => try builder.add(t.BdSignal, &lists.bd_signal, gpa),
                BdClass.primitive => try builder.add(t.BdPrimitive, &lists.bd_primitive, gpa),
                BdClass.call_library => try builder.add(t.BdForeignCall, &lists.bd_foreign_call, gpa),
                else => return no_row,
            },
            .front_panel => switch (class) {
                FpClass.numeric, FpClass.enum_ring => try builder.add(t.FpNumericRange, &lists.fp_numeric_range, gpa),
                FpClass.graph => try builder.add(t.FpGraph, &lists.fp_graph, gpa),
                else => return no_row,
            },
        };
        return @intCast(row);
    }

    pub fn heap(walk: *Walk, body: []const u8, kind: t.HeapKind, section_row: usize) Allocator.Error!void {
        const gpa = walk.b.gpa;
        const lists = &walk.b.lists;
        const bd = kind == .block_diagram;
        const attributes = &attributes_of[@backingInt(kind)];
        const first_object = lists.object.len;
        var o = lists.object.slice();
        walk.scopes.clearRetainingCapacity();
        var next: usize = first_record;
        while (next < body.len) {
            const offset = next;
            const step = recordLen(body, offset) orelse break;
            if (offset + step > body.len) break;
            next = offset + step;
            const lead_byte = body[offset];
            const depth = walk.scopes.items.len;
            const cur: t.OptionalObjectId = if (depth == 0) .none else walk.scopes.items[depth - 1].row;
            if (lead_byte >= lead.open_first and lead_byte <= lead.open_last) {
                const header_len = if (lead_byte <= lead.header_last) headerLen(body, offset) else 0;
                if (header_len != 0) {
                    const row = lists.object.len;
                    if (row == walk.zeroed_objects) {
                        if (row == lists.object.capacity) {
                            try builder.grow(t.Object, &lists.object, gpa, 1);
                            o = lists.object.slice();
                        }
                        walk.zeroed_objects = @min(row + zeroed_rows_ahead, lists.object.capacity);
                        builder.zeroRows(t.Object, &lists.object, row, walk.zeroed_objects);
                    }
                    lists.object.len = row + 1;
                    o.len = row + 1;
                    const class = bytes.be16(body, offset + header.kind_at);
                    o.items(.oid)[row] = if (header_len == header.wide_len)
                        bytes.be32(body, offset + header.wide_oid_at)
                    else
                        bytes.be16(body, offset + header.oid_at);
                    o.items(.class_code)[row] = class;
                    o.items(.offset)[row] = @intCast(offset);
                    o.items(.parent)[row] = cur;
                    o.items(.payload)[row] = try walk.payloadOf(kind, class);
                    o.items(.bounds)[row] = .none;
                    o.items(.color)[row] = .none;
                    o.items(.detail)[row] = .none;
                    const origin: [2]i32 = if (cur == .none) .{ 0, 0 } else origin: {
                        const owner = walk.scopes.items[walk.scopes.items[depth - 1].object];
                        break :origin .{ owner.top, owner.left };
                    };
                    try walk.scopes.append(gpa, .{ .row = @fromBackingInt(@intCast(row)), .tag = object_scope, .object = @intCast(depth), .top = origin[0], .left = origin[1] });
                    continue;
                }
                if (offset + typed_list.items_at <= body.len and isTypeTag(body[offset + typed_list.tag_at])) {
                    const group_tag = body[offset + 1];
                    const object: u32 = if (depth == 0) 0 else walk.scopes.items[depth - 1].object;
                    try walk.scopes.append(gpa, .{ .row = cur, .tag = group_tag, .object = object, .top = 0, .left = 0 });
                    for (walk.active[0..walk.active_len]) |active| {
                        walk.capture(active).depth += 1;
                        try walk.openCapture(active, group_tag);
                    }
                    const class = o.items(.class_code)[rowOf(cur) orelse continue];
                    var in_pool = false;
                    const chosen: CaptureKind = if (group_tag == GroupTag.font_run_list)
                        .font_runs
                    else if (bd and class == BdClass.case_structure and (group_tag == GroupTag.selector_range_list or
                        group_tag == GroupTag.selector_range_list_alt or group_tag == GroupTag.selector_string_pool))
                    selector: {
                        in_pool = group_tag == GroupTag.selector_string_pool;
                        break :selector .selector;
                    } else if (bd and group_tag == GroupTag.array_index and class == BdClass.array)
                        .array_index
                    else
                        continue;
                    const c = walk.capture(chosen);
                    if (c.owner != .none) continue;
                    c.* = .{ .owner = cur, .depth = 1, .entry = no_row, .in_pool = in_pool, .first = walk.captureLen(chosen, in_pool) };
                    walk.active[walk.active_len] = chosen;
                    walk.active_len += 1;
                    continue;
                }
            }
            if (lead_byte >= lead.close_first and lead_byte <= lead.close_last) {
                if (depth == 0) continue;
                const closed = walk.scopes.pop().?;
                if (closed.tag == object_scope) {
                    o.items(.end)[rowOf(closed.row).?] = @intCast(next);
                    continue;
                }
                var i: usize = 0;
                while (i < walk.active_len) {
                    const active = walk.active[i];
                    const c = walk.capture(active);
                    c.depth -= 1;
                    try walk.closeCapture(active, &o);
                    if (c.depth == 0) {
                        c.owner = .none;
                        std.mem.copyForwards(CaptureKind, walk.active[i .. walk.active_len - 1], walk.active[i + 1 .. walk.active_len]);
                        walk.active_len -= 1;
                    } else {
                        i += 1;
                    }
                }
                continue;
            }
            const row = rowOf(cur) orelse continue;
            if (walk.active_len != 0) {
                var consumed = false;
                for (walk.active[0..walk.active_len]) |active| {
                    if (walk.capture(active).owner == cur and try walk.captured(active, &o, body, offset, step)) {
                        consumed = true;
                        break;
                    }
                }
                if (consumed) continue;
            }
            if (lead_byte == lead.record) {
                const start = offset + @as(usize, if (body[offset + 2] == escaped_len) escaped_header_len else counted_header_len);
                const payload = body[start..next];
                const evidence = &o.items(.type_evidence)[row];
                const class = o.items(.class_code)[row];
                const opcode: Opcode = @fromBackingInt(@intCast(body[offset + 1]));
                switch (opcode) {
                    .bounds => if (o.items(.bounds)[row] == .none and payload.len == rect_payload_len) {
                        const top: i16 = @bitCast(bytes.be16(payload, 0));
                        const left: i16 = @bitCast(bytes.be16(payload, 2));
                        const bottom: i16 = @bitCast(bytes.be16(payload, 4));
                        const right: i16 = @bitCast(bytes.be16(payload, 6));
                        const at = try walk.boundsRow(&o, row);
                        const placed = lists.object_bounds.slice();
                        placed.items(.bounds_top)[at] = top;
                        placed.items(.bounds_left)[at] = left;
                        placed.items(.bounds_bottom)[at] = bottom;
                        placed.items(.bounds_right)[at] = right;
                        placed.items(.offset)[at] = @intCast(start);
                        const owner = &walk.scopes.items[walk.scopes.items[depth - 1].object];
                        owner.top +%= top;
                        owner.left +%= left;
                        placed.items(.abs_bounds_top)[at] = owner.top;
                        placed.items(.abs_bounds_left)[at] = owner.left;
                        placed.items(.abs_bounds_bottom)[at] = owner.top +% bottom -% top;
                        placed.items(.abs_bounds_right)[at] = owner.left +% right -% left;
                    },
                    .caption => if (!walk.detailFields(&o, row).label) {
                        if (try walk.putText(payload)) |text| {
                            const at = try walk.detailRow(&o, row);
                            const details = lists.object_detail.slice();
                            details.items(.label_at)[at] = text.at;
                            details.items(.label_len)[at] = text.len;
                            details.items(.label_offset)[at] = @intCast(offset);
                            details.items(.label_length)[at] = @intCast(step);
                            details.items(.present)[at].label = true;
                            details.items(.present)[at].label_record = true;
                        }
                    },
                    .size => o.items(.term_count)[row] += 1,
                    .format_string => if (!evidence.numeric) {
                        const found = formatEvidence(payload);
                        evidence.numeric = true;
                        evidence.integer_format = evidence.integer_format or found.integer_format;
                    },
                    .string_table => {
                        evidence.enum_ring = true;
                        if (!walk.hasItems(&o, row)) try walk.items(&o, row, payload);
                    },
                    .description => if (!walk.detailFields(&o, row).help_text) {
                        if (try walk.putDescription(payload)) |text| {
                            const at = try walk.detailRow(&o, row);
                            const details = lists.object_detail.slice();
                            details.items(.help_text_at)[at] = text.at;
                            details.items(.help_text_len)[at] = text.len;
                            details.items(.present)[at].help_text = true;
                        }
                    },
                    .path => {
                        evidence.path = true;
                        if (bd and class == BdClass.call_library) {
                            const call = lists.bd_foreign_call.slice();
                            const at: usize = @intCast(o.items(.payload)[row]);
                            if (!call.items(.present)[at].library_path) {
                                if (try walk.putPath(payload)) |text| {
                                    call.items(.library_path_at)[at] = text.at;
                                    call.items(.library_path_len)[at] = text.len;
                                    call.items(.present)[at].library_path = true;
                                }
                            }
                        }
                    },
                    .symbol_name => {
                        evidence.cln_node = true;
                        if (bd and class == BdClass.call_library) {
                            const call = lists.bd_foreign_call.slice();
                            const at: usize = @intCast(o.items(.payload)[row]);
                            if (!call.items(.present)[at].entry_point) {
                                if (try walk.putText(payload)) |text| {
                                    call.items(.entry_point_at)[at] = text.at;
                                    call.items(.entry_point_len)[at] = text.len;
                                    call.items(.present)[at].entry_point = true;
                                }
                            }
                        }
                    },
                    .plot_name => if (!bd and class == FpClass.graph) {
                        if (try walk.putText(payload)) |text| {
                            const graph: u32 = @intCast(o.items(.payload)[row]);
                            const names = &lists.plot_name;
                            const at = try builder.add(t.PlotName, names, gpa);
                            names.items(.owner)[at] = @fromBackingInt(@intCast(graph));
                            names.items(.text_at)[at] = text.at;
                            names.items(.text_len)[at] = text.len;
                            lists.fp_graph.items(.plot_names_count)[graph] += 1;
                        }
                    },
                    _ => {},
                }
            } else if (lead_byte & lead.ref_mask == lead.ref) {
                if (offset + reference.len <= body.len and body[offset + reference.item_count_at] == reference.item_count and
                    body[offset + reference.tag_at] == type_tag.oid)
                {
                    const wide = body[offset + reference.oid_at] & wide_bit != 0;
                    if (!wide or offset + reference.wide_len <= body.len) {
                        const refs = &lists.ref;
                        const at = try builder.add(t.Ref, refs, gpa);
                        refs.items(.owner)[at] = @fromBackingInt(@intCast(row));
                        refs.items(.kind)[at] = rawId(lead_byte, body[offset + 1]);
                        refs.items(.target)[at] = if (wide)
                            bytes.be32(body, offset + reference.wide_oid_at)
                        else
                            bytes.be16(body, offset + reference.oid_at);
                        o.items(.refs_end)[row] += 1;
                    }
                }
            } else if (offset + 1 < body.len) {
                const which = attributes[rawId(lead_byte, body[offset + 1])];
                if (which == .none) continue;
                const attr = decodeAttr(body, offset) orelse continue;
                try walk.attribute(&o, row, which, attr, body, bd);
            }
        }

        for (walk.active[0..walk.active_len]) |active| {
            walk.abandon(active);
            walk.capture(active).owner = .none;
        }
        walk.active_len = 0;
        for (o.items(.end)[first_object..]) |*end| {
            if (end.* == 0) end.* = @intCast(body.len);
        }
        const heaps = &lists.heap;
        const heap_row = try builder.add(t.Heap, heaps, gpa);
        heaps.items(.section)[heap_row] = @fromBackingInt(@intCast(section_row));
        heaps.items(.kind)[heap_row] = kind;
        heaps.items(.objects_first)[heap_row] = @intCast(first_object);
        heaps.items(.objects_count)[heap_row] = @intCast(lists.object.len - first_object);
    }

    fn attribute(walk: *Walk, o: *const std.MultiArrayList(t.Object).Slice, row: usize, which: Attribute, attr: Attr, body: []const u8, bd: bool) Allocator.Error!void {
        const lists = &walk.b.lists;
        const present = &o.items(.present)[row];
        const class = o.items(.class_code)[row];
        const payload_row = o.items(.payload)[row];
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
                const value = attr.rgb() orelse return;
                const fields = walk.colorFields(o, row);
                const known = switch (which) {
                    .background_color => fields.bg_rgb,
                    .fg_color => fields.fg_rgb,
                    .content_color => fields.content_rgb,
                    else => fields.chrome_rgb,
                };
                if (known) return;
                const at = try walk.colorRow(o, row);
                const colors = lists.object_color.slice();
                const set = &colors.items(.present)[at];
                switch (which) {
                    .background_color => {
                        set.bg_rgb = true;
                        colors.items(.bg_rgb)[at] = value;
                    },
                    .fg_color => {
                        set.fg_rgb = true;
                        colors.items(.fg_rgb)[at] = value;
                    },
                    .content_color => {
                        set.content_rgb = true;
                        colors.items(.content_rgb)[at] = value;
                    },
                    else => {
                        set.chrome_rgb = true;
                        colors.items(.chrome_rgb)[at] = value;
                    },
                }
            },
            .cosm_color_b => {
                const value = attr.int orelse return;
                if (class != if (bd) BdClass.text_label else FpClass.text_label) return;
                if (walk.detailFields(o, row).label_mode_word) return;
                const at = try walk.detailRow(o, row);
                const details = lists.object_detail.slice();
                details.items(.present)[at].label_mode_word = true;
                details.items(.label_mode_word)[at] = value;
            },
            .short_text => {
                const flat = attr.flat orelse return;
                if (attr.int == null or attr.width.scalarBytes() == null) return;
                const text = body[flat.at..][0..flat.len];
                if (!bytes.allPrintable(text) or walk.detailFields(o, row).label) return;
                const at = try walk.detailRow(o, row);
                const put = try walk.putBytes(text);
                const details = lists.object_detail.slice();
                details.items(.present)[at].label = true;
                details.items(.label_at)[at] = put;
                details.items(.label_len)[at] = flat.len;
            },
            .format_style => {
                const flat = attr.flat orelse return;
                const text = body[flat.at..][0..flat.len];
                if (text.len == 0 or text[0] != format_marker or !bytes.allPrintable(text)) return;
                if (walk.detailFields(o, row).display_format) return;
                const at = try walk.detailRow(o, row);
                const put = try walk.putBytes(text);
                const details = lists.object_detail.slice();
                details.items(.present)[at].display_format = true;
                details.items(.display_format_at)[at] = put;
                details.items(.display_format_len)[at] = flat.len;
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
                if (walk.detailFields(o, row).term_bmp) return;
                const at = try walk.detailRow(o, row);
                const details = lists.object_detail.slice();
                details.items(.present)[at].term_bmp = true;
                details.items(.term_bmp)[at] = value;
            },
            .con_num => {
                const value = attr.int orelse return;
                if (class != FpClass.dco or walk.detailFields(o, row).con_num) return;
                const at = try walk.detailRow(o, row);
                const details = lists.object_detail.slice();
                details.items(.present)[at].con_num = true;
                details.items(.con_num)[at] = value;
            },
            .const_value => {
                if (class != BdClass.constant) return;
                const at: usize = @intCast(payload_row);
                const constant = lists.bd_constant.slice();
                const fields = &constant.items(.present)[at];
                if (attr.text) |source| {
                    const text = body[source.at..][0..source.len];
                    if (bytes.countPrintable(text) != 0 and !fields.text) {
                        fields.text = true;
                        const put = try walk.putPrintable(text);
                        constant.items(.text_at)[at] = put.at;
                        constant.items(.text_len)[at] = put.len;
                    }
                }
                if (fields.raw) return;
                constant.items(.scalar)[at] = @intFromBool(attr.width.scalarBytes() != null);
                const flat = attr.flat orelse return;
                constant.items(.raw_at)[at] = flat.at;
                constant.items(.raw_len)[at] = flat.len;
                fields.raw = true;
            },
            .prim_res_id => {
                const value = attr.int orelse return;
                if (class != BdClass.primitive or attr.width != .u16) return;
                const at: usize = @intCast(payload_row);
                const primitive = lists.bd_primitive.slice();
                if (primitive.items(.present)[at].prim_res_id) return;
                primitive.items(.present)[at].prim_res_id = true;
                primitive.items(.prim_res_id)[at] = @intCast(value);
            },
            .d_idx => {
                const value = attr.int orelse return;
                if (!BdClass.hasFrames(class)) return;
                const at: usize = @intCast(payload_row);
                const frames = lists.bd_frames.slice();
                if (frames.items(.present)[at].d_idx) return;
                frames.items(.present)[at].d_idx = true;
                frames.items(.d_idx)[at] = value;
            },
            .select_default_case => {
                const value = attr.int orelse return;
                if (class != BdClass.case_structure or value == no_default_frame) return;
                const at: usize = @intCast(payload_row);
                const frames = lists.bd_frames.slice();
                if (frames.items(.present)[at].default_frame) return;
                frames.items(.present)[at].default_frame = true;
                frames.items(.default_frame)[at] = value;
            },
            .compressed_wire_table => {
                const flat = attr.flat orelse return;
                if (class != BdClass.signal) return;
                const at: usize = @intCast(payload_row);
                const signal = lists.bd_signal.slice();
                if (signal.items(.present)[at].wire_table) return;
                signal.items(.present)[at].wire_table = true;
                signal.items(.wire_table_at)[at] = flat.at;
                signal.items(.wire_table_len)[at] = flat.len;
            },
            .last_signal_kind => {
                const value = attr.int orelse return;
                if (class != BdClass.signal or value > std.math.maxInt(u16)) return;
                const at: usize = @intCast(payload_row);
                const signal = lists.bd_signal.slice();
                if (signal.items(.present)[at].last_signal_kind) return;
                signal.items(.present)[at].last_signal_kind = true;
                signal.items(.last_signal_kind)[at] = @intCast(value);
            },
            .std_num_min, .std_num_max => {
                if (!FpClass.hasNumericRange(class) or attr.width != .f64) return;
                const at: usize = @intCast(payload_row);
                const range = lists.fp_numeric_range.slice();
                const fields = &range.items(.present)[at];
                if (which == .std_num_min) {
                    if (fields.min) return;
                    fields.min = true;
                    range.items(.min)[at] = attr.float;
                } else {
                    if (fields.max) return;
                    fields.max = true;
                    range.items(.max)[at] = attr.float;
                }
            },
            .plot_color => {
                const value = attr.rgb() orelse return;
                if (class != FpClass.graph) return;
                const graph: u32 = @intCast(payload_row);
                const colors = &lists.plot_color;
                const at = try builder.add(t.PlotColor, colors, walk.b.gpa);
                colors.items(.owner)[at] = @fromBackingInt(@intCast(graph));
                colors.items(.rgb)[at] = value;
                lists.fp_graph.items(.plot_colors_count)[graph] += 1;
            },
        }
    }
};

fn group(comptime Row: type, comptime Owner: type, gpa: Allocator, list: *std.MultiArrayList(Row), first: []u32, count: []const u32) Allocator.Error!void {
    var at: u32 = 0;
    for (first, count) |*start, n| {
        start.* = at;
        at += n;
    }
    if (list.len == 0) return;
    var grouped: std.MultiArrayList(Row) = .empty;
    try grouped.setCapacity(gpa, list.len);
    grouped.len = list.len;
    const from = list.slice();
    const to = grouped.slice();
    const owners: []const Owner = from.items(.owner);
    inline for (comptime builder.fieldNames(Row)) |name| {
        const column = @field(std.MultiArrayList(Row).Field, name);
        const source = from.items(column);
        const target = to.items(column);
        for (owners, source) |owner, value| {
            const slot = &first[@backingInt(owner)];
            target[slot.*] = value;
            slot.* += 1;
        }
        for (first, count) |*start, n| start.* -= n;
    }
    list.deinit(gpa);
    list.* = grouped;
}

fn groupRefs(gpa: Allocator, list: *std.MultiArrayList(t.Ref), ends: []u32) Allocator.Error!void {
    var at: u32 = 0;
    for (ends) |*end| {
        const count = end.*;
        end.* = at;
        at += count;
    }
    if (list.len == 0) return;
    var grouped: std.MultiArrayList(t.Ref) = .empty;
    try grouped.setCapacity(gpa, list.len);
    grouped.len = list.len;
    const from = list.slice();
    const to = grouped.slice();
    for (from.items(.owner), from.items(.kind), from.items(.target)) |owner, kind, target| {
        const slot = &ends[@backingInt(owner)];
        to.items(.owner)[slot.*] = owner;
        to.items(.kind)[slot.*] = kind;
        to.items(.target)[slot.*] = target;
        slot.* += 1;
    }
    list.deinit(gpa);
    list.* = grouped;
}

pub fn walkHeaps(b: *builder.Builder, file: []const u8) Allocator.Error!void {
    const lists = &b.lists;
    const sections = lists.section.slice();
    const own: usize = if (lists.container.len == 0) sections.len else lists.container.items(.own_sections)[0];
    const kinds = [_]t.HeapKind{ .block_diagram, .front_panel };
    var budget: u64 = @min(@as(u64, file.len) + b.inflated.len, std.math.maxInt(u32));
    var heap_bytes: usize = 0;
    var object_estimate: usize = 0;
    for (kinds) |kind| {
        var kind_bytes: usize = 0;
        for (sections.items(.tag)[0..own], sections.items(.body_len)[0..own]) |tag, len| {
            if (tag == tagWord(kind)) kind_bytes +|= len;
        }
        kind_bytes = @intCast(@min(kind_bytes, budget));
        heap_bytes +|= kind_bytes;
        object_estimate +|= kind_bytes / bytesPerObjectEstimate(kind);
    }
    if (heap_bytes == 0) return;
    try builder.grow(t.Object, &lists.object, b.gpa, object_estimate);
    try builder.reserve(t.Ref, &lists.ref, b.gpa, heap_bytes / bytes_per_ref_estimate);
    var walk: Walk = .{ .b = b };
    defer walk.deinit();
    for (kinds) |kind| {
        for (0..own) |row| {
            const len = sections.items(.body_len)[row];
            if (sections.items(.tag)[row] != tagWord(kind) or len < min_body_len or len > budget) continue;
            budget -= len;
            const arena = if (sections.items(.compressed)[row] != 0) b.inflated else file;
            try walk.heap(arena[sections.items(.body_at)[row]..][0..len], kind, row);
        }
    }
    try groupRefs(b.gpa, &lists.ref, lists.object.items(.refs_end));
    const graphs = lists.fp_graph.slice();
    try group(t.PlotName, t.FpGraphId, b.gpa, &lists.plot_name, graphs.items(.plot_names_first), graphs.items(.plot_names_count));
    try group(t.PlotColor, t.FpGraphId, b.gpa, &lists.plot_color, graphs.items(.plot_colors_first), graphs.items(.plot_colors_count));
}
