const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");

pub const vi_extensions = [_][]const u8{ ".vi", ".ctl", ".vim", ".vit", ".ctt", ".llb", ".mnu" };
pub const snippet_extension = ".png";
pub const max_file_bytes = lw.container.max_file_len;

const first_supplementary = 0x10000;
const first_high_surrogate = 0xd800;
const surrogate_bits = 10;
const continuation_mask = 0xc0;
const continuation_bits = 0x80;

fn endsWith(path: []const u8, extension: []const u8) bool {
    return path.len >= extension.len and std.ascii.eqlIgnoreCase(path[path.len - extension.len ..], extension);
}

pub fn hasViExtension(path: []const u8) bool {
    for (vi_extensions) |extension| {
        if (endsWith(path, extension)) return true;
    }
    return false;
}

pub fn hasSnippetExtension(path: []const u8) bool {
    return endsWith(path, snippet_extension);
}

fn firstUnit(code_point: u21) u21 {
    return if (code_point < first_supplementary) code_point else first_high_surrogate + ((code_point - first_supplementary) >> surrogate_bits);
}

fn codePointAt(text: []const u8, at: usize) ?u21 {
    const len = std.unicode.utf8ByteSequenceLength(text[at]) catch return null;
    if (at + len > text.len) return null;
    return std.unicode.utf8Decode(text[at..][0..len]) catch null;
}

pub fn utf16Less(_: void, a: []const u8, b: []const u8) bool {
    const shared = @min(a.len, b.len);
    var at: usize = std.mem.indexOfDiff(u8, a[0..shared], b[0..shared]) orelse return a.len < b.len;
    const differing = at;
    while (at > 0 and a[at] & continuation_mask == continuation_bits) at -= 1;
    const left = codePointAt(a, at) orelse return a[differing] < b[differing];
    const right = codePointAt(b, at) orelse return a[differing] < b[differing];
    if (left == right) return a[differing] < b[differing];
    if (firstUnit(left) != firstUnit(right)) return firstUnit(left) < firstUnit(right);
    return left < right;
}

pub fn list(arena: Allocator, io: std.Io, root: std.Io.Dir) ![]const []const u8 {
    var paths: std.ArrayList([]const u8) = .empty;
    var walker = try root.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (!hasViExtension(entry.path)) {
            if (!hasSnippetExtension(entry.path)) continue;
            const png = try entry.dir.readFileAlloc(io, entry.basename, arena, .limited(max_file_bytes));
            defer arena.free(png);
            if (lw.snippet.embeddedVi(png) == null) continue;
        }
        try paths.append(arena, try arena.dupe(u8, entry.path));
    }
    std.mem.sort([]const u8, paths.items, {}, utf16Less);
    return paths.items;
}

test utf16Less {
    const less = struct {
        fn less(a: []const u8, b: []const u8) bool {
            return utf16Less({}, a, b);
        }
    }.less;
    try std.testing.expect(less("a", "b"));
    try std.testing.expect(!less("b", "a"));
    try std.testing.expect(less("a", "ab"));
    try std.testing.expect(!less("ab", "a"));
    try std.testing.expect(!less("a", "a"));
    try std.testing.expect(less("Z", "a"));
    try std.testing.expect(less("a/b.vi", "a/\u{e9}.vi"));
    try std.testing.expect(less("\u{e9}", "\u{ea}"));
    try std.testing.expect(less("\u{1f600}", "\u{ff5e}"));
    try std.testing.expect(!less("\u{ff5e}", "\u{1f600}"));
    try std.testing.expect(less("\u{d7ff}", "\u{1f600}"));
    try std.testing.expect(less("\u{1f600}", "\u{1f601}"));
    try std.testing.expect(less("a\xff", "a\xffb"));
    try std.testing.expect(less("a\x80", "a\xff"));
}

test hasViExtension {
    try std.testing.expect(hasViExtension("a/b.VI"));
    try std.testing.expect(hasViExtension("x.ctl"));
    try std.testing.expect(hasViExtension(".vim"));
    try std.testing.expect(hasViExtension("lib.LLB"));
    try std.testing.expect(hasViExtension("palette.mnu"));
    try std.testing.expect(!hasViExtension("x.vi.txt"));
    try std.testing.expect(!hasViExtension("vi"));
    try std.testing.expect(hasSnippetExtension("s.PNG"));
    try std.testing.expect(!hasSnippetExtension("s.png.vi"));
}
