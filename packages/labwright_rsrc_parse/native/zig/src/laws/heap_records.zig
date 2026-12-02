const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const bytes = lw.bytes;
const heap = lw.heap;
const spans = lw.spans;
const t = lw.tables;

pub const name = "heap_records";
pub const holds_instance_files = true;

pub const Key = enum { header, parent, reference, scope, payload, text, heaps, headers, references, texts };

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const violations = [_]Key{ .header, .parent, .reference, .scope, .payload, .text };

pub const Records = struct {
    body: []const u8,
    at: []const u32,
    len: []const u32,
    kind: []const t.HeapSpanKind,
    width: []const t.HeapValueWidth,
    header_len: []const u8,
    id: []const u16,
    object: []const t.OptionalObjectId,
    value: []const u32,
};

pub const Objects = struct {
    first: u32,
    oid: []const u32,
    class_code: []const u16,
    parent: []const t.OptionalObjectId,
    offset: []const u32,
    end: []const u32,
    refs_end: []const u32,
    refs_first: u32,
};

pub const Refs = struct {
    owner: []const t.ObjectId,
    kind: []const u16,
    target: []const u32,
};

fn valueBytes(width: t.HeapValueWidth) ?usize {
    return switch (width) {
        .flag => 0,
        .u8 => 1,
        .u16 => 2,
        .u24 => 3,
        .u32 => 4,
        .none, .f64, .text, .rect, .counted => null,
    };
}

fn bigEndian(payload: []const u8) u32 {
    return std.mem.readVarInt(u32, payload, .big);
}

fn payloadAgrees(records: Records, i: usize) bool {
    const at = records.at[i];
    const len = records.len[i];
    const header_len = records.header_len[i];
    if (header_len > len) return false;
    const payload = records.body[at + header_len .. at + len];
    const width = records.width[i];
    const value = records.value[i];
    switch (records.kind[i]) {
        .object_open, .reference => {
            const stored = valueBytes(width) orelse return false;
            return header_len == len and stored <= len and bigEndian(records.body[at + len - stored .. at + len]) == value;
        },
        .attribute => switch (width) {
            .u8, .u16, .u24, .u32 => return payload.len == valueBytes(width).? and bigEndian(payload) == value,
            .flag => return payload.len == 0 and value <= 1,
            .f64, .rect => return payload.len == heap.rect_payload_len and value == 0,
            .counted => return value == if (payload.len == 0) 0 else payload[0],
            .text => return value == 0,
            .none => return false,
        },
        .record => return switch (width) {
            .rect => payload.len == heap.rect_payload_len and value == 0,
            .none, .text => value == 0,
            else => false,
        },
        .property => return switch (width) {
            .none => value == 0,
            .u16 => payload.len > @sizeOf(u16) and bytes.be16(payload, 1) == value,
            .u32 => payload.len >= heap.typed_list.wide_item_len and bytes.be32(payload, heap.typed_list.wide_item_len - @sizeOf(u32)) == value,
            else => false,
        },
        .group_open, .group_close, .other => return width == .none and value == 0,
    }
}

pub fn check(gpa: Allocator, records: Records, objects: Objects, refs: Refs, row: *Row) Allocator.Error!void {
    const object_count = objects.oid.len;
    const refs_seen = try gpa.alloc(u32, object_count);
    defer gpa.free(refs_seen);
    @memset(refs_seen, 0);
    var scopes: std.ArrayList(t.OptionalObjectId) = .empty;
    defer scopes.deinit(gpa);
    var innermost: t.OptionalObjectId = .none;
    var next_object: usize = 0;
    for (0..records.at.len) |i| {
        const at = records.at[i];
        const kind = records.kind[i];
        const owner = records.object[i];
        if (!payloadAgrees(records, i)) row.getPtr(.payload).* += 1;
        if (kind == .object_open) {
            row.getPtr(.headers).* += 1;
            const index = next_object;
            next_object += 1;
            if (index >= object_count or @backingInt(owner) != @as(i64, objects.first) + @as(i64, @intCast(index)) or
                objects.oid[index] != records.value[i] or objects.class_code[index] != records.id[i] or objects.offset[index] != at)
            {
                row.getPtr(.header).* += 1;
                continue;
            }
            if (objects.parent[index] != innermost) row.getPtr(.parent).* += 1;
            try scopes.append(gpa, innermost);
            innermost = owner;
            continue;
        }
        if (owner != innermost) row.getPtr(.scope).* += 1;
        if (innermost != .none) {
            const index: usize = @intCast(@backingInt(innermost) - @as(i64, objects.first));
            if (index >= object_count or at < objects.offset[index] or at >= objects.end[index]) row.getPtr(.scope).* += 1;
        }
        if (spans.isGroupOpen(records.body, at)) {
            try scopes.append(gpa, innermost);
        } else if (spans.isGroupClose(records.body[at])) {
            if (scopes.pop()) |outer| innermost = outer;
        }
        if (kind != .reference) continue;
        row.getPtr(.references).* += 1;
        if (owner == .none) {
            if (innermost == .none) continue;
            row.getPtr(.reference).* += 1;
            continue;
        }
        const index: usize = @intCast(@backingInt(owner) - @as(i64, objects.first));
        if (index >= object_count) {
            row.getPtr(.reference).* += 1;
            continue;
        }
        const first = if (index == 0) objects.refs_first else objects.refs_end[index - 1];
        const ref = @as(u64, first) + refs_seen[index];
        refs_seen[index] += 1;
        if (ref >= objects.refs_end[index] or refs.kind[@intCast(ref)] != records.id[i] or refs.target[@intCast(ref)] != records.value[i] or
            @backingInt(refs.owner[@intCast(ref)]) != @backingInt(owner))
        {
            row.getPtr(.reference).* += 1;
        }
    }
    if (next_object != object_count) row.getPtr(.header).* += 1;
    for (refs_seen, 0..) |seen, index| {
        const first = if (index == 0) objects.refs_first else objects.refs_end[index - 1];
        if (objects.refs_end[index] - first != seen) row.getPtr(.reference).* += 1;
    }
}

pub fn checkTexts(doc: *const lw.Doc, row: *Row) void {
    const tables = &doc.tables;
    const texts = tables.span_text;
    const records = tables.span;
    var next_byte: u64 = 0;
    var next_span: u64 = 0;
    var text_spans: u64 = 0;
    for (texts.items(.span), texts.items(.text_at), texts.items(.text_len)) |span, at, len| {
        row.getPtr(.texts).* += 1;
        const record: u64 = @backingInt(span);
        if (record < next_span or record >= records.len or at != next_byte or next_byte + len > tables.span_strings.len) {
            row.getPtr(.text).* += 1;
            return;
        }
        next_span = record + 1;
        next_byte += len;
        const width = records.items(.width)[@intCast(record)];
        const kind = records.items(.kind)[@intCast(record)];
        const ascii = kind == .attribute and spans.isScalar(width) and spans.holdsAscii(@fromBackingInt(records.items(.id)[@intCast(record)]));
        if (width == .text) text_spans += 1 else if (!ascii) row.getPtr(.text).* += 1;
        if (kind == .attribute and !bytes.allPrintable(tables.span_strings[at..][0..len])) row.getPtr(.text).* += 1;
    }
    if (next_byte != tables.span_strings.len) row.getPtr(.text).* += 1;
    var wide: u64 = 0;
    for (records.items(.width)) |width| wide += @intFromBool(width == .text);
    if (wide != text_spans) row.getPtr(.text).* += 1;
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const heaps = tables.heap;
    const records = tables.span;
    const objects = tables.object;
    for (0..heaps.len) |heap_row| {
        row.getPtr(.heaps).* += 1;
        const first = heaps.items(.spans_first)[heap_row];
        const count = heaps.items(.spans_count)[heap_row];
        const objects_first = heaps.items(.objects_first)[heap_row];
        const objects_count = heaps.items(.objects_count)[heap_row];
        try check(vi.gpa, .{
            .body = doc.heapBody(@fromBackingInt(@intCast(heap_row))),
            .at = records.items(.bytes_at)[first..][0..count],
            .len = records.items(.bytes_len)[first..][0..count],
            .kind = records.items(.kind)[first..][0..count],
            .width = records.items(.width)[first..][0..count],
            .header_len = records.items(.header_len)[first..][0..count],
            .id = records.items(.id)[first..][0..count],
            .object = records.items(.object)[first..][0..count],
            .value = records.items(.value)[first..][0..count],
        }, .{
            .first = objects_first,
            .oid = objects.items(.oid)[objects_first..][0..objects_count],
            .class_code = objects.items(.class_code)[objects_first..][0..objects_count],
            .parent = objects.items(.parent)[objects_first..][0..objects_count],
            .offset = objects.items(.offset)[objects_first..][0..objects_count],
            .end = objects.items(.end)[objects_first..][0..objects_count],
            .refs_end = objects.items(.refs_end)[objects_first..][0..objects_count],
            .refs_first = if (objects_first == 0) 0 else objects.items(.refs_end)[objects_first - 1],
        }, .{
            .owner = tables.ref.items(.owner),
            .kind = tables.ref.items(.kind),
            .target = tables.ref.items(.target),
        }, row);
    }
    checkTexts(doc, row);
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    try common.pin(Key, report, name, paths, rows, &violations);
    const sums = common.sum(Key, rows);
    inline for (.{ Key.heaps, Key.headers, Key.references, Key.texts }) |key| {
        if (sums.get(key) == 0) report.fail(name, null, "{t}: expected some, actual 0", .{key});
    }
}

const fixture_body = [_]u8{ 0, 0, 0, 51 } ++
    [_]u8{ 0x10, 0x19, 0x02, 0xfe, 0x00, 0x7e, 0xfd, 0x00, 0x01 } ++
    [_]u8{ 0x10, 0x55, 0x01, 0xfb, 0x00, 0x02 } ++
    [_]u8{ 0x14, 0x19, 0x01, 0xfd, 0x00, 0x09 } ++
    [_]u8{ 0x10, 0x1a, 0x02, 0xfe, 0x00, 0x50, 0xfd, 0x00, 0x02 } ++
    [_]u8{ 0x24, 0x22, 'y' } ++
    [_]u8{ 0x08, 0x1a } ++
    [_]u8{ 0x08, 0x55 } ++
    [_]u8{ 0xc4, 0x22, 0x04, 'K', 'n', 'o', 'b' } ++
    [_]u8{ 0xc5, 0x29, 0x08, 0, 1, 0, 2, 0, 3, 0, 4 } ++
    [_]u8{ 0x08, 0x19 };

const Fixture = struct {
    doc: lw.Doc,
    records: Records,
    objects: Objects,
    refs: Refs,

    fn init(gpa: Allocator) !Fixture {
        const loose = [_]lw.LooseSection{.{ .tag = heap.tagWord(.block_diagram), .index = 0, .sec_rel = 0, .stored_at = 0, .stored_len = fixture_body.len, .body_at = 0, .body_len = fixture_body.len, .compressed = 0 }};
        const doc = try lw.Doc.fromSections(gpa, &fixture_body, "", &loose, .{ .spans = true });
        const tables = &doc.tables;
        return .{
            .doc = doc,
            .records = .{
                .body = doc.heapBody(@fromBackingInt(0)),
                .at = tables.span.items(.bytes_at),
                .len = tables.span.items(.bytes_len),
                .kind = tables.span.items(.kind),
                .width = tables.span.items(.width),
                .header_len = tables.span.items(.header_len),
                .id = tables.span.items(.id),
                .object = tables.span.items(.object),
                .value = tables.span.items(.value),
            },
            .objects = .{
                .first = 0,
                .oid = tables.object.items(.oid),
                .class_code = tables.object.items(.class_code),
                .parent = tables.object.items(.parent),
                .offset = tables.object.items(.offset),
                .end = tables.object.items(.end),
                .refs_end = tables.object.items(.refs_end),
                .refs_first = 0,
            },
            .refs = .{ .owner = tables.ref.items(.owner), .kind = tables.ref.items(.kind), .target = tables.ref.items(.target) },
        };
    }
};

fn poked(comptime Element: type, gpa: Allocator, column: []const Element, at: usize, value: Element) ![]Element {
    const copy = try gpa.dupe(Element, column);
    copy[at] = value;
    return copy;
}

test check {
    const gpa = std.testing.allocator;
    const fixture: Fixture = try .init(gpa);
    defer fixture.doc.deinit(gpa);
    var row: Row = empty;
    try check(gpa, fixture.records, fixture.objects, fixture.refs, &row);
    checkTexts(&fixture.doc, &row);
    var want: Row = empty;
    want.set(.headers, 2);
    want.set(.references, 1);
    want.set(.texts, 2);
    try std.testing.expectEqual(want, row);

    const reference = 2;
    const second_header = 3;
    const attribute = 4;
    const Poke = struct { key: Key, records: Records, objects: Objects };
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var records = fixture.records;
    var objects = fixture.objects;
    var pokes: std.ArrayList(Poke) = .empty;
    records.value = try poked(u32, arena, fixture.records.value, second_header, 3);
    try pokes.append(arena, .{ .key = .header, .records = records, .objects = objects });
    records = fixture.records;
    objects.parent = try poked(t.OptionalObjectId, arena, fixture.objects.parent, 1, .none);
    try pokes.append(arena, .{ .key = .parent, .records = records, .objects = objects });
    objects = fixture.objects;
    records.value = try poked(u32, arena, fixture.records.value, reference, 8);
    try pokes.append(arena, .{ .key = .reference, .records = records, .objects = objects });
    records = fixture.records;
    records.object = try poked(t.OptionalObjectId, arena, fixture.records.object, attribute, @fromBackingInt(0));
    try pokes.append(arena, .{ .key = .scope, .records = records, .objects = objects });
    records = fixture.records;
    records.header_len = try poked(u8, arena, fixture.records.header_len, attribute, 3);
    try pokes.append(arena, .{ .key = .payload, .records = records, .objects = objects });
    records = fixture.records;
    records.width = try poked(t.HeapValueWidth, arena, fixture.records.width, attribute, .u16);
    try pokes.append(arena, .{ .key = .payload, .records = records, .objects = objects });
    for (pokes.items) |poke| {
        row = empty;
        try check(gpa, poke.records, poke.objects, fixture.refs, &row);
        std.testing.expect(row.get(poke.key) != 0) catch |err| {
            std.debug.print("{t}\n", .{poke.key});
            return err;
        };
    }
}
