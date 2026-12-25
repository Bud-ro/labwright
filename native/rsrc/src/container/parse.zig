//! DRAFT: Reads an RSRC image into a new document whose stored tables are filled and whose derived tables
//! are not built. It checks the image's header, block list and name table, and fills `file` and
//! `section`, with a `deviation` row wherever the file breaks a rule. Each section body is inflated when
//! compressed, then framed as a heap, read as an inner file, or kept as `opaque` for `section/adopt.zig`
//! to decode.

const adopt = @import("../section/adopt.zig");
const be16 = @import("../section/bytes.zig").be16;
const be32 = @import("../section/bytes.zig").be32;
const Builder = @import("../Builder.zig");
const heap = @import("../section/heap.zig");
const lw = @import("../labwright_rsrc.zig");
const png = @import("png.zig");
const rules = @import("../rules.zig");
const std = @import("std");
const zlib = @import("zlib.zig");
const Doc = lw.Doc;

const Error = error{ NotRsrc, Truncated, Damaged, TooLarge, OutOfMemory };

pub const magic = "RSRC\r\n";
pub const header_len = 32;
// zlinter-disable-next-line one_export - the offset of the data, which follows the header, is a quantity of its own
pub const data_offset = header_len;
const max_inflated = 256 << 20;
const max_depth = 8;
pub const word = 4;
pub const unnamed = std.math.maxInt(u32);
const pad_unit = 4;

pub const header = struct {
    pub const format = 6;
    pub const kind = 8;
    pub const creator = 12;
    pub const info_offset = 16;
    pub const info_size = 20;
    pub const data_offset = 24;
    pub const data_size = 28;
};

pub const info = struct {
    // zlinter-disable-next-line one_export - the offset of the reserved words, which follow the header, is a quantity of its own
    pub const reserved = header_len;
    pub const block_list_rel = 0x2c;
    pub const name_table_rel = 0x30;
    pub const block_list = 0x34;
    pub const entries = block_list + word;
    pub const reserved_words = [3]u32{ 0, 0, 32 };
};

pub const block_entry = struct {
    pub const size = 12;
    pub const tag = 0;
    pub const count_minus1 = 4;
    pub const desc_rel = 8;
};

pub const descriptor = struct {
    pub const size = 20;
    pub const id = 0;
    pub const name_offset = 4;
    pub const word8 = 8;
    pub const sec_rel = 12;
    pub const word16 = 16;
};

pub fn padLen(at: usize) usize {
    return (pad_unit - at % pad_unit) % pad_unit;
}

const Descriptor = struct { row: u32, sec_rel: u32, stored_at: u32, stored_len: u32, name_offset: u32 };

const Scratch = struct {
    inflated: std.ArrayList(u8) = .empty,
    scopes: std.ArrayList(u32) = .empty,
    inflater: zlib.Inflater = .{},

    fn deinit(s: *Scratch, gpa: std.mem.Allocator) void {
        s.inflated.deinit(gpa);
        s.scopes.deinit(gpa);
        s.inflater.deinit();
    }
};

/// DRAFT: Reads the RSRC image `image` into a new document, whose file row records `wrapper` and `image_at`,
/// where the image starts in the bytes the caller was given.
pub fn readImage(gpa: std.mem.Allocator, image: []const u8, wrapper: lw.Stored.File.Wrapper, image_at: u32) Error!*Doc {
    return readAtDepth(gpa, image, wrapper, image_at, 0);
}

/// DRAFT: Reads the RSRC image that the PNG image `file` carries into a new document, as `readImage` reads one.
pub fn readPng(gpa: std.mem.Allocator, file: []const u8) (Error || error{NoFileInside})!*Doc {
    const image = try png.embedded(file);
    return readImage(gpa, image, .png, std.math.cast(u32, image.ptr - file.ptr) orelse return error.TooLarge);
}

fn readAtDepth(gpa: std.mem.Allocator, image: []const u8, wrapper: lw.Stored.File.Wrapper, image_at: u32, depth: u32) Error!*Doc {
    var b: Builder = .{ .gpa = gpa };
    defer b.deinit();
    var scratch: Scratch = .{};
    defer scratch.deinit(gpa);
    try build(&b, &scratch, image, wrapper, image_at, depth);
    return b.finish();
}

fn build(b: *Builder, scratch: *Scratch, image: []const u8, wrapper: lw.Stored.File.Wrapper, image_at: u32, depth: u32) Error!void {
    const gpa = b.gpa;
    if (!std.mem.startsWith(u8, image, magic)) return if (image.len != 0 and std.mem.startsWith(u8, magic, image)) error.Truncated else error.NotRsrc;
    if (image.len < header_len) return error.Truncated;
    if (image.len > std.math.maxInt(u32)) return error.TooLarge;
    if (be32(image, header.data_offset) != data_offset) return error.Damaged;
    const info_offset: u64 = be32(image, header.info_offset);
    const info_size: u64 = be32(image, header.info_size);
    if (info_offset < data_offset or info_size < info.entries) return error.Damaged;
    if (info_offset + info_size > image.len) return error.Truncated;
    const area = image[@intCast(info_offset)..@intCast(info_offset + info_size)];
    if (be32(area, info.block_list_rel) != info.block_list) return error.Damaged;
    const block_count: u64 = @as(u64, be32(area, info.block_list)) + 1;
    const descriptors_at: u64 = info.entries + block_count * block_entry.size;
    if (descriptors_at > area.len) return error.Damaged;

    try b.tables.file.append(gpa, .{ .kind = @fromBackingInt(be32(image, header.kind)), .creator = @fromBackingInt(be32(image, header.creator)), .format = be16(image, header.format), .wrapper = wrapper, .image_at = image_at });

    var at: u64 = descriptors_at;
    var section_count: u64 = 0;
    for (0..@intCast(block_count)) |block| {
        const entry = info.entries + block * block_entry.size;
        if (@as(u64, info.block_list) + be32(area, entry + block_entry.desc_rel) != at) return error.Damaged;
        const n = @as(u64, be32(area, entry + block_entry.count_minus1)) + 1;
        at += n * descriptor.size;
        if (at > area.len) return error.Damaged;
        section_count += n;
    }
    if (be32(area, info.name_table_rel) != at) return error.Damaged;
    const names = area[@intCast(at)..];

    const tags = try gpa.alloc(u32, @intCast(block_count));
    defer gpa.free(tags);
    for (tags, 0..) |*t, block| t.* = be32(area, info.entries + block * block_entry.size + block_entry.tag);
    const sorted_tags = try gpa.dupe(u32, tags);
    defer gpa.free(sorted_tags);
    std.mem.sort(u32, sorted_tags, {}, std.sort.asc(u32));
    for (sorted_tags[1..], sorted_tags[0 .. sorted_tags.len - 1]) |next, prev| if (next == prev) return error.Damaged;

    const descs = try gpa.alloc(Descriptor, @intCast(section_count));
    defer gpa.free(descs);
    try b.tables.sections.ensureTotalCapacity(gpa, @intCast(section_count));
    var row: u32 = 0;
    for (0..@intCast(block_count)) |block| {
        const entry = info.entries + block * block_entry.size;
        const n = @as(u64, be32(area, entry + block_entry.count_minus1)) + 1;
        const first: usize = @intCast(info.block_list + be32(area, entry + block_entry.desc_rel));
        for (0..@intCast(n)) |k| {
            const d = area[first + k * descriptor.size ..][0..descriptor.size];
            const sec_rel = be32(d, descriptor.sec_rel);
            const pos: u64 = data_offset + @as(u64, sec_rel);
            if (pos + word > info_offset) return error.Damaged;
            const stored_len = be32(image, @intCast(pos));
            if (pos + word + stored_len > info_offset) return error.Damaged;
            descs[row] = .{ .row = row, .sec_rel = sec_rel, .stored_at = @intCast(pos + word), .stored_len = stored_len, .name_offset = be32(d, descriptor.name_offset) };
            try b.stored_len.append(gpa, stored_len);
            b.tables.sections.appendAssumeCapacity(.{ .tag = @fromBackingInt(tags[block]), .id = @bitCast(be32(d, descriptor.id)), .name = .empty, .data_order = 0, .name_order = .none, .compressed = .{ .set = false }, .body_table = .file, .body = .of(0) });
            if (be32(d, descriptor.word8) != 0) try b.deviate(.descriptor_word8, .section, row, d[descriptor.word8..][0..word]);
            if (be32(d, descriptor.word16) != 0) try b.deviate(.descriptor_word16, .section, row, d[descriptor.word16..][0..word]);
            row += 1;
        }
    }

    try layData(b, image, descs, @intCast(info_offset));
    try layNames(b, names, descs);

    if (!std.mem.eql(u8, area[0..header_len], image[0..header_len])) try b.deviate(.header_copy, .file, 0, area[0..header_len]);
    for (info.reserved_words, 0..) |expected, i| {
        if (be32(area, info.reserved + i * word) != expected) {
            try b.deviate(.reserved_words, .file, 0, area[info.reserved..][0..rules.reserved_len]);
            break;
        }
    }
    if (be32(image, header.data_size) != info_offset - data_offset) try b.deviate(.data_size, .file, 0, image[header.data_size..][0..word]);
    const info_end: usize = @intCast(info_offset + info_size);
    if (info_end < image.len) try b.deviate(.trailing_bytes, .file, 0, image[info_end..]);

    var inflated_total: u64 = 0;
    for (descs) |d| try readBody(b, scratch, image[d.stored_at..][0..d.stored_len], d.row, depth, &inflated_total);
    try adopt.decodeSections(b, &scratch.scopes);
}

fn layData(b: *Builder, image: []const u8, descs: []Descriptor, info_offset: u32) Error!void {
    const gpa = b.gpa;
    const order = try gpa.alloc(u32, descs.len);
    defer gpa.free(order);
    for (order, 0..) |*o, i| o.* = @intCast(i);
    std.mem.sort(u32, order, descs, struct {
        fn less(d: []Descriptor, x: u32, y: u32) bool {
            return d[x].sec_rel < d[y].sec_rel;
        }
    }.less);
    var cursor: u32 = data_offset;
    if (order.len != 0 and descs[order[0]].sec_rel != 0) try b.deviate(.data_lead, .file, 0, image[data_offset .. data_offset + descs[order[0]].sec_rel]);
    if (order.len == 0 and info_offset != data_offset) try b.deviate(.data_lead, .file, 0, image[data_offset..info_offset]);
    for (order, 0..) |r, k| {
        const d = descs[r];
        if (data_offset + d.sec_rel < cursor) return error.Damaged;
        b.tables.sections.items[r].data_order = @intCast(k);
        const end = d.stored_at + d.stored_len;
        const next = if (k + 1 < order.len) data_offset + descs[order[k + 1]].sec_rel else info_offset;
        if (next < end) return error.Damaged;
        const gap = image[end..next];
        if (gap.len != padLen(end) or std.mem.findNone(u8, gap, &.{0}) != null) try b.deviate(.section_gap, .section, r, gap);
        cursor = next;
    }
}

fn layNames(b: *Builder, names: []const u8, descs: []Descriptor) Error!void {
    const gpa = b.gpa;
    var named: std.ArrayList(u32) = .empty;
    defer named.deinit(gpa);
    for (descs) |d| if (d.name_offset != unnamed) try named.append(gpa, d.row);
    std.mem.sort(u32, named.items, descs, struct {
        fn less(d: []Descriptor, x: u32, y: u32) bool {
            return d[x].name_offset < d[y].name_offset;
        }
    }.less);
    var at: usize = 0;
    for (named.items, 0..) |r, k| {
        if (descs[r].name_offset != at or at >= names.len) return error.Damaged;
        const len = names[at];
        if (at + 1 + len > names.len) return error.Damaged;
        b.tables.sections.items[r].name = .of(try b.bytes(names[at + 1 ..][0..len]));
        b.tables.sections.items[r].name_order = .wrap(@intCast(k));
        at += 1 + len;
    }
    if (at != names.len) return error.Damaged;
}

fn readBody(b: *Builder, scratch: *Scratch, payload: []const u8, row: u32, depth: u32, inflated_total: *u64) Error!void {
    const gpa = b.gpa;
    const is_heap = heap.holds(b.tables.sections.items[row].tag);
    const pool_at = b.pool.items.len;
    scratch.inflated.clearRetainingCapacity();
    const inflated = try inflate(b, scratch, payload, row, if (is_heap) &scratch.inflated else &b.pool, inflated_total);
    const body = inflated orelse payload;
    const in_pool: ?lw.Span(.bytes) = if (inflated != null and !is_heap) .{ .at = @intCast(pool_at), .len = @intCast(body.len) } else null;
    if (is_heap) {
        if (try heap.frame(b, body, row, &scratch.scopes)) return;
    } else if (body.len >= magic.len and std.mem.eql(u8, body[0..magic.len], magic)) {
        if (try nested(b, body, row, depth)) {
            if (in_pool) |span| b.pool.items.len = span.at;
            return;
        }
        try b.tables.faults.append(gpa, .{ .section = .of(row), .at = 0, .reason = .nested_file_refused });
    }
    return addOpaque(b, row, in_pool orelse try b.bytes(body));
}

/// DRAFT: Inflates `payload` onto the end of `into` when it is compressed and inflates whole, and gives the inflated bytes.
fn inflate(b: *Builder, scratch: *Scratch, payload: []const u8, row: u32, into: *std.ArrayList(u8), inflated_total: *u64) Error!?[]const u8 {
    const gpa = b.gpa;
    const d = zlib.declared(payload) orelse return null;
    if (inflated_total.* + d > max_inflated) return error.TooLarge;
    if (into.items.len + d > std.math.maxInt(u32)) return error.TooLarge;
    try into.ensureUnusedCapacity(gpa, d);
    const out = into.unusedCapacitySlice()[0..d];
    if (!try scratch.inflater.inflate(payload, out)) return null;
    inflated_total.* += d;
    b.tables.sections.items[row].compressed = .{ .set = true };
    into.items.len += d;
    return out;
}

fn nested(b: *Builder, body: []const u8, row: u32, depth: u32) Error!bool {
    const gpa = b.gpa;
    if (depth >= max_depth) return false;
    const inner = readAtDepth(b.gpa, body, .none, 0, depth + 1) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.NotRsrc, error.Truncated, error.Damaged, error.TooLarge => return false,
    };
    b.inners.append(gpa, inner) catch {
        inner.deinit();
        return error.OutOfMemory;
    };
    b.tables.sections.items[row].body_table = .file;
    b.tables.sections.items[row].body = .of(b.inners.items.len - 1);
    return true;
}

fn addOpaque(b: *Builder, row: u32, span: lw.Span(.bytes)) Error!void {
    const gpa = b.gpa;
    b.tables.sections.items[row].body_table = .@"opaque";
    b.tables.sections.items[row].body = .of(b.tables.opaques.items.len);
    try b.tables.opaques.append(gpa, .{ .bytes = .of(span) });
}
