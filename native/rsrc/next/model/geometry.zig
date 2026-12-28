//! DRAFT: The geometry of a block diagram: the routes of its wires as LabVIEW stores them. Every type is laid
//! out for C.

const Slice = @import("slice.zig").Slice;

/// DRAFT: The route of a wire as LabVIEW stores it: runs that leave its first point in `start` and each turn
/// a quarter, a tree's runs forking where `turns` says. A path's last run reaches its far end, so its length is
/// not stored.
pub const Route = extern struct {
    shape: Shape = .none,
    /// DRAFT: the directions the first run leaves in: one, or several where a tree forks at its first point
    start: Headings = .{},
    // TODO: bytes some routes store before `start`, each less than the route's count of points; what they
    // name is not known.
    marks: Slice(u8) = .empty,
    /// DRAFT: what the route does at the end of each run but the last
    turns: Slice(Turn) = .empty,
    /// DRAFT: the length of each run, in pixels
    lengths: Slice(u16) = .empty,

    pub const Shape = enum(u8) {
        /// DRAFT: LabVIEW stores no route for the wire
        none,
        /// DRAFT: one point and no run
        point,
        /// DRAFT: a line of runs from the first end to the second
        path,
        /// DRAFT: runs that fork to reach three ends or more
        tree,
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

/// DRAFT: What a route does where a run ends. A turn goes a quarter toward the greater or the lesser coordinate
/// of the axis the next run follows; a fork leaves in several directions, its first taken at once and the others
/// left for `back`, a direction that goes back the way the route came becoming left.
pub const Turn = enum(u8) {
    /// DRAFT: turn toward the right or down
    positive = 0,
    /// DRAFT: turn toward the left or up
    negative = 1,
    // TODO: seen in routes that store marks; what it does is not known.
    unknown_2 = 2,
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
