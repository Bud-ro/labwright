const std = @import("std");
const Allocator = std.mem.Allocator;
const bytes = @import("bytes.zig");
const builder = @import("builder.zig");
const t = @import("tables.zig");

pub const Diagnostic = struct { detail: u64 = 0 };

pub const magic = "RSRC\r\n";
pub const header_size = 32;
pub const max_block_count = 100000;
pub const max_file_len = t.max_file_bytes;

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
    pub const reserved = header_size;
    pub const block_list_rel = 0x2c;
    pub const name_table_rel = 0x30;
    pub const min_block_list_rel = 0x34;
};

pub const word_size = 4;

pub const block_entry = struct {
    pub const size = 12;
    pub const tag = 0;
    pub const section_count_minus1 = 4;
    pub const desc_rel = 8;
};

pub const descriptor = struct {
    pub const size = 20;
    pub const section_id = 0;
    pub const name_offset = 4;
    pub const word8 = 8;
    pub const sec_rel = 12;
    pub const word16 = 16;
};

pub const unnamed = 0xFFFFFFFF;

pub const FileType = enum(u32) {
    vi = std.mem.readInt(u32, "LVIN", .big),
    control = std.mem.readInt(u32, "LVCC", .big),
    menu = std.mem.readInt(u32, "LMNU", .big),
    library = std.mem.readInt(u32, "LVAR", .big),
    _,
};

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
    if (info_offset + info.name_table_rel > length) {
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
    const names_at = nameTableAt(file, info_offset);
    const max_reads = length / descriptor.size + 1;
    var reads: u64 = 0;
    for (0..block_count) |block| {
        const entry: usize = @intCast(entries + block * block_entry.size);
        if (!bytes.allPrintable(file[entry..][0..word_size])) continue;
        const section_count: u64 = @as(u64, blocks.items(.section_count_minus1)[block]) + 1;
        const first = count_pos + blocks.items(.desc_rel)[block];
        var index: u64 = 0;
        while (index < section_count) : (index += 1) {
            const at = first + index * descriptor.size;
            if (at + descriptor.size > length) break;
            reads += 1;
            if (reads > max_reads) {
                diagnostic.detail = reads;
                return error.TooManyDescriptors;
            }
            const record = file[@intCast(at)..][0..descriptor.size];
            const sec_rel = bytes.be32(record, descriptor.sec_rel);
            const pos = data_offset + sec_rel;
            if (pos + word_size > length) continue;
            const stored: u64 = bytes.be32(file, @intCast(pos));
            if (stored > data_size or pos + word_size + stored > length) continue;
            const name_offset = bytes.be32(record, descriptor.name_offset);
            const row = try builder.add(t.Section, sections, gpa);
            sections.items(.tag)[row] = blocks.items(.tag)[block];
            sections.items(.index)[row] = @intCast(index);
            sections.items(.section_id)[row] = @bitCast(bytes.be32(record, descriptor.section_id));
            sections.items(.name_offset)[row] = name_offset;
            sections.items(.word16)[row] = bytes.be32(record, descriptor.word16);
            sections.items(.sec_rel)[row] = sec_rel;
            sections.items(.stored_at)[row] = @intCast(pos + word_size);
            sections.items(.stored_len)[row] = @intCast(stored);
            if (name_offset == unnamed) continue;
            if (names_at) |table| if (pascalAt(file, table + name_offset)) |start| {
                sections.items(.name_at)[row] = @intCast(start + 1);
                sections.items(.name_len)[row] = file[start];
            };
        }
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
    if (names_at) |table| if (pascalAt(file, table)) |start| {
        container.items(.name_at)[row] = @intCast(start + 1);
        container.items(.name_len)[row] = file[start];
    };
}

pub fn firstStored(file: []const u8, tag: u32) ?[]const u8 {
    const length: u64 = file.len;
    if (length > max_file_len or length < header_size or !hasMagic(file)) return null;
    const info_offset: u64 = bytes.be32(file, header.info_offset);
    const data_offset: u64 = bytes.be32(file, header.data_offset);
    const data_size: u64 = bytes.be32(file, header.data_size);
    if (info_offset + info.name_table_rel > length) return null;
    const count_pos = info_offset + bytes.be32(file, @intCast(info_offset + info.block_list_rel));
    if (count_pos + word_size > length) return null;
    const count: u64 = bytes.be32(file, @intCast(count_pos));
    if (count > max_block_count) return null;
    const entries = count_pos + word_size;
    const block_count: usize = @intCast(@min(count + 1, (length - entries) / block_entry.size));
    const max_reads = length / descriptor.size + 1;
    var reads: u64 = 0;
    var found: ?[]const u8 = null;
    for (0..block_count) |block| {
        const entry: usize = @intCast(entries + block * block_entry.size);
        if (!bytes.allPrintable(file[entry..][0..word_size])) continue;
        const section_count: u64 = @as(u64, bytes.be32(file, entry + block_entry.section_count_minus1)) + 1;
        const first = count_pos + bytes.be32(file, entry + block_entry.desc_rel);
        const held = if (first + descriptor.size > length) 0 else @min(section_count, (length - first) / descriptor.size);
        reads += held;
        if (reads > max_reads) return null;
        if (found != null or bytes.be32(file, entry + block_entry.tag) != tag) continue;
        for (0..@intCast(held)) |index| {
            const at: usize = @intCast(first + index * descriptor.size);
            const pos = data_offset + bytes.be32(file, at + descriptor.sec_rel);
            if (pos + word_size > length) continue;
            const stored: u64 = bytes.be32(file, @intCast(pos));
            if (stored > data_size or pos + word_size + stored > length) continue;
            found = file[@intCast(pos + word_size)..][0..@intCast(stored)];
            break;
        }
    }
    return found;
}

fn nameTableAt(file: []const u8, info_offset: u64) ?u64 {
    if (info_offset + info.min_block_list_rel > file.len) return null;
    const rel: u64 = bytes.be32(file, @intCast(info_offset + info.name_table_rel));
    return if (rel >= info.min_block_list_rel) info_offset + rel else null;
}

fn pascalAt(file: []const u8, at: u64) ?usize {
    if (at >= file.len) return null;
    const start: usize = @intCast(at);
    return if (start + 1 + file[start] <= file.len) start else null;
}

pub const InfoLayout = struct {
    info: []const u8,
    block_list_rel: usize,
    block_count: usize,
    descriptor_count: usize,
    name_table_at: usize,

    pub const Error = error{ TooSmall, BadMagic, RegionOrder, InfoTooSmall, ImplausibleBlockListRel, BlockListOutOfRange, BlockEntriesOutOfRange, ImplausibleBlockCount };

    pub fn parse(file: []const u8, diagnostic: *Diagnostic) Error!InfoLayout {
        if (file.len < header_size) return error.TooSmall;
        if (!hasMagic(file)) return error.BadMagic;
        const info_offset: usize = bytes.be32(file, header.info_offset);
        const data_offset: usize = bytes.be32(file, header.data_offset);
        if (data_offset < header_size or data_offset > info_offset or info_offset > file.len) return error.RegionOrder;
        const area = file[info_offset..];
        if (area.len < info.name_table_rel) return error.InfoTooSmall;
        const block_list_rel: usize = bytes.be32(area, info.block_list_rel);
        if (block_list_rel < info.name_table_rel or block_list_rel > area.len) {
            diagnostic.detail = block_list_rel;
            return error.ImplausibleBlockListRel;
        }
        if (!hasMagic(area)) return error.BadMagic;
        if (block_list_rel + word_size > area.len) return error.BlockListOutOfRange;
        const stored_count: usize = bytes.be32(area, block_list_rel);
        if (stored_count > max_block_count) {
            diagnostic.detail = stored_count;
            return error.ImplausibleBlockCount;
        }
        const entries = block_list_rel + word_size;
        const block_count = stored_count + 1;
        if (entries + block_count * block_entry.size > area.len) return error.BlockEntriesOutOfRange;
        var layout: InfoLayout = .{ .info = area, .block_list_rel = block_list_rel, .block_count = block_count, .descriptor_count = 0, .name_table_at = entries + block_count * block_entry.size };

        var at: u64 = layout.name_table_at;
        for (0..block_count) |block| {
            const entry = entries + block * block_entry.size;
            const section_count: u64 = @as(u64, bytes.be32(area, entry + block_entry.section_count_minus1)) + 1;
            if (block_list_rel + @as(u64, bytes.be32(area, entry + block_entry.desc_rel)) != at) return layout;
            at += section_count * descriptor.size;
            if (at > area.len) return layout;
        }
        if (block_list_rel == info.min_block_list_rel and bytes.be32(area, info.name_table_rel) != at) return layout;
        layout.descriptor_count = @intCast((at - layout.name_table_at) / descriptor.size);
        layout.name_table_at = @intCast(at);
        return layout;
    }

    pub fn descriptorsAt(layout: InfoLayout) usize {
        return layout.block_list_rel + word_size + layout.block_count * block_entry.size;
    }

    pub fn names(layout: InfoLayout) []const u8 {
        return layout.info[layout.name_table_at..];
    }
};
