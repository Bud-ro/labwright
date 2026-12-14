const std = @import("std");

const Error = error{ OutOfMemory, Malformed };

const Comment = struct { text: []const u8, end: usize };

const Value = struct { name: []const u8, doc: []const u8 };

const Enum = struct { name: []const u8, doc: []const u8, values: []const Value };

const Field = struct { key: []const u8, doc: []const u8 };

const Struct = struct { name: []const u8, doc: []const u8, fields: []const Field };

const Table = struct { name: []const u8, row: []const u8, doc: []const u8 };

const table_enum = "lw_table";
const row_suffix = "_row";
const flags_lead = "Bits of ";
const flags_suffix = "_flags";
const header_prefix = "LW_";
const type_prefix = "lw_";
const first_suffix = "_first";
const count_suffix = "_count";
const sentinels = [_][]const u8{ "LW_NONE", "LW_NO_TABLE", "LW_NO_FIELD" };
const sentinel_type = "lw_sentinel";
const literal_width = 100;
const kinds = [_][]const u8{ "fourcc: ", "text: ", "undecoded: ", "classed: ", "float bits: " };
const catalog_key = "key of LW_T_";

fn withoutKind(doc: []const u8) []const u8 {
    for (kinds) |k| if (std.mem.startsWith(u8, doc, k)) return doc[k.len..];
    if (std.mem.startsWith(u8, doc, catalog_key)) {
        if (std.mem.indexOf(u8, doc, ": ")) |colon| return doc[colon + 2 ..];
    }
    return doc;
}

const Parser = struct {
    arena: std.mem.Allocator,
    lines: []const []const u8,
    at: usize = 0,
    enums: std.ArrayList(Enum) = .empty,
    structs: std.ArrayList(Struct) = .empty,
    tables: std.ArrayList(Table) = .empty,
    sentinels: std.ArrayList(Value) = .empty,
    line_of_error: usize = 0,

    fn fail(p: *Parser, line: usize) error{Malformed} {
        p.line_of_error = line + 1;
        return error.Malformed;
    }

    fn comment(p: *Parser, first: usize, from: usize, block: bool) Error!Comment {
        var parts: std.ArrayList(u8) = .empty;
        var i = first;
        var text = p.lines[i][from..];
        var paragraph_open = false;
        while (true) : (text = p.lines[i]) {
            const close = std.mem.indexOf(u8, text, "*/");
            var body = if (close) |c| text[0..c] else text;
            if (i != first) {
                body = std.mem.trimStart(u8, body, " ");
                if (std.mem.startsWith(u8, body, "*")) body = body[1..];
            }
            const words = std.mem.trim(u8, body, " ");
            if (words.len == 0) {
                if (block and paragraph_open and close == null) {
                    try parts.appendSlice(p.arena, "\n\n");
                    paragraph_open = false;
                }
            } else {
                if (paragraph_open) try parts.append(p.arena, ' ');
                try parts.appendSlice(p.arena, words);
                paragraph_open = true;
            }
            if (close != null) break;
            i += 1;
            if (i == p.lines.len) return p.fail(first);
        }
        return .{ .text = std.mem.trimEnd(u8, parts.items, "\n"), .end = i };
    }

    fn trailing(p: *Parser, line: usize) Error!?Comment {
        const text = p.lines[line];
        const open = std.mem.indexOf(u8, text, "/*") orelse return null;
        return try p.comment(line, open + 2, false);
    }

    fn codeOf(text: []const u8) []const u8 {
        const open = std.mem.indexOf(u8, text, "/*") orelse text.len;
        return std.mem.trim(u8, text[0..open], " ");
    }

    fn run(p: *Parser) Error!void {
        var doc: ?Comment = null;
        while (p.at < p.lines.len) {
            const line = p.at;
            const text = std.mem.trim(u8, p.lines[line], " ");
            if (std.mem.startsWith(u8, text, "/*")) {
                const open = std.mem.indexOf(u8, p.lines[line], "/*").?;
                doc = try p.comment(line, open + 2, true);
                p.at = doc.?.end + 1;
                continue;
            }
            const attached = if (doc) |d| d.end + 1 == line else false;
            const own = if (attached) doc.?.text else "";
            doc = null;
            if (std.mem.startsWith(u8, text, "#define ")) {
                try p.define(line, text);
            } else if (std.mem.startsWith(u8, text, "typedef enum ") and std.mem.indexOfScalar(u8, text, '{') != null) {
                try p.enumeration(line, text, own);
                continue;
            } else if (std.mem.startsWith(u8, text, "typedef struct ") and std.mem.endsWith(u8, text, "{")) {
                try p.structure(line, text, own);
                continue;
            }
            p.at += 1;
        }
    }

    fn define(p: *Parser, line: usize, text: []const u8) Error!void {
        var it = std.mem.tokenizeScalar(u8, text["#define ".len..], ' ');
        const name = it.next() orelse return;
        for (sentinels) |s| if (std.mem.eql(u8, s, name)) {
            const c = try p.trailing(line);
            try p.sentinels.append(p.arena, .{ .name = name, .doc = if (c) |x| x.text else "" });
        };
    }

    fn enumeration(p: *Parser, line: usize, text: []const u8, doc: []const u8) Error!void {
        const name = std.mem.trim(u8, text["typedef enum ".len .. std.mem.indexOfAny(u8, text, ":{") orelse return p.fail(line)], " ");
        var values: std.ArrayList(Value) = .empty;
        const brace = std.mem.indexOfScalar(u8, text, '{').?;
        if (std.mem.indexOfScalar(u8, text, '}')) |close| {
            try p.valueList(line, text[brace + 1 .. close], null, &values);
            p.at = line + 1;
        } else {
            var i = line + 1;
            while (true) : (i += 1) {
                if (i == p.lines.len) return p.fail(line);
                const body = std.mem.trim(u8, p.lines[i], " ");
                if (std.mem.startsWith(u8, body, "}")) break;
                if (std.mem.startsWith(u8, body, "/*")) {
                    i = (try p.comment(i, std.mem.indexOf(u8, p.lines[i], "/*").? + 2, true)).end;
                    continue;
                }
                const c = try p.trailing(i);
                try p.valueList(i, codeOf(p.lines[i]), c, &values);
                if (c) |x| i = x.end;
            }
            p.at = i + 1;
        }
        if (std.mem.endsWith(u8, name, row_suffix)) return;
        if (std.mem.eql(u8, name, table_enum)) return p.tableList(line, values.items);
        try p.enums.append(p.arena, .{ .name = name, .doc = doc, .values = values.items });
    }

    fn valueList(p: *Parser, line: usize, code: []const u8, c: ?Comment, out: *std.ArrayList(Value)) Error!void {
        var it = std.mem.tokenizeScalar(u8, code, ',');
        var n: usize = 0;
        while (it.next()) |piece| {
            const id = std.mem.trim(u8, piece[0 .. std.mem.indexOfScalar(u8, piece, '=') orelse piece.len], " ");
            if (id.len == 0) continue;
            try out.append(p.arena, .{ .name = id, .doc = "" });
            n += 1;
        }
        if (c) |x| {
            if (n != 1) return p.fail(line);
            out.items[out.items.len - 1].doc = x.text;
        }
    }

    fn tableList(p: *Parser, line: usize, values: []const Value) Error!void {
        for (values) |v| {
            if (std.mem.endsWith(u8, v.name, "_")) continue;
            const words = v.doc;
            const end = std.mem.indexOfAny(u8, words, ": ") orelse words.len;
            if (end == 0) return p.fail(line);
            const rest = std.mem.trim(u8, words[end..], " ");
            if (rest.len != 0 and !std.mem.startsWith(u8, rest, ":")) return p.fail(line);
            const doc = if (rest.len == 0) "" else std.mem.trim(u8, rest[1..], " ");
            try p.tables.append(p.arena, .{ .name = v.name, .row = words[0..end], .doc = doc });
        }
    }

    fn structure(p: *Parser, line: usize, text: []const u8, doc: []const u8) Error!void {
        const name = std.mem.trim(u8, text["typedef struct ".len .. text.len - 1], " ");
        var fields: std.ArrayList(Field) = .empty;
        var i = line + 1;
        var run_base: ?[]const u8 = null;
        while (true) : (i += 1) {
            if (i == p.lines.len) return p.fail(line);
            const body = std.mem.trim(u8, p.lines[i], " ");
            if (std.mem.startsWith(u8, body, "}")) break;
            if (body.len == 0) continue;
            if (std.mem.startsWith(u8, body, "/*")) return p.fail(i);
            const c = try p.trailing(i);
            const code = codeOf(p.lines[i]);
            const semi = std.mem.lastIndexOfScalar(u8, code, ';') orelse return p.fail(i);
            var decl = code[0..semi];
            var count: ?usize = null;
            if (std.mem.indexOfScalar(u8, decl, '[')) |open| {
                const close = std.mem.indexOfScalar(u8, decl, ']') orelse return p.fail(i);
                count = std.fmt.parseInt(usize, decl[open + 1 .. close], 10) catch return p.fail(i);
                decl = decl[0..open];
            }
            const start = (std.mem.lastIndexOfAny(u8, decl, " *") orelse return p.fail(i)) + 1;
            const member = decl[start..];
            const own = if (c) |x| x.text else "";
            if (c) |x| i = x.end;
            if (run_base) |base| {
                run_base = null;
                if (std.mem.endsWith(u8, member, count_suffix) and std.mem.eql(u8, member[0 .. member.len - count_suffix.len], base)) {
                    if (own.len != 0) return p.fail(i);
                    continue;
                }
                return p.fail(i);
            }
            if (std.mem.endsWith(u8, member, first_suffix)) {
                const base = member[0 .. member.len - first_suffix.len];
                run_base = base;
                try fields.append(p.arena, .{ .key = try p.key(name, base), .doc = own });
                continue;
            }
            const n = count orelse {
                try fields.append(p.arena, .{ .key = try p.key(name, member), .doc = own });
                continue;
            };
            try p.elements(i, name, member, n, own, &fields);
        }
        p.at = i + 1;
        try p.structs.append(p.arena, .{ .name = name, .doc = doc, .fields = fields.items });
    }

    fn elements(p: *Parser, line: usize, name: []const u8, member: []const u8, n: usize, own: []const u8, out: *std.ArrayList(Field)) Error!void {
        const colon = std.mem.indexOfScalar(u8, own, ':');
        const list = if (colon) |k| own[0..k] else own;
        const doc = if (colon) |k| std.mem.trim(u8, own[k + 1 ..], " ") else "";
        var names: std.ArrayList([]const u8) = .empty;
        var it = std.mem.tokenizeScalar(u8, list, ',');
        while (it.next()) |piece| try names.append(p.arena, std.mem.trim(u8, piece, " "));
        const listed = names.items.len == n and for (names.items) |e| {
            if (e.len == 0 or !identifier(e)) break false;
        } else true;
        if (!listed and own.len != 0) return p.fail(line);
        for (0..n) |k| {
            const element = if (listed) names.items[k] else try std.fmt.allocPrint(p.arena, "{d}", .{k});
            const field = try std.fmt.allocPrint(p.arena, "{s}_{s}", .{ member, element });
            try out.append(p.arena, .{ .key = try p.key(name, field), .doc = doc });
        }
    }

    fn key(p: *Parser, owner: []const u8, member: []const u8) Error![]const u8 {
        return std.fmt.allocPrint(p.arena, "{s}__{s}", .{ owner, member });
    }
};

fn identifier(s: []const u8) bool {
    for (s) |ch| if (!std.ascii.isAlphanumeric(ch) and ch != '_') return false;
    return true;
}

fn structNamed(p: *const Parser, name: []const u8) ?Struct {
    for (p.structs.items) |s| if (std.mem.eql(u8, s.name, name)) return s;
    return null;
}

fn literal(out: *std.Io.Writer, text: []const u8) !void {
    if (text.len == 0) return out.print(" \"\"", .{});
    var at: usize = 0;
    while (at < text.len) {
        var end = @min(text.len, at + literal_width);
        if (end < text.len) {
            if (std.mem.lastIndexOfScalar(u8, text[at..end], ' ')) |space| {
                if (space > 0) end = at + space + 1;
            }
        }
        try out.print(" \\\n  \"", .{});
        for (text[at..end]) |ch| switch (ch) {
            '"' => try out.print("\\\"", .{}),
            '\\' => try out.print("\\\\", .{}),
            '\n' => try out.print("\\n", .{}),
            else => try out.writeByte(ch),
        };
        try out.print("\"", .{});
        at = end;
    }
}

fn define(out: *std.Io.Writer, name: []const u8, text: []const u8) !void {
    try out.print("#define LW_DOC_{s}", .{name});
    try literal(out, text);
    try out.print("\n", .{});
}

fn enumPrefix(arena: std.mem.Allocator, name: []const u8, flags: bool) Error![]const u8 {
    const own = name[type_prefix.len..];
    if (flags and !std.mem.endsWith(u8, own, flags_suffix)) {
        std.debug.print("{s}: a set of flags is named for its flags, ending in {s}\n", .{ name, flags_suffix });
        return error.Malformed;
    }
    const prefix = try std.fmt.allocPrint(arena, "{s}{s}_", .{ header_prefix, if (flags) own[0 .. own.len - 1] else own });
    _ = std.ascii.upperString(prefix, prefix);
    return prefix;
}

fn memberName(arena: std.mem.Allocator, prefix: []const u8, name: []const u8) Error![]const u8 {
    if (!std.mem.startsWith(u8, name, prefix) or name.len == prefix.len) {
        std.debug.print("{s} does not begin with its enumeration's prefix {s}\n", .{ name, prefix });
        return error.Malformed;
    }
    return std.ascii.allocLowerString(arena, name[prefix.len..]);
}

fn generate(p: *const Parser, out: *std.Io.Writer) !void {
    try out.print(
        \\/* Generated by tool/gen_docs.zig from include/labwright_rsrc.h: zig build gen rewrites it. */
        \\#ifndef LABWRIGHT_RSRC_DOCS_H
        \\#define LABWRIGHT_RSRC_DOCS_H
        \\
        \\
    , .{});
    for (p.tables.items) |t| {
        var shared = false;
        for (p.tables.items) |o| {
            if (o.name.ptr != t.name.ptr and std.mem.eql(u8, o.row, t.row)) shared = true;
        }
        const row = structNamed(p, t.row) orelse return error.Malformed;
        if (shared != (t.doc.len != 0)) return error.Malformed;
        try define(out, t.name, if (shared) t.doc else row.doc);
    }
    try out.print("\n", .{});
    for (p.structs.items) |s| {
        const row = for (p.tables.items) |t| {
            if (std.mem.eql(u8, t.row, s.name)) break true;
        } else false;
        if (!row) continue;
        for (s.fields) |f| try define(out, f.key, withoutKind(f.doc));
    }
    try out.print("\n", .{});
    for (p.sentinels.items) |v| try define(out, v.name, v.doc);
    for (p.enums.items) |e| {
        for (e.values) |v| try define(out, v.name, v.doc);
    }
    try out.print("\n#define LW_ENUM_VALUES(VALUE, BIT, SENTINEL)", .{});
    for (p.sentinels.items) |v| try out.print(" \\\n  SENTINEL({s}, \"{s}\")", .{ v.name, try memberName(p.arena, header_prefix, v.name) });
    for (p.enums.items) |e| {
        const flags = std.mem.startsWith(u8, e.doc, flags_lead);
        const prefix = try enumPrefix(p.arena, e.name, flags);
        for (e.values) |v| try out.print(" \\\n  {s}({s}, {s}, \"{s}\")", .{ if (flags) "BIT" else "VALUE", e.name, v.name, try memberName(p.arena, prefix, v.name) });
    }
    try out.print("\n\n#endif\n", .{});
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 2) return error.Usage;
    const header = try std.Io.Dir.cwd().readFileAlloc(init.io, args[1], arena, .limited(1 << 24));
    var lines: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, header, '\n');
    while (it.next()) |l| try lines.append(arena, std.mem.trimEnd(u8, l, "\r"));
    var p: Parser = .{ .arena = arena, .lines = lines.items };
    p.run() catch |e| {
        if (e == error.Malformed) std.debug.print("{s}:{d}: a comment or declaration the docs generator does not read\n", .{ args[1], p.line_of_error });
        return e;
    };
    var text: std.Io.Writer.Allocating = .init(arena);
    try generate(&p, &text.writer);
    if (args.len > 2) {
        const checked_in = try std.Io.Dir.cwd().readFileAlloc(init.io, args[2], arena, .limited(1 << 24));
        if (!std.mem.eql(u8, checked_in, text.written())) {
            std.debug.print("{s} is not what tool/gen_docs.zig generates: run zig build gen\n", .{args[2]});
            return error.Stale;
        }
        return;
    }
    var buffer: [1 << 16]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), init.io, &buffer);
    try stdout.interface.writeAll(text.written());
    try stdout.interface.flush();
}
