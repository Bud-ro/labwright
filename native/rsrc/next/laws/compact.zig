//! DRAFT: The laws of the heaps of a document in the compact form.

const std = @import("std");

const internal = @import("labwright_rsrc_next");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

const older_heaps = [_][]const u8{ "FPHc", "BDHc", "FPHP", "BDHP" };

fn olderHeaps(ctx: *Ctx, doc: *const lw.Doc) void {
    if (law.undecoded(ctx, doc, &older_heaps) == 0 and doc.compact_front_panel == null and doc.compact_block_diagram == null) ctx.skip();
}

const four_value_ids = [_]u16{ 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163, 0x164 };

fn valuesCalledFor(n: *const lw.CompactNode) u64 {
    var wanted: u64 = 0;
    switch (n.form) {
        .object, .reference => wanted += @intFromBool(n.keeps_uid),
        .number => if (n.bytes.len == 0 and std.mem.findScalar(u16, &four_value_ids, @backingInt(n.id)) != null) {
            wanted += 4;
        },
        .record, .list, .bytes, .set => {},
    }
    for (n.nodes.items()) |*child| wanted += valuesCalledFor(child);
    return wanted;
}

fn valuesCounted(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.compact_front_panel == null and doc.compact_block_diagram == null) return ctx.skip();
    for ([_]?*const lw.CompactHeap{ doc.compact_front_panel, doc.compact_block_diagram }) |heap| {
        const h = heap orelse continue;
        const wanted = valuesCalledFor(&h.root);
        if (wanted != h.unknown_values.len) ctx.fail("{d} values where its nodes call for {d}", .{ h.unknown_values.len, wanted });
    }
}

fn oneForm(ctx: *Ctx, doc: *const lw.Doc) void {
    const compact = doc.compact_front_panel != null or doc.compact_block_diagram != null;
    if (!compact) return ctx.skip();
    if (doc.compact_front_panel == null or doc.compact_block_diagram == null) ctx.fail("one heap in the compact form", .{});
    if (doc.front_panel != null or doc.block_diagram != null) ctx.fail("a heap of each form", .{});
}

pub const laws = [_]law.Spec{
    .{ .name = "older_heaps_decoded", .statement = "no FPHc, BDHc, FPHP or BDHP resource of a document stays undecoded", .check = .{ .document = olderHeaps }, .expect = .{ .documents = 1, .violations = 2, .reason = "the FPHP and BDHP heaps of LABORATORIOS.vi of LabVIEW 7.0, whose form is not known; the old reader read neither" } },
    .{ .name = "compact_values_counted", .statement = "a compact heap holds one value per object or reference that keeps its uid apart (attribute 0xfd alone) and four per number of no bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163 or 0x164", .check = .{ .document = valuesCounted } },
    .{ .name = "compact_heaps_together", .statement = "a document that holds a heap in the compact form holds both its front panel and its block diagram in it, and no heap of the usual form", .check = .{ .document = oneForm } },
};
