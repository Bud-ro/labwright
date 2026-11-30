const std = @import("std");
const builtin = @import("builtin");
const lw = @import("labwright_rsrc");
const t = lw.tables;

const allocator: std.mem.Allocator = if (builtin.cpu.arch.isWasm())
    std.heap.wasm_allocator
else if (builtin.link_libc)
    std.heap.c_allocator
else
    std.heap.smp_allocator;

const Handle = struct {
    references: std.atomic.Value(u32),
    doc: lw.Doc,
};

const bytes_header_len = @sizeOf(u64);

fn finish(result: anyerror!lw.Doc, out: *?*Handle, diagnostic: lw.Diagnostic, detail: ?*u64) t.Status {
    if (detail) |to| to.* = diagnostic.detail;
    var doc = result catch |err| return t.statusOf(@errorCast(err));
    doc.file = &.{};
    const handle = allocator.create(Handle) catch {
        doc.deinit();
        return .out_of_memory;
    };
    handle.* = .{ .references = .init(1), .doc = doc };
    out.* = handle;
    return .ok;
}

export fn lw_parse(file: [*]const u8, len: usize, flags: t.ParseFlags, out: *?*Handle, detail: ?*u64) t.Status {
    var diagnostic: lw.Diagnostic = .{};
    out.* = null;
    const result = lw.Doc.parse(allocator, file[0..len], .{ .heaps = flags.heaps, .diagnostic = &diagnostic });
    return finish(result, out, diagnostic, detail);
}

export fn lw_parse_sections(
    file: [*]const u8,
    file_len: usize,
    inflated: [*]const u8,
    inflated_len: usize,
    sections: [*]const t.LooseSection,
    n: usize,
    flags: t.ParseFlags,
    out: *?*Handle,
    detail: ?*u64,
) t.Status {
    var diagnostic: lw.Diagnostic = .{};
    out.* = null;
    const result = lw.Doc.ofSections(allocator, file[0..file_len], inflated[0..inflated_len], sections[0..n], .{
        .heaps = flags.heaps,
        .diagnostic = &diagnostic,
    });
    return finish(result, out, diagnostic, detail);
}

export fn lw_columns(handle: *const Handle, out: *t.Layout) void {
    out.* = handle.doc.layout();
}

export fn lw_emit(
    handle: *const Handle,
    file: [*]const u8,
    file_len: usize,
    edits: [*]const t.FlatEdit,
    n: usize,
    payloads: [*]const u8,
    payloads_len: usize,
    flags: t.EmitFlags,
    out: *?[*]u8,
    out_len: *usize,
    detail: ?*u64,
) t.Status {
    out.* = null;
    out_len.* = 0;
    var diagnostic: lw.Diagnostic = .{};
    defer if (detail) |to| {
        to.* = diagnostic.detail;
    };
    const list = allocator.alloc(lw.Edit, n) catch return .out_of_memory;
    defer allocator.free(list);
    var at: usize = 0;
    for (list, edits[0..n]) |*edit, flat| {
        if (flat.len > payloads_len - at) return .file_mismatch;
        edit.* = .{ .sec_rel = flat.sec_rel, .payload = payloads[at..][0..flat.len], .deflate = flat.flags.deflate };
        at += flat.len;
    }
    const emitted = lw.emitAfter(allocator, bytes_header_len, &handle.doc.tables, file[0..file_len], list, .{
        .realign = flags.realign,
        .diagnostic = &diagnostic,
    }) catch |err| return t.statusOf(@errorCast(err));
    std.mem.writeInt(u64, emitted[0..bytes_header_len], emitted.len, .little);
    out.* = emitted[bytes_header_len..].ptr;
    out_len.* = emitted.len - bytes_header_len;
    return .ok;
}

export fn lw_bytes_free(emitted: ?[*]u8) void {
    const start = (emitted orelse return) - bytes_header_len;
    const len: usize = @intCast(std.mem.readInt(u64, start[0..bytes_header_len], .little));
    allocator.free(start[0..len]);
}

export fn lw_retain(handle: *Handle) void {
    _ = handle.references.fetchAdd(1, .monotonic);
}

export fn lw_release(handle: *Handle) void {
    if (handle.references.fetchSub(1, .acq_rel) != 1) return;
    handle.doc.deinit();
    allocator.destroy(handle);
}

test "a document is parsed, laid out, edited and released through the C ABI" {
    const file = [_]u8{ 'R', 'S', 'R', 'C', '\r', '\n', 0, 3, 'L', 'V', 'I', 'N', 'L', 'B', 'V', 'W', 0, 0, 0, 0x24, 0, 0, 0, 0x3f, 0, 0, 0, 0x20, 0, 0, 0, 4, 1, 2, 3, 4 } ++
        [_]u8{ 'R', 'S', 'R', 'C', '\r', '\n', 0, 3, 'L', 'V', 'I', 'N', 'L', 'B', 'V', 'W', 0, 0, 0, 0x24, 0, 0, 0, 0x3f, 0, 0, 0, 0x20, 0, 0, 0, 4 } ++
        @as([12]u8, @splat(0)) ++ [_]u8{ 0, 0, 0, 0x34, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 'h', 'i' };
    var handle: ?*Handle = null;
    var detail: u64 = 0;
    try std.testing.expectEqual(t.Status.too_small, lw_parse(&file, 10, .{ .heaps = true }, &handle, &detail));
    try std.testing.expectEqual(null, handle);
    try std.testing.expectEqual(t.Status.ok, lw_parse(&file, file.len, .{ .heaps = true }, &handle, &detail));
    const doc = handle.?;
    var layout: t.Layout = undefined;
    lw_columns(doc, &layout);
    const data_size = @backingInt(t.ColumnId.container_data_size);
    try std.testing.expectEqual(1, layout.column_len[data_size]);
    const tables: [*]const u8 = @ptrFromInt(@as(usize, @intCast(layout.buffer_address[@backingInt(t.BufferId.tables)])));
    const column: [*]const u32 = @ptrCast(@alignCast(tables + @as(usize, @intCast(layout.column_offset[data_size]))));
    try std.testing.expectEqual(4, column[0]);

    var out: ?[*]u8 = null;
    var out_len: usize = 0;
    const edits = [_]t.FlatEdit{.{ .sec_rel = 9, .len = 1, .flags = .{} }};
    try std.testing.expectEqual(t.Status.no_section_to_edit, lw_emit(doc, &file, file.len, &edits, 1, "x", 1, .{}, &out, &out_len, &detail));
    try std.testing.expectEqual(9, detail);
    try std.testing.expectEqual(t.Status.ok, lw_emit(doc, &file, file.len, &edits, 0, "", 0, .{ .realign = true }, &out, &out_len, &detail));
    try std.testing.expectEqualSlices(u8, &file, out.?[0..out_len]);
    lw_bytes_free(out);
    lw_bytes_free(null);
    lw_retain(doc);
    lw_release(doc);
    lw_release(doc);
}

test "loose sections become a document through the C ABI, or name the one out of range" {
    const stored = [_]u8{ 1, 2, 3 };
    const inflated = [_]u8{ 4, 5 };
    var sections = [_]t.LooseSection{
        .{ .tag = 1, .index = 0, .sec_rel = 0, .stored_at = 0, .stored_len = 3, .body_at = 0, .body_len = 3, .compressed = 0 },
        .{ .tag = 2, .index = 1, .sec_rel = 8, .stored_at = 1, .stored_len = 2, .body_at = 0, .body_len = 2, .compressed = 1 },
    };
    var handle: ?*Handle = null;
    var detail: u64 = 0;
    try std.testing.expectEqual(t.Status.ok, lw_parse_sections(&stored, stored.len, &inflated, inflated.len, &sections, sections.len, .{ .heaps = true }, &handle, &detail));
    var layout: t.Layout = undefined;
    lw_columns(handle.?, &layout);
    try std.testing.expectEqual(2, layout.column_len[@backingInt(t.ColumnId.section_tag)]);
    try std.testing.expectEqual(0, layout.column_len[@backingInt(t.ColumnId.container_data_size)]);
    try std.testing.expectEqual(inflated.len, layout.buffer_size[@backingInt(t.BufferId.inflated)]);
    const copied: [*]const u8 = @ptrFromInt(@as(usize, @intCast(layout.buffer_address[@backingInt(t.BufferId.inflated)])));
    try std.testing.expectEqualSlices(u8, &inflated, copied[0..inflated.len]);
    try std.testing.expect(copied != @as([*]const u8, &inflated));
    lw_release(handle.?);

    sections[1].body_len = 3;
    try std.testing.expectEqual(t.Status.bad_section_span, lw_parse_sections(&stored, stored.len, &inflated, inflated.len, &sections, sections.len, .{}, &handle, &detail));
    try std.testing.expectEqual(null, handle);
    try std.testing.expectEqual(1, detail);
}
