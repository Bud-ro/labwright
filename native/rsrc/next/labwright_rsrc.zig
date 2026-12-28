//! DRAFT: Labwright RSRC reads and writes the resource container files of LabVIEW™: VIs, controls, LLBs
//! and menus. `Doc.parse` gives the model of a file and `Doc.emit` writes the file back. Every model type
//! is laid out for C, so C and other languages read the model directly.
//!
//! Neither this library nor its authors are affiliated with NI.

const document = @import("model/document.zig");
const resources = @import("rsrc/resources.zig");
const std = @import("std");

pub const assert = @import("assert.zig").assert;
pub const Doc = document.Doc;
pub const File = document.File;
pub const Resource = document.Resource;
pub const Slice = @import("model/slice.zig").Slice;
pub const normalized = resources.normalized;

test {
    std.testing.refAllDecls(@This());
}
