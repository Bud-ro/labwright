const std = @import("std");
const rows = @import("rows.zig");
const rules = @import("rules.zig");
const links = @import("links.zig");
const dataspace = @import("dataspace.zig");
const EnumValue = rows.EnumValue;

extern const lw_schema_enum_values: EnumValue;
extern const lw_schema_enum_value_count: u32;

const header_prefix = "LW_";

fn private(comptime E: type, comptime type_name: [:0]const u8, comptime is_flag: bool, comptime docOf: fn (E) [:0]const u8) [@typeInfo(E).@"enum".field_names.len]EnumValue {
    const names = @typeInfo(E).@"enum".field_names;
    var out: [names.len]EnumValue = undefined;
    for (names, &out) |name, *v| {
        const e = @field(E, name);
        v.* = .{ .type = type_name, .name = name, .doc = docOf(e), .value = @backingInt(e), .is_flag = @intFromBool(is_flag) };
    }
    return out;
}

fn noDoc(comptime E: type) fn (E) [:0]const u8 {
    return struct {
        fn f(_: E) [:0]const u8 {
            return "";
        }
    }.f;
}

fn ruleDoc(r: rules.Rule) [:0]const u8 {
    return std.mem.span(rules.catalogue[r.id()].doc);
}

const private_values = blk: {
    @setEvalBranchQuota(100_000);
    break :blk private(rules.Rule, "lw_rule", false, ruleDoc) ++
        private(rules.FaultReason, "lw_fault_reason", false, noDoc(rules.FaultReason)) ++
        private(links.Slot, "lw_link_slot", false, noDoc(links.Slot)) ++
        private(dataspace.Flag, "lw_type_map_flags", true, noDoc(dataspace.Flag));
};

const idle = 0;
const busy = 1;
const done = 2;

var state: std.atomic.Value(u8) = .init(idle);
var table: []const EnumValue = &.{};

fn build() error{OutOfMemory}![]const EnumValue {
    const first: [*]const EnumValue = @ptrCast(&lw_schema_enum_values);
    const header = first[0..lw_schema_enum_value_count];
    var name_bytes: usize = 0;
    for (header) |v| name_bytes += std.mem.span(v.name).len - header_prefix.len + 1;
    const gpa = std.heap.c_allocator;
    const names = try gpa.alloc(u8, name_bytes);
    errdefer gpa.free(names);
    const out = try gpa.alloc(EnumValue, header.len + private_values.len);
    var at: usize = 0;
    for (header, out[0..header.len]) |v, *o| {
        const upper = std.mem.span(v.name)[header_prefix.len..];
        const lower = names[at .. at + upper.len];
        _ = std.ascii.lowerString(lower, upper);
        names[at + upper.len] = 0;
        o.* = v;
        o.name = @ptrCast(lower.ptr);
        at += upper.len + 1;
    }
    @memcpy(out[header.len..], &private_values);
    return out;
}

pub fn values() ?[]const EnumValue {
    while (true) {
        const s = state.load(.acquire);
        if (s == done) return table;
        if (s == idle and state.cmpxchgStrong(idle, busy, .acquire, .monotonic) == null) {
            const built = build() catch {
                state.store(idle, .release);
                return null;
            };
            table = built;
            state.store(done, .release);
            return table;
        }
        std.atomic.spinLoopHint();
    }
}
