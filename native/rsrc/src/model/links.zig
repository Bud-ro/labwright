//! DRAFT: What a document links to: the VIs it calls, the type definitions and classes it uses, the
//! libraries that own it and others. Every type is laid out for C.

const Bytes = @import("slice.zig").Bytes;
const Object = @import("tree.zig").Object;
const Slice = @import("slice.zig").Slice;

/// DRAFT: A file a document depends on. Every kind holds the members its layout stores; a member it does
/// not store, or that the version that saved the file does not store, holds its default.
pub const Link = extern struct {
    kind: Kind,
    /// DRAFT: the qualified name of the target: the LabVIEW libraries that own it, outermost first, then its
    /// name; of a member of a class, the owners only
    name: Slice(Slice(u8)) = .empty,
    /// DRAFT: of a link to a member of a class, its name; empty when the member is the class itself
    member: Slice(u8) = .empty,
    // TODO: what the byte means is not known; 7 when `member` is empty, else 1 to 5.
    unknown_member: u8 = 0,
    path: Path = .{},
    // TODO: not decoded; 4 bytes from LabVIEW 8.6, 1 byte in 8.5, 0 to 5 in nearly every link.
    unknown_path_tail: u32 = 0,
    // TODO: not decoded; a packed word.
    unknown_type: u32 = 0,
    // TODO: not decoded; stored from LabVIEW 14, and 0xff when the references follow.
    unknown_reference_flags: u8 = 0xff,
    // TODO: not decoded; stored from LabVIEW 8.0.
    unknown_reference: [12]u8 = @splat(0),
    // TODO: not decoded; stored from LabVIEW 6.0, often eight characters.
    unknown_reference_2: [12]u8 = @splat(0),
    // TODO: not decoded; stored from LabVIEW 12.
    unknown_typed_tail: u32 = 0,
    // TODO: of a link of the front panel or block diagram, the word FPEx or BDEx holds for it; 0 or 1, not decoded.
    unknown_extra: u32 = 0,
    /// DRAFT: the objects of the front panel or block diagram that use the target
    users: Slice(*const Object) = .empty,
    /// DRAFT: of a link of the data space, the places in the data space that use the target, in bytes
    data_offsets: Slice(u32) = .empty,
    // TODO: words of LabVIEW before 8.6 beside the users, and of a data space link from 8.6; not decoded.
    unknown_words: Slice(u32) = .empty,
    /// DRAFT: the file of the LabVIEW library that owns the target; `.none` when none is recorded
    library_path: Path = .{},
    /// DRAFT: of a call of a subVI, a name the file records after its paths; of a call of a shared
    /// library, the function
    entry: Slice(u8) = .empty,
    /// DRAFT: of a link between VIs from LabVIEW 10, the GUID of the target as 36 characters, else empty
    guid: Slice(u8) = .empty,
    // TODO: the texts a link of its kind stores, whose roles are not known.
    texts: Slice(Slice(u8)) = .empty,
    // TODO: a boolean whose role is not known; one byte from LabVIEW 4.5, else two.
    unknown_boolean: u16 = 0,
    // TODO: the bytes a link of its kind stores in fixed places, end to end; not decoded.
    unknown: Bytes = .empty,
    // TODO: a name and a path whose roles are not known.
    unknown_target: Named = .{},
    api: Api = .{},

    /// DRAFT: The links of a VI as a whole, of its front panel, of its block diagram or of its data space.
    pub const List = extern struct {
        items: Slice(Link),
        // TODO: whether the file stores a word per link of the front panel (FPEx) or block diagram (BDEx); what decides
        // it is not known.
        holds_extra: bool = false,
    };

    /// DRAFT: The kind of a link, named by the four characters the file stores.
    pub const Kind = enum(u32) {
        /// DRAFT: a call of a subVI
        iuvi = code("IUVI"),
        /// DRAFT: of a polymorphic VI, each of its instances
        vivi = code("VIVI"),
        tdcc = code("TDCC"),
        vicc = code("VICC"),
        dsds = code("DSDS"),
        vipi = code("VIPI"),
        vilb = code("VILB"),
        fppi = code("FPPI"),
        ddpi = code("DDPI"),
        /// DRAFT: a call of a dynamic dispatch method
        dyom = code("DyOM"),
        /// DRAFT: a call of a polymorphic VI
        pupv = code("PUPV"),
        tcpi = code("TCPI"),
        vipv = code("VIPV"),
        nexf = code("NEXF"),
        ivov = code("IVOV"),
        /// DRAFT: a strictly typed static VI reference
        svvi = code("SVVI"),
        bsvr = code("BSVR"),
        h2cc = code("H2CC"),
        pnom = code("PNOM"),
        v2cc = code("V2CC"),
        dsef = code("DSEF"),
        xnxi = code("XNXI"),
        vixn = code("VIXN"),
        rcfl = code("RCFL"),
        dnda = code("DNDA"),
        dssv = code("DSSV"),
        vrpi = code("VRPI"),
        dnva = code("DNVA"),
        axvt = code("AXVT"),
        axdt = code("AXDT"),
        vixc = code("VIXC"),
        xcxi = code("XCXI"),
        hper = code("HpEr"),
        hxci = code("HXCI"),
        eivr = code("EiVr"),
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
        viav = code("VIAV"),
        dopi = code("DOPI"),

        fn code(comptime four: *const [4]u8) u32 {
            return @as(u32, four[0]) << 24 | @as(u32, four[1]) << 16 | @as(u32, four[2]) << 8 | four[3];
        }
    };

    /// DRAFT: What a link to a LabVIEW class or a member of one records of the class's interface.
    pub const Api = extern struct {
        // TODO: not decoded; 8 bytes from LabVIEW 8.0, else 4, then 4 more before 8.0.4, then one byte, one
        // more from 8.1 and one more from 9.0.
        unknown_head: Bytes = .empty,
        // TODO: not decoded.
        unknown_data: Bytes = .empty,
        /// DRAFT: from LabVIEW 16
        classes: Slice(Class) = .empty,
        // TODO: not decoded; stored from LabVIEW 16.
        unknown_end: u8 = 0,
        /// DRAFT: from LabVIEW 20
        ancestry: Slice(Ancestor) = .empty,

        pub const Class = extern struct {
            name: Slice(Slice(u8)),
            path: Path,
            // TODO: not decoded; 1 in every link.
            unknown: u8,
        };

        pub const Ancestor = extern struct {
            name: Slice(Slice(u8)),
            path: Path,
            members: Slice(Named),
        };
    };
};

/// DRAFT: A file by its qualified name and its path.
pub const Named = extern struct {
    name: Slice(Slice(u8)) = .empty,
    path: Path = .{},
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
