const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const std = @import("std");
const Ctx = law.Ctx;
const Doc = lw.Doc;
const Table = lw.Table;
const parse = internal.container.parse;

const first_printable = 0x20;
const delete = 0x7f;
const table_sample = 16;
const opaque_sample = 8;

const Image = struct {
    bytes: []u8,

    fn of(ctx: *Ctx, doc: *Doc) ?Image {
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

fn tableOf(field: lw.Edit.Field) Table {
    return switch (field) {
        inline else => |f| std.meta.Elem(@FieldType(lw.Stored, @tagName(f))).meta.table,
    };
}

fn replaceWithOwnRows(ctx: *Ctx, base: Image, tables: []const lw.Edit.Field) void {
    const doc = ctx.doc.?;
    var e = lw.Edit.begin(ctx.worker.gpa, doc);
    defer e.deinit();
    for (tables) |field| {
        const replaced = switch (field) {
            inline else => |f| e.replace(f, @field(doc.stored, @tagName(f))),
        };
        replaced catch |err| switch (err) {
            error.OutOfMemory => law.oom(),
            error.TooLarge => return ctx.fail(tableOf(field), lw.schema.none, "the identity edit is not taken", .{}),
        };
    }
    const what = if (tables.len == 1) @tagName(tableOf(tables[0])) else "every stored table";
    var refusal: lw.Edit.Refusal = undefined;
    const out = e.commit(&refusal) catch |err| switch (err) {
        error.OutOfMemory => law.oom(),
        error.Refused => return ctx.fail(.file, 0, "the identity edit of {s} is refused under rule {d} at {d}[{d}]", .{ what, @backingInt(refusal.rule), @backingInt(refusal.table), refusal.row }),
        error.TooLarge, error.Damaged => return ctx.fail(.file, 0, "the identity edit of {s} fails to build: {s}", .{ what, @errorName(err) }),
    };
    defer out.deinit();
    const again = Image.of(ctx, out) orelse return ctx.fail(.file, 0, "the identity edit of {s} does not emit", .{what});
    defer again.free(ctx);
    if (!std.mem.eql(u8, base.bytes, again.bytes)) ctx.fail(.file, 0, "the identity edit of {s} emits {d} bytes for {d}", .{ what, again.bytes.len, base.bytes.len });
}

fn identityKeepsBytes(ctx: *Ctx) void {
    const doc = ctx.doc.?;
    _ = ctx.rows(lw.Stored.Section);
    const base = Image.of(ctx, doc) orelse return ctx.fail(.file, 0, "the document does not emit", .{});
    defer base.free(ctx);
    var all: [std.enums.values(lw.Edit.Field).len]lw.Edit.Field = undefined;
    var filled: usize = 0;
    for (std.enums.values(lw.Edit.Field)) |field| {
        if (doc.rowBytes(tableOf(field)).len == 0) continue;
        all[filled] = field;
        filled += 1;
    }
    replaceWithOwnRows(ctx, base, all[0..filled]);
    if (ctx.file % table_sample != 0) return;
    for (all[0..filled]) |id| replaceWithOwnRows(ctx, base, &.{id});
}

const Resize = enum { longer, shorter };

fn resizedOpaque(ctx: *Ctx) void {
    const doc = ctx.doc.?;
    const sections = ctx.rows(lw.Stored.Section);
    const opaques = ctx.rows(lw.Stored.Opaque);
    if (ctx.file % opaque_sample != 0) return;
    const k = for (sections, 0..) |s, i| {
        if (s.body_table == .@"opaque") break i;
    } else return;
    const base = Image.of(ctx, doc) orelse return ctx.fail(.file, 0, "the document does not emit", .{});
    defer base.free(ctx);
    const gpa = ctx.worker.gpa;
    const copy = gpa.dupe(lw.Stored.Opaque, opaques) catch law.oom();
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
        var e = lw.Edit.begin(gpa, doc);
        defer e.deinit();
        const span = e.bytes(wanted) catch law.oom();
        copy[row].bytes = .{ .at = span.at, .len = span.len };
        e.replace(.opaques, copy) catch law.oom();
        var refusal: lw.Edit.Refusal = undefined;
        const out = e.commit(&refusal) catch |err| switch (err) {
            error.OutOfMemory => law.oom(),
            error.Refused => {
                ctx.fail(.section, k, "a {s} body is refused under rule {d}", .{ @tagName(how), @backingInt(refusal.rule) });
                continue;
            },
            error.TooLarge, error.Damaged => {
                ctx.fail(.section, k, "a {s} body fails to build: {s}", .{ @tagName(how), @errorName(err) });
                continue;
            },
        };
        defer out.deinit();
        const edited = Image.of(ctx, out) orelse {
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
    const again = lw.Doc.parse(ctx.worker.gpa, image) catch return ctx.fail(.section, edited, "a {s} body emits a file that does not parse", .{@tagName(how)});
    defer again.deinit();
    const second = Image.of(ctx, again) orelse return ctx.fail(.section, edited, "a {s} body re-parses to a document that does not emit", .{@tagName(how)});
    defer second.free(ctx);
    if (!std.mem.eql(u8, image, second.bytes)) ctx.fail(.section, edited, "a {s} body re-parses to a document that emits {d} bytes for {d}", .{ @tagName(how), second.bytes.len, image.len });
}

fn clean(text: []const u8) bool {
    for (text) |b| if (b < first_printable or b == delete) return false;
    return true;
}

fn linkNamesClean(ctx: *Ctx) void {
    const texts = ctx.rows(lw.Stored.Text);
    for (ctx.rows(lw.Derived.LinkName), 0..) |n, i| {
        for (n.texts.slice(texts), 0..) |t, k| {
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
    const texts = ctx.rows(lw.Derived.Text);
    for (ctx.rows(lw.Derived.LinkPath), 0..) |p, i| {
        var leading = p.path_base == .relative;
        for (p.components.slice(texts), 0..) |t, k| {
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

pub const laws = [_]law.Spec{
    .{ .name = "edit_identity_keeps_bytes", .statement = "replacing every stored table that has rows with its own rows, all at once, commits and the result emits the document's bytes; so does replacing each such table alone, in the documents of every 16th file of the run in path order", .needs = &.{.section}, .reads_layer = .stored, .check = identityKeepsBytes },
    .{ .name = "edit_opaque_resized", .statement = "in the documents of every 8th file of the run in path order, replacing the body of the first opaque section of a document with one a byte longer (a zero appended) or shorter (its last byte dropped) commits; the emission holds the new body in that section and every other section's body unchanged, and parses to a document that emits it again", .needs = &.{ .section, .@"opaque" }, .check = resizedOpaque },
    .{ .name = "link_names_clean", .statement = "every part of every link name is non-empty and holds no control byte", .needs = &.{ .link_name, .text }, .check = linkNamesClean },
    .{ .name = "link_paths_clean", .statement = "no component of a link path holds a control byte, and every component is non-empty except the leading components of a relative path", .needs = &.{ .link_path, .derived_text }, .check = linkPathsClean, .expect = .{ .documents = 7, .violations = 16, .reason = "absolute paths whose first component, the volume, is empty: \\Program Files\\Pico Technology\\SDK\\lib\\ps4000a.dll, the library of the NEXF links of PicoScope4000aLib in one repository, rooted at no named drive" } },
};
