const std = @import("std");
const rows = @import("rows.zig");
const be16 = rows.be16;
const be32 = rows.be32;
const doc_file = @import("doc.zig");
const types = @import("types.zig");
const Builder = doc_file.Builder;
const Span = rows.Span;
const gpa = doc_file.gpa;
const Out = types.Out;

pub const PartKind = enum(u16) { name, path, text, number, words, skip, _ };

pub const Name = struct { first: u32, count: u32 };

pub fn firstName(parts: []const rows.LinkPart, link: rows.Link) ?Name {
    for (parts[link.parts_first..][0..link.parts_count]) |p| {
        if (p.kind == @backingInt(PartKind.name)) return .{ .first = p.value, .count = p.extent };
    }
    return null;
}

pub const Framing = enum { name, owners, path, pascal_padded, pascal, counted, fixed, number, words, skip, counted_skip };

pub const Slot = enum(u16) {
    basic_name,
    basic_path,
    path_empty_tail,
    basic_tail,
    two_word,
    vi_reference_flag,
    vi_reference,
    typed_tail,
    offsets,
    legacy_offsets,
    heap_path,
    sub_vi_name,
    flag,
    fixed_skip,
    name,
    path,
    boolean,
    string,
    count,
    api_cache_head,
    api_cache,
    heap_api_offsets,
    file_tail,
    assembly_path,
    assembly_name,
    function_name,
    type_descriptor,
    top_index,
    member_owners,
    member_length,
    member_tag,
    member_name,
    guid,
    api_cache_data,
    _,

    pub fn pad(s: Slot) usize {
        return switch (s) {
            .basic_name, .member_owners, .api_cache_head, .heap_api_offsets, .file_tail => 4,
            .basic_path, .assembly_path => 2,
            else => 0,
        };
    }

    pub fn framing(s: Slot) ?Framing {
        return switch (s) {
            .basic_name, .name => .name,
            .member_owners => .owners,
            .basic_path, .heap_path, .path, .assembly_path => .path,
            .sub_vi_name, .function_name => .pascal_padded,
            .assembly_name, .member_name => .pascal,
            .guid => .fixed,
            .string => .counted,
            .two_word, .vi_reference_flag, .flag, .boolean, .count, .top_index, .member_length, .member_tag, .path_empty_tail, .basic_tail, .vi_reference, .typed_tail, .fixed_skip, .api_cache_head, .api_cache, .file_tail => .number,
            .offsets, .legacy_offsets, .heap_api_offsets => .words,
            .type_descriptor => .skip,
            .api_cache_data => .counted_skip,
            _ => null,
        };
    }

    pub fn kind(s: Slot) ?PartKind {
        return switch (s.framing() orelse return null) {
            .name, .owners => .name,
            .path => .path,
            .pascal_padded, .pascal, .counted, .fixed => .text,
            .number => .number,
            .words => .words,
            .skip, .counted_skip => .skip,
        };
    }
};

const pre86_legacy_offsets = Slot.legacy_offsets;

pub const header = struct {
    pub const root_at = 2;
    pub const name_at = 6;
    pub const count_len = 4;
    pub const plain_entries_at = name_at + count_len;
    pub const terminator_len = 2;
    pub const terminator = 3;
    pub const min_len = plain_entries_at + terminator_len;
    pub const first_unlibraried_major = 14;
};

pub const entry = struct {
    pub const format = 2;
    pub const head_len = 6;
};

pub const limit = struct {
    pub const entries = 0x10000;
    pub const names = 4096;
    pub const string = 0x20000000;
    pub const offsets = 1 << 20;
};

pub const path = struct {
    pub const magic_len = 4;
    pub const empty_tail = 4;
    pub const forms = [_]*const [magic_len]u8{ "PTH0", "PTH1", "PTH2" };
};

pub const member = struct {
    pub const elements = 1;
    pub const head_len = 2;
};

const word_len = 4;
const half_len = 2;
pub const guid_len = 36;

pub const two_word_wide = 0x8000;
pub const unreferenced = 0xff;

pub const Version = struct {
    major: u8,
    minor: u8,
    patch: u8,

    const digit_bits = 4;
    const digit_mask = 0x0f;
    const decimal = 10;

    pub fn of(word: u32) Version {
        const major: u8 = @truncate(word >> 24);
        const minor: u8 = @truncate(word >> 16);
        return .{ .major = (major >> digit_bits) * decimal + (major & digit_mask), .minor = minor >> digit_bits, .patch = minor & digit_mask };
    }

    fn from(v: Version, major: u8, minor: u8, patch: u8) bool {
        if (v.major != major) return v.major > major;
        if (v.minor != minor) return v.minor > minor;
        return v.patch >= patch;
    }
};

const Stop = error{Stop};
const Error = Stop || error{OutOfMemory};

const Cursor = struct {
    b: *Builder,
    body: []const u8,
    base: u32,
    at: usize,
    version: Version,
    padded: bool = false,
    first_part: usize = 0,

    fn from(c: *const Cursor, major: u8, minor: u8, patch: u8) bool {
        return c.version.from(major, minor, patch);
    }

    fn pre80(c: *const Cursor) bool {
        return !c.from(8, 0, 0);
    }

    fn span(c: *const Cursor, at: usize, len: usize) Span {
        return .{ .at = c.base + @as(u32, @intCast(at)), .len = @intCast(len) };
    }

    fn need(c: *Cursor, n: usize) Stop!void {
        if (n > c.body.len - c.at) return error.Stop;
    }

    fn part(c: *Cursor, slot: Slot, value: u32, extent: u32, bytes: Span) error{OutOfMemory}!void {
        c.padded = false;
        try c.b.link_part.append(gpa, .{ .kind = @backingInt(slot.kind().?), .slot = @backingInt(slot), .value = value, .extent = extent, .bytes = bytes, .skipped = .empty });
    }

    fn skip(c: *Cursor, slot: Slot, n: usize) Error!void {
        try c.need(n);
        if (n == 0) return;
        const parts = c.b.link_part.items;
        if (!c.padded and slot.pad() == 0 and parts.len > c.first_part and parts[parts.len - 1].slot == @backingInt(slot)) {
            const last = &parts[parts.len - 1];
            if (last.skipped.at + last.skipped.len == c.base + c.at) {
                last.skipped.len += @intCast(n);
                c.at += n;
                return;
            }
        }
        try c.part(slot, 0, 0, .empty);
        c.b.link_part.items[c.b.link_part.items.len - 1].skipped = c.span(c.at, n);
        c.at += n;
    }

    fn numbers(c: *Cursor, slot: Slot, n: usize) Error!void {
        try c.need(n);
        var left = n;
        while (left > 0) {
            const width: usize = if (left >= word_len) word_len else if (left >= half_len) half_len else 1;
            _ = try c.number(slot, width);
            left -= width;
        }
    }

    fn fixedText(c: *Cursor, slot: Slot, n: usize) Error!void {
        try c.need(n);
        try c.part(slot, 0, 0, c.span(c.at, n));
        c.at += n;
    }

    fn number(c: *Cursor, slot: Slot, width: usize) Error!u32 {
        try c.need(width);
        var v: u32 = 0;
        for (c.body[c.at..][0..width]) |byte| v = v << 8 | byte;
        try c.part(slot, v, @intCast(width), .empty);
        c.at += width;
        return v;
    }

    fn u32At(c: *Cursor) Stop!u32 {
        try c.need(4);
        return be32(c.body, c.at);
    }

    fn pad(c: *Cursor, alignment: usize) Stop!void {
        const over = c.at % alignment;
        if (over != 0) {
            try c.need(alignment - over);
            if (std.mem.indexOfNone(u8, c.body[c.at..][0 .. alignment - over], &.{0}) != null) return error.Stop;
            c.at += alignment - over;
        }
        c.padded = true;
    }

    fn qualifiedName(c: *Cursor, slot: Slot) Error!void {
        const n = try c.u32At();
        if (n > limit.names) return error.Stop;
        c.at += 4;
        const first: u32 = @intCast(c.b.text.items.len);
        for (0..n) |_| {
            try c.need(1);
            const len: usize = c.body[c.at];
            try c.need(1 + len);
            try c.b.text.append(gpa, .{ .text = c.span(c.at + 1, len) });
            c.at += 1 + len;
        }
        try c.part(slot, first, n, .empty);
    }

    fn memberName(c: *Cursor) Error!void {
        const n = try c.u32At();
        if (n < member.elements or n > limit.names) return error.Stop;
        c.at += 4;
        const first: u32 = @intCast(c.b.text.items.len);
        for (0..n - member.elements) |_| {
            try c.need(1);
            const len: usize = c.body[c.at];
            try c.need(1 + len);
            try c.b.text.append(gpa, .{ .text = c.span(c.at + 1, len) });
            c.at += 1 + len;
        }
        try c.part(.member_owners, first, n - member.elements, .empty);
        try c.need(1 + member.head_len);
        const outer: usize = c.body[c.at];
        if (outer < member.head_len or c.body[c.at + member.head_len] != outer - member.head_len) return error.Stop;
        try c.need(1 + outer);
        _ = try c.number(.member_length, 1);
        _ = try c.number(.member_tag, 1);
        try c.pascal(.member_name);
    }

    fn pathRecord(c: *Cursor, slot: Slot) Error!void {
        try c.need(path.magic_len + 4);
        const magic = c.body[c.at..][0..path.magic_len];
        for (path.forms) |form| {
            if (std.mem.eql(u8, magic, form)) break;
        } else return error.Stop;
        const stated: usize = be32(c.body, c.at + path.magic_len);
        try c.need(path.magic_len + 4 + stated);
        try c.part(slot, be32(c.body, c.at), 0, c.span(c.at + path.magic_len + 4, stated));
        c.at += path.magic_len + 4 + stated;
        if (stated == 0) try c.numbers(.path_empty_tail, path.empty_tail);
    }

    fn pascalPadded(c: *Cursor, slot: Slot) Error!void {
        try c.need(1);
        const len: usize = c.body[c.at];
        const total = 1 + len + @intFromBool(len % 2 == 0);
        try c.need(total);
        if (len % 2 == 0 and c.body[c.at + 1 + len] != 0) return error.Stop;
        try c.part(slot, 0, 0, c.span(c.at + 1, len));
        c.at += total;
    }

    fn pascal(c: *Cursor, slot: Slot) Error!void {
        try c.need(1);
        const len: usize = c.body[c.at];
        try c.need(1 + len);
        try c.part(slot, 0, 0, c.span(c.at + 1, len));
        c.at += 1 + len;
    }

    fn string(c: *Cursor) Error!void {
        const n = try c.u32At();
        if (n > limit.string) return error.Stop;
        try c.need(4 + @as(usize, n));
        try c.part(.string, 0, 0, c.span(c.at + 4, n));
        c.at += 4 + @as(usize, n);
    }

    fn countedBytes(c: *Cursor, slot: Slot) Error!void {
        const n = try c.u32At();
        if (n > limit.string) return error.Stop;
        try c.need(4 + @as(usize, n));
        try c.part(slot, 0, 0, .empty);
        c.b.link_part.items[c.b.link_part.items.len - 1].skipped = c.span(c.at + 4, n);
        c.at += 4 + @as(usize, n);
    }

    fn twoWord(c: *Cursor, slot: Slot) Error!void {
        try c.need(2);
        const wide = be16(c.body, c.at) & two_word_wide != 0;
        _ = try c.number(slot, if (wide) 4 else 2);
    }

    fn boolean(c: *Cursor) Error!void {
        _ = try c.number(.boolean, if (c.from(4, 5, 0)) 1 else 2);
    }

    fn count(c: *Cursor) Error!u32 {
        const n = try c.number(.count, 4);
        return if (n > limit.names) error.Stop else n;
    }

    fn offsets(c: *Cursor, slot: Slot) Error!void {
        const n = try c.u32At();
        if (n > limit.offsets) return error.Stop;
        try c.need(4 + 4 * @as(usize, n));
        const first: u32 = @intCast(c.b.word.items.len);
        for (0..n) |i| try c.b.word.append(gpa, .{ .value = be32(c.body, c.at + 4 + 4 * i) });
        try c.part(slot, first, n, .empty);
        c.at += 4 + 4 * @as(usize, n);
    }

    fn basic(c: *Cursor) Error!void {
        try c.pad(4);
        try c.qualifiedName(.basic_name);
        try c.basicPath();
    }

    fn memberBasic(c: *Cursor) Error!void {
        try c.pad(4);
        try c.memberName();
        try c.basicPath();
    }

    fn basicPath(c: *Cursor) Error!void {
        try c.pad(2);
        try c.pathRecord(.basic_path);
        if (c.from(8, 6, 0)) try c.numbers(.basic_tail, 4) else if (c.from(8, 5, 0)) try c.numbers(.basic_tail, 1);
    }

    fn viReference(c: *Cursor) Error!void {
        const flag: u32 = if (c.from(14, 0, 0)) try c.number(.vi_reference_flag, 1) else unreferenced;
        if (flag != unreferenced) return;
        if (c.from(8, 0, 0)) try c.numbers(.vi_reference, 12);
        if (c.from(6, 0, 0)) try c.numbers(.vi_reference, 12);
    }

    fn typed(c: *Cursor) Error!void {
        if (c.pre80()) return error.Stop;
        try c.basic();
        try c.twoWord(.two_word);
        try c.viReference();
        if (c.from(12, 0, 0)) try c.numbers(.typed_tail, 4);
    }

    fn offsetSave(c: *Cursor) Error!void {
        try c.typed();
        if (c.from(8, 2, 0)) try c.offsets(.offsets);
    }

    fn heapToVi(c: *Cursor) Error!void {
        try c.offsetSave();
        if (!c.from(8, 6, 0)) try c.offsets(pre86_legacy_offsets);
        if (c.from(8, 2, 0)) try c.pathRecord(.heap_path);
    }

    fn classChain(c: *Cursor) Error!void {
        for (0..try c.count()) |_| {
            try c.qualifiedName(.name);
            try c.pathRecord(.path);
            for (0..try c.count()) |_| {
                try c.qualifiedName(.name);
                try c.pathRecord(.path);
            }
        }
    }

    fn apiCache(c: *Cursor) Error!void {
        try c.pad(4);
        try c.numbers(.api_cache_head, if (c.pre80()) 4 else 8);
        if (!c.from(8, 0, 4)) try c.numbers(.api_cache, 4);
        try c.numbers(.api_cache, 1);
        if (c.from(8, 1, 0)) try c.numbers(.api_cache, 1);
        if (c.from(9, 0, 0)) try c.numbers(.api_cache, 1);
        try c.countedBytes(.api_cache_data);
        if (c.version.major >= 16) {
            for (0..try c.count()) |_| {
                try c.qualifiedName(.name);
                try c.pathRecord(.path);
                try c.numbers(.api_cache, 1);
            }
            try c.numbers(.api_cache, 1);
        }
        if (c.version.major >= 20) try c.classChain();
    }

    fn typeDescriptors(c: *Cursor) Error!void {
        for (0..try c.count()) |_| {
            try c.need(2);
            const length = be16(c.body, c.at);
            if (length < 4) return error.Stop;
            try c.skip(.type_descriptor, length);
        }
        try c.need(2);
        const top = be16(c.body, c.at);
        try c.twoWord(.top_index);
        if (top != 0) try c.twoWord(.two_word);
    }

    fn heapToFile(c: *Cursor) Error!void {
        try c.basic();
        try c.string();
        try c.pad(4);
        try c.numbers(.file_tail, 4);
        try c.offsets(.offsets);
    }

    fn heapToResourceFile(c: *Cursor) Error!void {
        try c.heapToFile();
        for (0..try c.count()) |_| {
            try c.typeDescriptors();
            try c.numbers(.fixed_skip, 4);
        }
    }

    fn assemblyPath(c: *Cursor) Error!void {
        if (!c.from(10, 0, 0)) return;
        try c.pad(2);
        try c.pathRecord(.assembly_path);
    }

    fn heapToAssembly(c: *Cursor) Error!void {
        try c.offsetSave();
        if (c.from(8, 5, 0)) return c.assemblyPath();
        try c.numbers(.fixed_skip, 4);
        for (0..4) |_| try c.pascal(.assembly_name);
        try c.numbers(.fixed_skip, 4);
    }

    fn externalIo(c: *Cursor, heap: bool) Error!void {
        try c.basic();
        try c.string();
        try c.numbers(.fixed_skip, 4);
        try c.string();
        if (heap) try c.offsets(.offsets);
        try c.string();
        try c.boolean();
    }

    fn variable(c: *Cursor, heap: bool) Error!void {
        try c.basic();
        for (0..3) |_| try c.string();
        if (heap) try c.offsets(.offsets);
        try c.string();
        try c.numbers(.fixed_skip, 4);
        try c.string();
        try c.numbers(.fixed_skip, 16);
        try c.string();
        try c.numbers(.fixed_skip, 4);
    }

    fn heapApi(c: *Cursor) Error!void {
        try c.memberBasic();
        if (c.from(8, 0, 3)) try c.apiCache();
        try c.pad(4);
        try c.offsets(.heap_api_offsets);
    }

    fn compileSymbol(c: *Cursor) Error!void {
        try c.string();
        try c.string();
        try c.boolean();
    }

    fn externalFunction(c: *Cursor) Error!void {
        if (!c.from(8, 0, 3)) return c.offsetSave();
        try c.basic();
        try c.offsets(.offsets);
        try c.pascalPadded(.function_name);
        try c.numbers(.fixed_skip, 2);
        if (c.from(11, 0, 3)) try c.boolean();
    }

    fn entryBody(c: *Cursor, kind: u32) Error!void {
        switch (kind) {
            rows.fourcc("VILB"), rows.fourcc("IVOV") => try c.basic(),
            rows.fourcc("IUVI") => {
                if (c.from(8, 2, 0)) try c.heapToVi() else try c.offsetSave();
                if (c.from(8, 0, 0)) try c.pascalPadded(.sub_vi_name);
            },
            rows.fourcc("VIVI") => {
                try c.typed();
                if (c.from(10, 0, 0) and try c.number(.flag, 1) != 0) try c.fixedText(.guid, guid_len);
            },
            rows.fourcc("VICC"), rows.fourcc("VIPV"), rows.fourcc("VIPR"), rows.fourcc("VIAV") => try c.typed(),
            rows.fourcc("BSVR") => {
                try c.typed();
                try c.numbers(.fixed_skip, 4);
            },
            rows.fourcc("TDCC"), rows.fourcc("PUPV"), rows.fourcc("SVVI") => try c.heapToVi(),
            rows.fourcc("XNVI") => {
                try c.heapToVi();
                try c.string();
            },
            rows.fourcc("VIIV") => {
                try c.typed();
                try c.qualifiedName(.name);
                try c.pathRecord(.path);
                try c.boolean();
            },
            rows.fourcc("IUIV") => {
                try c.heapToVi();
                try c.numbers(.fixed_skip, 2);
            },
            rows.fourcc("V2CC") => {
                try c.basic();
                try c.compileSymbol();
            },
            rows.fourcc("H2CC") => {
                try c.offsetSave();
                try c.compileSymbol();
            },
            rows.fourcc("DSSV"), rows.fourcc("DSVr"), rows.fourcc("DSSC"), rows.fourcc("NSCR") => try c.offsetSave(),
            rows.fourcc("DSDS") => {
                try c.offsetSave();
                if (c.from(8, 6, 0)) try c.offsets(.offsets);
            },
            rows.fourcc("DSEF"), rows.fourcc("NEXF") => try c.externalFunction(),
            rows.fourcc("XNXI"), rows.fourcc("XCXI"), rows.fourcc("HXCI") => {
                try c.offsetSave();
                if (c.from(8, 6, 0)) try c.numbers(.fixed_skip, 12);
            },
            rows.fourcc("VIXN"), rows.fourcc("VIXC") => {
                if (c.pre80()) try c.offsetSave() else try c.basic();
                try c.numbers(.fixed_skip, 12);
            },
            rows.fourcc("VIGV") => {
                try c.typed();
                try c.numbers(.fixed_skip, 36);
            },
            rows.fourcc("GUGV") => {
                try c.heapToVi();
                try c.numbers(.fixed_skip, 38);
            },
            rows.fourcc("EiVr") => try c.externalIo(false),
            rows.fourcc("HpEr") => try c.externalIo(true),
            rows.fourcc("FPPI"), rows.fourcc("DDPI"), rows.fourcc("VRPI"), rows.fourcc("TCPI"), rows.fourcc("DyOM"), rows.fourcc("PNOM"), rows.fourcc("DRPI"), rows.fourcc("DOPI") => try c.heapApi(),
            rows.fourcc("VIPI"), rows.fourcc("RVPI") => {
                try c.memberBasic();
                try c.apiCache();
            },
            rows.fourcc("RCFL") => try c.heapToResourceFile(),
            rows.fourcc("AXVT"), rows.fourcc("AXDT") => {
                try c.offsetSave();
                try c.numbers(.fixed_skip, 40);
            },
            rows.fourcc("DNDA"), rows.fourcc("DNCL") => try c.heapToAssembly(),
            rows.fourcc("DNVA"), rows.fourcc("DNVC") => {
                try c.basic();
                try c.assemblyPath();
            },
            rows.fourcc("VIVr") => try c.variable(false),
            rows.fourcc("HpVr") => try c.variable(true),
            else => return error.Stop,
        }
    }
};

const Marks = struct { links: usize, parts: usize, texts: usize, words: usize };

fn marks(b: *const Builder) Marks {
    return .{ .links = b.link.items.len, .parts = b.link_part.items.len, .texts = b.text.items.len, .words = b.word.items.len };
}

fn restore(b: *Builder, m: Marks) void {
    b.link.shrinkRetainingCapacity(m.links);
    b.link_part.shrinkRetainingCapacity(m.parts);
    b.text.shrinkRetainingCapacity(m.texts);
    b.word.shrinkRetainingCapacity(m.words);
}

fn one(c: *Cursor, terminator: usize) Error!void {
    if (entry.head_len > terminator -| c.at or c.at > terminator) return error.Stop;
    if (be16(c.body, c.at) != entry.format) return error.Stop;
    const kind = be32(c.body, c.at + 2);
    c.at += entry.head_len;
    const parts_first: u32 = @intCast(c.b.link_part.items.len);
    c.first_part = parts_first;
    c.padded = false;
    try c.entryBody(kind);
    if (c.at > terminator) return error.Stop;
    const parts = c.b.link_part.items[parts_first..];
    const link: rows.Link = .{ .kind = kind, .parts_first = parts_first, .parts_count = @intCast(parts.len) };
    try c.b.link.append(gpa, link);
}

const Walk = struct { links: u32, stop: ?usize };

pub const Decoded = struct { row: u32, stop: ?usize };

pub fn decode(b: *Builder, body: []const u8, base: u32, section: u32, version_word: ?u32) error{OutOfMemory}!?Decoded {
    if (body.len < header.min_len) return null;
    const word = version_word orelse return null;
    const version = Version.of(word);
    const name_len: usize = body[header.name_at];
    var places: [2]struct { library: bool, at: usize } = undefined;
    var n: usize = 0;
    if (version.major < header.first_unlibraried_major) {
        const words_at = header.name_at + types.pascalPadded(name_len);
        const pad_zero = name_len % 2 == 1 or (header.name_at + 1 + name_len < body.len and body[header.name_at + 1 + name_len] == 0);
        if (pad_zero and words_at + 2 + header.count_len <= body.len) {
            places[n] = .{ .library = true, .at = words_at + 2 + 2 * @as(usize, be16(body, words_at)) + header.count_len };
            n += 1;
        }
    }
    places[n] = .{ .library = false, .at = header.plain_entries_at };
    n += 1;
    for (places[0..n]) |place| {
        if (place.at > body.len) continue;
        const m = marks(b);
        var c: Cursor = .{ .b = b, .body = body, .base = base, .at = place.at, .version = version };
        const count = be32(body, place.at - header.count_len);
        const links_first: u32 = @intCast(b.link.items.len);
        const walked = (try walkEntries(&c, count, place.at)) orelse {
            restore(b, m);
            continue;
        };
        var row: rows.LinkList = .{ .section = section, .version = be16(body, 0), .has_library = @intFromBool(place.library), .root = be32(body, header.root_at), .qualified_name = .empty, .words_first = @intCast(b.word.items.len), .words_count = 0, .links_first = links_first, .links_count = walked.links, .rest = .empty };
        if (place.library) {
            row.qualified_name = .{ .at = base + header.name_at + 1, .len = @intCast(name_len) };
            const words_at = header.name_at + types.pascalPadded(name_len);
            const wn: usize = be16(body, words_at);
            const words_first: u32 = @intCast(b.word.items.len);
            for (0..wn) |i| try b.word.append(gpa, .{ .value = be16(body, words_at + 2 + 2 * i) });
            row.words_first = words_first;
            row.words_count = @intCast(wn);
        }
        const index: u32 = @intCast(b.link_list.items.len);
        if (walked.stop) |stop| {
            row.rest = .{ .at = base + @as(u32, @intCast(stop)), .len = @intCast(body.len - stop) };
        } else {
            const terminator = body.len - header.terminator_len;
            if (be16(body, terminator) != header.terminator) try b.deviateSpan(.link_terminator, .link_list, index, .{ .at = base + @as(u32, @intCast(terminator)), .len = header.terminator_len });
        }
        if (count != walked.links) try b.deviateSpan(.link_count, .link_list, index, .{ .at = base + @as(u32, @intCast(place.at - header.count_len)), .len = header.count_len });
        try b.link_list.append(gpa, row);
        return .{ .row = index, .stop = walked.stop };
    }
    return null;
}

fn walkEntries(c: *Cursor, count: u32, start: usize) error{OutOfMemory}!?Walk {
    const terminator = c.body.len - header.terminator_len;
    if (start > terminator or count > limit.entries) return null;
    c.at = start;
    var done: u32 = 0;
    var last_at = start;
    var last_marks = marks(c.b);
    for (0..count) |_| {
        const at = c.at;
        const m = marks(c.b);
        one(c, terminator) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Stop => {
                restore(c.b, m);
                if (done == 0) return null;
                return .{ .links = done, .stop = at };
            },
        };
        last_at = at;
        last_marks = m;
        done += 1;
    }
    if (c.at == terminator) return .{ .links = done, .stop = null };
    if (done <= 1) return null;
    restore(c.b, last_marks);
    return .{ .links = done - 1, .stop = last_at };
}

pub fn entryHead(out: *Out, kind: u32) error{OutOfMemory}!void {
    try types.put16(out, entry.format);
    try types.put32(out, kind);
}

pub const View = struct {
    t: *const types.View,
    lists: []const rows.LinkList,
    links: []const rows.Link,
    parts: []const rows.LinkPart,
};

pub fn encode(v: *const View, row: u32, out: *Out) error{ OutOfMemory, Invalid }!void {
    const tv = v.t;
    const l = v.lists[row];
    const start = out.list.items.len;
    try types.put16(out, l.version);
    try types.put32(out, l.root);
    if (l.has_library != 0) {
        const name = tv.bytesOf(l.qualified_name);
        try out.append(gpa, @truncate(name.len));
        try out.appendSlice(gpa, name);
        try out.markField(.link_list, row, "qualified_name", out.at() - name.len);
        if ((1 + name.len) & 1 != 0) try out.append(gpa, 0);
        try types.encodeWords16(tv, out, l.words_first, l.words_count);
    }
    const count_dev = if (tv.overrides.get(doc_file.overrideKey(.link_count, row))) |o| o.span else null;
    if (count_dev) |s| if (s.len != header.count_len) return error.Invalid;
    if (count_dev) |s| {
        const at = out.at();
        try out.appendSlice(gpa, tv.bytesOf(s));
        try out.mark(.deviation, tv.overrides.get(doc_file.overrideKey(.link_count, row)).?.row, at);
    } else try types.put32(out, l.links_count);
    for (v.links[l.links_first..][0..l.links_count], 0..) |link, li| {
        const link_at = out.at();
        try entryHead(out, link.kind);
        for (v.parts[link.parts_first..][0..link.parts_count], 0..) |p, pi| {
            const slot: Slot = @fromBackingInt(p.slot);
            const framing = slot.framing() orelse return error.Invalid;
            if (@backingInt(slot.kind().?) != p.kind) return error.Invalid;
            const pad = slot.pad();
            if (pad != 0) {
                const over = (out.list.items.len - start) % pad;
                if (over != 0) try out.appendNTimes(gpa, 0, pad - over);
            }
            const skips = framing == .skip or framing == .counted_skip;
            if (skips and p.bytes.len != 0) return error.Invalid;
            if (!skips and p.skipped.len != 0) return error.Invalid;
            const bytes = tv.bytesOf(p.bytes);
            const part_at = out.at();
            switch (framing) {
                .name, .owners => {
                    if (@as(u64, p.value) + p.extent > tv.texts.len) return error.Invalid;
                    try types.put32(out, p.extent + @as(u32, if (framing == .owners) member.elements else 0));
                    for (tv.texts[p.value..][0..p.extent], 0..) |x, ti| {
                        const text = tv.bytesOf(x.text);
                        const text_at = out.at();
                        try out.append(gpa, @truncate(text.len));
                        try out.appendSlice(gpa, text);
                        try out.mark(.text, p.value + @as(u32, @intCast(ti)), text_at);
                    }
                },
                .path => {
                    try types.put32(out, p.value);
                    try types.put32(out, @intCast(bytes.len));
                    try out.appendSlice(gpa, bytes);
                    try out.markField(.link_part, link.parts_first + @as(u32, @intCast(pi)), "bytes", out.at() - bytes.len);
                },
                .pascal_padded => {
                    try out.append(gpa, @truncate(bytes.len));
                    try out.appendSlice(gpa, bytes);
                    try out.markField(.link_part, link.parts_first + @as(u32, @intCast(pi)), "bytes", out.at() - bytes.len);
                    if (bytes.len % 2 == 0) try out.append(gpa, 0);
                },
                .pascal => {
                    try out.append(gpa, @truncate(bytes.len));
                    try out.appendSlice(gpa, bytes);
                    try out.markField(.link_part, link.parts_first + @as(u32, @intCast(pi)), "bytes", out.at() - bytes.len);
                },
                .counted => {
                    try types.put32(out, @intCast(bytes.len));
                    try out.appendSlice(gpa, bytes);
                    try out.markField(.link_part, link.parts_first + @as(u32, @intCast(pi)), "bytes", out.at() - bytes.len);
                },
                .fixed => {
                    try out.appendSlice(gpa, bytes);
                    try out.markField(.link_part, link.parts_first + @as(u32, @intCast(pi)), "bytes", out.at() - bytes.len);
                },
                .number => {
                    var i: usize = p.extent;
                    const at = out.list.items.len;
                    if (p.extent > 4) return error.Invalid;
                    try out.appendNTimes(gpa, 0, p.extent);
                    var value = p.value;
                    while (i > 0) : (i -= 1) {
                        out.list.items[at + i - 1] = @truncate(value);
                        value >>= 8;
                    }
                },
                .words => {
                    if (@as(u64, p.value) + p.extent > tv.words.len) return error.Invalid;
                    try types.put32(out, p.extent);
                    for (tv.words[p.value..][0..p.extent], 0..) |w, wi| try types.word32(out, w, p.value + wi);
                },
                .counted_skip => {
                    try types.put32(out, p.skipped.len);
                    try out.appendSlice(gpa, tv.bytesOf(p.skipped));
                    try out.markField(.link_part, link.parts_first + @as(u32, @intCast(pi)), "skipped", out.at() - p.skipped.len);
                },
                .skip => {
                    try out.appendSlice(gpa, tv.bytesOf(p.skipped));
                    try out.markField(.link_part, link.parts_first + @as(u32, @intCast(pi)), "skipped", out.at() - p.skipped.len);
                },
            }
            try out.mark(.link_part, link.parts_first + @as(u32, @intCast(pi)), part_at);
        }
        try out.mark(.link, l.links_first + @as(u32, @intCast(li)), link_at);
    }
    if (l.rest.len != 0) {
        try out.appendSlice(gpa, tv.bytesOf(l.rest));
    } else if (tv.overrides.get(doc_file.overrideKey(.link_terminator, row))) |o| {
        const s = o.span;
        const at = out.at();
        try out.appendSlice(gpa, tv.bytesOf(s));
        try out.mark(.deviation, o.row, at);
    } else try types.put16(out, header.terminator);
}
