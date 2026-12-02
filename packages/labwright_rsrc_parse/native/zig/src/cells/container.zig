const std = @import("std");
const Allocator = std.mem.Allocator;
const store_file = @import("store.zig");
const emit = @import("emit.zig");
const Cell = store_file.Cell;
const Store = store_file.Store;
const Error = emit.Error;

pub const magic = "RSRC\r\n";
pub const header_size = 32;
pub const alignment = 4;
pub const word_size = 4;
pub const block_entry_size = 12;
pub const descriptor_size = 20;
pub const unnamed = 0xFFFF_FFFF;
pub const ledger_tag = std.mem.readInt(u32, "RSRC", .big);

pub const At = enum(u32) {
    format_version = 6,
    file_type = 8,
    creator = 12,
    info_offset = 16,
    info_size = 20,
    data_offset = 24,
    data_size = 28,
};

pub const InfoAt = enum(u32) {
    reserved = header_size,
    block_list_rel = 0x2c,
    name_table_rel = 0x30,
};

pub const DescriptorAt = enum(u32) {
    section_id = 0,
    name_offset = 4,
    word8 = 8,
    sec_rel = 12,
    word16 = 16,
};

pub const BlockEntryAt = enum(u32) {
    tag = 0,
    count_minus_one = 4,
    desc_rel = 8,
};

pub const reserved_words = 3;
const zeros: [alignment]u8 = @splat(0);
pub const reserved_defaults = [reserved_words]u32{ 0, 0, 32 };

pub const ImageChild = enum(u32) { format_version, file_type, creator, reserved0, reserved1, reserved2, name_order, data_order, blocks, info_header, info_pad, trailer };
pub const BlockChild = enum(u32) { tag, sections };
pub const SectionChild = enum(u32) { id, word16, body, name };

pub const image_arity = std.enums.values(ImageChild).len;
pub const unnamed_arity = @backingInt(SectionChild.name);
pub const named_arity = unnamed_arity + 1;

pub const SectionFlags = packed struct(u8) {
    compressed: bool = false,
    reserved: u7 = 0,

    pub fn of(c: Cell) SectionFlags {
        return @bitCast(c.lead);
    }

    pub fn raw(f: SectionFlags) u8 {
        return @bitCast(f);
    }
};

pub const Entry = struct {
    tag: u32,
    id: u32,
    word16: u32,
    name_offset: u32,
    sec_rel: u32,
    name: ?[]const u8,
    stored: []const u8,
};

pub const Layout = struct {
    format_version: u16,
    file_type: u32,
    creator: u32,
    reserved: [reserved_words]u32,
    blocks: []u32,
    entries: []Entry,
    info_header: ?[]const u8,
    info_pad: ?u32,
    trailer: []const u8,

    pub fn deinit(l: *Layout, gpa: Allocator) void {
        gpa.free(l.blocks);
        gpa.free(l.entries);
    }
};

fn word(file: []const u8, at: usize) ?u32 {
    if (at > file.len or file.len - at < word_size) return null;
    return std.mem.readInt(u32, file[at..][0..word_size], .big);
}

pub fn read(gpa: Allocator, file: []const u8) Error!?Layout {
    if (file.len < header_size or !std.mem.eql(u8, file[0..magic.len], magic)) return null;
    const info: usize = word(file, @backingInt(At.info_offset)) orelse return null;
    const list_at = info + (word(file, info + @backingInt(InfoAt.block_list_rel)) orelse return null);
    const names_at = info + (word(file, info + @backingInt(InfoAt.name_table_rel)) orelse return null);
    const block_count = @as(usize, word(file, list_at) orelse return null) + 1;
    if (block_count > (file.len - list_at) / block_entry_size) return null;
    var reserved: [reserved_words]u32 = undefined;
    for (&reserved, 0..) |*r, i| r.* = word(file, info + @backingInt(InfoAt.reserved) + word_size * i) orelse return null;

    const blocks = try gpa.alloc(u32, block_count);
    errdefer gpa.free(blocks);
    var entries: std.ArrayList(Entry) = .empty;
    errdefer entries.deinit(gpa);
    for (blocks, 0..) |*count, b| {
        const entry = list_at + word_size + b * block_entry_size;
        const tag = word(file, entry + @backingInt(BlockEntryAt.tag)) orelse return null;
        const n = @as(usize, word(file, entry + @backingInt(BlockEntryAt.count_minus_one)) orelse return null) + 1;
        const first = list_at + (word(file, entry + @backingInt(BlockEntryAt.desc_rel)) orelse return null);
        if (first > file.len or n > (file.len - first) / descriptor_size) return null;
        count.* = @intCast(n);
        try entries.ensureUnusedCapacity(gpa, n);
        for (0..n) |i| {
            const d = first + i * descriptor_size;
            const sec_rel = word(file, d + @backingInt(DescriptorAt.sec_rel)).?;
            const payload_at = header_size + @as(usize, sec_rel);
            const len = word(file, payload_at) orelse return null;
            if (len > file.len - payload_at - word_size) return null;
            const name_offset = word(file, d + @backingInt(DescriptorAt.name_offset)).?;
            var name: ?[]const u8 = null;
            if (name_offset != unnamed) {
                const p = names_at + @as(usize, name_offset);
                if (p >= file.len or file[p] > file.len - p - 1) return null;
                name = file[p + 1 ..][0..file[p]];
            }
            entries.appendAssumeCapacity(.{
                .tag = tag,
                .id = word(file, d + @backingInt(DescriptorAt.section_id)).?,
                .word16 = word(file, d + @backingInt(DescriptorAt.word16)).?,
                .name_offset = name_offset,
                .sec_rel = sec_rel,
                .name = name,
                .stored = file[payload_at + word_size ..][0..len],
            });
        }
    }
    const info_size = word(file, @backingInt(At.info_size)).?;
    if (info_size > file.len - info) return null;
    const copy = file[info..][0..header_size];
    var data_end: usize = header_size;
    for (entries.items) |entry| data_end = @max(data_end, header_size + entry.sec_rel + word_size + entry.stored.len);
    const gap = std.math.sub(usize, info, data_end) catch return null;
    return .{
        .info_header = if (std.mem.eql(u8, copy, file[0..header_size])) null else copy,
        .info_pad = if (gap == padTo(data_end)) null else std.math.cast(u32, gap) orelse return null,
        .trailer = file[info + info_size ..],
        .format_version = std.mem.readInt(u16, file[@backingInt(At.format_version)..][0..2], .big),
        .file_type = word(file, @backingInt(At.file_type)).?,
        .creator = word(file, @backingInt(At.creator)).?,
        .reserved = reserved,
        .blocks = blocks,
        .entries = try entries.toOwnedSlice(gpa),
    };
}

fn padTo(at: usize) usize {
    return (alignment - at % alignment) % alignment;
}

const Keyed = struct { k: u32, key: u32 };

fn byKey(_: void, x: Keyed, y: Keyed) bool {
    return x.key < y.key or (x.key == y.key and x.k < y.k);
}

pub fn order(s: *Store, keyed: []Keyed) Error!Cell {
    std.mem.sort(Keyed, keyed, {}, byKey);
    const natural = for (keyed, 0..) |x, i| {
        if (i != 0 and x.k <= keyed[i - 1].k) break false;
    } else true;
    if (natural) return s.list(.list, 0, 0, &.{});
    const cells = try s.gpa.alloc(Cell, keyed.len);
    defer s.gpa.free(cells);
    for (cells, keyed) |*c, x| c.* = int(.be32, x.k);
    return s.list(.list, 0, 0, cells);
}

pub fn int(w: store_file.Word, v: u32) Cell {
    return .{ .kind = .int, .lead = @backingInt(w), .a = v };
}

pub fn build(s: *Store, layout: *const Layout, bodies: []const Cell, flags: []const SectionFlags) Error!Cell {
    const gpa = s.gpa;
    const entries = layout.entries;
    var placed = try gpa.alloc(Keyed, entries.len);
    defer gpa.free(placed);
    var named: std.ArrayList(Keyed) = .empty;
    defer named.deinit(gpa);
    const sections = try gpa.alloc(Cell, entries.len);
    defer gpa.free(sections);
    for (entries, bodies, flags, 0..) |entry, b, f, k| {
        placed[k] = .{ .k = @intCast(k), .key = entry.sec_rel };
        var kids = [named_arity]Cell{ int(.be32, entry.id), int(.be32, entry.word16), b, undefined };
        var arity: usize = unnamed_arity;
        if (entry.name) |name| {
            kids[unnamed_arity] = try s.data(.text, @backingInt(store_file.Prefix.pascal), 0, name);
            arity = named_arity;
            try named.append(gpa, .{ .k = @intCast(k), .key = entry.name_offset });
        }
        sections[k] = try s.list(.section, f.raw(), 0, kids[0..arity]);
    }
    const blocks = try gpa.alloc(Cell, layout.blocks.len);
    defer gpa.free(blocks);
    var first: usize = 0;
    for (blocks, layout.blocks) |*block, count| {
        const kids = [_]Cell{ int(.be32, entries[first].tag), try s.list(.list, 0, 0, sections[first..][0..count]) };
        block.* = try s.list(.block, 0, 0, &kids);
        first += count;
    }
    var image: [image_arity]Cell = undefined;
    image[@backingInt(ImageChild.format_version)] = int(.be16, layout.format_version);
    image[@backingInt(ImageChild.file_type)] = int(.be32, layout.file_type);
    image[@backingInt(ImageChild.creator)] = int(.be32, layout.creator);
    for (layout.reserved, 0..) |r, i| image[@backingInt(ImageChild.reserved0) + i] = int(.be32, r);
    image[@backingInt(ImageChild.name_order)] = try order(s, named.items);
    image[@backingInt(ImageChild.data_order)] = try order(s, placed);
    image[@backingInt(ImageChild.blocks)] = try s.list(.list, 0, 0, blocks);
    const none = try s.list(.list, 0, 0, &.{});
    image[@backingInt(ImageChild.info_header)] = if (layout.info_header) |copy| try s.data(.array, word_size, @backingInt(store_file.ByteOrder.big), copy) else none;
    image[@backingInt(ImageChild.info_pad)] = if (layout.info_pad) |pad| int(.be32, pad) else none;
    image[@backingInt(ImageChild.trailer)] = if (layout.trailer.len != 0) try s.data(.@"opaque", 0, 0, layout.trailer) else none;
    return s.list(.image, 0, 0, &image);
}

fn intAt(kids: []const Cell, which: anytype) Error!u32 {
    const c = kids[@backingInt(which)];
    if (c.kind != .int) return error.Malformed;
    return std.math.cast(u32, c.value()) orelse error.Malformed;
}

fn orderOf(s: *const Store, list: Cell, n: usize, among: []const u32) Error![]u32 {
    const gpa = s.gpa;
    const stored = s.count(list);
    const len = if (stored != 0) stored else among.len;
    if (len != among.len) return error.Malformed;
    const result = try gpa.alloc(u32, len);
    errdefer gpa.free(result);
    if (stored == 0) {
        @memcpy(result, among);
        return result;
    }
    const allowed = try gpa.alloc(bool, n);
    defer gpa.free(allowed);
    @memset(allowed, false);
    for (among) |k| allowed[k] = true;
    var it = s.elements(list);
    for (result) |*o| {
        const c = it.next().?;
        const k = std.math.cast(u32, c.value()) orelse return error.Malformed;
        if (c.kind != .int or k >= n or !allowed[k]) return error.Malformed;
        allowed[k] = false;
        o.* = k;
    }
    return result;
}

pub fn encode(comptime E: type, e: *E, image: Cell) Error!void {
    const s = e.store;
    const gpa = s.gpa;
    const tag = ledger_tag;
    const kids = s.run(image);
    if (kids.len != image_arity) return error.Malformed;
    var sections: std.ArrayList(Cell) = .empty;
    defer sections.deinit(gpa);
    var counts: std.ArrayList(u32) = .empty;
    defer counts.deinit(gpa);
    var tags: std.ArrayList(u32) = .empty;
    defer tags.deinit(gpa);
    var tag_of: std.ArrayList(u32) = .empty;
    defer tag_of.deinit(gpa);
    var blocks = s.elements(kids[@backingInt(ImageChild.blocks)]);
    while (blocks.next()) |block| {
        const parts = s.run(block);
        if (block.kind != .block or parts.len != std.enums.values(BlockChild).len) return error.Malformed;
        const before = sections.items.len;
        var it = s.elements(parts[@backingInt(BlockChild.sections)]);
        while (it.next()) |section| {
            const arity = s.run(section).len;
            if (section.kind != .section or (arity != unnamed_arity and arity != named_arity)) return error.Malformed;
            try sections.append(gpa, section);
        }
        if (sections.items.len == before) return error.Malformed;
        const block_tag = try intAt(parts, BlockChild.tag);
        try counts.append(gpa, @intCast(sections.items.len - before));
        try tags.append(gpa, block_tag);
        try tag_of.appendNTimes(gpa, block_tag, sections.items.len - before);
    }
    if (counts.items.len == 0) return error.Malformed;
    const n = sections.items.len;
    const everyone = try gpa.alloc(u32, n);
    defer gpa.free(everyone);
    var named: std.ArrayList(u32) = .empty;
    defer named.deinit(gpa);
    for (everyone, sections.items, 0..) |*k, section, i| {
        k.* = @intCast(i);
        if (s.run(section).len == named_arity) try named.append(gpa, @intCast(i));
    }
    const data_order = try orderOf(s, kids[@backingInt(ImageChild.data_order)], n, everyone);
    defer gpa.free(data_order);
    const name_order = try orderOf(s, kids[@backingInt(ImageChild.name_order)], n, named.items);
    defer gpa.free(name_order);
    const sec_rel = try gpa.alloc(u32, n);
    defer gpa.free(sec_rel);
    const name_offset = try gpa.alloc(u32, n);
    defer gpa.free(name_offset);
    @memset(name_offset, unnamed);
    var table_len: usize = 0;
    for (name_order) |k| {
        name_offset[k] = std.math.cast(u32, table_len) orelse return error.TooLarge;
        table_len += 1 + s.bytesOf(s.run(sections.items[k])[@backingInt(SectionChild.name)]).len;
    }

    const start = e.at();
    var header: [header_size]u8 = undefined;
    @memcpy(header[0..magic.len], magic);
    std.mem.writeInt(u16, header[@backingInt(At.format_version)..][0..2], std.math.cast(u16, try intAt(kids, ImageChild.format_version)) orelse return error.Malformed, .big);
    std.mem.writeInt(u32, header[@backingInt(At.file_type)..][0..4], try intAt(kids, ImageChild.file_type), .big);
    std.mem.writeInt(u32, header[@backingInt(At.creator)..][0..4], try intAt(kids, ImageChild.creator), .big);
    std.mem.writeInt(u32, header[@backingInt(At.data_offset)..][0..4], header_size, .big);
    try e.put(.constant, tag, header[0..magic.len]);
    try e.put(.value, tag, header[magic.len..@backingInt(At.info_offset)]);
    const offsets_at = try e.reserve(.offset, tag, word_size);
    _ = try e.reserve(.length, tag, word_size);
    try e.put(.offset, tag, header[@backingInt(At.data_offset)..][0..word_size]);
    _ = try e.reserve(.length, tag, word_size);

    const info_header = kids[@backingInt(ImageChild.info_header)];
    const info_pad = kids[@backingInt(ImageChild.info_pad)];
    const trailer = kids[@backingInt(ImageChild.trailer)];
    const last_pad: ?usize = switch (info_pad.kind) {
        .int => if (info_pad.value() < alignment) @intCast(info_pad.value()) else return error.Malformed,
        .list => if (info_pad.b == 0) null else return error.Malformed,
        else => return error.Malformed,
    };
    for (data_order, 0..) |k, i| {
        const section = sections.items[k];
        const block_tag = tag_of.items[k];
        sec_rel[k] = std.math.cast(u32, e.at() - start - header_size) orelse return error.TooLarge;
        const length_at = try e.reserve(.length, tag, word_size);
        try e.body(section, k, s.run(section)[@backingInt(SectionChild.body)], block_tag);
        try e.patchWord(length_at, e.at() - length_at - word_size);
        const pad = if (i + 1 == data_order.len) last_pad orelse padTo(e.at() - start) else padTo(e.at() - start);
        try e.put(.pad, tag, zeros[0..pad]);
    }

    const info_at = e.at();
    const copy_at: ?usize = switch (info_header.kind) {
        .array => if (s.bytesOf(info_header).len == header_size) copy: {
            try e.cell(info_header, tag);
            break :copy null;
        } else return error.Malformed,
        .list => if (info_header.b == 0) try e.reserve(.copy, tag, header_size) else return error.Malformed,
        else => return error.Malformed,
    };
    for (0..reserved_words) |i| try e.word(.value, tag, u32, try intAt(kids, @as(ImageChild, @fromBackingInt(@intCast(@backingInt(ImageChild.reserved0) + i)))));
    try e.word(.offset, tag, u32, @intCast(e.at() + 2 * word_size - info_at));
    const name_table_at = try e.reserve(.offset, tag, word_size);
    try e.word(.count, tag, u32, @intCast(counts.items.len - 1));
    var before: usize = 0;
    for (tags.items, counts.items) |block_tag, count| {
        try e.word(.value, tag, u32, block_tag);
        try e.word(.count, tag, u32, count - 1);
        try e.word(.offset, tag, u32, std.math.cast(u32, word_size + block_entry_size * counts.items.len + descriptor_size * before) orelse return error.TooLarge);
        before += count;
    }
    for (sections.items, 0..) |section, k| {
        const parts = s.run(section);
        try e.word(.value, tag, u32, try intAt(parts, SectionChild.id));
        try e.word(.offset, tag, u32, name_offset[k]);
        try e.word(.constant, tag, u32, 0);
        try e.word(.offset, tag, u32, sec_rel[k]);
        try e.word(.value, tag, u32, try intAt(parts, SectionChild.word16));
    }
    try e.patchWord(name_table_at, e.at() - info_at);
    for (name_order) |k| {
        const name = s.run(sections.items[k])[@backingInt(SectionChild.name)];
        if (name.kind != .text) return error.Malformed;
        try e.cell(name, tag);
    }

    const end = e.at();
    switch (trailer.kind) {
        .@"opaque" => try e.cell(trailer, tag),
        .list => if (trailer.b != 0) return error.Malformed,
        else => return error.Malformed,
    }
    std.mem.writeInt(u32, header[@backingInt(At.info_offset)..][0..4], std.math.cast(u32, info_at - start) orelse return error.TooLarge, .big);
    std.mem.writeInt(u32, header[@backingInt(At.info_size)..][0..4], std.math.cast(u32, end - info_at) orelse return error.TooLarge, .big);
    std.mem.writeInt(u32, header[@backingInt(At.data_size)..][0..4], std.math.cast(u32, info_at - start - header_size) orelse return error.TooLarge, .big);
    try e.patch(offsets_at, header[@backingInt(At.info_offset)..]);
    if (copy_at) |at| try e.patch(at, &header);
}
