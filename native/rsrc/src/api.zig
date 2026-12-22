//! DRAFT: The declarations of every table, row and enumeration, by the file of `api/` that declares
//! each, and every declaration also named here alone, as the library's code names it. `c.zig` maps
//! them to the C header.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");

pub const none = schema.none;
pub const no_table = schema.no_table;
pub const no_field = schema.no_field;
pub const Span = lw.Span;
pub const Fourcc = lw.Fourcc;
pub const FloatBits = schema.FloatBits;
pub const VersionWord = lw.VersionWord;
pub const VersionStage = lw.VersionWord.Stage;

pub const Table = lw.Table;
