const std = @import("std");
const c = @import("c");
const row_types = @import("rows.zig");
const doc_file = @import("doc.zig");
const parse_file = @import("parse.zig");
const emit_file = @import("emit.zig");
const enums_file = @import("enums.zig");
const lazy = @import("lazy.zig");

pub const Table = row_types.Table;
pub const Span = row_types.Span;
pub const Status = row_types.Status;
pub const Layer = row_types.Layer;
pub const FieldType = row_types.FieldType;
pub const Field = row_types.Field;
pub const Case = row_types.Case;
pub const TableInfo = row_types.TableInfo;
pub const none = row_types.none;
pub const no_table = row_types.no_table;
pub const no_field = row_types.no_field;
pub const row_align = doc_file.row_align;

pub const ParseError = parse_file.FileError;
pub const Error = lazy.Error;
pub const EmitError = emit_file.Error;
pub const EmitForm = emit_file.Form;

pub fn Rows(comptime t: Table) type {
    return []align(row_align) const t.Row();
}

/// What `Doc.rows` gives for `t`: the rows of a stored table, or of a derived one or an error.
pub fn RowsOf(comptime t: Table) type {
    return if (t.isStored()) Rows(t) else Error!Rows(t);
}

pub const Doc = opaque {
    fn of(d: *const Doc) *doc_file.Doc {
        return @ptrCast(@alignCast(@constCast(d)));
    }

    fn from(d: *doc_file.Doc) *Doc {
        return @ptrCast(d);
    }

    pub fn retain(d: *const Doc) void {
        d.of().retain();
    }

    pub fn release(d: *const Doc) void {
        d.of().release();
    }

    /// The document inside a section that holds a whole file, or null when the section holds none.
    /// The caller owns it, as it owns a document `parse` gives, and releases it; it stays valid after
    /// the outer document is released.
    pub fn open(d: *const Doc, section: u32) ?*Doc {
        const inner = d.of().openSection(section) orelse return null;
        inner.retain();
        return from(inner);
    }

    /// The rows of a stored table, which cannot fail, or of a derived table, computed on first
    /// request; `error.OutOfMemory`, or `error.TooLarge` when a derived table or the pool would pass
    /// 4 GiB. A catalogue table is read with `catalogue`.
    pub fn rows(d: *const Doc, comptime t: Table) RowsOf(t) {
        if (comptime layerOf(t) == .catalogue) @compileError(@tagName(t) ++ " is a catalogue table: read it with catalogue(." ++ @tagName(t) ++ ")");
        if (comptime t.isStored()) return cast(t, lazy.held(d.of(), t));
        return cast(t, try lazy.table(d.of(), t));
    }

    pub fn rowBytes(d: *const Doc, t: Table) Error![]align(row_align) const u8 {
        return bytesOf(t, try lazy.table(d.of(), t));
    }

    pub fn pool(d: *const Doc) []const u8 {
        return d.of().publishedPool();
    }

    pub fn bytes(d: *const Doc, span: Span) []const u8 {
        return d.pool()[span.at..][0..span.len];
    }

    /// A text span of this document's rows in UTF-8. A catalogue row's span is read with
    /// `catalogueText`, never here.
    pub fn text(d: *const Doc, span: Span) Error![]const u8 {
        const all = try d.rows(.utf8_text);
        var lo: usize = 0;
        var hi: usize = all.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const s = all[mid].source;
            if (s.at < span.at or (s.at == span.at and s.len < span.len)) lo = mid + 1 else hi = mid;
        }
        if (lo < all.len and all[lo].source.at == span.at and all[lo].source.len == span.len) return d.bytes(all[lo].utf8);
        return d.bytes(span);
    }

    pub fn find(d: *const Doc, t: Table, key: u64) Error!?u32 {
        return lazy.find(d.of(), t, key);
    }

    /// The file the stored tables describe, as `lw_emit` writes it. `error.TooLarge` when it would
    /// pass 4 GiB; `error.Damaged` when the stored tables do not describe a file, which no document
    /// that `parse` or an edit gives has.
    pub fn emit(d: *const Doc, gpa: std.mem.Allocator, form: EmitForm) EmitError![]u8 {
        var p = try emit_file.plan(d.of(), form);
        defer p.deinit();
        const out = try gpa.alloc(u8, @intCast(p.total));
        errdefer gpa.free(out);
        try emit_file.write(&p, out);
        return out;
    }
};

/// Parses a file as `lw_parse` does. `error.TooLarge` when a size the file gives passes what the
/// library will allocate, or the file 4 GiB.
pub fn parse(bytes: []const u8) ParseError!*Doc {
    return Doc.from(try parse_file.parseFile(bytes));
}

pub fn status(e: ParseError) Status {
    return switch (e) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
        error.NotRsrc => .not_rsrc,
        error.NoFileInside => .no_file_inside,
        error.Truncated => .truncated,
        error.Damaged => .damaged,
    };
}

fn cast(comptime t: Table, r: lazy.Raw) Rows(t) {
    const p = r.ptr orelse return &.{};
    const many: [*]align(row_align) const t.Row() = @ptrCast(@alignCast(p));
    return many[0..r.count];
}

fn bytesOf(t: Table, r: lazy.Raw) []align(row_align) const u8 {
    const p = r.ptr orelse return &.{};
    const many: [*]align(row_align) const u8 = @ptrCast(@alignCast(p));
    return many[0 .. @as(usize, r.count) * row_types.rowSize(t)];
}

pub fn catalogue(comptime t: Table) error{OutOfMemory}!Rows(t) {
    comptime if (layerOf(t) != .catalogue) @compileError(@tagName(t) ++ " is not a catalogue table");
    return cast(t, try lazy.catalogueRows(t));
}

pub fn catalogueRowBytes(t: Table) error{OutOfMemory}![]align(row_align) const u8 {
    return bytesOf(t, try lazy.catalogueRows(t));
}

pub fn cataloguePool() error{OutOfMemory}![]const u8 {
    return enums_file.catalogueBytes();
}

/// A four-character code as the tables hold it, the first character in the high byte.
pub fn fourcc(comptime s: *const [4]u8) u32 {
    return row_types.fourcc(s);
}

/// The four characters of a code the tables hold.
pub fn fourccText(v: u32) [4]u8 {
    var out: [4]u8 = undefined;
    std.mem.writeInt(u32, &out, v, .big);
    return out;
}

/// The characters packed in `lw_object.short_text` or `lw_constant.label_short`, written to `buf`:
/// the bytes from the highest non-zero one down; empty for 0.
pub fn shortText(v: u32, buf: *[4]u8) []const u8 {
    buf.* = fourccText(v);
    const skip = @min(@clz(v) / 8, buf.len);
    return buf[skip..];
}

pub fn catalogueText(span: Span) error{OutOfMemory}![]const u8 {
    return (try cataloguePool())[span.at..][0..span.len];
}

pub fn catalogueFind(t: Table, key: u64) error{OutOfMemory}!?u32 {
    return lazy.catalogueFind(t, key);
}

pub fn describe(t: Table) *const TableInfo {
    return row_types.lw_describe(t.id()).?;
}

pub fn layerOf(t: Table) Layer {
    return if (t.isStored()) .stored else if (lazy.isCatalogue(t)) .catalogue else .derived;
}

pub fn Enum(comptime name: []const u8) type {
    if (comptime std.mem.eql(u8, name, "lw_sentinel")) @compileError("lw_sentinel is not an enumeration: LW_NO_TABLE and LW_NO_FIELD share a value; use none, no_table and no_field");
    return HeaderEnum(name);
}

const header_prefix = "LW_";

fn HeaderEnum(comptime name: []const u8) type {
    comptime {
        @setEvalBranchQuota(1_000_000);
        const decls = @typeInfo(c).@"struct".decl_names;
        const marker = "enum_" ++ name;
        const at = for (decls, 0..) |d, i| {
            if (std.mem.eql(u8, d, marker)) break i;
        } else @compileError(name ++ " is not an enumeration of the header");
        var first = at;
        while (first > 0 and std.mem.startsWith(u8, decls[first - 1], header_prefix) and @typeInfo(@TypeOf(@field(c, decls[first - 1]))) == .int) first -= 1;
        const count = at - first;
        var names: [count][:0]const u8 = undefined;
        var values: [count]u32 = undefined;
        for (decls[first..at], &names, &values) |d, *n, *v| {
            var lower: [d.len - header_prefix.len:0]u8 = undefined;
            _ = std.ascii.lowerString(&lower, d[header_prefix.len..]);
            const final = lower;
            n.* = &final;
            const x = @field(c, d);
            v.* = if (@typeInfo(@TypeOf(x)).int.signedness == .signed) @bitCast(@as(i32, x)) else x;
        }
        const final_names = names;
        const final_values = values;
        return @Enum(u32, .nonexhaustive, &final_names, &final_values);
    }
}
