//! DRAFT: The declarations of every table, row and enumeration, by the file of `api/` that declares
//! each, and every declaration also named here alone, as the library's code names it. `c.zig` maps
//! them to the C header.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");

pub const derived_where_to_start = @import("api/derived.zig");
pub const editing = @import("api/editing.zig");
pub const header = @import("api/header.zig");
pub const stored_declared_sections = @import("api/stored/declared_sections.zig");
pub const stored_the_container = @import("api/stored/container.zig");
pub const stored_the_heaps = @import("api/stored/heaps.zig");

pub const none = schema.none;
pub const no_table = schema.no_table;
pub const no_field = schema.no_field;
pub const Doc = @import("doc.zig").Doc;
pub const Edit = @import("edit.zig").Edit;
pub const Status = header.Status;
pub const Span = lw.Span;
pub const Fourcc = lw.Fourcc;
pub const FloatBits = schema.FloatBits;
pub const VersionWord = lw.VersionWord;
pub const VersionStage = lw.VersionWord.Stage;

pub const EmitForm = @import("doc.zig").EmitForm;

pub const Rule = editing.Rule;
pub const Refusal = editing.Refusal;

pub const Table = lw.Table;

pub const TextEncoding = derived_where_to_start.TextEncoding;
pub const TextEncodingBasis = derived_where_to_start.TextEncodingBasis;
pub const Summary = derived_where_to_start.Summary;
pub const CarriesBasis = derived_where_to_start.CarriesBasis;
pub const HeapKind = derived_where_to_start.HeapKind;
pub const ObjectFlags = derived_where_to_start.ObjectFlags;
pub const Object = derived_where_to_start.Object;
pub const ControlFlags = derived_where_to_start.ControlFlags;
pub const Control = derived_where_to_start.Control;
pub const NodeKind = derived_where_to_start.NodeKind;
pub const BorderKind = derived_where_to_start.BorderKind;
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

pub const CHeap = stored_declared_sections.CHeap;
