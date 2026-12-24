//! DRAFT: `zig build dead`: copies the package, puts a compile log naming each function body and container-level
//! initializer under the scanned directories into the copy, and compiles every artifact of the copy with
//! `zig build check`. Zig analyzes a declaration only when something reaches it, so one whose compile log no
//! compilation prints is reported as reached by no build, unless a `@hasDecl` names it. The arguments are the zig
//! executable, the package, the cache directory the copy builds with, the directory the copy is made in, and the
//! generated files, which are copied as they are.

const std = @import("std");
const Ast = std.zig.Ast;

const scanned = [_][]const u8{ "src", "tool", "test", "corpus_test", "lint" };
const marker = "DEADPROBE:";

const Decl = struct { path: []const u8, line: usize, name: []const u8, qualified: []const u8 };

const Insert = struct {
    at: usize,
    order: u32,
    text: []const u8,
    fn before(_: void, a: Insert, b: Insert) bool {
        return a.at < b.at or (a.at == b.at and a.order < b.order);
    }
};

const Container = struct {
    node: Ast.Node.Index,
    first: Ast.TokenIndex,
    last: Ast.TokenIndex,
    fn before(_: void, a: Container, b: Container) bool {
        return a.first < b.first or (a.first == b.first and a.last > b.last);
    }
};

const File = struct {
    arena: std.mem.Allocator,
    tree: *const Ast,
    path: []const u8,
    decls: *std.ArrayList(Decl),
    inserts: std.ArrayList(Insert) = .empty,
    containers: std.ArrayList(Container) = .empty,

    fn instrument(f: *File) ![]const u8 {
        const tree = f.tree;
        for (1..tree.nodes.len) |index| {
            const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
            var buffer: [2]Ast.Node.Index = undefined;
            if (tree.fullContainerDecl(&buffer, node) == null) continue;
            try f.containers.append(f.arena, .{ .node = node, .first = tree.firstToken(node), .last = tree.lastToken(node) });
        }
        std.mem.sort(Container, f.containers.items, {}, Container.before);
        const module = try f.arena.dupe(u8, f.path[0 .. f.path.len - ".zig".len]);
        std.mem.replaceScalar(u8, module, '/', '.');
        try f.visit(tree.rootDecls(), module);
        std.mem.sort(Insert, f.inserts.items, {}, Insert.before);
        var out: std.Io.Writer.Allocating = .init(f.arena);
        var at: usize = 0;
        for (f.inserts.items) |edit| {
            try out.writer.writeAll(tree.source[at..edit.at]);
            try out.writer.writeAll(edit.text);
            at = edit.at;
        }
        try out.writer.writeAll(tree.source[at..]);
        return out.written();
    }

    fn visit(f: *File, members: []const Ast.Node.Index, prefix: []const u8) !void {
        const tree = f.tree;
        for (members) |member| {
            var proto_buffer: [1]Ast.Node.Index = undefined;
            var name: []const u8 = "test";
            if (tree.fullFnProto(&proto_buffer, member)) |proto| {
                name = if (proto.name_token) |t| tree.tokenSlice(t) else "fn";
                if (tree.nodeTag(member) == .fn_decl) {
                    const body = tree.nodeData(member).node_and_node[1];
                    const id = try f.record(proto.name_token.?, prefix, name);
                    try f.insert(tree.tokenStart(tree.firstToken(body)) + 1, try f.arena.print(" @compileLog(\"" ++ marker ++ "{d}\");", .{id}));
                }
            } else if (tree.fullVarDecl(member)) |var_decl| {
                name = tree.tokenSlice(var_decl.ast.mut_token + 1);
                if (var_decl.ast.init_node.unwrap()) |init| {
                    const id = try f.record(var_decl.ast.mut_token + 1, prefix, name);
                    try f.insert(tree.tokenStart(tree.firstToken(init)), try f.arena.print("dead{d}: {{ @compileLog(\"" ++ marker ++ "{d}\"); break :dead{d} ", .{ id, id, id }));
                    try f.insert(tree.tokenStart(tree.lastToken(init) + 1), "; }");
                }
            } else if (tree.fullContainerField(member)) |field| {
                name = tree.tokenSlice(field.ast.main_token);
            } else if (tree.nodeTag(member) == .@"comptime") {
                name = "comptime";
            }
            const qualified = try f.arena.print("{s}.{s}", .{ prefix, name });
            const first = tree.firstToken(member);
            const last = tree.lastToken(member);
            var covered: ?Ast.TokenIndex = null;
            for (f.containers.items) |container| {
                if (container.first < first or container.last > last) continue;
                if (covered) |c| if (container.first <= c) continue;
                covered = container.last;
                var buffer: [2]Ast.Node.Index = undefined;
                try f.visit(tree.fullContainerDecl(&buffer, container.node).?.ast.members, qualified);
            }
        }
    }

    fn record(f: *File, name_token: Ast.TokenIndex, prefix: []const u8, name: []const u8) !usize {
        const line = std.zig.findLineColumn(f.tree.source, f.tree.tokenStart(name_token)).line + 1;
        try f.decls.append(f.arena, .{ .path = f.path, .line = line, .name = name, .qualified = try f.arena.print("{s}.{s}", .{ prefix, name }) });
        return f.decls.items.len - 1;
    }

    fn insert(f: *File, at: usize, text: []const u8) !void {
        try f.inserts.append(f.arena, .{ .at = at, .order = @intCast(f.inserts.items.len), .text = text });
    }
};

fn hasDeclNames(arena: std.mem.Allocator, tree: *const Ast, names: *std.StringHashMapUnmanaged(void)) !void {
    for (1..tree.nodes.len) |index| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        var buffer: [2]Ast.Node.Index = undefined;
        const params = tree.builtinCallParams(&buffer, node) orelse continue;
        if (!std.mem.eql(u8, tree.tokenSlice(tree.nodeMainToken(node)), "@hasDecl") or params.len != 2) continue;
        if (tree.nodeTag(params[1]) != .string_literal) continue;
        const literal = tree.tokenSlice(tree.nodeMainToken(params[1]));
        try names.put(arena, literal[1 .. literal.len - 1], {});
    }
}

fn isInstrumented(path: []const u8, generated: []const []const u8) bool {
    if (!std.mem.endsWith(u8, path, ".zig")) return false;
    for (generated) |g| if (std.mem.eql(u8, path, g)) return false;
    for (scanned) |dir| if (std.mem.startsWith(u8, path, dir) and path.len > dir.len and path[dir.len] == '/') return true;
    return false;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 5) return error.Usage;
    const cwd = std.Io.Dir.cwd();
    var package = try cwd.openDir(io, args[2], .{ .iterate = true });
    defer package.close(io);
    try cwd.deleteTree(io, args[4]);
    try cwd.createDirPath(io, args[4]);
    var copy = try cwd.openDir(io, args[4], .{});
    defer copy.close(io);
    var decls: std.ArrayList(Decl) = .empty;
    var by_name: std.StringHashMapUnmanaged(void) = .empty;
    var walker = try package.walkSelectively(arena);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind == .directory) {
            if (std.mem.eql(u8, entry.path, ".zig-cache") or std.mem.eql(u8, entry.path, "zig-out")) continue;
            try copy.createDirPath(io, entry.path);
            try walker.enter(io, entry);
        } else if (isInstrumented(entry.path, args[5..])) {
            const path = try arena.dupe(u8, entry.path);
            const source = try arena.dupeSentinel(u8, try entry.dir.readFileAlloc(io, entry.basename, arena, .limited(1 << 26)), 0);
            const tree = try Ast.parse(arena, source, .{});
            if (tree.errors.len != 0) {
                std.debug.print("{s} does not parse\n", .{path});
                std.process.exit(1);
            }
            try hasDeclNames(arena, &tree, &by_name);
            var file: File = .{ .arena = arena, .tree = &tree, .path = path, .decls = &decls };
            try copy.writeFile(io, .{ .sub_path = path, .data = try file.instrument() });
        } else {
            try entry.dir.copyFile(entry.basename, copy, entry.path, io, .{});
        }
    }
    const cache = try cwd.realPathFileAlloc(io, args[3], arena);
    const result = try std.process.run(arena, io, .{
        .argv = &.{ args[1], "build", "check", "--cache-dir", cache, "--summary", "none" },
        .cwd = .{ .dir = copy },
    });
    const reached = try arena.alloc(bool, decls.items.len);
    for (decls.items, reached) |d, *r| r.* = by_name.contains(d.name);
    var lines = std.mem.splitScalar(u8, result.stderr, '\n');
    var foreign_errors: usize = @intFromBool(result.term.success());
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "@as(")) {
            const at = std.mem.find(u8, line, "\"" ++ marker) orelse continue;
            const digits = line[at + marker.len + 1 ..];
            reached[try std.fmt.parseInt(usize, digits[0 .. std.mem.findScalar(u8, digits, '"') orelse digits.len], 10)] = true;
        } else if (std.mem.startsWith(u8, line, "error: ") and !std.mem.eql(u8, line, "error: 1 compilation errors") or
            std.mem.find(u8, line, ": error: ") != null and std.mem.find(u8, line, ": error: found compile log statement") == null)
        {
            std.debug.print("{s}\n", .{line});
            foreign_errors += 1;
        }
    }
    if (foreign_errors != 0) {
        std.debug.print("the instrumented copy in {s} does not fail on its compile logs alone, so what it reaches is unknown\n", .{args[4]});
        std.process.exit(1);
    }
    var unreached: usize = 0;
    for (decls.items, reached) |d, r| {
        if (r) continue;
        std.debug.print("{s}:{d}: {s}\n", .{ d.path, d.line, d.qualified });
        unreached += 1;
    }
    if (unreached != 0) {
        std.debug.print("{d} of {d} declarations are reached by no build\n", .{ unreached, decls.items.len });
        std.process.exit(1);
    }
    std.debug.print("every one of the {d} declarations under {s} is reached by a build\n", .{ decls.items.len, try std.mem.join(arena, " ", &scanned) });
}
