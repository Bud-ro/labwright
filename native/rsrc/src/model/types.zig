//! DRAFT: The types of a document, what LabVIEW calls type descriptors, and the data of those types. Every type
//! is laid out for C.

const std = @import("std");

const Bytes = @import("slice.zig").Bytes;
const catalog = @import("../catalog.zig");
const CodePage = @import("versions.zig").CodePage;
const flattened = @import("../rsrc/flattened.zig");
const Instruction = @import("pictures.zig").Instruction;
const LibraryIcon = @import("pictures.zig").LibraryIcon;
const Object = @import("tree.zig").Object;
const Path = @import("links.zig").Path;
const Slice = @import("slice.zig").Slice;
const Target = @import("links.zig").Target;
const Version = @import("versions.zig").Version;

/// DRAFT: A type: its code says what it is and which member of `as` it holds; `catalog.TypeCode.shape`
/// names the member, none for a code whose type holds nothing more or whose layout is not decoded.
pub const Type = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Type){ .error_cluster, .resolved };

    /// DRAFT: How a number of a numeric type is held.
    pub const Number = enum(u8) { none, i8, i16, i32, i64, u8, u16, u32, u64, single, double, extended, complex_single, complex_double, complex_extended };

    /// DRAFT: The family of values a type holds, as `TypeCode.family` gives it.
    pub const Family = enum(u8) { other, void, integer, float, complex, fixed_point, enumeration, boolean, string, path, picture, array, cluster, variant, refnum, function, typedef, tag };

    /// DRAFT: What a type holds beyond its code and label.
    pub const Shape = enum(u8) { none, numeric, unit, enumeration, string, poly, tag, array, cluster, function, measure, refnum, pointer, block, block_of, typedef, fixed_point, unknown };

    code: catalog.TypeCode,
    flags: Flags,
    /// DRAFT: whether the type is LabVIEW's error cluster, as `isErrorCluster` says
    error_cluster: bool = false,
    /// DRAFT: the type it comes to once the bases of typedefs are followed, which the function `resolved` gives;
    /// itself where it is no typedef
    resolved: *const Type,
    /// DRAFT: empty when the type has none
    label: Slice(u8),
    as: extern union {
        numeric: Numeric,
        unit: Unit,
        enumeration: Enumeration,
        string: String,
        poly: Poly,
        tag: Tag,
        array: Array,
        cluster: Cluster,
        function: Function,
        measure: catalog.MeasureFlavor,
        refnum: Refnum,
        pointer: *const Type,
        block: Block,
        block_of: BlockOf,
        typedef: Typedef,
        fixed_point: FixedPoint,
    },
    // TODO: the bytes between what is decoded of the type and its label; empty for a code whose layout is
    // decoded whole.
    unknown: Bytes,

    // TODO: what the bits named bit_N mean is not known.
    pub const Flags = packed struct(u8) {
        bit_0: bool = false,
        bit_1: bool = false,
        bit_2: bool = false,
        bit_3: bool = false,
        bit_4: bool = false,
        bit_5: bool = false,
        /// DRAFT: the bit that says the type has a label, which `emit` computes
        _6: u1 = 0,
        bit_7: bool = false,
    };

    pub const Numeric = extern struct {
        // TODO: what the byte means is not known; 0 or 1.
        property: u8,
    };

    pub const Unit = extern struct {
        units: Slice(Term),
        // TODO: what the byte means is not known.
        property: u8,

        // TODO: what the two halves mean is not known.
        pub const Term = extern struct { unknown_0: u16, unknown_2: u16 };
    };

    pub const Enumeration = extern struct {
        items: Slice(Slice(u8)),
        // TODO: what the byte means is not known.
        property: u8,
    };

    pub const String = extern struct {
        /// DRAFT: -1 when the length is not fixed
        size: i32,
    };

    pub const Poly = extern struct {
        // TODO: what the word means is not known.
        id: u32,
    };

    pub const Tag = extern struct {
        // TODO: what the word means is not known.
        unknown_0: u32,
        kind: u16,
    };

    pub const Array = extern struct {
        /// DRAFT: the size of each dimension, -1 where it is not fixed
        dimensions: Slice(i32),
        element: *const Type,
    };

    pub const Cluster = extern struct {
        members: Slice(*const Type),
    };

    /// DRAFT: A connector pane: its parameters, and the pattern of its terminals.
    pub const Function = extern struct {
        parameters: Slice(Parameter),
        // TODO: what the half-word means is not known.
        flags: u16,
        connector: Connector,
        // TODO: what the bytes mean is not known.
        unknown_list: Bytes,

        pub const Parameter = extern struct {
            type: *const Type,
            /// DRAFT: LabVIEW before 10.0 stores the low 16 bits only
            flags: Parameter.Flags,

            // TODO: what `low`, the bits named bit_N and `high` mean is not known; where bit_10 is set, `low` is
            // observed to name an input's slot.
            pub const Flags = packed struct(u32) {
                low: u8 = 0,
                /// DRAFT: the control on its slot is an indicator
                output: bool = false,
                bit_9: bool = false,
                bit_10: bool = false,
                recommended: bool = false,
                required: bool = false,
                bit_13: bool = false,
                bit_14: bool = false,
                bit_15: bool = false,
                high: u16 = 0,
            };
        };

        /// DRAFT: The connector pattern 4800 + `pattern`, turned clockwise by `turn` quarter turns.
        pub const Connector = packed struct(u16) { turn: u3, pattern: u13 };
    };

    pub const Refnum = extern struct {
        kind: catalog.RefnumKind,
        /// DRAFT: the types of its clients, for a kind that lists them
        clients: Slice(*const Type),
        /// DRAFT: by kind: a control, a class instance, an event registration, a .NET refnum, an automation
        /// refnum or a tag refnum holds the member of its name; every other kind none
        as: extern union {
            control: Control,
            class: Class,
            event_registration: EventRegistration,
            dot_net: DotNet,
            auto_ref: AutoRef,
            tag: Tagged,
        },

        pub const Control = extern struct {
            /// DRAFT: LabVIEW's number for the VI Server class of what the refnum refers to, which
            /// `catalog.vi_server_classes` names
            vi_server_class: u16,
            // TODO: what the half-word means is not known.
            item: u16,
            // TODO: four characters that name the item, held when `item` is not 0.
            item_code: u32,
            /// DRAFT: the parts of the item's name, held when `item` is not 0
            parts: Slice(Slice(u8)),
        };

        pub const Class = extern struct {
            /// DRAFT: the parts of the qualified name of the LabVIEW class
            name: Slice(Slice(u8)),
        };

        pub const EventRegistration = extern struct {
            // TODO: what the half-word means is not known.
            unknown_lead: u16,
            /// DRAFT: the events registered, one for each terminal of the registering node through which events
            /// are registered, in the order of those terminals
            events: Slice(Event),

            /// DRAFT: An event registered: its code, which `catalog.event_names` names where it lists it, and the
            /// place in the VI's list of types of the type of the terminal it is registered through.
            pub const Event = extern struct {
                // TODO: what the half-word means is not known.
                unknown_0: u16,
                code: u32,
                source: u16,
            };
        };

        pub const DotNet = extern struct {
            // TODO: what the word means is not known.
            unknown_lead: u32,
            type_name: Slice(u8),
        };

        pub const AutoRef = extern struct {
            // TODO: what the byte means is not known.
            unknown_lead: u8,
            // TODO: what the words mean is not known.
            entries: Slice([5]u32),
            // TODO: what the words mean is not known.
            unknown_tail: [2]u32,
        };

        /// DRAFT: A VISA, IVI or user-defined tag refnum.
        pub const Tagged = extern struct {
            name: Slice(u8),
            // TODO: what the half-words mean is not known.
            values: Slice(u16),
            // TODO: a second name whose role is not known; a VISA refnum holds none.
            library: Slice(u8),
            /// DRAFT: the version the document's settings follow
            version: Version,
        };
    };

    pub const Block = extern struct {
        /// DRAFT: the size of its value in bytes
        size: u32,
    };

    pub const BlockOf = extern struct {
        /// DRAFT: the size in bytes of an aligned block's value, the number of elements of a repeated block
        count: u32,
        of: *const Type,
    };

    /// DRAFT: A type definition: the name of the control it comes from and the type it defines.
    pub const Typedef = extern struct {
        // TODO: what the word means is not known.
        flags: u32,
        name: Slice(Slice(u8)),
        base: *const Type,
        // TODO: how many bytes more than it holds the length of the base counts: 4 in most typedefs; what the other
        // values some files of LabVIEW 8.6 to 2011 hold mean is not known.
        base_length_excess: u16,
    };

    /// DRAFT: A fixed-point type: its word length and integer word length, its sign, and its range and step.
    pub const FixedPoint = extern struct {
        flags: FixedPoint.Flags,
        // TODO: bit 0x40 is set for a signed type; what the other bits mean is not known.
        encoding: u8,
        word_length: u16,
        integer_word_length: i32,
        minimum: FixedPoint.Value,
        maximum: FixedPoint.Value,
        delta: FixedPoint.Value,

        // TODO: what the bits named bit_N mean is not known; pylabview reads bit_3 as a value of the type carrying a
        // byte of overflow status, which no value in the corpus shows.
        pub const Flags = packed struct(u8) {
            bit_0: bool = false,
            bit_1: bool = false,
            bit_2: bool = false,
            bit_3: bool = false,
            bit_4: bool = false,
            bit_5: bool = false,
            bit_6: bool = false,
            bit_7: bool = false,
        };

        /// DRAFT: The value `mantissa` times 2 to the power of `integer_word_length` less `word_length`.
        pub const Value = extern struct {
            // TODO: 0 or 1, 1 for a negative value; what else it means is not known.
            lead: u16,
            word_length: u16,
            integer_word_length: i32,
            mantissa: i64,
        };
    };
};

/// DRAFT: A value of a LabVIEW type: `kind` says which member of `as` holds it.
pub const Data = extern struct {
    kind: Kind,
    as: extern union {
        // TODO: the bytes of a value of the object's type that is not read yet: of a variant, a refnum
        // or a measure of a kind whose flattened form is not decoded or a type that holds one, or of an object whose
        // type is not known; in a data space, also of a block or a pointer.
        typed: Bytes,
        boolean: bool,
        /// DRAFT: a value of an integer or enumeration type
        integer: i64,
        /// DRAFT: a value of a single-precision type
        single: f32,
        /// DRAFT: a value of a double-precision type
        double: f64,
        /// DRAFT: a value of an extended-precision type, as LabVIEW flattens it: the bits of an IEEE 754 binary128
        /// number, most significant byte first
        extended: [16]u8,
        /// DRAFT: a value of a complex single-precision type: its real part, then its imaginary part
        complex_single: [2]f32,
        /// DRAFT: a value of a complex double-precision type: its real part, then its imaginary part
        complex_double: [2]f64,
        text: Slice(u8),
        /// DRAFT: a string a variant holds that holds a control character but tab, line feed and carriage return
        bytes: Bytes,
        timestamp: Timestamp,
        path: *const Path,
        /// DRAFT: a value of a refnum type: the word that names the object it refers to while the VI runs
        refnum: u32,
        /// DRAFT: a value of an array type; also of a set, its elements, and of a map, its entries, each a cluster
        /// of its key and value
        array: *const Elements,
        /// DRAFT: a value of a cluster type: the value of each member, in order
        cluster: Slice(Data),
        variant: *const Variant,
        class_instance: *const ClassInstance,
        flattened_tag: *const FlattenedTag,
        // TODO: how the word holds the value of a fixed-point type is not established.
        fixed_point: u64,
        /// DRAFT: of an entry of a data space, the object that holds its value
        object: *const Object,
        /// DRAFT: a value of a picture type: its drawing instructions, in order
        picture: Slice(Instruction),
    },

    pub const Kind = enum(u32) { typed, boolean, integer, single, double, extended, complex_single, complex_double, text, bytes, timestamp, path, refnum, array, cluster, variant, class_instance, flattened_tag, fixed_point, object, picture };

    /// DRAFT: A value of no bytes, of a field that holds a value of its object's type.
    pub const empty: Data = .{ .kind = .typed, .as = .{ .typed = .empty } };

    /// DRAFT: A value of an array type: the size of each dimension and the elements, the last dimension varying
    /// fastest.
    pub const Elements = extern struct {
        dimensions: Slice(u32),
        /// DRAFT: of an array of numbers or booleans, the elements end to end as LabVIEW holds them in memory: each in
        /// the bytes of its width, a complex number its real part first, in the byte order of the machine; else empty
        numbers: Bytes,
        /// DRAFT: of an array of any other type, a set or a map, the elements; else empty
        elements: Slice(Data),
    };
};

/// DRAFT: A value of a variant type, which carries its own type: the version of LabVIEW that flattened it, the
/// types it holds, the one of them its value is of, and its named attributes.
pub const Variant = extern struct {
    version: Version,
    types: Slice(Type),
    /// DRAFT: null when the variant holds no value
    type: ?*const Type,
    value: Data,
    attributes: Slice(Attribute),

    pub const Attribute = extern struct {
        name: Slice(u8),
        value: Variant,
    };
};

/// DRAFT: A value LabVIEW flattens outside an RSRC file, as the properties of a project file hold one, which
/// `parse` fills and `emit` writes from: `kind` names the member of `as` it holds.
pub const Flattened = extern struct {
    kind: Kind,
    /// DRAFT: the code page of its texts
    code_page: CodePage,
    as: extern union {
        variant: Variant,
        type_pool: TypePool,
        target: Target,
        library_icon: LibraryIcon,
    },

    pub const Kind = enum(u32) {
        /// DRAFT: a flattened variant; a value that does not read whole, of a variant that has no attributes, is the
        /// bytes of a value not read yet
        variant,
        /// DRAFT: types as the type list resource (VCTP) holds them
        type_pool,
        /// DRAFT: a qualified name and a path, a zero byte between them where the name ends at an odd length, as a
        /// class names its parent class
        target,
        /// DRAFT: a library's icon: the word length of its images inflated, then their zlib stream, which `emit`
        /// deflates anew rather than to the stream it was read from
        library_icon,
    };

    /// DRAFT: Types as the type list resource holds them.
    pub const TypePool = extern struct {
        types: Slice(Type),
        top: Slice(*const Type),
    };

    /// DRAFT: Why `parse` fails: `error.NotFlattened` for bytes that hold no value of the kind asked for, or one the
    /// library does not read whole and write back to the same bytes, a library's icon to the same inflated images.
    pub const ParseError = error{ NotFlattened, OutOfMemory };

    /// DRAFT: Why `emit` fails: `error.TooLarge` when a count passes what its layout holds, `error.NotInCodePage`
    /// when a text holds a character the code page has no code for.
    pub const EmitError = error{ OutOfMemory, TooLarge, NotInCodePage };

    /// DRAFT: Parses `bytes` as a value of `kind`, a type pool in the layout of `version`, or of the newest where it
    /// is null. Everything it reaches is allocated in `arena`, which the caller frees whole, and nothing refers to
    /// `bytes`; working memory is allocated with `gpa` and freed before it returns.
    pub fn parse(gpa: std.mem.Allocator, arena: std.mem.Allocator, bytes: []const u8, kind: Kind, version: ?Version) ParseError!Flattened {
        return flattened.parse(gpa, arena, bytes, kind, version);
    }

    /// DRAFT: The bytes of the value, a type pool in the layout of `version`, or of the newest where it is null,
    /// allocated with `gpa`, which the caller frees.
    pub fn emit(f: *const Flattened, gpa: std.mem.Allocator, version: ?Version) EmitError![]u8 {
        return flattened.emit(gpa, f, version);
    }
};

/// DRAFT: A value of a class refnum, a LabVIEW object: the qualified name of its class, empty for LabVIEW
/// Object, and its levels, each a version and private data.
pub const ClassInstance = extern struct {
    class: Slice(Slice(u8)),
    // TODO: which class of the hierarchy each level stands for is not established.
    levels: Slice(Level),

    pub const Level = extern struct {
        version: LibraryVersion,
        // TODO: the private data of the class at the level, flattened; its type is held by the class, not by the
        // document, and is not decoded. Empty, and not stored, where every level's version is 0.0.0.0.
        data: Bytes,
    };

    /// DRAFT: The version of a LabVIEW class or library.
    pub const LibraryVersion = extern struct { major: u16, minor: u16, fix: u16, build: u16 };
};

/// DRAFT: A value of a flattened user-defined tag refnum: the name of what it refers to, then texts and a word.
pub const FlattenedTag = extern struct {
    name: Slice(u8),
    // TODO: what the texts and the word mean is not known.
    unknown_text_0: Slice(u8),
    unknown_text_1: Slice(u8),
    unknown_word: u32,
    unknown_tail: Slice(u8),
};

/// DRAFT: A time as LabVIEW counts it: whole seconds since the start of 1904 in Universal Time, and the fraction
/// of a second in units of 2^-64 s.
pub const Timestamp = extern struct {
    seconds: i64,
    fraction: u64,
};

/// DRAFT: A data space: the run of the top types it holds values of, and how it holds each.
pub const DataSpace = extern struct {
    /// DRAFT: the id that ties it to the resources about it: the DFDS of id 0 holds the values of the map of
    /// id 0
    id: i32,
    /// DRAFT: a run of the document's top types; in a file before LabVIEW 8.6, entries of `own_types`
    types: Slice(*const Type),
    /// DRAFT: one for each of `types`
    flags: Slice(Flags),
    /// DRAFT: the values its data space resource (DFDS) holds, one for each of `types`: of an entry whose flags
    /// hold a whole value, a value of its type; of a cluster whose flags hold some of its members, a cluster whose
    /// other members hold no bytes; else a value of no bytes. A value an object holds, the const_value of a constant
    /// or before LabVIEW 10.0 the default of a DCO, is that object. Empty where that resource is not decoded.
    values: Slice(Data) = .empty,
    /// DRAFT: of a file before LabVIEW 8.6, the types its type map holds of its own; else empty
    own_types: Slice(Type) = .empty,

    // TODO: what the bits named bit_N mean is not known; an entry of bit_3, bit_10 or bit_11 holds no value, and
    // what bit_5, bit_6 and bit_9 are read as is not established.
    pub const Flags = packed struct(u32) {
        /// DRAFT: the entry's whole value is held
        whole_value: bool = false,
        bit_1: bool = false,
        /// DRAFT: of a cluster, one member is held: member 2 before LabVIEW 10.0, member 1 from 10.0
        panel_operation: bool = false,
        bit_3: bool = false,
        /// DRAFT: of a cluster, members 1 to 3 are held
        chart_history: bool = false,
        bit_5: bool = false,
        bit_6: bool = false,
        bit_7: bool = false,
        bit_8: bool = false,
        bit_9: bool = false,
        bit_10: bool = false,
        bit_11: bool = false,
        bit_12: bool = false,
        /// DRAFT: the entry's whole value is held, unless it has bit_3, bit_10 or bit_11
        has_save_data: bool = false,
        bit_14: bool = false,
        bit_15: bool = false,
        high: u15 = 0,
        /// DRAFT: the bit a packed word cannot hold
        _31: u1 = 0,
    };
};

/// DRAFT: The type `t` comes to once the bases of typedefs are followed.
pub fn resolved(t: *const Type) *const Type {
    var at = t;
    while (at.code.shape() == .typedef) at = at.as.typedef.base;
    return at;
}

/// DRAFT: The kind of value by which LabVIEW colors a wire that carries `t`: see `catalog.Ink`.
pub fn inkOf(t: *const Type) catalog.Ink {
    var r = resolved(t);
    while (r.code.shape() == .array) r = resolved(r.as.array.element);
    if (isErrorCluster(r)) return .error_cluster;
    if (r.code == .measure_data) return switch (r.as.measure) {
        .float64_waveform => .waveform,
        .time_stamp => .time_stamp,
        .digital_data, .digital_waveform => .digital,
        .dynamic_data => .dynamic_data,
        else => .none,
    };
    if (r.code == .refnum) switch (r.as.refnum.kind) {
        .visa, .ivi, .user_defined_tag, .user_defined_tag_flattened => return .tag,
        else => {},
    };
    if (r.code.family() != .cluster) return inkOfFamily(r.code.family());
    return for (r.as.cluster.members.items()) |m| {
        switch (resolved(m).code.family()) {
            .float, .complex, .integer, .enumeration, .fixed_point => {},
            else => break .cluster,
        }
    } else .numeric_cluster;
}

/// DRAFT: The kind of value by which LabVIEW colors a wire of a type of family `f` that is no cluster.
pub fn inkOfFamily(f: Type.Family) catalog.Ink {
    return switch (f) {
        .float, .complex => .float,
        .integer, .enumeration => .integer,
        .boolean => .boolean,
        .string => .string,
        .path => .path,
        .refnum => .refnum,
        .variant => .variant,
        .tag => .tag,
        .fixed_point => .fixed_point,
        .picture => .picture,
        .other, .void, .array, .cluster, .function, .typedef => .none,
    };
}

/// DRAFT: Whether `t` is LabVIEW's error cluster: a cluster of a boolean, a 32-bit integer and a string, in that
/// order, each after its typedefs.
pub fn isErrorCluster(t: *const Type) bool {
    const c = resolved(t);
    if (c.code != .cluster) return false;
    const m = c.as.cluster.members.items();
    return m.len == 3 and resolved(m[0]).code == .boolean and resolved(m[1]).code == .i32 and resolved(m[2]).code == .string;
}

test isErrorCluster {
    const status: Type = .{ .code = .boolean, .flags = .{}, .label = .empty, .unknown = .empty, .resolved = undefined, .as = undefined };
    const code: Type = .{ .code = .i32, .flags = .{}, .label = .empty, .unknown = .empty, .resolved = undefined, .as = undefined };
    const source: Type = .{ .code = .string, .flags = .{}, .label = .empty, .unknown = .empty, .resolved = undefined, .as = .{ .string = .{ .size = -1 } } };
    const members = [_]*const Type{ &status, &code, &source };
    const cluster: Type = .{ .code = .cluster, .flags = .{}, .label = .empty, .unknown = .empty, .resolved = undefined, .as = .{ .cluster = .{ .members = .of(&members) } } };
    const named: Type = .{ .code = .typedef, .flags = .{}, .label = .empty, .unknown = .empty, .resolved = undefined, .as = .{ .typedef = .{ .flags = 0, .name = .empty, .base = &cluster, .base_length_excess = 4 } } };

    try std.testing.expect(isErrorCluster(&named));
    try std.testing.expect(!isErrorCluster(&code));
    try std.testing.expectEqual(&cluster, resolved(&named));
}
