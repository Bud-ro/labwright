//! DRAFT: The objects of a front panel or a block diagram. Every type is laid out for C.

const std = @import("std");

const Bytes = @import("slice.zig").Bytes;
const catalog = @import("../catalog.zig");
const Data = @import("types.zig").Data;
const Font = @import("info.zig").Fonts.Font;
const geometry = @import("geometry.zig");
const Image = @import("pictures.zig").Image;
const Link = @import("links.zig").Link;
const links = @import("links.zig");
const Path = @import("links.zig").Path;
const Slice = @import("slice.zig").Slice;
const TextRecord = @import("info.zig").TextRecord;
const Type = @import("types.zig").Type;
const End = geometry.End;
const Route = geometry.Route;
const Segment = geometry.Segment;

/// DRAFT: Whether member `name` of `S` is one `Doc.parse` works out from the others, which emit does not write
/// and a description shows as read only: one `S.computed` names.
pub fn isComputed(S: type, comptime name: []const u8) bool {
    if (!@hasDecl(S, "computed")) return false;
    for (S.computed) |c| {
        if (std.mem.eql(u8, @tagName(c), name)) return true;
    }
    return false;
}

/// DRAFT: Whether `T` is the struct of the members of a more general kind, which a struct of a kind leads with.
pub fn isBase(T: type) bool {
    return T == Node or T == Structure or T == Terminal or T == Graphic or T == Part or links.isBase(T);
}

/// DRAFT: The members of `Object` that hold what the file stores outside its fields.
const header = [_][]const u8{ "class", "oid", "as", "rest" };

comptime {
    checkStored(Object, &header);
    for (@typeInfo(@FieldType(Object, "as")).@"union".field_types) |P| checkStored(@typeInfo(P).pointer.child, &.{});
}

/// DRAFT: A field that holds the length of a list parse computes, `list`, and the member, `recorded`, that says
/// whether the object records it; emit writes the field from the list where the member is set.
pub const Count = struct { field: catalog.FieldId, list: []const u8, recorded: []const u8 };

fn isRecorded(S: type, comptime name: []const u8) bool {
    if (!@hasDecl(S, "counts")) return false;
    for (S.counts) |c| {
        if (std.mem.eql(u8, c.recorded, name)) return true;
    }
    return false;
}

/// DRAFT: Fails the build where a member of `S` that `S.computed` does not name holds no field: is named as no
/// `catalog.FieldId`, is no base, records no count of `S.counts` and is none of `others`.
fn checkStored(S: type, comptime others: []const []const u8) void {
    @setEvalBranchQuota(1 << 14);
    const info = @typeInfo(S).@"struct";
    for (info.field_names, info.field_types) |name, T| {
        if (isComputed(S, name) or isBase(T) or isRecorded(S, name) or @hasField(catalog.FieldId, name)) continue;
        for (others) |o| {
            if (std.mem.eql(u8, o, name)) break;
        } else @compileError(@typeName(S) ++ "." ++ name ++ " is neither computed nor a stored field");
    }
}

/// DRAFT: An object of a front panel or block diagram. Its oid is unique in the document. A member that
/// `computed` does not name holds what the file stores: its class and oid, the members of its kind, the field
/// a member named as a `catalog.FieldId` holds, which emit writes where its value differs from the member's
/// default or `catalog.always` says LabVIEW writes it whatever its value, and in `rest` every other field.
pub const Object = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Object){ .kind, .owner, .held_in, .children, .area };

    class: Class,
    kind: Kind,
    oid: u32,
    /// DRAFT: the object whose field holds it; null for a heap's root
    owner: ?*const Object,
    /// DRAFT: the field of its owner that holds it; any other field that names it refers to it
    held_in: catalog.FieldId = .heap_root,
    /// DRAFT: the objects it holds as its own, in the order the file stores them
    children: Slice(*const Object) = .empty,
    obj_flags: Flags = .{ .word = 0 },
    bounds: Rect = .{},
    /// DRAFT: its bounds in the coordinates of its heap: moved by the bounds of the objects that hold it, but
    /// those of a source node and, in a file of LabVIEW before 8.6, those of a node drawn expanded and of a
    /// structure other than a flat sequence for what it holds but its labels
    area: Rect = .{},
    // TODO: not decoded; on constants, DCOs, terminals and some controls.
    dsw: i32 = 0,
    // TODO: a document whose types are not decoded keeps type_desc_index in `rest`, as the number it stores.
    type_desc_index: ?*const *const Type = null,
    /// DRAFT: the member `kind` names, the object's members of its kind; a null pointer for kind `other`
    as: extern union {
        frame: *Frame,
        wire: *Wire,
        node: *Node,
        primitive: *Primitive,
        sub_vi: *SubVi,
        variable: *Variable,
        vi_server_reference: *ViServerReference,
        call_library: *CallLibrary,
        property_node: *PropertyNode,
        invoke_node: *InvokeNode,
        structure: *Structure,
        loop: *Loop,
        flat_sequence: *FlatSequence,
        case_structure: *CaseStructure,
        terminal_holder: *TerminalHolder,
        terminal: *Terminal,
        tunnel: *Tunnel,
        shift_register: *ShiftRegister,
        property_item: *PropertyItem,
        label: *Label,
        part: *Part,
        picture_item_part: *PictureItemPart,
        scale: *Scale,
        constant: *Constant,
        control: *Control,
        dco: *Dco,
        pane: *Pane,
        arrow: *Arrow,
        tip_strip: *TipStrip,
        express_vi_part: *ExpressViPart,
        compound_arithmetic: *CompoundArithmetic,
        compound_arithmetic_terminal: *CompoundArithmeticTerminal,
        bundle_by_name: *BundleByName,
        build_array_terminal: *BuildArrayTerminal,
        conditional_terminal: *ConditionalTerminal,
        in_place_element_structure: *InPlaceElementStructure,
        border_node: *BorderNode,
        border_node_pair: *BorderNodePair,
        root: *Root,
        panel_root: *PanelRoot,
        connector_pane: *ConnectorPane,
        annex: *Annex,
        tab_page: *TabPage,
        control_group: *ControlGroup,
        list_item: *ListItem,
    },
    /// DRAFT: the fields no member holds, in the order the file stores them
    rest: Slice(Field),

    /// DRAFT: The class of an object or record of a front panel or block diagram heap.
    pub const Class = enum(u16) {
        chrome = 0x0009,
        text_label = 0x000a,
        control_part = 0x000b,
        terminal_cluster = 0x000c,
        item_list = 0x000d,
        dco = 0x0012,
        constant = 0x0013,
        expression_node_terminal = 0x0014,
        terminal_holder = 0x0015,
        panel_terminal = 0x0016,
        signal = 0x0017,
        frame = 0x001b,
        // TODO: named from its use: it owns the terminals that give their values inside a frame, the inner sides of
        // the terminals on its structure's border, its constants and its panel terminals; why a frame holds several
        // is not known.
        source_node = 0x001d,
        for_loop = 0x0020,
        while_loop = 0x0021,
        loop_tunnel = 0x0022,
        tunnel_indexer = 0x0023,
        iteration_terminal = 0x0024,
        conditional_terminal = 0x0025,
        count_terminal = 0x0026,
        left_shift_register = 0x0027,
        right_shift_register = 0x0028,
        stacked_sequence = 0x0029,
        sequence_tunnel = 0x002a,
        sequence_local = 0x002b,
        case_structure = 0x002c,
        case_tunnel = 0x002d,
        case_selector_terminal = 0x002e,
        primitive = 0x002f,
        primitive_terminal = 0x0030,
        sub_vi_call = 0x0031,
        variable = 0x0032,
        sub_vi_terminal = 0x0033,
        bundle = 0x0034,
        bundle_terminal = 0x0035,
        unbundle = 0x0036,
        unbundle_terminal = 0x0037,
        build_array = 0x003a,
        build_array_terminal = 0x003b,
        index_bundle_cluster_array = 0x003c,
        index_bundle_cluster_array_terminal = 0x003d,
        concatenate_strings = 0x003e,
        concatenate_strings_terminal = 0x003f,
        decimate_array = 0x0040,
        decimate_array_terminal = 0x0041,
        // TODO: named only from the shape of its objects
        node0042 = 0x0042,
        // TODO: named only from the shape of its objects
        terminal0043 = 0x0043,
        index_array = 0x0044,
        index_array_terminal = 0x0045,
        array_subset = 0x0048,
        array_subset_terminal = 0x0049,
        formula_node = 0x004a,
        formula_node_terminal = 0x004b,
        panel_root = 0x004c,
        icon_constant = 0x004e,
        boolean = 0x004f,
        numeric = 0x0050,
        string = 0x0051,
        array = 0x0052,
        cluster = 0x0053,
        refnum = 0x0055,
        color_box = 0x0056,
        enum_ring = 0x0057,
        slide = 0x0058,
        gauge = 0x0059,
        path = 0x005b,
        graph = 0x005e,
        picture = 0x005f,
        by_name_terminal = 0x0062,
        bundle_by_name = 0x0063,
        type_definition = 0x0064,
        convert_unit = 0x0066,
        variable_terminal = 0x0067,
        annex = 0x0068,
        call_library = 0x006a,
        call_library_terminal = 0x006b,
        compound_arithmetic = 0x006c,
        compound_arithmetic_terminal = 0x006d,
        root = 0x007e,
        connector_pane = 0x007f,
        property_node = 0x008c,
        property_terminal = 0x008d,
        ref_error_terminal = 0x008e,
        scale = 0x008f,
        scan_from_string_terminal = 0x0090,
        format_into_string_terminal = 0x0091,
        scan_from_string = 0x0092,
        format_into_string = 0x0093,
        io_name = 0x0094,
        // TODO: also read as ring_text in the front panel
        case_selector_label = 0x0095,
        invoke_node = 0x00a9,
        invoke_terminal = 0x00aa,
        control_group = 0x00ac,
        call_by_reference = 0x00ae,
        automation_refnum = 0x00af,
        matlab_script_terminal = 0x00b3,
        matlab_script_node = 0x00b4,
        combo_box = 0x00b5,
        vi_server_reference = 0x00b6,
        vi_server_reference_terminal = 0x00b7,
        waveform = 0x00b8,
        replace_array_subset = 0x00b9,
        replace_array_subset_terminal = 0x00ba,
        insert_into_array = 0x00bb,
        insert_into_array_terminal = 0x00bc,
        delete_from_array = 0x00bd,
        delete_from_array_terminal = 0x00be,
        expression_node = 0x00c0,
        tip_strip = 0x00c1,
        variant = 0x00c2,
        tab_control = 0x00c3,
        polymorphic_vi_call = 0x00c5,
        polymorphic_vi_terminal = 0x00c6,
        /// DRAFT: a page of a tab control, which holds the objects placed on it
        tab_page = 0x00c7,
        /// DRAFT: the part of a tab control, one to each, that holds its parts and the type of its pages
        tab_pages = 0x00c8,
        flat_sequence = 0x00ca,
        sequence_frame_tunnel = 0x00cb,
        express_vi_part = 0x00cc,
        disable_structure = 0x00cd,
        disable_tunnel = 0x00ce,
        sub_panel = 0x00cf,
        waveform_node = 0x00d0,
        waveform_node_terminal = 0x00d1,
        /// DRAFT: an item of a listbox, a table or a graph legend
        list_item = 0x00d2,
        event_structure = 0x00d5,
        event_data_node = 0x00d6,
        event_data_terminal = 0x00d7,
        event_timeout_terminal = 0x00d8,
        time_stamp = 0x00df,
        numeric_display = 0x00e0,
        table = 0x00e1,
        waveform00e2 = 0x00e2,
        polymorphic_selector = 0x00e5,
        listbox = 0x00e6,
        tree_control = 0x00e7,
        register_for_events = 0x00eb,
        register_for_events_terminal = 0x00ec,
        constructor_node = 0x00ed,
        image = 0x00ee,
        radio_buttons = 0x00ef,
        mixed_signal_plot_area = 0x00f2,
        event_refnum_node = 0x00f4,
        event_refnum_terminal = 0x00f5,
        timed_loop_terminal = 0x00f9,
        timed_loop = 0x00fb,
        key_map_list = 0x0101,
        xcontrol = 0x0102,
        strict_static_vi_reference = 0x0103,
        class_method_call = 0x0104,
        xnode = 0x0105,
        xnode_terminal = 0x0106,
        class_method_call_part = 0x010b,
        object_refnum = 0x010c,
        property_item = 0x0110,
        invoke_parameter0111 = 0x0111,
        invoke_parameter0112 = 0x0112,
        property_accessor_item = 0x0113,
        initialize_array = 0x0114,
        initialize_array_terminal = 0x0115,
        reshape_array = 0x0116,
        reshape_array_terminal = 0x0117,
        pane = 0x011c,
        splitter = 0x011d,
        timed_loop_node = 0x0120,
        sequence_frame = 0x0121,
        class_method_call0124 = 0x0124,
        math_script_node = 0x012a,
        math_script_terminal = 0x012b,
        math_script_frame = 0x0137,
        feedback_terminal0144 = 0x0144,
        feedback_initializer_terminal = 0x0145,
        feedback_terminal0146 = 0x0146,
        shared_variable = 0x0148,
        shared_variable_terminal = 0x0149,
        feedback_node = 0x014a,
        // TODO: "cluster" in the name is not established; what sets this class of terminal apart from primitive_terminal
        // is not known.
        primitive_cluster_terminal = 0x014b,
        enum014c = 0x014c,
        in_place_element_structure = 0x014d,
        in_place_border_terminal = 0x014e,
        decompose_array_node = 0x014f,
        decompose_cluster_node = 0x0150,
        decompose_match_node = 0x0152,
        decompose_data_val_ref_node = 0x0153,
        data_val_ref_poser_interface = 0x0154,
        decompose_dco = 0x0155,
        decompose_cluster_dco = 0x0156,
        array_poser_interface = 0x0158,
        cluster_poser_interface = 0x0159,
        match_poser_interface = 0x015b,
        math_script_part = 0x015f,
        decompose_array_node_dco = 0x0163,
        math_script_sub_vi = 0x0167,
        parallel_instances_terminal = 0x0169,
        open_variable_connection = 0x016a,
        write_variable = 0x016c,
        variable_connection_terminal = 0x016d,
        feedback_initializer_part = 0x016e,
        feedback_initializer = 0x0170,
        merge_errors = 0x0172,
        merge_errors_terminal = 0x0173,
        for_loop_conditional_terminal = 0x0176,
        attachment_arrow = 0x0177,
        python_node = 0x0183,
        python_terminal = 0x0184,
        set = 0x0185,
        map = 0x0186,
        // TODO: named only from the shape of its objects
        node0189 = 0x0189,
        // TODO: named only from the shape of its objects
        terminal018a = 0x018a,
        // TODO: named only from the shape of its objects
        node018b = 0x018b,
        // TODO: named only from the shape of its objects
        terminal018c = 0x018c,
        map_set_node = 0x018d,
        map_set_terminal = 0x018e,
        in_place_part018f = 0x018f,
        matlab_node = 0x0193,
        matlab_terminal = 0x0194,
        _,
    };

    /// DRAFT: What an object is, which says which member of `Object.as` it holds.
    pub const Kind = enum(u8) {
        other,
        frame,
        wire,
        node,
        primitive,
        sub_vi,
        variable,
        vi_server_reference,
        call_library,
        property_node,
        invoke_node,
        structure,
        loop,
        flat_sequence,
        case_structure,
        terminal_holder,
        terminal,
        tunnel,
        shift_register,
        property_item,
        label,
        part,
        picture_item_part,
        scale,
        constant,
        control,
        dco,
        pane,
        arrow,
        tip_strip,
        express_vi_part,
        compound_arithmetic,
        compound_arithmetic_terminal,
        bundle_by_name,
        build_array_terminal,
        conditional_terminal,
        in_place_element_structure,
        border_node,
        border_node_pair,
        root,
        panel_root,
        connector_pane,
        annex,
        tab_page,
        control_group,
        list_item,

        /// DRAFT: Whether the struct of the kind is `S` or leads with it, as the struct of every kind of node leads with
        /// `Node`.
        pub fn is(kind: Kind, S: type) bool {
            const leads = comptime table: {
                var all: [std.enums.values(Kind).len]bool = undefined;
                for (std.enums.values(Kind), &all) |k, *x| x.* = k != .other and leadsWith(@typeInfo(@FieldType(@FieldType(Object, "as"), @tagName(k))).pointer.child, S);
                break :table all;
            };
            return leads[@backingInt(kind)];
        }

        fn leadsWith(T: type, S: type) bool {
            if (T == S) return true;
            const first = @typeInfo(T).@"struct".field_types;
            return first.len != 0 and isBase(first[0]) and leadsWith(first[0], S);
        }
    };

    /// DRAFT: The obj_flags of an object: one word whose bits mean what the object's kind says, as no bit means
    /// one thing on the objects of every class. The member `kind` selects names the bits of its kind; an object
    /// whose kind names none selects `word`.
    pub const Flags = extern union {
        /// DRAFT: the word as the file stores it, whatever the kind
        word: u32,
        primitive: Primitive.Flags,
        case_structure: CaseStructure.Flags,
        terminal_holder: TerminalHolder.Flags,
        terminal: Terminal.Flags,
        tunnel: Tunnel.Flags,
        shift_register: ShiftRegister.Flags,
        label: Label.Flags,
        part: Part.Flags,
        control: Control.Flags,
        dco: Dco.Flags,
        compound_arithmetic: CompoundArithmetic.Flags,
        compound_arithmetic_terminal: CompoundArithmeticTerminal.Flags,
        bundle_by_name: BundleByName.Flags,
        build_array_terminal: BuildArrayTerminal.Flags,
        conditional_terminal: ConditionalTerminal.Flags,
        property_node: PropertyNode.Flags,
        invoke_node: PropertyNode.Flags,
        call_library: CallLibrary.Flags,

        /// DRAFT: The member of `Flags` that names the bits of an object of `kind`.
        pub fn member(kind: Kind) []const u8 {
            return switch (kind) {
                inline else => |k| if (@hasField(Flags, @tagName(k))) @tagName(k) else "word",
            };
        }
    };
};

/// DRAFT: A color as LabVIEW stores it in a field: red, green and blue, transparent, or one of LabVIEW's system
/// colors; in a member of an object or record that stores no such field, the default of its class.
pub const Color = extern struct {
    kind: Kind = .default,
    red: u8 = 0,
    green: u8 = 0,
    blue: u8 = 0,
    // TODO: which color an index names is established only for those `catalog.system_colors` lists.
    /// DRAFT: of a system color, its index
    index: u8 = 0,

    pub const Kind = enum(u8) {
        // TODO: the default color of each class is not decoded.
        /// DRAFT: the object or record stores no color: that of its class
        default,
        rgb,
        /// DRAFT: LabVIEW's transparent color, which it stores as system color 0
        transparent,
        system,
    };

    const system_bit = 0x0100_0000;
    const index_mask = 0xff;

    /// DRAFT: The color LabVIEW stores as `word`: below 0x1000000 its red, green and blue; 0x1000000 transparent;
    /// 0x1000000 and an index in the low byte a system color; null for any other word.
    pub fn of(word: u32) ?Color {
        if (word < system_bit) return .{ .kind = .rgb, .red = @truncate(word >> 16), .green = @truncate(word >> 8), .blue = @truncate(word) };
        if (word == system_bit) return .{ .kind = .transparent };
        if (word & ~@as(u32, index_mask) != system_bit) return null;
        return .{ .kind = .system, .index = @truncate(word) };
    }

    /// DRAFT: The word LabVIEW stores for `c`; null for the default, which it stores as no field.
    pub fn stored(c: Color) ?u32 {
        return switch (c.kind) {
            .default => null,
            .rgb => @as(u32, c.red) << 16 | @as(u32, c.green) << 8 | c.blue,
            .transparent => system_bit,
            .system => system_bit | @as(u32, c.index),
        };
    }

    test of {
        try std.testing.expectEqual(Color{ .kind = .rgb, .red = 0x12, .green = 0x34, .blue = 0x56 }, of(0x123456).?);
        try std.testing.expectEqual(Color{ .kind = .transparent }, of(0x1000000).?);
        try std.testing.expectEqual(Color{ .kind = .system, .index = 12 }, of(0x100000c).?);
        try std.testing.expectEqual(null, of(0x1000100));
        try std.testing.expectEqual(0x100000c, of(0x100000c).?.stored());
    }
};

/// DRAFT: The root of a heap: the object it holds, the block diagram's frame or the front panel's panel root, and
/// the window LabVIEW shows it in.
pub const Root = extern struct {
    root: ?*const Object = null,
    // TODO: not decoded.
    win_flags: u32 = 0,
    // TODO: not decoded.
    p_bounds: Rect = .{},
    // TODO: not decoded.
    d_bounds: Rect = .{},
    // TODO: not decoded.
    origin: Point = .{},
    // TODO: not decoded.
    instr_style: i32 = 0,
};

/// DRAFT: The object of a front panel that holds its panes, its controls and its connector pane.
pub const PanelRoot = extern struct {
    // TODO: not decoded.
    mouse_wheel_support: i32 = 0,
    /// DRAFT: the controls of the front panel
    member_list: Slice(*const Object) = .empty,
    /// DRAFT: the pane that holds the others
    pane_hierarchy: ?*const Object = null,
    connector_pane: ?*const Object = null,
    key_mapping_list: ?*const Object = null,
};

/// DRAFT: The connector pane of a VI.
pub const ConnectorPane = extern struct {
    // TODO: not decoded.
    con_id: i32 = 0,
    /// DRAFT: its terminals, one for each parameter of its type, each at the place that the con_num of the DCO
    /// assigned to it names
    con_terminals: Slice(ConnectorTerminal) = .empty,
};

/// DRAFT: A terminal of a connector pane.
pub const ConnectorTerminal = extern struct {
    pub const record: catalog.RecordKind = .connector_terminal;

    /// DRAFT: the DCO of the control assigned to the terminal; null where none is
    dco: ?*const Object = null,
    // TODO: not decoded; only files that LabVIEW 8.6 itself saved store it.
    unknown_20: u32 = 0,
    /// DRAFT: the terminal's area in the 32 by 32 picture of the connector pane; LabVIEW before 9.0 stores it
    bounds: Rect = .{},
};

/// DRAFT: A frame of a structure, or the block diagram's own: the objects and signals it holds.
pub const Frame = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Frame){ .index, .ranges };
    objects: Slice(*const Object) = .empty,
    // TODO: what a frame holds here is not established: source nodes it holds as its own, and objects it refers to.
    source_nodes: Slice(*const Object) = .empty,
    signals: Slice(*const Object) = .empty,
    // TODO: not decoded.
    first_node_idx: i32 = 0,
    background_color: Color = .{},
    /// DRAFT: its place among the frames of its structure; 0 for a diagram's own frame
    index: u32 = 0,
    /// DRAFT: of a frame of a case structure, the ranges of the selector values that choose it
    ranges: Slice(*const CaseRange) = .empty,
};

/// DRAFT: A signal, which LabVIEW draws as a wire: the terminals it joins.
pub const Wire = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Wire){ .source, .broken, .net, .type, .dimensions, .segments, .ends, .junctions };
    terminals: Slice(?*const Object) = .empty,
    /// DRAFT: the terminal that gives the wire its value, the one end that is no sink; null where the
    /// wire has none or several, as a broken wire has
    source: ?*const Object = null,
    /// DRAFT: LabVIEW draws the wire broken, black and dashed: its signal_state says it is broken or has a loose end
    broken: bool = false,
    /// DRAFT: the wire that first carries the value this one carries: through each tunnel whose
    /// source is the one wired side opposite, which does not index; this wire where nothing passes it a value
    net: ?*const Object = null,
    /// DRAFT: the type of its source, that of the part that draws the source where the source names none: of the
    /// inner side of a tunnel that indexes, the tunnel's indexer
    type: ?*const *const Type = null,
    label: ?*const Object = null,
    /// DRAFT: the texts that describe the wire
    description: ?*const Object = null,
    signal_state: State = .{},
    /// DRAFT: what LabVIEW last drew the wire as
    last_signal_kind: SignalKind = .{},
    /// DRAFT: the array dimensions last_signal_kind gives, which a viewer draws the wire by; 0 where it gives none
    dimensions: u32 = 0,
    /// DRAFT: the route the wire takes
    compressed_wire_table: Route = .{},
    /// DRAFT: the runs of the route in the coordinates of the heap, from the point where it leaves its first
    /// end; none where that point is not known or the route is not walked
    segments: Slice(Segment) = .empty,
    /// DRAFT: where the segments meet the ends, the first end first, then the others in the order the runs reach
    /// them, every end at a leaf's point met there; an end no run is found to meet is not listed
    ends: Slice(End) = .empty,
    /// DRAFT: the points where LabVIEW draws a dot on the wire, each once: those where its route forks at a turn
    junctions: Slice(Point) = .empty,

    /// DRAFT: What LabVIEW found of a wire when it last checked the block diagram.
    pub const State = packed struct(u32) {
        // TODO: set on almost every wire that is not broken and on no wire that is; what it says is not established.
        unknown_0: bool = false,
        /// DRAFT: the wire is broken other than by a loose end, as one with no source or several is: LabVIEW draws it
        /// black and dashed, and last drew it as of no type
        broken: bool = false,
        // TODO: not decoded.
        unknown_2: bool = false,
        /// DRAFT: an end of the wire meets no terminal: it joins fewer than two, or its route ends where none lies
        loose_end: bool = false,
        // TODO: not decoded; bits 4, 5, 8 and 12 to 14 are set on some wires.
        unknown_4: u28 = 0,
    };

    /// DRAFT: What LabVIEW last drew a wire as, which a viewer draws it by: the code of the type it carries, of an
    /// array that of its element, and the depth of the drawing. All zero where LabVIEW records none.
    pub const SignalKind = packed struct(u16) {
        code: catalog.TypeCode = .void,
        // TODO: the count of dimensions of an array, plus 1 for a number or boolean, 2 for a string, path or picture
        // and 3 for a cluster, a variant or a measure, on most wires but not all; what it counts on others is not known.
        depth: u4 = 0,
        // TODO: not decoded; clear on every wire.
        unknown_12: u2 = 0,
        // TODO: not decoded; set on some wires of numbers, booleans, strings, paths and refnums.
        unknown_14: bool = false,
        // TODO: not decoded; set on most wires of clusters and on some of refnums and measures.
        unknown_15: bool = false,

        /// DRAFT: How many array dimensions surround the type `code` names: `depth` less that of the type, 1 for a
        /// number or boolean, 2 for a string, path or picture and 3 for a cluster, variant or measure; 0 for another
        /// code at depth 1; null where the depth gives none.
        pub fn dimensions(kind: SignalKind) ?u32 {
            const b = base(kind.code) orelse return if (kind.depth == 1) 0 else null;
            return if (kind.depth < b) null else kind.depth - b;
        }

        /// DRAFT: What LabVIEW draws a value of type code `code` in `dims` array dimensions as: its depth is that
        /// `dimensions` counts back, and of a code `dimensions` gives none for, 1 and the dimensions.
        pub fn of(code: catalog.TypeCode, dims: u32) SignalKind {
            return .{ .code = code, .depth = @intCast(@min((base(code) orelse 1) + dims, std.math.maxInt(u4))) };
        }

        /// DRAFT: The depth of a value of type code `code` outside any array; null where it is not established.
        fn base(code: catalog.TypeCode) ?u32 {
            return switch (code) {
                .i8, .i16, .i32, .i64, .u8, .u16, .u32, .u64, .sgl, .dbl, .ext, .complex_sgl, .complex_dbl, .complex_ext, .enum_u8, .enum_u16, .enum_u32, .boolean_u16, .boolean => 1,
                .string, .path, .picture => 2,
                .cluster, .cluster_variant, .variant, .measure_data => 3,
                .void, .unit_sgl, .unit_dbl, .unit_ext, .unit_complex_sgl, .unit_complex_dbl, .unit_complex_ext, .c_string, .pascal_string, .tag, .sub_string, .array, .array_data_pointer, .sub_array, .complex_fixed_point, .fixed_point, .block, .type_block, .void_block, .aligned_block, .repeated_block, .alignment_marker, .refnum, .typed_refnum, .set, .map, .ptr, .ptr_to, .function, .typedef, .poly_vi, .untyped, _ => null,
            };
        }

        test dimensions {
            try std.testing.expectEqual(0, dimensions(.{ .code = .dbl, .depth = 1 }));
            try std.testing.expectEqual(2, dimensions(.{ .code = .dbl, .depth = 3 }));
            try std.testing.expectEqual(1, dimensions(.{ .code = .cluster, .depth = 4 }));
            try std.testing.expectEqual(null, dimensions(.{ .code = .cluster, .depth = 2 }));
        }
    };
};

/// DRAFT: A node of a block diagram: its terminals and its label.
pub const Node = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Node){.frame};
    terminals: Slice(*const Object) = .empty,
    /// DRAFT: some of the terminals its terminal holders name, in their order: of a node that grows, those of the
    /// part that grows, such as the inputs of a build array or the properties of a property node
    dco_list: Slice(*const Object) = .empty,
    label: ?*const Object = null,
    // TODO: not decoded; 0 on every flat sequence.
    short_count: i32 = 0,
    // TODO: not decoded.
    clump_num: i32 = 0,
    // TODO: not decoded; of a structure other than a flat sequence, a formula node or a MATLAB script node.
    type_bounds: Rect = .{},
    /// DRAFT: of a formula node or a script node, the color of the band inside the edge of its border
    fg_color: Color = .{},
    /// DRAFT: of a formula node or a script node, the color behind its text
    background_color: Color = .{},
    /// DRAFT: of a formula node or a script node, the code it runs, in bounds inset from its area by their top and
    /// left and out from its bottom right by their bottom and right
    code: Text = .{},
    /// DRAFT: of a formula node or a script node, the numbers of the lines of its code, or a zero byte where it shows
    /// none, in bounds that `code` describes
    line_numbers: Text = .{},
    // TODO: not decoded.
    perm_dco_list: Slice(*const Object) = .empty,
    /// DRAFT: the texts that describe the node
    description: ?*const Object = null,
    /// DRAFT: the frame that holds the node
    frame: ?*const Object = null,
    // TODO: what the part a node names here is in general is not established; of a border node of class 0x150 of
    // an In Place Element structure, the part of the terminal of the cluster it works on.
    dco_agg_ref: ?*const Object = null,
};

/// DRAFT: A call of a subVI: a VI, a polymorphic VI, a method of a LabVIEW class, or a strictly typed static
/// reference to a VI.
pub const SubVi = extern struct {
    pub const computed = [_]std.meta.FieldEnum(SubVi){.link};
    node: Node = .{},
    // TODO: not decoded.
    connector_tm: i32 = 0,
    /// DRAFT: the link of the block diagram to the VI it calls; null where no link of the kind its
    /// class calls names it alone
    link: ?*const Link = null,
};

/// DRAFT: A local, global or shared variable. A global variable links to the global VI that holds it; a local
/// variable, which reads or writes a control of the VI's own front panel, links to none.
pub const Variable = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Variable){.link};
    node: Node = .{},
    // TODO: not decoded; of a global variable.
    connector_tm: i32 = 0,
    /// DRAFT: of a global or shared variable, the link of the block diagram to what holds it; null for a local variable
    link: ?*const Link = null,
};

/// DRAFT: A VI Server Reference: a reference to the VI itself, to its application, or to a control or pane of its
/// front panel, given by its one terminal.
pub const ViServerReference = extern struct {
    node: Node = .{},
    /// DRAFT: the control or pane it refers to; null where it refers to the VI or the application
    ddo_ref: ?*const Object = null,
};

/// DRAFT: A call of a function of a shared library.
pub const CallLibrary = extern struct {
    pub const computed = [_]std.meta.FieldEnum(CallLibrary){.library};
    node: Node = .{},
    /// DRAFT: the function
    node_name: Slice(u8) = .empty,
    /// DRAFT: the library as LabVIEW flattens a path
    path: Bytes = .empty,
    /// DRAFT: the library the function lies in, which `path` holds; `.none` where it holds no flattened path
    library: Path = .{},
    // TODO: named from how it is drawn: LabVIEW draws a call that stores `.any` light yellow and one that stores
    // none orange, the colors it gives a call in any thread and one in its user interface thread.
    /// DRAFT: the thread LabVIEW calls the function in
    thread: Thread = .ui,

    pub const Thread = enum(i32) { ui = 0, any = 1 };

    /// DRAFT: The obj_flags of a call of a shared library.
    pub const Flags = packed struct(u32) {
        // TODO: not decoded.
        unknown_0: u18 = 0,
        /// DRAFT: the node shows each parameter as the picture of its type in a narrow cell, rather than its name
        shows_types: bool = false,
        // TODO: not decoded.
        unknown_19: u13 = 0,
    };
};

pub const PropertyNode = extern struct {
    node: Node = .{},
    /// DRAFT: the control of the front panel it is linked to; null where it is linked to none
    ddo_ref: ?*const Object = null,
    /// DRAFT: the class whose properties it reads or writes, as the node shows it
    node_name: Slice(u8) = .empty,

    /// DRAFT: The obj_flags of a property or invoke node.
    pub const Flags = packed struct(u32) {
        // TODO: not decoded.
        unknown_0: u17 = 0,
        /// DRAFT: the node shows the long name of its class, which a VI Server Reference shows, rather than the short one
        long_names: bool = false,
        // TODO: not decoded.
        unknown_18: u14 = 0,
    };
};

/// DRAFT: An invoke node, or a constructor node of .NET.
pub const InvokeNode = extern struct {
    node: Node = .{},
    /// DRAFT: the control of the front panel it is linked to; null where it is linked to none
    ddo_ref: ?*const Object = null,
    /// DRAFT: the class whose method it calls, as the node shows it
    node_name: Slice(u8) = .empty,
    method_name: Slice(u8) = .empty,
    // TODO: not decoded; empty on every invoke node.
    property_items: Slice(*const Object) = .empty,
    // TODO: not decoded; empty on every invoke node.
    priv_data_list: Slice(*const Object) = .empty,
};

/// DRAFT: A node of a built-in function.
pub const Primitive = extern struct {
    node: Node = .{},
    /// DRAFT: the resource id of the function
    prim_res_id: u32 = 0,
    // TODO: what it counts is not established.
    prim_index: i32 = 0,

    /// DRAFT: The obj_flags of a node of a built-in function, whose meaning depends on the function.
    pub const Flags = packed struct(u32) {
        // TODO: not decoded.
        unknown_0: u22 = 0,
        // TODO: named from its use: on Type Cast, the icon LabVIEW draws for data of LabVIEW 4.x.
        convert_legacy: bool = false,
        // TODO: not decoded.
        unknown_23: u3 = 0,
        // TODO: named from its use: on Read from Text File, the icon LabVIEW draws when it reads lines.
        read_lines: bool = false,
        // TODO: not decoded.
        unknown_27: u5 = 0,
    };
};

/// DRAFT: A Compound Arithmetic node.
pub const CompoundArithmetic = extern struct {
    node: Node = .{},

    pub const Flags = packed struct(u32) {
        // TODO: not decoded.
        unknown_0: u16 = 0,
        operation: Operation = .add,
        // TODO: not decoded.
        unknown_19: u13 = 0,
    };

    // TODO: named from its use: the icon LabVIEW draws for each value, and the transpiler's test vectors.
    /// DRAFT: The operation the node applies to its inputs.
    pub const Operation = enum(u3) { add, multiply, @"and", @"or", exclusive_or, _ };
};

/// DRAFT: A Bundle By Name or an Unbundle By Name node.
pub const BundleByName = extern struct {
    node: Node = .{},

    pub const Flags = packed struct(u32) {
        // TODO: not decoded.
        unknown_0: u16 = 0,
        // TODO: named from its use.
        /// DRAFT: the node takes members out of its cluster, as Unbundle By Name does
        unbundle: bool = false,
        // TODO: not decoded.
        unknown_17: u15 = 0,
    };
};

/// DRAFT: A structure: a node whose frames hold diagrams of their own.
pub const Structure = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Structure){ .shown, .image };
    node: Node = .{},
    frames: Slice(*const Object) = .empty,
    // TODO: names the frame a structure shows, counting around its frames; why it exceeds their count in some heaps
    // is not established.
    d_idx: i32 = 0,
    /// DRAFT: the terminal that chooses the frame that runs: a case structure's selector, an event structure's
    /// event data
    selector_ref: ?*const Object = null,
    /// DRAFT: the label that names the frame shown, on a case, disable or event structure
    selector_label: ?*const Object = null,
    /// DRAFT: the tunnels on the structure's border
    tunnels: Slice(*const Object) = .empty,
    /// DRAFT: the color of its border
    struct_color: Color = .{},
    /// DRAFT: the frame the diagram shows, which d_idx, its high bit aside, names counting around its frames from
    /// the first; null where it has none
    shown: ?*const Object = null,
    /// DRAFT: of an XNode or a timed loop node, the id of the image it is drawn with
    image_res_id: i32 = 0,
    /// DRAFT: the image of `Doc.images` that image_res_id names; null where none is named or found
    image: ?*const Image = null,
};

/// DRAFT: An In Place Element structure: the pairs of nodes on its border.
pub const InPlaceElementStructure = extern struct {
    structure: Structure = .{},
    /// DRAFT: the pairs that each join a node on the left of its border with one on the right
    border_node_pairs: Slice(*const Object) = .empty,
};

/// DRAFT: A node on the border of an In Place Element structure.
pub const BorderNode = extern struct {
    node: Node = .{},
    /// DRAFT: the pair that joins it to the node on the other side of the border
    border_node_pair: ?*const Object = null,
};

/// DRAFT: A pair of nodes on the border of an In Place Element structure.
pub const BorderNodePair = extern struct {
    /// DRAFT: the node on the left, by which the value the pair works on enters
    left_border_node: ?*const Object = null,
    /// DRAFT: the node on the right, by which the value leaves
    right_border_node: ?*const Object = null,
};

/// DRAFT: A For Loop or a While Loop.
pub const Loop = extern struct {
    structure: Structure = .{},
    /// DRAFT: the terminal that gives the count of iterations done
    iteration: ?*const Object = null,
    /// DRAFT: of a For Loop, the terminal that takes the count of iterations to run
    loop_limit_dco_ref: ?*const Object = null,
    /// DRAFT: the terminal that stops or continues the loop
    condition: ?*const Object = null,
    /// DRAFT: the right sides of the loop's shift registers
    shift_registers: Slice(*const Object) = .empty,
    /// DRAFT: the terminals that decide whether a conditional tunnel takes an iteration's value
    tunnel_conditions: Slice(*const Object) = .empty,
    // TODO: what 0 says, which most For Loops hold, is not established.
    /// DRAFT: of a For Loop, the Number of Static Parallel Instances its iteration parallelism generates
    static_parallel_instances: i32 = 0,
    // TODO: 0 on every For Loop; which value names which schedule is not established.
    /// DRAFT: of a For Loop, the Parallel Schedule by which its parallel instances share the iterations
    parallel_schedule: i32 = 0,
    // TODO: false on every For Loop; read as Is Debugging Allowed by its name alone.
    debugging_enabled: bool = false,
    // TODO: false on every For Loop; read as the P terminal's choice of Current Instance ID by its name alone.
    output_instance_number_from_p: bool = false,
};

/// DRAFT: A flat sequence: its frames, each a sequence frame structure of one frame.
pub const FlatSequence = extern struct {
    structure: Structure = .{},
    sequence_frames: Slice(*const Object) = .empty,
};

pub const CaseStructure = extern struct {
    pub const computed = [_]std.meta.FieldEnum(CaseStructure){.default_frame};
    structure: Structure = .{},
    /// DRAFT: the frame that runs when no selector value matches
    select_default_case: i32 = 0,
    // TODO: not decoded.
    select_sel_lab_flags: i32 = 0,
    // TODO: not decoded.
    select_n_right_type: i32 = 0,
    /// DRAFT: the values of the selector that choose each frame
    select_range_list: Slice(CaseRange) = .empty,
    // TODO: a range holds its low and high in 32 bits; a list whose values do not fit stays in `rest`.
    /// DRAFT: of a selector of 64-bit integers, the values that choose each frame, which LabVIEW writes in place of
    /// select_range_list
    select_range_list_2: Slice(CaseRange) = .empty,
    /// DRAFT: of a selector of strings, the strings that the ranges name by place
    select_string_list: Slice(Slice(u8)) = .empty,
    /// DRAFT: the frame select_default_case names; null where it names none
    default_frame: ?*const Object = null,

    pub const Flags = packed struct(u32) {
        // TODO: not decoded.
        unknown_0: u24 = 0,
        // TODO: named from its use: the badge the viewer draws.
        /// DRAFT: Case Insensitive Match
        case_insensitive: bool = false,
        // TODO: not decoded.
        unknown_25: u7 = 0,
    };
};

/// DRAFT: The object a wire ends at: it holds the part that draws it, or names the object it stands for.
pub const TerminalHolder = extern struct {
    pub const computed = [_]std.meta.FieldEnum(TerminalHolder){ .node, .wire, .frame, .pair, .name, .index, .direction, .role, .area, .attach };
    dco_ref: ?*const Object = null,
    label: ?*const Object = null,
    /// DRAFT: the node whose terminal it is: the node whose terminals list it, the structure on
    /// whose border it lies, or the terminal itself where it is the whole node, as a constant or a panel terminal
    /// is; null where none is found
    node: ?*const Object = null,
    /// DRAFT: the wire that ends at it; null where none does
    wire: ?*const Object = null,
    /// DRAFT: the frame it gives its value in or takes it from: for a terminal on a structure's border,
    /// the frame its side faces
    frame: ?*const Object = null,
    /// DRAFT: of a side of a shift register, the terminal in the same frame of its right side, or of a
    /// right side that of its first left side; of a terminal of a border node of an In Place Element structure,
    /// the terminal of its role at its place on the other node of its pair
    pair: ?*const Object = null,
    /// DRAFT: the name the terminal shows: of a panel terminal, the label of its control; of a property node,
    /// the first property it reads or writes; of an XNode, the name the XNode gives it; of a formula or script node,
    /// the name of its variable; else the first label of the type of the part that draws it and of the
    /// bases of that type, which is the member a terminal of a Bundle or Unbundle By Name node names; empty
    /// where none of these is
    name: Slice(u8) = .empty,
    /// DRAFT: its place in the terminals of its node, or of the border object it is a side of
    index: u32 = 0,
    direction: Direction = .source,
    /// DRAFT: what the terminal is, by the object it holds or names
    role: Role = .plain,
    /// DRAFT: where it lies in the coordinates of its heap: the area of the part that draws it, on a terminal of a
    /// built-in function moved by where its icon lies in the node, which `rsrc/geometry.zig` `iconOffset` works out,
    /// and reflected across the node for an output whose part an input of its node shares on its left half; of a panel terminal its
    /// own, of a constant's terminal the frame of the control that shows its value, else that control but its label
    area: Rect = .{},
    /// DRAFT: the point a wire meets it at: the middle of `area`, moved by the term_hot_point of the part that
    /// draws it and 8 left on the strip by which a cluster enters a Bundle node
    attach: Point = .{},

    pub const Flags = packed struct(u32) {
        // TODO: not decoded.
        unknown_0: u14 = 0,
        /// DRAFT: the terminal takes its wire's value, unless the part it owns is an indicator
        input: bool = false,
        /// DRAFT: the terminal takes its wire's value
        sink: bool = false,
        // TODO: not decoded.
        unknown_16: u2 = 0,
        /// DRAFT: LabVIEW converts the value at the terminal to another type; at a terminal of a node or a structure it
        /// draws a coercion dot
        coerced: bool = false,
        // TODO: not decoded.
        unknown_19: u2 = 0,
        /// DRAFT: the part the terminal holds is a loop tunnel
        loop_tunnel: bool = false,
        // TODO: not decoded.
        unknown_22: bool = false,
        // TODO: named from its use.
        /// DRAFT: the terminal hides the picture of the part it owns
        glyph_hidden: bool = false,
        // TODO: not decoded.
        unknown_24: bool = false,
        // TODO: named from how it is drawn.
        /// DRAFT: the terminal is drawn as a row of its node beneath the node's icon, as wide as the node, as an
        /// expanded node whose label is `in_node` draws its terminals
        node_row: bool = false,
        /// DRAFT: a panel terminal drawn as the icon of its control, View As Icon, not as the box of its type
        view_as_icon: bool = false,
        // TODO: set only on unwired tag terminals of property nodes, of a few classes, whose picture LabVIEW does not draw; meaning not established.
        unknown_27: bool = false,
        // TODO: not decoded.
        unknown_28: u4 = 0,
    };

    /// DRAFT: Whether a terminal gives its wire's value or takes it, whether or not a wire ends at it. A panel
    /// terminal is a sink where it stands for an indicator; any other terminal where its obj_flags hold `sink`, or
    /// where the part it owns is no indicator and its obj_flags hold `input` or it owns its part, which is not the
    /// output of a feedback node, or where it holds the part another terminal of its node owns, an indicator: one
    /// part draws an input and an output, and the terminal that does not own it takes what the other gives.
    pub const Direction = enum(u8) { source, sink };

    pub const Role = enum(u8) {
        /// DRAFT: a terminal of a node
        plain,
        constant,
        /// DRAFT: a terminal of a control or indicator of the front panel
        panel,
        tunnel,
        /// DRAFT: a tunnel of a stacked sequence
        sequence_tunnel,
        /// DRAFT: a tunnel between the frames of a flat sequence
        frame_tunnel,
        /// DRAFT: a sequence local of a stacked sequence
        sequence_local,
        shift_left,
        shift_right,
        iteration,
        count,
        /// DRAFT: the terminal that stops or continues a loop
        loop_condition,
        /// DRAFT: the terminal that decides whether a conditional tunnel takes an iteration's value
        tunnel_condition,
        selector,
        /// DRAFT: a terminal of a feedback node
        feedback,
        /// DRAFT: of a border node of class 0x150 of an In Place Element structure, a terminal of the value its
        /// dco_agg_ref names, inside or outside the structure: the cluster the left node takes elements out of and the
        /// right node puts them back into
        in_place_value,
        /// DRAFT: of such a border node, the terminal inside the structure of an element of the value
        in_place_element,
    };
};

/// DRAFT: The part that draws a terminal. On a structure's border, a tunnel or shift register owns the
/// terminals of its outer and inner sides.
pub const Terminal = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Terminal){.area};
    terminals: Slice(*const Object) = .empty,
    term_bounds: Rect = .{},
    /// DRAFT: term_bounds in the coordinates of the heap
    area: Rect = .{},
    term_hot_point: Point = .{},
    /// DRAFT: the picture drawn for the terminal
    term_bmps: u32 = 0,
    /// DRAFT: on a sub-VI call, the slot of the callee's connector pane
    param_idx: i32 = 0,
    // TODO: on a primitive's terminal; what it counts is not established.
    prim_index: i32 = 0,
    // TODO: on a primitive's terminal; what it counts is not established.
    parm_index: i32 = 0,
    // TODO: not decoded; on a primitive's terminal.
    inplace: i32 = 0,
    /// DRAFT: of the indexer of a tunnel or a conditional terminal of a For Loop, the tunnel it serves
    tunnel_ref: ?*const Object = null,
    /// DRAFT: of a terminal of a Bundle or Unbundle By Name node, the place of the member of the cluster it names
    i: i32 = 0,
    /// DRAFT: of a terminal of an XNode, its name
    xnode_terminal_text: Slice(u8) = .empty,
    /// DRAFT: of a terminal of a formula or script node, the variable of its code it gives or takes, in bounds that
    /// `Node.code` describes
    variable_name: Text = .{},
    /// DRAFT: of a terminal of a property node, the properties it reads or writes
    property_items: Slice(*const Object) = .empty,
    // TODO: not decoded; of a terminal of an invoke node or a property node.
    priv_data_list: Slice(*const Object) = .empty,

    pub const Flags = packed struct(u32) {
        /// DRAFT: the terminal that owns the part gives its wire a value
        indicator: bool = false,
        // TODO: not decoded.
        unknown_1: u2 = 0,
        // TODO: named from how it is drawn: set too on the error and reference terminals of nodes.
        /// DRAFT: a constructor node draws no row of its own for the part, which lies in its header
        in_header: bool = false,
        // TODO: not decoded.
        unknown_4: u12 = 0,
        // TODO: on an index terminal of Index Array, Replace Array Subset, Insert Into Array and Delete From Array, LabVIEW draws the index hollow; set on most terminals of many other classes; meaning not established.
        unknown_16: bool = false,
        // TODO: not decoded.
        unknown_17: bool = false,
        // TODO: named from its use: on a terminal of an invoke node, LabVIEW draws its row gray.
        shaded: bool = false,
        // TODO: not decoded.
        unknown_19: u13 = 0,
    };
};

/// DRAFT: A property a terminal of a property node reads or writes.
pub const PropertyItem = extern struct {
    /// DRAFT: its name, such as App.UserName
    prop_item_name: Slice(u8) = .empty,
    // TODO: not decoded.
    prop_item_code: i32 = 0,
    // TODO: a document whose types are not decoded keeps data_type_desc in `rest`, as the number it stores.
    /// DRAFT: the type of the value the property reads or writes
    data_type_desc: ?*const *const Type = null,
};

/// DRAFT: A tunnel through a structure's border: it owns the terminals of its outer and inner sides.
pub const Tunnel = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Tunnel){.indexes};
    terminal: Terminal = .{},
    /// DRAFT: on a loop, the terminal that indexes an array per iteration
    indexer: ?*const Object = null,
    /// DRAFT: of a loop tunnel, the tunnel indexes an array per iteration: its type is indexing, or where the file
    /// stores no type, its obj_flags hold bit 22
    indexes: bool = false,
    tunnel_type: Mode = .unstored,
    // TODO: not decoded.
    default_tunnel_type: i32 = 0,
    // TODO: on a case or event structure; what it links is not established.
    tunnel_link_ref: ?*const Object = null,
    /// DRAFT: on a For Loop, the terminal that decides whether the tunnel takes an iteration's value
    condition_ref: ?*const Object = null,
    /// DRAFT: on a flat sequence, the tunnel of the next or previous frame it passes its value to
    peer_ref: ?*const Object = null,

    /// DRAFT: How a loop tunnel passes values through the loop, as the pictures of snippets draw it.
    pub const Mode = enum(i32) {
        /// DRAFT: the file stores no type: drawn as a solid square, unless bit 22 of the tunnel's obj_flags says it
        /// indexes
        unstored = 0,
        /// DRAFT: indexes an array per iteration, drawn with brackets
        indexing = 1,
        // TODO: drawn with bars across the tunnel; what it does is not established.
        unknown_2 = 2,
        _,
    };

    pub const Flags = packed struct(u32) {
        /// DRAFT: the terminal the tunnel owns gives its wire a value
        indicator: bool = false,
        // TODO: not decoded.
        unknown_1: u19 = 0,
        /// DRAFT: the tunnel gives the default value of its type in a frame that leaves it unwired, which LabVIEW draws
        /// as a dot at its center
        uses_default: bool = false,
        // TODO: not decoded; set on almost every tunnel that uses the default and on almost every tunnel of a disable
        // structure.
        unknown_21: bool = false,
        // TODO: set only on a loop tunnel that indexes; alone where the file stores no tunnel type, else with type
        // indexing, so what it says beyond that is not established.
        unknown_22: bool = false,
        // TODO: not decoded.
        unknown_23: bool = false,
        // TODO: set only on a loop tunnel that indexes, exactly where it is set on the tunnel's indexer, but not on
        // every such tunnel.
        unknown_24: bool = false,
        // TODO: not decoded.
        unknown_25: u7 = 0,
    };
};

/// DRAFT: A terminal of a Compound Arithmetic node.
pub const CompoundArithmeticTerminal = extern struct {
    terminal: Terminal = .{},

    pub const Flags = packed struct(u32) {
        /// DRAFT: the terminal that owns the part gives its wire a value
        indicator: bool = false,
        // TODO: not decoded.
        unknown_1: u15 = 0,
        // TODO: named from its use.
        /// DRAFT: the terminal inverts the value it passes
        invert: bool = false,
        // TODO: not decoded.
        unknown_17: u15 = 0,
    };
};

/// DRAFT: A terminal of a Build Array node.
pub const BuildArrayTerminal = extern struct {
    terminal: Terminal = .{},

    pub const Flags = packed struct(u32) {
        /// DRAFT: the terminal that owns the part gives its wire a value
        indicator: bool = false,
        // TODO: not decoded.
        unknown_1: u15 = 0,
        // TODO: named from its use.
        /// DRAFT: the input is joined to the array, not added to it as an element
        concatenate: bool = false,
        // TODO: not decoded.
        unknown_17: u15 = 0,
    };
};

/// DRAFT: The terminal that stops or continues a loop.
pub const ConditionalTerminal = extern struct {
    terminal: Terminal = .{},

    pub const Flags = packed struct(u32) {
        /// DRAFT: the terminal that owns the part gives its wire a value
        indicator: bool = false,
        // TODO: not decoded.
        unknown_1: u15 = 0,
        // TODO: named from its use.
        /// DRAFT: the loop stops when the value is true, where clear it continues while the value is true
        stop_if_true: bool = false,
        // TODO: not decoded.
        unknown_17: u15 = 0,
    };
};

/// DRAFT: A side of a shift register of a loop, or a terminal of a feedback node.
pub const ShiftRegister = extern struct {
    terminal: Terminal = .{},
    /// DRAFT: of a right side, its left sides
    left_registers: Slice(*const Object) = .empty,
    /// DRAFT: of a left side, its right side
    right_register: ?*const Object = null,

    pub const Flags = packed struct(u32) {
        /// DRAFT: the terminal the side owns gives its wire a value
        indicator: bool = false,
        // TODO: not decoded.
        unknown_1: u31 = 0,
    };
};

/// DRAFT: What every graphic object of LabVIEW holds: a part of a control, a label, a control, a pane, an item of
/// a list or an attachment arrow.
pub const Graphic = extern struct {
    // TODO: not decoded.
    how_grow: u32 = 0,
    // TODO: not decoded.
    master_part: i32 = 0,
    /// DRAFT: the image the object is drawn with
    image_res_id: GraphicImage = .{},
    // TODO: which image a control draws when is not established.
    /// DRAFT: images the object is drawn with besides
    images: Slice(GraphicImage) = .empty,
};

/// DRAFT: The image a graphic object is drawn with, as LabVIEW's record of class Image names it: by the ids of
/// resources.
pub const GraphicImage = extern struct {
    pub const record: catalog.RecordKind = .graphic_image;

    // TODO: not decoded; 0 or negative, the ids of LabVIEW's own images among them.
    image_res_id: i32 = 0,
    // TODO: not decoded.
    image_internals_res_id: i32 = 0,
};

/// DRAFT: The part of a control or a pane that LabVIEW calls its annex.
pub const Annex = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Annex){ .references, .linked_nodes };
    pub const counts = [_]Count{
        .{ .field = .ref_list_length, .list = "references", .recorded = "counts_references" },
        .{ .field = .h_grow_node_list_length, .list = "linked_nodes", .recorded = "counts_linked_nodes" },
    };
    // TODO: 66 on every annex; what it says of the part is not established.
    part_role: PartRole = @fromBackingInt(@intCast(0)),
    // TODO: of a control, a number shared by the controls of one class, and of refnums one refnum kind, that tells
    // apart controls LabVIEW draws with different icons; what it numbers is not established.
    rsrc_id: i32 = 0,
    // TODO: not decoded.
    annex_ddo_flag: i32 = 0,
    /// DRAFT: the VI Server references that refer to its control
    references: Slice(*const Object) = .empty,
    /// DRAFT: the property and invoke nodes linked to its control
    linked_nodes: Slice(*const Object) = .empty,
    // TODO: when LabVIEW records the counts is not established.
    /// DRAFT: whether the file records how many references it has
    counts_references: bool = false,
    /// DRAFT: whether the file records how many linked nodes it has
    counts_linked_nodes: bool = false,
};

/// DRAFT: A label: the part of an object that shows a text.
pub const Label = extern struct {
    part: Part = .{},
    /// DRAFT: the object a comment is attached to
    attachment_ref: ?*const Object = null,

    pub const Flags = packed struct(u32) {
        // TODO: not decoded.
        unknown_0: u3 = 0,
        hidden: bool = false,
        // TODO: not decoded.
        unknown_4: u7 = 0,
        no_backing: bool = false,
        // TODO: not decoded.
        unknown_12: bool = false,
        // TODO: named from how it is drawn.
        /// DRAFT: the label is drawn inside its node, beneath the node's icon, as an expanded node shows its name
        in_node: bool = false,
        // TODO: not decoded.
        unknown_14: u18 = 0,
    };
};

/// DRAFT: A part of a control, which draws some of it.
pub const Part = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Part){.text_record};

    pub const Flags = packed struct(u32) {
        // TODO: not decoded.
        unknown_0: u3 = 0,
        // TODO: named from how it is drawn: the browse button of an I/O name is drawn exactly where it is clear.
        /// DRAFT: the part is not drawn
        hidden: bool = false,
        // TODO: not decoded.
        unknown_4: u28 = 0,
    };

    graphic: Graphic = .{},
    part_role: PartRole = @fromBackingInt(@intCast(0)),
    fg_color: Color = .{},
    background_color: Color = .{},
    // TODO: a file of LabVIEW 8.5 or earlier stores a number here, which stays in `rest`.
    /// DRAFT: the text a part shows and how it is drawn
    text_rec_field: Text = .{},
    /// DRAFT: of a file of LabVIEW 8.5 or earlier, the text record the number in `rest` names
    text_record: ?*const TextRecord = null,
    /// DRAFT: of the item list of a ring, an enumeration or a boolean, the texts of its items
    buf_value: Slice(Slice(u8)) = .empty,
    /// DRAFT: of the display of a number, the format it shows the number in, such as %.2f
    format_style: Slice(u8) = .empty,
    // TODO: what it says on the other parts that hold it, such as the text of a Boolean, is not established.
    /// DRAFT: of an item list, the place of the item it shows among its items; of a picture item part, that of the
    /// picture item it shows among its picture items
    index: i32 = 0,
    // TODO: not decoded; of a case selector label.
    n_vis_items: i32 = 0,
};

/// DRAFT: What a part, a control or a scale draws of the object that holds it.
pub const PartRole = enum(i32) {
    // TODO: of a slide, a part whose image differs between slides drawn across and slides drawn upright; what it
    // draws is not established.
    unknown_7 = 7,
    /// DRAFT: the frame of the value a control shows, at whose middle a wire meets the terminal of a constant
    frame = 9,
    /// DRAFT: the label of the object that holds it
    label = 16,
    /// DRAFT: the button of a Boolean, a picture item part whose items are the pictures of its states
    button = 21,
    /// DRAFT: the caption of the object that holds it
    caption = 82,
    /// DRAFT: the label of the subdiagram of the frame that holds it, which LabVIEW draws over the frame's structure
    /// and under the structure's selector
    subdiagram_label = 8024,
    // TODO: other values are not established.
    _,
};

/// DRAFT: A part drawn as one of its picture items, one for each state it shows, such as the button of a Boolean,
/// the increment and decrement arrows of a numeric or the pictures of a picture ring.
pub const PictureItemPart = extern struct {
    part: Part = .{},
    /// DRAFT: its picture items, in the order of the states they show; they stand in for the images of the part
    images: Slice(PictureItem) = .empty,
};

/// DRAFT: How a part looks in one of its states: the colors a Boolean's Colors property names for the state, as a
/// foreground and a background, and the image it is drawn with.
pub const PictureItem = extern struct {
    pub const record: catalog.RecordKind = .picture_item;

    // TODO: of the size of the part; where its origin lies is not established.
    bounds: Rect = .{},
    fg_color: Color = .{},
    background_color: Color = .{},
    image: GraphicImage = .{},
};

/// DRAFT: The scale of a graph, a slide or a gauge: the range of values it marks, how it marks them, and the parts
/// that draw it.
pub const Scale = extern struct {
    graphic: Graphic = .{},
    parts: Slice(*const Object) = .empty,
    // TODO: not decoded.
    part_role: PartRole = @fromBackingInt(@intCast(0)),
    /// DRAFT: the format it shows the values of its markers in, such as %.1f
    format_style: Slice(u8) = .empty,
    // TODO: not decoded; of the size of its bounds less the text of its markers.
    dyn_bounds: Rect = .{},
    /// DRAFT: the least value it marks
    scale_d_min: f64 = 0,
    /// DRAFT: the greatest value it marks
    scale_d_max: f64 = 0,
    // TODO: not decoded; often equal to scale_d_min.
    scale_d_start: f64 = 0,
    /// DRAFT: the step between its markers
    scale_d_incr: f64 = 0,
    // TODO: not decoded; the step between its minor markers.
    scale_d_min_inc: f64 = 0,
    // TODO: not decoded; 1 on most scales.
    scale_d_multiplier: f64 = 0,
};

/// DRAFT: A constant of a block diagram: the control that shows its value.
pub const Constant = extern struct {
    ddo_ref: ?*const Object = null,
    /// DRAFT: the value, of the constant's type; in a file of LabVIEW before 10.0, that of the entry of the data
    /// space its td_offset names, which emit writes there, and no bytes where that data space is not decoded
    const_value: Data = .empty,
};

pub const Control = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Control){ .label, .link };

    graphic: Graphic = .{},
    parts: Slice(*const Object) = .empty,
    // TODO: not decoded.
    part_role: PartRole = @fromBackingInt(@intCast(0)),
    // TODO: not decoded.
    mouse_wheel_support: i32 = 0,
    // TODO: not decoded; of a boolean.
    min_but_size: Point = .{},
    /// DRAFT: of a cluster or radio buttons, the pane that holds the controls of its members
    pane_hierarchy: ?*const Object = null,
    /// DRAFT: of an array, the control of its element; of a refnum, the control of the data it refers to
    ddo_ref: ?*const Object = null,
    // TODO: not decoded; of an array.
    fpga_implementation: i32 = 0,
    // TODO: not decoded; of an array.
    fpga_enable_bounds_mux: bool = false,
    // TODO: not decoded; of an array, one for each dimension of its type.
    array_selection_start: Slice(i32) = .empty,
    // TODO: not decoded; of an array, one for each dimension of its type.
    array_selection_end: Slice(i32) = .empty,
    // TODO: not decoded; of a ring or an enumeration.
    ring_disabled_indicies: Slice(i32) = .empty,
    /// DRAFT: the texts that describe the control
    description: ?*const Object = null,
    /// DRAFT: of a table, a listbox or a graph legend, the color of its border
    border_color: Color = .{},
    /// DRAFT: of a numeric control, a ring or a color box, the least value it takes, of its type; no bytes where
    /// the file stores none
    std_num_min: Data = .empty,
    /// DRAFT: the greatest value it takes
    std_num_max: Data = .empty,
    /// DRAFT: the step by which it changes its value
    std_num_inc: Data = .empty,
    /// DRAFT: of an array, the index of the element it shows first, one for each dimension of its type
    index_values: Slice(i32) = .empty,
    /// DRAFT: of a cluster or radio buttons, the controls of its members, in the order of the members
    member_list: Slice(*const Object) = .empty,
    // TODO: what the rect records is not established; zero, or of no size, on most clusters.
    /// DRAFT: of a cluster or radio buttons, in a file LabVIEW 10.0 or later wrote
    saved_size: Rect = .{},
    /// DRAFT: of a ring, the value of each item, of its type
    ring_values: Slice(Data) = .empty,
    /// DRAFT: of a path, how the dialog box its browse button opens browses
    browse_options: BrowseOptions = .{},
    /// DRAFT: the label of the control, the first of its parts that is a text label of part_role label
    label: ?*const Object = null,
    /// DRAFT: of a control of the block diagram, the link of the block diagram to the type definition or the LabVIEW
    /// class that defines it, where one link of such a kind names it among its users; null elsewhere
    link: ?*const Link = null,

    pub const Flags = packed struct(u32) {
        /// DRAFT: the control shows a value and takes none
        indicator: bool = false,
        // TODO: not decoded.
        unknown_1: u27 = 0,
        // TODO: set too on clusters under constants of files without pictures that are larger than either icon; what it says there, and on a control other than a cluster, is not established.
        /// DRAFT: of a cluster, it is shown as an icon: that of the type definition that holds it, else the picture
        /// of a cluster
        icon_view: bool = false,
        // TODO: not decoded.
        unknown_29: u3 = 0,
    };
};

/// DRAFT: The Browse Options of a path control: how the file dialog box its browse button opens asks for a path.
pub const BrowseOptions = extern struct {
    pub const record: catalog.RecordKind = .browse_options;
    /// DRAFT: the title of the dialog box
    prompt: Slice(u8) = .empty,
    /// DRAFT: the patterns of the names it shows, such as *.png
    pattern: Slice(u8) = .empty,
    selection_mode: SelectionMode = .{},
    /// DRAFT: the folder the dialog box opens in; an absolute path of no components where none is set
    start_path: Path = .{},
    /// DRAFT: the text it shows beside the pattern
    pattern_label: Slice(u8) = .empty,
    /// DRAFT: the text of the button that accepts the path
    button_text: Slice(u8) = .empty,

    /// DRAFT: What the dialog box lets the user select: files, folders or either, existing, new or either, and
    /// whether it browses into LLBs.
    pub const SelectionMode = packed struct(u32) {
        // TODO: not decoded; clear in every file.
        unknown_0: u17 = 0,
        select_files: bool = false,
        select_folders: bool = false,
        // TODO: not decoded; clear in every file.
        unknown_19: u5 = 0,
        select_existing: bool = false,
        select_new: bool = false,
        use_llbs: bool = false,
        // TODO: not decoded; clear in every file.
        unknown_27: u5 = 0,
    };
};

/// DRAFT: The object of a front panel that holds a control's data: the control that shows it, and its
/// place on the connector pane.
pub const Dco = extern struct {
    pub const computed = [_]std.meta.FieldEnum(Dco){.terminal};
    ddo_ref: ?*const Object = null,
    /// DRAFT: the panel terminal of the block diagram that stands for it; null where none does
    terminal: ?*const Object = null,
    con_num: i32 = 0,
    // TODO: not decoded.
    term_list_length: i32 = 0,
    // TODO: of a path, a refnum, a time stamp and the other types whose default value is not known, and of a
    // cluster that holds one, the member holds no bytes where the file stores no value.
    /// DRAFT: the value the control holds when the VI is loaded, of the object's type
    default_data: Data = .empty,

    pub const Flags = packed struct(u32) {
        /// DRAFT: the control shows a value and takes none
        indicator: bool = false,
        // TODO: not decoded.
        unknown_1: u31 = 0,
    };
};

/// DRAFT: A page of a tab control: the objects placed on it.
pub const TabPage = extern struct {
    objects: Slice(*const Object) = .empty,
};

/// DRAFT: A group of controls of a front panel, which moves them as one.
pub const ControlGroup = extern struct {
    graphic: Graphic = .{},
    /// DRAFT: the controls of the group
    parts: Slice(*const Object) = .empty,
};

/// DRAFT: An item of a listbox, a table or a graph legend, one of its parts: the part that draws the item and its
/// label.
pub const ListItem = extern struct {
    graphic: Graphic = .{},
    // TODO: 100 on every list item; what it says of the item is not established.
    part_role: PartRole = @fromBackingInt(@intCast(0)),
    parts: Slice(*const Object) = .empty,
    label: ?*const Object = null,
};

/// DRAFT: The arrow from a comment to the object it is attached to.
pub const Arrow = extern struct {
    graphic: Graphic = .{},
    fg_color: Color = .{},
    background_color: Color = .{},
    /// DRAFT: the object the arrow points at
    attached_object_ref: ?*const Object = null,
};

/// DRAFT: The texts that describe the object that holds it.
pub const TipStrip = extern struct {
    // TODO: read as the object's description, then its tip strip, by the texts they hold; the file does not name
    // the places.
    tip_texts: Slice(Slice(u8)) = .empty,
};

/// DRAFT: What a call of an Express VI holds in field 0x07d of how its node is drawn expanded. Its bounds are in
/// the coordinates of the node's bounds in a file before LabVIEW 8.6, else from the node's top left.
pub const ExpressViPart = extern struct {
    icon_bounds: Rect = .{},
    header_bounds: Rect = .{},
};

pub const Pane = extern struct {
    graphic: Graphic = .{},
    parts: Slice(*const Object) = .empty,
    // TODO: not decoded.
    pane_flags: u32 = 0,
    // TODO: not decoded.
    min_pane_size: Point = .{},
    origin: Point = .{},
    // TODO: not decoded.
    doc_bounds: Rect = .{},
    objects: Slice(*const Object) = .empty,
};

/// DRAFT: A text and how it is drawn.
pub const Text = extern struct {
    pub const record: catalog.RecordKind = .text;

    // TODO: not decoded; 512, 1536, 1024 and 32768 in most texts.
    unknown_20: u32 = 0,
    /// DRAFT: how the text is laid out in its bounds
    mode: Mode = .{},
    text: Slice(u8) = .empty,
    // TODO: not decoded; set on few texts.
    bounds: Rect = .{},
    background_color: Color = .{},
    /// DRAFT: the runs of characters drawn in one font and color, ascending by start
    runs: Slice(FontRun) = .empty,

    // TODO: what the bits named unknown_N mean is not known; right, centered and inset are read as the inspector
    // draws labels to match LabVIEW's renders of snippets, which no corpus law establishes.
    pub const Mode = packed struct(u32) {
        unknown_0: u4 = 0,
        /// DRAFT: the text is aligned to the right of its bounds
        right: bool = false,
        /// DRAFT: the text is centered in its bounds
        centered: bool = false,
        unknown_6: u17 = 0,
        /// DRAFT: the text is drawn two pixels in from its bounds, not one
        inset: bool = false,
        unknown_24: u8 = 0,
    };
};

pub const FontRun = extern struct {
    pub const record: catalog.RecordKind = .font_run;
    pub const computed = [_]std.meta.FieldEnum(FontRun){.font};

    /// DRAFT: the character the run begins at, counted from 0
    start: u32 = 0,
    /// DRAFT: the font, as its place among the document's fonts after the predefined ones
    font_index: u32 = 0,
    color: Color = .{},
    /// DRAFT: the font of `Vi.fonts` that `font_index` names; null where the document's fonts are not decoded
    font: ?*const Font = null,
};

/// DRAFT: A value of a case structure's selector, or a range of them, that chooses a frame. For a selector of
/// strings, low and high are places in the structure's string list.
pub const CaseRange = extern struct {
    pub const record: catalog.RecordKind = .case_range;

    low: i32 = 0,
    high: i32 = 0,
    low_bound: Bound = .single,
    high_bound: Bound = .single,
    /// DRAFT: the place of the frame among the structure's frames
    frame: u32 = 0,

    /// DRAFT: How one end of a range is bounded.
    pub const Bound = enum(u32) {
        /// DRAFT: one value, not a range
        single = 0,
        inclusive = 1,
        /// DRAFT: the range has no bound at this end
        open = 3,
    };
};

/// DRAFT: A value that has a class but, unlike an object, no oid.
pub const Record = extern struct {
    class: Object.Class,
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
        bytes: Bytes,
        text: Slice(u8),
        texts: Slice(Slice(u8)),
        rect: Rect,
        point: Point,
        color: Color,
        object: *const Object,
        record: *const Record,
        list: *const List,
        /// DRAFT: null where the file names no object
        reference: ?*const Object,
        /// DRAFT: the entry of the document's top types that names the type
        type: *const *const Type,
        /// DRAFT: a value of the object's type
        data: *const Data,
    },

    pub const Kind = enum(u32) { number, boolean, bytes, text, texts, rect, point, color, object, record, list, reference, type, data };

    /// DRAFT: An array: its length, and the items the file stores; an item it leaves out holds its default.
    pub const List = extern struct {
        len: u32,
        /// DRAFT: ascending by index
        items: Slice(Item),

        pub const Item = extern struct {
            index: u32,
            value: Value,
        };
    };
};

pub const Rect = extern struct { top: i16 = 0, left: i16 = 0, bottom: i16 = 0, right: i16 = 0 };

/// DRAFT: A point, vertical first as LabVIEW orders it.
pub const Point = extern struct { v: i16 = 0, h: i16 = 0 };
