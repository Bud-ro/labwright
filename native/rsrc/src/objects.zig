//! DRAFT: The objects of both heaps and what the reader derives of each: controls, labels, texts, drawing.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Ref = lw.fields.Ref;
const Optional = lw.fields.Optional;
const Run = lw.fields.Run;
const Meta = schema.Meta;
const select = schema.select;
const TextSpan = lw.fields.Span.Text;
const Bool = lw.fields.Bool;
const Reserved = lw.fields.Reserved;
const Rect = lw.fields.Rect;
const Colors = lw.fields.Colors;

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
    record: Ref(.record),
    /// DRAFT: its parent, or `schema.none` at the root
    parent: Optional(Ref(.object)),
    /// DRAFT: one past its last descendant
    end: u32,
    /// DRAFT: its class code, which with `heap` is the key of its row of `lw.Table.class`
    class_code: lw.catalog.Class.Code,
    heap: lw.heaps.Heap.Kind,
    /// DRAFT: the role of its class, after the rules that give a role to a class of unknown role
    role: lw.catalog.Class.Role,
    /// DRAFT: its objFlags attribute, 0 when it has none
    flags: Flags,
    /// DRAFT: in the coordinates of its diagram or panel. These are the bounds the file records for the
    /// object, added to those of its bounded ancestors. A label's bounds are added to its owner's,
    /// and a flat sequence frame holder's to the sequence's. On a panel:
    /// 1. The outermost panes lie at 0, 0, and the position they record is not applied, so panel
    /// coordinates are those of the window's content. An outermost pane's parent is the panel root
    /// frame (class 0x4c), the child of `lw.container.Summary.panel` that holds them.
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
    type: Optional(Ref(.type)),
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

    /// DRAFT: Bits of `Object.flags` and `lw.diagram.Terminal.part_flags` whose meaning is known. A bit means what its name
    /// says only on the kind of object its comment names.
    pub const Flags = packed struct(u32) {
        /// DRAFT: a control that shows a value and takes none. On the part that draws a terminal
        /// (`lw.diagram.Terminal.part_flags`), it is observed set where the terminal gives its wire's value, as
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
    owner: Ref(.object),
    /// DRAFT: the record that refers
    record: Ref(.record),
    target_oid: u32,
    /// DRAFT: the object with that oid, or `schema.none` when no object has it
    target: Optional(Ref(.object)),
    /// DRAFT: the record's id, as `lw.heaps.Record.id`; `lw.Table.attribute` documents it
    record_id: u32,

    pub const meta: Meta(Reference) = .{
        .table = .reference,
        .layer = .{ .derived = .objects },
    };
};

/// DRAFT: One control or indicator of a panel; one row per data container. The members of a cluster and the
/// elements of an array have no row: read their `Object.type` and `Object.carries`, the `Label` rows
/// they own and their rows of `lw.Table.object_text`. A control file (LVCC) has at most one control. Where its
/// save record has `lw.sections.SaveRecord.StatusFlags.typedef`, its connector (`lw.container.Summary.connector`) is observed to be a
/// typedef whose base is a type row apart from the control's type, of the same code and shape. Where the
/// save record has neither `lw.sections.SaveRecord.StatusFlags.typedef` nor `lw.sections.SaveRecord.StatusFlags.strict_typedef`, the connector
/// is observed to be the control's own type row.
pub const Control = extern struct {
    /// DRAFT: its data container
    object: Ref(.object),
    /// DRAFT: the object that draws it, or `schema.none`. Its description and tip strip
    /// (`Text.Kind.help`, `Text.Kind.tip`) are rows of this object, never of
    /// `object`
    display: Optional(Ref(.object)),
    type: Optional(Ref(.type)),
    /// DRAFT: its slot on the connector pane, counted from 0: the index of a member of the view of
    /// `lw.container.Summary.connector`, taken from the control's conNum attribute (0x044). 0 when it has no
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
    items: Run(.derived_text),
    /// DRAFT: the node that stands for it on the diagram, or `schema.none`
    terminal_node: Optional(Ref(.node)),
    /// DRAFT: its minimum, when flags has `Flags.has_minimum`
    minimum: f64,
    /// DRAFT: its maximum, when flags has `Flags.has_maximum`
    maximum: f64,
    /// DRAFT: its label: the label of `display` whose partRole attribute is 16, else that of a child of
    /// `object`; `schema.none` when it has none. The text is the label object's `Object.label`
    label_row: Optional(Ref(.label)),
    /// DRAFT: its default value, a row of `lw.Table.constant` whose object is `object`, read by `type`; `schema.none`
    /// when the file stores none, and the value is then the default value of its type. It comes
    /// from the defaultData attribute (0x25a) of `object`; in a file saved before LabVIEW 10.0
    /// without one, from the data slot that its tdOffset attribute (0x127) names (see
    /// `lw.types.DataSlot`). An array within it has no element rows: its elements are in its raw
    default_value: Optional(Ref(.constant)),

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

/// DRAFT: How one label is set. One row per label object.
pub const Label = extern struct {
    object: Ref(.object),
    /// DRAFT: the object it labels: the label object's parent, never `schema.none`
    owner: Ref(.object),
    flags: Flags,
    /// DRAFT: the font of its first run, or `schema.none`
    font: Optional(Ref(.font)),
    runs: Run(.text_run),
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
    font: Optional(Ref(.font)),
    /// DRAFT: its textColor attribute (0x29) as 0x00RRGGBB; `schema.none` when absent. A value whose high byte
    /// is 0x01 is held as the file holds it, and its meaning is not established
    color: Optional(u32),

    pub const meta: Meta(TextRun) = .{
        .table = .text_run,
        .layer = .{ .derived = .texts },
    };
};

/// DRAFT: One text an object carries besides its label. The rows of one object are contiguous and in the order
/// the file holds them.
pub const Text = extern struct {
    /// DRAFT: the object the text belongs to, after the rules that hand a text to the object it describes
    object: Ref(.object),
    kind: Kind,
    text: TextSpan,

    pub const meta: Meta(Text) = .{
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
    object: Ref(.object),
    flags: Flags,
    part: Part,
    /// DRAFT: what is drawn. The object's bounds, except where the flags say the row draws something else
    /// of the object. For an object under a constant whose shown label lies inside its bounds: the
    /// box or parts beside that label
    rect: Rect(i32),
    /// DRAFT: for a wire-terminal square: the wire whose color it takes; for a wire's signal object: that
    /// wire; otherwise `schema.none`
    wire: Optional(Ref(.wire)),
    /// DRAFT: for a glyph: the code of the picture drawn, as `lw.diagram.Terminal.glyph`; otherwise `schema.none`
    glyph: Optional(u32),
    /// DRAFT: for an arrow: the object it points at; otherwise `schema.none`
    target: Optional(Ref(.object)),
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
        /// from it inside the shell. `lw.diagram.Constant.first_shown` gives the element the display starts at;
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
