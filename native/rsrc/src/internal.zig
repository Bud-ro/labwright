//! DRAFT: The root that the library's own tests, corpus laws and generators import: the public root as `lw`,
//! the C interface as `c`, and the implementation files by folder, which they reach into.

pub const c = @import("c.zig");
pub const declarations = @import("declarations.zig");
pub const erased = @import("erased.zig");
pub const keys = @import("keys.zig");
pub const lw = @import("labwright_rsrc.zig");
pub const rules = @import("rules.zig");
pub const storage = @import("storage.zig");
/// DRAFT: The file envelope: the RSRC image, the PNG that may carry it, its compressed sections, and writing it back.
pub const container = struct {
    pub const emit = @import("container/emit.zig");
    pub const extents = @import("container/extents.zig");
    pub const parse = @import("container/parse.zig");
    pub const png = @import("container/png.zig");
    pub const zlib = @import("container/zlib.zig");
};
/// DRAFT: The bodies of sections: how each is read into stored rows and written back.
pub const section = struct {
    pub const adopt = @import("section/adopt.zig");
    pub const bytes = @import("section/bytes.zig");
    pub const data_space = @import("section/data_space.zig");
    pub const declared = @import("section/declared.zig");
    pub const heap = @import("section/heap.zig");
    pub const icon_edit = @import("section/icon_edit.zig");
    pub const links = @import("section/links.zig");
    pub const maps = @import("section/maps.zig");
    pub const types = @import("section/types.zig");
    pub const variant = @import("section/variant.zig");
};
/// DRAFT: The catalog tables, which hold what is known of the format with no document, and their pool.
pub const catalog = struct {
    pub const classes = @import("catalog/classes.zig");
    pub const codes = @import("catalog/codes.zig");
    pub const pool = @import("catalog/pool.zig");
    pub const primitives = @import("catalog/primitives.zig");
};
/// DRAFT: The encodings of a file's texts and their decoding into UTF-8.
pub const text = struct {
    pub const code_pages = @import("text/code_pages.zig");
    pub const encoding = @import("text/encoding.zig");
    pub const utf8 = @import("text/utf8.zig");
};
/// DRAFT: The derived tables, built from the stored tables before a parse or an edit gives a document.
pub const derive = struct {
    pub const attach = @import("derive/attach.zig");
    pub const build_order = @import("derive/build_order.zig");
    pub const constants = @import("derive/constants.zig");
    pub const controls = @import("derive/controls.zig");
    pub const coverage = @import("derive/coverage.zig");
    pub const diagram = @import("derive/diagram.zig");
    pub const draw = @import("derive/draw.zig");
    pub const HeapWalk = @import("derive/HeapWalk.zig");
    pub const nodes = @import("derive/nodes.zig");
    pub const ObjectGraph = @import("derive/ObjectGraph.zig");
    pub const objects = @import("derive/objects.zig");
    pub const paths = @import("derive/paths.zig");
    pub const structures = @import("derive/structures.zig");
    pub const summary = @import("derive/summary.zig");
    pub const texts = @import("derive/texts.zig");
    pub const type_view = @import("derive/type_view.zig");
    pub const utf8_text = @import("derive/utf8_text.zig");
    pub const wires = @import("derive/wires.zig");
    /// DRAFT: The wires of a diagram: their ends, routes, data and nets.
    pub const wire = struct {
        pub const carrier = @import("derive/wire/carrier.zig");
        pub const meet = @import("derive/wire/meet.zig");
        pub const nets = @import("derive/wire/nets.zig");
        pub const place = @import("derive/wire/place.zig");
        pub const route = @import("derive/wire/route.zig");
    };
};
