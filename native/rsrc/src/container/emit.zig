//! DRAFT: Writes the RSRC image that a document's stored tables describe. `plan` sizes every section body and
//! the info area, and `write` lays them out: a body is encoded from its adopted rows, its heap or its
//! inner document, or copied from its opaque bytes, and deflated again in the stored form when it was
//! compressed. The bytes of `deviation` rows are written where the file broke a rule.

const adopt = @import("../section/adopt.zig");
const heap = @import("../section/heap.zig");
const lw = @import("../labwright_rsrc.zig");
const parse = @import("parse.zig");
const rules = @import("../rules.zig");
const std = @import("std");
const storage = @import("../storage.zig");
const types = @import("../section/types.zig");
const zlib = @import("zlib.zig");
const Doc = lw.Doc;
const Rule = lw.Deviation.Rule;

const Error = lw.Doc.EmitError;

const word = parse.word;
const info_head = parse.info.entries;

const Deviations = struct {
    file: [rules.count]?u32 = @splat(null),
    gap: []?u32 = &.{},
    word8: []?u32 = &.{},
    word16: []?u32 = &.{},
    heap_length: []?u32 = &.{},
    overrides: rules.Overrides = .empty,

    fn init(doc: *const Doc) error{OutOfMemory}!Deviations {
        const gpa = doc.gpa;
        var d: Deviations = .{};
        errdefer d.deinit(gpa);
        const sections = storage.heldCount(doc, .section);
        d.gap = try nones(gpa, sections);
        d.word8 = try nones(gpa, sections);
        d.word16 = try nones(gpa, sections);
        d.heap_length = try nones(gpa, storage.heldCount(doc, .heap));
        for (storage.held(doc, lw.Deviation), 0..) |dev, i| {
            const row = dev.row.index();
            const at: u32 = @intCast(i);
            switch (dev.rule) {
                .section_gap => d.gap[row] = at,
                .descriptor_word8 => d.word8[row] = at,
                .descriptor_word16 => d.word16[row] = at,
                .heap_length => d.heap_length[row] = at,
                .header_copy, .reserved_words, .data_size, .data_lead, .trailing_bytes => d.file[@backingInt(dev.rule)] = at,
                else => try d.overrides.put(gpa, rules.overrideKey(dev.rule, row), .{ .span = .of(dev.bytes), .row = at }),
            }
        }
        return d;
    }

    fn nones(gpa: std.mem.Allocator, n: usize) error{OutOfMemory}![]?u32 {
        const s = try gpa.alloc(?u32, n);
        @memset(s, null);
        return s;
    }

    fn deinit(d: *Deviations, gpa: std.mem.Allocator) void {
        gpa.free(d.gap);
        gpa.free(d.word8);
        gpa.free(d.word16);
        gpa.free(d.heap_length);
        d.overrides.deinit(gpa);
    }
};

const Payload = struct { len: u64 = 0, owned: ?[]u8 = null };

const Plan = struct {
    doc: *const Doc,
    form: lw.Doc.EmitForm,
    devs: Deviations,
    payloads: []Payload,
    data_order: []u32,
    name_offsets: []u32,
    blocks: u32,
    info_offset: u64,
    info_size: u64,
    total: u64,

    pub fn deinit(p: *Plan) void {
        const gpa = p.doc.gpa;
        for (p.payloads) |pl| if (pl.owned) |o| gpa.free(o);
        gpa.free(p.payloads);
        gpa.free(p.data_order);
        gpa.free(p.name_offsets);
        p.devs.deinit(gpa);
    }

    fn devFile(p: *const Plan, rule: Rule) ?[]const u8 {
        return deviationBytes(p.doc, p.devs.file[@backingInt(rule)]);
    }
};

/// DRAFT: The bytes of deviation `row`, or null when there is none.
pub fn deviationBytes(doc: *const Doc, row: ?u32) ?[]const u8 {
    return doc.bytes(storage.held(doc, lw.Deviation)[row orelse return null].bytes);
}

pub fn plan(doc: *const Doc, form: lw.Doc.EmitForm) Error!Plan {
    const gpa = doc.gpa;
    const sections = storage.held(doc, lw.Section);
    var devs = try Deviations.init(doc);
    errdefer devs.deinit(gpa);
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
    if (deviationBytes(doc, devs.file[@backingInt(Rule.data_lead)])) |lead| pos += lead.len;
    for (data_order) |r| {
        pos += word + payloads[r].len;
        pos += if (deviationBytes(doc, devs.gap[r])) |gap| gap.len else parse.padLen(@intCast(pos));
    }
    const info_offset = pos;
    const info_size: u64 = info_head + @as(u64, blocks) * parse.block_entry.size + sections.len * parse.descriptor.size + names_len;
    var total = info_offset + info_size;
    if (deviationBytes(doc, devs.file[@backingInt(Rule.trailing_bytes)])) |t| total += t.len;
    if (total > std.math.maxInt(u32)) return error.TooLarge;
    return .{ .doc = doc, .form = form, .devs = devs, .payloads = payloads, .data_order = data_order, .name_offsets = name_offsets, .blocks = blocks, .info_offset = info_offset, .info_size = info_size, .total = total };
}

fn payloadOf(doc: *const Doc, form: lw.Doc.EmitForm, s: lw.Section, devs: *const Deviations, deflater: *zlib.Deflater, scopes: *std.ArrayList(u32)) Error!Payload {
    const gpa = doc.gpa;
    const compress = form == .stored and s.compressed.set;
    if (adopt.isAdopted(s.body_table)) {
        var out: types.BodyWriter = .{ .gpa = gpa };
        errdefer out.deinit();
        const tb = types.RowSource.ofDoc(doc, &devs.overrides);
        adopt.encode(&tb, s.body_table, s.body.index(), &out) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Invalid => return error.Damaged,
        };
        const body = try out.toOwnedSlice();
        if (!compress) return .{ .len = body.len, .owned = body };
        defer gpa.free(body);
        const env = try deflater.envelope(gpa, body);
        return .{ .len = env.len, .owned = env };
    }
    switch (s.body_table) {
        .heap => {
            const h = s.body.at(storage.held(doc, lw.Heap));
            const records = h.records.slice(storage.held(doc, lw.Record));
            const len = heap.bodyLen(records, storage.held(doc, lw.Item), h.rest.len);
            if (!compress) return .{ .len = len };
            const body = try gpa.alloc(u8, len);
            defer gpa.free(body);
            try writeHeap(doc, s.body.index(), body, devs, scopes);
            const env = try deflater.envelope(gpa, body);
            return .{ .len = env.len, .owned = env };
        },
        .file => {
            const inner = storage.innerAt(doc, s.body.index()).?;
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
        // zlinter-disable-next-line require_exhaustive_enum_switch - every other body table is a section body written in place
        else => {
            const bytes = doc.bytes(s.body.at(storage.held(doc, lw.Opaque)).bytes);
            if (!compress) return .{ .len = bytes.len };
            const env = try deflater.envelope(gpa, bytes);
            return .{ .len = env.len, .owned = env };
        },
    }
}

fn writeHeap(doc: *const Doc, row: u32, out: []u8, devs: *const Deviations, scopes: *std.ArrayList(u32)) error{OutOfMemory}!void {
    const gpa = doc.gpa;
    const h = storage.held(doc, lw.Heap)[row];
    const records = h.records.slice(storage.held(doc, lw.Record));
    try heap.writeBody(gpa, out, h.records.first.index(), records, storage.held(doc, lw.Item), storage.storedPool(doc), doc.bytes(h.rest), deviationBytes(doc, devs.heap_length[row]), scopes);
}

fn put32(out: []u8, at: usize, v: u64) void {
    std.mem.writeInt(u32, out[at..][0..4], @intCast(v), .big);
}

pub fn write(p: *const Plan, out: []u8) error{OutOfMemory}!void {
    const gpa = p.doc.gpa;
    const doc = p.doc;
    const sections = storage.held(doc, lw.Section);
    const file = storage.held(doc, lw.File)[0];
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
                else => @memcpy(dst, doc.bytes(s.body.at(storage.held(doc, lw.Opaque)).bytes)),
            }
        }
        pos += dst.len;
        if (deviationBytes(doc, p.devs.gap[r])) |gap| {
            @memcpy(out[pos..][0..gap.len], gap);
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
        if (deviationBytes(doc, p.devs.word8[i])) |w| @memcpy(d[parse.descriptor.word8..][0..word], w) else put32(d, parse.descriptor.word8, 0);
        put32(d, parse.descriptor.sec_rel, sec_rels[i]);
        if (deviationBytes(doc, p.devs.word16[i])) |w| @memcpy(d[parse.descriptor.word16..][0..word], w) else put32(d, parse.descriptor.word16, 0);
    }
    for (sections, 0..) |s, i| {
        if (s.name_order == .none) continue;
        const name_at = names_at + p.name_offsets[i];
        info[name_at] = @intCast(s.name.len);
        @memcpy(info[name_at + 1 ..][0..s.name.len], doc.bytes(s.name));
    }
    if (p.devFile(.trailing_bytes)) |t| @memcpy(info[@intCast(p.info_size)..][0..t.len], t);
}
