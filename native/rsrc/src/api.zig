//! DRAFT: The declarations of every table, row and enumeration, by the file of `api/` that declares
//! each, and every declaration also named here alone, as the library's code names it. `c.zig` maps
//! them to the C header.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");

pub const derived_where_to_start = @import("api/derived.zig");
pub const editing = @import("api/editing.zig");
pub const header = @import("api/header.zig");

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

pub const Refusal = editing.Refusal;

pub const Table = lw.Table;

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
pub const StructureKind = derived_where_to_start.StructureKind;
pub const Structure = derived_where_to_start.Structure;
pub const FrameFlags = derived_where_to_start.FrameFlags;
pub const Frame = derived_where_to_start.Frame;
pub const CaseTextForm = derived_where_to_start.CaseTextForm;
pub const Bound = derived_where_to_start.Bound;
pub const CaseRange = derived_where_to_start.CaseRange;
