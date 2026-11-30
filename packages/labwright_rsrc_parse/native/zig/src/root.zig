const std = @import("std");
const Allocator = std.mem.Allocator;
const builder = @import("builder.zig");
const emit_file = @import("emit.zig");
const heap = @import("heap.zig");

pub const container = @import("container.zig");
pub const inflate = @import("inflate.zig");
pub const tables = @import("tables.zig");

pub const Diagnostic = container.Diagnostic;
pub const Edit = emit_file.Edit;
pub const emitAfter = emit_file.emitAfter;
pub const EmitError = emit_file.Error;
pub const EmitOptions = emit_file.Options;
pub const LooseSection = tables.LooseSection;
pub const ParseError = container.ParseError;
pub const Tables = tables.Tables;

pub const Span = struct {
    at: u32,
    len: u32,

    pub fn of(arena: []const u8, at: u32, len: u32) []const u8 {
        return arena[at..][0..len];
    }

    pub fn in(span: Span, arena: []const u8) []const u8 {
        return arena[span.at..][0..span.len];
    }
};

pub const Range = struct {
    first: u32,
    count: u32,
};

pub fn Rect(comptime Edge: type) type {
    return struct { top: Edge, left: Edge, bottom: Edge, right: Edge };
}

pub const ParseOptions = struct {
    heaps: bool = true,
    diagnostic: ?*Diagnostic = null,
};

pub const Doc = struct {
    gpa: Allocator,
    file: []const u8,
    tables: Tables,
    sealed: builder.Sealed,

    pub fn parse(gpa: Allocator, file: []const u8, options: ParseOptions) ParseError!Doc {
        var scratch: Diagnostic = .{};
        var b: builder.Builder = .{ .gpa = gpa };
        defer b.deinit();
        try container.parse(&b, file, options.diagnostic orelse &scratch);
        try inflate.inflateSections(&b, file);
        if (options.heaps) try heap.walkHeaps(&b, file);
        return seal(&b, file);
    }

    pub fn ofSections(gpa: Allocator, file: []const u8, inflated: []const u8, sections: []const LooseSection, options: ParseOptions) error{ OutOfMemory, BadSectionSpan }!Doc {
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
            rows.items(.sec_rel)[row] = section.sec_rel;
            rows.items(.stored_at)[row] = section.stored_at;
            rows.items(.stored_len)[row] = section.stored_len;
            rows.items(.body_at)[row] = section.body_at;
            rows.items(.body_len)[row] = section.body_len;
            rows.items(.compressed)[row] = @intFromBool(section.compressed != 0);
        }
        b.inflated = try gpa.dupe(u8, inflated);
        if (options.heaps) try heap.walkHeaps(&b, file);
        return seal(&b, file);
    }

    fn seal(b: *builder.Builder, file: []const u8) Allocator.Error!Doc {
        const sealed = try b.seal();
        return .{ .gpa = b.gpa, .file = file, .tables = sealed.tables, .sealed = sealed };
    }

    pub fn deinit(doc: Doc) void {
        var sealed = doc.sealed;
        sealed.deinit(doc.gpa);
    }

    pub fn emit(doc: *const Doc, gpa: Allocator, edits: []const Edit, options: EmitOptions) EmitError![]u8 {
        return emit_file.emit(gpa, &doc.tables, doc.file, edits, options);
    }

    pub fn body(doc: *const Doc, section: tables.SectionId) []const u8 {
        const row = @backingInt(section);
        const sections = doc.tables.section;
        const arena = if (sections.items(.compressed)[row] != 0) doc.tables.inflated else doc.file;
        return Span.of(arena, sections.items(.body_at)[row], sections.items(.body_len)[row]);
    }

    pub fn stored(doc: *const Doc, section: tables.SectionId) []const u8 {
        const row = @backingInt(section);
        const sections = doc.tables.section;
        return Span.of(doc.file, sections.items(.stored_at)[row], sections.items(.stored_len)[row]);
    }

    pub fn text(doc: *const Doc, at: u32, len: u32) []const u8 {
        return Span.of(doc.tables.strings, at, len);
    }

    pub fn name(doc: *const Doc) ?[]const u8 {
        const rows = doc.tables.container;
        if (rows.len == 0 or rows.items(.name_len)[0] == 0) return null;
        return Span.of(doc.file, rows.items(.name_at)[0], rows.items(.name_len)[0]);
    }

    pub fn layout(doc: *const Doc) tables.Layout {
        var out: tables.Layout = std.mem.zeroes(tables.Layout);
        const object_bytes = doc.sealed.object.bytes[0..std.MultiArrayList(tables.Object).capacityInBytes(doc.sealed.object.capacity)];
        const buffers = [tables.buffer_count][]const u8{ object_bytes, doc.sealed.storage, doc.tables.inflated };
        for (buffers, &out.buffer_address, &out.buffer_size) |buffer, *address, *size| {
            address.* = if (buffer.len == 0) 0 else @intFromPtr(buffer.ptr);
            size.* = buffer.len;
        }
        inline for (comptime builder.fieldNames(tables.Lists)) |table| {
            const slice = @field(doc.tables, table);
            const buffer = buffers[@backingInt(@field(tables.table_buffers, table))];
            inline for (comptime builder.fieldNames(@field(tables.rows, table)), 0..) |field, i| {
                const column = @backingInt(@field(tables.ColumnId, table ++ "_" ++ field));
                out.column_len[column] = slice.len;
                out.column_offset[column] = if (slice.len == 0) 0 else @intFromPtr(slice.ptrs[i]) - @intFromPtr(buffer.ptr);
            }
        }
        inline for (comptime builder.fieldNames(@TypeOf(tables.arena_buffers))) |arena| {
            const slice: []const u8 = @field(doc.tables, arena);
            const buffer = buffers[@backingInt(@field(tables.arena_buffers, arena))];
            const column = @backingInt(@field(tables.ColumnId, "arena_" ++ arena));
            out.column_len[column] = slice.len;
            out.column_offset[column] = if (slice.len == 0) 0 else @intFromPtr(slice.ptr) - @intFromPtr(buffer.ptr);
        }
        return out;
    }
};

test {
    _ = @import("bytes.zig");
    _ = @import("tests.zig");
    _ = inflate;
    _ = @import("raw_inflate.zig");
}
