//! DRAFT: What a document links to: the VIs it calls, the type definitions and classes it uses, the
//! libraries that own it and others. Every type is laid out for C.

const Bytes = @import("slice.zig").Bytes;
const info = @import("info.zig");
const Object = @import("tree.zig").Object;
const Slice = @import("slice.zig").Slice;
const Type = @import("types.zig").Type;

/// DRAFT: Whether `T` is the struct of the members of a more general kind of link, which a struct of a kind leads
/// with.
pub fn isBase(T: type) bool {
    return T == Typed or T == Use or T == ViUse or T == DataSpaceUse or T == Class;
}

/// DRAFT: A file a document depends on: what every link holds, its kind, and the members of its kind.
pub const Link = extern struct {
    kind: Kind,
    /// DRAFT: the qualified name of the target: the LabVIEW libraries that own it, outermost first, then its
    /// name; of a link to a class or a member of one, the owners only
    name: Slice(Slice(u8)) = .empty,
    path: Path = .{},
    // TODO: not decoded; stored from LabVIEW 8.5, a byte in 8.5; 0 to 3 in nearly every link.
    unknown_flags: u32 = 0,
    /// DRAFT: the member `Kind.holds` names; a null pointer for a kind that holds nothing more
    as: extern union {
        typed: *Typed,
        use: *Use,
        vi_use: *ViUse,
        standard_vi: *StandardVi,
        static_vi: *StaticVi,
        generic_vi: *GenericVi,
        instantiation: *Instantiation,
        xnode_vi: *XNodeVi,
        instantiation_call: *InstantiationCall,
        generic_call: *GenericCall,
        data_space_use: *DataSpaceUse,
        data_space_call: *DataSpaceCall,
        interface: *Interface,
        interface_use: *InterfaceUse,
        type_library: *TypeLibrary,
        assembly: *Assembly,
        assembly_use: *AssemblyUse,
        class: *Class,
        class_use: *ClassUse,
        library_call: *LibraryCall,
        data_space_library_call: *DataSpaceLibraryCall,
        conditional_symbol: *ConditionalSymbol,
        conditional_symbol_use: *ConditionalSymbolUse,
        io_variable: *Partial,
        shared_variable: *Partial,
        resource_file: *Partial,
    },

    /// DRAFT: The kind of a link, named by the four characters the file stores.
    pub const Kind = enum(u32) {
        /// DRAFT: a call of a subVI
        iuvi = code("IUVI"),
        /// DRAFT: a VI the VI depends on; of a polymorphic VI, its instances
        vivi = code("VIVI"),
        /// DRAFT: a use of a type definition or custom control by an object
        tdcc = code("TDCC"),
        /// DRAFT: a type definition or custom control the VI depends on
        vicc = code("VICC"),
        /// DRAFT: a use of the data space of a subVI by the data space
        dsds = code("DSDS"),
        /// DRAFT: a LabVIEW class the VI depends on, or the class whose member it is
        vipi = code("VIPI"),
        /// DRAFT: the LabVIEW library that owns the VI
        vilb = code("VILB"),
        /// DRAFT: a LabVIEW class of a control of the front panel
        fppi = code("FPPI"),
        /// DRAFT: a LabVIEW class of the default value of a control
        ddpi = code("DDPI"),
        /// DRAFT: a call of a dynamic dispatch method
        dyom = code("DyOM"),
        /// DRAFT: a call of a polymorphic VI
        pupv = code("PUPV"),
        tcpi = code("TCPI"),
        /// DRAFT: a polymorphic VI the VI depends on
        vipv = code("VIPV"),
        /// DRAFT: a call of a function of a shared library
        nexf = code("NEXF"),
        /// DRAFT: of an instance VI, the VI that owns it
        ivov = code("IVOV"),
        /// DRAFT: a strictly typed static VI reference
        svvi = code("SVVI"),
        /// DRAFT: a VI a static VI reference of the VI names
        bsvr = code("BSVR"),
        /// DRAFT: a conditional compilation symbol an object uses
        h2cc = code("H2CC"),
        /// DRAFT: a property of a LabVIEW class a property node reads or writes
        pnom = code("PNOM"),
        /// DRAFT: a conditional compilation symbol the VI uses
        v2cc = code("V2CC"),
        /// DRAFT: a function of a shared library the data space calls
        dsef = code("DSEF"),
        /// DRAFT: the interface of an XNode an object uses
        xnxi = code("XNXI"),
        /// DRAFT: the interface of an XNode the VI depends on
        vixn = code("VIXN"),
        /// DRAFT: a resource file an object uses
        rcfl = code("RCFL"),
        /// DRAFT: a .NET assembly an object uses
        dnda = code("DNDA"),
        /// DRAFT: a VI a static VI reference of the data space names
        dssv = code("DSSV"),
        vrpi = code("VRPI"),
        /// DRAFT: a .NET assembly the VI depends on
        dnva = code("DNVA"),
        /// DRAFT: an ActiveX type library the VI depends on
        axvt = code("AXVT"),
        /// DRAFT: an ActiveX type library the block diagram uses
        axdt = code("AXDT"),
        /// DRAFT: the interface of an XControl the VI depends on
        vixc = code("VIXC"),
        /// DRAFT: the interface of an XControl an object uses
        xcxi = code("XCXI"),
        hper = code("HpEr"),
        hxci = code("HXCI"),
        eivr = code("EiVr"),
        /// DRAFT: a VI an XNode uses
        xnvi = code("XNVI"),
        drpi = code("DRPI"),
        hpvr = code("HpVr"),
        dnvc = code("DNVC"),
        nscr = code("NSCR"),
        vigv = code("VIGV"),
        viiv = code("VIIV"),
        gugv = code("GUGV"),
        iuiv = code("IUIV"),
        dncl = code("DNCL"),
        rvpi = code("RVPI"),
        vivr = code("VIVr"),
        dsvr = code("DSVr"),
        dssc = code("DSSC"),
        vipr = code("VIPR"),
        /// DRAFT: a malleable VI the VI depends on
        viav = code("VIAV"),
        dopi = code("DOPI"),

        fn code(comptime four: *const [4]u8) u32 {
            return @as(u32, four[0]) << 24 | @as(u32, four[1]) << 16 | @as(u32, four[2]) << 8 | four[3];
        }

        /// DRAFT: The member of `Link.as` a link of `kind` holds.
        pub fn holds(kind: Kind) Holds {
            return switch (kind) {
                .vilb, .ivov => .none,
                .vicc, .vipv, .vipr, .viav => .typed,
                .nscr => .use,
                .tdcc, .pupv, .svvi, .iuvi => .vi_use,
                .vivi => .standard_vi,
                .bsvr => .static_vi,
                .vigv => .generic_vi,
                .viiv => .instantiation,
                .xnvi => .xnode_vi,
                .iuiv => .instantiation_call,
                .gugv => .generic_call,
                .dssv, .dsvr, .dssc => .data_space_use,
                .dsds => .data_space_call,
                .vixn, .vixc => .interface,
                .xnxi, .xcxi, .hxci => .interface_use,
                .axvt, .axdt => .type_library,
                .dnva, .dnvc => .assembly,
                .dnda, .dncl => .assembly_use,
                .vipi, .rvpi => .class,
                .fppi, .ddpi, .vrpi, .tcpi, .dyom, .pnom, .drpi, .dopi => .class_use,
                .nexf => .library_call,
                .dsef => .data_space_library_call,
                .v2cc => .conditional_symbol,
                .h2cc => .conditional_symbol_use,
                .eivr, .hper => .io_variable,
                .vivr, .hpvr => .shared_variable,
                .rcfl => .resource_file,
            };
        }
    };

    /// DRAFT: What a link holds beyond its name, path and flags: a member of `Link.as`, or none.
    pub const Holds = enum(u8) { none, typed, use, vi_use, standard_vi, static_vi, generic_vi, instantiation, xnode_vi, instantiation_call, generic_call, data_space_use, data_space_call, interface, interface_use, type_library, assembly, assembly_use, class, class_use, library_call, data_space_library_call, conditional_symbol, conditional_symbol_use, io_variable, shared_variable, resource_file };

    /// DRAFT: What a typed link records of its target; null for a kind that is not typed.
    pub fn typed(link: *const Link) ?*const Typed {
        return switch (link.kind.holds()) {
            .typed => link.as.typed,
            .use, .vi_use, .xnode_vi, .instantiation_call, .generic_call, .interface_use, .type_library, .assembly_use, .conditional_symbol_use => &link.as.use.typed,
            .standard_vi => &link.as.standard_vi.typed,
            .static_vi => &link.as.static_vi.typed,
            .generic_vi => &link.as.generic_vi.typed,
            .instantiation => &link.as.instantiation.typed,
            .data_space_use, .data_space_call => &link.as.data_space_use.typed,
            .none, .interface, .assembly, .class, .class_use, .library_call, .data_space_library_call, .conditional_symbol, .io_variable, .shared_variable, .resource_file => null,
        };
    }

    /// DRAFT: The objects of the front panel or block diagram that use the target; none for a kind that names none.
    pub fn users(link: *const Link) []const *const Object {
        return switch (link.kind.holds()) {
            .use, .vi_use, .xnode_vi, .instantiation_call, .generic_call, .interface_use, .type_library, .assembly_use, .conditional_symbol_use => link.as.use.users.items(),
            .class_use => link.as.class_use.users.items(),
            .library_call => link.as.library_call.users.items(),
            .io_variable, .shared_variable, .resource_file => link.as.resource_file.users.items(),
            .none, .typed, .standard_vi, .static_vi, .generic_vi, .instantiation, .data_space_use, .data_space_call, .interface, .assembly, .class, .data_space_library_call, .conditional_symbol => &.{},
        };
    }
};

/// DRAFT: A file a link names by its qualified name and its path.
pub const Target = extern struct {
    name: Slice(Slice(u8)) = .empty,
    path: Path = .{},
};

/// DRAFT: The version of a LabVIEW library, as its properties give it: major.minor.fix.build.
pub const LibraryVersion = extern struct {
    major: u16 = 0,
    minor: u16 = 0,
    fix: u16 = 0,
    build: u16 = 0,
};

/// DRAFT: A link to a VI or a type that records the type of its target and the version of the library it lies in.
pub const Typed = extern struct {
    /// DRAFT: the entry of `Vi.types.top` that is the type of the target, such as the connector pane of a VI or the
    /// type a type definition defines; null where the link records none
    type: ?*const *const Type = null,
    library_version: LibraryVersion = .{},
    // TODO: not decoded; 1 in nearly every link, 2 in every DSDS link, else 0.
    unknown_word: u32 = 0,
    // TODO: not decoded; stored in the compact form of LabVIEW 14 and later alone, set in few links.
    unknown_bit: bool = false,
    // TODO: not decoded; two four-character codes, such as DAQx DAQx or PICT PICT, or zero bytes.
    unknown_codes: [8]u8 = @splat(0),
    // TODO: not decoded; laid out as LabVIEW lays out a version, such as 0x13108001 beside DAQx, or 0.
    unknown_version: u32 = 0,
    // TODO: not decoded; stored from LabVIEW 12, 0, 0x800, 0x1000 or 0x5000.
    unknown_typed_flags: u32 = 0,
};

/// DRAFT: A typed link of the front panel or block diagram: the objects that use the target.
pub const Use = extern struct {
    typed: Typed = .{},
    users: Slice(*const Object) = .empty,
};

/// DRAFT: A use of a VI or of a type definition by objects.
pub const ViUse = extern struct {
    use: Use = .{},
    /// DRAFT: the file of the LabVIEW library that owns the target; `.none` when none is recorded
    library_path: Path = .{},
};

/// DRAFT: A VI the VI depends on.
pub const StandardVi = extern struct {
    typed: Typed = .{},
    /// DRAFT: from LabVIEW 10, the GUID of the target as 36 characters, else empty
    guid: Slice(u8) = .empty,
};

pub const StaticVi = extern struct {
    typed: Typed = .{},
    // TODO: not decoded; 0 or 0x10000000.
    unknown: u32 = 0,
};

pub const GenericVi = extern struct {
    typed: Typed = .{},
    /// DRAFT: the GUID of the target as 36 characters
    guid: Slice(u8) = .empty,
};

pub const Instantiation = extern struct {
    typed: Typed = .{},
    // TODO: a name and a path whose roles are not known.
    unknown_target: Target = .{},
    // TODO: not decoded.
    unknown_boolean: bool = false,
};

pub const XNodeVi = extern struct {
    vi_use: ViUse = .{},
    // TODO: not decoded; a name such as MethodCall or of a VI.
    unknown_text: Slice(u8) = .empty,
};

pub const InstantiationCall = extern struct {
    vi_use: ViUse = .{},
    // TODO: not decoded; 0 in every link.
    unknown: u16 = 0,
};

pub const GenericCall = extern struct {
    vi_use: ViUse = .{},
    // TODO: not decoded; 0 in every link.
    unknown: u16 = 0,
    /// DRAFT: the GUID of the target as 36 characters
    guid: Slice(u8) = .empty,
};

/// DRAFT: A typed link of the data space: the places in the data space that use the target.
pub const DataSpaceUse = extern struct {
    typed: Typed = .{},
    /// DRAFT: in bytes
    offsets: Slice(u32) = .empty,
};

pub const DataSpaceCall = extern struct {
    data_space_use: DataSpaceUse = .{},
    // TODO: not decoded; stored from LabVIEW 8.6, empty or equal to `offsets`.
    unknown_offsets: Slice(u32) = .empty,
};

/// DRAFT: A link to the interface of an XNode or XControl.
pub const Interface = extern struct {
    /// DRAFT: from LabVIEW 8.6
    library_version: LibraryVersion = .{},
    // TODO: named from its use: seconds since 1904 by its values; stored from LabVIEW 8.6.
    time: u32 = 0,
};

pub const InterfaceUse = extern struct {
    use: Use = .{},
    interface: Interface = .{},
};

/// DRAFT: A link to an ActiveX type library.
pub const TypeLibrary = extern struct {
    use: Use = .{},
    // TODO: named from its use: the GUID of an ActiveX type library, as Windows lays it out.
    guid: [16]u8 = @splat(0),
    // TODO: named from its use: the version of the type library.
    major: u32 = 0,
    minor: u32 = 0,
    // TODO: not decoded; a word, then the version and the word again.
    unknown: [16]u8 = @splat(0),
};

/// DRAFT: A link to a .NET assembly.
pub const Assembly = extern struct {
    /// DRAFT: from LabVIEW 10, the file of the assembly; `.none` when none is recorded
    assembly_path: Path = .{},
};

pub const AssemblyUse = extern struct {
    use: Use = .{},
    assembly: Assembly = .{},
};

/// DRAFT: A link to a LabVIEW class or a member of one, and what it records of the class's interface.
pub const Class = extern struct {
    /// DRAFT: the name of the member; empty when the link is to the class itself
    member: Slice(u8) = .empty,
    // TODO: what the byte means is not known; 7 when `member` is empty, else 1 to 5.
    unknown_member: u8 = 0,
    /// DRAFT: the version of the class
    library_version: LibraryVersion = .{},
    is_internal: bool = false,
    // TODO: not decoded; stored from LabVIEW 8.1.
    unknown_boolean: bool = false,
    // TODO: what the byte means is not established; stored from LabVIEW 9.0, 0 or 2.
    call_parent_nodes: u8 = 0,
    // TODO: not decoded.
    unknown_data: Bytes = .empty,
    /// DRAFT: from LabVIEW 16
    classes: Slice(Owner) = .empty,
    // TODO: not decoded; stored from LabVIEW 16.
    unknown_end: u8 = 0,
    /// DRAFT: from LabVIEW 20
    ancestry: Slice(Ancestor) = .empty,

    pub const Owner = extern struct {
        name: Slice(Slice(u8)),
        path: Path,
        // TODO: not decoded; 1 in every link.
        unknown: u8,
    };

    pub const Ancestor = extern struct {
        name: Slice(Slice(u8)),
        path: Path,
        members: Slice(Target),
    };
};

pub const ClassUse = extern struct {
    class: Class = .{},
    users: Slice(*const Object) = .empty,
};

/// DRAFT: A call of a function of a shared library.
pub const LibraryCall = extern struct {
    users: Slice(*const Object) = .empty,
    function: Function = .{},
};

pub const DataSpaceLibraryCall = extern struct {
    /// DRAFT: in bytes
    offsets: Slice(u32) = .empty,
    function: Function = .{},
};

/// DRAFT: A function of a shared library.
pub const Function = extern struct {
    name: Slice(u8) = .empty,
    // TODO: not decoded.
    unknown: [2]u8 = @splat(0),
    // TODO: not decoded; stored from LabVIEW 11.
    unknown_boolean: bool = false,
};

/// DRAFT: A link to a conditional compilation symbol: the symbol and its value when the VI was saved.
pub const ConditionalSymbol = extern struct {
    symbol: info.Symbol = .{ .name = .empty, .value = .empty },
    // TODO: not decoded; true in every link.
    unknown_boolean: bool = false,
};

pub const ConditionalSymbolUse = extern struct {
    use: Use = .{},
    symbol: ConditionalSymbol = .{},
};

// TODO: the layouts of the links to I/O variables, shared variables and resource files are not decoded.
/// DRAFT: A link to an I/O variable, a shared variable or a resource file: the objects that use the target, and the
/// texts and bytes it stores.
pub const Partial = extern struct {
    users: Slice(*const Object) = .empty,
    texts: Slice(Slice(u8)) = .empty,
    unknown: Bytes = .empty,
};

/// DRAFT: A path to a file or folder, as LabVIEW stores it: its kind, the folder it is relative to and its
/// components.
pub const Path = extern struct {
    kind: Kind = .none,
    /// DRAFT: of an absolute path, the folder of the LabVIEW installation it lies in, which LabVIEW stores as its
    /// first component, such as `<vilib>`; `file_system` for a path that names none
    base: Base = .file_system,
    /// DRAFT: the components after `base`
    components: Slice(Slice(u8)) = .empty,

    pub const Base = enum(u32) {
        file_system,
        /// DRAFT: `<vilib>`, the vi.lib folder
        vi_lib,
        /// DRAFT: `<userlib>`, the user.lib folder
        user_lib,
        /// DRAFT: `<instrlib>`, the instr.lib folder
        instr_lib,
        /// DRAFT: `<resource>`, the resource folder
        resource,
        /// DRAFT: `<extravilib>`
        extra_vi_lib,
        /// DRAFT: `<libdir>`
        lib_dir,
        /// DRAFT: `<instcachedir>`
        inst_cache_dir,

        /// DRAFT: The first component LabVIEW stores for `base`.
        pub fn marker(base: Base) []const u8 {
            return switch (base) {
                .file_system => "",
                .vi_lib => "<vilib>",
                .user_lib => "<userlib>",
                .instr_lib => "<instrlib>",
                .resource => "<resource>",
                .extra_vi_lib => "<extravilib>",
                .lib_dir => "<libdir>",
                .inst_cache_dir => "<instcachedir>",
            };
        }
    };

    pub const Kind = enum(u32) {
        absolute,
        relative,
        not_a_path,
        /// DRAFT: a network path
        unc,
        /// DRAFT: no path is recorded
        none = 0xffff_ffff,
        _,
    };
};
