const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const types = @import("types.zig");
const maps = @import("maps.zig");
const dataspace = @import("dataspace.zig");
const icon_edit = @import("icon_edit.zig");
const Builder = doc_file.Builder;
const Span = rows.Span;
const gpa = doc_file.gpa;
const Out = types.Out;

const word = 4;
const head_len = 2 * word;
const min_attribute = 2 * word;
const max_top = 1;

const tab = 0x09;
const line_feed = 0x0a;
const carriage_return = 0x0d;
const first_printable = 0x20;

fn isText(bytes: []const u8) bool {
    for (bytes) |c| {
        if (c < first_printable and c != tab and c != line_feed and c != carriage_return) return false;
    }
    return true;
}

const Value = struct { data: Span, classed: Span };

fn splitValue(f: *const Frame, value_row: ?u32, at: usize, end: usize) Value {
    const whole: Value = .{ .data = f.span(at, end - at), .classed = .empty };
    const r = value_row orelse return whole;
    if (f.b.type.items[r].code != @backingInt(types.Code.string) or end - at < word) return whole;
    if (isText(f.data[at + word .. end])) return whole;
    return .{ .data = f.span(at, word), .classed = f.span(at + word, end - at - word) };
}

pub const Framed = struct { row: u32, end: usize };

const Body = struct { row: u32, end: usize, attributes: u32 };

const Frame = struct {
    b: *Builder,
    data: []const u8,
    base: u32,
    section: u32,
    version: u32,
    steps: *u64,
    icon: bool,

    fn span(f: *const Frame, at: usize, len: usize) Span {
        return .{ .at = f.base + @as(u32, @intCast(at)), .len = @intCast(len) };
    }

    fn be32(f: *const Frame, at: usize) ?u32 {
        if (at > f.data.len or word > f.data.len - at) return null;
        return std.mem.readInt(u32, f.data[at..][0..word], .big);
    }

    fn body(f: *const Frame, start: usize, name: Span) error{OutOfMemory}!?Body {
        const b = f.b;
        if (start > f.data.len or head_len > f.data.len - start) return null;
        const saved = f.be32(start).?;
        if (!dataspace.Version.of(saved).atLeast(dataspace.Version.variant_first)) return null;
        const count = f.be32(start + word).?;
        var d = types.Decoder.forGrammar(b, f.data, f.base, .variant);
        defer d.deinit();
        const types_first: u32 = @intCast(b.type.items.len);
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
        const top_first: u32 = @intCast(b.word.items.len);
        var value_row: ?u32 = null;
        for (0..top.value) |_| {
            const index = maps.canonicalWord(f.data, at) orelse return null;
            if (index.value >= count) return null;
            at = index.end;
            try b.word.append(gpa, .{ .value = index.value });
            value_row = types_first + index.value;
        }
        const pool: u32 = @intCast(b.type_pool.items.len);
        try b.type_pool.append(gpa, .{ .section = f.section, .types_first = types_first, .types_count = count, .nested_count = @as(u32, @intCast(b.type.items.len)) - types_first - count, .top_types_first = top_first, .top_types_count = top.value, .grammar = @backingInt(types.Grammar.variant) });
        const data_at = at;
        if (value_row) |r| at = (try dataspace.ownValueEnd(b, f.data, f.base, f.version, types_first, count, r, at, f.steps)) orelse return null;
        const attributes = f.be32(at) orelse return null;
        at += word;
        if (attributes > (f.data.len - at) / min_attribute) return null;
        const row: u32 = @intCast(b.variant.items.len);
        var value = splitValue(f, value_row, data_at, at - word);
        const edits_first: u32 = @intCast(b.icon_edit.items.len);
        var edits: u32 = 0;
        if (f.icon and name.len == 0 and value.classed.len != 0) {
            if (try icon_edit.frame(b, f.data[value.classed.at - f.base ..][0..value.classed.len], value.classed.at) != null) {
                edits = 1;
                value.classed = .empty;
            }
        }
        try b.variant.append(gpa, .{ .section = f.section, .version = saved, .pool_first = pool, .pool_count = 1, .name = name, .data = value.data, .classed = value.classed, .edits_first = edits_first, .edits_count = edits, .attributes_first = row + 1, .attributes_count = attributes });
        return .{ .row = row, .end = at, .attributes = attributes };
    }
};

pub fn decode(b: *Builder, data: []const u8, base: u32, section: u32, version: u32, at: usize, whole: bool, icon: bool, steps: *u64) error{OutOfMemory}!?Framed {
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
        const child = (try f.body(at + len, f.span(at, len))) orelse return null;
        if (child.attributes != 0) return null;
        at = child.end;
    }
    return .{ .row = root.row, .end = at };
}

pub const Tables = struct {
    t: *const types.View,
    variants: []const rows.Variant,
    pools: []const rows.TypePool,
    edits: []const rows.IconEdit,
    layers: []const rows.IconLayer,
};

fn encodeBody(tb: Tables, row: u32, nested: bool, out: *Out) error{ OutOfMemory, Invalid }!u32 {
    if (row >= tb.variants.len) return error.Invalid;
    const x = tb.variants[row];
    if (nested and x.attributes_count != 0) return error.Invalid;
    if (x.pool_count != 1 or x.pool_first >= tb.pools.len) return error.Invalid;
    if (x.attributes_count != 0 and (x.attributes_first != row + 1 or @as(u64, x.attributes_first) + x.attributes_count > tb.variants.len)) return error.Invalid;
    const p = tb.pools[x.pool_first];
    if (p.grammar != @backingInt(types.Grammar.variant) or p.top_types_count > max_top or @as(u64, p.top_types_first) + p.top_types_count > tb.t.words.len) return error.Invalid;
    if (@as(u64, p.types_first) + p.types_count > tb.t.types.len) return error.Invalid;
    try types.put32(out, x.version);
    const pool_at = out.at();
    try types.put32(out, p.types_count);
    try types.encodeRun(tb.t, out, p.types_first, p.types_count, .variant);
    try maps.putPacked(out, p.top_types_count);
    for (tb.t.words[p.top_types_first..][0..p.top_types_count], p.top_types_first..) |w, i| {
        const at = out.at();
        try maps.putPacked(out, w.value);
        try out.mark(.word, @intCast(i), at);
    }
    try out.mark(.type_pool, x.pool_first, pool_at);
    const data_at = out.at();
    try out.appendSlice(gpa, tb.t.bytesOf(x.data));
    try out.markField(.variant, row, "data", data_at);
    if (x.edits_count > 1 or (x.edits_count == 1 and x.edits_first >= tb.edits.len)) return error.Invalid;
    if (x.edits_count == 1) try icon_edit.encode(.{ .v = tb.t, .edits = tb.edits, .layers = tb.layers }, x.edits_first, out);
    const classed_at = out.at();
    try out.appendSlice(gpa, tb.t.bytesOf(x.classed));
    try out.markField(.variant, row, "classed", classed_at);
    try types.put32(out, x.attributes_count);
    return x.attributes_count;
}

pub fn encode(tb: Tables, row: u32, out: *Out) error{ OutOfMemory, Invalid }!void {
    const attributes = try encodeBody(tb, row, false, out);
    for (row + 1..row + 1 + attributes) |a| {
        const name = tb.variants[a].name;
        const at = out.at();
        try types.put32(out, name.len);
        try out.appendSlice(gpa, tb.t.bytesOf(name));
        try out.markField(.variant, @intCast(a), "name", out.at() - name.len);
        _ = try encodeBody(tb, @intCast(a), true, out);
        try out.mark(.variant, @intCast(a), at);
    }
}
