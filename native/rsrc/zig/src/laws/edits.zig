const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const Doc = law.Doc;
const Table = law.Table;
const abi = law.abi;
const rows = law.rows;
const parse = law.lw.parse;

const first_printable = 0x20;
const delete = 0x7f;
const guess_bytes = 1 << 20;
const table_sample = 16;
const opaque_sample = 8;

const Image = struct {
    bytes: []u8,

    fn of(ctx: *Ctx, doc: *const Doc, guess: usize) ?Image {
        const gpa = ctx.worker.gpa;
        var out = gpa.alloc(u8, guess) catch law.oom();
        var len: usize = 0;
        var status = abi.lw_emit(doc, .inflated, out.ptr, out.len, &len);
        if (status == .buffer_too_small) {
            out = gpa.realloc(out, len) catch law.oom();
            status = abi.lw_emit(doc, .inflated, out.ptr, out.len, &len);
        }
        if (status != .ok) {
            gpa.free(out);
            return null;
        }
        return .{ .bytes = gpa.realloc(out, len) catch law.oom() };
    }

    fn free(img: Image, ctx: *Ctx) void {
        ctx.worker.gpa.free(img.bytes);
    }
};

fn be32(b: []const u8, at: usize) ?u32 {
    if (at + parse.word > b.len) return null;
    return std.mem.readInt(u32, b[at..][0..parse.word], .big);
}

fn body(image: []const u8, section: u32) ?[]const u8 {
    const info_offset = be32(image, parse.header.info_offset) orelse return null;
    const area = image[@min(info_offset, image.len)..];
    const blocks = (be32(area, parse.info.block_list) orelse return null) + 1;
    var seen: u32 = 0;
    for (0..blocks) |b| {
        const entry = parse.info.entries + b * parse.block_entry.size;
        const n = (be32(area, entry + parse.block_entry.count_minus1) orelse return null) + 1;
        if (section < seen + n) {
            const rel = be32(area, entry + parse.block_entry.desc_rel) orelse return null;
            const d = parse.info.block_list + rel + (section - seen) * parse.descriptor.size;
            const at = parse.data_offset + @as(usize, be32(area, d + parse.descriptor.sec_rel) orelse return null);
            const len = be32(image, at) orelse return null;
            if (at + parse.word + len > image.len) return null;
            return image[at + parse.word ..][0..len];
        }
        seen += n;
    }
    return null;
}

fn sectionCount(image: []const u8) u32 {
    const info_offset = be32(image, parse.header.info_offset) orelse return 0;
    const area = image[@min(info_offset, image.len)..];
    const blocks = (be32(area, parse.info.block_list) orelse return 0) + 1;
    var total: u32 = 0;
    for (0..blocks) |b| total += (be32(area, parse.info.entries + b * parse.block_entry.size + parse.block_entry.count_minus1) orelse return 0) + 1;
    return total;
}

fn identityEdit(ctx: *Ctx, base: Image, tables: []const u16) void {
    const doc = ctx.doc.?;
    var e: *law.lw.edit.Edit = undefined;
    if (abi.lw_edit_begin(doc, &e) != .ok) law.oom();
    for (tables) |id| {
        var n: u32 = 0;
        const data = abi.lw_rows(doc, id, &n);
        if (abi.lw_edit_table(e, id, data, n) != .ok) {
            abi.lw_edit_abort(e);
            return ctx.fail(Table.of(id).?, law.none, "the identity edit is not taken", .{});
        }
    }
    const what = if (tables.len == 1) @tagName(Table.of(tables[0]).?) else "every stored table";
    var out: *Doc = undefined;
    var refusal: rows.Refusal = undefined;
    if (abi.lw_edit_commit(e, &out, &refusal) != .ok) return ctx.fail(.file, 0, "the identity edit of {s} is refused under rule {d} at {d}[{d}]", .{ what, refusal.rule, refusal.table, refusal.row });
    defer abi.lw_release(out);
    const again = Image.of(ctx, out, base.bytes.len) orelse return ctx.fail(.file, 0, "the identity edit of {s} does not emit", .{what});
    defer again.free(ctx);
    if (!std.mem.eql(u8, base.bytes, again.bytes)) ctx.fail(.file, 0, "the identity edit of {s} emits {d} bytes for {d}", .{ what, again.bytes.len, base.bytes.len });
}

fn identityEdits(ctx: *Ctx) void {
    const doc = ctx.doc.?;
    _ = ctx.rows(.section);
    const base = Image.of(ctx, doc, guess_bytes) orelse return ctx.fail(.file, 0, "the document does not emit", .{});
    defer base.free(ctx);
    var all: [Table.stored_count]u16 = undefined;
    var filled: usize = 0;
    for (0..Table.stored_count) |raw| {
        var n: u32 = 0;
        _ = abi.lw_rows(doc, @intCast(raw), &n);
        if (n == 0) continue;
        all[filled] = @intCast(raw);
        filled += 1;
    }
    identityEdit(ctx, base, all[0..filled]);
    if (ctx.file % table_sample != 0) return;
    for (all[0..filled]) |id| identityEdit(ctx, base, &.{id});
}

const Resize = enum { longer, shorter };

fn resizedOpaque(ctx: *Ctx) void {
    const doc = ctx.doc.?;
    const sections = ctx.rows(.section);
    const opaques = ctx.rows(.@"opaque");
    if (ctx.file % opaque_sample != 0) return;
    const k = for (sections, 0..) |s, i| {
        if (s.body_table == Table.@"opaque".id()) break i;
    } else return;
    const base = Image.of(ctx, doc, guess_bytes) orelse return ctx.fail(.file, 0, "the document does not emit", .{});
    defer base.free(ctx);
    const gpa = ctx.worker.gpa;
    const copy = gpa.dupe(rows.Opaque, opaques) catch law.oom();
    defer gpa.free(copy);
    const row = sections[k].body;
    const old = ctx.bytes(opaques[row].bytes);
    for (std.enums.values(Resize)) |how| {
        if (how == .shorter and old.len == 0) continue;
        const wanted = gpa.alloc(u8, if (how == .longer) old.len + 1 else old.len - 1) catch law.oom();
        defer gpa.free(wanted);
        const kept = @min(old.len, wanted.len);
        @memcpy(wanted[0..kept], old[0..kept]);
        if (how == .longer) wanted[old.len] = 0;
        var e: *law.lw.edit.Edit = undefined;
        if (abi.lw_edit_begin(doc, &e) != .ok) law.oom();
        var span: rows.Span = undefined;
        if (abi.lw_edit_bytes(e, wanted.ptr, wanted.len, &span) != .ok) law.oom();
        copy[row].bytes = span;
        if (abi.lw_edit_table(e, Table.@"opaque".id(), copy.ptr, @intCast(copy.len)) != .ok) law.oom();
        var out: *Doc = undefined;
        var refusal: rows.Refusal = undefined;
        if (abi.lw_edit_commit(e, &out, &refusal) != .ok) {
            ctx.fail(.section, @intCast(k), "a {s} body is refused under rule {d}", .{ @tagName(how), refusal.rule });
            continue;
        }
        defer abi.lw_release(out);
        const edited = Image.of(ctx, out, base.bytes.len + 1) orelse {
            ctx.fail(.section, @intCast(k), "a {s} body does not emit", .{@tagName(how)});
            continue;
        };
        defer edited.free(ctx);
        checkSections(ctx, base.bytes, edited.bytes, @intCast(k), wanted, how);
        checkReparse(ctx, edited.bytes, @intCast(k), how);
    }
}

fn checkSections(ctx: *Ctx, before: []const u8, after: []const u8, edited: u32, wanted: []const u8, how: Resize) void {
    const n = sectionCount(before);
    if (sectionCount(after) != n) return ctx.fail(.section, edited, "a {s} body emits {d} sections for {d}", .{ @tagName(how), sectionCount(after), n });
    for (0..n) |i| {
        const a = body(before, @intCast(i)) orelse return ctx.fail(.section, @intCast(i), "the base emission has no body here", .{});
        const b = body(after, @intCast(i)) orelse return ctx.fail(.section, @intCast(i), "the edited emission has no body here", .{});
        const expected = if (i == edited) wanted else a;
        if (!std.mem.eql(u8, expected, b)) ctx.fail(.section, @intCast(i), "a {s} body of section {d} changes this one: {d} bytes for {d}", .{ @tagName(how), edited, b.len, expected.len });
    }
}

fn checkReparse(ctx: *Ctx, image: []const u8, edited: u32, how: Resize) void {
    var again: *Doc = undefined;
    if (abi.lw_parse(image.ptr, image.len, &again) != .ok) return ctx.fail(.section, edited, "a {s} body emits a file that does not parse", .{@tagName(how)});
    defer abi.lw_release(again);
    const second = Image.of(ctx, again, image.len) orelse return ctx.fail(.section, edited, "a {s} body re-parses to a document that does not emit", .{@tagName(how)});
    defer second.free(ctx);
    if (!std.mem.eql(u8, image, second.bytes)) ctx.fail(.section, edited, "a {s} body re-parses to a document that emits {d} bytes for {d}", .{ @tagName(how), second.bytes.len, image.len });
}

fn clean(text: []const u8) bool {
    for (text) |b| if (b < first_printable or b == delete) return false;
    return true;
}

fn linkNamesClean(ctx: *Ctx) void {
    const texts = ctx.rows(.text);
    for (ctx.rows(.link_name), 0..) |n, i| {
        for (texts[n.texts_first..][0..n.texts_count], 0..) |t, k| {
            const bytes = ctx.bytes(t.text);
            if (bytes.len == 0) ctx.fail(.link_name, @intCast(i), "part {d} of the name is empty", .{k});
            if (!clean(bytes)) {
                var q: [256]u8 = undefined;
                ctx.fail(.link_name, @intCast(i), "part {d} of the name holds a control byte: \"{s}\"", .{ k, law.quote(&q, bytes) });
            }
        }
    }
}

fn linkPathsClean(ctx: *Ctx) void {
    const texts = ctx.rows(.derived_text);
    for (ctx.rows(.link_path), 0..) |p, i| {
        var leading = p.base == law.c.LW_PATH_RELATIVE;
        for (texts[p.parts_first..][0..p.parts_count], 0..) |t, k| {
            const bytes = ctx.bytes(t.text);
            leading = leading and bytes.len == 0;
            if (bytes.len == 0 and !leading) ctx.fail(.link_path, @intCast(i), "component {d} of a path of base {d} is empty", .{ k, p.base });
            if (!clean(bytes)) {
                var q: [256]u8 = undefined;
                ctx.fail(.link_path, @intCast(i), "component {d} of a path of base {d} holds a control byte: \"{s}\"", .{ k, p.base, law.quote(&q, bytes) });
            }
        }
    }
}

pub const laws = [_]law.Law{
    .{ .name = "edit_identity_keeps_bytes", .statement = "replacing every stored table that has rows with its own rows, all at once, commits and the result emits the document's bytes; so does replacing each such table alone, in the documents of every 16th file of the run in path order", .needs = &.{.section}, .reads_layer = .stored, .check = identityEdits },
    .{ .name = "edit_opaque_resized", .statement = "in the documents of every 8th file of the run in path order, replacing the body of the first opaque section of a document with one a byte longer (a zero appended) or shorter (its last byte dropped) commits; the emission holds the new body in that section and every other section's body unchanged, and parses to a document that emits it again", .needs = &.{ .section, .@"opaque" }, .check = resizedOpaque },
    .{ .name = "link_names_clean", .statement = "every part of every link name is non-empty and holds no control byte", .needs = &.{ .link_name, .text }, .check = linkNamesClean, .expect = .{ .documents = 3626, .violations = 19322, .reason = "15327 parts read \\x07\\x00 and 3995 read a byte then a Pascal string (\\x01\\x0aDestroy.vi): the qualified name of these links is not framed as the reader frames it; how it is framed is not yet decoded" } },
    .{ .name = "link_paths_clean", .statement = "no component of a link path holds a control byte, and every component is non-empty except the leading components of a relative path", .needs = &.{ .link_path, .derived_text }, .check = linkPathsClean, .expect = .{ .documents = 7, .violations = 16, .reason = "absolute paths whose first component is empty, all in the PicoScope4000aLib library of one repository; what that component stands for is not yet decoded" } },
};
