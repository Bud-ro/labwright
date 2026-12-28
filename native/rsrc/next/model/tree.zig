//! DRAFT: The objects of a front panel or a block diagram. Every type is laid out for C.

const catalog = @import("../catalog.zig");
const Slice = @import("slice.zig").Slice;

/// DRAFT: A front panel or a block diagram: a tree of objects under one root.
pub const Heap = extern struct {
    root: *const Object,
};

/// DRAFT: An object of a front panel or block diagram. Its oid is unique in the document.
pub const Object = extern struct {
    class: catalog.Class,
    oid: u32,
    /// DRAFT: its fields in the order the file stores them
    rest: Slice(Field),
};

/// DRAFT: A value that has a class but, unlike an object, no oid.
pub const Record = extern struct {
    class: catalog.Class,
    // TODO: a record's field ids are numbered within its class; `catalog.FieldId` names those of objects.
    /// DRAFT: its fields in the order the file stores them
    rest: Slice(Field),
};

pub const Field = extern struct {
    id: catalog.FieldId,
    value: Value,
};

/// DRAFT: What a field or a list item holds: `kind` says which member of `as` it is.
pub const Value = extern struct {
    kind: Kind,
    as: extern union {
        number: i32,
        boolean: bool,
        // TODO: UTF-8 for the fields that hold text, once the file's code page is decoded.
        bytes: Slice(u8),
        object: *const Object,
        record: *const Record,
        list: *const List,
        /// DRAFT: null where the file names no object
        reference: ?*const Object,
        // TODO: a number whose width follows a data type the library does not decode yet: its bytes as
        // stored, big-endian.
        typed_number: Slice(u8),
    },

    pub const Kind = enum(u32) { number, boolean, bytes, object, record, list, reference, typed_number };
};

/// DRAFT: An array: its length, and the items the file stores; an item it leaves out holds its default.
pub const List = extern struct {
    len: u32,
    /// DRAFT: ascending by index
    items: Slice(Item),
};

pub const Item = extern struct {
    index: u32,
    value: Value,
};
