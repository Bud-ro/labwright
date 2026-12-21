const std = @import("std");

const base_url = "https://encoding.spec.whatwg.org/";
const date_key = "# Date: ";
const identifier_key = "# Identifier: ";
const comment = '#';
const hex = 16;
const max_index_bytes = 1 << 22;
const window_len = std.compress.flate.max_window_len;
const base64_line = 96;
const bmp_end = 0x10000;
const exit_usage = 2;

const Geometry = struct {
    const shift_jis_leads = 0x9f - 0x81 + 1 + 0xfc - 0xe0 + 1;
    const shift_jis_trails = 188;
    const double_byte_leads = 0xfe - 0x81 + 1;
    const gbk_trails = 190;
    const big5_trails = 157;
    const big5_first_lead = 0xa1 - 0x81;
    const big5_end_lead = 0xf9 - 0x81 + 1;
    const euc_kr_trails = 190;
    const single_byte_highs = 128;
};

const Page = struct { name: []const u8, index: []const u8, first: u32, count: u32 };

const pages = [_]Page{
    .{ .name = "shift_jis", .index = "jis0208", .first = 0, .count = Geometry.shift_jis_leads * Geometry.shift_jis_trails },
    .{ .name = "gbk", .index = "gb18030", .first = 0, .count = Geometry.double_byte_leads * Geometry.gbk_trails },
    .{ .name = "big5", .index = "big5", .first = Geometry.big5_first_lead * Geometry.big5_trails, .count = (Geometry.big5_end_lead - Geometry.big5_first_lead) * Geometry.big5_trails },
    .{ .name = "euc_kr", .index = "euc-kr", .first = 0, .count = Geometry.double_byte_leads * Geometry.euc_kr_trails },
    .{ .name = "windows_1252", .index = "windows-1252", .first = 0, .count = Geometry.single_byte_highs },
};

const Wide = struct { page: usize, pointer: u32, code_point: u32 };

fn fieldAfter(text: []const u8, key: []const u8) []const u8 {
    const at = std.mem.indexOf(u8, text, key) orelse return "";
    const rest = text[at + key.len ..];
    return rest[0 .. std.mem.indexOfScalar(u8, rest, '\n') orelse rest.len];
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 2) {
        std.debug.print("usage: zig run tool/code_pages.zig -- INDEX_DIR > src/text/code_pages.zig\n  INDEX_DIR holds index-<name>.txt from {s}\n", .{base_url});
        std.process.exit(exit_usage);
    }
    var dir = try std.Io.Dir.cwd().openDir(io, args[1], .{});
    defer dir.close(io);

    var words: std.ArrayList(u16) = .empty;
    var wide: std.ArrayList(Wide) = .empty;
    var at: [pages.len]u32 = undefined;
    var header: std.ArrayList(u8) = .empty;
    try header.appendSlice(arena, base_url);
    for (pages, 0..) |p, k| {
        const file = try std.fmt.allocPrint(arena, "index-{s}.txt", .{p.index});
        const text = try dir.readFileAlloc(io, file, arena, .limited(max_index_bytes));
        try header.print(arena, " {s} ({s}, {s})", .{ file, fieldAfter(text, date_key), fieldAfter(text, identifier_key) });
        const table = try arena.alloc(u16, p.count);
        @memset(table, 0);
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |line| {
            if (line.len == 0 or line[0] == comment) continue;
            var fields = std.mem.tokenizeAny(u8, line, " \t");
            const pointer = try std.fmt.parseInt(u32, fields.next() orelse continue, 10);
            const code = fields.next() orelse continue;
            const code_point = try std.fmt.parseInt(u32, std.mem.trimStart(u8, code, "0x"), hex);
            if (pointer < p.first or pointer - p.first >= p.count) continue;
            if (code_point >= bmp_end) {
                try wide.append(arena, .{ .page = k, .pointer = pointer, .code_point = code_point });
                continue;
            }
            table[pointer - p.first] = @intCast(code_point);
        }
        at[k] = @intCast(words.items.len);
        try words.appendSlice(arena, table);
    }

    var deltas = try arena.alloc(u8, words.items.len * @sizeOf(u16));
    var previous: u16 = 0;
    for (words.items, 0..) |w, i| {
        std.mem.writeInt(u16, deltas[i * @sizeOf(u16) ..][0..@sizeOf(u16)], w -% previous, .little);
        previous = w;
    }
    var packed_out: std.Io.Writer.Allocating = try .initCapacity(arena, deltas.len);
    const window = try arena.alloc(u8, window_len);
    var compress = try std.compress.flate.Compress.init(&packed_out.writer, window, .raw, .best);
    try compress.writer.writeAll(deltas);
    try compress.finish();
    const deflated = packed_out.written();
    const encoder = std.base64.standard.Encoder;
    const text = try arena.alloc(u8, encoder.calcSize(deflated.len));
    _ = encoder.encode(text, deflated);

    var buffer: [1 << 16]u8 = undefined;
    var stdout: std.Io.File.Writer = .init(.stdout(), io, &buffer);
    const out = &stdout.interface;
    try out.print("pub const source = \"{s}\";\n", .{header.items});
    try out.writeAll("pub const Page = struct { first: u32, count: u32, at: u32 };\n");
    for (pages, at) |p, a| try out.print("pub const {s}: Page = .{{ .first = {d}, .count = {d}, .at = {d} }};\n", .{ p.name, p.first, p.count, a });
    try out.writeAll("pub const Wide = struct { page: *const Page, pointer: u32, code_point: u21 };\npub const wide = [_]Wide{\n");
    for (wide.items) |w| try out.print("    .{{ .page = &{s}, .pointer = {d}, .code_point = 0x{x} }},\n", .{ pages[w.page].name, w.pointer, w.code_point });
    try out.print("}};\npub const words = {d};\npub const deflated_len = {d};\npub const deflated =\n", .{ words.items.len, deflated.len });
    var i: usize = 0;
    while (i < text.len) : (i += base64_line) try out.print("    \\\\{s}\n", .{text[i..@min(text.len, i + base64_line)]});
    try out.writeAll(";\n");
    try out.flush();
}
