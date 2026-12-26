//! KEEP: The primary document model type for RSRC files. Create one with `parse`, and use `deinit`
//! when finished to get rid of it.
//!
//! The data of interest is parsed out into the `stored` and `derived` fields and can either be accessed
//! directly, or via helper functions on the type. Additionally raw bytes can be viewed directly if desired.
//! This comes with the benefit of being pre-sliced and tagged.
//!
//! TODO: Finalize the editing API and document it here.
//!
//! Rest is DRAFT: (none yet)

const Doc = @This();

const lw = @import("labwright_rsrc.zig");
const std = @import("std");

const build_order = @import("derive/build_order.zig");
const container_emit = @import("container/emit.zig");
const container_parse = @import("container/parse.zig");
const declarations = @import("declarations.zig");

// TODO: Managed types usually have a cleaner API than unmanaged (AKA you always pass in the allocator
// rather than storing it). Will need to research whether this is tenable on the C side. If we need to
// provide a default C std.mem.Allocator then so be it. Then _technically_ any language could control the
// allocation strategy in use.
gpa: std.mem.Allocator,
stored: lw.Stored = .{},
derived: lw.Derived = .{},
// TODO: This is interesting, there's really no rhyme or structure here.
// Maybe it would help if we used an arena explicitly?
/// DRAFT: The pool: the bytes of the stored rows' spans, as the parse or the edit filled it, then the texts
/// that building the derived tables adds.
pool_bytes: std.ArrayList(u8) = .empty,
/// DRAFT: How many bytes at the start of `pool_bytes` the parse or the edit filled.
stored_pool_len: u32 = 0,
/// DRAFT: The documents held in sections whose body is a file, indexed by `section.body`; this document owns them.
inners: []*Doc = &.{},
/// DRAFT: The stored length of each section's body, as the file gives it; empty for a document an edit made.
stored_len: []const u32 = &.{},

pub const EmitForm = enum(i32) {
    /// KEEP: Applicable sections are compressed (bytes likely won't match those of the original file)
    stored,
    /// KEEP: No compression is applied internally
    inflated,
};

// TODO: Any of these in Zig stdlib? OOM seems like the only one. And honestly that's something the
// std.mem.Allocator will "throw" so does it really need to be here? I guess it's only needed with
// regards to error set <=> error codes for the ABI.
pub const EmitError = error{ OutOfMemory, TooLarge, Damaged };
pub const ParseError = error{ NotRsrc, Truncated, Damaged, TooLarge, OutOfMemory, NoFileInside };

/// KEEP: Validates and parses RSRC bytes into a new `Doc`.
///
/// TODO:
/// - Why does this return a *Doc instead of a Doc? Aren't we already a thin shim?
/// - Why do the internals use something called "readImage"?
/// - Why is it called `file` instead of `bytes`
/// - The machinery underlying `built` looks INSANE. We need to clean that up. What the hell is `timed`??
///   What the hell is a `watch`? There's just a ton of unnecessary (looking) complexity in here.
/// - etc. There's a lot of complexity underlying this thing!
pub fn parse(gpa: std.mem.Allocator, file: []const u8) ParseError!*Doc {
    return built(try container_parse.readImage(gpa, file, .none, 0));
}

test parse {
    const allocator = std.testing.allocator;
    const file = @embedFile("minimal.syntheticvi");
    const doc = try parse(allocator, file);
    defer doc.deinit();

    const section_rows = doc.stored.sections;
    // TODO: Are there multiple summaries? Not everything needs to be a freaking table!!!
    const summary = doc.derived.summary[0];
    const name = doc.text(summary.name); // TODO: This is a frustrating way to access strings.

    const out = try doc.emit(allocator, .inflated);
    defer allocator.free(out);

    try std.testing.expectEqual(2, section_rows.len);
    try std.testing.expectEqualStrings("a name", name);
    try std.testing.expectEqualSlices(u8, file, out);
}

/// KEEP: Attempts to find and parse an RSRC file embedded in a PNG.
///
/// The VI is embedded into a [chunk](https://en.wikipedia.org/wiki/PNG#%22Chunks%22_within_the_file)
/// labeled as "niVI".
///
/// TODO: Same complaints as `parse` with regards to the insanity of the implementation.
pub fn parsePng(gpa: std.mem.Allocator, file: []const u8) ParseError!*Doc {
    return built(try container_parse.readPng(gpa, file));
}

fn built(doc: *Doc) ParseError!*Doc {
    errdefer doc.deinit();
    try build_order.all(doc, {});
    return doc;
}

pub fn deinit(doc: *Doc) void {
    const gpa = doc.gpa;
    inline for (@typeInfo(lw.Stored).@"struct".field_names) |name| gpa.free(@field(doc.stored, name));
    inline for (@typeInfo(lw.Derived).@"struct".field_names) |name| gpa.free(@field(doc.derived, name));
    doc.pool_bytes.deinit(gpa);
    for (doc.inners) |d| d.deinit();
    gpa.free(doc.inners);
    gpa.free(doc.stored_len);
    gpa.destroy(doc);
}

/// DRAFT: The document inside a section that holds a whole file, or null when the section holds none.
/// `doc` owns it: it stays valid until `doc` is freed, and is never freed by the caller.
pub fn inner(doc: *const Doc, section: lw.Ref(lw.Stored.Section)) ?*Doc {
    const s = section.get(doc.stored.sections) orelse return null;
    if (s.body_table != .file) return null;
    return if (s.body.index() < doc.inners.len) doc.inners[s.body.index()] else null;
}

/// DRAFT: The rows of table `t`, stored or derived.
pub fn rows(doc: *const Doc, comptime t: lw.Table) []const declarations.of(t).row {
    const e = comptime declarations.of(t);
    return if (e.stored) @field(doc.stored, e.field) else @field(doc.derived, e.field);
}

/// DRAFT: The rows of table `t`, stored or derived, as bytes.
pub fn rowBytes(doc: *const Doc, t: lw.Table) []const u8 {
    return switch (t) {
        inline else => |known| std.mem.sliceAsBytes(doc.rows(known)),
    };
}

/// DRAFT: The bytes every span of this document's rows points into.
pub fn pool(doc: *const Doc) []const u8 {
    return doc.pool_bytes.items;
}

/// DRAFT: The bytes of the pool that the spans of the stored rows point into, without the texts that
/// building the derived tables adds after them.
pub fn storedPool(doc: *const Doc) []const u8 {
    return doc.pool_bytes.items[0..doc.stored_pool_len];
}

/// DRAFT: The bytes of a span of this document's rows, as the pool holds them.
pub fn bytes(doc: *const Doc, span: anytype) []const u8 {
    return doc.pool()[span.at..][0..span.len];
}

/// DRAFT: A text of this document's rows in UTF-8.
pub fn text(doc: *const Doc, span: lw.Span(.text)) []const u8 {
    const all = doc.derived.utf8_texts;
    var lo: usize = 0;
    var hi: usize = all.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const s = all[mid].source;
        if (s.at < span.at or (s.at == span.at and s.len < span.len)) lo = mid + 1 else hi = mid;
    }
    if (lo < all.len and all[lo].source.at == span.at and all[lo].source.len == span.len) return doc.bytes(all[lo].utf8);
    return doc.bytes(span);
}

/// DRAFT: The file the stored tables describe, written in form `form`. `error.TooLarge` when it would
/// pass 4 GiB; `error.Damaged` when the stored tables do not describe a file, which no document
/// that `parse` or an edit gives has. The bytes are allocated with `allocator` and belong to the
/// caller, who frees them with `allocator.free`.
pub fn emit(doc: *const Doc, allocator: std.mem.Allocator, form: EmitForm) EmitError![]u8 {
    var p = try container_emit.plan(doc, form);
    defer p.deinit();
    const out = try allocator.alloc(u8, @intCast(p.total));
    errdefer allocator.free(out);
    try container_emit.write(&p, out);
    return out;
}

test emit {
    const file = @embedFile("minimal.syntheticvi");
    const doc = try parse(std.testing.allocator, file);
    defer doc.deinit();

    const out = try doc.emit(std.testing.allocator, .inflated);
    defer std.testing.allocator.free(out);

    try std.testing.expectEqualSlices(u8, file, out);
}
