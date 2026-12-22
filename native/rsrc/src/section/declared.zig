//! DRAFT: The sections read by a declared layout. `decode` picks the reading for a section tag and fills the
//! table it names, one of `heads`, with the row and its child rows; `encode` writes each such row
//! back. Most bodies are read by one interpreter over the field layouts of `layouts`.

const api = @import("../api.zig");
const codes = @import("../catalog/codes.zig");
const data_space = @import("data_space.zig");
const doc_file = @import("../doc.zig");
const heap = @import("heap.zig");
const icon_edit = @import("icon_edit.zig");
const lw = @import("../labwright_rsrc.zig");
const schema = @import("../schema.zig");
const std = @import("std");
const types = @import("types.zig");
const variant = @import("variant.zig");
const Tag = codes.Tag;
const Builder = @import("../builder.zig").Builder;
const Table = api.Table;
const Span = api.Span;
const gpa = doc_file.gpa;
const BodyWriter = types.BodyWriter;

const TextForm = lw.sections.TextBlock.Form;
const NumberForm = lw.sections.NumberBlock.Form;
const SaveTailForm = lw.sections.SaveRecord.TailForm;

const word = 4;
const half = 2;
const slot_len = 256;
const digest_len = 16;
const icon_side = 32;
const byte_bits = 8;
const cout_words = 2;
const print_zeros48 = 28;
const print_zeros120 = 8;
const path_magic = types.path_magic;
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
    const iend = api.Fourcc.of("IEND");
    const mend = api.Fourcc.of("MEND");
};

const save_tail = struct {
    const words = 2 * word;
    const guid = words + digest_len;
    const guid_byte = guid + 1;
    const guid_words = guid + 2 * word;
    const digest = guid_words + digest_len;
};

fn saveTailLayout(comptime f: SaveTailForm) Layout {
    const words: []const Field = &.{ int(.be32, "unknown_112"), int(.be32, "unknown_116") };
    const guid = words ++ &[_]Field{bytes("unknown_120", digest_len)};
    return switch (f) {
        .none => &.{},
        .words => words,
        .guid => guid,
        .guid_byte => guid ++ &[_]Field{int(.u8, "unknown_136")},
        .guid_words => guid ++ &[_]Field{ int(.be32, "unknown_136"), int(.be32, "unknown_140") },
        .digest => guid ++ &[_]Field{ int(.be32, "unknown_136"), int(.be32, "unknown_140"), bytes("digest_144", digest_len) },
        .other => &.{rest("rest")},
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
    const narrow = [_]api.Fourcc{ .of("i386"), .of("m386") };
    const wide = [_]api.Fourcc{ .of("wx64"), .of("mx64"), .of("AM64") };
    const narrow_width = 4;
    const wide_width = 8;

    fn addressWidth(architecture: api.Fourcc) ?usize {
        if (std.mem.findScalar(api.Fourcc, &narrow, architecture) != null) return narrow_width;
        if (std.mem.findScalar(api.Fourcc, &wide, architecture) != null) return wide_width;
        return null;
    }

    fn padding(len: usize) usize {
        return (text_align - len % text_align) % text_align;
    }
};

const emf = struct {
    const header_type = 1;
    const end_type = 14;
    const fixed_head = 88;
    const record_head = 8;
    const alignment = 4;
};

const pre80_prefixed = lw.sections.TypeRef.Form.prefixed;
const pre80_self_length = lw.sections.TagStore.ValueFraming.self_length;
const pre90_c_heap = Table.c_heap;
const pre86_text_record = Table.text_record;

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

    fn endian(i: Int) std.lang.Endian {
        return switch (i) {
            .le16, .le32 => .little,
            .u8, .be16, .be32 => .big,
        };
    }
};

const Count = union(enum) { prefix: Int, fixed: u32, fit, until_end };

const Repeat = struct { counter: Count, per: u32 = 1, stride: usize = 0 };

const Group = struct { table: Table, run: []const u8, repeat: Repeat, element: Layout };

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
    return .{ .kind = .group, .group = &.{ .table = table, .run = rows_name, .repeat = repeat, .element = element } };
}

const pascal_text: Layout = &.{pascal("text")};
const counted_text: Layout = &.{counted("text")};
const word32: Layout = &.{int(.be32, "value")};
const number_record: Layout = &.{ int(.be32, "word"), int(.be32, "unknown_4"), int(.u8, "unknown_8") };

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
        .bookmarks, .paths => unreachable,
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
        .scopes => unreachable,
    };
}

const cout_layout: Layout = &.{ many(.word, "words", .{ .counter = .{ .fixed = cout_words } }, word32), rest("rest") };

const digests = [_]Field{ bytes("digest", digest_len), maybe("second", digest_len), maybe("third", digest_len), rest("rest") };

fn digest(b: *Builder, r: *Cursor, section: u32, comptime f: lw.sections.Digest.Form) Error!Head {
    var row = blank(.digest, section);
    row.form = f;
    return head(b, r, .digest, row, digestLayout(f));
}

fn digestLayout(comptime f: lw.sections.Digest.Form) Layout {
    return switch (f) {
        .plain => &digests,
        .versioned => &([_]Field{int(.le32, "version")} ++ digests),
    };
}

const layouts = struct {
    const version: Layout = &.{ int(.be32, "version"), int(.be16, "region"), pascal("version_text"), pascal("info_text"), rest("rest") };
    const save_record: Layout = &(ints(.be32, &.{ "version", "status_flags", "option_flags", "flags_12" }) ++
        ints(.be16, &.{ "unknown_16", "window_flags", "hidden_button_flags", "panel_flags" }) ++
        ints(.be32, &.{ "state_flags", "unknown_28" }) ++
        ints(.be16, &.{ "priority", "kind" }) ++
        [_]Field{int(.be32, "execution_system")} ++
        ints(.be32, &.{ "unknown_40", "unknown_44", "unknown_48" }) ++
        [_]Field{bytes("unknown_52", 16)} ++
        ints(.be32, &.{ "panel_grid", "diagram_grid" }) ++
        ints(.be16, &.{ "region", "control_style" }) ++
        [_]Field{ bytes("unknown_80", 16), maybe("digest_96", digest_len) });
    const history: Layout = &(ints(.be32, &.{ "format_version", "flags", "revision", "zero_12" }) ++
        [_]Field{int(.be32, "unknown_16")} ++
        ints(.be16, &.{ "unknown_rect_top", "unknown_rect_left", "unknown_rect_bottom", "unknown_rect_right" }) ++
        ints(.be32, &.{ "zero_28", "zero_32" }) ++
        [_]Field{int(.be32, "unknown_36")});
    const font_table: Layout = &(ints(.be16, &.{ "version", "platform", "predefined_slots" }) ++
        [_]Field{many(.font, "fonts", .{ .counter = .{ .prefix = .be16 } }, font)});
    const font: Layout = &([_]Field{ int(.be32, "name_offset"), int(.be16, "size"), int(.u8, "unknown_6"), int(.u8, "style") } ++
        ints(.be16, &.{ "weight", "resolved_size", "unknown_12", "unknown_14" }));
    const icon: Layout = &.{rest("pixels")};
    const image_head: Layout = &.{ zeros(word), int(.be16, "width"), int(.be16, "height"), int(.be16, "depth") };
    const image_short: Layout = image_head ++ &[_]Field{bytes("head", image.short_head)};
    const image_long: Layout = image_head ++ &[_]Field{ zeros(image.zero10), int(.be32, "length_12"), int(.be16, "unknown_16"), int(.be32, "length_18"), int(.be32, "pixel_bytes"), zeros(word), again(.be16, "width"), again(.be16, "height"), again(.be16, "depth"), zeros(word) };
    const image_gap: Layout = &.{ int(.be32, "unknown_40"), int(.be16, "unknown_44") };
    const image_padded_gap: Layout = &.{ int(.be32, "unknown_40"), int(.be16, "unknown_44"), int(.be16, "unknown_46") };
    const png: Layout = &(ints(.be32, &.{ "width", "height" }) ++ ints(.u8, &.{ "bit_depth", "color_type", "compression", "filter", "interlace" }));
    const mng: Layout = &ints(.be32, &.{ "width", "height", "ticks_per_second", "layer_count", "frame_count", "play_time", "simplicity_profile" });
    const code_head: Layout = &.{ int(.le32, "unknown_0"), int(.be32, "architecture"), int(.le32, "table_at"), int(.le32, "unknown_12"), int(.le32, "unknown_16"), magic(code.head_tag) };
    const code_words: Layout = &.{ int(.le32, "unknown_24"), int(.le32, "unknown_28") };
    const code_region: Layout = &.{rest("bytes")};
    const code_import: Layout = &.{ int(.le16, "unknown_0"), int(.le16, "unknown_2") };
    const code_fixup: Layout = &.{ int(.le16, "unknown_0"), int(.le16, "region"), int(.le32, "offset"), int(.le32, "unknown_8") };
    const print: Layout = &(ints(.le32, &.{ "zero_0", "unknown_4", "unknown_8", "unknown_12", "zero_16" }) ++
        ints(.le16, &.{ "printable_height_pixels", "printable_width_pixels" }) ++
        [_]Field{int(.le32, "zero_24")} ++
        ints(.le16, &.{ "printable_height_points", "printable_width_points" }) ++
        ints(.le32, &.{ "pixels_per_point", "unknown_36" }) ++
        ints(.be32, &.{ "unknown_40", "unknown_44" }) ++
        [_]Field{zeros(print_zeros48)} ++
        ints(.le32, &.{ "unknown_76", "unknown_80", "unknown_84", "unknown_88", "margin_top", "margin_left", "margin_bottom", "margin_right", "unknown_108" }) ++
        ints(.le16, &.{ "printable_height_points_again", "printable_width_points_again" }) ++
        [_]Field{ int(.le32, "unknown_116"), zeros(print_zeros120), many(.word, "extra_words", .{ .counter = .until_end }, word32) });
    const metafile: Layout = &(ints(.le32, &.{ "bounds_left", "bounds_top", "bounds_right", "bounds_bottom", "frame_left", "frame_top", "frame_right", "frame_bottom" }) ++
        [_]Field{ magic(emf_signature), int(.le32, "version"), int(.le32, "file_bytes"), unmarked(int(.le32, "header_record_count")), unmarked(int(.le16, "handle_count")), zeros(half) } ++
        ints(.le32, &.{ "description_length", "description_offset", "palette_entries", "device_width", "device_height", "device_width_mm", "device_height_mm" }));
    const text_record: Layout = &(ints(.be32, &.{ "unknown_0", "unknown_4", "unknown_8" }) ++
        ints(.be16, &.{ "rect_top", "rect_left", "rect_bottom", "rect_right" }) ++
        ints(.be32, &.{ "unknown_20", "unknown_24", "unknown_28", "unknown_32", "zero_36", "background", "unknown_44", "unknown_48", "unknown_52", "unknown_56", "unknown_60", "unknown_64", "unknown_68" }) ++
        [_]Field{many(.text, "runs", .{ .counter = .until_end }, counted_text)});
    const directory: Layout = &.{ int(.be32, "unknown_0"), magic(directory_magic), int(.be32, "version"), int(.be32, "unknown_12"), int(.be32, "unknown_16") };
    const directory_entry: Layout = &(ints(.be32, &.{ "id", "kind", "version", "unknown_12", "unknown_16", "unknown_20", "unknown_24", "unknown_28" }) ++
        [_]Field{pascal("name")});
};

fn elementSize(comptime layout: Layout) usize {
    var n: usize = 0;
    for (layout) |f| n += @sizeOf(f.int.Type());
    return n;
}

const Fault = error{Fault};
const Error = Fault || error{OutOfMemory};

const Cursor = struct {
    d: []const u8,
    base: u32,
    at: usize = 0,

    fn need(r: *Cursor, n: usize) Fault!void {
        if (n > r.d.len - r.at) return error.Fault;
    }
    fn int(r: *Cursor, comptime i: Int) Fault!u32 {
        const T = i.Type();
        try r.need(@sizeOf(T));
        r.at += @sizeOf(T);
        return std.mem.readInt(T, r.d[r.at - @sizeOf(T) ..][0..@sizeOf(T)], i.endian());
    }
    fn span(r: *Cursor, n: usize) Fault!Span {
        try r.need(n);
        const s: Span = .{ .at = r.base + @as(u32, @intCast(r.at)), .len = @intCast(n) };
        r.at += n;
        return s;
    }
    fn rest(r: *Cursor) Span {
        const s: Span = .{ .at = r.base + @as(u32, @intCast(r.at)), .len = @intCast(r.d.len - r.at) };
        r.at = r.d.len;
        return s;
    }
    fn constant(r: *Cursor, b: []const u8) Fault!void {
        try r.need(b.len);
        if (!std.mem.eql(u8, r.d[r.at..][0..b.len], b)) return error.Fault;
        r.at += b.len;
    }
    fn zeros(r: *Cursor, n: usize) Fault!void {
        try r.need(n);
        if (std.mem.findNone(u8, r.d[r.at..][0..n], &.{0}) != null) return error.Fault;
        r.at += n;
    }
    fn pascal(r: *Cursor) Fault!Span {
        return r.span(try r.int(.u8));
    }
    fn counted(r: *Cursor) Fault!Span {
        return r.span(try r.int(.be32));
    }
    fn left(r: *const Cursor) usize {
        return r.d.len - r.at;
    }
};

fn store(F: type, v: u32) Fault!F {
    switch (@typeInfo(F)) {
        .int => |info| {
            if (info.signedness == .signed) return @bitCast(@as(@Int(.unsigned, info.bits), @intCast(v)));
            return @intCast(v);
        },
        .@"enum" => |info| {
            const tag = try store(info.tag_type, v);
            if (info.mode == .exhaustive) return std.enums.fromInt(F, tag) orelse error.Fault;
            return @fromBackingInt(tag);
        },
        .@"struct" => |info| return @bitCast(@as(info.backing_integer.?, @intCast(v))),
        else => @compileError("a layout reads no field of " ++ @typeName(F)),
    }
}

fn raw(v: anytype) u64 {
    const x: i128 = switch (@typeInfo(@TypeOf(v))) {
        .@"enum" => @backingInt(v),
        .@"struct" => |info| @as(info.backing_integer.?, @bitCast(v)),
        else => v,
    };
    return @truncate(@as(u128, @bitCast(x)));
}

fn read(comptime layout: Layout, r: *Cursor, b: *Builder, row: anytype) Error!void {
    inline for (layout) |f| switch (f.kind) {
        .int => @field(row, f.name) = try store(@TypeOf(@field(row, f.name)), try r.int(f.int)),
        .bytes => @field(row, f.name) = .of(try r.span(f.len)),
        .maybe => @field(row, f.name) = .of(try r.span(if (r.left() >= f.len) f.len else 0)),
        .rest => {
            if (f.len != 0 and (r.left() == 0 or r.left() % f.len != 0)) return error.Fault;
            @field(row, f.name) = .of(r.rest());
        },
        .pascal => @field(row, f.name) = .of(try r.pascal()),
        .counted => @field(row, f.name) = .of(try r.counted()),
        .magic => try r.constant(f.magic),
        .zeros => try r.zeros(f.len),
        .slack => {
            var n: u32 = 0;
            while (r.at < r.d.len and r.d[r.at] == 0) : (r.at += 1) n += 1;
            @field(row, f.name) = n;
        },
        .again => if (try r.int(f.int) != raw(@field(row, f.name))) return error.Fault,
        .tail_length => if (try r.int(f.int) != r.left()) return error.Fault,
        .group => {
            const g = f.group.?.*;
            const list = &@field(b.tables, @tagName(g.table));
            const run = b.begin(g.table);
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
                var e = std.mem.zeroes(lw.Row(g.table));
                const start = r.at;
                try read(g.element, r, b, &e);
                if (g.repeat.stride != 0) try r.zeros(start + g.repeat.stride - r.at);
                try list.append(gpa, e);
            }
            @field(row, g.run) = run.end(b);
        },
    };
}

const Head = struct { table: Table, row: u32 };

const Context = struct { version: ?lw.VersionWord, steps: *u64 };

fn push(list: anytype, value: anytype) error{OutOfMemory}!u32 {
    const at: u32 = @intCast(list.items.len);
    try list.append(gpa, value);
    return at;
}

fn blank(comptime t: Table, section: u32) lw.Row(t) {
    var row = std.mem.zeroes(lw.Row(t));
    row.section = .of(section);
    return row;
}

fn head(b: *Builder, r: *Cursor, comptime t: Table, first: lw.Row(t), comptime layout: Layout) Error!Head {
    var row = first;
    try read(layout, r, b, &row);
    if (r.at != r.d.len) return error.Fault;
    return .{ .table = t, .row = try push(&@field(b.tables, @tagName(t)), row) };
}

fn textBlock(b: *Builder, r: *Cursor, section: u32, comptime f: TextForm) Error!Head {
    var row = blank(.text_block, section);
    row.form = f;
    row.words.first = .of(b.tables.word.items.len);
    return head(b, r, .text_block, row, textLayout(f));
}

fn numberBlock(b: *Builder, r: *Cursor, section: u32, comptime f: NumberForm, comptime layout: Layout) Error!Head {
    var row = blank(.number_block, section);
    row.form = f;
    row.words.first = .of(b.tables.word.items.len);
    row.records.first = .of(b.tables.number_record.items.len);
    return head(b, r, .number_block, row, layout);
}

const Read = fn (b: *Builder, r: *Cursor, section: u32, tag: Tag, ctx: Context) Error!Head;

/// DRAFT: The reading of the sections of each tag in `tags`: `read` fills a row of `table`.
const Reading = struct { tags: []const codes.TagName, table: Table, read: Read };

fn textOf(comptime f: TextForm) Read {
    return struct {
        fn read(b: *Builder, r: *Cursor, section: u32, _: Tag, _: Context) Error!Head {
            return textBlock(b, r, section, f);
        }
    }.read;
}

fn numbers(comptime f: NumberForm, comptime layout: Layout) Read {
    return struct {
        fn read(b: *Builder, r: *Cursor, section: u32, _: Tag, _: Context) Error!Head {
            return numberBlock(b, r, section, f, layout);
        }
    }.read;
}

fn digestOf(comptime f: lw.sections.Digest.Form) Read {
    return struct {
        fn read(b: *Builder, r: *Cursor, section: u32, _: Tag, _: Context) Error!Head {
            return digest(b, r, section, f);
        }
    }.read;
}

fn laidOut(comptime t: Table, comptime layout: Layout) Read {
    return struct {
        fn read(b: *Builder, r: *Cursor, section: u32, _: Tag, _: Context) Error!Head {
            return head(b, r, t, blank(t, section), layout);
        }
    }.read;
}

fn whole(comptime f: fn (b: *Builder, r: *Cursor, section: u32) Error!Head) Read {
    return struct {
        fn read(b: *Builder, r: *Cursor, section: u32, _: Tag, _: Context) Error!Head {
            return f(b, r, section);
        }
    }.read;
}

const readings = [_]Reading{
    .{ .tags = &.{.TITL}, .table = .text_block, .read = textOf(.pascal) },
    .{ .tags = &.{ .STRG, .HLPT, .HLPW }, .table = .text_block, .read = textOf(.counted) },
    .{ .tags = &.{ .HLPP, .DLLP, .PATH, .RTMP }, .table = .text_block, .read = textOf(.path) },
    .{ .tags = &.{ .LIBN, .CPST, .CPSP }, .table = .text_block, .read = textOf(.list) },
    .{ .tags = &.{.CCST}, .table = .text_block, .read = textOf(.symbols) },
    .{ .tags = &.{.VINS}, .table = .text_block, .read = textOf(.slots) },
    .{ .tags = &.{.HBUF}, .table = .text_block, .read = textOf(.counted_list) },
    .{ .tags = &.{.@"STR#"}, .table = .text_block, .read = textOf(.short_list) },
    .{ .tags = &.{.BKMK}, .table = .text_block, .read = whole(bookmarksDecode) },
    .{ .tags = &.{.LPTH}, .table = .text_block, .read = whole(pathsDecode) },
    .{ .tags = &.{ .MUID, .CNST, .LPIN, .IPSR, .FPSE, .BDSE, .DLDR, .VPDP, .GTMI, .HBIN }, .table = .number_block, .read = numbers(.words, numberLayout(.words)) },
    .{ .tags = &.{.COUT}, .table = .number_block, .read = numbers(.words, cout_layout) },
    .{ .tags = &.{ .NUID, .SUID, .BNID, .FPEx, .BDEx }, .table = .number_block, .read = numbers(.counted, numberLayout(.counted)) },
    .{ .tags = &.{ .PICC, .FPRT, .VIMS }, .table = .number_block, .read = numbers(.halves, numberLayout(.halves)) },
    .{ .tags = &.{.CPMp}, .table = .number_block, .read = numbers(.little_counted, numberLayout(.little_counted)) },
    .{ .tags = &.{.GCDI}, .table = .number_block, .read = whole(scopesDecode) },
    .{ .tags = &.{.BFAL}, .table = .number_block, .read = numbers(.records, numberLayout(.records)) },
    .{ .tags = &.{.GCPR}, .table = .number_block, .read = numbers(.zeros, numberLayout(.zeros)) },
    .{ .tags = &.{.FLAG}, .table = .number_block, .read = numbers(.bytes, numberLayout(.bytes)) },
    .{ .tags = &.{ .HLPX, .HLPU, .PALM }, .table = .number_block, .read = numbers(.little_words, numberLayout(.little_words)) },
    .{ .tags = &.{ .RTSG, .OBSG, .CCSG, .BDPW }, .table = .digest, .read = digestOf(.plain) },
    .{ .tags = &.{.SCSR}, .table = .digest, .read = digestOf(.versioned) },
    .{ .tags = &.{.vers}, .table = .version, .read = laidOut(.version, layouts.version) },
    .{ .tags = &.{.LVSR}, .table = .save_record, .read = whole(saveRecordDecode) },
    .{ .tags = &.{.HIST}, .table = .history, .read = laidOut(.history, layouts.history) },
    .{ .tags = &.{.FTAB}, .table = .font_table, .read = whole(fontTable) },
    .{ .tags = &.{ .CONP, .CPC2, .CPD2, .FPTD }, .table = .type_ref, .read = typeRef },
    .{ .tags = &.{ .icl8, .icl4, .ICON }, .table = .icon, .read = iconDecode },
    .{ .tags = &.{.DSIM}, .table = .image, .read = whole(imageDecode) },
    .{ .tags = &.{.MNGI}, .table = .picture, .read = whole(pngDecode) },
    .{ .tags = &.{.VICD}, .table = .code, .read = whole(codeDecode) },
    .{ .tags = &.{ .VITS, .BDTS, .FPTS }, .table = .tag_store, .read = tagStoreDecode },
    .{ .tags = &.{.@"STR "}, .table = .variant, .read = variantSection },
    .{ .tags = &.{.@"PRT "}, .table = .print, .read = laidOut(.print, layouts.print) },
    .{ .tags = &.{.WEMF}, .table = .metafile, .read = whole(metafileDecode) },
    .{ .tags = &.{.TRec}, .table = pre86_text_record, .read = laidOut(pre86_text_record, layouts.text_record) },
    .{ .tags = &.{ .BDHc, .FPHc }, .table = pre90_c_heap, .read = whole(pre90CHeapDecode) },
    .{ .tags = &.{.ADir}, .table = .directory, .read = whole(directoryDecode) },
};

/// DRAFT: The tables `readings` fill, each once.
pub const heads = blk: {
    var out: []const Table = &.{};
    for (readings) |rd| {
        if (std.mem.findScalar(Table, out, rd.table) == null) out = out ++ .{rd.table};
    }
    break :blk out[0..out.len].*;
};

comptime {
    @setEvalBranchQuota(100_000);
    for (codes.tag_entries) |e| {
        const name = @field(codes.TagName, e.texts[0]);
        const reading: ?Reading = for (readings) |rd| {
            if (std.mem.findScalar(codes.TagName, rd.tags, name) != null) break rd;
        } else null;
        if (reading) |rd| {
            if (e.row.body_table != rd.table and e.row.body_table != .file) @compileError("the catalog row of " ++ e.texts[0] ++ " names a table its reading does not fill");
        } else if (std.mem.findScalar(Table, &heads, e.row.body_table) != null) @compileError("no reading fills the table the catalog row of " ++ e.texts[0] ++ " names");
    }
}

pub fn decode(b: *Builder, tag: Tag, data: []const u8, base: u32, section: u32, ctx: Context) Error!?Head {
    var r: Cursor = .{ .d = data, .base = base };
    inline for (readings) |rd| {
        inline for (rd.tags) |name| if (tag == comptime codes.tagOf(name)) return try rd.read(b, &r, section, tag, ctx);
    }
    return null;
}

fn iconDecode(b: *Builder, r: *Cursor, section: u32, tag: Tag, _: Context) Error!Head {
    var row = blank(.icon, section);
    row.depth = if (tag == codes.tagOf(.icl8)) 8 else if (tag == codes.tagOf(.icl4)) 4 else 1;
    if (r.d.len != icon_side * icon_side * row.depth / byte_bits) return error.Fault;
    return try head(b, r, .icon, row, layouts.icon);
}

fn pngDecode(b: *Builder, r: *Cursor, section: u32) Error!Head {
    const p = try pictureDecode(b, r, section);
    b.tables.picture.items[p].rest = .of(r.rest());
    return .{ .table = .picture, .row = p };
}

fn saveRecordDecode(b: *Builder, r: *Cursor, section: u32) Error!Head {
    var s = blank(.save_record, section);
    try read(layouts.save_record, r, b, &s);
    const form: SaveTailForm = if (r.left() == 0) .none else if (s.digest_96.len == 0) .other else switch (r.left()) {
        save_tail.words => .words,
        save_tail.guid => .guid,
        save_tail.guid_byte => .guid_byte,
        save_tail.guid_words => .guid_words,
        save_tail.digest => .digest,
        else => .other,
    };
    s.tail_form = form;
    switch (form) {
        inline else => |f| try read(saveTailLayout(f), r, b, &s),
    }
    return .{ .table = .save_record, .row = try push(&b.tables.save_record, s) };
}

fn pre90CHeapDecode(b: *Builder, r: *Cursor, section: u32) Error!Head {
    if (r.d.len < 2 * word) return error.Fault;
    const table_len = std.mem.readInt(u32, r.d[r.d.len - word ..][0..word], .big);
    if (table_len % half != 0 or table_len > r.d.len - 2 * word) return error.Fault;
    var row = blank(.c_heap, section);
    if (try r.int(.be32) != r.left()) return error.Fault;
    row.rest = .of(try r.span(r.left() - table_len - word));
    const values = b.begin(.word);
    var table: Cursor = .{ .d = r.d[0 .. r.d.len - word], .base = r.base, .at = r.at };
    while (table.left() != 0) try b.tables.word.append(gpa, .{ .value = try table.int(.be16) });
    row.values = values.end(b);
    r.at = table.at;
    _ = try r.int(.be32);
    return .{ .table = .c_heap, .row = try push(&b.tables.c_heap, row) };
}

fn pre90CHeapEncode(w: Encoder, row: lw.heaps.CHeap, at: u32) error{ OutOfMemory, Invalid }!void {
    const vs = try w.slice(.word, row.values);
    const records = try w.slice(.record, row.records);
    const items = w.tb.get(.item);
    const pool = w.tb.view.pool;
    if (!heap.writable(records, items, pool.len)) return error.Invalid;
    const body_len = heap.bodyLen(records, items, 0);
    const start = w.out.at();
    try w.out.appendNTimes(gpa, 0, body_len);
    var open: std.ArrayList(u32) = .empty;
    defer open.deinit(gpa);
    try heap.writeBody(w.out.list.items[start..][0..body_len], row.records.first.index(), records, items, pool, &.{}, null, &open);
    if (w.out.marks) |m| try heap.recordExtents(m, records, row.records.first.index(), items, @as(u64, w.out.base) + start + heap.length_word, &open);
    const total = @as(u64, body_len) - word + row.rest.len + half * vs.len + word;
    if (total > std.math.maxInt(u32)) return error.Invalid;
    std.mem.writeInt(u32, w.out.list.items[start..][0..word], @intCast(total), .big);
    try w.write(pre90_c_heap, &.{rest("rest")}, row, at);
    for (vs, row.values.first.index()..) |x, i| {
        if (x.value > std.math.maxInt(u16)) return error.Invalid;
        try w.element(.word, half_word, x, i);
    }
    try w.int(.be32, half * vs.len);
}

fn directoryDecode(b: *Builder, r: *Cursor, section: u32) Error!Head {
    var row = blank(.directory, section);
    try read(layouts.directory, r, b, &row);
    const n = try r.int(.be32);
    if (n > r.d.len) return error.Fault;
    row.entries = .{ .first = .of(b.tables.directory_entry.items.len), .count = n };
    for (0..n) |_| {
        var e = std.mem.zeroes(lw.sections.DirectoryEntry);
        try read(layouts.directory_entry, r, b, &e);
        try r.zeros(code.padding(r.at));
        try b.tables.directory_entry.append(gpa, e);
    }
    if (r.at != r.d.len) return error.Fault;
    return .{ .table = .directory, .row = try push(&b.tables.directory, row) };
}

fn scopesDecode(b: *Builder, r: *Cursor, section: u32) Error!Head {
    var row = blank(.number_block, section);
    row.form = .scopes;
    row.words.first = .of(b.tables.word.items.len);
    const n = try r.int(.be32);
    if (n > r.d.len) return error.Fault;
    row.records = .{ .first = .of(b.tables.number_record.items.len), .count = n };
    for (0..n) |_| {
        const scope = std.enums.fromInt(lw.sections.NumberRecord.Scope, try r.int(.u8)) orelse return error.Fault;
        const value: u32 = switch (scope) {
            .item, .open => try r.int(.be32),
            .close => 0,
            .none => return error.Fault,
        };
        try b.tables.number_record.append(gpa, .{ .word = value, .unknown_4 = 0, .unknown_8 = 0, .scope = scope, .reserved = .zero });
    }
    row.rest = .of(r.rest());
    return .{ .table = .number_block, .row = try push(&b.tables.number_block, row) };
}

fn scopesEncode(w: Encoder, n: lw.sections.NumberBlock, at: u32) error{ OutOfMemory, Invalid }!void {
    const all = try w.slice(.number_record, n.records);
    try w.int(.be32, all.len);
    for (all, n.records.first.index()..) |x, i| {
        if (x.unknown_4 != 0 or x.unknown_8 != 0) return error.Invalid;
        switch (x.scope) {
            .item, .open => try w.element(.number_record, scope_word, x, i),
            .close => if (x.word != 0) return error.Invalid else try w.element(.number_record, scope_close, x, i),
            .none => return error.Invalid,
        }
    }
    try w.write(.number_block, &.{rest("rest")}, n, at);
}

fn pathsDecode(b: *Builder, r: *Cursor, section: u32) Error!Head {
    var t = blank(.text_block, section);
    t.form = .paths;
    const texts = b.begin(.text);
    const words = b.begin(.word);
    const n = try r.int(.be32);
    if (n > r.d.len) return error.Fault;
    for (0..n) |_| {
        try r.constant(path_magic);
        const len = try r.int(.be32);
        const start = r.at;
        try b.tables.word.append(gpa, .{ .value = try r.int(.be16) });
        const count = try r.int(.be16);
        try b.tables.word.append(gpa, .{ .value = count });
        for (0..count) |_| try b.tables.text.append(gpa, .{ .text = .of(try r.pascal()) });
        if (r.at - start != len) return error.Fault;
    }
    t.texts = texts.end(b);
    t.words = words.end(b);
    t.rest = .of(r.rest());
    return .{ .table = .text_block, .row = try push(&b.tables.text_block, t) };
}

fn pathsEncode(w: Encoder, t: lw.sections.TextBlock, at: u32) error{ OutOfMemory, Invalid }!void {
    const ts = try w.slice(.text, t.texts);
    const ws = try w.slice(.word, t.words);
    const words_first = t.words.first.index();
    const texts_first = t.texts.first.index();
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
        try w.element(.word, half_word, ws[i], words_first + i);
        try w.element(.word, half_word, ws[i + 1], words_first + i + 1);
        for (ts[k..][0..count], 0..) |x, j| try w.element(.text, pascal_text, x, texts_first + k + j);
        k += count;
    }
    if (k != ts.len) return error.Invalid;
    try w.write(.text_block, &.{rest("rest")}, t, at);
}

fn bookmarksDecode(b: *Builder, r: *Cursor, section: u32) Error!Head {
    var t = blank(.text_block, section);
    t.form = .bookmarks;
    const words = b.begin(.word);
    t.texts.first = .of(b.tables.text.items.len);
    t.value = try r.int(.be32);
    if (t.value > r.d.len) return error.Fault;
    for (0..t.value) |_| {
        try b.tables.word.append(gpa, .{ .value = try r.int(.be32) });
        try b.tables.word.append(gpa, .{ .value = try r.int(.be32) });
        try b.tables.text.append(gpa, .{ .text = .of(try r.counted()) });
    }
    const n = try r.int(.be32);
    if (n > r.d.len) return error.Fault;
    for (0..n) |_| {
        try b.tables.word.append(gpa, .{ .value = try r.int(.be32) });
        try b.tables.text.append(gpa, .{ .text = .of(try r.counted()) });
    }
    t.texts.count = t.value + n;
    t.words = words.end(b);
    t.rest = .of(r.rest());
    return .{ .table = .text_block, .row = try push(&b.tables.text_block, t) };
}

fn bookmarksEncode(w: Encoder, t: lw.sections.TextBlock, at: u32) error{ OutOfMemory, Invalid }!void {
    if (t.value > t.texts.count) return error.Invalid;
    const ts = try w.slice(.text, t.texts);
    const ws = try w.slice(.word, t.words);
    const words_first = t.words.first.index();
    const texts_first = t.texts.first.index();
    const b_count = t.texts.count - t.value;
    if (ws.len != 2 * @as(usize, t.value) + b_count) return error.Invalid;
    try w.write(.text_block, &.{int(.be32, "value")}, t, at);
    for (0..t.value) |i| {
        try w.element(.word, word32, ws[2 * i], words_first + 2 * i);
        try w.element(.word, word32, ws[2 * i + 1], words_first + 2 * i + 1);
        try w.element(.text, counted_text, ts[i], texts_first + i);
    }
    try w.int(.be32, b_count);
    for (0..b_count) |i| {
        try w.element(.word, word32, ws[2 * t.value + i], words_first + 2 * t.value + i);
        try w.element(.text, counted_text, ts[t.value + i], texts_first + t.value + i);
    }
    try w.write(.text_block, &.{rest("rest")}, t, at);
}

fn fontTable(b: *Builder, r: *Cursor, section: u32) Error!Head {
    var f = blank(.font_table, section);
    try read(layouts.font_table, r, b, &f);
    for (f.fonts.of(b.tables.font.items)) |*x| {
        if (x.name_offset == 0) continue;
        if (x.name_offset != r.at) return error.Fault;
        x.name = .of(try r.pascal());
    }
    f.rest = .of(r.rest());
    return .{ .table = .font_table, .row = try push(&b.tables.font_table, f) };
}

fn typeRef(b: *Builder, r: *Cursor, section: u32, tag: Tag, ctx: Context) Error!Head {
    const data = r.d;
    var t = blank(.type_ref, section);
    t.form = .index;
    t.pool = .none;
    if (data.len == half) {
        t.index = @fromBackingInt(try r.int(.be16));
    } else if (data.len >= half and std.mem.readInt(u16, data[0..half], .big) == data.len) {
        t.form = pre80_prefixed;
        _ = try r.int(.be16);
        t.rest = .of(r.rest());
    } else {
        if (tag == codes.tagOf(.CPD2)) return error.Fault;
        const v = ctx.version orelse return error.Fault;
        const grammar: lw.types.Pool.Grammar = if (!v.atLeast(.v8_6)) types.pre86_inline else .pool;
        t.form = .pool;
        t.pool = .of(types.decodePoolIn(b, data, r.base, section, grammar) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => return error.Fault,
        });
    }
    return .{ .table = .type_ref, .row = try push(&b.tables.type_ref, t) };
}

fn imageDecode(b: *Builder, r: *Cursor, section: u32) Error!Head {
    const d = r.d;
    var m = blank(.image, section);
    m.form = .header;
    m.picture = .none;
    if (d.len == image.header_len) return head(b, r, .image, m, layouts.image_short);
    try read(layouts.image_long, r, b, &m);
    const png_here = d.len >= image.png_at + png_signature.len and std.mem.eql(u8, d[image.png_at..][0..png_signature.len], png_signature);
    const png_padded = d.len >= image.padded_png_at + png_signature.len and std.mem.eql(u8, d[image.padded_png_at..][0..png_signature.len], png_signature);
    if (png_here or png_padded) {
        m.form = if (png_here) .png else .padded_png;
        if (png_here) try read(layouts.image_gap, r, b, &m) else try read(layouts.image_padded_gap, r, b, &m);
        m.picture = .of(try pictureDecode(b, r, section));
    } else {
        m.form = .raster;
        try read(layouts.image_gap, r, b, &m);
        const size = @as(u64, m.width) * m.height * m.depth / byte_bits;
        if (m.pixel_bytes < 0 or @as(u64, @intCast(m.pixel_bytes)) != size) return error.Fault;
        m.pixels = .of(try r.span(@intCast(size)));
    }
    m.rest = .of(r.rest());
    return .{ .table = .image, .row = try push(&b.tables.image, m) };
}

fn crcOf(data: []const u8) u32 {
    return std.hash.Crc32.hash(data);
}

fn pictureDecode(b: *Builder, r: *Cursor, section: u32) Error!u32 {
    var p = blank(.picture, section);
    const png = r.left() >= png_signature.len and std.mem.eql(u8, r.d[r.at..][0..png_signature.len], png_signature);
    if (png) {
        p.form = .png;
    } else {
        try r.constant(mng_signature);
        p.form = .mng;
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
    const chunks = b.begin(.picture_chunk);
    while (true) {
        const len = try r.int(.be32);
        const type_at = r.at;
        const kind: api.Fourcc = @fromBackingInt(try r.int(.be32));
        const data = try r.span(len);
        if (try r.int(.be32) != crcOf(r.d[type_at .. r.at - word])) return error.Fault;
        try b.tables.picture_chunk.append(gpa, .{ .type = kind, .data = .of(data) });
        if (kind == last) break;
    }
    p.chunks = chunks.end(b);
    return push(&b.tables.picture, p);
}

fn pictureEncode(w: Encoder, p: lw.sections.Picture, row: u32) error{ OutOfMemory, Invalid }!void {
    const out = w.out;
    const png = p.form == .png;
    try w.bytes(if (png) png_signature else mng_signature);
    try w.int(.be32, @as(u32, if (png) picture.png_header_len else picture.mng_header_len));
    const head_at = out.at();
    if (png) {
        try w.bytes(picture.ihdr);
        try w.write(.picture, layouts.png, p, row);
    } else {
        try w.bytes(picture.mhdr);
        try w.write(.picture, layouts.mng, p, row);
    }
    try w.int(.be32, crcOf(out.list.items[head_at..]));
    for (try w.slice(.picture_chunk, p.chunks), p.chunks.first.index()..) |c, i| {
        const at_chunk = out.at();
        try w.int(.be32, c.data.len);
        const type_at = out.at();
        try w.int(.be32, raw(c.type));
        const data_at = out.at();
        try w.span(c.data);
        try out.markField(.picture_chunk, @intCast(i), .data, data_at);
        try w.int(.be32, crcOf(out.list.items[type_at..]));
        try out.mark(.picture_chunk, @intCast(i), at_chunk);
    }
}

fn tagStoreDecode(b: *Builder, r: *Cursor, section: u32, tag: Tag, ctx: Context) Error!Head {
    const diagram = tag != codes.tagOf(.VITS);
    const v = ctx.version orelse return error.Fault;
    const framing: lw.sections.TagStore.ValueFraming = if (v.atLeast(.v15_0)) .length else if (v.atLeast(.v8_0)) .bare else pre80_self_length;
    var s = blank(.tag_store, section);
    s.form = if (diagram) .diagram else .vi;
    s.value_framing = framing;
    const objects = b.begin(.word);
    const entries = b.begin(.tag_entry);
    const n = try r.int(.be32);
    if (n > r.d.len) return error.Fault;
    for (0..n) |_| {
        var tags: u32 = 1;
        if (diagram) {
            try b.tables.word.append(gpa, .{ .value = try r.int(.be32) });
            tags = try r.int(.be32);
            if (tags > r.d.len) return error.Fault;
            try b.tables.word.append(gpa, .{ .value = tags });
        }
        for (0..tags) |_| {
            var e: lw.sections.TagEntry = .{ .name = .of(try r.counted()), .variant = .none, .value = .empty };
            const icon = !diagram and std.mem.eql(u8, r.d[e.name.at - r.base ..][0..e.name.len], icon_edit.tag_name);
            switch (framing) {
                .length => {
                    const len = try r.int(.be32);
                    try r.need(len);
                    const end = r.at + len;
                    if (diagram) {
                        e.value = .of(try r.span(len));
                    } else if (try variant.decode(b, r.d[0..end], r.base, section, v, r.at, true, icon, ctx.steps)) |f| {
                        e.variant = .of(f.row);
                        r.at = end;
                    } else {
                        e.value = .of(try r.span(len));
                    }
                },
                pre80_self_length => {
                    const len = try r.int(.be32);
                    if (len < word) return error.Fault;
                    e.value = .of(try r.span(len - word));
                },
                .bare => if (diagram) {
                    const end = (try data_space.flattenedEnd(b, r.d, r.base, v, r.at, ctx.steps)) orelse return error.Fault;
                    e.value = .of(try r.span(end - r.at));
                } else if (try variant.decode(b, r.d, r.base, section, v, r.at, false, icon, ctx.steps)) |f| {
                    e.variant = .of(f.row);
                    r.at = f.end;
                } else {
                    const end = (try data_space.flattenedEnd(b, r.d, r.base, v, r.at, ctx.steps)) orelse return error.Fault;
                    e.value = .of(try r.span(end - r.at));
                },
            }
            try b.tables.tag_entry.append(gpa, e);
        }
    }
    s.objects = if (diagram) objects.end(b) else .{ .first = .of(objects.first), .count = 0 };
    s.entries = entries.end(b);
    s.rest = .of(r.rest());
    return .{ .table = .tag_store, .row = try push(&b.tables.tag_store, s) };
}

fn tagStoreEncode(w: Encoder, s: lw.sections.TagStore, at: u32) error{ OutOfMemory, Invalid }!void {
    const entries = try w.slice(.tag_entry, s.entries);
    const framing = s.value_framing;
    const objects_first = s.objects.first.index();
    const entries_first = s.entries.first.index();
    if (s.form == .diagram) {
        const objs = try w.slice(.word, s.objects);
        if (objs.len % 2 != 0) return error.Invalid;
        try w.int(.be32, objs.len / 2);
        var e: usize = 0;
        var i: usize = 0;
        while (i < objs.len) : (i += 2) {
            try w.element(.word, word32, objs[i], objects_first + i);
            try w.element(.word, word32, objs[i + 1], objects_first + i + 1);
            if (e + objs[i + 1].value > entries.len) return error.Invalid;
            for (entries[e..][0..objs[i + 1].value], 0..) |x, k| try tagEntry(w, x, framing, entries_first + e + k);
            e += objs[i + 1].value;
        }
        if (e != entries.len) return error.Invalid;
    } else {
        try w.int(.be32, entries.len);
        for (entries, 0..) |x, k| try tagEntry(w, x, framing, entries_first + k);
    }
    try w.write(.tag_store, &.{rest("rest")}, s, at);
}

fn tagEntry(w: Encoder, x: lw.sections.TagEntry, framing: lw.sections.TagStore.ValueFraming, row: usize) error{ OutOfMemory, Invalid }!void {
    const at = w.out.at();
    try w.counted(x.name);
    try w.out.markField(.tag_entry, @intCast(row), .name, w.out.at() - x.name.len);
    if (x.variant.index()) |v| {
        if (x.value.len != 0) return error.Invalid;
        const tables: variant.VariantRows = .{ .view = &w.tb.view, .variants = w.tb.get(.variant), .pools = w.tb.get(.type_pool), .edits = w.tb.get(.icon_edit), .layers = w.tb.get(.icon_layer) };
        switch (framing) {
            .bare => {
                const v_at = w.out.at();
                try variant.encode(tables, v, w.out);
                try w.out.mark(.variant, v, v_at);
            },
            .length => {
                const length_at = w.out.at();
                try w.int(.be32, 0);
                try variant.encode(tables, v, w.out);
                try w.out.mark(.variant, v, length_at + word);
                std.mem.writeInt(u32, w.out.list.items[length_at..][0..word], @intCast(w.out.at() - length_at - word), .big);
            },
            .self_length => return error.Invalid,
        }
        try w.out.mark(.tag_entry, @intCast(row), at);
        return;
    }
    switch (framing) {
        .bare => try w.span(x.value),
        .length => try w.counted(x.value),
        pre80_self_length => {
            try w.int(.be32, word + x.value.len);
            try w.span(x.value);
        },
    }
    try w.out.markField(.tag_entry, @intCast(row), .value, w.out.at() - x.value.len);
    try w.out.mark(.tag_entry, @intCast(row), at);
}

fn variantSection(b: *Builder, r: *Cursor, section: u32, _: Tag, ctx: Context) Error!Head {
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

fn metafileComment(b: *Builder, r: *const Cursor, x: *lw.sections.MetafileRecord, params: Span) Error!void {
    const d = r.d[params.at - r.base ..][0..params.len];
    if (d.len < emf_comment.words * word) return;
    const data_size = emfWord(d, emf_comment.size_word);
    const metafile_size = emfWord(d, emf_comment.metafile_size_word);
    if (emfWord(d, emf_comment.identifier_word) != emf_comment.gdic or emfWord(d, emf_comment.type_word) != emf_comment.windows_metafile) return;
    if (@as(u64, emf_comment.data_head) + metafile_size != data_size) return;
    const used: u64 = @as(u64, word) + data_size;
    if (used > d.len or d.len - used >= emf.alignment) return;
    for (0..emf_comment.words) |k| try b.tables.word.append(gpa, .{ .value = emfWord(d, k) });
    x.words.count = emf_comment.words;
    const metafile_from = params.at + emf_comment.words * word;
    x.windows_metafile = .of(spanOf(metafile_from, metafile_size));
    x.rest = .of(spanOf(metafile_from + metafile_size, params.len - emf_comment.words * word - metafile_size));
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
    set_text_color = 24,
    set_background_color = 25,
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
        .set_map_mode, .set_background_mode, .set_fill_mode, .set_raster_operation, .set_text_color, .set_background_color, .select_object, .select_palette => n == word,
        .create_pen => n == 5 * word,
        .create_palette => n >= 2 * word and @as(u16, @truncate(emfWord(d, 1))) == emf_palette.version and n == 2 * word + @as(u64, emfWord(d, 1) >> emf_palette.half) * word,
        .end => n >= 3 * word and emfWord(d, 1) == emf_palette.end_entries_at and n == 3 * word + @as(u64, emfWord(d, 0)) * word and emfWord(d, d.len / word - 1) == emf.record_head + n,
        .select_clip_region => n >= 2 * word and n == 2 * word + @as(u64, emfWord(d, 0)) and (emfWord(d, 0) == 0 or (n >= 2 * word + emf_region.header and emfWord(d, emf_region.header_size_word) == emf_region.header and emfWord(d, 0) == emf_region.header + @as(u64, emfWord(d, emf_region.count_word)) * emf_region.rectangle)),
        _ => false,
    };
}

fn metafileRecord(b: *Builder, r: *const Cursor, kind: u32, params: Span) Error!lw.sections.MetafileRecord {
    var x = schema.row(.metafile_record, .{ .type = kind, .rest = .of(params), .words = .{ .first = .of(b.tables.word.items.len), .count = 0 } });
    if (kind == emf_comment.kind) {
        try metafileComment(b, r, &x, params);
        return x;
    }
    const d = r.d[params.at - r.base ..][0..params.len];
    if (d.len != 0 and emfWordsFramed(@fromBackingInt(@intCast(kind)), d)) {
        for (0..d.len / word) |k| try b.tables.word.append(gpa, .{ .value = emfWord(d, k) });
        x.words.count = @intCast(d.len / word);
        x.rest = .empty;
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
    for (0..bitmap.words) |k| try b.tables.word.append(gpa, .{ .value = emfWord(d, k) });
    x.words.count = bitmap.words;
    const info_from = params.at + bitmap.words * word;
    x.bitmap_info = .of(spanOf(info_from, info_len));
    x.bits = .of(spanOf(info_from + info_len, bits_len));
    x.rest = .empty;
    return x;
}

fn metafileDecode(b: *Builder, r: *Cursor, section: u32) Error!Head {
    var m = blank(.metafile, section);
    if (try r.int(.le32) != emf.header_type) return error.Fault;
    const header_size = try r.int(.le32);
    if (header_size < emf.fixed_head or header_size % emf.alignment != 0 or header_size > r.d.len) return error.Fault;
    try read(layouts.metafile, r, b, &m);
    m.header_rest = .of(try r.span(header_size - emf.fixed_head));
    const records = b.begin(.metafile_record);
    while (true) {
        const kind = try r.int(.le32);
        const size = try r.int(.le32);
        if (size < emf.record_head or size % emf.alignment != 0) return error.Fault;
        try b.tables.metafile_record.append(gpa, try metafileRecord(b, r, kind, try r.span(size - emf.record_head)));
        if (kind == emf.end_type) break;
    }
    m.rest = .of(r.rest());
    m.records = records.end(b);
    return .{ .table = .metafile, .row = try push(&b.tables.metafile, m) };
}

fn metafileEncode(w: Encoder, row: lw.sections.Metafile, at: u32) error{ OutOfMemory, Invalid }!void {
    try w.int(.le32, emf.header_type);
    try w.int(.le32, emf.fixed_head + row.header_rest.len);
    try w.write(.metafile, layouts.metafile, row, at);
    try w.write(.metafile, &.{rest("header_rest")}, row, at);
    for (try w.slice(.metafile_record, row.records), row.records.first.index()..) |x, i| {
        const rec_at = w.out.at();
        const words = try w.slice(.word, x.words);
        try w.write(.metafile_record, &.{int(.le32, "type")}, x, @intCast(i));
        try w.int(.le32, emf.record_head + word * words.len + x.bitmap_info.len + x.bits.len + x.windows_metafile.len + x.rest.len);
        for (words, x.words.first.index()..) |v, k| try w.element(.word, &.{int(.le32, "value")}, v, k);
        try w.write(.metafile_record, &.{ rest("bitmap_info"), rest("bits"), rest("windows_metafile"), rest("rest") }, x, @intCast(i));
        try w.out.mark(.metafile_record, @intCast(i), rec_at);
    }
    try w.write(.metafile, &.{rest("rest")}, row, at);
}

fn codeDecode(b: *Builder, r: *Cursor, section: u32) Error!Head {
    var k = blank(.code, section);
    k.form = .image;
    try read(layouts.code_head, r, b, &k);
    if (code.addressWidth(k.architecture)) |width| {
        const at = r.at;
        const headed = k;
        const lengths = .{ b.tables.code_region.items.len, b.tables.code_import.items.len, b.tables.code_fixup.items.len, b.tables.text.items.len };
        inline for (.{ regionsDecode, listsDecode }) |decodeBody| {
            if (decodeBody(b, r, &k, width)) |_| {
                return .{ .table = .code, .row = try push(&b.tables.code, k) };
            } else |e| switch (e) {
                error.OutOfMemory => return e,
                error.Fault => {
                    b.tables.code_region.shrinkRetainingCapacity(lengths[0]);
                    b.tables.code_import.shrinkRetainingCapacity(lengths[1]);
                    b.tables.code_fixup.shrinkRetainingCapacity(lengths[2]);
                    b.tables.text.shrinkRetainingCapacity(lengths[3]);
                    k = headed;
                    r.at = at;
                },
            }
        }
    }
    k.rest = .of(r.rest());
    return .{ .table = .code, .row = try push(&b.tables.code, k) };
}

fn codeEncode(w: Encoder, k: lw.sections.Code, at: u32) error{ OutOfMemory, Invalid }!void {
    const start = w.out.at();
    try w.write(.code, layouts.code_head, k, at);
    switch (k.form) {
        .image => return w.write(.code, &.{rest("rest")}, k, at),
        .regions => {},
        .lists => return listsEncode(w, k, at, start),
    }
    const width = code.addressWidth(k.architecture) orelse return error.Invalid;
    const regions = try w.slice(.code_region, k.regions);
    const imports = try w.slice(.code_import, k.imports);
    if (regions.len == 0) return error.Invalid;
    var trailer: u64 = @as(u64, k.table_at) + code.table_head + word * regions.len;
    for (imports) |x| trailer += code.list_head + @as(u64, code.fixup_len) * x.fixups.count;
    for (regions) |x| trailer += code.list_head + @as(u64, code.fixup_len) * x.fixups.count;
    if (trailer > std.math.maxInt(u32)) return error.Invalid;
    try w.write(.code, layouts.code_words, k, at);
    try w.out.appendNTimes(gpa, 0, width);
    try w.int(.le32, trailer);
    try w.out.appendNTimes(gpa, 0, width - word);
    try w.out.appendNTimes(gpa, 0, k.fill);
    for (regions, k.regions.first.index()..) |x, i| {
        if (x.offset != w.out.at() - start) return error.Invalid;
        try w.element(.code_region, layouts.code_region, x, i);
    }
    if (k.table_at != w.out.at() - start) return error.Invalid;
    try w.int(.le32, code.table_mark);
    try w.int(.le32, imports.len);
    try w.int(.le32, regions.len);
    try w.out.appendNTimes(gpa, 0, code.table_zeros);
    for (regions) |x| try w.int(.le32, x.offset);
    for (imports, k.imports.first.index()..) |x, i| {
        const import_at = w.out.at();
        try w.write(.code_import, layouts.code_import, x, @intCast(i));
        try fixupsEncode(w, x.fixups);
        try w.out.mark(.code_import, @intCast(i), import_at);
    }
    for (regions) |x| {
        try w.int(.le32, x.offset);
        try fixupsEncode(w, x.fixups);
    }
    if (trailer != w.out.at() - start) return error.Invalid;
    try w.bytes(code.trailer_tag);
    try w.write(.code, &.{int(.le32, "trailer_unknown_4")}, k, at);
    try w.out.appendNTimes(gpa, 0, 2 * width);
    try w.int(.le32, trailer);
    try w.out.appendNTimes(gpa, 0, width - word);
    try textsEncode(w, k);
}

fn fixupsDecode(b: *Builder, t: *Cursor, fixups: *lw.Run(.code_fixup)) Error!void {
    const n = try t.int(.le32);
    if (n > t.left() / code.fixup_len) return error.Fault;
    fixups.* = .{ .first = .of(b.tables.code_fixup.items.len), .count = n };
    for (0..n) |_| {
        var x = std.mem.zeroes(lw.sections.CodeFixup);
        try read(layouts.code_fixup, t, b, &x);
        try b.tables.code_fixup.append(gpa, x);
    }
}

fn fixupsEncode(w: Encoder, fixups: lw.Run(.code_fixup)) error{ OutOfMemory, Invalid }!void {
    try w.int(.le32, fixups.count);
    for (try w.slice(.code_fixup, fixups), fixups.first.index()..) |x, i| try w.element(.code_fixup, layouts.code_fixup, x, i);
}

fn regionsDecode(b: *Builder, r: *Cursor, k: *lw.sections.Code, width: usize) Error!void {
    const d = r.d;
    try read(layouts.code_words, r, b, k);
    try r.zeros(width);
    const trailer_at = try r.int(.le32);
    try r.zeros(width - word);
    if (k.table_at < r.at or k.table_at > d.len) return error.Fault;
    var t: Cursor = .{ .d = d, .base = r.base, .at = k.table_at };
    if (try t.int(.le32) != code.table_mark) return error.Fault;
    const imports = try t.int(.le32);
    const regions = try t.int(.le32);
    try t.zeros(code.table_zeros);
    if (regions == 0 or regions > t.left() / word or imports > t.left() / code.list_head) return error.Fault;
    const offsets_at = t.at;
    k.form = .regions;
    k.regions = .{ .first = .of(b.tables.code_region.items.len), .count = regions };
    for (0..regions) |i| {
        const start = try t.int(.le32);
        const end = if (i + 1 < regions) std.mem.readInt(u32, d[t.at..][0..word], .little) else k.table_at;
        if (i == 0) {
            if (start < r.at) return error.Fault;
            k.fill = @intCast(start - r.at);
            try r.zeros(k.fill);
        }
        if (start != r.at or end < start or end > k.table_at) return error.Fault;
        try b.tables.code_region.append(gpa, .{ .offset = start, .bytes = .of(try r.span(end - start)), .fixups = .empty });
    }
    std.debug.assert(t.at == offsets_at + regions * word);
    k.imports = .{ .first = .of(b.tables.code_import.items.len), .count = imports };
    for (0..imports) |_| {
        var x = std.mem.zeroes(lw.sections.CodeImport);
        try read(layouts.code_import, &t, b, &x);
        try fixupsDecode(b, &t, &x.fixups);
        try b.tables.code_import.append(gpa, x);
    }
    for (k.regions.of(b.tables.code_region.items)) |*x| {
        if (try t.int(.le32) != x.offset) return error.Fault;
        try fixupsDecode(b, &t, &x.fixups);
    }
    if (t.at != trailer_at) return error.Fault;
    try t.constant(code.trailer_tag);
    k.trailer_unknown_4 = try t.int(.le32);
    try t.zeros(2 * width);
    if (try t.int(.le32) != trailer_at) return error.Fault;
    try t.zeros(width - word);
    try textsDecode(b, &t, k);
    r.at = d.len;
}

fn textsDecode(b: *Builder, t: *Cursor, k: *lw.sections.Code) Error!void {
    const texts = try t.int(.le32);
    if (texts > t.left() / word) return error.Fault;
    k.texts = .{ .first = .of(b.tables.text.items.len), .count = texts };
    for (0..texts) |_| {
        const text = try t.span(try t.int(.le32));
        try t.zeros(code.padding(text.len));
        try b.tables.text.append(gpa, .{ .text = .of(text) });
    }
    if (t.at != t.d.len) return error.Fault;
}

fn textsEncode(w: Encoder, k: lw.sections.Code) error{ OutOfMemory, Invalid }!void {
    const texts = try w.slice(.text, k.texts);
    try w.int(.le32, texts.len);
    for (texts, k.texts.first.index()..) |x, i| {
        const text_at = w.out.at();
        try w.int(.le32, x.text.len);
        try w.span(x.text);
        try w.out.mark(.text, @intCast(i), text_at);
        try w.out.appendNTimes(gpa, 0, code.padding(x.text.len));
    }
}

fn listsDecode(b: *Builder, r: *Cursor, k: *lw.sections.Code, width: usize) Error!void {
    const d = r.d;
    if (k.unknown_12 & code.words_flag != 0) try read(layouts.code_words, r, b, k);
    try r.zeros(width);
    const trailer_at = try r.int(.le32);
    try r.zeros(width - word);
    if (k.table_at <= r.at or k.table_at > trailer_at or trailer_at > d.len) return error.Fault;
    k.form = .lists;
    k.texts.first = .of(b.tables.text.items.len);
    k.regions = .{ .first = .of(b.tables.code_region.items.len), .count = 1 };
    try b.tables.code_region.append(gpa, .{ .offset = @intCast(r.at), .bytes = .of(try r.span(k.table_at - r.at)), .fixups = .empty });
    const entries_at = r.at;
    while (r.at < trailer_at and try r.int(.le32) != code.list_close) _ = try r.int(.le32);
    _ = try r.int(.le32);
    if (r.at > trailer_at) return error.Fault;
    k.entries = .of(spanOf(r.base + @as(u32, @intCast(entries_at)), @intCast(r.at - entries_at)));
    try r.zeros(width);
    const pages_at = r.at;
    for (0..try r.int(.le16)) |_| _ = try r.span(@as(usize, try r.int(.le16)) * half);
    if (r.at > trailer_at) return error.Fault;
    k.pages = .of(spanOf(r.base + @as(u32, @intCast(pages_at)), @intCast(r.at - pages_at)));
    k.fill = @intCast(trailer_at - r.at);
    try r.zeros(k.fill);
    try r.constant(code.trailer_tag);
    k.trailer_unknown_4 = try r.int(.le32);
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

fn listsEncode(w: Encoder, k: lw.sections.Code, at: u32, start: usize) error{ OutOfMemory, Invalid }!void {
    const width = code.addressWidth(k.architecture) orelse return error.Invalid;
    const regions = try w.slice(.code_region, k.regions);
    if (regions.len != 1 or k.trailer_fill % word != 0 or k.counted > code.counted) return error.Invalid;
    if (k.counted == 0 and k.texts.count != 0) return error.Invalid;
    _ = try w.slice(.text, k.texts);
    const trailer: u64 = @as(u64, k.table_at) + k.entries.len + width + k.pages.len + k.fill;
    if (trailer > std.math.maxInt(u32)) return error.Invalid;
    if (k.unknown_12 & code.words_flag != 0) try w.write(.code, layouts.code_words, k, at);
    try w.out.appendNTimes(gpa, 0, width);
    try w.int(.le32, trailer);
    try w.out.appendNTimes(gpa, 0, width - word);
    if (regions[0].offset != w.out.at() - start) return error.Invalid;
    try w.element(.code_region, layouts.code_region, regions[0], k.regions.first.index());
    if (k.table_at != w.out.at() - start) return error.Invalid;
    try w.span(k.entries);
    try w.out.markField(.code, at, .entries, w.out.at() - k.entries.len);
    try w.out.appendNTimes(gpa, 0, width);
    try w.span(k.pages);
    try w.out.markField(.code, at, .pages, w.out.at() - k.pages.len);
    try w.out.appendNTimes(gpa, 0, k.fill);
    if (trailer != w.out.at() - start) return error.Invalid;
    try w.bytes(code.trailer_tag);
    try w.write(.code, &.{int(.le32, "trailer_unknown_4")}, k, at);
    try w.out.appendNTimes(gpa, 0, k.trailer_fill);
    try w.int(.le32, trailer);
    try w.out.appendNTimes(gpa, 0, width - word);
    if (k.counted == code.counted) try textsEncode(w, k);
}

const Encoder = struct {
    out: *BodyWriter,
    tb: *const types.RowSource,

    fn bytes(w: Encoder, s: []const u8) error{OutOfMemory}!void {
        try w.out.appendSlice(gpa, s);
    }
    fn span(w: Encoder, s: anytype) error{OutOfMemory}!void {
        try w.bytes(w.tb.view.bytesOf(s));
    }
    fn int(w: Encoder, comptime i: Int, v: anytype) error{OutOfMemory}!void {
        var buf: [@sizeOf(i.Type())]u8 = undefined;
        std.mem.writeInt(i.Type(), &buf, @truncate(raw(v)), i.endian());
        try w.bytes(&buf);
    }
    fn pascal(w: Encoder, s: anytype) error{ OutOfMemory, Invalid }!void {
        if (s.len > std.math.maxInt(u8)) return error.Invalid;
        try w.out.append(gpa, @intCast(s.len));
        try w.span(s);
    }
    fn counted(w: Encoder, s: anytype) error{OutOfMemory}!void {
        try w.int(.be32, s.len);
        try w.span(s);
    }
    fn slice(w: Encoder, comptime t: Table, run: lw.Run(t)) error{Invalid}![]const lw.Row(t) {
        const all = w.tb.get(t);
        if (@as(u64, run.first.index()) + run.count > all.len) return error.Invalid;
        return run.of(all);
    }
    fn element(w: Encoder, comptime t: Table, comptime layout: Layout, row: lw.Row(t), index: usize) error{ OutOfMemory, Invalid }!void {
        const at = w.out.at();
        try w.write(t, layout, row, @intCast(index));
        try w.out.mark(t, @intCast(index), at);
    }

    /// DRAFT: Writes the fields of `layout` from `row`, and places the field extents of row `index` of `t` when
    /// the table's fields are placed; null `index` places none.
    fn write(w: Encoder, comptime t: Table, comptime layout: Layout, row: anytype, index: u32) error{ OutOfMemory, Invalid }!void {
        var length_at: ?usize = null;
        inline for (layout) |f| {
            const at = w.out.at();
            switch (f.kind) {
                .int => try w.int(f.int, raw(@field(row, f.name))),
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
                .again => try w.int(f.int, raw(@field(row, f.name))),
                .tail_length => {
                    length_at = at;
                    try w.int(f.int, 0);
                },
                .group => {
                    const g = f.group.?.*;
                    const run = @field(row, g.run);
                    const items = try w.slice(g.table, run);
                    switch (g.repeat.counter) {
                        .prefix => |i| {
                            if (items.len % g.repeat.per != 0) return error.Invalid;
                            try w.int(i, items.len / g.repeat.per);
                        },
                        else => {},
                    }
                    for (items, 0..) |e, k| {
                        const start = w.out.at();
                        try w.element(g.table, g.element, e, run.first.index() + k);
                        if (g.repeat.stride != 0) try w.out.appendNTimes(gpa, 0, start + g.repeat.stride - w.out.at());
                    }
                },
            }
            const prefix: ?usize = switch (f.kind) {
                .int, .bytes, .maybe, .rest => 0,
                .pascal => 1,
                .counted => word,
                else => null,
            };
            if (comptime prefix != null and f.extent and schema.of(t).placed_fields) try w.out.markField(t, index, @field(std.meta.FieldEnum(lw.Row(t)), f.name), at + prefix.?);
        }
        if (length_at) |at| std.mem.writeInt(u32, w.out.list.items[at..][0..word], @intCast(w.out.list.items.len - at - word), .big);
    }
};

pub fn encode(tb: *const types.RowSource, table: Table, at: u32, out: *BodyWriter) error{ OutOfMemory, Invalid }!void {
    const w: Encoder = .{ .out = out, .tb = tb };
    inline for (heads) |t| if (table == t) return encodeRow(w, t, try tb.one(t, at), at);
    return error.Invalid;
}

fn encodeRow(w: Encoder, comptime t: Table, row: lw.Row(t), at: u32) error{ OutOfMemory, Invalid }!void {
    switch (t) {
        pre90_c_heap => try pre90CHeapEncode(w, row, at),
        .directory => {
            try w.write(t, layouts.directory, row, at);
            try w.int(.be32, row.entries.count);
            for (try w.slice(.directory_entry, row.entries), row.entries.first.index()..) |x, i| {
                try w.element(.directory_entry, layouts.directory_entry, x, i);
                try w.out.appendNTimes(gpa, 0, code.padding(w.out.at()));
            }
        },
        .text_block => {
            _ = try w.slice(.text, row.texts);
            switch (row.form) {
                .bookmarks => try bookmarksEncode(w, row, at),
                .paths => try pathsEncode(w, row, at),
                inline else => |f| try w.write(t, comptime textLayout(f), row, at),
            }
        },
        .number_block => {
            _ = try w.slice(.word, row.words);
            switch (row.form) {
                .scopes => try scopesEncode(w, row, at),
                inline else => |f| try w.write(t, comptime numberLayout(f), row, at),
            }
        },
        .digest => switch (row.form) {
            inline else => |f| try w.write(t, comptime digestLayout(f), row, at),
        },
        .font_table => {
            try w.write(t, layouts.font_table, row, at);
            for (row.fonts.of(w.tb.get(.font))) |x| if (x.name_offset != 0) try w.pascal(x.name);
            try w.write(t, &.{rest("rest")}, row, at);
        },
        .type_ref => switch (row.form) {
            .index => try w.write(t, &.{int(.be16, "index")}, row, at),
            pre80_prefixed => {
                try w.int(.be16, half + row.rest.len);
                try w.write(t, &.{rest("rest")}, row, at);
            },
            .pool => {
                const pool = row.pool.index() orelse return error.Invalid;
                const pool_at = w.out.at();
                try types.encodePool(&w.tb.view, try w.tb.one(.type_pool, pool), w.out);
                try w.out.mark(.type_pool, pool, pool_at);
            },
        },
        .image => {
            if (row.form == .header) return w.write(t, layouts.image_short, row, at);
            try w.write(t, layouts.image_long, row, at);
            if (row.form == .padded_png) try w.write(t, layouts.image_padded_gap, row, at) else try w.write(t, layouts.image_gap, row, at);
            if (row.form == .raster) {
                try w.write(t, &.{rest("pixels")}, row, at);
            } else {
                const picture_row = row.picture.index() orelse return error.Invalid;
                const pic = try w.tb.one(.picture, picture_row);
                const pic_at = w.out.at();
                try pictureEncode(w, pic, picture_row);
                try w.out.mark(.picture, picture_row, pic_at);
            }
            try w.write(t, &.{rest("rest")}, row, at);
        },
        .picture => {
            try pictureEncode(w, row, at);
            try w.span(row.rest);
        },
        .code => try codeEncode(w, row, at),
        .save_record => {
            try w.write(t, layouts.save_record, row, at);
            switch (row.tail_form) {
                inline else => |f| try w.write(t, comptime saveTailLayout(f), row, at),
            }
        },
        .tag_store => try tagStoreEncode(w, row, at),
        .variant => try variant.encode(.{ .view = &w.tb.view, .variants = w.tb.get(.variant), .pools = w.tb.get(.type_pool), .edits = w.tb.get(.icon_edit), .layers = w.tb.get(.icon_layer) }, at, w.out),
        .metafile => try metafileEncode(w, row, at),
        // zlinter-disable-next-line require_exhaustive_enum_switch - every other declared table is written by its layout
        else => try w.write(t, @field(layouts, @tagName(t)), row, at),
    }
}

const scope_close: Layout = &.{int(.u8, "scope")};
const scope_word: Layout = &.{ int(.u8, "scope"), int(.be32, "word") };

const half_word: Layout = &.{int(.be16, "value")};
