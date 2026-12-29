//! DRAFT: The laws of the code page of a document's texts.

const std = @import("std");

const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const Ctx = law.Ctx;

/// DRAFT: Calls `visit.text` on every text of `doc` but those of the documents it holds.
fn texts(gpa: std.mem.Allocator, doc: *const lw.Doc, visit: anytype) void {
    for (doc.undecoded.items()) |r| visit.text(r.name.items());
    for (doc.icons.items()) |i| visit.text(i.name.items());
    switch (doc.kind) {
        .vi, .control => viTexts(gpa, doc, doc.as.vi, visit),
        .llb => for (doc.as.llb.members.items()) |m| {
            visit.text(m.name.items());
            for ([_]?*const lw.Slice(u8){ m.description, m.window_title }) |t| {
                if (t) |x| visit.text(x.items());
            }
        },
        .menu => {},
    }
}

fn viTexts(gpa: std.mem.Allocator, doc: *const lw.Doc, vi: *const lw.Vi, visit: anytype) void {
    visit.text(vi.name.items());
    for (vi.versions.items()) |s| visit.text(s.note.items());
    const Heaps = struct {
        inner: @TypeOf(visit),
        pub fn value(h: *@This(), v: lw.tree.Value) void {
            if (v.kind == .text) h.inner.text(v.as.text.items());
            if (v.kind == .texts) {
                for (v.as.texts.items()) |t| h.inner.text(t.items());
            }
        }
    };
    var heaps: Heaps = .{ .inner = visit };
    @import("objects.zig").walk(gpa, doc, &heaps);
    for (vi.types.list.items()) |*t| typeTexts(t, visit);
    each(vi.libraries, visit);
    if (vi.fonts) |f| {
        for (f.items.items()) |x| visit.text(x.name.items());
    }
    if (vi.description) |d| visit.text(d.items());
    if (vi.window_title) |t| visit.text(t.items());
    visit.text(vi.help.tag.items());
    each(vi.selector_names, visit);
    for ([_]?*const lw.links.Path{ vi.help.path, vi.run_time_menu }) |p| {
        if (p) |x| each(x.components, visit);
    }
    if (vi.symbols) |all| {
        for (all.items()) |x| {
            visit.text(x.name.items());
            visit.text(x.value.items());
        }
    }
    for ([_]?*const lw.Slice(lw.links.Link){ vi.links.vi, vi.links.panel, vi.links.diagram, vi.links.data_space }) |l| {
        for ((l orelse continue).items()) |*link| linkTexts(link, visit);
    }
}

fn named(name: lw.Slice(lw.Slice(u8)), path: lw.links.Path, visit: anytype) void {
    each(name, visit);
    each(path.components, visit);
}

/// DRAFT: Calls `visit.text` on every text of `link`.
pub fn linkTexts(link: *const lw.links.Link, visit: anytype) void {
    named(link.name, link.path, visit);
    named(link.unknown_target.name, link.unknown_target.path, visit);
    each(link.library_path.components, visit);
    for ([_]lw.Slice(u8){ link.member, link.entry, link.guid }) |t| visit.text(t.items());
    each(link.texts, visit);
    for (link.api.classes.items()) |c| named(c.name, c.path, visit);
    for (link.api.ancestry.items()) |a| {
        named(a.name, a.path, visit);
        for (a.members.items()) |m| named(m.name, m.path, visit);
    }
}

fn each(all: lw.Slice(lw.Slice(u8)), visit: anytype) void {
    for (all.items()) |x| visit.text(x.items());
}

/// DRAFT: Calls `visit.text` on every text of `t` and of the base of a typedef.
pub fn typeTexts(t: *const lw.types.Type, visit: anytype) void {
    visit.text(t.label.items());
    switch (t.code.shape()) {
        .enumeration => each(t.as.enumeration.items, visit),
        .typedef => {
            each(t.as.typedef.name, visit);
            typeTexts(t.as.typedef.base, visit);
        },
        .refnum => switch (t.as.refnum.kind.layout().holds) {
            .control => each(t.as.refnum.as.control.parts, visit),
            .class => each(t.as.refnum.as.class.name, visit),
            .dot_net => visit.text(t.as.refnum.as.dot_net.type_name.items()),
            .tag => {
                visit.text(t.as.refnum.as.tag.name.items());
                visit.text(t.as.refnum.as.tag.library.items());
            },
            .none, .event_registration, .auto_ref => {},
        },
        .none, .numeric, .unit, .string, .poly, .tag, .array, .cluster, .function, .measure, .pointer, .block, .block_of, .fixed_point, .unknown => {},
    }
}

const RoundTrip = struct {
    ctx: *Ctx,
    page: lw.versions.CodePage,

    fn text(s: *RoundTrip, utf8: []const u8) void {
        var arena: std.heap.ArenaAllocator = .init(s.ctx.gpa);
        defer arena.deinit();
        const stored = internal.rsrc.text.fromUtf8(arena.allocator(), s.page, utf8) catch law.oom() orelse return s.ctx.fail("\"{s}\" has no code in {t}", .{ utf8, s.page });
        const again = internal.rsrc.text.toUtf8(arena.allocator(), s.page, stored) catch law.oom() orelse return s.ctx.fail("\"{s}\" does not read back in {t}", .{ utf8, s.page });
        if (!std.mem.eql(u8, utf8, again)) s.ctx.fail("\"{s}\" reads back as \"{s}\" in {t}", .{ utf8, again, s.page });
    }
};

fn roundTrips(ctx: *Ctx, doc: *const lw.Doc) void {
    var v: RoundTrip = .{ .ctx = ctx, .page = doc.code_page };
    texts(ctx.gpa, doc, &v);
}

fn ofRegion(ctx: *Ctx, doc: *const lw.Doc, vi: *const lw.Vi) void {
    const page: lw.versions.CodePage = switch (vi.region) {
        .japanese => .shift_jis,
        .korean => .euc_kr,
        .chinese => .gbk,
        .french => .windows_1252,
        .us, _ => return ctx.skip(),
    };
    if (doc.code_page != page) ctx.fail("region {t} has code page {t}", .{ vi.region, doc.code_page });
}

const Ascii = struct {
    all: bool = true,

    fn text(s: *Ascii, utf8: []const u8) void {
        for (utf8) |b| s.all = s.all and b < 0x80;
    }
};

fn asciiDefault(ctx: *Ctx, doc: *const lw.Doc) void {
    if (doc.vi()) |vi| if (vi.region != .us) return ctx.skip();
    var v: Ascii = .{};
    texts(ctx.gpa, doc, &v);
    if (v.all and doc.code_page != .windows_1252) ctx.fail("ASCII texts in code page {t}", .{doc.code_page});
}

pub const laws = [_]law.Spec{
    .{ .name = "texts_in_code_page", .statement = "every text of a document converts to its code page and back to the same text", .check = .{ .document = roundTrips } },
    .{ .name = "code_page_of_region", .statement = "the code page of a document saved in the Japanese region is Shift_JIS, in the Korean EUC-KR, in the Chinese GBK and in the French Windows-1252", .check = .{ .vi = ofRegion } },
    .{ .name = "ascii_texts_windows_1252", .statement = "a VI or a control of the US region, or an LLB or a menu, whose texts are all ASCII has the code page Windows-1252", .check = .{ .document = asciiDefault } },
};
