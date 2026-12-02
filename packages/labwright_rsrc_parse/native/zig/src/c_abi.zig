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

fn report(detail: ?*u64, diagnostic: lw.Diagnostic, status: t.Status) t.Status {
    if (detail) |to| to.* = diagnostic.detail;
    return status;
}

export fn lw_parse(file: [*]const u8, len: usize, flags: t.ParseFlags, out: *?*t.Header, detail: ?*u64) t.Status {
    var diagnostic: lw.Diagnostic = .{};
    out.* = null;
    const doc = lw.Doc.parse(allocator, file[0..len], .{ .heaps = flags.heaps, .spans = flags.spans, .diagnostic = &diagnostic }) catch |err| {
        return report(detail, diagnostic, t.statusOf(err));
    };
    out.* = @ptrCast(doc.block.ptr);
    return report(detail, diagnostic, .ok);
}

export fn lw_parse_sections(
    file: [*]const u8,
    file_len: usize,
    inflated: [*]const u8,
    inflated_len: usize,
    sections: [*]const t.LooseSection,
    n: usize,
    flags: t.ParseFlags,
    out: *?*t.Header,
    detail: ?*u64,
) t.Status {
    var diagnostic: lw.Diagnostic = .{};
    out.* = null;
    const doc = lw.Doc.fromSections(allocator, file[0..file_len], inflated[0..inflated_len], sections[0..n], .{
        .heaps = flags.heaps,
        .spans = flags.spans,
        .diagnostic = &diagnostic,
    }) catch |err| return report(detail, diagnostic, t.statusOf(err));
    out.* = @ptrCast(doc.block.ptr);
    return report(detail, diagnostic, .ok);
}

export fn lw_parse_types(data: [*]const u8, len: usize, frame: u32, at: u32, count: u32, out: *?*t.Header, detail: ?*u64) t.Status {
    out.* = null;
    const named = std.enums.fromInt(t.TypeFrame, frame) orelse return report(detail, .{ .detail = frame }, .bad_type_frame);
    const doc = lw.Doc.fromTypes(allocator, data[0..len], .{ .frame = named, .at = at, .count = count }) catch |err| {
        return report(detail, .{}, t.statusOf(err));
    };
    out.* = @ptrCast(doc.block.ptr);
    return report(detail, .{}, .ok);
}

export fn lw_encode_type(spec: *const t.TypeSpec, words: [*]const u32, texts: [*]const u8, texts_len: usize, out: *?*t.BytesHeader, detail: ?*u64) t.Status {
    out.* = null;
    const diagnostic: lw.Diagnostic = .{ .detail = spec.code };
    var encoded: std.ArrayList(u8) = .empty;
    defer encoded.deinit(allocator);
    lw.types.encodeSpec(allocator, &encoded, spec.*, words[0..spec.words], texts[0..texts_len]) catch |err| return report(detail, diagnostic, t.statusOf(err));
    out.* = bytesBlock(encoded.items) catch return report(detail, diagnostic, .out_of_memory);
    return report(detail, diagnostic, .ok);
}

export fn lw_edit_types(
    data: [*]const u8,
    len: usize,
    edit: u32,
    index: u32,
    descriptor: [*]const u8,
    descriptor_len: usize,
    indices: [*]const u32,
    n: usize,
    out: *?*t.BytesHeader,
    detail: ?*u64,
) t.Status {
    out.* = null;
    const diagnostic: lw.Diagnostic = .{ .detail = edit };
    const named = std.enums.fromInt(t.TypeEdit, edit) orelse return report(detail, diagnostic, .bad_type_edit);
    var edited: std.ArrayList(u8) = .empty;
    defer edited.deinit(allocator);
    lw.types.editPool(allocator, &edited, data[0..len], switch (named) {
        .append => .{ .append = descriptor[0..descriptor_len] },
        .replace => .{ .replace = .{ .index = index, .descriptor = descriptor[0..descriptor_len] } },
        .top_level => .{ .top_level = indices[0..n] },
    }) catch |err| return report(detail, diagnostic, t.statusOf(err));
    out.* = bytesBlock(edited.items) catch return report(detail, diagnostic, .out_of_memory);
    return report(detail, diagnostic, .ok);
}

export fn lw_check_block(tag: u32, body: [*]const u8, len: usize, version: u32, flags: t.CheckFlags, out: *t.BlockCheck) t.Status {
    if (len > t.max_file_bytes) return .too_large;
    const layout = lw.block_layouts.layoutOf(tag, body[0..len]);
    const checked = lw.blocks.check(allocator, layout, body[0..len], if (flags.versioned) .of(version) else null) catch return .out_of_memory;
    out.* = .{ .layout = @backingInt(layout), .fault = @backingInt(checked.fault), .fault_at = checked.fault_at, .end = checked.end, .undecoded = checked.undecoded };
    return .ok;
}

export fn lw_account_image(tag: u32, body: [*]const u8, len: usize, out: *t.ImageAccounting) t.Status {
    if (len > t.max_file_bytes) return .too_large;
    const layout = lw.block_layouts.layoutOf(tag, body[0..len]);
    const counted = lw.images.account(allocator, layout, body[0..len]) catch return .out_of_memory;
    const checked = if (counted == null) lw.blocks.check(allocator, layout, body[0..len], null) catch return .out_of_memory else lw.blocks.Decoded{};
    out.* = counted orelse .{ .layout = @backingInt(layout), .fault = @backingInt(checked.fault) };
    return .ok;
}

export fn lw_account(file: [*]const u8, len: usize, out: [*]u64, detail: ?*u64) t.Status {
    var diagnostic: lw.Diagnostic = .{};
    const totals = lw.accounting.account(allocator, file[0..len], &diagnostic) catch |err| return report(detail, diagnostic, t.statusOf(err));
    @memcpy(out, &totals.values);
    return report(detail, diagnostic, .ok);
}

fn bytesBlock(data: []const u8) std.mem.Allocator.Error!*t.BytesHeader {
    const size = @sizeOf(t.BytesHeader) + data.len;
    const block = try allocator.alignedAlloc(u8, lw.block_alignment, size);
    const bytes: *t.BytesHeader = @ptrCast(block.ptr);
    bytes.size = size;
    @memcpy(block[@sizeOf(t.BytesHeader)..], data);
    return bytes;
}

fn blockOf(header: *const t.Header) lw.Block {
    const start: [*]align(lw.block_alignment.toByteUnits()) u8 = @ptrCast(@constCast(header));
    return start[0..@intCast(header.size)];
}

export fn lw_emit(
    header: *const t.Header,
    edits: [*]const t.FlatEdit,
    n: usize,
    payloads: [*]const u8,
    payloads_len: usize,
    flags: t.EmitFlags,
    out: *?*t.BytesHeader,
    detail: ?*u64,
) t.Status {
    out.* = null;
    var diagnostic: lw.Diagnostic = .{};
    const list = allocator.alloc(lw.Edit, n) catch return report(detail, diagnostic, .out_of_memory);
    defer allocator.free(list);
    var at: usize = 0;
    for (list, edits[0..n], 0..) |*edit, flat, i| {
        if (flat.len > payloads_len - at) {
            diagnostic.detail = i;
            return report(detail, diagnostic, .edit_payload_out_of_range);
        }
        edit.* = .{ .sec_rel = flat.sec_rel, .payload = payloads[at..][0..flat.len], .deflate = flat.flags.deflate };
        at += flat.len;
    }
    const doc: lw.Doc = .fromBlock(blockOf(header));
    const emitted = doc.emit(allocator, list, .{ .realign = flags.realign, .diagnostic = &diagnostic }) catch |err| {
        return report(detail, diagnostic, t.statusOf(err));
    };
    defer allocator.free(emitted);
    out.* = bytesBlock(emitted) catch return report(detail, diagnostic, .out_of_memory);
    return report(detail, diagnostic, .ok);
}

export fn lw_free(block: ?*align(lw.block_alignment.toByteUnits()) anyopaque) void {
    const bytes: *t.BytesHeader = @ptrCast(block orelse return);
    const start: [*]align(lw.block_alignment.toByteUnits()) u8 = @ptrCast(bytes);
    allocator.free(start[0..@intCast(bytes.size)]);
}

fn column(comptime Element: type, header: *const t.Header, id: t.ColumnId) []const Element {
    const start: [*]const u8 = @ptrCast(header);
    const first: [*]const Element = @ptrCast(@alignCast(start + @as(usize, @intCast(header.column_offset[@backingInt(id)]))));
    return first[0..@intCast(header.column_len[@backingInt(id)])];
}

test "a document is parsed, read, edited and released through the C ABI" {
    const file_header = [_]u8{ 'R', 'S', 'R', 'C', '\r', '\n', 0, 3, 'L', 'V', 'I', 'N', 'L', 'B', 'V', 'W', 0, 0, 0, 0x28, 0, 0, 0, 0x5b, 0, 0, 0, 0x20, 0, 0, 0, 8 };
    const file = file_header ++ [_]u8{ 0, 0, 0, 4, 1, 2, 3, 4 } ++ file_header ++ @as([12]u8, @splat(0)) ++ [_]u8{ 0, 0, 0, 0x34, 0, 0, 0, 0x58, 0, 0, 0, 0 } ++
        [_]u8{ 'L', 'V', 'S', 'R', 0, 0, 0, 0, 0, 0, 0, 0x10 } ++ @as([12]u8, @splat(0)) ++ @as([8]u8, @splat(0)) ++ [_]u8{ 2, 'h', 'i' };
    var doc: ?*t.Header = null;
    var detail: u64 = 0;
    try std.testing.expectEqual(t.Status.too_small, lw_parse(&file, 10, .{ .heaps = true }, &doc, &detail));
    try std.testing.expectEqual(null, doc);
    try std.testing.expectEqual(t.Status.ok, lw_parse(&file, file.len, .{ .heaps = true }, &doc, null));
    const header = doc.?;
    try std.testing.expectEqualSlices(u32, &.{8}, column(u32, header, .container_data_size));
    try std.testing.expectEqualSlices(u32, &.{4}, column(u32, header, .section_stored_len));
    try std.testing.expectEqualSlices(u32, &.{2}, column(u32, header, .section_name_len));
    try std.testing.expectEqualSlices(u8, &file, column(u8, header, .arena_file));

    var out: ?*t.BytesHeader = null;
    const edits = [_]t.FlatEdit{.{ .sec_rel = 9, .len = 1, .flags = .{} }};
    try std.testing.expectEqual(t.Status.no_section_to_edit, lw_emit(header, &edits, 1, "x", 1, .{}, &out, &detail));
    try std.testing.expectEqual(9, detail);
    try std.testing.expectEqual(null, out);
    try std.testing.expectEqual(t.Status.edit_payload_out_of_range, lw_emit(header, &edits, 1, "", 0, .{}, &out, &detail));
    try std.testing.expectEqual(0, detail);
    try std.testing.expectEqual(t.Status.ok, lw_emit(header, &edits, 0, "", 0, .{ .realign = true }, &out, &detail));
    const emitted: [*]const u8 = @ptrCast(out.?);
    try std.testing.expectEqual(@sizeOf(t.BytesHeader) + file.len, out.?.size);
    try std.testing.expectEqualSlices(u8, &file, emitted[@sizeOf(t.BytesHeader)..][0..file.len]);
    lw_free(out);
    lw_free(null);
    lw_free(header);
}

test "loose sections become a document through the C ABI, or name the one out of range" {
    const stored = [_]u8{ 1, 2, 3 };
    const inflated = [_]u8{ 4, 5 };
    var sections = [_]t.LooseSection{
        .{ .tag = 1, .index = 0, .sec_rel = 0, .stored_at = 0, .stored_len = 3, .body_at = 0, .body_len = 3, .compressed = 0 },
        .{ .tag = 2, .index = 1, .sec_rel = 8, .stored_at = 1, .stored_len = 2, .body_at = 0, .body_len = 2, .compressed = 1 },
    };
    var doc: ?*t.Header = null;
    var detail: u64 = 0;
    try std.testing.expectEqual(t.Status.ok, lw_parse_sections(&stored, stored.len, &inflated, inflated.len, &sections, sections.len, .{ .heaps = true }, &doc, &detail));
    const header = doc.?;
    try std.testing.expectEqualSlices(u32, &.{ 1, 2 }, column(u32, header, .section_tag));
    try std.testing.expectEqual(0, column(u32, header, .container_data_size).len);
    try std.testing.expectEqualSlices(u8, &inflated, column(u8, header, .arena_inflated));
    try std.testing.expectEqualSlices(u8, &stored, column(u8, header, .arena_file));
    var out: ?*t.BytesHeader = null;
    try std.testing.expectEqual(t.Status.no_container, lw_emit(header, &[_]t.FlatEdit{}, 0, "", 0, .{}, &out, &detail));
    lw_free(header);

    sections[1].body_len = 3;
    try std.testing.expectEqual(t.Status.bad_section_span, lw_parse_sections(&stored, stored.len, &inflated, inflated.len, &sections, sections.len, .{}, &doc, &detail));
    try std.testing.expectEqual(null, doc);
    try std.testing.expectEqual(1, detail);
}

test "a run of type descriptors becomes a document through the C ABI, or names the frame it does not know" {
    const pool = [_]u8{ 0, 0, 0, 1, 0, 4, 0, 0x21, 0, 1, 0, 0 };
    var doc: ?*t.Header = null;
    var detail: u64 = 0;
    try std.testing.expectEqual(t.Status.ok, lw_parse_types(&pool, pool.len, @backingInt(t.TypeFrame.pool), 0, 0, &doc, &detail));
    const header = doc.?;
    try std.testing.expectEqualSlices(u32, &.{1}, column(u32, header, .type_pool_types_count));
    try std.testing.expectEqualSlices(u8, &.{0x21}, column(u8, header, .type_code));
    try std.testing.expectEqualSlices(u32, &.{0}, column(u32, header, .type_word_value));
    try std.testing.expectEqualSlices(u32, &.{pool.len}, column(u32, header, .section_body_len));
    try std.testing.expectEqualSlices(u8, &pool, column(u8, header, .arena_file));
    lw_free(header);

    try std.testing.expectEqual(t.Status.ok, lw_parse_types(&pool, pool.len - 1, @backingInt(t.TypeFrame.pool), 0, 0, &doc, null));
    try std.testing.expectEqualSlices(u8, &.{@backingInt(t.TypeFault.top_level_list)}, column(u8, doc.?, .type_pool_fault));
    try std.testing.expectEqual(0, column(u8, doc.?, .type_code).len);
    lw_free(doc);

    try std.testing.expectEqual(t.Status.ok, lw_parse_types(&pool, pool.len, @backingInt(t.TypeFrame.inline_run), 4, 1, &doc, null));
    try std.testing.expectEqualSlices(u32, &.{ 4, 4 }, &.{ column(u32, doc.?, .type_pool_descriptors_at)[0], column(u32, doc.?, .type_pool_descriptors_len)[0] });
    lw_free(doc);

    const unknown_frame = std.enums.values(t.TypeFrame).len;
    try std.testing.expectEqual(t.Status.bad_type_frame, lw_parse_types(&pool, pool.len, unknown_frame, 0, 0, &doc, &detail));
    try std.testing.expectEqual(null, doc);
    try std.testing.expectEqual(unknown_frame, detail);
}

test "a type descriptor is encoded through the C ABI, or the code it cannot encode is named" {
    var out: ?*t.BytesHeader = null;
    var detail: u64 = 0;
    var spec: t.TypeSpec = .{ .code = lw.types.Code.cluster.byte(), .flags = 0, .value = 0, .words = 2, .texts = 0, .labelled = 1, .trailer_len = 0 };
    try std.testing.expectEqual(t.Status.ok, lw_encode_type(&spec, &[_]u32{ 0, 1 }, "\x02ab", 3, &out, &detail));
    const encoded: [*]const u8 = @ptrCast(out.?);
    try std.testing.expectEqualSlices(u8, &.{ 0, 14, 0x40, 0x50, 0, 2, 0, 0, 0, 1, 2, 'a', 'b', 0 }, encoded[@sizeOf(t.BytesHeader)..@intCast(out.?.size)]);
    lw_free(out);
    spec.code = lw.types.Code.refnum.byte();
    try std.testing.expectEqual(t.Status.bad_type_spec, lw_encode_type(&spec, &[_]u32{ 0, 1 }, "\x02ab", 3, &out, &detail));
    try std.testing.expectEqual(null, out);
    try std.testing.expectEqual(lw.types.Code.refnum.byte(), detail);
}

test "a type pool is edited through the C ABI, or the edit it does not know is named" {
    const pool = [_]u8{ 0, 0, 0, 1, 0, 4, 0, 0x21, 0, 1, 0, 0 };
    const descriptor = [_]u8{ 0, 4, 0, 0x53 };
    var out: ?*t.BytesHeader = null;
    var detail: u64 = 0;
    try std.testing.expectEqual(t.Status.ok, lw_edit_types(&pool, pool.len, @backingInt(t.TypeEdit.append), 0, &descriptor, descriptor.len, &[_]u32{}, 0, &out, &detail));
    const appended: [*]const u8 = @ptrCast(out.?);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 2, 0, 4, 0, 0x21, 0, 4, 0, 0x53, 0, 1, 0, 0 }, appended[@sizeOf(t.BytesHeader)..@intCast(out.?.size)]);
    lw_free(out);
    try std.testing.expectEqual(t.Status.ok, lw_edit_types(&pool, pool.len, @backingInt(t.TypeEdit.top_level), 0, &descriptor, 0, &[_]u32{ 0, 0 }, 2, &out, &detail));
    try std.testing.expectEqual(@sizeOf(t.BytesHeader) + pool.len + 2, out.?.size);
    lw_free(out);
    try std.testing.expectEqual(t.Status.bad_type_edit, lw_edit_types(&pool, pool.len, @backingInt(t.TypeEdit.replace), 1, &descriptor, descriptor.len, &[_]u32{}, 0, &out, &detail));
    try std.testing.expectEqual(null, out);
    try std.testing.expectEqual(@backingInt(t.TypeEdit.replace), detail);
    const unknown_edit = std.enums.values(t.TypeEdit).len;
    try std.testing.expectEqual(t.Status.bad_type_edit, lw_edit_types(&pool, pool.len, unknown_edit, 0, &descriptor, descriptor.len, &[_]u32{}, 0, &out, &detail));
    try std.testing.expectEqual(unknown_edit, detail);
}

test "a body is held to the layout of its tag through the C ABI, by a version or without one" {
    const tag = struct {
        fn word(comptime text: *const [4]u8) u32 {
            return std.mem.readInt(u32, text, .big);
        }
    };
    var out: t.BlockCheck = undefined;
    try std.testing.expectEqual(t.Status.ok, lw_check_block(tag.word("MUID"), &[_]u8{ 0, 0, 0, 7 }, 4, 0, .{}, &out));
    try std.testing.expectEqual(t.BlockCheck{ .layout = @backingInt(t.BlockLayout.max_uid), .fault = @backingInt(t.BlockFault.none), .fault_at = 0, .end = 4, .undecoded = 0 }, out);
    try std.testing.expectEqual(t.Status.ok, lw_check_block(tag.word("MUID"), &[_]u8{ 0, 0, 0, 7, 9 }, 5, 0, .{}, &out));
    try std.testing.expectEqual(t.BlockCheck{ .layout = @backingInt(t.BlockLayout.max_uid), .fault = @backingInt(t.BlockFault.tail), .fault_at = 4, .end = 4, .undecoded = 0 }, out);
    try std.testing.expectEqual(t.Status.ok, lw_check_block(tag.word("GCPR"), &@as([13]u8, @splat(0)), 13, 0, .{}, &out));
    try std.testing.expectEqual(13, out.undecoded);
    try std.testing.expectEqual(t.Status.ok, lw_check_block(tag.word("ZZZZ"), &[_]u8{1}, 1, 0, .{}, &out));
    try std.testing.expectEqual(t.BlockCheck{ .layout = @backingInt(t.BlockLayout.none), .fault = @backingInt(t.BlockFault.none), .fault_at = 0, .end = 0, .undecoded = 0 }, out);
    const store = [_]u8{ 0, 0, 0, 1, 0, 0, 0, 1, 'A', 0, 0, 0, 0 };
    try std.testing.expectEqual(t.Status.ok, lw_check_block(tag.word("VITS"), &store, store.len, 0x20008000, .{ .versioned = true }, &out));
    try std.testing.expectEqual(t.BlockCheck{ .layout = @backingInt(t.BlockLayout.tag_store), .fault = @backingInt(t.BlockFault.none), .fault_at = 0, .end = store.len, .undecoded = 0 }, out);
    try std.testing.expectEqual(t.Status.ok, lw_check_block(tag.word("VITS"), &store, store.len, 0x20008000, .{}, &out));
    try std.testing.expectEqual(t.BlockCheck{ .layout = @backingInt(t.BlockLayout.tag_store), .fault = @backingInt(t.BlockFault.version), .fault_at = 9, .end = 9, .undecoded = 0 }, out);
    try std.testing.expectEqual(t.Status.ok, lw_check_block(tag.word("VITS"), &store, store.len, 0x12008000, .{ .versioned = true }, &out));
    try std.testing.expectEqual(@backingInt(t.BlockFault.variant), out.fault);
    if (@sizeOf(usize) > @sizeOf(u32)) {
        var counted: t.ImageAccounting = undefined;
        try std.testing.expectEqual(t.Status.too_large, lw_check_block(tag.word("GCDI"), &store, t.max_file_bytes + 1, 0, .{}, &out));
        try std.testing.expectEqual(t.Status.too_large, lw_account_image(tag.word("DSIM"), &store, t.max_file_bytes + 1, &counted));
    }
    const pane = [_]u8{ 0, 0, 0, 1, 0, 4, 0, 0x21, 0, 1, 0, 0 };
    try std.testing.expectEqual(t.Status.ok, lw_check_block(tag.word("CONP"), &pane, pane.len, 0x20008000, .{ .versioned = true }, &out));
    try std.testing.expectEqual(t.BlockCheck{ .layout = @backingInt(t.BlockLayout.connector_pane_inline), .fault = @backingInt(t.BlockFault.none), .fault_at = 0, .end = pane.len, .undecoded = 0 }, out);
    try std.testing.expectEqual(t.Status.ok, lw_check_block(tag.word("CONP"), &pane, pane.len, 0, .{}, &out));
    try std.testing.expectEqual(@backingInt(t.BlockFault.version), out.fault);
}
