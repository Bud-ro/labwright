const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const parse = @import("parse.zig");
const emit = @import("emit.zig");
const edit = @import("edit.zig");
const enums = @import("enums.zig");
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
    std.debug.panic("labwright_rsrc: {s} while computing {s}", .{ what, if (t) |x| @tagName(x) else "the catalogue pool" });
}

pub fn catalogueText(s: Span) []const u8 {
    const bytes = enums.catalogueBytes() catch |e| fatal(e, null);
    return bytes[s.at..][0..s.len];
}

fn mut(doc: *const Doc) *Doc {
    return @constCast(doc);
}

pub export fn lw_parse(bytes: ?[*]const u8, len: usize, out: ?**Doc) callconv(.c) Status {
    const dst = out orelse return .bad_argument;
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
    if (lazy.isCatalogue(t)) {
        r = lazy.catalogueRows(t) catch |e| fatal(e, t);
    } else {
        r = lazy.table(doc orelse return null, t) catch |e| fatal(e, t);
    }
    return r.ptr;
}

pub export fn lw_pool(doc: ?*const Doc, len: ?*usize) callconv(.c) ?[*]const u8 {
    const bytes = if (doc) |d| d.publishedPool() else enums.catalogueBytes() catch |e| fatal(e, null);
    if (len) |l| l.* = bytes.len;
    return if (bytes.len == 0) null else bytes.ptr;
}

pub export fn lw_find(doc: ?*const Doc, table: u16, key: u64) callconv(.c) u32 {
    const t = Table.of(table) orelse return rows.none;
    const found = if (lazy.isCatalogue(t)) lazy.catalogueFind(t, key) catch |e| fatal(e, t) else lazy.find(doc orelse return rows.none, t, key) catch |e| fatal(e, t);
    return found orelse rows.none;
}

pub export fn lw_open(doc: ?*const Doc, section: u32, inner: ?**Doc) callconv(.c) Status {
    const d = doc orelse return .bad_argument;
    const dst = inner orelse return .bad_argument;
    dst.* = d.openSection(section) orelse return .bad_argument;
    return .ok;
}

pub export fn lw_retain(doc: ?*const Doc) callconv(.c) void {
    if (doc) |d| mut(d).retain();
}

pub export fn lw_release(doc: ?*const Doc) callconv(.c) void {
    if (doc) |d| mut(d).release();
}

pub export fn lw_emit(doc: ?*const Doc, form: c_int, out: ?[*]u8, cap: usize, len: ?*usize) callconv(.c) Status {
    const d = doc orelse return .bad_argument;
    const f = std.enums.fromInt(emit.Form, form) orelse return .bad_argument;
    var p = emit.plan(d, f) catch |e| return status(e);
    defer p.deinit();
    const total: usize = @intCast(p.total);
    if (len) |l| l.* = total;
    if (cap < total) return .buffer_too_small;
    const dst = out orelse return .bad_argument;
    emit.write(&p, dst[0..total]) catch |e| return status(e);
    return .ok;
}

pub export fn lw_short_text(v: u32, out: ?*[4]u8) callconv(.c) usize {
    var buf: [4]u8 = undefined;
    const text = @import("lib.zig").shortText(v, &buf);
    if (out) |o| @memcpy(o[0..text.len], text);
    return text.len;
}

pub export fn lw_edit_begin(base: ?*const Doc, out: ?**edit.Edit) callconv(.c) Status {
    const d = base orelse return .bad_argument;
    const dst = out orelse return .bad_argument;
    dst.* = edit.Edit.begin(mut(d)) catch return .out_of_memory;
    return .ok;
}

pub export fn lw_edit_bytes(e: ?*edit.Edit, bytes: ?[*]const u8, len: usize, at: ?*Span) callconv(.c) Status {
    const ed = e orelse return .bad_argument;
    const dst = at orelse return .bad_argument;
    const src: []const u8 = if (len == 0) &.{} else (bytes orelse return .bad_argument)[0..len];
    const span = ed.bytes(src);
    if (span.at == rows.none) return .out_of_memory;
    dst.* = span;
    return .ok;
}

pub export fn lw_edit_table(e: ?*edit.Edit, table: u16, data: ?*const anyopaque, count: u32) callconv(.c) Status {
    const ed = e orelse return .bad_argument;
    return ed.table(table, data, count);
}

pub export fn lw_edit_commit(e: ?*edit.Edit, out: ?**Doc, refusal: ?*rows.Refusal) callconv(.c) Status {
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
