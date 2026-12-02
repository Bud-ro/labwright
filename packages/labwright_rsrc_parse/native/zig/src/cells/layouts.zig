const std = @import("std");
const lw = @import("labwright_rsrc");
const store_file = @import("store.zig");
const record = @import("record.zig");
const deflate = @import("deflate.zig");
const Cell = store_file.Cell;
const Word = store_file.Word;
const Constant = record.Constant;
const Builder = record.Builder;
const DecodeError = record.DecodeError;

pub const Class = enum { value, blob, @"opaque" };

pub const Until = struct { field: u8, last: u32 };

pub const Extent = union(enum) { fixed: u32, counted: u8, rest, sized: u8, until: Until };

pub const Check = union(enum) {
    chunk_crc,
    raster: struct { width: u8, height: u8, depth: u8, pixels: u8 },
};

pub const Construct = union(enum) {
    int: Word,
    constant: Constant,
    count: Word,
    length: struct { word: Word, from: u8 },
    copy: u8,
    bytes: struct { class: Class, extent: Extent, check: ?Check = null },
    words: struct { word: Word, extent: Extent },
    text,
    run: struct { of: []const Field, extent: Extent },
    zeros: struct { unit: u32, from: u8 },
};

pub const Field = struct { is: Construct, optional: bool = false };

pub const max_fields = 32;

fn fourCc(comptime name: *const [4]u8) u32 {
    return std.mem.readInt(u32, name, .big);
}

fn int(w: Word) Field {
    return .{ .is = .{ .int = w } };
}

fn optional(f: Field) Field {
    var o = f;
    o.optional = true;
    return o;
}

fn constant(c: Constant) Field {
    return .{ .is = .{ .constant = c } };
}

fn count(w: Word) Field {
    return .{ .is = .{ .count = w } };
}

fn length(w: Word, from: u8) Field {
    return .{ .is = .{ .length = .{ .word = w, .from = from } } };
}

fn copy(of: u8) Field {
    return .{ .is = .{ .copy = of } };
}

fn bytes(comptime class: Class, extent: Extent) Field {
    comptime std.debug.assert(class != .blob);
    return .{ .is = .{ .bytes = .{ .class = class, .extent = extent } } };
}

fn blob(check: Check, extent: Extent) Field {
    return .{ .is = .{ .bytes = .{ .class = .blob, .extent = extent, .check = check } } };
}

fn unknown(n: u32) Field {
    return bytes(.@"opaque", .{ .fixed = n });
}

fn words(w: Word, extent: Extent) Field {
    return .{ .is = .{ .words = .{ .word = w, .extent = extent } } };
}

const text: Field = .{ .is = .text };

fn run(of: []const Field, extent: Extent) Field {
    return .{ .is = .{ .run = .{ .of = of, .extent = extent } } };
}

fn zeros(unit: u32, from: u8) Field {
    return .{ .is = .{ .zeros = .{ .unit = unit, .from = from } } };
}

const be16 = int(.be16);
const be32 = int(.be32);
const le16 = int(.le16);
const le32 = int(.le32);
const byte = int(.u8);
const span = struct {
    const one_byte = @sizeOf(u8);
    const two_bytes = @sizeOf(u16);
    const three_bytes = 3 * one_byte;
    const word = @sizeOf(u32);
    const three_halves = 3 * two_bytes;
    const two_words = 2 * word;
    const three_words = 3 * word;
    const gcpr_body = three_words + one_byte;
    const four_words = 4 * word;
    const seven_words = 7 * word;
};
const dldr_words = 7;
const history_words = 2;
const slot_len = 256;
const slack_unit = 32;
const digest_len = 16;
const icon_side = 32;
const byte_bits = @bitSizeOf(u8);

fn iconBytes(comptime bits: u32) u32 {
    return icon_side * icon_side * bits / byte_bits;
}

const align_entry = [_]Field{ unknown(span.word), unknown(span.word), unknown(span.one_byte) };
const counted_text = [_]Field{ count(.be32), bytes(.value, .{ .counted = 0 }) };
const bookmark_entry_a = [_]Field{ be32, be32, count(.be32), bytes(.value, .{ .counted = 2 }) };
const bookmark_entry_b = [_]Field{ be32, count(.be32), bytes(.value, .{ .counted = 1 }) };
const png_chunk = [_]Field{ count(.be32), be32, blob(.chunk_crc, .{ .counted = 0 }), be32 };
const chunk_type_at = 1;
const chunk_data_at = 2;
const emf_record = [_]Field{ le32, length(.le32, 0), bytes(.@"opaque", .{ .sized = 1 }) };
const instance_slot = [_]Field{ text, zeros(slot_len, 0) };
const tag_prefixed = [_]Field{ count(.be32), bytes(.value, .{ .counted = 0 }), length(.be32, 3), bytes(.@"opaque", .{ .sized = 2 }) };
const tag_inclusive = [_]Field{ count(.be32), bytes(.value, .{ .counted = 0 }), length(.be32, 2), bytes(.@"opaque", .{ .sized = 2 }) };
const font_entry = [_]Field{ be32, be16, byte, byte, be16, be16, be16, be16 };
const font_head = [_]Field{ be16, be16, be16, count(.be16), run(&font_entry, .{ .counted = 3 }) };
const font_count = 3;
const unlocated = 0;
const object_prefixed = [_]Field{ be32, count(.be32), run(&tag_prefixed, .{ .counted = 1 }) };
const object_inclusive = [_]Field{ be32, count(.be32), run(&tag_inclusive, .{ .counted = 1 }) };
const pascal = [_]Field{text};
const image_head = [_]Field{ be32, be32, byte, byte, byte, byte, byte, be32 };
const header_fields = image_head.len - 1;
const png_header = [_]Field{ constant(.png_signature), constant(.png_header_length), constant(.png_header_type) } ++ image_head;
const png_end = run(&png_chunk, .{ .until = .{ .field = 1, .last = fourCc("IEND") } });
const picture_head = [_]Field{ constant(.zero32), be16, be16, be16 };
const picture_copies = [_]Field{ constant(.zero32), copy(1), copy(2), copy(3), constant(.zero32), unknown(span.three_halves) };

pub const Layout = enum {
    max_uid,
    connector_pane_data,
    title,
    signature,
    source_signature,
    dldr_record,
    link_entry_words,
    string_block,
    gcdi_record,
    cout_record,
    section_entry,
    picc_record,
    history,
    id_table,
    uid_value_table,
    align_table,
    print_record,
    gcpr_record,
    vpdp_record,
    offset_table,
    node_uid_set,
    password_record,
    connector_pane_map,
    library_names,
    polymorphic_names,
    conditional_symbols,
    text_record,
    bookmark_list,
    vers_block,
    save_record,
    tag_store_prefixed,
    tag_store_inclusive,
    diagram_tag_store_prefixed,
    diagram_tag_store_inclusive,
    font_table,
    connector_pane_index,
    front_panel_type_index,
    front_panel_type_labview7,
    icon8,
    icon4,
    icon1,
    png_stream,
    mng_stream,
    data_space_header_only,
    data_space_png,
    data_space_padded_png,
    data_space_raster,
    path,
    emf_metafile,
    instance_file,
    instance_directory,
    compiled_code,
};

const described = struct {
    const max_uid = [_]Field{be32};
    const connector_pane_data = [_]Field{be16};
    const title = [_]Field{text};
    const signature = [_]Field{bytes(.@"opaque", .{ .fixed = digest_len })};
    const source_signature = [_]Field{ le32, bytes(.@"opaque", .{ .fixed = digest_len }) };
    const dldr_record = [_]Field{words(.be32, .{ .fixed = dldr_words })};
    const link_entry_words = [_]Field{ count(.be32), words(.be32, .{ .counted = 0 }) };
    const string_block = counted_text ++ [_]Field{optional(zeros(slack_unit, 1))};
    const gcdi_record = [_]Field{ be32, bytes(.@"opaque", .rest) };
    const cout_record = [_]Field{ be32, be32, unknown(span.word) };
    const section_entry = [_]Field{ be32, optional(be32) };
    const picc_record = [_]Field{ be16, be16, be16, be16, be16, be16 };
    const history = [_]Field{ be32, be32, be32, be32, unknown(span.word), be16, be16, be16, be16, words(.be32, .{ .fixed = history_words }), unknown(span.word) };
    const id_table = [_]Field{ count(.be32), words(.be32, .{ .counted = 0 }) };
    const uid_value_table = id_table;
    const align_table = [_]Field{ count(.be32), run(&align_entry, .{ .counted = 0 }) };
    const print_record = [_]Field{ le32, le32, unknown(span.two_words), le32, le16, le16, le32, le16, le16, le32, unknown(span.word), unknown(span.two_words), unknown(span.seven_words), unknown(span.four_words), le32, le32, le32, le32, unknown(span.word), le16, le16, le32, unknown(span.two_words), words(.be32, .rest) };
    const gcpr_record = [_]Field{unknown(span.gcpr_body)};
    const vpdp_record = [_]Field{unknown(span.word)};
    const offset_table = [_]Field{words(.be32, .rest)};
    const node_uid_set = offset_table;
    const password_record = [_]Field{ bytes(.@"opaque", .{ .fixed = digest_len }), bytes(.@"opaque", .{ .fixed = digest_len }), optional(bytes(.@"opaque", .{ .fixed = digest_len })) };
    const connector_pane_map = [_]Field{ count(.le16), words(.le16, .{ .counted = 0 }) };
    const library_names = [_]Field{ count(.be32), run(&pascal, .{ .counted = 0 }) };
    const polymorphic_names = library_names;
    const conditional_symbols = [_]Field{ count(.be32), run(&counted_text, .{ .counted = 0 }), run(&counted_text, .{ .counted = 0 }) };
    const text_record = [_]Field{ unknown(span.word), unknown(span.word), be32, be16, be16, be16, be16, unknown(span.four_words), be32, be32, unknown(span.seven_words), run(&counted_text, .rest) };
    const bookmark_list = [_]Field{ count(.be32), run(&bookmark_entry_a, .{ .counted = 0 }), count(.be32), run(&bookmark_entry_b, .{ .counted = 2 }) };
    const vers_block = [_]Field{ be32, be16, text, text };
    const save_record = [_]Field{ be32, be32, be32, be32, be16, be16, be16, be16, be32, be32, be16, be16, be32, unknown(span.three_words), unknown(span.four_words), be32, be32, be16, be16, unknown(span.four_words) } ++
        [_]Field{ optional(unknown(span.four_words)), optional(be32), optional(be32), optional(unknown(span.four_words)), optional(byte), optional(unknown(span.three_bytes)), optional(be32), optional(unknown(span.four_words)) };
    const tag_store_prefixed = [_]Field{ count(.be32), run(&tag_prefixed, .{ .counted = 0 }) };
    const tag_store_inclusive = [_]Field{ count(.be32), run(&tag_inclusive, .{ .counted = 0 }) };
    const diagram_tag_store_prefixed = [_]Field{ count(.be32), run(&object_prefixed, .{ .counted = 0 }) };
    const diagram_tag_store_inclusive = [_]Field{ count(.be32), run(&object_inclusive, .{ .counted = 0 }) };
    const font_table = font_head;
    const connector_pane_index = [_]Field{be16};
    const front_panel_type_index = [_]Field{be16};
    const front_panel_type_labview7 = [_]Field{ length(.be16, 0), bytes(.@"opaque", .rest) };
    const icon8 = [_]Field{bytes(.@"opaque", .{ .fixed = iconBytes(8) })};
    const icon4 = [_]Field{bytes(.@"opaque", .{ .fixed = iconBytes(4) })};
    const icon1 = [_]Field{bytes(.@"opaque", .{ .fixed = iconBytes(1) })};
    const png_stream = png_header ++ [_]Field{png_end};
    const mng_stream = [_]Field{ constant(.mng_signature), constant(.mng_header_length), constant(.mng_header_type), be32, be32, be32, be32, be32, be32, be32, be32, run(&png_chunk, .{ .until = .{ .field = 1, .last = fourCc("MEND") } }) };
    const data_space_header_only = picture_head ++ [_]Field{unknown(span.three_halves)};
    const data_space_png = picture_head ++ [_]Field{ unknown(span.three_words), be32 } ++ picture_copies ++ png_header ++ [_]Field{ png_end, bytes(.@"opaque", .rest) };
    const data_space_padded_png = picture_head ++ [_]Field{ unknown(span.three_words), be32 } ++ picture_copies ++ [_]Field{unknown(span.two_bytes)} ++ png_header ++ [_]Field{ png_end, bytes(.@"opaque", .rest) };
    const data_space_raster = picture_head ++ [_]Field{ unknown(span.three_words), count(.be32) } ++ picture_copies ++ [_]Field{ blob(.{ .raster = .{ .width = 1, .height = 2, .depth = 3, .pixels = 5 } }, .{ .counted = 5 }), bytes(.@"opaque", .rest) };
    const path = [_]Field{ constant(.path0), length(.be32, 2), be16, count(.be16), run(&pascal, .{ .counted = 3 }) };
    const emf_metafile = [_]Field{ constant(.emf_header_type), length(.le32, 0), le32, le32, le32, le32, le32, le32, le32, le32, constant(.emf_signature), le32, le32, le32, le16, constant(.zero16), le32, le32, le32, le32, le32, le32, le32, bytes(.@"opaque", .{ .sized = 1 }), run(&emf_record, .{ .until = .{ .field = 0, .last = @backingInt(lw.catalogue.EmfRecordType.eof) } }) };
    const instance_file = [_]Field{ constant(.rsrc), bytes(.@"opaque", .rest) };
    const instance_directory = [_]Field{ count(.be32), run(&instance_slot, .{ .counted = 0 }) };
    const compiled_code = [_]Field{ le32, be32, le32, le32, le32, constant(.code_tag), bytes(.@"opaque", .rest) };
};

fn fixedLen(comptime list: []const Field) usize {
    var n: usize = 0;
    for (list) |f| n += switch (f.is) {
        .int, .count => |w| w.len(),
        else => unreachable,
    };
    return n;
}

pub fn fieldsOf(layout: Layout) []const Field {
    return switch (layout) {
        inline else => |l| &@field(described, @tagName(l)),
    };
}

pub const Version = lw.data_space.Version;

const When = union(enum) { always, len: u32, starts: struct { at: u32, with: Constant }, holds_length: Word, from: Version, before: Version };

const bare_from: Version = .{ .major = 8, .minor = 0 };
const prefixed_from: Version = .{ .major = 15, .minor = 0 };

const Choice = struct { tag: u32, when: When = .always, layout: Layout };

fn choose(comptime tag: *const [4]u8, comptime layout: Layout) Choice {
    return .{ .tag = fourCc(tag), .layout = layout };
}

fn chooseWhen(comptime tag: *const [4]u8, when: When, comptime layout: Layout) Choice {
    return .{ .tag = fourCc(tag), .when = when, .layout = layout };
}

const index_len = 2;
const picture_header_only_len = 16;
const picture_png_at = 46;
const picture_padded_png_at = 48;

const choices = [_]Choice{
    choose("MUID", .max_uid),
    choose("CPD2", .connector_pane_data),
    choose("TITL", .title),
    choose("RTSG", .signature),
    choose("OBSG", .signature),
    choose("CCSG", .signature),
    choose("SCSR", .source_signature),
    choose("DLDR", .dldr_record),
    choose("FPEx", .link_entry_words),
    choose("BDEx", .link_entry_words),
    choose("STRG", .string_block),
    choose("HLPT", .string_block),
    choose("GCDI", .gcdi_record),
    choose("COUT", .cout_record),
    choose("FPSE", .section_entry),
    choose("BDSE", .section_entry),
    choose("PICC", .picc_record),
    choose("HIST", .history),
    choose("NUID", .id_table),
    choose("SUID", .uid_value_table),
    choose("BNID", .uid_value_table),
    choose("BFAL", .align_table),
    choose("PRT ", .print_record),
    choose("GCPR", .gcpr_record),
    choose("VPDP", .vpdp_record),
    choose("IPSR", .offset_table),
    choose("CNST", .node_uid_set),
    choose("LPIN", .node_uid_set),
    choose("BDPW", .password_record),
    choose("CPMp", .connector_pane_map),
    choose("LIBN", .library_names),
    choose("CPST", .polymorphic_names),
    choose("CPSP", .polymorphic_names),
    choose("CCST", .conditional_symbols),
    choose("TRec", .text_record),
    choose("BKMK", .bookmark_list),
    choose("vers", .vers_block),
    choose("LVSR", .save_record),
    chooseWhen("VITS", .{ .from = prefixed_from }, .tag_store_prefixed),
    chooseWhen("VITS", .{ .before = bare_from }, .tag_store_inclusive),
    chooseWhen("BDTS", .{ .from = prefixed_from }, .diagram_tag_store_prefixed),
    chooseWhen("BDTS", .{ .before = bare_from }, .diagram_tag_store_inclusive),
    chooseWhen("CONP", .{ .len = index_len }, .connector_pane_index),
    chooseWhen("CPC2", .{ .len = index_len }, .connector_pane_index),
    chooseWhen("FPTD", .{ .len = index_len }, .front_panel_type_index),
    chooseWhen("FPTD", .{ .holds_length = .be16 }, .front_panel_type_labview7),
    choose("icl8", .icon8),
    choose("icl4", .icon4),
    choose("ICON", .icon1),
    choose("FTAB", .font_table),
    chooseWhen("MNGI", .{ .starts = .{ .at = 0, .with = .png_signature } }, .png_stream),
    choose("MNGI", .mng_stream),
    chooseWhen("DSIM", .{ .len = picture_header_only_len }, .data_space_header_only),
    chooseWhen("DSIM", .{ .starts = .{ .at = picture_png_at, .with = .png_signature } }, .data_space_png),
    chooseWhen("DSIM", .{ .starts = .{ .at = picture_padded_png_at, .with = .png_signature } }, .data_space_padded_png),
    choose("DSIM", .data_space_raster),
    choose("HLPP", .path),
    choose("DLLP", .path),
    choose("WEMF", .emf_metafile),
    chooseWhen("VINS", .{ .starts = .{ .at = 0, .with = .rsrc } }, .instance_file),
    choose("VINS", .instance_directory),
    choose("VICD", .compiled_code),
};

fn holds(when: When, body: []const u8, version: ?Version) bool {
    return switch (when) {
        .from => |v| if (version) |own| own.isAtLeast(v) else false,
        .before => |v| if (version) |own| !own.isAtLeast(v) else false,
        .always => true,
        .len => |n| body.len == n,
        .starts => |s| s.at <= body.len and std.mem.startsWith(u8, body[s.at..], s.with.bytes()),
        .holds_length => |w| body.len >= w.len() and w.read(body) == body.len,
    };
}

pub fn layoutOf(tag: u32, body: []const u8, version: ?Version) ?Layout {
    for (choices) |c| {
        if (c.tag == tag and holds(c.when, body, version)) return c.layout;
    }
    return null;
}

pub fn claims(tag: u32) bool {
    for (choices) |c| {
        if (c.tag == tag) return true;
    }
    return false;
}

const chunk_type_len = @sizeOf(u32);
const crc_len = @sizeOf(u32);

pub const ChunkType = enum(u32) {
    image_header = fourCc("IHDR"),
    image_data = fourCc("IDAT"),
    image_end = fourCc("IEND"),
    _,
};

const ColorType = enum(u8) {
    gray = 0,
    rgb = 2,
    palette = 3,
    gray_alpha = 4,
    rgba = 6,
    _,

    fn channels(c: ColorType) ?u32 {
        return switch (c) {
            .gray, .palette => 1,
            .gray_alpha => 2,
            .rgb => 3,
            .rgba => 4,
            _ => null,
        };
    }
};

const Interlace = enum(u8) { none = 0, adam7 = 1, _ };

const Pass = struct { x: u32, y: u32, dx: u32, dy: u32 };

const adam7 = [_]Pass{
    .{ .x = 0, .y = 0, .dx = 8, .dy = 8 },
    .{ .x = 4, .y = 0, .dx = 8, .dy = 8 },
    .{ .x = 0, .y = 4, .dx = 4, .dy = 8 },
    .{ .x = 2, .y = 0, .dx = 4, .dy = 4 },
    .{ .x = 0, .y = 2, .dx = 2, .dy = 4 },
    .{ .x = 1, .y = 0, .dx = 2, .dy = 2 },
    .{ .x = 0, .y = 1, .dx = 1, .dy = 2 },
};

const whole_image: Pass = .{ .x = 0, .y = 0, .dx = 1, .dy = 1 };
const filter_len = 1;

pub const ImageHeader = struct {
    width: u32,
    height: u32,
    depth: u8,
    color: ColorType,
    interlace: Interlace,

    pub const header_len = 13;
    pub const width_at = 0;
    pub const height_at = 4;
    pub const depth_at = 8;
    const color_at = 9;
    const interlace_at = 12;

    fn of(data: []const u8) ?ImageHeader {
        if (data.len != header_len) return null;
        return .{
            .width = Word.be32.read(data[width_at..]),
            .height = Word.be32.read(data[height_at..]),
            .depth = data[depth_at],
            .color = @fromBackingInt(data[color_at]),
            .interlace = @fromBackingInt(data[interlace_at]),
        };
    }

    fn passBytes(h: ImageHeader, pass: Pass, bits: u64) u64 {
        if (h.width <= pass.x or h.height <= pass.y) return 0;
        const w: u64 = (h.width - pass.x + pass.dx - 1) / pass.dx;
        const rows: u64 = (h.height - pass.y + pass.dy - 1) / pass.dy;
        return rows * (filter_len + (w * bits + byte_bits - 1) / byte_bits);
    }

    fn rawLen(h: ImageHeader) ?u64 {
        const bits = @as(u64, h.color.channels() orelse return null) * h.depth;
        return switch (h.interlace) {
            .none => h.passBytes(whole_image, bits),
            .adam7 => total: {
                var n: u64 = 0;
                for (adam7) |pass| n += h.passBytes(pass, bits);
                break :total n;
            },
            _ => null,
        };
    }
};

const ImageData = struct {
    store: *store_file.Store,
    inflater: *lw.inflate.Inflater,
    pixels: *std.ArrayList(u8),
    header: ?ImageHeader = null,
    cells: std.ArrayList(u32) = .empty,
    joined: std.ArrayList(u8) = .empty,
    broken: bool = false,

    fn deinit(i: *ImageData) void {
        i.cells.deinit(i.store.gpa);
        i.joined.deinit(i.store.gpa);
    }

    fn chunks(i: *ImageData, list: Cell) DecodeError!void {
        const s = i.store;
        for (s.run(list)) |kid| {
            if (kid.kind == .chunk) {
                try i.chunks(kid);
                continue;
            }
            if (kid.kind != .record) continue;
            const parts = s.run(kid);
            if (parts.len != png_chunk.len) continue;
            const data = parts[chunk_data_at];
            switch (@as(ChunkType, @fromBackingInt(parts[chunk_type_at].a))) {
                .image_header => i.header = ImageHeader.of(s.bytesOf(data)),
                .image_data => {
                    if (data.kind != .blob) i.broken = true;
                    try i.joined.appendSlice(s.gpa, s.bytesOf(data));
                    try i.cells.append(s.gpa, kid.a + chunk_data_at);
                },
                .image_end => try i.image(),
                _ => {},
            }
        }
    }

    fn inflates(i: *ImageData) DecodeError!bool {
        if (i.broken) return false;
        const header = i.header orelse return false;
        const expected = header.rawLen() orelse return false;
        if (expected > lw.inflate.max_inflated) return false;
        i.pixels.clearRetainingCapacity();
        const out = try i.pixels.addManyAsSlice(i.store.gpa, @intCast(expected));
        const inflated = try i.inflater.inflate(i.joined.items, out) orelse return false;
        return inflated.len == expected and inflated.read == i.joined.items.len;
    }

    fn image(i: *ImageData) DecodeError!void {
        const s = i.store;
        defer {
            i.cells.clearRetainingCapacity();
            i.joined.clearRetainingCapacity();
            i.broken = false;
        }
        if (i.cells.items.len == 0 or try i.inflates()) return;
        for (i.cells.items) |at| s.cells.ptr(at)[0].kind = .@"opaque";
    }
};

const Frame = struct {
    child: [max_fields]u32 = undefined,
    value: [max_fields]u32 = undefined,
    start: [max_fields]usize = undefined,
    sized: [max_fields]bool = @splat(false),
};

pub const Interpreter = struct {
    b: *Builder,
    inflater: *lw.inflate.Inflater,
    pixels: *std.ArrayList(u8),

    fn left(d: *const Interpreter, at: usize) usize {
        return d.b.body.len - at;
    }

    fn extentOf(d: *Interpreter, list: []const Field, f: *Frame, extent: Extent, at: usize, unit: usize) DecodeError!?usize {
        return switch (extent) {
            .fixed => |n| if (@as(usize, n) * unit > d.left(at)) error.Stop else n,
            .counted => |k| if (@as(usize, f.value[k]) * unit > d.left(at)) error.Stop else f.value[k],
            .rest => if (unit == 0) null else if (d.left(at) % unit != 0) error.Stop else d.left(at) / unit,
            .sized => |k| sized: {
                const stated = f.value[k];
                const held = at - f.start[list[k].is.length.from];
                if (stated < held or stated - held > d.left(at)) return error.Stop;
                break :sized stated - held;
            },
            .until => null,
        };
    }

    fn bind(d: *Interpreter, list: []const Field, f: *Frame, extent: Extent, child: u32) void {
        switch (extent) {
            .counted => |k| {
                const rule = f.child[k];
                if (d.b.kids.items[d.b.frames.items[d.b.frames.items.len - 1] + rule].a == rule) d.b.point(rule, child);
            },
            .sized => |k| {
                d.b.measure(f.child[k], f.child[list[k].is.length.from], child);
                f.sized[k] = true;
            },
            else => {},
        }
    }

    fn element(d: *Interpreter, of: []const Field, at: usize) DecodeError!struct { end: usize, value: u32 } {
        if (of.len == 1) {
            var f: Frame = .{};
            const end = try d.one(of, &f, 0, at);
            return .{ .end = end, .value = f.value[0] };
        }
        try d.b.open();
        var f: Frame = .{};
        const end = try d.fields(of, &f, at);
        try d.b.closeAdd(.record);
        return .{ .end = end, .value = 0 };
    }

    fn runOf(d: *Interpreter, list: []const Field, of: []const Field, f: *Frame, extent: Extent, at: usize) DecodeError!usize {
        try d.b.open();
        var end = at;
        switch (extent) {
            .until => |u| while (true) {
                if (end == d.b.body.len) return error.Stop;
                try d.b.open();
                var inner: Frame = .{};
                const next = try d.fields(of, &inner, end);
                try d.b.closeAdd(.record);
                if (next == end) return error.Stop;
                end = next;
                if (inner.value[u.field] == u.last) break;
            },
            else => {
                const n = try d.extentOf(list, f, extent, at, 0);
                var done: usize = 0;
                while (if (n) |limit| done < limit else end < d.b.body.len) : (done += 1) {
                    const next = (try d.element(of, end)).end;
                    if (next == end) return error.Stop;
                    end = next;
                }
            },
        }
        try d.b.closeAdd(.list);
        return end;
    }

    fn one(d: *Interpreter, list: []const Field, f: *Frame, i: usize, at: usize) DecodeError!usize {
        const b = d.b;
        f.start[i] = at;
        f.child[i] = b.next();
        switch (list[i].is) {
            .int => |w| {
                f.value[i] = try b.int(w, at);
                return at + w.len();
            },
            .constant => |c| {
                try b.constant(c, at);
                return at + c.bytes().len;
            },
            .count => |w| {
                f.value[i] = (try b.count(w, at)).value;
                return at + w.len();
            },
            .length => |l| {
                f.value[i] = (try b.length(l.word, at)).value;
                return at + l.word.len();
            },
            .copy => |k| {
                const word = list[k].is.int;
                if (at > b.body.len or word.len() > d.left(at) or word.read(b.body[at..]) != f.value[k]) return error.Stop;
                try b.copy(f.child[k]);
                return at + word.len();
            },
            .bytes => |r| {
                const n = (try d.extentOf(list, f, r.extent, at, 1)) orelse return error.Stop;
                try b.add(switch (r.class) {
                    .value => b.array(.u8, at, n),
                    .blob => b.span(if (d.passes(r.check.?, f, at, n)) .blob else .@"opaque", at, n),
                    .@"opaque" => b.span(.@"opaque", at, n),
                });
                d.bind(list, f, r.extent, f.child[i]);
                return at + n;
            },
            .words => |r| {
                const n = (try d.extentOf(list, f, r.extent, at, r.word.len())) orelse return error.Stop;
                try b.add(b.array(r.word, at, n * r.word.len()));
                d.bind(list, f, r.extent, f.child[i]);
                return at + n * r.word.len();
            },
            .text => {
                if (at >= b.body.len or b.body[at] > d.left(at) - 1) return error.Stop;
                var c = b.span(.text, at + 1, b.body[at]);
                c.lead = @backingInt(store_file.Prefix.pascal);
                try b.add(c);
                return at + 1 + b.body[at];
            },
            .run => |r| {
                const end = try d.runOf(list, r.of, f, r.extent, at);
                d.bind(list, f, r.extent, f.child[i]);
                return end;
            },
            .zeros => |z| return b.zeros(.sibling, z.unit, f.child[z.from], at, f.start[z.from]),
        }
    }

    fn fields(d: *Interpreter, list: []const Field, f: *Frame, start: usize) DecodeError!usize {
        var at = start;
        for (list, 0..) |field, i| {
            if (field.optional and at == d.b.body.len) {
                for (list[i..]) |rest| if (!rest.optional) return error.Stop;
                break;
            }
            at = try d.one(list, f, i, at);
        }
        const last = d.b.next() -% 1;
        for (list, 0..) |field, i| {
            if (field.is != .length or f.sized[i] or i >= list.len) continue;
            const from = field.is.length.from;
            if (f.value[i] != at - f.start[from]) return error.Stop;
            d.b.measure(f.child[i], f.child[from], last);
        }
        return at;
    }

    fn passes(d: *const Interpreter, check: Check, f: *const Frame, at: usize, n: usize) bool {
        const body = d.b.body;
        return switch (check) {
            .chunk_crc => at >= chunk_type_len and body.len - at - n >= crc_len and
                deflate.crc32(body[at - chunk_type_len .. at + n]) == Word.be32.read(body[at + n ..]),
            .raster => |r| @as(u64, f.value[r.width]) * f.value[r.height] * f.value[r.depth] / byte_bits == f.value[r.pixels],
        };
    }

    fn imageData(d: *Interpreter, c: Cell) DecodeError!void {
        const s = d.b.store;
        var data: ImageData = .{ .store = s, .inflater = d.inflater, .pixels = d.pixels };
        defer data.deinit();
        const kids = s.run(c);
        for (kids, 0..) |kid, k| {
            if (kid.kind == .constant and kid.a == @backingInt(Constant.png_header_type) and k + 1 + header_fields <= kids.len) {
                var header: [ImageHeader.header_len + @sizeOf(u32)]u8 = undefined;
                var at: usize = 0;
                for (kids[k + 1 ..][0..header_fields]) |field| {
                    const word = std.enums.fromInt(Word, field.lead) orelse break;
                    _ = word.write(field.value(), header[at..][0..@sizeOf(u32)]);
                    at += word.len();
                }
                data.header = ImageHeader.of(header[0..at]);
            }
            if (kid.kind == .list) try data.chunks(kid);
        }
        try data.image();
    }

    fn fontTable(d: *Interpreter) DecodeError!Cell {
        const b = d.b;
        try b.open();
        var f: Frame = .{};
        var at = try d.fields(&font_head, &f, 0);
        const first = comptime fixedLen(font_head[0 .. font_count + 1]);
        const entry = comptime fixedLen(&font_entry);
        try b.open();
        for (0..f.value[font_count]) |k| {
            const offset = Word.be32.read(b.body[first + k * entry ..]);
            if (offset == unlocated) continue;
            if (offset != at) return error.Stop;
            var name: Frame = .{};
            at = try d.one(&pascal, &name, 0, at);
        }
        try b.closeAdd(.list);
        if (at != b.body.len) return error.Stop;
        return b.close(.record);
    }

    pub fn decode(d: *Interpreter, layout: Layout) DecodeError!Cell {
        if (layout == .font_table) return d.fontTable();
        try d.b.open();
        var f: Frame = .{};
        if (try d.fields(fieldsOf(layout), &f, 0) != d.b.body.len) return error.Stop;
        const c = try d.b.close(.record);
        switch (layout) {
            .png_stream, .mng_stream, .data_space_png, .data_space_padded_png => try d.imageData(c),
            else => {},
        }
        return c;
    }
};
