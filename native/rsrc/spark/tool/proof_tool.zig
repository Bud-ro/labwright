const std = @import("std");
const Value = std.json.Value;
const Allocator = std.mem.Allocator;
const Io = std.Io;

const bounded = [_][]const u8{ "Valid", "Invalid", "Unknown", "Step limit\nexceeded", "Out of\nmemory" };
const proved = "Valid";
const informational = "info";
const spark_suffix = ".spark";
const spec_suffix = ".ads";
const sources = "src/";
const max_file_bytes = 1 << 30;
const exit_failed = 1;
const exit_usage = 2;
const first_pass = 1;
const percent = 100;
const decimal = 10;
const tenths_per_unit = 10;
const per_mille = 1000;
const nine_nine_nine = 999;
const ninety_nine = 99;
const share_width = 5;
const steps_width = 7;
const prover_width = 8;
const where_width = 44;
const exponent_digits = 2;
const fixed_low = -5;
const fixed_high = 16;
const negligible_shift = 100;
const surrogate_base = 0x10000;
const high_surrogate = 0xd800;
const low_surrogate = 0xdc00;
const surrogate_bits = 10;
const surrogate_mask = 0x3ff;
const first_printable = ' ';
const last_printable = '~';
const io_buffer = 1 << 16;

const Tool = struct {
    io: Io,
    gpa: Allocator,
    out: *Io.Writer,

    fn load(t: Tool, path: []const u8) !Value {
        const bytes = try Io.Dir.cwd().readFileAlloc(t.io, path, t.gpa, .limited(max_file_bytes));
        return try std.json.parseFromSliceLeaky(Value, t.gpa, bytes, .{ .parse_numbers = false, .duplicate_field_behavior = .use_last });
    }

    fn save(t: Tool, path: []const u8, unit: Value) !void {
        var data: Io.Writer.Allocating = .init(t.gpa);
        try dump(&data.writer, unit);
        try Io.Dir.cwd().writeFile(t.io, .{ .sub_path = path, .data = data.written() });
    }

    fn write(t: Tool, path: []const u8, lines: []const []const u8) !void {
        var data: std.ArrayList(u8) = .empty;
        for (lines) |line| try data.appendSlice(t.gpa, line);
        try Io.Dir.cwd().writeFile(t.io, .{ .sub_path = path, .data = data.items });
    }

    fn exists(t: Tool, path: []const u8) bool {
        Io.Dir.cwd().access(t.io, path, .{}) catch return false;
        return true;
    }

    fn sparkFiles(t: Tool, dir_path: []const u8) ![][]const u8 {
        var names: std.ArrayList([]const u8) = .empty;
        var dir = Io.Dir.cwd().openDir(t.io, dir_path, .{ .iterate = true }) catch |e| switch (e) {
            error.FileNotFound => return names.items,
            else => return e,
        };
        defer dir.close(t.io);
        var it = dir.iterate();
        while (try it.next(t.io)) |entry| {
            if (entry.kind != .file and entry.kind != .sym_link) continue;
            if (!std.mem.endsWith(u8, entry.name, spark_suffix)) continue;
            try names.append(t.gpa, try t.gpa.dupe(u8, entry.name));
        }
        std.mem.sort([]const u8, names.items, {}, lessText);
        return names.items;
    }

    fn join(t: Tool, a: []const u8, b: []const u8) ![]const u8 {
        return std.fmt.allocPrint(t.gpa, "{s}/{s}", .{ a, b });
    }
};

fn lessText(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

fn field(v: Value, name: []const u8) Value {
    return switch (v) {
        .object => |o| o.get(name) orelse .null,
        else => .null,
    };
}

fn items(v: Value) []Value {
    return switch (v) {
        .array => |a| a.items,
        else => &.{},
    };
}

fn text(v: Value) []const u8 {
    return switch (v) {
        .string => |s| s,
        .number_string => |s| s,
        else => "",
    };
}

fn integer(v: Value) i64 {
    return std.fmt.parseInt(i64, text(v), decimal) catch 0;
}

fn key(gpa: Allocator, check: Value) ![]const u8 {
    return std.fmt.allocPrint(gpa, "{s}:{s}:{s}:{s}", .{ text(field(check, "check_file")), text(field(check, "check_line")), text(field(check, "check_col")), text(field(check, "rule")) });
}

const Attempt = struct { prover: []const u8, result: []const u8, steps: Value };

fn attempts(gpa: Allocator, goal: Value, list: *std.ArrayList(Attempt)) !void {
    switch (field(goal, "proof_attempts")) {
        .object => |o| {
            var it = o.iterator();
            while (it.next()) |e| try list.append(gpa, .{ .prover = e.key_ptr.*, .result = text(field(e.value_ptr.*, "result")), .steps = field(e.value_ptr.*, "steps") });
        },
        else => {},
    }
    switch (field(goal, "transformations")) {
        .object => |o| {
            var it = o.iterator();
            while (it.next()) |e| switch (e.value_ptr.*) {
                .array => |a| for (a.items) |c| try attempts(gpa, c, list),
                else => try attempts(gpa, e.value_ptr.*, list),
            };
        },
        else => {},
    }
}

const Tally = struct {
    tool: Tool,
    pass: i64,

    fn fail(self: Tally, comptime fmt: []const u8, args: anytype) noreturn {
        self.tool.out.print("prove.sh: pass {d}: " ++ fmt ++ "\n", .{self.pass} ++ args) catch {};
        self.tool.out.flush() catch {};
        std.process.exit(exit_failed);
    }

    fn guard(self: Tally, unit: Value) !void {
        const gpa = self.tool.gpa;
        for (items(field(unit, "proof"))) |check| {
            for (items(field(check, "check_tree"))) |goal| {
                var list: std.ArrayList(Attempt) = .empty;
                try attempts(gpa, goal, &list);
                for (list.items) |a| {
                    const ok = for (bounded) |b| {
                        if (std.mem.startsWith(u8, a.result, b)) break true;
                    } else false;
                    if (!ok) {
                        const shown = try gpa.dupe(u8, a.result);
                        std.mem.replaceScalar(u8, shown, '\n', ' ');
                        self.fail("{s} ended with \"{s}\" on {s}", .{ a.prover, shown, try key(gpa, check) });
                    }
                }
            }
        }
    }

    fn run(self: Tally, results: []const u8, record: []const u8) !void {
        const t = self.tool;
        const gpa = t.gpa;
        if (self.pass == first_pass) {
            try Io.Dir.cwd().createDirPath(t.io, record);
            var dir = try Io.Dir.cwd().openDir(t.io, record, .{ .iterate = true });
            var it = dir.iterate();
            var old: std.ArrayList([]const u8) = .empty;
            while (try it.next(t.io)) |entry| try old.append(gpa, try gpa.dupe(u8, entry.name));
            for (old.items) |name| try dir.deleteFile(t.io, name);
            dir.close(t.io);
            for (try t.sparkFiles(results)) |name| {
                const spec = try std.fmt.allocPrint(gpa, "{s}{s}{s}", .{ sources, name[0 .. name.len - spark_suffix.len], spec_suffix });
                if (!t.exists(spec)) continue;
                const unit = try t.load(try t.join(results, name));
                try self.guard(unit);
                try t.save(try t.join(record, name), unit);
            }
        } else {
            var listed: std.StringArrayHashMapUnmanaged(std.StringArrayHashMapUnmanaged(void)) = .empty;
            const left_text = try Io.Dir.cwd().readFileAlloc(t.io, try t.join(record, "left"), gpa, .limited(max_file_bytes));
            var lines = std.mem.splitScalar(u8, left_text, '\n');
            while (lines.next()) |line| {
                var words = std.mem.tokenizeAny(u8, line, " \t\r");
                const name = words.next() orelse continue;
                const where = words.next() orelse continue;
                const slot = try listed.getOrPut(gpa, name);
                if (!slot.found_existing) slot.value_ptr.* = .empty;
                try slot.value_ptr.put(gpa, where, {});
            }
            const names = try gpa.dupe([]const u8, listed.keys());
            std.mem.sort([]const u8, names, {}, lessText);
            for (names) |name| {
                const wheres = listed.get(name).?;
                const path = try t.join(results, name);
                if (!t.exists(path)) self.fail("no results for {s}", .{name});
                const fresh_unit = try t.load(path);
                try self.guard(fresh_unit);
                var fresh: std.StringArrayHashMapUnmanaged(std.ArrayList(Value)) = .empty;
                for (items(field(fresh_unit, "proof"))) |check| {
                    const slot = try fresh.getOrPut(gpa, try key(gpa, check));
                    if (!slot.found_existing) slot.value_ptr.* = .empty;
                    try slot.value_ptr.append(gpa, check);
                }
                const record_path = try t.join(record, name);
                var unit = try t.load(record_path);
                var old: std.StringArrayHashMapUnmanaged(usize) = .empty;
                for (items(field(unit, "proof"))) |check| {
                    const slot = try old.getOrPut(gpa, try key(gpa, check));
                    if (!slot.found_existing) slot.value_ptr.* = 0;
                    slot.value_ptr.* += 1;
                }
                const sorted = try gpa.dupe([]const u8, wheres.keys());
                std.mem.sort([]const u8, sorted, {}, lessText);
                for (sorted) |where| {
                    const now = if (fresh.get(where)) |l| l.items.len else 0;
                    const before = old.get(where) orelse 0;
                    if (now != before) self.fail("{s} is reported {d} times, not {d}", .{ where, now, before });
                }
                var proof = std.json.Array.init(gpa);
                for (items(field(unit, "proof"))) |check| {
                    const where = try key(gpa, check);
                    if (!wheres.contains(where)) {
                        try proof.append(check);
                    } else if (fresh.fetchSwapRemove(where)) |kv| {
                        try proof.appendSlice(kv.value.items);
                    }
                }
                try unit.object.put(gpa, "proof", .{ .array = proof });
                try t.save(record_path, unit);
            }
        }
        var total: usize = 0;
        var left: std.StringArrayHashMapUnmanaged(void) = .empty;
        for (try t.sparkFiles(record)) |name| {
            const unit = try t.load(try t.join(record, name));
            for (items(field(unit, "flow"))) |check| {
                if (!std.mem.eql(u8, text(field(check, "severity")), informational)) self.fail("flow analysis leaves {s}", .{try key(gpa, check)});
            }
            for (items(field(unit, "proof"))) |check| {
                if (!std.mem.eql(u8, text(field(check, "severity")), informational)) {
                    try left.put(gpa, try std.fmt.allocPrint(gpa, "{s} {s}\n", .{ name, try key(gpa, check) }), {});
                }
            }
            total += items(field(unit, "flow")).len + items(field(unit, "proof")).len;
        }
        const total_path = try t.join(record, "total");
        if (self.pass == first_pass) try Io.Dir.cwd().writeFile(t.io, .{ .sub_path = total_path, .data = try std.fmt.allocPrint(gpa, "{d}\n", .{total}) });
        const first_text = try Io.Dir.cwd().readFileAlloc(t.io, total_path, gpa, .limited(max_file_bytes));
        const first = try std.fmt.parseInt(usize, std.mem.trim(u8, first_text, " \t\r\n"), decimal);
        if (total != first) self.fail("the record holds {d} checks, not the {d} of the first pass", .{ total, first });
        const left_lines = try gpa.dupe([]const u8, left.keys());
        std.mem.sort([]const u8, left_lines, {}, lessText);
        try t.write(try t.join(record, "left"), left_lines);
        var wheres: std.StringArrayHashMapUnmanaged(void) = .empty;
        for (left_lines) |line| {
            var words = std.mem.tokenizeAny(u8, line, " \t\r\n");
            _ = words.next();
            try wheres.put(gpa, try std.fmt.allocPrint(gpa, "{s}\n", .{words.next() orelse ""}), {});
        }
        const where_lines = try gpa.dupe([]const u8, wheres.keys());
        std.mem.sort([]const u8, where_lines, {}, lessText);
        try t.write(try t.join(record, "lines"), where_lines);
        if (left_lines.len > 0) {
            try t.out.print("prove.sh: pass {d} leaves {d} of {d} checks\n", .{ self.pass, left_lines.len, total });
        } else {
            try t.out.print("prove.sh: every check is proved ({d} checks)\n", .{total});
        }
    }
};

fn dump(w: *Io.Writer, v: Value) !void {
    switch (v) {
        .null => try w.writeAll("null"),
        .bool => |b| try w.writeAll(if (b) "true" else "false"),
        .integer => |i| try w.print("{d}", .{i}),
        .float => |f| try reprFloat(w, f),
        .number_string => |s| if (std.mem.indexOfAny(u8, s, ".eE") == null) try w.writeAll(s) else try reprFloat(w, try std.fmt.parseFloat(f64, s)),
        .string => |s| try dumpString(w, s),
        .array => |a| {
            try w.writeByte('[');
            for (a.items, 0..) |c, i| {
                if (i > 0) try w.writeAll(", ");
                try dump(w, c);
            }
            try w.writeByte(']');
        },
        .object => |o| {
            try w.writeByte('{');
            var it = o.iterator();
            var i: usize = 0;
            while (it.next()) |e| : (i += 1) {
                if (i > 0) try w.writeAll(", ");
                try dumpString(w, e.key_ptr.*);
                try w.writeAll(": ");
                try dump(w, e.value_ptr.*);
            }
            try w.writeByte('}');
        },
    }
}

fn dumpString(w: *Io.Writer, s: []const u8) !void {
    try w.writeByte('"');
    var view = std.unicode.Utf8View.initUnchecked(s);
    var it = view.iterator();
    while (it.nextCodepoint()) |c| {
        switch (c) {
            '"' => try w.writeAll("\\\""),
            '\\' => try w.writeAll("\\\\"),
            '\n' => try w.writeAll("\\n"),
            '\r' => try w.writeAll("\\r"),
            '\t' => try w.writeAll("\\t"),
            0x08 => try w.writeAll("\\b"),
            0x0c => try w.writeAll("\\f"),
            else => if (c >= first_printable and c <= last_printable) {
                try w.writeByte(@intCast(c));
            } else if (c >= surrogate_base) {
                const u = c - surrogate_base;
                try w.print("\\u{x:0>4}\\u{x:0>4}", .{ high_surrogate + (u >> surrogate_bits), low_surrogate + (u & surrogate_mask) });
            } else {
                try w.print("\\u{x:0>4}", .{c});
            },
        }
    }
    try w.writeByte('"');
}

fn reprFloat(w: *Io.Writer, f: f64) !void {
    var buf: [64]u8 = undefined;
    const sci = try std.fmt.bufPrint(&buf, "{e}", .{@abs(f)});
    const e_at = std.mem.indexOfScalar(u8, sci, 'e').?;
    const exponent = try std.fmt.parseInt(i32, sci[e_at + 1 ..], decimal);
    var digits_buf: [32]u8 = undefined;
    var n: usize = 0;
    for (sci[0..e_at]) |c| {
        if (c != '.') {
            digits_buf[n] = c;
            n += 1;
        }
    }
    const digits = digits_buf[0..n];
    if (std.math.signbit(f)) try w.writeByte('-');
    if (exponent <= fixed_low or exponent >= fixed_high) {
        try w.writeByte(digits[0]);
        if (digits.len > 1) {
            try w.writeByte('.');
            try w.writeAll(digits[1..]);
        }
        try w.print("e{c}{d:0>2}", .{ @as(u8, if (exponent < 0) '-' else '+'), @abs(exponent) });
        return;
    }
    if (exponent < 0) {
        try w.writeAll("0.");
        for (0..@intCast(-exponent - 1)) |_| try w.writeByte('0');
        try w.writeAll(digits);
        return;
    }
    const whole: usize = @intCast(exponent + 1);
    if (digits.len <= whole) {
        try w.writeAll(digits);
        for (0..whole - digits.len) |_| try w.writeByte('0');
        try w.writeAll(".0");
    } else {
        try w.writeAll(digits[0..whole]);
        try w.writeByte('.');
        try w.writeAll(digits[whole..]);
    }
}

fn tenths(x: f64) u64 {
    const bits: u64 = @bitCast(x);
    const fraction_bits = std.math.floatMantissaBits(f64);
    const exponent_bias = (1 << (std.math.floatExponentBits(f64) - 1)) - 1;
    const raw_exponent: i32 = @intCast((bits >> fraction_bits) & ((1 << std.math.floatExponentBits(f64)) - 1));
    const raw_fraction: u256 = bits & ((1 << fraction_bits) - 1);
    if (raw_exponent == 0 and raw_fraction == 0) return 0;
    const mantissa: u256 = if (raw_exponent == 0) raw_fraction else raw_fraction | (1 << fraction_bits);
    const shift: i32 = (if (raw_exponent == 0) 1 else raw_exponent) - exponent_bias - fraction_bits;
    const scaled = mantissa * tenths_per_unit;
    if (shift >= 0) return @intCast(scaled << @intCast(shift));
    if (-shift >= negligible_shift) return 0;
    const k: u8 = @intCast(-shift);
    const q = scaled >> k;
    const r = scaled - (q << k);
    const half: u256 = @as(u256, 1) << (k - 1);
    const up = r > half or (r == half and q % 2 == 1);
    return @intCast(q + @intFromBool(up));
}

fn fixed1(buf: []u8, x: f64) ![]const u8 {
    const t = tenths(x);
    return std.fmt.bufPrint(buf, "{d}.{d}", .{ t / tenths_per_unit, t % tenths_per_unit });
}

const Use = struct {
    share: f64,
    steps: i64,
    prover: []const u8,

    fn less(a: Use, b: Use) bool {
        if (a.share != b.share) return a.share < b.share;
        if (a.steps != b.steps) return a.steps < b.steps;
        return std.mem.order(u8, a.prover, b.prover) == .lt;
    }
};

const Limits = std.StringArrayHashMapUnmanaged(i64);

fn cheapest(gpa: Allocator, limits: Limits, goal: Value) !?Use {
    var best: ?Use = null;
    switch (field(goal, "proof_attempts")) {
        .object => |o| {
            var it = o.iterator();
            while (it.next()) |e| {
                const attempt = e.value_ptr.*;
                if (!std.mem.eql(u8, text(field(attempt, "result")), proved)) continue;
                const steps = integer(field(attempt, "steps"));
                const lower = try std.ascii.allocLowerString(gpa, e.key_ptr.*);
                const use: Use = if (limits.get(lower)) |limit|
                    .{ .share = @as(f64, @floatFromInt(steps * percent)) / @as(f64, @floatFromInt(limit)), .steps = steps, .prover = e.key_ptr.* }
                else
                    .{ .share = 0, .steps = steps, .prover = e.key_ptr.* };
                if (best == null or use.less(best.?)) best = use;
            }
        },
        else => {},
    }
    switch (field(goal, "transformations")) {
        .object => |o| {
            var it = o.iterator();
            while (it.next()) |e| {
                const children: []const Value = switch (e.value_ptr.*) {
                    .array => |a| a.items,
                    else => e.value_ptr[0..1],
                };
                if (children.len == 0) continue;
                var split: ?Use = null;
                var whole = true;
                for (children) |c| {
                    const part = try cheapest(gpa, limits, c) orelse {
                        whole = false;
                        break;
                    };
                    if (split == null or split.?.less(part)) split = part;
                }
                if (whole and (best == null or split.?.less(best.?))) best = split;
            }
        },
        else => {},
    }
    return best;
}

const Measured = struct {
    use: Use,
    where: []const u8,
    rule: []const u8,

    fn more(_: void, a: Measured, b: Measured) bool {
        if (a.use.less(b.use)) return false;
        if (b.use.less(a.use)) return true;
        const w = std.mem.order(u8, a.where, b.where);
        if (w != .eq) return w == .gt;
        return std.mem.order(u8, a.rule, b.rule) == .gt;
    }
};

fn lessShare(_: void, a: f64, b: f64) bool {
    return a < b;
}

fn margin(t: Tool, results: []const u8, prove: []const u8, share_percent: i64, listed: usize) !u8 {
    const gpa = t.gpa;
    const out = t.out;
    var limits: Limits = .empty;
    const script = try Io.Dir.cwd().readFileAlloc(t.io, prove, gpa, .limited(max_file_bytes));
    var lines = std.mem.splitScalar(u8, script, '\n');
    while (lines.next()) |line| {
        const provers = valueAfter(line, "--prover=", isNotSpace) orelse continue;
        const steps_text = valueAfter(line, "--steps=", std.ascii.isDigit) orelse continue;
        const steps = try std.fmt.parseInt(i64, steps_text, decimal);
        var names = std.mem.splitScalar(u8, provers, ',');
        while (names.next()) |name| {
            const lower = try std.ascii.allocLowerString(gpa, name);
            const slot = try limits.getOrPut(gpa, lower);
            if (!slot.found_existing or slot.value_ptr.* < steps) slot.value_ptr.* = steps;
        }
    }
    if (limits.count() == 0) {
        try out.print("proof_margin: prove.sh names no prover with a step limit\n", .{});
        return exit_failed;
    }
    var checks: std.ArrayList(Measured) = .empty;
    var unproved: std.ArrayList([]const u8) = .empty;
    for (try t.sparkFiles(results)) |name| {
        const unit = try t.load(try t.join(results, name));
        for (items(field(unit, "proof"))) |check| {
            const where = try std.fmt.allocPrint(gpa, "{s}:{s}:{s}", .{ text(field(check, "file")), text(field(check, "line")), text(field(check, "col")) });
            var worst: ?Use = null;
            var whole = true;
            for (items(field(check, "check_tree"))) |g| {
                const part = try cheapest(gpa, limits, g) orelse {
                    whole = false;
                    continue;
                };
                if (worst == null or worst.?.less(part)) worst = part;
            }
            if (!std.mem.eql(u8, text(field(check, "severity")), informational) or !whole) {
                try unproved.append(gpa, where);
                continue;
            }
            try checks.append(gpa, .{ .use = worst orelse .{ .share = 0, .steps = 0, .prover = "none" }, .where = where, .rule = text(field(check, "rule")) });
        }
    }
    std.mem.sort(Measured, checks.items, {}, Measured.more);
    const count = checks.items.len;
    const limit_names = try gpa.dupe([]const u8, limits.keys());
    std.mem.sort([]const u8, limit_names, {}, lessText);
    try out.print("proof_margin: {d} checks proved by a prover; step limits ", .{count});
    for (limit_names, 0..) |name, i| {
        if (i > 0) try out.writeAll(", ");
        try out.print("{s} {d}", .{ name, limits.get(name).? });
    }
    try out.print("; allowed {d}% of a limit\n", .{share_percent});
    var buf: [4][64]u8 = undefined;
    if (count > 0) {
        const shares = try gpa.alloc(f64, count);
        for (checks.items, 0..) |c, i| shares[i] = c.use.share;
        std.mem.sort(f64, shares, {}, lessShare);
        try out.print("proof_margin: largest share {s}%, 99.9th percentile {s}%, 99th percentile {s}%\n", .{
            try fixed1(&buf[0], shares[count - 1]),
            try fixed1(&buf[1], shares[count * nine_nine_nine / per_mille]),
            try fixed1(&buf[2], shares[count * ninety_nine / percent]),
        });
    }
    for (checks.items[0..@min(listed, count)]) |c| {
        try out.print("  {s: >" ++ std.fmt.comptimePrint("{d}", .{share_width}) ++ "}% {s: >" ++ std.fmt.comptimePrint("{d}", .{steps_width}) ++ "} {s: <" ++ std.fmt.comptimePrint("{d}", .{prover_width}) ++ "} {s: <" ++ std.fmt.comptimePrint("{d}", .{where_width}) ++ "} {s}\n", .{ try fixed1(&buf[0], c.use.share), try std.fmt.bufPrint(&buf[3], "{d}", .{c.use.steps}), c.use.prover, c.where, c.rule });
    }
    for (unproved.items) |where| try out.print("proof_margin: unproved: {s}\n", .{where});
    var over = false;
    for (checks.items) |c| {
        if (c.use.share > @as(f64, @floatFromInt(share_percent))) {
            over = true;
            try out.print("proof_margin: {s} ({s}) needs {d} steps of {s}, {s}% of its limit\n", .{ c.where, c.rule, c.use.steps, c.use.prover, try fixed1(&buf[0], c.use.share) });
        }
    }
    return if (over or unproved.items.len > 0 or count == 0) exit_failed else 0;
}

fn isNotSpace(c: u8) bool {
    return !std.ascii.isWhitespace(c);
}

fn valueAfter(line: []const u8, prefix: []const u8, comptime accept: fn (u8) bool) ?[]const u8 {
    var from: usize = 0;
    while (std.mem.indexOfPos(u8, line, from, prefix)) |at| {
        const start = at + prefix.len;
        var end = start;
        while (end < line.len and accept(line[end])) end += 1;
        if (end > start) return line[start..end];
        from = start;
    }
    return null;
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.arena.allocator();
    const args = try init.minimal.args.toSlice(gpa);
    var buffer: [io_buffer]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(init.io, &buffer);
    const tool: Tool = .{ .io = init.io, .gpa = gpa, .out = &stdout.interface };
    defer stdout.interface.flush() catch {};
    if (args.len == 5 and std.mem.eql(u8, args[1], "tally")) {
        const tally: Tally = .{ .tool = tool, .pass = try std.fmt.parseInt(i64, args[2], decimal) };
        try tally.run(args[3], args[4]);
        return;
    }
    if (args.len == 6 and std.mem.eql(u8, args[1], "margin")) {
        const status = try margin(tool, args[2], args[3], try std.fmt.parseInt(i64, args[4], decimal), try std.fmt.parseInt(usize, args[5], decimal));
        try stdout.interface.flush();
        std.process.exit(status);
    }
    std.debug.print("usage: proof_tool tally PASS RESULTS RECORD | proof_tool margin RESULTS PROVE_SH SHARE_PERCENT LISTED\n", .{});
    std.process.exit(exit_usage);
}
