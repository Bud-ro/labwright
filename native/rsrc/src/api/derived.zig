const api = @import("../api.zig");
const lw = @import("../labwright_rsrc.zig");
const schema = @import("../schema.zig");
const Table = api.Table;
const Ref = lw.Ref;
const Optional = lw.Optional;
const Run = lw.Run;
const Meta = schema.Meta;
const select = schema.select;
const TextSpan = lw.Span.Text;
const Utf8Span = lw.Span.Utf8;
const BytesSpan = lw.Span.Bytes;
const AnyRef = lw.AnyRef;
const Reserved = schema.Reserved;
const Rect = schema.Rect;
const Point = schema.Point;

/// DRAFT: The code page of a document's texts. A file holds its texts as bytes in the code page of the
/// machine that saved it, and names that code page nowhere. These are the code pages the reader can
/// take a document's texts to be in.
pub const TextEncoding = enum(u32) {
    windows_1252,
    /// DRAFT: code page 932
    shift_jis,
    /// DRAFT: code page 936
    gbk,
    /// DRAFT: code page 950
    big5,
    /// DRAFT: code page 949
    euc_kr,
    utf_8,
};

/// DRAFT: Why the reader takes a document's texts to be in the code page it names.
pub const TextEncodingBasis = enum(u32) {
    /// DRAFT: no text holds a byte of 0x80 or more; the code page is Windows-1252
    ascii,
    /// DRAFT: lw_save_record.region names a locale
    region,
    /// DRAFT: the platform of the font table is one whose texts are UTF-8
    platform,
    /// DRAFT: a font of the font table has a name that belongs to one locale
    font,
    /// DRAFT: a guess from the bytes of the texts
    detected,
};

/// DRAFT: The file at a glance; one row.
pub const Summary = extern struct {
    /// DRAFT: the file's name, as the file records it; empty for a library (LVAR)
    name: TextSpan,
    /// DRAFT: its window title; empty when it has none, and for a library
    title: TextSpan,
    /// DRAFT: the version of LabVIEW that saved the file, or LW_NONE
    version_row: Optional(Ref(.version)),
    /// DRAFT: the LabVIEW libraries that own the file, outermost first. For a document nested in a VI: the
    /// VI's libraries, then the VI's name, then the text "Instance"
    libraries: Run(.derived_text),
    /// DRAFT: the root of its main block diagram, or LW_NONE
    diagram: Optional(Ref(.object)),
    /// DRAFT: the root of its main front panel, or LW_NONE
    panel: Optional(Ref(.object)),
    /// DRAFT: the code page its texts are taken to be in
    text_encoding: TextEncoding,
    /// DRAFT: why the reader takes that code page
    text_encoding_basis: TextEncodingBasis,
    /// DRAFT: the type its CONP section names. For a file whose save record's kind is not
    /// LW_VI_KIND_CONTROL, LW_VI_KIND_GLOBAL or LW_VI_KIND_POLYMORPHIC, it is a function type: the
    /// members of its view (LW_T_TYPE_VIEW) are the slots of the connector pane, in order. For
    /// those three kinds it is not a function type and resolves to none: it is observed to be a
    /// cluster for LW_VI_KIND_GLOBAL and a polymorphic VI type (code 0xf2) for
    /// LW_VI_KIND_POLYMORPHIC. LW_NONE when the file has no CONP section that names a type, and for
    /// a library
    connector: Optional(Ref(.type)),

    pub const meta: Meta(Summary) = .{
        .table = .summary,
        .layer = .{ .derived = .summary },
    };
};

/// DRAFT: What a node is. The comment of each kind says what lw_node.what holds for it.
pub const NodeKind = enum(u32) {
    /// DRAFT: its object's class, a row of LW_T_CLASS, says what it is
    other,
    /// DRAFT: a built-in function. what: its key of LW_T_PRIMITIVE. variant: the word that selects which
    /// of its forms is drawn, 0 when it has one form
    primitive,
    /// DRAFT: a call of another file. what: the row of LW_T_LINK of the called file, or LW_NONE. The link
    /// is the one a LIbd section lists the call under: its offsets words (parts of slot
    /// LW_LINK_SLOT_OFFSETS, LW_LINK_SLOT_LEGACY_OFFSETS or LW_LINK_SLOT_HEAP_API_OFFSETS) list the
    /// oid of the call, or else of the call's first descendant that a link of a kind it calls
    /// lists. Of those links, it is the one of kind PUPV for a polymorphic VI call, SVVI for a
    /// strictly typed static VI reference, DyOM for a class method call, and IUVI otherwise. A
    /// strictly typed static VI reference labeled with the file's own name, bare or qualified by
    /// its libraries, names no link
    sub_vi,
    /// DRAFT: a structure. what: its row of LW_T_STRUCTURE
    structure,
    /// DRAFT: a constant. what: its row of LW_T_CONSTANT
    constant,
    /// DRAFT: a call into a shared library: see `text` and `path`
    foreign_call,
    /// DRAFT: stands for a control of the panel. what: that row of LW_T_CONTROL, or LW_NONE. Its object
    /// holds no label text: its caption is the control's label
    panel_terminal,
    /// DRAFT: a border node of an in-place element structure, which stands for one of its terminals. what:
    /// that row of LW_T_TERMINAL; LW_NONE when it stands for none. Only an array element or cluster
    /// member border node is given one. border: which data it works on
    border,
    /// DRAFT: an XNode, drawn as an image the file holds for it. what: the row of LW_T_IMAGE of that
    /// image, or LW_NONE
    xnode,
    /// DRAFT: a local or global variable (class 0x32): one terminal that reads or writes the value of a
    /// control. what: the row of LW_T_LINK, of kind IUVI, of the global VI whose control it is,
    /// chosen as for LW_NODE_KIND_SUB_VI; LW_NONE when it has no link. A variable with no link is
    /// labeled with a VI's name, observed most often the file's own. Which control it names is
    /// undecoded
    variable,
};

/// DRAFT: Which data an in-place element border node works on.
pub const BorderKind = enum(u32) {
    /// DRAFT: another kind of border node, or a node that is not a border node
    other,
    array_element,
    cluster_member,
};

/// DRAFT: One node of a diagram: a thing that data flows through.
pub const Node = extern struct {
    object: Ref(.object),
    kind: NodeKind,
    /// DRAFT: by kind: a primResID, or a row of LW_T_LINK, LW_T_STRUCTURE, LW_T_CONSTANT, LW_T_CONTROL,
    /// LW_T_TERMINAL or LW_T_IMAGE; LW_NONE when it has none
    what: Optional(u32),
    /// DRAFT: LW_NODE_KIND_PRIMITIVE: the word that selects which of its forms is drawn, 0 when it has one
    /// form; 0 for other kinds
    variant: u32,
    /// DRAFT: LW_NODE_KIND_BORDER: which data it works on; LW_BORDER_KIND_OTHER for other kinds
    border: BorderKind,
    /// DRAFT: the frame that most closely encloses it; for a node with `inside`, it may be a frame of that
    /// node's inner diagram
    frame: Ref(.frame),
    /// DRAFT: the node whose own inner diagram it is part of; LW_NONE for a node of the main diagram.
    /// Being inside such a node does not hide a node
    inside: Optional(Ref(.node)),
    /// DRAFT: its terminals, in the order it holds them
    terminals: Run(.terminal),
    /// DRAFT: LW_NODE_KIND_FOREIGN_CALL: the symbol it calls
    text: TextSpan,
    /// DRAFT: LW_NODE_KIND_FOREIGN_CALL: the shared library, as a path body
    path: BytesSpan,
    path_base: lw.links.Path.Base,
    /// DRAFT: the components of `path`, outermost first
    path_components: Run(.derived_text),
    /// DRAFT: the root of the heap it is in
    diagram: Ref(.object),

    pub const meta: Meta(Node) = .{
        .table = .node,
        .layer = .{ .derived = .graph },
        .sorted = &.{.object},
        .select = &.{
            select(Node, .what, .kind, &.{ .{ .when = .primitive, .is = .{ .code = .primitive } }, .{ .when = .sub_vi, .is = .{ .row = .link } }, .{ .when = .structure, .is = .{ .row = .structure } }, .{ .when = .constant, .is = .{ .row = .constant } }, .{ .when = .panel_terminal, .is = .{ .row = .control } }, .{ .when = .border, .is = .{ .row = .terminal } }, .{ .when = .xnode, .is = .{ .row = .image } }, .{ .when = .variable, .is = .{ .row = .link } } }, .nothing),
        },
    };
};

/// DRAFT: Whether a terminal gives or takes its wire's value.
pub const Direction = enum(u8) {
    unknown,
    /// DRAFT: the terminal gives the wire's value
    source,
    /// DRAFT: the terminal takes the wire's value
    sink,
};

/// DRAFT: What part a terminal plays on its node or structure.
pub const TerminalRole = enum(u8) {
    /// DRAFT: a terminal of a node
    plain,
    /// DRAFT: a tunnel through a structure's border
    tunnel,
    /// DRAFT: the side of a shift register that gives the previous iteration's value
    shift_left,
    /// DRAFT: the side of a shift register that takes this iteration's value
    shift_right,
    iteration,
    count,
    /// DRAFT: stops or continues a loop
    loop_condition,
    /// DRAFT: decides whether a conditional tunnel takes this iteration's value
    tunnel_condition,
    selector,
    /// DRAFT: a tunnel on the border of a stacked sequence
    sequence_tunnel,
    /// DRAFT: a tunnel on the border between frames of a flat sequence
    frame_tunnel,
    in_place_array,
    in_place_index,
    in_place_element,
};

/// DRAFT: Bits of lw_terminal.flags.
pub const TerminalFlags = packed struct(u8) {
    /// DRAFT: a tunnel that indexes an array per iteration
    auto_index: bool = false,
    has_attach: bool = false,
    has_rect: bool = false,
    /// DRAFT: a condition that acts when false
    inverted: bool = false,
    _4: u4 = 0,
};

/// DRAFT: One place where a wire can attach to a node.
pub const Terminal = extern struct {
    /// DRAFT: the terminal's object, the one wire ends name
    object: Ref(.object),
    node: Ref(.node),
    /// DRAFT: its place among the node's terminals, counted from 0. On a sub-VI call, the slot of the
    /// callee's connector pane it stands for. A terminal for a slot the callee leaves unused is
    /// observed to have an empty name and the void type
    index: u32,
    wire: Optional(Ref(.wire)),
    /// DRAFT: the object its dcoRef attribute names, or LW_NONE
    stands_for: Optional(Ref(.object)),
    /// DRAFT: its object's type, else the type of the part that draws it (its first child); LW_NONE when
    /// neither has one. On a call's terminal of a LabVIEW class type: the class on the caller's
    /// wire, which may differ from the class the callee's slot declares
    type: Optional(Ref(.type)),
    /// DRAFT: whether it gives or takes the wire's value. The first rule that applies decides:
    /// 1. it stands for an indicator, or its objFlags has LW_OBJECT_FLAG_SINK: a sink;
    /// 2. it stands for a control, or part_flags has LW_OBJECT_FLAG_INDICATOR: a source;
    /// 3. its objFlags has LW_OBJECT_FLAG_INPUT: a sink;
    /// 4. it is a constant's terminal: a source;
    /// 5. part_flags is not 0: a sink;
    /// 6. it is the only end of its wire that is not a sink: a source;
    /// 7. otherwise LW_DIRECTION_UNKNOWN. Rules 2 and 5 rest on an observed reading of part_flags
    direction: Direction,
    role: TerminalRole,
    /// DRAFT: which of `attach` and `rect` hold values, and how a tunnel or condition acts
    flags: TerminalFlags,
    reserved: Reserved(u8),
    /// DRAFT: the terminal it works with: the other side of a shift register or in-place pair, or the
    /// tunnel a condition decides; LW_NONE when it has none
    pair: Optional(Ref(.terminal)),
    /// DRAFT: the frame it faces: for a terminal on a structure's border, the frame its inner side is in;
    /// otherwise its node's frame
    frame: Ref(.frame),
    /// DRAFT: the tunnel, shift register or other border object of a structure that this terminal is one
    /// side of; LW_NONE when it is not on a border
    border: Optional(Ref(.object)),
    /// DRAFT: the objFlags of the part that draws it, 0 when it has none
    part_flags: lw.objects.Object.Flags,
    /// DRAFT: the code of the picture drawn for it: its termBMPs attribute, else that of the part that
    /// draws it, else that of its `border` object; LW_NONE when it has none
    glyph: Optional(u32),
    /// DRAFT: the name of the cluster member or parameter it carries; empty when none
    name: TextSpan,
    /// DRAFT: in diagram coordinates, when flags has LW_TERMINAL_FLAG_HAS_ATTACH. The center of `rect`,
    /// moved 4 toward the inside of its loop for a shift register; for a terminal of a built-in
    /// function with no rect, the point LW_T_PRIMITIVE_TERMINAL gives on its icon. A wire need not
    /// be drawn to it: the drawn end is in the wire's lw_wire_end
    attach: Point(i32),
    /// DRAFT: the terminal itself, when flags has LW_TERMINAL_FLAG_HAS_RECT
    rect: Rect(i32),

    pub const meta: Meta(Terminal) = .{
        .table = .terminal,
        .layer = .{ .derived = .graph },
        .sorted = &.{.node},
    };
};

/// DRAFT: Bits of lw_wire.net_flags.
pub const NetFlags = packed struct(u32) {
    /// DRAFT: some end of the net is an error cluster
    @"error": bool = false,
    _1: u31 = 0,
};

/// DRAFT: Bits of lw_wire.flags.
pub const WireFlags = packed struct(u8) {
    has_type_code: bool = false,
    has_dimensions: bool = false,
    /// DRAFT: its ends have types that name different classes or different shapes, so `type` is one
    /// reading among several
    ends_disagree: bool = false,
    _3: u5 = 0,
};

/// DRAFT: How the route the file holds for a wire was placed. A placed route that lies wholly under drawn
/// nodes keeps its fidelity; its segments are then only the stub legs that show beside those nodes, or
/// none.
pub const RouteFidelity = enum(u8) {
    /// DRAFT: no segments: only the ends are known, because the file holds no route or the reader did not
    /// place it. The terminal geometry of files saved by LabVIEW 8.0 to 8.5 is undecoded
    none,
    /// DRAFT: placed from one end; the far end was not checked
    walked,
    /// DRAFT: placed, and it arrives at the far end
    closed,
    /// DRAFT: the file gives no usable route; the segments are short legs drawn at the ends
    stub,
};

/// DRAFT: One wire: the wire of one signal object. Four fields describe what it carries: `type` and `net_type`
/// are rows of LW_T_TYPE, type_code with `dimensions` is what the wire records, and net_carries is the
/// kind of data alone. When `type` and `net_type` are both LW_NONE, type_code with `dimensions` is all
/// that is known of the wire's type.
pub const Wire = extern struct {
    /// DRAFT: its signal object, which stands for the whole wire; the wire objects (class 0x1d) under it
    /// hold its parts
    object: Ref(.object),
    /// DRAFT: the type code the wire records. For a scalar code, type_code and `dimensions` describe the
    /// whole type
    type_code: lw.catalog.TypeCode.Key,
    /// DRAFT: how many array dimensions surround that type
    dimensions: u8,
    route_fidelity: RouteFidelity,
    /// DRAFT: which of type_code and dimensions the wire records, and whether its ends disagree
    flags: WireFlags,
    /// DRAFT: the depth the wire records beside its type code, from which `dimensions` follows
    type_depth: u8,
    reserved_1: Reserved(u8),
    reserved_2: Reserved(u16),
    /// DRAFT: its type, taken from its ends, the source first, each end's object typed as lw_terminal.type
    /// is; LW_NONE when no end has a type that fits the wire
    type: Optional(Ref(.type)),
    /// DRAFT: the frame that most closely encloses it
    frame: Ref(.frame),
    /// DRAFT: the node whose own inner diagram it is part of, or LW_NONE
    inside: Optional(Ref(.node)),
    /// DRAFT: a number shared by the wires that carry one value. Wires joined through tunnels, or that
    /// meet at a point or on a terminal, share a net, but not through a terminal with
    /// LW_TERMINAL_FLAG_AUTO_INDEX, nor at a point on such a terminal
    net: u32,
    /// DRAFT: the net's type: from any wire of it that has a `type`, else from the end that drives one of
    /// its wires, else from any end; LW_NONE when nothing says
    net_type: Optional(Ref(.type)),
    /// DRAFT: the kind of data in the net, as lw_object.carries of the terminal that drives it; 0 when not
    /// known, which is also the key of the void type code
    net_carries: lw.catalog.TypeCode.Key,
    reserved_3: Reserved(u8),
    reserved_4: Reserved(u16),
    net_flags: NetFlags,
    /// DRAFT: the end that gives the wire's value: its only end that is not a sink; else its only end that
    /// is a source; LW_NONE when it has neither
    source: Optional(Ref(.wire_end)),
    /// DRAFT: its ends, in record order
    ends: Run(.wire_end),
    segments: Run(.wire_segment),

    pub const meta: Meta(Wire) = .{
        .table = .wire,
        .layer = .{ .derived = .graph },
        .sorted = &.{.object},
        .select = &.{
            select(Wire, .type_code, .flags, &.{.{ .when = .{ .has_type_code = true }, .is = .{ .code = .type_code } }}, .nothing),
            select(Wire, .dimensions, .flags, &.{.{ .when = .{ .has_dimensions = true }, .is = .int }}, .nothing),
        },
    };
};

/// DRAFT: How the drawn end of a wire at one of its ends was placed. A viewer that draws its own picture
/// inside `anchor` uses it to carry the end on to that picture's edge.
pub const EndPlacement = enum(u32) {
    /// DRAFT: the wire has no segment at this end
    none,
    /// DRAFT: where the route in the file puts it
    route,
    /// DRAFT: on a face of `anchor`, or of a part inside it, that the wire meets; put there, not where the
    /// route in the file ends
    face,
    /// DRAFT: at the middle of `anchor`: the head of a wire that leaves an icon
    center,
    /// DRAFT: one step past the route's own end, in the direction that closes it onto `anchor`
    closing,
    /// DRAFT: the end of a straight stub
    stub_straight,
    /// DRAFT: the end of a stub with a bend
    stub_bent,
};

/// DRAFT: Bits of lw_wire_end.flags.
pub const WireEndFlags = packed struct(u32) {
    has_anchor: bool = false,
    has_meets: bool = false,
    /// DRAFT: the face of `anchor` the wire heads for lies behind its last turn: a viewer whose picture of
    /// the thing is smaller than `anchor` drops the last run if its picture's face is behind too
    behind: bool = false,
    _3: u29 = 0,
};

/// DRAFT: One end of a wire.
pub const WireEnd = extern struct {
    wire: Ref(.wire),
    terminal: Optional(Ref(.terminal)),
    /// DRAFT: the object it names, or LW_NONE when no object has that oid
    object: Optional(Ref(.object)),
    object_oid: u32,
    /// DRAFT: the type this end says flows, read as lw_wire.type is; LW_NONE when it says nothing that
    /// fits the wire
    type: Optional(Ref(.type)),
    /// DRAFT: which of `anchor` and `meets` hold rectangles, and whether the face the wire heads for lies
    /// behind its last turn
    flags: WireEndFlags,
    /// DRAFT: the thing the end is on: the node's icon, the structure's border piece, the constant
    anchor: Rect(i32),
    /// DRAFT: the small box on it where the wire arrives
    meets: Rect(i32),
    /// DRAFT: the wire segment whose point is this end's drawn end, or LW_NONE
    segment: Optional(Ref(.wire_segment)),
    /// DRAFT: 0 when that point is the segment's `from`, 1 when it is its `to`
    segment_point: u32,
    placement: EndPlacement,
    /// DRAFT: steps of -1, 0 or 1, the direction the wire travels as it arrives here
    heading: Point(i32),

    pub const meta: Meta(WireEnd) = .{
        .table = .wire_end,
        .layer = .{ .derived = .graph },
    };
};

/// DRAFT: How a wire forks at a point: the junction code of the route the file holds, which names the directions
/// its branches leave in. A branch that would go back the way the route came goes left instead.
pub const Junction = enum(u16) {
    /// DRAFT: no fork: the wire only turns or ends here
    none,
    /// DRAFT: code 0x04: branches leave up, down and right
    cross,
    /// DRAFT: code 0x05: branches leave down and right
    down_right,
    /// DRAFT: code 0x06: branches leave up and right
    up_right,
    /// DRAFT: code 0x07: branches leave up and down
    up_down,
    /// DRAFT: several runs leave the wire's first point
    origin,
};

/// DRAFT: One straight run of a wire, in diagram coordinates, as a viewer draws it: the route the file holds,
/// moved and trimmed to meet what its ends are on. A route that is a single point is one segment whose
/// ends are equal.
pub const WireSegment = extern struct {
    /// DRAFT: in diagram coordinates
    from: Point(i32),
    /// DRAFT: in diagram coordinates
    to: Point(i32),
    from_junction: Junction,
    to_junction: Junction,

    pub const meta: Meta(WireSegment) = .{
        .table = .wire_segment,
        .layer = .{ .derived = .graph },
    };
};

/// DRAFT: How a constant's value is held. The comment of each kind names the fields that hold it.
pub const ConstantKind = enum(u8) {
    /// DRAFT: undecoded: only `raw` holds the value, which the reader does not read by its type. `raw` is
    /// empty where the file holds the value as a number, and where the reader finds no value for
    /// the constant
    undecoded,
    /// DRAFT: integer
    integer,
    /// DRAFT: number
    float,
    /// DRAFT: integer: 0 or 1
    boolean,
    /// DRAFT: text
    text,
    /// DRAFT: text: a path body. path_components: its components. path_base: how it is rooted
    path,
    /// DRAFT: integer: its element count. dimensions: its dimensions. elements: one row of LW_T_CONSTANT
    /// per element. An array has no element rows when it has more than LW_CONSTANT_ELEMENT_ROWS_MAX
    /// elements of a fixed-size type (a number or a boolean), or lies within a control's default
    /// value (lw_control.default_value); `raw` then holds the elements after the dimensions, read
    /// by the element type
    array,
    /// DRAFT: elements: one row of LW_T_CONSTANT per member, in member order
    cluster,
    /// DRAFT: integer: the refnum the file holds
    refnum,
    /// DRAFT: integer: whole seconds since 1904-01-01 00:00 UTC. fraction: the part of a second
    timestamp,
    /// DRAFT: the default value of its type, and `raw` is empty: a constant of a file saved before LabVIEW
    /// 10.0 with no constValue attribute (0x26c), whose type-map entry has LW_TYPE_MAP_FLAG_BIT11
    /// and no data slot
    type_default,
    /// DRAFT: elements: two rows of LW_T_CONSTANT of kind LW_CONSTANT_KIND_FLOAT and type LW_NONE, the
    /// real part and then the imaginary part
    complex,
};

/// DRAFT: The most elements of a fixed-size type for which an array constant is given rows of LW_T_CONSTANT.
pub const constant_element_rows_max: u32 = 4096;

/// DRAFT: One constant value. The rows are the constants of the diagrams, read by their types, then the default
/// values of the controls (lw_control.default_value), then the elements and members of both.
pub const Constant = extern struct {
    /// DRAFT: the object it belongs to, or LW_NONE:
    /// 1. a diagram constant: the constant node's object, which has no bounds; exactly one of its
    /// children has bounds;
    /// 2. a control's default value: the control's data container, lw_control.object;
    /// 3. the k-th member of a cluster that has an object: the object named by the k-th reference
    /// of the member list (0x55) of the cluster's first cluster display (class 0x53);
    /// 4. an element of an array, or a member of a cluster that has no object: LW_NONE
    object: Optional(Ref(.object)),
    type: Optional(Ref(.type)),
    kind: ConstantKind,
    reserved_1: Reserved(u8),
    reserved_2: Reserved(u16),
    /// DRAFT: for an array: the index, counted from 0, of the element its display starts at, from the
    /// arrayElementValue attribute of the array index group of its array object; 0 when it has none
    first_shown: u32,
    /// DRAFT: an integer or boolean value
    integer: i64,
    /// DRAFT: a floating-point value; for an extended-precision value (type code 0x0b), the nearest
    /// double, while `raw` is exact
    number: f64,
    /// DRAFT: a text, or a path body
    text: TextSpan,
    /// DRAFT: the flattened value as the file holds it; empty when the file holds it as a number. After a
    /// value whose every byte is zero, the file holds one more byte 0x00, for a reason not
    /// established; `raw` leaves that byte out of a value read by its type. A constant with no
    /// constValue attribute (0x26c), as files of LabVIEW 8.0 to 9.0 hold, holds the data slot its
    /// tdOffset attribute (0x127) names (see lw_data_slot)
    raw: BytesSpan,
    /// DRAFT: the label shown beside it; empty when it has none
    label: TextSpan,
    /// DRAFT: how it is shown: the characters its formatStyle attribute (0x74) packs in a number, as
    /// lw_object.label holds such a label; empty when it has none. A format string, when it has
    /// one, is a row of LW_T_OBJECT_TEXT
    format: TextSpan,
    /// DRAFT: the elements of an array, the members of a cluster or the parts of a complex number, in the
    /// order the file holds them
    elements: Run(.constant),
    /// DRAFT: the size of each dimension of an array
    dimensions: Run(.derived_word),
    /// DRAFT: for a path: its components, outermost first
    path_components: Run(.derived_text),
    /// DRAFT: for a path: how it is rooted
    path_base: lw.links.Path.Base,
    reserved_3: Reserved(u32),
    /// DRAFT: for a timestamp: the part of a second, in units of 2^-64 s
    fraction: u64,

    pub const meta: Meta(Constant) = .{
        .table = .constant,
        .layer = .{ .derived = .constants },
    };
};

/// DRAFT: What kind of structure a structure is.
pub const StructureKind = enum(u32) {
    other,
    @"for",
    @"while",
    case,
    stacked_sequence,
    flat_sequence,
    disable,
    event,
    timed_loop,
    in_place,
    math_script,
};

/// DRAFT: One structure of a diagram: a loop, a case structure, a sequence and the like.
pub const Structure = extern struct {
    object: Ref(.object),
    kind: StructureKind,
    /// DRAFT: its frames, in order
    frames: Run(.frame),
    /// DRAFT: the frame the diagram shows, or LW_NONE. A flat sequence shows all its frames, whatever this
    /// names. Whether an object is drawn, its lw_draw rows alone say
    shown: Optional(Ref(.frame)),
    /// DRAFT: the frame taken when no case matches, or LW_NONE
    default_frame: Optional(Ref(.frame)),
    /// DRAFT: what its selector label shows; empty when it has none. The case frames of files saved by
    /// LabVIEW 8 and 9 hold no selector values in the form the reader reads; for them this label,
    /// the shown frame's selector, is all that is decoded
    label: TextSpan,

    pub const meta: Meta(Structure) = .{
        .table = .structure,
        .layer = .{ .derived = .structures },
        .sorted = &.{.object},
    };
};

/// DRAFT: Bits of lw_frame.flags.
pub const FrameFlags = packed struct(u32) {
    /// DRAFT: the frame of a disable structure whose code does not run
    disabled: bool = false,
    _1: u31 = 0,
};

/// DRAFT: One frame of a structure. A frame's object has no bounds. A frame of a flat sequence lies at the
/// bounds of its object's parent, the sequence frame that holds it.
pub const Frame = extern struct {
    object: Ref(.object),
    /// DRAFT: the structure it is a frame of; LW_NONE for the top frame of a diagram, which every diagram
    /// has
    structure: Optional(Ref(.structure)),
    /// DRAFT: its place among the structure's frames, counted from 0
    index: u32,
    /// DRAFT: the selector values that choose it
    ranges: Run(.case_range),
    flags: FrameFlags,

    pub const meta: Meta(Frame) = .{
        .table = .frame,
        .layer = .{ .derived = .structures },
        .sorted = &.{.structure},
    };
};

/// DRAFT: How a case selector value is written.
pub const CaseTextForm = enum(u16) {
    /// DRAFT: the selector is a number: `low` and `high`
    number,
    /// DRAFT: the selector is a string: `text`
    text,
    /// DRAFT: the selector is a string of up to four characters packed in `low`; `text` holds them, as
    /// lw_object.label holds a packed label
    packed_text,
};

/// DRAFT: How one end of a selector range is bounded.
pub const Bound = enum(u8) {
    /// DRAFT: a single value, not a range
    single,
    /// DRAFT: the range includes this end
    inclusive,
    /// DRAFT: the range is unbounded at this end
    open,
};

/// DRAFT: One selector value, or range of values, that chooses a frame.
pub const CaseRange = extern struct {
    low: i32,
    high: i32,
    low_bound: Bound,
    high_bound: Bound,
    text_form: CaseTextForm,
    /// DRAFT: the string, or the low end of a range of strings
    text: TextSpan,
    /// DRAFT: the high end of a range of strings; empty for a single string
    high_text: TextSpan,
    /// DRAFT: its place in the structure's list of ranges as the file holds it, counted from 0
    order: u32,

    pub const meta: Meta(CaseRange) = .{
        .table = .case_range,
        .layer = .{ .derived = .structures },
    };
};

/// DRAFT: One text of the document that holds a byte of 0x80 or more, read in the document's code page; a text
/// that is not valid in that code page is read as Windows-1252. One row per distinct span, ascending by
/// `source.at`, then `source.len`. The key is `source`. A text with no row is ASCII, and is its own
/// UTF-8.
pub const Utf8Text = extern struct {
    /// DRAFT: the text as the file holds it
    source: BytesSpan,
    /// DRAFT: the same text in UTF-8
    utf8: Utf8Span,

    pub const meta: Meta(Utf8Text) = .{
        .table = .utf8_text,
        .layer = .{ .derived = .utf8 },
        .key = &.{.source},
        .sorted = &.{.source},
    };
};

/// DRAFT: How much of one section the reader decodes. One row per section, in section order.
pub const Coverage = extern struct {
    section: Ref(.section),
    /// DRAFT: the length of its body, inflated; for a section that holds a file, the length of that file's
    /// LW_EMIT_FORM_INFLATED emission
    inflated_len: u32,
    /// DRAFT: how many of those bytes are undecoded: the bytes of the section's rows of
    /// LW_T_UNDECODED_RANGE, each counted for the reason lw_undecoded_why gives. A data slot's value
    /// is framed by its entry's type and does not count. For a section that holds a file, the sum of
    /// the inner document's counts, at most `inflated_len`
    undecoded: u32,
    /// DRAFT: where its stored bytes start in the bytes lw_parse was given, after the section's length
    /// word, counting lw_file.image_at. For a document from lw_open, the offset in its section's
    /// inflated body. 0 for a document an edit made
    stored_at: u32,
    /// DRAFT: how many stored bytes it has: its body, or for a compressed section the inflated length word
    /// and the zlib stream (see lw_file); 0 for a document an edit made
    stored_len: u32,

    pub const meta: Meta(Coverage) = .{
        .table = .coverage,
        .layer = .{ .derived = .coverage },
        .sorted = &.{.section},
    };
};

/// DRAFT: Why a section was not decoded, or was decoded only in part. Where a reason does not mention lw_fault.at,
/// the fault concerns the whole section, and `at` is 0.
pub const FaultReason = enum(u32) {
    /// DRAFT: the heap is too short to hold its length word
    heap_too_short,
    /// DRAFT: framing of the heap stopped at lw_fault.at
    heap_truncated,
    /// DRAFT: framing of the heap stopped at lw_fault.at
    heap_unknown_lead,
    /// DRAFT: framing of the heap stopped at lw_fault.at
    heap_marker,
    /// DRAFT: framing of the heap stopped at lw_fault.at
    heap_list_lead,
    /// DRAFT: framing of the heap stopped at lw_fault.at
    heap_item_tag,
    /// DRAFT: framing of the heap stopped at lw_fault.at
    heap_wide_escape,
    /// DRAFT: framing of the heap stopped at lw_fault.at
    heap_reference_form,
    /// DRAFT: framing of the heap stopped at lw_fault.at
    heap_close_list,
    /// DRAFT: framing of the heap stopped at lw_fault.at
    heap_close_unopened,
    /// DRAFT: framing of the heap stopped at lw_fault.at
    heap_close_mismatch,
    /// DRAFT: the body begins with the RSRC magic but does not parse as a file, or is nested too deep
    nested_file_refused,
    /// DRAFT: the body does not read as a type pool
    types_undecoded,
    /// DRAFT: the rows read from the body do not encode back to it; lw_fault.at is the first byte where
    /// they differ
    reencode_differs,
    /// DRAFT: the body does not read as a type map
    type_map_undecoded,
    /// DRAFT: the body does not read as a heap type list
    heap_type_list_undecoded,
    /// DRAFT: the body does not read as a link list
    link_undecoded,
    /// DRAFT: the walk of the links stopped at lw_fault.at
    link_stopped,
    /// DRAFT: no saving version, type map or type pool to read the data space by
    data_space_no_context,
    /// DRAFT: the body does not read as a data space
    data_space_undecoded,
    /// DRAFT: the walk of the default values stopped at lw_fault.at
    data_space_stopped,
    /// DRAFT: the body does not read in the form its section tag declares
    declared_undecoded,
    /// DRAFT: framing of the heap stopped at lw_fault.at
    heap_length_width,
    /// DRAFT: a heap in the BDHc/FPHc or BDHP/FPHP form: no object is derived from it
    older_form_not_derived,
};

/// DRAFT: Where decoding stopped, and why. A heap of a BDHc or FPHc section is framed into records (LW_T_C_HEAP),
/// and a BDHP or FPHP heap is opaque, but no object, node, wire or control is derived from either: each
/// such section has a fault of reason LW_FAULT_REASON_OLDER_FORM_NOT_DERIVED.
pub const Fault = extern struct {
    section: Ref(.section),
    /// DRAFT: an offset in the section's inflated body, as lw_fault_reason says; otherwise 0
    at: u32,
    reason: FaultReason,

    pub const meta: Meta(Fault) = .{
        .table = .fault,
        .layer = .{ .derived = .parse },
    };
};

/// DRAFT: Where one stored row lies in the file lw_emit writes in the LW_EMIT_FORM_INFLATED form, and where
/// single fields of it lie. lw_file describes the container's layout and how its offsets map to the
/// bytes given to lw_parse.
///
/// Every stored row of the document has at least one extent of its own, whose field is LW_NO_FIELD. It
/// covers all that is written for the row, the length words and padding of its parts included. A row
/// that writes nothing, such as a code region or a number block of no bytes, has an extent of length 0.
/// The rows of a document nested in a section are not here: the inner document's own LW_T_EXTENT places
/// them in its own emission, which is the section's body inflated.
///
/// A field extent covers the field's own bytes and nothing else: a text without its length, or the bytes
/// of an LW_RECORD_SHAPE_BYTES record (its `value`) without the record's head. A field extent lies inside
/// its row's extent, except for the fields of LW_T_SECTION, which lie in the info area: its tag in the
/// entry of its block, which the block's sections share, its id in its descriptor and its name in the
/// name table. Only the tables whose description gives placed_fields have field extents, and not for
/// every field. These fields have no extent:
///   1. a field that has no bytes of its own;
///   2. lw_font.name, whose bytes follow the font entries of its table, outside the font's row extent;
///   3. the value of an LW_RECORD_SHAPE_NUMBER record, which is the last `extent` bytes of the record's
///      row extent, big-endian.
///
/// The container's own framing has no extent of its own. The extent of an LW_T_SECTION row covers its
/// length word and its body. The padding after a section, the info area, the block list, the descriptors
/// and the name table lie only in the extent of the LW_T_FILE row. Where a row of LW_T_DEVIATION, such
/// as one of rule LW_RULE_SECTION_GAP, holds some of those bytes, that row has its own extent.
///
/// The rows are in file order, a row before its fields. Where several extents cover the same bytes, the
/// extent of a row comes before those of the rows it holds through runs or through row fields other than
/// a section's; remaining ties are in table order, then row order.
pub const Extent = extern struct {
    /// DRAFT: the table of the stored row
    table: Table,
    /// DRAFT: the field's index among the fields of the row, as the description numbers them, or LW_NO_FIELD
    /// for the row as a whole
    field_index: Optional(u16),
    row: AnyRef,
    /// DRAFT: where it starts in the LW_EMIT_FORM_INFLATED emission
    at: u32,
    /// DRAFT: how many bytes it takes
    len: u32,

    pub const meta: Meta(Extent) = .{
        .table = .extent,
        .layer = .{ .derived = .extents },
        .select = &.{
            select(Extent, .row, .table, &.{}, .selected_table_row),
        },
    };
};

/// DRAFT: Why bytes are undecoded.
pub const UndecodedWhy = enum(u16) {
    /// DRAFT: they are an undecoded field of the row, whose field extent (LW_T_EXTENT) has the same at and
    /// len
    field,
    /// DRAFT: they are the value of an LW_RECORD_SHAPE_BYTES record whose id has no row of LW_T_ATTRIBUTE,
    /// or one of value kind LW_VALUE_KIND_UNKNOWN or LW_VALUE_KIND_NUMBER: the reader reads nothing
    /// of them
    attribute_not_read,
    /// DRAFT: they are the value of a defaultData record (attribute 0x25a) from which no control's default
    /// value of a kind other than LW_CONSTANT_KIND_UNDECODED was read. A value is read only when the
    /// walk of its type takes all of its bytes, the one 0x00 after an all-zero value included. A value
    /// read only in part, such as a cluster with a member the reader cannot read, is
    /// LW_CONSTANT_KIND_UNDECODED, and all its bytes count
    default_not_read,
};

/// DRAFT: One run of undecoded bytes, the bytes LW_T_COVERAGE counts, in the file lw_emit writes in the
/// LW_EMIT_FORM_INFLATED form. The rows are in file order and do not overlap. The undecoded count of a
/// section that holds no file is the sum of the lengths of its rows; a section that holds a file has
/// none here, and the inner document's own LW_T_UNDECODED_RANGE places its bytes.
pub const UndecodedRange = extern struct {
    /// DRAFT: where it starts in the LW_EMIT_FORM_INFLATED emission
    at: u32,
    len: u32,
    /// DRAFT: the section whose body holds it
    section: Ref(.section),
    /// DRAFT: the table of the stored row that holds the bytes
    table: Table,
    why: UndecodedWhy,
    row: AnyRef,

    pub const meta: Meta(UndecodedRange) = .{
        .table = .undecoded_range,
        .layer = .{ .derived = .undecoded },
        .sorted = &.{.at},
        .select = &.{
            select(UndecodedRange, .row, .table, &.{}, .selected_table_row),
        },
    };
};
