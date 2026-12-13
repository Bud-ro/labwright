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

fn status(e: anyerror) Status {
    return switch (e) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
        error.NotRsrc => .not_rsrc,
        error.NoFileInside => .no_file_inside,
        error.Truncated => .truncated,
        error.Damaged => .damaged,
        else => .not_rsrc,
    };
}

fn fatal(e: lazy.Error, t: ?Table) noreturn {
    const what = switch (e) {
        error.OutOfMemory => "out of memory",
        error.TooLarge => "a table or pool past 4 GiB",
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
    const d = doc orelse return .bad_argument;
    const dst = inner orelse return .bad_argument;
    const all = d.get(.section);
    if (section >= all.len or all[section].body_table != Table.file.id()) return .bad_argument;
    dst.* = d.inner(all[section].body) orelse return .bad_argument;
    return .ok;
}

pub export fn lw_retain(doc: ?*const Doc) callconv(.c) void {
    if (doc) |d| mut(d).retain();
}

pub export fn lw_release(doc: ?*const Doc) callconv(.c) void {
    if (doc) |d| mut(d).release();
}

pub export fn lw_emit(doc: ?*const Doc, form: emit.Form, out: ?[*]u8, cap: usize, len: ?*usize) callconv(.c) Status {
    const d = doc orelse return .bad_argument;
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
