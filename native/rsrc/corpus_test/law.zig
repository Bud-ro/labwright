const digest = @import("digest.zig");
const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const declarations = internal.declarations;
const std = @import("std");
const Table = lw.Table;
const Doc = lw.Doc;
const Step = internal.derive.build_order.Step;
const Status = internal.c.Status;
const none = lw.schema.none;

pub const Layer = enum { stored, derived };

pub var pinned_run = true;

pub var pinning = false;

const byte_mask = 0xff;

pub const KeyForm = enum { number, hex, fourcc, enumeration, table };

pub const Pin = struct { key: []const u8, count: u64 };

pub const Exception = struct { documents: u64 = 0, violations: u64 = 0, reason: ?[]const u8 = null };

pub const Spec = struct {
    name: []const u8,
    statement: []const u8,
    needs: []const Table,
    reads: []const Table = &.{},
    reads_layer: ?Layer = null,
    check: ?*const fn (*Ctx) void = null,
    finish: ?*const fn (*Ctx) void = null,
    onFile: ?*const fn (*Ctx, Status) void = null,
    expect: Exception = .{},
    pins: ?[]const Pin = null,
    key: KeyForm = .number,
    keyEnum: ?*const fn (u64) ?[]const u8 = null,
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
    table_rows: std.EnumArray(Table, u64) = .initFill(0),
    step_nanoseconds: std.EnumArray(Step, u64) = .initFill(0),
    step_started: u64 = 0,
    queried: std.EnumSet(Table) = .empty,
    seq: u32 = 0,
    documents: u64 = 0,
    nested: u64 = 0,
    digests: digest.Measured = .initFill(.{}),
    totals: @import("totals.zig").Bytes = .{},

    pub fn now(w: *Worker) u64 {
        return @intCast(std.Io.Timestamp.now(w.io, .awake).nanoseconds);
    }

    pub fn begin(w: *Worker, _: Step) void {
        w.step_started = w.now();
    }

    pub fn end(w: *Worker, step: Step) void {
        w.step_nanoseconds.getPtr(step).* += w.now() - w.step_started;
    }
};

pub const Ctx = struct {
    doc: ?*Doc,
    input: ?[]const u8 = null,
    path: []const u8,
    file: u32,
    law: *const Spec,
    state: *State,
    worker: *Worker,
    violated: bool = false,

    fn allowed(ctx: *const Ctx, t: Table) bool {
        for (ctx.law.needs) |n| if (n == t) return true;
        for (ctx.law.reads) |n| if (n == t) return true;
        if (ctx.law.reads_layer) |layer| return layerOf(t) == layer;
        return false;
    }

    pub fn rows(ctx: *Ctx, R: type) []const R {
        const t: Table = comptime R.meta.table;
        if (!ctx.allowed(t)) std.debug.panic("law {s} reads {s}, which it does not declare", .{ ctx.law.name, @tagName(t) });
        return rowsOf(ctx.worker, ctx.doc, R);
    }

    pub fn heapRecords(ctx: *Ctx) []const lw.Record {
        const all = ctx.rows(lw.Record);
        const heaps = ctx.rows(lw.Heap);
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
        const place = if (t == null) "census" else if (row == none) @tagName(t.?) else std.mem.print(&where, "{s}[{d}]", .{ @tagName(t.?), row }) catch @tagName(t.?);
        const text = gpa.print("{s} {s}: " ++ format, .{ ctx.path, place } ++ args) catch oom();
        s.examples.append(gpa, .{ .file = ctx.file, .seq = ctx.worker.seq, .text = text }) catch oom();
    }
};

pub fn oom() noreturn {
    std.debug.panic("out of memory", .{});
}

pub fn layerOf(t: Table) Layer {
    return if (lw.schema.describe(t).stored) .stored else .derived;
}

pub fn rowsOf(w: *Worker, doc: ?*Doc, R: type) []const R {
    const t: Table = comptime R.meta.table;
    const d = doc orelse return &.{};
    const items = docRows(d, R);
    if (!w.queried.contains(t)) {
        w.table_rows.getPtr(t).* += items.len;
        w.queried.insert(t);
    }
    return items;
}

pub fn tallyKey(v: anytype) u64 {
    const T = @TypeOf(v);
    return switch (@typeInfo(T)) {
        .@"enum" => @as(@Int(.unsigned, @bitSizeOf(T)), @bitCast(@backingInt(v))),
        .@"struct" => @as(@Int(.unsigned, @bitSizeOf(T)), @bitCast(v)),
        else => v,
    };
}

pub fn bytesIn(doc: ?*Doc, span: anytype) []const u8 {
    const d = doc orelse return &.{};
    const p = d.pool();
    if (@as(u64, span.at) + span.len > p.len) return &.{};
    return p[span.at..][0..span.len];
}

pub fn namer(E: type) *const fn (u64) ?[]const u8 {
    return &struct {
        fn name(v: u64) ?[]const u8 {
            inline for (@typeInfo(E).@"enum".field_names, @typeInfo(E).@"enum".field_values) |n, x| if (x == v) return n;
            return null;
        }
    }.name;
}

pub fn fourcc(comptime s: *const [4]u8) lw.fields.Fourcc {
    return @fromBackingInt(std.mem.readInt(u32, s, .big));
}

pub fn tag(comptime s: *const [4]u8) @FieldType(lw.Section, "tag") {
    return @fromBackingInt(std.mem.readInt(u32, s, .big));
}

pub fn class(code: u16) lw.catalog.Class.Code {
    return @fromBackingInt(code);
}

pub fn typeCode(code: u8) lw.catalog.TypeCode.Key {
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

pub fn viewOf(views: []const lw.TypeView, t: anytype) lw.TypeView {
    return views[num(t)];
}

pub fn num(x: anytype) u32 {
    return if (@typeInfo(@TypeOf(x)) == .@"enum") @backingInt(x) else if (@typeInfo(@TypeOf(x)) == .optional) @intCast(x.?) else @intCast(x);
}

pub fn inRun(row: anytype, first: anytype, n: u32) bool {
    return num(row) >= num(first) and num(row) - num(first) < n;
}

pub fn Children(R: type) type {
    return struct {
        items: []const R,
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

pub fn children(R: type, items: []const R, i: u32) Children(R) {
    return .{ .items = items, .at = i + 1, .end = items[i].end };
}

pub const OwnRecords = struct {
    records: []const lw.Record,
    at: u32,
    end: u32,

    pub fn next(it: *OwnRecords) ?u32 {
        if (it.at >= it.end) return null;
        const k = it.at;
        it.at = if (it.records[k].shape == .object) it.records[k].end else k + 1;
        return k;
    }
};

pub fn ownRecords(records: []const lw.Record, object: lw.Object) OwnRecords {
    const r = object.record.index();
    if (r >= records.len) return .{ .records = records, .at = 0, .end = 0 };
    return .{ .records = records, .at = r + 1, .end = records[r].end };
}

pub fn isAttribute(r: lw.Record, id: u32) bool {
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
            const written = std.mem.print(buffer[k..], "\\x{x:0>2}", .{ch}) catch break;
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
    constant_class: lw.catalog.Class.Code = no_class,
    text_label_class: lw.catalog.Class.Code = no_class,
    type_desc_index: u32 = none,
    caption: u32 = none,
    xnode_class: lw.catalog.Class.Code = no_class,
    image_res_id: u32 = none,
};

pub var named: Named = .{};

pub var holds: std.EnumArray(Table, std.EnumSet(Table)) = .initFill(.empty);

fn holdRows(t: Table, f: lw.schema.Description.Field.Type, refers: ?Table) void {
    const r = refers orelse return;
    if (f == .rows and r != t) holds.getPtr(t).insert(r);
}

pub fn indexCatalog() void {
    const tables = std.enums.values(Table);
    for (tables) |t| {
        for (lw.schema.describe(t).fields) |f| {
            holdRows(t, f.type, f.refers);
            for (f.cases) |k| holdRows(t, k.type, k.refers);
        }
    }
    for (tables) |k| for (tables) |i| if (holds.get(i).contains(k)) {
        holds.getPtr(i).setUnion(holds.get(k));
    };
    for (lw.catalog.classes, 0..) |k, i| {
        if (@backingInt(k.heap) < heap_kinds) class_row[@backingInt(k.heap)][@backingInt(k.code)] = @intCast(i);
    }
    for (lw.catalog.attributes, 0..) |a, i| {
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

pub fn attributeRow(space: lw.catalog.Attribute.IdSpace, id: u16) u16 {
    return attribute_row[@backingInt(space)][id];
}

fn attributeNamed(name: []const u8) u32 {
    for (lw.catalog.attributes) |a| {
        if (a.id_space == .attribute and std.mem.eql(u8, a.name, name)) return a.id;
    }
    return none;
}

fn opcodeNamed(name: []const u8) u32 {
    for (lw.catalog.attributes) |a| {
        if (a.id_space == .opcode and std.mem.eql(u8, a.name, name)) return a.id;
    }
    return none;
}

pub fn isOpcode(r: lw.Record, id: u32) bool {
    return r.shape == .bytes and r.flags.opcode and r.id & byte_mask == id;
}

const no_class: lw.catalog.Class.Code = @fromBackingInt(std.math.maxInt(u16));

fn classKeyed(heap: lw.Heap.Kind, key: []const u8) lw.catalog.Class.Code {
    for (lw.catalog.classes) |k| {
        if (k.heap == heap and std.mem.eql(u8, k.key, key)) return k.code;
    }
    return no_class;
}

pub fn classOf(o: lw.Object) ?lw.catalog.Class {
    const r = class_row[@backingInt(o.heap)][@backingInt(o.class_code)];
    return if (r == no_row) null else lw.catalog.classes[r];
}

pub fn idSpace(r: lw.Record) lw.catalog.Attribute.IdSpace {
    return switch (r.shape) {
        .number => .attribute,
        .bytes => if (r.flags.opcode) .opcode else .attribute,
        .reference => .reference,
        .list => .list,
        .object, .token => .token,
    };
}

fn docRows(doc: *Doc, R: type) []const R {
    const e = comptime declarations.of(R.meta.table);
    return if (e.stored) @field(doc.stored, e.field) else @field(doc.derived, e.field);
}

pub fn open(doc: *Doc, section: lw.fields.Ref(lw.Section)) ?*Doc {
    return doc.inner(section);
}

pub fn layerOfComptime(comptime t: Table) Layer {
    return comptime if (declarations.of(t).stored) .stored else .derived;
}
