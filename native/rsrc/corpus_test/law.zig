const std = @import("std");
const digest = @import("digest.zig");
pub const internal = @import("labwright_rsrc").internal;
pub const lw = @import("labwright_rsrc");
pub const Table = lw.Table;
pub const Doc = lw.Doc;
pub const Status = lw.Status;
pub const none = lw.none;
pub const types = lw.api;

pub const rows = struct {
    pub const Table = lw.Table;
    pub const Status = lw.Status;
    pub const Layer = lw.Layer;
    pub const FieldType = lw.FieldType;
    pub const Field = lw.Field;
    pub const none = lw.none;

    pub fn lw_describe(t: u16) ?*const lw.TableInfo {
        return lw.describe(lw.Table.of(t) orelse return null);
    }
};

pub var pinned_run = true;

pub const row_align = lw.row_align;

const byte_mask = 0xff;

pub const Rows = lw.Rows;

pub const KeyForm = enum { number, hex, fourcc, enumeration, table };

pub const Pin = struct { key: []const u8, count: u64 };

pub const Exception = struct { documents: u64 = 0, violations: u64 = 0, reason: ?[]const u8 = null };

pub const Law = struct {
    name: []const u8,
    statement: []const u8,
    needs: []const Table,
    reads: []const Table = &.{},
    reads_layer: ?rows.Layer = null,
    check: ?*const fn (*Ctx) void = null,
    finish: ?*const fn (*Ctx) void = null,
    on_file: ?*const fn (*Ctx, Status) void = null,
    expect: Exception = .{},
    pins: ?[]const Pin = null,
    key: KeyForm = .number,
    key_enum: ?*const fn (u64) ?[]const u8 = null,
};

pub const Example = struct { file: u32, seq: u32, text: []const u8 };

pub const Tallies = std.AutoHashMapUnmanaged(u64, u64);

pub const State = struct {
    documents: u64 = 0,
    violating: u64 = 0,
    violations: u64 = 0,
    examples: std.ArrayList(Example) = .empty,
    tallies: Tallies = .empty,
    nanoseconds: u64 = 0,
};

pub const Worker = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    states: []State,
    shown_limit: u32,
    table_rows: [Table.count]u64 = @splat(0),
    table_nanoseconds: [Table.count]u64 = @splat(0),
    queried: [Table.count]bool = @splat(false),
    seq: u32 = 0,
    spent_on_tables: u64 = 0,
    documents: u64 = 0,
    nested: u64 = 0,
    digests: digest.Digests = @splat(.{}),
    totals: @import("totals.zig").Totals = .{},

    pub fn now(w: *Worker) u64 {
        return @intCast(std.Io.Timestamp.now(w.io, .awake).nanoseconds);
    }
};

pub const Ctx = struct {
    doc: ?*const Doc,
    input: ?[]const u8 = null,
    path: []const u8,
    file: u32,
    law: *const Law,
    state: *State,
    worker: *Worker,
    violated: bool = false,

    fn allowed(ctx: *const Ctx, t: Table) bool {
        for (ctx.law.needs) |n| if (n == t) return true;
        for (ctx.law.reads) |n| if (n == t) return true;
        if (ctx.law.reads_layer) |layer| return layerOf(t) == layer;
        return false;
    }

    pub fn rows(ctx: *Ctx, comptime t: Table) Rows(t) {
        if (!ctx.allowed(t)) std.debug.panic("law {s} reads {s}, which it does not declare", .{ ctx.law.name, @tagName(t) });
        return rowsOf(ctx.worker, if (layerOf(t) == .catalog) null else ctx.doc, t);
    }

    pub fn heapRecords(ctx: *Ctx) Rows(.record) {
        const all = ctx.rows(.record);
        const heaps = ctx.rows(.heap);
        if (heaps.len == 0) return all[0..0];
        const last = heaps[heaps.len - 1];
        return all[0..@min(all.len, last.records.end())];
    }

    pub fn bytes(ctx: *const Ctx, span: anytype) []const u8 {
        return bytesIn(ctx.doc, span);
    }

    pub fn count(ctx: *Ctx, k: anytype, n: u64) void {
        const entry = ctx.state.tallies.getOrPut(ctx.worker.gpa, tallyKey(k)) catch oom();
        if (!entry.found_existing) entry.value_ptr.* = 0;
        entry.value_ptr.* += n;
    }

    pub fn fail(ctx: *Ctx, t: ?Table, at: anytype, comptime format: []const u8, args: anytype) void {
        const row = num(at);
        const s = ctx.state;
        s.violations += 1;
        ctx.violated = true;
        ctx.worker.seq += 1;
        if (s.examples.items.len >= ctx.worker.shown_limit) return;
        const gpa = ctx.worker.gpa;
        var where: [64]u8 = undefined;
        const place = if (t == null) "census" else if (row == none) @tagName(t.?) else std.fmt.bufPrint(&where, "{s}[{d}]", .{ @tagName(t.?), row }) catch @tagName(t.?);
        const text = std.fmt.allocPrint(gpa, "{s} {s}: " ++ format, .{ ctx.path, place } ++ args) catch oom();
        s.examples.append(gpa, .{ .file = ctx.file, .seq = ctx.worker.seq, .text = text }) catch oom();
    }
};

pub fn oom() noreturn {
    std.debug.panic("out of memory", .{});
}

pub fn layerOf(t: Table) rows.Layer {
    return lw.layerOf(t);
}

pub fn rowsOf(w: *Worker, doc: ?*const Doc, comptime t: Table) Rows(t) {
    if (comptime lw.layerOf(t) == .catalog) return catalog(t);
    const d = doc orelse return &.{};
    const timed = !w.queried[t.id()];
    const t0 = if (timed) w.now() else 0;
    const items = docRows(d, t);
    if (timed) {
        const spent = w.now() - t0;
        w.table_nanoseconds[t.id()] += spent;
        w.spent_on_tables += spent;
        w.table_rows[t.id()] += items.len;
        w.queried[t.id()] = true;
    }
    return items;
}

pub fn catalog(comptime t: Table) Rows(t) {
    return lw.catalog(t);
}

pub fn tallyKey(v: anytype) u64 {
    const T = @TypeOf(v);
    return switch (@typeInfo(T)) {
        .@"enum" => @as(@Int(.unsigned, @bitSizeOf(T)), @bitCast(@backingInt(v))),
        .@"struct" => @as(@Int(.unsigned, @bitSizeOf(T)), @bitCast(v)),
        else => v,
    };
}

pub fn bytesIn(doc: ?*const Doc, span: anytype) []const u8 {
    const d = doc orelse return &.{};
    const p = d.pool();
    if (@as(u64, span.at) + span.len > p.len) return &.{};
    return p[span.at..][0..span.len];
}

pub fn catalogText(span: lw.CatalogSpan) []const u8 {
    const p = lw.catalogPool();
    if (@as(u64, span.at) + span.len > p.len) return &.{};
    return p[span.at..][0..span.len];
}

pub fn namer(comptime E: type) *const fn (u64) ?[]const u8 {
    return &struct {
        fn name(v: u64) ?[]const u8 {
            inline for (@typeInfo(E).@"enum".field_names, @typeInfo(E).@"enum".field_values) |n, x| if (x == v) return n;
            return null;
        }
    }.name;
}

pub fn fourcc(comptime s: *const [4]u8) types.table.Fourcc {
    return @fromBackingInt(std.mem.readInt(u32, s, .big));
}

pub fn tag(comptime s: *const [4]u8) @FieldType(types.Section, "tag") {
    return @fromBackingInt(std.mem.readInt(u32, s, .big));
}

pub fn class(code: u16) types.ClassCodeKey {
    return @fromBackingInt(code);
}

pub fn typeCode(code: u8) types.TypeCodeKey {
    return @fromBackingInt(code);
}

pub fn fourccText(v: anytype) [4]u8 {
    var out: [4]u8 = undefined;
    std.mem.writeInt(u32, &out, num(v), .big);
    for (&out) |*ch| {
        if (ch.* < 0x20 or ch.* >= 0x7f) ch.* = '?';
    }
    return out;
}

pub fn viewOf(views: Rows(.type_view), t: anytype) types.TypeView {
    return views[num(t)];
}

pub fn num(x: anytype) u32 {
    return if (@typeInfo(@TypeOf(x)) == .@"enum") @backingInt(x) else if (@typeInfo(@TypeOf(x)) == .optional) @intCast(x.?) else @intCast(x);
}

pub fn inRun(row: anytype, first: anytype, n: u32) bool {
    return num(row) >= num(first) and num(row) - num(first) < n;
}

pub fn Children(comptime R: type) type {
    return struct {
        items: []align(row_align) const R,
        at: u32,
        end: u32,

        pub fn next(it: *@This()) ?u32 {
            if (it.at >= it.end) return null;
            const k = it.at;
            it.at = it.items[k].end;
            return k;
        }
    };
}

pub fn children(comptime R: type, items: []align(row_align) const R, i: u32) Children(R) {
    return .{ .items = items, .at = i + 1, .end = items[i].end };
}

pub const OwnRecords = struct {
    records: Rows(.record),
    at: u32,
    end: u32,

    pub fn next(it: *OwnRecords) ?u32 {
        if (it.at >= it.end) return null;
        const k = it.at;
        it.at = if (it.records[k].shape == .object) it.records[k].end else k + 1;
        return k;
    }
};

pub fn ownRecords(records: Rows(.record), object: types.Object) OwnRecords {
    const r = object.record.index();
    if (r >= records.len) return .{ .records = records, .at = 0, .end = 0 };
    return .{ .records = records, .at = r + 1, .end = records[r].end };
}

pub fn isAttribute(r: types.Record, id: u32) bool {
    return r.id == id and (r.shape == .number or (r.shape == .bytes and !r.flags.opcode));
}

pub fn quote(buffer: []u8, text: []const u8) []const u8 {
    var k: usize = 0;
    for (text) |ch| {
        if (k + 5 > buffer.len) break;
        if (ch >= 0x20 and ch < 0x7f) {
            buffer[k] = ch;
            k += 1;
        } else {
            const written = std.fmt.bufPrint(buffer[k..], "\\x{x:0>2}", .{ch}) catch break;
            k += written.len;
        }
    }
    return buffer[0..k];
}

pub const heap_kinds = 2;
pub const id_spaces = 5;
pub const codes = 1 << 16;
pub const no_row = std.math.maxInt(u16);

pub var class_row: [heap_kinds][codes]u16 = @splat(@splat(no_row));
pub var attribute_row: [id_spaces][codes]u16 = @splat(@splat(no_row));

pub const Named = struct {
    last_signal_kind: u32 = none,
    const_value: u32 = none,
    select_count: u32 = none,
    constant_class: types.ClassCodeKey = no_class,
    text_label_class: types.ClassCodeKey = no_class,
    type_desc_index: u32 = none,
    caption: u32 = none,
    xnode_class: types.ClassCodeKey = no_class,
    image_res_id: u32 = none,
};

pub var named: Named = .{};

pub var holds: [Table.count][Table.count]bool = @splat(@splat(false));

fn holdRows(t: usize, f: rows.FieldType, refers: u16) void {
    if (f == .rows and refers < Table.count and refers != t) holds[t][refers] = true;
}

pub fn indexCatalog() void {
    for (0..Table.count) |t| {
        const info = rows.lw_describe(@intCast(t)) orelse continue;
        for (info.fields[0..info.field_count]) |f| {
            holdRows(t, f.type, f.refers);
            for (if (f.cases) |cs| cs[0..f.case_count] else &.{}) |k| holdRows(t, k.type, k.refers);
        }
    }
    for (0..Table.count) |k| for (0..Table.count) |i| if (holds[i][k]) for (0..Table.count) |j| if (holds[k][j]) {
        holds[i][j] = true;
    };
    for (catalog(.class), 0..) |k, i| {
        if (@backingInt(k.heap) < heap_kinds) class_row[@backingInt(k.heap)][@backingInt(k.code)] = @intCast(i);
    }
    for (catalog(.attribute), 0..) |a, i| {
        if (@backingInt(a.id_space) < id_spaces) attribute_row[@backingInt(a.id_space)][a.id] = @intCast(i);
    }
    named = .{
        .last_signal_kind = attributeNamed("lastSignalKind"),
        .const_value = attributeNamed("constValue"),
        .select_count = attributeNamed("selectNRightType"),
        .constant_class = classKeyed(.diagram, "constant"),
        .text_label_class = classKeyed(.diagram, "text_label"),
        .type_desc_index = attributeNamed("typeDescIndex"),
        .caption = opcodeNamed("caption"),
        .xnode_class = classKeyed(.diagram, "xnode"),
        .image_res_id = attributeNamed("imageResID"),
    };
}

pub fn attributeRow(space: types.IdSpace, id: u16) u16 {
    return attribute_row[@backingInt(space)][id];
}

fn attributeNamed(name: []const u8) u32 {
    for (catalog(.attribute)) |a| {
        if (a.id_space == .attribute and std.mem.eql(u8, catalogText(a.name), name)) return a.id;
    }
    return none;
}

fn opcodeNamed(name: []const u8) u32 {
    for (catalog(.attribute)) |a| {
        if (a.id_space == .opcode and std.mem.eql(u8, catalogText(a.name), name)) return a.id;
    }
    return none;
}

pub fn isOpcode(r: types.Record, id: u32) bool {
    return r.shape == .bytes and r.flags.opcode and r.id & byte_mask == id;
}

const no_class: types.ClassCodeKey = @fromBackingInt(std.math.maxInt(u16));

fn classKeyed(heap: types.HeapKind, key: []const u8) types.ClassCodeKey {
    for (catalog(.class)) |k| {
        if (k.heap == heap and std.mem.eql(u8, catalogText(k.key), key)) return k.code;
    }
    return no_class;
}

pub fn classOf(o: types.Object) ?types.Class {
    const r = class_row[@backingInt(o.heap)][@backingInt(o.class_code)];
    return if (r == no_row) null else catalog(.class)[r];
}

pub fn idSpace(r: types.Record) types.IdSpace {
    return switch (r.shape) {
        .number => .attribute,
        .bytes => if (r.flags.opcode) .opcode else .attribute,
        .reference => .reference,
        .list => .list,
        .object, .token => .token,
    };
}

pub fn rowsUntracked(doc: *const Doc, comptime t: Table) Rows(t) {
    return docRows(doc, t);
}

fn docRows(doc: *const Doc, comptime t: Table) Rows(t) {
    return if (comptime t.isStored()) doc.rows(t) else doc.rows(t) catch oom();
}

pub fn open(doc: *const Doc, section: lw.Ref(.section)) ?*const Doc {
    return doc.open(section);
}

pub fn layerOfComptime(comptime t: Table) rows.Layer {
    return comptime lw.layerOf(t);
}
