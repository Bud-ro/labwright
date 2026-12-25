//! KEEP: Labwright RSRC is a library that provides understanding of NI's [LabVIEW™ resource container files](https://labviewwiki.org/wiki/Resource_Container).
//! The library can be used to read and write `.vi`'s and other related formats.
//!
//! The `Doc` type is the main top-level document model for RSRC data. Resource blocks are transformed
//! into a tabular representation called a `Table`. To read a file start with `Doc.parse`, and
//! then access the fields and functions on the resulting `Doc` type.
//!
//! Neither this library nor its authors are affiliated with NI.
//!
//! Rest of this is DRAFT:
//!
//! A document holds its tables as the fields of `Stored` and `Derived`, which also declare the row struct
//! of each table, named after it: `doc.stored.save_records` is a slice of `Stored.SaveRecord`, the row of
//! `Table.save_record`, and `doc.derived.derived_words` one of `Derived.Word`. The catalog rows are in
//! `catalog`. A field that names a row of another table is a `Ref` of that table's row type.

const fields = @import("fields.zig");
const testing = @import("std").testing;

pub const Derived = @import("Derived.zig");
pub const Doc = @import("Doc.zig");
// TODO: Should Edit be more of a namespace?
// Should Edit functions simply be operations on a `Doc`?
// Hence you could do `Doc.edit.my_func(self: *Doc)` or similar.
// Or maybe you call doc.writeable() *WriteableDoc which embeds a `Doc`
// as a sort of mixin, and then you can have a clear separation of `Doc` from `Edit`.
pub const Edit = @import("Edit.zig");
pub const Stored = @import("Stored.zig");
pub const Table = @import("tables.zig").Table;

// Field types
pub const Ref = fields.Ref;
pub const AnyRef = fields.AnyRef;
pub const Run = fields.Run;
pub const Optional = fields.Optional;
pub const Key = fields.Key;
pub const Span = fields.Span;
pub const SpanKind = fields.SpanKind;
pub const Bool = fields.Bool;
pub const Reserved = fields.Reserved;
pub const Rect = fields.Rect;
pub const Point = fields.Point;
pub const Colors = fields.Colors;
pub const Fourcc = fields.Fourcc;
pub const VersionWord = fields.VersionWord;

pub const catalog = @import("catalog.zig");
pub const schema = @import("schema.zig");

test {
    testing.refAllDecls(@This());
}
