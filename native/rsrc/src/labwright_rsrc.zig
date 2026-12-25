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
//! Every table has one row struct, named after the table: `SaveRecord` is the row of `Table.save_record`.
//! A document holds its tables as the fields of `Stored` and `Derived`: `doc.stored.save_records` reads
//! the table. The catalog rows are in `catalog`. A field that names a row of another table is a
//! `Ref` of that table's row type.

const derived = @import("derived.zig");
const fields = @import("fields.zig");
const stored = @import("stored.zig");
const testing = @import("std").testing;

pub const Derived = @import("tables.zig").Derived;
pub const Doc = @import("Doc.zig");
// TODO: Should Edit be more of a namespace?
// Should Edit functions simply be operations on a `Doc`?
// Hence you could do `Doc.edit.my_func(self: *Doc)` or similar.
// Or maybe you call doc.writeable() *WriteableDoc which embeds a `Doc`
// as a sort of mixin, and then you can have a clear separation of `Doc` from `Edit`.
pub const Edit = @import("Edit.zig");
pub const Stored = @import("tables.zig").Stored;
pub const Table = @import("tables.zig").Table;

// Stored rows
pub const File = stored.File;
pub const Section = stored.Section;
pub const Opaque = stored.Opaque;
pub const Deviation = stored.Deviation;
pub const Word = stored.Word;
pub const Text = stored.Text;
pub const Heap = stored.Heap;
pub const Record = stored.Record;
pub const Item = stored.Item;
pub const TypePool = stored.TypePool;
pub const Type = stored.Type;
pub const TypeMap = stored.TypeMap;
pub const TypeMapEntry = stored.TypeMapEntry;
pub const HeapTypeList = stored.HeapTypeList;
pub const DataSpace = stored.DataSpace;
pub const DataSlot = stored.DataSlot;
pub const LinkList = stored.LinkList;
pub const Link = stored.Link;
pub const LinkPart = stored.LinkPart;
pub const TextBlock = stored.TextBlock;
pub const NumberBlock = stored.NumberBlock;
pub const NumberRecord = stored.NumberRecord;
pub const Digest = stored.Digest;
pub const Version = stored.Version;
pub const SaveRecord = stored.SaveRecord;
pub const History = stored.History;
pub const FontTable = stored.FontTable;
pub const Font = stored.Font;
pub const TypeRef = stored.TypeRef;
pub const Icon = stored.Icon;
pub const Image = stored.Image;
pub const Picture = stored.Picture;
pub const PictureChunk = stored.PictureChunk;
pub const Code = stored.Code;
pub const CodeRegion = stored.CodeRegion;
pub const CodeImport = stored.CodeImport;
pub const CodeFixup = stored.CodeFixup;
pub const TagStore = stored.TagStore;
pub const TagEntry = stored.TagEntry;
pub const Variant = stored.Variant;
pub const IconEdit = stored.IconEdit;
pub const IconLayer = stored.IconLayer;
pub const Print = stored.Print;
pub const Metafile = stored.Metafile;
pub const MetafileRecord = stored.MetafileRecord;
pub const TextRecord = stored.TextRecord;
pub const CHeap = stored.CHeap;
pub const Directory = stored.Directory;
pub const DirectoryEntry = stored.DirectoryEntry;

// Derived rows
pub const Fault = derived.Fault;
pub const Object = derived.Object;
pub const Reference = derived.Reference;
pub const Extent = derived.Extent;
pub const Node = derived.Node;
pub const Terminal = derived.Terminal;
pub const Wire = derived.Wire;
pub const WireEnd = derived.WireEnd;
pub const WireSegment = derived.WireSegment;
pub const Structure = derived.Structure;
pub const Frame = derived.Frame;
pub const CaseRange = derived.CaseRange;
pub const Constant = derived.Constant;
pub const Control = derived.Control;
pub const Draw = derived.Draw;
pub const DerivedWord = derived.DerivedWord;
pub const DerivedText = derived.DerivedText;
pub const LinkName = derived.LinkName;
pub const LinkPath = derived.LinkPath;
pub const TypeView = derived.TypeView;
pub const TypeMember = derived.TypeMember;
pub const Summary = derived.Summary;
pub const Utf8Text = derived.Utf8Text;
pub const Coverage = derived.Coverage;
pub const ObjectText = derived.ObjectText;
pub const Label = derived.Label;
pub const TextRun = derived.TextRun;
pub const UndecodedRange = derived.UndecodedRange;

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
