const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const parse = @import("parse.zig");
const emit = @import("emit.zig");
const edit = @import("edit.zig");
const catalog_pool = @import("catalogue_pool.zig");
const declared = @import("api");
const lazy = @import("lazy.zig");
const Doc = doc_file.Doc;
const Table = rows.Table;
const Status = rows.Status;
const Span = rows.Span;

const status = @import("lib.zig").status;

fn fatal(e: lazy.Error, t: ?Table) noreturn {
    const what = switch (e) {
        error.OutOfMemory => "out of memory",
        error.TooLarge => "a table or pool past 4 GiB",
        error.Damaged => "stored tables that do not describe a file",
    };
    std.debug.panic("labwright_rsrc: {s} while computing {s}", .{ what, if (t) |x| @tagName(x) else "the catalog pool" });
}

pub fn catalogText(s: Span) []const u8 {
    return catalog_pool.bytes[s.at..][0..s.len];
}

fn mut(doc: *const Doc) *Doc {
    return @constCast(doc);
}

pub export fn lw_parse(bytes: ?[*]const u8, len: usize, out: ?*?*Doc) callconv(.c) Status {
    const dst = out orelse return .bad_argument;
    dst.* = null;
    const src: []const u8 = if (len == 0) &.{} else (bytes orelse return .bad_argument)[0..len];
    dst.* = parse.parseFile(src) catch |e| return status(e);
    return .ok;
}

pub export fn lw_rows(doc: ?*const Doc, table: u16, count: ?*u32) callconv(.c) ?*const anyopaque {
    var r: lazy.Raw = .{ .ptr = null, .count = 0 };
    defer if (count) |c| {
        c.* = r.count;
    };
    const t = Table.of(table) orelse return null;
    if (lazy.isCatalog(t)) {
        r = lazy.catalogRows(t) catch |e| fatal(e, t);
    } else {
        r = lazy.table(doc orelse return null, t) catch |e| fatal(e, t);
    }
    return r.ptr;
}

pub export fn lw_pool(doc: ?*const Doc, len: ?*usize) callconv(.c) ?[*]const u8 {
    const bytes: []const u8 = if (doc) |d| d.publishedPool() else &catalog_pool.bytes;
    if (len) |l| l.* = bytes.len;
    return if (bytes.len == 0) null else bytes.ptr;
}

pub export fn lw_find(doc: ?*const Doc, table: u16, key: u64) callconv(.c) u32 {
    const t = Table.of(table) orelse return rows.none;
    const found = if (lazy.isCatalog(t)) lazy.catalogFind(t, key) catch |e| fatal(e, t) else lazy.find(doc orelse return rows.none, t, key) catch |e| fatal(e, t);
    return found orelse rows.none;
}

pub export fn lw_open(doc: ?*const Doc, section: u32, inner: ?*?*Doc) callconv(.c) Status {
    const dst = inner orelse return .bad_argument;
    dst.* = null;
    const d = doc orelse return .bad_argument;
    dst.* = d.openSection(section) orelse return .bad_argument;
    return .ok;
}

pub export fn lw_table_count() callconv(.c) u16 {
    return Table.count;
}

pub export fn lw_row_size(table: u16) callconv(.c) u16 {
    const t = Table.of(table) orelse return 0;
    return @intCast(rows.rowSize(t));
}

pub export fn lw_retain(doc: ?*const Doc) callconv(.c) void {
    if (doc) |d| mut(d).retain();
}

pub export fn lw_release(doc: ?*const Doc) callconv(.c) void {
    if (doc) |d| mut(d).release();
}

pub export fn lw_emit(doc: ?*const Doc, form: c_int, out: ?[*]u8, cap: usize, len: ?*usize) callconv(.c) Status {
    const d = doc orelse return .bad_argument;
    const f = for (std.enums.values(emit.Form)) |v| {
        if (@backingInt(v) == form) break v;
    } else return .bad_argument;
    var p = emit.plan(d, f) catch |e| return status(e);
    defer p.deinit();
    const total: usize = @intCast(p.total);
    if (len) |l| l.* = total;
    if (cap < total) return .buffer_too_small;
    const dst = out orelse return .bad_argument;
    emit.write(&p, dst[0..total]) catch |e| return status(e);
    return .ok;
}

pub export fn lw_edit_begin(base: ?*const Doc, out: ?*?*edit.Edit) callconv(.c) Status {
    const dst = out orelse return .bad_argument;
    dst.* = null;
    const d = base orelse return .bad_argument;
    dst.* = edit.Edit.begin(mut(d)) catch return .out_of_memory;
    return .ok;
}

pub export fn lw_edit_bytes(e: ?*edit.Edit, bytes: ?[*]const u8, len: usize, at: ?*Span) callconv(.c) Status {
    const ed = e orelse return .bad_argument;
    const dst = at orelse return .bad_argument;
    const src: []const u8 = if (len == 0) &.{} else (bytes orelse return .bad_argument)[0..len];
    dst.* = ed.bytes(src) catch |err| return switch (err) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
    };
    return .ok;
}

pub export fn lw_edit_table(e: ?*edit.Edit, table: u16, data: ?*const anyopaque, count: u32) callconv(.c) Status {
    const ed = e orelse return .bad_argument;
    return ed.table(table, data, count);
}

pub export fn lw_edit_commit(e: ?*edit.Edit, out: ?*?*Doc, refusal: ?*rows.Refusal) callconv(.c) Status {
    if (out) |dst| dst.* = null;
    const ed = e orelse return .bad_argument;
    const dst = out orelse {
        ed.abort();
        return .bad_argument;
    };
    return ed.commit(dst, refusal);
}

pub export fn lw_edit_abort(e: ?*edit.Edit) callconv(.c) void {
    if (e) |ed| ed.abort();
}

fn sameClass(comptime A: type, comptime B: type) bool {
    const a = @typeInfo(A);
    const b = @typeInfo(B);
    if (std.meta.activeTag(a) == .optional and std.meta.activeTag(b) == .optional) return true;
    if (std.meta.activeTag(a) == .void or std.meta.activeTag(b) == .void) return A == B;
    return @sizeOf(A) == @sizeOf(B) and std.meta.activeTag(a) != .optional and std.meta.activeTag(b) != .optional;
}

comptime {
    @setEvalBranchQuota(100_000);
    var exported = 0;
    for (@typeInfo(declared).@"struct".decl_names) |name| {
        const v = @field(declared, name);
        if (@typeInfo(@TypeOf(v)) != .@"struct" or !@hasDecl(@TypeOf(v), "signature")) continue;
        const want = @typeInfo(@TypeOf(v).signature).@"fn";
        const have = @typeInfo(@TypeOf(@field(@This(), name))).@"fn";
        if (want.param_types.len != have.param_types.len or !sameClass(want.return_type.?, have.return_type.?)) @compileError(name ++ " is not exported as declared");
        for (want.param_types, have.param_types) |w, h| if (!sameClass(w.?, h.?)) @compileError(name ++ " takes a parameter otherwise than declared");
        exported += 1;
    }
    var all = 0;
    for (@typeInfo(@This()).@"struct".decl_names) |name| {
        if (std.mem.startsWith(u8, name, "lw_") and @typeInfo(@TypeOf(@field(@This(), name))) == .@"fn") all += 1;
    }
    if (all != exported) @compileError("a function is exported that is not declared");
}
