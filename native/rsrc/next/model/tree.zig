//! DRAFT: The objects of a front panel or a block diagram. Every type is laid out for C.

const catalog = @import("../catalog.zig");
const Slice = @import("slice.zig").Slice;
const Type = @import("types.zig").Type;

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

/// DRAFT: What a field or a list item holds: `kind` says which member of `as` it is. The catalog declares
/// what each field holds; a value the declaration does not fit is a number or bytes.
pub const Value = extern struct {
    kind: Kind,
    as: extern union {
        number: i32,
        boolean: bool,
        bytes: Slice(u8),
        text: Slice(u8),
        texts: Slice(Slice(u8)),
        rect: Rect,
        point: Point,
        // TODO: what a high byte of 1 means is not known.
        /// DRAFT: 0x00RRGGBB, or the same with a high byte of 1
        color: u32,
        object: *const Object,
        record: *const Record,
        list: *const List,
        /// DRAFT: null where the file names no object
        reference: ?*const Object,
        // TODO: the bytes of a value of the object's type that is not read yet: a cluster, an array, a refnum, a
        // path and others whose flattened form is not decoded, or a value of an object whose type is not known.
        typed: Slice(u8),
        /// DRAFT: the entry of the document's top types that names the type
        type: *const *const Type,
        /// DRAFT: a value of an integer or enumeration type
        integer: i64,
        /// DRAFT: a value of a single-precision type
        single: f32,
        /// DRAFT: a value of a double-precision type
        double: f64,
    },

    pub const Kind = enum(u32) { number, boolean, bytes, text, texts, rect, point, color, object, record, list, reference, typed, type, integer, single, double };
};

pub const Rect = extern struct { top: i16, left: i16, bottom: i16, right: i16 };

/// DRAFT: A point, vertical first as LabVIEW orders it.
pub const Point = extern struct { v: i16, h: i16 };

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
