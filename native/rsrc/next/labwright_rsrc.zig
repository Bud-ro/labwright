//! DRAFT: Labwright RSRC reads and writes the resource container files of LabVIEW™: VIs, controls, LLBs
//! and menus. `Doc.parse` gives the model of a file and `Doc.emit` writes the file back. Every model type
//! is laid out for C, so C and other languages read the model directly.
//!
//! Neither this library nor its authors are affiliated with NI.

const std = @import("std");

const document = @import("model/document.zig");
const geometry = @import("model/geometry.zig");
const info = @import("model/info.zig");
const links = @import("model/deps.zig");
const resources = @import("rsrc/resources.zig");
const tree = @import("model/tree.zig");
const types = @import("model/types.zig");
const versions = @import("model/versions.zig");

pub const assert = @import("assert.zig").assert;
pub const catalog = @import("catalog.zig");
pub const Doc = document.Doc;
pub const Field = tree.Field;
pub const File = document.File;
pub const FixedPointValue = types.FixedPointValue;
pub const Heap = tree.Heap;
pub const End = geometry.End;
pub const Fork = geometry.Fork;
pub const Headings = geometry.Headings;
pub const Route = geometry.Route;
pub const Segment = geometry.Segment;
pub const SignalKind = tree.SignalKind;
pub const Turn = geometry.Turn;
pub const CaseRange = tree.CaseRange;
pub const CaseStructure = tree.CaseStructure;
pub const Code = info.Code;
pub const CompactHeap = tree.CompactHeap;
pub const CompactNode = tree.CompactNode;
pub const Color = tree.Color;
pub const Constant = tree.Constant;
pub const Control = tree.Control;
pub const Dco = tree.Dco;
pub const Flags = tree.Flags;
pub const Frame = tree.Frame;
pub const Label = tree.Label;
pub const PropertyItem = tree.PropertyItem;
pub const SubVi = tree.SubVi;
pub const Variable = tree.Variable;
pub const CallLibrary = tree.CallLibrary;
pub const PropertyNode = tree.PropertyNode;
pub const InvokeNode = tree.InvokeNode;
pub const Loop = tree.Loop;
pub const FlatSequence = tree.FlatSequence;
pub const ShiftRegister = tree.ShiftRegister;
pub const Tunnel = tree.Tunnel;
pub const Node = tree.Node;
pub const Pane = tree.Pane;
pub const Arrow = tree.Arrow;
pub const TipStrip = tree.TipStrip;
pub const Paint = geometry.Paint;
pub const Part = tree.Part;
pub const Primitive = tree.Primitive;
pub const Structure = tree.Structure;
pub const Terminal = tree.Terminal;
pub const TerminalHolder = tree.TerminalHolder;
pub const Wire = tree.Wire;
pub const Font = info.Font;
pub const FontRun = tree.FontRun;
pub const Fonts = info.Fonts;
pub const History = info.History;
pub const Icon = @import("model/pictures.zig").Icon;
pub const Image = @import("model/pictures.zig").Image;
pub const Item = tree.Item;
pub const Link = links.Link;
pub const LinkList = links.LinkList;
pub const List = tree.List;
pub const Named = links.Named;
pub const Path = links.Path;
pub const Object = tree.Object;
pub const Picc = @import("model/pictures.zig").Picc;
pub const Picture = @import("model/pictures.zig").Picture;
pub const Point = tree.Point;
pub const Record = tree.Record;
pub const Rect = tree.Rect;
pub const CodePage = versions.CodePage;
pub const Region = versions.Region;
pub const Resource = document.Resource;
pub const Settings = versions.Settings;
pub const Symbol = info.Symbol;
pub const NamedValue = info.NamedValue;
pub const ObjectTags = info.ObjectTags;
pub const HbinEntry = info.HbinEntry;
pub const StoredText = info.StoredText;
pub const Str = info.Str;
pub const WordPair = info.WordPair;
pub const HalfPair = info.HalfPair;
pub const FacadeRect = info.FacadeRect;
pub const Bookmarks = info.Bookmarks;
pub const Bookmark = info.Bookmark;
pub const NumberedBookmark = info.NumberedBookmark;
pub const NumberedObject = info.NumberedObject;
pub const BfalRecord = info.BfalRecord;
pub const GcdiRecord = info.GcdiRecord;
pub const PageSetup = info.PageSetup;
pub const Variant = tree.Variant;
pub const Slice = @import("model/slice.zig").Slice;
pub const Stamp = versions.Stamp;
pub const Text = tree.Text;
pub const TextRecord = info.TextRecord;
pub const Type = types.Type;
pub const isErrorCluster = types.isErrorCluster;
pub const resolved = types.resolved;
pub const DataSpace = types.DataSpace;
pub const Value = tree.Value;
pub const Version = versions.Version;
pub const normalized = resources.normalized;

test {
    std.testing.refAllDecls(@This());
}
