//! DRAFT: Reads and writes a flattened variant: a version word, a type pool of the variant grammar, the
//! value's bytes, and its named attributes, each a variant of its own. Fills one `variant` row for the
//! value and one per attribute, with the pool's `type_pool` and `word` rows.

const api = @import("../api.zig");
const Builder = @import("../builder.zig").Builder;
const data_space = @import("data_space.zig");
const doc_file = @import("../doc.zig");
const encoding = @import("../text/encoding.zig");
const icon_edit = @import("icon_edit.zig");
const lw = @import("../labwright_rsrc.zig");
const maps = @import("maps.zig");
const std = @import("std");
const types = @import("types.zig");
const Span = api.Span;
const gpa = doc_file.gpa;
const BodyWriter = types.BodyWriter;

const word = 4;
const head_len = 2 * word;
const min_attribute = 2 * word;
const max_top = 1;

fn isText(bytes: []const u8) bool {
    for (bytes) |c| {
        if (encoding.isStrayControl(c)) return false;
    }
    return true;
}

const Value = struct { data: Span, classed: Span };

fn splitValue(f: *const Frame, value_row: ?u32, at: usize, end: usize) Value {
    const whole: Value = .{ .data = f.span(at, end - at), .classed = .empty };
    const r = value_row orelse return whole;
    if (types.codeOf(f.b.tables.type.items[r].code) != .string or end - at < word) return whole;
    if (isText(f.data[at + word .. end])) return whole;
    return .{ .data = f.span(at, word), .classed = f.span(at + word, end - at - word) };
}

const Framed = struct { row: u32, end: usize };

const Body = struct { row: u32, end: usize, attributes: u32 };

const Frame = struct {
    b: *Builder,
    data: []const u8,
    base: u32,
    section: u32,
    version: lw.VersionWord,
    steps: *u64,
    icon: bool,

    fn span(f: *const Frame, at: usize, len: usize) Span {
        return .{ .at = f.base + @as(u32, @intCast(at)), .len = @intCast(len) };
    }

    fn be32(f: *const Frame, at: usize) ?u32 {
        if (at > f.data.len or word > f.data.len - at) return null;
        return std.mem.readInt(u32, f.data[at..][0..word], .big);
    }

    fn body(f: *const Frame, start: usize, name: lw.Span.Text) error{OutOfMemory}!?Body {
        const b = f.b;
        if (start > f.data.len or head_len > f.data.len - start) return null;
        const saved = f.be32(start).?;
        if (!@as(lw.VersionWord, @fromBackingInt(@intCast(saved))).atLeast(data_space.variant_first)) return null;
        const count = f.be32(start + word).?;
        var d = types.Decoder.forGrammar(b, f.data, f.base, .variant);
        defer d.deinit();
        const pool_types = b.begin(.type);
        var at = d.run(start + head_len, count) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => return null,
        };
        d.bases() catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => return null,
        };
        const top = maps.canonicalWord(f.data, at) orelse return null;
        if (top.value > max_top) return null;
        at = top.end;
        const top_first: u32 = @intCast(b.tables.word.items.len);
        var value_row: ?u32 = null;
        for (0..top.value) |_| {
            const index = maps.canonicalWord(f.data, at) orelse return null;
            if (index.value >= count) return null;
            at = index.end;
            try b.tables.word.append(gpa, .{ .value = index.value });
            value_row = pool_types.first + index.value;
        }
        const pool = try types.addPool(b, f.section, pool_types, count, .{ .first = .of(top_first), .count = top.value }, .variant);
        const data_at = at;
        if (value_row) |r| at = (try data_space.ownValueEnd(b, f.data, f.base, f.version, pool_types.first, count, r, at, f.steps)) orelse return null;
        const attributes = f.be32(at) orelse return null;
        at += word;
        if (attributes > (f.data.len - at) / min_attribute) return null;
        const row: u32 = @intCast(b.tables.variant.items.len);
        var value = splitValue(f, value_row, data_at, at - word);
        var edit: lw.Optional(lw.Ref(.icon_edit)) = .none;
        if (f.icon and name.len == 0 and value.classed.len != 0) {
            const next = b.tables.icon_edit.items.len;
            if (try icon_edit.frame(b, f.data[value.classed.at - f.base ..][0..value.classed.len], value.classed.at) != null) {
                edit = .of(next);
                value.classed = .empty;
            }
        }
        try b.tables.variant.append(gpa, .{ .section = .of(f.section), .version = @fromBackingInt(saved), .pool = .of(pool), .name = name, .data = .of(value.data), .classed = .of(value.classed), .icon_edit = edit, .attributes = .{ .first = .of(row + 1), .count = attributes } });
        return .{ .row = row, .end = at, .attributes = attributes };
    }
};

pub fn decode(b: *Builder, data: []const u8, base: u32, section: u32, version: lw.VersionWord, at: usize, whole: bool, icon: bool, steps: *u64) error{OutOfMemory}!?Framed {
    const m = b.mark();
    const f: Frame = .{ .b = b, .data = data, .base = base, .section = section, .version = version, .steps = steps, .icon = icon };
    if (try framed(&f, at)) |x| if (!whole or x.end == data.len) return x;
    b.restore(m);
    return null;
}

fn framed(f: *const Frame, start: usize) error{OutOfMemory}!?Framed {
    const root = (try f.body(start, .empty)) orelse return null;
    var at = root.end;
    for (0..root.attributes) |_| {
        const len = f.be32(at) orelse return null;
        at += word;
        if (len > f.data.len - at) return null;
        const child = (try f.body(at + len, .of(f.span(at, len)))) orelse return null;
        if (child.attributes != 0) return null;
        at = child.end;
    }
    return .{ .row = root.row, .end = at };
}

pub const VariantRows = struct {
    view: *const types.View,
    variants: []const lw.sections.Variant,
    pools: []const lw.types.Pool,
    edits: []const lw.sections.IconEdit,
    layers: []const lw.sections.IconLayer,
};

fn encodeBody(tb: VariantRows, row: u32, nested: bool, out: *BodyWriter) error{ OutOfMemory, Invalid }!u32 {
    if (row >= tb.variants.len) return error.Invalid;
    const x = tb.variants[row];
    if (nested and x.attributes.count != 0) return error.Invalid;
    const p = x.pool.get(tb.pools) orelse return error.Invalid;
    if (x.attributes.count != 0 and (!x.attributes.first.is(row + 1) or x.attributes.get(tb.variants) == null)) return error.Invalid;
    if (p.grammar != .variant or p.top_types.count > max_top) return error.Invalid;
    const top_types = p.top_types.get(tb.view.words) orelse return error.Invalid;
    if (p.types.get(tb.view.types) == null) return error.Invalid;
    try types.put32(out, @backingInt(x.version));
    const pool_at = out.at();
    try types.put32(out, p.types.count);
    try types.encodeRun(tb.view, out, p.types.first.index(), p.types.count, .variant);
    try maps.putPacked(out, p.top_types.count);
    for (top_types, p.top_types.first.index()..) |w, i| {
        const at = out.at();
        try maps.putPacked(out, w.value);
        try out.mark(.word, @intCast(i), at);
    }
    try out.mark(.type_pool, x.pool.index(), pool_at);
    const data_at = out.at();
    try out.appendSlice(gpa, tb.view.bytesOf(x.data));
    try out.markField(.variant, row, .data, data_at);
    if (x.icon_edit.index()) |edit| {
        if (edit >= tb.edits.len) return error.Invalid;
        try icon_edit.encode(.{ .view = tb.view, .edits = tb.edits, .layers = tb.layers }, edit, out);
    }
    const classed_at = out.at();
    try out.appendSlice(gpa, tb.view.bytesOf(x.classed));
    try out.markField(.variant, row, .classed, classed_at);
    try types.put32(out, x.attributes.count);
    return x.attributes.count;
}

pub fn encode(tb: VariantRows, row: u32, out: *BodyWriter) error{ OutOfMemory, Invalid }!void {
    const attributes = try encodeBody(tb, row, false, out);
    for (row + 1..row + 1 + attributes) |a| {
        const name = tb.variants[a].name;
        const at = out.at();
        try types.put32(out, name.len);
        try out.appendSlice(gpa, tb.view.bytesOf(name));
        try out.markField(.variant, @intCast(a), .name, out.at() - name.len);
        _ = try encodeBody(tb, @intCast(a), true, out);
        try out.mark(.variant, @intCast(a), at);
    }
}
