const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const heap = internal.section.heap;
const parse = internal.container.parse;
const Doc = lw.Doc;
const Table = lw.Table;
const gpa = testing.allocator;

pub const Section = struct { tag: *const [4]u8, id: i32 = 0, name: ?[]const u8 = null, payload: []const u8 };

pub const Image = struct {
    sections: []const Section,
    copy: ?[parse.header_len]u8 = null,
    reserved: [3]u32 = parse.info.reserved_words,
    gap: ?[]const u8 = null,
    trailing: []const u8 = "",
    word16: u32 = 0,

    pub fn build(img: Image) ![]u8 {
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(gpa);
        try out.appendNTimes(gpa, 0, parse.header_len);
        const rels = try gpa.alloc(u32, img.sections.len);
        defer gpa.free(rels);
        for (img.sections, 0..) |s, i| {
            rels[i] = @intCast(out.items.len - parse.data_offset);
            try be(&out, @intCast(s.payload.len));
            try out.appendSlice(gpa, s.payload);
            if (i == 0 and img.gap != null) try out.appendSlice(gpa, img.gap.?) else try out.appendNTimes(gpa, 0, parse.padLen(out.items.len));
        }
        const info_offset = out.items.len;
        try out.appendNTimes(gpa, 0, parse.header_len);
        for (img.reserved) |w| try be(&out, w);
        try be(&out, parse.info.block_list);
        const name_rel_at = out.items.len;
        try be(&out, 0);
        var tags: std.ArrayList([4]u8) = .empty;
        defer tags.deinit(gpa);
        for (img.sections) |s| if (tags.items.len == 0 or !std.mem.eql(u8, &tags.items[tags.items.len - 1], s.tag)) try tags.append(gpa, s.tag.*);
        try be(&out, @intCast(tags.items.len - 1));
        var desc_rel: u32 = @intCast(parse.word + tags.items.len * parse.block_entry.size);
        for (tags.items) |t| {
            var n: u32 = 0;
            for (img.sections) |s| n += @intFromBool(std.mem.eql(u8, s.tag, &t));
            try out.appendSlice(gpa, &t);
            try be(&out, n - 1);
            try be(&out, desc_rel);
            desc_rel += n * parse.descriptor.size;
        }
        var name_at: u32 = 0;
        for (img.sections, 0..) |s, i| {
            try be(&out, @bitCast(s.id));
            if (s.name) |n| {
                try be(&out, name_at);
                name_at += @intCast(1 + n.len);
            } else try be(&out, parse.unnamed);
            try be(&out, 0);
            try be(&out, rels[i]);
            try be(&out, img.word16);
        }
        std.mem.writeInt(u32, out.items[name_rel_at..][0..4], @intCast(out.items.len - info_offset), .big);
        for (img.sections) |s| if (s.name) |n| {
            try out.append(gpa, @intCast(n.len));
            try out.appendSlice(gpa, n);
        };
        const info_size = out.items.len - info_offset;
        try out.appendSlice(gpa, img.trailing);
        const h = out.items[0..parse.header_len];
        @memcpy(h[0..parse.magic.len], parse.magic);
        std.mem.writeInt(u16, h[parse.header.format..][0..2], 3, .big);
        @memcpy(h[parse.header.kind..][0..4], "LVIN");
        @memcpy(h[parse.header.creator..][0..4], "LBVW");
        std.mem.writeInt(u32, h[parse.header.info_offset..][0..4], @intCast(info_offset), .big);
        std.mem.writeInt(u32, h[parse.header.info_size..][0..4], @intCast(info_size), .big);
        std.mem.writeInt(u32, h[parse.header.data_offset..][0..4], parse.data_offset, .big);
        std.mem.writeInt(u32, h[parse.header.data_size..][0..4], @intCast(info_offset - parse.data_offset), .big);
        @memcpy(out.items[info_offset..][0..parse.header_len], &(img.copy orelse h.*));
        return out.toOwnedSlice(gpa);
    }
};

pub fn be(out: *std.ArrayList(u8), v: u32) !void {
    var w: [4]u8 = undefined;
    std.mem.writeInt(u32, &w, v, .big);
    try out.appendSlice(gpa, &w);
}

pub fn heapBody(records: []const u8) ![]u8 {
    const body = try gpa.alloc(u8, heap.length_word + records.len);
    std.mem.writeInt(u32, body[0..4], @intCast(records.len), .big);
    @memcpy(body[4..], records);
    return body;
}

pub fn catalogText(s: lw.fields.Span.Catalog) []const u8 {
    return lw.catalog.pool()[s.at..][0..s.len];
}

pub fn fieldOf(t: Table, name: []const u8) lw.fields.Optional(u16) {
    return .from(lw.schema.fieldIndex(t, name));
}

pub fn parseBytes(bytes: []const u8) !*Doc {
    var d: ?*Doc = null;
    try testing.expectEqual(lw.Edit.Status.ok, internal.c.lw_parse(bytes.ptr, bytes.len, &d));
    return d.?;
}

pub fn emitted(d: *const Doc, form: lw.Doc.EmitForm) ![]u8 {
    var len: usize = 0;
    try testing.expectEqual(lw.Edit.Status.buffer_too_small, internal.c.lw_emit(d, form, null, 0, &len));
    const out = try gpa.alloc(u8, len);
    errdefer gpa.free(out);
    try testing.expectEqual(lw.Edit.Status.ok, internal.c.lw_emit(d, form, out.ptr, out.len, &len));
    return out;
}

pub fn expectRoundTrip(bytes: []const u8) !*Doc {
    const d = try parseBytes(bytes);
    errdefer d.release();
    const back = try emitted(d, .inflated);
    defer gpa.free(back);
    try testing.expectEqualSlices(u8, bytes, back);
    return d;
}

pub const all_forms = [_]u8{
    0x10, 0x53, 0x02, 0xfe, 0x01, 0x23, 0xfd, 0x00, 0x05,
    0x24, 0x01, 0x7f, 0x44, 0x02, 0x12, 0x34, 0x65, 0x03,
    0x01, 0x02, 0x03, 0x86, 0x04, 0x01, 0x02, 0x03, 0x04,
    0x04, 0x05, 0xe5, 0x06, 0x05, 0x07, 0xc4, 0x2d, 0x02,
    0xaa, 0xbb, 0xc4, 0x22, 0xff, 0x00, 0x01, 0xcc, 0xc5,
    0x10, 0xff, 0x00, 0xff,
} ++ @as([255]u8, @splat(0xdd)) ++ [_]u8{
    0xc6, 0x11, 0xfe, 0x00, 0x00, 0x01, 0x00,
} ++ @as([256]u8, @splat(0xee)) ++ [_]u8{
    0x14, 0x19, 0x01,
    0xfd, 0x00, 0x07,
    0x15, 0x4f, 0x01,
    0xfd, 0x80, 0x00,
    0x00, 0x00, 0x00,
    0x09, 0x16, 0x50,
    0x01, 0xfd, 0x80,
    0x00, 0x00, 0x01,
    0x00, 0x00, 0x11,
    0x2b, 0x02, 0xfb,
    0x00, 0x01, 0x00,
    0x02, 0x12, 0x30,
    0x03, 0xfe, 0x00,
    0x01, 0xfd, 0x00,
    0x02, 0xfd, 0x80,
    0x00, 0x00, 0x02,
    0x00, 0x00, 0x10,
    0x31, 0x00, 0xfb,
    0x08, 0x31, 0x0a,
    0x30, 0x09, 0x2b,
    0x00, 0x00, 0x10,
    0x77, 0x1d, 0x01,
    0x10, 0x60, 0x02,
    0xfe, 0x00, 0x09,
    0xfd, 0x80, 0x00,
    0x00, 0x00, 0x00,
    0x0b, 0x08, 0x60,
    0x10, 0x19, 0x02,
    0xfe, 0x01, 0xf4,
    0xfa, 0x00, 0x03,
    0x08, 0x19, 0x08,
    0x53,
};

pub fn expectStored(d: *const lw.Doc, bytes: []const u8) !void {
    const back = try d.emit(gpa, .stored);
    defer gpa.free(back);
    try testing.expectEqualSlices(u8, bytes, back);
}
