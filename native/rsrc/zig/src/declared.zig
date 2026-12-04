const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const types = @import("types.zig");
const dataspace = @import("dataspace.zig");
const links = @import("links.zig");
const Builder = doc_file.Builder;
const Table = rows.Table;
const Span = rows.Span;
const gpa = doc_file.gpa;
const Out = types.Out;

pub const TextForm = enum(u32) { pascal, counted, path, list, symbols, bookmarks, slots, _ };
pub const NumberForm = enum(u32) { words, counted, halves, little_counted, count, _ };
pub const DigestForm = enum(u32) { plain, versioned, _ };
pub const TypeRefForm = enum(u32) { index, pool, prefixed, _ };
pub const ImageForm = enum(u32) { header, png, padded_png, raster, _ };
pub const PictureForm = enum(u32) { png, mng, _ };
pub const TagStoreForm = enum(u32) { vi, diagram, _ };
pub const Framing = enum(u32) { bare, length, self_length, _ };

pub const word = 4;
pub const half = 2;
pub const slot_len = 256;
pub const digest_len = 16;
pub const icon_side = 32;
pub const byte_bits = 8;
pub const path_magic = "PTH0";
pub const code_tag = "code";
pub const png_signature = "\x89PNG\r\n\x1a\n";
pub const mng_signature = "\x8aMNG\r\n\x1a\n";
pub const emf_signature = " EMF";

pub const save = struct {
    pub const min_len = 96;
};

pub const history_len = 40;
pub const font_head = 8;
pub const font_record = 16;
pub const print_len = 128;
pub const text_record_head = 72;
pub const code_head = 24;

pub const image = struct {
    pub const header_len = 16;
    pub const geometry = 4;
    pub const geometry_len = 6;
    pub const head_at = 10;
    pub const short_head = 6;
    pub const long_head = 12;
    pub const pixel_bytes_at = 22;
    pub const zero26 = 26;
    pub const copy_at = 30;
    pub const zero36 = 36;
    pub const gap_at = 40;
    pub const gap = 6;
    pub const padded_gap = 8;
    pub const png_at = gap_at + gap;
    pub const padded_png_at = gap_at + padded_gap;
};

pub const picture = struct {
    pub const signature_len = 8;
    pub const png_header_len = 13;
    pub const mng_header_len = 28;
    pub const chunk_head = 8;
    pub const crc_len = 4;
    pub const ihdr = rows.fourcc("IHDR");
    pub const mhdr = rows.fourcc("MHDR");
    pub const iend = rows.fourcc("IEND");
    pub const mend = rows.fourcc("MEND");
};

pub const emf = struct {
    pub const header_type = 1;
    pub const end_type = 14;
    pub const fixed_head = 88;
    pub const record_head = 8;
    pub const signature_at = 40;
    pub const alignment = 4;
};

pub const version_8_0: u32 = 0x08000000;
pub const version_8_6: u32 = 0x08600000;
pub const version_15_0: u32 = 0x15000000;
pub const version_mask: u32 = 0xfff00000;

pub fn tagOf(comptime s: *const [4:0]u8) u32 {
    return rows.fourcc(s);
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
    fn u8_(r: *R) Fault!u8 {
        try r.need(1);
        r.at += 1;
        return r.d[r.at - 1];
    }
    fn be16(r: *R) Fault!u16 {
        try r.need(half);
        r.at += half;
        return std.mem.readInt(u16, r.d[r.at - half ..][0..half], .big);
    }
    fn le16(r: *R) Fault!u16 {
        try r.need(half);
        r.at += half;
        return std.mem.readInt(u16, r.d[r.at - half ..][0..half], .little);
    }
    fn be32(r: *R) Fault!u32 {
        try r.need(word);
        r.at += word;
        return std.mem.readInt(u32, r.d[r.at - word ..][0..word], .big);
    }
    fn le32(r: *R) Fault!u32 {
        try r.need(word);
        r.at += word;
        return std.mem.readInt(u32, r.d[r.at - word ..][0..word], .little);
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
    fn constant(r: *R, bytes: []const u8) Fault!void {
        try r.need(bytes.len);
        if (!std.mem.eql(u8, r.d[r.at..][0..bytes.len], bytes)) return error.Fault;
        r.at += bytes.len;
    }
    fn zeros(r: *R, n: usize) Fault!void {
        try r.need(n);
        if (std.mem.indexOfNone(u8, r.d[r.at..][0..n], &.{0}) != null) return error.Fault;
        r.at += n;
    }
    fn pascal(r: *R) Fault!Span {
        const n = try r.u8_();
        return r.span(n);
    }
    fn counted(r: *R) Fault!Span {
        const n = try r.be32();
        return r.span(n);
    }
    fn end(r: *R) Fault!void {
        if (r.at != r.d.len) return error.Fault;
    }
};

fn text(b: *Builder, s: Span) error{OutOfMemory}!void {
    try b.text.append(gpa, .{ .text = s });
}

fn wordRow(b: *Builder, v: u32) error{OutOfMemory}!void {
    try b.word.append(gpa, .{ .value = v });
}

pub const Head = struct { table: Table, row: u32 };

pub const Context = struct { version: ?u32, steps: *u64 };

fn push(list: anytype, value: anytype) error{OutOfMemory}!u32 {
    const at: u32 = @intCast(list.items.len);
    try list.append(gpa, value);
    return at;
}

pub fn decode(b: *Builder, tag: u32, data: []const u8, base: u32, section: u32, ctx: Context) Error!?Head {
    var r: R = .{ .d = data, .base = base };
    switch (tag) {
        tagOf("TITL") => {
            const t = try r.pascal();
            return .{ .table = .text_block, .row = try textBlock(b, section, .pascal, 0, t, 0, 0, 0, r.rest()) };
        },
        tagOf("STRG"), tagOf("HLPT") => {
            const t = try r.counted();
            var slack: u32 = 0;
            while (r.at + slack < data.len and data[r.at + slack] == 0) slack += 1;
            r.at += slack;
            return .{ .table = .text_block, .row = try textBlock(b, section, .counted, 0, t, 0, 0, slack, r.rest()) };
        },
        tagOf("HLPP"), tagOf("DLLP") => {
            try r.constant(path_magic);
            const len = try r.be32();
            if (len != data.len - r.at) return error.Fault;
            const kind = try r.be16();
            const n = try r.be16();
            const first = b.text.items.len;
            for (0..n) |_| try text(b, try r.pascal());
            return .{ .table = .text_block, .row = try textBlock(b, section, .path, kind, .empty, first, n, 0, r.rest()) };
        },
        tagOf("LIBN"), tagOf("CPST"), tagOf("CPSP") => {
            const n = try r.be32();
            if (n > data.len) return error.Fault;
            const first = b.text.items.len;
            for (0..n) |_| try text(b, try r.pascal());
            return .{ .table = .text_block, .row = try textBlock(b, section, .list, 0, .empty, first, n, 0, r.rest()) };
        },
        tagOf("CCST") => {
            const n = try r.be32();
            if (n > data.len) return error.Fault;
            const first = b.text.items.len;
            for (0..2 * @as(usize, n)) |_| try text(b, try r.counted());
            return .{ .table = .text_block, .row = try textBlock(b, section, .symbols, 0, .empty, first, 2 * n, 0, r.rest()) };
        },
        tagOf("BKMK") => {
            const first = b.text.items.len;
            const words_first = b.word.items.len;
            const a = try r.be32();
            if (a > data.len) return error.Fault;
            for (0..a) |_| {
                try wordRow(b, try r.be32());
                try wordRow(b, try r.be32());
                try text(b, try r.counted());
            }
            const n = try r.be32();
            if (n > data.len) return error.Fault;
            for (0..n) |_| {
                try wordRow(b, try r.be32());
                try text(b, try r.counted());
            }
            const at = try textBlock(b, section, .bookmarks, a, .empty, first, a + n, 0, r.rest());
            b.text_block.items[at].words_first = @intCast(words_first);
            b.text_block.items[at].words_count = @intCast(b.word.items.len - words_first);
            return .{ .table = .text_block, .row = at };
        },
        tagOf("VINS") => {
            const n = try r.be32();
            if (n > data.len / slot_len) return error.Fault;
            const first = b.text.items.len;
            for (0..n) |_| {
                const start = r.at;
                try text(b, try r.pascal());
                try r.zeros(start + slot_len - r.at);
            }
            return .{ .table = .text_block, .row = try textBlock(b, section, .slots, 0, .empty, first, n, 0, r.rest()) };
        },
        tagOf("MUID"), tagOf("CNST"), tagOf("LPIN"), tagOf("IPSR"), tagOf("FPSE"), tagOf("BDSE"), tagOf("DLDR"), tagOf("VPDP") => return numbers(b, &r, section, .words, data.len / word),
        tagOf("COUT") => return numbers(b, &r, section, .words, 2),
        tagOf("NUID"), tagOf("SUID"), tagOf("BNID"), tagOf("FPEx"), tagOf("BDEx") => return numbers(b, &r, section, .counted, 0),
        tagOf("PICC") => return numbers(b, &r, section, .halves, 0),
        tagOf("CPMp") => return numbers(b, &r, section, .little_counted, 0),
        tagOf("GCDI"), tagOf("BFAL") => return numbers(b, &r, section, .count, 0),
        tagOf("RTSG"), tagOf("OBSG"), tagOf("CCSG"), tagOf("BDPW"), tagOf("SCSR") => {
            var form: DigestForm = .plain;
            var v: u32 = 0;
            if (tag == tagOf("SCSR")) {
                form = .versioned;
                v = try r.le32();
            }
            const left = data.len - r.at;
            if (left == 0 or left % digest_len != 0) return error.Fault;
            return .{ .table = .digest, .row = try push(&b.digest, rows.Digest{ .section = section, .form = @backingInt(form), .version = v, .digests = r.rest() }) };
        },
        tagOf("vers") => {
            const v = try r.be32();
            const region = try r.be16();
            const vt = try r.pascal();
            const it = try r.pascal();
            return .{ .table = .version, .row = try push(&b.version, rows.Version{ .section = section, .version = v, .region = region, .reserved = 0, .version_text = vt, .info_text = it, .rest = r.rest() }) };
        },
        tagOf("LVSR") => {
            if (data.len < save.min_len) return error.Fault;
            var s: rows.SaveRecord = undefined;
            s.section = section;
            s.version = try r.be32();
            s.status_flags = try r.be32();
            s.option_flags = try r.be32();
            s.flags12 = try r.be32();
            s.unknown16 = try r.be16();
            s.window_flags = try r.be16();
            s.hidden_buttons = try r.be16();
            s.front_panel_flags = try r.be16();
            s.state_flags = try r.be32();
            s.unknown28 = try r.be32();
            s.priority = try r.be16();
            s.vi_type = try r.be16();
            s.execution_system = @bitCast(try r.be32());
            s.unknown40 = try r.span(12);
            s.unknown52 = try r.span(16);
            s.front_panel_grid = try r.be32();
            s.block_diagram_grid = try r.be32();
            s.unknown76 = try r.be16();
            s.control_style = try r.be16();
            s.unknown80 = try r.span(16);
            s.tail = r.rest();
            return .{ .table = .save_record, .row = try push(&b.save_record, s) };
        },
        tagOf("HIST") => {
            if (data.len != history_len) return error.Fault;
            var h: rows.History = undefined;
            h.section = section;
            h.format_version = try r.be32();
            h.flags = try r.be32();
            h.revision = try r.be32();
            h.reserved12 = try r.be32();
            h.unknown16 = try r.span(word);
            h.top = @bitCast(try r.be16());
            h.left = @bitCast(try r.be16());
            h.bottom = @bitCast(try r.be16());
            h.right = @bitCast(try r.be16());
            h.reserved28 = try r.be32();
            h.reserved32 = try r.be32();
            h.unknown36 = try r.span(word);
            return .{ .table = .history, .row = try push(&b.history, h) };
        },
        tagOf("FTAB") => {
            const version = try r.be16();
            const platform = try r.be16();
            const slots = try r.be16();
            const n = try r.be16();
            const fonts_first: u32 = @intCast(b.font.items.len);
            for (0..n) |_| {
                var f: rows.Font = undefined;
                f.name_offset = try r.be32();
                f.size = try r.be16();
                f.flags = try r.u8_();
                f.style = try r.u8_();
                f.weight = try r.be16();
                f.resolved_size = try r.be16();
                f.metric_a = try r.be16();
                f.metric_b = try r.be16();
                f.name = .empty;
                try b.font.append(gpa, f);
            }
            for (b.font.items[fonts_first..]) |*f| {
                if (f.name_offset == 0) continue;
                if (f.name_offset != r.at) return error.Fault;
                f.name = try r.pascal();
            }
            return .{ .table = .font_table, .row = try push(&b.font_table, rows.FontTable{ .section = section, .version = version, .platform = platform, .predefined_slots = slots, .reserved = 0, .fonts_first = fonts_first, .fonts_count = n, .rest = r.rest() }) };
        },
        tagOf("CONP"), tagOf("CPC2"), tagOf("CPD2"), tagOf("FPTD") => {
            var t: rows.TypeRef = .{ .section = section, .form = @backingInt(TypeRefForm.index), .index = 0, .pool = rows.none, .rest = .empty };
            if (data.len == half) {
                t.index = try r.be16();
            } else if (data.len >= half and std.mem.readInt(u16, data[0..half], .big) == data.len) {
                t.form = @backingInt(TypeRefForm.prefixed);
                _ = try r.be16();
                t.rest = r.rest();
            } else {
                if (tag == tagOf("CPD2")) return error.Fault;
                const v = ctx.version orelse return error.Fault;
                const grammar: types.Grammar = if (v & version_mask >= version_8_6) .pool else .@"inline";
                t.form = @backingInt(TypeRefForm.pool);
                t.pool = types.decodePoolIn(b, data, base, section, grammar) catch |e| switch (e) {
                    error.OutOfMemory => return error.OutOfMemory,
                    error.Fault => return error.Fault,
                };
            }
            return .{ .table = .type_ref, .row = try push(&b.type_ref, t) };
        },
        tagOf("icl8"), tagOf("icl4"), tagOf("ICON") => {
            const bits: u32 = switch (tag) {
                tagOf("icl8") => 8,
                tagOf("icl4") => 4,
                else => 1,
            };
            if (data.len != icon_side * icon_side * bits / byte_bits) return error.Fault;
            return .{ .table = .icon, .row = try push(&b.icon, rows.Icon{ .section = section, .bits = bits, .pixels = r.rest() }) };
        },
        tagOf("DSIM") => return imageDecode(b, &r, section),
        tagOf("MNGI") => {
            const p = try pictureDecode(b, &r, section);
            b.picture.items[p].rest = r.rest();
            return .{ .table = .picture, .row = p };
        },
        tagOf("VICD") => {
            var c: rows.Code = undefined;
            c.section = section;
            c.code_start = try r.le32();
            c.architecture = try r.be32();
            c.code_size = try r.le32();
            c.layout_word = try r.le32();
            c.flags = try r.le32();
            try r.constant(code_tag);
            c.image = r.rest();
            return .{ .table = .code, .row = try push(&b.code, c) };
        },
        tagOf("VITS"), tagOf("BDTS") => return tagStore(b, &r, section, tag == tagOf("BDTS"), ctx),
        tagOf("PRT ") => {
            if (data.len < print_len or (data.len - print_len) % word != 0) return error.Fault;
            var p: rows.Print = undefined;
            p.section = section;
            p.zero0 = try r.le32();
            p.one4 = try r.le32();
            p.unknown8 = try r.span(8);
            p.zero16 = try r.le32();
            p.printable_height_pixels = try r.le16();
            p.printable_width_pixels = try r.le16();
            p.zero24 = try r.le32();
            p.printable_height_points = try r.le16();
            p.printable_width_points = try r.le16();
            p.pixels_per_point = try r.le32();
            p.unknown36 = try r.span(4);
            p.unknown40 = try r.span(8);
            p.unknown48 = try r.span(28);
            p.unknown76 = try r.span(16);
            p.margin_top = try r.le32();
            p.margin_left = try r.le32();
            p.margin_bottom = try r.le32();
            p.margin_right = try r.le32();
            p.unknown108 = try r.span(4);
            p.printable_height_points_again = try r.le16();
            p.printable_width_points_again = try r.le16();
            p.half116 = try r.le32();
            p.unknown120 = try r.span(8);
            p.extra_first = @intCast(b.word.items.len);
            while (r.at < data.len) try wordRow(b, try r.be32());
            p.extra_count = @as(u32, @intCast(b.word.items.len)) - p.extra_first;
            return .{ .table = .print, .row = try push(&b.print, p) };
        },
        tagOf("WEMF") => return metafileDecode(b, &r, section),
        tagOf("TRec") => {
            if (data.len < text_record_head) return error.Fault;
            var t: rows.TextRecord = undefined;
            t.section = section;
            t.unknown0 = try r.span(8);
            t.zero8 = try r.be32();
            t.top = @bitCast(try r.be16());
            t.left = @bitCast(try r.be16());
            t.bottom = @bitCast(try r.be16());
            t.right = @bitCast(try r.be16());
            t.unknown20 = try r.span(16);
            t.zero36 = try r.be32();
            t.background = try r.be32();
            t.unknown44 = try r.span(28);
            t.runs_first = @intCast(b.text.items.len);
            while (r.at < data.len) try text(b, try r.counted());
            t.runs_count = @as(u32, @intCast(b.text.items.len)) - t.runs_first;
            return .{ .table = .text_record, .row = try push(&b.text_record, t) };
        },
        else => return null,
    }
}

fn textBlock(b: *Builder, section: u32, form: TextForm, value: u32, t: Span, first: usize, count: usize, slack: u32, rest: Span) error{OutOfMemory}!u32 {
    return push(&b.text_block, rows.TextBlock{ .section = section, .form = @backingInt(form), .value = value, .text = t, .texts_first = @intCast(first), .texts_count = @intCast(count), .words_first = @intCast(b.word.items.len), .words_count = 0, .slack = slack, .rest = rest });
}

fn numbers(b: *Builder, r: *R, section: u32, form: NumberForm, fixed: usize) Error!?Head {
    var n: rows.NumberBlock = .{ .section = section, .form = @backingInt(form), .value = 0, .words_first = @intCast(b.word.items.len), .words_count = 0, .rest = .empty };
    switch (form) {
        .words => for (0..fixed) |_| try wordRow(b, try r.be32()),
        .counted => {
            const count = try r.be32();
            if (count > r.d.len / word) return error.Fault;
            for (0..count) |_| try wordRow(b, try r.be32());
        },
        .halves => {
            if (r.d.len % half != 0) return error.Fault;
            while (r.at < r.d.len) try wordRow(b, try r.be16());
        },
        .little_counted => {
            const count = try r.le16();
            for (0..count) |_| try wordRow(b, try r.le16());
        },
        .count => n.value = try r.be32(),
        _ => return error.Fault,
    }
    n.words_count = @as(u32, @intCast(b.word.items.len)) - n.words_first;
    n.rest = r.rest();
    return .{ .table = .number_block, .row = try push(&b.number_block, n) };
}

fn imageDecode(b: *Builder, r: *R, section: u32) Error!?Head {
    const d = r.d;
    var m: rows.Image = .{ .section = section, .form = 0, .width = 0, .height = 0, .depth = 0, .reserved = 0, .pixel_bytes = 0, .picture = rows.none, .head = .empty, .gap = .empty, .pixels = .empty, .trailer = .empty };
    try r.zeros(word);
    m.width = try r.be16();
    m.height = try r.be16();
    m.depth = try r.be16();
    if (d.len == image.header_len) {
        m.form = @backingInt(ImageForm.header);
        m.head = try r.span(image.short_head);
        return .{ .table = .image, .row = try push(&b.image, m) };
    }
    m.head = try r.span(image.long_head);
    m.pixel_bytes = @bitCast(try r.be32());
    try r.zeros(word);
    if (try r.be16() != m.width or try r.be16() != m.height or try r.be16() != m.depth) return error.Fault;
    try r.zeros(word);
    const png_here = d.len >= image.png_at + png_signature.len and std.mem.eql(u8, d[image.png_at..][0..png_signature.len], png_signature);
    const png_padded = d.len >= image.padded_png_at + png_signature.len and std.mem.eql(u8, d[image.padded_png_at..][0..png_signature.len], png_signature);
    if (png_here or png_padded) {
        m.form = @backingInt(if (png_here) ImageForm.png else ImageForm.padded_png);
        m.gap = try r.span(if (png_here) image.gap else image.padded_gap);
        m.picture = try pictureDecode(b, r, section);
    } else {
        m.form = @backingInt(ImageForm.raster);
        m.gap = try r.span(image.gap);
        const size = @as(u64, m.width) * m.height * m.depth / byte_bits;
        if (m.pixel_bytes < 0 or @as(u64, @intCast(m.pixel_bytes)) != size) return error.Fault;
        m.pixels = try r.span(@intCast(size));
    }
    m.trailer = r.rest();
    return .{ .table = .image, .row = try push(&b.image, m) };
}

fn crcOf(parts: []const []const u8) u32 {
    var c = std.hash.Crc32.init();
    for (parts) |p| c.update(p);
    return c.final();
}

fn pictureDecode(b: *Builder, r: *R, section: u32) Error!u32 {
    var p: rows.Picture = std.mem.zeroes(rows.Picture);
    p.section = section;
    try r.need(picture.signature_len);
    const head_at = r.at + picture.signature_len + word;
    if (std.mem.eql(u8, r.d[r.at..][0..picture.signature_len], png_signature)) {
        r.at += picture.signature_len;
        if (try r.be32() != picture.png_header_len) return error.Fault;
        try r.constant("IHDR");
        p.form = @backingInt(PictureForm.png);
        p.width = try r.be32();
        p.height = try r.be32();
        p.bit_depth = try r.u8_();
        p.colour_type = try r.u8_();
        p.compression = try r.u8_();
        p.filter = try r.u8_();
        p.interlace = try r.u8_();
    } else if (std.mem.eql(u8, r.d[r.at..][0..picture.signature_len], mng_signature)) {
        r.at += picture.signature_len;
        if (try r.be32() != picture.mng_header_len) return error.Fault;
        try r.constant("MHDR");
        p.form = @backingInt(PictureForm.mng);
        p.width = try r.be32();
        p.height = try r.be32();
        p.ticks_per_second = try r.be32();
        p.layer_count = try r.be32();
        p.frame_count = try r.be32();
        p.play_time = try r.be32();
        p.simplicity_profile = try r.be32();
    } else return error.Fault;
    if (try r.be32() != crcOf(&.{r.d[head_at .. r.at - word]})) return error.Fault;
    const last = if (p.form == @backingInt(PictureForm.png)) picture.iend else picture.mend;
    p.chunks_first = @intCast(b.picture_chunk.items.len);
    while (true) {
        const len = try r.be32();
        const type_at = r.at;
        const kind = try r.be32();
        const data = try r.span(len);
        if (try r.be32() != crcOf(&.{r.d[type_at .. r.at - word]})) return error.Fault;
        try b.picture_chunk.append(gpa, .{ .type = kind, .data = data });
        if (kind == last) break;
    }
    p.chunks_count = @as(u32, @intCast(b.picture_chunk.items.len)) - p.chunks_first;
    return push(&b.picture, p);
}

fn tagStore(b: *Builder, r: *R, section: u32, diagram: bool, ctx: Context) Error!?Head {
    const v = ctx.version orelse return error.Fault;
    const framing: Framing = if (v & version_mask >= version_15_0) .length else if (v & version_mask >= version_8_0) .bare else .self_length;
    var s: rows.TagStore = .{ .section = section, .form = @backingInt(if (diagram) TagStoreForm.diagram else TagStoreForm.vi), .framing = @backingInt(framing), .objects_first = @intCast(b.word.items.len), .objects_count = 0, .entries_first = @intCast(b.tag_entry.items.len), .entries_count = 0, .rest = .empty };
    const n = try r.be32();
    if (n > r.d.len) return error.Fault;
    for (0..n) |_| {
        var tags: u32 = 1;
        if (diagram) {
            try wordRow(b, try r.be32());
            tags = try r.be32();
            if (tags > r.d.len) return error.Fault;
            try wordRow(b, tags);
        }
        for (0..tags) |_| {
            const name = try r.counted();
            const value: Span = switch (framing) {
                .length => try r.counted(),
                .self_length => blk: {
                    const len = try r.be32();
                    if (len < word) return error.Fault;
                    break :blk try r.span(len - word);
                },
                else => blk: {
                    const end = (try dataspace.flattenedEnd(b, r.d, r.base, v, r.at, ctx.steps)) orelse return error.Fault;
                    break :blk try r.span(end - r.at);
                },
            };
            try b.tag_entry.append(gpa, .{ .name = name, .value = value });
        }
    }
    s.objects_count = @as(u32, @intCast(b.word.items.len)) - s.objects_first;
    s.entries_count = @as(u32, @intCast(b.tag_entry.items.len)) - s.entries_first;
    s.rest = r.rest();
    return .{ .table = .tag_store, .row = try push(&b.tag_store, s) };
}

fn metafileDecode(b: *Builder, r: *R, section: u32) Error!?Head {
    var m: rows.Metafile = undefined;
    m.section = section;
    if (try r.le32() != emf.header_type) return error.Fault;
    const header_size = try r.le32();
    if (header_size < emf.fixed_head or header_size % emf.alignment != 0 or header_size > r.d.len) return error.Fault;
    m.bounds_left = @bitCast(try r.le32());
    m.bounds_top = @bitCast(try r.le32());
    m.bounds_right = @bitCast(try r.le32());
    m.bounds_bottom = @bitCast(try r.le32());
    m.frame_left = @bitCast(try r.le32());
    m.frame_top = @bitCast(try r.le32());
    m.frame_right = @bitCast(try r.le32());
    m.frame_bottom = @bitCast(try r.le32());
    try r.constant(emf_signature);
    m.version = try r.le32();
    m.file_bytes = try r.le32();
    m.record_count = try r.le32();
    m.handle_count = try r.le16();
    if (try r.le16() != 0) return error.Fault;
    m.reserved = 0;
    m.description_length = try r.le32();
    m.description_offset = try r.le32();
    m.palette_entries = try r.le32();
    m.device_width = try r.le32();
    m.device_height = try r.le32();
    m.device_width_mm = try r.le32();
    m.device_height_mm = try r.le32();
    m.header_rest = try r.span(header_size - emf.fixed_head);
    m.records_first = @intCast(b.metafile_record.items.len);
    while (true) {
        const kind = try r.le32();
        const size = try r.le32();
        if (size < emf.record_head or size % emf.alignment != 0) return error.Fault;
        try b.metafile_record.append(gpa, .{ .type = kind, .parameters = try r.span(size - emf.record_head) });
        if (kind == emf.end_type) break;
    }
    m.rest = r.rest();
    m.records_count = @as(u32, @intCast(b.metafile_record.items.len)) - m.records_first;
    return .{ .table = .metafile, .row = try push(&b.metafile, m) };
}

pub const View = struct {
    t: *const types.View,
    pools: []const rows.TypePool,
    text_block: []const rows.TextBlock,
    number_block: []const rows.NumberBlock,
    digest: []const rows.Digest,
    version: []const rows.Version,
    save_record: []const rows.SaveRecord,
    history: []const rows.History,
    font_table: []const rows.FontTable,
    font: []const rows.Font,
    type_ref: []const rows.TypeRef,
    icon: []const rows.Icon,
    image: []const rows.Image,
    picture: []const rows.Picture,
    picture_chunk: []const rows.PictureChunk,
    code: []const rows.Code,
    tag_store: []const rows.TagStore,
    tag_entry: []const rows.TagEntry,
    print: []const rows.Print,
    metafile: []const rows.Metafile,
    metafile_record: []const rows.MetafileRecord,
    text_record: []const rows.TextRecord,
};

fn raw(v: anytype) u64 {
    const x: i128 = v;
    return @truncate(@as(u128, @bitCast(x)));
}

const W = struct {
    out: *Out,
    v: *const View,

    fn fields(w: W, table: Table, row: u32) FW {
        return .{ .w = w, .table = table, .row = row };
    }

    fn bytes(w: W, s: []const u8) error{OutOfMemory}!void {
        try w.out.appendSlice(gpa, s);
    }
    fn span(w: W, s: Span) error{OutOfMemory}!void {
        try w.bytes(w.v.t.bytesOf(s));
    }
    fn int(w: W, comptime T: type, v: anytype, endian: std.builtin.Endian) error{OutOfMemory}!void {
        var buf: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &buf, @truncate(v), endian);
        try w.bytes(&buf);
    }
    fn be16(w: W, v: anytype) error{OutOfMemory}!void {
        try w.int(u16, raw(v), .big);
    }
    fn be32(w: W, v: anytype) error{OutOfMemory}!void {
        try w.int(u32, raw(v), .big);
    }
    fn le16(w: W, v: anytype) error{OutOfMemory}!void {
        try w.int(u16, raw(v), .little);
    }
    fn le32(w: W, v: anytype) error{OutOfMemory}!void {
        try w.int(u32, raw(v), .little);
    }
    fn pascal(w: W, s: Span) error{ OutOfMemory, Invalid }!void {
        if (s.len > std.math.maxInt(u8)) return error.Invalid;
        try w.out.append(gpa, @intCast(s.len));
        try w.span(s);
    }
    fn counted(w: W, s: Span) error{OutOfMemory}!void {
        try w.be32(s.len);
        try w.span(s);
    }
    fn pascalRow(w: W, x: rows.Text, row: usize) error{ OutOfMemory, Invalid }!void {
        const at = w.out.at();
        try w.pascal(x.text);
        try w.out.mark(.text, @intCast(row), at);
    }
    fn countedRow(w: W, x: rows.Text, row: usize) error{OutOfMemory}!void {
        const at = w.out.at();
        try w.counted(x.text);
        try w.out.mark(.text, @intCast(row), at);
    }
    fn wordRow(w: W, comptime T: type, value: u32, row: usize, endian: std.builtin.Endian) error{OutOfMemory}!void {
        const at = w.out.at();
        try w.int(T, value, endian);
        try w.out.mark(.word, @intCast(row), at);
    }
    fn texts(w: W, first: u32, count: u32) error{Invalid}![]const rows.Text {
        if (@as(u64, first) + count > w.v.t.texts.len) return error.Invalid;
        return w.v.t.texts[first..][0..count];
    }
    fn words(w: W, first: u32, count: u32) error{Invalid}![]const rows.Word {
        if (@as(u64, first) + count > w.v.t.words.len) return error.Invalid;
        return w.v.t.words[first..][0..count];
    }
};

const FW = struct {
    w: W,
    table: Table,
    row: u32,

    fn mark(f: FW, comptime name: []const u8, start: usize) error{OutOfMemory}!void {
        try f.w.out.markField(f.table, f.row, name, start);
    }
    fn be16(f: FW, comptime name: []const u8, v: anytype) error{OutOfMemory}!void {
        const at = f.w.out.at();
        try f.w.be16(v);
        try f.mark(name, at);
    }
    fn be32(f: FW, comptime name: []const u8, v: anytype) error{OutOfMemory}!void {
        const at = f.w.out.at();
        try f.w.be32(v);
        try f.mark(name, at);
    }
    fn le16(f: FW, comptime name: []const u8, v: anytype) error{OutOfMemory}!void {
        const at = f.w.out.at();
        try f.w.le16(v);
        try f.mark(name, at);
    }
    fn le32(f: FW, comptime name: []const u8, v: anytype) error{OutOfMemory}!void {
        const at = f.w.out.at();
        try f.w.le32(v);
        try f.mark(name, at);
    }
    fn byte(f: FW, comptime name: []const u8, v: u8) error{OutOfMemory}!void {
        const at = f.w.out.at();
        try f.w.out.append(gpa, v);
        try f.mark(name, at);
    }
    fn span(f: FW, comptime name: []const u8, s: Span) error{OutOfMemory}!void {
        const at = f.w.out.at();
        try f.w.span(s);
        try f.mark(name, at);
    }
    fn pascal(f: FW, comptime name: []const u8, s: Span) error{ OutOfMemory, Invalid }!void {
        const at = f.w.out.at();
        try f.w.pascal(s);
        try f.mark(name, at);
    }
    fn counted(f: FW, comptime name: []const u8, s: Span) error{OutOfMemory}!void {
        const at = f.w.out.at();
        try f.w.counted(s);
        try f.mark(name, at);
    }
};

pub fn heads() []const Table {
    return &.{ .text_block, .number_block, .digest, .version, .save_record, .history, .font_table, .type_ref, .icon, .image, .picture, .code, .tag_store, .print, .metafile, .text_record };
}

pub fn encode(v: *const View, table: Table, at: u32, out: *Out) error{ OutOfMemory, Invalid }!void {
    const w: W = .{ .out = out, .v = v };
    switch (table) {
        .text_block => {
            if (at >= v.text_block.len) return error.Invalid;
            const t = v.text_block[at];
            const fw = w.fields(.text_block, at);
            const ts = try w.texts(t.texts_first, t.texts_count);
            switch (@as(TextForm, @fromBackingInt(t.form))) {
                .pascal => try fw.pascal("text", t.text),
                .counted => {
                    try fw.counted("text", t.text);
                    try out.appendNTimes(gpa, 0, t.slack);
                },
                .path => {
                    try w.bytes(path_magic);
                    const len_at = out.list.items.len;
                    try w.be32(0);
                    try fw.be16("value", t.value);
                    try w.be16(t.texts_count);
                    for (ts, 0..) |x, i| try w.pascalRow(x, t.texts_first + i);
                    try fw.span("rest", t.rest);
                    std.mem.writeInt(u32, out.list.items[len_at..][0..word], @intCast(out.list.items.len - len_at - word), .big);
                    return;
                },
                .list => {
                    try w.be32(t.texts_count);
                    for (ts, 0..) |x, i| try w.pascalRow(x, t.texts_first + i);
                },
                .symbols => {
                    if (t.texts_count % 2 != 0) return error.Invalid;
                    try w.be32(t.texts_count / 2);
                    for (ts, 0..) |x, i| try w.countedRow(x, t.texts_first + i);
                },
                .bookmarks => {
                    if (t.value > t.texts_count) return error.Invalid;
                    const ws = try w.words(t.words_first, t.words_count);
                    const b_count = t.texts_count - t.value;
                    if (ws.len != 2 * @as(usize, t.value) + b_count) return error.Invalid;
                    try fw.be32("value", t.value);
                    for (0..t.value) |i| {
                        try w.wordRow(u32, ws[2 * i].value, t.words_first + 2 * i, .big);
                        try w.wordRow(u32, ws[2 * i + 1].value, t.words_first + 2 * i + 1, .big);
                        try w.countedRow(ts[i], t.texts_first + i);
                    }
                    try w.be32(b_count);
                    for (0..b_count) |i| {
                        try w.wordRow(u32, ws[2 * t.value + i].value, t.words_first + 2 * t.value + i, .big);
                        try w.countedRow(ts[t.value + i], t.texts_first + t.value + i);
                    }
                },
                .slots => {
                    try w.be32(t.texts_count);
                    for (ts, 0..) |x, i| {
                        if (x.text.len >= slot_len) return error.Invalid;
                        try w.pascalRow(x, t.texts_first + i);
                        try out.appendNTimes(gpa, 0, slot_len - 1 - x.text.len);
                    }
                },
                _ => return error.Invalid,
            }
            try fw.span("rest", t.rest);
        },
        .number_block => {
            if (at >= v.number_block.len) return error.Invalid;
            const n = v.number_block[at];
            const fw = w.fields(.number_block, at);
            const ws = try w.words(n.words_first, n.words_count);
            switch (@as(NumberForm, @fromBackingInt(n.form))) {
                .words => for (ws, 0..) |x, i| try w.wordRow(u32, x.value, n.words_first + i, .big),
                .counted => {
                    try w.be32(n.words_count);
                    for (ws, 0..) |x, i| try w.wordRow(u32, x.value, n.words_first + i, .big);
                },
                .halves => for (ws, 0..) |x, i| try w.wordRow(u16, x.value, n.words_first + i, .big),
                .little_counted => {
                    try w.le16(n.words_count);
                    for (ws, 0..) |x, i| try w.wordRow(u16, x.value, n.words_first + i, .little);
                },
                .count => try fw.be32("value", n.value),
                _ => return error.Invalid,
            }
            try fw.span("rest", n.rest);
        },
        .digest => {
            if (at >= v.digest.len) return error.Invalid;
            const d = v.digest[at];
            const fw = w.fields(.digest, at);
            if (d.form == @backingInt(DigestForm.versioned)) try fw.le32("version", d.version);
            try fw.span("digests", d.digests);
        },
        .version => {
            if (at >= v.version.len) return error.Invalid;
            const x = v.version[at];
            const fw = w.fields(.version, at);
            try fw.be32("version", x.version);
            try fw.be16("region", x.region);
            try fw.pascal("version_text", x.version_text);
            try fw.pascal("info_text", x.info_text);
            try fw.span("rest", x.rest);
        },
        .save_record => {
            if (at >= v.save_record.len) return error.Invalid;
            const s = v.save_record[at];
            const fw = w.fields(.save_record, at);
            try fw.be32("version", s.version);
            try fw.be32("status_flags", s.status_flags);
            try fw.be32("option_flags", s.option_flags);
            try fw.be32("flags12", s.flags12);
            try fw.be16("unknown16", s.unknown16);
            try fw.be16("window_flags", s.window_flags);
            try fw.be16("hidden_buttons", s.hidden_buttons);
            try fw.be16("front_panel_flags", s.front_panel_flags);
            try fw.be32("state_flags", s.state_flags);
            try fw.be32("unknown28", s.unknown28);
            try fw.be16("priority", s.priority);
            try fw.be16("vi_type", s.vi_type);
            try fw.be32("execution_system", s.execution_system);
            try fw.span("unknown40", s.unknown40);
            try fw.span("unknown52", s.unknown52);
            try fw.be32("front_panel_grid", s.front_panel_grid);
            try fw.be32("block_diagram_grid", s.block_diagram_grid);
            try fw.be16("unknown76", s.unknown76);
            try fw.be16("control_style", s.control_style);
            try fw.span("unknown80", s.unknown80);
            try fw.span("tail", s.tail);
        },
        .history => {
            if (at >= v.history.len) return error.Invalid;
            const h = v.history[at];
            const fw = w.fields(.history, at);
            try fw.be32("format_version", h.format_version);
            try fw.be32("flags", h.flags);
            try fw.be32("revision", h.revision);
            try fw.be32("reserved12", h.reserved12);
            try fw.span("unknown16", h.unknown16);
            try fw.be16("top", h.top);
            try fw.be16("left", h.left);
            try fw.be16("bottom", h.bottom);
            try fw.be16("right", h.right);
            try fw.be32("reserved28", h.reserved28);
            try fw.be32("reserved32", h.reserved32);
            try fw.span("unknown36", h.unknown36);
        },
        .font_table => {
            if (at >= v.font_table.len) return error.Invalid;
            const f = v.font_table[at];
            const fw = w.fields(.font_table, at);
            if (@as(u64, f.fonts_first) + f.fonts_count > v.font.len) return error.Invalid;
            const fonts = v.font[f.fonts_first..][0..f.fonts_count];
            try fw.be16("version", f.version);
            try fw.be16("platform", f.platform);
            try fw.be16("predefined_slots", f.predefined_slots);
            try w.be16(f.fonts_count);
            for (fonts, 0..) |x, i| {
                const at_font = out.at();
                const xw = w.fields(.font, f.fonts_first + @as(u32, @intCast(i)));
                try xw.be32("name_offset", x.name_offset);
                try xw.be16("size", x.size);
                try xw.byte("flags", x.flags);
                try xw.byte("style", x.style);
                try xw.be16("weight", x.weight);
                try xw.be16("resolved_size", x.resolved_size);
                try xw.be16("metric_a", x.metric_a);
                try xw.be16("metric_b", x.metric_b);
                try out.mark(.font, f.fonts_first + @as(u32, @intCast(i)), at_font);
            }
            for (fonts) |x| if (x.name_offset != 0) try w.pascal(x.name);
            try fw.span("rest", f.rest);
        },
        .type_ref => {
            if (at >= v.type_ref.len) return error.Invalid;
            const t = v.type_ref[at];
            const fw = w.fields(.type_ref, at);
            switch (@as(TypeRefForm, @fromBackingInt(t.form))) {
                .index => try fw.be16("index", t.index),
                .prefixed => {
                    try w.be16(half + t.rest.len);
                    try fw.span("rest", t.rest);
                },
                .pool => {
                    if (t.pool >= v.pools.len) return error.Invalid;
                    try types.encodePool(v.t, v.pools[t.pool], out);
                },
                _ => return error.Invalid,
            }
        },
        .icon => {
            if (at >= v.icon.len) return error.Invalid;
            try w.fields(.icon, at).span("pixels", v.icon[at].pixels);
        },
        .image => {
            if (at >= v.image.len) return error.Invalid;
            const m = v.image[at];
            const fw = w.fields(.image, at);
            try w.be32(0);
            try fw.be16("width", m.width);
            try fw.be16("height", m.height);
            try fw.be16("depth", m.depth);
            try fw.span("head", m.head);
            if (m.form == @backingInt(ImageForm.header)) return;
            try fw.be32("pixel_bytes", m.pixel_bytes);
            try w.be32(0);
            try w.be16(m.width);
            try w.be16(m.height);
            try w.be16(m.depth);
            try w.be32(0);
            try fw.span("gap", m.gap);
            if (m.form == @backingInt(ImageForm.raster)) {
                try fw.span("pixels", m.pixels);
            } else {
                if (m.picture >= v.picture.len) return error.Invalid;
                const pic_at = out.at();
                try pictureEncode(w, v.picture[m.picture]);
                try out.mark(.picture, m.picture, pic_at);
            }
            try fw.span("trailer", m.trailer);
        },
        .picture => {
            if (at >= v.picture.len) return error.Invalid;
            try pictureEncode(w, v.picture[at]);
            try w.span(v.picture[at].rest);
        },
        .code => {
            if (at >= v.code.len) return error.Invalid;
            const c = v.code[at];
            const fw = w.fields(.code, at);
            try fw.le32("code_start", c.code_start);
            try fw.be32("architecture", c.architecture);
            try fw.le32("code_size", c.code_size);
            try fw.le32("layout_word", c.layout_word);
            try fw.le32("flags", c.flags);
            try w.bytes(code_tag);
            try fw.span("image", c.image);
        },
        .tag_store => {
            if (at >= v.tag_store.len) return error.Invalid;
            const s = v.tag_store[at];
            const fw = w.fields(.tag_store, at);
            if (@as(u64, s.entries_first) + s.entries_count > v.tag_entry.len) return error.Invalid;
            const entries = v.tag_entry[s.entries_first..][0..s.entries_count];
            const framing: Framing = @fromBackingInt(s.framing);
            if (s.form == @backingInt(TagStoreForm.diagram)) {
                const objs = try w.words(s.objects_first, s.objects_count);
                if (objs.len % 2 != 0) return error.Invalid;
                try w.be32(objs.len / 2);
                var e: usize = 0;
                var i: usize = 0;
                while (i < objs.len) : (i += 2) {
                    try w.wordRow(u32, objs[i].value, s.objects_first + i, .big);
                    try w.wordRow(u32, objs[i + 1].value, s.objects_first + i + 1, .big);
                    if (e + objs[i + 1].value > entries.len) return error.Invalid;
                    for (entries[e..][0..objs[i + 1].value], 0..) |x, k| try tagEntry(w, x, framing, s.entries_first + e + k);
                    e += objs[i + 1].value;
                }
                if (e != entries.len) return error.Invalid;
            } else {
                try w.be32(entries.len);
                for (entries, 0..) |x, k| try tagEntry(w, x, framing, s.entries_first + k);
            }
            try fw.span("rest", s.rest);
        },
        .print => {
            if (at >= v.print.len) return error.Invalid;
            const p = v.print[at];
            const fw = w.fields(.print, at);
            try fw.le32("zero0", p.zero0);
            try fw.le32("one4", p.one4);
            try fw.span("unknown8", p.unknown8);
            try fw.le32("zero16", p.zero16);
            try fw.le16("printable_height_pixels", p.printable_height_pixels);
            try fw.le16("printable_width_pixels", p.printable_width_pixels);
            try fw.le32("zero24", p.zero24);
            try fw.le16("printable_height_points", p.printable_height_points);
            try fw.le16("printable_width_points", p.printable_width_points);
            try fw.le32("pixels_per_point", p.pixels_per_point);
            try fw.span("unknown36", p.unknown36);
            try fw.span("unknown40", p.unknown40);
            try fw.span("unknown48", p.unknown48);
            try fw.span("unknown76", p.unknown76);
            try fw.le32("margin_top", p.margin_top);
            try fw.le32("margin_left", p.margin_left);
            try fw.le32("margin_bottom", p.margin_bottom);
            try fw.le32("margin_right", p.margin_right);
            try fw.span("unknown108", p.unknown108);
            try fw.le16("printable_height_points_again", p.printable_height_points_again);
            try fw.le16("printable_width_points_again", p.printable_width_points_again);
            try fw.le32("half116", p.half116);
            try fw.span("unknown120", p.unknown120);
            for (try w.words(p.extra_first, p.extra_count), 0..) |x, i| try w.wordRow(u32, x.value, p.extra_first + i, .big);
        },
        .metafile => {
            if (at >= v.metafile.len) return error.Invalid;
            const m = v.metafile[at];
            const fw = w.fields(.metafile, at);
            try w.le32(emf.header_type);
            try w.le32(emf.fixed_head + m.header_rest.len);
            inline for (.{ "bounds_left", "bounds_top", "bounds_right", "bounds_bottom", "frame_left", "frame_top", "frame_right", "frame_bottom" }) |name| try fw.le32(name, @field(m, name));
            try w.bytes(emf_signature);
            try fw.le32("version", m.version);
            try fw.le32("file_bytes", m.file_bytes);
            try w.le32(m.record_count);
            try w.le16(m.handle_count);
            try w.le16(0);
            inline for (.{ "description_length", "description_offset", "palette_entries", "device_width", "device_height", "device_width_mm", "device_height_mm" }) |name| try fw.le32(name, @field(m, name));
            try fw.span("header_rest", m.header_rest);
            if (@as(u64, m.records_first) + m.records_count > v.metafile_record.len) return error.Invalid;
            for (v.metafile_record[m.records_first..][0..m.records_count], 0..) |x, i| {
                const at_rec = out.at();
                const xw = w.fields(.metafile_record, m.records_first + @as(u32, @intCast(i)));
                try xw.le32("type", x.type);
                try w.le32(emf.record_head + x.parameters.len);
                try xw.span("parameters", x.parameters);
                try out.mark(.metafile_record, m.records_first + @as(u32, @intCast(i)), at_rec);
            }
            try fw.span("rest", m.rest);
        },
        .text_record => {
            if (at >= v.text_record.len) return error.Invalid;
            const t = v.text_record[at];
            const fw = w.fields(.text_record, at);
            try fw.span("unknown0", t.unknown0);
            try fw.be32("zero8", t.zero8);
            try fw.be16("top", t.top);
            try fw.be16("left", t.left);
            try fw.be16("bottom", t.bottom);
            try fw.be16("right", t.right);
            try fw.span("unknown20", t.unknown20);
            try fw.be32("zero36", t.zero36);
            try fw.be32("background", t.background);
            try fw.span("unknown44", t.unknown44);
            for (try w.texts(t.runs_first, t.runs_count), 0..) |x, i| try w.countedRow(x, t.runs_first + i);
        },
        else => return error.Invalid,
    }
}

fn tagEntry(w: W, x: rows.TagEntry, framing: Framing, row: usize) error{ OutOfMemory, Invalid }!void {
    const at = w.out.at();
    try tagEntryBytes(w, x, framing);
    try w.out.mark(.tag_entry, @intCast(row), at);
}

fn tagEntryBytes(w: W, x: rows.TagEntry, framing: Framing) error{ OutOfMemory, Invalid }!void {
    try w.counted(x.name);
    switch (framing) {
        .bare => try w.span(x.value),
        .length => try w.counted(x.value),
        .self_length => {
            try w.be32(word + x.value.len);
            try w.span(x.value);
        },
        _ => return error.Invalid,
    }
}

fn pictureEncode(w: W, p: rows.Picture) error{ OutOfMemory, Invalid }!void {
    const out = w.out;
    const png = p.form == @backingInt(PictureForm.png);
    if (!png and p.form != @backingInt(PictureForm.mng)) return error.Invalid;
    try w.bytes(if (png) png_signature else mng_signature);
    try w.be32(@as(u32, if (png) picture.png_header_len else picture.mng_header_len));
    const head_at = out.list.items.len;
    try w.bytes(if (png) "IHDR" else "MHDR");
    try w.be32(p.width);
    try w.be32(p.height);
    if (png) {
        inline for (.{ "bit_depth", "colour_type", "compression", "filter", "interlace" }) |name| try out.append(gpa, @truncate(@field(p, name)));
    } else {
        inline for (.{ "ticks_per_second", "layer_count", "frame_count", "play_time", "simplicity_profile" }) |name| try w.be32(@field(p, name));
    }
    try w.be32(crcOf(&.{out.list.items[head_at..]}));
    if (@as(u64, p.chunks_first) + p.chunks_count > w.v.picture_chunk.len) return error.Invalid;
    for (w.v.picture_chunk[p.chunks_first..][0..p.chunks_count], 0..) |c, i| {
        const at_chunk = out.at();
        try w.be32(c.data.len);
        const type_at = out.list.items.len;
        try w.be32(c.type);
        try w.span(c.data);
        try w.be32(crcOf(&.{out.list.items[type_at..]}));
        try out.mark(.picture_chunk, p.chunks_first + @as(u32, @intCast(i)), at_chunk);
    }
}
