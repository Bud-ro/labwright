const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const t = lw.tables;
const blocks = lw.blocks;
const Field = blocks.Field;
const Layout = t.BlockLayout;

pub const name = "block_fields";
pub const holds_instance_files = true;
pub const golden = "block_fields.txt";

pub const Stat = struct {
    values: u64 = 0,
    sum: u64 = 0,

    fn add(stat: *Stat, value: u64) void {
        stat.values += 1;
        stat.sum +%= value;
    }
};

fn slotsOf(comptime list: []const Field) usize {
    comptime var slots: usize = 0;
    inline for (list) |field| slots += switch (field.kind) {
        .int, .version, .float, .words => 1,
        .records => |records| slotsOf(records.fields),
        else => 0,
    };
    return slots;
}

fn namesOf(comptime prefix: []const u8, comptime list: []const Field) []const []const u8 {
    comptime var names: []const []const u8 = &.{};
    inline for (list) |field| names = names ++ switch (field.kind) {
        .int, .version, .float, .words => &[_][]const u8{prefix ++ "." ++ field.name},
        .records => |records| namesOf(prefix ++ "." ++ field.name, records.fields),
        else => &[_][]const u8{},
    };
    return names;
}

const lookup_branches = 1 << 16;

fn slotsBefore(comptime layout: ?Layout) usize {
    @setEvalBranchQuota(lookup_branches);
    comptime var at: usize = 0;
    inline for (comptime std.enums.values(Layout)) |declared| {
        if (layout == declared) return at;
        if (declared != .none) at += slotsOf(lw.block_layouts.fieldsOf(declared));
    }
    return at;
}

const slot_names: [slotsBefore(null)][]const u8 = names: {
    @setEvalBranchQuota(lookup_branches);
    var all: []const []const u8 = &.{};
    for (std.enums.values(Layout)) |layout| {
        if (layout != .none) all = all ++ namesOf(@tagName(layout), lw.block_layouts.fieldsOf(layout));
    }
    break :names all[0..slotsBefore(null)].*;
};

pub const Row = [slot_names.len]Stat;

pub const empty: Row = @splat(.{});

fn bitsOf(value: anytype) u64 {
    return @as(@Int(.unsigned, @bitSizeOf(@TypeOf(value))), @bitCast(value));
}

fn addRecord(comptime list: []const Field, record: *const blocks.Record(list), stats: []Stat) Allocator.Error!void {
    comptime var slot: usize = 0;
    inline for (list) |field| {
        const held = record.get(field.name);
        const present = if (field.optional) held != null else true;
        const value = if (field.optional) held orelse undefined else held;
        switch (field.kind) {
            .int, .float => if (present) stats[slot].add(bitsOf(value)),
            .version => if (present) stats[slot].add(blocks.version_scalar.get(record.body, record.starts[comptime indexOf(list, field.name)])),
            .words => if (present) {
                for (0..value.len()) |index| stats[slot].add(bitsOf(value.at(index)));
            },
            .records => |records| if (present) {
                var run_of = value;
                while (try run_of.next()) |entry| try addRecord(records.fields, &entry, stats[slot..][0..comptime slotsOf(records.fields)]);
            },
            else => {},
        }
        slot += comptime switch (field.kind) {
            .int, .version, .float, .words => 1,
            .records => |records| slotsOf(records.fields),
            else => 0,
        };
    }
}

fn indexOf(comptime list: []const Field, comptime field: []const u8) usize {
    inline for (list, 0..) |candidate, index| {
        if (comptime std.mem.eql(u8, candidate.name, field)) return index;
    }
    unreachable;
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const rows = tables.block_decode;
    const library = tables.container.len != 0 and tables.container.items(.file_type)[0] == @backingInt(lw.container.FileType.library);
    const version: ?blocks.Version = if (library) null else if (std.mem.indexOfScalar(u32, tables.section.items(.tag), lw.catalogue.BlockTag.vers.word())) |vers| saved: {
        break :saved if (lw.data_space.versionWord(doc.stored(common.sectionId(vers)))) |word| .of(word) else null;
    } else null;
    for (rows.items(.layout), rows.items(.fault), 0..) |layout, fault, section| {
        if (fault != .none) continue;
        switch (layout) {
            .none => {},
            inline else => |declared| {
                const list = comptime lw.block_layouts.fieldsOf(declared);
                const first = comptime slotsBefore(declared);
                if (comptime slotsOf(list) == 0) continue;
                const view = try blocks.View(declared).initIn(.{ .gpa = vi.gpa, .version = version }, doc.body(common.sectionId(section))) orelse continue;
                try addRecord(list, &view, row[first..][0..comptime slotsOf(list)]);
            },
        }
    }
}

fn line(buffer: []u8, slot: usize, stat: Stat) []const u8 {
    return std.fmt.bufPrint(buffer, "{s} {d} {x:0>16}", .{ slot_names[slot], stat.values, stat.sum }) catch unreachable;
}

const max_line = 256;

pub fn finish(report: *Report, _: []const []const u8, rows: []const Row) !void {
    var total: Row = empty;
    for (rows) |row| {
        for (&total, row) |*to, from| {
            to.values += from.values;
            to.sum +%= from.sum;
        }
    }
    var buffer: [max_line]u8 = undefined;
    if (report.update) {
        var text: std.Io.Writer.Allocating = .init(report.arena);
        for (total, 0..) |stat, slot| try text.writer.print("{s}\n", .{line(&buffer, slot, stat)});
        return report.write(golden, text.written());
    }
    var want = std.mem.tokenizeScalar(u8, try report.read(golden), '\n');
    var listed: usize = 0;
    while (want.next()) |expected| : (listed += 1) {
        if (listed >= total.len) continue;
        const actual = line(&buffer, listed, total[listed]);
        if (!std.mem.eql(u8, expected, actual)) report.fail(name, null, "expected {s}, actual {s}", .{ expected, actual });
    }
    if (listed != total.len) report.fail(name, null, "the field file names {d} fields, the layouts declare {d}", .{ listed, total.len });
}

test addRecord {
    const list = comptime lw.block_layouts.fieldsOf(.max_uid);
    const view = blocks.View(.max_uid).init(&.{ 0, 0, 1, 2 }).?;
    var stats: [slotsOf(list)]Stat = @splat(.{});
    try addRecord(list, &view, &stats);
    try std.testing.expectEqualSlices(Stat, &.{.{ .values = 1, .sum = 0x102 }}, &stats);
    try std.testing.expectEqualStrings("max_uid.max_uid", slot_names[slotsBefore(.max_uid)]);
}
