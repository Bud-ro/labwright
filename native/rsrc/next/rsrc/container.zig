//! DRAFT: The RSRC container. A header names the kind of file; a data area holds each resource body after
//! a length word, padded to four bytes; an info area holds a copy of the header, the block list (one block
//! of descriptors per tag) and the name table. `read` gives the resources in block-list order and `write`
//! lays out resources in the order given, computing every offset, length, count and pad byte.

const assert = @import("../assert.zig").assert;
const Kind = @import("../model/document.zig").Doc.Kind;
const std = @import("std");

/// DRAFT: The six bytes every RSRC file starts with.
pub const magic = "RSRC\r\n";
const format: u16 = 3;
const creator = "LBVW";
const header_len = 32;
const word = 4;
const unnamed = std.math.maxInt(u32);
const max_name_len = std.math.maxInt(u8);

const header = struct {
    const format_at = 6;
    const kind_at = 8;
    const creator_at = 12;
    const info_offset_at = 16;
    const info_size_at = 20;
    const data_offset_at = 24;
    const data_size_at = 28;
};

const info = struct {
    const reserved_at = header_len;
    // TODO: what the three words after the header copy mean is not yet decoded, and other values in them
    // are not carried.
    const reserved = [3]u32{ 0, 0, 32 };
    const block_list_rel_at = 0x2c;
    const name_table_rel_at = 0x30;
    const block_list = 0x34;
    const entries = block_list + word;
};

const block_entry = struct {
    const len = 12;
    const tag_at = 0;
    const count_minus_one_at = 4;
    const descriptors_rel_at = 8;
};

const descriptor = struct {
    const len = 20;
    const id_at = 0;
    const name_offset_at = 4;
    const data_rel_at = 12;
};

/// DRAFT: One resource as the container holds it, its body as stored: compressed or not.
pub const Resource = struct {
    tag: [4]u8,
    id: i32,
    /// DRAFT: empty when the resource has no name
    name: []const u8,
    body: []const u8,
};

/// DRAFT: What `read` finds in an RSRC file. The names and bodies of the resources point into the file.
pub const Image = struct {
    kind: Kind,
    resources: []Resource,
};

/// DRAFT: Why `read` fails: the bytes do not begin with `magic`; a length or an offset of the container
/// reaches past where it may; or the header names a kind, format or creator the library does not know.
pub const Error = error{ NotRsrc, Damaged, Unsupported, OutOfMemory };

fn fourcc(kind: Kind) *const [4]u8 {
    return switch (kind) {
        .vi => "LVIN",
        .control => "LVCC",
        .llb => "LVAR",
        .menu => "LMNU",
    };
}

fn be16(b: []const u8, at: u64) u16 {
    return std.mem.readInt(u16, b[@intCast(at)..][0..2], .big);
}

fn be32(b: []const u8, at: u64) u32 {
    return std.mem.readInt(u32, b[@intCast(at)..][0..word], .big);
}

fn put32(b: []u8, at: usize, value: usize) void {
    std.mem.writeInt(u32, b[at..][0..word], @intCast(value), .big);
}

fn padLen(len: usize) usize {
    return (word - len % word) % word;
}

/// DRAFT: Reads the RSRC file `file`, allocating the list of resources with `gpa`.
pub fn read(gpa: std.mem.Allocator, file: []const u8) Error!Image {
    if (!std.mem.startsWith(u8, file, magic)) return error.NotRsrc;
    if (file.len < header_len or be32(file, header.data_offset_at) != header_len) return error.Damaged;
    const kind = for (std.enums.values(Kind)) |k| {
        if (std.mem.eql(u8, file[header.kind_at..][0..4], fourcc(k))) break k;
    } else return error.Unsupported;
    if (be16(file, header.format_at) != format or !std.mem.eql(u8, file[header.creator_at..][0..4], creator)) return error.Unsupported;
    const info_offset: u64 = be32(file, header.info_offset_at);
    const info_size: u64 = be32(file, header.info_size_at);
    if (info_offset < header_len or info_size < info.entries or info_offset + info_size > file.len) return error.Damaged;
    const area = file[@intCast(info_offset)..][0..@intCast(info_size)];
    const list: u64 = be32(area, info.block_list_rel_at);
    const names: u64 = be32(area, info.name_table_rel_at);
    if (list + word > area.len) return error.Damaged;
    const block_count = @as(u64, be32(area, list)) + 1;
    if (list + word + block_count * block_entry.len > area.len) return error.Damaged;
    var count: u64 = 0;
    for (0..@intCast(block_count)) |b| count += @as(u64, be32(area, list + word + b * block_entry.len + block_entry.count_minus_one_at)) + 1;
    if (count * descriptor.len > area.len) return error.Damaged;
    const resources = try gpa.alloc(Resource, @intCast(count));
    errdefer gpa.free(resources);
    var next: usize = 0;
    for (0..@intCast(block_count)) |b| {
        const entry = area[@intCast(list + word + b * block_entry.len)..][0..block_entry.len];
        const n = @as(u64, be32(entry, block_entry.count_minus_one_at)) + 1;
        const first = list + be32(entry, block_entry.descriptors_rel_at);
        if (first + n * descriptor.len > area.len) return error.Damaged;
        for (0..@intCast(n)) |k| {
            const d = area[@intCast(first + k * descriptor.len)..][0..descriptor.len];
            const at = header_len + @as(u64, be32(d, descriptor.data_rel_at));
            if (at + word > info_offset) return error.Damaged;
            const len = be32(file, at);
            if (at + word + len > info_offset) return error.Damaged;
            const name_offset = be32(d, descriptor.name_offset_at);
            var name: []const u8 = "";
            if (name_offset != unnamed) {
                const name_at = names + name_offset;
                if (name_at >= area.len or name_at + 1 + area[@intCast(name_at)] > area.len) return error.Damaged;
                name = area[@intCast(name_at + 1)..][0..area[@intCast(name_at)]];
            }
            resources[next] = .{ .tag = entry[block_entry.tag_at..][0..4].*, .id = @bitCast(be32(d, descriptor.id_at)), .name = name, .body = file[@intCast(at + word)..][0..len] };
            next += 1;
        }
    }
    return .{ .kind = kind, .resources = resources };
}

/// DRAFT: The RSRC file of `kind` that holds `resources`, allocated with `gpa`. The data area and the name
/// table hold them in the order given, and each run of one tag is one block. There is at least one
/// resource, and every name fits in a byte.
pub fn write(gpa: std.mem.Allocator, kind: Kind, resources: []const Resource) error{ OutOfMemory, TooLarge }![]u8 {
    assert(resources.len > 0);
    var data_len: usize = 0;
    var names_len: usize = 0;
    var blocks: usize = 0;
    for (resources, 0..) |r, i| {
        data_len += word + r.body.len + padLen(r.body.len);
        assert(r.name.len <= max_name_len);
        if (r.name.len != 0) names_len += 1 + r.name.len;
        if (i == 0 or !std.mem.eql(u8, &r.tag, &resources[i - 1].tag)) blocks += 1;
    }
    const descriptors_at = info.entries + blocks * block_entry.len;
    const names_at = descriptors_at + resources.len * descriptor.len;
    const info_offset = header_len + data_len;
    const info_size = names_at + names_len;
    if (info_offset + info_size > std.math.maxInt(u32)) return error.TooLarge;
    const out = try gpa.alloc(u8, info_offset + info_size);
    @memset(out, 0);
    @memcpy(out[0..magic.len], magic);
    std.mem.writeInt(u16, out[header.format_at..][0..2], format, .big);
    out[header.kind_at..][0..4].* = fourcc(kind).*;
    out[header.creator_at..][0..4].* = creator.*;
    put32(out, header.info_offset_at, info_offset);
    put32(out, header.info_size_at, info_size);
    put32(out, header.data_offset_at, header_len);
    put32(out, header.data_size_at, data_len);
    const area = out[info_offset..];
    @memcpy(area[0..header_len], out[0..header_len]);
    for (info.reserved, 0..) |w, k| put32(area, info.reserved_at + k * word, w);
    put32(area, info.block_list_rel_at, info.block_list);
    put32(area, info.name_table_rel_at, names_at);
    put32(area, info.block_list, blocks - 1);
    var data_at: usize = header_len;
    var name_at: usize = 0;
    var block: usize = 0;
    for (resources, 0..) |r, i| {
        if (i == 0 or !std.mem.eql(u8, &r.tag, &resources[i - 1].tag)) {
            var n: usize = 1;
            while (i + n < resources.len and std.mem.eql(u8, &resources[i + n].tag, &r.tag)) n += 1;
            const entry = area[info.entries + block * block_entry.len ..][0..block_entry.len];
            entry[block_entry.tag_at..][0..4].* = r.tag;
            put32(entry, block_entry.count_minus_one_at, n - 1);
            put32(entry, block_entry.descriptors_rel_at, descriptors_at + i * descriptor.len - info.block_list);
            block += 1;
        }
        const d = area[descriptors_at + i * descriptor.len ..][0..descriptor.len];
        put32(d, descriptor.id_at, @as(u32, @bitCast(r.id)));
        put32(d, descriptor.data_rel_at, data_at - header_len);
        put32(d, descriptor.name_offset_at, if (r.name.len == 0) unnamed else name_at);
        if (r.name.len != 0) {
            area[names_at + name_at] = @intCast(r.name.len);
            @memcpy(area[names_at + name_at + 1 ..][0..r.name.len], r.name);
            name_at += 1 + r.name.len;
        }
        put32(out, data_at, r.body.len);
        @memcpy(out[data_at + word ..][0..r.body.len], r.body);
        data_at += word + r.body.len + padLen(r.body.len);
    }
    return out;
}

/// DRAFT: A VI with one resource, LVSR 0 named "a" holding "abc", laid out byte by byte.
const one_resource = magic ++ "\x00\x03LVINLBVW" ++ "\x00\x00\x00\x28\x00\x00\x00\x5a\x00\x00\x00\x20\x00\x00\x00\x08" ++
    "\x00\x00\x00\x03abc\x00" ++
    magic ++ "\x00\x03LVINLBVW" ++ "\x00\x00\x00\x28\x00\x00\x00\x5a\x00\x00\x00\x20\x00\x00\x00\x08" ++
    "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x20" ++ "\x00\x00\x00\x34\x00\x00\x00\x58" ++
    "\x00\x00\x00\x00" ++ "LVSR\x00\x00\x00\x00\x00\x00\x00\x10" ++
    "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00" ++ "\x01a";

test read {
    const image = try read(std.testing.allocator, one_resource);
    defer std.testing.allocator.free(image.resources);
    try std.testing.expectEqual(Kind.vi, image.kind);
    try std.testing.expectEqual(1, image.resources.len);
    try std.testing.expectEqualStrings("LVSR", &image.resources[0].tag);
    try std.testing.expectEqualStrings("a", image.resources[0].name);
    try std.testing.expectEqualStrings("abc", image.resources[0].body);
    try std.testing.expectError(error.NotRsrc, read(std.testing.allocator, "PNG"));
    try std.testing.expectError(error.Damaged, read(std.testing.allocator, one_resource[0 .. one_resource.len - 1]));
}

test write {
    const gpa = std.testing.allocator;
    const out = try write(gpa, .vi, &.{.{ .tag = "LVSR".*, .id = 0, .name = "a", .body = "abc" }});
    defer gpa.free(out);
    try std.testing.expectEqualSlices(u8, one_resource, out);
    const resources = [_]Resource{
        .{ .tag = "BDHb".*, .id = 0, .name = "", .body = "" },
        .{ .tag = "icl8".*, .id = -1, .name = "member.vi", .body = "12345" },
        .{ .tag = "icl8".*, .id = 7, .name = "", .body = "6789" },
    };
    const many = try write(gpa, .llb, &resources);
    defer gpa.free(many);
    const image = try read(gpa, many);
    defer gpa.free(image.resources);
    try std.testing.expectEqual(Kind.llb, image.kind);
    for (resources, image.resources) |want, got| {
        try std.testing.expectEqualStrings(&want.tag, &got.tag);
        try std.testing.expectEqual(want.id, got.id);
        try std.testing.expectEqualStrings(want.name, got.name);
        try std.testing.expectEqualStrings(want.body, got.body);
    }
}
