//! DRAFT: The geometry of a block diagram: the routes of its wires as LabVIEW stores them and the runs they
//! give, and what a viewer paints of a heap. Every type is laid out for C.

const Bytes = @import("slice.zig").Bytes;
const Color = @import("tree.zig").Color;
const Object = @import("tree.zig").Object;
const Point = @import("tree.zig").Point;
const Rect = @import("tree.zig").Rect;
const Slice = @import("slice.zig").Slice;

/// DRAFT: The route of a wire as LabVIEW stores it: runs that leave its first point in `start` and each turn
/// a quarter, a tree's runs forking where `turns` says. A path's last run reaches its far end, so its length is
/// not stored; a path may fork as a tree does, to runs that reach no end, and its last run then leaves the fork its
/// last `back` returns to.
pub const Route = extern struct {
    shape: Shape = .none,
    /// DRAFT: the directions the first run leaves in: one, or several where a tree forks at its first point
    start: Headings = .{},
    // TODO: a path that stores marks stores one, the count of its turns; what it names is not established.
    /// DRAFT: of a tree, the points between its runs where an end of the wire meets it: the first after as many runs
    /// as the first mark, each other one run more than its mark after the one before
    marks: Bytes = .empty,
    /// DRAFT: what the route does at the end of each run but the last
    turns: Slice(Turn) = .empty,
    /// DRAFT: the length of each run, in pixels
    lengths: Slice(u16) = .empty,

    pub const Shape = enum(u8) {
        /// DRAFT: LabVIEW stores no route for the wire
        none,
        /// DRAFT: one point and no run
        point,
        /// DRAFT: runs from the first end to the second
        path,
        /// DRAFT: runs that fork to reach three ends or more
        tree,
    };

    /// DRAFT: What a route does where a run ends. A turn goes a quarter toward the greater or the lesser coordinate
    /// of the axis the next run follows; a fork leaves in several directions, its first taken at once and the others
    /// left for `back`, a direction that goes back the way the route came becoming left.
    pub const Turn = enum(u8) {
        /// DRAFT: turn toward the right or down
        positive = 0,
        /// DRAFT: turn toward the left or up
        negative = 1,
        /// DRAFT: go on in the same direction, past a point where an end meets the route
        straight = 2,
        /// DRAFT: return to the latest fork with a direction not yet taken, and take it
        back = 3,
        /// DRAFT: fork up, down and right
        cross = 4,
        /// DRAFT: fork down and right
        down_right = 5,
        /// DRAFT: fork up and right
        up_right = 6,
        /// DRAFT: fork up and down
        up_down = 7,
    };
};

/// DRAFT: A set of the four directions a run leaves a point in.
pub const Headings = packed struct(u8) {
    up: bool = false,
    left: bool = false,
    down: bool = false,
    right: bool = false,
    // TODO: not decoded; clear in every route.
    unknown_4: u4 = 0,
};

/// DRAFT: A straight run of a wire between two points of the heap's coordinates.
pub const Segment = extern struct {
    from: Point,
    to: Point,
    /// DRAFT: the fork of the route at `from`
    from_fork: Fork = .none,
    /// DRAFT: the fork of the route at `to`
    to_fork: Fork = .none,

    /// DRAFT: How a route forks at a point: by a turn that forks, or at its first point by starting in several
    /// directions.
    pub const Fork = enum(u8) {
        none,
        cross,
        down_right,
        up_right,
        up_down,
        start,
        /// DRAFT: an end of the wire meets the route at the point, which its marks name, and the route goes on
        through,
    };
};

/// DRAFT: Where the runs of a wire meet one of its ends.
pub const End = extern struct {
    terminal: *const Object,
    /// DRAFT: the place in the wire's segments of the run that meets it: the first run, which leaves the first
    /// end, or the run whose `to` meets it
    segment: u32,
    point: Point,
    /// DRAFT: the direction the wire travels as it comes to the end; none where the run has no length
    heading: Headings,
};

/// DRAFT: One thing a viewer paints of a heap: an object, or one part of it, where it lies, in the order of the
/// list that holds it.
pub const Paint = extern struct {
    object: *const Object,
    part: Part = .whole,
    /// DRAFT: of a function icon, the row of `catalog.function_icons` it draws; of a piece, that of
    /// `catalog.grow_pieces`; of a type glyph, that of `catalog.type_glyphs`; of a terminal icon, that of
    /// `catalog.terminal_frames`; of a terminal glyph, that of `catalog.terminal_glyphs`; of a control icon, that of `catalog.control_icons`; of a node glyph, that of
    /// `catalog.glyph_nodes`; of a pattern, that of `catalog.patterns`; of a wire, that of `catalog.wire_bands` for the look it is drawn in
    icon: u16 = 0,
    flags: Flags = .{},
    /// DRAFT: where it lies: the object's area, but where the flags or the part say the row paints something else of
    /// it; of an object under a constant, the box of the control beside its label; of a wire, empty
    rect: Rect = .{},
    /// DRAFT: of a wire terminal, the wire whose color it takes; of a wire, or a fill of its margin, the wire
    wire: ?*const Object = null,
    /// DRAFT: of an arrow, the object it points at
    target: ?*const Object = null,
    /// DRAFT: of an arrow, where the object it points at lies; of a pattern, the rect from whose top left its letters
    /// repeat; of a wire, in `top` and `bottom`, the first and the last row across its route of the band it draws in
    target_rect: Rect = .{},
    /// DRAFT: of the text of the display of a numeric an array under a constant holds as its element, in its cell or a
    /// further one, the place in the constant's value, its elements in row-major order, of the element the cell shows,
    /// past the last where it shows none; of the text of the display of an index of such an array, the index it shows
    element: u32 = 0,
    /// DRAFT: the color the row paints in: of a wire, or of a wire terminal, that `catalog.type_colors` gives for
    /// the value its wire carries, of a panel terminal that of a terminal of the type of its control, and of an object under a constant that of a constant of its type, or of a terminal of the array where it is an array or the array holds it other than as its element, taken 6 tenths of the way to white in the element of an array whose cell shows no element of the constant's value; of a further cell of an array, that of its element there; of a node drawn as rows, that
    /// of its border, and of another node that `catalog.icon_fills` gives for its class; of a structure, the background of the frame it shows, which fills its interior, and of a formula
    /// or script node, the background_color behind its text; of a fill, its color, and of the text of a node drawn as rows, that of the text, and of a text in a cell of an array under a constant that shows no element of its value, black taken 6 tenths of the way to white; of a pattern, that of its letters `g`; of a strip, white; of a type glyph, that of a terminal `catalog.type_colors` gives for the type; of a terminal icon, that of its panel terminal; of a row arrow, black, or where it is `rounded` the color of its node's border; the default
    /// where the row takes no such color
    color: Color = .{},

    pub const Part = enum(u8) {
        /// DRAFT: all of the object that no other row of it paints
        whole,
        /// DRAFT: the box behind a label's text
        backing,
        /// DRAFT: a label's text, or the value of a constant, in the item list or else the numeric display of its control and also in the display of a ring that shows one, or the item of a polymorphic selector; of a node drawn as rows, the class its strip names, in
        /// the strip, or the name of the terminal of a row, across the row, in `color`; of a node that registers events,
        /// its title in its strip, and the event of each row
        text,
        /// DRAFT: the arrow from a label to the object it is attached to
        arrow,
        /// DRAFT: the strip of a selector label, without its text: its box, `rect`, filled in `color`
        strip,
        /// DRAFT: the red triangle at a terminal LabVIEW converts the value of: its base on the left side of `rect`,
        /// or as the flags say its top or bottom side, each row toward its tip a pixel shorter at both ends
        coercion_dot,
        /// DRAFT: the red cross on a broken wire, in the box `rect`, 8 pixels square: its rows from the top cover the
        /// columns 1 and 6, 0 to 2 and 5 to 7, 1, 2 and 4 to 6, 3 to 5, 2 to 4, 1 to 3, 5 and 6, 0 to 2 and 5 to 7,
        /// then 1 and 6; each pixel it leaves that touches a side of one it covers is black
        broken_cross,
        /// DRAFT: `rect` filled in `color`: of a node drawn as rows inside a border, a property, invoke, constructor,
        /// event data or expanded node or a call of a shared library, each strip, row, line, bar and handle it draws
        /// inside its border, in the order to paint them, and of a node that registers events its strip and each row and
        /// its top line; of an in-place element structure, each side of the rings it
        /// draws inward from its edges; of a polymorphic selector, each of its decorations from the last in its fg_color
        /// with its inside in its background_color, then each row of its down arrow; of a control under a constant, the ring and inside of its box, the bar of a string, the frame of
        /// the display of a ring, and of a ring or an I/O name each row of the down arrow in its arrow part;
        /// of an array a constant holds, the inside and line of each rectangle its shell wraps its elements in and the line around its cells; of a node that grows, its area inside its border, then after its pieces each side of its border; of a structure, each
        /// line and band of its border; of a selector label, each line of its strip; of a decoration LabVIEW draws with one of its own images, each ring, line and part of an arrow of its look; of a wire, before it, each run of
        /// its margin in the background beneath it
        fill,
        /// DRAFT: the arrow pointing right that a row of a property, invoke or expanded node draws at the end its
        /// terminal's wire meets, or a node `catalog.glyph_nodes` draws beside its name, in `rect`, in `color`: row k of its h rows from the top min(k + 1, h - k, w) pixels
        /// wide from its left, w the width of `rect`; where the flags say `rounded`, its middle row w pixels wide, its
        /// top and bottom rows 1 and the rows between w - 1
        row_arrow,
        /// DRAFT: a further cell in which an array under a constant shows an element, `rect`: the rows of its element
        /// control, the object, painted again moved from the element's area to `rect`, those painted in the color of
        /// the element's whole row in `color`, which is taken 6 tenths of the way to white where the cell shows no
        /// element of the constant's value
        element,
        /// DRAFT: the square in which a call of an Express VI drawn expanded draws the icon of the VI it calls,
        /// `rect`, which its express part stores
        icon,
        /// DRAFT: a node of a built-in function drawn as the picture `icon` at its size at the top left of `rect`, in
        /// place of its whole row
        function_icon,
        /// DRAFT: a piece of the picture of a node that grows, the letters of `icon` drawn from the top left of `rect`
        piece,
        /// DRAFT: the picture of the type of the terminal of a row of a node that grows, or of a panel terminal shown
        /// as the icon of its control, the letters of `icon` drawn from the top left of `rect` in `color`
        type_glyph,
        /// DRAFT: the frame of a panel terminal, the letters of `icon` of `catalog.terminal_frames` drawn from the top
        /// left of `rect`, `B` in `color`
        terminal_frame,
        /// DRAFT: the glyph of the type of a panel terminal shown as a box, the letters of `icon` of
        /// `catalog.terminal_glyphs` drawn from the top left of `rect` over its frame in `color`
        terminal_glyph,
        /// DRAFT: the picture of the control of a panel terminal shown as its icon, or of an icon constant, `icon` of
        /// `catalog.control_icons` at the top left of `rect`
        control_icon,
        /// DRAFT: the picture of the kind of a local or global variable or a VI Server Reference, the glyph of `icon`
        /// of `catalog.glyph_nodes` at the top left of `rect`
        node_glyph,
        /// DRAFT: the letters of `icon` of `catalog.patterns` repeated over `rect`, `g` in `color`
        pattern,
        /// DRAFT: the image `icon` of the VI's images, which a decoration is drawn with, over `rect`, its size
        image,
    };

    pub const Flags = packed struct(u32) {
        /// DRAFT: inside the frame a disable structure shows disabled
        disabled: bool = false,
        /// DRAFT: a tunnel painted hollow
        hollow: bool = false,
        /// DRAFT: a tunnel painted with a dot in its middle
        center_dot: bool = false,
        /// DRAFT: a terminal on a structure's border painted as the square a wire meets
        wire_terminal: bool = false,
        /// DRAFT: a terminal on a structure's border painted as the picture `catalog.terminal_pictures` composes for its
        /// term_bmps; of its whole row, a terminal whose picture the catalog does not hold
        glyph: bool = false,
        unused_5: bool = false,
        /// DRAFT: a label of a front panel, whose text the row of the whole paints
        label: bool = false,
        /// DRAFT: a disable structure that shows a disabled frame
        shows_disabled: bool = false,
        /// DRAFT: a coercion dot on the top edge of its terminal, pointing down
        from_top: bool = false,
        /// DRAFT: a coercion dot on the bottom edge of its terminal, pointing up
        from_bottom: bool = false,
        /// DRAFT: a row arrow of the shape LabVIEW 2024 and later draws
        rounded: bool = false,
        /// DRAFT: a node drawn as rows inside a border, in `color`
        rows: bool = false,
        /// DRAFT: a text row of an object an element of an array under a constant holds, copied into a further cell of
        /// the array: `rect` is moved from the element's cell to that cell
        cell: bool = false,
        unused_13: u19 = 0,
    };
};
