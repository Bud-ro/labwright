const std = @import("std");
pub const rows = @import("rows.zig");
pub const rules = @import("rules.zig");
pub const doc = @import("doc.zig");
pub const heap = @import("heap.zig");
pub const envelope = @import("envelope.zig");
pub const png = @import("png.zig");
pub const parse = @import("parse.zig");
pub const emit = @import("emit.zig");
pub const edit = @import("edit.zig");
pub const abi = @import("abi.zig");
pub const encoding = @import("encoding.zig");
pub const utf8 = @import("utf8.zig");
pub const api = @import("lib.zig");

comptime {
    _ = abi;
}

test {
    _ = @import("tests.zig");
    _ = @import("tests_diagram.zig");
    _ = @import("encoding.zig");
    _ = @import("utf8.zig");
}
