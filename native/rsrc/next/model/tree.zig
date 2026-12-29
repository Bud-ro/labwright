//! DRAFT: The objects of a front panel or a block diagram. Every type is laid out for C.

const std = @import("std");

const catalog = @import("../catalog.zig");
const geometry = @import("geometry.zig");
const Image = @import("pictures.zig").Image;
const Link = @import("deps.zig").Link;
const Path = @import("deps.zig").Path;
const Slice = @import("slice.zig").Slice;
const TextRecord = @import("info.zig").TextRecord;
const Type = @import("types.zig").Type;
const Version = @import("versions.zig").Version;
const End = geometry.End;
pub const Paint = geometry.Paint;
const Route = geometry.Route;
const Segment = geometry.Segment;

/// DRAFT: A front panel or a block diagram: a tree of objects under one root.
pub const Heap = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Heap){.paint};

    root: *const Object,
    /// DRAFT: what a viewer paints of the heap, in the order to paint it
    paint: Slice(Paint) = .empty,
};

/// DRAFT: Whether member `name` of `S` is one `Doc.parse` works out from the others, which emit does not write
/// and a description shows as read only: one `S.computed` names.
pub fn isComputed(S: type, comptime name: []const u8) bool {
    if (!@hasDecl(S, "computed")) return false;
    for (S.computed) |c| {
        if (std.mem.eql(u8, @tagName(c), name)) return true;
    }
    return false;
}

/// DRAFT: Whether `T` is the struct of the members of a more general kind, which a struct of a kind leads with.
pub fn isBase(T: type) bool {
    return T == Node or T == Structure or T == Terminal;
}

/// DRAFT: The members of `Object` that hold what the file stores outside its fields.
const header = [_][]const u8{ "class", "oid", "as", "rest" };

comptime {
    checkStored(Object, &header);
    for (@typeInfo(@FieldType(Object, "as")).@"union".field_types) |P| checkStored(@typeInfo(P).pointer.child, &.{});
}

/// DRAFT: Fails the build where a member of `S` that `S.computed` does not name holds no field: is named as no
/// `catalog.FieldId`, is no base and is none of `others`.
fn checkStored(S: type, comptime others: []const []const u8) void {
    @setEvalBranchQuota(1 << 14);
    const info = @typeInfo(S).@"struct";
    for (info.field_names, info.field_types) |name, T| {
        if (isComputed(S, name) or isBase(T) or @hasField(catalog.FieldId, name)) continue;
        for (others) |o| {
            if (std.mem.eql(u8, o, name)) break;
        } else @compileError(@typeName(S) ++ "." ++ name ++ " is neither computed nor a stored field");
    }
}

// zlinter-disable field_naming - a member that holds a field is named as `catalog.FieldId` names it
/// DRAFT: An object of a front panel or block diagram. Its oid is unique in the document. A member that
/// `computed` does not name holds what the file stores: its class and oid, the members of its kind, the field
/// a member named as a `catalog.FieldId` holds, which emit writes where its value differs from the member's
/// default or `catalog.always` says LabVIEW writes it whatever its value, and in `rest` every other field.
pub const Object = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Object){ .kind, .owner, .children, .area };

    class: catalog.Class,
    kind: catalog.Kind,
    oid: u32,
    /// DRAFT: the object whose field holds it; null for a heap's root
    owner: ?*const Object,
    /// DRAFT: the objects it holds as its own, in the order the file stores them
    children: Slice(*const Object) = .empty,
    objFlags: Flags = .{},
    bounds: Rect = .{},
    /// DRAFT: its bounds in the coordinates of its heap: moved by the bounds of the objects that hold it, but
    /// those of a source node and, in a file of LabVIEW before 8.6, those of a structure other than a flat
    /// sequence for what it holds but its labels
    area: Rect = .{},
    // TODO: a document whose types are not decoded keeps typeDescIndex in `rest`, as the number it stores.
    typeDescIndex: ?*const *const Type = null,
    /// DRAFT: the member `kind` names, the object's members of its kind; none for kind `other`
    as: extern union {
        frame: *Frame,
        wire: *Wire,
        node: *Node,
        primitive: *Primitive,
        sub_vi: *SubVi,
        variable: *Variable,
        call_library: *CallLibrary,
        property_node: *PropertyNode,
        invoke_node: *InvokeNode,
        structure: *Structure,
        loop: *Loop,
        flat_sequence: *FlatSequence,
        case_structure: *CaseStructure,
        terminal_holder: *TerminalHolder,
        terminal: *Terminal,
        tunnel: *Tunnel,
        shift_register: *ShiftRegister,
        property_item: *PropertyItem,
        label: *Label,
        part: *Part,
        constant: *Constant,
        control: *Control,
        dco: *Dco,
        pane: *Pane,
        arrow: *Arrow,
        tip_strip: *TipStrip,
    },
    /// DRAFT: the fields no member holds, in the order the file stores them
    rest: Slice(Field),
};

// zlinter-enable field_naming

/// DRAFT: The flags of an object.
pub const Flags = packed struct(u32) {
    /// DRAFT: a control that shows a value and takes none
    indicator: bool = false,
    // TODO: not decoded.
    unknown_1: u2 = 0,
    label_hidden: bool = false,
    // TODO: not decoded.
    unknown_4: u7 = 0,
    label_no_backing: bool = false,
    // TODO: not decoded.
    unknown_12: u2 = 0,
    /// DRAFT: a terminal that takes its wire's value
    input: bool = false,
    /// DRAFT: a terminal that takes its wire's value
    sink: bool = false,
    /// DRAFT: on Build Array, the inputs are joined; on a loop condition, stop if true
    concatenate: bool = false,
    // TODO: not decoded; on a tunnel, bits 20 and 21 together are drawn as a center dot.
    unknown_17: u5 = 0,
    convert_legacy: bool = false,
    glyph_hidden: bool = false,
    /// DRAFT: on a tunnel, drawn hollow; on a case structure, Case Insensitive Match
    tunnel_hollow: bool = false,
    // TODO: not decoded.
    unknown_25: u1 = 0,
    read_lines: bool = false,
    // TODO: not decoded.
    unknown_27: u5 = 0,
};

/// DRAFT: A color as LabVIEW stores it.
pub const Color = packed struct(u32) {
    blue: u8 = 0,
    green: u8 = 0,
    red: u8 = 0,
    // TODO: what a high byte of 1 means is not known.
    high: u8 = 0,
};

// zlinter-disable field_naming - a member that holds a field is named as `catalog.FieldId` names it
/// DRAFT: A frame of a structure, or the block diagram's own: the objects and signals it holds.
pub const Frame = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Frame){ .index, .ranges };
    objects: Slice(*const Object) = .empty,
    signals: Slice(*const Object) = .empty,
    backgroundColor: Color = .{},
    /// DRAFT: its place among the frames of its structure; 0 for a diagram's own frame
    index: u32 = 0,
    /// DRAFT: of a frame of a case structure, the ranges of the selector values that choose it
    ranges: Slice(*const CaseRange) = .empty,
};

/// DRAFT: A signal, which LabVIEW draws as a wire: the terminals it joins.
pub const Wire = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Wire){ .source, .net, .type, .dimensions, .segments, .ends };
    terminals: Slice(?*const Object) = .empty,
    /// DRAFT: the terminal that gives the wire its value, the one end that is no sink; null where the
    /// wire has none or several, as a broken wire has
    source: ?*const Object = null,
    /// DRAFT: the wire that first carries the value this one carries: through each tunnel whose
    /// source is the one wired side opposite, which does not index; this wire where nothing passes it a value
    net: ?*const Object = null,
    /// DRAFT: the type of its source, that of the part that draws the source where the source names none: of the
    /// inner side of a tunnel that indexes, the tunnel's indexer
    type: ?*const *const Type = null,
    label: ?*const Object = null,
    // TODO: not decoded.
    signalState: i32 = 0,
    /// DRAFT: what LabVIEW last drew the wire as
    lastSignalKind: SignalKind = .{},
    /// DRAFT: the array dimensions lastSignalKind gives, which a viewer draws the wire by; 0 where it gives none
    dimensions: u32 = 0,
    /// DRAFT: the route the wire takes
    compressedWireTable: Route = .{},
    /// DRAFT: the runs of the route in the coordinates of the heap, from the point where it leaves its first
    /// end; none where that point is not known or the route is not walked
    segments: Slice(Segment) = .empty,
    /// DRAFT: where the segments meet the ends, the first end first, then the others in the order the runs reach
    /// them; an end no run is found to meet is not listed
    ends: Slice(End) = .empty,
};

/// DRAFT: What LabVIEW last drew a wire as, which a viewer draws it by: the code of the type it carries, of an
/// array that of its element, and the depth of the drawing. All zero where LabVIEW records none.
pub const SignalKind = packed struct(u16) {
    code: catalog.TypeCode = .void,
    // TODO: the count of dimensions of an array, plus 1 for a number or boolean, 2 for a string, path or picture
    // and 3 for a cluster, a variant or a measure, on most wires but not all; what it counts on others is not known.
    depth: u4 = 0,
    // TODO: not decoded; clear on every wire.
    unknown_12: u2 = 0,
    // TODO: not decoded; set on some wires of numbers, booleans, strings, paths and refnums.
    unknown_14: bool = false,
    // TODO: not decoded; set on most wires of clusters and on some of refnums and measures.
    unknown_15: bool = false,

    /// DRAFT: How many array dimensions surround the type `code` names: `depth` less that of the type, 1 for a
    /// number or boolean, 2 for a string, path or picture and 3 for a cluster, variant or measure; 0 for another
    /// code at depth 1; null where the depth gives none.
    pub fn dimensions(kind: SignalKind) ?u32 {
        const base: u32 = switch (kind.code) {
            .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .sgl, .dbl, .ext, .complex_sgl, .complex_dbl, .complex_ext, .enum_u8, .enum_u16, .enum_u32, .boolean_u16, .boolean => 1,
            .string, .path, .picture => 2,
            .cluster, .cluster_variant, .variant, .measure_data => 3,
            .void, .unit_sgl, .unit_dbl, .unit_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext, .c_string, .pascal_string, .tag, .sub_string, .array, .array_data_pointer, .sub_array, .complex_fixed_point, .fixed_point, .block, .type_block, .void_block, .aligned_block, .repeated_block, .alignment_marker, .refnum, .typed_refnum, .set, .map, .ptr, .ptr_to, .function, .typedef, .poly_vi, .untyped, _ => return if (kind.depth == 1) 0 else null,
        };
        return if (kind.depth < base) null else kind.depth - base;
    }

    test dimensions {
        try std.testing.expectEqual(0, dimensions(.{ .code = .dbl, .depth = 1 }));
        try std.testing.expectEqual(2, dimensions(.{ .code = .dbl, .depth = 3 }));
        try std.testing.expectEqual(1, dimensions(.{ .code = .cluster, .depth = 4 }));
        try std.testing.expectEqual(null, dimensions(.{ .code = .cluster, .depth = 2 }));
    }
};

/// DRAFT: A node of a block diagram: its terminals and its label.
pub const Node = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Node){.frame};
    terminals: Slice(*const Object) = .empty,
    label: ?*const Object = null,
    /// DRAFT: of a formula node or a script node, the color of its text
    fgColor: Color = .{},
    /// DRAFT: of a formula node or a script node, the color behind its text
    backgroundColor: Color = .{},
    /// DRAFT: the frame that holds the node
    frame: ?*const Object = null,
    // TODO: what the part a node names here is in general is not established; of a border node of class 0x150 of
    // an In Place Element structure, the part of the terminal of the cluster it works on.
    dcoAggRef: ?*const Object = null,
};

/// DRAFT: A call of a subVI: a VI, a polymorphic VI, a method of a LabVIEW class, or a strictly typed static
/// reference to a VI.
pub const SubVi = extern struct {
    pub const computed = [_]std.meta.FieldEnum(SubVi){.link};
    node: Node = .{},
    /// DRAFT: the link of the block diagram to the VI it calls; null where no link of the kind its
    /// class calls names it alone
    link: ?*const Link = null,
};

/// DRAFT: A local, global or shared variable.
pub const Variable = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Variable){.link};
    node: Node = .{},
    /// DRAFT: of a local variable, the control of the front panel whose value it reads or writes
    ddoRef: ?*const Object = null,
    /// DRAFT: of a global variable, the link of the block diagram to the global VI it names
    link: ?*const Link = null,
};

/// DRAFT: A call of a function of a shared library.
pub const CallLibrary = extern struct {
    pub const computed = [_]std.meta.FieldEnum(CallLibrary){.library};
    node: Node = .{},
    /// DRAFT: the function
    nodeName: Slice(u8) = .empty,
    /// DRAFT: the library as LabVIEW flattens a path
    path: Slice(u8) = .empty,
    /// DRAFT: the library the function lies in, which `path` holds; `.none` where it holds no flattened path
    library: Path = .{},
};

pub const PropertyNode = extern struct {
    node: Node = .{},
    /// DRAFT: the class whose properties it reads or writes
    nodeName: Slice(u8) = .empty,
};

/// DRAFT: An invoke node, or a constructor node of .NET.
pub const InvokeNode = extern struct {
    node: Node = .{},
    /// DRAFT: the class whose method it calls
    nodeName: Slice(u8) = .empty,
    method_name: Slice(u8) = .empty,
};

/// DRAFT: A node of a built-in function.
pub const Primitive = extern struct {
    node: Node = .{},
    /// DRAFT: the resource id of the function
    primResID: u32 = 0,
    // TODO: what it counts is not established.
    primIndex: i32 = 0,
};

/// DRAFT: A structure: a node whose frames hold diagrams of their own.
pub const Structure = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Structure){ .shown, .image };
    node: Node = .{},
    frames: Slice(*const Object) = .empty,
    // TODO: the frame a structure shows, as the old reader takes it; not established.
    dIdx: i32 = 0,
    /// DRAFT: the terminal that chooses the frame that runs: a case structure's selector, an event structure's
    /// event data
    selectorRef: ?*const Object = null,
    /// DRAFT: the label that names the frame shown, on a case, disable or event structure
    selectorLabel: ?*const Object = null,
    /// DRAFT: the tunnels on the structure's border
    tunnels: Slice(*const Object) = .empty,
    /// DRAFT: the color of its border
    structColor: Color = .{},
    /// DRAFT: the frame the diagram shows, which dIdx names; null where it names none
    shown: ?*const Object = null,
    /// DRAFT: of an XNode or a timed loop node, the id of the image it is drawn with
    imageResID: i32 = 0,
    /// DRAFT: the image of `Doc.images` that imageResID names; null where none is named or found
    image: ?*const Image = null,
};

/// DRAFT: A For Loop or a While Loop.
pub const Loop = extern struct {
    structure: Structure = .{},
    /// DRAFT: the terminal that gives the count of iterations done
    iteration: ?*const Object = null,
    /// DRAFT: of a For Loop, the terminal that takes the count of iterations to run
    loopLimitDCORef: ?*const Object = null,
    /// DRAFT: the terminal that stops or continues the loop
    condition: ?*const Object = null,
    /// DRAFT: the right sides of the loop's shift registers
    shiftRegisters: Slice(*const Object) = .empty,
    /// DRAFT: the terminals that decide whether a conditional tunnel takes an iteration's value
    tunnelConditions: Slice(*const Object) = .empty,
};

/// DRAFT: A flat sequence: its frames, each a sequence frame structure of one frame.
pub const FlatSequence = extern struct {
    structure: Structure = .{},
    sequenceFrames: Slice(*const Object) = .empty,
};

pub const CaseStructure = extern struct {
    pub const computed = [_]std.meta.FieldEnum(CaseStructure){.defaultFrame};
    structure: Structure = .{},
    /// DRAFT: the frame that runs when no selector value matches
    selectDefaultCase: i32 = 0,
    /// DRAFT: the values of the selector that choose each frame
    selectRangeList: Slice(CaseRange) = .empty,
    /// DRAFT: the values of the selector that choose each frame, where LabVIEW writes them in place of
    /// selectRangeList
    selectRangeList2: Slice(CaseRange) = .empty,
    /// DRAFT: of a selector of strings, the strings that the ranges name by place
    selectStringList: Slice(Slice(u8)) = .empty,
    /// DRAFT: the frame selectDefaultCase names; null where it names none
    defaultFrame: ?*const Object = null,
};

/// DRAFT: The object a wire ends at: it holds the part that draws it, or names the object it stands for.
pub const TerminalHolder = extern struct {
    pub const computed = [_]std.meta.FieldEnum(TerminalHolder){ .node, .wire, .frame, .pair, .name, .index, .direction, .role, .area, .attach };
    dcoRef: ?*const Object = null,
    label: ?*const Object = null,
    /// DRAFT: the node whose terminal it is: the node whose terminals list it, the structure on
    /// whose border it lies, or the terminal itself where it is the whole node, as a constant or a panel terminal
    /// is; null where none is found
    node: ?*const Object = null,
    /// DRAFT: the wire that ends at it; null where none does
    wire: ?*const Object = null,
    /// DRAFT: the frame it gives its value in or takes it from: for a terminal on a structure's border,
    /// the frame its side faces
    frame: ?*const Object = null,
    /// DRAFT: of a side of a shift register, the terminal in the same frame of its right side, or of a
    /// right side that of its first left side; of a terminal of a border node of an In Place Element structure,
    /// the terminal of its role at its place on the other node of its pair
    pair: ?*const Object = null,
    /// DRAFT: the name the terminal shows: of a panel terminal, the label of its control; of a property node,
    /// the first property it reads or writes; of an XNode, the name the XNode gives it; else the first label of the type of the part that draws it and of the
    /// bases of that type, which is the member a terminal of a Bundle or Unbundle By Name node names; empty
    /// where none of these is
    name: Slice(u8) = .empty,
    /// DRAFT: its place in the terminals of its node, or of the border object it is a side of
    index: u32 = 0,
    direction: Direction = .source,
    /// DRAFT: what the terminal is, by the object it holds or names
    role: Role = .plain,
    /// DRAFT: where it lies in the coordinates of its heap: the area of the part that draws it, of a panel
    /// terminal its own, of a constant's terminal that of the control that shows the value
    area: Rect = .{},
    /// DRAFT: the point a wire meets it at: the middle of `area`, moved by the termHotPoint of the part that
    /// draws it, 8 left on the strip by which a cluster enters a Bundle node, and on a terminal of a built-in
    /// function by where its icon lies in the node, which `rsrc/geometry.zig` `iconOffset` works out
    attach: Point = .{},

    /// DRAFT: Whether a terminal gives its wire's value or takes it. A panel terminal is a sink where it stands for
    /// an indicator; any other terminal where its objFlags hold `sink`, or hold `input` and the part it owns is no
    /// indicator.
    pub const Direction = enum(u8) { source, sink };

    pub const Role = enum(u8) {
        /// DRAFT: a terminal of a node
        plain,
        constant,
        /// DRAFT: a terminal of a control or indicator of the front panel
        panel,
        tunnel,
        /// DRAFT: a tunnel of a stacked sequence
        sequence_tunnel,
        /// DRAFT: a tunnel between the frames of a flat sequence
        frame_tunnel,
        /// DRAFT: a sequence local of a stacked sequence
        sequence_local,
        shift_left,
        shift_right,
        iteration,
        count,
        /// DRAFT: the terminal that stops or continues a loop
        loop_condition,
        /// DRAFT: the terminal that decides whether a conditional tunnel takes an iteration's value
        tunnel_condition,
        selector,
        /// DRAFT: a terminal of a feedback node
        feedback,
        /// DRAFT: of a border node of class 0x150 of an In Place Element structure, a terminal of the value its
        /// dcoAggRef names, inside or outside the structure: the cluster the left node takes elements out of and the
        /// right node puts them back into
        in_place_value,
        /// DRAFT: of such a border node, the terminal inside the structure of an element of the value
        in_place_element,
    };
};

/// DRAFT: The part that draws a terminal. On a structure's border, a tunnel or shift register owns the
/// terminals of its outer and inner sides.
pub const Terminal = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Terminal){.area};
    terminals: Slice(*const Object) = .empty,
    termBounds: Rect = .{},
    /// DRAFT: termBounds in the coordinates of the heap
    area: Rect = .{},
    termHotPoint: Point = .{},
    /// DRAFT: the picture drawn for the terminal
    termBMPs: u32 = 0,
    /// DRAFT: on a sub-VI call, the slot of the callee's connector pane
    paramIdx: i32 = 0,
    // TODO: on a primitive's terminal; what it counts is not established.
    primIndex: i32 = 0,
    // TODO: on a primitive's terminal; what it counts is not established.
    parmIndex: i32 = 0,
    /// DRAFT: of the indexer of a tunnel or a conditional terminal of a For Loop, the tunnel it serves
    tunnelRef: ?*const Object = null,
    /// DRAFT: of a terminal of a Bundle or Unbundle By Name node, the place of the member of the cluster it names
    i: i32 = 0,
    /// DRAFT: of a terminal of an XNode, its name
    xnode_terminal_text: Slice(u8) = .empty,
    /// DRAFT: of a terminal of a property node, the properties it reads or writes
    propertyItems: Slice(*const Object) = .empty,
};

/// DRAFT: A property a terminal of a property node reads or writes.
pub const PropertyItem = extern struct {
    /// DRAFT: its name, such as App.UserName
    propItemName: Slice(u8) = .empty,
    // TODO: not decoded.
    propItemCode: i32 = 0,
};

/// DRAFT: A tunnel through a structure's border: it owns the terminals of its outer and inner sides.
pub const Tunnel = extern struct {
    terminal: Terminal = .{},
    /// DRAFT: on a loop, the terminal that indexes an array per iteration
    indexer: ?*const Object = null,
    // TODO: not decoded.
    tunnelType: i32 = 0,
    // TODO: not decoded.
    defaultTunnelType: i32 = 0,
    // TODO: on a case or event structure; what it links is not established.
    tunnelLinkRef: ?*const Object = null,
    /// DRAFT: on a For Loop, the terminal that decides whether the tunnel takes an iteration's value
    conditionRef: ?*const Object = null,
    /// DRAFT: on a flat sequence, the tunnel of the next or previous frame it passes its value to
    peerRef: ?*const Object = null,
};

/// DRAFT: A side of a shift register of a loop, or a terminal of a feedback node.
pub const ShiftRegister = extern struct {
    terminal: Terminal = .{},
    /// DRAFT: of a right side, its left sides
    leftRegisters: Slice(*const Object) = .empty,
    /// DRAFT: of a left side, its right side
    rightRegister: ?*const Object = null,
};

pub const Label = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Label){.textRecord};
    // TODO: 16 on the label of the object that owns it and 82 on its caption; other values are not established.
    partRole: i32 = 0,
    fgColor: Color = .{},
    backgroundColor: Color = .{},
    // TODO: a file of LabVIEW 8.5 or earlier stores a number here, which stays in `rest`.
    /// DRAFT: the text and how it is drawn
    textRecField: Text = .{},
    /// DRAFT: of a file of LabVIEW 8.5 or earlier, the text record the number in `rest` names
    textRecord: ?*const TextRecord = null,
    /// DRAFT: the object a comment is attached to
    attachmentRef: ?*const Object = null,
};

/// DRAFT: A part of a control, which draws some of it.
pub const Part = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Part){.textRecord};
    // TODO: what part of its control it is; the values are not established.
    partRole: i32 = 0,
    fgColor: Color = .{},
    backgroundColor: Color = .{},
    // TODO: a file of LabVIEW 8.5 or earlier stores a number here, which stays in `rest`.
    /// DRAFT: the text a part shows and how it is drawn
    textRecField: Text = .{},
    /// DRAFT: of a file of LabVIEW 8.5 or earlier, the text record the number in `rest` names
    textRecord: ?*const TextRecord = null,
    /// DRAFT: of the item list of a ring, an enumeration or a boolean, the texts of its items
    bufValue: Slice(Slice(u8)) = .empty,
    /// DRAFT: of the display of a number, the format it shows the number in, such as %.2f
    formatStyle: Slice(u8) = .empty,
};

/// DRAFT: A constant of a block diagram: the control that shows its value.
pub const Constant = extern struct {
    ddoRef: ?*const Object = null,
    /// DRAFT: the value, of the constant's type; in a file of LabVIEW before 10.0, that of the entry of the data
    /// space its tdOffset names, which emit writes there, and no bytes where that data space is not decoded
    constValue: Value = .empty,
};

pub const Control = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Control){.label};

    parts: Slice(*const Object) = .empty,
    /// DRAFT: of a table, a listbox or a graph legend, the color of its border
    borderColor: Color = .{},
    /// DRAFT: of a numeric control, a ring or a color box, the least value it takes, of its type; no bytes where
    /// the file stores none
    stdNumMin: Value = .empty,
    /// DRAFT: the greatest value it takes
    stdNumMax: Value = .empty,
    /// DRAFT: the step by which it changes its value
    stdNumInc: Value = .empty,
    /// DRAFT: the label of the control, the first of its parts that is a text label of partRole 16
    label: ?*const Object = null,
};

/// DRAFT: The object of a front panel that holds a control's data: the control that shows it, and its
/// place on the connector pane.
pub const Dco = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Dco){.terminal};
    ddoRef: ?*const Object = null,
    /// DRAFT: the panel terminal of the block diagram that stands for it; null where none does
    terminal: ?*const Object = null,
    conNum: i32 = 0,
    // TODO: of a path, a refnum, a time stamp and the other types whose default value is not known, and of a
    // cluster that holds one, the member holds no bytes where the file stores no value.
    /// DRAFT: the value the control holds when the VI is loaded, of the object's type
    defaultData: Value = .empty,
};

/// DRAFT: The arrow from a comment to the object it is attached to.
pub const Arrow = extern struct {
    fgColor: Color = .{},
    backgroundColor: Color = .{},
};

/// DRAFT: The texts that describe the object that holds it.
pub const TipStrip = extern struct {
    // TODO: read as the object's description, then its tip strip, by the texts they hold; the file does not name
    // the places.
    tip_texts: Slice(Slice(u8)) = .empty,
};

pub const Pane = extern struct {
    parts: Slice(*const Object) = .empty,
    objects: Slice(*const Object) = .empty,
    origin: Point = .{},
};

// zlinter-enable field_naming

// zlinter-disable field_naming - a member that holds a field is named as `catalog.recordSpec` names it
/// DRAFT: A text and how it is drawn.
pub const Text = extern struct {
    pub const record: catalog.RecordKind = .text;

    // TODO: not decoded; 512, 1536, 1024 and 32768 in most texts.
    unknown_20: u32 = 0,
    /// DRAFT: how the text is laid out in its bounds
    mode: Mode = .{},
    text: Slice(u8) = .empty,
    // TODO: not decoded; set on few texts.
    bounds: Rect = .{},
    backgroundColor: Color = .{},
    /// DRAFT: the runs of characters drawn in one font and color, ascending by start
    runs: Slice(FontRun) = .empty,
};

// TODO: what the bits named unknown_N mean is not known; centered and inset are read as the inspector draws
// labels to match LabVIEW's renders of snippets, which no corpus law establishes.
pub const Mode = packed struct(u32) {
    unknown_0: u5 = 0,
    /// DRAFT: the text is centered in its bounds
    centered: bool = false,
    unknown_6: u17 = 0,
    /// DRAFT: the text is drawn two pixels in from its bounds, not one
    inset: bool = false,
    unknown_24: u8 = 0,
};

pub const FontRun = extern struct {
    pub const record: catalog.RecordKind = .font_run;

    /// DRAFT: the character the run begins at, counted from 0
    start: u32 = 0,
    /// DRAFT: the font, as its place in `Doc.fonts` less `predefined`: no run names one of the predefined fonts
    font: u32 = 0,
    color: Color = .{},

    /// DRAFT: How many predefined fonts lead `Doc.fonts`.
    pub const predefined = 3;
};

/// DRAFT: A value of a case structure's selector, or a range of them, that chooses a frame. For a selector of
/// strings, low and high are places in the structure's string list.
pub const CaseRange = extern struct {
    pub const record: catalog.RecordKind = .case_range;

    low: i32 = 0,
    high: i32 = 0,
    lowBound: Bound = .single,
    highBound: Bound = .single,
    /// DRAFT: the place of the frame among the structure's frames
    frame: u32 = 0,

    /// DRAFT: How one end of a range is bounded.
    pub const Bound = enum(u32) {
        /// DRAFT: one value, not a range
        single = 0,
        inclusive = 1,
        /// DRAFT: the range has no bound at this end
        open = 3,
    };
};

// zlinter-enable field_naming

/// DRAFT: A value that has a class but, unlike an object, no oid.
pub const Record = extern struct {
    class: catalog.Class,
    // TODO: a record's field ids are numbered within its class; `catalog.FieldId` names those of objects.
    /// DRAFT: its fields in the order the file stores them
    rest: Slice(Field),
};

pub const Field = extern struct {
    id: catalog.FieldId,
    value: Value,
};

/// DRAFT: What a field or a list item holds: `kind` says which member of `as` it is. The catalog declares
/// what each field holds; a value the declaration does not fit is a number or bytes.
pub const Value = extern struct {
    kind: Kind,
    as: extern union {
        number: i32,
        boolean: bool,
        bytes: Slice(u8),
        text: Slice(u8),
        texts: Slice(Slice(u8)),
        rect: Rect,
        point: Point,
        color: Color,
        object: *const Object,
        record: *const Record,
        list: *const List,
        /// DRAFT: null where the file names no object
        reference: ?*const Object,
        // TODO: the bytes of a value of the object's type that is not read yet: of an extended or fixed-point
        // number, a variant, a picture, a refnum of a kind whose flattened form is not decoded or a type that holds
        // one, or of an object whose type is not known; in a data space, also of a block or a pointer.
        typed: Slice(u8),
        /// DRAFT: the entry of the document's top types that names the type
        type: *const *const Type,
        /// DRAFT: a value of an integer or enumeration type
        integer: i64,
        /// DRAFT: a value of a single-precision type
        single: f32,
        /// DRAFT: a value of a double-precision type
        double: f64,
        /// DRAFT: a value of an extended-precision type, as LabVIEW flattens it: the bits of an IEEE 754 binary128
        /// number, most significant byte first
        extended: [16]u8,
        /// DRAFT: a value of a complex single-precision type: its real part, then its imaginary part
        complex_single: [2]f32,
        /// DRAFT: a value of a complex double-precision type: its real part, then its imaginary part
        complex_double: [2]f64,
        timestamp: Timestamp,
        path: *const Path,
        /// DRAFT: a value of a refnum type: the word that names the object it refers to while the VI runs
        refnum: u32,
        array: *const Elements,
        /// DRAFT: a value of a cluster type: the value of each member, in order
        cluster: Slice(Value),
        variant: *const Variant,
    },

    pub const Kind = enum(u32) { number, boolean, bytes, text, texts, rect, point, color, object, record, list, reference, typed, type, integer, single, double, extended, complex_single, complex_double, timestamp, path, refnum, array, cluster, variant };

    /// DRAFT: A value of no bytes, of a field that holds a value of its object's type.
    pub const empty: Value = .{ .kind = .typed, .as = .{ .typed = .empty } };
};

/// DRAFT: A value of an array type: the size of each dimension and the elements, the last dimension varying
/// fastest.
pub const Elements = extern struct {
    dimensions: Slice(u32),
    /// DRAFT: of an array of numbers or booleans, the elements end to end as LabVIEW holds them in memory: each in
    /// the bytes of its width, a complex number its real part first, in the byte order of the machine; else empty
    numbers: Slice(u8),
    /// DRAFT: of an array of any other type, the elements; else empty
    elements: Slice(Value),
};

/// DRAFT: A value of a variant type, which carries its own type: the version of LabVIEW that flattened it, the
/// types it holds, the one of them its value is of, and its named attributes. A string value holding a control
/// character but tab, line feed and carriage return is held as bytes.
pub const Variant = extern struct {
    version: Version,
    types: Slice(Type),
    /// DRAFT: null when the variant holds no value
    type: ?*const Type,
    value: Value,
    attributes: Slice(Attribute),

    pub const Attribute = extern struct {
        name: Slice(u8),
        value: Variant,
    };
};

/// DRAFT: A time as LabVIEW counts it: whole seconds since the start of 1904 in Universal Time, and the fraction
/// of a second in units of 2^-64 s.
pub const Timestamp = extern struct {
    seconds: i64,
    fraction: u64,
};

pub const Rect = extern struct { top: i16 = 0, left: i16 = 0, bottom: i16 = 0, right: i16 = 0 };

/// DRAFT: A point, vertical first as LabVIEW orders it.
pub const Point = extern struct { v: i16 = 0, h: i16 = 0 };

/// DRAFT: An array: its length, and the items the file stores; an item it leaves out holds its default.
pub const List = extern struct {
    len: u32,
    /// DRAFT: ascending by index
    items: Slice(Item),
};

pub const Item = extern struct {
    index: u32,
    value: Value,
};

/// DRAFT: A front panel or a block diagram in the compact form of LabVIEW before 9.0 (FPHc, BDHc): the nodes of a
/// heap, which name no uid where they stand: an object or a reference keeps its uid apart, in `unknown_values`,
/// or names none.
pub const CompactHeap = extern struct {
    root: CompactNode,
    // TODO: a value per object or reference that keeps its uid apart and four per number of no bytes of some field
    // ids; which value is whose is not decoded, as the order of the nodes does not give it.
    unknown_values: Slice(u16),
};

/// DRAFT: A node of a compact heap: what it is, its field id in what holds it, and what it holds by `form`.
pub const CompactNode = extern struct {
    form: Form,
    /// DRAFT: of a list item, the root and a field of a record, the id as the file stores it
    id: catalog.FieldId,
    /// DRAFT: of an object or a record
    class: catalog.Class = @fromBackingInt(0),
    /// DRAFT: of an object or a reference, whether it keeps a uid apart; one that does not names none
    keeps_uid: bool = false,
    /// DRAFT: of a list, its length
    len: u32 = 0,
    /// DRAFT: of a number, its zero to four bytes; of bytes, the bytes
    bytes: Slice(u8) = .empty,
    /// DRAFT: of an object, a record or a list, the nodes it holds in the order the file stores them
    nodes: Slice(CompactNode) = .empty,

    pub const Form = enum(u8) { object, record, list, reference, number, bytes, set };
};
