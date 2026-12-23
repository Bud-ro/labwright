//! DRAFT: The rows of the derived tables, in table order: what the stored tables mean, built when first asked for.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Table = lw.Table;
const Ref = lw.fields.Ref;
const Optional = lw.fields.Optional;
const Run = lw.fields.Run;
const Meta = schema.Meta;
const select = schema.select;
const TextSpan = lw.fields.Span.Text;
const Utf8Span = lw.fields.Span.Utf8;
const BytesSpan = lw.fields.Span.Bytes;
const AnyRef = lw.fields.AnyRef;
const Bool = lw.fields.Bool;
const Reserved = lw.fields.Reserved;
const Rect = lw.fields.Rect;
const Point = lw.fields.Point;
const Colors = lw.fields.Colors;

/// DRAFT: Where decoding stopped, and why. A heap of a BDHc or FPHc section is framed into records (`Table.c_heap`),
/// and a BDHP or FPHP heap is opaque, but no object, node, wire or control is derived from either: each
/// such section has a fault of reason `Reason.older_form_not_derived`.
pub const Fault = extern struct {
    section: Ref(lw.Section),
    /// DRAFT: an offset in the section's inflated body, as `Reason` says; otherwise 0
    at: u32,
    reason: Reason,

    pub const meta: Meta(Fault) = .{
        .table = .fault,
        .layer = .{ .derived = .parse },
    };

    /// DRAFT: Why a section was not decoded, or was decoded only in part. Where a reason does not mention `Fault.at`,
    /// the fault concerns the whole section, and `at` is 0.
    pub const Reason = enum(u32) {
        /// DRAFT: the heap is too short to hold its length word
        heap_too_short,
        /// DRAFT: framing of the heap stopped at `Fault.at`
        heap_truncated,
        /// DRAFT: framing of the heap stopped at `Fault.at`
        heap_unknown_lead,
        /// DRAFT: framing of the heap stopped at `Fault.at`
        heap_marker,
        /// DRAFT: framing of the heap stopped at `Fault.at`
        heap_list_lead,
        /// DRAFT: framing of the heap stopped at `Fault.at`
        heap_item_tag,
        /// DRAFT: framing of the heap stopped at `Fault.at`
        heap_wide_escape,
        /// DRAFT: framing of the heap stopped at `Fault.at`
        heap_reference_form,
        /// DRAFT: framing of the heap stopped at `Fault.at`
        heap_close_list,
        /// DRAFT: framing of the heap stopped at `Fault.at`
        heap_close_unopened,
        /// DRAFT: framing of the heap stopped at `Fault.at`
        heap_close_mismatch,
        /// DRAFT: the body begins with the RSRC magic but does not parse as a file, or is nested too deep
        nested_file_refused,
        /// DRAFT: the body does not read as a type pool
        types_undecoded,
        /// DRAFT: the rows read from the body do not encode back to it; `Fault.at` is the first byte where
        /// they differ
        reencode_differs,
        /// DRAFT: the body does not read as a type map
        type_map_undecoded,
        /// DRAFT: the body does not read as a heap type list
        heap_type_list_undecoded,
        /// DRAFT: the body does not read as a link list
        link_undecoded,
        /// DRAFT: the walk of the links stopped at `Fault.at`
        link_stopped,
        /// DRAFT: no saving version, type map or type pool to read the data space by
        data_space_no_context,
        /// DRAFT: the body does not read as a data space
        data_space_undecoded,
        /// DRAFT: the walk of the default values stopped at `Fault.at`
        data_space_stopped,
        /// DRAFT: the body does not read in the form its section tag declares
        declared_undecoded,
        /// DRAFT: framing of the heap stopped at `Fault.at`
        heap_length_width,
        /// DRAFT: a heap in the BDHc/FPHc or BDHP/FPHP form: no object is derived from it
        older_form_not_derived,
    };
};

/// DRAFT: One object of a diagram or a panel: a node, a wire, a terminal, a control, a label. The key is the
/// oid, which is unique across both heaps of a file.
///
/// Rows are in the order the heaps hold the objects. So an object's descendants are the rows after it
/// up to `end`, and its children are found by starting at the row after it and stepping to each
/// child's `end`. The rows of one heap ascend by `record`, so the object a record opens is found by
/// bisection.
pub const Object = extern struct {
    oid: u32,
    /// DRAFT: the record that opens it
    record: Ref(lw.Record),
    /// DRAFT: its parent, or `schema.none` at the root
    parent: Optional(Ref(Object)),
    /// DRAFT: one past its last descendant
    end: u32,
    /// DRAFT: its class code, which with `heap` is the key of its row of `lw.Table.class`
    class_code: lw.catalog.Class.Code,
    heap: lw.Heap.Kind,
    /// DRAFT: the role of its class, after the rules that give a role to a class of unknown role
    role: lw.catalog.Class.Role,
    /// DRAFT: its objFlags attribute, 0 when it has none
    flags: Flags,
    /// DRAFT: in the coordinates of its diagram or panel. These are the bounds the file records for the
    /// object, added to those of its bounded ancestors. A label's bounds are added to its owner's,
    /// and a flat sequence frame holder's to the sequence's. On a panel:
    /// 1. The outermost panes lie at 0, 0, and the position they record is not applied, so panel
    /// coordinates are those of the window's content. An outermost pane's parent is the panel root
    /// frame (class 0x4c), the child of `lw.Summary.panel` that holds them.
    /// 2. An object of a pane's member list (list 0x14e) lies at the pane's top left, plus the
    /// bounds it records, plus the pane's origin (attribute 0xd0: top, then left; 0, 0 when
    /// absent). In the pane of a cluster, it also adds the tops and lefts that the pane and its
    /// ancestors record, up to the first ancestor that records none.
    /// 3. A free label (class 0xa) of a member list keeps that place. The decorations (class 0x9)
    /// and free labels of an outermost pane's member list also add that pane's recorded top left.
    /// Most members so placed are observed inside their pane; the placement of the others is
    /// undecoded. On a diagram:
    /// 1. The bounded objects of a pane's member list (list 0x14e), except its decorations (class
    /// 0x9), are moved together with what they hold, so that the least of their tops and the least
    /// of their lefts are the pane's. Decorations are not moved.
    /// 2. Members of panes of 32 by 32 or 16 by 10, observed to be panes of clusters shown as
    /// icons, often lie outside them; the flag that says so is undecoded. Nothing under a member
    /// that lies outside its diagram pane has a `Draw` row.
    /// 3. In files saved before LabVIEW 8.6, a structure's bounds are not added to its children's:
    /// they share its space.
    /// 4. An attachment arrow (class 0x177) records bounds relative to the top left of the label
    /// whose attachment reference (0x28a) names it, and these bounds do not apply that. The arrow
    /// has no `Draw` row of its own: the label's `Draw.Part.arrow` row draws it. Document bounds
    /// (opcode 0x5f) are not applied
    bounds: Rect(i32),
    /// DRAFT: 1 when the file records bounds for it; they may be empty, as a wire's are
    has_bounds: Bool(u16),
    /// DRAFT: the kind of data it holds or shows when carries_basis is not `CarriesBasis.unknown`;
    /// otherwise 0
    carries: lw.catalog.TypeCode.Key,
    carries_basis: CarriesBasis,
    /// DRAFT: how many objects enclose it
    depth: u32,
    /// DRAFT: its label's text; empty when it has none. The text comes from, in order:
    /// 1. its own text record (opcode 0x22), as a label object holds;
    /// 2. for a label that names a TRec section by its attribute 0x12d (LabVIEW 8.5 and earlier),
    /// that section's one run; empty when the section holds no run or more than one;
    /// 3. for a node, its label child's text. A control's label is `Control.label_row`. A label
    /// the file packs in a number (attribute 0x22: up to four characters, the first in the highest
    /// byte) is the span of those characters, which the reader adds to the pool after the stored
    /// bytes
    label: TextSpan,
    /// DRAFT: its type: its own, else that of the object it stands for; `schema.none` when it has none
    type: Optional(Ref(lw.Type)),
    /// DRAFT: 0x00RRGGBB; `schema.none` when absent or transparent. Foreground is the fgColor attribute (0x6f),
    /// not the color of a label's text, which is `TextRun.color`
    colors: Colors,

    pub const meta: Meta(Object) = .{
        .table = .object,
        .layer = .{ .derived = .objects },
        .key = &.{.oid},
        .select = &.{
            select(Object, .class_code, .heap, &.{}, .next_key_part),
            select(Object, .carries, .carries_basis, &.{ .{ .when = .type, .is = .{ .code = .type_code } }, .{ .when = .evidence, .is = .{ .code = .type_code } }, .{ .when = .catalog, .is = .{ .code = .type_code } } }, .nothing),
        },
    };

    /// DRAFT: Bits of `Object.flags` and `lw.Terminal.part_flags` whose meaning is known. A bit means what its name
    /// says only on the kind of object its comment names.
    pub const Flags = packed struct(u32) {
        /// DRAFT: a control that shows a value and takes none. On the part that draws a terminal
        /// (`lw.Terminal.part_flags`), it is observed set where the terminal gives its wire's value, as
        /// on terminals named "error out", and clear where the terminal takes it
        indicator: bool = false,
        _1: u2 = 0,
        label_hidden: bool = false,
        _4: u7 = 0,
        label_no_backing: bool = false,
        _12: u2 = 0,
        /// DRAFT: a terminal that takes its wire's value. A terminal with this bit whose drawing part has
        /// `Flags.indicator` gives its value instead, and is never wired
        input: bool = false,
        /// DRAFT: a terminal that takes its wire's value
        sink: bool = false,
        /// DRAFT: on Build Array: the inputs are joined; on a loop condition: stop if true. On a Bundle or
        /// Unbundle By Name node (class 0x63), it is observed set on Unbundle By Name and clear on
        /// Bundle By Name, with exceptions
        concatenate: bool = false,
        _17: u3 = 0,
        /// DRAFT: on a tunnel, together with `Flags.bit21`: the tunnel is drawn with a center dot
        /// (`Draw.Flags.center_dot`); alone, not established
        bit20: bool = false,
        /// DRAFT: on a tunnel, together with `Flags.bit20`: the tunnel is drawn with a center dot;
        /// alone, not established
        bit21: bool = false,
        convert_legacy: bool = false,
        glyph_hidden: bool = false,
        /// DRAFT: on a tunnel: the tunnel is drawn hollow (`Draw.Flags.hollow`)
        tunnel_hollow: bool = false,
        _25: u1 = 0,
        read_lines: bool = false,
        _27: u5 = 0,

        /// DRAFT: the same bit on a case structure: Case Insensitive Match of string selector values. It is
        /// also observed set on case structures whose selector values are all numbers, and on some with
        /// none
        pub const case_insensitive: std.meta.FieldEnum(Flags) = .tunnel_hollow;
    };

    /// DRAFT: How `Object.carries` is known.
    pub const CarriesBasis = enum(u8) {
        /// DRAFT: nothing says; `carries` is 0
        unknown,
        type,
        /// DRAFT: the object has no type; from the records it holds: a format string, a path, items, a symbol
        evidence,
        /// DRAFT: nothing in the file says; from what the reader knows of the built-in function that produces
        /// it
        catalog,
    };
};

/// DRAFT: One reference from one object to another.
pub const Reference = extern struct {
    /// DRAFT: the object that refers
    owner: Ref(Object),
    /// DRAFT: the record that refers
    record: Ref(lw.Record),
    target_oid: u32,
    /// DRAFT: the object with that oid, or `schema.none` when no object has it
    target: Optional(Ref(Object)),
    /// DRAFT: the record's id, as `lw.Record.id`; `lw.Table.attribute` documents it
    record_id: u32,

    pub const meta: Meta(Reference) = .{
        .table = .reference,
        .layer = .{ .derived = .objects },
    };
};

/// DRAFT: Where one stored row lies in the file `lw.Doc.emit` writes in the `lw.Doc.EmitForm.inflated` form, and where
/// single fields of it lie. `lw.File` describes the container's layout and how its offsets map to the
/// bytes given to `lw.Doc.parse` or `lw.Doc.parsePng`.
///
/// Every stored row of the document has at least one extent of its own, whose field is `schema.no_field`. It
/// covers all that is written for the row, the length words and padding of its parts included. A row
/// that writes nothing, such as a code region or a number block of no bytes, has an extent of length 0.
/// The rows of a document nested in a section are not here: the inner document's own `Table.extent` places
/// them in its own emission, which is the section's body inflated.
///
/// A field extent covers the field's own bytes and nothing else: a text without its length, or the bytes
/// of an `lw.Record.Shape.bytes` record (its `lw.Record.value`) without the record's head. A field extent lies inside
/// its row's extent, except for the fields of `Table.section`, which lie in the info area: its tag in the
/// entry of its block, which the block's sections share, its id in its descriptor and its name in the
/// name table. Only the tables whose description gives placed_fields have field extents, and not for
/// every field. These fields have no extent:
///   1. a field that has no bytes of its own;
///   2. `lw.Font.name`, whose bytes follow the font entries of its table, outside the font's row extent;
///   3. the value of an `lw.Record.Shape.number` record, which is the last `lw.Record.extent` bytes of the record's
///      row extent, big-endian.
///
/// The container's own framing has no extent of its own. The extent of a `Table.section` row covers its
/// length word and its body. The padding after a section, the info area, the block list, the descriptors
/// and the name table lie only in the extent of the `Table.file` row. Where a row of `Table.deviation`, such
/// as one of rule `lw.Deviation.Rule.section_gap`, holds some of those bytes, that row has its own extent.
///
/// The rows are in file order, a row before its fields. Where several extents cover the same bytes, the
/// extent of a row comes before those of the rows it holds through runs or through row fields other than
/// a section's; remaining ties are in table order, then row order.
pub const Extent = extern struct {
    /// DRAFT: the table of the stored row
    table: Table,
    /// DRAFT: the field's index among the fields of the row, as the description numbers them, or `schema.no_field`
    /// for the row as a whole
    field_index: Optional(u16),
    row: AnyRef,
    /// DRAFT: where it starts in the `lw.Doc.EmitForm.inflated` emission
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

/// DRAFT: One node of a diagram: a thing that data flows through.
pub const Node = extern struct {
    object: Ref(Object),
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
    frame: Ref(Frame),
    /// DRAFT: the node whose own inner diagram it is part of; `schema.none` for a node of the main diagram.
    /// Being inside such a node does not hide a node
    inside: Optional(Ref(Node)),
    /// DRAFT: its terminals, in the order it holds them
    terminals: Run(Terminal),
    /// DRAFT: `Kind.foreign_call`: the symbol it calls
    text: TextSpan,
    /// DRAFT: `Kind.foreign_call`: the shared library, as a path body
    path: BytesSpan,
    path_base: lw.LinkPath.Base,
    /// DRAFT: the components of `path`, outermost first
    path_components: Run(DerivedText),
    /// DRAFT: the root of the heap it is in
    diagram: Ref(Object),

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
        /// `lw.LinkPart.Slot.offsets`, `lw.LinkPart.Slot.legacy_offsets` or `lw.LinkPart.Slot.heap_api_offsets`) list the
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
    object: Ref(Object),
    node: Ref(Node),
    /// DRAFT: its place among the node's terminals, counted from 0. On a sub-VI call, the slot of the
    /// callee's connector pane it stands for. A terminal for a slot the callee leaves unused is
    /// observed to have an empty name and the void type
    index: u32,
    wire: Optional(Ref(Wire)),
    /// DRAFT: the object its dcoRef attribute names, or `schema.none`
    stands_for: Optional(Ref(Object)),
    /// DRAFT: its object's type, else the type of the part that draws it (its first child); `schema.none` when
    /// neither has one. On a call's terminal of a LabVIEW class type: the class on the caller's
    /// wire, which may differ from the class the callee's slot declares
    type: Optional(Ref(lw.Type)),
    /// DRAFT: whether it gives or takes the wire's value. The first rule that applies decides:
    /// 1. it stands for an indicator, or its objFlags has `lw.Object.Flags.sink`: a sink;
    /// 2. it stands for a control, or part_flags has `lw.Object.Flags.indicator`: a source;
    /// 3. its objFlags has `lw.Object.Flags.input`: a sink;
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
    pair: Optional(Ref(Terminal)),
    /// DRAFT: the frame it faces: for a terminal on a structure's border, the frame its inner side is in;
    /// otherwise its node's frame
    frame: Ref(Frame),
    /// DRAFT: the tunnel, shift register or other border object of a structure that this terminal is one
    /// side of; `schema.none` when it is not on a border
    border: Optional(Ref(Object)),
    /// DRAFT: the objFlags of the part that draws it, 0 when it has none
    part_flags: lw.Object.Flags,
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
    object: Ref(Object),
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
    type: Optional(Ref(lw.Type)),
    /// DRAFT: the frame that most closely encloses it
    frame: Ref(Frame),
    /// DRAFT: the node whose own inner diagram it is part of, or `schema.none`
    inside: Optional(Ref(Node)),
    /// DRAFT: a number shared by the wires that carry one value. Wires joined through tunnels, or that
    /// meet at a point or on a terminal, share a net, but not through a terminal with
    /// `Terminal.Flags.auto_index`, nor at a point on such a terminal
    net: u32,
    /// DRAFT: the net's type: from any wire of it that has a `type`, else from the end that drives one of
    /// its wires, else from any end; `schema.none` when nothing says
    net_type: Optional(Ref(lw.Type)),
    /// DRAFT: the kind of data in the net, as `lw.Object.carries` of the terminal that drives it; 0 when not
    /// known, which is also the key of the void type code
    net_carries: lw.catalog.TypeCode.Key,
    reserved_3: Reserved(u8),
    reserved_4: Reserved(u16),
    net_flags: NetFlags,
    /// DRAFT: the end that gives the wire's value: its only end that is not a sink; else its only end that
    /// is a source; `schema.none` when it has neither
    source: Optional(Ref(WireEnd)),
    /// DRAFT: its ends, in record order
    ends: Run(WireEnd),
    segments: Run(WireSegment),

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
    wire: Ref(Wire),
    terminal: Optional(Ref(Terminal)),
    /// DRAFT: the object it names, or `schema.none` when no object has that oid
    object: Optional(Ref(Object)),
    object_oid: u32,
    /// DRAFT: the type this end says flows, read as `Wire.type` is; `schema.none` when it says nothing that
    /// fits the wire
    type: Optional(Ref(lw.Type)),
    /// DRAFT: which of `anchor` and `meets` hold rectangles, and whether the face the wire heads for lies
    /// behind its last turn
    flags: Flags,
    /// DRAFT: the thing the end is on: the node's icon, the structure's border piece, the constant
    anchor: Rect(i32),
    /// DRAFT: the small box on it where the wire arrives
    meets: Rect(i32),
    /// DRAFT: the wire segment whose point is this end's drawn end, or `schema.none`
    segment: Optional(Ref(WireSegment)),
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
    object: Ref(Object),
    kind: Kind,
    /// DRAFT: its frames, in order
    frames: Run(Frame),
    /// DRAFT: the frame the diagram shows, or `schema.none`. A flat sequence shows all its frames, whatever this
    /// names. Whether an object is drawn, its `lw.Draw` rows alone say
    shown: Optional(Ref(Frame)),
    /// DRAFT: the frame taken when no case matches, or `schema.none`
    default_frame: Optional(Ref(Frame)),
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
    object: Ref(Object),
    /// DRAFT: the structure it is a frame of; `schema.none` for the top frame of a diagram, which every diagram
    /// has
    structure: Optional(Ref(Structure)),
    /// DRAFT: its place among the structure's frames, counted from 0
    index: u32,
    /// DRAFT: the selector values that choose it
    ranges: Run(CaseRange),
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
        /// `lw.Object.label` holds a packed label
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
/// values of the controls (`lw.Control.default_value`), then the elements and members of both.
pub const Constant = extern struct {
    /// DRAFT: the object it belongs to, or `schema.none`:
    /// 1. a diagram constant: the constant node's object, which has no bounds; exactly one of its
    /// children has bounds;
    /// 2. a control's default value: the control's data container, `lw.Control.object`;
    /// 3. the k-th member of a cluster that has an object: the object named by the k-th reference
    /// of the member list (0x55) of the cluster's first cluster display (class 0x53);
    /// 4. an element of an array, or a member of a cluster that has no object: `schema.none`
    object: Optional(Ref(Object)),
    type: Optional(Ref(lw.Type)),
    kind: Kind,
    reserved_1: Reserved(u8),
    reserved_2: Reserved(u16),
    /// DRAFT: for an array: the index, counted from 0, of the element its display starts at, from the
    /// arrayElementValue attribute of the array index group of its array object; 0 when it has none
    first_shown: u32,
    /// DRAFT: an integer or boolean value
    integer: i64 align(4),
    /// DRAFT: a floating-point value; for an extended-precision value (type code 0x0b), the nearest
    /// double, while `raw` is exact
    number: f64 align(4),
    /// DRAFT: a text, or a path body
    text: TextSpan,
    /// DRAFT: the flattened value as the file holds it; empty when the file holds it as a number. After a
    /// value whose every byte is zero, the file holds one more byte 0x00, for a reason not
    /// established; `raw` leaves that byte out of a value read by its type. A constant with no
    /// constValue attribute (0x26c), as files of LabVIEW 8.0 to 9.0 hold, holds the data slot its
    /// tdOffset attribute (0x127) names (see `lw.DataSlot`)
    raw: BytesSpan,
    /// DRAFT: the label shown beside it; empty when it has none
    label: TextSpan,
    /// DRAFT: how it is shown: the characters its formatStyle attribute (0x74) packs in a number, as
    /// `lw.Object.label` holds such a label; empty when it has none. A format string, when it has
    /// one, is a row of `lw.Table.object_text`
    format: TextSpan,
    /// DRAFT: the elements of an array, the members of a cluster or the parts of a complex number, in the
    /// order the file holds them
    elements: Run(Constant),
    /// DRAFT: the size of each dimension of an array
    dimensions: Run(DerivedWord),
    /// DRAFT: for a path: its components, outermost first
    path_components: Run(DerivedText),
    /// DRAFT: for a path: how it is rooted
    path_base: lw.LinkPath.Base,
    reserved_3: Reserved(u32),
    /// DRAFT: for a timestamp: the part of a second, in units of 2^-64 s
    fraction: u64 align(4),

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
        /// value (`lw.Control.default_value`); `raw` then holds the elements after the dimensions, read
        /// by the element type
        array,
        /// DRAFT: elements: one row of `lw.Table.constant` per member, in member order
        cluster,
        /// DRAFT: integer: the refnum the file holds
        refnum,
        /// DRAFT: integer: whole seconds since 1904-01-01 00:00 UTC. fraction: the part of a second
        timestamp,
        /// DRAFT: the default value of its type, and `raw` is empty: a constant of a file saved before LabVIEW
        /// 10.0 with no constValue attribute (0x26c), whose type-map entry has `lw.TypeMapEntry.Flags.bit11`
        /// and no data slot
        type_default,
        /// DRAFT: elements: two rows of `lw.Table.constant` of kind `Kind.float` and type `schema.none`, the
        /// real part and then the imaginary part
        complex,
    };

    /// DRAFT: The most elements of a fixed-size type for which an array constant is given rows of `lw.Table.constant`.
    pub const element_rows_max: u32 = 4096;
};

/// DRAFT: One control or indicator of a panel; one row per data container. The members of a cluster and the
/// elements of an array have no row: read their `Object.type` and `Object.carries`, the `Label` rows
/// they own and their rows of `lw.Table.object_text`. A control file (LVCC) has at most one control. Where its
/// save record has `lw.SaveRecord.StatusFlags.typedef`, its connector (`lw.Summary.connector`) is observed to be a
/// typedef whose base is a type row apart from the control's type, of the same code and shape. Where the
/// save record has neither `lw.SaveRecord.StatusFlags.typedef` nor `lw.SaveRecord.StatusFlags.strict_typedef`, the connector
/// is observed to be the control's own type row.
pub const Control = extern struct {
    /// DRAFT: its data container
    object: Ref(Object),
    /// DRAFT: the object that draws it, or `schema.none`. Its description and tip strip
    /// (`ObjectText.Kind.help`, `ObjectText.Kind.tip`) are rows of this object, never of
    /// `object`
    display: Optional(Ref(Object)),
    type: Optional(Ref(lw.Type)),
    /// DRAFT: its slot on the connector pane, counted from 0: the index of a member of the view of
    /// `lw.Summary.connector`, taken from the control's conNum attribute (0x044). 0 when it has no
    /// conNum and is the only such control of the panel. `schema.none` when:
    /// 1. its conNum is 255, matches no member, or is shared with another control;
    /// 2. it has no typeDesc attribute (0x13a);
    /// 3. the connector is not a function type
    pane_index: Optional(u32),
    indicator: Bool(u8),
    flags: Flags,
    reserved: Reserved(u16),
    /// DRAFT: the items of an enum or ring; of a boolean, the texts of its button (1, 2 or 4 of them). The
    /// values of a ring's items are its list 0x1ea (ring_values), one record per item in item
    /// order: a number, or for a ring of type DBL (code 0x0a) eight bytes holding the double. A
    /// ring without that list has its item indices as values, and an enum never has one
    items: Run(DerivedText),
    /// DRAFT: the node that stands for it on the diagram, or `schema.none`
    terminal_node: Optional(Ref(Node)),
    /// DRAFT: its minimum, when flags has `Flags.has_minimum`
    minimum: f64 align(4),
    /// DRAFT: its maximum, when flags has `Flags.has_maximum`
    maximum: f64 align(4),
    /// DRAFT: its label: the label of `display` whose partRole attribute is 16, else that of a child of
    /// `object`; `schema.none` when it has none. The text is the label object's `Object.label`
    label_row: Optional(Ref(Label)),
    /// DRAFT: its default value, a row of `lw.Table.constant` whose object is `object`, read by `type`; `schema.none`
    /// when the file stores none, and the value is then the default value of its type. It comes
    /// from the defaultData attribute (0x25a) of `object`; in a file saved before LabVIEW 10.0
    /// without one, from the data slot that its tdOffset attribute (0x127) names (see
    /// `lw.DataSlot`). An array within it has no element rows: its elements are in its raw
    default_value: Optional(Ref(Constant)),

    pub const meta: Meta(Control) = .{
        .table = .control,
        .layer = .{ .derived = .graph },
        .sorted = &.{.object},
    };

    /// DRAFT: Bits of `Control.flags`.
    pub const Flags = packed struct(u8) {
        has_minimum: bool = false,
        has_maximum: bool = false,
        _2: u6 = 0,
    };
};

/// DRAFT: What a viewer paints for each diagram and each panel, in the order to paint it. A viewer that paints
/// the rows in order needs no ordering of its own. An object has one row, unless its parts are painted at
/// different times; then it has one row per part, each at its place in the order. An object with no row
/// is not drawn:
///   - the parts of a pane's part list (0xe1), its scroll bars among them, have no row, and some lie
///     outside the pane;
///   - the wire objects (class 0x1d) that hold the parts of a wire have no row, while the wire's signal
///     object has one with an empty `rect`, at the place in the order where its wire is painted.
/// Every page of a tab control has rows; which page the control shows is undecoded.
pub const Draw = extern struct {
    object: Ref(Object),
    flags: Flags,
    part: Part,
    /// DRAFT: what is drawn. The object's bounds, except where the flags say the row draws something else
    /// of the object. For an object under a constant whose shown label lies inside its bounds: the
    /// box or parts beside that label
    rect: Rect(i32),
    /// DRAFT: for a wire-terminal square: the wire whose color it takes; for a wire's signal object: that
    /// wire; otherwise `schema.none`
    wire: Optional(Ref(Wire)),
    /// DRAFT: for a glyph: the code of the picture drawn, as `lw.Terminal.glyph`; otherwise `schema.none`
    glyph: Optional(u32),
    /// DRAFT: for an arrow: the object it points at; otherwise `schema.none`
    target: Optional(Ref(Object)),
    /// DRAFT: for an arrow, what it points at
    target_rect: Rect(i32),

    pub const meta: Meta(Draw) = .{
        .table = .draw,
        .layer = .{ .derived = .graph },
    };

    /// DRAFT: Bits of `Draw.flags`.
    pub const Flags = packed struct(u32) {
        /// DRAFT: inside a disabled frame
        disabled: bool = false,
        /// DRAFT: a case frame chosen by an error
        error_case: bool = false,
        /// DRAFT: a tunnel drawn hollow
        hollow: bool = false,
        /// DRAFT: a tunnel drawn with a center dot
        center_dot: bool = false,
        /// DRAFT: a border terminal drawn as the square a visible wire attaches to
        wire_terminal: bool = false,
        /// DRAFT: a terminal drawn as a glyph on a structure's border
        glyph: bool = false,
        /// DRAFT: one of the rectangles an array shell wraps its elements in; `rect` is that rectangle. The
        /// object of an array's element is drawn once, on one cell, and cell k lies k element sizes on
        /// from it inside the shell. `lw.Constant.first_shown` gives the element the display starts at;
        /// whether the drawn cell is that element is not established
        shell_wrap: bool = false,
        /// DRAFT: a label of a panel, drawn by a row of `Part.whole`; the text of a diagram label is a
        /// row of `Part.text`
        label: bool = false,
        _8: u24 = 0,
    };

    /// DRAFT: The part of an object that a row of `lw.Table.draw` paints.
    pub const Part = enum(u32) {
        /// DRAFT: everything of the object that no other row of it draws
        whole,
        /// DRAFT: the filled box behind a label's text
        backing,
        /// DRAFT: a label's or caption's text. A diagram label with no text of its own under a constant (an
        /// ancestor with a row of `lw.Table.constant`) shows the nearest such constant's value
        text,
        /// DRAFT: the arrow from a label to what it is attached to; the only row that draws the attachment
        /// arrow object (class 0x177)
        arrow,
        /// DRAFT: the strip of a case selector, without its text
        strip,
    };
};

/// DRAFT: Lists of numbers owned by rows of derived tables.
// zlinter-disable-next-line no_redundant_name - derived_word is the name of its table, beside the stored word
pub const DerivedWord = extern struct {
    /// DRAFT: one number of a list that a row owns
    value: u32,

    pub const meta: Meta(DerivedWord) = .{
        .table = .derived_word,
        .layer = .{ .derived = .constants },
    };
};

/// DRAFT: Lists of texts owned by rows of derived tables.
// zlinter-disable-next-line no_redundant_name - derived_text is the name of its table, beside the stored text
pub const DerivedText = extern struct {
    /// DRAFT: one text of a list that a row owns
    text: TextSpan,

    pub const meta: Meta(DerivedText) = .{
        .table = .derived_text,
        .layer = .{ .derived = .graph },
    };
};

/// DRAFT: What one link is called: its first qualified name. Row i names link i.
pub const LinkName = extern struct {
    /// DRAFT: the parts of the name, outermost first; none when the link has no name. For a link of kind
    /// DyOM: the name of the LabVIEW class, whose last part is the last component of the link's
    /// path, a name ending in .lvclass; where the link has no name, that component names the class.
    /// The method's name is the `lw.LinkPart.Kind.text` part of slot `lw.LinkPart.Slot.member_name`, which
    /// equals the label of the node that calls it
    texts: Run(lw.Text),

    pub const meta: Meta(LinkName) = .{
        .table = .link_name,
        .layer = .{ .derived = .links },
    };
};

/// DRAFT: One path of a link. The rows follow the links, and the paths of one link follow its parts. The first
/// path of a link, of slot `lw.LinkPart.Slot.basic_path`, is the file it links to. A path of slot
/// `lw.LinkPart.Slot.heap_path` is the file of the LabVIEW library that owns the target; it is empty when the
/// link records none.
///
/// A relative path is read from the file that holds the link:
///   1. Each leading empty component goes up one level, the first to the folder of that file.
///   2. The components after them go down from there. A path is observed to continue past a .lvclass or
///      .llb file to a member inside it.
///   3. A relative path whose first component is not empty names no folder. For a link of kind IUVI or
///      VIVI, that component is the summary name of a document nested in the linking one. For a link of
///      kind NEXF, DSEF, DNDA or DNVA, it is the path's one component: a bare library or assembly name,
///      such as kernel32.dll or mscorlib.
/// A relative path in a document nested in another is observed to resolve against the outer file's path
/// followed by the instance as a folder, and some resolve one level higher.
pub const LinkPath = extern struct {
    link: Ref(lw.Link),
    link_part: Ref(lw.LinkPart),
    path_base: Base,
    /// DRAFT: its components, outermost first
    components: Run(DerivedText),
    /// DRAFT: 1 when it lies under the vi.lib folder of a LabVIEW installation: its first component is the
    /// vi.lib marker
    in_vi_lib: Bool(u32),

    pub const meta: Meta(LinkPath) = .{
        .table = .link_path,
        .layer = .{ .derived = .links },
        .sorted = &.{.link},
    };

    /// DRAFT: How a path is rooted.
    pub const Base = enum(u32) {
        /// DRAFT: from the root of a volume
        absolute,
        /// DRAFT: from a folder: see `LinkPath`
        relative,
        /// DRAFT: the path type that holds no path
        not_a_path,
        /// DRAFT: a network path
        unc,
        /// DRAFT: a form the reader does not read: see the link part's bytes
        other,
        /// DRAFT: no path: the row has none, or its part is a PTH0 path of no bytes
        none,
    };
};

/// DRAFT: What one type comes to once the rows it points at are followed. Row i describes row i of `lw.Table.type`.
pub const TypeView = extern struct {
    /// DRAFT: this type with every typedef around it removed; its own row when it is no typedef
    resolved: Ref(lw.Type),
    /// DRAFT: for an array (after `resolved`): its element type; otherwise `schema.none`
    element: Optional(Ref(lw.Type)),
    /// DRAFT: for a cluster or a function (after `resolved`): its members or parameters, in order
    members: Run(TypeMember),
    flags: Flags,
    pool: Optional(Ref(lw.TypePool)),

    pub const meta: Meta(TypeView) = .{
        .table = .type_view,
        .layer = .{ .derived = .type_views },
    };

    /// DRAFT: Bits of `TypeView.flags`.
    pub const Flags = packed struct(u32) {
        /// DRAFT: a cluster of a boolean, a 32-bit integer and a string: an error
        error_cluster: bool = false,
        _1: u31 = 0,
    };
};

/// DRAFT: One member of a cluster or one parameter of a function, in order. The members of the view of
/// `lw.Summary.connector`, when that is a function type, are the slots of the connector pane.
pub const TypeMember = extern struct {
    /// DRAFT: its type, or `schema.none` when the index the file holds names no type
    type: Optional(Ref(lw.Type)),
    /// DRAFT: for a parameter of a function: its flag word as the function's trailer holds it; 0 for a
    /// member of a cluster, and when the trailer is not read
    flags: Flags,

    pub const meta: Meta(TypeMember) = .{
        .table = .type_member,
        .layer = .{ .derived = .type_views },
    };

    /// DRAFT: Bits of a function parameter's flag word (`TypeMember.flags`).
    pub const Flags = packed struct(u32) {
        _0: u8 = 0,
        /// DRAFT: an output: the control on its slot is an indicator
        output: bool = false,
        bit9: bool = false,
        /// DRAFT: set only on outputs. The low byte of the word is then observed to name an input slot, mostly
        /// one of the same type code
        bit10: bool = false,
        recommended: bool = false,
        /// DRAFT: a required parameter. Whether a parameter with neither this nor
        /// `Flags.recommended` is optional is not established
        required: bool = false,
        _13: u2 = 0,
        /// DRAFT: set only on parameters whose type is a refnum of kind class instance (a LabVIEW class)
        bit15: bool = false,
        bit16: bool = false,
        bit17: bool = false,
        _18: u14 = 0,

        pub const role_unknown = [_]std.meta.FieldEnum(Flags){ .bit9, .bit10, .bit15, .bit16, .bit17 };
    };
};

/// DRAFT: The file at a glance; one row.
pub const Summary = extern struct {
    /// DRAFT: the file's name, as the file records it; empty for a library (LVAR)
    name: TextSpan,
    /// DRAFT: its window title; empty when it has none, and for a library
    title: TextSpan,
    /// DRAFT: the version of LabVIEW that saved the file, or `schema.none`
    version_row: Optional(Ref(lw.Version)),
    /// DRAFT: the LabVIEW libraries that own the file, outermost first. For a document nested in a VI: the
    /// VI's libraries, then the VI's name, then the text "Instance"
    libraries: Run(DerivedText),
    /// DRAFT: the root of its main block diagram, or `schema.none`
    diagram: Optional(Ref(Object)),
    /// DRAFT: the root of its main front panel, or `schema.none`
    panel: Optional(Ref(Object)),
    /// DRAFT: the code page its texts are taken to be in
    text_encoding: TextEncoding,
    /// DRAFT: why the reader takes that code page
    text_encoding_basis: TextEncodingBasis,
    /// DRAFT: the type its CONP section names. For a file whose save record's kind is not
    /// `lw.SaveRecord.Kind.control`, `lw.SaveRecord.Kind.global` or `lw.SaveRecord.Kind.polymorphic`, it is a function type: the
    /// members of its view (`Table.type_view`) are the slots of the connector pane, in order. For
    /// those three kinds it is not a function type and resolves to none: it is observed to be a
    /// cluster for `lw.SaveRecord.Kind.global` and a polymorphic VI type (code 0xf2) for
    /// `lw.SaveRecord.Kind.polymorphic`. `schema.none` when the file has no CONP section that names a type, and for
    /// a library
    connector: Optional(Ref(lw.Type)),

    pub const meta: Meta(Summary) = .{
        .table = .summary,
        .layer = .{ .derived = .summary },
    };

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
        /// DRAFT: `lw.SaveRecord.region` names a locale
        region,
        /// DRAFT: the platform of the font table is one whose texts are UTF-8
        platform,
        /// DRAFT: a font of the font table has a name that belongs to one locale
        font,
        /// DRAFT: a guess from the bytes of the texts
        detected,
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
    section: Ref(lw.Section),
    /// DRAFT: the length of its body, inflated; for a section that holds a file, the length of that file's
    /// `lw.Doc.EmitForm.inflated` emission
    inflated_len: u32,
    /// DRAFT: how many of those bytes are undecoded: the bytes of the section's rows of
    /// `Table.undecoded_range`, each counted for the reason `UndecodedRange.Why` gives. A data slot's value
    /// is framed by its entry's type and does not count. For a section that holds a file, the sum of
    /// the inner document's counts, at most `inflated_len`
    undecoded: u32,
    /// DRAFT: where its stored bytes start in the bytes `lw.Doc.parse` or `lw.Doc.parsePng` was
    /// given, after the section's length word, counting `lw.File.image_at`. For a document from
    /// `lw.Doc.inner`, the offset in its section's inflated body. 0 for a document an edit made
    stored_at: u32,
    /// DRAFT: how many stored bytes it has: its body, or for a compressed section the inflated length word
    /// and the zlib stream (see `lw.File`); 0 for a document an edit made
    stored_len: u32,

    pub const meta: Meta(Coverage) = .{
        .table = .coverage,
        .layer = .{ .derived = .coverage },
        .sorted = &.{.section},
    };
};

/// DRAFT: One text an object carries besides its label. The rows of one object are contiguous and in the order
/// the file holds them.
pub const ObjectText = extern struct {
    /// DRAFT: the object the text belongs to, after the rules that hand a text to the object it describes
    object: Ref(Object),
    kind: Kind,
    text: TextSpan,

    pub const meta: Meta(ObjectText) = .{
        .table = .object_text,
        .layer = .{ .derived = .texts },
        .sorted = &.{.object},
    };

    /// DRAFT: What a text of an object is.
    pub const Kind = enum(u32) {
        /// DRAFT: its description: the first 0x19 slot, empty slots counted, of the tip strip object (class
        /// 0xc1) under it. The file does not name the slot; this reading rests on the texts it holds
        help,
        /// DRAFT: its tip strip: the second 0x19 slot of that tip strip object. The file does not name the
        /// slot; this reading rests on the texts it holds
        tip,
        /// DRAFT: a format string for its value
        format,
        plot_name,
        /// DRAFT: the function a foreign call names
        symbol,
        method,
        item_label,
        /// DRAFT: one item of an enum or ring, in order; one row per item
        item,
        /// DRAFT: a 0x19 text inside a list of an object other than a tip strip. Such texts are observed as
        /// the names of the frames of some structures, the rows of a listbox and the entries of a graph
        /// legend; which of these a text is, is not established
        listed,
        /// DRAFT: the name of a property item (class 0x110) of a diagram: its propItemName attribute (0x231),
        /// such as App.UserName
        property_item,
    };
};

/// DRAFT: How one label is set. One row per label object.
pub const Label = extern struct {
    object: Ref(Object),
    /// DRAFT: the object it labels: the label object's parent, never `schema.none`
    owner: Ref(Object),
    flags: Flags,
    /// DRAFT: the font of its first run, or `schema.none`
    font: Optional(Ref(lw.Font)),
    runs: Run(TextRun),
    /// DRAFT: its partRole attribute (0x0df); `schema.none` when it has none, which is observed mostly on free
    /// labels, those a diagram frame or a pane holds. 16: its owner's label. 82: its caption, which
    /// comes first where an owner has both. Other values are observed, and their meaning is not
    /// established
    part_role: Optional(u32),

    pub const meta: Meta(Label) = .{
        .table = .label,
        .layer = .{ .derived = .texts },
        .sorted = &.{.object},
    };

    /// DRAFT: Bits of `Label.flags`.
    pub const Flags = packed struct(u32) {
        hidden: bool = false,
        centered: bool = false,
        inset: bool = false,
        no_backing: bool = false,
        bold: bool = false,
        _5: u27 = 0,
    };
};

/// DRAFT: One font run of a label.
pub const TextRun = extern struct {
    /// DRAFT: the character the run begins at, counted from 0
    start: u32,
    /// DRAFT: its font, or `schema.none` when the run names a font the table lacks. A run addresses fonts by its
    /// font id + 3, past the three leading slots of the font table
    font: Optional(Ref(lw.Font)),
    /// DRAFT: its textColor attribute (0x29) as 0x00RRGGBB; `schema.none` when absent. A value whose high byte
    /// is 0x01 is held as the file holds it, and its meaning is not established
    color: Optional(u32),

    pub const meta: Meta(TextRun) = .{
        .table = .text_run,
        .layer = .{ .derived = .texts },
    };
};

/// DRAFT: One run of undecoded bytes, the bytes `Table.coverage` counts, in the file `lw.Doc.emit` writes in the
/// `lw.Doc.EmitForm.inflated` form. The rows are in file order and do not overlap. The undecoded count of a
/// section that holds no file is the sum of the lengths of its rows; a section that holds a file has
/// none here, and the inner document's own `Table.undecoded_range` places its bytes.
pub const UndecodedRange = extern struct {
    /// DRAFT: where it starts in the `lw.Doc.EmitForm.inflated` emission
    at: u32,
    len: u32,
    /// DRAFT: the section whose body holds it
    section: Ref(lw.Section),
    /// DRAFT: the table of the stored row that holds the bytes
    table: Table,
    why: Why,
    row: AnyRef,

    pub const meta: Meta(UndecodedRange) = .{
        .table = .undecoded_range,
        .layer = .{ .derived = .undecoded },
        .sorted = &.{.at},
        .select = &.{
            select(UndecodedRange, .row, .table, &.{}, .selected_table_row),
        },
    };

    /// DRAFT: Why bytes are undecoded.
    pub const Why = enum(u16) {
        /// DRAFT: they are an undecoded field of the row, whose field extent (`Table.extent`) has the same at and
        /// len
        field,
        /// DRAFT: they are the value of an `lw.Record.Shape.bytes` record whose id has no row of `Table.attribute`,
        /// or one of value kind `lw.catalog.Attribute.ValueKind.unknown` or `lw.catalog.Attribute.ValueKind.number`: the reader reads nothing
        /// of them
        attribute_not_read,
        /// DRAFT: they are the value of a defaultData record (attribute 0x25a) from which no control's default
        /// value of a kind other than `lw.Constant.Kind.undecoded` was read. A value is read only when the
        /// walk of its type takes all of its bytes, the one 0x00 after an all-zero value included. A value
        /// read only in part, such as a cluster with a member the reader cannot read, is
        /// `lw.Constant.Kind.undecoded`, and all its bytes count
        default_not_read,
    };
};
