//! DRAFT: Reads and writes a type pool: a count, the type descriptors and the top-level list, into
//! `type_pool`, `type`, `word` and `text` rows. Also names the type codes, refnum kinds and measure
//! flavors, and holds the byte readers and output buffer that the other section readers share.

const be16 = @import("bytes.zig").be16;
const be32 = @import("bytes.zig").be32;
const Builder = @import("../Builder.zig");
const declarations = @import("../declarations.zig");
const lw = @import("../labwright_rsrc.zig");
const rules = @import("../rules.zig");
const schema = @import("../schema.zig");
const std = @import("std");
const BytesSpan = lw.Span(.bytes);
const Type = lw.Stored.Type;
const Shape = lw.Stored.Type.Shape;
const Grammar = lw.Stored.TypePool.Grammar;

pub const pre86_inline = Grammar.@"inline";

/// DRAFT: The magic of each form of a path record; the first is the form most paths take.
pub const path_magics = [_]*const [4]u8{ "PTH0", "PTH1", "PTH2" };
pub const path_magic = path_magics[0];

/// DRAFT: The layout of a path record: its magic, the length of its body, then the body, whose base and
/// component count head its counted components.
pub const path = struct {
    pub const length_at = 4;
    pub const body_at = 8;
    /// DRAFT: Offsets within the body.
    pub const base_at = 0;
    pub const count_at = 2;
    pub const components_at = 4;
};

/// DRAFT: The most typedefs a walk follows from a type to the type it names.
pub const typedef_depth = 8;

/// DRAFT: Whether `bytes` are the magic of a form of a path record.
pub fn isPathMagic(bytes: *const [4]u8) bool {
    for (path_magics) |m| if (std.mem.eql(u8, bytes, m)) return true;
    return false;
}

pub const Code = enum(u8) {
    void_type = 0x00,
    i8 = 0x01,
    i16 = 0x02,
    i32 = 0x03,
    i64 = 0x04,
    u8 = 0x05,
    u16 = 0x06,
    u32 = 0x07,
    u64 = 0x08,
    sgl = 0x09,
    dbl = 0x0a,
    ext = 0x0b,
    complex_sgl = 0x0c,
    complex_dbl = 0x0d,
    complex_ext = 0x0e,
    enum_u8 = 0x15,
    enum_u16 = 0x16,
    enum_u32 = 0x17,
    unit_sgl = 0x19,
    unit_dbl = 0x1a,
    unit_ext = 0x1b,
    unit_complex_sgl = 0x1c,
    unit_complex_dbl = 0x1d,
    unit_complex_ext = 0x1e,
    boolean_u16 = 0x20,
    boolean = 0x21,
    string = 0x30,
    path = 0x32,
    picture = 0x33,
    c_string = 0x34,
    pascal_string = 0x35,
    tag = 0x37,
    sub_string = 0x3f,
    array = 0x40,
    array_data_pointer = 0x41,
    sub_array = 0x4f,
    cluster = 0x50,
    cluster_variant = 0x51,
    variant = 0x53,
    measure_data = 0x54,
    complex_fixed_point = 0x5e,
    fixed_point = 0x5f,
    block = 0x60,
    type_block = 0x61,
    void_block = 0x62,
    aligned_block = 0x63,
    repeated_block = 0x64,
    alignment_marker = 0x65,
    refnum = 0x70,
    typed_refnum = 0x71,
    set = 0x73,
    map = 0x74,
    ptr = 0x80,
    ptr_to = 0x83,
    function = 0xf0,
    typedef = 0xf1,
    poly_vi = 0xf2,
    untyped = 0xff,
    _,
};

pub const RefnumKind = enum(u16) {
    generic = 0x0000,
    data_log = 0x0001,
    auto_ref = 0x0007,
    lv_object_control = 0x0008,
    imaq = 0x000b,
    visa = 0x000e,
    ivi = 0x000f,
    notifier = 0x0011,
    queue = 0x0012,
    user_defined = 0x0014,
    user_defined_tag = 0x0015,
    event_registration = 0x0017,
    dot_net = 0x0018,
    user_event = 0x0019,
    user_defined_tag_flattened = 0x001d,
    class_instance = 0x001e,
    data_value_reference = 0x0020,
    fifo = 0x0021,
    _,

    fn hasClients(k: RefnumKind) bool {
        return switch (k) {
            .data_log, .lv_object_control, .notifier, .queue, .user_event, .class_instance, .data_value_reference, .fifo => true,
            .generic, .auto_ref, .imaq, .visa, .ivi, .user_defined, .user_defined_tag, .event_registration, .dot_net, .user_defined_tag_flattened, _ => false,
        };
    }

    pub fn flattensAsWord(k: RefnumKind) bool {
        return switch (k) {
            .imaq, .visa, .ivi, .user_defined_tag, .user_defined_tag_flattened, .class_instance => false,
            .generic, .data_log, .auto_ref, .lv_object_control, .notifier, .queue, .user_defined, .event_registration, .dot_net, .user_event, .data_value_reference, .fifo, _ => true,
        };
    }
};

pub const MeasureFlavor = enum(u16) {
    old_float64_waveform = 0x0001,
    int16_waveform = 0x0002,
    float64_waveform = 0x0003,
    float32_waveform = 0x0005,
    time_stamp = 0x0006,
    digital_data = 0x0007,
    digital_waveform = 0x0008,
    dynamic_data = 0x0009,
    float_ext_waveform = 0x000a,
    uint8_waveform = 0x000b,
    uint16_waveform = 0x000c,
    uint32_waveform = 0x000d,
    int8_waveform = 0x000e,
    int32_waveform = 0x000f,
    complex64_waveform = 0x0010,
    complex128_waveform = 0x0011,
    complex_ext_waveform = 0x0012,
    int64_waveform = 0x0013,
    uint64_waveform = 0x0014,
    _,
};

const Scalar = struct { width: u8, numeric: lw.catalog.TypeCode.NumericKind };

pub fn codeOf(key: lw.catalog.TypeCode.Key) Code {
    return @fromBackingInt(@backingInt(key));
}

pub fn keyOf(code: Code) lw.catalog.TypeCode.Key {
    return @fromBackingInt(@backingInt(code));
}

pub fn scalarOf(code: Code) Scalar {
    return switch (code) {
        .i8 => .{ .width = 1, .numeric = .signed },
        .i16 => .{ .width = 2, .numeric = .signed },
        .i32 => .{ .width = 4, .numeric = .signed },
        .i64 => .{ .width = 8, .numeric = .signed },
        .u8, .enum_u8 => .{ .width = 1, .numeric = .unsigned },
        .u16, .enum_u16 => .{ .width = 2, .numeric = .unsigned },
        .u32, .enum_u32 => .{ .width = 4, .numeric = .unsigned },
        .u64 => .{ .width = 8, .numeric = .unsigned },
        .sgl, .unit_sgl => .{ .width = 4, .numeric = .float },
        .dbl, .unit_dbl => .{ .width = 8, .numeric = .float },
        .ext, .unit_ext => .{ .width = 16, .numeric = .float },
        .complex_sgl, .unit_complex_sgl => .{ .width = 8, .numeric = .complex },
        .complex_dbl, .unit_complex_dbl => .{ .width = 16, .numeric = .complex },
        .complex_ext, .unit_complex_ext => .{ .width = 32, .numeric = .complex },
        .boolean => .{ .width = 1, .numeric = .none },
        .boolean_u16 => .{ .width = 2, .numeric = .none },
        else => .{ .width = 0, .numeric = .none },
    };
}

pub fn shapeOf(code: Code) Shape {
    return switch (code) {
        .void_type, .boolean_u16, .boolean, .c_string, .variant, .ptr => .empty,
        .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .sgl, .dbl, .ext, .complex_sgl, .complex_dbl, .complex_ext => .numeric,
        .unit_sgl, .unit_dbl, .unit_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext => .unit,
        .enum_u8, .enum_u16, .enum_u32 => .@"enum",
        .string, .path, .picture, .sub_string => .string,
        .tag => .tag,
        .array, .array_data_pointer, .sub_array => .array,
        .cluster => .cluster,
        .measure_data => .measure,
        .refnum => .refnum,
        .ptr_to => .pointer,
        .block => .block,
        .aligned_block, .repeated_block => .block_of,
        .void_block, .alignment_marker, .set => .holder,
        .map => .map,
        .function => .function,
        .typedef => .typedef,
        .poly_vi => .poly,
        else => .other,
    };
}

pub fn familyOf(code: Code) lw.catalog.TypeCode.Family {
    return switch (code) {
        .void_type => .void,
        .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64 => .integer,
        .sgl, .dbl, .ext, .unit_sgl, .unit_dbl, .unit_ext => .float,
        .complex_sgl, .complex_dbl, .complex_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext => .complex,
        .fixed_point => .fixed_point,
        .enum_u8, .enum_u16, .enum_u32 => .@"enum",
        .boolean_u16, .boolean => .boolean,
        .string, .c_string, .pascal_string, .sub_string => .string,
        .path => .path,
        .picture => .picture,
        .tag => .tag,
        .array, .array_data_pointer, .sub_array => .array,
        .cluster => .cluster,
        .variant => .variant,
        .refnum, .typed_refnum => .refnum,
        .function => .function,
        .typedef => .typedef,
        else => .other,
    };
}

fn wholeBody(shape: Shape) bool {
    return switch (shape) {
        .tag, .refnum, .function, .other => false,
        .empty, .numeric, .@"enum", .string, .array, .cluster, .measure, .pointer, .typedef, .poly, .block, .block_of, .holder, .map, .unit => true,
    };
}

const head = struct {
    const length = 0;
    const flags = 2;
    const code = 3;
    const len = 4;
};

pub const label_flag = 0x40;
const max_pascal = std.math.maxInt(u8);
pub const pool_count_len = 4;
const top_count_len = 2;
const index_len = 2;
const count_len = 2;
const dimension_len = 4;
const word32_len = 4;
const unit_len = 4;
const tag_lead_len = 4;
const typedef_parts_at = 8;
const clients_present = 1;
const refnum_count_at = 2;
const refnum_clients_at = 4;
const root_class = "LabVIEW Object";
const class_terminator = 0;

pub fn pascalPadded(len: usize) usize {
    return 1 + len + ((1 + len) & 1);
}

fn labelEndsAt(data: []const u8, at: usize, end: usize) bool {
    const len: usize = data[at];
    return at + pascalPadded(len) == end and (len & 1 != 0 or data[end - 1] == 0);
}

const Fault = error{Fault};
pub const Error = Fault || error{OutOfMemory};

pub const Decoder = struct {
    b: *Builder,
    data: []const u8,
    base: u32,
    numeric_property: bool,
    enum_property: bool,
    fault_at: usize = 0,
    pending: std.ArrayList(Pending) = .empty,

    const Pending = struct { row: u32, at: usize, end: usize };

    pub fn deinit(d: *Decoder) void {
        const gpa = d.b.gpa;
        d.pending.deinit(gpa);
    }

    pub fn forGrammar(b: *Builder, data: []const u8, base: u32, grammar: Grammar) Decoder {
        return .{ .b = b, .data = data, .base = base, .numeric_property = grammar != pre86_inline, .enum_property = grammar == .pool };
    }

    fn fail(d: *Decoder, at: usize) Fault {
        d.fault_at = @min(at, d.data.len);
        return error.Fault;
    }

    fn span(d: *const Decoder, at: usize, len: usize) BytesSpan {
        return .{ .at = d.base + @as(u32, @intCast(at)), .len = @intCast(len) };
    }

    fn word(d: *Decoder, value: u32) error{OutOfMemory}!void {
        const gpa = d.b.gpa;
        try d.b.tables.words.append(gpa, .{ .value = value });
    }

    fn pascals(d: *Decoder, first: usize, count: usize, end: usize) Error!usize {
        const gpa = d.b.gpa;
        var at = first;
        for (0..count) |_| {
            if (at >= end) return d.fail(at);
            const len: usize = d.data[at];
            if (at + 1 + len > end) return d.fail(at);
            try d.b.tables.texts.append(gpa, .{ .text = .of(d.span(at + 1, len)) });
            at += 1 + len;
        }
        return at;
    }

    fn indices(d: *Decoder, at: usize, end: usize) Error!usize {
        if (at + count_len > end) return d.fail(at);
        const n: usize = be16(d.data, at);
        const after = at + count_len + index_len * n;
        if (after > end) return d.fail(at);
        for (0..n) |i| try d.word(be16(d.data, at + count_len + index_len * i));
        return after;
    }

    fn labelStart(d: *Decoder, end: usize, body_end: usize, whole: bool, labeled: bool) Fault!?usize {
        if (!labeled) {
            if (whole and body_end != end) return d.fail(body_end);
            return null;
        }
        if (whole) {
            if (body_end >= end or !labelEndsAt(d.data, body_end, end)) return d.fail(body_end);
            return body_end;
        }
        var start = end;
        const floor = @max(body_end, end -| pascalPadded(max_pascal));
        while (start > floor) {
            start -= 1;
            if (labelEndsAt(d.data, start, end)) return start;
        }
        return d.fail(body_end);
    }

    fn descriptor(d: *Decoder, at: usize, end: usize) Error!u32 {
        const gpa = d.b.gpa;
        const data = d.data;
        if (at + head.len > end) return d.fail(at);
        const flags = data[at + head.flags];
        const code: Code = @fromBackingInt(data[at + head.code]);
        const shape = shapeOf(code);
        const labeled = flags & label_flag != 0;
        const words = d.b.begin(.word);
        const texts = d.b.begin(.text);
        var row: Type = .{
            .code = keyOf(code),
            .flags = flags & ~@as(u8, label_flag),
            .shape = shape,
            .has_label = labeled,
            .label = .empty,
            .a = 0,
            .b = 0,
            .c = 0,
            .words = .empty,
            .texts = .empty,
            .extra_words = .empty,
            .rest = .empty,
        };
        const first = at + head.len;
        var body_end = first;
        var rest_at = first;
        var base_at: ?usize = null;
        switch (shape) {
            .empty => {},
            .other => rest_at = first,
            .numeric => if (d.numeric_property) {
                body_end = first + 1;
                if (body_end > end) return d.fail(first);
                row.a = data[first];
            },
            .@"enum" => {
                if (first + count_len > end) return d.fail(first);
                const n: usize = be16(data, first);
                const items_end = try d.pascals(first + count_len, n, end);
                body_end = items_end + ((items_end - first) & 1);
                if (body_end > end) return d.fail(items_end);
                if (body_end != items_end and data[items_end] != 0) return d.fail(items_end);
                if (d.enum_property) {
                    if (body_end + 1 > end) return d.fail(body_end);
                    row.a = data[body_end];
                    body_end += 1;
                }
            },
            .string, .poly => {
                body_end = first + word32_len;
                if (body_end > end) return d.fail(first);
                row.a = be32(data, first);
            },
            .tag => {
                body_end = first + tag_lead_len + count_len;
                if (body_end > end) return d.fail(first);
                row.b = be32(data, first);
                row.a = be16(data, first + tag_lead_len);
            },
            .array => {
                if (first + count_len > end) return d.fail(first);
                const n: usize = be16(data, first);
                const sizes = first + count_len;
                body_end = sizes + dimension_len * n + index_len;
                if (body_end > end) return d.fail(first);
                for (0..n) |i| try d.word(be32(data, sizes + dimension_len * i));
                row.a = be16(data, body_end - index_len);
            },
            .cluster, .function, .map => body_end = try d.indices(first, end),
            .block => {
                body_end = first + word32_len;
                if (body_end > end) return d.fail(first);
                row.a = be32(data, first);
            },
            .block_of => {
                body_end = first + word32_len + index_len;
                if (body_end > end) return d.fail(first);
                row.b = be32(data, first);
                row.a = be16(data, first + word32_len);
            },
            .unit => {
                if (first + count_len > end) return d.fail(first);
                const n: usize = be16(data, first);
                const units = first + count_len;
                body_end = units + unit_len * n;
                if (body_end > end) return d.fail(first);
                for (0..2 * n) |i| try d.word(be16(data, units + index_len * i));
                if (d.numeric_property) {
                    if (body_end + 1 > end) return d.fail(body_end);
                    row.a = data[body_end];
                    body_end += 1;
                }
            },
            .measure, .pointer, .holder => {
                body_end = first + index_len;
                if (body_end > end) return d.fail(first);
                row.a = be16(data, first);
            },
            .refnum => {
                body_end = first + count_len;
                if (body_end > end) return d.fail(first);
                row.a = be16(data, first);
                const kind: RefnumKind = @fromBackingInt(@as(u16, @intCast(row.a)));
                if (kind.hasClients() and first + refnum_clients_at <= end) {
                    const n: usize = be16(data, first + refnum_count_at);
                    const names = first + refnum_clients_at + index_len * n;
                    if (names <= end) {
                        row.b = clients_present;
                        for (0..n) |i| try d.word(be16(data, first + refnum_clients_at + index_len * i));
                        body_end = names;
                    }
                }
            },
            .typedef => {
                const parts = first + typedef_parts_at;
                if (parts > end) return d.fail(first);
                row.a = be32(data, first);
                const n: usize = be32(data, first + word32_len);
                if (n > end - at) return d.fail(first);
                const base = try d.pascals(parts, n, end);
                if (base + head.len > end) return d.fail(base);
                base_at = base;
                body_end = end;
            },
        }
        row.words = words.end(d.b);
        const extra_words = d.b.begin(.word);
        if (shape != .other and shape != .typedef) rest_at = body_end;
        if (shape == .typedef) {
            if (labeled) return d.fail(at);
        } else if (try d.labelStart(end, body_end, wholeBody(shape), labeled)) |start| {
            row.label = .of(d.span(start + 1, data[start]));
            if (!wholeBody(shape)) row.rest = .of(d.span(rest_at, start - rest_at));
        } else if (!wholeBody(shape)) {
            row.rest = .of(d.span(rest_at, end - rest_at));
        }
        if (shape == .refnum and row.b == clients_present and row.a == @backingInt(RefnumKind.class_instance)) try d.className(&row);
        if (shape == .refnum) try d.refnumTail(&row);
        if (shape == .tag) try d.tagVersion(&row);
        if (shape == .function) try d.functionTrailer(&row);
        row.extra_words = extra_words.end(d.b);
        row.texts = texts.end(d.b);
        const index: u32 = @intCast(d.b.tables.types.items.len);
        try d.b.tables.types.append(gpa, row);
        if (be16(data, at + head.length) != end - at) try d.b.deviateSpan(.type_length, .type, index, d.span(at + head.length, index_len));
        if (base_at) |b_at| try d.pending.append(gpa, .{ .row = index, .at = b_at, .end = end });
        return index;
    }

    fn functionTrailer(d: *Decoder, row: *Type) error{OutOfMemory}!void {
        const at = row.rest.at - d.base;
        const block = d.data[at..][0..row.rest.len];
        const n: usize = row.words.count;
        const width = trailerWidth(block, n) orelse return;
        row.a = be16(block, trailer.flags_at);
        row.b = be16(block, trailer.pattern_at);
        row.c = @intCast(width);
        for (0..n) |i| try d.word(if (width == word32_len) be32(block, trailer.len + width * i) else be16(block, trailer.len + width * i));
        const list = trailer.len + width * n;
        for (block[list + count_len ..]) |byte| try d.word(byte);
        row.rest = .of(d.span(at + block.len, 0));
    }

    fn refnumTail(d: *Decoder, row: *Type) Error!void {
        const gpa = d.b.gpa;
        const at = row.rest.at - d.base;
        const block = d.data[at..][0..row.rest.len];
        if (block.len == 0) return;
        switch (@as(RefnumKind, @fromBackingInt(@as(u16, @truncate(row.a))))) {
            .lv_object_control => {
                if (block.len < control.len) return;
                const item = be16(block, control.item_at);
                if (item == 0) {
                    if (block.len != control.len) return;
                    try d.word(be16(block, control.flags_at));
                    try d.word(item);
                } else {
                    const parts = controlParts(block) orelse return;
                    try d.word(be16(block, control.flags_at));
                    try d.word(item);
                    try d.word(be32(block, control.len));
                    if (try d.pascals(at + control.parts_at, parts, at + block.len) != at + block.len) return;
                }
            },
            .class_instance, .data_value_reference => {
                if (block.len != 1) return;
                try d.word(block[0]);
            },
            .event_registration => {
                if (block.len < events.len) return;
                const n: usize = be16(block, events.count_at);
                if (block.len != events.len + events.stride * n) return;
                try d.word(be16(block, events.lead_at));
                for (0..n) |i| {
                    const e = events.len + events.stride * i;
                    try d.word(be16(block, e));
                    try d.word(be32(block, e + index_len));
                    try d.word(be16(block, e + index_len + word32_len));
                }
            },
            .dot_net => {
                if (block.len < dot_net.len or be32(block, dot_net.length_at) != block.len - dot_net.len) return;
                try d.word(be32(block, dot_net.lead_at));
                try d.b.tables.texts.append(gpa, .{ .text = .of(d.span(at + dot_net.len, block.len - dot_net.len)) });
            },
            .auto_ref => {
                if (block.len < auto_ref.len or block.len != auto_ref.len + auto_ref.entry_len * @as(usize, block[auto_ref.count_at])) return;
                try d.word(block[auto_ref.lead_at]);
                var k: usize = auto_ref.words_at;
                while (k < block.len) : (k += word32_len) try d.word(be32(block, k));
            },
            .visa, .ivi, .user_defined, .user_defined_tag, .user_defined_tag_flattened => |kind| {
                const read = try d.tagRefnum(at, block, kind != .visa) orelse return;
                row.rest = .of(d.span(at + read, block.len - read));
                return;
            },
            else => return,
        }
        row.rest = .of(d.span(at + block.len, 0));
    }

    fn paddedPascalEnd(block: []const u8, at: usize) ?usize {
        if (at >= block.len) return null;
        const end = at + pascalPadded(block[at]);
        if (end > block.len or (end != at + 1 + block[at] and block[end - 1] != 0)) return null;
        return end;
    }

    fn tagRefnum(d: *Decoder, at: usize, block: []const u8, library: bool) Error!?usize {
        const gpa = d.b.gpa;
        const name_end = paddedPascalEnd(block, 0) orelse return null;
        if (name_end + count_len > block.len) return null;
        const n: usize = be16(block, name_end);
        const values = name_end + count_len;
        const library_at = values + index_len * n;
        const version_at = if (library) paddedPascalEnd(block, library_at) orelse return null else library_at;
        if (version_at + word32_len > block.len) return null;
        try d.b.tables.texts.append(gpa, .{ .text = .of(d.span(at + 1, block[0])) });
        if (library) try d.b.tables.texts.append(gpa, .{ .text = .of(d.span(at + library_at + 1, block[library_at])) });
        for (0..n) |i| try d.word(be16(block, values + index_len * i));
        try d.word(be32(block, version_at));
        return version_at + word32_len;
    }

    fn tagVersion(d: *Decoder, row: *Type) error{OutOfMemory}!void {
        if (row.rest.len < word32_len) return;
        const at = row.rest.at - d.base;
        try d.word(be32(d.data, at));
        row.rest = .of(d.span(at + word32_len, row.rest.len - word32_len));
    }

    fn className(d: *Decoder, row: *Type) error{OutOfMemory}!void {
        const gpa = d.b.gpa;
        const at = row.rest.at - d.base;
        const block = d.data[at..][0..row.rest.len];
        const n = classBlock(block) orelse return;
        if (n.bare) {
            try d.b.tables.texts.append(gpa, .{ .text = .of(d.span(at + 1, block[0])) });
        } else {
            var pos: usize = 1;
            while (pos < block[0]) : (pos += 1 + @as(usize, block[pos])) try d.b.tables.texts.append(gpa, .{ .text = .of(d.span(at + pos + 1, block[pos])) });
        }
        row.rest = .of(d.span(at + n.len, block.len - n.len));
    }

    pub fn bases(d: *Decoder) Error!void {
        var i: usize = 0;
        while (i < d.pending.items.len) : (i += 1) {
            const p = d.pending.items[i];
            const base = try d.descriptor(p.at, p.end);
            d.b.tables.types.items[p.row].b = base;
        }
        d.pending.clearRetainingCapacity();
    }

    pub fn run(d: *Decoder, start: usize, count: usize) Error!usize {
        var at = start;
        if (count > (d.data.len -| at) / head.len) return d.fail(at);
        for (0..count) |_| {
            if (at + head.len > d.data.len) return d.fail(at);
            const len: usize = be16(d.data, at + head.length);
            if (len < head.len or at + len > d.data.len) return d.fail(at);
            _ = try d.descriptor(at, at + len);
            at += len;
        }
        return at;
    }

    pub fn topList(d: *Decoder, at: usize) Error!struct { first: u32, count: u32, end: usize } {
        if (at + top_count_len > d.data.len) return d.fail(at);
        const n: usize = be16(d.data, at);
        const end = at + top_count_len + index_len * n;
        if (end > d.data.len) return d.fail(at);
        const first: u32 = @intCast(d.b.tables.words.items.len);
        for (0..n) |i| try d.word(be16(d.data, at + top_count_len + index_len * i));
        return .{ .first = first, .count = @intCast(n), .end = end };
    }
};

const control = struct {
    const flags_at = 0;
    const item_at = 2;
    const len = 4;
    const count_at = len + word32_len;
    const parts_at = count_at + word32_len;
};

const events = struct {
    const lead_at = 0;
    const count_at = 2;
    const len = 4;
    const stride = 8;
    const words = 3;
};

const dot_net = struct {
    const lead_at = 0;
    const length_at = 4;
    const len = 8;
};

const auto_ref = struct {
    const lead_at = 0;
    const count_at = 1;
    const words_at = 2;
    const trailing_words = 2;
    const len = words_at + word32_len * trailing_words;
    const entry_words = 5;
    const entry_len = word32_len * entry_words;
    const bare_words = 1 + trailing_words;
};

fn controlParts(block: []const u8) ?usize {
    if (block.len < control.parts_at) return null;
    const n: usize = be32(block, control.count_at);
    if (n > block.len) return null;
    var pos: usize = control.parts_at;
    for (0..n) |_| {
        if (pos >= block.len) return null;
        pos += 1 + @as(usize, block[pos]);
    }
    return if (pos == block.len) n else null;
}

const trailer = struct {
    const flags_at = 0;
    const pattern_at = 2;
    const len = 4;
    const widths = [_]usize{ word32_len, index_len };
};

fn trailerWidth(block: []const u8, n: usize) ?usize {
    if (block.len < trailer.len) return null;
    for (trailer.widths) |width| {
        const list = trailer.len + width * n;
        if (list + count_len <= block.len and list + count_len + be16(block, list) == block.len) return width;
    }
    return null;
}

fn encodeRefnumTail(v: *const View, out: *BodyWriter, t: Type, texts: []const lw.Stored.Text) error{ OutOfMemory, Invalid }!void {
    const extra = t.extra_words.slice(v.words);
    const extra_first = t.extra_words.first.index();
    const texts_first = t.texts.first.index();
    switch (@as(RefnumKind, @fromBackingInt(@as(u16, @truncate(t.a))))) {
        .lv_object_control => {
            if (extra.len == 0) {
                if (texts.len != 0) return error.Invalid;
                return;
            }
            if (extra.len < control_words or extra.len > control_words + 1 or (extra[1].value == 0) != (extra.len == control_words)) return error.Invalid;
            try word16(out, extra[0], extra_first);
            try word16(out, extra[1], extra_first + 1);
            if (extra.len == control_words) {
                if (texts.len != 0) return error.Invalid;
                return;
            }
            try word32(out, extra[2], extra_first + 2);
            try put32(out, t.texts.count);
            for (texts, 0..) |x, i| try pascalRow(v, out, x, texts_first + i);
            return;
        },
        .event_registration => {
            if (texts.len != 0) return error.Invalid;
            if (extra.len == 0) return;
            if ((extra.len - 1) % events.words != 0 or (extra.len - 1) / events.words > std.math.maxInt(u16)) return error.Invalid;
            try word16(out, extra[0], extra_first);
            try put16(out, @intCast((extra.len - 1) / events.words));
            var i: usize = 1;
            while (i < extra.len) : (i += events.words) {
                try word16(out, extra[i], extra_first + i);
                try word32(out, extra[i + 1], extra_first + i + 1);
                try word16(out, extra[i + 2], extra_first + i + 2);
            }
            return;
        },
        .dot_net => {
            if (extra.len == 0 and texts.len == 0) return;
            if (extra.len != 1 or texts.len != 1) return error.Invalid;
            try word32(out, extra[0], extra_first);
            try countedRow(v, out, texts[0], texts_first);
            return;
        },
        .auto_ref => {
            if (texts.len != 0) return error.Invalid;
            if (extra.len == 0) return;
            if (extra.len < auto_ref.bare_words or (extra.len - auto_ref.bare_words) % auto_ref.entry_words != 0) return error.Invalid;
            const n = (extra.len - auto_ref.bare_words) / auto_ref.entry_words;
            if (n > std.math.maxInt(u8) or extra[0].value > std.math.maxInt(u8)) return error.Invalid;
            try word8(out, extra[0], extra_first);
            try out.append(@intCast(n));
            for (extra[1..], extra_first + 1..) |w, i| try word32(out, w, i);
            return;
        },
        .visa, .ivi, .user_defined, .user_defined_tag, .user_defined_tag_flattened => |kind| {
            const library = kind != .visa;
            if (extra.len == 0 and texts.len == 0) return;
            if (extra.len == 0 or extra.len - 1 > std.math.maxInt(u16) or texts.len != @as(usize, if (library) 2 else 1)) return error.Invalid;
            try paddedPascalRow(v, out, texts[0], texts_first);
            try put16(out, @intCast(extra.len - 1));
            for (extra[0 .. extra.len - 1], extra_first..) |w, i| {
                if (w.value > std.math.maxInt(u16)) return error.Invalid;
                try word16(out, w, i);
            }
            if (library) try paddedPascalRow(v, out, texts[1], texts_first + 1);
            try word32(out, extra[extra.len - 1], extra_first + extra.len - 1);
            return;
        },
        else => {},
    }
    if (texts.len != 0) try encodeClassName(v, out, texts, texts_first);
    switch (@as(RefnumKind, @fromBackingInt(@as(u16, @truncate(t.a))))) {
        .class_instance, .data_value_reference => {
            if (extra.len > 1) return error.Invalid;
            if (extra.len == 1) try word8(out, extra[0], extra_first);
        },
        else => if (extra.len != 0) return error.Invalid,
    }
}

const control_words = 2;

fn encodeTrailer(out: *BodyWriter, t: Type, extra: []const lw.Stored.Word) error{ OutOfMemory, Invalid }!void {
    const extra_first = t.extra_words.first.index();
    if (t.c == 0) {
        if (t.extra_words.count != 0) return error.Invalid;
        return;
    }
    if ((t.c != word32_len and t.c != index_len) or t.extra_words.count < t.words.count) return error.Invalid;
    const bytes = t.extra_words.count - t.words.count;
    if (bytes > std.math.maxInt(u16)) return error.Invalid;
    try put16(out, t.a);
    try put16(out, t.b);
    for (extra[0..t.words.count], 0..) |w, i| {
        if (t.c == word32_len) try word32(out, w, extra_first + i) else try word16(out, w, extra_first + i);
    }
    try put16(out, bytes);
    for (extra[t.words.count..], t.words.count..) |w, i| try word8(out, w, extra_first + i);
}

const ClassBlock = struct { len: usize, bare: bool };

fn classBlock(block: []const u8) ?ClassBlock {
    if (block.len == 0) return null;
    const count: usize = block[0];
    if (count == 0 or 1 + count > block.len) return null;
    const body = block[1..][0..count];
    if (std.mem.eql(u8, body, root_class)) return .{ .len = 1 + count, .bare = true };
    var pos: usize = 1;
    var components: usize = 0;
    var single: []const u8 = &.{};
    while (pos < count) {
        const len: usize = block[pos];
        if (len == 0 or pos + 1 + len > count) return null;
        single = block[pos + 1 ..][0..len];
        components += 1;
        pos += 1 + len;
    }
    if (pos != count or block[count] != class_terminator or components == 0) return null;
    if (components == 1 and std.mem.eql(u8, single, root_class)) return null;
    return .{ .len = 1 + count, .bare = false };
}

fn encodeClassName(v: *const View, out: *BodyWriter, texts: []const lw.Stored.Text, first: u32) error{ OutOfMemory, Invalid }!void {
    if (texts.len == 1 and std.mem.eql(u8, v.bytesOf(texts[0].text), root_class)) {
        try out.append(@intCast(root_class.len));
        const s = out.at();
        try out.appendSlice(root_class);
        try out.mark(.text, first, s);
        return;
    }
    var count: usize = 1;
    for (texts) |x| count += 1 + x.text.len;
    if (count > max_pascal) return error.Invalid;
    try out.append(@intCast(count));
    for (texts, 0..) |x, i| try pascalRow(v, out, x, first + i);
    try out.append(class_terminator);
}

pub fn framesPool(data: []const u8) bool {
    if (data.len < pool_count_len + top_count_len) return false;
    const count = be32(data, 0);
    if (count > (data.len - pool_count_len) / head.len) return false;
    var at: usize = pool_count_len;
    for (0..count) |_| {
        if (at + head.len > data.len) return false;
        const len: usize = be16(data, at + head.length);
        if (len < head.len or at + len > data.len) return false;
        at += len;
    }
    if (at + top_count_len > data.len) return false;
    return at + top_count_len + index_len * @as(usize, be16(data, at)) == data.len;
}

pub fn decodePool(b: *Builder, data: []const u8, base: u32, section: u32) Error!u32 {
    return decodePoolIn(b, data, base, section, .pool);
}

pub fn decodePoolIn(b: *Builder, data: []const u8, base: u32, section: u32, grammar: Grammar) Error!u32 {
    var d = Decoder.forGrammar(b, data, base, grammar);
    defer d.deinit();
    if (data.len < pool_count_len) return d.fail(0);
    const pool_types = b.begin(.type);
    const count = be32(data, 0);
    const end = try d.run(pool_count_len, count);
    const top = try d.topList(end);
    if (top.end != data.len) return d.fail(top.end);
    try d.bases();
    return addPool(b, section, pool_types, count, .{ .first = .of(top.first), .count = top.count }, grammar);
}

/// DRAFT: Adds the type_pool row of section `section` whose `count` types begin the run `pool_types`, the
/// rest of the run being the types nested in them, and gives its row.
pub fn addPool(b: *Builder, section: u32, pool_types: Builder.OpenRun(.type), count: u32, top_types: lw.Run(lw.Stored.Word), grammar: Grammar) error{OutOfMemory}!u32 {
    const gpa = b.gpa;
    const all = pool_types.end(b);
    const row: u32 = @intCast(b.tables.type_pools.items.len);
    try b.tables.type_pools.append(gpa, .{ .section = .of(section), .types = .{ .first = all.first, .count = count }, .nested_count = all.count - count, .top_types = top_types, .grammar = grammar });
    return row;
}

pub const View = struct {
    types: []const Type,
    words: []const lw.Stored.Word,
    texts: []const lw.Stored.Text,
    pool: []const u8,
    overrides: *const rules.Overrides,

    pub fn bytesOf(v: *const View, s: anytype) []const u8 {
        return v.pool[s.at..][0..s.len];
    }
};

/// DRAFT: The rows that encoding a section body reads: those a parse is building, or those of a document.
pub const RowSource = struct {
    view: View,
    builder: ?*const Builder = null,
    doc: ?*const lw.Doc = null,

    pub fn ofBuilder(b: *const Builder) RowSource {
        return .{ .view = .{ .types = b.tables.types.items, .words = b.tables.words.items, .texts = b.tables.texts.items, .pool = b.pool.items, .overrides = &b.overrides }, .builder = b };
    }

    pub fn ofDoc(doc: *const lw.Doc, overrides: *const rules.Overrides) RowSource {
        return .{ .view = .{ .types = doc.stored.types, .words = doc.stored.words, .texts = doc.stored.texts, .pool = doc.storedPool(), .overrides = overrides }, .doc = doc };
    }

    pub fn get(tb: *const RowSource, comptime t: lw.Table) []const declarations.of(t).row {
        if (tb.builder) |b| return @field(b.tables, declarations.of(t).field).items;
        return @field(tb.doc.?.stored, declarations.of(t).field);
    }

    pub fn one(tb: *const RowSource, comptime t: lw.Table, row: u32) error{Invalid}!declarations.of(t).row {
        const all = tb.get(t);
        return if (row < all.len) all[row] else error.Invalid;
    }
};

/// DRAFT: Where a writer records the extent of each stored row it writes: in `list`, at `base` plus the
/// offset in what it writes.
pub const Marks = struct {
    gpa: std.mem.Allocator,
    list: *std.ArrayList(lw.Derived.Extent),
    base: u64 = 0,

    pub fn from(m: Marks, at: u64) Marks {
        return .{ .gpa = m.gpa, .list = m.list, .base = m.base + at };
    }

    pub fn row(m: Marks, table: lw.Table, r: u32, at: u64, len: u64) error{OutOfMemory}!void {
        try m.list.append(m.gpa, .{ .table = table, .field_index = .none, .row = .of(r), .at = @intCast(m.base + at), .len = @intCast(len) });
    }

    pub fn field(m: Marks, comptime table: lw.Table, r: u32, comptime f: std.meta.FieldEnum(declarations.of(table).row), at: u64, len: u64) error{OutOfMemory}!void {
        try m.list.append(m.gpa, .{ .table = table, .field_index = .wrap(schema.field(declarations.of(table).row, f)), .row = .of(r), .at = @intCast(m.base + at), .len = @intCast(len) });
    }
};

/// DRAFT: The bytes of a section body as an encoder writes them, and the extent of each row it marks when
/// `marks` is given.
pub const BodyWriter = struct {
    gpa: std.mem.Allocator,
    list: std.ArrayList(u8) = .empty,
    marks: ?Marks = null,

    pub fn appendSlice(o: *BodyWriter, s: []const u8) error{OutOfMemory}!void {
        try o.list.appendSlice(o.gpa, s);
    }

    pub fn append(o: *BodyWriter, b: u8) error{OutOfMemory}!void {
        try o.list.append(o.gpa, b);
    }

    pub fn appendNTimes(o: *BodyWriter, b: u8, n: usize) error{OutOfMemory}!void {
        try o.list.appendNTimes(o.gpa, b, n);
    }

    pub fn ensureTotalCapacity(o: *BodyWriter, n: usize) error{OutOfMemory}!void {
        try o.list.ensureTotalCapacity(o.gpa, n);
    }

    pub fn clearRetainingCapacity(o: *BodyWriter) void {
        o.list.clearRetainingCapacity();
    }

    pub fn deinit(o: *BodyWriter) void {
        o.list.deinit(o.gpa);
    }

    pub fn toOwnedSlice(o: *BodyWriter) error{OutOfMemory}![]u8 {
        return o.list.toOwnedSlice(o.gpa);
    }

    pub fn at(o: *const BodyWriter) usize {
        return o.list.items.len;
    }

    pub fn mark(o: *BodyWriter, table: lw.Table, row: u32, start: usize) error{OutOfMemory}!void {
        if (o.marks) |m| try m.row(table, row, start, o.list.items.len - start);
    }

    pub fn markField(o: *BodyWriter, comptime table: lw.Table, row: u32, comptime field: std.meta.FieldEnum(declarations.of(table).row), start: usize) error{OutOfMemory}!void {
        if (o.list.items.len == start) return;
        if (o.marks) |m| try m.field(table, row, field, start, o.list.items.len - start);
    }

    fn markAt(o: *BodyWriter, table: lw.Table, row: u32, start: usize, len: usize) error{OutOfMemory}!void {
        if (o.marks) |m| try m.row(table, row, start, len);
    }
};

pub fn put16(out: *BodyWriter, v: u32) error{OutOfMemory}!void {
    var w: [2]u8 = undefined;
    std.mem.writeInt(u16, &w, @truncate(v), .big);
    try out.appendSlice(&w);
}

pub fn put32(out: *BodyWriter, v: u32) error{OutOfMemory}!void {
    var w: [4]u8 = undefined;
    std.mem.writeInt(u32, &w, v, .big);
    try out.appendSlice(&w);
}

fn putPascal(out: *BodyWriter, text: []const u8) error{OutOfMemory}!void {
    try out.append(@truncate(text.len));
    try out.appendSlice(text);
}

fn encodeDescriptor(v: *const View, out: *BodyWriter, row: u32, grammar: Grammar, depth: u32) error{ OutOfMemory, Invalid }!void {
    if (depth > v.types.len) return error.Invalid;
    const t = v.types[row];
    const start = out.list.items.len;
    try out.appendNTimes(0, head.flags);
    try out.append(t.flags | if (t.has_label) @as(u8, label_flag) else 0);
    try out.append(@backingInt(t.code));
    const body = out.list.items.len;
    const words = t.words.slice(v.words);
    const texts = t.texts.slice(v.texts);
    const words_first = t.words.first.index();
    const texts_first = t.texts.first.index();
    switch (t.shape) {
        .empty => {},
        .numeric => if (grammar != pre86_inline) try out.append(@truncate(t.a)),
        .@"enum" => {
            try put16(out, t.texts.count);
            for (texts, 0..) |x, i| try pascalRow(v, out, x, texts_first + i);
            if ((out.list.items.len - body) & 1 != 0) try out.append(0);
            if (grammar == .pool) try out.append(@truncate(t.a));
        },
        .string, .poly => try put32(out, t.a),
        .tag => {
            try put32(out, t.b);
            try put16(out, t.a);
        },
        .array => {
            try put16(out, t.words.count);
            for (words, 0..) |w, i| try word32(out, w, words_first + i);
            try put16(out, t.a);
        },
        .cluster, .function, .map => {
            try put16(out, t.words.count);
            for (words, 0..) |w, i| try word16(out, w, words_first + i);
        },
        .block => try put32(out, t.a),
        .block_of => {
            try put32(out, t.b);
            try put16(out, t.a);
        },
        .unit => {
            if (t.words.count % 2 != 0) return error.Invalid;
            try put16(out, t.words.count / 2);
            for (words, 0..) |w, i| try word16(out, w, words_first + i);
            if (grammar != pre86_inline) try out.append(@truncate(t.a));
        },
        .measure, .pointer, .holder => try put16(out, t.a),
        .refnum => {
            try put16(out, t.a);
            if (t.b == clients_present) {
                try put16(out, t.words.count);
                for (words, 0..) |w, i| try word16(out, w, words_first + i);
            }
            try encodeRefnumTail(v, out, t, texts);
        },
        .typedef => {
            try put32(out, t.a);
            try put32(out, t.texts.count);
            for (texts, 0..) |x, i| try pascalRow(v, out, x, texts_first + i);
            if (t.b >= v.types.len) return error.Invalid;
            try encodeDescriptor(v, out, t.b, grammar, depth + 1);
        },
        .other => {},
    }
    switch (t.shape) {
        .function => try encodeTrailer(out, t, t.extra_words.slice(v.words)),
        .refnum => if (t.c != 0) return error.Invalid,
        .tag => {
            const extra_first = t.extra_words.first.index();
            if (t.c != 0 or t.extra_words.count > 1 or @as(u64, extra_first) + t.extra_words.count > v.words.len) return error.Invalid;
            if (t.extra_words.count == 1) try word32(out, v.words[extra_first], extra_first);
        },
        else => if (t.c != 0 or t.extra_words.count != 0) return error.Invalid,
    }
    const rest_at = out.at();
    try out.appendSlice(v.bytesOf(t.rest));
    try out.markField(.type, row, .rest, rest_at);
    if (t.has_label) {
        const label = v.bytesOf(t.label);
        try putPascal(out, label);
        try out.markField(.type, row, .label, out.at() - label.len);
        if ((1 + label.len) & 1 != 0) try out.append(0);
    }
    if (v.overrides.get(rules.overrideKey(.type_length, row))) |o| {
        const stated = v.bytesOf(o.span);
        if (stated.len != index_len) return error.Invalid;
        @memcpy(out.list.items[start..][0..index_len], stated);
        try out.markAt(.deviation, o.row, start, index_len);
    } else {
        std.mem.writeInt(u16, out.list.items[start..][0..2], @truncate(out.list.items.len - start), .big);
    }
    try out.mark(.type, row, start);
}

fn word8(out: *BodyWriter, w: lw.Stored.Word, row: usize) error{OutOfMemory}!void {
    const s = out.at();
    try out.append(@truncate(w.value));
    try out.mark(.word, @intCast(row), s);
}

fn word16(out: *BodyWriter, w: lw.Stored.Word, row: usize) error{OutOfMemory}!void {
    const s = out.at();
    try put16(out, w.value);
    try out.mark(.word, @intCast(row), s);
}

pub fn word32(out: *BodyWriter, w: lw.Stored.Word, row: usize) error{OutOfMemory}!void {
    const s = out.at();
    try put32(out, w.value);
    try out.mark(.word, @intCast(row), s);
}

fn pascalRow(v: *const View, out: *BodyWriter, x: lw.Stored.Text, row: usize) error{OutOfMemory}!void {
    const s = out.at();
    try putPascal(out, v.bytesOf(x.text));
    try out.mark(.text, @intCast(row), s);
}

fn countedRow(v: *const View, out: *BodyWriter, x: lw.Stored.Text, row: usize) error{OutOfMemory}!void {
    const s = out.at();
    try put32(out, x.text.len);
    try out.appendSlice(v.bytesOf(x.text));
    try out.mark(.text, @intCast(row), s);
}

fn paddedPascalRow(v: *const View, out: *BodyWriter, x: lw.Stored.Text, row: usize) error{OutOfMemory}!void {
    try pascalRow(v, out, x, row);
    if ((1 + x.text.len) & 1 != 0) try out.append(0);
}

pub fn encodeRun(v: *const View, out: *BodyWriter, first: u32, count: u32, grammar: Grammar) error{ OutOfMemory, Invalid }!void {
    for (first..first + count) |r| try encodeDescriptor(v, out, @intCast(r), grammar, 0);
}

pub fn encodeWords16(v: *const View, out: *BodyWriter, first: u32, count: u32) error{OutOfMemory}!void {
    try put16(out, count);
    for (v.words[first..][0..count], 0..) |w, i| try word16(out, w, first + i);
}

pub fn encodePool(v: *const View, p: lw.Stored.TypePool, out: *BodyWriter) error{ OutOfMemory, Invalid }!void {
    try encodePoolOnly(v, p, out);
    try encodeWords16(v, out, p.top_types.first.index(), p.top_types.count);
}

fn encodePoolOnly(v: *const View, p: lw.Stored.TypePool, out: *BodyWriter) error{ OutOfMemory, Invalid }!void {
    try put32(out, p.types.count);
    if (p.grammar != .pool and p.grammar != pre86_inline) return error.Invalid;
    try encodeRun(v, out, p.types.first.index(), p.types.count, p.grammar);
}
