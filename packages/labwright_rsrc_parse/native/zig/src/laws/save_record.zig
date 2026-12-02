const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const Stage = lw.catalogue.ViVersionStage;
const Status = lw.catalogue.ViStatusFlag;
const Priority = lw.catalogue.ViPriority;
const Kind = lw.catalogue.ViKind;
const View = lw.blocks.View(.save_record);

pub const name = "save_record";
pub const holds_instance_files = true;

pub const Key = enum {
    sections,
    records,
    stage_development,
    stage_alpha,
    stage_beta,
    stage_release,
    stage_unnamed,
    version_of_first_vers,
    patch_or_build_set,
    subroutine,
    subroutine_priority_differs,
    kind_standard,
    kind_global,
    kind_control,
    kind_polymorphic,
    kind_facade,
    kind_method,
    kind_other,
    watermarked,
    ends_at_96,
    ends_at_120,
    ends_at_136,
    ends_at_137,
    ends_at_144,
    ends_at_160,
    ends_elsewhere,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const required = [_]Key{ .records, .stage_release, .stage_beta, .version_of_first_vers, .subroutine, .kind_standard, .kind_global, .kind_control, .kind_polymorphic, .kind_facade, .kind_method, .watermarked, .ends_at_96, .ends_at_120, .ends_at_136, .ends_at_137, .ends_at_144, .ends_at_160 };

const zero = [_]Key{ .stage_unnamed, .subroutine_priority_differs, .kind_other, .ends_elsewhere };

const watermarks = Status.evaluation_watermark.mask() | Status.student_watermark.mask();

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

fn stageKey(stage: Stage) Key {
    return switch (stage) {
        .development => .stage_development,
        .alpha => .stage_alpha,
        .beta => .stage_beta,
        .release => .stage_release,
        _ => .stage_unnamed,
    };
}

fn kindKey(kind: Kind) Key {
    return switch (kind) {
        .standard => .kind_standard,
        .global => .kind_global,
        .control => .kind_control,
        .polymorphic => .kind_polymorphic,
        .facade => .kind_facade,
        .method => .kind_method,
        else => .kind_other,
    };
}

fn endKey(len: usize) Key {
    return switch (len) {
        lw.blocks.offsetOf(.save_record, "unknown96") => .ends_at_96,
        lw.blocks.offsetOf(.save_record, "unknown120") => .ends_at_120,
        lw.blocks.offsetOf(.save_record, "unknown136") => .ends_at_136,
        lw.blocks.offsetOf(.save_record, "unknown137") => .ends_at_137,
        lw.blocks.offsetOf(.save_record, "unknown144") => .ends_at_144,
        lw.blocks.offsetOf(.save_record, "unknown144") + lw.blocks.fixedLen(lw.block_layouts.save_record[lw.block_layouts.save_record.len - 1]).? => .ends_at_160,
        else => .ends_elsewhere,
    };
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    const rows = tables.block_decode;
    if (rows.len != tables.section.len) return;
    for (tables.section.items(.tag), 0..) |tag, section| {
        if (tag != lw.catalogue.BlockTag.lvsr.word()) continue;
        add(row, .sections, 1);
        if (rows.items(.layout)[section] != .save_record or rows.items(.fault)[section] != .none) continue;
        const body = doc.body(common.sectionId(section));
        const view = View.init(body) orelse continue;
        add(row, .records, 1);
        const word = view.get("version_word");
        add(row, stageKey(word.stage), 1);
        add(row, .patch_or_build_set, @intFromBool(word.patch != 0 or word.build != 0));
        if (std.mem.indexOfScalar(u32, tables.section.items(.tag), lw.catalogue.BlockTag.vers.word())) |vers| {
            if (lw.data_space.versionWord(doc.body(common.sectionId(vers)))) |saved| add(row, .version_of_first_vers, @intFromBool(std.meta.eql(lw.blocks.Version.of(saved), word.version())));
        }
        const status = view.get("status_flags");
        const subroutine = status & Status.subroutine.mask() != 0;
        add(row, .subroutine, @intFromBool(subroutine));
        add(row, .subroutine_priority_differs, @intFromBool(subroutine != (view.named("priority", Priority) == .subroutine)));
        add(row, kindKey(view.named("vi_type", Kind)), 1);
        add(row, .watermarked, @intFromBool(status & watermarks != 0));
        add(row, endKey(body.len), 1);
    }
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    const sums = common.sum(Key, rows);
    std.debug.print("{s}:", .{name});
    inline for (comptime std.enums.values(Key)) |key| std.debug.print(" {s}={d}", .{ @tagName(key), sums.get(key) });
    std.debug.print("\n", .{});
    for (required) |key| {
        if (sums.get(key) == 0) report.fail(name, null, "{s}: expected some, actual 0", .{@tagName(key)});
    }
    if (sums.get(.records) != sums.get(.sections)) report.fail(name, null, "records: expected {d}, actual {d}", .{ sums.get(.sections), sums.get(.records) });
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
}
