const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const api = lw.api;
const heap = internal.section.heap;
const Doc = lw.Doc;
const gpa = testing.allocator;
const cat = internal.catalog.classes;
const structures = internal.derive.structures;
const DiagramClass = cat.DiagramClass;
const none = lw.schema.none;
const rsrc = @import("rsrc.zig");

const object_id = 0x01;
const close_lead = 0x08;
const open_lead = 0x10;
const reference_lead = 0x14;
const counted_lead = 0xc4;
const number_tag = 0xfe;
const oid_tag = 0xfd;
const bounds_opcode = 0x2d;
const page_shift = 8;
const nibble_shift = 4;
const attribute_low = 4;
const group_item = [_]u8{ 0x01, number_tag, 0x00, 0x00 };

fn raw(id: anytype) u16 {
    return if (@typeInfo(@TypeOf(id)) == .@"enum") @backingInt(id) else id;
}

pub const H = struct {
    b: std.ArrayList(u8) = .empty,

    pub fn deinit(h: *H) void {
        h.b.deinit(gpa);
    }

    pub fn put(h: *H, bytes: []const u8) !void {
        try h.b.appendSlice(gpa, bytes);
    }

    pub fn open(h: *H, class_code: anytype, oid: u16) !void {
        const code = raw(class_code);
        try h.put(&.{ open_lead, object_id, 0x02, number_tag, @truncate(code >> 8), @truncate(code), oid_tag, @truncate(oid >> 8), @truncate(oid) });
    }

    pub fn close(h: *H, id: anytype) !void {
        try h.put(&.{ close_lead, @intCast(raw(id)) });
    }

    pub fn end(h: *H) !void {
        try h.close(object_id);
    }

    pub fn group(h: *H, id: anytype) !void {
        try h.put(&.{ open_lead, @intCast(raw(id)) });
        try h.put(&group_item);
    }

    pub fn number(h: *H, attribute: anytype, width: u8, value: u32) !void {
        const id = raw(attribute);
        const nibble: u8 = width * 2;
        try h.put(&.{ nibble << nibble_shift | (attribute_low + @as(u8, @truncate(id >> page_shift))), @truncate(id) });
        var k = width;
        while (k > 0) {
            k -= 1;
            try h.b.append(gpa, @truncate(value >> @intCast(8 * k)));
        }
    }

    pub fn counted(h: *H, attribute: anytype, payload: []const u8) !void {
        const id = raw(attribute);
        try h.put(&.{ counted_lead + @as(u8, @truncate(id >> page_shift)), @truncate(id) });
        if (payload.len <= heap.LengthWidth.max_byte) {
            try h.put(&.{@intCast(payload.len)});
        } else {
            var len: [2]u8 = undefined;
            std.mem.writeInt(u16, &len, @intCast(payload.len), .big);
            try h.put(&.{heap.LengthWidth.half_marker});
            try h.put(&len);
        }
        try h.put(payload);
    }

    pub fn opcode(h: *H, op: anytype, payload: []const u8) !void {
        try h.put(&.{ counted_lead, @intCast(raw(op)), @intCast(payload.len) });
        try h.put(payload);
    }

    pub fn rect(h: *H, id: ?cat.AttributeId, top: i16, left: i16, bottom: i16, right: i16) !void {
        var p: [8]u8 = undefined;
        std.mem.writeInt(i16, p[0..2], top, .big);
        std.mem.writeInt(i16, p[2..4], left, .big);
        std.mem.writeInt(i16, p[4..6], bottom, .big);
        std.mem.writeInt(i16, p[6..8], right, .big);
        if (id) |x| try h.counted(x, &p) else try h.opcode(bounds_opcode, &p);
    }

    pub fn ref(h: *H, reference: anytype, oid: u16) !void {
        const id = raw(reference);
        try h.put(&.{ reference_lead + @as(u8, @truncate(id >> page_shift)), @truncate(id), 0x01, oid_tag, @truncate(oid >> 8), @truncate(oid) });
    }

    pub fn holder(h: *H, oid: u16, terminal: u16, flags: u32, top: i16, left: i16) !void {
        try h.open(DiagramClass.terminal_holder, oid);
        try h.number(obj_flags, 4, flags);
        try h.ref(cat.ReferenceId.dcoRef, terminal);
        try h.open(primitive_terminal, terminal);
        try h.rect(cat.AttributeId.termBounds, top, left, top + 8, left + 8);
        try h.ref(cat.ReferenceId.childRef, oid);
        try h.end();
        try h.end();
    }
};

pub const obj_flags = 0x0cb;
pub const primitive_terminal = 0x30;
pub const sink = 0x8000;
pub const add_id = 1050;
pub const signal_dbl = 0x10a;
pub const route_right = 0x08;

pub fn image(bd: []const u8, fp: ?[]const u8) !*Doc {
    const body = try rsrc.heapBody(bd);
    defer gpa.free(body);
    var sections: [2]rsrc.Section = undefined;
    sections[0] = .{ .tag = "BDHb", .payload = body };
    var n: usize = 1;
    var panel: ?[]u8 = null;
    defer if (panel) |p| gpa.free(p);
    if (fp) |f| {
        panel = try rsrc.heapBody(f);
        sections[1] = .{ .tag = "FPHb", .payload = panel.? };
        n = 2;
    }
    const bytes = try (rsrc.Image{ .sections = sections[0..n] }).build();
    defer gpa.free(bytes);
    return rsrc.parseBytes(bytes);
}

pub fn twoPrimitives(h: *H) !void {
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.primitive, 10);
    try h.rect(null, 0, 0, 32, 32);
    try h.number(cat.AttributeId.primResID, 2, add_id);
    try h.holder(11, 12, sink, 2, 0);
    try h.holder(13, 14, 0, 2, 24);
    try h.end();
    try h.open(DiagramClass.primitive, 30);
    try h.rect(null, 0, 100, 32, 132);
    try h.holder(31, 32, sink, 2, 0);
    try h.end();
    try h.open(DiagramClass.signal, 20);
    try h.ref(cat.ReferenceId.childRef, 13);
    try h.ref(cat.ReferenceId.childRef, 31);
    try h.number(cat.AttributeId.lastSignalKind, 2, signal_dbl);
    try h.counted(cat.AttributeId.compressedWireTable, &.{ 2, route_right });
    try h.end();
}

pub fn caseStructure(h: *H) !void {
    try h.open(DiagramClass.case_structure, 50);
    try h.rect(null, 0, 0, 100, 100);
    try h.number(cat.AttributeId.dIdx, 1, 1);
    try h.number(cat.AttributeId.selectDefaultCase, 1, structures.no_default_frame);
    try h.group(cat.ListId.selector_range_list);
    try h.group(0x19);
    try h.number(0x023, 1, 0);
    try h.close(0x19);
    try h.group(0x19);
    try h.number(0x01f, 1, 0xff);
    try h.number(0x020, 1, 5);
    try h.number(0x021, 1, 1);
    try h.number(0x022, 1, 1);
    try h.number(0x023, 1, 1);
    try h.close(0x19);
    try h.close(cat.ListId.selector_range_list);
    try h.open(DiagramClass.frame, 51);
    try h.open(DiagramClass.primitive, 53);
    try h.rect(null, 10, 10, 42, 42);
    try h.end();
    try h.end();
    try h.open(DiagramClass.frame, 52);
    try h.open(DiagramClass.primitive, 54);
    try h.rect(null, 10, 10, 42, 42);
    try h.end();
    try h.end();
    try h.end();
}

pub const type_desc_index = 0x13a;

pub fn terminalByOid(ts: []const api.Terminal, objects: []const lw.objects.Object, oid: u32) u32 {
    for (ts, 0..) |t, i| if (t.object.at(objects).oid == oid) return @intCast(i);
    return none;
}

pub const short_text_id = 0x022;
pub const caption_opcode = 0x22;
pub const string_opcode = 0x2e;
