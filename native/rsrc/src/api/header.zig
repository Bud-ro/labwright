const api = @import("../api.zig");
const std = @import("std");
const Key = api.Key;

/// DRAFT: a row, or a uint32_t that has no value
pub const none: u32 = std.math.maxInt(u32);

/// DRAFT: a table, or a uint16_t that has no value
pub const no_table: u16 = std.math.maxInt(u16);

/// DRAFT: a field index that has no value
pub const no_field: u16 = std.math.maxInt(u16);

/// DRAFT: The outcome of a function that can fail. The functions take and return it as an int32_t.
pub const Status = enum(i32) {
    /// DRAFT: the call succeeded
    ok = 0,
    /// DRAFT: the bytes are not an RSRC file, nor a PNG image that carries one
    not_rsrc = 1,
    /// DRAFT: a size passes what the reader will allocate: see the function
    too_large = 2,
    /// DRAFT: memory ran out
    out_of_memory = 3,
    /// DRAFT: lw_emit: the buffer is smaller than the file, whose size *len holds
    buffer_too_small = 4,
    /// DRAFT: lw_edit_commit: the new tables do not describe a file, as the lw_refusal says;
    /// lw_edit_table: a table that is not stored
    invalid_edit = 5,
    /// DRAFT: the bytes are a PNG image that carries no RSRC file
    no_file_inside = 6,
    /// DRAFT: the bytes begin as an RSRC file or a PNG image but end before the end they give themselves;
    /// bytes that are a non-empty proper prefix of the six-byte RSRC magic are truncated too
    truncated = 7,
    /// DRAFT: the bytes begin as an RSRC file, or a PNG image that carries one, but what follows does not
    /// hold together: an offset or count points where nothing can be, or a checksum does not match.
    /// lw_emit: stored tables that do not describe a file, which no document from lw_parse or
    /// lw_edit_commit has
    damaged = 8,
    /// DRAFT: a null pointer where one is needed, or a value the function does not take: see the function
    bad_argument = 9,
    _,
};

/// DRAFT: A run of bytes in a pool: `len` bytes from offset `at`.
pub const Span = extern struct {
    at: u32,
    len: u32,

    /// DRAFT: The empty span.
    pub const empty: Span = .{ .at = 0, .len = 0 };

    /// DRAFT: The span of the same bytes as `s`, a span of any kind.
    pub fn of(s: anytype) Span {
        return .{ .at = s.at, .len = s.len };
    }
};

/// DRAFT: The stage byte of a version word.
pub const VersionStage = enum(u8) {
    development = 0x20,
    alpha = 0x40,
    beta = 0x60,
    release = 0x80,
    _,
};

/// DRAFT: A type code: the key of a row of LW_T_TYPE_CODE.
pub const TypeCodeKey = Key(.type_code, u8);

/// DRAFT: A class code. With its heap, it is the key of a row of LW_T_CLASS.
pub const ClassCodeKey = Key(.class, u16);
