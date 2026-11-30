const std = @import("std");
const Allocator = std.mem.Allocator;
const bytes = @import("bytes.zig");
const builder = @import("builder.zig");
const t = @import("tables.zig");

pub const Diagnostic = struct { detail: u64 = 0 };

pub const magic = "RSRC\r\n";
pub const header_size = 32;
pub const max_block_count = 100000;
pub const max_file_len = std.math.maxInt(u32);

pub const header = struct {
    pub const format_version = 6;
    pub const file_type = 8;
    pub const creator = 12;
    pub const info_offset = 16;
    pub const info_size = 20;
    pub const data_offset = 24;
    pub const data_size = 28;
};

pub const info = struct {
    pub const block_list_rel = 0x2c;
    pub const vi_name_offset = 0x30;
    pub const min_name_offset = 0x34;
};

pub const word_size = 4;

pub const block_entry = struct {
    pub const size = 12;
    pub const tag = 0;
    pub const section_count_minus1 = 4;
    pub const desc_rel = 8;
};

pub const descriptors_after_block_list = 8;
pub const pre_gap_size = 8;

pub const descriptor = struct {
    pub const size = 20;
    pub const sec_rel = 4;
    pub const space = 16;
};

pub const name_table = struct {
    pub const header_size = 12;
    pub const sec_rel = 4;
};

pub fn spaceWord(space: t.SectionSpace) u32 {
    return switch (space) {
        .own => 0xFFFFFFFF,
        .embedded => 0,
    };
}

pub fn hasMagic(file: []const u8) bool {
    return file.len >= magic.len and std.mem.eql(u8, file[0..magic.len], magic);
}

pub const ParseError = error{ OutOfMemory, TooLarge, TooSmall, BadMagic, InfoOffsetOutOfRange, TruncatedWord, ImplausibleBlockCount, TooManyDescriptors };

pub fn parse(b: *builder.Builder, file: []const u8, diagnostic: *Diagnostic) ParseError!void {
    const gpa = b.gpa;
    const length: u64 = file.len;
    if (length > max_file_len) return error.TooLarge;
    if (length < header_size) return error.TooSmall;
    if (!hasMagic(file)) return error.BadMagic;
    const info_offset: u64 = bytes.be32(file, header.info_offset);
    const data_offset: u64 = bytes.be32(file, header.data_offset);
    const data_size: u64 = bytes.be32(file, header.data_size);
    if (info_offset + info.vi_name_offset > length) {
        diagnostic.detail = info_offset;
        return error.InfoOffsetOutOfRange;
    }
    const count_pos = info_offset + bytes.be32(file, @intCast(info_offset + info.block_list_rel));
    if (count_pos + word_size > length) {
        diagnostic.detail = count_pos;
        return error.TruncatedWord;
    }
    const count: u64 = bytes.be32(file, @intCast(count_pos));
    if (count > max_block_count) {
        diagnostic.detail = count;
        return error.ImplausibleBlockCount;
    }

    const entries = count_pos + word_size;
    const block_count: usize = @intCast(@min(count + 1, (length - entries) / block_entry.size));
    const blocks = &b.lists.block;
    try builder.reserve(t.Block, blocks, gpa, block_count);
    blocks.len = block_count;
    for (blocks.items(.tag), blocks.items(.section_count_minus1), blocks.items(.desc_rel), 0..) |*tag, *minus1, *desc_rel, i| {
        const entry: usize = @intCast(entries + i * block_entry.size);
        tag.* = bytes.be32(file, entry + block_entry.tag);
        minus1.* = bytes.be32(file, entry + block_entry.section_count_minus1);
        desc_rel.* = bytes.be32(file, entry + block_entry.desc_rel);
    }

    const sections = &b.lists.section;
    const desc_base = count_pos + descriptors_after_block_list;
    const max_reads = length / descriptor.size + 1;
    var own_sections: usize = 0;
    for ([_]t.SectionSpace{ .own, .embedded }) |space| {
        var reads: u64 = 0;
        for (0..block_count) |block| {
            const final_entry = block == count;
            if (final_entry and space != .own) continue;
            const entry: usize = @intCast(entries + block * block_entry.size);
            if (!bytes.allPrintable(file[entry..][0..word_size])) continue;
            const section_count: u64 = @as(u64, blocks.items(.section_count_minus1)[block]) + 1;
            const descriptor_end: u64 = if (final_entry) name_table.header_size else descriptor.size;
            const first = desc_base + blocks.items(.desc_rel)[block];
            var index: u64 = 0;
            while (index < section_count) : (index += 1) {
                const at = first + index * descriptor.size;
                if (at + descriptor_end > length) break;
                reads += 1;
                if (reads > max_reads) {
                    diagnostic.detail = reads;
                    return error.TooManyDescriptors;
                }
                if (!final_entry and bytes.be32(file, @intCast(at + descriptor.space)) != spaceWord(space)) continue;
                const sec_rel = bytes.be32(file, @intCast(at + descriptor.sec_rel));
                const pos = data_offset + sec_rel;
                if (pos + word_size > length) continue;
                const stored: u64 = bytes.be32(file, @intCast(pos));
                if (stored > data_size or pos + word_size + stored > length) continue;
                const row = try builder.add(t.Section, sections, gpa);
                sections.items(.tag)[row] = blocks.items(.tag)[block];
                sections.items(.index)[row] = @intCast(index);
                sections.items(.space)[row] = space;
                sections.items(.sec_rel)[row] = sec_rel;
                sections.items(.stored_at)[row] = @intCast(pos + word_size);
                sections.items(.stored_len)[row] = @intCast(stored);
            }
        }
        if (space == .own) own_sections = sections.len;
    }

    const container = &b.lists.container;
    const row = try builder.add(t.Container, container, gpa);
    container.items(.format_version)[row] = bytes.be16(file, header.format_version);
    container.items(.file_type)[row] = bytes.be32(file, header.file_type);
    container.items(.creator)[row] = bytes.be32(file, header.creator);
    container.items(.info_offset)[row] = @intCast(info_offset);
    container.items(.info_size)[row] = bytes.be32(file, header.info_size);
    container.items(.data_offset)[row] = @intCast(data_offset);
    container.items(.data_size)[row] = @intCast(data_size);
    container.items(.own_sections)[row] = @intCast(own_sections);
    if (viName(file, info_offset)) |name| {
        container.items(.name_at)[row] = @intCast(name + 1);
        container.items(.name_len)[row] = file[name];
    }
}

fn viName(file: []const u8, info_offset: u64) ?usize {
    if (info_offset + info.min_name_offset <= file.len) {
        const rel: u64 = bytes.be32(file, @intCast(info_offset + info.vi_name_offset));
        const at = info_offset + rel;
        if (rel >= info.min_name_offset and at < file.len) {
            const start: usize = @intCast(at);
            const len: usize = file[start];
            if (len > 0 and start + 1 + len <= file.len and bytes.allPrintable(file[start + 1 ..][0..len])) return start;
        }
    }
    return bytes.trailingPascalStart(file);
}

pub const InfoLayout = struct {
    info: []const u8,
    block_list_rel: usize,
    block_count: usize,
    has_final_entry: bool,
    descriptor_count: usize,
    name_table_at: usize,
    name_at: usize,
    name_end: usize,

    pub const Error = error{ TooSmall, BadMagic, RegionOrder, InfoTooSmall, ImplausibleBlockListRel, BlockListOutOfRange, BlockEntriesOutOfRange, ImplausibleBlockCount };

    pub fn parse(file: []const u8, diagnostic: *Diagnostic) Error!InfoLayout {
        if (file.len < header_size) return error.TooSmall;
        if (!hasMagic(file)) return error.BadMagic;
        const info_offset: usize = bytes.be32(file, header.info_offset);
        const data_offset: usize = bytes.be32(file, header.data_offset);
        if (data_offset < header_size or data_offset > info_offset or info_offset > file.len) return error.RegionOrder;
        const area = file[info_offset..];
        if (area.len < info.vi_name_offset) return error.InfoTooSmall;
        const block_list_rel: usize = bytes.be32(area, info.block_list_rel);
        if (block_list_rel < info.vi_name_offset or block_list_rel > area.len) {
            diagnostic.detail = block_list_rel;
            return error.ImplausibleBlockListRel;
        }
        if (!hasMagic(area)) return error.BadMagic;
        if (block_list_rel + word_size > area.len) return error.BlockListOutOfRange;
        const block_count: usize = bytes.be32(area, block_list_rel);
        if (block_count > max_block_count) {
            diagnostic.detail = block_count;
            return error.ImplausibleBlockCount;
        }
        const entries = block_list_rel + word_size;
        const final_entry_at = entries + block_count * block_entry.size;
        if (final_entry_at > area.len) return error.BlockEntriesOutOfRange;
        const has_final_entry = final_entry_at + block_entry.size <= area.len and
            bytes.allPrintable(area[final_entry_at..][0..word_size]);
        const pre_gap_at = final_entry_at + if (has_final_entry) @as(usize, block_entry.size) else 0;

        const desc_base: u64 = block_list_rel + descriptors_after_block_list;
        const max_records: u64 = area.len / descriptor.size;
        var run_start: u64 = area.len;
        var run_end: u64 = 0;
        var clean = true;
        var reads: u64 = 0;
        var block: usize = 0;
        while (clean and block < block_count) : (block += 1) {
            const entry = entries + block * block_entry.size;
            const section_count: u64 = @as(u64, bytes.be32(area, entry + block_entry.section_count_minus1)) + 1;
            const first = desc_base + bytes.be32(area, entry + block_entry.desc_rel);
            var index: u64 = 0;
            while (index < section_count) : (index += 1) {
                const at = first + index * descriptor.size;
                reads += 1;
                if (at + descriptor.size > area.len or reads > max_records) {
                    clean = false;
                    break;
                }
                run_start = @min(run_start, at);
                run_end = @max(run_end, at + descriptor.size);
            }
        }
        clean = clean and run_end > run_start and run_start == pre_gap_at + pre_gap_size and
            (run_end - run_start) % descriptor.size == 0;
        const name_table_at: usize = if (clean) @intCast(run_end) else pre_gap_at;
        var name_at = area.len;
        var name_end = area.len;
        const declared: ?usize = if (block_list_rel == info.min_name_offset) bytes.be32(area, info.vi_name_offset) else null;
        named: {
            if (clean) if (declared) |at| {
                if (at >= name_table_at and at < area.len and area[at] > 0 and at + 1 + area[at] <= area.len) {
                    name_at = at;
                    name_end = at + 1 + area[at];
                    break :named;
                }
            };
            if (bytes.trailingPascalStart(area[name_table_at..])) |start| name_at = name_table_at + start;
        }
        return .{
            .info = area,
            .block_list_rel = block_list_rel,
            .block_count = block_count,
            .has_final_entry = has_final_entry,
            .descriptor_count = if (clean) @intCast((run_end - run_start) / descriptor.size) else 0,
            .name_table_at = name_table_at,
            .name_at = name_at,
            .name_end = name_end,
        };
    }

    pub fn blockListLength(layout: InfoLayout) usize {
        return word_size + (layout.block_count + @intFromBool(layout.has_final_entry)) * block_entry.size;
    }

    pub fn descriptorsAt(layout: InfoLayout) usize {
        return layout.block_list_rel + layout.blockListLength() + pre_gap_size;
    }

    pub fn nameTableSecRel(layout: InfoLayout) ?u32 {
        if (layout.name_at - layout.name_table_at != name_table.header_size) return null;
        return bytes.be32(layout.info, layout.name_table_at + name_table.sec_rel);
    }

    pub fn finalEntrySecRel(layout: InfoLayout) ?u32 {
        if (!layout.has_final_entry or layout.descriptor_count == 0) return null;
        const entry = layout.block_list_rel + word_size + layout.block_count * block_entry.size;
        const descriptors: u64 = layout.block_list_rel + descriptors_after_block_list;
        if (descriptors + bytes.be32(layout.info, entry + block_entry.desc_rel) != layout.name_table_at) return null;
        return layout.nameTableSecRel();
    }
};
