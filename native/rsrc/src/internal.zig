//! DRAFT: The root the corpus laws, the unit tests and the tools build from: the library as `lw`, its C
//! interface, the deep equality of its model, and the files that know the format, which the laws reach into.

pub const c = @import("c.zig");
pub const eql = @import("model/eql.zig").eql;
pub const lw = @import("labwright_rsrc.zig");
pub const rsrc = struct {
    pub const compresses = @import("rsrc/resources.zig").compresses;
    pub const container = @import("rsrc/container.zig");
    pub const declared = @import("rsrc/declared.zig");
    pub const diagram = @import("rsrc/diagram.zig");
    pub const geometry = @import("rsrc/geometry.zig");
    pub const heap = @import("rsrc/heap.zig");
    pub const paint = @import("rsrc/paint.zig");
    pub const png = @import("rsrc/png.zig");
    pub const route = @import("rsrc/route.zig");
    pub const snippet = @import("rsrc/snippet.zig");
    pub const text = @import("rsrc/text.zig");
    pub const zlib = @import("rsrc/zlib.zig");
};

test {
    _ = @import("assert.zig");
    _ = @import("c.zig");
    _ = @import("catalog.zig");
    _ = @import("model/document.zig");
    _ = @import("model/eql.zig");
    _ = @import("model/slice.zig");
    _ = @import("model/types.zig");
    _ = @import("rsrc/codec.zig");
    _ = @import("rsrc/container.zig");
    _ = @import("rsrc/icons.zig");
    _ = @import("rsrc/layouts.zig");
    _ = @import("rsrc/links.zig");
    _ = @import("model/pictures.zig");
    _ = @import("model/links.zig");
    _ = @import("rsrc/heap.zig");
    _ = @import("rsrc/maps.zig");
    _ = @import("rsrc/png.zig");
    _ = @import("rsrc/resources.zig");
    _ = @import("rsrc/route.zig");
    _ = @import("rsrc/text.zig");
    _ = @import("rsrc/types.zig");
    _ = @import("rsrc/declared.zig");
    _ = @import("rsrc/diagram.zig");
    _ = @import("rsrc/fixed.zig");
    _ = @import("rsrc/flat.zig");
    _ = @import("rsrc/flattened.zig");
    _ = @import("rsrc/geometry.zig");
    _ = @import("rsrc/paint.zig");
    _ = @import("model/versions.zig");
    _ = @import("rsrc/zlib.zig");
    _ = lw;
}
