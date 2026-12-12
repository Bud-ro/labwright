const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const types = @import("types.zig");
const dataspace = @import("dataspace.zig");
const typed = @import("typed.zig");
const variant = @import("variant.zig");
const icon_edit = @import("icon_edit.zig");
const heap = @import("heap.zig");
const Builder = doc_file.Builder;
const Table = rows.Table;
const Span = rows.Span;
const gpa = doc_file.gpa;
const Out = types.Out;

pub const TextForm = enum(u32) { pascal, counted, path, list, symbols, bookmarks, slots, paths, counted_list, short_list, _ };
pub const NumberForm = enum(u32) { words, counted, halves, little_counted, records, scopes, zeros, bytes, little_words, _ };
pub const Scope = enum(u8) { none, item, open, close, _ };
pub const DigestForm = enum(u32) { plain, versioned, _ };
pub const TypeRefForm = enum(u32) { index, pool, prefixed, _ };
pub const ImageForm = enum(u32) { header, png, padded_png, raster, _ };
pub const PictureForm = enum(u32) { png, mng, _ };
pub const TagStoreForm = enum(u32) { vi, diagram, _ };
pub const Framing = enum(u32) { bare, length, self_length, _ };
pub const CodeForm = enum(u32) { image, regions, lists, _ };
pub const SaveTail = enum(u32) { none, words, guid, guid_byte, guid_words, digest, other, _ };

const word = 4;
const half = 2;
const slot_len = 256;
const digest_len = 16;
const icon_side = 32;
const byte_bits = 8;
const cout_words = 2;
const print_zeros48 = 28;
const print_zeros120 = 8;
const path_magic = "PTH0";
const png_signature = "\x89PNG\r\n\x1a\n";
const mng_signature = "\x8aMNG\r\n\x1a\n";
const emf_signature = " EMF";
const directory_magic = "adir";

const image = struct {
    const header_len = 16;
    const short_head = 6;
    const zero10 = 2;
    const gap = 6;
    const padded_gap = 8;
    const gap_at = 40;
    const png_at = gap_at + gap;
    const padded_png_at = gap_at + padded_gap;
};

const picture = struct {
    const png_header_len = 13;
    const mng_header_len = 28;
    const ihdr = "IHDR";
    const mhdr = "MHDR";
    const iend = rows.fourcc("IEND");
    const mend = rows.fourcc("MEND");
};

const save_tail = struct {
    const words = 2 * word;
    const guid = words + digest_len;
    const guid_byte = guid + 1;
    const guid_words = guid + 2 * word;
    const digest = guid_words + digest_len;
};

fn saveTailLayout(comptime f: SaveTail) Layout {
    const words: []const Field = &.{ int(.be32, "unknown112"), int(.be32, "unknown116") };
    const guid = words ++ &[_]Field{bytes("unknown120", digest_len)};
    return switch (f) {
        .none => &.{},
        .words => words,
        .guid => guid,
        .guid_byte => guid ++ &[_]Field{int(.u8, "unknown136")},
        .guid_words => guid ++ &[_]Field{ int(.be32, "unknown136"), int(.be32, "unknown140") },
        .digest => guid ++ &[_]Field{ int(.be32, "unknown136"), int(.be32, "unknown140"), bytes("digest144", digest_len) },
        .other, _ => &.{rest("tail")},
    };
}

const code = struct {
    const head_tag = "code";
    const table_mark: u32 = 0xBADEEBAD;
    const trailer_tag = "CODE";
    const words_flag: u32 = 0x100;
    const list_close: u32 = 1;
    const counted: u32 = 1;
    const table_zeros = 2 * word;
    const table_head = 3 * word + table_zeros;
    const fixup_len = 3 * word;
    const list_head = 2 * word;
    const text_align = word;
    const narrow = [_]u32{ rows.fourcc("i386"), rows.fourcc("m386") };
    const wide = [_]u32{ rows.fourcc("wx64"), rows.fourcc("mx64"), rows.fourcc("AM64") };
    const narrow_width = 4;
    const wide_width = 8;

    fn addressWidth(architecture: u32) ?usize {
        if (std.mem.indexOfScalar(u32, &narrow, architecture) != null) return narrow_width;
        if (std.mem.indexOfScalar(u32, &wide, architecture) != null) return wide_width;
        return null;
    }

    fn padding(len: usize) usize {
        return (text_align - len % text_align) % text_align;
    }
};

const pict = struct {
    const version = "\x00\x11\x02\xff";
    const matrix_words = 9;
    const description_len = 86;
    const name_len = 32;
    const description_reserved = 6;
    const raw_codec = "raw ";
    const reserved_per_high_byte = 2;
    const high_byte_shift = 8;
};

const PictOp = enum(u16) { end = 0x00ff, compressed_quicktime = 0x8200, _ };

const PictCount = struct { at: u8 = 0, int: Int };

const PictData = union(enum) { fixed: u16, counted: PictCount, region, high_byte, unsupported };

const PictRange = struct { through: u16, data: PictData };

fn pictFixed(comptime through: u16, comptime n: u16) PictRange {
    return .{ .through = through, .data = .{ .fixed = n } };
}

fn pictCounted(comptime through: u16, comptime count: PictCount) PictRange {
    return .{ .through = through, .data = .{ .counted = count } };
}

const short_count: PictCount = .{ .int = .be16 };
const long_count: PictCount = .{ .int = .be32 };
const comment_count: PictCount = .{ .at = half, .int = .be16 };
const long_text_count: PictCount = .{ .at = word, .int = .u8 };
const dh_text_count: PictCount = .{ .at = 1, .int = .u8 };
const dhdv_text_count: PictCount = .{ .at = half, .int = .u8 };

const pict_opcodes = [_]PictRange{
    pictFixed(0x0000, 0),
    .{ .through = 0x0001, .data = .region },
    pictFixed(0x0002, 8),
    pictFixed(0x0003, 2),
    pictFixed(0x0004, 1),
    pictFixed(0x0005, 2),
    pictFixed(0x0007, 4),
    pictFixed(0x0008, 2),
    pictFixed(0x000a, 8),
    pictFixed(0x000c, 4),
    pictFixed(0x000d, 2),
    pictFixed(0x000f, 4),
    pictFixed(0x0010, 8),
    pictFixed(0x0011, 2),
    .{ .through = 0x0014, .data = .unsupported },
    pictFixed(0x0016, 2),
    pictFixed(0x0019, 0),
    pictFixed(0x001b, 6),
    pictFixed(0x001c, 0),
    pictFixed(0x001d, 6),
    pictFixed(0x001e, 0),
    pictFixed(0x001f, 6),
    pictFixed(0x0020, 8),
    pictFixed(0x0021, 4),
    pictFixed(0x0022, 6),
    pictFixed(0x0023, 2),
    pictCounted(0x0027, short_count),
    pictCounted(0x0028, long_text_count),
    pictCounted(0x002a, dh_text_count),
    pictCounted(0x002b, dhdv_text_count),
    pictCounted(0x002c, short_count),
    pictFixed(0x002d, 10),
    pictFixed(0x002e, 8),
    pictCounted(0x002f, short_count),
    pictFixed(0x0037, 8),
    pictFixed(0x003f, 0),
    pictFixed(0x0047, 8),
    pictFixed(0x004f, 0),
    pictFixed(0x0057, 8),
    pictFixed(0x005f, 0),
    pictFixed(0x0067, 12),
    pictFixed(0x006f, 4),
    .{ .through = 0x0077, .data = .region },
    pictFixed(0x007f, 0),
    .{ .through = 0x0087, .data = .region },
    pictFixed(0x008f, 0),
    .{ .through = 0x0091, .data = .unsupported },
    pictCounted(0x0097, short_count),
    .{ .through = 0x009b, .data = .unsupported },
    pictCounted(0x009f, short_count),
    pictFixed(0x00a0, 2),
    pictCounted(0x00a1, comment_count),
    pictCounted(0x00af, short_count),
    pictFixed(0x00cf, 0),
    pictCounted(0x00fe, long_count),
    pictFixed(0x00ff, 0),
    .{ .through = 0x7fff, .data = .high_byte },
    pictFixed(0x80ff, 0),
    pictCounted(0xffff, long_count),
};

fn intAt(comptime i: Int, d: []const u8, at: usize) Fault!u32 {
    const n = @sizeOf(i.Type());
    if (at + n > d.len) return error.Fault;
    return std.mem.readInt(i.Type(), d[at..][0..n], i.endian());
}

fn pictDataLength(op: u16, d: []const u8) Fault!usize {
    const data = for (pict_opcodes) |e| {
        if (op <= e.through) break e.data;
    } else unreachable;
    return switch (data) {
        .fixed => |n| n,
        .high_byte => @as(usize, op >> pict.high_byte_shift) * pict.reserved_per_high_byte,
        .region => {
            const n = try intAt(.be16, d, 0);
            return if (n < half) error.Fault else n;
        },
        .counted => |c| switch (c.int) {
            inline else => |i| @as(usize, c.at) + @sizeOf(i.Type()) + try intAt(i, d, c.at),
        },
        .unsupported => error.Fault,
    };
}

const emf = struct {
    const header_type = 1;
    const end_type = 14;
    const fixed_head = 88;
    const record_head = 8;
    const alignment = 4;
};

const version_8_0: u32 = 0x08000000;
pub const version_8_6: u32 = 0x08600000;
const version_15_0: u32 = 0x15000000;
pub const version_mask: u32 = 0xfff00000;

const Int = enum {
    u8,
    be16,
    be32,
    le16,
    le32,

    fn Type(comptime i: Int) type {
        return switch (i) {
            .u8 => u8,
            .be16, .le16 => u16,
            .be32, .le32 => u32,
        };
    }

    fn endian(i: Int) std.builtin.Endian {
        return switch (i) {
            .le16, .le32 => .little,
            else => .big,
        };
    }
};

const Count = union(enum) { prefix: Int, fixed: u32, fit, until_end };

const Repeat = struct { counter: Count, per: u32 = 1, stride: usize = 0 };

const Group = struct { table: Table, first: []const u8, count: []const u8, repeat: Repeat, element: Layout };

const Kind = enum { int, bytes, maybe, rest, pascal, counted, magic, zeros, slack, again, tail_length, group };

const Field = struct {
    kind: Kind,
    name: []const u8 = "",
    int: Int = .be32,
    len: usize = 0,
    magic: []const u8 = "",
    group: ?*const Group = null,
    extent: bool = true,
};

const Layout = []const Field;

fn int(comptime i: Int, comptime name: []const u8) Field {
    return .{ .kind = .int, .name = name, .int = i };
}
fn ints(comptime i: Int, comptime names: []const []const u8) [names.len]Field {
    var fs: [names.len]Field = undefined;
    for (names, 0..) |n, k| fs[k] = int(i, n);
    return fs;
}
fn bytes(comptime name: []const u8, comptime len: usize) Field {
    return .{ .kind = .bytes, .name = name, .len = len };
}
fn maybe(comptime name: []const u8, comptime len: usize) Field {
    return .{ .kind = .maybe, .name = name, .len = len };
}
fn rest(comptime name: []const u8) Field {
    return .{ .kind = .rest, .name = name };
}
fn pascal(comptime name: []const u8) Field {
    return .{ .kind = .pascal, .name = name };
}
fn counted(comptime name: []const u8) Field {
    return .{ .kind = .counted, .name = name };
}
fn magic(comptime m: []const u8) Field {
    return .{ .kind = .magic, .magic = m };
}
fn zeros(comptime len: usize) Field {
    return .{ .kind = .zeros, .len = len };
}
fn again(comptime i: Int, comptime name: []const u8) Field {
    return .{ .kind = .again, .name = name, .int = i };
}
fn unmarked(comptime f: Field) Field {
    var g = f;
    g.extent = false;
    return g;
}
fn many(comptime table: Table, comptime rows_name: []const u8, comptime repeat: Repeat, comptime element: Layout) Field {
    return .{ .kind = .group, .group = &.{ .table = table, .first = rows_name ++ "_first", .count = rows_name ++ "_count", .repeat = repeat, .element = element } };
}

const pascal_text: Layout = &.{pascal("text")};
const counted_text: Layout = &.{counted("text")};
const word32: Layout = &.{int(.be32, "value")};
const number_record: Layout = &.{ int(.be32, "word"), int(.be32, "second"), int(.u8, "byte") };

fn textLayout(comptime f: TextForm) Layout {
    return switch (f) {
        .pascal => &.{ pascal("text"), rest("rest") },
        .counted => &.{ counted("text"), .{ .kind = .slack, .name = "slack" }, rest("rest") },
        .path => &.{ magic(path_magic), .{ .kind = .tail_length, .int = .be32 }, int(.be16, "value"), many(.text, "texts", .{ .counter = .{ .prefix = .be16 } }, pascal_text), rest("rest") },
        .list => &.{ many(.text, "texts", .{ .counter = .{ .prefix = .be32 } }, pascal_text), rest("rest") },
        .symbols => &.{ many(.text, "texts", .{ .counter = .{ .prefix = .be32 }, .per = 2 }, counted_text), rest("rest") },
        .slots => &.{ many(.text, "texts", .{ .counter = .{ .prefix = .be32 }, .stride = slot_len }, pascal_text), rest("rest") },
        .counted_list => &.{ many(.text, "texts", .{ .counter = .until_end }, counted_text), rest("rest") },
        .short_list => &.{ many(.text, "texts", .{ .counter = .{ .prefix = .be16 } }, pascal_text), rest("rest") },
        else => unreachable,
    };
}

fn numberLayout(comptime f: NumberForm) Layout {
    return switch (f) {
        .words => &.{ many(.word, "words", .{ .counter = .fit }, word32), rest("rest") },
        .counted => &.{ many(.word, "words", .{ .counter = .{ .prefix = .be32 } }, word32), rest("rest") },
        .halves => &.{ many(.word, "words", .{ .counter = .until_end }, &.{int(.be16, "value")}), rest("rest") },
        .little_counted => &.{ many(.word, "words", .{ .counter = .{ .prefix = .le16 } }, &.{int(.le16, "value")}), rest("rest") },
        .records => &.{ many(.number_record, "records", .{ .counter = .{ .prefix = .be32 } }, number_record), rest("rest") },
        .zeros => &.{ .{ .kind = .slack, .name = "value" }, rest("rest") },
        .bytes => &.{ many(.word, "words", .{ .counter = .until_end }, &.{int(.u8, "value")}), rest("rest") },
        .little_words => &.{ many(.word, "words", .{ .counter = .fit }, &.{int(.le32, "value")}), rest("rest") },
        .scopes, _ => unreachable,
    };
}

const cout_layout: Layout = &.{ many(.word, "words", .{ .counter = .{ .fixed = cout_words } }, word32), rest("rest") };

const digests = [_]Field{ bytes("digest", digest_len), maybe("second", digest_len), maybe("third", digest_len), rest("rest") };

fn digestLayout(comptime f: DigestForm) Layout {
    return switch (f) {
        .plain => &digests,
        .versioned => &([_]Field{int(.le32, "version")} ++ digests),
        _ => unreachable,
    };
}

const layouts = struct {
    const version: Layout = &.{ int(.be32, "version"), int(.be16, "region"), pascal("version_text"), pascal("info_text"), rest("rest") };
    const save_record: Layout = &(ints(.be32, &.{ "version", "status_flags", "option_flags", "flags12" }) ++
        ints(.be16, &.{ "unknown16", "window_flags", "hidden_buttons", "front_panel_flags" }) ++
        ints(.be32, &.{ "state_flags", "unknown28" }) ++
        ints(.be16, &.{ "priority", "vi_type" }) ++
        [_]Field{int(.be32, "execution_system")} ++
        ints(.be32, &.{ "unknown40", "unknown44", "unknown48" }) ++
        [_]Field{bytes("unknown52", 16)} ++
        ints(.be32, &.{ "front_panel_grid", "block_diagram_grid" }) ++
        ints(.be16, &.{ "region", "control_style" }) ++
        [_]Field{ bytes("unknown80", 16), maybe("digest96", digest_len) });
    const history: Layout = &(ints(.be32, &.{ "format_version", "flags", "revision", "reserved12" }) ++
        [_]Field{int(.be32, "unknown16")} ++
        ints(.be16, &.{ "top", "left", "bottom", "right" }) ++
        ints(.be32, &.{ "reserved28", "reserved32" }) ++
        [_]Field{int(.be32, "unknown36")});
    const font_table: Layout = &(ints(.be16, &.{ "version", "platform", "predefined_slots" }) ++
        [_]Field{many(.font, "fonts", .{ .counter = .{ .prefix = .be16 } }, font)});
    const font: Layout = &([_]Field{ int(.be32, "name_offset"), int(.be16, "size"), int(.u8, "flags"), int(.u8, "style") } ++
        ints(.be16, &.{ "weight", "resolved_size", "metric_a", "metric_b" }));
    const icon: Layout = &.{rest("pixels")};
    const image_head: Layout = &.{ zeros(word), int(.be16, "width"), int(.be16, "height"), int(.be16, "depth") };
    const image_short: Layout = image_head ++ &[_]Field{bytes("head", image.short_head)};
    const image_long: Layout = image_head ++ &[_]Field{ zeros(image.zero10), int(.be32, "length12"), int(.be16, "unknown16"), int(.be32, "length18"), int(.be32, "pixel_bytes"), zeros(word), again(.be16, "width"), again(.be16, "height"), again(.be16, "depth"), zeros(word) };
    const image_gap: Layout = &.{ int(.be32, "unknown40"), int(.be16, "unknown44") };
    const image_padded_gap: Layout = &.{ int(.be32, "unknown40"), int(.be16, "unknown44"), int(.be16, "unknown46") };
    const png: Layout = &(ints(.be32, &.{ "width", "height" }) ++ ints(.u8, &.{ "bit_depth", "colour_type", "compression", "filter", "interlace" }));
    const mng: Layout = &ints(.be32, &.{ "width", "height", "ticks_per_second", "layer_count", "frame_count", "play_time", "simplicity_profile" });
    const code_head: Layout = &.{ int(.le32, "unknown0"), int(.be32, "architecture"), int(.le32, "table_at"), int(.le32, "unknown12"), int(.le32, "unknown16"), magic(code.head_tag) };
    const code_words: Layout = &.{ int(.le32, "unknown24"), int(.le32, "unknown28") };
    const code_region: Layout = &.{rest("bytes")};
    const code_import: Layout = &.{ int(.le16, "id"), int(.le16, "group") };
    const code_fixup: Layout = &.{ int(.le16, "kind"), int(.le16, "region"), int(.le32, "offset"), int(.le32, "addend") };
    const print: Layout = &(ints(.le32, &.{ "zero0", "unknown4", "unknown8", "unknown12", "zero16" }) ++
        ints(.le16, &.{ "printable_height_pixels", "printable_width_pixels" }) ++
        [_]Field{int(.le32, "zero24")} ++
        ints(.le16, &.{ "printable_height_points", "printable_width_points" }) ++
        ints(.le32, &.{ "pixels_per_point", "unknown36" }) ++
        ints(.be32, &.{ "unknown40", "unknown44" }) ++
        [_]Field{zeros(print_zeros48)} ++
        ints(.le32, &.{ "unknown76", "unknown80", "unknown84", "unknown88", "margin_top", "margin_left", "margin_bottom", "margin_right", "unknown108" }) ++
        ints(.le16, &.{ "printable_height_points_again", "printable_width_points_again" }) ++
        [_]Field{ int(.le32, "half116"), zeros(print_zeros120), many(.word, "extra", .{ .counter = .until_end }, word32) });
    const metafile: Layout = &(ints(.le32, &.{ "bounds_left", "bounds_top", "bounds_right", "bounds_bottom", "frame_left", "frame_top", "frame_right", "frame_bottom" }) ++
        [_]Field{ magic(emf_signature), int(.le32, "version"), int(.le32, "file_bytes"), unmarked(int(.le32, "record_count")), unmarked(int(.le16, "handle_count")), zeros(half) } ++
        ints(.le32, &.{ "description_length", "description_offset", "palette_entries", "device_width", "device_height", "device_width_mm", "device_height_mm" }));
    const text_record: Layout = &(ints(.be32, &.{ "unknown0", "unknown4", "unknown8" }) ++
        ints(.be16, &.{ "top", "left", "bottom", "right" }) ++
        ints(.be32, &.{ "unknown20", "unknown24", "unknown28", "unknown32", "zero36", "background", "unknown44", "unknown48", "unknown52", "unknown56", "unknown60", "unknown64", "unknown68" }) ++
        [_]Field{many(.text, "runs", .{ .counter = .until_end }, counted_text)});
    const directory: Layout = &.{ int(.be32, "unknown0"), magic(directory_magic), int(.be32, "version"), int(.be32, "unknown12"), int(.be32, "unknown16") };
    const directory_entry: Layout = &(ints(.be32, &.{ "id", "kind", "version", "unknown12", "unknown16", "unknown20", "unknown24", "unknown28" }) ++
        [_]Field{pascal("name")});
    const pict_head: Layout = &(ints(.be16, &.{ "size", "top", "left", "bottom", "right" }) ++ [_]Field{magic(pict.version)});
    const quicktime_head: Layout = &([_]Field{ int(.be16, "version"), many(.word, "matrix", .{ .counter = .{ .fixed = pict.matrix_words } }, word32), zeros(word) } ++
        ints(.be16, &.{ "matte_top", "matte_left", "matte_bottom", "matte_right", "mode", "source_top", "source_left", "source_bottom", "source_right" }) ++
        [_]Field{ int(.be32, "accuracy"), zeros(word) });
    const quicktime_description: Layout = &([_]Field{ magic(pict.raw_codec), zeros(pict.description_reserved) } ++
        ints(.be16, &.{ "data_reference_index", "description_version", "revision" }) ++
        ints(.be32, &.{ "vendor", "temporal_quality", "spatial_quality" }) ++
        ints(.be16, &.{ "width", "height" }) ++
        ints(.be32, &.{ "horizontal_resolution", "vertical_resolution" }));
    const quicktime_frames: Layout = &.{int(.be16, "frame_count")};
    const quicktime_depth: Layout = &.{ int(.be16, "depth"), int(.be16, "colour_table") };
};

fn marksFields(t: Table) bool {
    return switch (t) {
        .text, .word, .picture, .picture_chunk, .tag_entry => false,
        else => true,
    };
}

fn elementSize(comptime layout: Layout) usize {
    var n: usize = 0;
    for (layout) |f| n += @sizeOf(f.int.Type());
    return n;
}

const Fault = error{Fault};
pub const Error = Fault || error{OutOfMemory};

const R = struct {
    d: []const u8,
    base: u32,
    at: usize = 0,

    fn need(r: *R, n: usize) Fault!void {
        if (n > r.d.len - r.at) return error.Fault;
    }
    fn int(r: *R, comptime i: Int) Fault!u32 {
        const T = i.Type();
        try r.need(@sizeOf(T));
        r.at += @sizeOf(T);
        return std.mem.readInt(T, r.d[r.at - @sizeOf(T) ..][0..@sizeOf(T)], i.endian());
    }
    fn span(r: *R, n: usize) Fault!Span {
        try r.need(n);
        const s: Span = .{ .at = r.base + @as(u32, @intCast(r.at)), .len = @intCast(n) };
        r.at += n;
        return s;
    }
    fn rest(r: *R) Span {
        const s: Span = .{ .at = r.base + @as(u32, @intCast(r.at)), .len = @intCast(r.d.len - r.at) };
        r.at = r.d.len;
        return s;
    }
    fn constant(r: *R, b: []const u8) Fault!void {
        try r.need(b.len);
        if (!std.mem.eql(u8, r.d[r.at..][0..b.len], b)) return error.Fault;
        r.at += b.len;
    }
    fn zeros(r: *R, n: usize) Fault!void {
        try r.need(n);
        if (std.mem.indexOfNone(u8, r.d[r.at..][0..n], &.{0}) != null) return error.Fault;
        r.at += n;
    }
    fn pascal(r: *R) Fault!Span {
        return r.span(try r.int(.u8));
    }
    fn counted(r: *R) Fault!Span {
        return r.span(try r.int(.be32));
    }
    fn left(r: *const R) usize {
        return r.d.len - r.at;
    }
};

fn store(comptime F: type, v: u32) F {
    const info = @typeInfo(F).int;
    if (info.signedness == .signed) return @bitCast(@as(@Int(.unsigned, info.bits), @intCast(v)));
    return @intCast(v);
}

fn raw(v: anytype) u64 {
    const x: i128 = v;
    return @truncate(@as(u128, @bitCast(x)));
}

fn read(comptime layout: Layout, r: *R, b: *Builder, row: anytype) Error!void {
    inline for (layout) |f| switch (f.kind) {
        .int => @field(row, f.name) = store(@TypeOf(@field(row, f.name)), try r.int(f.int)),
        .bytes => @field(row, f.name) = try r.span(f.len),
        .maybe => @field(row, f.name) = try r.span(if (r.left() >= f.len) f.len else 0),
        .rest => {
            if (f.len != 0 and (r.left() == 0 or r.left() % f.len != 0)) return error.Fault;
            @field(row, f.name) = r.rest();
        },
        .pascal => @field(row, f.name) = try r.pascal(),
        .counted => @field(row, f.name) = try r.counted(),
        .magic => try r.constant(f.magic),
        .zeros => try r.zeros(f.len),
        .slack => {
            var n: u32 = 0;
            while (r.at < r.d.len and r.d[r.at] == 0) : (r.at += 1) n += 1;
            @field(row, f.name) = n;
        },
        .again => if (try r.int(f.int) != @field(row, f.name)) return error.Fault,
        .tail_length => if (try r.int(f.int) != r.left()) return error.Fault,
        .group => {
            const g = f.group.?.*;
            const list = &@field(b, @tagName(g.table));
            const first = list.items.len;
            const n: usize = switch (g.repeat.counter) {
                .prefix => |i| blk: {
                    const c = try r.int(i);
                    if (c > r.d.len) return error.Fault;
                    break :blk @as(usize, c) * g.repeat.per;
                },
                .fixed => |c| c,
                .fit => r.left() / comptime elementSize(g.element),
                .until_end => std.math.maxInt(usize),
            };
            var k: usize = 0;
            while (k < n and (g.repeat.counter != .until_end or r.at < r.d.len)) : (k += 1) {
                var e = std.mem.zeroes(g.table.Row());
                const start = r.at;
                try read(g.element, r, b, &e);
                if (g.repeat.stride != 0) try r.zeros(start + g.repeat.stride - r.at);
                try list.append(gpa, e);
            }
            @field(row, g.first) = @intCast(first);
            @field(row, g.count) = @intCast(list.items.len - first);
        },
    };
}

pub const Head = struct { table: Table, row: u32 };

pub const Context = struct { version: ?u32, steps: *u64 };

fn push(list: anytype, value: anytype) error{OutOfMemory}!u32 {
    const at: u32 = @intCast(list.items.len);
    try list.append(gpa, value);
    return at;
}

fn blank(comptime t: Table, section: u32, form: u32) t.Row() {
    var row = std.mem.zeroes(t.Row());
    row.section = section;
    if (@hasField(t.Row(), "form")) row.form = form;
    return row;
}

fn head(b: *Builder, r: *R, comptime t: Table, first: t.Row(), comptime layout: Layout) Error!Head {
    var row = first;
    try read(layout, r, b, &row);
    if (r.at != r.d.len) return error.Fault;
    return .{ .table = t, .row = try push(&@field(b, @tagName(t)), row) };
}

fn textBlock(b: *Builder, r: *R, section: u32, comptime f: TextForm) Error!Head {
    var row = blank(.text_block, section, @backingInt(f));
    row.words_first = @intCast(b.word.items.len);
    return head(b, r, .text_block, row, comptime textLayout(f));
}

fn numberBlock(b: *Builder, r: *R, section: u32, comptime f: NumberForm, comptime layout: Layout) Error!Head {
    var row = blank(.number_block, section, @backingInt(f));
    row.words_first = @intCast(b.word.items.len);
    row.records_first = @intCast(b.number_record.items.len);
    return head(b, r, .number_block, row, layout);
}

fn tagOf(comptime s: *const [4:0]u8) u32 {
    return rows.fourcc(s);
}

pub fn decode(b: *Builder, tag: u32, data: []const u8, base: u32, section: u32, ctx: Context) Error!?Head {
    var r: R = .{ .d = data, .base = base };
    return switch (tag) {
        tagOf("TITL") => try textBlock(b, &r, section, .pascal),
        tagOf("STRG"), tagOf("HLPT"), tagOf("HLPW") => try textBlock(b, &r, section, .counted),
        tagOf("HLPP"), tagOf("DLLP"), tagOf("PATH"), tagOf("RTMP") => try textBlock(b, &r, section, .path),
        tagOf("LIBN"), tagOf("CPST"), tagOf("CPSP") => try textBlock(b, &r, section, .list),
        tagOf("CCST") => try textBlock(b, &r, section, .symbols),
        tagOf("VINS") => try textBlock(b, &r, section, .slots),
        tagOf("HBUF") => try textBlock(b, &r, section, .counted_list),
        tagOf("STR#") => try textBlock(b, &r, section, .short_list),
        tagOf("BKMK") => try bookmarks(b, &r, section),
        tagOf("LPTH") => try paths(b, &r, section),
        tagOf("MUID"), tagOf("CNST"), tagOf("LPIN"), tagOf("IPSR"), tagOf("FPSE"), tagOf("BDSE"), tagOf("DLDR"), tagOf("VPDP"), tagOf("GTMI"), tagOf("HBIN") => try numberBlock(b, &r, section, .words, comptime numberLayout(.words)),
        tagOf("COUT") => try numberBlock(b, &r, section, .words, cout_layout),
        tagOf("NUID"), tagOf("SUID"), tagOf("BNID"), tagOf("FPEx"), tagOf("BDEx") => try numberBlock(b, &r, section, .counted, comptime numberLayout(.counted)),
        tagOf("PICC"), tagOf("FPRT"), tagOf("VIMS") => try numberBlock(b, &r, section, .halves, comptime numberLayout(.halves)),
        tagOf("CPMp") => try numberBlock(b, &r, section, .little_counted, comptime numberLayout(.little_counted)),
        tagOf("GCDI") => try scopes(b, &r, section),
        tagOf("BFAL") => try numberBlock(b, &r, section, .records, comptime numberLayout(.records)),
        tagOf("GCPR") => try numberBlock(b, &r, section, .zeros, comptime numberLayout(.zeros)),
        tagOf("FLAG") => try numberBlock(b, &r, section, .bytes, comptime numberLayout(.bytes)),
        tagOf("HLPX"), tagOf("HLPU"), tagOf("PALM") => try numberBlock(b, &r, section, .little_words, comptime numberLayout(.little_words)),
        tagOf("RTSG"), tagOf("OBSG"), tagOf("CCSG"), tagOf("BDPW") => try head(b, &r, .digest, blank(.digest, section, @backingInt(DigestForm.plain)), comptime digestLayout(.plain)),
        tagOf("SCSR") => try head(b, &r, .digest, blank(.digest, section, @backingInt(DigestForm.versioned)), comptime digestLayout(.versioned)),
        tagOf("vers") => try head(b, &r, .version, blank(.version, section, 0), layouts.version),
        tagOf("LVSR") => try saveRecordDecode(b, &r, section),
        tagOf("HIST") => try head(b, &r, .history, blank(.history, section, 0), layouts.history),
        tagOf("FTAB") => try fontTable(b, &r, section),
        tagOf("CONP"), tagOf("CPC2"), tagOf("CPD2"), tagOf("FPTD") => try typeRef(b, &r, section, tag, ctx),
        tagOf("icl8"), tagOf("icl4"), tagOf("ICON") => {
            var row = blank(.icon, section, 0);
            row.bits = switch (tag) {
                tagOf("icl8") => 8,
                tagOf("icl4") => 4,
                else => 1,
            };
            if (data.len != icon_side * icon_side * row.bits / byte_bits) return error.Fault;
            return try head(b, &r, .icon, row, layouts.icon);
        },
        tagOf("DSIM") => try imageDecode(b, &r, section),
        tagOf("MNGI") => {
            const p = try pictureDecode(b, &r, section);
            b.picture.items[p].rest = r.rest();
            return .{ .table = .picture, .row = p };
        },
        tagOf("VICD") => try codeDecode(b, &r, section),
        tagOf("VITS"), tagOf("BDTS"), tagOf("FPTS") => try tagStore(b, &r, section, tag != tagOf("VITS"), ctx),
        tagOf("STR ") => try variantSection(b, &r, section, ctx),
        tagOf("PRT ") => try head(b, &r, .print, blank(.print, section, 0), layouts.print),
        tagOf("WEMF") => try metafileDecode(b, &r, section),
        tagOf("TRec") => try head(b, &r, .text_record, blank(.text_record, section, 0), layouts.text_record),
        tagOf("BDHc"), tagOf("FPHc") => try cHeapDecode(b, &r, section),
        tagOf("ADir") => try directoryDecode(b, &r, section),
        tagOf("PICT") => try pictDecode(b, &r, section),
        else => null,
    };
}

fn saveRecordDecode(b: *Builder, r: *R, section: u32) Error!Head {
    var s = blank(.save_record, section, 0);
    try read(layouts.save_record, r, b, &s);
    const form: SaveTail = if (r.left() == 0) .none else if (s.digest96.len == 0) .other else switch (r.left()) {
        save_tail.words => .words,
        save_tail.guid => .guid,
        save_tail.guid_byte => .guid_byte,
        save_tail.guid_words => .guid_words,
        save_tail.digest => .digest,
        else => .other,
    };
    s.tail_form = @backingInt(form);
    switch (form) {
        _ => unreachable,
        inline else => |f| try read(comptime saveTailLayout(f), r, b, &s),
    }
    return .{ .table = .save_record, .row = try push(&b.save_record, s) };
}

fn cHeapDecode(b: *Builder, r: *R, section: u32) Error!Head {
    if (r.d.len < 2 * word) return error.Fault;
    const table_len = std.mem.readInt(u32, r.d[r.d.len - word ..][0..word], .big);
    if (table_len % half != 0 or table_len > r.d.len - 2 * word) return error.Fault;
    var row = blank(.c_heap, section, 0);
    if (try r.int(.be32) != r.left()) return error.Fault;
    row.tail = try r.span(r.left() - table_len - word);
    row.values_first = @intCast(b.word.items.len);
    var table: R = .{ .d = r.d[0 .. r.d.len - word], .base = r.base, .at = r.at };
    while (table.left() != 0) try b.word.append(gpa, .{ .value = try table.int(.be16) });
    row.values_count = @intCast(b.word.items.len - row.values_first);
    r.at = table.at;
    _ = try r.int(.be32);
    return .{ .table = .c_heap, .row = try push(&b.c_heap, row) };
}

fn directoryDecode(b: *Builder, r: *R, section: u32) Error!Head {
    var row = blank(.directory, section, 0);
    try read(layouts.directory, r, b, &row);
    row.entries_count = try r.int(.be32);
    if (row.entries_count > r.d.len) return error.Fault;
    row.entries_first = @intCast(b.directory_entry.items.len);
    for (0..row.entries_count) |_| {
        var e = std.mem.zeroes(rows.DirectoryEntry);
        try read(layouts.directory_entry, r, b, &e);
        try r.zeros(code.padding(r.at));
        try b.directory_entry.append(gpa, e);
    }
    if (r.at != r.d.len) return error.Fault;
    return .{ .table = .directory, .row = try push(&b.directory, row) };
}

fn quicktimeRowBytes(width: u16, height: u16, depth: u16) ?u64 {
    const bits = @as(u64, width) * depth;
    if (bits % byte_bits != 0) return null;
    return bits / byte_bits * height;
}

fn quicktimeRead(b: *Builder, q: *R, m: *rows.QuicktimeImage) Error!void {
    try read(layouts.quicktime_head, q, b, m);
    const description_len = try q.int(.be32);
    if (description_len < pict.description_len) return error.Fault;
    try read(layouts.quicktime_description, q, b, m);
    const pixel_bytes = try q.int(.be32);
    try read(layouts.quicktime_frames, q, b, m);
    m.name = try q.pascal();
    if (m.name.len >= pict.name_len) return error.Fault;
    try q.zeros(pict.name_len - 1 - m.name.len);
    try read(layouts.quicktime_depth, q, b, m);
    if (description_len - pict.description_len > q.left()) return error.Fault;
    m.extensions = try q.span(description_len - pict.description_len);
    if (quicktimeRowBytes(m.width, m.height, m.depth) != pixel_bytes) return error.Fault;
    m.pixels = try q.span(pixel_bytes);
    m.rest = q.rest();
}

fn quicktimeDecode(b: *Builder, d: []const u8, base: u32, section: u32) Error!bool {
    var q: R = .{ .d = d, .base = base };
    var m = blank(.quicktime_image, section, 0);
    const words = b.word.items.len;
    quicktimeRead(b, &q, &m) catch |e| switch (e) {
        error.OutOfMemory => return e,
        error.Fault => {
            b.word.shrinkRetainingCapacity(words);
            return false;
        },
    };
    try b.quicktime_image.append(gpa, m);
    return true;
}

fn pictDecode(b: *Builder, r: *R, section: u32) Error!Head {
    var p = blank(.pict, section, 0);
    try read(layouts.pict_head, r, b, &p);
    p.opcodes_first = @intCast(b.pict_opcode.items.len);
    while (true) {
        const op: u16 = @intCast(try r.int(.be16));
        const len = try pictDataLength(op, r.d[r.at..]);
        const data_at = r.at;
        var x: rows.PictOpcode = .{ .opcode = op, .padding = 0, .quicktime_first = @intCast(b.quicktime_image.items.len), .quicktime_count = 0, .data = try r.span(len) };
        if (op == @backingInt(PictOp.compressed_quicktime) and len >= word and try quicktimeDecode(b, r.d[data_at + word ..][0 .. len - word], r.base + @as(u32, @intCast(data_at + word)), section)) {
            x.quicktime_count = 1;
            x.data = .empty;
        }
        if (len % half != 0) x.padding = @intCast(try r.int(.u8));
        try b.pict_opcode.append(gpa, x);
        if (op == @backingInt(PictOp.end)) break;
    }
    p.opcodes_count = @as(u32, @intCast(b.pict_opcode.items.len)) - p.opcodes_first;
    p.rest = r.rest();
    return .{ .table = .pict, .row = try push(&b.pict, p) };
}

fn scopes(b: *Builder, r: *R, section: u32) Error!Head {
    var row = blank(.number_block, section, @backingInt(NumberForm.scopes));
    row.words_first = @intCast(b.word.items.len);
    row.records_first = @intCast(b.number_record.items.len);
    row.records_count = try r.int(.be32);
    if (row.records_count > r.d.len) return error.Fault;
    for (0..row.records_count) |_| {
        const lead = try r.int(.u8);
        const value: u32 = switch (@as(Scope, @fromBackingInt(@as(u8, @intCast(lead))))) {
            .item, .open => try r.int(.be32),
            .close => 0,
            .none, _ => return error.Fault,
        };
        try b.number_record.append(gpa, .{ .word = value, .second = 0, .byte = lead });
    }
    row.rest = r.rest();
    return .{ .table = .number_block, .row = try push(&b.number_block, row) };
}

fn paths(b: *Builder, r: *R, section: u32) Error!Head {
    var t = blank(.text_block, section, @backingInt(TextForm.paths));
    t.texts_first = @intCast(b.text.items.len);
    t.words_first = @intCast(b.word.items.len);
    const n = try r.int(.be32);
    if (n > r.d.len) return error.Fault;
    for (0..n) |_| {
        try r.constant(path_magic);
        const len = try r.int(.be32);
        const start = r.at;
        try b.word.append(gpa, .{ .value = try r.int(.be16) });
        const count = try r.int(.be16);
        try b.word.append(gpa, .{ .value = count });
        for (0..count) |_| try b.text.append(gpa, .{ .text = try r.pascal() });
        if (r.at - start != len) return error.Fault;
    }
    t.texts_count = @as(u32, @intCast(b.text.items.len)) - t.texts_first;
    t.words_count = @as(u32, @intCast(b.word.items.len)) - t.words_first;
    t.rest = r.rest();
    return .{ .table = .text_block, .row = try push(&b.text_block, t) };
}

fn bookmarks(b: *Builder, r: *R, section: u32) Error!Head {
    var t = blank(.text_block, section, @backingInt(TextForm.bookmarks));
    t.texts_first = @intCast(b.text.items.len);
    t.words_first = @intCast(b.word.items.len);
    t.value = try r.int(.be32);
    if (t.value > r.d.len) return error.Fault;
    for (0..t.value) |_| {
        try b.word.append(gpa, .{ .value = try r.int(.be32) });
        try b.word.append(gpa, .{ .value = try r.int(.be32) });
        try b.text.append(gpa, .{ .text = try r.counted() });
    }
    const n = try r.int(.be32);
    if (n > r.d.len) return error.Fault;
    for (0..n) |_| {
        try b.word.append(gpa, .{ .value = try r.int(.be32) });
        try b.text.append(gpa, .{ .text = try r.counted() });
    }
    t.texts_count = t.value + n;
    t.words_count = @as(u32, @intCast(b.word.items.len)) - t.words_first;
    t.rest = r.rest();
    return .{ .table = .text_block, .row = try push(&b.text_block, t) };
}

fn fontTable(b: *Builder, r: *R, section: u32) Error!Head {
    var f = blank(.font_table, section, 0);
    try read(layouts.font_table, r, b, &f);
    for (b.font.items[f.fonts_first..]) |*x| {
        if (x.name_offset == 0) continue;
        if (x.name_offset != r.at) return error.Fault;
        x.name = try r.pascal();
    }
    f.rest = r.rest();
    return .{ .table = .font_table, .row = try push(&b.font_table, f) };
}

fn typeRef(b: *Builder, r: *R, section: u32, tag: u32, ctx: Context) Error!Head {
    const data = r.d;
    var t = blank(.type_ref, section, @backingInt(TypeRefForm.index));
    t.pool = rows.none;
    if (data.len == half) {
        t.index = try r.int(.be16);
    } else if (data.len >= half and std.mem.readInt(u16, data[0..half], .big) == data.len) {
        t.form = @backingInt(TypeRefForm.prefixed);
        _ = try r.int(.be16);
        t.rest = r.rest();
    } else {
        if (tag == tagOf("CPD2")) return error.Fault;
        const v = ctx.version orelse return error.Fault;
        const grammar: types.Grammar = if (v & version_mask >= version_8_6) .pool else .@"inline";
        t.form = @backingInt(TypeRefForm.pool);
        t.pool = types.decodePoolIn(b, data, r.base, section, grammar) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => return error.Fault,
        };
    }
    return .{ .table = .type_ref, .row = try push(&b.type_ref, t) };
}

fn imageDecode(b: *Builder, r: *R, section: u32) Error!Head {
    const d = r.d;
    var m = blank(.image, section, @backingInt(ImageForm.header));
    m.picture = rows.none;
    if (d.len == image.header_len) return head(b, r, .image, m, layouts.image_short);
    try read(layouts.image_long, r, b, &m);
    const png_here = d.len >= image.png_at + png_signature.len and std.mem.eql(u8, d[image.png_at..][0..png_signature.len], png_signature);
    const png_padded = d.len >= image.padded_png_at + png_signature.len and std.mem.eql(u8, d[image.padded_png_at..][0..png_signature.len], png_signature);
    if (png_here or png_padded) {
        m.form = @backingInt(if (png_here) ImageForm.png else ImageForm.padded_png);
        if (png_here) try read(layouts.image_gap, r, b, &m) else try read(layouts.image_padded_gap, r, b, &m);
        m.picture = try pictureDecode(b, r, section);
    } else {
        m.form = @backingInt(ImageForm.raster);
        try read(layouts.image_gap, r, b, &m);
        const size = @as(u64, m.width) * m.height * m.depth / byte_bits;
        if (m.pixel_bytes < 0 or @as(u64, @intCast(m.pixel_bytes)) != size) return error.Fault;
        m.pixels = try r.span(@intCast(size));
    }
    m.trailer = r.rest();
    return .{ .table = .image, .row = try push(&b.image, m) };
}

fn crcOf(data: []const u8) u32 {
    return std.hash.Crc32.hash(data);
}

fn pictureDecode(b: *Builder, r: *R, section: u32) Error!u32 {
    var p = blank(.picture, section, 0);
    const png = r.left() >= png_signature.len and std.mem.eql(u8, r.d[r.at..][0..png_signature.len], png_signature);
    if (png) {
        p.form = @backingInt(PictureForm.png);
    } else {
        try r.constant(mng_signature);
        p.form = @backingInt(PictureForm.mng);
    }
    if (png) r.at += png_signature.len;
    if (try r.int(.be32) != @as(u32, if (png) picture.png_header_len else picture.mng_header_len)) return error.Fault;
    const head_at = r.at;
    if (png) {
        try r.constant(picture.ihdr);
        try read(layouts.png, r, b, &p);
    } else {
        try r.constant(picture.mhdr);
        try read(layouts.mng, r, b, &p);
    }
    if (try r.int(.be32) != crcOf(r.d[head_at .. r.at - word])) return error.Fault;
    const last = if (png) picture.iend else picture.mend;
    p.chunks_first = @intCast(b.picture_chunk.items.len);
    while (true) {
        const len = try r.int(.be32);
        const type_at = r.at;
        const kind = try r.int(.be32);
        const data = try r.span(len);
        if (try r.int(.be32) != crcOf(r.d[type_at .. r.at - word])) return error.Fault;
        try b.picture_chunk.append(gpa, .{ .type = kind, .data = data });
        if (kind == last) break;
    }
    p.chunks_count = @as(u32, @intCast(b.picture_chunk.items.len)) - p.chunks_first;
    return push(&b.picture, p);
}

fn tagStore(b: *Builder, r: *R, section: u32, diagram: bool, ctx: Context) Error!Head {
    const v = ctx.version orelse return error.Fault;
    const framing: Framing = if (v & version_mask >= version_15_0) .length else if (v & version_mask >= version_8_0) .bare else .self_length;
    var s = blank(.tag_store, section, @backingInt(if (diagram) TagStoreForm.diagram else TagStoreForm.vi));
    s.framing = @backingInt(framing);
    s.objects_first = @intCast(b.word.items.len);
    s.entries_first = @intCast(b.tag_entry.items.len);
    const n = try r.int(.be32);
    if (n > r.d.len) return error.Fault;
    for (0..n) |_| {
        var tags: u32 = 1;
        if (diagram) {
            try b.word.append(gpa, .{ .value = try r.int(.be32) });
            tags = try r.int(.be32);
            if (tags > r.d.len) return error.Fault;
            try b.word.append(gpa, .{ .value = tags });
        }
        for (0..tags) |_| {
            var e: rows.TagEntry = .{ .name = try r.counted(), .variant_first = 0, .variant_count = 0, .value = .empty };
            const icon = !diagram and std.mem.eql(u8, r.d[e.name.at - r.base ..][0..e.name.len], icon_edit.tag_name);
            switch (framing) {
                .length => {
                    const len = try r.int(.be32);
                    try r.need(len);
                    const end = r.at + len;
                    if (diagram) {
                        e.value = try r.span(len);
                    } else if (try variant.decode(b, r.d[0..end], r.base, section, v, r.at, true, icon, ctx.steps)) |f| {
                        e.variant_first = f.row;
                        e.variant_count = 1;
                        r.at = end;
                    } else {
                        e.value = try r.span(len);
                    }
                },
                .self_length => {
                    const len = try r.int(.be32);
                    if (len < word) return error.Fault;
                    e.value = try r.span(len - word);
                },
                else => if (diagram) {
                    const end = (try dataspace.flattenedEnd(b, r.d, r.base, v, r.at, ctx.steps)) orelse return error.Fault;
                    e.value = try r.span(end - r.at);
                } else if (try variant.decode(b, r.d, r.base, section, v, r.at, false, icon, ctx.steps)) |f| {
                    e.variant_first = f.row;
                    e.variant_count = 1;
                    r.at = f.end;
                } else {
                    const end = (try dataspace.flattenedEnd(b, r.d, r.base, v, r.at, ctx.steps)) orelse return error.Fault;
                    e.value = try r.span(end - r.at);
                },
            }
            try b.tag_entry.append(gpa, e);
        }
    }
    s.objects_count = if (diagram) @as(u32, @intCast(b.word.items.len)) - s.objects_first else 0;
    s.entries_count = @as(u32, @intCast(b.tag_entry.items.len)) - s.entries_first;
    s.rest = r.rest();
    return .{ .table = .tag_store, .row = try push(&b.tag_store, s) };
}

fn variantSection(b: *Builder, r: *R, section: u32, ctx: Context) Error!Head {
    if (r.d.len != 0 and r.d[0] == r.d.len - 1) return textBlock(b, r, section, .pascal);
    const v = ctx.version orelse return error.Fault;
    const f = (try variant.decode(b, r.d, r.base, section, v, 0, true, false, ctx.steps)) orelse return error.Fault;
    r.at = r.d.len;
    return .{ .table = .variant, .row = f.row };
}

const emf_bitmap = struct {
    const Record = struct { kind: u32, words: u32, info_word: u32 };
    const bit_blt: Record = .{ .kind = 76, .words = 23, .info_word = 19 };
    const stretch_dibits: Record = .{ .kind = 81, .words = 18, .info_word = 10 };

    fn of(kind: u32) ?Record {
        return if (kind == bit_blt.kind) bit_blt else if (kind == stretch_dibits.kind) stretch_dibits else null;
    }
};

fn emfWord(d: []const u8, k: usize) u32 {
    return std.mem.readInt(u32, d[k * word ..][0..word], .little);
}

fn spanOf(at: u32, len: u32) Span {
    return if (len == 0) .empty else .{ .at = at, .len = len };
}

const emf_comment = struct {
    const kind = 70;
    const words = 7;
    const size_word = 0;
    const identifier_word = 1;
    const type_word = 2;
    const metafile_size_word = 6;
    const gdic: u32 = 0x43494447;
    const windows_metafile: u32 = 0x80000001;
    const data_head = 24;
};

fn metafileComment(b: *Builder, r: *const R, x: *rows.MetafileRecord, params: Span) Error!void {
    const d = r.d[params.at - r.base ..][0..params.len];
    if (d.len < emf_comment.words * word) return;
    const data_size = emfWord(d, emf_comment.size_word);
    const metafile_size = emfWord(d, emf_comment.metafile_size_word);
    if (emfWord(d, emf_comment.identifier_word) != emf_comment.gdic or emfWord(d, emf_comment.type_word) != emf_comment.windows_metafile) return;
    if (@as(u64, emf_comment.data_head) + metafile_size != data_size) return;
    const used: u64 = @as(u64, word) + data_size;
    if (used > d.len or d.len - used >= emf.alignment) return;
    for (0..emf_comment.words) |k| try b.word.append(gpa, .{ .value = emfWord(d, k) });
    x.words_count = emf_comment.words;
    const metafile_from = params.at + emf_comment.words * word;
    x.windows_metafile = spanOf(metafile_from, metafile_size);
    x.parameters = spanOf(metafile_from + metafile_size, params.len - emf_comment.words * word - metafile_size);
}

const EmfWordRecord = enum(u32) {
    set_window_extent = 9,
    set_window_origin = 10,
    set_viewport_extent = 11,
    end = 14,
    set_map_mode = 17,
    set_background_mode = 18,
    set_fill_mode = 19,
    set_raster_operation = 20,
    set_text_colour = 24,
    set_background_colour = 25,
    select_object = 37,
    create_pen = 38,
    select_palette = 48,
    create_palette = 49,
    select_clip_region = 75,
    _,
};

const emf_palette = struct {
    const version = 0x300;
    const half = 16;
    const end_entries_at = emf.record_head + 2 * word;
};

const emf_region = struct {
    const header = 32;
    const rectangle = 16;
    const header_size_word = 2;
    const count_word = 4;
};

fn emfWordsFramed(kind: EmfWordRecord, d: []const u8) bool {
    const n: u64 = d.len;
    if (n % word != 0) return false;
    return switch (kind) {
        .set_window_extent, .set_window_origin, .set_viewport_extent => n == 2 * word,
        .set_map_mode, .set_background_mode, .set_fill_mode, .set_raster_operation, .set_text_colour, .set_background_colour, .select_object, .select_palette => n == word,
        .create_pen => n == 5 * word,
        .create_palette => n >= 2 * word and @as(u16, @truncate(emfWord(d, 1))) == emf_palette.version and n == 2 * word + @as(u64, emfWord(d, 1) >> emf_palette.half) * word,
        .end => n >= 3 * word and emfWord(d, 1) == emf_palette.end_entries_at and n == 3 * word + @as(u64, emfWord(d, 0)) * word and emfWord(d, d.len / word - 1) == emf.record_head + n,
        .select_clip_region => n >= 2 * word and n == 2 * word + @as(u64, emfWord(d, 0)) and (emfWord(d, 0) == 0 or (n >= 2 * word + emf_region.header and emfWord(d, emf_region.header_size_word) == emf_region.header and emfWord(d, 0) == emf_region.header + @as(u64, emfWord(d, emf_region.count_word)) * emf_region.rectangle)),
        _ => false,
    };
}

fn metafileRecord(b: *Builder, r: *const R, kind: u32, params: Span) Error!rows.MetafileRecord {
    var x: rows.MetafileRecord = .{ .type = kind, .parameters = params, .words_first = @intCast(b.word.items.len), .words_count = 0, .bitmap_info = .empty, .bits = .empty, .windows_metafile = .empty };
    if (kind == emf_comment.kind) {
        try metafileComment(b, r, &x, params);
        return x;
    }
    const d = r.d[params.at - r.base ..][0..params.len];
    if (d.len != 0 and emfWordsFramed(@fromBackingInt(@intCast(kind)), d)) {
        for (0..d.len / word) |k| try b.word.append(gpa, .{ .value = emfWord(d, k) });
        x.words_count = @intCast(d.len / word);
        x.parameters = .empty;
        return x;
    }
    const bitmap = emf_bitmap.of(kind) orelse return x;
    if (d.len < bitmap.words * word) return x;
    const info_at = emfWord(d, bitmap.info_word);
    const info_len = emfWord(d, bitmap.info_word + 1);
    const bits_at = emfWord(d, bitmap.info_word + 2);
    const bits_len = emfWord(d, bitmap.info_word + 3);
    const fixed: u64 = emf.record_head + bitmap.words * word;
    const size: u64 = emf.record_head + d.len;
    const framed = if (info_len == 0 and bits_len == 0) size == fixed else info_at == fixed and @as(u64, bits_at) == @as(u64, info_at) + info_len and size == @as(u64, bits_at) + bits_len;
    if (!framed) return x;
    for (0..bitmap.words) |k| try b.word.append(gpa, .{ .value = emfWord(d, k) });
    x.words_count = bitmap.words;
    const info_from = params.at + bitmap.words * word;
    x.bitmap_info = spanOf(info_from, info_len);
    x.bits = spanOf(info_from + info_len, bits_len);
    x.parameters = .empty;
    return x;
}

fn metafileDecode(b: *Builder, r: *R, section: u32) Error!Head {
    var m = blank(.metafile, section, 0);
    if (try r.int(.le32) != emf.header_type) return error.Fault;
    const header_size = try r.int(.le32);
    if (header_size < emf.fixed_head or header_size % emf.alignment != 0 or header_size > r.d.len) return error.Fault;
    try read(layouts.metafile, r, b, &m);
    m.header_rest = try r.span(header_size - emf.fixed_head);
    m.records_first = @intCast(b.metafile_record.items.len);
    while (true) {
        const kind = try r.int(.le32);
        const size = try r.int(.le32);
        if (size < emf.record_head or size % emf.alignment != 0) return error.Fault;
        try b.metafile_record.append(gpa, try metafileRecord(b, r, kind, try r.span(size - emf.record_head)));
        if (kind == emf.end_type) break;
    }
    m.rest = r.rest();
    m.records_count = @as(u32, @intCast(b.metafile_record.items.len)) - m.records_first;
    return .{ .table = .metafile, .row = try push(&b.metafile, m) };
}

fn codeDecode(b: *Builder, r: *R, section: u32) Error!Head {
    var k = blank(.code, section, @backingInt(CodeForm.image));
    try read(layouts.code_head, r, b, &k);
    if (code.addressWidth(k.architecture)) |width| {
        const at = r.at;
        const headed = k;
        const lengths = .{ b.code_region.items.len, b.code_import.items.len, b.code_fixup.items.len, b.text.items.len };
        inline for (.{ regionsDecode, listsDecode }) |decodeBody| {
            if (decodeBody(b, r, &k, width)) |_| {
                return .{ .table = .code, .row = try push(&b.code, k) };
            } else |e| switch (e) {
                error.OutOfMemory => return e,
                error.Fault => {
                    b.code_region.shrinkRetainingCapacity(lengths[0]);
                    b.code_import.shrinkRetainingCapacity(lengths[1]);
                    b.code_fixup.shrinkRetainingCapacity(lengths[2]);
                    b.text.shrinkRetainingCapacity(lengths[3]);
                    k = headed;
                    r.at = at;
                },
            }
        }
    }
    k.image = r.rest();
    return .{ .table = .code, .row = try push(&b.code, k) };
}

fn fixupsDecode(b: *Builder, t: *R, first: *u32, count: *u32) Error!void {
    const n = try t.int(.le32);
    if (n > t.left() / code.fixup_len) return error.Fault;
    first.* = @intCast(b.code_fixup.items.len);
    count.* = n;
    for (0..n) |_| {
        var x = std.mem.zeroes(rows.CodeFixup);
        try read(layouts.code_fixup, t, b, &x);
        try b.code_fixup.append(gpa, x);
    }
}

fn regionsDecode(b: *Builder, r: *R, k: *rows.Code, width: usize) Error!void {
    const d = r.d;
    try read(layouts.code_words, r, b, k);
    try r.zeros(width);
    const trailer_at = try r.int(.le32);
    try r.zeros(width - word);
    if (k.table_at < r.at or k.table_at > d.len) return error.Fault;
    var t: R = .{ .d = d, .base = r.base, .at = k.table_at };
    if (try t.int(.le32) != code.table_mark) return error.Fault;
    const imports = try t.int(.le32);
    const regions = try t.int(.le32);
    try t.zeros(code.table_zeros);
    if (regions == 0 or regions > t.left() / word or imports > t.left() / code.list_head) return error.Fault;
    const offsets_at = t.at;
    k.form = @backingInt(CodeForm.regions);
    k.regions_first = @intCast(b.code_region.items.len);
    k.regions_count = regions;
    for (0..regions) |i| {
        const start = try t.int(.le32);
        const end = if (i + 1 < regions) std.mem.readInt(u32, d[t.at..][0..word], .little) else k.table_at;
        if (i == 0) {
            if (start < r.at) return error.Fault;
            k.fill = @intCast(start - r.at);
            try r.zeros(k.fill);
        }
        if (start != r.at or end < start or end > k.table_at) return error.Fault;
        try b.code_region.append(gpa, .{ .offset = start, .bytes = try r.span(end - start), .fixups_first = 0, .fixups_count = 0 });
    }
    std.debug.assert(t.at == offsets_at + regions * word);
    k.imports_first = @intCast(b.code_import.items.len);
    k.imports_count = imports;
    for (0..imports) |_| {
        var x = std.mem.zeroes(rows.CodeImport);
        try read(layouts.code_import, &t, b, &x);
        try fixupsDecode(b, &t, &x.fixups_first, &x.fixups_count);
        try b.code_import.append(gpa, x);
    }
    for (b.code_region.items[k.regions_first..]) |*x| {
        if (try t.int(.le32) != x.offset) return error.Fault;
        try fixupsDecode(b, &t, &x.fixups_first, &x.fixups_count);
    }
    if (t.at != trailer_at) return error.Fault;
    try t.constant(code.trailer_tag);
    k.trailer_unknown4 = try t.int(.le32);
    try t.zeros(2 * width);
    if (try t.int(.le32) != trailer_at) return error.Fault;
    try t.zeros(width - word);
    try textsDecode(b, &t, k);
    r.at = d.len;
}

fn textsDecode(b: *Builder, t: *R, k: *rows.Code) Error!void {
    const texts = try t.int(.le32);
    if (texts > t.left() / word) return error.Fault;
    k.texts_first = @intCast(b.text.items.len);
    k.texts_count = texts;
    for (0..texts) |_| {
        const text = try t.span(try t.int(.le32));
        try t.zeros(code.padding(text.len));
        try b.text.append(gpa, .{ .text = text });
    }
    if (t.at != t.d.len) return error.Fault;
}

fn listsDecode(b: *Builder, r: *R, k: *rows.Code, width: usize) Error!void {
    const d = r.d;
    if (k.unknown12 & code.words_flag != 0) try read(layouts.code_words, r, b, k);
    try r.zeros(width);
    const trailer_at = try r.int(.le32);
    try r.zeros(width - word);
    if (k.table_at <= r.at or k.table_at > trailer_at or trailer_at > d.len) return error.Fault;
    k.form = @backingInt(CodeForm.lists);
    k.texts_first = @intCast(b.text.items.len);
    k.regions_first = @intCast(b.code_region.items.len);
    k.regions_count = 1;
    try b.code_region.append(gpa, .{ .offset = @intCast(r.at), .bytes = try r.span(k.table_at - r.at), .fixups_first = 0, .fixups_count = 0 });
    const entries_at = r.at;
    while (r.at < trailer_at and try r.int(.le32) != code.list_close) _ = try r.int(.le32);
    _ = try r.int(.le32);
    if (r.at > trailer_at) return error.Fault;
    k.entries = spanOf(r.base + @as(u32, @intCast(entries_at)), @intCast(r.at - entries_at));
    try r.zeros(width);
    const pages_at = r.at;
    for (0..try r.int(.le16)) |_| _ = try r.span(@as(usize, try r.int(.le16)) * half);
    if (r.at > trailer_at) return error.Fault;
    k.pages = spanOf(r.base + @as(u32, @intCast(pages_at)), @intCast(r.at - pages_at));
    k.fill = @intCast(trailer_at - r.at);
    try r.zeros(k.fill);
    try r.constant(code.trailer_tag);
    k.trailer_unknown4 = try r.int(.le32);
    const fill_at = r.at;
    while (try r.int(.le32) == 0) {}
    if (std.mem.readInt(u32, d[r.at - word ..][0..word], .little) != trailer_at) return error.Fault;
    k.trailer_fill = @intCast(r.at - word - fill_at);
    try r.zeros(width - word);
    if (r.at != d.len) {
        k.counted = code.counted;
        try textsDecode(b, r, k);
    }
    r.at = d.len;
}

const W = struct {
    out: *Out,
    tb: *const typed.Tables,

    fn bytes(w: W, s: []const u8) error{OutOfMemory}!void {
        try w.out.appendSlice(gpa, s);
    }
    fn span(w: W, s: Span) error{OutOfMemory}!void {
        try w.bytes(w.tb.t.bytesOf(s));
    }
    fn int(w: W, comptime i: Int, v: anytype) error{OutOfMemory}!void {
        var buf: [@sizeOf(i.Type())]u8 = undefined;
        std.mem.writeInt(i.Type(), &buf, @truncate(raw(v)), i.endian());
        try w.bytes(&buf);
    }
    fn pascal(w: W, s: Span) error{ OutOfMemory, Invalid }!void {
        if (s.len > std.math.maxInt(u8)) return error.Invalid;
        try w.out.append(gpa, @intCast(s.len));
        try w.span(s);
    }
    fn counted(w: W, s: Span) error{OutOfMemory}!void {
        try w.int(.be32, s.len);
        try w.span(s);
    }
    fn slice(w: W, comptime t: Table, first: u32, count: u32) error{Invalid}![]const t.Row() {
        const all = w.tb.get(t);
        if (@as(u64, first) + count > all.len) return error.Invalid;
        return all[first..][0..count];
    }
    fn element(w: W, comptime t: Table, comptime layout: Layout, row: t.Row(), index: usize) error{ OutOfMemory, Invalid }!void {
        const at = w.out.at();
        try w.write(t, layout, row, @intCast(index));
        try w.out.mark(t, @intCast(index), at);
    }

    fn write(w: W, comptime t: Table, comptime layout: Layout, row: anytype, index: u32) error{ OutOfMemory, Invalid }!void {
        var length_at: ?usize = null;
        inline for (layout) |f| {
            const at = w.out.at();
            switch (f.kind) {
                .int => try w.int(f.int, @field(row, f.name)),
                .bytes, .rest => try w.span(@field(row, f.name)),
                .maybe => {
                    const s = @field(row, f.name);
                    if (s.len != 0 and s.len != f.len) return error.Invalid;
                    try w.span(s);
                },
                .pascal => try w.pascal(@field(row, f.name)),
                .counted => try w.counted(@field(row, f.name)),
                .magic => try w.bytes(f.magic),
                .zeros => try w.out.appendNTimes(gpa, 0, f.len),
                .slack => try w.out.appendNTimes(gpa, 0, @field(row, f.name)),
                .again => try w.int(f.int, @field(row, f.name)),
                .tail_length => {
                    length_at = at;
                    try w.int(f.int, 0);
                },
                .group => {
                    const g = f.group.?.*;
                    const first = @field(row, g.first);
                    const items = try w.slice(g.table, first, @field(row, g.count));
                    switch (g.repeat.counter) {
                        .prefix => |i| {
                            if (items.len % g.repeat.per != 0) return error.Invalid;
                            try w.int(i, items.len / g.repeat.per);
                        },
                        else => {},
                    }
                    for (items, 0..) |e, k| {
                        const start = w.out.at();
                        try w.element(g.table, g.element, e, first + k);
                        if (g.repeat.stride != 0) try w.out.appendNTimes(gpa, 0, start + g.repeat.stride - w.out.at());
                    }
                },
            }
            switch (f.kind) {
                .int, .bytes, .maybe, .rest, .pascal, .counted => if (f.extent and comptime marksFields(t)) try w.out.markField(t, index, f.name, at),
                else => {},
            }
        }
        if (length_at) |at| std.mem.writeInt(u32, w.out.list.items[at..][0..word], @intCast(w.out.list.items.len - at - word), .big);
    }
};

pub const heads = [_]Table{ .text_block, .number_block, .digest, .version, .save_record, .history, .font_table, .type_ref, .icon, .image, .picture, .code, .tag_store, .variant, .print, .metafile, .text_record, .c_heap, .directory, .pict };

pub fn encode(tb: *const typed.Tables, table: Table, at: u32, out: *Out) error{ OutOfMemory, Invalid }!void {
    const w: W = .{ .out = out, .tb = tb };
    inline for (heads) |t| if (table == t) return encodeRow(w, t, try tb.one(t, at), at);
    return error.Invalid;
}

fn encodeRow(w: W, comptime t: Table, row: t.Row(), at: u32) error{ OutOfMemory, Invalid }!void {
    switch (t) {
        .c_heap => {
            const vs = try w.slice(.word, row.values_first, row.values_count);
            const records = try w.slice(.record, row.records_first, row.records_count);
            const items = w.tb.get(.item);
            const pool = w.tb.t.pool;
            if (!heap.writable(records, items, pool.len)) return error.Invalid;
            const body_len = heap.bodyLen(records, items, 0);
            const start = w.out.at();
            try w.out.appendNTimes(gpa, 0, body_len);
            var open: std.ArrayList(u32) = .empty;
            defer open.deinit(gpa);
            try heap.writeBody(w.out.list.items[start..][0..body_len], row.records_first, records, items, pool, &.{}, null, &open);
            const total = @as(u64, body_len) - word + row.tail.len + half * vs.len + word;
            if (total > std.math.maxInt(u32)) return error.Invalid;
            std.mem.writeInt(u32, w.out.list.items[start..][0..word], @intCast(total), .big);
            try w.write(t, &.{rest("tail")}, row, at);
            for (vs, row.values_first..) |x, i| {
                if (x.value > std.math.maxInt(u16)) return error.Invalid;
                try w.element(.word, half_word, x, i);
            }
            try w.int(.be32, half * vs.len);
        },
        .pict => try pictEncode(w, row, at),
        .directory => {
            try w.write(t, layouts.directory, row, at);
            try w.int(.be32, row.entries_count);
            for (try w.slice(.directory_entry, row.entries_first, row.entries_count), row.entries_first..) |x, i| {
                try w.element(.directory_entry, layouts.directory_entry, x, i);
                try w.out.appendNTimes(gpa, 0, code.padding(w.out.at()));
            }
        },
        .text_block => {
            _ = try w.slice(.text, row.texts_first, row.texts_count);
            switch (@as(TextForm, @fromBackingInt(row.form))) {
                .bookmarks => try bookmarksEncode(w, row, at),
                .paths => try pathsEncode(w, row, at),
                _ => return error.Invalid,
                inline else => |f| try w.write(t, comptime textLayout(f), row, at),
            }
        },
        .number_block => {
            _ = try w.slice(.word, row.words_first, row.words_count);
            switch (@as(NumberForm, @fromBackingInt(row.form))) {
                _ => return error.Invalid,
                .scopes => try scopesEncode(w, row, at),
                inline else => |f| try w.write(t, comptime numberLayout(f), row, at),
            }
        },
        .digest => switch (@as(DigestForm, @fromBackingInt(row.form))) {
            .versioned => try w.write(t, comptime digestLayout(.versioned), row, at),
            else => try w.write(t, comptime digestLayout(.plain), row, at),
        },
        .font_table => {
            try w.write(t, layouts.font_table, row, at);
            for (w.tb.get(.font)[row.fonts_first..][0..row.fonts_count]) |x| if (x.name_offset != 0) try w.pascal(x.name);
            try w.write(t, &.{rest("rest")}, row, at);
        },
        .type_ref => switch (@as(TypeRefForm, @fromBackingInt(row.form))) {
            .index => try w.write(t, &.{int(.be16, "index")}, row, at),
            .prefixed => {
                try w.int(.be16, half + row.rest.len);
                try w.write(t, &.{rest("rest")}, row, at);
            },
            .pool => {
                try types.encodePool(&w.tb.t, try w.tb.one(.type_pool, row.pool), w.out);
            },
            _ => return error.Invalid,
        },
        .image => {
            if (row.form == @backingInt(ImageForm.header)) return w.write(t, layouts.image_short, row, at);
            try w.write(t, layouts.image_long, row, at);
            if (row.form == @backingInt(ImageForm.padded_png)) try w.write(t, layouts.image_padded_gap, row, at) else try w.write(t, layouts.image_gap, row, at);
            if (row.form == @backingInt(ImageForm.raster)) {
                try w.write(t, &.{rest("pixels")}, row, at);
            } else {
                const pic = try w.tb.one(.picture, row.picture);
                const pic_at = w.out.at();
                try pictureEncode(w, pic);
                try w.out.mark(.picture, row.picture, pic_at);
            }
            try w.write(t, &.{rest("trailer")}, row, at);
        },
        .picture => {
            try pictureEncode(w, row);
            try w.span(row.rest);
        },
        .code => try codeEncode(w, row, at),
        .save_record => {
            try w.write(t, layouts.save_record, row, at);
            switch (@as(SaveTail, @fromBackingInt(row.tail_form))) {
                _ => return error.Invalid,
                inline else => |f| try w.write(t, comptime saveTailLayout(f), row, at),
            }
        },
        .tag_store => try tagStoreEncode(w, row, at),
        .variant => try variant.encode(.{ .t = &w.tb.t, .variants = w.tb.get(.variant), .pools = w.tb.get(.type_pool), .edits = w.tb.get(.icon_edit), .layers = w.tb.get(.icon_layer) }, at, w.out),
        .metafile => {
            try w.int(.le32, emf.header_type);
            try w.int(.le32, emf.fixed_head + row.header_rest.len);
            try w.write(t, layouts.metafile, row, at);
            try w.write(t, &.{rest("header_rest")}, row, at);
            for (try w.slice(.metafile_record, row.records_first, row.records_count), row.records_first..) |x, i| {
                const rec_at = w.out.at();
                const words = try w.slice(.word, x.words_first, x.words_count);
                try w.write(.metafile_record, &.{int(.le32, "type")}, x, @intCast(i));
                try w.int(.le32, emf.record_head + word * words.len + x.bitmap_info.len + x.bits.len + x.windows_metafile.len + x.parameters.len);
                for (words, x.words_first..) |v, k| try w.element(.word, &.{int(.le32, "value")}, v, k);
                try w.write(.metafile_record, &.{ rest("bitmap_info"), rest("bits"), rest("windows_metafile"), rest("parameters") }, x, @intCast(i));
                try w.out.mark(.metafile_record, @intCast(i), rec_at);
            }
            try w.write(t, &.{rest("rest")}, row, at);
        },
        else => try w.write(t, @field(layouts, @tagName(t)), row, at),
    }
}

fn quicktimeEncode(w: W, m: rows.QuicktimeImage, at: u32) error{ OutOfMemory, Invalid }!void {
    const t = Table.quicktime_image;
    _ = try w.slice(.word, m.matrix_first, m.matrix_count);
    if (m.matrix_count != pict.matrix_words or m.name.len >= pict.name_len) return error.Invalid;
    if (quicktimeRowBytes(m.width, m.height, m.depth) != m.pixels.len) return error.Invalid;
    try w.write(t, layouts.quicktime_head, m, at);
    try w.int(.be32, pict.description_len + @as(u64, m.extensions.len));
    try w.write(t, layouts.quicktime_description, m, at);
    try w.int(.be32, m.pixels.len);
    try w.write(t, layouts.quicktime_frames, m, at);
    try w.write(t, &.{pascal("name")}, m, at);
    try w.out.appendNTimes(gpa, 0, pict.name_len - 1 - m.name.len);
    try w.write(t, layouts.quicktime_depth, m, at);
    try w.write(t, &.{ rest("extensions"), rest("pixels"), rest("rest") }, m, at);
}

fn pictEncode(w: W, p: rows.Pict, at: u32) error{ OutOfMemory, Invalid }!void {
    if (p.reserved != 0) return error.Invalid;
    const opcodes = try w.slice(.pict_opcode, p.opcodes_first, p.opcodes_count);
    if (opcodes.len == 0) return error.Invalid;
    try w.write(.pict, layouts.pict_head, p, at);
    for (opcodes, p.opcodes_first..) |x, i| {
        const index: u32 = @intCast(i);
        if ((x.opcode == @backingInt(PictOp.end)) != (i + 1 == p.opcodes_first + opcodes.len)) return error.Invalid;
        const op_at = w.out.at();
        try w.write(.pict_opcode, &.{int(.be16, "opcode")}, x, index);
        var len: u64 = x.data.len;
        const images = try w.slice(.quicktime_image, x.quicktime_first, x.quicktime_count);
        if (images.len > 1) return error.Invalid;
        if (images.len == 1) {
            if (x.opcode != @backingInt(PictOp.compressed_quicktime) or x.data.len != 0) return error.Invalid;
            const length_at = w.out.at();
            try w.int(.be32, 0);
            const q_at = w.out.at();
            try quicktimeEncode(w, images[0], x.quicktime_first);
            try w.out.mark(.quicktime_image, x.quicktime_first, q_at);
            len = w.out.at() - length_at;
            if (len - word > std.math.maxInt(u32)) return error.Invalid;
            std.mem.writeInt(u32, w.out.list.items[length_at..][0..word], @intCast(len - word), .big);
        } else {
            const framed = pictDataLength(x.opcode, w.tb.t.bytesOf(x.data)) catch return error.Invalid;
            if (framed != len) return error.Invalid;
            try w.write(.pict_opcode, &.{rest("data")}, x, index);
        }
        if (len % half != 0) {
            if (x.padding > std.math.maxInt(u8)) return error.Invalid;
            try w.write(.pict_opcode, &.{int(.u8, "padding")}, x, index);
        } else if (x.padding != 0) return error.Invalid;
        try w.out.mark(.pict_opcode, index, op_at);
    }
    try w.write(.pict, &.{rest("rest")}, p, at);
}

fn fixupsEncode(w: W, first: u32, count: u32) error{ OutOfMemory, Invalid }!void {
    try w.int(.le32, count);
    for (try w.slice(.code_fixup, first, count), first..) |x, i| try w.element(.code_fixup, layouts.code_fixup, x, i);
}

fn codeEncode(w: W, k: rows.Code, at: u32) error{ OutOfMemory, Invalid }!void {
    const start = w.out.at();
    try w.write(.code, layouts.code_head, k, at);
    switch (@as(CodeForm, @fromBackingInt(k.form))) {
        .image => return w.write(.code, &.{rest("image")}, k, at),
        .regions => {},
        .lists => return listsEncode(w, k, at, start),
        _ => return error.Invalid,
    }
    const width = code.addressWidth(k.architecture) orelse return error.Invalid;
    const regions = try w.slice(.code_region, k.regions_first, k.regions_count);
    const imports = try w.slice(.code_import, k.imports_first, k.imports_count);
    if (regions.len == 0) return error.Invalid;
    var trailer: u64 = @as(u64, k.table_at) + code.table_head + word * regions.len;
    for (imports) |x| trailer += code.list_head + @as(u64, code.fixup_len) * x.fixups_count;
    for (regions) |x| trailer += code.list_head + @as(u64, code.fixup_len) * x.fixups_count;
    if (trailer > std.math.maxInt(u32)) return error.Invalid;
    try w.write(.code, layouts.code_words, k, at);
    try w.out.appendNTimes(gpa, 0, width);
    try w.int(.le32, trailer);
    try w.out.appendNTimes(gpa, 0, width - word);
    try w.out.appendNTimes(gpa, 0, k.fill);
    for (regions, k.regions_first..) |x, i| {
        if (x.offset != w.out.at() - start) return error.Invalid;
        try w.element(.code_region, layouts.code_region, x, i);
    }
    if (k.table_at != w.out.at() - start) return error.Invalid;
    try w.int(.le32, code.table_mark);
    try w.int(.le32, imports.len);
    try w.int(.le32, regions.len);
    try w.out.appendNTimes(gpa, 0, code.table_zeros);
    for (regions) |x| try w.int(.le32, x.offset);
    for (imports, k.imports_first..) |x, i| {
        const import_at = w.out.at();
        try w.write(.code_import, layouts.code_import, x, @intCast(i));
        try fixupsEncode(w, x.fixups_first, x.fixups_count);
        try w.out.mark(.code_import, @intCast(i), import_at);
    }
    for (regions) |x| {
        try w.int(.le32, x.offset);
        try fixupsEncode(w, x.fixups_first, x.fixups_count);
    }
    if (trailer != w.out.at() - start) return error.Invalid;
    try w.bytes(code.trailer_tag);
    try w.write(.code, &.{int(.le32, "trailer_unknown4")}, k, at);
    try w.out.appendNTimes(gpa, 0, 2 * width);
    try w.int(.le32, trailer);
    try w.out.appendNTimes(gpa, 0, width - word);
    try textsEncode(w, k);
}

fn listsEncode(w: W, k: rows.Code, at: u32, start: usize) error{ OutOfMemory, Invalid }!void {
    const width = code.addressWidth(k.architecture) orelse return error.Invalid;
    const regions = try w.slice(.code_region, k.regions_first, k.regions_count);
    if (regions.len != 1 or k.trailer_fill % word != 0 or k.counted > code.counted) return error.Invalid;
    if (k.counted == 0 and k.texts_count != 0) return error.Invalid;
    _ = try w.slice(.text, k.texts_first, k.texts_count);
    const trailer: u64 = @as(u64, k.table_at) + k.entries.len + width + k.pages.len + k.fill;
    if (trailer > std.math.maxInt(u32)) return error.Invalid;
    if (k.unknown12 & code.words_flag != 0) try w.write(.code, layouts.code_words, k, at);
    try w.out.appendNTimes(gpa, 0, width);
    try w.int(.le32, trailer);
    try w.out.appendNTimes(gpa, 0, width - word);
    if (regions[0].offset != w.out.at() - start) return error.Invalid;
    try w.element(.code_region, layouts.code_region, regions[0], k.regions_first);
    if (k.table_at != w.out.at() - start) return error.Invalid;
    try w.span(k.entries);
    try w.out.appendNTimes(gpa, 0, width);
    try w.span(k.pages);
    try w.out.appendNTimes(gpa, 0, k.fill);
    if (trailer != w.out.at() - start) return error.Invalid;
    try w.bytes(code.trailer_tag);
    try w.write(.code, &.{int(.le32, "trailer_unknown4")}, k, at);
    try w.out.appendNTimes(gpa, 0, k.trailer_fill);
    try w.int(.le32, trailer);
    try w.out.appendNTimes(gpa, 0, width - word);
    if (k.counted == code.counted) try textsEncode(w, k);
}

fn textsEncode(w: W, k: rows.Code) error{ OutOfMemory, Invalid }!void {
    const texts = try w.slice(.text, k.texts_first, k.texts_count);
    try w.int(.le32, texts.len);
    for (texts, k.texts_first..) |x, i| {
        const text_at = w.out.at();
        try w.int(.le32, x.text.len);
        try w.span(x.text);
        try w.out.mark(.text, @intCast(i), text_at);
        try w.out.appendNTimes(gpa, 0, code.padding(x.text.len));
    }
}

const scope_close: Layout = &.{int(.u8, "byte")};
const scope_word: Layout = &.{ int(.u8, "byte"), int(.be32, "word") };

fn scopesEncode(w: W, n: rows.NumberBlock, at: u32) error{ OutOfMemory, Invalid }!void {
    const all = try w.slice(.number_record, n.records_first, n.records_count);
    try w.int(.be32, all.len);
    for (all, n.records_first..) |x, i| {
        if (x.second != 0) return error.Invalid;
        switch (@as(Scope, @fromBackingInt(std.math.cast(u8, x.byte) orelse return error.Invalid))) {
            .item, .open => try w.element(.number_record, scope_word, x, i),
            .close => if (x.word != 0) return error.Invalid else try w.element(.number_record, scope_close, x, i),
            .none, _ => return error.Invalid,
        }
    }
    try w.write(.number_block, &.{rest("rest")}, n, at);
}

const half_word: Layout = &.{int(.be16, "value")};

fn pathsEncode(w: W, t: rows.TextBlock, at: u32) error{ OutOfMemory, Invalid }!void {
    const ts = try w.slice(.text, t.texts_first, t.texts_count);
    const ws = try w.slice(.word, t.words_first, t.words_count);
    if (ws.len % 2 != 0) return error.Invalid;
    try w.int(.be32, ws.len / 2);
    var k: usize = 0;
    var i: usize = 0;
    while (i < ws.len) : (i += 2) {
        const count = ws[i + 1].value;
        if (ws[i].value > std.math.maxInt(u16) or count > std.math.maxInt(u16) or k + count > ts.len) return error.Invalid;
        var len: usize = 2 * half;
        for (ts[k..][0..count]) |x| len += 1 + x.text.len;
        try w.bytes(path_magic);
        try w.int(.be32, len);
        try w.element(.word, half_word, ws[i], t.words_first + i);
        try w.element(.word, half_word, ws[i + 1], t.words_first + i + 1);
        for (ts[k..][0..count], 0..) |x, j| try w.element(.text, pascal_text, x, t.texts_first + k + j);
        k += count;
    }
    if (k != ts.len) return error.Invalid;
    try w.write(.text_block, &.{rest("rest")}, t, at);
}

fn bookmarksEncode(w: W, t: rows.TextBlock, at: u32) error{ OutOfMemory, Invalid }!void {
    if (t.value > t.texts_count) return error.Invalid;
    const ts = try w.slice(.text, t.texts_first, t.texts_count);
    const ws = try w.slice(.word, t.words_first, t.words_count);
    const b_count = t.texts_count - t.value;
    if (ws.len != 2 * @as(usize, t.value) + b_count) return error.Invalid;
    try w.write(.text_block, &.{int(.be32, "value")}, t, at);
    for (0..t.value) |i| {
        try w.element(.word, word32, ws[2 * i], t.words_first + 2 * i);
        try w.element(.word, word32, ws[2 * i + 1], t.words_first + 2 * i + 1);
        try w.element(.text, counted_text, ts[i], t.texts_first + i);
    }
    try w.int(.be32, b_count);
    for (0..b_count) |i| {
        try w.element(.word, word32, ws[2 * t.value + i], t.words_first + 2 * t.value + i);
        try w.element(.text, counted_text, ts[t.value + i], t.texts_first + t.value + i);
    }
    try w.write(.text_block, &.{rest("rest")}, t, at);
}

fn tagStoreEncode(w: W, s: rows.TagStore, at: u32) error{ OutOfMemory, Invalid }!void {
    const entries = try w.slice(.tag_entry, s.entries_first, s.entries_count);
    const framing: Framing = @fromBackingInt(s.framing);
    if (s.form == @backingInt(TagStoreForm.diagram)) {
        const objs = try w.slice(.word, s.objects_first, s.objects_count);
        if (objs.len % 2 != 0) return error.Invalid;
        try w.int(.be32, objs.len / 2);
        var e: usize = 0;
        var i: usize = 0;
        while (i < objs.len) : (i += 2) {
            try w.element(.word, word32, objs[i], s.objects_first + i);
            try w.element(.word, word32, objs[i + 1], s.objects_first + i + 1);
            if (e + objs[i + 1].value > entries.len) return error.Invalid;
            for (entries[e..][0..objs[i + 1].value], 0..) |x, k| try tagEntry(w, x, framing, s.entries_first + e + k);
            e += objs[i + 1].value;
        }
        if (e != entries.len) return error.Invalid;
    } else {
        try w.int(.be32, entries.len);
        for (entries, 0..) |x, k| try tagEntry(w, x, framing, s.entries_first + k);
    }
    try w.write(.tag_store, &.{rest("rest")}, s, at);
}

fn tagEntry(w: W, x: rows.TagEntry, framing: Framing, row: usize) error{ OutOfMemory, Invalid }!void {
    const at = w.out.at();
    try w.counted(x.name);
    if (x.variant_count != 0) {
        if (x.variant_count != 1 or x.value.len != 0) return error.Invalid;
        const tables: variant.Tables = .{ .t = &w.tb.t, .variants = w.tb.get(.variant), .pools = w.tb.get(.type_pool), .edits = w.tb.get(.icon_edit), .layers = w.tb.get(.icon_layer) };
        switch (framing) {
            .bare => {
                const v_at = w.out.at();
                try variant.encode(tables, x.variant_first, w.out);
                try w.out.mark(.variant, x.variant_first, v_at);
            },
            .length => {
                const length_at = w.out.at();
                try w.int(.be32, 0);
                try variant.encode(tables, x.variant_first, w.out);
                try w.out.mark(.variant, x.variant_first, length_at + word);
                std.mem.writeInt(u32, w.out.list.items[length_at..][0..word], @intCast(w.out.at() - length_at - word), .big);
            },
            else => return error.Invalid,
        }
        try w.out.mark(.tag_entry, @intCast(row), at);
        return;
    }
    switch (framing) {
        .bare => try w.span(x.value),
        .length => try w.counted(x.value),
        .self_length => {
            try w.int(.be32, word + x.value.len);
            try w.span(x.value);
        },
        _ => return error.Invalid,
    }
    try w.out.mark(.tag_entry, @intCast(row), at);
}

fn pictureEncode(w: W, p: rows.Picture) error{ OutOfMemory, Invalid }!void {
    const out = w.out;
    const png = p.form == @backingInt(PictureForm.png);
    if (!png and p.form != @backingInt(PictureForm.mng)) return error.Invalid;
    try w.bytes(if (png) png_signature else mng_signature);
    try w.int(.be32, @as(u32, if (png) picture.png_header_len else picture.mng_header_len));
    const head_at = out.at();
    if (png) {
        try w.bytes(picture.ihdr);
        try w.write(.picture, layouts.png, p, 0);
    } else {
        try w.bytes(picture.mhdr);
        try w.write(.picture, layouts.mng, p, 0);
    }
    try w.int(.be32, crcOf(out.list.items[head_at..]));
    for (try w.slice(.picture_chunk, p.chunks_first, p.chunks_count), p.chunks_first..) |c, i| {
        const at_chunk = out.at();
        try w.int(.be32, c.data.len);
        const type_at = out.at();
        try w.int(.be32, c.type);
        try w.span(c.data);
        try w.int(.be32, crcOf(out.list.items[type_at..]));
        try out.mark(.picture_chunk, @intCast(i), at_chunk);
    }
}
