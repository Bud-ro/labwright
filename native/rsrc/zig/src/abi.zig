const std = @import("std");
const rows = @import("rows.zig");
const rules = @import("rules.zig");
const catalogue = @import("catalogue.zig");
const heap_catalogue = @import("heap_catalogue.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const parse = @import("parse.zig");
const emit = @import("emit.zig");
const edit = @import("edit.zig");
const derived = @import("derived.zig");
const diagram = @import("diagram.zig");
const primitives = @import("primitives.zig");
const enums = @import("enums.zig");
const summary = @import("summary.zig");
const utf8 = @import("utf8.zig");
const encoding = @import("encoding.zig");
const type_view = @import("type_view.zig");
const gpa = doc_file.gpa;
const Doc = doc_file.Doc;
const Table = rows.Table;
const Status = rows.Status;
const Span = rows.Span;

fn status(e: anyerror) Status {
    return switch (e) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
        error.NotRsrc => .not_rsrc,
        error.NoFileInside => .no_file_inside,
        else => .not_rsrc,
    };
}

fn computeObjects(d: *Doc) error{ OutOfMemory, TooLarge }!void {
    const result = try derived.compute(d);
    const objects = doc_file.Block.fromSlice(rows.Object, result.objects) catch |e| {
        gpa.free(result.references);
        return e;
    };
    const references = doc_file.Block.fromSlice(rows.Reference, result.references) catch |e| {
        objects.release();
        return e;
    };
    d.tables[Table.object.id()] = objects;
    d.tables[Table.reference.id()] = references;
}

fn store(d: *Doc, group: anytype) void {
    const G = @TypeOf(group.*);
    for (G.tables, &group.blocks) |t, *b| {
        d.tables[t.id()] = b.*;
        b.* = null;
    }
}

fn offer(d: *Doc, once: *doc_file.Once, group: anytype) void {
    if (!once.claim()) return;
    store(d, group);
    once.finish();
}

fn stored(comptime build: anytype) fn (*Doc) error{ OutOfMemory, TooLarge }!void {
    return struct {
        fn run(d: *Doc) error{ OutOfMemory, TooLarge }!void {
            var group = try build(d);
            store(d, &group);
        }
    }.run;
}

const computeLinks = stored(diagram.links);
const computeTypeViews = stored(type_view.build);
const computeSummary = stored(diagram.summaryOf);
const ctx_released = std.math.maxInt(u32);

fn buildCtx(d: *Doc) error{ OutOfMemory, TooLarge }!void {
    d.ctx = try graph.create(d);
}

const CtxUser = enum { texts, structures, constants, graph, other };

const Shared = struct {
    ctx: *graph.Ctx,
    own: bool,

    fn acquire(d: *Doc) error{ OutOfMemory, TooLarge }!Shared {
        while (true) {
            const n = d.ctx_users.load(.acquire);
            if (n == ctx_released) return .{ .ctx = try graph.create(d), .own = true };
            if (d.ctx_users.cmpxchgWeak(n, n + 1, .acq_rel, .monotonic) == null) break;
        }
        d.ctx_once.run(d, buildCtx);
        if (d.ctx) |c| return .{ .ctx = c, .own = false };
        _ = d.ctx_users.fetchSub(1, .acq_rel);
        return error.OutOfMemory;
    }

    fn release(s: Shared, d: *Doc, user: CtxUser) void {
        if (s.own) return graph.destroy(s.ctx);
        if (d.ctx_users.fetchSub(1, .acq_rel) != 1) return;
        const onces = [_]struct { CtxUser, *const doc_file.Once }{ .{ .texts, &d.texts_once }, .{ .structures, &d.structures_once }, .{ .constants, &d.constants_once }, .{ .graph, &d.graph_once } };
        for (onces) |o| if (o[0] != user and !o[1].isDone()) return;
        if (d.ctx_users.cmpxchgStrong(0, ctx_released, .acq_rel, .monotonic) != null) return;
        if (d.ctx) |c| graph.destroy(c);
        d.ctx = null;
    }
};

fn sharedGroup(comptime build: anytype, comptime user: CtxUser) fn (*Doc) error{ OutOfMemory, TooLarge }!void {
    return struct {
        fn run(d: *Doc) error{ OutOfMemory, TooLarge }!void {
            const s = try Shared.acquire(d);
            defer s.release(d, user);
            var group = try build(s.ctx);
            store(d, &group);
        }
    }.run;
}

const computeTexts = sharedGroup(diagram.textsOf, .texts);
const computeStructures = sharedGroup(diagram.structuresOf, .structures);

fn computeGroups(d: *Doc, reach: diagram.Reach, user: CtxUser) error{ OutOfMemory, TooLarge }!diagram.Result {
    const s = try Shared.acquire(d);
    defer s.release(d, user);
    var result = try diagram.compute(s.ctx, reach);
    offer(d, &d.links_once, &result.links);
    offer(d, &d.summary_once, &result.summary);
    offer(d, &d.texts_once, &result.texts);
    offer(d, &d.structures_once, &result.structures);
    if (user != .constants) offer(d, &d.constants_once, &result.constants);
    d.links_once.run(d, computeLinks);
    d.summary_once.run(d, computeSummary);
    d.texts_once.run(d, computeTexts);
    d.structures_once.run(d, computeStructures);
    if (user != .constants) d.constants_once.run(d, computeConstants);
    return result;
}

fn computeConstants(d: *Doc) error{ OutOfMemory, TooLarge }!void {
    var result = try computeGroups(d, .texts, .constants);
    defer result.release();
    store(d, &result.constants);
}

fn computeGraph(d: *Doc) error{ OutOfMemory, TooLarge }!void {
    var result = try computeGroups(d, .all, .graph);
    defer result.release();
    store(d, &result.graph);
}

fn computeUtf8(d: *Doc) error{ OutOfMemory, TooLarge }!void {
    var tables = d.tables;
    var result: diagram.Result = .{};
    defer result.release();
    if (!d.graph_once.isDone()) {
        result = try computeGroups(d, .texts, .other);
        tables = d.tables;
        for (diagram.Graph.tables, result.graph.blocks) |t, b| {
            if (tables[t.id()] == null) tables[t.id()] = b;
        }
    }
    const s = d.get(.summary);
    const e: encoding.Encoding = if (s.len == 0) .windows_1252 else @fromBackingInt(s[0].text_encoding);
    const built = try utf8.build(d, &tables, e);
    const block = doc_file.Block.fromSlice(rows.Utf8Text, built.rows) catch |err| {
        if (built.pool) |p| gpa.free(p);
        return err;
    };
    if (built.pool) |p| {
        const pool = doc_file.Pool.create(p) catch |err| {
            block.release();
            return err;
        };
        @atomicStore(?*doc_file.Pool, &d.text_pool, pool, .release);
    }
    d.tables[Table.utf8_text.id()] = block;
}

const primitive_terminals = blk: {
    @setEvalBranchQuota(1_000_000);
    var out: [primitives.offsets.len]rows.PrimitiveTerminal = undefined;
    for (primitives.offsets, &out) |o, *t| {
        const by_class = o.key < 0;
        t.* = .{ .id = @intCast(if (by_class) -o.key else o.key), .terminal = o.terminal, .by_class = @intFromBool(by_class), .size = .{ o.width, o.height }, .offset = .{ o.dx, o.dy } };
    }
    break :blk out;
};

fn computeExtents(d: *Doc) error{ OutOfMemory, TooLarge }!void {
    const list = try emit.extents(d);
    d.tables[Table.extent.id()] = try doc_file.Block.fromSlice(rows.Extent, list);
}

fn innerCoverage(doc: *const Doc, section: u32) [2]u64 {
    var inner: *Doc = undefined;
    if (lw_open(doc, section, &inner) != .ok) return .{ 0, 0 };
    var n: u32 = 0;
    const base: [*]const rows.Coverage = @ptrCast(@alignCast(lw_rows(inner, Table.coverage.id(), &n) orelse return .{ 0, 0 }));
    var sums: [2]u64 = .{ 0, 0 };
    for (base[0..n]) |c| sums = .{ sums[0] + c.undecoded, sums[1] + c.classed };
    return sums;
}

fn computeCoverage(d: *Doc) error{ OutOfMemory, TooLarge }!void {
    const lengths = try emit.bodyLengths(d);
    defer gpa.free(lengths);
    d.tables[Table.coverage.id()] = try doc_file.Block.fromSlice(rows.Coverage, try summary.coverage(d, lengths, innerCoverage));
}

pub fn catalogueText(s: Span) []const u8 {
    const bytes = enums.catalogueBytes() orelse return &.{};
    return bytes[s.at..][0..s.len];
}

fn mut(doc: *const Doc) *Doc {
    return @constCast(doc);
}

pub export fn lw_parse(bytes: ?[*]const u8, len: usize, out: ?**Doc) callconv(.c) Status {
    const dst = out orelse return .not_rsrc;
    const src: []const u8 = if (len == 0) &.{} else (bytes orelse return .not_rsrc)[0..len];
    dst.* = parse.parseFile(src) catch |e| return status(e);
    return .ok;
}

pub export fn lw_rows(doc: ?*const Doc, table: u16, count: ?*u32) callconv(.c) ?*const anyopaque {
    var n: u32 = 0;
    defer if (count) |c| {
        c.* = n;
    };
    const t = Table.of(table) orelse return null;
    switch (t) {
        .rule => {
            n = rules.catalogue.len;
            return &rules.catalogue;
        },
        .tag => {
            n = catalogue.tags.len;
            return &catalogue.tags;
        },
        .type_code => {
            n = catalogue.type_codes.len;
            return &catalogue.type_codes;
        },
        .link_kind => {
            n = catalogue.link_kinds.len;
            return &catalogue.link_kinds;
        },
        .refnum_kind => {
            n = catalogue.refnum_kinds.len;
            return &catalogue.refnum_kinds;
        },
        .measure_flavour => {
            n = catalogue.measure_flavours.len;
            return &catalogue.measure_flavours;
        },
        .class => {
            n = heap_catalogue.classes.len;
            return &heap_catalogue.classes;
        },
        .attribute => {
            n = heap_catalogue.attributes.len;
            return &heap_catalogue.attributes;
        },
        .primitive => {
            n = primitives.primitives.len;
            return &primitives.primitives;
        },
        .primitive_terminal => {
            n = primitive_terminals.len;
            return &primitive_terminals;
        },
        .@"enum" => {
            const all = enums.values() orelse return null;
            n = @intCast(all.len);
            return all.ptr;
        },
        else => {},
    }
    const d = doc orelse return null;
    switch (t) {
        .object, .reference => mut(d).objects_once.run(mut(d), computeObjects),
        .extent => mut(d).extents_once.run(mut(d), computeExtents),
        .coverage => mut(d).coverage_once.run(mut(d), computeCoverage),
        .link_name, .link_path => mut(d).links_once.run(mut(d), computeLinks),
        .type_view, .type_member => mut(d).type_view_once.run(mut(d), computeTypeViews),
        .summary => {
            mut(d).objects_once.run(mut(d), computeObjects);
            mut(d).summary_once.run(mut(d), computeSummary);
        },
        .object_text, .label, .text_run => {
            mut(d).objects_once.run(mut(d), computeObjects);
            mut(d).texts_once.run(mut(d), computeTexts);
        },
        .structure, .frame, .case_range => {
            mut(d).objects_once.run(mut(d), computeObjects);
            mut(d).structures_once.run(mut(d), computeStructures);
        },
        .constant, .derived_word => {
            mut(d).objects_once.run(mut(d), computeObjects);
            mut(d).constants_once.run(mut(d), computeConstants);
        },
        .node, .terminal, .wire, .wire_end, .wire_segment, .control, .draw, .derived_text, .pane_slot => {
            mut(d).objects_once.run(mut(d), computeObjects);
            mut(d).graph_once.run(mut(d), computeGraph);
        },
        .utf8_text => {
            mut(d).objects_once.run(mut(d), computeObjects);
            mut(d).utf8_once.run(mut(d), computeUtf8);
        },
        else => {},
    }
    const block = d.tables[table] orelse return null;
    n = block.count;
    return block.bytes.ptr;
}

pub export fn lw_pool(doc: ?*const Doc, len: ?*usize) callconv(.c) ?[*]const u8 {
    const bytes = if (doc) |d| d.publishedPool() else enums.catalogueBytes() orelse &.{};
    if (len) |l| l.* = bytes.len;
    return if (bytes.len == 0) null else bytes.ptr;
}

pub export fn lw_find(doc: ?*const Doc, table: u16, key: u64) callconv(.c) u32 {
    const t = Table.of(table) orelse return rows.none;
    if (t == .section) {
        const d = doc orelse return rows.none;
        for (d.get(.section), 0..) |s, r| {
            if (s.key() == key) return @intCast(r);
        }
        return rows.none;
    }
    if (t == .class or t == .attribute) {
        var n: u32 = 0;
        const base: [*]const u16 = @ptrCast(@alignCast(lw_rows(doc, table, &n) orelse return rows.none));
        const stride = rows.lw_describe(table).?.row_size / @sizeOf(u16);
        for (0..n) |r| {
            const low = base[r * stride];
            const high = base[r * stride + 1];
            if ((@as(u64, high) << 16 | low) == key) return @intCast(r);
        }
        return rows.none;
    }
    const info = rows.lw_describe(table).?;
    const key_field = for (info.fields[0..info.field_count]) |f| {
        if (f.is_key != 0) break f;
    } else return rows.none;
    var n: u32 = 0;
    const base: [*]const u8 = @ptrCast(lw_rows(doc, table, &n) orelse return rows.none);
    const endian = @import("builtin").cpu.arch.endian();
    for (0..n) |r| {
        const row = base + r * info.row_size + key_field.offset;
        const v: u64 = switch (key_field.size) {
            1 => row[0],
            2 => std.mem.readInt(u16, row[0..2], endian),
            else => std.mem.readInt(u32, row[0..4], endian),
        };
        if (v == key) return @intCast(r);
    }
    return rows.none;
}

pub export fn lw_open(doc: ?*const Doc, section: u32, inner: ?**Doc) callconv(.c) Status {
    const d = doc orelse return .not_rsrc;
    const dst = inner orelse return .not_rsrc;
    const all = d.get(.section);
    if (section >= all.len or all[section].body_table != Table.file.id()) return .not_rsrc;
    dst.* = d.inner(all[section].body) orelse return .not_rsrc;
    return .ok;
}

pub export fn lw_retain(doc: ?*const Doc) callconv(.c) void {
    if (doc) |d| mut(d).retain();
}

pub export fn lw_release(doc: ?*const Doc) callconv(.c) void {
    if (doc) |d| mut(d).release();
}

pub export fn lw_emit(doc: ?*const Doc, form: emit.Form, out: ?[*]u8, cap: usize, len: ?*usize) callconv(.c) Status {
    const d = doc orelse return .not_rsrc;
    var p = emit.plan(d, form) catch |e| return status(e);
    defer p.deinit();
    const total: usize = @intCast(p.total);
    if (len) |l| l.* = total;
    if (cap < total) return .buffer_too_small;
    const dst = out orelse return .buffer_too_small;
    emit.write(&p, dst[0..total]) catch |e| return status(e);
    return .ok;
}

pub export fn lw_edit_begin(base: ?*const Doc, out: ?**edit.Edit) callconv(.c) Status {
    const d = base orelse return .invalid_edit;
    const dst = out orelse return .invalid_edit;
    dst.* = edit.Edit.begin(mut(d)) catch return .out_of_memory;
    return .ok;
}

pub export fn lw_edit_bytes(e: ?*edit.Edit, bytes: ?[*]const u8, len: usize, at: ?*Span) callconv(.c) Status {
    const ed = e orelse return .invalid_edit;
    const dst = at orelse return .invalid_edit;
    const src: []const u8 = if (len == 0) &.{} else (bytes orelse return .invalid_edit)[0..len];
    const span = ed.bytes(src);
    if (span.at == rows.none) return .out_of_memory;
    dst.* = span;
    return .ok;
}

pub export fn lw_edit_table(e: ?*edit.Edit, table: u16, data: ?*const anyopaque, count: u32) callconv(.c) Status {
    const ed = e orelse return .invalid_edit;
    return ed.table(table, data, count);
}

pub export fn lw_edit_commit(e: ?*edit.Edit, out: ?**Doc, refusal: ?*rows.Refusal) callconv(.c) Status {
    const ed = e orelse return .invalid_edit;
    const dst = out orelse {
        ed.abort();
        return .invalid_edit;
    };
    return ed.commit(dst, refusal);
}

pub export fn lw_edit_abort(e: ?*edit.Edit) callconv(.c) void {
    if (e) |ed| ed.abort();
}
