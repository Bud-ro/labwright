const std = @import("std");
const law = @import("law.zig");
const Ctx = law.Ctx;
const Doc = law.Doc;
const Table = law.Table;
const abi = law.internal.abi;
const parse = law.internal.parse;
const Internal = law.internal.doc.Doc;

const first_printable = 0x20;
const delete = 0x7f;
const table_sample = 16;

fn internal(d: *const Doc) *const Internal {
    return @ptrCast(@alignCast(d));
}

fn public(d: *Internal) *const Doc {
    return @ptrCast(d);
}
const opaque_sample = 8;

const Image = struct {
    bytes: []u8,

    fn of(ctx: *Ctx, doc: *const Doc) ?Image {
        return .{ .bytes = doc.emit(ctx.worker.gpa, .inflated) catch |e| switch (e) {
            error.OutOfMemory => law.oom(),
            error.TooLarge, error.Damaged => return null,
        } };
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
    var begun: ?*law.internal.edit.Edit = null;
    if (abi.direct.lw_edit_begin(internal(doc), &begun) != .ok) law.oom();
    const e = begun.?;
    for (tables) |id| {
        const t = Table.of(id).?;
        const data = doc.rowBytes(t) catch law.oom();
        if (abi.direct.lw_edit_table(e, @fromBackingInt(id), data.ptr, @intCast(data.len / law.lw.describe(t).row_size)) != .ok) {
            abi.direct.lw_edit_abort(e);
            return ctx.fail(Table.of(id).?, law.none, "the identity edit is not taken", .{});
        }
    }
    const what = if (tables.len == 1) @tagName(Table.of(tables[0]).?) else "every stored table";
    var committed: ?*Internal = null;
    var refusal: law.internal.rows.Refusal = undefined;
    if (abi.direct.lw_edit_commit(e, &committed, &refusal) != .ok) return ctx.fail(.file, 0, "the identity edit of {s} is refused under rule {d} at {d}[{d}]", .{ what, refusal.rule, refusal.table, refusal.row });
    const out = committed.?;
    defer public(out).release();
    const again = Image.of(ctx, public(out)) orelse return ctx.fail(.file, 0, "the identity edit of {s} does not emit", .{what});
    defer again.free(ctx);
    if (!std.mem.eql(u8, base.bytes, again.bytes)) ctx.fail(.file, 0, "the identity edit of {s} emits {d} bytes for {d}", .{ what, again.bytes.len, base.bytes.len });
}

fn identityEdits(ctx: *Ctx) void {
    const doc = ctx.doc.?;
    _ = ctx.rows(.section);
    const base = Image.of(ctx, doc) orelse return ctx.fail(.file, 0, "the document does not emit", .{});
    defer base.free(ctx);
    var all: [Table.stored_count]u16 = undefined;
    var filled: usize = 0;
    for (0..Table.stored_count) |raw| {
        if ((doc.rowBytes(Table.of(@intCast(raw)).?) catch law.oom()).len == 0) continue;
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
        if (s.body_table == .@"opaque") break i;
    } else return;
    const base = Image.of(ctx, doc) orelse return ctx.fail(.file, 0, "the document does not emit", .{});
    defer base.free(ctx);
    const gpa = ctx.worker.gpa;
    const copy = gpa.dupe(law.types.Opaque, opaques) catch law.oom();
    defer gpa.free(copy);
    const row = law.num(sections[k].body);
    const old = ctx.bytes(opaques[row].bytes);
    for (std.enums.values(Resize)) |how| {
        if (how == .shorter and old.len == 0) continue;
        const wanted = gpa.alloc(u8, if (how == .longer) old.len + 1 else old.len - 1) catch law.oom();
        defer gpa.free(wanted);
        const kept = @min(old.len, wanted.len);
        @memcpy(wanted[0..kept], old[0..kept]);
        if (how == .longer) wanted[old.len] = 0;
        var begun: ?*law.internal.edit.Edit = null;
        if (abi.direct.lw_edit_begin(internal(doc), &begun) != .ok) law.oom();
        const e = begun.?;
        var span: law.internal.rows.Span = undefined;
        if (abi.direct.lw_edit_bytes(e, wanted.ptr, wanted.len, &span) != .ok) law.oom();
        copy[row].bytes = .{ .at = span.at, .len = span.len };
        if (abi.direct.lw_edit_table(e, .@"opaque", copy.ptr, @intCast(copy.len)) != .ok) law.oom();
        var committed: ?*Internal = null;
        var refusal: law.internal.rows.Refusal = undefined;
        if (abi.direct.lw_edit_commit(e, &committed, &refusal) != .ok) {
            ctx.fail(.section, k, "a {s} body is refused under rule {d}", .{ @tagName(how), refusal.rule });
            continue;
        }
        const out = committed.?;
        defer public(out).release();
        const edited = Image.of(ctx, public(out)) orelse {
            ctx.fail(.section, k, "a {s} body does not emit", .{@tagName(how)});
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
        const a = body(before, @intCast(i)) orelse return ctx.fail(.section, i, "the base emission has no body here", .{});
        const b = body(after, @intCast(i)) orelse return ctx.fail(.section, i, "the edited emission has no body here", .{});
        const expected = if (i == edited) wanted else a;
        if (!std.mem.eql(u8, expected, b)) ctx.fail(.section, i, "a {s} body of section {d} changes this one: {d} bytes for {d}", .{ @tagName(how), edited, b.len, expected.len });
    }
}

fn checkReparse(ctx: *Ctx, image: []const u8, edited: u32, how: Resize) void {
    const again = law.lw.parse(image) catch return ctx.fail(.section, edited, "a {s} body emits a file that does not parse", .{@tagName(how)});
    defer again.release();
    const second = Image.of(ctx, again) orelse return ctx.fail(.section, edited, "a {s} body re-parses to a document that does not emit", .{@tagName(how)});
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
        for (n.texts.of(texts), 0..) |t, k| {
            const bytes = ctx.bytes(t.text);
            if (bytes.len == 0) ctx.fail(.link_name, i, "part {d} of the name is empty", .{k});
            if (!clean(bytes)) {
                var q: [256]u8 = undefined;
                ctx.fail(.link_name, i, "part {d} of the name holds a control byte: \"{s}\"", .{ k, law.quote(&q, bytes) });
            }
        }
    }
}

fn linkPathsClean(ctx: *Ctx) void {
    const texts = ctx.rows(.derived_text);
    for (ctx.rows(.link_path), 0..) |p, i| {
        var leading = p.path_base == .relative;
        for (p.components.of(texts), 0..) |t, k| {
            const bytes = ctx.bytes(t.text);
            leading = leading and bytes.len == 0;
            if (bytes.len == 0 and !leading) ctx.fail(.link_path, i, "component {d} of a path of base {d} is empty", .{ k, p.path_base });
            if (!clean(bytes)) {
                var q: [256]u8 = undefined;
                ctx.fail(.link_path, i, "component {d} of a path of base {d} holds a control byte: \"{s}\"", .{ k, p.path_base, law.quote(&q, bytes) });
            }
        }
    }
}

pub const laws = [_]law.Law{
    .{ .name = "edit_identity_keeps_bytes", .statement = "replacing every stored table that has rows with its own rows, all at once, commits and the result emits the document's bytes; so does replacing each such table alone, in the documents of every 16th file of the run in path order", .needs = &.{.section}, .reads_layer = .stored, .check = identityEdits },
    .{ .name = "edit_opaque_resized", .statement = "in the documents of every 8th file of the run in path order, replacing the body of the first opaque section of a document with one a byte longer (a zero appended) or shorter (its last byte dropped) commits; the emission holds the new body in that section and every other section's body unchanged, and parses to a document that emits it again", .needs = &.{ .section, .@"opaque" }, .check = resizedOpaque },
    .{ .name = "link_names_clean", .statement = "every part of every link name is non-empty and holds no control byte", .needs = &.{ .link_name, .text }, .check = linkNamesClean },
    .{ .name = "link_paths_clean", .statement = "no component of a link path holds a control byte, and every component is non-empty except the leading components of a relative path", .needs = &.{ .link_path, .derived_text }, .check = linkPathsClean, .expect = .{ .documents = 7, .violations = 16, .reason = "absolute paths whose first component, the volume, is empty: \\Program Files\\Pico Technology\\SDK\\lib\\ps4000a.dll, the library of the NEXF links of PicoScope4000aLib in one repository, rooted at no named drive" } },
};
