//! KEEP: Labwright RSRC is a library that provides understanding of NI's [LabVIEW™ resource container files](https://labviewwiki.org/wiki/Resource_Container).
//! The library can be used to read and write `.vi`'s and other related formats.
//!
//! You can get started with the `Doc.parse` function.
//! The `Doc` type is the main top-level model for RSRC data. Resource blocks are transformed
//! into tabular representations available at `Doc.stored` which is an "as-is" representation of
//! the data. Additional info derived from this is available in `Doc.derived`.
//!
//! Static data for the RSRC format can be found in `catalog`, it contains code/id mappings
//! for all the various primitives, types, attributes, etc. This data is a "best guess",
//! and many things are unmapped or not yet known.
//!
//! Neither this library nor its authors are affiliated with NI.

const fields = @import("fields.zig");
const testing = @import("std").testing;

pub const Doc = @import("Doc.zig");
// TODO: Should Edit be more of a namespace?
// Should Edit functions simply be operations on a `Doc`?
// Hence you could do `Doc.edit.my_func(self: *Doc)` or similar.
// Or maybe you call doc.writeable() *WriteableDoc which embeds a `Doc`
// as a sort of mixin, and then you can have a clear separation of `Doc` from `Edit`.
pub const Edit = @import("Edit.zig");

pub const Derived = @import("Derived.zig");
pub const Stored = @import("Stored.zig");
pub const Table = @import("tables.zig").Table;

// Field types
pub const Ref = fields.Ref;
pub const Run = fields.Run;
pub const Span = fields.Span;
pub const Rect = fields.Rect;
pub const Point = fields.Point;
pub const Fourcc = fields.Fourcc;
pub const VersionWord = fields.VersionWord;

pub const catalog = @import("catalog.zig");
pub const schema = @import("schema.zig");

test {
    testing.refAllDecls(@This());
}
