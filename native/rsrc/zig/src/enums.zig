const std = @import("std");
const rows = @import("rows.zig");
const rules = @import("rules.zig");
const links = @import("links.zig");
const dataspace = @import("dataspace.zig");
const pool = @import("catalogue_pool.zig");
const EnumValue = rows.EnumValue;
const Span = rows.Span;

const SchemaValue = extern struct { type: [*:0]const u8, name: [*:0]const u8, doc: [*:0]const u8, value: u32, is_flag: u32 };

extern const lw_schema_enum_values: SchemaValue;
extern const lw_schema_enum_value_count: u32;

const header_prefix = "LW_";

fn private(comptime E: type, comptime type_name: []const u8, comptime is_flag: bool, comptime docOf: fn (E) []const u8) [@typeInfo(E).@"enum".field_names.len]pool.Entry(EnumValue) {
    const names = @typeInfo(E).@"enum".field_names;
    var out: [names.len]pool.Entry(EnumValue) = undefined;
    for (names, &out) |name, *v| {
        const e = @field(E, name);
        v.* = .{ .row = .{ .type = .empty, .name = .empty, .doc = .empty, .value = @backingInt(e), .is_flag = @intFromBool(is_flag) }, .texts = .{ type_name, name, docOf(e) } };
    }
    return out;
}

fn noDoc(comptime E: type) fn (E) []const u8 {
    return struct {
        fn f(_: E) []const u8 {
            return "";
        }
    }.f;
}

fn ruleDoc(r: rules.Rule) []const u8 {
    return rules.entries[r.id()].texts[1];
}

pub const private_entries = blk: {
    @setEvalBranchQuota(100_000);
    break :blk private(rules.Rule, "lw_rule", false, ruleDoc) ++
        private(rules.FaultReason, "lw_fault_reason", false, noDoc(rules.FaultReason)) ++
        private(links.Slot, "lw_link_slot", false, noDoc(links.Slot)) ++
        private(dataspace.Flag, "lw_type_map_flags", true, noDoc(dataspace.Flag));
};

const idle = 0;
const busy = 1;
const done = 2;

const Built = struct { values: []const EnumValue, bytes: []const u8 };

var state: std.atomic.Value(u8) = .init(idle);
var built: Built = .{ .values = &.{}, .bytes = &.{} };

fn build() error{OutOfMemory}!Built {
    const first: [*]const SchemaValue = @ptrCast(&lw_schema_enum_values);
    const header = first[0..lw_schema_enum_value_count];
    var extra: usize = 0;
    var last_type: []const u8 = "";
    for (header) |v| {
        const t = std.mem.span(v.type);
        if (!std.mem.eql(u8, t, last_type)) extra += t.len;
        last_type = t;
        extra += std.mem.span(v.name).len - header_prefix.len + std.mem.span(v.doc).len;
    }
    const gpa = std.heap.c_allocator;
    const bytes = try gpa.alloc(u8, pool.len + extra);
    errdefer gpa.free(bytes);
    @memcpy(bytes[0..pool.len], &pool.bytes);
    const out = try gpa.alloc(EnumValue, header.len + pool.private_enum_values.len);
    var at: u32 = pool.len;
    var type_span: Span = .empty;
    last_type = "";
    for (header, out[0..header.len]) |v, *o| {
        const t = std.mem.span(v.type);
        if (!std.mem.eql(u8, t, last_type)) {
            @memcpy(bytes[at..][0..t.len], t);
            type_span = .{ .at = at, .len = @intCast(t.len) };
            at += @intCast(t.len);
        }
        last_type = t;
        const upper = std.mem.span(v.name)[header_prefix.len..];
        _ = std.ascii.lowerString(bytes[at..][0..upper.len], upper);
        const name: Span = .{ .at = at, .len = @intCast(upper.len) };
        at += @intCast(upper.len);
        const doc_text = std.mem.span(v.doc);
        @memcpy(bytes[at..][0..doc_text.len], doc_text);
        const doc: Span = .{ .at = at, .len = @intCast(doc_text.len) };
        at += @intCast(doc_text.len);
        o.* = .{ .type = type_span, .name = name, .doc = doc, .value = v.value, .is_flag = v.is_flag };
    }
    @memcpy(out[header.len..], &pool.private_enum_values);
    return .{ .values = out, .bytes = bytes };
}

fn once() error{OutOfMemory}!Built {
    while (true) {
        const s = state.load(.acquire);
        if (s == done) return built;
        if (s == idle and state.cmpxchgStrong(idle, busy, .acquire, .monotonic) == null) {
            built = build() catch |e| {
                state.store(idle, .release);
                return e;
            };
            state.store(done, .release);
            return built;
        }
        std.atomic.spinLoopHint();
    }
}

pub fn values() error{OutOfMemory}![]const EnumValue {
    return (try once()).values;
}

pub fn catalogueBytes() error{OutOfMemory}![]const u8 {
    return (try once()).bytes;
}
