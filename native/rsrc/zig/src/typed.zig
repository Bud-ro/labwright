const std = @import("std");
const rows = @import("rows.zig");
const rules = @import("rules.zig");
const doc_file = @import("doc.zig");
const types = @import("types.zig");
const maps = @import("maps.zig");
const links = @import("links.zig");
const dataspace = @import("dataspace.zig");
const declared = @import("declared.zig");
const Builder = doc_file.Builder;
const Doc = doc_file.Doc;
const Table = rows.Table;
const Reason = rules.FaultReason;
const gpa = doc_file.gpa;
const verify_decode = @import("build_options").verify_decode;
pub const Out = types.Out;

pub const tag = struct {
    pub const vctp = rows.fourcc("VCTP");
    pub const tm80 = rows.fourcc("TM80");
    pub const dthp = rows.fourcc("DTHP");
    pub const dfds = rows.fourcc("DFDS");
    pub const vers = rows.fourcc("vers");
    pub const ucrf = rows.fourcc("UCRF");
    pub const library = rows.fourcc("LVAR");
    pub const link_tags = [_]u32{ rows.fourcc("LIvi"), rows.fourcc("LIbd"), rows.fourcc("LIfp"), rows.fourcc("LIds") };

    pub fn isLink(t: u32) bool {
        return std.mem.indexOfScalar(u32, &link_tags, t) != null;
    }
};

pub const version_len = 4;

pub const Tables = struct {
    t: types.View,
    pools: []const rows.TypePool,
    maps: []const rows.TypeMap,
    entries: []const rows.TypeMapEntry,
    heap_types: []const rows.HeapTypes,
    spaces: []const rows.DataSpace,
    slots: []const rows.DataSlot,
    lists: []const rows.LinkList,
    links: []const rows.Link,
    parts: []const rows.LinkPart,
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

    pub fn ofBuilder(b: *const Builder) Tables {
        return .{
            .t = .{ .types = b.type.items, .words = b.word.items, .texts = b.text.items, .pool = b.pool.items, .overrides = &b.overrides },
            .pools = b.type_pool.items,
            .maps = b.type_map.items,
            .entries = b.type_map_entry.items,
            .heap_types = b.heap_types.items,
            .spaces = b.data_space.items,
            .slots = b.data_slot.items,
            .lists = b.link_list.items,
            .links = b.link.items,
            .parts = b.link_part.items,
            .text_block = b.text_block.items,
            .number_block = b.number_block.items,
            .digest = b.digest.items,
            .version = b.version.items,
            .save_record = b.save_record.items,
            .history = b.history.items,
            .font_table = b.font_table.items,
            .font = b.font.items,
            .type_ref = b.type_ref.items,
            .icon = b.icon.items,
            .image = b.image.items,
            .picture = b.picture.items,
            .picture_chunk = b.picture_chunk.items,
            .code = b.code.items,
            .tag_store = b.tag_store.items,
            .tag_entry = b.tag_entry.items,
            .print = b.print.items,
            .metafile = b.metafile.items,
            .metafile_record = b.metafile_record.items,
            .text_record = b.text_record.items,
        };
    }

    pub fn ofDoc(doc: *const Doc, overrides: *const doc_file.Overrides) Tables {
        return .{
            .t = .{ .types = doc.get(.type), .words = doc.get(.word), .texts = doc.get(.text), .pool = doc.poolBytes(), .overrides = overrides },
            .pools = doc.get(.type_pool),
            .maps = doc.get(.type_map),
            .entries = doc.get(.type_map_entry),
            .heap_types = doc.get(.heap_types),
            .spaces = doc.get(.data_space),
            .slots = doc.get(.data_slot),
            .lists = doc.get(.link_list),
            .links = doc.get(.link),
            .parts = doc.get(.link_part),
            .text_block = doc.get(.text_block),
            .number_block = doc.get(.number_block),
            .digest = doc.get(.digest),
            .version = doc.get(.version),
            .save_record = doc.get(.save_record),
            .history = doc.get(.history),
            .font_table = doc.get(.font_table),
            .font = doc.get(.font),
            .type_ref = doc.get(.type_ref),
            .icon = doc.get(.icon),
            .image = doc.get(.image),
            .picture = doc.get(.picture),
            .picture_chunk = doc.get(.picture_chunk),
            .code = doc.get(.code),
            .tag_store = doc.get(.tag_store),
            .tag_entry = doc.get(.tag_entry),
            .print = doc.get(.print),
            .metafile = doc.get(.metafile),
            .metafile_record = doc.get(.metafile_record),
            .text_record = doc.get(.text_record),
        };
    }
};

pub fn isTyped(body_table: u16) bool {
    return switch (Table.of(body_table) orelse return false) {
        .type_pool, .type_map, .heap_types, .data_space, .link_list => true,
        else => |t| std.mem.indexOfScalar(Table, declared.heads(), t) != null,
    };
}

pub fn encode(tb: *const Tables, body_table: u16, row: u32, out: *Out) error{ OutOfMemory, Invalid }!void {
    const at = out.at();
    try encodeBody(tb, body_table, row, out);
    try out.mark(Table.of(body_table).?, row, at);
}

fn encodeBody(tb: *const Tables, body_table: u16, row: u32, out: *Out) error{ OutOfMemory, Invalid }!void {
    switch (Table.of(body_table) orelse return error.Invalid) {
        .type_pool => {
            if (row >= tb.pools.len) return error.Invalid;
            try types.encodePool(&tb.t, tb.pools[row], out);
        },
        .type_map => {
            if (row >= tb.maps.len) return error.Invalid;
            try maps.encodeMap(&tb.t, tb.pools, tb.entries, tb.maps[row], out);
        },
        .heap_types => {
            if (row >= tb.heap_types.len) return error.Invalid;
            try maps.encodeHeapTypes(&tb.t, tb.pools, tb.heap_types[row], out);
        },
        .data_space => {
            if (row >= tb.spaces.len) return error.Invalid;
            try dataspace.encode(&tb.t, tb.spaces[row], tb.slots, out);
        },
        .link_list => {
            if (row >= tb.lists.len) return error.Invalid;
            const v: links.View = .{ .t = &tb.t, .lists = tb.lists, .links = tb.links, .parts = tb.parts };
            try links.encode(&v, row, out);
        },
        else => |t| {
            const dv: declared.View = .{ .t = &tb.t, .pools = tb.pools, .text_block = tb.text_block, .number_block = tb.number_block, .digest = tb.digest, .version = tb.version, .save_record = tb.save_record, .history = tb.history, .font_table = tb.font_table, .font = tb.font, .type_ref = tb.type_ref, .icon = tb.icon, .image = tb.image, .picture = tb.picture, .picture_chunk = tb.picture_chunk, .code = tb.code, .tag_store = tb.tag_store, .tag_entry = tb.tag_entry, .print = tb.print, .metafile = tb.metafile, .metafile_record = tb.metafile_record, .text_record = tb.text_record };
            try declared.encode(&dv, t, row, out);
        },
    }
}

const Converter = struct {
    b: *Builder,
    out: Out = .{},
    steps: u64 = dataspace.max_steps,
    dropped: std.ArrayList(bool) = .empty,

    fn deinit(c: *Converter) void {
        c.out.deinit(gpa);
        c.dropped.deinit(gpa);
    }

    fn body(c: *Converter, row: u32) rows.Span {
        return c.b.@"opaque".items[c.b.section.items[row].body].bytes;
    }

    fn isOpaque(c: *Converter, row: u32) bool {
        return c.b.section.items[row].body_table == Table.@"opaque".id();
    }

    fn fault(c: *Converter, row: u32, at: usize, reason: Reason) error{OutOfMemory}!void {
        try c.b.fault.append(gpa, .{ .section = row, .at = @intCast(at), .reason = @backingInt(reason) });
    }

    fn adopt(c: *Converter, row: u32, table: Table, head: u32, m: Builder.Marks) error{OutOfMemory}!bool {
        if (verify_decode) return c.verified(row, table, head, m);
        c.take(row, table, head);
        return true;
    }

    fn take(c: *Converter, row: u32, table: Table, head: u32) void {
        c.dropped.items[c.b.section.items[row].body] = true;
        c.b.section.items[row].body_table = table.id();
        c.b.section.items[row].body = head;
    }

    fn verified(c: *Converter, row: u32, table: Table, head: u32, m: Builder.Marks) error{OutOfMemory}!bool {
        const span = c.body(row);
        const data = c.b.pool.items[span.at..][0..span.len];
        c.out.clearRetainingCapacity();
        try c.out.ensureTotalCapacity(gpa, data.len);
        const tb = Tables.ofBuilder(c.b);
        const ok = if (encode(&tb, table.id(), head, &c.out)) |_| std.mem.eql(u8, c.out.list.items, data) else |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Invalid => false,
        };
        if (!ok) {
            c.b.restore(m);
            try c.fault(row, mismatchAt(c.out.list.items, data), .reencode_differs);
            return false;
        }
        c.take(row, table, head);
        return true;
    }
};

fn mismatchAt(a: []const u8, b: []const u8) usize {
    return std.mem.indexOfDiff(u8, a, b) orelse @min(a.len, b.len);
}

fn ordinal(b: *const Builder, row: u32) u32 {
    var k: u32 = 0;
    var r = row;
    while (r > 0 and b.section.items[r - 1].tag == b.section.items[row].tag) : (r -= 1) k += 1;
    return k;
}

fn firstVersion(sections: []const rows.Section, opaques: []const rows.Opaque, versions: []const rows.Version, pool: []const u8) ?u32 {
    for (sections) |s| {
        if (s.tag != tag.vers) continue;
        if (s.body_table == Table.version.id()) return versions[s.body].version;
        if (s.body_table != Table.@"opaque".id()) return null;
        const span = opaques[s.body].bytes;
        if (span.len < version_len) return null;
        return std.mem.readInt(u32, pool[span.at..][0..version_len], .big);
    }
    return null;
}

fn governing(b: *const Builder, row: u32, own: ?u32) ?u32 {
    if (b.file.items.len == 0 or b.file.items[0].kind != tag.library) return own;
    const id = b.section.items[row].id;
    for (b.section.items) |s| {
        if (s.tag != tag.ucrf or s.id != id) continue;
        if (s.body_table != Table.file.id()) return null;
        const inner = b.inners.items[s.body];
        return firstVersion(inner.get(.section), inner.get(.@"opaque"), inner.get(.version), inner.poolBytes());
    }
    return null;
}

pub fn convert(b: *Builder) error{OutOfMemory}!void {
    var c: Converter = .{ .b = b };
    defer c.deinit();
    try c.dropped.appendNTimes(gpa, false, b.@"opaque".items.len);
    const n: u32 = @intCast(b.section.items.len);
    var file_pool: u32 = rows.none;
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (b.section.items[row].tag != tag.vctp or !c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const head = types.decodePool(b, b.pool.items[span.at..][0..span.len], span.at, row) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                b.restore(m);
                try c.fault(row, 0, .types_undecoded);
                continue;
            },
        };
        if (try c.adopt(row, .type_pool, head, m) and file_pool == rows.none) file_pool = head;
    }
    var map_ordinals: std.ArrayList(u32) = .empty;
    defer map_ordinals.deinit(gpa);
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (b.section.items[row].tag != tag.tm80 or !c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const head = maps.decodeMap(b, b.pool.items[span.at..][0..span.len], span.at, row, file_pool) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                b.restore(m);
                try c.fault(row, 0, .type_map_undecoded);
                continue;
            },
        };
        if (try c.adopt(row, .type_map, head, m)) try map_ordinals.append(gpa, ordinal(b, row));
    }
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (b.section.items[row].tag != tag.dthp or !c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const head = maps.decodeHeapTypes(b, b.pool.items[span.at..][0..span.len], span.at, row) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                b.restore(m);
                try c.fault(row, 0, .heap_types_undecoded);
                continue;
            },
        };
        _ = try c.adopt(row, .heap_types, head, m);
    }
    const own = firstVersion(b.section.items, b.@"opaque".items, b.version.items, b.pool.items);
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (!tag.isLink(b.section.items[row].tag) or !c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const decoded = try links.decode(b, b.pool.items[span.at..][0..span.len], span.at, row, governing(b, row, own));
        const d = decoded orelse {
            b.restore(m);
            try c.fault(row, 0, .link_undecoded);
            continue;
        };
        if (try c.adopt(row, .link_list, d.row, m)) {
            if (d.stop) |at| try c.fault(row, at, .link_stopped);
        }
    }
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (b.section.items[row].tag != tag.dfds or !c.isOpaque(row)) continue;
        const k = ordinal(b, row);
        var map: u32 = rows.none;
        for (map_ordinals.items, 0..) |o, mi| {
            if (o == k) map = @intCast(mi);
        }
        const version = own orelse {
            try c.fault(row, 0, .data_space_no_context);
            continue;
        };
        if (map == rows.none) {
            try c.fault(row, 0, .data_space_no_context);
            continue;
        }
        const pool = b.type_map.items[map].pool;
        if (pool == rows.none) {
            try c.fault(row, 0, .data_space_no_context);
            continue;
        }
        const span = c.body(row);
        const m = b.mark();
        const decoded = try dataspace.decode(b, b.pool.items[span.at..][0..span.len], span.at, row, .{ .map = map, .pool = pool, .version = version }, &c.steps);
        const d = decoded orelse {
            b.restore(m);
            try c.fault(row, 0, .data_space_undecoded);
            continue;
        };
        if (try c.adopt(row, .data_space, d.row, m)) {
            if (d.fault_at) |at| try c.fault(row, at, .data_space_stopped);
        }
    }
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (!c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const head = declared.decode(b, b.section.items[row].tag, b.pool.items[span.at..][0..span.len], span.at, row, .{ .version = governing(b, row, own), .steps = &c.steps }) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                b.restore(m);
                try c.fault(row, 0, .declared_undecoded);
                continue;
            },
        };
        const h = head orelse continue;
        _ = try c.adopt(row, h.table, h.row, m);
    }
    try compact(b, c.dropped.items);
}

fn compact(b: *Builder, dropped: []const bool) error{OutOfMemory}!void {
    const renumber = try gpa.alloc(u32, dropped.len);
    defer gpa.free(renumber);
    var kept: u32 = 0;
    for (dropped, 0..) |d, i| {
        renumber[i] = kept;
        if (!d) {
            b.@"opaque".items[kept] = b.@"opaque".items[i];
            kept += 1;
        }
    }
    b.@"opaque".shrinkRetainingCapacity(kept);
    for (b.section.items) |*s| {
        if (s.body_table == Table.@"opaque".id()) s.body = renumber[s.body];
    }
}
