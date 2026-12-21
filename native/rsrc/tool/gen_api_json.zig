const std = @import("std");
const lw = @import("labwright_rsrc");
const api = lw.api;
const gen = @import("gen_api.zig");
const table = api.table;
const Table = api.Table;
const h = gen.helpers;

const Json = std.json.Stringify;

const Ctx = struct {
    g: *gen.Generator,
    j: *Json,

    fn field(c: Ctx, key: []const u8, v: anytype) !void {
        try c.j.objectField(key);
        try c.j.write(v);
    }

    fn doc(c: Ctx, key: []const u8) !void {
        try c.docText(c.g.doc(key));
    }

    fn docText(c: Ctx, raw: []const u8) !void {
        try c.j.objectField("doc");
        const text = try h.softTextOf(c.g.arena, raw);
        const cut = summaryEnd(text);
        try c.j.beginObject();
        try c.field("summary", text[0..cut]);
        try c.field("body", std.mem.trimStart(u8, text[cut..], " \n"));
        try c.j.endObject();
    }
};

fn summaryEnd(text: []const u8) usize {
    var i: usize = 0;
    while (i + 1 < text.len) : (i += 1) {
        if (text[i] == '\n' and text[i + 1] == '\n') return i;
        if (text[i] == '.' and (text[i + 1] == ' ' or text[i + 1] == '\n')) {
            const next = std.mem.trimStart(u8, text[i + 1 ..], " \n");
            if (next.len != 0 and (std.ascii.isUpper(next[0]) or next[0] == '-' or std.ascii.isDigit(next[0]))) return i + 1;
        }
    }
    return text.len;
}

fn bitsOf(comptime T: type) u16 {
    return @typeInfo(h.intOfType(T)).int.bits;
}

fn writeType(c: Ctx, comptime T: type) !void {
    const j = c.j;
    try j.beginObject();
    if (T == Table or T == h.open_table) {
        try c.field("kind", "table");
    } else if (T == void) {
        try c.field("kind", "void");
    } else if (T == f64 or T == f32) {
        try c.field("kind", "float");
        try c.field("bits", @bitSizeOf(T));
    } else if (T == table.Fourcc) {
        try c.field("kind", "fourcc");
    } else if (T == table.FloatBits) {
        try c.field("kind", "float_bits");
    } else if (T == table.VersionWord) {
        try c.field("kind", "version_word");
    } else if (T == table.TypeIndex) {
        try c.field("kind", "type_index");
    } else if (T == table.TopPosition) {
        try c.field("kind", "top_position");
    } else if (T == table.AnyRow) {
        try c.field("kind", "any_row");
    } else if (comptime h.isBoolType(T)) {
        try c.field("kind", "bool");
        try c.field("bits", @bitSizeOf(T));
    } else if (comptime h.isNullableType(T)) {
        try c.field("kind", "nullable");
        try c.field("bits", bitsOf(T));
    } else if (comptime h.isReservedType(T)) {
        try c.field("kind", "reserved");
        try c.field("bits", bitsOf(T));
    } else if (comptime h.isKeyType(T)) {
        try c.field("kind", "key");
        try c.field("table", @tagName(@as(Table, T.table)));
        try c.field("bits", bitsOf(T));
        try c.field("fourcc", T.fourcc);
    } else if (comptime h.isRefType(T)) {
        try c.field("kind", "row");
        try c.field("table", @tagName(@as(Table, T.table)));
        try c.field("optional", T.nullable);
    } else if (comptime h.isRunType(T)) {
        try c.field("kind", "run");
        try c.field("table", @tagName(@as(Table, T.table)));
    } else if (comptime h.isSpanType(T)) {
        try c.field("kind", "span");
        try c.field("span", @tagName(T.span_kind));
        try c.field("pool", @tagName(T.span_pool));
    } else if (comptime h.isArrayType(T)) {
        try c.field("kind", "array");
        try j.objectField("element");
        try writeType(c, T.c_array);
        try c.field("names", @typeInfo(T).@"struct".field_names);
    } else if (comptime @typeInfo(T) == .int) {
        try c.field("kind", "int");
        try c.field("bits", @typeInfo(T).int.bits);
        try c.field("signed", @typeInfo(T).int.signedness == .signed);
    } else if (comptime @typeInfo(T) == .pointer or @typeInfo(T) == .optional) {
        const nullable = @typeInfo(T) == .optional;
        const P = if (nullable) @typeInfo(T).optional.child else T;
        const p = @typeInfo(P).pointer;
        try c.field("kind", "pointer");
        try c.field("nullable", nullable);
        try c.field("const", p.attrs.@"const");
        try c.field("many", p.size == .many);
        try j.objectField("to");
        if (p.child == anyopaque) {
            try j.beginObject();
            try c.field("kind", "rows");
            try j.endObject();
        } else try writeType(c, p.child);
    } else if (comptime h.apiNameOf(T)) |n| {
        const kind = comptime h.kind(n);
        try c.field("kind", switch (kind) {
            .@"enum" => "enum",
            .flags => "flags",
            .@"struct" => "struct",
            .handle => "handle",
            else => @compileError("no type kind for " ++ n),
        });
        try c.field("name", n);
    } else @compileError("gen_api_json has no type for " ++ @typeName(T));
    if (comptime !h.isRunType(T) and !h.isArrayType(T)) try c.field("c_type", try h.cTypeOf(c.g.arena, T));
    try j.endObject();
}

fn indexCount(comptime F: type) usize {
    return if (comptime h.isArrayType(F)) @typeInfo(F).@"struct".field_names.len else 1;
}

fn contains(list: []const [:0]const u8, name: []const u8) bool {
    for (list) |x| if (std.mem.eql(u8, x, name)) return true;
    return false;
}

fn writeFields(c: Ctx, comptime owner: []const u8, comptime S: type, comptime meta: ?table.TableMeta(Table)) !void {
    const j = c.j;
    const info = @typeInfo(S).@"struct";
    try j.objectField("fields");
    try j.beginArray();
    comptime var index: usize = 0;
    inline for (info.field_names, info.field_types) |f, F| {
        try j.beginObject();
        try c.field("name", f);
        try c.field("offset", @offsetOf(S, f));
        try c.field("size", @sizeOf(F));
        try j.objectField("type");
        try writeType(c, F);
        try c.doc(owner ++ "." ++ f);
        if (meta) |m| {
            try c.field("index", index);
            if (comptime h.isArrayType(F)) {
                var ix: [indexCount(F)]usize = undefined;
                for (&ix, 0..) |*x, k| x.* = index + k;
                try c.field("indices", ix);
            }
            var part: usize = 0;
            for (m.key, 1..) |k, p| if (std.mem.eql(u8, k, f)) {
                part = p;
            };
            try c.field("key_part", part);
            try c.field("sorted", contains(m.sorted, f));
            try c.field("role_unknown", contains(m.role_unknown, f));
            inline for (m.select) |sel| {
                if (comptime std.mem.eql(u8, sel.field, f)) try writeSelector(c, S, F, sel);
            }
        }
        index += comptime indexCount(F);
        try j.endObject();
    }
    try j.endArray();
}

fn writeMeaning(c: Ctx, is: table.Meaning(Table)) !void {
    try c.j.beginObject();
    try c.field("kind", if (is == .code_in) "code" else @tagName(is));
    switch (is) {
        .row, .rows, .code => |t| try c.field("table", @tagName(t)),
        .code_in => |k| {
            try c.field("table", @tagName(k.table));
            try c.field("next_part", k.next);
        },
        else => {},
    }
    try c.j.endObject();
}

fn whenName(comptime S: type, comptime by: []const u8, value: u32) ?[]const u8 {
    const B = @FieldType(S, by);
    if (B == Table) return if (Table.of(@intCast(value))) |t| @tagName(t) else null;
    if (comptime h.isBoolType(B)) return if (value == 1) "true" else "false";
    switch (@typeInfo(B)) {
        .@"enum" => |e| inline for (e.field_names, e.field_values) |n, v| if (v == value) return n,
        .@"struct" => |s| inline for (s.field_names, s.field_types) |n, T| if (T == bool and (@as(u64, 1) << @bitOffsetOf(B, n)) == value) return n,
        else => {},
    }
    return null;
}

fn writeSelector(c: Ctx, comptime S: type, comptime F: type, comptime sel: table.Selection(Table)) !void {
    const j = c.j;
    try j.objectField("selector");
    try j.beginObject();
    try c.field("field", sel.by);
    try j.objectField("cases");
    try j.beginArray();
    inline for (sel.cases) |cs| {
        try j.beginObject();
        try c.field("value", cs.value);
        try c.field("mask", cs.mask);
        try c.field("when", whenName(S, sel.by, cs.value));
        try j.objectField("also");
        if (cs.also) |a| {
            try j.beginObject();
            try c.field("field", a.field);
            try c.field("value", a.value);
            try c.field("mask", a.mask);
            try c.field("when", whenName(S, a.field, a.value));
            try j.endObject();
        } else try j.write(null);
        try j.objectField("is");
        try writeMeaning(c, cs.is);
        try j.endObject();
    }
    try j.endArray();
    _ = F;
    try c.field("otherwise", @tagName(sel.otherwise));
    try j.endObject();
}

fn writeEnum(c: Ctx, comptime name: []const u8) !void {
    const T = h.declaredOf(name);
    const j = c.j;
    const info = @typeInfo(T).@"enum";
    try j.beginObject();
    try c.field("name", name);
    try c.field("c_name", try h.cNameOf(c.g.arena, name));
    try c.doc(name);
    try j.objectField("backing");
    try writeType(c, info.tag_type);
    try c.field("open", info.mode == .nonexhaustive);
    const prefix = try h.enumPrefixOf(c.g.arena, name);
    try c.field("c_prefix", prefix);
    try j.objectField("values");
    try j.beginArray();
    inline for (info.field_names, info.field_values) |f, v| {
        try j.beginObject();
        try c.field("name", f);
        try c.field("c_name", try std.fmt.allocPrint(c.g.arena, "{s}{s}", .{ prefix, try h.upperOf(c.g.arena, f) }));
        try c.field("value", v);
        if (T == Table) {
            try c.docText(c.g.doc(table.tableMeta(api, @field(Table, f)).decl));
        } else try c.doc(name ++ "." ++ f);
        try c.field("observed", !h.notObservedIn(T, f));
        try c.field("role_unknown", h.roleUnknownIn(T, f));
        if (T == api.Rule) {
            const t = @field(api.Rule.tables, f);
            try c.field("table", if (t) |x| @tagName(x) else null);
        }
        try j.endObject();
    }
    try j.endArray();
    try j.endObject();
}

fn writeFlags(c: Ctx, comptime name: []const u8) !void {
    const T = h.declaredOf(name);
    const j = c.j;
    const info = @typeInfo(T).@"struct";
    try j.beginObject();
    try c.field("name", name);
    try c.field("c_name", try h.cNameOf(c.g.arena, name));
    try c.doc(name);
    try j.objectField("backing");
    try writeType(c, info.backing_integer.?);
    const prefix = try h.flagPrefixOf(c.g.arena, name);
    try c.field("c_prefix", prefix);
    try j.objectField("bits");
    try j.beginArray();
    inline for (info.field_names, info.field_types) |f, F| {
        if (F == bool) try writeBit(c, name, T, prefix, f, @bitOffsetOf(T, f), null);
    }
    inline for (info.decl_names) |d| {
        if (@TypeOf(@field(T, d)) == std.meta.FieldEnum(T)) {
            const target = @tagName(@field(T, d));
            try writeBit(c, name, T, prefix, d, @bitOffsetOf(T, target), target);
        }
    }
    try j.endArray();
    try j.endObject();
}

fn writeBit(c: Ctx, comptime name: []const u8, comptime T: type, prefix: []const u8, comptime f: []const u8, bit: u16, alias: ?[]const u8) !void {
    const j = c.j;
    try j.beginObject();
    try c.field("name", f);
    try c.field("c_name", try std.fmt.allocPrint(c.g.arena, "{s}{s}", .{ prefix, try h.upperOf(c.g.arena, f) }));
    try c.field("bit", bit);
    try c.field("mask", @as(u64, 1) << @intCast(bit));
    try c.doc(name ++ "." ++ f);
    try c.field("observed", !h.notObservedIn(T, f));
    try c.field("role_unknown", h.roleUnknownIn(T, f));
    try c.field("alias_of", alias);
    try j.endObject();
}

fn writeStruct(c: Ctx, comptime name: []const u8) !void {
    const S = h.declaredOf(name);
    try c.j.beginObject();
    try c.field("name", name);
    try c.field("c_name", try h.cNameOf(c.g.arena, name));
    try c.doc(name);
    try c.field("size", @sizeOf(S));
    try c.field("align", @alignOf(S));
    try writeFields(c, name, S, null);
    try c.j.endObject();
}

fn writeTable(c: Ctx, comptime t: Table) !void {
    const m = comptime table.tableMeta(api, t);
    const j = c.j;
    const row_name = comptime h.apiNameOf(m.row).?;
    try j.beginObject();
    try c.field("name", @tagName(t));
    try c.field("id", @backingInt(t));
    try c.field("c_enum", try std.fmt.allocPrint(c.g.arena, "LW_T_{s}", .{try h.upperOf(c.g.arena, @tagName(t))}));
    try c.doc(m.decl);
    try c.field("layer", @tagName(m.layer));
    try c.field("row", row_name);
    try c.field("row_c_name", try h.cNameOf(c.g.arena, row_name));
    try c.field("row_size", @sizeOf(m.row));
    try c.field("shared", m.shared);
    try c.field("key", m.key);
    try c.field("sorted", m.sorted);
    try c.field("placed_fields", m.placed_fields);
    try c.field("types_in", @tagName(m.types_in));
    try j.objectField("key_packing");
    try j.beginArray();
    comptime var shift: u16 = 0;
    inline for (m.key) |k| {
        const F = @FieldType(m.row, k);
        const span = comptime h.isSpanType(F);
        const bits: u16 = if (span) 64 else @bitSizeOf(F);
        try j.beginObject();
        try c.field("field", k);
        try c.field("shift", shift);
        try c.field("bits", bits);
        try c.field("as", if (span) "span: offset in the high 32 bits, length in the low" else "integer");
        try j.endObject();
        shift += bits;
    }
    try j.endArray();
    try c.field("build_group", comptime groupOf(t));
    try writeFields(c, row_name, m.row, m);
    try j.endObject();
}

fn writeFunction(c: Ctx, comptime name: []const u8) !void {
    const v = @field(lw.c_functions, name);
    const info = @typeInfo(@TypeOf(@field(lw, name))).@"fn";
    const j = c.j;
    const names = c.g.docs.params.get(name) orelse return error.NoParameterNames;
    try j.beginObject();
    try c.field("name", name);
    try c.field("c_name", name);
    try c.doc(name);
    try j.objectField("returns");
    try writeType(c, info.return_type.?);
    try j.objectField("params");
    try j.beginArray();
    inline for (info.param_types, 0..) |P, i| {
        try j.beginObject();
        try c.field("name", names[i]);
        try j.objectField("type");
        try writeType(c, P.?);
        const role = v.roles[i];
        try c.field("role", switch (role) {
            .length_of => "length",
            .capacity_of => "capacity",
            else => @tagName(role),
        });
        switch (role) {
            .length_of, .capacity_of => |of| try c.field("of", names[of]),
            else => {},
        }
        try c.field("null_on_failure", comptime role == .out and handleOut(P.?));
        try j.endObject();
    }
    try j.endArray();
    try j.objectField("statuses");
    try j.beginArray();
    for (v.statuses) |s| try j.write(@tagName(s));
    try j.endArray();
    try j.endObject();
}

fn tableNameOf(comptime decl: []const u8) []const u8 {
    @setEvalBranchQuota(100_000);
    for (h.table_metas) |m| if (std.mem.eql(u8, m.decl, decl)) return @tagName(m.table);
    unreachable;
}

fn writeSimple(c: Ctx, comptime name: []const u8, comptime kind: []const u8) !void {
    const j = c.j;
    try j.beginObject();
    try c.field("name", name);
    if (comptime std.mem.eql(u8, kind, "heading")) {
        const d = c.g.doc(name);
        const nl = std.mem.indexOfScalar(u8, d, '\n') orelse d.len;
        try c.field("title", d[0..nl]);
        try c.field("body", try h.softTextOf(c.g.arena, std.mem.trimStart(u8, d[nl..], "\n")));
    } else {
        const c_name = if (comptime std.mem.eql(u8, kind, "constant")) try h.upperOf(c.g.arena, try h.cNameOf(c.g.arena, name)) else try h.cNameOf(c.g.arena, name);
        try c.field("c_name", c_name);
        try c.doc(name);
        if (comptime std.mem.eql(u8, kind, "constant")) {
            const v = h.declaredOf(name);
            try j.objectField("type");
            try writeType(c, @TypeOf(v));
            try c.field("value", v);
        } else if (comptime std.mem.eql(u8, kind, "scalar")) {
            try j.objectField("type");
            try writeType(c, h.declaredOf(name));
        }
    }
    try j.endObject();
}

fn groupOf(comptime t: Table) ?usize {
    for (table.buildGroups(api), 0..) |group, i| for (group) |x| if (x == t) return i;
    return null;
}

fn handleOut(comptime P: type) bool {
    const outer = @typeInfo(@typeInfo(P).optional.child).pointer.child;
    return @typeInfo(outer) == .optional and h.isHandleType(@typeInfo(@typeInfo(outer).optional.child).pointer.child);
}

/// Writes the description of the declarations `g` holds the docs of: one member per line at the
/// top and in each table, an object whose members hold no list of objects on one line.
pub fn write(g: *gen.Generator) !void {
    var raw: std.Io.Writer.Allocating = .init(g.arena);
    const out = g.out;
    g.out = &raw.writer;
    try writeMinified(g);
    g.out = out;
    const value = try std.json.parseFromSliceLeaky(std.json.Value, g.arena, raw.written(), .{});
    try layout(out, value, 0);
    try out.writeByte('\n');
}

fn holdsObjects(v: std.json.Value) bool {
    return switch (v) {
        .array => |a| for (a.items) |x| {
            if (x == .object or holdsObjects(x)) break true;
        } else false,
        .object => |o| for (o.values()) |x| {
            if (x == .array and holdsObjects(x)) break true;
        } else false,
        else => false,
    };
}

fn layout(out: *std.Io.Writer, v: std.json.Value, depth: usize) !void {
    if (!holdsObjects(v)) return std.json.Stringify.value(v, .{}, out);
    switch (v) {
        .array => |a| {
            try out.writeAll("[\n");
            for (a.items, 0..) |x, i| {
                try out.splatByteAll(' ', depth + 1);
                try layout(out, x, depth + 1);
                try out.writeAll(if (i + 1 == a.items.len) "\n" else ",\n");
            }
            try out.splatByteAll(' ', depth);
            try out.writeAll("]");
        },
        .object => |o| {
            try out.writeAll("{\n");
            for (o.keys(), o.values(), 0..) |k, x, i| {
                try out.splatByteAll(' ', depth + 1);
                try std.json.Stringify.value(k, .{}, out);
                try out.writeAll(": ");
                try layout(out, x, depth + 1);
                try out.writeAll(if (i + 1 == o.count()) "\n" else ",\n");
            }
            try out.splatByteAll(' ', depth);
            try out.writeAll("}");
        },
        else => unreachable,
    }
}

fn writeMinified(g: *gen.Generator) !void {
    var j: Json = .{ .writer = g.out, .options = .{} };
    const c: Ctx = .{ .g = g, .j = &j };
    const decls = h.all_decls;
    try j.beginObject();
    try c.field("format", "labwright_rsrc description");
    try c.field("version", h.format_version);
    try c.field("library", "labwright_rsrc");
    try c.field("c_header", h.c_header);
    try c.docText(g.docs.module);
    try j.objectField("order");
    try j.beginArray();
    inline for (decls) |name| {
        const kind = comptime h.kind(name);
        if (kind != .skip) {
            try j.beginObject();
            try c.field("kind", @tagName(kind));
            try c.field("name", if (kind == .table) (comptime tableNameOf(name)) else name);
            try j.endObject();
        }
    }
    try j.endArray();
    inline for (.{ "heading", "constant", "handle", "scalar", "enum", "flags", "struct" }, .{ "headings", "constants", "handles", "scalars", "enums", "flags", "structs" }) |kind_name, key| {
        try j.objectField(key);
        try j.beginArray();
        inline for (decls) |name| {
            if (comptime std.mem.eql(u8, @tagName(h.kind(name)), kind_name)) {
                if (comptime std.mem.eql(u8, kind_name, "enum")) try writeEnum(c, name) else if (comptime std.mem.eql(u8, kind_name, "flags")) try writeFlags(c, name) else if (comptime std.mem.eql(u8, kind_name, "struct")) try writeStruct(c, name) else try writeSimple(c, name, kind_name);
            }
        }
        try j.endArray();
    }
    try j.objectField("build_groups");
    try j.beginArray();
    for (comptime table.buildGroups(api)) |group| {
        try j.beginArray();
        for (group) |t| try j.write(@tagName(t));
        try j.endArray();
    }
    try j.endArray();
    try j.objectField("tables");
    try j.beginArray();
    inline for (@typeInfo(Table).@"enum".field_names) |t| try writeTable(c, @field(Table, t));
    try j.endArray();
    try j.objectField("functions");
    try j.beginArray();
    inline for (decls) |name| {
        if (comptime h.kind(name) == .function) try writeFunction(c, name);
    }
    try j.endArray();
    try j.endObject();
    try g.out.writeByte('\n');
}
