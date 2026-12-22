//! DRAFT: The declarations of the C header and the description. `header` opens the header, and each file of
//! `headings` is one of its headings: the file's doc comment is the heading and its declarations are
//! what falls under it. Every declaration is also named here alone, as the library's code names it.

const std = @import("std");
/// DRAFT: The vocabulary the declarations are written in.
pub const table = @import("table.zig");

pub const header = @import("api/header.zig");
pub const contracts = @import("api/contracts.zig");
pub const reading = @import("api/reading.zig");
pub const writing = @import("api/writing.zig");
pub const editing = @import("api/editing.zig");
pub const tables = @import("api/tables.zig");
pub const derived_where_to_start = @import("api/derived.zig");
pub const stored_the_container = @import("api/stored/container.zig");
pub const stored_the_heaps = @import("api/stored/heaps.zig");
pub const stored_types = @import("api/stored/types.zig");
pub const stored_links = @import("api/stored/links.zig");
pub const stored_declared_sections = @import("api/stored/declared_sections.zig");
pub const catalog = @import("api/catalog.zig");
pub const functions = @import("api/functions.zig");

/// DRAFT: The headings of the header, in order.
pub const headings = .{ contracts, reading, writing, editing, tables, derived_where_to_start, stored_the_container, stored_the_heaps, stored_types, stored_links, stored_declared_sections, catalog, functions };

/// DRAFT: Every file of declarations, in the order of the header.
pub const sections = .{header} ++ headings;

/// DRAFT: A key of catalog table `t`, held in `Backing`: an unsigned integer, or `Fourcc`.
pub fn Key(comptime t: Table, comptime Backing: type) type {
    return table.Key(t, Backing);
}

/// DRAFT: A row of table `t` that is always present.
pub fn Ref(comptime t: Table) type {
    return table.Ref(t);
}

/// DRAFT: A `T` or none: `?T` as an extern field can hold it.
pub fn Optional(comptime T: type) type {
    return table.Optional(T);
}

/// DRAFT: Rows of table `t` that one row owns.
pub fn Run(comptime t: Table) type {
    return table.Run(t);
}

/// DRAFT: The row struct of table `t`.
pub fn Row(comptime t: Table) type {
    return table.tableMeta(@This(), t).row;
}

/// DRAFT: The row of table `t` holding the fields `init` gives, every other field blank: none, empty, zero,
/// false, or its enumeration's member of value zero.
pub fn row(comptime t: Table, init: table.Init(Table, Row(t))) Row(t) {
    var r: Row(t) = undefined;
    inline for (@typeInfo(Row(t)).@"struct".field_names) |name| @field(r, name) = @field(init, name);
    return r;
}

/// DRAFT: What the declarations say of table `t`.
pub fn metaOf(comptime t: Table) table.TableMeta(Table) {
    return table.tableMeta(@This(), t);
}

/// DRAFT: What the declarations of row struct `R` say of its table.
pub fn Meta(comptime R: type) type {
    return table.Meta(R, Table);
}

/// DRAFT: The selection of field `field` of row `R` by field `by`, with its cases in the order they are tried.
pub fn select(comptime R: type, comptime field: std.meta.FieldEnum(R), comptime by: std.meta.FieldEnum(R), comptime cases: []const table.When(R, by, Table), comptime otherwise: table.Otherwise) table.Selection(Table) {
    return table.select(R, Table, field, by, cases, otherwise);
}

pub const none = header.none;
pub const no_table = header.no_table;
pub const no_field = header.no_field;
pub const Doc = header.Doc;
pub const Edit = header.Edit;
pub const Status = header.Status;
pub const Span = header.Span;
pub const Fourcc = header.Fourcc;
pub const FloatBits = header.FloatBits;
pub const VersionWord = header.VersionWord;
pub const VersionStage = header.VersionStage;
pub const TypeIndex = header.TypeIndex;
pub const TopPosition = header.TopPosition;
pub const TypeCodeKey = header.TypeCodeKey;
pub const ClassCodeKey = header.ClassCodeKey;

pub const build_groups = reading.build_groups;

pub const EmitForm = writing.EmitForm;

pub const Rule = editing.Rule;
pub const Refusal = editing.Refusal;

pub const Table = tables.Table;

pub const TextEncoding = derived_where_to_start.TextEncoding;
pub const TextEncodingBasis = derived_where_to_start.TextEncodingBasis;
pub const Summary = derived_where_to_start.Summary;
pub const CarriesBasis = derived_where_to_start.CarriesBasis;
pub const ClassRole = derived_where_to_start.ClassRole;
pub const HeapKind = derived_where_to_start.HeapKind;
pub const ObjectFlags = derived_where_to_start.ObjectFlags;
pub const Object = derived_where_to_start.Object;
pub const ControlFlags = derived_where_to_start.ControlFlags;
pub const Control = derived_where_to_start.Control;
pub const NodeKind = derived_where_to_start.NodeKind;
pub const BorderKind = derived_where_to_start.BorderKind;
pub const PathBase = derived_where_to_start.PathBase;
pub const Node = derived_where_to_start.Node;
pub const Direction = derived_where_to_start.Direction;
pub const TerminalRole = derived_where_to_start.TerminalRole;
pub const TerminalFlags = derived_where_to_start.TerminalFlags;
pub const Terminal = derived_where_to_start.Terminal;
pub const NetFlags = derived_where_to_start.NetFlags;
pub const WireFlags = derived_where_to_start.WireFlags;
pub const RouteFidelity = derived_where_to_start.RouteFidelity;
pub const Wire = derived_where_to_start.Wire;
pub const EndPlacement = derived_where_to_start.EndPlacement;
pub const WireEndFlags = derived_where_to_start.WireEndFlags;
pub const WireEnd = derived_where_to_start.WireEnd;
pub const Junction = derived_where_to_start.Junction;
pub const WireSegment = derived_where_to_start.WireSegment;
pub const ConstantKind = derived_where_to_start.ConstantKind;
pub const constant_element_rows_max = derived_where_to_start.constant_element_rows_max;
pub const Constant = derived_where_to_start.Constant;
pub const TypeViewFlags = derived_where_to_start.TypeViewFlags;
pub const TypeView = derived_where_to_start.TypeView;
pub const ParameterFlags = derived_where_to_start.ParameterFlags;
pub const TypeMember = derived_where_to_start.TypeMember;
pub const LinkName = derived_where_to_start.LinkName;
pub const LinkPath = derived_where_to_start.LinkPath;
pub const DrawFlags = derived_where_to_start.DrawFlags;
pub const DrawPart = derived_where_to_start.DrawPart;
pub const Draw = derived_where_to_start.Draw;
pub const LabelFlags = derived_where_to_start.LabelFlags;
pub const Label = derived_where_to_start.Label;
pub const TextRun = derived_where_to_start.TextRun;
pub const ObjectTextKind = derived_where_to_start.ObjectTextKind;
pub const ObjectText = derived_where_to_start.ObjectText;
pub const StructureKind = derived_where_to_start.StructureKind;
pub const Structure = derived_where_to_start.Structure;
pub const FrameFlags = derived_where_to_start.FrameFlags;
pub const Frame = derived_where_to_start.Frame;
pub const CaseTextForm = derived_where_to_start.CaseTextForm;
pub const Bound = derived_where_to_start.Bound;
pub const CaseRange = derived_where_to_start.CaseRange;
pub const Reference = derived_where_to_start.Reference;
pub const Utf8Text = derived_where_to_start.Utf8Text;
pub const Coverage = derived_where_to_start.Coverage;
pub const FaultReason = derived_where_to_start.FaultReason;
pub const Fault = derived_where_to_start.Fault;
pub const Extent = derived_where_to_start.Extent;
pub const UndecodedWhy = derived_where_to_start.UndecodedWhy;
pub const UndecodedRange = derived_where_to_start.UndecodedRange;

pub const Wrapper = stored_the_container.Wrapper;
pub const File = stored_the_container.File;
pub const Section = stored_the_container.Section;
pub const Opaque = stored_the_container.Opaque;
pub const Deviation = stored_the_container.Deviation;
pub const Word = stored_the_container.Word;
pub const word = stored_the_container.word;
pub const derived_word = stored_the_container.derived_word;
pub const Text = stored_the_container.Text;
pub const text = stored_the_container.text;
pub const derived_text = stored_the_container.derived_text;

pub const Heap = stored_the_heaps.Heap;
pub const RecordShape = stored_the_heaps.RecordShape;
pub const RecordFlags = stored_the_heaps.RecordFlags;
pub const Record = stored_the_heaps.Record;
pub const ItemKind = stored_the_heaps.ItemKind;
pub const Item = stored_the_heaps.Item;

pub const TypeGrammar = stored_types.TypeGrammar;
pub const TypePool = stored_types.TypePool;
pub const TypeShape = stored_types.TypeShape;
pub const Type = stored_types.Type;
pub const TypeMapForm = stored_types.TypeMapForm;
pub const TypeMap = stored_types.TypeMap;
pub const TypeMapFlags = stored_types.TypeMapFlags;
pub const TypeMapEntry = stored_types.TypeMapEntry;
pub const HeapTypeListForm = stored_types.HeapTypeListForm;
pub const HeapTypeList = stored_types.HeapTypeList;
pub const DataSpace = stored_types.DataSpace;
pub const DataSlot = stored_types.DataSlot;

pub const LinkList = stored_links.LinkList;
pub const Link = stored_links.Link;
pub const LinkPartKind = stored_links.LinkPartKind;
pub const LinkSlot = stored_links.LinkSlot;
pub const LinkPart = stored_links.LinkPart;

pub const TextForm = stored_declared_sections.TextForm;
pub const TextBlock = stored_declared_sections.TextBlock;
pub const NumberForm = stored_declared_sections.NumberForm;
pub const NumberBlock = stored_declared_sections.NumberBlock;
pub const NumberScope = stored_declared_sections.NumberScope;
pub const NumberRecord = stored_declared_sections.NumberRecord;
pub const DigestForm = stored_declared_sections.DigestForm;
pub const Digest = stored_declared_sections.Digest;
pub const Version = stored_declared_sections.Version;
pub const ViStatusFlags = stored_declared_sections.ViStatusFlags;
pub const ViOptionFlags = stored_declared_sections.ViOptionFlags;
pub const ViWindowFlags = stored_declared_sections.ViWindowFlags;
pub const ViHiddenButtonFlags = stored_declared_sections.ViHiddenButtonFlags;
pub const ViPanelFlags = stored_declared_sections.ViPanelFlags;
pub const ViStateFlags = stored_declared_sections.ViStateFlags;
pub const ViPriority = stored_declared_sections.ViPriority;
pub const ViKind = stored_declared_sections.ViKind;
pub const ViExecutionSystem = stored_declared_sections.ViExecutionSystem;
pub const ViControlStyle = stored_declared_sections.ViControlStyle;
pub const SaveTailForm = stored_declared_sections.SaveTailForm;
pub const SaveRecord = stored_declared_sections.SaveRecord;
pub const History = stored_declared_sections.History;
pub const FontTable = stored_declared_sections.FontTable;
pub const Font = stored_declared_sections.Font;
pub const TypeRefForm = stored_declared_sections.TypeRefForm;
pub const TypeRef = stored_declared_sections.TypeRef;
pub const Icon = stored_declared_sections.Icon;
pub const ImageForm = stored_declared_sections.ImageForm;
pub const Image = stored_declared_sections.Image;
pub const PictureForm = stored_declared_sections.PictureForm;
pub const Picture = stored_declared_sections.Picture;
pub const PictureChunk = stored_declared_sections.PictureChunk;
pub const CodeForm = stored_declared_sections.CodeForm;
pub const Code = stored_declared_sections.Code;
pub const CodeRegion = stored_declared_sections.CodeRegion;
pub const CodeImport = stored_declared_sections.CodeImport;
pub const CodeFixup = stored_declared_sections.CodeFixup;
pub const TagStoreForm = stored_declared_sections.TagStoreForm;
pub const TagValueFraming = stored_declared_sections.TagValueFraming;
pub const TagStore = stored_declared_sections.TagStore;
pub const TagEntry = stored_declared_sections.TagEntry;
pub const Variant = stored_declared_sections.Variant;
pub const IconEdit = stored_declared_sections.IconEdit;
pub const IconPictureForm = stored_declared_sections.IconPictureForm;
pub const IconLayer = stored_declared_sections.IconLayer;
pub const Print = stored_declared_sections.Print;
pub const Metafile = stored_declared_sections.Metafile;
pub const MetafileRecord = stored_declared_sections.MetafileRecord;
pub const TextRecord = stored_declared_sections.TextRecord;
pub const CHeap = stored_declared_sections.CHeap;
pub const Directory = stored_declared_sections.Directory;
pub const DirectoryEntry = stored_declared_sections.DirectoryEntry;

pub const Standing = catalog.Standing;
pub const Tag = catalog.Tag;
pub const Class = catalog.Class;
pub const IdSpace = catalog.IdSpace;
pub const ValueKind = catalog.ValueKind;
pub const Attribute = catalog.Attribute;
pub const TypeFamily = catalog.TypeFamily;
pub const NumericKind = catalog.NumericKind;
pub const TypeCode = catalog.TypeCode;
pub const NamedCode = catalog.NamedCode;
pub const refnum_kind = catalog.refnum_kind;
pub const measure_flavor = catalog.measure_flavor;
pub const NameBasis = catalog.NameBasis;
pub const Primitive = catalog.Primitive;
pub const not_measured = catalog.not_measured;
pub const PrimitiveTerminal = catalog.PrimitiveTerminal;
