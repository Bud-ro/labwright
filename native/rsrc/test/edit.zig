const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const heap = internal.section.heap;
const Doc = lw.Doc;
const Table = lw.Table;
const gpa = testing.allocator;
const rsrc = @import("fixtures/rsrc.zig");
const Image = rsrc.Image;
const heapBody = rsrc.heapBody;
const parseBytes = rsrc.parseBytes;
const emitted = rsrc.emitted;
const all_forms = rsrc.all_forms;

// TODO: tests of the edit API go here.

test "an edit copies the tables it does not replace and refuses tables that describe no file" {
    const body = try heapBody(&all_forms);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{ .{ .tag = "BDHb", .payload = body }, .{ .tag = "XTXT", .payload = "text" } } }).build();
    defer gpa.free(image);
    const base = try parseBytes(image);
    defer base.deinit();

    const recs = try gpa.dupe(lw.Record, internal.storage.held(base, lw.Record));
    defer gpa.free(recs);
    recs[1].value = 0x41;
    var first = lw.Edit.begin(gpa, base);
    defer first.deinit();
    try first.replace(lw.Record, recs);
    const kept = try first.commit(null);
    defer kept.deinit();
    try testing.expect(internal.storage.held(base, lw.Section).ptr != internal.storage.held(kept, lw.Section).ptr);
    try testing.expectEqualSlices(lw.Section, internal.storage.held(base, lw.Section), internal.storage.held(kept, lw.Section));
    try testing.expectEqualSlices(u8, internal.storage.storedPool(base), internal.storage.storedPool(kept));
    const out = try emitted(kept, .inflated);
    defer gpa.free(out);
    const at = std.mem.find(u8, out, &.{ 0xfd, 0x00, 0x05, 0x24, 0x01 }).?;
    try testing.expectEqual(0x41, out[at + 5]);

    var refusal: lw.Edit.Refusal = undefined;
    recs[1].value = 0x100;
    try expectRefused(base, lw.Record, recs, &refusal);
    try testing.expectEqual(lw.Deviation.Rule.record_form, refusal.rule);
    try testing.expectEqual(1, refusal.row);
    try testing.expectEqual(Table.record, refusal.table);

    recs[1].value = 0x41;
    recs[1].end = 5;
    try expectRefused(base, lw.Record, recs, &refusal);
    try testing.expectEqual(lw.Deviation.Rule.record_scope, refusal.rule);

    const sections = try gpa.dupe(lw.Section, internal.storage.held(base, lw.Section));
    defer gpa.free(sections);
    sections[1].data_order = 0;
    try expectRefused(base, lw.Section, sections, &refusal);
    try testing.expectEqual(lw.Deviation.Rule.data_order, refusal.rule);

    var rename = lw.Edit.begin(gpa, base);
    defer rename.deinit();
    const name = try rename.bytes("renamed");
    sections[1].data_order = 1;
    sections[1].name = .of(name);
    sections[1].name_order = .of(0);
    try rename.replace(lw.Section, sections);
    const renamed_doc = try rename.commit(&refusal);
    defer renamed_doc.deinit();
    const renamed = try emitted(renamed_doc, .inflated);
    defer gpa.free(renamed);
    try testing.expect(std.mem.endsWith(u8, renamed, "\x07renamed"));
}

fn expectRefused(base: *const Doc, R: type, rows: []const R, refusal: *lw.Edit.Refusal) !void {
    var e = lw.Edit.begin(gpa, base);
    defer e.deinit();
    try e.replace(R, rows);
    try testing.expectError(error.Refused, e.commit(refusal));
}

test "the C edit functions end the edit at commit, keep a failed status for commit and take only stored tables" {
    const c = internal.c;
    const base = try parseBytes(@embedFile("fixtures/minimal.syntheticvi"));
    defer base.deinit();
    const sections = internal.storage.held(base, lw.Section);
    var e: ?*c.lw_edit.zig = null;
    var edited: ?*Doc = null;
    var refusal: lw.Edit.Refusal = undefined;
    var span: lw.fields.Span = undefined;
    try testing.expectEqual(c.Status.bad_argument, c.lw_edit_begin(null, &e));
    try testing.expectEqual(c.Status.ok, c.lw_edit_begin(base, &e));
    try testing.expectEqual(c.Status.invalid_edit, c.lw_edit_table(e, .fault, null, 0));
    try testing.expectEqual(c.Status.bad_argument, c.lw_edit_table(e, .section, null, 1));
    try testing.expectEqual(c.Status.bad_argument, c.lw_edit_bytes(e, null, 1, &span));
    try testing.expectEqual(c.Status.ok, c.lw_edit_table(e, .section, sections.ptr, @intCast(sections.len)));
    try testing.expectEqual(c.Status.ok, c.lw_edit_commit(e, &edited, &refusal));
    edited.?.deinit();
    try testing.expectEqual(c.Status.ok, c.lw_edit_begin(base, &e));
    try testing.expectEqual(c.Status.bad_argument, c.lw_edit_commit(e, null, &refusal));
    try testing.expectEqual(c.Status.ok, c.lw_edit_begin(base, &e));
    c.lw_edit_abort(e);
    c.lw_edit_abort(null);
}

const Committed = struct { refusal: lw.Edit.Refusal, doc: ?*Doc };

fn commitHeap(base: *const Doc, recs: []const lw.Record, items: []const lw.Item) !Committed {
    var e = lw.Edit.begin(gpa, base);
    defer e.deinit();
    try e.replace(lw.Record, recs);
    try e.replace(lw.Item, items);
    var refusal: lw.Edit.Refusal = undefined;
    const doc = e.commit(&refusal) catch |err| switch (err) {
        error.Refused => null,
        error.OutOfMemory, error.TooLarge, error.Damaged => return err,
    };
    return .{ .refusal = refusal, .doc = doc };
}

fn expectRefusedAt(base: *const Doc, recs: []const lw.Record, items: []const lw.Item, row: u32) !void {
    const c = try commitHeap(base, recs, items);
    if (c.doc) |d| {
        d.deinit();
        return error.TestUnexpectedResult;
    }
    try testing.expectEqual(lw.Deviation.Rule.record_form, c.refusal.rule);
    try testing.expectEqual(Table.record, c.refusal.table);
    try testing.expectEqual(row, c.refusal.row);
}

const long_list_row = 16;
const token_row = 18;
const page_two_scope_row = 16;

test "an edit is refused where the framer would read its records back as other records" {
    const body = try heapBody(&all_forms);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{.{ .tag = "BDHb", .payload = body }} }).build();
    defer gpa.free(image);
    const base = try parseBytes(image);
    defer base.deinit();
    const recs = try gpa.dupe(lw.Record, internal.storage.held(base, lw.Record));
    defer gpa.free(recs);
    var items: std.ArrayList(lw.Item) = .empty;
    defer items.deinit(gpa);
    try items.appendSlice(gpa, internal.storage.held(base, lw.Item));

    const kept = recs[long_list_row];
    recs[long_list_row].extent = 0;
    try expectRefusedAt(base, recs, items.items, long_list_row);
    recs[long_list_row] = kept;

    const first_item = items.items[kept.value];
    items.items[kept.value].kind = .number_fa;
    try expectRefusedAt(base, recs, items.items, long_list_row);
    items.items[kept.value] = first_item;

    const pair_at: u32 = @intCast(items.items.len);
    try items.appendSlice(gpa, &.{ .{ .value = 1, .kind = .number }, .{ .value = 5, .kind = .oid } });
    recs[long_list_row].value = pair_at;
    recs[long_list_row].extent = heap.object_items;
    try expectRefusedAt(base, recs, items.items, long_list_row);
    items.items[pair_at + 1].kind = .wide_oid;
    try expectRefusedAt(base, recs, items.items, long_list_row);
    recs[long_list_row] = kept;

    const after_token = recs[token_row + 1];
    recs[token_row + 1].id = heap.tag.number;
    try expectRefusedAt(base, recs, items.items, token_row);
    recs[token_row + 1] = after_token;

    try testing.expect(heap.pageOf(recs[page_two_scope_row].id) == heap.max_number_page);
    const enclosing = recs[page_two_scope_row - 1].id;
    recs[page_two_scope_row - 1].id = enclosing & ~@as(u16, heap.id_byte_mask) | heap.tag.oid;
    try expectRefusedAt(base, recs, items.items, page_two_scope_row);
}

fn sameRows(a: *const Doc, b: *const Doc) !void {
    const ra = internal.storage.held(a, lw.Record);
    const rb = internal.storage.held(b, lw.Record);
    try testing.expectEqual(ra.len, rb.len);
    for (ra, rb) |x, y| {
        try testing.expectEqual(x.end, y.end);
        try testing.expectEqual(x.id, y.id);
        try testing.expectEqual(x.shape, y.shape);
        try testing.expectEqual(x.flags, y.flags);
        try testing.expectEqual(x.extent, y.extent);
        switch (x.shape) {
            .list => for (internal.storage.held(a, lw.Item)[x.value..][0..x.extent], internal.storage.held(b, lw.Item)[y.value..][0..y.extent]) |p, q| {
                try testing.expectEqual(p.kind, q.kind);
                try testing.expectEqual(p.value, q.value);
            },
            .bytes => try testing.expectEqualSlices(u8, internal.storage.storedPool(a)[x.value..][0..x.extent], internal.storage.storedPool(b)[y.value..][0..y.extent]),
            else => try testing.expectEqual(x.value, y.value),
        }
    }
}

const fuzz_rounds = 20000;
const fuzz_value_span = 0x40000;
const fuzz_extent_span = 0x200;

test "every heap edit the validator accepts is read back as the rows it holds" {
    const body = try heapBody(&all_forms);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{.{ .tag = "BDHb", .payload = body }} }).build();
    defer gpa.free(image);
    const base = try parseBytes(image);
    defer base.deinit();
    const recs = try gpa.dupe(lw.Record, internal.storage.held(base, lw.Record));
    defer gpa.free(recs);
    const items = try gpa.dupe(lw.Item, internal.storage.held(base, lw.Item));
    defer gpa.free(items);
    var prng = std.Random.DefaultPrng.init(0x6c77);
    const random = prng.random();
    var accepted: u32 = 0;
    for (0..fuzz_rounds) |_| {
        @memcpy(recs, internal.storage.held(base, lw.Record));
        @memcpy(items, internal.storage.held(base, lw.Item));
        const r = &recs[random.uintLessThan(usize, recs.len)];
        switch (random.uintLessThan(u8, 6)) {
            0 => r.id = random.uintAtMost(u16, heap.max_id),
            1 => r.flags = @bitCast(random.int(u8)),
            2 => r.value = random.uintLessThan(u32, fuzz_value_span),
            3 => r.extent = random.uintLessThan(u32, fuzz_extent_span),
            4 => r.shape = @fromBackingInt(random.uintAtMost(u8, @backingInt(lw.Record.Shape.token))),
            else => {
                const it = &items[random.uintLessThan(usize, items.len)];
                it.kind = @fromBackingInt(random.uintAtMost(u32, @backingInt(lw.Item.Kind.number_fa)));
                it.value = random.uintLessThan(u32, fuzz_value_span);
            },
        }
        if (random.boolean()) recs[random.uintLessThan(usize, recs.len)].id = random.uintAtMost(u16, heap.max_id);
        const c = try commitHeap(base, recs, items);
        const edited = c.doc orelse continue;
        defer edited.deinit();
        accepted += 1;
        const out = try emitted(edited, .inflated);
        defer gpa.free(out);
        const back = try parseBytes(out);
        defer back.deinit();
        testing.expectEqual(0, internal.storage.heldCount(back, .fault)) catch |e| {
            std.debug.print("{any}\n{any}\n", .{ recs, items });
            return e;
        };
        sameRows(edited, back) catch |e| {
            std.debug.print("{any}\n{any}\n", .{ recs, items });
            return e;
        };
    }
    try testing.expect(accepted != 0);
}
