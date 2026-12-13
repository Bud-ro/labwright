const std = @import("std");
const c = @import("c");

const SchemaValue = extern struct { type: [*:0]const u8, name: [*:0]const u8, doc: [*:0]const u8, value: u32, is_flag: u8, size: u8, is_signed: u8, reserved: u8 };

extern const lw_schema_enum_values: SchemaValue;
extern const lw_schema_enum_value_count: u32;

const header_prefix = "LW_";
const type_prefix = "lw_";
const struct_prefix = "struct_";
const sentinel = "lw_sentinel";
const no_table = std.math.maxInt(u16);
const bits_per_byte = 8;

const Value = struct { name: []const u8, doc: []const u8, value: u32 };

const Enum = struct {
    c_name: []const u8,
    values: []const Value,
    is_flag: bool,
    size: u8,
    is_signed: bool,
    held: bool = false,
    open: bool = false,
};

const Gen = struct {
    arena: std.mem.Allocator,
    out: *std.Io.Writer,
    enums: []Enum,
    tables: []const *const c.lw_table_info,

    fn enumNamed(g: *const Gen, name: []const u8) ?*Enum {
        for (g.enums) |*e| if (std.mem.eql(u8, e.c_name, name)) return e;
        return null;
    }

    fn tableName(g: *const Gen, t: u16) []const u8 {
        return std.mem.span(g.tables[t].table);
    }

    fn rowName(g: *const Gen, t: u16) ![]const u8 {
        const c_name = std.mem.span(g.tables[t].name);
        for (g.tables[0..t]) |before| {
            if (std.mem.eql(u8, std.mem.span(before.name), c_name)) return pascal(g.arena, g.tableName(t));
        }
        return typeName(g.arena, c_name);
    }
};

fn pascal(arena: std.mem.Allocator, snake: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var upper = true;
    for (snake) |ch| {
        if (ch == '_') {
            upper = true;
            continue;
        }
        try out.append(arena, if (upper) std.ascii.toUpper(ch) else ch);
        upper = false;
    }
    return out.items;
}

fn typeName(arena: std.mem.Allocator, c_name: []const u8) ![]const u8 {
    return pascal(arena, c_name[type_prefix.len..]);
}

fn refName(arena: std.mem.Allocator, table: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena, "{s}Row", .{try pascal(arena, table)});
}

fn commonPrefix(e: Enum) []const u8 {
    if (e.values.len > 1) {
        var n = e.values[0].name.len;
        for (e.values[1..]) |v| n = @min(n, std.mem.indexOfDiff(u8, e.values[0].name, v.name) orelse n);
        while (n > 0 and e.values[0].name[n - 1] != '_') n -= 1;
        return e.values[0].name[0..n];
    }
    const name = e.values[0].name;
    var n: usize = 0;
    while (n < name.len and n < e.c_name.len and std.ascii.toUpper(e.c_name[n]) == name[n]) n += 1;
    while (n > 0 and name[n - 1] != '_') n -= 1;
    return name[0..n];
}

fn tagName(arena: std.mem.Allocator, prefix: []const u8, name: []const u8) ![]const u8 {
    return std.ascii.allocLowerString(arena, name[prefix.len..]);
}

fn tagNames(arena: std.mem.Allocator, e: Enum) ![]const []const u8 {
    const prefix = commonPrefix(e);
    const own = try std.fmt.allocPrint(arena, "{s}_", .{e.c_name[type_prefix.len..]});
    const tags = try arena.alloc([]const u8, e.values.len);
    for (tags, e.values) |*t, v| t.* = try tagName(arena, prefix, v.name);
    const stripped = try arena.alloc([]const u8, tags.len);
    for (stripped, tags) |*s, t| s.* = if (std.mem.startsWith(u8, t, own) and t.len > own.len and !std.ascii.isDigit(t[own.len])) t[own.len..] else t;
    for (stripped, 0..) |s, i| for (stripped[0..i]) |before| if (std.mem.eql(u8, s, before)) return tags;
    return stripped;
}

fn backing(e: Enum) u16 {
    return @as(u16, e.size) * bits_per_byte;
}

fn writeDoc(out: *std.Io.Writer, indent: []const u8, doc: []const u8) !void {
    if (doc.len == 0) return;
    try out.print("{s}/// {s}\n", .{ indent, doc });
}

fn writeEnum(g: *Gen, e: Enum) !void {
    const names = try tagNames(g.arena, e);
    const name = try typeName(g.arena, e.c_name);
    const int = if (e.is_signed) "i" else "u";
    if (e.is_flag) {
        try g.out.print("pub const {s} = packed struct({s}{d}) {{\n", .{ name, int, backing(e) });
        var at: u16 = 0;
        const Named = struct { v: Value, tag: []const u8 };
        const sorted = try g.arena.alloc(Named, e.values.len);
        for (sorted, e.values, names) |*s, v, t| s.* = .{ .v = v, .tag = t };
        std.mem.sort(Named, sorted, {}, struct {
            fn lt(_: void, a: Named, b: Named) bool {
                return a.v.value < b.v.value;
            }
        }.lt);
        for (sorted) |named| {
            const v = named.v;
            const low: u16 = @ctz(v.value);
            const width: u16 = @popCount(v.value);
            if (low < at) return error.OverlappingBits;
            if (low > at) try g.out.print("    _{d}: u{d} = 0,\n", .{ at, low - at });
            try writeDoc(g.out, "    ", v.doc);
            const tag = named.tag;
            if (width == 1) try g.out.print("    {f}: bool = false,\n", .{std.zig.fmtIdP(tag)}) else try g.out.print("    {f}: u{d} = 0,\n", .{ std.zig.fmtIdP(tag), width });
            at = low + width;
        }
        if (at < backing(e)) try g.out.print("    _{d}: u{d} = 0,\n", .{ at, backing(e) - at });
        try g.out.print("}};\n\n", .{});
        return;
    }
    try g.out.print("pub const {s} = enum({s}{d}) {{\n", .{ name, int, backing(e) });
    for (e.values, names) |v, tag| {
        try writeDoc(g.out, "    ", v.doc);
        if (e.is_signed) {
            try g.out.print("    {f} = {d},\n", .{ std.zig.fmtIdP(tag), @as(i32, @bitCast(v.value)) });
        } else try g.out.print("    {f} = {d},\n", .{ std.zig.fmtIdP(tag), v.value });
    }
    if (!e.held or e.open) try g.out.print("    _,\n", .{});
    try g.out.print("}};\n\n", .{});
}

const Kind = enum { plain, ref, run, coded, wide, boolean, table, text, bytes, catalogue };

fn kindOf(g: *const Gen, info: *const c.lw_table_info, f: c.lw_field) Kind {
    const catalogue = info.layer == c.LW_CATALOGUE;
    switch (f.type) {
        c.LW_SPAN, c.LW_UNDECODED, c.LW_CLASSED => return if (catalogue) .catalogue else .bytes,
        c.LW_TEXT => return if (catalogue) .catalogue else if (f.refers == no_table) .bytes else .text,
        c.LW_ROWS => return .run,
        else => {},
    }
    if (f.type == c.LW_BOOL) return .boolean;
    if (f.selector != null) return .plain;
    if (f.type == c.LW_ROW and f.refers != no_table) return .ref;
    if ((f.type == c.LW_TABLE or f.type == c.LW_TABLE_ID) and f.flags & c.LW_FIELD_NULLABLE == 0) return .table;
    if (f.values) |v| if (g.enumNamed(std.mem.span(v))) |e| {
        if (e.size == f.size) return .coded;
        if (e.size < f.size and !e.is_flag) return .wide;
    };
    return .plain;
}

fn plainType(f: c.lw_field) []const u8 {
    return switch (f.type) {
        c.LW_U8 => "u8",
        c.LW_U16, c.LW_TABLE, c.LW_TABLE_ID => "u16",
        c.LW_U64 => "u64",
        c.LW_I16 => "i16",
        c.LW_I32 => "i32",
        c.LW_I64 => "i64",
        c.LW_F32 => "f32",
        c.LW_F64 => "f64",
        else => switch (f.size) {
            1 => "u8",
            2 => "u16",
            8 => "u64",
            else => "u32",
        },
    };
}

fn writeRow(g: *Gen, t: u16) !void {
    const info = g.tables[t];
    const c_name = std.mem.span(info.name);
    try g.out.print("pub const {s} = extern struct {{\n", .{try g.rowName(t)});
    var at: usize = 0;
    for (info.fields[0..info.field_count]) |f| {
        if (f.offset != at) return error.Padding;
        at += f.size;
        try writeDoc(g.out, "    ", std.mem.span(f.doc));
        const name = std.zig.fmtIdP(std.mem.span(f.name));
        switch (kindOf(g, info, f)) {
            .plain => try g.out.print("    {f}: {s},\n", .{ name, plainType(f) }),
            .ref => try g.out.print("    {f}: {s},\n", .{ name, try refName(g.arena, g.tableName(f.refers)) }),
            .run => try g.out.print("    {f}: refs.Run(Table.{f}, {s}),\n", .{ name, std.zig.fmtIdP(g.tableName(f.refers)), try g.rowName(f.refers) }),
            .coded => try g.out.print("    {f}: {s},\n", .{ name, try typeName(g.arena, std.mem.span(f.values.?)) }),
            .wide => try g.out.print("    {f}: refs.Wide({s}, {s}),\n", .{ name, plainType(f), try typeName(g.arena, std.mem.span(f.values.?)) }),
            .boolean => try g.out.print("    {f}: refs.Flag({s}),\n", .{ name, plainType(f) }),
            .table => try g.out.print("    {f}: Table,\n", .{name}),
            .text => try g.out.print("    {f}: refs.TextSpan,\n", .{name}),
            .bytes => try g.out.print("    {f}: refs.BytesSpan,\n", .{name}),
            .catalogue => try g.out.print("    {f}: refs.CatalogueSpan,\n", .{name}),
        }
    }
    if (at != info.row_size) return error.Padding;
    var sorted: std.ArrayList(u8) = .empty;
    var count: usize = 0;
    for (info.fields[0..info.field_count]) |f| {
        if (f.flags & c.LW_FIELD_SORTED == 0) continue;
        try sorted.print(g.arena, "{s}\"{s}\"", .{ if (count == 0) "" else ", ", std.mem.span(f.name) });
        count += 1;
    }
    const pad = if (count > 1) " " else "";
    try g.out.print("\n    pub const header_name = \"{s}\";\n    pub const sorted = [_][]const u8{{{s}{s}{s}}};\n", .{ c_name, pad, sorted.items, pad });
    for (info.fields[0..info.field_count]) |f| try writeCases(g, t, f);
    try writeKey(g, t);
    for (info.fields[0..info.field_count]) |f| try writeCodedKey(g, t, f);
    try g.out.print("}};\n\n", .{});
}

fn keyType(g: *Gen, info: *const c.lw_table_info, f: c.lw_field) ![]const u8 {
    switch (kindOf(g, info, f)) {
        .ref => return refName(g.arena, g.tableName(f.refers)),
        .text => return "refs.TextSpan",
        .bytes => return "refs.BytesSpan",
        .catalogue => return "refs.CatalogueSpan",
        else => {},
    }
    if (f.values) |v| if (g.enumNamed(std.mem.span(v))) |e| if (!e.is_flag) return typeName(g.arena, e.c_name);
    return plainType(f);
}

fn keyParts(info: *const c.lw_table_info, out: *[4]c.lw_field) []c.lw_field {
    var n: usize = 0;
    for (1..out.len + 1) |part| for (info.fields[0..info.field_count]) |f| if (f.is_key == part) {
        out[n] = f;
        n += 1;
    };
    return out[0..n];
}

fn writeKey(g: *Gen, t: u16) !void {
    var buf: [4]c.lw_field = undefined;
    const parts = keyParts(g.tables[t], &buf);
    if (parts.len == 0) return;
    try g.out.print("\n    /// The parts of the key `lw_find` matches, part 1 first.\n    pub const Key = struct {{\n", .{});
    for (parts) |f| try g.out.print("        {f}: {s},\n", .{ std.zig.fmtIdP(std.mem.span(f.name)), try keyType(g, g.tables[t], f) });
    try g.out.print("\n        /// The key as `lw_find` takes it: part 1 in the lowest bits.\n        pub fn packed64(k: Key) u64 {{\n            var v: u64 = 0;\n", .{});
    var shift: u32 = 0;
    for (parts) |f| {
        const part = try std.fmt.allocPrint(g.arena, "k.{f}", .{std.zig.fmtIdP(std.mem.span(f.name))});
        const bits = @as(u32, f.size) * bits_per_byte;
        const typed = try keyType(g, g.tables[t], f);
        const raw = if (std.mem.startsWith(u8, typed, "refs.")) try std.fmt.allocPrint(g.arena, "(@as(u64, {s}.at) << 32 | {s}.len)", .{ part, part }) else if (!std.mem.eql(u8, typed, plainType(f))) try std.fmt.allocPrint(g.arena, "@as(u{d}, @backingInt({s}))", .{ bits, part }) else try std.fmt.allocPrint(g.arena, "@as(u{d}, @bitCast({s}))", .{ bits, part });
        if (shift < 64) try g.out.print("            v |= @as(u64, {s}) << {d};\n", .{ raw, shift });
        shift += bits;
    }
    try g.out.print("            return v;\n        }}\n    }};\n", .{});
}

fn writeCodedKey(g: *Gen, t: u16, f: c.lw_field) !void {
    const info = g.tables[t];
    if (f.type != c.LW_CODE or f.refers == no_table or f.case_count != 0) return;
    const selector = std.mem.span(f.selector orelse return);
    var buf: [4]c.lw_field = undefined;
    const parts = keyParts(g.tables[f.refers], &buf);
    if (parts.len != 2) return;
    const sel = for (info.fields[0..info.field_count]) |s| {
        if (std.mem.eql(u8, std.mem.span(s.name), selector)) break s;
    } else return error.NoSelector;
    const table = try pascal(g.arena, g.tableName(f.refers));
    const second = if (kindOf(g, info, sel) == .coded) try std.fmt.allocPrint(g.arena, "r.{f}", .{std.zig.fmtIdP(selector)}) else try std.fmt.allocPrint(g.arena, "@fromBackingInt(r.{f})", .{std.zig.fmtIdP(selector)});
    try g.out.print("\n    /// The key of the row of {s} that `{s}` names, with `{s}`.\n    pub fn {c}{s}Key(r: @This()) {s}.Key {{\n        return .{{ .{f} = r.{f}, .{f} = {s} }};\n    }}\n", .{ g.tableName(f.refers), std.mem.span(f.name), selector, std.ascii.toLower(table[0]), table[1..], try g.rowName(f.refers), std.zig.fmtIdP(std.mem.span(parts[0].name)), std.zig.fmtIdP(std.mem.span(f.name)), std.zig.fmtIdP(std.mem.span(parts[1].name)), second });
}

const unselected = [_][]const u8{ "section.body", "deviation.row", "extent.row", "primitive_terminal.id" };

fn payload(g: *Gen, f: c.lw_field, case: c.lw_case) !struct { type: []const u8, read: []const u8 } {
    const name = std.mem.span(f.name);
    const pair = "std.mem.bytesToValue({s}, std.mem.asBytes(&r)[@offsetOf(@This(), \"{s}\")..][0..8])";
    return switch (case.type) {
        c.LW_ROW => .{ .type = try refName(g.arena, g.tableName(case.refers)), .read = try std.fmt.allocPrint(g.arena, "@fromBackingInt(r.{f})", .{std.zig.fmtIdP(name)}) },
        c.LW_ROWS => blk: {
            const run = try std.fmt.allocPrint(g.arena, "refs.Run(Table.{f}, {s})", .{ std.zig.fmtIdP(g.tableName(case.refers)), try g.rowName(case.refers) });
            break :blk .{ .type = run, .read = try std.fmt.allocPrint(g.arena, pair, .{ run, name }) };
        },
        c.LW_SPAN, c.LW_TEXT => blk: {
            const span = if (case.type == c.LW_TEXT) "refs.TextSpan" else "refs.BytesSpan";
            break :blk .{ .type = span, .read = try std.fmt.allocPrint(g.arena, pair, .{ span, name }) };
        },
        else => .{ .type = plainType(f), .read = try std.fmt.allocPrint(g.arena, "r.{f}", .{std.zig.fmtIdP(name)}) },
    };
}

fn writeCases(g: *Gen, t: u16, f: c.lw_field) !void {
    const info = g.tables[t];
    const selector = std.mem.span(f.selector orelse return);
    if (f.case_count == 0) return;
    const qualified = try std.fmt.allocPrint(g.arena, "{s}.{s}", .{ g.tableName(t), std.mem.span(f.name) });
    for (unselected) |u| if (std.mem.eql(u8, u, qualified)) return;
    const sel = for (info.fields[0..info.field_count]) |s| {
        if (std.mem.eql(u8, std.mem.span(s.name), selector)) break s;
    } else return error.NoSelector;
    const cases = f.cases[0..f.case_count];
    const e = if (sel.values) |v| g.enumNamed(std.mem.span(v)) else null;
    const name = std.mem.span(f.name);
    const upper = try pascal(g.arena, name);
    const lower = try std.fmt.allocPrint(g.arena, "{c}{s}", .{ std.ascii.toLower(upper[0]), upper[1..] });
    const exhaustive = if (e) |x| !x.is_flag and !x.open and x.held and kindOf(g, info, sel) == .coded and for (cases) |cs| {
        if (cs.mask != std.math.maxInt(u32)) break false;
    } else true else false;
    if (exhaustive) {
        const tags = try tagNames(g.arena, e.?.*);
        const enum_name = try typeName(g.arena, e.?.c_name);
        try g.out.print("\n    /// `{s}` read as the case of `{s}` that holds.\n    pub const {s}Case = union({s}) {{\n", .{ name, selector, upper, enum_name });
        for (e.?.values, tags) |v, tag| {
            const hit = for (cases) |cs| {
                if (cs.value == v.value) break cs;
            } else null;
            if (hit) |cs| try g.out.print("        {f}: {s},\n", .{ std.zig.fmtIdP(tag), (try payload(g, f, cs)).type }) else try g.out.print("        {f},\n", .{std.zig.fmtIdP(tag)});
        }
        try g.out.print("    }};\n\n    pub fn {s}Case(r: @This()) {s}Case {{\n        return switch (r.{f}) {{\n", .{ lower, upper, std.zig.fmtIdP(selector) });
        for (e.?.values, tags) |v, tag| {
            const hit = for (cases) |cs| {
                if (cs.value == v.value) break cs;
            } else null;
            if (hit) |cs| try g.out.print("            .{f} => .{{ .{f} = {s} }},\n", .{ std.zig.fmtIdP(tag), std.zig.fmtIdP(tag), (try payload(g, f, cs)).read }) else try g.out.print("            .{f} => .{f},\n", .{ std.zig.fmtIdP(tag), std.zig.fmtIdP(tag) });
        }
        try g.out.print("        }};\n    }}\n", .{});
        return;
    }
    const raw = switch (kindOf(g, info, sel)) {
        .coded => if (e.?.is_flag) try std.fmt.allocPrint(g.arena, "@as(u{d}, @bitCast(r.{f}))", .{ @as(u32, sel.size) * bits_per_byte, std.zig.fmtIdP(selector) }) else try std.fmt.allocPrint(g.arena, "@backingInt(r.{f})", .{std.zig.fmtIdP(selector)}),
        .boolean => try std.fmt.allocPrint(g.arena, "@intFromBool(r.{f}.set)", .{std.zig.fmtIdP(selector)}),
        else => try std.fmt.allocPrint(g.arena, "r.{f}", .{std.zig.fmtIdP(selector)}),
    };
    const tags = if (e) |x| try tagNames(g.arena, x.*) else &.{};
    for (cases, 0..) |cs, i| {
        const p = try payload(g, f, cs);
        const tag = for (if (e) |x| x.values else &.{}, tags) |v, tg| {
            if (v.value == cs.value) break try pascal(g.arena, tg);
        } else try std.fmt.allocPrint(g.arena, "{d}", .{i});
        try g.out.print("\n    /// `{s}` when `{s}` masked by 0x{x} is 0x{x}; else null.\n    pub fn {s}If{s}(r: @This()) ?{s} {{\n        return if ({s} & 0x{x} == 0x{x}) {s} else null;\n    }}\n", .{ name, selector, cs.mask, cs.value, lower, tag, p.type, raw, cs.mask, cs.value, p.read });
    }
}

fn writePlainType(out: *std.Io.Writer, comptime T: type) !void {
    switch (@typeInfo(T)) {
        .int => |i| try out.print("{c}{d}", .{ @as(u8, if (i.signedness == .signed) 'i' else 'u'), i.bits }),
        .float => |f| try out.print("f{d}", .{f.bits}),
        .array => |a| {
            try out.print("[{d}]", .{a.len});
            try writePlainType(out, a.child);
        },
        .@"struct" => if (T == c.lw_span) try out.print("Span", .{}) else return error.UnknownField,
        else => return error.UnknownField,
    }
}

fn plainDefault(info: *const c.lw_table_info, comptime T: type, name: []const u8) []const u8 {
    switch (@typeInfo(T)) {
        .array => return "@splat(0)",
        .@"struct" => return ".empty",
        else => {},
    }
    if (std.mem.endsWith(u8, name, "_first") or std.mem.endsWith(u8, name, "_count")) return "0";
    for (info.fields[0..info.field_count]) |f| {
        if (!std.mem.eql(u8, std.mem.span(f.name), name)) continue;
        if ((f.type == c.LW_ROW and f.refers != no_table) or f.flags & c.LW_FIELD_NULLABLE != 0) return "std.math.maxInt(" ++ @typeName(T) ++ ")";
    }
    return "0";
}

fn writePlain(g: *Gen, info: *const c.lw_table_info) !void {
    const c_name = std.mem.span(info.name);
    @setEvalBranchQuota(1 << 20);
    inline for (@typeInfo(c).@"struct".decl_names) |d| {
        if (comptime !std.mem.startsWith(u8, d, struct_prefix ++ type_prefix)) continue;
        const H = @field(c, d);
        if (comptime @typeInfo(H) != .@"struct") continue;
        if (std.mem.eql(u8, d[struct_prefix.len..], c_name)) {
            try g.out.print("    pub const {s} = extern struct {{\n", .{try typeName(g.arena, c_name)});
            const fields = @typeInfo(H).@"struct";
            inline for (fields.field_names, fields.field_types) |name, T| {
                try g.out.print("        {f}: ", .{std.zig.fmtIdP(name)});
                try writePlainType(g.out, T);
                try g.out.print(" = {s},\n", .{plainDefault(info, T, name)});
            }
            try g.out.print("    }};\n\n", .{});
            return;
        }
    }
    return error.NoHeaderStruct;
}

fn writePlainRows(g: *Gen) !void {
    try g.out.print("pub const plain = struct {{\n    pub const Span = extern struct {{\n        at: u32 = 0,\n        len: u32 = 0,\n\n        pub const empty: Span = .{{}};\n    }};\n\n", .{});
    for (g.tables, 0..) |info, i| {
        const seen = for (g.tables[0..i]) |before| {
            if (std.mem.eql(u8, std.mem.span(before.name), std.mem.span(info.name))) break true;
        } else false;
        if (!seen) try writePlain(g, info);
    }
    try g.out.print("    pub fn Row(comptime t: Table) type {{\n        return switch (t) {{\n", .{});
    for (g.tables) |info| try g.out.print("            .{f} => plain.{s},\n", .{ std.zig.fmtIdP(std.mem.span(info.table)), try typeName(g.arena, std.mem.span(info.name)) });
    try g.out.print("        }};\n    }}\n}};\n\n", .{});
}

fn readEnums(arena: std.mem.Allocator) ![]Enum {
    const first: [*]const SchemaValue = @ptrCast(&lw_schema_enum_values);
    const all = first[0..lw_schema_enum_value_count];
    var enums: std.ArrayList(Enum) = .empty;
    var i: usize = 0;
    while (i < all.len) {
        const t = std.mem.span(all[i].type);
        var j = i;
        var values: std.ArrayList(Value) = .empty;
        while (j < all.len and std.mem.eql(u8, std.mem.span(all[j].type), t)) : (j += 1) {
            try values.append(arena, .{ .name = std.mem.span(all[j].name), .doc = std.mem.span(all[j].doc), .value = all[j].value });
        }
        if (!std.mem.eql(u8, t, sentinel)) try enums.append(arena, .{ .c_name = t, .values = values.items, .is_flag = all[i].is_flag != 0, .size = all[i].size, .is_signed = all[i].is_signed != 0 });
        i = j;
    }
    return enums.items;
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    var buffer: [1 << 16]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buffer);
    var text: std.Io.Writer.Allocating = .init(arena);
    const args = try init.minimal.args.toSlice(arena);
    const out = if (args.len > 1) &text.writer else &stdout.interface;

    const count = c.lw_table_count();
    const tables = try arena.alloc(*const c.lw_table_info, count);
    for (tables, 0..) |*t, i| t.* = c.lw_describe(@intCast(i)).?;
    var g: Gen = .{ .arena = arena, .out = out, .enums = try readEnums(arena), .tables = tables };

    for (tables) |info| for (info.fields[0..info.field_count]) |f| {
        switch (kindOf(&g, info, f)) {
            .coded, .wide => {},
            else => continue,
        }
        const e = g.enumNamed(std.mem.span(f.values.?)).?;
        e.held = true;
        if (f.flags & c.LW_FIELD_OPEN != 0) e.open = true;
    };

    var stored: usize = 0;
    while (stored < count and tables[stored].layer == c.LW_STORED) stored += 1;

    try out.print("const refs = @import(\"refs\");\n\n", .{});
    try out.print("pub const Table = enum(u16) {{\n", .{});
    for (tables) |info| {
        try writeDoc(out, "    ", std.mem.span(info.doc));
        try out.print("    {f},\n", .{std.zig.fmtIdP(std.mem.span(info.table))});
    }
    try out.print(
        \\
        \\    pub const count = {d};
        \\    pub const stored_count = {d};
        \\
        \\    pub fn of(raw: u16) ?Table {{
        \\        return if (raw < count) @fromBackingInt(raw) else null;
        \\    }}
        \\
        \\    pub fn id(t: Table) u16 {{
        \\        return @backingInt(t);
        \\    }}
        \\
        \\    pub fn isStored(t: Table) bool {{
        \\        return @backingInt(t) < stored_count;
        \\    }}
        \\}};
        \\
        \\
    , .{ count, stored });

    for (tables, 0..) |info, i| {
        try out.print("pub const {s} = refs.Ref(Table.{f}, {s});\n", .{ try refName(arena, std.mem.span(info.table)), std.zig.fmtIdP(std.mem.span(info.table)), try g.rowName(@intCast(i)) });
    }
    try out.print("\n", .{});

    for (g.enums) |e| try writeEnum(&g, e);

    for (0..tables.len) |i| try writeRow(&g, @intCast(i));

    try out.print("pub fn Row(comptime t: Table) type {{\n    return switch (t) {{\n", .{});
    for (tables, 0..) |info, i| try out.print("        .{f} => {s},\n", .{ std.zig.fmtIdP(std.mem.span(info.table)), try g.rowName(@intCast(i)) });
    try out.print("    }};\n}}\n\n", .{});

    try writePlainRows(&g);

    try out.print("pub fn Ref(comptime t: Table) type {{\n    return switch (t) {{\n", .{});
    for (tables) |info| try out.print("        .{f} => {s},\n", .{ std.zig.fmtIdP(std.mem.span(info.table)), try refName(arena, std.mem.span(info.table)) });
    try out.print("    }};\n}}\n\n", .{});

    try out.print("pub fn Enum(comptime c_name: []const u8) type {{\n", .{});
    for (g.enums) |e| try out.print("    if (comptime std.mem.eql(u8, c_name, \"{s}\")) return {s};\n", .{ e.c_name, try typeName(arena, e.c_name) });
    try out.print("    @compileError(c_name ++ \" is not an enumeration of the header\");\n}}\n\nconst std = @import(\"std\");\n", .{});
    try out.flush();
    if (args.len > 1) {
        const checked_in = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], arena, .limited(1 << 24));
        if (!std.mem.eql(u8, checked_in, text.written())) {
            std.debug.print("{s} is not what tool/gen_types.zig generates: run zig build gen\n", .{args[1]});
            return error.Stale;
        }
    }
}
