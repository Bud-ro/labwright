//! DRAFT: The block diagram the reader derives: nodes, terminals, wires, structures, frames and constants.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const Ref = lw.fields.Ref;
const Optional = lw.fields.Optional;
const Run = lw.fields.Run;
const Meta = schema.Meta;
const select = schema.select;
const TextSpan = lw.fields.Span.Text;
const BytesSpan = lw.fields.Span.Bytes;
const Reserved = lw.fields.Reserved;
const Rect = lw.fields.Rect;
const Point = lw.fields.Point;

/// DRAFT: One node of a diagram: a thing that data flows through.
pub const Node = extern struct {
    object: Ref(.object),
    kind: Kind,
    /// DRAFT: by kind: a primResID, or a row of `lw.Table.link`, `lw.Table.structure`, `lw.Table.constant`, `lw.Table.control`,
    /// `lw.Table.terminal` or `lw.Table.image`; `schema.none` when it has none
    what: Optional(u32),
    /// DRAFT: `Kind.primitive`: the word that selects which of its forms is drawn, 0 when it has one
    /// form; 0 for other kinds
    variant: u32,
    /// DRAFT: `Kind.border`: which data it works on; `BorderKind.other` for other kinds
    border: BorderKind,
    /// DRAFT: the frame that most closely encloses it; for a node with `inside`, it may be a frame of that
    /// node's inner diagram
    frame: Ref(.frame),
    /// DRAFT: the node whose own inner diagram it is part of; `schema.none` for a node of the main diagram.
    /// Being inside such a node does not hide a node
    inside: Optional(Ref(.node)),
    /// DRAFT: its terminals, in the order it holds them
    terminals: Run(.terminal),
    /// DRAFT: `Kind.foreign_call`: the symbol it calls
    text: TextSpan,
    /// DRAFT: `Kind.foreign_call`: the shared library, as a path body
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

    /// DRAFT: What a node is. The comment of each kind says what `Node.what` holds for it.
    pub const Kind = enum(u32) {
        /// DRAFT: its object's class, a row of `lw.Table.class`, says what it is
        other,
        /// DRAFT: a built-in function. what: its key of `lw.Table.primitive`. variant: the word that selects which
        /// of its forms is drawn, 0 when it has one form
        primitive,
        /// DRAFT: a call of another file. what: the row of `lw.Table.link` of the called file, or `schema.none`. The link
        /// is the one a LIbd section lists the call under: its offsets words (parts of slot
        /// `lw.links.Part.Slot.offsets`, `lw.links.Part.Slot.legacy_offsets` or `lw.links.Part.Slot.heap_api_offsets`) list the
        /// oid of the call, or else of the call's first descendant that a link of a kind it calls
        /// lists. Of those links, it is the one of kind PUPV for a polymorphic VI call, SVVI for a
        /// strictly typed static VI reference, DyOM for a class method call, and IUVI otherwise. A
        /// strictly typed static VI reference labeled with the file's own name, bare or qualified by
        /// its libraries, names no link
        sub_vi,
        /// DRAFT: a structure. what: its row of `lw.Table.structure`
        structure,
        /// DRAFT: a constant. what: its row of `lw.Table.constant`
        constant,
        /// DRAFT: a call into a shared library: see `text` and `path`
        foreign_call,
        /// DRAFT: stands for a control of the panel. what: that row of `lw.Table.control`, or `schema.none`. Its object
        /// holds no label text: its caption is the control's label
        panel_terminal,
        /// DRAFT: a border node of an in-place element structure, which stands for one of its terminals. what:
        /// that row of `lw.Table.terminal`; `schema.none` when it stands for none. Only an array element or cluster
        /// member border node is given one. border: which data it works on
        border,
        /// DRAFT: an XNode, drawn as an image the file holds for it. what: the row of `lw.Table.image` of that
        /// image, or `schema.none`
        xnode,
        /// DRAFT: a local or global variable (class 0x32): one terminal that reads or writes the value of a
        /// control. what: the row of `lw.Table.link`, of kind IUVI, of the global VI whose control it is,
        /// chosen as for `Kind.sub_vi`; `schema.none` when it has no link. A variable with no link is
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
    /// DRAFT: the object its dcoRef attribute names, or `schema.none`
    stands_for: Optional(Ref(.object)),
    /// DRAFT: its object's type, else the type of the part that draws it (its first child); `schema.none` when
    /// neither has one. On a call's terminal of a LabVIEW class type: the class on the caller's
    /// wire, which may differ from the class the callee's slot declares
    type: Optional(Ref(.type)),
    /// DRAFT: whether it gives or takes the wire's value. The first rule that applies decides:
    /// 1. it stands for an indicator, or its objFlags has `lw.objects.Object.Flags.sink`: a sink;
    /// 2. it stands for a control, or part_flags has `lw.objects.Object.Flags.indicator`: a source;
    /// 3. its objFlags has `lw.objects.Object.Flags.input`: a sink;
    /// 4. it is a constant's terminal: a source;
    /// 5. part_flags is not 0: a sink;
    /// 6. it is the only end of its wire that is not a sink: a source;
    /// 7. otherwise `Direction.unknown`. Rules 2 and 5 rest on an observed reading of part_flags
    direction: Direction,
    role: Role,
    /// DRAFT: which of `attach` and `rect` hold values, and how a tunnel or condition acts
    flags: Flags,
    reserved: Reserved(u8),
    /// DRAFT: the terminal it works with: the other side of a shift register or in-place pair, or the
    /// tunnel a condition decides; `schema.none` when it has none
    pair: Optional(Ref(.terminal)),
    /// DRAFT: the frame it faces: for a terminal on a structure's border, the frame its inner side is in;
    /// otherwise its node's frame
    frame: Ref(.frame),
    /// DRAFT: the tunnel, shift register or other border object of a structure that this terminal is one
    /// side of; `schema.none` when it is not on a border
    border: Optional(Ref(.object)),
    /// DRAFT: the objFlags of the part that draws it, 0 when it has none
    part_flags: lw.objects.Object.Flags,
    /// DRAFT: the code of the picture drawn for it: its termBMPs attribute, else that of the part that
    /// draws it, else that of its `border` object; `schema.none` when it has none
    glyph: Optional(u32),
    /// DRAFT: the name of the cluster member or parameter it carries; empty when none
    name: TextSpan,
    /// DRAFT: in diagram coordinates, when flags has `Flags.has_attach`. The center of `rect`,
    /// moved 4 toward the inside of its loop for a shift register; for a terminal of a built-in
    /// function with no rect, the point `lw.Table.primitive_terminal` gives on its icon. A wire need not
    /// be drawn to it: the drawn end is in the wire's `WireEnd`
    attach: Point(i32),
    /// DRAFT: the terminal itself, when flags has `Flags.has_rect`
    rect: Rect(i32),

    pub const meta: Meta(Terminal) = .{
        .table = .terminal,
        .layer = .{ .derived = .graph },
        .sorted = &.{.node},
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
    pub const Role = enum(u8) {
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

    /// DRAFT: Bits of `Terminal.flags`.
    pub const Flags = packed struct(u8) {
        /// DRAFT: a tunnel that indexes an array per iteration
        auto_index: bool = false,
        has_attach: bool = false,
        has_rect: bool = false,
        /// DRAFT: a condition that acts when false
        inverted: bool = false,
        _4: u4 = 0,
    };
};

/// DRAFT: One wire: the wire of one signal object. Four fields describe what it carries: `type` and `net_type`
/// are rows of `lw.Table.type`, type_code with `dimensions` is what the wire records, and net_carries is the
/// kind of data alone. When `type` and `net_type` are both `schema.none`, type_code with `dimensions` is all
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
    flags: Flags,
    /// DRAFT: the depth the wire records beside its type code, from which `dimensions` follows
    type_depth: u8,
    reserved_1: Reserved(u8),
    reserved_2: Reserved(u16),
    /// DRAFT: its type, taken from its ends, the source first, each end's object typed as `Terminal.type`
    /// is; `schema.none` when no end has a type that fits the wire
    type: Optional(Ref(.type)),
    /// DRAFT: the frame that most closely encloses it
    frame: Ref(.frame),
    /// DRAFT: the node whose own inner diagram it is part of, or `schema.none`
    inside: Optional(Ref(.node)),
    /// DRAFT: a number shared by the wires that carry one value. Wires joined through tunnels, or that
    /// meet at a point or on a terminal, share a net, but not through a terminal with
    /// `Terminal.Flags.auto_index`, nor at a point on such a terminal
    net: u32,
    /// DRAFT: the net's type: from any wire of it that has a `type`, else from the end that drives one of
    /// its wires, else from any end; `schema.none` when nothing says
    net_type: Optional(Ref(.type)),
    /// DRAFT: the kind of data in the net, as `lw.objects.Object.carries` of the terminal that drives it; 0 when not
    /// known, which is also the key of the void type code
    net_carries: lw.catalog.TypeCode.Key,
    reserved_3: Reserved(u8),
    reserved_4: Reserved(u16),
    net_flags: NetFlags,
    /// DRAFT: the end that gives the wire's value: its only end that is not a sink; else its only end that
    /// is a source; `schema.none` when it has neither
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

    /// DRAFT: Bits of `Wire.flags`.
    pub const Flags = packed struct(u8) {
        has_type_code: bool = false,
        has_dimensions: bool = false,
        /// DRAFT: its ends have types that name different classes or different shapes, so `type` is one
        /// reading among several
        ends_disagree: bool = false,
        _3: u5 = 0,
    };

    /// DRAFT: Bits of `Wire.net_flags`.
    pub const NetFlags = packed struct(u32) {
        /// DRAFT: some end of the net is an error cluster
        @"error": bool = false,
        _1: u31 = 0,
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
};

/// DRAFT: One end of a wire.
pub const WireEnd = extern struct {
    wire: Ref(.wire),
    terminal: Optional(Ref(.terminal)),
    /// DRAFT: the object it names, or `schema.none` when no object has that oid
    object: Optional(Ref(.object)),
    object_oid: u32,
    /// DRAFT: the type this end says flows, read as `Wire.type` is; `schema.none` when it says nothing that
    /// fits the wire
    type: Optional(Ref(.type)),
    /// DRAFT: which of `anchor` and `meets` hold rectangles, and whether the face the wire heads for lies
    /// behind its last turn
    flags: Flags,
    /// DRAFT: the thing the end is on: the node's icon, the structure's border piece, the constant
    anchor: Rect(i32),
    /// DRAFT: the small box on it where the wire arrives
    meets: Rect(i32),
    /// DRAFT: the wire segment whose point is this end's drawn end, or `schema.none`
    segment: Optional(Ref(.wire_segment)),
    /// DRAFT: 0 when that point is `WireSegment.from` of the segment, 1 when it is `WireSegment.to`
    segment_point: u32,
    placement: Placement,
    /// DRAFT: steps of -1, 0 or 1, the direction the wire travels as it arrives here
    heading: Point(i32),

    pub const meta: Meta(WireEnd) = .{
        .table = .wire_end,
        .layer = .{ .derived = .graph },
    };

    /// DRAFT: How the drawn end of a wire at one of its ends was placed. A viewer that draws its own picture
    /// inside `anchor` uses it to carry the end on to that picture's edge.
    pub const Placement = enum(u32) {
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

    /// DRAFT: Bits of `WireEnd.flags`.
    pub const Flags = packed struct(u32) {
        has_anchor: bool = false,
        has_meets: bool = false,
        /// DRAFT: the face of `anchor` the wire heads for lies behind its last turn: a viewer whose picture of
        /// the thing is smaller than `anchor` drops the last run if its picture's face is behind too
        behind: bool = false,
        _3: u29 = 0,
    };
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
};

/// DRAFT: One structure of a diagram: a loop, a case structure, a sequence and the like.
pub const Structure = extern struct {
    object: Ref(.object),
    kind: Kind,
    /// DRAFT: its frames, in order
    frames: Run(.frame),
    /// DRAFT: the frame the diagram shows, or `schema.none`. A flat sequence shows all its frames, whatever this
    /// names. Whether an object is drawn, its `lw.objects.Draw` rows alone say
    shown: Optional(Ref(.frame)),
    /// DRAFT: the frame taken when no case matches, or `schema.none`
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

    /// DRAFT: What kind of structure a structure is.
    pub const Kind = enum(u32) {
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
};

/// DRAFT: One frame of a structure. A frame's object has no bounds. A frame of a flat sequence lies at the
/// bounds of its object's parent, the sequence frame that holds it.
pub const Frame = extern struct {
    object: Ref(.object),
    /// DRAFT: the structure it is a frame of; `schema.none` for the top frame of a diagram, which every diagram
    /// has
    structure: Optional(Ref(.structure)),
    /// DRAFT: its place among the structure's frames, counted from 0
    index: u32,
    /// DRAFT: the selector values that choose it
    ranges: Run(.case_range),
    flags: Flags,

    pub const meta: Meta(Frame) = .{
        .table = .frame,
        .layer = .{ .derived = .structures },
        .sorted = &.{.structure},
    };

    /// DRAFT: Bits of `Frame.flags`.
    pub const Flags = packed struct(u32) {
        /// DRAFT: the frame of a disable structure whose code does not run
        disabled: bool = false,
        _1: u31 = 0,
    };
};

/// DRAFT: One selector value, or range of values, that chooses a frame.
pub const CaseRange = extern struct {
    low: i32,
    high: i32,
    low_bound: Bound,
    high_bound: Bound,
    text_form: TextForm,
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

    /// DRAFT: How a case selector value is written.
    pub const TextForm = enum(u16) {
        /// DRAFT: the selector is a number: `low` and `high`
        number,
        /// DRAFT: the selector is a string: `text`
        text,
        /// DRAFT: the selector is a string of up to four characters packed in `low`; `text` holds them, as
        /// `lw.objects.Object.label` holds a packed label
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
};

/// DRAFT: One constant value. The rows are the constants of the diagrams, read by their types, then the default
/// values of the controls (`lw.objects.Control.default_value`), then the elements and members of both.
pub const Constant = extern struct {
    /// DRAFT: the object it belongs to, or `schema.none`:
    /// 1. a diagram constant: the constant node's object, which has no bounds; exactly one of its
    /// children has bounds;
    /// 2. a control's default value: the control's data container, `lw.objects.Control.object`;
    /// 3. the k-th member of a cluster that has an object: the object named by the k-th reference
    /// of the member list (0x55) of the cluster's first cluster display (class 0x53);
    /// 4. an element of an array, or a member of a cluster that has no object: `schema.none`
    object: Optional(Ref(.object)),
    type: Optional(Ref(.type)),
    kind: Kind,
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
    /// tdOffset attribute (0x127) names (see `lw.types.DataSlot`)
    raw: BytesSpan,
    /// DRAFT: the label shown beside it; empty when it has none
    label: TextSpan,
    /// DRAFT: how it is shown: the characters its formatStyle attribute (0x74) packs in a number, as
    /// `lw.objects.Object.label` holds such a label; empty when it has none. A format string, when it has
    /// one, is a row of `lw.Table.object_text`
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

    /// DRAFT: How a constant's value is held. The comment of each kind names the fields that hold it.
    pub const Kind = enum(u8) {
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
        /// DRAFT: integer: its element count. dimensions: its dimensions. elements: one row of `lw.Table.constant`
        /// per element. An array has no element rows when it has more than `element_rows_max`
        /// elements of a fixed-size type (a number or a boolean), or lies within a control's default
        /// value (`lw.objects.Control.default_value`); `raw` then holds the elements after the dimensions, read
        /// by the element type
        array,
        /// DRAFT: elements: one row of `lw.Table.constant` per member, in member order
        cluster,
        /// DRAFT: integer: the refnum the file holds
        refnum,
        /// DRAFT: integer: whole seconds since 1904-01-01 00:00 UTC. fraction: the part of a second
        timestamp,
        /// DRAFT: the default value of its type, and `raw` is empty: a constant of a file saved before LabVIEW
        /// 10.0 with no constValue attribute (0x26c), whose type-map entry has `lw.types.MapEntry.Flags.bit11`
        /// and no data slot
        type_default,
        /// DRAFT: elements: two rows of `lw.Table.constant` of kind `Kind.float` and type `schema.none`, the
        /// real part and then the imaginary part
        complex,
    };

    /// DRAFT: The most elements of a fixed-size type for which an array constant is given rows of `lw.Table.constant`.
    pub const element_rows_max: u32 = 4096;
};
