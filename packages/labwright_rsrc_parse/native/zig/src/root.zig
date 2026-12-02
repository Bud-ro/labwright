const std = @import("std");
const Allocator = std.mem.Allocator;
const builder = @import("builder.zig");
const emit_file = @import("emit.zig");

pub const block_layouts = @import("block_layouts.zig");
pub const blocks = @import("blocks.zig");
pub const bytes = @import("bytes.zig");
pub const catalogue = @import("catalogue.zig");
pub const container = @import("container.zig");
pub const data_space = @import("data_space.zig");
pub const heap = @import("heap.zig");
pub const images = @import("images.zig");
pub const codec = @import("codec.zig");
pub const inflate = @import("inflate.zig");
pub const raw_inflate = @import("raw_inflate.zig");
pub const accounting = @import("accounting.zig");
pub const compiled_code = @import("compiled_code.zig");
pub const instances = @import("instances.zig");
pub const links = @import("links.zig");
pub const snippet = @import("snippet.zig");
pub const spans = @import("spans.zig");
pub const tables = @import("tables.zig");
pub const type_map = @import("type_map.zig");
pub const types = @import("types.zig");

pub const Block = builder.Block;
pub const block_alignment = builder.block_alignment;
pub const Diagnostic = container.Diagnostic;
pub const Edit = emit_file.Edit;
pub const EmitError = emit_file.Error;
pub const EmitOptions = emit_file.Options;
pub const LooseSection = tables.LooseSection;
pub const ParseError = container.ParseError;
pub const SectionsError = error{ OutOfMemory, BadSectionSpan };
pub const TypeRun = types.Run;
pub const TypesError = error{ OutOfMemory, TooLarge };
pub const Tables = tables.Tables;

pub const ParseOptions = struct {
    heaps: bool = true,
    spans: bool = false,
    diagnostic: ?*Diagnostic = null,
};

pub const Doc = struct {
    block: Block,
    tables: Tables,

    pub fn parse(gpa: Allocator, file: []const u8, options: ParseOptions) ParseError!Doc {
        var scratch: Diagnostic = .{};
        var b: builder.Builder = .{ .gpa = gpa };
        defer b.deinit();
        try container.parse(&b, file, options.diagnostic orelse &scratch);
        try inflate.inflateSections(&b, file);
        if (options.heaps) try heap.walkHeaps(&b, file);
        if (options.spans) try spans.frameHeaps(&b, file);
        try types.decodeSections(&b, file);
        try blocks.decodeSections(&b, file);
        try instances.pair(&b, file);
        return .fromBlock(try b.seal(file));
    }

    pub fn fromSections(gpa: Allocator, file: []const u8, inflated: []const u8, sections: []const LooseSection, options: ParseOptions) SectionsError!Doc {
        var scratch: Diagnostic = .{};
        const diagnostic = options.diagnostic orelse &scratch;
        var b: builder.Builder = .{ .gpa = gpa };
        defer b.deinit();
        const list = &b.lists.section;
        try builder.reserve(tables.Section, list, gpa, sections.len);
        list.len = sections.len;
        const rows = list.slice();
        for (sections, 0..) |section, row| {
            const arena = if (section.compressed != 0) inflated else file;
            if (@as(u64, section.stored_at) + section.stored_len > file.len or @as(u64, section.body_at) + section.body_len > arena.len) {
                diagnostic.detail = row;
                return error.BadSectionSpan;
            }
            rows.items(.tag)[row] = section.tag;
            rows.items(.index)[row] = section.index;
            rows.items(.name_offset)[row] = container.unnamed;
            rows.items(.sec_rel)[row] = section.sec_rel;
            rows.items(.stored_at)[row] = section.stored_at;
            rows.items(.stored_len)[row] = section.stored_len;
            rows.items(.body_at)[row] = section.body_at;
            rows.items(.body_len)[row] = section.body_len;
            rows.items(.compressed)[row] = @intFromBool(section.compressed != 0);
        }
        b.inflated = try gpa.dupe(u8, inflated);
        if (options.heaps) try heap.walkHeaps(&b, file);
        if (options.spans) try spans.frameHeaps(&b, file);
        try types.decodeSections(&b, file);
        try blocks.decodeSections(&b, file);
        try instances.pair(&b, file);
        return .fromBlock(try b.seal(file));
    }

    pub fn fromTypes(gpa: Allocator, data: []const u8, run: TypeRun) TypesError!Doc {
        if (data.len > tables.max_file_bytes) return error.TooLarge;
        var b: builder.Builder = .{ .gpa = gpa };
        defer b.deinit();
        const list = &b.lists.section;
        const row = try builder.add(tables.Section, list, gpa);
        list.items(.name_offset)[row] = container.unnamed;
        list.items(.stored_len)[row] = @intCast(data.len);
        list.items(.body_len)[row] = @intCast(data.len);
        try types.decodeRun(&b, data, row, run);
        return .fromBlock(try b.seal(data));
    }

    pub fn fromBlock(block: Block) Doc {
        return .{ .block = block, .tables = builder.view(block) };
    }

    pub fn deinit(doc: Doc, gpa: Allocator) void {
        gpa.free(doc.block);
    }

    pub fn emit(doc: *const Doc, gpa: Allocator, edits: []const Edit, options: EmitOptions) EmitError![]u8 {
        return emit_file.emit(gpa, &doc.tables, edits, options);
    }

    pub fn body(doc: *const Doc, section: tables.SectionId) []const u8 {
        const row = @backingInt(section);
        const sections = doc.tables.section;
        const arena = if (sections.items(.compressed)[row] != 0) doc.tables.inflated else doc.tables.file;
        return arena[sections.items(.body_at)[row]..][0..sections.items(.body_len)[row]];
    }

    pub fn stored(doc: *const Doc, section: tables.SectionId) []const u8 {
        const row = @backingInt(section);
        const sections = doc.tables.section;
        return doc.tables.file[sections.items(.stored_at)[row]..][0..sections.items(.stored_len)[row]];
    }

    pub fn sectionName(doc: *const Doc, section: tables.SectionId) []const u8 {
        const row = @backingInt(section);
        const sections = doc.tables.section;
        return doc.tables.file[sections.items(.name_at)[row]..][0..sections.items(.name_len)[row]];
    }

    pub fn heapBody(doc: *const Doc, heap_row: tables.HeapId) []const u8 {
        return doc.body(doc.tables.heap.items(.section)[@backingInt(heap_row)]);
    }

    pub fn text(doc: *const Doc, at: u32, len: u32) []const u8 {
        return doc.tables.strings[at..][0..len];
    }

    pub fn name(doc: *const Doc) ?[]const u8 {
        const rows = doc.tables.container;
        if (rows.len == 0 or rows.items(.name_len)[0] == 0) return null;
        return doc.tables.file[rows.items(.name_at)[0]..][0..rows.items(.name_len)[0]];
    }
};

test {
    _ = bytes;
    _ = @import("tests.zig");
    _ = images;
    _ = inflate;
    _ = snippet;
    _ = spans;
    _ = raw_inflate;
}
