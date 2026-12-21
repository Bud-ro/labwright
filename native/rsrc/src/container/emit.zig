const std = @import("std");
const api = @import("../api.zig");
const schema = @import("../schema.zig");
const rules = @import("../rules.zig");
const doc_file = @import("../doc.zig");
const heap = @import("../section/heap.zig");
const zlib = @import("zlib.zig");
const parse = @import("parse.zig");
const adopt = @import("../section/adopt.zig");
const types = @import("../section/types.zig");
const Doc = doc_file.Doc;
const Table = api.Table;
const Span = api.Span;
const FieldType = @import("../labwright_rsrc.zig").FieldType;
const Rule = rules.Rule;
const gpa = doc_file.gpa;

pub const Form = api.EmitForm;

pub const Error = error{ OutOfMemory, TooLarge, Damaged };

const word = parse.word;
const info_head = parse.info.entries;

const Deviations = struct {
    file: [rules.rule_count]?Span = @splat(null),
    gap: []?Span = &.{},
    word8: []?Span = &.{},
    word16: []?Span = &.{},
    heap_length: []?Span = &.{},
    overrides: doc_file.Overrides = .empty,

    fn init(doc: *const Doc) error{OutOfMemory}!Deviations {
        var d: Deviations = .{};
        errdefer d.deinit();
        const sections = doc.count(.section);
        d.gap = try nones(sections);
        d.word8 = try nones(sections);
        d.word16 = try nones(sections);
        d.heap_length = try nones(doc.count(.heap));
        for (doc.get(.deviation), 0..) |dev, i| {
            const row = dev.row.index();
            const bytes: Span = .of(dev.bytes);
            switch (dev.rule) {
                .section_gap => d.gap[row] = bytes,
                .descriptor_word8 => d.word8[row] = bytes,
                .descriptor_word16 => d.word16[row] = bytes,
                .heap_length => d.heap_length[row] = bytes,
                .header_copy, .reserved_words, .data_size, .data_lead, .trailing_bytes => d.file[@backingInt(dev.rule)] = bytes,
                else => try d.overrides.put(gpa, doc_file.overrideKey(dev.rule, row), .{ .span = bytes, .row = @intCast(i) }),
            }
        }
        return d;
    }

    fn nones(n: usize) error{OutOfMemory}![]?Span {
        const s = try gpa.alloc(?Span, n);
        @memset(s, null);
        return s;
    }

    fn deinit(d: *Deviations) void {
        gpa.free(d.gap);
        gpa.free(d.word8);
        gpa.free(d.word16);
        gpa.free(d.heap_length);
        d.overrides.deinit(gpa);
    }
};

const Payload = struct { len: u64 = 0, owned: ?[]u8 = null };

pub const Plan = struct {
    doc: *const Doc,
    form: Form,
    devs: Deviations,
    payloads: []Payload,
    data_order: []u32,
    name_offsets: []u32,
    blocks: u32,
    info_offset: u64,
    info_size: u64,
    total: u64,

    pub fn deinit(p: *Plan) void {
        for (p.payloads) |pl| if (pl.owned) |o| gpa.free(o);
        gpa.free(p.payloads);
        gpa.free(p.data_order);
        gpa.free(p.name_offsets);
        p.devs.deinit();
    }

    fn devFile(p: *const Plan, rule: Rule) ?[]const u8 {
        const span = p.devs.file[@backingInt(rule)] orelse return null;
        return p.doc.bytesOf(span);
    }
};

pub fn plan(doc: *const Doc, form: Form) Error!Plan {
    const sections = doc.get(.section);
    var devs = try Deviations.init(doc);
    errdefer devs.deinit();
    const payloads = try gpa.alloc(Payload, sections.len);
    @memset(payloads, .{});
    errdefer {
        for (payloads) |pl| if (pl.owned) |o| gpa.free(o);
        gpa.free(payloads);
    }
    const data_order = try gpa.alloc(u32, sections.len);
    errdefer gpa.free(data_order);
    const name_offsets = try gpa.alloc(u32, sections.len);
    errdefer gpa.free(name_offsets);

    var deflater: zlib.Deflater = .{};
    defer deflater.deinit();
    var scopes: std.ArrayList(u32) = .empty;
    defer scopes.deinit(gpa);
    for (sections, 0..) |s, r| {
        data_order[s.data_order] = @intCast(r);
        payloads[r] = try payloadOf(doc, form, s, &devs, &deflater, &scopes);
    }

    var named: usize = 0;
    for (sections) |s| {
        if (s.name_order != .none) named += 1;
    }
    const by_name = try gpa.alloc(u32, named);
    defer gpa.free(by_name);
    for (sections, 0..) |s, r| {
        name_offsets[r] = parse.unnamed;
        if (s.name_order.value()) |order| by_name[order] = @intCast(r);
    }
    var names_len: u64 = 0;
    for (by_name) |r| {
        name_offsets[r] = @intCast(names_len);
        names_len += 1 + sections[r].name.len;
    }

    var blocks: u32 = 0;
    for (sections, 0..) |s, r| {
        if (r == 0 or sections[r - 1].tag != s.tag) blocks += 1;
    }

    var pos: u64 = parse.data_offset;
    if (devs.file[@backingInt(Rule.data_lead)]) |lead| pos += lead.len;
    for (data_order) |r| {
        pos += word + payloads[r].len;
        pos += if (devs.gap[r]) |gap| gap.len else parse.padLen(@intCast(pos));
    }
    const info_offset = pos;
    const info_size: u64 = info_head + @as(u64, blocks) * parse.block_entry.size + sections.len * parse.descriptor.size + names_len;
    var total = info_offset + info_size;
    if (devs.file[@backingInt(Rule.trailing_bytes)]) |t| total += t.len;
    if (total > std.math.maxInt(u32)) return error.TooLarge;
    return .{ .doc = doc, .form = form, .devs = devs, .payloads = payloads, .data_order = data_order, .name_offsets = name_offsets, .blocks = blocks, .info_offset = info_offset, .info_size = info_size, .total = total };
}

fn payloadOf(doc: *const Doc, form: Form, s: api.Section, devs: *const Deviations, deflater: *zlib.Deflater, scopes: *std.ArrayList(u32)) Error!Payload {
    const compress = form == .stored and s.compressed.set;
    if (adopt.isAdopted(s.body_table)) {
        var out: adopt.Out = .{};
        errdefer out.deinit(gpa);
        const tb = types.Tables.ofDoc(doc, &devs.overrides);
        adopt.encode(&tb, s.body_table, s.body.index(), &out) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Invalid => return error.Damaged,
        };
        const body = try out.toOwnedSlice(gpa);
        if (!compress) return .{ .len = body.len, .owned = body };
        defer gpa.free(body);
        const env = try deflater.envelope(gpa, body);
        return .{ .len = env.len, .owned = env };
    }
    switch (s.body_table) {
        .heap => {
            const h = s.body.at(doc.get(.heap));
            const records = h.records.of(doc.get(.record));
            const len = heap.bodyLen(records, doc.get(.item), h.rest.len);
            if (!compress) return .{ .len = len };
            const body = try gpa.alloc(u8, len);
            defer gpa.free(body);
            try writeHeap(doc, s.body.index(), body, devs, scopes);
            const env = try deflater.envelope(gpa, body);
            return .{ .len = env.len, .owned = env };
        },
        .file => {
            const inner = doc.inner(s.body.index()).?;
            var p = try plan(inner, form);
            defer p.deinit();
            const body = try gpa.alloc(u8, @intCast(p.total));
            errdefer gpa.free(body);
            try write(&p, body);
            if (!compress) return .{ .len = body.len, .owned = body };
            defer gpa.free(body);
            const env = try deflater.envelope(gpa, body);
            return .{ .len = env.len, .owned = env };
        },
        else => {
            const bytes = doc.bytesOf(s.body.at(doc.get(.@"opaque")).bytes);
            if (!compress) return .{ .len = bytes.len };
            const env = try deflater.envelope(gpa, bytes);
            return .{ .len = env.len, .owned = env };
        },
    }
}

fn writeHeap(doc: *const Doc, row: u32, out: []u8, devs: *const Deviations, scopes: *std.ArrayList(u32)) error{OutOfMemory}!void {
    const h = doc.get(.heap)[row];
    const records = h.records.of(doc.get(.record));
    const length = if (devs.heap_length[row]) |span| doc.bytesOf(span) else null;
    try heap.writeBody(out, h.records.first.index(), records, doc.get(.item), doc.poolBytes(), doc.bytesOf(h.rest), length, scopes);
}

fn put32(out: []u8, at: usize, v: u64) void {
    std.mem.writeInt(u32, out[at..][0..4], @intCast(v), .big);
}

pub fn write(p: *const Plan, out: []u8) error{OutOfMemory}!void {
    const doc = p.doc;
    const sections = doc.get(.section);
    const file = doc.get(.file)[0];
    @memcpy(out[0..parse.magic.len], parse.magic);
    std.mem.writeInt(u16, out[parse.header.format..][0..2], file.format, .big);
    put32(out, parse.header.kind, @backingInt(file.kind));
    put32(out, parse.header.creator, @backingInt(file.creator));
    put32(out, parse.header.info_offset, p.info_offset);
    put32(out, parse.header.info_size, p.info_size);
    put32(out, parse.header.data_offset, parse.data_offset);
    if (p.devFile(.data_size)) |d| @memcpy(out[parse.header.data_size..][0..word], d) else put32(out, parse.header.data_size, p.info_offset - parse.data_offset);

    var scopes: std.ArrayList(u32) = .empty;
    defer scopes.deinit(gpa);
    const sec_rels = try gpa.alloc(u32, sections.len);
    defer gpa.free(sec_rels);
    var pos: usize = parse.data_offset;
    if (p.devFile(.data_lead)) |lead| {
        @memcpy(out[pos..][0..lead.len], lead);
        pos += lead.len;
    }
    for (p.data_order) |r| {
        sec_rels[r] = @intCast(pos - parse.data_offset);
        const pl = p.payloads[r];
        put32(out, pos, pl.len);
        pos += word;
        const dst = out[pos..][0..@intCast(pl.len)];
        if (pl.owned) |o| {
            @memcpy(dst, o);
        } else {
            const s = sections[r];
            switch (s.body_table) {
                .heap => try writeHeap(doc, s.body.index(), dst, &p.devs, &scopes),
                else => @memcpy(dst, doc.bytesOf(s.body.at(doc.get(.@"opaque")).bytes)),
            }
        }
        pos += dst.len;
        if (p.devs.gap[r]) |gap| {
            @memcpy(out[pos..][0..gap.len], doc.bytesOf(gap));
            pos += gap.len;
        } else {
            const pad = parse.padLen(pos);
            @memset(out[pos..][0..pad], 0);
            pos += pad;
        }
    }

    const info = out[pos..];
    if (p.devFile(.header_copy)) |copy| @memcpy(info[0..parse.header_len], copy) else @memcpy(info[0..parse.header_len], out[0..parse.header_len]);
    if (p.devFile(.reserved_words)) |reserved| {
        @memcpy(info[parse.info.reserved..][0..rules.reserved_len], reserved);
    } else {
        for (parse.info.reserved_words, 0..) |w, i| put32(info, parse.info.reserved + i * word, w);
    }
    put32(info, parse.info.block_list_rel, parse.info.block_list);
    const descriptors_at: usize = info_head + @as(usize, p.blocks) * parse.block_entry.size;
    const names_at = descriptors_at + sections.len * parse.descriptor.size;
    put32(info, parse.info.name_table_rel, names_at);
    put32(info, parse.info.block_list, p.blocks - 1);
    var block: usize = 0;
    var r: usize = 0;
    while (r < sections.len) {
        var n: usize = 1;
        while (r + n < sections.len and sections[r + n].tag == sections[r].tag) n += 1;
        const entry = info_head + block * parse.block_entry.size;
        put32(info, entry + parse.block_entry.tag, @backingInt(sections[r].tag));
        put32(info, entry + parse.block_entry.count_minus1, n - 1);
        put32(info, entry + parse.block_entry.desc_rel, descriptors_at + r * parse.descriptor.size - parse.info.block_list);
        block += 1;
        r += n;
    }
    for (sections, 0..) |s, i| {
        const d = info[descriptors_at + i * parse.descriptor.size ..][0..parse.descriptor.size];
        put32(d, parse.descriptor.id, @as(u32, @bitCast(s.id)));
        put32(d, parse.descriptor.name_offset, p.name_offsets[i]);
        if (p.devs.word8[i]) |w| @memcpy(d[parse.descriptor.word8..][0..word], doc.bytesOf(w)) else put32(d, parse.descriptor.word8, 0);
        put32(d, parse.descriptor.sec_rel, sec_rels[i]);
        if (p.devs.word16[i]) |w| @memcpy(d[parse.descriptor.word16..][0..word], doc.bytesOf(w)) else put32(d, parse.descriptor.word16, 0);
    }
    for (sections, 0..) |s, i| {
        if (s.name_order == .none) continue;
        const name_at = names_at + p.name_offsets[i];
        info[name_at] = @intCast(s.name.len);
        @memcpy(info[name_at + 1 ..][0..s.name.len], doc.bytesOf(s.name));
    }
    if (p.devFile(.trailing_bytes)) |t| @memcpy(info[@intCast(p.info_size)..][0..t.len], t);
}

const Extents = std.ArrayList(api.Extent);

fn extent(list: *Extents, table: Table, row: u32, at: u64, len: u64) error{OutOfMemory}!void {
    try list.append(gpa, .{ .table = table, .field_index = .none, .row = .of(row), .at = @intCast(at), .len = @intCast(len) });
}

fn fieldExtent(list: *Extents, table: Table, row: u32, comptime name: []const u8, at: u64, len: u64) error{OutOfMemory}!void {
    try list.append(gpa, .{ .table = table, .field_index = .from(schema.fieldIndex(table, name)), .row = .of(row), .at = @intCast(at), .len = @intCast(len) });
}

fn fieldRank(field: api.Optional(u16)) u32 {
    return if (field.value()) |f| @as(u32, f) + 1 else 0;
}

const Depths = [Table.count]u8;

fn deepen(depths: *Depths, owner: usize, f: FieldType, refers: u16) bool {
    const holds = f == .rows or (f == .row and owner < Table.stored_count and refers != Table.section.id());
    if (!holds or refers >= Table.count or refers == owner) return false;
    if (depths[refers] > depths[owner] or depths[owner] >= Table.count) return false;
    depths[refers] = depths[owner] + 1;
    return true;
}

fn ownerDepths() Depths {
    var depths: Depths = @splat(0);
    var changed = true;
    while (changed) {
        changed = false;
        for (0..Table.count) |t| {
            const info = schema.describe(@fromBackingInt(@as(u16, @intCast(t))));
            for (info.fields[0..info.field_count]) |f| {
                if (deepen(&depths, t, f.type, f.refers)) changed = true;
                for (if (f.cases) |cs| cs[0..f.case_count] else &.{}) |k| if (deepen(&depths, t, k.type, k.refers)) {
                    changed = true;
                };
            }
        }
    }
    return depths;
}

fn before(depths: *const Depths, a: api.Extent, b: api.Extent) bool {
    if (a.at != b.at) return a.at < b.at;
    if (a.len != b.len) return a.len > b.len;
    if (a.field_index != b.field_index and (a.field_index == .none or b.field_index == .none)) return fieldRank(a.field_index) < fieldRank(b.field_index);
    if (depths[a.table.id()] != depths[b.table.id()]) return depths[a.table.id()] < depths[b.table.id()];
    if (a.table != b.table) return a.table.id() < b.table.id();
    if (a.row != b.row) return a.row.index() < b.row.index();
    return fieldRank(a.field_index) < fieldRank(b.field_index);
}

pub fn bodyLengths(doc: *const Doc) Error![]u32 {
    var p = try plan(doc, .inflated);
    defer p.deinit();
    const out = try gpa.alloc(u32, p.payloads.len);
    for (out, p.payloads) |*o, pl| o.* = @intCast(pl.len);
    return out;
}

pub fn extents(doc: *const Doc) Error![]api.Extent {
    var p = try plan(doc, .inflated);
    defer p.deinit();
    var list: Extents = .empty;
    errdefer list.deinit(gpa);
    const sections = doc.get(.section);
    var dev_rows: [rules.rule_count]?u32 = @splat(null);
    const gaps = try gpa.alloc(?u32, sections.len);
    defer gpa.free(gaps);
    @memset(gaps, null);
    const word8 = try gpa.alloc(?u32, sections.len);
    defer gpa.free(word8);
    @memset(word8, null);
    const word16 = try gpa.alloc(?u32, sections.len);
    defer gpa.free(word16);
    @memset(word16, null);
    const heap_length = try gpa.alloc(?u32, doc.count(.heap));
    defer gpa.free(heap_length);
    @memset(heap_length, null);
    for (doc.get(.deviation), 0..) |dev, i| {
        const at: u32 = @intCast(i);
        const row = dev.row.index();
        switch (dev.rule) {
            .section_gap => gaps[row] = at,
            .descriptor_word8 => word8[row] = at,
            .descriptor_word16 => word16[row] = at,
            .heap_length => heap_length[row] = at,
            .header_copy, .reserved_words, .data_size, .data_lead, .trailing_bytes => dev_rows[@backingInt(dev.rule)] = at,
            else => {},
        }
    }
    try extent(&list, .file, 0, 0, p.total);
    try fieldExtent(&list, .file, 0, "format", parse.header.format, @sizeOf(u16));
    try fieldExtent(&list, .file, 0, "kind", parse.header.kind, word);
    try fieldExtent(&list, .file, 0, "creator", parse.header.creator, word);
    if (dev_rows[@backingInt(Rule.data_size)]) |row| try extent(&list, .deviation, row, parse.header.data_size, word);
    var pos: u64 = parse.data_offset;
    if (p.devs.file[@backingInt(Rule.data_lead)]) |lead| {
        try extent(&list, .deviation, dev_rows[@backingInt(Rule.data_lead)].?, pos, lead.len);
        pos += lead.len;
    }
    const sec_at = try gpa.alloc(u64, sections.len);
    defer gpa.free(sec_at);
    const tb = types.Tables.ofDoc(doc, &p.devs.overrides);
    var scopes: std.ArrayList(u32) = .empty;
    defer scopes.deinit(gpa);
    for (p.data_order) |r| {
        const s = sections[r];
        const len = p.payloads[r].len;
        sec_at[r] = pos;
        try extent(&list, .section, @intCast(r), pos, word + len);
        const body = pos + word;
        const row = s.body.index();
        switch (s.body_table) {
            .heap => try heapExtents(doc, row, body, heap_length[row], &list, &scopes),
            .@"opaque" => {
                try extent(&list, .@"opaque", row, body, len);
                if (len != 0) try fieldExtent(&list, .@"opaque", row, "bytes", body, len);
            },
            .file => {},
            else => if (adopt.isAdopted(s.body_table)) {
                var out: adopt.Out = .{ .marks = &list, .base = @intCast(body) };
                defer out.deinit(gpa);
                adopt.encode(&tb, s.body_table, row, &out) catch |e| switch (e) {
                    error.OutOfMemory => return error.OutOfMemory,
                    error.Invalid => return error.Damaged,
                };
            },
        }
        pos = body + len;
        if (p.devs.gap[r]) |gap| {
            try extent(&list, .deviation, gaps[r].?, pos, gap.len);
            pos += gap.len;
        } else pos += parse.padLen(@intCast(pos));
    }
    const info = pos;
    if (dev_rows[@backingInt(Rule.header_copy)]) |row| try extent(&list, .deviation, row, info, parse.header_len);
    if (dev_rows[@backingInt(Rule.reserved_words)]) |row| try extent(&list, .deviation, row, info + parse.info.reserved, rules.reserved_len);
    const descriptors_at: u64 = info + info_head + @as(u64, p.blocks) * parse.block_entry.size;
    const names_at = descriptors_at + sections.len * parse.descriptor.size;
    var block: u64 = 0;
    for (sections, 0..) |s, i| {
        if (i != 0 and sections[i - 1].tag != s.tag) block += 1;
        const d = descriptors_at + i * parse.descriptor.size;
        try fieldExtent(&list, .section, @intCast(i), "tag", info + info_head + block * parse.block_entry.size + parse.block_entry.tag, word);
        try fieldExtent(&list, .section, @intCast(i), "id", d + parse.descriptor.id, word);
        if (s.name.len != 0) try fieldExtent(&list, .section, @intCast(i), "name", names_at + p.name_offsets[i] + 1, s.name.len);
        if (word8[i]) |row| try extent(&list, .deviation, row, d + parse.descriptor.word8, word);
        if (word16[i]) |row| try extent(&list, .deviation, row, d + parse.descriptor.word16, word);
    }
    if (p.devs.file[@backingInt(Rule.trailing_bytes)]) |t| try extent(&list, .deviation, dev_rows[@backingInt(Rule.trailing_bytes)].?, info + p.info_size, t.len);
    const depths = ownerDepths();
    std.mem.sort(api.Extent, list.items, &depths, before);
    return list.toOwnedSlice(gpa);
}

fn heapExtents(doc: *const Doc, row: u32, body: u64, length_dev: ?u32, list: *Extents, scopes: *std.ArrayList(u32)) error{OutOfMemory}!void {
    const h = doc.get(.heap)[row];
    const records = h.records.of(doc.get(.record));
    const items = doc.get(.item);
    const len = heap.bodyLen(records, items, h.rest.len);
    try extent(list, .heap, row, body, len);
    if (h.rest.len != 0) try fieldExtent(list, .heap, row, "rest", body + len - h.rest.len, h.rest.len);
    if (length_dev) |dev| try extent(list, .deviation, dev, body, heap.length_word);
    try heap.recordExtents(list, records, h.records.first.index(), items, body + heap.length_word, scopes);
}
