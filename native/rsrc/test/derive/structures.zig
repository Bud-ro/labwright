const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const cat = internal.catalog.classes;
const DiagramClass = cat.DiagramClass;
const diagram = @import("../fixtures/diagram.zig");
const H = diagram.H;
const image = diagram.image;
const caseStructure = diagram.caseStructure;
const caption_opcode = diagram.caption_opcode;

test "a case structure has its frames, the frame shown, no default and its selector ranges" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try caseStructure(&h);
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ss = try d.rows(.structure);
    const fs = try d.rows(.frame);
    const rs = try d.rows(.case_range);
    const ns = try d.rows(.node);
    try testing.expectEqual(1, ss.len);
    try testing.expectEqual(lw.diagram.Structure.Kind.case, ss[0].kind);
    try testing.expectEqual(2, ss[0].frames.count);
    try testing.expect(ss[0].shown.is(1));
    try testing.expect(ss[0].default_frame == .none);
    try testing.expectEqual(2, rs.len);
    try testing.expectEqual(1, fs[0].ranges.count);
    try testing.expectEqual(lw.diagram.CaseRange.Bound.single, rs[0].low_bound);
    try testing.expectEqual(-1, rs[1].low);
    try testing.expectEqual(5, rs[1].high);
    try testing.expectEqual(lw.diagram.CaseRange.Bound.inclusive, rs[1].high_bound);
    try testing.expectEqual(1, fs[1].index);
    try testing.expectEqual(lw.diagram.Node.Kind.structure, ns[0].kind);
    try testing.expect(ns[0].what.is(0));
    try testing.expect(ns[2].frame.is(1));
}

test "a case structure shows the text of its selector label" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.case_structure, 50);
    try h.rect(null, 0, 0, 100, 100);
    try h.open(DiagramClass.case_selector_label, 55);
    try h.opcode(caption_opcode, " True ");
    try h.end();
    try h.open(DiagramClass.frame, 51);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const ss = try d.rows(.structure);
    try testing.expectEqualStrings("True", d.bytes(ss[0].label));
}

test "the shown frame of a disable structure whose selector reads Disabled does not run, and a glyph row gives its picture" {
    var h: H = .{};
    defer h.deinit();
    try h.open(DiagramClass.root, 1);
    try h.open(DiagramClass.frame, 2);
    try h.open(DiagramClass.disable_structure, 50);
    try h.rect(null, 0, 0, 100, 100);
    try h.number(cat.AttributeId.dIdx, 4, 1);
    try h.open(DiagramClass.case_selector_label, 55);
    try h.opcode(caption_opcode, "Disabled");
    try h.end();
    try h.open(DiagramClass.frame, 51);
    try h.end();
    try h.open(DiagramClass.frame, 52);
    try h.end();
    try h.end();
    try h.open(DiagramClass.for_loop, 60);
    try h.rect(null, 0, 200, 100, 300);
    try h.open(DiagramClass.frame, 61);
    try h.open(iteration_glyph, 62);
    try h.rect(cat.AttributeId.termBounds, 4, 4, 20, 20);
    try h.number(cat.AttributeId.termBMPs, 2, iteration_picture);
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    try h.end();
    const d = try image(h.b.items, null);
    defer d.release();
    const fs = try d.rows(.frame);
    const os = try d.rows(.object);
    for (fs) |f| try testing.expectEqual(lw.diagram.Frame.Flags{ .disabled = f.object.at(os).oid == 52 }, f.flags);
    var glyphs: u32 = 0;
    for (try d.rows(.draw)) |row| {
        if (!row.flags.glyph) {
            try testing.expect(row.glyph == .none);
            continue;
        }
        glyphs += 1;
        try testing.expect(row.glyph.is(iteration_picture));
    }
    try testing.expectEqual(1, glyphs);
}

const iteration_glyph = 0x24;
const iteration_picture = 2;
