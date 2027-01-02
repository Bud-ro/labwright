//! DRAFT: Labwright RSRC reads and writes the resource container files of LabVIEW™: VIs, controls, LLBs
//! and menus. `Doc.parse` gives the model of a file and `Doc.emit` writes the file back. Every model type
//! is laid out for C, so C and other languages read the model directly.
//!
//! Neither this library nor its authors are affiliated with NI.

const std = @import("std");

pub const assert = @import("assert.zig").assert;
pub const Bytes = @import("model/slice.zig").Bytes;
pub const catalog = @import("catalog.zig");
pub const Diagram = @import("model/document.zig").Diagram;
pub const Doc = @import("model/document.zig").Doc;
pub const geometry = @import("model/geometry.zig");
pub const info = @import("model/info.zig");
pub const links = @import("model/links.zig");
pub const Llb = @import("model/document.zig").Llb;
pub const normalized = @import("rsrc/resources.zig").normalized;
pub const Panel = @import("model/document.zig").Panel;
pub const pictures = @import("model/pictures.zig");
pub const Slice = @import("model/slice.zig").Slice;
pub const tree = @import("model/tree.zig");
pub const types = @import("model/types.zig");
pub const versions = @import("model/versions.zig");
pub const Vi = @import("model/document.zig").Vi;

test {
    std.testing.refAllDecls(@This());
}
