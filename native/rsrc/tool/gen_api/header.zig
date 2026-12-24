//! DRAFT: Writes the C header: each declaration of `gen.order` with its doc comment as a block comment,
//! and the forward declarations, the row types and the checks of C names that the declarations need.

const gen = @import("../gen_api.zig");
const internal = @import("labwright_rsrc_internal");
const std = @import("std");
const c = internal.c;
const declarations = internal.declarations;
const lw = internal.lw;
const Table = lw.Table;

fn IntOf(T: type) type {
    return switch (@typeInfo(T)) {
        .int => T,
        .@"enum" => |e| e.tag_type,
        .@"struct" => |s| s.backing_integer.?,
        else => @compileError("not held in an integer: " ++ @typeName(T)),
    };
}

fn writeWrapped(out: *std.Io.Writer, text: []const u8, indent: usize) !void {
    var col = indent;
    var lines = std.mem.splitScalar(u8, text, '\n');
    var first_line = true;
    while (lines.next()) |line| {
        if (!first_line) {
            try out.writeByte('\n');
            try out.splatByteAll(' ', indent);
            col = indent;
        }
        first_line = false;
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        var line_start = true;
        while (words.next()) |word| {
            if (!line_start and col + 1 + word.len > width - 3) {
                try out.writeByte('\n');
                try out.splatByteAll(' ', indent);
                col = indent;
                line_start = true;
            }
            if (!line_start) {
                try out.writeByte(' ');
                col += 1;
            }
            try out.writeAll(word);
            col += word.len;
            line_start = false;
        }
    }
}

/// DRAFT: Writes `raw` as a block comment with each paragraph and list item wrapped anew, so the line
/// breaks of the source do not show. A list item, a blank line or a smaller indent starts a paragraph.
fn blockComment(out: *std.Io.Writer, raw: []const u8) !void {
    if (raw.len == 0) return;
    var lines = std.mem.splitScalar(u8, raw, '\n');
    var opened = false;
    var in_paragraph = false;
    var hang: usize = 0;
    var col: usize = 0;
    while (lines.next()) |line| {
        const body = std.mem.trimStart(u8, line, " ");
        const lead = line.len - body.len;
        if (body.len == 0) {
            try out.writeAll("\n *");
            in_paragraph = false;
            continue;
        }
        const starts = !in_paragraph or gen.isItem(body) or lead < hang;
        if (starts) {
            try out.writeAll(if (opened) "\n * " else "/* ");
            try out.splatByteAll(' ', lead);
            hang = lead + if (gen.isItem(body)) std.mem.findScalar(u8, body, ' ').? + 1 else 0;
            col = block_prefix + lead;
        }
        var words = std.mem.tokenizeScalar(u8, body, ' ');
        var line_start = starts;
        while (words.next()) |word| {
            if (!line_start and col + 1 + word.len > block_limit) {
                try out.writeAll("\n * ");
                try out.splatByteAll(' ', hang);
                col = block_prefix + hang;
                line_start = true;
            }
            if (!line_start) {
                try out.writeByte(' ');
                col += 1;
            }
            try out.writeAll(word);
            col += word.len;
            line_start = false;
        }
        opened = true;
        in_paragraph = true;
    }
    try out.writeAll(" */\n");
}

const block_prefix = " * ".len;
const block_limit = 104;

const width = 120;

const Member = struct { decl: []const u8, doc: []const u8 };

fn writeMembers(out: *std.Io.Writer, members: []const Member) !void {
    var col: usize = 0;
    for (members) |m| col = @max(col, @min(m.decl.len + 3, 28));
    for (members) |m| {
        try out.writeAll(m.decl);
        if (m.doc.len != 0) {
            const at = @max(col, m.decl.len + 1);
            try out.splatByteAll(' ', at - m.decl.len);
            try out.writeAll("/* ");
            try writeWrapped(out, m.doc, at + 3);
            try out.writeAll(" */");
        }
        try out.writeByte('\n');
    }
}

fn withSuffix(arena: std.mem.Allocator, raw: []const u8, prefix: []const u8, suffix: []const u8) ![]const u8 {
    const text = try gen.softText(arena, raw);
    if (text.len != 0) return arena.print("{s}{s}{s}", .{ prefix, text, suffix });
    const head = std.mem.trimEnd(u8, prefix, ": ");
    const tail = std.mem.trimStart(u8, suffix, "; ");
    return arena.print("{s}{s}{s}", .{ head, if (head.len != 0 and tail.len != 0) "; " else "", tail });
}

fn marks(T: type, comptime member: []const u8) []const u8 {
    @setEvalBranchQuota(100_000);
    return if (gen.roleUnknown(T, member)) "; role not known" else "";
}

fn writeForward(g: *gen.Gen, T: type) !void {
    const name = comptime c.nameOf(T) orelse "";
    if (comptime name.len == 0 or (gen.kindOf(name) != .@"enum" and gen.kindOf(name) != .flags)) return;
    const n = try gen.cType(g.arena, T);
    if (g.emitted.contains(n)) return;
    try g.out.print("enum {s} : {s};\ntypedef enum {s} {s};\n", .{ n, gen.intC(IntOf(T)), n, n });
    try g.emitted.put(g.arena, n, {});
}

fn forwardFor(g: *gen.Gen, T: type) !void {
    switch (@typeInfo(T)) {
        .pointer => |p| return forwardFor(g, p.child),
        .optional => |o| return forwardFor(g, o.child),
        else => try writeForward(g, if (T == declarations.Open(Table)) Table else T),
    }
}

const markers = [_][]const u8{ "meta", "nullable", "table", "list", "span_kind", "empty", "CArray", "boolean_in", "fourcc", "role_unknown", "tables" };

fn claim(g: *gen.Gen, names: *std.StringHashMapUnmanaged([]const u8), c_name: []const u8, from: []const u8) !void {
    const got = try names.getOrPut(g.arena, c_name);
    if (got.found_existing) {
        std.debug.print("{s} and {s} both map to the C name {s}\n", .{ got.value_ptr.*, from, c_name });
        return error.CNameClash;
    }
    got.value_ptr.* = from;
}

fn checkNames(g: *gen.Gen) !void {
    @setEvalBranchQuota(1_000_000);
    var names: std.StringHashMapUnmanaged([]const u8) = .empty;
    inline for (gen.order) |name| {
        const kind = comptime gen.kindOf(name);
        if (kind == .heading) continue;
        try claim(g, &names, if (kind == .constant) try gen.upper(g.arena, name) else name, name);
        if (kind == .function or kind == .constant or kind == .handle) continue;
        const T: type = gen.declared(name);
        switch (@typeInfo(T)) {
            .@"enum" => |e| if (T != Table) inline for (e.field_names) |f| try claim(g, &names, try g.arena.print("{s}{s}", .{ try gen.enumPrefix(g.arena, name), try gen.upper(g.arena, f) }), name ++ "." ++ f),
            .@"struct" => |st| if (st.layout == .@"packed") inline for (st.field_names, st.field_types) |f, F| if (F == bool) try claim(g, &names, try g.arena.print("{s}{s}", .{ try gen.flagPrefix(g.arena, name), try gen.upper(g.arena, f) }), name ++ "." ++ f),
            else => {},
        }
        inline for (comptime declsOf(T)) |d| {
            const known = comptime for (markers) |m| {
                if (std.mem.eql(u8, m, d)) break true;
            } else false;
            const D = @TypeOf(@field(T, d));
            const nested = comptime switch (@typeInfo(D)) {
                .int, .comptime_int => true,
                else => false,
            };
            const alias = comptime D == type or @typeInfo(D) == .@"fn" or (@typeInfo(T) == .@"struct" and @typeInfo(T).@"struct".layout == .@"packed");
            if (!known and !alias and !nested) {
                std.debug.print("{s}.{s} is a declaration the generator does not know\n", .{ name, d });
                return error.UnknownMarker;
            }
        }
    }
}

fn declsOf(T: type) []const [:0]const u8 {
    return switch (@typeInfo(T)) {
        inline .@"struct", .@"enum", .@"union", .@"opaque" => |x| x.decl_names,
        else => &.{},
    };
}

pub fn write(g: *gen.Gen) !void {
    try checkNames(g);
    const out = g.out;
    try out.writeAll(
        \\#ifndef LABWRIGHT_RSRC_H
        \\#define LABWRIGHT_RSRC_H
        \\
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#ifndef __cplusplus
        \\#if __STDC_VERSION__ < 202311L
        \\#include <stdbool.h>
        \\#endif
        \\#endif
        \\
        \\#ifdef __cplusplus
        \\extern "C" {
        \\#endif
        \\
        \\/* Marks a function of the reader. The reader's own build defines it as what exports a symbol from
        \\ * a shared library on the platform; a program that uses the reader sees it empty. */
        \\#ifndef LW_API
        \\#if defined(LW_BUILD) && defined(_WIN32)
        \\#define LW_API __declspec(dllexport)
        \\#elif defined(LW_BUILD) && defined(__GNUC__)
        \\#define LW_API __attribute__((visibility("default")))
        \\#else
        \\#define LW_API
        \\#endif
        \\#endif
        \\
        \\/* Generated by tool/gen_api.zig from src/c.zig: zig build gen rewrites it. */
        \\
        \\
    );
    try blockComment(out, g.docs.module);
    inline for (gen.order) |name| {
        switch (comptime gen.kindOf(name)) {
            .skip => {},
            .heading => {
                const d = g.doc(name);
                const title = firstLine(d);
                try out.print("\n/* ---- {s} ", .{title});
                try out.splatByteAll('-', 90 -| (title.len + 9));
                try out.writeAll(" */\n");
                const body = std.mem.trimStart(u8, d[title.len..], "\n");
                if (body.len != 0) {
                    try out.writeByte('\n');
                    try blockComment(out, body);
                }
            },
            .constant => {
                const v = gen.declared(name);
                const T = @TypeOf(v);
                const value: []const u8 = if (v == std.math.maxInt(T) and T == u32) "UINT32_MAX" else if (v == std.math.maxInt(T) and T == u16) "UINT16_MAX" else if (@typeInfo(T).int.signedness == .signed and v == std.math.minInt(T)) try g.arena.print("INT{d}_MIN", .{@typeInfo(T).int.bits}) else try g.arena.print("{d}", .{v});
                try out.writeByte('\n');
                try blockComment(out, g.doc(name));
                try out.print("#define {s} {s}\n", .{ try gen.upper(g.arena, name), value });
            },
            .handle => {
                try out.writeByte('\n');
                try blockComment(out, g.doc(name));
                try out.print("typedef struct {s} {s};\n", .{ name, name });
            },
            .scalar => {
                const T: type = gen.declared(name);
                try out.writeByte('\n');
                try blockComment(out, g.doc(name));
                try out.print("typedef {s} {s};\n", .{ gen.intC(IntOf(T)), name });
            },
            .@"enum" => try writeEnum(g, name),
            .flags => try writeFlags(g, name),
            .@"struct", .table => try writeStruct(g, name),
            .function => try writeFunction(g, name),
        }
    }
    try out.writeAll("\n#ifdef __cplusplus\n}\n#endif\n\n#endif\n");
}

fn writeEnum(g: *gen.Gen, comptime name: []const u8) !void {
    const T: type = gen.declared(name);
    const out = g.out;
    const prefix = try gen.enumPrefix(g.arena, name);
    try out.writeByte('\n');
    try blockComment(out, g.doc(name));
    try out.print("typedef enum {s} : {s} {{\n", .{ name, gen.intC(IntOf(T)) });
    try g.emitted.put(g.arena, name, {});
    const info = @typeInfo(T).@"enum";
    var members: std.ArrayList(Member) = .empty;
    if (T == Table) {
        var heading: ?[]const u8 = null;
        inline for (info.field_names, 0..) |f, i| {
            const m = declarations.all[i];
            const h = comptime headingBefore(m);
            if (h != null and (heading == null or !std.mem.eql(u8, heading.?, h.?))) {
                if (heading != null) try members.append(g.arena, .{ .decl = "", .doc = "" });
                try members.append(g.arena, .{ .decl = try g.arena.print("  /* {s} */", .{firstLine(g.doc(h.?))}), .doc = "" });
                heading = h;
            }
            try members.append(g.arena, .{ .decl = try g.arena.print("  {s}{s},", .{ prefix, try gen.upper(g.arena, gen.unquote(f)) }), .doc = try gen.cType(g.arena, m.row) });
        }
        try members.append(g.arena, .{ .decl = "", .doc = "" });
        try members.append(g.arena, .{ .decl = "  LW_T_COUNT_", .doc = "" });
    } else {
        inline for (info.field_names, info.field_values, 0..) |f, v, i| {
            const sep = if (i + 1 == info.field_names.len) "" else ",";
            const suffix = comptime marks(T, f);
            const extra = if (T == lw.Deviation.Rule) try ruleTable(g.arena, @field(T, f)) else "";
            try members.append(g.arena, .{ .decl = try g.arena.print("  {s}{s} = {d}{s}", .{ prefix, try gen.upper(g.arena, gen.unquote(f)), v, sep }), .doc = try withSuffix(g.arena, g.doc(name ++ "." ++ f), "", try g.arena.print("{s}{s}", .{ extra, suffix })) });
        }
    }
    try writeMembers(out, members.items);
    try out.print("}} {s};\n", .{name});
    if (T == Table) try writeRowTypes(g);
}

fn ruleTable(arena: std.mem.Allocator, r: lw.Deviation.Rule) ![]const u8 {
    inline for (@typeInfo(lw.Deviation.Rule).@"enum".field_names) |f| {
        if (r == @field(lw.Deviation.Rule, f)) {
            const t = @field(lw.Deviation.Rule.tables, f) orelse return "";
            return arena.print(" (rows of LW_T_{s})", .{try gen.upper(arena, @tagName(t))});
        }
    }
    return "";
}

fn firstLine(d: []const u8) []const u8 {
    return d[0 .. std.mem.findScalar(u8, d, '\n') orelse d.len];
}

fn headingBefore(comptime m: declarations.Entry) ?[]const u8 {
    @setEvalBranchQuota(1_000_000);
    const row = c.nameOf(m.row).?;
    var last: ?[]const u8 = null;
    for (gen.entries) |name| {
        if (gen.kindOf(name) == .heading) last = name;
        if (std.mem.eql(u8, name, row)) return last;
    }
    return null;
}

fn referenced() std.EnumSet(Table) {
    @setEvalBranchQuota(1_000_000);
    var out: std.EnumSet(Table) = .empty;
    for (declarations.all) |m| {
        for (@typeInfo(m.row).@"struct".field_types) |F| switch (declarations.formOf(F)) {
            .ref => |r| out.insert(r.table),
            .run => |t| out.insert(t),
            else => {},
        };
        for (m.select) |sel| for (sel.cases) |case| switch (case.is) {
            .row, .rows => |t| out.insert(t),
            else => {},
        };
    }
    return out;
}

fn writeRowTypes(g: *gen.Gen) !void {
    const out = g.out;
    try out.writeAll(
        \\
        \\/* A row of one table, by the table it is a row of: a field of type lw_frame_row holds a row of
        \\ * LW_T_FRAME, or LW_NONE. Each is an enumeration of one value, LW_NONE, so that it indexes rows as an
        \\ * integer does while a compiler can tell the rows of two tables apart and warn when one is used where
        \\ * the other is expected. There is one for each table some field refers to. The first row of a run
        \\ * (x_first) has the row type of the run's table. */
        \\
    );
    const used = comptime referenced();
    inline for (@typeInfo(Table).@"enum".field_names) |f| {
        if (used.contains(@field(Table, f))) {
            const u = try gen.upper(g.arena, f);
            try out.print("typedef enum lw_{s}_row : uint32_t {{ LW_NO_{s} = LW_NONE }} lw_{s}_row;\n", .{ f, u, f });
        }
    }
}

fn writeFlags(g: *gen.Gen, comptime name: []const u8) !void {
    const T: type = gen.declared(name);
    const out = g.out;
    const prefix = try gen.flagPrefix(g.arena, name);
    try out.writeByte('\n');
    try blockComment(out, g.doc(name));
    try out.print("{s}enum {s} : {s} {{\n", .{ if (g.emitted.contains(name)) "" else "typedef ", name, gen.intC(IntOf(T)) });
    const info = @typeInfo(T).@"struct";
    var members: std.ArrayList(Member) = .empty;
    const Bits = struct { name: []const u8, bit: u16 };
    var bits: std.ArrayList(Bits) = .empty;
    inline for (info.field_names, info.field_types) |f, F| {
        if (F == bool) try bits.append(g.arena, .{ .name = f, .bit = @bitOffsetOf(T, f) });
    }
    inline for (info.decl_names) |d| {
        if (@TypeOf(@field(T, d)) == std.meta.FieldEnum(T)) try bits.append(g.arena, .{ .name = d, .bit = @bitOffsetOf(T, @tagName(@field(T, d))) });
    }
    std.mem.sort(Bits, bits.items, {}, struct {
        fn lt(_: void, a: Bits, b: Bits) bool {
            return a.bit < b.bit;
        }
    }.lt);
    for (bits.items, 0..) |b, i| {
        const sep = if (i + 1 == bits.items.len) "" else ",";
        var suffix: []const u8 = "";
        inline for (info.field_names) |f| if (std.mem.eql(u8, f, b.name)) {
            suffix = comptime marks(T, f);
        };
        try members.append(g.arena, .{ .decl = try g.arena.print("  {s}{s} = 0x{x}{s}", .{ prefix, try gen.upper(g.arena, b.name), @as(u64, 1) << @intCast(b.bit), sep }), .doc = try withSuffix(g.arena, g.doc(try g.arena.print("{s}.{s}", .{ name, b.name })), "", suffix) });
    }
    try writeMembers(out, members.items);
    if (g.emitted.contains(name)) try out.writeAll("};\n") else try out.print("}} {s};\n", .{name});
    try g.emitted.put(g.arena, name, {});
}

fn spanPrefix(kind: lw.fields.Span.Kind) []const u8 {
    return switch (kind) {
        .text, .utf8 => "text: ",
        .undecoded => "undecoded: ",
        .classed => "classed: ",
        .bytes => "",
    };
}

fn writeStruct(g: *gen.Gen, comptime name: []const u8) !void {
    const out = g.out;
    const S: type = gen.declared(name);
    const info = @typeInfo(S).@"struct";
    inline for (info.field_types) |F| try forwardFor(g, F);
    try out.writeByte('\n');
    try blockComment(out, g.doc(name));
    try out.print("typedef struct {s} {{\n", .{name});
    var members: std.ArrayList(Member) = .empty;
    inline for (info.field_names, info.field_types) |f, F| {
        const raw = g.doc(name ++ "." ++ f);
        switch (comptime declarations.formOf(F)) {
            .run => |t| {
                const row = try g.arena.print("lw_{s}_row", .{@tagName(t)});
                try members.append(g.arena, .{ .decl = try g.arena.print("  {s} {s}_first;", .{ row, f }), .doc = try gen.softText(g.arena, raw) });
                try members.append(g.arena, .{ .decl = try g.arena.print("  uint32_t {s}_count;", .{f}), .doc = "" });
            },
            .array => |a| {
                var names: std.ArrayList(u8) = .empty;
                inline for (a.names, 0..) |e, i| {
                    if (i != 0) try names.appendSlice(g.arena, ", ");
                    try names.appendSlice(g.arena, e);
                }
                try members.append(g.arena, .{ .decl = try g.arena.print("  {s} {s}[{d}];", .{ try gen.cType(g.arena, a.element), f, a.names.len }), .doc = try withSuffix(g.arena, raw, try g.arena.print("{s}: ", .{names.items}), "") });
            },
            else => |form| {
                const prefix = comptime switch (form) {
                    .span => |kind| spanPrefix(kind),
                    else => "",
                };
                try members.append(g.arena, .{ .decl = try g.arena.print("  {s} {s};", .{ try gen.cType(g.arena, F), gen.unquote(f) }), .doc = try withSuffix(g.arena, raw, prefix, "") });
            },
        }
    }
    try writeMembers(out, members.items);
    try out.print("}} {s};\n", .{name});
}

fn writeFunction(g: *gen.Gen, comptime name: []const u8) !void {
    const info = @typeInfo(@TypeOf(@field(c, name))).@"fn";
    const out = g.out;
    inline for (info.param_types) |P| try forwardFor(g, P.?);
    try forwardFor(g, info.return_type.?);
    try out.writeByte('\n');
    try blockComment(out, g.doc(name));
    const names = g.docs.params.get(name) orelse return error.NoParameterNames;
    if (names.len != info.param_types.len) return error.ParameterNames;
    const ret = try gen.cType(g.arena, info.return_type.?);
    try out.print("LW_API {s}{s}{s}(", .{ ret, if (std.mem.endsWith(u8, ret, "*")) "" else " ", name });
    if (info.param_types.len == 0) try out.writeAll("void");
    inline for (info.param_types, 0..) |P, i| {
        if (i != 0) try out.writeAll(", ");
        const param = try gen.cType(g.arena, P.?);
        try out.print("{s}{s}{s}", .{ param, if (std.mem.endsWith(u8, param, "*")) "" else " ", names[i] });
    }
    try out.writeAll(");\n");
}
